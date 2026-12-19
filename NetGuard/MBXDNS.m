#import "MBXDNS.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <arpa/inet.h>
#import <math.h>
#import <time.h>
#import <sys/stat.h>
#import <sys/wait.h>
#import <unistd.h>
#import <spawn.h>
#import <notify.h>
extern char **environ;
extern int proc_pidpath(int pid,void *buffer,uint32_t buffersize);
#import "../Shared/MBXDNSWatch.h"
#import "../Shared/MBXDNSWire.h"
#import "../Shared/MBXActivityLog.h"
#import "../Shared/MBXDNSServer.h"

// ---- lookups -> Activity ------------------------------------------------------------------------------------------------------------------
static NSMutableDictionary<NSString *,NSDictionary *> *gAppCache; // program path -> @{name,id}
static NSMutableDictionary<NSString *,NSNumber *> *gSeenAt;       // "name|app" -> last time counted
static NSUInteger gLookups;static double gLastLookup;

static NSDictionary *AppForPath(NSString *path){
 if(!path.length)return @{@"name":@"Unknown app",@"id":@""};
 if(!gAppCache)gAppCache=[NSMutableDictionary dictionary];
 NSDictionary *hit=gAppCache[path];if(hit)return hit;
 NSRange r=[path rangeOfString:@".app/"];NSDictionary *out=nil;
 if(r.location!=NSNotFound){
  NSString *bundle=[path substringToIndex:r.location+4];NSDictionary *info=[NSDictionary dictionaryWithContentsOfFile:[bundle stringByAppendingPathComponent:@"Info.plist"]];
  NSString *bid=[info[@"CFBundleIdentifier"] isKindOfClass:NSString.class]?info[@"CFBundleIdentifier"]:@"";
  NSString *name=[info[@"CFBundleDisplayName"] isKindOfClass:NSString.class]?info[@"CFBundleDisplayName"]:([info[@"CFBundleName"] isKindOfClass:NSString.class]?info[@"CFBundleName"]:bundle.lastPathComponent.stringByDeletingPathExtension);
  out=@{@"name":name,@"id":bid};
 }else out=@{@"name":path.lastPathComponent.length?[@"Process: " stringByAppendingString:path.lastPathComponent]:@"Unknown app",@"id":@""}; // a system process asked: shown as that process, the app behind it is not known
 if(gAppCache.count>300)[gAppCache removeAllObjects];
 gAppCache[path]=out;return out;
}
// The hook publishes five 12-bit counters in one Darwin notification state (no file access needed): messages, getaddrinfo lookups, accepted names,
// rejected names or parameters, failed writes. Not published yet (nothing counted, or the hook has not loaded) reads as all zeros.
static NSDictionary *ReadHookCounters(void){
 static int token=-1;if(token<0&&notify_register_check("one.myxxdev.mybloxx.dnswatch.stats",&token)!=NOTIFY_STATUS_OK){token=-1;return @{@"Messages":@0,@"Lookups":@0,@"Accepted":@0,@"Rejected":@0,@"WriteFailed":@0};}
 uint64_t v=0;notify_get_state(token,&v);
 return @{@"Messages":@(v&0xFFF),@"Lookups":@((v>>12)&0xFFF),@"Accepted":@((v>>24)&0xFFF),@"Rejected":@((v>>36)&0xFFF),@"WriteFailed":@((v>>48)&0xFFF)};
}
static void WriteDNSStatus(NSString *state,BOOL hello,BOOL shapes){
 NSMutableDictionary *d=[@{@"State":state,@"Counters":ReadHookCounters(),@"Lookups":@(gLookups),@"Last":@(gLastLookup),@"Hello":@(hello),@"Shapes":@(shapes),@"Time":@(NSDate.date.timeIntervalSince1970)} mutableCopy];
 NSString *path=MBXDNSStatusFile();[NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
 if([d writeToFile:path atomically:YES])chmod(path.fileSystemRepresentation,0644);
}

// The companion lives inside the lookup service, so the service has to be restarted once after install. The installer does that; if the companion still
// has not reported in (the service name differs by iOS version), Net Guard does it again, at most once every ten minutes, and logs what it did.
static double gLastKick;static int gKicks;
static void KickLookupService(void(^log)(NSString *line)){
 double now=NSDate.date.timeIntervalSince1970;if(gKicks>=3||now-gLastKick<600)return;gLastKick=now;gKicks++;
 const char *labels[]={"system/com.apple.mDNSResponder.reloaded","system/com.apple.mDNSResponder"};
 for(int i=0;i<2;i++){
  pid_t pid=0;char *argv[]={(char *)"launchctl",(char *)"kickstart",(char *)"-k",(char *)labels[i],NULL};int status=0;
  int rc=posix_spawn(&pid,"/bin/launchctl",NULL,NULL,argv,environ);if(rc==0&&pid>0)waitpid(pid,&status,0);
  log([NSString stringWithFormat:@"dns watch: restart %s -> %d/%d",labels[i],rc,WIFEXITED(status)?WEXITSTATUS(status):-1]);
  if(rc==0&&WIFEXITED(status)&&WEXITSTATUS(status)==0)break;
 }
}
// ---- lookups arrive as notification frames (see Shared/MBXDNSWire.h) ----------------------------------------------------------------------
// A system helper (WebKit's network process, for example) asks on behalf of an app. The system records which app is responsible for it, so ask for that.
// Not every iOS version exports the call, so it is looked up by name; when it is missing or gives nothing, the helper is shown as a process, as before.
static pid_t ResponsiblePid(pid_t pid){
 typedef pid_t(*Fn)(pid_t);static Fn fn;static BOOL tried;
 if(!tried){tried=YES;fn=(Fn)dlsym(RTLD_DEFAULT,"responsibility_get_pid_responsible_for_pid");}
 pid_t r=fn?fn(pid):0;if(r>1&&r!=pid)return r;
 return 0;
}
static NSMutableArray<NSString *> *gWirePending;static NSLock *gWireLock;static BOOL gWireStarted;static MBXDNSWireState gWireState;
static void WireStart(void){
 if(gWireStarted)return;gWireStarted=YES;gWirePending=[NSMutableArray array];gWireLock=[NSLock new];
 dispatch_queue_t q=dispatch_queue_create("one.myxxdev.netguard.dnswire",DISPATCH_QUEUE_SERIAL);
 for(int slot=0;slot<MBX_DNS_SLOTS;slot++){
  char key[48];MBXDNSWireKey(slot,key,sizeof key);int token=0;
  notify_register_dispatch(key,&token,q,^(int t){
   uint64_t v=0;if(notify_get_state(t,&v)!=NOTIFY_STATUS_OK||!v)return;
   uint32_t pid=0;char host[96];
   if(!MBXDNSWireDecode(&gWireState,v,NSDate.date.timeIntervalSince1970,&pid,host))return;
   char path[4096]={0};if(pid==0||proc_pidpath((int)pid,path,sizeof path)<=0)path[0]=0; // the asking process, read now while it is still running
   if(pid&&!strstr(path,".app/")){pid_t owner=ResponsiblePid((pid_t)pid);char op[4096]={0};if(owner>0&&proc_pidpath((int)owner,op,sizeof op)>0&&strstr(op,".app/"))memcpy(path,op,sizeof path);} // the app behind a helper, when the system knows it
   NSString *line=[NSString stringWithFormat:@"%.0f\t%u\t%s\t%s\n",NSDate.date.timeIntervalSince1970,pid,host,path];
   [gWireLock lock];if(gWirePending.count<4000)[gWirePending addObject:line];[gWireLock unlock];
  });
 }
}
void MBXDNSPoll(void(^log)(NSString *line)){
 unlink(MBX_DNS_OFF);   // the watch is always on now; a switch-off file left by an older build is removed
 WireStart();
 struct stat st;BOOL shapes=stat(MBX_DNS_SHAPES,&st)==0;
 NSDictionary *counters=ReadHookCounters();
 BOOL hello=stat(MBX_DNS_HELLO,&st)==0||[counters[@"Messages"] integerValue]>0; // the hook cannot write its hello file from inside the lookup service, so its counters prove it is loaded
 double now=NSDate.date.timeIntervalSince1970;
 if(!MBXDNSWatchOn()){unlink(MBX_DNS_LOG);[gWireLock lock];[gWirePending removeAllObjects];[gWireLock unlock];WriteDNSStatus(@"off",hello,shapes);return;}
 if(!hello&&access(MBXRuleFile(@"Library/MobileSubstrate/DynamicLibraries/MBXDNSHook.dylib").fileSystemRepresentation,F_OK)==0)KickLookupService(log);
 NSMutableString *all=[NSMutableString string];
 NSString *reading=@MBX_DNS_LOG ".read";unlink(reading.fileSystemRepresentation);
 if(stat(MBX_DNS_LOG,&st)==0&&st.st_size>0&&rename(MBX_DNS_LOG,reading.fileSystemRepresentation)==0){NSString *f=[NSString stringWithContentsOfFile:reading encoding:NSUTF8StringEncoding error:NULL];unlink(reading.fileSystemRepresentation);if(f)[all appendString:f];}
 [gWireLock lock];for(NSString *l in gWirePending)[all appendString:l];[gWirePending removeAllObjects];[gWireLock unlock];
 if(!all.length){WriteDNSStatus(!hello?@"no-hook":(gLookups?@"watching":(shapes?@"unknown-layout":@"quiet")),hello,shapes);return;}
 NSString *text=all;
 if(!text.length)return;
 if(!gSeenAt)gSeenAt=[NSMutableDictionary dictionary];
 NSMutableDictionary *counts=[NSMutableDictionary dictionary],*ids=[NSMutableDictionary dictionary];NSUInteger lines=0;
 for(NSString *line in [text componentsSeparatedByString:@"\n"]){
  if(++lines>20000)break;
  NSArray *f=[line componentsSeparatedByString:@"\t"];if(f.count<3)continue;
  NSString *host=MBXActivityHost(f[2]);if(!host||[host hasSuffix:@".arpa"]||[host hasSuffix:@".local"])continue;
  NSDictionary *app=AppForPath(f.count>3?f[3]:@"");NSString *name=app[@"name"];
  // The same app asking for the same name is counted once a minute, so a chatty app does not flood the list.
  NSString *key=[NSString stringWithFormat:@"%@|%@",host,name];double when=[f[0] doubleValue]?:now;
  if(when-[gSeenAt[key] doubleValue]<60&&gSeenAt[key])continue;
  gSeenAt[key]=@(when);gLookups++;gLastLookup=when;
  NSMutableDictionary *entry=[counts[host] mutableCopy]?:[@{@"b":@0,@"a":@0,@"l":@0,@"apps":@{}} mutableCopy];
  NSMutableDictionary *apps=[entry[@"apps"] mutableCopy];NSDictionary *old=apps[name];
  // A passive lookup is "Looked up", never "Allowed": only a real MYbloXX decision counts as allowed.
  apps[name]=@{@"b":@0,@"a":@0,@"l":@([old[@"l"] integerValue]+1)};entry[@"apps"]=apps;entry[@"l"]=@([entry[@"l"] integerValue]+1);counts[host]=entry;
  if([app[@"id"] length])ids[name]=app[@"id"];
 }
 if(gSeenAt.count>5000)[gSeenAt removeAllObjects];
 if(counts.count){MBXActivityMerge(MBXActivityFile(),counts,ids,now);log([NSString stringWithFormat:@"dns watch: %lu names added to Activity",(unsigned long)counts.count]);}
 WriteDNSStatus(@"watching",hello,shapes);
}

// ---- encrypted DNS server, no profile -----------------------------------------------------------------------------------------------------
static void DumpAPI(Class cls,NSString *label,void(^log)(NSString *)){
 if(!cls){log([NSString stringWithFormat:@"API %@: class missing",label]);return;}
 NSMutableString *line=[NSMutableString stringWithFormat:@"API %@:",label];unsigned count=0;
 Method *m=class_copyMethodList(object_getClass(cls),&count);for(unsigned i=0;i<count&&i<50;i++)[line appendFormat:@" +%s",sel_getName(method_getName(m[i]))];free(m);
 m=class_copyMethodList(cls,&count);for(unsigned i=0;i<count&&i<80;i++)[line appendFormat:@" -%s",sel_getName(method_getName(m[i]))];free(m);
 log(line);
}
static void WriteDNSServerStatus(NSString *state,NSString *provider,NSString *detail){
 NSDictionary *d=@{@"State":state,@"Provider":provider?:@"",@"Detail":detail?:@"",@"Time":@(NSDate.date.timeIntervalSince1970)};
 NSString *path=MBXDNSServerStatusFile();[NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
 if([d writeToFile:path atomically:YES])chmod(path.fileSystemRepresentation,0644);
}
static NSString *ErrorText(NSError *e){return e?[NSString stringWithFormat:@"%@ %ld: %@",e.domain,(long)e.code,e.localizedDescription]:@"";}

// ---- switching the saved setting on without a visit to Settings ---------------------------------------------------------------------------
// iOS keeps a saved DNS setting switched off until it is chosen in Settings. These are the ways the system itself offers to switch it on from here;
// each is tried only if the call exists, and the real answer is read back afterwards, so a "saved" result is never reported as "enabled".
static BOOL CallBool(id obj,NSString *sel){SEL s=NSSelectorFromString(sel);return [obj respondsToSelector:s]&&((BOOL(*)(id,SEL))objc_msgSend)(obj,s);}
static BOOL SetBool(id obj,NSString *sel,BOOL v){SEL s=NSSelectorFromString(sel);if(![obj respondsToSelector:s])return NO;((void(*)(id,SEL,BOOL))objc_msgSend)(obj,s,v);return YES;}
static id Get(id obj,NSString *key){@try{return [obj valueForKey:key];}@catch(__unused id e){return nil;}}
static BOOL ReloadEnabled(id manager){
 dispatch_semaphore_t d=dispatch_semaphore_create(0);SEL load=NSSelectorFromString(@"loadFromPreferencesWithCompletionHandler:");
 ((void(*)(id,SEL,void(^)(NSError *)))objc_msgSend)(manager,load,^(__unused NSError *e){dispatch_semaphore_signal(d);});
 dispatch_semaphore_wait(d,dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_SEC));
 return CallBool(manager,@"isEnabled");
}
static BOOL EnableSaved(id manager,void(^log)(NSString *)){
 if(ReloadEnabled(manager))return YES;
 SEL save=NSSelectorFromString(@"saveToPreferencesWithCompletionHandler:");
 // 1. The manager's own switch, then the switch on its settings object, saved again.
 BOOL touched=SetBool(manager,@"setEnabled:",YES);
 id settings=Get(manager,@"dnsSettings");if(settings)touched=SetBool(settings,@"setEnabled:",YES)||touched;
 id configuration=Get(manager,@"configuration");id inner=configuration?Get(configuration,@"dnsSettings"):nil;if(inner)touched=SetBool(inner,@"setEnabled:",YES)||touched;
 log([NSString stringWithFormat:@"dns enable: manager switch %@",touched?@"set":@"missing"]);
 if(touched){
  dispatch_semaphore_t d=dispatch_semaphore_create(0);
  ((void(*)(id,SEL,void(^)(NSError *)))objc_msgSend)(manager,save,^(NSError *e){if(e)log([@"dns enable: re-save " stringByAppendingString:ErrorText(e)]);dispatch_semaphore_signal(d);});
  dispatch_semaphore_wait(d,dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_SEC));
  if(ReloadEnabled(manager))return YES;
 }
 // 2. The system's configuration store: find our DNS configuration, mark it enabled and save it.
 Class cm=NSClassFromString(@"NEConfigurationManager");id shared=cm&&[cm respondsToSelector:NSSelectorFromString(@"sharedManager")]?((id(*)(id,SEL))objc_msgSend)(cm,NSSelectorFromString(@"sharedManager")):nil;
 SEL loadAll=NSSelectorFromString(@"loadConfigurationsWithCompletionQueue:handler:"),saveOne=NSSelectorFromString(@"saveConfiguration:withCompletionQueue:handler:");
 if(shared&&[shared respondsToSelector:loadAll]&&[shared respondsToSelector:saveOne]){
  dispatch_queue_t q=dispatch_queue_create("one.myxxdev.netguard.dnsenable",DISPATCH_QUEUE_SERIAL);dispatch_semaphore_t d=dispatch_semaphore_create(0);__block NSInteger changed=0;
  ((void(*)(id,SEL,dispatch_queue_t,void(^)(NSArray *,NSError *)))objc_msgSend)(shared,loadAll,q,^(NSArray *all,NSError *e){
   if(e)log([@"dns enable: load " stringByAppendingString:ErrorText(e)]);
   for(id cfg in all){
    id dns=Get(cfg,@"dnsSettings");if(!dns)continue;
    NSString *name=[Get(cfg,@"name") description]?:@"";if(![name containsString:@"MYbloXX"])continue;
    SetBool(dns,@"setEnabled:",YES);SetBool(cfg,@"setEnabled:",YES);changed++;
    ((void(*)(id,SEL,id,dispatch_queue_t,void(^)(NSError *)))objc_msgSend)(shared,saveOne,cfg,q,^(NSError *se){if(se)log([@"dns enable: save " stringByAppendingString:ErrorText(se)]);});
   }
   dispatch_semaphore_signal(d);
  });
  dispatch_semaphore_wait(d,dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_SEC));
  log([NSString stringWithFormat:@"dns enable: configuration store changed %ld",(long)changed]);
  if(changed){usleep(600000);if(ReloadEnabled(manager))return YES;}
 }
 return NO;
}
// iOS lists a saved DNS setting with the icon of the app that owns it. Ours is saved by a background service with no icon, so it shows a blank square.
// Name the MYbloXX® One. app that carries the shield as the owner, when the system lets the setting say so. Every call is checked first; nothing here can fail the DNS change.
static void BrandDNSConfiguration(void(^log)(NSString *)){
 Class cm=NSClassFromString(@"NEConfigurationManager");id shared=cm&&[cm respondsToSelector:NSSelectorFromString(@"sharedManager")]?((id(*)(id,SEL))objc_msgSend)(cm,NSSelectorFromString(@"sharedManager")):nil;
 SEL loadAll=NSSelectorFromString(@"loadConfigurationsWithCompletionQueue:handler:"),saveOne=NSSelectorFromString(@"saveConfiguration:withCompletionQueue:handler:");
 if(!shared||![shared respondsToSelector:loadAll]||![shared respondsToSelector:saveOne])return;
 dispatch_queue_t q=dispatch_queue_create("one.myxxdev.netguard.dnsbrand",DISPATCH_QUEUE_SERIAL);dispatch_semaphore_t d=dispatch_semaphore_create(0);__block NSInteger changed=0;
 ((void(*)(id,SEL,dispatch_queue_t,void(^)(NSArray *,NSError *)))objc_msgSend)(shared,loadAll,q,^(NSArray *all,NSError *e){
  (void)e;
  for(id cfg in all){
   if(!Get(cfg,@"dnsSettings"))continue;
   NSString *label=[[Get(cfg,@"name") description] length]?[Get(cfg,@"name") description]:[[Get(cfg,@"localizedDescription") description] length]?[Get(cfg,@"localizedDescription") description]:@"";
   if(label.length&&![label containsString:@"MYbloXX"])continue; // a setting owned by something else is never touched
   SEL setApp=NSSelectorFromString(@"setApplication:");if(![cfg respondsToSelector:setApp])continue;
   ((void(*)(id,SEL,id))objc_msgSend)(cfg,setApp,@"one.myxxdev.mybloxx.unlock");changed++;
   SEL setAppName=NSSelectorFromString(@"setApplicationName:");
   if([cfg respondsToSelector:setAppName])((void(*)(id,SEL,id))objc_msgSend)(cfg,setAppName,@"MYbloXX\u00ae One.");
   if(!label.length&&[cfg respondsToSelector:NSSelectorFromString(@"setName:")])((void(*)(id,SEL,id))objc_msgSend)(cfg,NSSelectorFromString(@"setName:"),@"MYbloXX\u00ae One.");
   ((void(*)(id,SEL,id,dispatch_queue_t,void(^)(NSError *)))objc_msgSend)(shared,saveOne,cfg,q,^(NSError *se){if(se)log([@"dns brand: save " stringByAppendingString:ErrorText(se)]);});
  }
  dispatch_semaphore_signal(d);
 });
 dispatch_semaphore_wait(d,dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_SEC));
 log([NSString stringWithFormat:@"dns brand: owner set on %ld",(long)changed]);
}
void MBXDNSServerApply(void(^log)(NSString *line)){
 // The request is only believed when it is a small, fresh, plain file written by the phone's user or root. Anything else is deleted unread.
 struct stat info;const char *requestPath=MBXDNSServerRequestFile().fileSystemRepresentation;
 if(lstat(requestPath,&info)!=0)return;
 BOOL trusted=S_ISREG(info.st_mode)&&(info.st_uid==0||info.st_uid==501)&&info.st_size>0&&info.st_size<=8192&&fabs(difftime(time(NULL),info.st_mtime))<=120;
 NSDictionary *request=trusted?[NSDictionary dictionaryWithContentsOfFile:MBXDNSServerRequestFile()]:nil;
 [NSFileManager.defaultManager removeItemAtPath:MBXDNSServerRequestFile() error:NULL];
 if(![request isKindOfClass:NSDictionary.class])return;
 BOOL turnOff=[request[@"Action"] isEqual:@"off"];NSString *provider=[request[@"Provider"] isKindOfClass:NSString.class]?request[@"Provider"]:@"";
 NSURL *url=[request[@"URL"] isKindOfClass:NSString.class]?[NSURL URLWithString:request[@"URL"]]:nil;NSArray *addresses=[request[@"Addresses"] isKindOfClass:NSArray.class]?request[@"Addresses"]:@[];
 dlopen("/System/Library/Frameworks/NetworkExtension.framework/NetworkExtension",RTLD_NOW);
 Class managerClass=NSClassFromString(@"NEDNSSettingsManager"),httpsClass=NSClassFromString(@"NEDNSOverHTTPSSettings");
 DumpAPI(managerClass,@"NEDNSSettingsManager",log);DumpAPI(httpsClass,@"NEDNSOverHTTPSSettings",log);DumpAPI(NSClassFromString(@"NEConfigurationManager"),@"NEConfigurationManager",log);
 if(!managerClass||!httpsClass){WriteDNSServerStatus(@"unsupported",provider,@"This iOS does not have the system's DNS settings service.");return;}
 BOOL validAddresses=addresses.count>0&&addresses.count<=8;
 for(id address in addresses){struct in_addr v4;struct in6_addr v6;if(![address isKindOfClass:NSString.class]||(!inet_pton(AF_INET,[address UTF8String],&v4)&&!inet_pton(AF_INET6,[address UTF8String],&v6))){validAddresses=NO;break;}}
 if(!turnOff&&(![url.scheme isEqual:@"https"]||!url.host.length||url.host.length>253||url.user||url.password||!validAddresses)){WriteDNSServerStatus(@"error",provider,@"The server details were not valid.");return;}
 id manager=((id(*)(id,SEL))objc_msgSend)(managerClass,NSSelectorFromString(@"sharedManager"));
 if(!manager){WriteDNSServerStatus(@"error",provider,@"The system did not give a DNS settings manager (permission).");return;}
 WriteDNSServerStatus(@"working",provider,@"");
 dispatch_semaphore_t done=dispatch_semaphore_create(0);__block NSString *state=@"error",*detail=@"The system did not answer.";
 SEL load=NSSelectorFromString(@"loadFromPreferencesWithCompletionHandler:"),save=NSSelectorFromString(@"saveToPreferencesWithCompletionHandler:"),remove=NSSelectorFromString(@"removeFromPreferencesWithCompletionHandler:");
 if(![manager respondsToSelector:load]||![manager respondsToSelector:save]){WriteDNSServerStatus(@"unsupported",provider,@"The system's DNS settings calls are different on this iOS.");return;}
 ((void(*)(id,SEL,void(^)(NSError *)))objc_msgSend)(manager,load,^(NSError *loadError){
  if(loadError){state=@"error";detail=ErrorText(loadError);dispatch_semaphore_signal(done);return;}
  if(turnOff){
   // Only a setting this app saved may be removed. One that belongs to a VPN or another service is left alone.
   id current=[manager respondsToSelector:NSSelectorFromString(@"localizedDescription")]?((id(*)(id,SEL))objc_msgSend)(manager,NSSelectorFromString(@"localizedDescription")):nil;
   if([current isKindOfClass:NSString.class]&&[current length]&&![current hasPrefix:@"MYbloXX"]){state=@"off";detail=@"The DNS setting on this iPhone belongs to something else, so it was left as it is.";dispatch_semaphore_signal(done);return;}
   if(![manager respondsToSelector:remove]){state=@"unsupported";detail=@"This iOS cannot remove the setting from here.";dispatch_semaphore_signal(done);return;}
   ((void(*)(id,SEL,void(^)(NSError *)))objc_msgSend)(manager,remove,^(NSError *e){state=e?@"error":@"off";detail=e?ErrorText(e):@"";dispatch_semaphore_signal(done);});return;
  }
  id settings=((id(*)(id,SEL,id))objc_msgSend)([httpsClass alloc],NSSelectorFromString(@"initWithServers:"),addresses);
  if(!settings){state=@"unsupported";detail=@"The system did not accept the server list.";dispatch_semaphore_signal(done);return;}
  ((void(*)(id,SEL,id))objc_msgSend)(settings,NSSelectorFromString(@"setServerURL:"),url);
  ((void(*)(id,SEL,id))objc_msgSend)(manager,NSSelectorFromString(@"setDnsSettings:"),settings);
  if([manager respondsToSelector:NSSelectorFromString(@"setLocalizedDescription:")])((void(*)(id,SEL,id))objc_msgSend)(manager,NSSelectorFromString(@"setLocalizedDescription:"),[@"MYbloXX® One. " stringByAppendingString:provider]);
  ((void(*)(id,SEL,void(^)(NSError *)))objc_msgSend)(manager,save,^(NSError *saveError){
   if(saveError){state=@"error";detail=ErrorText(saveError);}
   else{
    state=@"saved";detail=@"";
   }
   dispatch_semaphore_signal(done);
  });
 });
 if(dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,20*NSEC_PER_SEC))!=0){state=@"error";detail=@"The system did not answer in time.";}
 if([state isEqual:@"saved"]){
  // Saved is not yet on: iOS keeps a saved DNS setting off until it is chosen. Try to switch it on from here, then read the real answer back.
  if(EnableSaved(manager,log)){state=@"enabled";detail=@"";}
  else detail=@"iOS keeps this one switched off until it is chosen once in Settings > General > VPN & Device Management > DNS.";
 }
 if([state isEqual:@"enabled"]||[state isEqual:@"saved"])BrandDNSConfiguration(log);
 log([NSString stringWithFormat:@"dns server %@: %@ %@",provider,state,detail]);
 WriteDNSServerStatus(state,provider,detail);
}
