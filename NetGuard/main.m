// MYbloXX® One. Net Guard. Keeps the apps that are set to Off (Disable Internet) off the network. For each such app it asks iOS's own network policy
// system to drop every connection made for that app, on Wi-Fi and on cellular, including connections made for it by system services.
// Safety: a switch file turns every rule off, a start counter stops a crash loop from repeating, and the phone's own apps are never blocked.
// The log records every rule that was applied or refused, so a rule that did not take effect is visible.
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <notify.h>
#import <stdarg.h>
#import <sys/stat.h>
#import <mach-o/loader.h>
#import <mach-o/fat.h>
#import <libkern/OSByteOrder.h>
#import <CommonCrypto/CommonDigest.h>
#import "../Shared/MYBNetOff.h"
#import "../Shared/MYBNetCounters.h"
#import "../Shared/MYBNetMonitor.h"
#import "MYBMonitor.h"
#import "MYBLan.h"
#import "MYBDNS.h"
#import "../Shared/MYBDNSServer.h"
#import <netdb.h>
#import <sys/socket.h>
#import <netinet/in.h>
#import <arpa/inet.h>

static dispatch_queue_t gQ;
static id gSession;
static NSString *gLastPlan;
static NSDictionary *gUUIDCache; // path|mtime|size -> array of uuid strings

