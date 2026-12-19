// Replacing a hand-installed standalone MYbloXX profile with native protection (action "migrateprofile").
// The decision logic is Shared/MBXProfileMigration.h (tested with a fake system); this file binds it to the real one.
//
// AUDIT OF THE PRIVATE SERVICE (ManagedConfiguration, class MCProfileConnection). Nothing here is documented by Apple and the
// signatures differ between iOS versions, so:
//   * a selector is used only when its method signature matches what is expected (argument count, object/block argument types);
//     otherwise the result is "unavailable" and the person removes the profile in Settings. Nothing is called with guessed types.
//   * only removeProfileWithIdentifier:completion: is used. The installationType variant is NOT used: its integer argument is not
//     known, and a wrong value could target a different install type.
//   * the completion block is declared with spare arguments and never dereferenced: it is only a "finished" signal. Its arguments
//     are not interpreted, because their meaning is not known.
//   * selector availability does not prove this process is allowed to remove a profile, and a callback does not prove it worked.
//     Success is decided ONLY by observing the result: the service no longer lists the profile, the managed-proxy file is gone, and
//     the system's effective proxy settings no longer use the profile's PAC address, all within a bounded wait.
// Unrelated profiles and payloads are never described or removed (identifier + organisation + payload shape must all match).
#import <objc/message.h>
#import <CFNetwork/CFNetwork.h>
#import "../Shared/MBXProfileMigration.h"

static NSString *MBXMigrationPath(void){return MBXDataPath(@"/var/mobile/Library/MYbloXXOne/ProfileMigration.plist");}
// Durable: written to a temporary file, flushed to disk, renamed over the record, and the directory is flushed too.
static BOOL MBXMigrationWriteDurable(NSDictionary *d){
 NSString *path=MBXMigrationPath();if(!path.length)return NO;
 NSMutableDictionary *m=[d mutableCopy];m[@"updated"]=[NSDate date];
 NSData *data=[NSPropertyListSerialization dataWithPropertyList:m format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];if(!data)return NO;
 [FM() createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
 NSString *tmp=[path stringByAppendingString:@".tmp"];
 int fd=open(tmp.fileSystemRepresentation,O_WRONLY|O_CREAT|O_TRUNC|O_NOFOLLOW,0600);if(fd<0)return NO;
 BOOL ok=write(fd,data.bytes,data.length)==(ssize_t)data.length&&fcntl(fd,F_FULLFSYNC)!=-1;close(fd);
 if(!ok||rename(tmp.fileSystemRepresentation,path.fileSystemRepresentation)!=0){unlink(tmp.fileSystemRepresentation);return NO;}
 int dfd=open(path.stringByDeletingLastPathComponent.fileSystemRepresentation,O_RDONLY);if(dfd>=0){fcntl(dfd,F_FULLFSYNC);close(dfd);}
 return YES;
}
#import "../Shared/MBXProfileService.h" // list / describe / remove / effective proxy: shared with the Settings component
static MBXMigrationEnv *MBXRealMigrationEnv(void){
 MBXMigrationEnv *e=[MBXMigrationEnv new];
 e.list=^NSArray *{return MBXServiceList();};e.describe=^NSDictionary *(NSString *i){return MBXServiceDescribe(i);};
 e.effectivePAC=^NSString *{CFDictionaryRef px=CFNetworkCopySystemProxySettings();NSDictionary *d=px?CFBridgingRelease(px):nil;NSString *u=[d[(__bridge NSString *)kCFProxyAutoConfigurationURLKey] description]?:[d[@"ProxyAutoConfigURLString"] description];return u.length?u:nil;};
 e.remove=^(NSString *i){MBXServiceRemove(i);};e.managedGone=^BOOL{return (BOOL)!managedOccupied();};e.effectiveClear=^BOOL(NSString *p){return MBXEffectiveProxyClear(p);};
 e.record=^BOOL(NSDictionary *d){return MBXMigrationWriteDurable(d);};e.loadRecord=^NSDictionary *{NSString *p=MBXMigrationPath();return p.length?[NSDictionary dictionaryWithContentsOfFile:p]:nil;};
 e.apply=^int(NSString *mode){int rc=MBXApplyRuntime(mode);if(!rc){updateMarkers(mode,YES);rc=saveState(mode,YES);}return rc;};
 e.owned=^BOOL{return ownedLink();};e.wait=^{usleep(500000);};e.steps=20;
 NSDictionary *saved=loadSavedState();e.savedEnabled=saved[@"enabled"]?[saved[@"enabled"] boolValue]:YES;
 NSString *mode=selectedMode();if(!validMode(mode)&&![mode isEqual:@"Custom"])mode=@"Default";e.mode=mode;
 return e;
}
// userChose NO: read-only inspection (Enable, Repair, startup). It never removes a profile; a recognised one returns MBX_MIGRATE_SWITCH_NEEDED.
// userChose YES: only the explicit "migrateprofile" action after the person chose Switch to Native Protection.
static int MBXMigrateLegacyProfile(BOOL userChose){
 int rc=MBXMigrationRun(MBXRealMigrationEnv(),userChose,^(NSString *line){logLine(line);MBXProfileDiagNote(line);});
 MBXProfileDiagNote([NSString stringWithFormat:@"MIGRATE result=%d userChose=%d",rc,userChose]);return rc;
}
