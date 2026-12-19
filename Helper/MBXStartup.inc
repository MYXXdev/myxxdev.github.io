// Automatic recovery after a reboot / re-jailbreak. Included into the helper after the apply paths.
//
// Why this exists: a reboot returns iOS to stock networking and the managed inline-PAC target is gone. The restore
// job used to run once (LaunchOnlyOnce), refused to run at all unless an "opt-in" marker file happened to exist,
// restarted configd without checking the result, and never retried when RootHide paths or services were not ready
// yet. Repair did none of those things, which is why Repair worked and the boot path did not.
//
// Now one bounded loop, launched by the restore job (and available as `startuprecover`):
//   * the SAVED intent decides: disabled stays disabled (and a leftover owned configuration is removed);
//   * every attempt takes the shipping operation lock without blocking, so it never competes with Settings, Repair,
//     the watcher's recovery or an update;
//   * the apply uses the same MBXApplyRuntime/inline-PAC path as Repair, only when something is actually missing;
//   * configd is restarted only when something changed, never when protection is already verified;
//   * the result is verified through CFNetwork and published; the outcome goes to StartupRecovery.plist and the log;
//   * a per-boot limit on launches means a persistent failure cannot loop; manual Repair stays the fallback.
#include "../Shared/MBXProfileMigration.h" // MBX_MIGRATE_* codes used below; the code itself is in MBXProfileMigrate.inc
#include "../Shared/MBXStartupPlan.h"
#include <sys/stat.h>
static int MBXMigrateLegacyProfile(BOOL userChose); // defined in MBXProfileMigrate.inc
static int MBXOperationLockTake(void){
 NSString *lockPath=[MBXBootstrapRoot() stringByAppendingPathComponent:@"var/run/mybloxx-operation.lock"];
 // Close-on-exec: a helper started from here must never inherit the lock and keep it after this process is gone.
 int fd=open(lockPath.fileSystemRepresentation,O_CREAT|O_RDWR|O_NOFOLLOW|O_CLOEXEC,0600);
 if(fd<0||flock(fd,LOCK_EX|LOCK_NB)!=0){if(fd>=0)close(fd);return -1;}
 return fd;
}
// Quick changes made from Settings wait their turn instead of failing at once when another operation is mid-way.
static int MBXOperationLockWait(unsigned seconds){
 for(unsigned i=0;i<seconds*4;i++){int fd=MBXOperationLockTake();if(fd>=0)return fd;usleep(250000);}
 return MBXOperationLockTake();
}
static void MBXStartupPause(unsigned seconds){
#ifdef MBX_HELPER_TESTING
 if(getenv("MBX_TEST_NO_SLEEP"))return;
#endif
 if(seconds)sleep(seconds);
}
static NSString *MBXVerificationNow(void){
#ifdef MBX_HELPER_TESTING
 { const char *forced=getenv("MBX_TEST_VERIFY");if(forced&&MBXRuntimeStatus()[@"state"]&&[MBXRuntimeStatus()[@"state"] isEqual:@"configured"])return [NSString stringWithUTF8String:forced]; }
#endif
 NSDictionary *s=MBXRuntimeStatus();if(![s[@"state"] isEqual:@"configured"])return nil;
 NSString *mode=selectedMode(),*script=mode.length?MBXEffectiveScript(mode):nil;
 CFDictionaryRef proxies=CFNetworkCopySystemProxySettings();NSDictionary *effective=proxies?CFBridgingRelease(proxies):nil;
 return MBXRuntimeVerify(s,script?MBXRuntimeSHA256(script):nil,effective)[@"verification"];
}
static void MBXStartupRecord(NSString *result,int attempts,int rc,NSString *detail,NSString *verification){
 NSString *path=MBXDataPath(@"/var/mobile/Library/MYbloXXOne/StartupRecovery.plist");if(!path.length)return;
 NSMutableDictionary *r=[@{@"result":result,@"attempts":@(attempts),@"code":@(rc),@"detail":detail?:@"",@"time":[NSDate date]} mutableCopy];
 if(verification)r[@"verification"]=verification;
 [FM() createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
 if([r writeToFile:path atomically:YES]){chown(path.fileSystemRepresentation,501,501);chmod(path.fileSystemRepresentation,0644);}
 logLine([NSString stringWithFormat:@"STARTUP: %@ after %d attempt(s) (code %d)%@",result,attempts,rc,detail.length?[@": " stringByAppendingString:detail]:@""]);
}
static BOOL MBXStartupReady(void){
 if(!MBXEnsureSystemManagedParent())return NO;
 NSString *mode=selectedMode();if(!validMode(mode)&&![mode isEqual:@"Custom"])mode=@"Default";
 return MBXEffectiveScript(mode)!=nil;
}
static int MBXWriteAdsFilter(void); // MBXAdsFilter.inc
static int startupRecover(void){
 {int filter=MBXWriteAdsFilter();if(filter)logLine([NSString stringWithFormat:@"STARTUP: loader filters could not be checked (%d)",filter]);} // after an upgrade or re-jailbreak: rewritten only if different
 MBXShieldRepairOwnership(); // Shield permission files created by root must stay writable by SpringBoard
 // One boot cannot start this more than a few times (launchd restarts it after a failure); after that Repair is the fallback.
 NSString *limitPath=MBXDataPath(@"/var/mobile/Library/MYbloXXOne/StartupLaunches.plist");int launches=0;
 if(limitPath.length&&!MBXRecoveryTake(limitPath,4,21600,&launches)){MBXStartupRecord(@"gave-up",launches,75,@"launch limit for this boot reached; use Repair MYbloXX® One.",nil);return 0;}
 int refreshes=0,lastRC=0;NSString *lastVerification=nil;
 for(int attempt=0;attempt<MBX_STARTUP_ATTEMPTS;attempt++){
  MBXStartupPause(MBXStartupDelay(attempt));
  int lock=MBXOperationLockTake();
  if(lock<0){lastRC=75;logLine(@"STARTUP: another MYbloXX® One. operation is running; waiting");continue;}
  @autoreleasepool{
   NSDictionary *state=loadSavedState();
   BOOL saved=state[@"enabled"]!=nil,intent=[state[@"enabled"] boolValue];
   BOOL appControl=[AppControlSession()[@"active"] boolValue],experiment=MBXExperimentActive();
   NSString *expected=nil;if(intent){NSString *m=selectedMode();if(!validMode(m)&&![m isEqual:@"Custom"])m=@"Default";expected=MBXEffectiveScript(m);}
   NSString *action=saved?MBXIPRecoveryAction(intent,expected):@"ok";
   NSString *verification=(saved&&intent)?MBXVerificationNow():nil;lastVerification=verification;
   NSString *plan=MBXStartupPlan(@{@"saved":@(saved),@"intent":@(intent),@"appControl":@(appControl),@"experiment":@(experiment),@"action":action,@"verification":verification?:@"",@"ready":@(intent?MBXStartupReady():YES),@"refreshes":@(refreshes)});
   int rc=0;
   if([plan isEqual:@"nothing-saved"]){MBXStartupRecord(@"nothing-to-restore",attempt+1,0,@"no saved MYbloXX® One. configuration",nil);close(lock);return 0;}
   if([plan isEqual:@"defer-appcontrol"]){MBXStartupRecord(@"deferred",attempt+1,0,@"App Control has MYbloXX® One. paused; its watcher restores it",nil);close(lock);return 0;}
   if([plan isEqual:@"foreign"]){
    // Read-only look: is the occupant a recognised MYbloXX profile (the person can switch it), unresolved, or someone else's? Nothing is removed here.
    int look=(managedOccupied()&&!ownedLink()&&!experiment)?MBXMigrateLegacyProfile(NO):3;
    if(look==MBX_MIGRATE_SWITCH_NEEDED)MBXStartupRecord(@"switch-needed",attempt+1,look,@"an old MYbloXX® One. profile holds the proxy; open MYbloXX® One. and choose Switch to Native Protection",nil);
    else if(look==MBX_MIGRATE_UNAVAILABLE)MBXStartupRecord(@"profile-unresolved",attempt+1,look,@"iOS would not say which profile holds the proxy; check VPN & Device Management",nil);
    else MBXStartupRecord(@"not-ours",attempt+1,3,@"the managed configuration belongs to an experiment or another owner; left untouched",nil);
    close(lock);return 0;}
   if([plan isEqual:@"done-disabled"]){MBXStartupRecord(@"disabled",attempt+1,0,@"saved choice is off; nothing applied",nil);close(lock);return 0;}
   if([plan isEqual:@"clean"]){rc=MBXSetPACEnabled(NO);if(!rc)rc=restartConfigd();if(!rc){MBXStartupRecord(@"disabled",attempt+1,0,@"saved choice is off; leftover MYbloXX® One. configuration removed",nil);MBXPublishRuntimeStatusForce(YES);close(lock);return 0;}lastRC=rc;}
   else if([plan isEqual:@"done-applied"]){MBXPublishRuntimeStatusForce(YES);MBXStartupRecord(@"already-applied",attempt+1,0,@"protection verified",verification);close(lock);return 0;}
   else if([plan isEqual:@"done-unverified"]){MBXPublishRuntimeStatusForce(YES);MBXStartupRecord(@"applied-unverified",attempt+1,0,@"configured, but iOS does not expose the script so the rules cannot be confirmed; not retrying",verification);close(lock);return 0;}
   else if([plan isEqual:@"not-ready"]){lastRC=78;logLine(@"STARTUP: runtime paths or bundled PACs not ready yet");}
   else if([plan isEqual:@"reapply"]){
    NSString *mode=selectedMode();if(!validMode(mode)&&![mode isEqual:@"Custom"])mode=@"Default";
    rc=MBXSetPACEnabled(YES);if(!rc){updateMarkers(mode,YES);rc=saveState(mode,YES);}
    if(!rc){touch(KSystemOptIn);rc=restartConfigd();refreshes++;if(!rc)MBXStartupPause(attempt==0?1:3);}
    lastRC=rc;
   }
   else if([plan isEqual:@"refresh"]){rc=restartConfigd();refreshes++;lastRC=rc;if(!rc)MBXStartupPause(3);}
   else lastRC=69; // "wait": correct on disk, iOS not using it yet
   MBXPublishRuntimeStatusForce(YES);
  }
  close(lock);
 }
 // Re-check once without waiting more: the last refresh may have taken effect just now.
 int lock=MBXOperationLockTake();NSString *final=lock>=0?MBXVerificationNow():nil;if(lock>=0)close(lock);
 if([final isEqual:@"applied"]){MBXStartupRecord(@"restored",MBX_STARTUP_ATTEMPTS,0,@"protection verified",final);return 0;}
 if([final isEqual:@"identity-unavailable"]){MBXStartupRecord(@"applied-unverified",MBX_STARTUP_ATTEMPTS,0,@"configured, but the rules cannot be confirmed on this iOS",final);return 0;}
 MBXStartupRecord(@"gave-up",MBX_STARTUP_ATTEMPTS,lastRC?lastRC:69,@"protection could not be confirmed; use Repair MYbloXX® One.",final?:lastVerification);
 return lastRC?lastRC:69;
}
