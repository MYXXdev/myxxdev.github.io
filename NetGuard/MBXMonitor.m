#import "MBXMonitor.h"
#import <dlfcn.h>
#import <sys/socket.h>
#import <netinet/in.h>
#import <net/if.h>
#import <sys/stat.h>
#import <ifaddrs.h>
#import <notify.h>
#import "../Shared/MBXNetCounters.h"
#import "../Shared/MBXNetMonitor.h"

// How it works: the NetworkStatistics framework (private, present on iOS) lets a privileged process list every TCP and UDP socket with the app that owns it
// and how many bytes it has moved. Net Guard asks for that list every ten seconds, adds the change since the last look to the app's five-minute and hourly
// totals, and notes new connections. Which keys the framework puts in each description is matched by name, and the first description seen is written to
// NetGuard.log (key names only), so a different iOS shows up in the log instead of failing silently.

typedef void *NStatRef;
typedef NStatRef (*NStatCreateFn)(CFAllocatorRef,dispatch_queue_t,void(^)(void *));
typedef void (*NStatVoidFn)(NStatRef);
typedef void (*NStatFlagsFn)(NStatRef,int);
typedef void (*NStatQueryFn)(NStatRef,void(^)(void));
typedef void (*NStatBlockFn)(void *,void(^)(CFDictionaryRef));
typedef void (*NStatRemovedFn)(void *,void(^)(void));

static dispatch_queue_t gMQ;
static void (^gLog)(NSString *);
static NStatRef gManager;
static NStatQueryFn gQueryDesc,gQueryCounts;
static NStatBlockFn gSetDesc,gSetCounts;
static NStatRemovedFn gSetRemoved;
static NSMutableDictionary<NSNumber *,NSMutableDictionary *> *gSources; // source pointer -> state
static NSMutableDictionary<NSString *,NSMutableDictionary *> *gFives,*gHoursMap,*gLockedHours; // bucket -> process -> [6] (locked: process -> bytes)
static int gLockToken=-1;static BOOL gLocked;
static NSMutableArray<NSMutableDictionary *> *gConn;
static BOOL gBaseline=YES,gLoggedKeys,gDirtyM;
static NSString *gState=@"starting",*gReason=@"";
static NSTimeInterval gStartTime;
static NSUInteger gSeen;

