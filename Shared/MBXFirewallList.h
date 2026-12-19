#pragma once
// Hands the Firewall's list and settings to the call service, the exact same way MBXCallServiceList.h already does for Private Calls: a system
// notification mailbox (the call service may not read the preference file) plus a live write through the preference service itself (a direct file
// write leaves callservicesd's own cached copy stale until a userspace reboot; writing through CFPreferences does not). Its own domain and mailbox
// name, so the two features' live channels can never collide or overwrite one another. The actual text format lives in MBXFirewallWire.h, which has
// no CFPreferences or notify.h dependency and so is what the desktop tests exercise directly.
#import <Foundation/Foundation.h>
#import "MBXFirewallWire.h"
#import "MBXCallServiceChannel.h"
#define MBX_FWL_NAME @"one.myxxdev.mybloxx.fwl.%u"
#define MBX_FWL_NEED "one.myxxdev.mybloxx.fwl.need"
#define MBX_FWL_LIVE_DOMAIN CFSTR("one.myxxdev.mybloxx.firewall.live")
#define MBX_FWL_LIVE_KEY CFSTR("List")

static inline void MBXFWLPublish(NSString *file){
 @autoreleasepool{
  if(!file.length)return;
  if(![NSFileManager.defaultManager fileExistsAtPath:file]){
   NSDictionary *empty=MBXFWSettingsDefaults();
   if(![empty writeToFile:file atomically:YES])return;
  }
  NSString *text=MBXFWPublishedText(file);
  MBXCSCPublishIn(MBX_FWL_NAME,text);
  id old=CFBridgingRelease(CFPreferencesCopyValue(MBX_FWL_LIVE_KEY,MBX_FWL_LIVE_DOMAIN,kCFPreferencesCurrentUser,kCFPreferencesAnyHost));
  if(![old isEqual:text]){
   CFPreferencesSetValue(MBX_FWL_LIVE_KEY,(__bridge CFPropertyListRef)text,MBX_FWL_LIVE_DOMAIN,kCFPreferencesCurrentUser,kCFPreferencesAnyHost);
   CFPreferencesSynchronize(MBX_FWL_LIVE_DOMAIN,kCFPreferencesCurrentUser,kCFPreferencesAnyHost);
  }
 }
}
static inline NSString *MBXFWLReadPublished(void){
 id live=CFBridgingRelease(CFPreferencesCopyValue(MBX_FWL_LIVE_KEY,MBX_FWL_LIVE_DOMAIN,kCFPreferencesCurrentUser,kCFPreferencesAnyHost));
 if([live isKindOfClass:NSString.class]&&[(NSString *)live length])return live;
 return MBXCSCReadFrom(MBX_FWL_NAME);
}
