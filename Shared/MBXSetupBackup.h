#pragma once
#import "MBXWatch.h"
#import "MBXRuleStore.h"
#import "MBXOptions.h"
#import "MBXTransport.h"
#import "MBXShield.h"
#import "MBXConnectivity.h"
#import "MBXPrivateCalls.h"
#import "MBXFirewallStore.h"
#import "MBXMessageFirewallStore.h"
#import "MBXCleanupRules.h"
#import <sys/stat.h>
#import <unistd.h>
#import <errno.h>
static inline NSArray *MBXHistoricalNames(void){return @[@"MYbloXX",@"MYbloXXTest",@"MYbloXXallowFB",@"MYbloXXallowY",@"MYbloXXnoApple",@"MYbloXXnoFB",@"MYbloXXnoSocials",@"MYbloXXnoXXX"];}
static inline NSArray *MBXSetupModes(void){return [MBXModeIDs() arrayByAddingObjectsFromArray:@[@"MYbloXX",@"MYbloXXTest",@"MYbloXXallowFB",@"MYbloXXallowY",@"MYbloXXnoApple",@"MYbloXXnoFB",@"MYbloXXnoSocials",@"MYbloXXnoXXX"]];}
// Backup format 2 keeps settings only: the rules themselves are generated on the device from the canonical rules, so the
// mode PACs are not part of a backup. The only PAC a backup may carry is the user's Proxy Override ("Custom"). Format 1
// backups (which embedded the historical PACs) stay readable; their mode PACs are ignored on restore. A COMPLETE set of mode
// PACs is accepted only from the factory reset path, which installs the bundled rules.
static inline BOOL MBXSetupHasAllModes(NSDictionary *pacs){for(NSString *name in MBXSetupModes())if(!pacs[name])return NO;return YES;}
static inline BOOL MBXSetupHasLegacySet(NSDictionary *pacs){for(NSString *name in @[@"Default",@"allowY",@"blockAdSense",@"blockApple",@"blockSocials",@"blockXXX"])if(!pacs[name])return NO;for(NSString *name in MBXHistoricalNames())if(!pacs[name])return NO;return YES;}
static inline NSString *MBXSetupLivePAC(NSString *base,NSDictionary *rules){if([base hasPrefix:@"function FindProxyForURL(url,host){return \"PROXY "]||[base hasPrefix:@"// MYbloXX Proxy Override\n"])return base;NSString *text=MBXUserRulesPAC(base,rules[@"blocked"],rules[@"allowed"]);return text?MBXWatchWrap(MBXTransportPACText(text),MBXWatchStoredMillis()):nil;}
static inline BOOL MBXSetupBool(id value){return [value isKindOfClass:NSNumber.class] && ([value isEqual:@0] || [value isEqual:@1]);}
static inline BOOL MBXSetupScalarDictionary(id value,NSUInteger limit){
 if(![value isKindOfClass:NSDictionary.class] || [value count]>limit)return NO;
 for(id key in value){id v=value[key];if(![key isKindOfClass:NSString.class]||[key length]>512)return NO;if(![v isKindOfClass:NSNumber.class] && !([v isKindOfClass:NSString.class]&&[v length]<=2048))return NO;}
 return YES;
}
static inline BOOL MBXSetupShieldValid(id value){
 if(![value isKindOfClass:NSDictionary.class] || [value count]>32)return NO;
 for(NSString *key in @[@"Blocked",@"Allowed"])if(value[key]&&!MBXRuleArray(value[key]))return NO;
 for(NSString *key in @[@"Enabled",@"BlockPopups",@"ShowBlocked",@"RedirectEnabled",@"RedirectOtherApps",@"RedirectAskAppStore",@"RedirectAskOtherApps"])if(value[key]&&!MBXSetupBool(value[key]))return NO;
 if(value[@"PopupMode"]&&![@[@"standard",@"strict"] containsObject:value[@"PopupMode"]])return NO;
 NSArray *urls=value[@"URLs"];if(urls && (![urls isKindOfClass:NSArray.class]||urls.count>20000))return NO;
 for(id text in urls){if(![text isKindOfClass:NSString.class]||[text length]>2048)return NO;NSURLComponents *u=[NSURLComponents componentsWithString:text];if(![@[@"http",@"https"] containsObject:u.scheme]||!u.host.length||u.user.length||u.password.length)return NO;}
 NSDictionary *apps=value[@"RedirectApps"];if(apps && (![apps isKindOfClass:NSDictionary.class]||apps.count>5000))return NO;
 for(id key in apps)if(![key isKindOfClass:NSString.class]||[key length]>255||!MBXSetupBool(apps[key]))return NO;
 NSSet *known=[NSSet setWithArray:@[@"Blocked",@"Allowed",@"URLs",@"Enabled",@"BlockPopups",@"ShowBlocked",@"RedirectEnabled",@"RedirectApps",@"RedirectOtherApps",@"RedirectAskAppStore",@"RedirectAskOtherApps",@"PopupMode"]];
 for(NSString *key in value)if(![known containsObject:key])return NO;
 return YES;
}
// The on-device state for Private Albums, Private Messages, Recently Deleted and Private Calls: the simple on/off/lock/passcode
// switches, plus the actual Private Calls log (which numbers are private: the one part of this file that is content, not configuration).
// Optional on an older backup; a backup made before this existed leaves the device's current privacy.plist alone on restore.
static inline BOOL MBXSetupPrivacyValid(id value){
 if(![value isKindOfClass:NSDictionary.class] || [value count]>48)return NO;
 NSSet *boolKeys=[NSSet setWithArray:@[MBX_PRIV_KEY_DELETED,MBX_PRIV_KEY_ALBUM,MBX_PRIV_KEY_ALBUM_LOCK,MBX_PRIV_KEY_DELETED_LOCK,MBX_PRIV_KEY_MESSAGES,MBX_PRIV_KEY_MESSAGES_LOCK,MBX_PRIV_KEY_CALLS_PASSCODE,MBX_PRIV_KEY_MESSAGES_PASSCODE,MBX_PRIV_KEY_ALBUM_PASSCODE,MBX_PRIV_KEY_DELETED_PASSCODE,MBX_PRIV_KEY_PASSCODE,MBX_PC_KEY_SWITCH]];
 for(NSString *key in boolKeys)if(value[key]&&!MBXSetupBool(value[key]))return NO;
 if(value[MBX_PRIV_KEY_MESSAGES_RESTORE]&&![value[MBX_PRIV_KEY_MESSAGES_RESTORE] isKindOfClass:NSNumber.class])return NO;
 if(value[MBX_PC_KEY_VERSION]&&![value[MBX_PC_KEY_VERSION] isKindOfClass:NSNumber.class])return NO;
 NSArray *log=value[MBX_PC_KEY_LOG];
 if(log){if(![log isKindOfClass:NSArray.class]||log.count>MBX_PC_MAX_RECORDS)return NO;for(id r in log)if(!MBXPCRecordValid(r))return NO;}
 NSSet *known=[boolKeys setByAddingObjectsFromArray:@[MBX_PRIV_KEY_MESSAGES_RESTORE,MBX_PC_KEY_VERSION,MBX_PC_KEY_LOG]];
 for(NSString *key in value)if(![known containsObject:key])return NO;
 return YES;
}
// The on-device state for Call Firewall (firewall.plist): switch, Allow List Mode, default/unknown/international actions, junk-caller flags,
// number ranges, and the per-number log (same {k,d,a,t,on} shape Private Calls uses). Optional on an older backup, same as "privacy" above.
static inline BOOL MBXSetupFirewallValid(id value){
 if(![value isKindOfClass:NSDictionary.class] || [value count]>24)return NO;
 NSSet *boolKeys=[NSSet setWithArray:@[MBX_FW_KEY_SWITCH,MBX_FW_KEY_ALLOWLIST,MBX_FW_KEY_INTL_BLOCK,MBX_FW_KEY_JUNKCALLERS_ON,MBX_FW_KEY_JUNKREPORTED_ON,MBX_FW_KEY_NOTIFY_ON]];
 for(NSString *key in boolKeys)if(value[key]&&!MBXSetupBool(value[key]))return NO;
 NSSet *actionKeys=[NSSet setWithArray:@[MBX_FW_KEY_DEFAULT_ACTION,MBX_FW_KEY_UNKNOWN_ACTION,MBX_FW_KEY_INTL_ACTION,MBX_FW_KEY_JUNKCALLERS_ACTION]];
 for(NSString *key in actionKeys)if(value[key]&&(![value[key] isKindOfClass:NSString.class]||[(NSString *)value[key] length]>32))return NO;
 NSArray *log=value[MBX_PC_KEY_LOG];
 if(log){if(![log isKindOfClass:NSArray.class]||log.count>MBX_PC_MAX_RECORDS)return NO;for(id r in log)if(!MBXPCRecordValid(r))return NO;}
 NSArray *ranges=value[MBX_FW_KEY_RANGES];
 if(ranges){
  if(![ranges isKindOfClass:NSArray.class]||ranges.count>MBX_FW_MAX_RANGES)return NO;
  for(id r in ranges){
   if(![r isKindOfClass:NSDictionary.class])return NO;
   NSString *prefix=[r objectForKey:@"prefix"];if(![prefix isKindOfClass:NSString.class]||prefix.length<2||prefix.length>16)return NO;
   id action=[r objectForKey:@"a"];if(action&&(![action isKindOfClass:NSString.class]||[(NSString *)action length]>32))return NO;
  }
 }
 id appCalls=value[@"FirewallAppCalls"];
 if(appCalls){
  if(![appCalls isKindOfClass:NSArray.class]||[appCalls count]>500)return NO;
  for(id b in appCalls)if(![b isKindOfClass:NSString.class]||[b length]>200)return NO;
 }
 NSSet *known=[[boolKeys setByAddingObjectsFromArray:actionKeys.allObjects] setByAddingObjectsFromArray:@[MBX_PC_KEY_LOG,MBX_FW_KEY_RANGES,@"FirewallAppCalls"]];
 for(NSString *key in value)if(![known containsObject:key])return NO;
 return YES;
}
// Same checks as MBXSetupFirewallValid, same order, but names which specific thing failed -- so a count limit or a stray key can be
// pinned down without needing the device to reproduce it on. Only called after MBXSetupFirewallValid already said NO.
static inline NSString *MBXFirewallInvalidReason(id value){
 if(![value isKindOfClass:NSDictionary.class])return @"it isn't a dictionary";
 if([value count]>24)return [NSString stringWithFormat:@"it has too many entries (%lu, limit 24)",(unsigned long)[value count]];
 NSSet *boolKeys=[NSSet setWithArray:@[MBX_FW_KEY_SWITCH,MBX_FW_KEY_ALLOWLIST,MBX_FW_KEY_INTL_BLOCK,MBX_FW_KEY_JUNKCALLERS_ON,MBX_FW_KEY_JUNKREPORTED_ON,MBX_FW_KEY_NOTIFY_ON]];
 for(NSString *key in boolKeys)if(value[key]&&!MBXSetupBool(value[key]))return [NSString stringWithFormat:@"the \"%@\" switch isn't a plain on/off value",key];
 NSSet *actionKeys=[NSSet setWithArray:@[MBX_FW_KEY_DEFAULT_ACTION,MBX_FW_KEY_UNKNOWN_ACTION,MBX_FW_KEY_INTL_ACTION,MBX_FW_KEY_JUNKCALLERS_ACTION]];
 for(NSString *key in actionKeys)if(value[key]&&(![value[key] isKindOfClass:NSString.class]||[(NSString *)value[key] length]>32))return [NSString stringWithFormat:@"the \"%@\" action is invalid",key];
 NSArray *log=value[MBX_PC_KEY_LOG];
 if(log){
  if(![log isKindOfClass:NSArray.class])return @"the saved-number list isn't a list";
  if(log.count>MBX_PC_MAX_RECORDS)return [NSString stringWithFormat:@"the saved-number list has too many entries (%lu, limit %d)",(unsigned long)log.count,MBX_PC_MAX_RECORDS];
  for(id r in log)if(!MBXPCRecordValid(r))return @"a saved number's record is malformed";
 }
 NSArray *ranges=value[MBX_FW_KEY_RANGES];
 if(ranges){
  if(![ranges isKindOfClass:NSArray.class])return @"the number-range list isn't a list";
  if(ranges.count>MBX_FW_MAX_RANGES)return [NSString stringWithFormat:@"the number-range list has too many entries (%lu, limit %d)",(unsigned long)ranges.count,MBX_FW_MAX_RANGES];
  for(id r in ranges){
   if(![r isKindOfClass:NSDictionary.class])return @"a saved number range isn't a dictionary";
   NSString *prefix=[r objectForKey:@"prefix"];if(![prefix isKindOfClass:NSString.class]||prefix.length<2||prefix.length>16)return [NSString stringWithFormat:@"a saved number range's prefix is invalid (\"%@\")",prefix];
   id action=[r objectForKey:@"a"];if(action&&(![action isKindOfClass:NSString.class]||[(NSString *)action length]>32))return @"a saved number range's action is invalid";
  }
 }
 NSSet *known=[[boolKeys setByAddingObjectsFromArray:actionKeys.allObjects] setByAddingObjectsFromArray:@[MBX_PC_KEY_LOG,MBX_FW_KEY_RANGES,@"FirewallAppCalls"]];
 for(NSString *key in value)if(![known containsObject:key])return [NSString stringWithFormat:@"an unrecognized key is present (\"%@\")",key];
 return @"it passed every check (please report this)";
}
// The on-device state for Message Firewall (msgfirewall.plist): switch, the three sender/keyword/allowed lists (same {k,d,t,on} record
// shape as a Private Calls record, minus the action), the bundled scam-pattern category flags, and the log-bodies flag.
static inline BOOL MBXSetupMessageFirewallValid(id value){
 if(![value isKindOfClass:NSDictionary.class] || [value count]>12)return NO;
 NSSet *boolKeys=[NSSet setWithArray:@[MBX_MF_KEY_SWITCH,MBX_MF_KEY_PATTERNS_JUNK,MBX_MF_KEY_PATTERNS_PROMOTION,MBX_MF_KEY_PATTERNS_TRANSACTION,MBX_MF_KEY_LOGBODIES,MBX_MF_KEY_NOTIFY_ON]];
 for(NSString *key in boolKeys)if(value[key]&&!MBXSetupBool(value[key]))return NO;
 NSSet *listKeys=[NSSet setWithArray:@[MBX_MF_KEY_SENDERS,MBX_MF_KEY_KEYWORDS,MBX_MF_KEY_ALLOWED]];
 for(NSString *key in listKeys){
  NSArray *list=value[key];
  if(list){if(![list isKindOfClass:NSArray.class]||list.count>MBX_MF_MAX_KEYWORDS)return NO;for(id r in list)if(!MBXPCRecordValid(r))return NO;}
 }
 NSSet *known=[boolKeys setByAddingObjectsFromArray:listKeys.allObjects];
 for(NSString *key in value)if(![known containsObject:key])return NO;
 return YES;
}
// Same idea as MBXFirewallInvalidReason, for Message Firewall. Only called after MBXSetupMessageFirewallValid already said NO.
static inline NSString *MBXMessageFirewallInvalidReason(id value){
 if(![value isKindOfClass:NSDictionary.class])return @"it isn't a dictionary";
 if([value count]>12)return [NSString stringWithFormat:@"it has too many entries (%lu, limit 12)",(unsigned long)[value count]];
 NSSet *boolKeys=[NSSet setWithArray:@[MBX_MF_KEY_SWITCH,MBX_MF_KEY_PATTERNS_JUNK,MBX_MF_KEY_PATTERNS_PROMOTION,MBX_MF_KEY_PATTERNS_TRANSACTION,MBX_MF_KEY_LOGBODIES,MBX_MF_KEY_NOTIFY_ON]];
 for(NSString *key in boolKeys)if(value[key]&&!MBXSetupBool(value[key]))return [NSString stringWithFormat:@"the \"%@\" switch isn't a plain on/off value",key];
 NSSet *listKeys=[NSSet setWithArray:@[MBX_MF_KEY_SENDERS,MBX_MF_KEY_KEYWORDS,MBX_MF_KEY_ALLOWED]];
 for(NSString *key in listKeys){
  NSArray *list=value[key];
  if(list){
   if(![list isKindOfClass:NSArray.class])return [NSString stringWithFormat:@"the \"%@\" list isn't a list",key];
   if(list.count>MBX_MF_MAX_KEYWORDS)return [NSString stringWithFormat:@"the \"%@\" list has too many entries (%lu, limit %d)",key,(unsigned long)list.count,MBX_MF_MAX_KEYWORDS];
   for(id r in list)if(!MBXPCRecordValid(r))return [NSString stringWithFormat:@"an entry in the \"%@\" list is malformed",key];
  }
 }
 NSSet *known=[boolKeys setByAddingObjectsFromArray:listKeys.allObjects];
 for(NSString *key in value)if(![known containsObject:key])return [NSString stringWithFormat:@"an unrecognized key is present (\"%@\")",key];
 return @"it passed every check (please report this)";
}
// The on-device state for Safari Cleanup (cleanup.plist): the four hide switches, the pause-until timestamp, and the site exception list.
static inline BOOL MBXSetupCleanupValid(id value){
 if(![value isKindOfClass:NSDictionary.class] || [value count]>12)return NO;
 for(NSString *key in @[@"CleanupCookies",@"CleanupOpenInApp",@"CleanupChat",@"CleanupNewsletter"])if(value[key]&&!MBXSetupBool(value[key]))return NO;
 if(value[@"CleanupPausedUntil"]&&![value[@"CleanupPausedUntil"] isKindOfClass:NSNumber.class])return NO;
 NSArray *exceptions=value[@"CleanupExceptions"];
 if(exceptions){if(![exceptions isKindOfClass:NSArray.class]||exceptions.count>500)return NO;for(id host in exceptions)if(![host isKindOfClass:NSString.class]||[(NSString *)host length]>255)return NO;}
 NSSet *known=[NSSet setWithArray:@[@"CleanupCookies",@"CleanupOpenInApp",@"CleanupChat",@"CleanupNewsletter",@"CleanupPausedUntil",@"CleanupExceptions"]];
 for(NSString *key in value)if(![known containsObject:key])return NO;
 return YES;
}
static inline BOOL MBXSetupFormatSupported(id format){
 return [@"one.myxxdev.mybloxx.setup" isEqual:format] || [@"net.myxxdev.mybloxx.setup" isEqual:format];
}
static inline BOOL MBXSetupValid(id value,BOOL(^validatePAC)(NSData *)){
 if(![value isKindOfClass:NSDictionary.class]||!MBXSetupFormatSupported(value[@"format"])||!([value[@"version"] isEqual:@1]||[value[@"version"] isEqual:@2]))return NO;
 NSDictionary *protection=value[@"protection"],*components=value[@"components"],*supervision=value[@"legacySupervision"],*pacs=value[@"pacs"];
 if(![protection isKindOfClass:NSDictionary.class]||!([@"Custom" isEqual:protection[@"mode"]]||MBXModeIDValid(protection[@"mode"]))||!MBXSetupBool(protection[@"enabled"]))return NO;
 // The saved summary, when present, must be the one the identifier stands for (a hand-edited mismatch is refused).
 if(protection[@"summary"]&&(![protection[@"summary"] isKindOfClass:NSString.class]||(MBXModeIDValid(protection[@"mode"])&&![protection[@"summary"] isEqual:MBXModeSummary(protection[@"mode"])])))return NO;
 if(!MBXValidRuleDictionary(value[@"rules"])||!MBXSetupShieldValid(value[@"shield"])||!MBXSetupScalarDictionary(value[@"speedyAds"],10000)||!MBXSetupScalarDictionary(value[@"preferences"],64)||!MBXSetupBool(value[@"automaticUpdates"]))return NO;
 if(value[@"privacy"]&&!MBXSetupPrivacyValid(value[@"privacy"]))return NO;
 if(value[@"callFirewall"]&&!MBXSetupFirewallValid(value[@"callFirewall"]))return NO;
 if(value[@"messageFirewall"]&&!MBXSetupMessageFirewallValid(value[@"messageFirewall"]))return NO;
 if(value[@"browserCleanup"]&&!MBXSetupCleanupValid(value[@"browserCleanup"]))return NO;
 for(NSString *key in value[@"preferences"])if(![key hasPrefix:@"MYB2-"])return NO;
 if(value[@"preferences"][@"MYB2-proxy"] && ![value[@"preferences"][@"MYB2-proxy"] isKindOfClass:NSString.class])return NO;
 if(value[@"shieldPermissions"]&&!MBXShieldValidatedPermanent(value[@"shieldPermissions"]))return NO;
 if(![components isKindOfClass:NSDictionary.class]||!MBXSetupBool(components[@"ControlCenter"]))return NO;
 if(![supervision isKindOfClass:NSDictionary.class]||!MBXSetupBool(supervision[@"enabled"]))return NO;
 if([supervision[@"enabled"] boolValue]){
  NSDictionary *record=supervision[@"record"];
  if(![record isKindOfClass:NSDictionary.class]||![record[@"owner"] isEqual:@"net.myxxdev.mybloxx"]||!MBXSetupBool(record[@"hadValue"])||![supervision[@"device"] isKindOfClass:NSString.class]||[supervision[@"device"] length]>255)return NO;
  if(![supervision[@"fingerprint"] isKindOfClass:NSString.class]||[supervision[@"fingerprint"] length]!=64||[supervision[@"fingerprint"] rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"].invertedSet].location!=NSNotFound)return NO;
  for(NSString *key in @[@"createdFile",@"value"])if(record[key]&&!MBXSetupBool(record[key]))return NO;
 }
 if(pacs&&![pacs isKindOfClass:NSDictionary.class])return NO;
 NSUInteger total=0;NSSet *names=[NSSet setWithArray:[MBXSetupModes() arrayByAddingObject:@"Custom"]];
 BOOL v2=[value[@"version"] isEqual:@2];
 if(pacs.count){
  BOOL customOnly=pacs.count==1&&pacs[@"Custom"];
  // version 2: Custom only, or the complete bundled set (factory reset); version 1: the historical set (+Custom) or complete.
  if(!customOnly&&!MBXSetupHasAllModes(pacs)&&(v2||!MBXSetupHasLegacySet(pacs)))return NO;
  for(NSString *name in pacs){NSData *data=pacs[name];if(![names containsObject:name]||![data isKindOfClass:NSData.class]||data.length>2*1024*1024||!validatePAC(data))return NO;total+=data.length;}
 }
 if(total>30*1024*1024)return NO;
 // An active historical Custom mode always needs a restorable source.
 return ![protection[@"mode"] isEqual:@"Custom"] || pacs[@"Custom"]!=nil;
}
// Same checks as MBXSetupValid, same order, but names which single section failed instead of just saying no -- so a
// stuck backup ("one or more sections are invalid") can say which one, without needing a device to reproduce it on.
// nil means the snapshot actually is valid (should not happen when this is only called after MBXSetupValid said NO).
static inline NSString *MBXSetupInvalidReason(id value,BOOL(^validatePAC)(NSData *)){
 if(![value isKindOfClass:NSDictionary.class]||!MBXSetupFormatSupported(value[@"format"])||!([value[@"version"] isEqual:@1]||[value[@"version"] isEqual:@2]))return @"the backup format or version is not recognized";
 NSDictionary *protection=value[@"protection"],*components=value[@"components"],*supervision=value[@"legacySupervision"],*pacs=value[@"pacs"];
 if(![protection isKindOfClass:NSDictionary.class]||!([@"Custom" isEqual:protection[@"mode"]]||MBXModeIDValid(protection[@"mode"]))||!MBXSetupBool(protection[@"enabled"]))return @"the Protection Mode section";
 if(protection[@"summary"]&&(![protection[@"summary"] isKindOfClass:NSString.class]||(MBXModeIDValid(protection[@"mode"])&&![protection[@"summary"] isEqual:MBXModeSummary(protection[@"mode"])])))return @"the saved Protection Mode summary (does not match its identifier)";
 if(!MBXValidRuleDictionary(value[@"rules"]))return @"the custom rules section";
 if(!MBXSetupShieldValid(value[@"shield"]))return @"the Shield section";
 if(!MBXSetupScalarDictionary(value[@"speedyAds"],10000))return @"the per-app settings section";
 if(!MBXSetupScalarDictionary(value[@"preferences"],64))return @"the preferences section";
 if(!MBXSetupBool(value[@"automaticUpdates"]))return @"the Automatic Updates switch";
 if(value[@"privacy"]&&!MBXSetupPrivacyValid(value[@"privacy"]))return @"the Privacy section";
 if(value[@"callFirewall"]&&!MBXSetupFirewallValid(value[@"callFirewall"]))return [NSString stringWithFormat:@"the Call Firewall section (%@)",MBXFirewallInvalidReason(value[@"callFirewall"])];
 if(value[@"messageFirewall"]&&!MBXSetupMessageFirewallValid(value[@"messageFirewall"]))return [NSString stringWithFormat:@"the Message Firewall section (%@)",MBXMessageFirewallInvalidReason(value[@"messageFirewall"])];
 if(value[@"browserCleanup"]&&!MBXSetupCleanupValid(value[@"browserCleanup"]))return @"the Safari Cleanup section";
 for(NSString *key in value[@"preferences"])if(![key hasPrefix:@"MYB2-"])return [NSString stringWithFormat:@"the preferences section (an unexpected key, \"%@\")",key];
 if(value[@"preferences"][@"MYB2-proxy"] && ![value[@"preferences"][@"MYB2-proxy"] isKindOfClass:NSString.class])return @"the proxy preference (wrong type)";
 if(value[@"shieldPermissions"]&&!MBXShieldValidatedPermanent(value[@"shieldPermissions"]))return @"the Shield permissions section";
 if(![components isKindOfClass:NSDictionary.class]||!MBXSetupBool(components[@"ControlCenter"]))return @"the Control Center component flag";
 if(![supervision isKindOfClass:NSDictionary.class]||!MBXSetupBool(supervision[@"enabled"]))return @"the legacy Supervision section";
 if([supervision[@"enabled"] boolValue]){
  NSDictionary *record=supervision[@"record"];
  if(![record isKindOfClass:NSDictionary.class]||![record[@"owner"] isEqual:@"net.myxxdev.mybloxx"]||!MBXSetupBool(record[@"hadValue"])||![supervision[@"device"] isKindOfClass:NSString.class]||[supervision[@"device"] length]>255)return @"the Supervision record";
  if(![supervision[@"fingerprint"] isKindOfClass:NSString.class]||[supervision[@"fingerprint"] length]!=64||[supervision[@"fingerprint"] rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"].invertedSet].location!=NSNotFound)return @"the Supervision fingerprint";
  for(NSString *key in @[@"createdFile",@"value"])if(record[key]&&!MBXSetupBool(record[key]))return @"the Supervision record (a non-boolean flag)";
 }
 if(pacs&&![pacs isKindOfClass:NSDictionary.class])return @"the pacs section (not a dictionary)";
 {
  NSUInteger total=0;NSSet *names=[NSSet setWithArray:[MBXSetupModes() arrayByAddingObject:@"Custom"]];
  BOOL v2=[value[@"version"] isEqual:@2];
  if(pacs.count){
   BOOL customOnly=pacs.count==1&&pacs[@"Custom"];
   if(!customOnly&&!MBXSetupHasAllModes(pacs)&&(v2||!MBXSetupHasLegacySet(pacs)))return @"the pacs section (not a complete set, and not Custom-only)";
   for(NSString *name in pacs){NSData *data=pacs[name];if(![names containsObject:name])return [NSString stringWithFormat:@"the pacs section (an unrecognized name, \"%@\")",name];if(![data isKindOfClass:NSData.class]||data.length>2*1024*1024)return [NSString stringWithFormat:@"the saved \"%@\" PAC (wrong type or too large)",name];if(!validatePAC(data))return [NSString stringWithFormat:@"the saved \"%@\" PAC (does not parse)",name];total+=data.length;}
  }
  if(total>30*1024*1024)return @"the pacs section (over 30MB combined)";
 }
 if([protection[@"mode"] isEqual:@"Custom"] && !pacs[@"Custom"])return @"Custom mode is active but its PAC is missing";
 return nil;
}
// Snapshot fixed caller-owned paths, including side-effect files. No paths
// supplied by a backup document are accepted here.
static inline int MBXSetupFileTransaction(NSDictionary *values,NSArray *watch,int(^apply)(void)){
 NSFileManager *fm=NSFileManager.defaultManager;NSMutableDictionary *before=[NSMutableDictionary dictionary],*attributes=[NSMutableDictionary dictionary];
 NSSet *paths=[NSSet setWithArray:[values.allKeys arrayByAddingObjectsFromArray:watch]];
 for(NSString *path in paths){struct stat st;if(lstat(path.fileSystemRepresentation,&st)==0){if(!S_ISREG(st.st_mode))return 73;NSData *bytes=[NSData dataWithContentsOfFile:path];if(!bytes)return 74;before[path]=bytes;attributes[path]=[fm attributesOfItemAtPath:path error:NULL]?:@{};}else if(errno!=ENOENT)return 73;}
 int rc=0;
 for(NSString *path in values){if(![fm createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL]){rc=73;break;}NSData *bytes=[NSPropertyListSerialization dataWithPropertyList:values[path] format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];if(!bytes||![bytes writeToFile:path atomically:YES]){rc=73;break;}}
 if(!rc && apply)rc=apply();
 if(rc)for(NSString *path in paths){NSData *data=before[path];if(data){[data writeToFile:path atomically:YES];for(NSString *key in @[NSFilePosixPermissions,NSFileOwnerAccountID,NSFileGroupOwnerAccountID])if(attributes[path][key])[fm setAttributes:@{key:attributes[path][key]} ofItemAtPath:path error:NULL];}else[fm removeItemAtPath:path error:NULL];}
 return rc;
}
static inline int MBXRestoreSetupFiles(NSDictionary *setup,NSString *root,NSDictionary *values,NSArray *watch,BOOL(^validate)(NSData *),int(^apply)(void)){
 if(!MBXSetupValid(setup,validate))return 65;
 NSFileManager *fm=NSFileManager.defaultManager;NSString *stage=[root stringByAppendingPathComponent:[@"Restore-" stringByAppendingString:NSUUID.UUID.UUIDString]];
 if(![fm createDirectoryAtPath:stage withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0755} error:NULL])return 73;
 NSString *pointer=[root stringByAppendingPathComponent:@"PACCurrent"],*previous=[fm destinationOfSymbolicLinkAtPath:pointer error:NULL],*next=[root stringByAppendingPathComponent:@"PACCurrent.restore-next"];
 // Complete set (factory reset): install it as the generation. Otherwise the restored generation is the CURRENT rules with only
 // the user's Proxy Override replaced, so a restore never downgrades the rules to an older backup's.
 NSDictionary *pacs=setup[@"pacs"];BOOL full=pacs.count&&MBXSetupHasAllModes(pacs);
 if(!full&&previous.length&&[fm fileExistsAtPath:previous])for(NSString *entry in [fm contentsOfDirectoryAtPath:previous error:NULL])
  if([entry hasSuffix:@".pac"]&&![entry isEqual:@"Custom.pac"]&&![fm copyItemAtPath:[previous stringByAppendingPathComponent:entry] toPath:[stage stringByAppendingPathComponent:entry] error:NULL]){[fm removeItemAtPath:stage error:NULL];return 73;}
 for(NSString *name in pacs)if((full||[name isEqual:@"Custom"])&&![pacs[name] writeToFile:[stage stringByAppendingPathComponent:[name stringByAppendingString:@".pac"]] atomically:YES]){[fm removeItemAtPath:stage error:NULL];return 73;}
 struct stat st;if(lstat(pointer.fileSystemRepresentation,&st)==0 && !S_ISLNK(st.st_mode)){[fm removeItemAtPath:stage error:NULL];return 73;}
 [fm removeItemAtPath:next error:NULL];
 if(![fm createSymbolicLinkAtPath:next withDestinationPath:stage error:NULL]||rename(next.fileSystemRepresentation,pointer.fileSystemRepresentation)!=0){[fm removeItemAtPath:next error:NULL];[fm removeItemAtPath:stage error:NULL];return 73;}
 int rc=MBXSetupFileTransaction(values,watch,apply);
 if(rc){[fm removeItemAtPath:pointer error:NULL];if(previous)[fm createSymbolicLinkAtPath:pointer withDestinationPath:previous error:NULL];[fm removeItemAtPath:stage error:NULL];}
 return rc;
}
static inline NSString *MBXPublicFilesFolder(void){
 NSString *root=@"/var/mobile/Containers/Shared/AppGroup";
 for(NSString *entry in [NSFileManager.defaultManager contentsOfDirectoryAtPath:root error:NULL]){
  NSString *group=[root stringByAppendingPathComponent:entry];NSDictionary *meta=[NSDictionary dictionaryWithContentsOfFile:[group stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"]];
  if([meta[@"MCMMetadataIdentifier"] isEqual:@"group.com.apple.FileProvider.LocalStorage"])return [group stringByAppendingPathComponent:@"File Provider Storage/MYbloXX One"];
 }return nil;
}
static inline int MBXWriteSetupExport(NSDictionary *setup,NSString *live,NSString *settingsFile,NSString *pacFile,BOOL(^writer)(NSData *,NSString *)){
 NSData *settings=[NSPropertyListSerialization dataWithPropertyList:setup format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL],*pac=[live dataUsingEncoding:NSUTF8StringEncoding];
 if(!settings||!pac)return 65;
 NSFileManager *fm=NSFileManager.defaultManager;NSMutableDictionary *before=[NSMutableDictionary dictionary];NSArray *paths=@[settingsFile,pacFile],*bytes=@[settings,pac];
 for(NSString *path in paths){struct stat st;if(lstat(path.fileSystemRepresentation,&st)==0){if(!S_ISREG(st.st_mode))return 73;NSData *d=[NSData dataWithContentsOfFile:path];if(!d)return 74;before[path]=d;}else if(errno!=ENOENT)return 73;}
 for(NSUInteger i=0;i<paths.count;i++)if(writer?!writer(bytes[i],paths[i]):![bytes[i] writeToFile:paths[i] atomically:YES]){for(NSString *path in paths){if(before[path])[before[path] writeToFile:path atomically:YES];else[fm removeItemAtPath:path error:NULL];}return 73;}
 return 0;
}
// Package upgrades install the active copy. Preserve it and quarantine a
// stale disabled duplicate until restore succeeds; keep both on failure.
static inline int MBXStashDuplicateComponent(NSString *active,NSString *inactive,NSString *stash){
 NSFileManager *fm=NSFileManager.defaultManager;
 if(![fm fileExistsAtPath:active]||![fm fileExistsAtPath:inactive])return 0;
 if([fm fileExistsAtPath:stash]||![fm createDirectoryAtPath:stash.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL])return 73;
 return [fm moveItemAtPath:inactive toPath:stash error:NULL]?0:73;
}
static inline int MBXRestoreComponentStash(NSString *inactive,NSString *stash){
 NSFileManager *fm=NSFileManager.defaultManager;if(![fm fileExistsAtPath:stash])return 0;
 if([fm fileExistsAtPath:inactive])return 73;
 return [fm moveItemAtPath:stash toPath:inactive error:NULL]?0:73;
}