static void LoadMonitorFile(void){
 NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:MBXNetAppsFile()];if(![d isKindOfClass:NSDictionary.class])d=@{};
 id f=d[@"Fives"],h=d[@"Hours"],c=d[@"Connections"];
 gFives=[f isKindOfClass:NSDictionary.class]?[f mutableCopy]:[NSMutableDictionary dictionary];
 gHoursMap=[h isKindOfClass:NSDictionary.class]?[h mutableCopy]:[NSMutableDictionary dictionary];
 id lk=d[@"LockedHours"];gLockedHours=[lk isKindOfClass:NSDictionary.class]?[lk mutableCopy]:[NSMutableDictionary dictionary];
 gConn=[NSMutableArray array];
 if([c isKindOfClass:NSArray.class])for(id e in c)if([e isKindOfClass:NSDictionary.class]){NSMutableDictionary *m=[e mutableCopy];m[@"Open"]=@NO;[gConn addObject:m];}
}
static void AddUsage(NSMutableDictionary *map,long key,NSString *proc,int slot,unsigned long long bytes){
 NSString *k=[NSString stringWithFormat:@"%ld",key];NSMutableDictionary *bucket=[map[k] mutableCopy]?:[NSMutableDictionary dictionary];
 NSArray *old=bucket[proc];unsigned long long v[6]={0,0,0,0,0,0};
 if([old isKindOfClass:NSArray.class]&&old.count==6)for(int i=0;i<6;i++)v[i]=[old[i] unsignedLongLongValue];
 v[slot]+=bytes;bucket[proc]=@[@(v[0]),@(v[1]),@(v[2]),@(v[3]),@(v[4]),@(v[5])];map[k]=bucket;
}
static NSString *KindOf(NSString *name){
 if([name hasPrefix:@"en"])return @"wifi";
 if([name hasPrefix:@"pdp_ip"])return @"cell";
 return @"other";
}
// Reads an address out of a sockaddr that the framework hands over as data.
static NSString *AddressText(NSData *data,int *port){
 if(data.length<16)return nil;const struct sockaddr *sa=data.bytes;char buf[INET6_ADDRSTRLEN]={0};
 if(sa->sa_family==AF_INET){const struct sockaddr_in *s=data.bytes;if(!inet_ntop(AF_INET,&s->sin_addr,buf,sizeof buf))return nil;if(port)*port=ntohs(s->sin_port);return @(buf);}
 if(sa->sa_family==AF_INET6&&data.length>=sizeof(struct sockaddr_in6)){const struct sockaddr_in6 *s=data.bytes;if(!inet_ntop(AF_INET6,&s->sin6_addr,buf,sizeof buf))return nil;if(port)*port=ntohs(s->sin6_port);return @(buf);}
 return nil;
}
static BOOL LocalOnly(NSString *a){return [a hasPrefix:@"127."]||[a isEqual:@"::1"]||[a isEqual:@"0.0.0.0"]||[a isEqual:@"::"]||[a hasPrefix:@"fe80:"];}
static void HandleSource(void *source,CFDictionaryRef raw){
 NSDictionary *d=(__bridge NSDictionary *)raw;if(![d isKindOfClass:NSDictionary.class])return;
 if(!gLoggedKeys){
  gLoggedKeys=YES;NSMutableString *keys=[NSMutableString string];
  for(id k in d){id v=d[k];NSString *type=[v isKindOfClass:NSString.class]?@"s":([v isKindOfClass:NSNumber.class]?@"n":([v isKindOfClass:NSData.class]?@"d":@"o"));[keys appendFormat:@" %@:%@",k,type];}
  gLog([@"monitor first description keys:" stringByAppendingString:keys]);
 }
 NSNumber *id_=@((unsigned long long)(uintptr_t)source);NSMutableDictionary *st=gSources[id_];
 BOOL fresh=!st;if(fresh){st=[NSMutableDictionary dictionary];gSources[id_]=st;gSeen++;}
 NSString *proc=nil,*ifName=nil,*proto=nil;NSData *remote=nil;NSNumber *rx=nil,*tx=nil;int wifiFlag=-1,cellFlag=-1;
 for(id key in d){
  if(![key isKindOfClass:NSString.class])continue;NSString *k=[(NSString *)key lowercaseString];id v=d[key];
  if([k containsString:@"processname"]&&[v isKindOfClass:NSString.class]&&!proc)proc=v;
  else if([k containsString:@"rxbytes"]&&![k containsString:@"dup"]&&![k containsString:@"ooo"]&&[v isKindOfClass:NSNumber.class])rx=v;
  else if([k containsString:@"txbytes"]&&[v isKindOfClass:NSNumber.class])tx=v;
  else if([k containsString:@"remote"]&&[v isKindOfClass:NSData.class])remote=v;
  else if([k isEqual:@"provider"]||[k containsString:@"provider"]){if([v isKindOfClass:NSString.class])proto=v;}
  else if([k containsString:@"interfacename"]&&[v isKindOfClass:NSString.class])ifName=v;
  else if([k isEqual:@"interface"]){if([v isKindOfClass:NSString.class])ifName=v;else if([v isKindOfClass:NSNumber.class]){char nm[IFNAMSIZ+1]={0};if(if_indextoname([v unsignedIntValue],nm))ifName=@(nm);}}
  else if([k containsString:@"ifwifi"]&&[v isKindOfClass:NSNumber.class])wifiFlag=[v intValue];
  else if([k containsString:@"ifcell"]&&[v isKindOfClass:NSNumber.class])cellFlag=[v intValue];
 }
 if(proc.length)st[@"p"]=proc;
 NSString *kind=ifName.length?KindOf(ifName):(wifiFlag>0?@"wifi":(cellFlag>0?@"cell":nil));
 if(kind)st[@"i"]=kind;
 if(proto.length)st[@"t"]=[proto.uppercaseString containsString:@"UDP"]?@"UDP":@"TCP";
 if(remote&&!st[@"h"]){int port=0;NSString *a=AddressText(remote,&port);if(a){st[@"h"]=a;st[@"port"]=@(port);}}
 // New connection with a real remote address: note it.
 if(!st[@"c"]&&st[@"h"]&&st[@"p"]&&!LocalOnly(st[@"h"])){
  NSMutableDictionary *c=[@{@"P":st[@"p"],@"H":st[@"h"],@"Port":st[@"port"]?:@0,@"T":st[@"t"]?:@"TCP",@"I":st[@"i"]?:@"other",@"First":@(NSDate.date.timeIntervalSince1970),@"Last":@(NSDate.date.timeIntervalSince1970),@"Rx":@0,@"Tx":@0,@"Open":@YES} mutableCopy];
  if(gBaseline)c[@"Rx"]=@0;
  [gConn addObject:c];if(gConn.count>400)[gConn removeObjectsInRange:NSMakeRange(0,gConn.count-400)];st[@"c"]=c;gDirtyM=YES;
 }
 if(rx||tx){
  unsigned long long nowRx=rx.unsignedLongLongValue,nowTx=tx.unsignedLongLongValue,lastRx=[st[@"rx"] unsignedLongLongValue],lastTx=[st[@"tx"] unsignedLongLongValue];
  BOOL known=st[@"rx"]!=nil;
  unsigned long long dRx=known?(nowRx>=lastRx?nowRx-lastRx:nowRx):(gBaseline?0:nowRx),dTx=known?(nowTx>=lastTx?nowTx-lastTx:nowTx):(gBaseline?0:nowTx);
  st[@"rx"]=@(nowRx);st[@"tx"]=@(nowTx);
  NSString *who=st[@"p"];NSString *ik=st[@"i"]?:@"other";
  if((dRx||dTx)&&who.length){
   int base=[ik isEqual:@"wifi"]?0:([ik isEqual:@"cell"]?2:4);long now=(long)NSDate.date.timeIntervalSince1970;
   if(dRx){AddUsage(gFives,now/300,who,base,dRx);AddUsage(gHoursMap,now/3600,who,base,dRx);}
   if(dTx){AddUsage(gFives,now/300,who,base+1,dTx);AddUsage(gHoursMap,now/3600,who,base+1,dTx);}
   if(gLocked&&![ik isEqual:@"other"])AddUsage(gLockedHours,now/3600,who,0,dRx+dTx); // used while the screen was locked
   NSMutableDictionary *c=st[@"c"];if(c){c[@"Rx"]=@([c[@"Rx"] unsignedLongLongValue]+dRx);c[@"Tx"]=@([c[@"Tx"] unsignedLongLongValue]+dTx);c[@"Last"]=@(NSDate.date.timeIntervalSince1970);if(st[@"i"])c[@"I"]=st[@"i"];}
   gDirtyM=YES;
  }
 }
}
static void WriteMonitorStatus(void){
 NSDictionary *m=@{@"State":gState,@"Reason":gReason,@"Sources":@(gSources.count),@"Time":@(NSDate.date.timeIntervalSince1970)};
 [m writeToFile:MBXRuleFile(@"var/mobile/Library/MYbloXXOne/NetGuard.monitor.plist") atomically:YES];
}
void MBXMonitorSave(void){
 WriteMonitorStatus();
 if(!gDirtyM)return;
 long now=(long)NSDate.date.timeIntervalSince1970;
 for(NSString *k in gFives.allKeys)if(now/300-k.longLongValue>36)[gFives removeObjectForKey:k];
 for(NSString *k in gHoursMap.allKeys)if(now/3600-k.longLongValue>7*24)[gHoursMap removeObjectForKey:k];
 for(NSString *k in gLockedHours.allKeys)if(now/3600-k.longLongValue>7*24)[gLockedHours removeObjectForKey:k];
 NSString *path=MBXNetAppsFile();
 [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
 NSDictionary *file=@{@"Fives":gFives,@"Hours":gHoursMap,@"LockedHours":gLockedHours,@"Connections":gConn};
 if([file writeToFile:path atomically:YES]){chmod(path.fileSystemRepresentation,0644);gDirtyM=NO;}
}
static void SourceAdded(void *source){
 gSetDesc(source,^(CFDictionaryRef d){HandleSource(source,d);});
 gSetCounts(source,^(CFDictionaryRef d){HandleSource(source,d);});
 if(gSetRemoved)gSetRemoved(source,^{
  NSNumber *k=@((unsigned long long)(uintptr_t)source);NSMutableDictionary *st=gSources[k];
  NSMutableDictionary *c=st[@"c"];if(c){c[@"Open"]=@NO;c[@"Last"]=@(NSDate.date.timeIntervalSince1970);gDirtyM=YES;}
  [gSources removeObjectForKey:k];
 });
}
static void Poll(void){
 if(gLockToken>=0){uint64_t st=0;if(notify_get_state(gLockToken,&st)==0)gLocked=st!=0;}
 if(gQueryDesc)gQueryDesc(gManager,^{});
 if(gQueryCounts)gQueryCounts(gManager,^{});
 if(gBaseline&&NSDate.date.timeIntervalSince1970-gStartTime>25)gBaseline=NO;
 if(gSources.count==0&&NSDate.date.timeIntervalSince1970-gStartTime>90&&![gState isEqual:@"running"]){
  gState=@"silent";gReason=@"The system returned no sockets. If this stays, restart your iPhone.";
 }else if(gSources.count>0&&![gState isEqual:@"running"]){gState=@"running";gReason=@"";}
 if(gSources.count>6000){gLog(@"monitor: too many sockets, restarting the list");[gSources removeAllObjects];}
}
void MBXMonitorStart(dispatch_queue_t queue,void(^log)(NSString *line)){
 gMQ=queue;gLog=log;gSources=[NSMutableDictionary dictionary];gStartTime=NSDate.date.timeIntervalSince1970;LoadMonitorFile();
 void *lib=dlopen("/System/Library/PrivateFrameworks/NetworkStatistics.framework/NetworkStatistics",RTLD_NOW);
 if(!lib){gState=@"unavailable";gReason=@"The system's socket statistics library is missing on this iOS.";log(gReason);WriteMonitorStatus();return;}
 NStatCreateFn create=(NStatCreateFn)dlsym(lib,"NStatManagerCreate");
 NStatVoidFn addTCP=(NStatVoidFn)dlsym(lib,"NStatManagerAddAllTCP"),addUDP=(NStatVoidFn)dlsym(lib,"NStatManagerAddAllUDP");
 gSetDesc=(NStatBlockFn)dlsym(lib,"NStatSourceSetDescriptionBlock");gSetCounts=(NStatBlockFn)dlsym(lib,"NStatSourceSetCountsBlock");gSetRemoved=(NStatRemovedFn)dlsym(lib,"NStatSourceSetRemovedBlock");
 gQueryDesc=(NStatQueryFn)dlsym(lib,"NStatManagerQueryAllSourcesDescriptions");gQueryCounts=(NStatQueryFn)dlsym(lib,"NStatManagerQueryAllSources");
 NStatFlagsFn setFlags=(NStatFlagsFn)dlsym(lib,"NStatManagerSetFlags");
 log([NSString stringWithFormat:@"monitor symbols: create=%d tcp=%d udp=%d desc=%d counts=%d removed=%d queryDesc=%d queryCounts=%d",create!=NULL,addTCP!=NULL,addUDP!=NULL,gSetDesc!=NULL,gSetCounts!=NULL,gSetRemoved!=NULL,gQueryDesc!=NULL,gQueryCounts!=NULL]);
 if(!create||!gSetDesc||(!addTCP&&!addUDP)||!gQueryDesc){gState=@"unavailable";gReason=@"This iOS does not offer the socket statistics calls the monitor needs.";WriteMonitorStatus();return;}
 gManager=create(kCFAllocatorDefault,queue,^(void *source){SourceAdded(source);});
 if(!gManager){gState=@"unavailable";gReason=@"The system refused to start the socket statistics (permission).";log(gReason);WriteMonitorStatus();return;}
 if(setFlags)setFlags(gManager,0);
 if(addTCP)addTCP(gManager);
 if(addUDP)addUDP(gManager);
 notify_register_check("com.apple.springboard.lockstate",&gLockToken);
 gState=@"starting";WriteMonitorStatus();
 dispatch_source_t timer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,queue);
 dispatch_source_set_timer(timer,dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),10*NSEC_PER_SEC,3*NSEC_PER_SEC);
 dispatch_source_set_event_handler(timer,^{@autoreleasepool{Poll();}});
 dispatch_resume(timer);
 log(@"monitor started");
}
