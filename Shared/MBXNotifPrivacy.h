#pragma once
// Notification Privacy: Hide Preview and Silence Alerts, applied for the apps the person picked.
// Settings saves the two lists and posts MBX_NOTIF_NOTIFY. SpringBoard (which owns the notification service) then changes each picked app's own notification
// setting through iOS's settings gateway: "Hide Preview" sets Show Previews to Never, "Silence Alerts" turns only the notification sound off (banners, Lock Screen
// and Notification Center stay as they were). What each app was set to is saved first and put back exactly when the person turns the option off.
// A short result for every app is written to MBXNotifStatusFile() so Settings can say plainly whether it worked.
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <dlfcn.h>
#import "MBXWebsiteRules.h"
#import "MBXAppLockState.h"
#define MBX_NOTIF_NOTIFY "one.myxxdev.mybloxx.notifprivacy.changed"
static inline NSString *MBXNotifConfigFile(void){return MBXRuleFile(@"var/mobile/Library/Preferences/one.myxxdev.mybloxx.notifprivacy.plist");}
static inline NSString *MBXNotifOriginalsFile(void){return MBXRuleFile(@"var/mobile/Library/MYbloXXOne/NotifOriginals.plist");}
static inline NSString *MBXNotifStatusFile(void){return MBXRuleFile(@"var/mobile/Library/MYbloXXOne/NotifStatus.plist");}

// One app: read its settings, change them, save, read back. Returns @{@"preview":@"ok|failed|none",@"quiet":@"ok|failed|none"}.
static inline NSDictionary *MBXNotifApplyOne(id gateway,NSString *bundle,BOOL hide,BOOL quiet,NSMutableDictionary *originals){
 __block id info=nil;dispatch_semaphore_t got=dispatch_semaphore_create(0);
 SEL get=NSSelectorFromString(@"getSectionInfoForSectionID:withCompletion:");
 if(![gateway respondsToSelector:get])return @{@"preview":@"failed",@"quiet":@"failed"};
 void(^completion)(id)=^(id value){info=value;dispatch_semaphore_signal(got);};
 ((void(*)(id,SEL,id,id))objc_msgSend)(gateway,get,bundle,completion);
 if(dispatch_semaphore_wait(got,dispatch_time(DISPATCH_TIME_NOW,6*NSEC_PER_SEC))!=0||!info)return @{@"preview":@"failed",@"quiet":@"failed"};
 id copy=[info copy];if(!copy)return @{@"preview":@"failed",@"quiet":@"failed"};
 NSMutableDictionary *saved=[originals[bundle] mutableCopy]?:[NSMutableDictionary dictionary];
 NSString *preview=@"none",*quietResult=@"none";
 SEL getPreview=NSSelectorFromString(@"contentPreviewSetting"),setPreview=NSSelectorFromString(@"setContentPreviewSetting:");
 SEL getPush=NSSelectorFromString(@"pushSettings"),setPush=NSSelectorFromString(@"setPushSettings:");
 BOOL changed=NO;
 // Show Previews = Never. The value iOS uses for "Never" is asked from iOS itself (its own mapping to the public setting, where Never is 2); 3 is the fallback.
 if([copy respondsToSelector:getPreview]&&[copy respondsToSelector:setPreview]){
  long long now=((long long(*)(id,SEL))objc_msgSend)(copy,getPreview);
  if(hide){
   long long never=3;SEL map=NSSelectorFromString(@"uns_notificationSettingForBBSectionInfoSetting:");
   if([copy respondsToSelector:map]){for(long long v=0;v<=4;v++)if(((long long(*)(id,SEL,long long))objc_msgSend)(copy,map,v)==2){never=v;break;}}
   if(!saved[@"preview"])saved[@"preview"]=@(now);
   ((void(*)(id,SEL,long long))objc_msgSend)(copy,setPreview,never);changed=YES;
   preview=((long long(*)(id,SEL))objc_msgSend)(copy,getPreview)==never?@"ok":@"failed";
  }else if(saved[@"preview"]){
   ((void(*)(id,SEL,long long))objc_msgSend)(copy,setPreview,[saved[@"preview"] longLongValue]);changed=YES;
   [saved removeObjectForKey:@"preview"];preview=@"ok";
  }
 }else if(hide)preview=@"failed";
 // Silence Alerts = sounds only. The notification's sound is bit 2 of its push settings (badge 1, sound 2, alert 4), so only that bit is cleared and the banner,
 // Lock Screen and Notification Center settings stay exactly as the person had them.
 if([copy respondsToSelector:getPush]&&[copy respondsToSelector:setPush]){
  unsigned long long now=((unsigned long long(*)(id,SEL))objc_msgSend)(copy,getPush);
  if(quiet){
   if(!saved[@"push"])saved[@"push"]=@(now);
   ((void(*)(id,SEL,unsigned long long))objc_msgSend)(copy,setPush,now&~2ULL);changed=YES;
   quietResult=(((unsigned long long(*)(id,SEL))objc_msgSend)(copy,getPush)&2ULL)==0?@"ok":@"failed";
  }else if(saved[@"push"]){
   ((void(*)(id,SEL,unsigned long long))objc_msgSend)(copy,setPush,[saved[@"push"] unsignedLongLongValue]);changed=YES;
   [saved removeObjectForKey:@"push"];quietResult=@"ok";
  }
 }else if(quiet)quietResult=@"failed";
 if(changed){
  SEL set=NSSelectorFromString(@"setSectionInfo:forSectionID:");
  if([gateway respondsToSelector:set])((void(*)(id,SEL,id,id))objc_msgSend)(gateway,set,copy,bundle);
  else{preview=hide?@"failed":preview;quietResult=quiet?@"failed":quietResult;}
 }
 if(saved.count)originals[bundle]=saved;else [originals removeObjectForKey:bundle];
 return @{@"preview":preview,@"quiet":quietResult};
}

