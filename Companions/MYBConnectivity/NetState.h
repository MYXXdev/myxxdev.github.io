#pragma once
// TEMPORARY diagnostics (Settings only, while Per-App Network Access is on): what iOS reports for every app's network policy, how that changes, which of its
// files change at the same moment, and what the stock Cellular screen sends. It never changes any setting. Written to
// /var/mobile/Library/Preferences/one.myxxdev.mybloxx.netstate.txt, and removed again once the answer is known.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <sys/stat.h>

static NSString *const MYBStatePath=@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.netstate.txt";
static dispatch_queue_t MYBStateQueue(void){static dispatch_queue_t q;static dispatch_once_t once;dispatch_once(&once,^{q=dispatch_queue_create("one.myxxdev.mybloxx.netstate",DISPATCH_QUEUE_SERIAL);});return q;}
static void MYBStateLog(NSString *line){
 NSString *text=[NSString stringWithFormat:@"%.3f %@\n",[NSDate date].timeIntervalSince1970,line];
 dispatch_async(MYBStateQueue(),^{
  NSFileManager *fm=NSFileManager.defaultManager;
  if(![fm fileExistsAtPath:MYBStatePath])[fm createFileAtPath:MYBStatePath contents:nil attributes:nil];
  NSFileHandle *h=[NSFileHandle fileHandleForWritingAtPath:MYBStatePath];if(!h)return;
  if([h seekToEndOfFile]>1200000){[h truncateFileAtOffset:0];}
  [h writeData:[text dataUsingEncoding:NSUTF8StringEncoding]];[h closeFile];
 });
}
// Every property and instance variable of an object, as text, so a flag that the short description hides still shows up.
static NSString *MYBStateObject(id object){
 if(!object)return @"nil";
 NSMutableString *out=[NSMutableString stringWithFormat:@"%@ {",NSStringFromClass([object class])];
 unsigned int n=0;Ivar *ivars=class_copyIvarList([object class],&n);
 for(unsigned int i=0;i<n;i++){
  const char *name=ivar_getName(ivars[i]);const char *type=ivar_getTypeEncoding(ivars[i]);NSString *value=@"?";
  @try{
   if(type&&type[0]=='@'){id v=object_getIvar(object,ivars[i]);value=v?[[v description] stringByReplacingOccurrencesOfString:@"\n" withString:@" "]:@"nil";}
   else{NSString *key=[NSString stringWithUTF8String:name];if([key hasPrefix:@"_"])key=[key substringFromIndex:1];id v=[object valueForKey:key];value=v?[v description]:@"nil";}
  }@catch(NSException *e){value=@"(unreadable)";}
  [out appendFormat:@" %s=%@;",name,value];
 }
 free(ivars);[out appendString:@" }"];return out;
}
static void MYBStateMethods(NSString *className,NSString *needle){
 Class cls=NSClassFromString(className);if(!cls){MYBStateLog([NSString stringWithFormat:@"CLASS %@ missing",className]);return;}
 unsigned int n=0;Method *list=class_copyMethodList(cls,&n);NSMutableArray *names=[NSMutableArray array];
 for(unsigned int i=0;i<n;i++){NSString *s=NSStringFromSelector(method_getName(list[i]));if(!needle||[s rangeOfString:needle options:NSCaseInsensitiveSearch].location!=NSNotFound)[names addObject:s];}
 free(list);MYBStateLog([NSString stringWithFormat:@"METHODS %@: %@",className,[names componentsJoinedByString:@" "]]);
}
// Opens a database read-only without linking sqlite: prints its tables and up to 60 rows of each.
static void MYBStateDatabase(NSString *path){
 void *lib=dlopen("/usr/lib/libsqlite3.dylib",RTLD_LAZY);if(!lib){MYBStateLog(@"DB sqlite unavailable");return;}
 typedef int (*OpenFn)(const char *,void **,int,const char *);typedef int (*PrepFn)(void *,const char *,int,void **,const char **);typedef int (*StepFn)(void *);
 typedef int (*ColsFn)(void *);typedef const unsigned char *(*TextFn)(void *,int);typedef int (*FinFn)(void *);typedef int (*CloseFn)(void *);
 OpenFn open_=(OpenFn)dlsym(lib,"sqlite3_open_v2");PrepFn prep=(PrepFn)dlsym(lib,"sqlite3_prepare_v2");StepFn step=(StepFn)dlsym(lib,"sqlite3_step");
 ColsFn cols=(ColsFn)dlsym(lib,"sqlite3_column_count");TextFn text=(TextFn)dlsym(lib,"sqlite3_column_text");FinFn fin=(FinFn)dlsym(lib,"sqlite3_finalize");CloseFn close_=(CloseFn)dlsym(lib,"sqlite3_close");
 if(!open_||!prep||!step||!cols||!text||!fin||!close_)return;
 void *db=NULL;if(open_(path.UTF8String,&db,1,NULL)!=0){MYBStateLog([NSString stringWithFormat:@"DB %@ could not be opened",path.lastPathComponent]);if(db)close_(db);return;}
 NSMutableArray *tables=[NSMutableArray array];void *st=NULL;
 if(prep(db,"select name from sqlite_master where type='table'",-1,&st,NULL)==0){while(step(st)==100){const unsigned char *t=text(st,0);if(t)[tables addObject:[NSString stringWithUTF8String:(const char *)t]];}fin(st);}
 MYBStateLog([NSString stringWithFormat:@"DB %@ tables: %@",path.lastPathComponent,[tables componentsJoinedByString:@", "]]);
 for(NSString *table in tables){
  NSString *sql=[NSString stringWithFormat:@"select * from \"%@\" limit 60",table];st=NULL;
  if(prep(db,sql.UTF8String,-1,&st,NULL)!=0)continue;
  int count=cols(st);int rows=0;
  while(step(st)==100&&rows<60){NSMutableArray *cells=[NSMutableArray array];for(int c=0;c<count;c++){const unsigned char *t=text(st,c);[cells addObject:t?[NSString stringWithUTF8String:(const char *)t]?:@"<bin>":@"NULL"];}MYBStateLog([NSString stringWithFormat:@"ROW %@: %@",table,[cells componentsJoinedByString:@" | "]]);rows++;}
  fin(st);
 }
 close_(db);
}

