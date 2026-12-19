#pragma once
// Advanced > Connectivity and Extra Privacy Protection: one small preference file each, every switch OFF unless it was turned on.
//   connectivity.plist   KeepHotspotActive   while Personal Hotspot has a connected device, holds a network-activity power assertion
//   privacy.plist        RecentlyDeletedPrivacy  five taps on the Recently Deleted title in Photos
//                        PrivateAlbum            five taps on Albums opens Private Album
//                        PrivateConversations    five taps on the Messages title opens the private list (Messages only)
//                        PrivateConversationsLock  ask for Face ID / passcode first. ...RestoreRequest: a number Settings changes to ask Messages to restore alerts
// A missing file, a missing key or a value that is not a number all mean OFF. Nothing here deletes or changes any Photos data or any
// restriction the system stored: the switches only decide whether the hooks act.
#import <Foundation/Foundation.h>
#import "MBXWebsiteRules.h"
#define MBX_CONN_KEY_HOTSPOT @"KeepHotspotActive"
#define MBX_PRIV_KEY_DELETED @"RecentlyDeletedPrivacy"
#define MBX_PRIV_KEY_ALBUM @"PrivateAlbum"
#define MBX_PRIV_KEY_ALBUM_LOCK @"PrivateAlbumLock"
#define MBX_PRIV_KEY_DELETED_LOCK @"RecentlyDeletedLock"
#define MBX_PRIV_KEY_MESSAGES @"PrivateConversations"
#define MBX_PRIV_KEY_MESSAGES_LOCK @"PrivateConversationsLock"
#define MBX_PRIV_KEY_CALLS_PASSCODE @"PrivateCallsAllowDevicePasscode"
#define MBX_PRIV_KEY_MESSAGES_PASSCODE @"PrivateConversationsAllowDevicePasscode"
#define MBX_PRIV_KEY_ALBUM_PASSCODE @"PrivateAlbumAllowDevicePasscode"
#define MBX_PRIV_KEY_DELETED_PASSCODE @"RecentlyDeletedAllowDevicePasscode"
#define MBX_PRIV_KEY_MESSAGES_RESTORE @"PrivateConversationsRestoreRequest"
// One switch for all four private areas. Features and locks are always on; only this is a choice.
#define MBX_PRIV_KEY_PASSCODE @"AllowDevicePasscode"

#define MBX_CONN_NOTIFY "one.myxxdev.mybloxx.connectivity.changed"
#define MBX_PRIV_NOTIFY "one.myxxdev.mybloxx.privacy.changed"
#define MBX_FW_NOTIFY "one.myxxdev.mybloxx.firewall.changed"
static inline NSString *MBXConnPrefsFile(void){return MBXRuleFile(@"var/mobile/Library/Preferences/one.myxxdev.mybloxx.connectivity.plist");}
static inline NSString *MBXPrivPrefsFile(void){return MBXRuleFile(@"var/mobile/Library/Preferences/one.myxxdev.mybloxx.privacy.plist");}
// Call Firewall: its own file, never shared with Private Calls' privacy.plist.
static inline NSString *MBXFirewallPrefsFile(void){return MBXRuleFile(@"var/mobile/Library/Preferences/one.myxxdev.mybloxx.firewall.plist");}
// Written by the tweaks, read by Settings. Separate files per process so two processes never write the same one.
static inline NSString *MBXHotspotStatusFile(void){return MBXRuleFile(@"var/mobile/Library/MYbloXXOne/HotspotStatus.plist");}
static inline NSString *MBXHotspotLogFile(void){return MBXRuleFile(@"var/mobile/Library/MYbloXXOne/HotspotSessions.log");}
static inline BOOL MBXConnFlag(NSDictionary *prefs,NSString *key){id value=[prefs objectForKey:key];return [value isKindOfClass:NSNumber.class]&&[value boolValue];}
static inline BOOL MBXConnFlagInFile(NSString *file,NSString *key){return MBXConnFlag([NSDictionary dictionaryWithContentsOfFile:file],key);}
// Allow Device Passcode, for every private area. Until the single switch has been used, an older per-area choice still counts.
static inline BOOL MBXPrivPasscodeAllowed(NSDictionary *prefs){
 id one=[prefs objectForKey:MBX_PRIV_KEY_PASSCODE];if([one isKindOfClass:NSNumber.class])return [one boolValue];
 return MBXConnFlag(prefs,MBX_PRIV_KEY_DELETED_PASSCODE)||MBXConnFlag(prefs,MBX_PRIV_KEY_ALBUM_PASSCODE)||MBXConnFlag(prefs,MBX_PRIV_KEY_CALLS_PASSCODE)||MBXConnFlag(prefs,MBX_PRIV_KEY_MESSAGES_PASSCODE);
}
static inline BOOL MBXPrivPasscodeAllowedInFile(NSString *file){return MBXPrivPasscodeAllowed([NSDictionary dictionaryWithContentsOfFile:file]);}
// Read-modify-write: every other key in the file is kept. NO means nothing was changed.
static inline BOOL MBXConnWriteFlag(NSString *file,NSString *key,BOOL on){
 NSMutableDictionary *current=[[NSDictionary dictionaryWithContentsOfFile:file] mutableCopy]?:[NSMutableDictionary dictionary];
 [current setObject:@(on) forKey:key];
 return [current writeToFile:file atomically:YES];
}
// What Personal Hotspot looks like right now, and whether MYbloXX® One. should be holding. Pure: the same inputs always give the same answer.
//   Hold only while the switch is on, the hotspot is up AND at least one device is connected. Anything unknown (the client count could not
//   be read) is NOT a reason to hold.
static inline BOOL MBXHotspotShouldHold(BOOL switchOn,BOOL hotspotUp,NSInteger clients){return switchOn&&hotspotUp&&clients>0;}
