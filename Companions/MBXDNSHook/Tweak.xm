// MYbloXX® One. DNS watch companion. Loaded only inside the system's lookup service (mDNSResponder). For each name an app asks to look up it notes the app and
// the name, and then lets the lookup go on exactly as before: nothing is held, changed or answered here. If anything about a message looks different from what
// is expected, the message is ignored and the lookup is untouched. See Shared/MBXDNSWatch.h for the files it uses.
#import <Foundation/Foundation.h>
#import <xpc/xpc.h>
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>
#import <string.h>
#import <errno.h>
#import <time.h>
extern "C" int proc_pidpath(int pid,void *buffer,uint32_t buffersize);
#define PROC_PIDPATHINFO_MAXSIZE 4096
#import <pthread.h>
#import <dlfcn.h>
#import <notify.h>
#import "../../Shared/MBXDNSWire.h"
#define MBX_DNS_OFF "/private/var/tmp/mybloxx-dns.off"
#define MBX_DNS_HELLO "/private/var/tmp/mybloxx-dns.hello"
#define MBX_DNS_SHAPES "/private/var/tmp/mybloxx-dns.shapes"
#define MBX_DNS_STARTS "/private/var/tmp/mybloxx-dns.starts"

// The iOS headers hide this call, but the library has it.
static pid_t PeerPID(xpc_connection_t c){
 static pid_t (*fn)(xpc_connection_t);static dispatch_once_t once;
 dispatch_once(&once,^{fn=(pid_t(*)(xpc_connection_t))dlsym(RTLD_DEFAULT,"xpc_connection_get_pid");});
 return fn?fn(c):0;
}
static pthread_mutex_t gLock=PTHREAD_MUTEX_INITIALIZER;
static time_t gOffChecked;static BOOL gOff;
static struct{char key[320];time_t at;}gRecent[64];
static int gRecentNext;
static int gShapesSeen;