static NSString *DataFile(NSString *name){return MYBRuleFile([@"var/mobile/Library/MYbloXXOne/" stringByAppendingString:name]);}
static void Log(NSString *format,...) NS_FORMAT_FUNCTION(1,2);
static void Log(NSString *format,...){
 va_list args;va_start(args,format);NSString *text=[[NSString alloc] initWithFormat:format arguments:args];va_end(args);
 NSString *line=[NSString stringWithFormat:@"%@ %@\n",[NSDate date],text];NSString *path=DataFile(@"NetGuard.log");
 [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
 NSMutableData *all=[([NSData dataWithContentsOfFile:path]?:NSData.data) mutableCopy];[all appendData:[line dataUsingEncoding:NSUTF8StringEncoding]];
 if(all.length>49152)[all replaceBytesInRange:NSMakeRange(0,all.length-32768) withBytes:NULL length:0];
 [all writeToFile:path atomically:YES];
}
static NSUInteger gServerRules,gServerRefused;
static void WriteStatus(NSString *state,NSUInteger apps,NSUInteger rules,NSUInteger refused){
 NSDictionary *d=@{@"State":state,@"Apps":@(apps),@"Rules":@(rules),@"Refused":@(refused),@"ServerRules":@(gServerRules),@"ServerRefused":@(gServerRefused),@"Time":@(NSDate.date.timeIntervalSince1970)};
 [d writeToFile:DataFile(@"NetGuard.status.plist") atomically:YES];
}

// ---- the apps' executable identities -------------------------------------------------------------------------------------------------------
static void CollectUUIDs(NSData *data,NSMutableOrderedSet *out){
 const uint8_t *base=data.bytes;size_t length=data.length;if(length<8)return;
 uint32_t magic;memcpy(&magic,base,4);
 NSMutableArray *slices=[NSMutableArray array];
 if(magic==FAT_CIGAM||magic==FAT_MAGIC){
  uint32_t count;memcpy(&count,base+4,4);count=OSSwapBigToHostInt32(count);
  for(uint32_t i=0;i<count&&i<8;i++){
   size_t at=8+(size_t)i*20;if(at+20>length)break;
   uint32_t offset;memcpy(&offset,base+at+8,4);offset=OSSwapBigToHostInt32(offset);
   if(offset<length)[slices addObject:@(offset)];
  }
 }else [slices addObject:@0];
 for(NSNumber *slice in slices){
  size_t start=slice.unsignedLongValue;if(start+sizeof(struct mach_header_64)>length)continue;
  struct mach_header_64 header;memcpy(&header,base+start,sizeof header);
  if(header.magic!=MH_MAGIC_64)continue;
  size_t cursor=start+sizeof header;
  for(uint32_t i=0;i<header.ncmds&&i<512;i++){
   if(cursor+sizeof(struct load_command)>length)break;
   struct load_command command;memcpy(&command,base+cursor,sizeof command);
   if(command.cmdsize<sizeof command||cursor+command.cmdsize>length)break;
   if(command.cmd==LC_UUID&&command.cmdsize>=sizeof(struct uuid_command)){
    struct uuid_command uuid;memcpy(&uuid,base+cursor,sizeof uuid);
    NSUUID *value=[[NSUUID alloc] initWithUUIDBytes:uuid.uuid];[out addObject:value.UUIDString];
   }
   cursor+=command.cmdsize;
  }
 }
}
static NSArray<NSString *> *ExecutableUUIDs(NSString *path){
 struct stat st;if(stat(path.fileSystemRepresentation,&st)!=0)return @[];
 NSString *key=[NSString stringWithFormat:@"%@|%ld|%lld",path,(long)st.st_mtime,(long long)st.st_size];
 NSArray *cached=gUUIDCache[key];if(cached)return cached;
 NSData *data=[NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:NULL];if(!data)return @[];
 NSMutableOrderedSet *set=[NSMutableOrderedSet orderedSet];CollectUUIDs(data,set);
 NSMutableDictionary *next=[gUUIDCache mutableCopy]?:[NSMutableDictionary dictionary];next[key]=set.array;gUUIDCache=next;
 return set.array;
}
// Every app on the phone: bundle identifier -> the executable files of the app and of its extensions.
static NSDictionary<NSString *,NSArray<NSString *> *> *ScanApps(void){
 NSFileManager *fm=NSFileManager.defaultManager;NSMutableDictionary *found=[NSMutableDictionary dictionary];
 NSMutableArray *bundles=[NSMutableArray array];
 NSString *user=@"/var/containers/Bundle/Application";
 for(NSString *guid in [fm contentsOfDirectoryAtPath:user error:NULL])for(NSString *name in [fm contentsOfDirectoryAtPath:[user stringByAppendingPathComponent:guid] error:NULL])if([name hasSuffix:@".app"])[bundles addObject:[[user stringByAppendingPathComponent:guid] stringByAppendingPathComponent:name]];
 for(NSString *name in [fm contentsOfDirectoryAtPath:@"/Applications" error:NULL])if([name hasSuffix:@".app"])[bundles addObject:[@"/Applications" stringByAppendingPathComponent:name]];
 for(NSString *app in bundles){
  NSDictionary *info=[NSDictionary dictionaryWithContentsOfFile:[app stringByAppendingPathComponent:@"Info.plist"]];
  NSString *bid=info[@"CFBundleIdentifier"],*exe=info[@"CFBundleExecutable"];
  if(![bid isKindOfClass:NSString.class]||![exe isKindOfClass:NSString.class])continue;
  NSMutableArray *files=[NSMutableArray arrayWithObject:[app stringByAppendingPathComponent:exe]];
  for(NSString *folder in @[@"PlugIns",@"Extensions"]){
   NSString *dir=[app stringByAppendingPathComponent:folder];
   for(NSString *ext in [fm contentsOfDirectoryAtPath:dir error:NULL])if([ext hasSuffix:@".appex"]){
    NSString *extPath=[dir stringByAppendingPathComponent:ext];
    NSDictionary *extInfo=[NSDictionary dictionaryWithContentsOfFile:[extPath stringByAppendingPathComponent:@"Info.plist"]];
    NSString *extExe=extInfo[@"CFBundleExecutable"];if([extExe isKindOfClass:NSString.class])[files addObject:[extPath stringByAppendingPathComponent:extExe]];
   }
  }
  found[bid]=files;
 }
 return found;
}

// ---- the network policy session ---------------------------------------------------------------------------------------------------------
static void DumpOnce(Class cls,NSString *label){
 static NSMutableSet *done;if(!done)done=[NSMutableSet set];if([done containsObject:label])return;[done addObject:label];
 NSMutableString *line=[NSMutableString stringWithFormat:@"API %@:",label];unsigned count=0;
 Method *m=class_copyMethodList(object_getClass(cls),&count);for(unsigned i=0;i<count&&i<60;i++)[line appendFormat:@" +%s",sel_getName(method_getName(m[i]))];free(m);
 m=class_copyMethodList(cls,&count);for(unsigned i=0;i<count&&i<60;i++)[line appendFormat:@" -%s",sel_getName(method_getName(m[i]))];free(m);
 Log(@"%@",line);
}
static BOOL Protected(NSString *bundle){
 static NSSet *set;if(!set)set=[NSSet setWithArray:@[@"com.apple.Preferences",@"com.apple.springboard",@"com.apple.mobilephone",@"com.apple.InCallService",@"com.apple.TelephonyUtilities",@"com.apple.MobileSMS-never"]];
 return [set containsObject:bundle]||[bundle hasPrefix:@"one.myxxdev.mybloxx"];
}
static NSUInteger gRefused;
static NSUInteger RemoveAllRules(void){
 if(!gSession)return 0;
 SEL removeAll=NSSelectorFromString(@"removeAllPolicies"),apply=NSSelectorFromString(@"apply");
 if(![gSession respondsToSelector:removeAll]){DumpOnce([gSession class],@"NEPolicySession");Log(@"cannot remove rules: no removeAllPolicies");return 0;}
 ((void(*)(id,SEL))objc_msgSend)(gSession,removeAll);
 if([gSession respondsToSelector:apply])((BOOL(*)(id,SEL))objc_msgSend)(gSession,apply);
 gLastPlan=nil;return 1;
}

// ---- blocked servers ---------------------------------------------------------------------------------------------------------------------
// The list of servers the person blocked (an address, a range or a host name) becomes drop rules for every app. A host name is looked up and every address
// it has is blocked, and looked up again every fifteen minutes; where the system also offers a rule by name, that rule is added too.
static NSMutableDictionary<NSString *,NSDictionary *> *gResolved; // host -> {t:time, a:[addresses]}
static NSArray<NSString *> *ResolveHost(NSString *host){
 if(!gResolved)gResolved=[NSMutableDictionary dictionary];
 NSDictionary *hit=gResolved[host];double now=NSDate.date.timeIntervalSince1970;
 if(hit&&now-[hit[@"t"] doubleValue]<900)return hit[@"a"];
 __block NSMutableArray *out=[NSMutableArray array];dispatch_semaphore_t done=dispatch_semaphore_create(0);
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
  struct addrinfo hints;memset(&hints,0,sizeof hints);hints.ai_socktype=SOCK_STREAM;struct addrinfo *res=NULL;
  if(getaddrinfo(host.UTF8String,NULL,&hints,&res)==0){
   for(struct addrinfo *p=res;p;p=p->ai_next){
    char buf[INET6_ADDRSTRLEN]={0};
    if(p->ai_family==AF_INET)inet_ntop(AF_INET,&((struct sockaddr_in *)p->ai_addr)->sin_addr,buf,sizeof buf);
    else if(p->ai_family==AF_INET6)inet_ntop(AF_INET6,&((struct sockaddr_in6 *)p->ai_addr)->sin6_addr,buf,sizeof buf);
    if(buf[0]&&![out containsObject:@(buf)])[out addObject:@(buf)];
   }
   freeaddrinfo(res);
  }
  dispatch_semaphore_signal(done);
 });
 if(dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC))!=0){Log(@"looking up %@ took too long: using the last answer",host);return hit?hit[@"a"]:@[];}
 if(!out.count&&hit)return hit[@"a"];
 gResolved[host]=@{@"t":@(now),@"a":[out copy]};return out;
}
// The kind of value the system's address rule takes: 0 = not offered, 1 = text address + prefix, 2 = socket address + prefix.
static int AddressRuleKind(Class conditionClass,SEL sel){
 Method m=class_getClassMethod(conditionClass,sel);if(!m)return 0;
 char *a2=method_copyArgumentType(m,2),*a3=method_copyArgumentType(m,3);int kind=0;
 if(a2&&a3&&a2[0]=='@'&&strchr("CSIQLcsiq",a3[0]))kind=1;
 else if(a2&&a3&&a2[0]=='^'&&strchr("CSIQLcsiq",a3[0]))kind=2;
 free(a2);free(a3);return kind;
}
// Returns the conditions (one array per rule) for the blocked servers.
static NSArray *ServerRules(Class conditionClass,NSUInteger *failed){
 NSArray *servers=MYBServersRead();if(!servers.count)return @[];
 SEL addrSel=NSSelectorFromString(@"remoteAddress:prefix:"),domainSel=NSSelectorFromString(@"domain:");
 int kind=AddressRuleKind(conditionClass,addrSel);
 if(!kind){DumpOnce(conditionClass,@"NEPolicyCondition");Log(@"blocked servers: this iOS has no rule by remote address (%lu servers not applied)",(unsigned long)servers.count);*failed+=servers.count;return @[];}
 BOOL haveDomain=[conditionClass respondsToSelector:domainSel];
 NSMutableArray *rules=[NSMutableArray array];NSMutableOrderedSet *addresses=[NSMutableOrderedSet orderedSet];
 for(NSString *entry in servers){
  int k=0,prefix=0;NSString *clean=MYBServerClean(entry,&k,&prefix);if(!clean){(*failed)++;continue;}
  if(k==1){
   for(NSString *a in ResolveHost(clean))[addresses addObject:a];
   if(haveDomain){id c=((id(*)(id,SEL,id))objc_msgSend)(conditionClass,domainSel,clean);if(c)[rules addObject:@[c]];}
  }else [addresses addObject:clean];
 }
 for(NSString *entry in addresses){
  int k=0,prefix=0;NSString *clean=MYBServerClean(entry,&k,&prefix);if(!clean){(*failed)++;continue;}
  NSString *address=[clean containsString:@"/"]?[clean substringToIndex:[clean rangeOfString:@"/"].location]:clean;
  id c=nil;
  @try{
   if(kind==1)c=((id(*)(id,SEL,id,NSUInteger))objc_msgSend)(conditionClass,addrSel,address,(NSUInteger)prefix);
   else{
    struct sockaddr_storage ss;memset(&ss,0,sizeof ss);
    if(k==4){struct sockaddr_in *s=(struct sockaddr_in *)&ss;s->sin_len=sizeof *s;s->sin_family=AF_INET;inet_pton(AF_INET,address.UTF8String,&s->sin_addr);}
    else{struct sockaddr_in6 *s=(struct sockaddr_in6 *)&ss;s->sin6_len=sizeof *s;s->sin6_family=AF_INET6;inet_pton(AF_INET6,address.UTF8String,&s->sin6_addr);}
    c=((id(*)(id,SEL,void *,NSUInteger))objc_msgSend)(conditionClass,addrSel,&ss,(NSUInteger)prefix);
   }
  }@catch(NSException *e){Log(@"blocked servers: rule for %@ raised %@",entry,e.name);}
  if(c)[rules addObject:@[c]];else (*failed)++;
 }
 return rules;
}
static void Rebuild(void){
 NSString *flag=DataFile(@"NetGuard.off");
 if([NSFileManager.defaultManager fileExistsAtPath:flag]){
  RemoveAllRules();Log(@"emergency switch present: all rules removed, none applied");WriteStatus(@"off-switch",0,0,0);return;
 }
 if(MYBNetPausedRead()){
  RemoveAllRules();Log(@"paused from MYbloXX: all rules removed, none applied");WriteStatus(@"paused",MYBNetOffRead().count,0,0);return;
 }
 Class sessionClass=NSClassFromString(@"NEPolicySession"),policyClass=NSClassFromString(@"NEPolicy"),resultClass=NSClassFromString(@"NEPolicyResult"),conditionClass=NSClassFromString(@"NEPolicyCondition");
 if(!sessionClass||!policyClass||!resultClass||!conditionClass){Log(@"network policy classes missing: session=%d policy=%d result=%d condition=%d",sessionClass!=nil,policyClass!=nil,resultClass!=nil,conditionClass!=nil);WriteStatus(@"unsupported",0,0,0);return;}
 SEL dropSel=NSSelectorFromString(@"drop"),condSel=NSSelectorFromString(@"effectiveApplication:"),initSel=NSSelectorFromString(@"initWithOrder:result:conditions:"),addSel=NSSelectorFromString(@"addPolicy:"),applySel=NSSelectorFromString(@"apply");
 BOOL ok=[resultClass respondsToSelector:dropSel]&&[conditionClass respondsToSelector:condSel]&&[policyClass instancesRespondToSelector:initSel]&&[sessionClass instancesRespondToSelector:addSel];
 if(!ok){DumpOnce(resultClass,@"NEPolicyResult");DumpOnce(conditionClass,@"NEPolicyCondition");DumpOnce(policyClass,@"NEPolicy");DumpOnce(sessionClass,@"NEPolicySession");Log(@"a needed network policy call is missing on this iOS");WriteStatus(@"unsupported",0,0,0);return;}
 if(!gSession){gSession=((id(*)(id,SEL))objc_msgSend)([sessionClass alloc],@selector(init));if(!gSession){Log(@"could not create the policy session (entitlement refused?)");WriteStatus(@"no-session",0,0,0);return;}}
 NSDictionary *apps=ScanApps();NSMutableOrderedSet *uuids=[NSMutableOrderedSet orderedSet];NSMutableArray *offApps=[NSMutableArray array];
 for(NSString *bundle in MYBNetOffRead()){
  if(Protected(bundle)){Log(@"%@ is protected: not blocked",bundle);continue;}
  NSArray *files=apps[bundle];if(!files){Log(@"%@ not installed: no rule",bundle);continue;}
  NSMutableOrderedSet *mine=[NSMutableOrderedSet orderedSet];for(NSString *file in files)[mine addObjectsFromArray:ExecutableUUIDs(file)];
  if(!mine.count){Log(@"%@ has no readable executable identity: no rule",bundle);gRefused++;continue;}
  [offApps addObject:bundle];[uuids unionOrderedSet:mine];
 }
 if(uuids.count>400){Log(@"too many rules (%lu): none applied",(unsigned long)uuids.count);WriteStatus(@"too-many",offApps.count,0,uuids.count);return;}
 NSArray *sorted=[uuids.array sortedArrayUsingSelector:@selector(compare:)];
 NSUInteger serverFailed=0;NSArray *serverRules=ServerRules(conditionClass,&serverFailed);
 NSMutableString *plan=[[sorted componentsJoinedByString:@","] mutableCopy];[plan appendFormat:@"|%lu|%lu|",(unsigned long)serverRules.count,(unsigned long)serverFailed];
 for(NSString *host in gResolved.allKeys)[plan appendFormat:@"%@=%@;",host,[gResolved[host][@"a"] componentsJoinedByString:@","]];
 for(NSString *entry in MYBServersRead())[plan appendFormat:@"%@,",entry];
 unsigned char digest[CC_SHA256_DIGEST_LENGTH];CC_SHA256(plan.UTF8String,(CC_LONG)strlen(plan.UTF8String),digest);
 NSMutableString *hash=[NSMutableString string];for(int i=0;i<CC_SHA256_DIGEST_LENGTH;i++)[hash appendFormat:@"%02x",digest[i]];
 if([hash isEqual:gLastPlan])return;
 RemoveAllRules();
 NSUInteger added=0,failed=0,serverAdded=0;
 for(NSArray *conditions in serverRules){
  id result=((id(*)(id,SEL))objc_msgSend)(resultClass,dropSel);
  id policy=result?((id(*)(id,SEL,uint32_t,id,id))objc_msgSend)([policyClass alloc],initSel,10,result,conditions):nil;
  uint32_t policyID=policy?((uint32_t(*)(id,SEL,id))objc_msgSend)(gSession,addSel,policy):0;
  if(policyID)serverAdded++;else serverFailed++;
 }
 gServerRules=serverAdded;gServerRefused=serverFailed;
 for(NSString *text in sorted){
  NSUUID *uuid=[[NSUUID alloc] initWithUUIDString:text];if(!uuid){failed++;continue;}
  id condition=((id(*)(id,SEL,id))objc_msgSend)(conditionClass,condSel,uuid);
  id result=((id(*)(id,SEL))objc_msgSend)(resultClass,dropSel);
  if(!condition||!result){failed++;continue;}
  id policy=((id(*)(id,SEL,uint32_t,id,id))objc_msgSend)([policyClass alloc],initSel,10,result,@[condition]);
  if(!policy){failed++;continue;}
  uint32_t policyID=((uint32_t(*)(id,SEL,id))objc_msgSend)(gSession,addSel,policy);
  if(policyID)added++;else failed++;
 }
 BOOL applied=(sorted.count+serverAdded)==0?YES:([gSession respondsToSelector:applySel]?((BOOL(*)(id,SEL))objc_msgSend)(gSession,applySel):NO);
 Log(@"apps off: %@ | rules added %lu refused %lu | server rules added %lu refused %lu | applied %d",[offApps componentsJoinedByString:@","],(unsigned long)added,(unsigned long)failed,(unsigned long)serverAdded,(unsigned long)serverFailed,applied);
 if(!applied||failed||serverFailed){DumpOnce(sessionClass,@"NEPolicySession");DumpOnce(policyClass,@"NEPolicy");}
 gLastPlan=(applied&&!failed&&!serverFailed)?hash:nil; // an incomplete plan is tried again at the next change
 WriteStatus(!applied?@"apply-failed":((failed||serverFailed)?@"partial":((sorted.count||serverAdded)?@"enforcing":@"idle")),offApps.count,added,failed);
}


