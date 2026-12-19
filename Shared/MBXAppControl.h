#pragma once
#import <Foundation/Foundation.h>
#import "MBXAccelerationPolicy.h"
static inline BOOL MBXAppControlSelected(NSDictionary *prefs,NSString *app){
 return MBXAppControlServiceEnabled(prefs)&&app.length&&![app hasPrefix:@"__"]&&![app isEqual:@"com.apple.springboard"]&&![app isEqual:@"com.apple.Preferences"]&&MBXAppControlPaused(prefs,app);
}
static inline BOOL MBXAppControlBypassed(NSDictionary *session){return [session[@"active"] boolValue]&&![session[@"manualOverride"] boolValue];}
static inline NSDictionary *MBXAppControlPlan(NSDictionary *prefs,NSDictionary *previous,BOOL enabled,NSString *mode,NSString *app,NSDate *now){
 BOOL selected=MBXAppControlSelected(prefs,app),active=[previous[@"active"] boolValue];
 if(!selected)return @{@"action":active?@"restore":@"none",@"session":previous?:@{}};
 NSMutableDictionary *next=active?[previous mutableCopy]:[@{@"active":@YES,@"previousEnabled":@(enabled),@"previousMode":mode?:@"Default"} mutableCopy];
 next[@"app"]=app;next[@"lastSeen"]=now;
 return @{@"action":[next[@"manualOverride"] boolValue]?@"hold":@"bypass",@"session":next};
}
static inline BOOL MBXAppControlExpired(NSDictionary *session,NSDate *now){
 if(![session[@"active"] boolValue])return NO;NSDate *last=session[@"lastSeen"];
 return ![last isKindOfClass:NSDate.class]||[now timeIntervalSinceDate:last]>45||[now timeIntervalSinceDate:last]<0;
}
