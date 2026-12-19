#pragma once
// One. Vault: the list of apps the person has put in the vault, kept in one small preferences file next to the other private features' files.
// Nothing about an app is changed or copied: it stays installed with its data and sign-in. "Vaulted" only means MYbloXX® One. hides it and holds its
// notifications and launches until the vault itself opens it. Removing an app from the list (Restore App) or removing MYbloXX® One. puts everything back,
// because nothing outside this file is ever written.
#import <Foundation/Foundation.h>
#import <notify.h>
#import "MBXConnectivity.h"

#define MBX_VAULT_NOTIFY "one.myxxdev.mybloxx.appvault.changed"
static inline NSString *MBXVaultFile(void){return MBXRuleFile(@"var/mobile/Library/Preferences/one.myxxdev.mybloxx.appvault.plist");}
// What each process saw (which hooks attached, how the Home Screen was refreshed). Read-only evidence for Help & Repair, never required for anything.
static inline NSString *MBXVaultReportFile(void){return MBXRuleFile(@"var/mobile/Library/MYbloXXOne/AppVaultStatus.plist");}

static inline NSDictionary *MBXVaultConfig(void){return [NSDictionary dictionaryWithContentsOfFile:MBXVaultFile()]?:@{};}
static inline NSArray<NSString *> *MBXVaultAppsIn(NSDictionary *config){
 id list=config[@"Apps"];NSMutableArray *out=[NSMutableArray array];
 if([list isKindOfClass:NSArray.class])for(id one in list)if([one isKindOfClass:NSString.class]&&[one length]>=3&&![out containsObject:one])[out addObject:one];
 return out;
}
static inline NSString *MBXVaultNameIn(NSDictionary *config,NSString *bundle){
 id names=config[@"Names"];id name=[names isKindOfClass:NSDictionary.class]?names[bundle]:nil;return [name isKindOfClass:NSString.class]&&[name length]?name:bundle;
}
#define MBX_BROWSER_VISIBILITY_NOTIFY "one.myxxdev.mybloxx.browser.visibility"
// Closing a vaulted app when the person leaves it keeps it out of the app switcher. On unless switched off in the vault.
static inline BOOL MBXVaultCloseOnLeaveIn(NSDictionary *config){id value=config[@"CloseOnLeave"];return [value isKindOfClass:NSNumber.class]?[value boolValue]:YES;}
// An app extension or widget of a vaulted app (its identifier starts with the app's, then a dot) belongs to it.
static inline BOOL MBXVaultMatches(NSSet<NSString *> *set,NSString *bundle){
 if(!set.count||![bundle isKindOfClass:NSString.class]||bundle.length<3)return NO;
 if([set containsObject:bundle])return YES;
 for(NSString *one in set)if([bundle hasPrefix:[one stringByAppendingString:@"."]])return YES;
 return NO;
}
// The current set, cached; a change anywhere is announced with MBX_VAULT_NOTIFY and picked up on the next call. Never blocks on anything but one small file read.
static inline NSSet<NSString *> *MBXVaultSet(void){
 static NSSet *set;static BOOL dirty=YES;static int token=-1;static CFAbsoluteTime stamp;
 if(token<0){int t=0;if(notify_register_dispatch(MBX_VAULT_NOTIFY,&t,dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^(int n){(void)n;dirty=YES;})==NOTIFY_STATUS_OK)token=t;else token=0;}
 CFAbsoluteTime now=CFAbsoluteTimeGetCurrent();
 if(dirty||!set||now-stamp>10){dirty=NO;stamp=now;NSDictionary *config=MBXVaultConfig();NSMutableSet *all=[NSMutableSet setWithArray:MBXVaultAppsIn(config)];
  if([config[@"BrowserHidden"] boolValue])[all addObject:@"one.myxxdev.mybloxx.browser"];   // Extras > One. Browser: switched off, so it is hidden and cannot be opened
  set=all;}
 return set;
}
static inline BOOL MBXVaultWrite(NSDictionary *config){
 NSString *file=MBXVaultFile();[NSFileManager.defaultManager createDirectoryAtPath:file.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
 BOOL ok=[config writeToFile:file atomically:YES];if(ok)notify_post(MBX_VAULT_NOTIFY);return ok;
}
