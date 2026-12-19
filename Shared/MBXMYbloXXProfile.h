#pragma once
// Is a MYbloXX® One. profile installed on this iPhone, and can it be removed? One answer for every screen, so the status, the Legacy Mode
// page, the supervision message and the welcome screen never disagree. It covers both kinds: the profiles this tweak hands to iOS
// (Legacy Mode) and the original MYbloXX® One. profiles a person installed by hand before the tweak existed. Both carry the project's
// identifier namespace or its organisation, so recognising them needs no profile contents.
// Only the Settings process may ask iOS for profiles; anywhere else the answer is "unknown" and nothing is guessed.
#import <Foundation/Foundation.h>
#import "MBXProfileService.h"

static inline BOOL MBXProfileIsMYbloXXOrganisation(NSString *org){
 if(![org isKindOfClass:NSString.class])return NO;
 return [[org stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] hasPrefix:@"MYXXdev"];
}
// YES for an identifier that belongs to the project's namespace.
static inline BOOL MBXProfileIdentifierIsMYbloXX(NSString *identifier){return [identifier isKindOfClass:NSString.class]&&[identifier hasPrefix:@"net.myxxdev."];}
// {known: Bool, installed: Bool, identifier: String}. known is NO when iOS would not list profiles to this process.
// The slow part is asking iOS, so MBXInstalledMYbloXXProfile never waits for it: it answers from the last result (or "not known yet") and refreshes in
// the background, then posts MBXProfileStateChanged on the main queue when the answer changed. Settings opens instantly and corrects itself a moment later.
static NSDictionary *gMBXProfileCache;static double gMBXProfileCacheAt;static BOOL gMBXProfileRefreshing;
static inline NSDictionary *MBXInstalledMYbloXXProfileSync(void){
 NSArray *list=MBXServiceList();NSDictionary *result;
 if(!list)result=@{@"known":@NO,@"installed":@NO,@"identifier":@""};
 else{
  NSString *found=nil;
  for(id item in list){
   if(![item isKindOfClass:NSString.class])continue;
   if(MBXProfileIdentifierIsMYbloXX(item)){found=item;break;}
   NSDictionary *d=MBXServiceDescribe(item);
   NSString *name=[d[@"displayName"] isKindOfClass:NSString.class]?d[@"displayName"]:@"";
   if(MBXProfileIsMYbloXXOrganisation(d[@"organization"])||[name.lowercaseString containsString:@"mybloxx"]){found=item;break;}
  }
  result=@{@"known":@YES,@"installed":@(found!=nil),@"identifier":found?:@""};
 }
 return result;
}
#define MBXProfileStateChanged @"MBXProfileStateChanged"
static inline NSDictionary *MBXInstalledMYbloXXProfile(void){
 static NSLock *lock;static dispatch_once_t once;dispatch_once(&once,^{lock=[NSLock new];});
 [lock lock];double now=NSDate.date.timeIntervalSince1970;NSDictionary *hit=gMBXProfileCache;
 BOOL stale=!hit||now-gMBXProfileCacheAt>3||now<gMBXProfileCacheAt;BOOL start=stale&&!gMBXProfileRefreshing;if(start)gMBXProfileRefreshing=YES;
 [lock unlock];
 if(start)dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
  NSDictionary *fresh=MBXInstalledMYbloXXProfileSync();
  [lock lock];BOOL changed=![fresh isEqual:gMBXProfileCache];gMBXProfileCache=fresh;gMBXProfileCacheAt=NSDate.date.timeIntervalSince1970;gMBXProfileRefreshing=NO;[lock unlock];
  if(changed)dispatch_async(dispatch_get_main_queue(),^{[NSNotificationCenter.defaultCenter postNotificationName:MBXProfileStateChanged object:nil];});
 });
 return hit?:@{@"known":@NO,@"installed":@NO,@"identifier":@""};
}
static inline void MBXForgetInstalledMYbloXXProfile(void){gMBXProfileCache=nil;} // the next call reads iOS again
// Removes every MYbloXX® One. profile, then reads iOS again. Blocks up to ~20 s per profile, so call it off the main queue.
// removed: at least one profile was taken away. gone: nothing MYbloXX® One. is installed any more.
static inline void MBXRemoveMYbloXXProfiles(BOOL *removed,BOOL *gone){
 BOOL did=NO;
 for(NSString *i in (MBXServiceList()?:@[])){
  if(![i isKindOfClass:NSString.class])continue;
  BOOL ours=MBXProfileIdentifierIsMYbloXX(i);
  if(!ours){NSDictionary *d=MBXServiceDescribe(i);ours=MBXProfileIsMYbloXXOrganisation(d[@"organization"])||[[d[@"displayName"] description].lowercaseString containsString:@"mybloxx"];}
  if(!ours)continue;
  MBXServiceRemove(i);did=YES;
 }
 usleep(400000);
 NSArray *after=MBXServiceList();BOOL clear=YES;
 for(NSString *i in (after?:@[]))if(MBXProfileIdentifierIsMYbloXX(i))clear=NO;
 MBXForgetInstalledMYbloXXProfile();
 if(removed)*removed=did;if(gone)*gone=after!=nil&&clear;
}
