// MYbloXX® One. DNS watch companion. Loaded only inside the system's lookup service (mDNSResponder). For each name an app asks to look up it notes the app and
// the name, and then lets the lookup go on exactly as before: nothing is held, changed or answered here. If anything about a message looks different from what
// is expected, the message is ignored and the lookup is untouched. See Shared/MYBDNSWatch.h for the files it uses.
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
#define MYB_DNS_LOG "/private/var/tmp/mybloxx-dns.log"
#define MYB_DNS_OFF "/private/var/tmp/mybloxx-dns.off"
#define MYB_DNS_HELLO "/private/var/tmp/mybloxx-dns.hello"
#define MYB_DNS_SHAPES "/private/var/tmp/mybloxx-dns.shapes"
#define MYB_DNS_STARTS "/private/var/tmp/mybloxx-dns.starts"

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

static BOOL WatchOff(void){
 time_t now=time(NULL);
 if(now!=gOffChecked&&now-gOffChecked>=5){struct stat st;gOff=stat(MYB_DNS_OFF,&st)==0;gOffChecked=now;}
 return gOff;
}
static void AppendLine(const char *path,const char *line,size_t length,off_t cap){
 int fd=open(path,O_WRONLY|O_APPEND|O_CREAT,0666);if(fd<0)return;
 struct stat st;if(fstat(fd,&st)==0&&st.st_size<cap){fchmod(fd,0666);(void)write(fd,line,length);}
 close(fd);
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
 gShapesSeen++;AppendLine(MYB_DNS_SHAPES,line,blockUsed,4096);
}
static void Observe(xpc_connection_t connection,xpc_object_t event){
 if(!event||xpc_get_type(event)!=XPC_TYPE_DICTIONARY||WatchOff())return;
 const char *command=xpc_dictionary_get_string(event,"command");
 if(!command||strcmp(command,"getaddrinfo")){
  if(command==NULL||strlen(command)<24)NoteShape(event); // a layout this build does not know: key names only
  return;
 }
 xpc_object_t params=xpc_dictionary_get_value(event,"params");
 if(!params||xpc_get_type(params)!=XPC_TYPE_DICTIONARY)return;
 const char *host=xpc_dictionary_get_string(params,"hostname");
 if(!host||!ValidName(host))return;
 size_t n=strlen(host);if(n>=6&&!strcasecmp(host+n-6,".local"))return;
 pid_t pid=PeerPID(connection);if(pid<=0||pid==getpid())return;
 if(Repeated(pid,host))return;
 char path[PROC_PIDPATHINFO_MAXSIZE]={0};if(proc_pidpath(pid,path,sizeof path)<=0)path[0]=0;
 char line[1024];int length=snprintf(line,sizeof line,"%ld\t%d\t%s\t%s\n",(long)time(NULL),(int)pid,host,path);
 if(length>0&&(size_t)length<sizeof line)AppendLine(MYB_DNS_LOG,line,(size_t)length,1<<20);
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
 FILE *f=fopen(MYB_DNS_STARTS,"r");
 if(f){long t;while(count<8&&fscanf(f,"%ld",&t)==1)if(now-t<60)starts[count++]=t;fclose(f);}
 if(count>3)return;
 f=fopen(MYB_DNS_STARTS,"w");
 if(f){for(int i=0;i<count;i++)fprintf(f,"%ld\n",starts[i]);fprintf(f,"%ld\n",(long)now);fclose(f);chmod(MYB_DNS_STARTS,0666);}
 f=fopen(MYB_DNS_HELLO,"w");if(f){fprintf(f,"%ld %d\n",(long)now,(int)getpid());fclose(f);chmod(MYB_DNS_HELLO,0666);}
 %init;
}