// Reads com.apple.networkextension.plist (a keyed archive) and prints only the per-app path rules, so no VPN settings or other private details are logged.
static NSInteger MYBStateUID(id o){
 if(![NSStringFromClass([o class]) containsString:@"UID"])return -1;
 NSString *d=[o description];NSRange r=[d rangeOfString:@"value = "];if(r.location==NSNotFound)return -1;return [[d substringFromIndex:r.location+r.length] integerValue];
}
static NSString *MYBStateResolve(NSArray *objs,id o,int depth,int *budget){
 if(--(*budget)<0)return @"…";
 NSInteger u=MYBStateUID(o);if(u>=0){if(u>=(NSInteger)objs.count)return @"?";o=objs[u];}
 if([o isKindOfClass:NSString.class])return [o isEqual:@"$null"]?@"nil":[NSString stringWithFormat:@"'%@'",o];
 if([o isKindOfClass:NSNumber.class])return [o description];
 if([o isKindOfClass:NSData.class])return [NSString stringWithFormat:@"<%lu bytes>",(unsigned long)[o length]];
 if(depth<=0)return @"…";
 if([o isKindOfClass:NSArray.class]){NSMutableArray *a=[NSMutableArray array];for(id x in o)[a addObject:MYBStateResolve(objs,x,depth-1,budget)];return [NSString stringWithFormat:@"[%@]",[a componentsJoinedByString:@", "]];}
 if([o isKindOfClass:NSDictionary.class]){
  NSDictionary *d=o;
  if(d[@"NS.keys"]&&d[@"NS.objects"]){NSArray *k=d[@"NS.keys"],*v=d[@"NS.objects"];NSMutableArray *a=[NSMutableArray array];for(NSUInteger i=0;i<k.count&&i<v.count;i++)[a addObject:[NSString stringWithFormat:@"%@=%@",MYBStateResolve(objs,k[i],depth-1,budget),MYBStateResolve(objs,v[i],depth-1,budget)]];return [NSString stringWithFormat:@"{%@}",[a componentsJoinedByString:@"; "]];}
  if(d[@"NS.objects"]&&d.count<=2)return MYBStateResolve(objs,d[@"NS.objects"],depth,budget);
  NSMutableArray *a=[NSMutableArray array];NSString *cls=@"";
  for(NSString *key in [d.allKeys sortedArrayUsingSelector:@selector(compare:)]){
   if([key isEqual:@"$class"]){id c=d[key];NSInteger cu=MYBStateUID(c);if(cu>=0&&cu<(NSInteger)objs.count){id cd=objs[cu];if([cd isKindOfClass:NSDictionary.class])cls=[cd[@"$classname"] description]?:@"";}continue;}
   [a addObject:[NSString stringWithFormat:@"%@=%@",key,MYBStateResolve(objs,d[key],depth-1,budget)]];
  }
  return [NSString stringWithFormat:@"%@{%@}",cls,[a componentsJoinedByString:@"; "]];
 }
 return [o description];
}
static NSUInteger MYBStateLastNE;
static void MYBStateNE(NSString *path){
 NSData *data=[NSData dataWithContentsOfFile:path];if(!data)return;
 NSDictionary *root=[NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
 NSArray *objs=[root isKindOfClass:NSDictionary.class]?root[@"$objects"]:nil;if(![objs isKindOfClass:NSArray.class]){MYBStateLog(@"NE could not decode");return;}
 NSMutableString *out=[NSMutableString string];int found=0;
 for(id o in objs){
  if(![o isKindOfClass:NSDictionary.class])continue;NSDictionary *d=o;BOOL hit=NO;
  for(NSString *key in d.allKeys){NSString *l=key.lowercaseString;if([l isEqual:@"pathcontroller"]||[l containsString:@"pathrule"]||[l containsString:@"cellularbehavior"]||[l containsString:@"wifibehavior"]||[l isEqual:@"rules"]){hit=YES;break;}}
  if(!hit)continue;
  int budget=400;NSMutableArray *parts=[NSMutableArray array];
  for(NSString *key in [d.allKeys sortedArrayUsingSelector:@selector(compare:)]){if([key isEqual:@"$class"])continue;NSString *l=key.lowercaseString;
   if([l isEqual:@"name"]||[l isEqual:@"identifier"]||[l isEqual:@"pathcontroller"]||[l containsString:@"rule"]||[l containsString:@"behavior"]||[l containsString:@"cellular"]||[l containsString:@"wifi"]||[l containsString:@"enabled"])
    [parts addObject:[NSString stringWithFormat:@"%@=%@",key,MYBStateResolve(objs,d[key],7,&budget)]];}
  [out appendFormat:@"[%@]\n",[parts componentsJoinedByString:@"; "]];found++;if(found>=30)break;
 }
 NSUInteger h=out.hash;if(h==MYBStateLastNE)return;MYBStateLastNE=h;
 MYBStateLog([NSString stringWithFormat:@"NE-RULES (%d configurations): %@",found,[out stringByReplacingOccurrencesOfString:@"\n" withString:@" || "]]);
}
static NSString *MYBStatePolicyText(id policy){return [[[policy description] stringByReplacingOccurrencesOfString:@"Data Usage Policy: " withString:@""] stringByReplacingOccurrencesOfString:@"\n" withString:@" "];}

static void MYBStateStart(void){
 static BOOL started;if(started)return;started=YES;
 MYBStateLog(@"=== MYbloXX network state log started ===");
 for(NSString *c in @[@"CoreTelephonyClient"])MYBStateMethods(c,@"olic");
 MYBStateMethods(@"CoreTelephonyClient",@"ifi");MYBStateMethods(@"CoreTelephonyClient",@"DataUsage");MYBStateMethods(@"CTDataUsagePolicies",nil);MYBStateMethods(@"PSAppDataUsagePolicyCache",nil);MYBStateMethods(@"PSAppDataUsagePolicyTernaryControlSpecifier",nil);
 // What the stock Cellular screen asks for.
 Class spec=NSClassFromString(@"PSAppDataUsagePolicyTernaryControlSpecifier");SEL set=NSSelectorFromString(@"setCellularUsagePolicy:");Method m=spec?class_getInstanceMethod(spec,set):NULL;
 if(m&&method_getNumberOfArguments(m)==3){
  IMP original=method_getImplementation(m);
  class_replaceMethod(spec,set,imp_implementationWithBlock(^(id self,long long value){
   NSString *who=@"?";@try{SEL ident=NSSelectorFromString(@"identifier");if([self respondsToSelector:ident])who=[((id(*)(id,SEL))objc_msgSend)(self,ident) description];}@catch(NSException *e){}
   MYBStateLog([NSString stringWithFormat:@"STOCK-SET %@ -> %lld",who,value]);
   ((void(*)(id,SEL,long long))original)(self,set,value);
  }),method_getTypeEncoding(m));
 }
 // Every write to iOS, from the stock screen or from MYbloXX.
 Class ct=NSClassFromString(@"CoreTelephonyClient");SEL put=NSSelectorFromString(@"setLocalPolicies:completion:");Method pm=ct?class_getInstanceMethod(ct,put):NULL;
 if(pm&&method_getNumberOfArguments(pm)==4){
  IMP original=method_getImplementation(pm);
  class_replaceMethod(ct,put,imp_implementationWithBlock(^(id self,id policies,id completion){
   @try{NSMutableArray *parts=[NSMutableArray array];for(id p in ([policies respondsToSelector:@selector(allObjects)]?[policies allObjects]:@[]))[parts addObject:MYBStatePolicyText(p)];
   MYBStateLog([NSString stringWithFormat:@"WRITE setLocalPolicies %@",[parts componentsJoinedByString:@" ; "]]);}@catch(NSException *e){}
   ((void(*)(id,SEL,id,id))original)(self,put,policies,completion);
  }),method_getTypeEncoding(pm));
 }
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
  void *handle=dlopen("/System/Library/Frameworks/CoreTelephony.framework/CoreTelephony",RTLD_LAZY);(void)handle;
  Class cls=NSClassFromString(@"CoreTelephonyClient");SEL make=NSSelectorFromString(@"initWithQueue:");
  id client=(cls&&[cls instancesRespondToSelector:make])?((id(*)(id,SEL,id))objc_msgSend)([cls alloc],make,MYBStateQueue()):nil;
  SEL get=NSSelectorFromString(@"getLocalPolicies:error:");if(!client||![client respondsToSelector:get]){MYBStateLog(@"no CoreTelephony client");return;}
  NSMutableDictionary *last=[NSMutableDictionary dictionary];NSMutableDictionary *stamps=[NSMutableDictionary dictionary];int dbDumps=0;
  NSArray *watch=@[@"/var/wireless/Library/Databases/CellularUsage.db",@"/var/preferences/com.apple.networkextension.necp.plist",@"/var/preferences/com.apple.networkextension.plist"];
  for(;;){
   Class lsw=NSClassFromString(@"LSApplicationWorkspace");id ws=[lsw respondsToSelector:NSSelectorFromString(@"defaultWorkspace")]?((id(*)(id,SEL))objc_msgSend)(lsw,NSSelectorFromString(@"defaultWorkspace")):nil;
   NSMutableArray *ids=[NSMutableArray array];
   for(id proxy in ([ws respondsToSelector:NSSelectorFromString(@"allInstalledApplications")]?((id(*)(id,SEL))objc_msgSend)(ws,NSSelectorFromString(@"allInstalledApplications")):@[])){
    id bid=[proxy valueForKey:@"applicationIdentifier"];if([bid isKindOfClass:NSString.class]&&![bid hasPrefix:@"com.apple.webapp"])[ids addObject:bid];
   }
   for(NSString *bid in ids){
    NSError *__autoreleasing err=nil;
    id wrapper=((id(*)(id,SEL,id,NSError *__autoreleasing *))objc_msgSend)(client,get,[NSSet setWithObject:bid],&err);
    NSArray *list=nil;
    if([wrapper isKindOfClass:NSSet.class])list=[wrapper allObjects];else if([wrapper isKindOfClass:NSArray.class])list=wrapper;
    else if([wrapper respondsToSelector:NSSelectorFromString(@"policies")]){id items=[wrapper valueForKey:@"policies"];list=[items respondsToSelector:@selector(allObjects)]?[items allObjects]:([items isKindOfClass:NSArray.class]?items:nil);}
    NSString *now=nil;for(id p in list){now=MYBStatePolicyText(p);break;}
    if(!now)now=[NSString stringWithFormat:@"(no policy; result=%@ error=%@)",wrapper?[[wrapper description] stringByReplacingOccurrencesOfString:@"\n" withString:@" "]:@"nil",err?:@"none"];
    id items=list;
    if(!now)continue;
    if(![last[bid] isEqual:now]){
     MYBStateLog([NSString stringWithFormat:@"POLICY %@ %@ (was %@)",bid,now,last[bid]?:@"unseen"]);
     if(last[bid]&&[items count]){MYBStateLog([NSString stringWithFormat:@"OBJECT %@",MYBStateObject([items firstObject])]);}
     last[bid]=now;
    }
   }
   for(NSString *path in watch){
    struct stat st;if(stat(path.fileSystemRepresentation,&st)!=0)continue;
    NSString *stamp=[NSString stringWithFormat:@"%lld.%ld/%lld",(long long)st.st_mtimespec.tv_sec,st.st_mtimespec.tv_nsec,(long long)st.st_size];
    if(stamps[path]&&![stamps[path] isEqual:stamp]){
     MYBStateLog([NSString stringWithFormat:@"FILE %@ changed (%@)",path.lastPathComponent,stamp]);
     if([path hasSuffix:@".db"]&&dbDumps<5){dbDumps++;MYBStateDatabase(path);}
     else if([path hasSuffix:@"com.apple.networkextension.plist"]){MYBStateNE(path);}
     else if([path hasSuffix:@".plist"]){
      NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:path];NSString *flat=[[d description] stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
      MYBStateLog([NSString stringWithFormat:@"PLIST %@ %lu bytes as text, first 1500: %@",path.lastPathComponent,(unsigned long)flat.length,flat.length>1500?[flat substringToIndex:1500]:flat]);
     }
    }
    stamps[path]=stamp;
   }
   if(dbDumps==0){dbDumps=1;MYBStateNE(watch[2]);}
   [NSThread sleepForTimeInterval:2.0];
  }
 });
}
