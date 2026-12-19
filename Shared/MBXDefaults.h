#pragma once
// THE first-install baseline. Fresh-install initialisation, the UI's fallback for a preference that was never saved,
// and Restore Default Settings all read this one definition. Version it: a later release that adds a key adds an
// explicit migration (MBXDefaultsMigrationKeys) that fills only keys that are ABSENT; it never overwrites a saved value,
// including a saved NO.
#import <Foundation/Foundation.h>
#import "MBXRedirectPolicy.h"
#define MBX_DEFAULTS_VERSION 1
// Shield preferences (one.myxxdev.mybloxx.safariguard.plist). `Enabled` is Shield's master gate: Website Rules and
// popup blocking both require it, so one key covers "Shield protection" and "Website Rules".
static inline NSDictionary *MBXDefaultShield(void){
 return @{@"Enabled":@YES,@"BlockPopups":@YES,@"ShowBlocked":@YES,@"PopupMode":@"strict",
          @"RedirectAskAppStore":@YES,@"RedirectAskOtherApps":@NO,@"Blocked":@[],@"Allowed":@[],@"URLs":@[]}; // App Store questions on, other-app questions off; the older RedirectEnabled/RedirectOtherApps keys are no longer written
}
static inline NSDictionary *MBXDefaultProtection(void){return @{@"enabled":@YES,@"mode":@"Default"};}
static inline BOOL MBXDefaultAutomaticUpdates(void){return YES;}
// Control Centre module: shipped enabled (the bundle is installed in its active location). Supervision itself is
// ON by default (MBXDefaultSupervisionOn).
static inline BOOL MBXDefaultControlCenter(void){return YES;}
static inline BOOL MBXDefaultLegacySupervision(void){return NO;} // the settings transaction never carries supervision (see MBXDefaults.inc)
// Shipped on: applied right after the baseline, on a fresh install and by Restore Default Settings.
static inline BOOL MBXDefaultSupervisionOn(void){return YES;}
// Exit codes of restoredefaults / initdefaults beyond the ordinary failures (which mean "nothing changed").
//   90  applied, but with listed exceptions (see Defaults.plist "exceptions"): NOT a complete fresh-install reset
//   91  applied, then verification failed; the previous settings were put back (rolled back)
//   92  applied, then verification failed and the rollback also failed: settings are mixed; use Repair
#define MBX_DEFAULTS_PARTIAL 90
#define MBX_DEFAULTS_ROLLED_BACK 91
#define MBX_DEFAULTS_MIXED 92
static inline NSString *MBXShieldPopupMode(NSDictionary *saved){
 NSString *v=saved[@"PopupMode"];return [@[@"standard",@"strict"] containsObject:v]?v:MBXDefaultShield()[@"PopupMode"];
}
// Keys a release added after v1 and the value they get on UPGRADE only when absent. (None yet; v1 is the baseline.)
static inline NSDictionary *MBXDefaultsMigrationKeys(int fromVersion){(void)fromVersion;return @{};}
