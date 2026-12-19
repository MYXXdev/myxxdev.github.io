#include "../Shared/MBXDefaults.h"
#include "../Shared/MBXConnectivity.h"
#include "../Shared/MBXFirewallRules.h"
#include "../Shared/MBXMessageFirewallRules.h"
// First-install defaults and Restore Default Settings. Both build the SAME baseline (Shared/MBXDefaults.h) and apply it
// through the transactional setup restore (restoreSetupDictionary): saved files, components, update schedule and the
// runtime are replaced together and rolled back together, and success is reported only when the saved intent and the
// runtime configuration agree. A saved backup in the Files app is archived first and never overwritten.
static NSString *DefaultsRecordPath(void){return MBXDataPath(@"/var/mobile/Library/MYbloXXOne/Defaults.plist");}
static NSDictionary *MBXDefaultsSetup(void){
 NSDictionary *snap=SetupSnapshot();if(!snap)return nil;
 NSMutableDictionary *d=[snap mutableCopy],*pacs=[NSMutableDictionary dictionary];
 for(NSString *name in MBXSetupModes()){NSData *data=[NSData dataWithContentsOfFile:BundledPAC(name)];if(!data||!SyntaxValid(data))return nil;pacs[name]=data;} // bundled rules only; no Custom PAC
 d[@"pacs"]=pacs;d[@"protection"]=MBXDefaultProtection();d[@"rules"]=@{@"blocked":@[],@"allowed":@[]};
 d[@"shield"]=MBXDefaultShield();d[@"shieldPermissions"]=@[];d[@"speedyAds"]=@{};d[@"preferences"]=@{}; // preferences hold Proxy Override
 d[@"automaticUpdates"]=@(MBXDefaultAutomaticUpdates());
 d[@"components"]=@{@"ControlCenter":@(MBXDefaultControlCenter())}; // every component is stated, none inherited
 d[@"legacySupervision"]=@{@"enabled":@(MBXDefaultLegacySupervision())};
 return d;
}
// Keeps the user's saved settings backup: copied (never moved) into Files/MYbloXX/Backups before anything replaces it.
static int MBXArchiveSettingsBackup(NSString *label){
 NSString *src=SetupSettingsFile();if(!src.length||![FM() fileExistsAtPath:src])return 0;
 NSString *folder=MBXFilesFolder();if(!MBXFilesFolderIsSafe(folder))return 78;
 NSString *dir=[folder stringByAppendingPathComponent:@"Backups"];struct stat st;
 if(lstat(dir.fileSystemRepresentation,&st)==0){if(!S_ISDIR(st.st_mode)||S_ISLNK(st.st_mode))return 78;}
 else{if(![FM() createDirectoryAtPath:dir withIntermediateDirectories:NO attributes:nil error:NULL])return 78;chown(dir.fileSystemRepresentation,501,501);}
 NSDateFormatter *f=[NSDateFormatter new];f.dateFormat=@"yyyyMMdd-HHmmss";f.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
 NSString *name=[NSString stringWithFormat:@"MYbloXX-One-Settings before %@ %@.plist",label,[f stringFromDate:[NSDate date]]],*dst=[dir stringByAppendingPathComponent:name];
 if(![FM() copyItemAtPath:src toPath:dst error:NULL])return 74;
 chown(dst.fileSystemRepresentation,501,501);chmod(dst.fileSystemRepresentation,0644);
 // Keep the newest ten automatic archives; anything else in the folder is the user's and is never touched.
 NSMutableArray *ours=[NSMutableArray array];for(NSString *n in [FM() contentsOfDirectoryAtPath:dir error:NULL])if([n hasPrefix:@"MYbloXX-One-Settings before "]&&[n hasSuffix:@".plist"])[ours addObject:n];
 [ours sortUsingSelector:@selector(compare:)];while(ours.count>10){[FM() removeItemAtPath:[dir stringByAppendingPathComponent:ours.firstObject] error:NULL];[ours removeObjectAtIndex:0];}
 return 0;
}
static void MBXDefaultsRecord(NSString *origin,BOOL needsRespring,NSString *note){
 NSMutableDictionary *r=[@{@"version":@(MBX_DEFAULTS_VERSION),@"origin":origin,@"time":[NSDate date],@"needsRespring":@(needsRespring)} mutableCopy];if(note)r[@"note"]=note;
 [FM() createDirectoryAtPath:DefaultsRecordPath().stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
 if([r writeToFile:DefaultsRecordPath() atomically:YES]){chown(DefaultsRecordPath().fileSystemRepresentation,501,501);chmod(DefaultsRecordPath().fileSystemRepresentation,0644);}
}
// Transient and user-facing history that a reset clears; nothing outside MYbloXX's own data folder is named here.
static int MBXWriteAdsFilter(void); // MBXAdsFilter.inc
static void MBXClearTransientState(void){
 NSString *root=MBXDataPath(@"/var/mobile/Library/MYbloXXOne");
 for(NSString *n in @[@"ShieldActivity.plist",@"InlineRecovery.plist",@"StartupLaunches.plist",@"StartupRecovery.plist",@"AppControlStatus.plist"])[FM() removeItemAtPath:[root stringByAppendingPathComponent:n] error:NULL];
 // Temporary and one-time Shield grants die with the reset (standing ones were replaced by the transaction).
 MBXShieldRepairOwnership();
 if(![FM() fileExistsAtPath:MBXShieldPermissionsFile()])return;
 MBXShieldReplacePermanent(MBXShieldPermissionsFile(),@[]);
}
// Agreement check: what was saved, what is installed and what the runtime is doing must say the same thing. `setup` is
// the baseline that was applied (after any exceptions were folded in), so an exception is judged against what it
// actually became, not against the ideal.
static int MBXDefaultsAgree(NSDictionary *setup){
#ifdef MBX_HELPER_TESTING
 if(getenv("MBX_TEST_FORCE_DISAGREE"))return 73; // fault injection: the verification step fails after everything committed
#endif
 NSDictionary *state=loadSavedState();BOOL wantOn=[setup[@"protection"][@"enabled"] boolValue];
 if([state[@"enabled"] boolValue]!=wantOn||![selectedMode() isEqual:setup[@"protection"][@"mode"]])return 73;
 if(wantOn){if(!ownedLink()||![MBXRuntimeStatus()[@"state"] isEqual:@"configured"])return 73;}
 else if(ownedLink()&&MBXActiveFlag())return 73; // "left off" must really be off; a foreign link must be untouched
 if([FM() fileExistsAtPath:SetupCCPath(YES)]!=[setup[@"components"][@"ControlCenter"] boolValue])return 73;
 if([UpdateState()[@"automatic"] boolValue]!=[setup[@"automaticUpdates"] boolValue])return 73;
 NSDictionary *shield=[NSDictionary dictionaryWithContentsOfFile:SetupShieldPrefs()];
 for(NSString *k in @[@"Enabled",@"BlockPopups",@"ShowBlocked"])if([shield[k] boolValue]!=[setup[@"shield"][k] boolValue])return 73;
 if(MBXRedirectAskAppStore(shield)!=MBXRedirectAskAppStore(setup[@"shield"])||MBXRedirectAskOtherApps(shield)!=MBXRedirectAskOtherApps(setup[@"shield"]))return 73; // the two redirect switches, by their effective value
 if(![shield[@"PopupMode"] isEqual:setup[@"shield"][@"PopupMode"]])return 73;
 return 0;
}
// Applies the baseline. Things that can legitimately prevent a part of it must not block the rest, and each one is
// REPORTED, never hidden. `exceptions` receives a code per part that was NOT applied:
//   protection-left-off      another proxy configuration owns the managed slot (rc 3): it is left untouched
//   controlcenter-unavailable the Control Centre bundle is not installed (rc 74)
//   supervision-unchanged    supervision cannot be changed safely here (rc 78)
static int MBXApplyDefaultsPasses(NSMutableDictionary *setup,NSMutableArray *exceptions){
 int rc=0;
 for(int pass=0;pass<5;pass++){
  rc=restoreSetupDictionary(setup);if(!rc)break;
  if(rc==3&&[setup[@"protection"][@"enabled"] boolValue]){NSMutableDictionary *p=[setup[@"protection"] mutableCopy];p[@"enabled"]=@NO;setup[@"protection"]=p;[exceptions addObject:@"protection-left-off"];continue;}
  if(rc==74){NSMutableDictionary *c=[setup[@"components"] mutableCopy];BOOL cc=[FM() fileExistsAtPath:SetupCCPath(YES)];
   if(cc!=[c[@"ControlCenter"] boolValue]){c[@"ControlCenter"]=@(cc);[exceptions addObject:@"controlcenter-unavailable"];}
   setup[@"components"]=c;continue;}
  if(rc==78&&![exceptions containsObject:@"supervision-unchanged"]){NSDictionary *sup=MBXSupervisionStatus(SupervisionPath(),SupervisionRecord());setup[@"legacySupervision"]=@{@"enabled":@([sup[@"owned"] boolValue])};[exceptions addObject:@"supervision-unchanged"];continue;}
  break;
 }
 return rc;
}
// Protection never depends on supervision. If the whole transaction fails while supervision was part of it (any code, not only 78), the transaction has
// already rolled itself back; it is applied again WITHOUT the supervision change, so the first install still ends with protection on. The reason is
// logged with its code and reported as an exception, and supervision can be switched on afterwards (Supervision & Legacy Mode, or Repair).
static int MBXApplyDefaultsSetup(NSMutableDictionary *setup,NSMutableArray *exceptions){
 BOOL wantedSupervision=[setup[@"legacySupervision"][@"enabled"] boolValue];
 int rc=MBXApplyDefaultsPasses(setup,exceptions);
 if(rc&&wantedSupervision&&[setup[@"legacySupervision"][@"enabled"] boolValue]){
  logLine([NSString stringWithFormat:@"DEFAULTS: the first-install transaction failed with supervision included (%d); applying it again without the supervision change so protection still comes on",rc]);
  NSDictionary *sup=MBXSupervisionStatus(SupervisionPath(),SupervisionRecord());
  setup[@"legacySupervision"]=@{@"enabled":@([sup[@"owned"] boolValue])};
  if(![exceptions containsObject:@"supervision-unchanged"])[exceptions addObject:@"supervision-unchanged"];
  rc=MBXApplyDefaultsPasses(setup,exceptions);
 }
 return rc;
}
static void MBXDefaultsOutcome(NSString *origin,NSString *outcome,NSArray *exceptions,NSString *note,BOOL respring){
 MBXDefaultsRecord(origin,respring,note);
 NSMutableDictionary *r=[[NSDictionary dictionaryWithContentsOfFile:DefaultsRecordPath()] mutableCopy]?:[NSMutableDictionary dictionary];
 r[@"outcome"]=outcome;if(exceptions.count)r[@"exceptions"]=exceptions;else [r removeObjectForKey:@"exceptions"];
 if([r writeToFile:DefaultsRecordPath() atomically:YES]){chown(DefaultsRecordPath().fileSystemRepresentation,501,501);chmod(DefaultsRecordPath().fileSystemRepresentation,0644);}
}

// Features that ship ON. Fresh install and Restore Default Settings both call this. Only keys that were never chosen are written, so a saved
// value (true or false) is never overridden. Hooks read an absent key as off, so these keys are what turns the features on.
//   firewall.plist     Call Screening on, with the known junk caller list in use
//   msgfirewall.plist  Message Filter on (the junk-scam rules inside it are on by default)
//   privacy.plist      Private Messages, Private Album, Recently Deleted Privacy, each with its Face ID / passcode lock
//   connectivity.plist Hotspot Stay-Awake
static int MBXSeedFlags(NSString *name,NSArray<NSString *> *keys){
 NSString *file=MBXDataPath([@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx." stringByAppendingString:name]);
 NSMutableDictionary *cur=[[NSDictionary dictionaryWithContentsOfFile:file] mutableCopy]?:[NSMutableDictionary dictionary];BOOL changed=NO;
 for(NSString *key in keys)if(![cur[key] isKindOfClass:NSNumber.class]){cur[key]=@YES;changed=YES;}
 if(!changed)return 0;
 [FM() createDirectoryAtPath:file.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
 if(![cur writeToFile:file atomically:YES])return 73;
 chown(file.fileSystemRepresentation,501,501);chmod(file.fileSystemRepresentation,0644);return 0;
}
// Same idea for settings that ship with a value other than On (for example "hangup"). Only keys that were never chosen are written.
static int MBXSeedValues(NSString *name,NSDictionary<NSString *,id> *values){
 NSString *file=MBXDataPath([@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx." stringByAppendingString:name]);
 NSMutableDictionary *cur=[[NSDictionary dictionaryWithContentsOfFile:file] mutableCopy]?:[NSMutableDictionary dictionary];BOOL changed=NO;
 for(NSString *key in values)if(!cur[key]){cur[key]=values[key];changed=YES;}
 if(!changed)return 0;
 [FM() createDirectoryAtPath:file.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
 if(![cur writeToFile:file atomically:YES])return 73;
 chown(file.fileSystemRepresentation,501,501);chmod(file.fileSystemRepresentation,0644);return 0;
}
static int MBXSeedPrivateDefaults(void){
 int rc=MBXSeedFlags(@"privacy.plist",@[MBX_PC_KEY_SWITCH,MBX_PRIV_KEY_MESSAGES,MBX_PRIV_KEY_MESSAGES_LOCK,MBX_PRIV_KEY_ALBUM,MBX_PRIV_KEY_ALBUM_LOCK,MBX_PRIV_KEY_DELETED,MBX_PRIV_KEY_DELETED_LOCK]);
 if(!rc)notify_post(MBX_PRIV_NOTIFY);
 return rc;
}
static int MBXSeedFeatureDefaults(void){
 int rc=0,one;
 if((one=MBXSeedFlags(@"firewall.plist",@[MBX_FW_KEY_SWITCH,MBX_FW_KEY_JUNKCALLERS_ON,MBX_FW_KEY_JUNKREPORTED_ON])))rc=one; // Maximum: known scammers and community reports
 if((one=MBXSeedValues(@"firewall.plist",@{MBX_FW_KEY_JUNKCALLERS_ACTION:MBX_PC_ACTION_HANGUP})))rc=one;
 if((one=MBXSeedFlags(@"msgfirewall.plist",@[MBX_MF_KEY_SWITCH,MBX_MF_KEY_PATTERNS_JUNK,MBX_MF_KEY_PATTERNS_TRANSACTION,MBX_MF_KEY_PATTERNS_PROMOTION])))rc=one; // scams, orders and promos
 if((one=MBXSeedFlags(@"cleanup.plist",@[@"CleanupCookies",@"CleanupOpenInApp",@"CleanupChat",@"CleanupNewsletter"])))rc=one;
 if((one=MBXSeedPrivateDefaults()))rc=one;
 if((one=MBXSeedFlags(@"connectivity.plist",@[MBX_CONN_KEY_HOTSPOT])))rc=one;
 notify_post(MBX_FW_NOTIFY);notify_post(MBX_MF_NOTIFY);notify_post(MBX_CONN_NOTIFY);
 logLine(rc?[NSString stringWithFormat:@"DEFAULTS: some feature defaults could not be written (%d)",rc]:@"DEFAULTS: Call Screening, Message Filter, private items with their locks and Keep Hotspot Active are on");
 return rc;
}
// Applies the shipped-on supervision AFTER the baseline is in place. Failure never affects protection: it is logged with its code and reported as an exception.
static int MBXApplyDefaultSupervision(NSMutableArray *exceptions){
 int rc=setLegacySupervision(YES);
 if(rc){logLine([NSString stringWithFormat:@"DEFAULTS: supervision could not be turned on (%d); protection is on without it. Supervision & Legacy Mode can switch it on",rc]);if(![exceptions containsObject:@"supervision-unchanged"])[exceptions addObject:@"supervision-unchanged"];}
 else logLine(@"DEFAULTS: supervision is on (taken over from the existing state if the device was already supervised; the original is recorded)");
 return rc;
}
static int restoreDefaults(void){
 if(MBXExperimentActive())return 3;
 NSDictionary *prior=SetupSnapshot(); // what a rollback returns to
 int archived=MBXArchiveSettingsBackup(@"Restore Defaults");if(archived)return archived;
 NSMutableDictionary *setup=[MBXDefaultsSetup() mutableCopy];if(!setup)return 65;
 NSMutableArray *exceptions=[NSMutableArray array];int rc=MBXApplyDefaultsSetup(setup,exceptions);
 // A failure here is the transaction's own: it already put everything back (settings, components, runtime).
 if(rc){logLine([NSString stringWithFormat:@"DEFAULTS: restore failed (%d); the transaction rolled back to the previous settings",rc]);return rc;}
 for(NSString *dir in @[@"PACCurrent",@"PAC"])[FM() removeItemAtPath:[MBXDataPath([@"/var/mobile/Library/MYbloXXOne/" stringByAppendingString:dir]) stringByAppendingPathComponent:@"Custom.pac"] error:NULL]; // Proxy Override PAC: either directory
 [FM() removeItemAtPath:PACFile(@"Custom") error:NULL];
 int agree=MBXDefaultsAgree(setup);
 if(agree){
  // Committed but not verified. Put the previous settings back if possible; otherwise say the state is mixed.
  logLine(@"DEFAULTS: baseline written but the saved state and runtime disagree; attempting rollback");
  int back=prior&&MBXSetupValid(prior,^BOOL(NSData *d){return SyntaxValid(d);})?restoreSetupDictionary(prior):65;
#ifdef MBX_HELPER_TESTING
  if(getenv("MBX_TEST_ROLLBACK_FAIL"))back=73; // fault injection: the rollback itself fails
#endif
  if(!back){MBXDefaultsOutcome(@"reset-rolled-back",@"rolled-back",nil,@"Verification failed; previous settings restored",NO);MBXPublishRuntimeStatusForce(YES);logLine(@"DEFAULTS: rolled back to the previous settings");return MBX_DEFAULTS_ROLLED_BACK;}
  MBXDefaultsOutcome(@"reset-mixed",@"mixed",nil,@"Verification failed and rollback failed",NO);MBXPublishRuntimeStatusForce(YES);
  logLine([NSString stringWithFormat:@"DEFAULTS: rollback failed (%d); settings are mixed, Repair is needed",back]);return MBX_DEFAULTS_MIXED;
 }
 MBXClearTransientState(); // only after the reset is verified; a rolled-back reset keeps the user's history
 if(MBXDefaultSupervisionOn())MBXApplyDefaultSupervision(exceptions);
 [FM() removeItemAtPath:MBXDataPath(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.inappads.plist") error:NULL]; // In-App Ad Blocking returns to on for every app
 // Connectivity and private-item switches are cleared here and then re-seeded to their shipped (on) values. Nothing stored by iOS or Photos is touched, and Private Album's items stay.
 if(!MBXPCResetStore(MBXPCStoreFile(),MBXPCStampFile(),[[NSDate date] timeIntervalSince1970]))logLine(@"DEFAULTS: Private Calls rules could not be cleared; run Restore Defaults again");
 for(NSString *name in @[@"connectivity",@"privacy"])[FM() removeItemAtPath:MBXDataPath([NSString stringWithFormat:@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.%@.plist",name]) error:NULL];
 MBXSeedFeatureDefaults(); // the shipped-on features come back on (every key, since the two files above were just cleared)
 {int filter=MBXWriteAdsFilter();if(filter)logLine([NSString stringWithFormat:@"DEFAULTS: loader filters could not be reset (%d); Repair MYbloXX® One.",filter]);} // the loader lists follow the reset (catalogue apps only)
 MBXDefaultsOutcome(@"reset",exceptions.count?@"partial":@"complete",exceptions,exceptions.count?@"Restored with exceptions":@"Restored by the user",NO);MBXPublishRuntimeStatusForce(YES);
 logLine([NSString stringWithFormat:@"DEFAULTS: baseline restored%@; backups kept",exceptions.count?[@" with exceptions: " stringByAppendingString:[exceptions componentsJoinedByString:@","]]:@""]);
 return exceptions.count?MBX_DEFAULTS_PARTIAL:0;
}
// Earlier builds could leave MYbloXX data behind without ever recording that the baseline was applied (an interrupted or
// failed first initialisation, or a build that predates it). That partial state was then mistaken for a configured
// installation, so the baseline never ran. Components read an ABSENT switch as off, so absent keys are the evidence: they
// mean the setting was never chosen. This fills ONLY keys that are absent. A saved value, true or false, is the user's
// (or an earlier release's) deliberate state and is never touched.
static int MBXFillAbsentDefaults(NSArray<NSString *> **filledOut){
 NSMutableArray *filled=[NSMutableArray array];
 NSDictionary *savedState=loadSavedState()?:@{};
 NSMutableDictionary *shield=[([NSDictionary dictionaryWithContentsOfFile:SetupShieldPrefs()]?:@{}) mutableCopy];
 NSDictionary *baseline=MBXDefaultShield();
 for(NSString *key in @[@"Enabled",@"BlockPopups",@"ShowBlocked",@"PopupMode"])if(!shield[key]){shield[key]=baseline[key];[filled addObject:[@"shield." stringByAppendingString:key]];}
 // The two redirect switches: an install that still has only the older keys keeps exactly what they did (nothing widened); a fresh one gets the baseline.
 {BOOL storeAbsent=![shield[MBX_REDIRECT_KEY_STORE] isKindOfClass:NSNumber.class],otherAbsent=![shield[MBX_REDIRECT_KEY_OTHER] isKindOfClass:NSNumber.class];
  if(storeAbsent||otherAbsent){MBXRedirectMaterialize(shield);if(storeAbsent)[filled addObject:@"shield.RedirectAskAppStore"];if(otherAbsent)[filled addObject:@"shield.RedirectAskOtherApps"];}}
 BOOL enabledAbsent=!savedState[@"enabled"],modeAbsent=![savedState[@"mode"] isKindOfClass:NSString.class];
 if(enabledAbsent)[filled addObject:@"protection.enabled"];if(modeAbsent)[filled addObject:@"protection.mode"];
 BOOL updatesAbsent=!UpdateState()[@"automatic"];if(updatesAbsent)[filled addObject:@"updates.automatic"];
 if(filledOut)*filledOut=filled;
 if(!filled.count)return 0;
 if(MBXExperimentActive())return 3;
 NSMutableDictionary *setup=[SetupSnapshot() mutableCopy];if(!setup)return 65;
 setup[@"shield"]=shield;
 NSMutableDictionary *protection=[setup[@"protection"] mutableCopy]?:[NSMutableDictionary dictionary];
 if(enabledAbsent)protection[@"enabled"]=MBXDefaultProtection()[@"enabled"];if(modeAbsent)protection[@"mode"]=MBXDefaultProtection()[@"mode"];setup[@"protection"]=protection;
 if(updatesAbsent)setup[@"automaticUpdates"]=@(MBXDefaultAutomaticUpdates());
 int archived=MBXArchiveSettingsBackup(@"completing defaults");if(archived)return archived;
 NSDictionary *updatesBefore=[UpdateState() copy];// the restore transaction rewrites this record; completing defaults must not drop its revision or freshness stamps
 NSMutableArray *exceptions=[NSMutableArray array];int rc=MBXApplyDefaultsSetup(setup,exceptions);if(rc)return rc;
 if(updatesBefore.count){NSMutableDictionary *kept=[updatesBefore mutableCopy];kept[@"automatic"]=@([setup[@"automaticUpdates"] boolValue]);if(!SaveUpdates(kept))return 73;}
 int agree=MBXDefaultsAgree(setup);if(agree)return MBX_DEFAULTS_MIXED;
 if(exceptions.count)logLine([@"DEFAULTS: completed absent defaults with exceptions: " stringByAppendingString:[exceptions componentsJoinedByString:@","]]);
 return exceptions.count?MBX_DEFAULTS_PARTIAL:0;
}
// Install/upgrade entry. Genuine first install = no earlier MYbloXX state of any kind. An upgrade records itself and
// changes nothing.
// Browser website rules no longer have an on/off switch (see MBXShieldNormalizedRules). Runs on every install and every restore: it only
// rewrites the two retired keys, never the rules, and remembers (once) that rules had been Off so Pop-Up Control can say what changed.
static void MBXMigrateBrowserRules(void){
 NSString *path=SetupShieldPrefs();NSDictionary *saved=[NSDictionary dictionaryWithContentsOfFile:path];if(!saved)return;
 BOOL off=NO;NSDictionary *next=MBXShieldNormalizedRules(saved,&off);
 if(off)MBXNoteBrowserRulesWereOff();
 if(next==saved)return;
 if([next writeToFile:path atomically:YES]){chown(path.fileSystemRepresentation,501,501);chmod(path.fileSystemRepresentation,0644);logLine(off?@"RULES: browser website rules were Off; they now always apply (rules kept)":@"RULES: retired blocked-page notice key normalised");}
}
static int initDefaults(void){
 MBXMigrateBrowserRules();MBXReplayTipsForThisVersion();
 NSDictionary *record=[NSDictionary dictionaryWithContentsOfFile:DefaultsRecordPath()];int have=[record[@"version"] intValue];
 if(have>=MBX_DEFAULTS_VERSION)return MBXSeedPrivateDefaults();
 NSString *root=MBXDataPath(@"/var/mobile/Library/MYbloXXOne"),*prefs=MBXDataPath(@"/var/mobile/Library/Preferences");BOOL prior=NO;
 for(NSString *p in @[[root stringByAppendingPathComponent:@"State.plist"],[root stringByAppendingPathComponent:@"Updates.plist"],[root stringByAppendingPathComponent:@"ManualRules.plist"],[root stringByAppendingPathComponent:@"AppliedRules.plist"],[root stringByAppendingPathComponent:@"ShieldPermissions.plist"],
   [prefs stringByAppendingPathComponent:@"one.myxxdev.mybloxx.safariguard.plist"],[prefs stringByAppendingPathComponent:@"one.myxxdev.mybloxx.speedyads.plist"],[prefs stringByAppendingPathComponent:@"one.myxxdev.mybloxx.user.plist"],[prefs stringByAppendingPathComponent:@"one.myxxdev.mybloxx.adcontrol.plist"]])
  if([FM() fileExistsAtPath:p]){prior=YES;break;}
 if(prior){
  NSDictionary *add=MBXDefaultsMigrationKeys(have);(void)add; // v1: nothing to add
  if(!have){
   // No record that the baseline ever ran: complete whatever was never chosen, leave everything that was.
   NSArray<NSString *> *filled=nil;int fill=MBXFillAbsentDefaults(&filled);
   MBXSeedFeatureDefaults(); // keys never chosen only; a saved On or Off is kept
   if(fill&&fill!=MBX_DEFAULTS_PARTIAL){logLine([NSString stringWithFormat:@"DEFAULTS: could not complete unset defaults (%d); existing settings unchanged; will retry on the next install or Repair",fill]);return fill;}
   MBXDefaultsOutcome(filled.count?@"upgrade-completed":@"upgrade",@"complete",nil,filled.count?[@"Unset defaults completed: " stringByAppendingString:[filled componentsJoinedByString:@", "]]:@"Existing settings preserved",NO);
   if(filled.count){MBXPublishRuntimeStatusForce(YES);logLine([@"DEFAULTS: earlier install had no baseline record; filled only unset keys: " stringByAppendingString:[filled componentsJoinedByString:@","]]);printf("MYbloXX® One.: completed settings that were never chosen (%lu). Your saved choices were kept.\n",(unsigned long)filled.count);}
   else logLine(@"DEFAULTS: earlier install had no baseline record and nothing was unset; existing choices preserved");
   return fill;
  }
  int seeded=MBXSeedPrivateDefaults();if(seeded)return seeded;
  MBXDefaultsRecord(@"upgrade-migrated",NO,@"Existing settings preserved");
  logLine([NSString stringWithFormat:@"DEFAULTS: upgrade from defaults v%d; existing choices preserved",have]);return 0;
 }
 if(MBXExperimentActive()){logLine(@"DEFAULTS: inline-PAC experiment active; first-install defaults deferred");return 3;}
 int archived=MBXArchiveSettingsBackup(@"fresh install");if(archived)return archived;
NSMutableDictionary *setup=[MBXDefaultsSetup() mutableCopy];if(!setup)return 65;
 // Supervision (fresh installs only; an upgrade never reaches this line, so an explicit choice is never overridden). Eligible and unmanaged devices get it on.
 NSString *supervisionWhy=nil;BOOL supervisionOn=MBXSupervisionEligibleForDefault(SupervisionPath(),SupervisionRecord(),&supervisionWhy);
 // Supervision is NOT part of the settings transaction: that transaction validates a supervision section as a full backup (record, device, fingerprint), which a
 // first install does not have, so including it made the whole baseline be refused and protection never came on. It is applied right after the baseline instead.
 setup[@"legacySupervision"]=@{@"enabled":@NO};
 logLine(supervisionOn?@"DEFAULTS: supervision feature turned on by default (device eligible and unmanaged)":[@"DEFAULTS: supervision feature left off: " stringByAppendingString:supervisionWhy?:@"not eligible"]);
 NSMutableArray *exceptions=[NSMutableArray array];int rc=MBXApplyDefaultsSetup(setup,exceptions);
 if(rc){logLine([NSString stringWithFormat:@"DEFAULTS: first-install defaults not applied (%d); nothing was changed; will retry on the next install or Repair",rc]);return rc;}
 int agree=MBXDefaultsAgree(setup);
 if(agree){MBXDefaultsOutcome(@"fresh-unverified",@"unverified",exceptions,@"Written; runtime disagrees",NO);logLine(@"DEFAULTS: first-install defaults written but the saved state and runtime disagree; Repair is needed");printf("MYbloXX® One.: defaults were written but could not be verified. Use Repair MYbloXX.\n");return MBX_DEFAULTS_MIXED;}
 MBXClearTransientState();
 if(supervisionOn)MBXApplyDefaultSupervision(exceptions);
 {int seeded=MBXSeedFeatureDefaults();if(seeded)[exceptions addObject:@"feature-defaults-partial"];}
 MBXDefaultsOutcome(@"fresh",exceptions.count?@"partial":@"complete",exceptions,exceptions.count?@"First installation, with exceptions":@"First installation",NO);MBXPublishRuntimeStatusForce(YES);
 if(exceptions.count){logLine([@"DEFAULTS: first-install baseline applied with exceptions: " stringByAppendingString:[exceptions componentsJoinedByString:@","]]);printf("MYbloXX® One.: defaults applied, except: %s. See Status & Diagnostics.\n",[[exceptions componentsJoinedByString:@", "] UTF8String]);return MBX_DEFAULTS_PARTIAL;}
 logLine(@"DEFAULTS: first-install baseline applied");
 printf("MYbloXX® One.: first-install defaults applied (protection, Shield, App Redirect Protection, automatic updates).\n");return 0;
}