// ---- traffic history ---------------------------------------------------------------------------------------------------------------------
// Every half minute the Wi-Fi (en0) and cellular (pdp_ip*) byte counters are read and the difference is added to the current minute and the current hour.
// Minutes are kept for three hours, hours for 31 days. Only totals are kept: no app, no address, no website. The file is written once a minute.
static NSMutableDictionary<NSString *,NSArray *> *gMinutes,*gHours;
static MYBNetTotals gLastTotals;static BOOL gHaveTotals,gDirty;
static void LoadHistory(void){
 NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:MYBNetHistoryFile()];
 id m=[d isKindOfClass:NSDictionary.class]?d[@"Minutes"]:nil,h=[d isKindOfClass:NSDictionary.class]?d[@"Hours"]:nil;
 gMinutes=[m isKindOfClass:NSDictionary.class]?[m mutableCopy]:[NSMutableDictionary dictionary];
 gHours=[h isKindOfClass:NSDictionary.class]?[h mutableCopy]:[NSMutableDictionary dictionary];
}
static void SaveHistory(void){
 if(!gDirty)return;
 long nowMinute=(long)(NSDate.date.timeIntervalSince1970/60);
 for(NSString *k in gMinutes.allKeys)if(nowMinute-k.longLongValue>180)[gMinutes removeObjectForKey:k];
 for(NSString *k in gHours.allKeys)if(nowMinute/60-k.longLongValue>31*24)[gHours removeObjectForKey:k];
 NSString *path=MYBNetHistoryFile();
 [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
 if([@{@"Minutes":gMinutes,@"Hours":gHours} writeToFile:path atomically:YES]){chmod(path.fileSystemRepresentation,0644);gDirty=NO;}
}
static unsigned long long Delta(unsigned long long now,unsigned long long before){return now>=before?now-before:now;} // a counter that went down was reset
static void AddBucket(NSMutableDictionary *map,long key,unsigned long long d[4]){
 NSString *k=[NSString stringWithFormat:@"%ld",key];NSArray *old=map[k];unsigned long long sum[4]={d[0],d[1],d[2],d[3]};
 if([old isKindOfClass:NSArray.class]&&old.count==4)for(int i=0;i<4;i++)sum[i]+=[old[i] unsignedLongLongValue];
 map[k]=@[@(sum[0]),@(sum[1]),@(sum[2]),@(sum[3])];
}
static void SampleTraffic(void){
 MYBNetTotals now=MYBNetReadTotals();
 if(!now.ok)return;
 if(gHaveTotals){
  unsigned long long d[4]={Delta(now.wifiRx,gLastTotals.wifiRx),Delta(now.wifiTx,gLastTotals.wifiTx),Delta(now.cellRx,gLastTotals.cellRx),Delta(now.cellTx,gLastTotals.cellTx)};
  if(d[0]||d[1]||d[2]||d[3]){long minute=(long)(NSDate.date.timeIntervalSince1970/60);AddBucket(gMinutes,minute,d);AddBucket(gHours,minute/60,d);gDirty=YES;}
 }
 gLastTotals=now;gHaveTotals=YES;
}

// ---- start-up safety and watching ---------------------------------------------------------------------------------------------------------
static BOOL StartAllowed(void){
 NSString *path=DataFile(@"NetGuard.starts");NSMutableArray *starts=[NSMutableArray array];double now=NSDate.date.timeIntervalSince1970;
 for(id v in ([NSArray arrayWithContentsOfFile:path]?:@[]))if([v isKindOfClass:NSNumber.class]&&now-[v doubleValue]<120)[starts addObject:v];
 [starts addObject:@(now)];[starts writeToFile:path atomically:YES];
 return starts.count<=5;
}
static void Schedule(void){dispatch_async(gQ,^{@autoreleasepool{Rebuild();}});}
static time_t FileTime(NSString *path){struct stat st;return stat(path.fileSystemRepresentation,&st)==0?st.st_mtime:0;}
int main(int argc,char **argv){
 @autoreleasepool{
  (void)argc;(void)argv;
  gQ=dispatch_queue_create("one.myxxdev.mybloxx.netguard",DISPATCH_QUEUE_SERIAL);
  if(!StartAllowed()){
   Log(@"restarted too often: no rules are applied for ten minutes");WriteStatus(@"breaker",0,0,0);
   dispatch_after(dispatch_time(DISPATCH_TIME_NOW,600*NSEC_PER_SEC),dispatch_get_main_queue(),^{exit(0);});
   dispatch_main();
  }
  dlopen("/System/Library/Frameworks/NetworkExtension.framework/NetworkExtension",RTLD_NOW);
  Log(@"started");
  { // The folder holds the lists and requests Settings writes, so it belongs to the mobile user.
   NSString *dir=DataFile(@"x").stringByDeletingLastPathComponent;[NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
   chown(dir.fileSystemRepresentation,501,501);chmod(dir.fileSystemRepresentation,0755);
  }
  int token=0;
  notify_register_dispatch(MYB_NETOFF_NOTIFY,&token,gQ,^(int t){(void)t;Rebuild();});
  int tServers=0,tLan=0,tDNS=0;
  notify_register_dispatch(MYB_DNS_SERVER_NOTIFY,&tDNS,gQ,^(int t){(void)t;@autoreleasepool{MYBDNSServerApply(^(NSString *line){Log(@"%@",line);});}});
  notify_register_dispatch(MYB_SERVERS_NOTIFY,&tServers,gQ,^(int t){(void)t;Rebuild();});
  notify_register_dispatch(MYB_LAN_SCAN_NOTIFY,&tLan,gQ,^(int t){(void)t;@autoreleasepool{MYBLanScan(^(NSString *line){Log(@"%@",line);});}});
  int t2=0,t3=0;
  notify_register_dispatch("com.apple.mobile.application_installed",&t2,gQ,^(int t){(void)t;Rebuild();});
  notify_register_dispatch("com.apple.LaunchServices.ApplicationsChanged",&t3,gQ,^(int t){(void)t;Rebuild();});
  Schedule();
  LoadHistory();SampleTraffic();
  MYBMonitorStart(gQ,^(NSString *line){Log(@"%@",line);});
  dispatch_source_t dnsTimer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,gQ);
  dispatch_source_set_timer(dnsTimer,dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_SEC),10*NSEC_PER_SEC,3*NSEC_PER_SEC);
  dispatch_source_set_event_handler(dnsTimer,^{@autoreleasepool{MYBDNSPoll(^(NSString *line){Log(@"%@",line);});}});
  dispatch_resume(dnsTimer);
  dispatch_source_t sampler=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,gQ);
  dispatch_source_set_timer(sampler,dispatch_time(DISPATCH_TIME_NOW,30*NSEC_PER_SEC),30*NSEC_PER_SEC,10*NSEC_PER_SEC);
  static int ticks;
  dispatch_source_set_event_handler(sampler,^{@autoreleasepool{SampleTraffic();if(++ticks%2==0){SaveHistory();MYBMonitorSave();}}});
  dispatch_resume(sampler);
  // A quiet check twice a minute covers a list or switch file that changed without a notification.
  static time_t listTime,flagTime;listTime=FileTime(MYBNetOffFile());flagTime=FileTime(DataFile(@"NetGuard.off"));
  dispatch_source_t timer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,gQ);
  dispatch_source_set_timer(timer,dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC),5*NSEC_PER_SEC,2*NSEC_PER_SEC);
  dispatch_source_set_event_handler(timer,^{@autoreleasepool{
   time_t a=FileTime(MYBNetOffFile()),b=FileTime(DataFile(@"NetGuard.off"));
   if(a!=listTime||b!=flagTime){listTime=a;flagTime=b;Rebuild();}
  }});
  dispatch_resume(timer);
  dispatch_source_t hostTimer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,gQ);
  dispatch_source_set_timer(hostTimer,dispatch_time(DISPATCH_TIME_NOW,900*NSEC_PER_SEC),900*NSEC_PER_SEC,60*NSEC_PER_SEC);
  dispatch_source_set_event_handler(hostTimer,^{@autoreleasepool{Rebuild();}});
  dispatch_resume(hostTimer);
  dispatch_main();
 }
}
