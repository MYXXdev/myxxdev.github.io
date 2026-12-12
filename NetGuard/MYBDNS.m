#import "MYBDNS.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <sys/stat.h>
#import "../Shared/MYBDNSWatch.h"
#import "../Shared/MYBActivityLog.h"
#import "../Shared/MYBDNSServer.h"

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
 }else out=@{@"name":path.lastPathComponent.length?path.lastPathComponent:@"Unknown app",@"id":@""};
 if(gAppCache.count>300)[gAppCache removeAllObjects];
 gAppCache[path]=out;return out;
}
static void WriteDNSStatus(NSString *state,BOOL hello,BOOL shapes){
 NSDictionary *d=@{@"State":state,@"Lookups":@(gLookups),@"Last":@(gLastLookup),@"Hello":@(hello),@"Shapes":@(shapes),@"Time":@(NSDate.date.timeIntervalSince1970)};
 NSString *path=MYBDNSStatusFile();[NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
 if([d writeToFile:path atomically:YES])chmod(path.fileSystemRepresentation,0644);
}
void MYBDNSPoll(void(^log)(NSString *line)){
 struct stat st;BOOL hello=stat(MYB_DNS_HELLO,&st)==0,shapes=stat(MYB_DNS_SHAPES,&st)==0;
 double now=NSDate.date.timeIntervalSince1970;
 if(!MYBDNSWatchOn()){unlink(MYB_DNS_LOG);WriteDNSStatus(@"off",hello,shapes);return;}
 NSString *reading=@MYB_DNS_LOG ".read";unlink(reading.fileSystemRepresentation);
 if(stat(MYB_DNS_LOG,&st)!=0||st.st_size==0||rename(MYB_DNS_LOG,reading.fileSystemRepresentation)!=0){
  WriteDNSStatus(!hello?@"no-hook":(gLookups?@"watching":(shapes?@"unknown-layout":@"quiet")),hello,shapes);return;
 }
 NSString *text=[NSString stringWithContentsOfFile:reading encoding:NSUTF8StringEncoding error:NULL];unlink(reading.fileSystemRepresentation);
 if(!text.length)return;
 if(!gSeenAt)gSeenAt=[NSMutableDictionary dictionary];
 NSMutableDictionary *counts=[NSMutableDictionary dictionary],*ids=[NSMutableDictionary dictionary];NSUInteger lines=0;
 for(NSString *line in [text componentsSeparatedByString:@"\n"]){
  if(++lines>20000)break;
  NSArray *f=[line componentsSeparatedByString:@"\t"];if(f.count<3)continue;
  NSString *host=MYBActivityHost(f[2]);if(!host||[host hasSuffix:@".arpa"]||[host hasSuffix:@".local"])continue;
  NSDictionary *app=AppForPath(f.count>3?f[3]:@"");NSString *name=app[@"name"];
  // The same app asking for the same name is counted once a minute, so a chatty app does not flood the list.
  NSString *key=[NSString stringWithFormat:@"%@|%@",host,name];double when=[f[0] doubleValue]?:now;
  if(when-[gSeenAt[key] doubleValue]<60&&gSeenAt[key])continue;
  gSeenAt[key]=@(when);gLookups++;gLastLookup=when;
  NSMutableDictionary *entry=[counts[host] mutableCopy]?:[@{@"b":@0,@"a":@0,@"apps":@{}} mutableCopy];
  NSMutableDictionary *apps=[entry[@"apps"] mutableCopy];NSDictionary *old=apps[name];
  apps[name]=@{@"b":@0,@"a":@([old[@"a"] integerValue]+1)};entry[@"apps"]=apps;entry[@"a"]=@([entry[@"a"] integerValue]+1);counts[host]=entry;
  if([app[@"id"] length])ids[name]=app[@"id"];
 }
 if(gSeenAt.count>5000)[gSeenAt removeAllObjects];
 if(counts.count){MYBActivityMerge(MYBActivityFile(),counts,ids,now);log([NSString stringWithFormat:@"dns watch: %lu names added to Activity",(unsigned long)counts.count]);}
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
 NSString *path=MYBDNSServerStatusFile();[NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
 if([d writeToFile:path atomically:YES])chmod(path.fileSystemRepresentation,0644);
}
static NSString *ErrorText(NSError *e){return e?[NSString stringWithFormat:@"%@ %ld: %@",e.domain,(long)e.code,e.localizedDescription]:@"";}
void MYBDNSServerApply(void(^log)(NSString *line)){
 NSDictionary *request=[NSDictionary dictionaryWithContentsOfFile:MYBDNSServerRequestFile()];if(![request isKindOfClass:NSDictionary.class])return;
 [NSFileManager.defaultManager removeItemAtPath:MYBDNSServerRequestFile() error:NULL];
 BOOL turnOff=[request[@"Action"] isEqual:@"off"];NSString *provider=[request[@"Provider"] isKindOfClass:NSString.class]?request[@"Provider"]:@"";
 NSURL *url=[request[@"URL"] isKindOfClass:NSString.class]?[NSURL URLWithString:request[@"URL"]]:nil;NSArray *addresses=[request[@"Addresses"] isKindOfClass:NSArray.class]?request[@"Addresses"]:@[];
 dlopen("/System/Library/Frameworks/NetworkExtension.framework/NetworkExtension",RTLD_NOW);
 Class managerClass=NSClassFromString(@"NEDNSSettingsManager"),httpsClass=NSClassFromString(@"NEDNSOverHTTPSSettings");
 DumpAPI(managerClass,@"NEDNSSettingsManager",log);DumpAPI(httpsClass,@"NEDNSOverHTTPSSettings",log);DumpAPI(NSClassFromString(@"NEConfigurationManager"),@"NEConfigurationManager",log);
 if(!managerClass||!httpsClass){WriteDNSServerStatus(@"unsupported",provider,@"This iOS does not have the system's DNS settings service.");return;}
 if(!turnOff&&(![url.scheme isEqual:@"https"]||!url.host.length||!addresses.count)){WriteDNSServerStatus(@"error",provider,@"The server details were not valid.");return;}
 id manager=((id(*)(id,SEL))objc_msgSend)(managerClass,NSSelectorFromString(@"sharedManager"));
 if(!manager){WriteDNSServerStatus(@"error",provider,@"The system did not give a DNS settings manager (permission).");return;}
 WriteDNSServerStatus(@"working",provider,@"");
 dispatch_semaphore_t done=dispatch_semaphore_create(0);__block NSString *state=@"error",*detail=@"The system did not answer.";
 SEL load=NSSelectorFromString(@"loadFromPreferencesWithCompletionHandler:"),save=NSSelectorFromString(@"saveToPreferencesWithCompletionHandler:"),remove=NSSelectorFromString(@"removeFromPreferencesWithCompletionHandler:");
 if(![manager respondsToSelector:load]||![manager respondsToSelector:save]){WriteDNSServerStatus(@"unsupported",provider,@"The system's DNS settings calls are different on this iOS.");return;}
 ((void(*)(id,SEL,void(^)(NSError *)))objc_msgSend)(manager,load,^(NSError *loadError){
  if(loadError){state=@"error";detail=ErrorText(loadError);dispatch_semaphore_signal(done);return;}
  if(turnOff){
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
    BOOL enabled=NO;SEL isEnabled=NSSelectorFromString(@"isEnabled");if([manager respondsToSelector:isEnabled])enabled=((BOOL(*)(id,SEL))objc_msgSend)(manager,isEnabled);
    // Where the system offers a way to switch it on from here, use it; otherwise it has to be switched on once in Settings.
    if(!enabled&&[manager respondsToSelector:NSSelectorFromString(@"setEnabled:")]){((void(*)(id,SEL,BOOL))objc_msgSend)(manager,NSSelectorFromString(@"setEnabled:"),YES);}
    state=enabled?@"enabled":@"saved";detail=@"";
   }
   dispatch_semaphore_signal(done);
  });
 });
 if(dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,20*NSEC_PER_SEC))!=0){state=@"error";detail=@"The system did not answer in time.";}
 log([NSString stringWithFormat:@"dns server %@: %@ %@",provider,state,detail]);
 WriteDNSServerStatus(state,provider,detail);
}
