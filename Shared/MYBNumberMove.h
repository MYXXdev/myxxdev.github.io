#pragma once
// A number lives in one place: MYXX Shield or Private Calls, never both. These helpers answer "which one has it", carry Phone's Shield requests to
// SpringBoard (Phone may not write the Firewall file itself), and hand Settings a short list of recent callers for its add menu.
#import <Foundation/Foundation.h>
#import <notify.h>
#import "MYBFirewallStore.h"
#import "MYBFirewallRules.h"

#define MYB_NM_PHONE_DOMAIN CFSTR("com.apple.mobilephone")
#define MYB_NM_QUEUE CFSTR("MYBShieldQueue")
#define MYB_NM_RECENTS CFSTR("MYBRecentCallers")
#define MYB_NM_REQUEST "one.myxxdev.mybloxx.shield.request"

static inline NSDictionary *MYBNMEntry(NSString *file,NSString *key){return key.length?MYBPCEntryForKeyLoose(MYBPCEffective(MYBPCStoreLog(file),nil),key):nil;}
static inline NSArray *MYBNMPhoneArray(CFStringRef key){
 CFPreferencesAppSynchronize(MYB_NM_PHONE_DOMAIN);
 id value=CFBridgingRelease(CFPreferencesCopyAppValue(key,MYB_NM_PHONE_DOMAIN));
 return [value isKindOfClass:NSArray.class]?value:@[];
}
static inline void MYBNMPhoneSet(CFStringRef key,NSArray *value){
 CFPreferencesSetAppValue(key,(__bridge CFPropertyListRef)value,MYB_NM_PHONE_DOMAIN);CFPreferencesAppSynchronize(MYB_NM_PHONE_DOMAIN);
}
// Phone side: ask for one Shield change and wait until the store shows it.
static inline BOOL MYBNMRequestShield(NSString *file,NSString *key,NSString *display,NSString *action,BOOL on){
 double now=[NSDate date].timeIntervalSince1970;
 MYBNMPhoneSet(MYB_NM_QUEUE,@[@{@"k":key,@"d":display?:key,@"a":action,@"on":@(on),@"t":@(now)}]);
 notify_post(MYB_NM_REQUEST);
 BOOL ok=NO;NSDate *until=[NSDate dateWithTimeIntervalSinceNow:4];
 while(!ok&&until.timeIntervalSinceNow>0){
  [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.15]];
  NSDictionary *back=MYBPCRecordForKey(MYBPCStoreLog(file),key);
  ok=back&&[back[@"t"] doubleValue]>=now-0.001&&[back[@"on"] boolValue]==on;
 }
 MYBNMPhoneSet(MYB_NM_QUEUE,nil);
 return ok;
}
// SpringBoard side.
static inline void MYBNMListen(NSString *file){
 static int token;
 notify_register_dispatch(MYB_NM_REQUEST,&token,dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^(int t){
  (void)t;
  for(id r in MYBNMPhoneArray(MYB_NM_QUEUE)){
   if(![r isKindOfClass:NSDictionary.class]||![r[@"k"] isKindOfClass:NSString.class])continue;
   if(MYBFWStoreSet(file,r[@"k"],r[@"d"],r[@"a"],[r[@"on"] boolValue],[r[@"t"] doubleValue]))notify_post(MYB_FW_NOTIFY);
  }
 });
}