// Brings every app in line with the two lists. Run off the main thread; it waits for iOS to answer.
static inline void MBXNotifApplyAll(void){
 static dispatch_queue_t work,gatewayQueue;static dispatch_once_t once;
 dispatch_once(&once,^{work=dispatch_queue_create("one.myxxdev.mybloxx.notif.work",DISPATCH_QUEUE_SERIAL);gatewayQueue=dispatch_queue_create("one.myxxdev.mybloxx.notif.gateway",DISPATCH_QUEUE_SERIAL);});
 dispatch_async(work,^{@autoreleasepool{
  dlopen("/System/Library/PrivateFrameworks/BulletinBoard.framework/BulletinBoard",RTLD_LAZY);
  Class cls=NSClassFromString(@"BBSettingsGateway");
  NSDictionary *cfg=[NSDictionary dictionaryWithContentsOfFile:MBXNotifConfigFile()]?:@{};
  NSArray *h=[cfg[@"NotifHidePreviewApps"] isKindOfClass:NSArray.class]?cfg[@"NotifHidePreviewApps"]:@[],*q=[cfg[@"NotifSilenceApps"] isKindOfClass:NSArray.class]?cfg[@"NotifSilenceApps"]:@[];
  NSMutableDictionary *originals=[[NSDictionary dictionaryWithContentsOfFile:MBXNotifOriginalsFile()] mutableCopy]?:[NSMutableDictionary dictionary];
  NSMutableSet *targets=[NSMutableSet setWithArray:h];[targets addObjectsFromArray:q];[targets addObjectsFromArray:originals.allKeys];
  NSMutableDictionary *results=[NSMutableDictionary dictionary];
  id gateway=nil;
  if(cls){gateway=[cls alloc];SEL withQueue=NSSelectorFromString(@"initWithQueue:");gateway=[gateway respondsToSelector:withQueue]?((id(*)(id,SEL,id))objc_msgSend)(gateway,withQueue,gatewayQueue):[gateway init];}
  for(NSString *bundle in targets){
   if(![bundle isKindOfClass:NSString.class]||!MBXLockEligible(bundle))continue;
   results[bundle]=gateway?MBXNotifApplyOne(gateway,bundle,[h containsObject:bundle],[q containsObject:bundle],originals):@{@"preview":@"failed",@"quiet":@"failed"};
  }
  if([gateway respondsToSelector:NSSelectorFromString(@"invalidate")])((void(*)(id,SEL))objc_msgSend)(gateway,NSSelectorFromString(@"invalidate"));
  [originals writeToFile:MBXNotifOriginalsFile() atomically:YES];
  [@{@"time":@(NSDate.date.timeIntervalSince1970),@"service":@(gateway!=nil),@"apps":results} writeToFile:MBXNotifStatusFile() atomically:YES];
 }});
}
