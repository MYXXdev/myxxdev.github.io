#pragma once
// Activity list. The blocking service sees every request the PAC sends to it, so it can count which websites were blocked
// and, while "Watch everything" is on, which were allowed. On by default; the person can turn it off in Settings (a marker file
// records that choice). Stored on this device only, as website name + counts + first/last time + the app that asked; never a
// full address, a path or a query. Capped at 300 websites and 24 hours: anything older is dropped automatically.
// Not part of backups or reports.
#import <Foundation/Foundation.h>
#import "MBXHostName.h"
#import "MBXShield.h"
#define MBX_ACTIVITY_MAX_HOSTS 300
#define MBX_ACTIVITY_MAX_AGE (24*3600.0)
static inline NSString *MBXActivityFile(void){return MBXRuleFile(@"var/mobile/Library/MYbloXXOne/BlockedActivity.plist");}
// Always on. There is no switch: the list keeps itself to names only and clears itself every 24 hours.
static inline BOOL MBXActivityEnabled(void){return YES;}
// The same answer, looked up at most every 3 seconds, for the per-request path.
static inline BOOL MBXActivityEnabledFast(void){
 static double checked;static BOOL on=YES;static dispatch_once_t once;static NSLock *lock;dispatch_once(&once,^{lock=[NSLock new];});
 [lock lock];double now=NSDate.date.timeIntervalSince1970;if(now-checked>3||now<checked){on=MBXActivityEnabled();checked=now;}BOOL r=on;[lock unlock];return r;
}
// A DNS-style host with at least one dot, in the one normal form MBXHostNormalize defines (Shared/MBXHostName.h); ports and a trailing dot are dropped.
static inline NSString *MBXActivityHost(NSString *raw){
 if(![raw isKindOfClass:NSString.class]||!raw.length||raw.length>300)return nil;
 char out[400];if(!MBXHostNormalize(raw.UTF8String,out,sizeof out))return nil; // lower case, no port or trailing dot, internationalised names in xn-- form, underscores allowed
 NSString *h=[NSString stringWithUTF8String:out];
 if(h.length<3||h.length>253||[h rangeOfString:@"."].location==NSNotFound)return nil;
 return h;
}
// One stored website, in the current shape: @{b,a,first,last,apps:{name:{b,a}}}. Older entries (a plain count, apps as plain numbers) are read as blocked.
static inline NSDictionary *MBXActivityNorm(id raw){
 if(![raw isKindOfClass:NSDictionary.class])return nil;NSDictionary *e=raw;
 NSInteger blocked=e[@"b"]?[e[@"b"] integerValue]:[e[@"count"] integerValue],allowed=[e[@"a"] integerValue];
 NSMutableDictionary *apps=[NSMutableDictionary dictionary];
 if([e[@"apps"] isKindOfClass:NSDictionary.class])for(NSString *name in e[@"apps"]){
  id v=e[@"apps"][name];
  if([v isKindOfClass:NSDictionary.class])apps[name]=@{@"b":@([v[@"b"] integerValue]),@"a":@([v[@"a"] integerValue]),@"l":@([v[@"l"] integerValue])};
  else if([v isKindOfClass:NSNumber.class])apps[name]=@{@"b":@([v integerValue]),@"a":@0,@"l":@0};
 }
 return @{@"b":@(blocked),@"a":@(allowed),@"l":@([e[@"l"] integerValue]),@"first":e[@"first"]?:@0,@"last":e[@"last"]?:@0,@"apps":apps};
}
static inline NSDictionary *MBXActivityRead(NSString *path){
 NSDictionary *root=[NSDictionary dictionaryWithContentsOfFile:path];return [root isKindOfClass:NSDictionary.class]?root:@{};
}
static inline void MBXActivityWrite(NSString *path,NSDictionary *hosts,NSDictionary *ids){
 if(!hosts.count){[NSFileManager.defaultManager removeItemAtPath:path error:NULL];return;}
 NSData *data=[NSPropertyListSerialization dataWithPropertyList:@{@"version":@2,@"hosts":hosts,@"ids":ids?:@{}} format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];
 if(data&&[data writeToFile:path atomically:YES])MBXShieldHandOver(path,0644);
}
// Merges counted websites into the stored file: keeps the newest MBX_ACTIVITY_MAX_HOSTS and drops anything older than 24 hours.
// `counts` is host -> @{b,a,apps:{name:{b,a}}}; `ids` is app name -> bundle identifier (for the app's icon).
static inline void MBXActivityMerge(NSString *path,NSDictionary<NSString *,NSDictionary *> *counts,NSDictionary<NSString *,NSString *> *ids,double now){
 if(!counts.count)return;int lock=MBXShieldLock(path);if(lock<0)return;
 NSDictionary *root=MBXActivityRead(path);NSMutableDictionary *hosts=[NSMutableDictionary dictionary],*known=[([root[@"ids"] isKindOfClass:NSDictionary.class]?root[@"ids"]:@{}) mutableCopy];
 NSDictionary *stored=[root[@"hosts"] isKindOfClass:NSDictionary.class]?root[@"hosts"]:@{};for(NSString *h in stored){NSDictionary *n=MBXActivityNorm(stored[h]);if(n)hosts[h]=n;}
 for(NSString *host in counts){
  NSDictionary *old=hosts[host],*add=counts[host];NSMutableDictionary *apps=[([old[@"apps"] isKindOfClass:NSDictionary.class]?old[@"apps"]:@{}) mutableCopy];
  for(NSString *app in add[@"apps"]){NSDictionary *o=apps[app],*n=add[@"apps"][app];apps[app]=@{@"b":@([o[@"b"] integerValue]+[n[@"b"] integerValue]),@"a":@([o[@"a"] integerValue]+[n[@"a"] integerValue]),@"l":@([o[@"l"] integerValue]+[n[@"l"] integerValue])};}
  hosts[host]=@{@"b":@([old[@"b"] integerValue]+[add[@"b"] integerValue]),@"a":@([old[@"a"] integerValue]+[add[@"a"] integerValue]),@"l":@([old[@"l"] integerValue]+[add[@"l"] integerValue]),@"first":old[@"first"]?:@(now),@"last":@(now),@"apps":apps};
 }
 for(NSString *k in ids)if(ids[k].length&&known.count<400)known[k]=ids[k];
 for(NSString *host in hosts.allKeys)if(now-[hosts[host][@"last"] doubleValue]>MBX_ACTIVITY_MAX_AGE)[hosts removeObjectForKey:host];
 if(hosts.count>MBX_ACTIVITY_MAX_HOSTS){
  NSArray *oldest=[hosts keysSortedByValueUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [a[@"last"] compare:b[@"last"]];}];
  for(NSUInteger i=0;i<oldest.count-MBX_ACTIVITY_MAX_HOSTS;i++)[hosts removeObjectForKey:oldest[i]];
 }
 MBXActivityWrite(path,hosts,known);MBXShieldUnlock(lock);
}
// Called for every request the service answers or passes on. Counts in memory and writes at most every 5 seconds.
// `app` is @{name,id} from the app lookup, or nil when the app could not be told. `allowed` is NO for a blocked request.
static inline void MBXActivityNote(NSString *rawHost,NSDictionary *app,BOOL allowed){
 static NSMutableDictionary<NSString *,NSMutableDictionary *> *pending;static NSMutableDictionary<NSString *,NSString *> *pendingIDs;static dispatch_queue_t queue;static dispatch_once_t once;static double checked;static BOOL on;
 dispatch_once(&once,^{pending=[NSMutableDictionary dictionary];pendingIDs=[NSMutableDictionary dictionary];queue=dispatch_queue_create("one.myxxdev.mybloxx.activity",DISPATCH_QUEUE_SERIAL);});
 NSString *host=MBXActivityHost(rawHost);if(!host)return;
 NSString *name=[app[@"name"] isKindOfClass:NSString.class]&&[app[@"name"] length]&&[app[@"name"] length]<=60?app[@"name"]:@"Unknown app",*bundle=[app[@"id"] isKindOfClass:NSString.class]&&[app[@"id"] length]<=200?app[@"id"]:nil;
 dispatch_async(queue,^{
  double now=MBXShieldWall();if(now-checked>3||now<checked){on=MBXActivityEnabled();checked=now;}
  if(!on){[pending removeAllObjects];[pendingIDs removeAllObjects];return;}
  BOOL first=pending.count==0;NSMutableDictionary *e=pending[host];
  if(!e){if(pending.count>=MBX_ACTIVITY_MAX_HOSTS)return;e=[@{@"b":@0,@"a":@0,@"apps":[NSMutableDictionary dictionary]} mutableCopy];pending[host]=e;}
  NSString *key=allowed?@"a":@"b";e[key]=@([e[key] integerValue]+1);
  NSMutableDictionary *apps=e[@"apps"],*per=[apps[name] mutableCopy]?:[@{@"b":@0,@"a":@0} mutableCopy];per[key]=@([per[key] integerValue]+1);apps[name]=per;
  if(bundle)pendingIDs[name]=bundle;
  if(first)dispatch_after(dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC),queue,^{NSDictionary *batch=[pending copy],*ids=[pendingIDs copy];[pending removeAllObjects];[pendingIDs removeAllObjects];if(MBXActivityEnabled())MBXActivityMerge(MBXActivityFile(),batch,ids,MBXShieldWall());});
 });
}
// Newest first: @[@{host,b,a,first,last,apps}] (blocked count, allowed count, apps -> {b,a}).
static inline NSArray<NSDictionary *> *MBXActivityList(NSString *path,double now){
 NSDictionary *hosts=[MBXActivityRead(path)[@"hosts"] isKindOfClass:NSDictionary.class]?MBXActivityRead(path)[@"hosts"]:@{};
 NSMutableArray *out=[NSMutableArray array];
 for(NSString *h in hosts){NSDictionary *e=MBXActivityNorm(hosts[h]);if(!e||now-[e[@"last"] doubleValue]>MBX_ACTIVITY_MAX_AGE)continue;NSMutableDictionary *m=[e mutableCopy];m[@"host"]=h;[out addObject:m];}
 [out sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [b[@"last"] compare:a[@"last"]];}];return out;
}
static inline NSDictionary<NSString *,NSString *> *MBXActivityAppIDs(NSString *path){NSDictionary *ids=MBXActivityRead(path)[@"ids"];return [ids isKindOfClass:NSDictionary.class]?ids:@{};}
// How many allowed requests a record stands for. Requests that went through the blocker count as allowed; when none did, the name lookups the watcher saw
// are the allowed count. Every screen uses this one rule so the cards, the tiles and the lists always show the same numbers. `c` is a website record or one app's counts inside it.
static inline NSInteger MBXActivityAllowedCount(NSDictionary *c){NSInteger a=[c[@"a"] integerValue];return a>0?a:[c[@"l"] integerValue];}
// The apps seen in a list of websites: @[@{name,b,a,sites}], busiest first. `a` is the allowed count by the rule above.
static inline NSArray<NSDictionary *> *MBXActivityApps(NSArray<NSDictionary *> *hosts){
 NSMutableDictionary<NSString *,NSMutableDictionary *> *by=[NSMutableDictionary dictionary];
 for(NSDictionary *h in hosts)for(NSString *name in h[@"apps"]){
  NSDictionary *c=h[@"apps"][name];NSMutableDictionary *e=by[name]?:[@{@"name":name,@"b":@0,@"a":@0,@"sites":@0} mutableCopy];
  e[@"b"]=@([e[@"b"] integerValue]+[c[@"b"] integerValue]);e[@"a"]=@([e[@"a"] integerValue]+MBXActivityAllowedCount(c));e[@"sites"]=@([e[@"sites"] integerValue]+1);by[name]=e;
 }
 return [by.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *x,NSDictionary *y){
  NSInteger tx=[x[@"b"] integerValue]+[x[@"a"] integerValue],ty=[y[@"b"] integerValue]+[y[@"a"] integerValue];
  if(tx!=ty)return tx>ty?NSOrderedAscending:NSOrderedDescending;return [x[@"name"] compare:y[@"name"]];
 }];
}
static inline BOOL MBXActivityClear(NSString *path){int lock=MBXShieldLock(path);if(lock<0)return NO;[NSFileManager.defaultManager removeItemAtPath:path error:NULL];MBXShieldUnlock(lock);return YES;}
// Drops anything older than 24 hours. Safe to call any time; the list screen calls it so the file never holds stale names.
static inline void MBXActivityPrune(NSString *path,double now){
 if(![NSFileManager.defaultManager fileExistsAtPath:path])return;int lock=MBXShieldLock(path);if(lock<0)return;
 NSDictionary *root=MBXActivityRead(path);NSDictionary *stored=[root[@"hosts"] isKindOfClass:NSDictionary.class]?root[@"hosts"]:@{};NSMutableDictionary *hosts=[NSMutableDictionary dictionary];BOOL changed=NO;
 for(NSString *h in stored){NSDictionary *e=MBXActivityNorm(stored[h]);if(e&&now-[e[@"last"] doubleValue]<=MBX_ACTIVITY_MAX_AGE)hosts[h]=e;else changed=YES;}
 if(changed)MBXActivityWrite(path,hosts,[root[@"ids"] isKindOfClass:NSDictionary.class]?root[@"ids"]:@{});
 MBXShieldUnlock(lock);
}

// Totals for the cards: blocked, allowed (by the one rule above) and how many apps were seen.
static inline void MBXActivityTotals(NSArray<NSDictionary *> *hosts,NSInteger *blocked,NSInteger *allowed,NSInteger *apps){
 NSInteger b=0,a=0;for(NSDictionary *h in hosts){b+=[h[@"b"] integerValue];a+=MBXActivityAllowedCount(h);}
 if(blocked)*blocked=b;if(allowed)*allowed=a;if(apps)*apps=(NSInteger)MBXActivityApps(hosts).count;
}