// Counters for diagnosis. They are also published as one Darwin notification state value, which does not depend on file access, so the reader can tell
// "never loaded", "no messages", "messages but no lookups", "lookups rejected" and "could not write" apart even when this process may not write files.
// Five 12-bit counters (saturating): messages, getaddrinfo lookups, accepted names, rejected names or parameters, failed file writes.
#define MBX_DNS_STATS_KEY "one.myxxdev.mybloxx.dnswatch.stats"
static uint64_t gCnt[5];static time_t gStatAt;static int gStatToken=-1;static int gStatTokenOK;
static void Bump(int i){
 pthread_mutex_lock(&gLock);if(gCnt[i]<4095)gCnt[i]++;time_t now=time(NULL);BOOL publish=now!=gStatAt&&now-gStatAt>=3;uint64_t packed=0;
 if(publish){gStatAt=now;for(int k=0;k<5;k++)packed|=(gCnt[k]&0xFFF)<<(12*k);if(!gStatTokenOK){gStatTokenOK=1;if(notify_register_check(MBX_DNS_STATS_KEY,&gStatToken)!=NOTIFY_STATUS_OK)gStatToken=-1;}}
 pthread_mutex_unlock(&gLock);
 if(publish&&gStatToken>=0){notify_set_state(gStatToken,packed);notify_post(MBX_DNS_STATS_KEY);}
}
// Sends one lookup to Net Guard as notification frames (the lookup service cannot write any shared file). Notification tokens are made once per slot.
static int gWireTokens[MBX_DNS_SLOTS];static int gWireNext;static uint8_t gWireID;static pthread_mutex_t gWireLock=PTHREAD_MUTEX_INITIALIZER;static BOOL gWireInit;
static BOOL WireSend(pid_t pid,const char *host){
 uint64_t frames[15];BOOL ok=YES;
 pthread_mutex_lock(&gWireLock);
 if(!gWireInit){gWireInit=YES;for(int i=0;i<MBX_DNS_SLOTS;i++)gWireTokens[i]=-1;}
 int n=MBXDNSWireEncode(gWireID++,(uint32_t)pid,host,frames);
 if(n==0)ok=NO;
 for(int f=0;f<n;f++){
  int slot=gWireNext;gWireNext=(gWireNext+1)%MBX_DNS_SLOTS;char key[48];MBXDNSWireKey(slot,key,sizeof key);
  if(gWireTokens[slot]<0&&notify_register_check(key,&gWireTokens[slot])!=NOTIFY_STATUS_OK){gWireTokens[slot]=-1;ok=NO;continue;}
  notify_set_state(gWireTokens[slot],frames[f]);notify_post(key);
 }
 pthread_mutex_unlock(&gWireLock);return ok;
}
static BOOL WatchOff(void){
 time_t now=time(NULL);
 if(now!=gOffChecked&&now-gOffChecked>=5){struct stat st;gOff=stat(MBX_DNS_OFF,&st)==0;gOffChecked=now;}
 return gOff;
}
static BOOL AppendLine(const char *path,const char *line,size_t length,off_t cap){
 int fd=open(path,O_WRONLY|O_APPEND|O_CREAT,0666);if(fd<0)return NO;BOOL ok=NO;
 struct stat st;if(fstat(fd,&st)==0&&st.st_size<cap){fchmod(fd,0666);ok=write(fd,line,length)==(ssize_t)length;}else ok=YES; // a full log is not a failure
 close(fd);return ok;
}
// The same app asking for the same name again within five seconds is noted once.
static BOOL Repeated(pid_t pid,const char *host){
 char key[320];snprintf(key,sizeof key,"%d %s",(int)pid,host);time_t now=time(NULL);BOOL hit=NO;
 pthread_mutex_lock(&gLock);
 for(int i=0;i<64;i++)if(gRecent[i].key[0]&&!strcmp(gRecent[i].key,key)&&now-gRecent[i].at<5){hit=YES;break;}
 if(!hit){snprintf(gRecent[gRecentNext].key,sizeof gRecent[0].key,"%s",key);gRecent[gRecentNext].at=now;gRecentNext=(gRecentNext+1)%64;}
 pthread_mutex_unlock(&gLock);return hit;
}
static BOOL ValidName(const char *host){
 size_t n=strlen(host);if(n<3||n>253)return NO;
 for(size_t i=0;i<n;i++){char c=host[i];if(!((c>='a'&&c<='z')||(c>='A'&&c<='Z')||(c>='0'&&c<='9')||c=='.'||c=='-'||c=='_'))return NO;}
 return YES;
}
static void NoteShape(xpc_object_t event){
 if(gShapesSeen>=12)return;
 char line[400];__block size_t blockUsed=(size_t)snprintf(line,sizeof line,"keys:");__block char *buf=line;
 xpc_dictionary_apply(event,^bool(const char *key,xpc_object_t value){(void)value;if(blockUsed<sizeof line-40)blockUsed+=snprintf(buf+blockUsed,sizeof line-blockUsed," %.30s",key);return true;});
 const char *cmd=xpc_dictionary_get_string(event,"command");
 if(cmd)blockUsed+=snprintf(buf+blockUsed,sizeof line-blockUsed," command=%.30s",cmd);
 if(blockUsed<sizeof line-2){line[blockUsed++]='\n';}
 gShapesSeen++;AppendLine(MBX_DNS_SHAPES,line,blockUsed,4096);
}
static void Observe(xpc_connection_t connection,xpc_object_t event){
 if(!event||xpc_get_type(event)!=XPC_TYPE_DICTIONARY||WatchOff())return;
 Bump(0);
 const char *command=xpc_dictionary_get_string(event,"command");
 if(command&&!strcmp(command,"getaddrinfo"))Bump(1);
 if(!command||strcmp(command,"getaddrinfo")){
  if(command==NULL||strlen(command)<24)NoteShape(event); // a layout this build does not know: key names only
  return;
 }
 xpc_object_t params=xpc_dictionary_get_value(event,"params");
 if(!params||xpc_get_type(params)!=XPC_TYPE_DICTIONARY){Bump(3);NoteShape(event);return;}
 const char *host=xpc_dictionary_get_string(params,"hostname");
 if(!host||!ValidName(host)){Bump(3);NoteShape(params);return;}
 size_t n=strlen(host);if(n>=6&&!strcasecmp(host+n-6,".local"))return;
 pid_t pid=PeerPID(connection);if(pid<=0||pid==getpid())return;
 if(Repeated(pid,host))return;
 Bump(2);
 if(!WireSend(pid,host))Bump(4); // a name longer than the wire allows, or notifications refused: counted as a failed delivery
}

%hookf(void,xpc_connection_set_event_handler,xpc_connection_t connection,xpc_handler_t handler){
 if(!connection||!handler){%orig(connection,handler);return;}
 xpc_handler_t wrapped=^(xpc_object_t event){
  @try{Observe(connection,event);}@catch(NSException *e){(void)e;}
  handler(event);
 };
 %orig(connection,wrapped);
}

%ctor{
 // Crash-loop guard: more than three starts inside a minute and this companion stays out of the lookup service.
 time_t now=time(NULL);long starts[8]={0};int count=0;
 FILE *f=fopen(MBX_DNS_STARTS,"r");
 if(f){long t;while(count<8&&fscanf(f,"%ld",&t)==1)if(now-t<60)starts[count++]=t;fclose(f);}
 if(count>3)return;
 f=fopen(MBX_DNS_STARTS,"w");
 if(f){for(int i=0;i<count;i++)fprintf(f,"%ld\n",starts[i]);fprintf(f,"%ld\n",(long)now);fclose(f);chmod(MBX_DNS_STARTS,0666);}
 f=fopen(MBX_DNS_HELLO,"w");if(f){fprintf(f,"%ld %d\n",(long)now,(int)getpid());fclose(f);chmod(MBX_DNS_HELLO,0666);}
 %init;
}
