#pragma once
// MYbloXX Shield policy: scoped permissions, expiry, one-time grants and recent activity.
//
// Pure Foundation so the same code runs in Safari/SpringBoard tweaks, the blocked-page server, the
// privileged helper, Settings and the native macOS tests.
//
// Scopes are never combined:
//   popup        source website (host and its subdomains) may create new windows
//   appstore     one source app (bundle id) may launch the App Store
//   appredirect  one source app may open one destination app (source -> destination)
// Network website exceptions (destination domain) are a different layer, stored by MBXWebsiteRules.h
// and applied through the inline PAC. A Shield permission never implies a website exception and vice versa.
//
// Durations: once (ONE attempt, valid for at most 120 s; see below), temp (15 minutes), always. `block` (popups only) is a standing refusal:
// the source website is blocked without asking again until the user revokes it in Permissions. Among matching grants the
// most specific website wins, so a block for example.com does not override an allow for shop.example.com.
// Allow Once is a single-use RETRY approval, not a 120-second allowance and not a resumed attempt. The attempt the prompt was shown for has
// already been declined and ends there; the person's second tap is a NEW attempt. What lets that retry through is matching, not identity:
//   a once grant matches a later attempt only when kind, source app, destination and URL scheme (the scheme only, never the URL) are all the
//   same as in the prompt, and it is still inside its 120 s window in the same boot session (monotonic and wall clock both). The first
//   EXECUTING transition that matches consumes it under the file lock and the consumption must be saved, else that attempt is refused.
//   Everything else (another source, destination or scheme, a second independent tap, a concurrent duplicate, an expired or unsaved grant)
//   finds nothing and is asked again. The prompt's attempt id is stored only as a diagnostic label; it is not compared on the retry.
// Saving the permission does NOT resume the original redirect (the transition was declined and has no continuation; see MBXShieldPending.h
// for the exact limitation); the person sees "Allowed. Try again." and taps the link again. After a failed save nothing is allowed.
// once/temp grants are valid only in the boot session that created them, only while a monotonic
// clock AND the wall clock both say they are unexpired. Clock changes can therefore only shorten
// a grant, never extend it. They are not exported in backups and never survive a reboot.
#import <Foundation/Foundation.h>
#import <sys/file.h>
#import <sys/stat.h>
#import <unistd.h>
#import <errno.h>
#import <fcntl.h>
#import <sys/sysctl.h>
#import <time.h>
#import "MBXWebsiteRules.h"
#import "MBXClock.h"

#define MBX_SHIELD_ONCE_SECONDS 120.0
#define MBX_SHIELD_TEMP_SECONDS 900.0
#define MBX_SHIELD_MAX_GRANTS 200
#define MBX_SHIELD_MAX_ACTIVITY 40

static inline NSString *MBXShieldPermissionsFile(void){return MBXRuleFile(@"var/mobile/Library/MYbloXXOne/ShieldPermissions.plist");}
static inline NSString *MBXShieldActivityFile(void){return MBXRuleFile(@"var/mobile/Library/MYbloXXOne/ShieldActivity.plist");}

static inline BOOL MBXShieldKindValid(NSString *k){return [@[@"popup",@"appstore",@"appredirect"] containsObject:k];}
static inline BOOL MBXShieldModeValid(NSString *m){return [@[@"once",@"temp",@"always",@"block"] containsObject:m];}
static inline BOOL MBXShieldBundleValid(NSString *s){
 if(![s isKindOfClass:NSString.class]||s.length<3||s.length>200||![s containsString:@"."])return NO;
 NSCharacterSet *bad=[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_"].invertedSet;return [s rangeOfCharacterFromSet:bad].location==NSNotFound;
}
// Hosts only. IP literals and single-label hosts are valid popup sources on purpose (intranet pages).
static inline NSString *MBXShieldHost(NSString *raw){
 if(![raw isKindOfClass:NSString.class]||!raw.length||raw.length>253)return nil;NSString *h=raw.lowercaseString;
 NSCharacterSet *bad=[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz0123456789-.:[]"].invertedSet;if([h rangeOfCharacterFromSet:bad].location!=NSNotFound)return nil;
 if([h hasPrefix:@"."]||[h hasSuffix:@"."]||[h containsString:@".."])return nil;return h;
}
static inline BOOL MBXShieldSourceValid(NSString *kind,NSString *source){return [kind isEqual:@"popup"]?MBXShieldHost(source)!=nil:MBXShieldBundleValid(source);}
static inline BOOL MBXShieldDestValid(NSString *kind,NSString *dest){if(![kind isEqual:@"appredirect"])return !dest.length;return MBXShieldBundleValid(dest);}

static inline BOOL MBXShieldGrantLive(NSDictionary *g){
 if(![g isKindOfClass:NSDictionary.class])return NO;NSString *kind=g[@"kind"],*mode=g[@"mode"],*source=g[@"source"],*dest=g[@"dest"]?:@"";
 if(!MBXShieldKindValid(kind)||!MBXShieldModeValid(mode)||!MBXShieldSourceValid(kind,source)||!MBXShieldDestValid(kind,dest)||![g[@"id"] isKindOfClass:NSString.class])return NO;
 if([mode isEqual:@"always"]||[mode isEqual:@"block"])return YES;
 return MBXClockLive(g); // same boot session, and BOTH clocks must agree it is unexpired
}

// ---- locked storage -------------------------------------------------------------------------
// Several processes write these files: SpringBoard and Preferences as "mobile", the helper and installer scripts as root. A file or lock
// created by root used to be unopenable for read-write by SpringBoard, which made every Allow fail with "could not be saved". So:
//  * the lock is taken with flock(), which needs no write access: if read-write is refused the lock is opened read-only;
//  * anything root creates is handed to mobile (501): the lock is 0600 and the data file 0644, so only mobile and root can take the lock or change a
//    permission; no other process can write either, and nothing outside the MYbloXX folder is touched;
//  * the real reason for a failure is kept (MBXShieldLastError) so diagnostics can say why instead of a generic message.
static NSString *MBXShieldLastErrorValue __attribute__((unused));
static inline NSString *MBXShieldLastError(void){return MBXShieldLastErrorValue?:@"";}
static inline void MBXShieldSetError(NSString *what,int err){MBXShieldLastErrorValue=err?[NSString stringWithFormat:@"%@ (errno %d)",what,err]:what;}
static inline void MBXShieldHandOver(NSString *path,mode_t mode){if(geteuid()==0){chown(path.fileSystemRepresentation,501,501);chmod(path.fileSystemRepresentation,mode);}}
static inline int MBXShieldLock(NSString *path){
 NSString *lock=[path stringByAppendingString:@".lock"],*dir=[lock stringByDeletingLastPathComponent];
 BOOL fresh=![NSFileManager.defaultManager fileExistsAtPath:dir];
 [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];if(fresh)MBXShieldHandOver(dir,0755);
 BOOL existed=[NSFileManager.defaultManager fileExistsAtPath:lock];
 int fd=open(lock.fileSystemRepresentation,O_CREAT|O_RDWR,0600);
 if(fd<0){int first=errno;fd=open(lock.fileSystemRepresentation,O_RDONLY);if(fd<0){MBXShieldSetError(@"the lock file cannot be opened",first);return -1;}}
 else if(!existed)MBXShieldHandOver(lock,0600);
 if(flock(fd,LOCK_EX)!=0){int e=errno;close(fd);MBXShieldSetError(@"the lock could not be taken",e);return -1;}
 return fd;
}
static inline void MBXShieldUnlock(int fd){if(fd>=0){flock(fd,LOCK_UN);close(fd);}}
static inline NSMutableArray *MBXShieldReadGrants(NSString *path){
 NSDictionary *root=[NSDictionary dictionaryWithContentsOfFile:path];NSArray *items=[root[@"grants"] isKindOfClass:NSArray.class]?root[@"grants"]:@[];
 NSMutableArray *out=[NSMutableArray array];for(id g in items)if(MBXShieldGrantLive(g)&&out.count<MBX_SHIELD_MAX_GRANTS)[out addObject:g];return out;
}
static inline BOOL MBXShieldWriteGrants(NSString *path,NSArray *grants){
 NSData *data=[NSPropertyListSerialization dataWithPropertyList:@{@"version":@1,@"grants":grants} format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];
 if(!data){MBXShieldSetError(@"the permissions could not be encoded",0);return NO;}
 NSError *err=nil;
 if(![data writeToFile:path options:NSDataWritingAtomic error:&err]){MBXShieldSetError([@"the permissions file cannot be written: " stringByAppendingString:err.localizedDescription?:@"unknown"],(int)err.code);return NO;}
 MBXShieldHandOver(path,0644);return YES;
}

// Run by the root helper: hands the Shield files (and their lock files) to mobile so SpringBoard can always save a permission.
static inline void MBXShieldRepairOwnership(void){
 if(geteuid()!=0)return;NSString *p=MBXShieldPermissionsFile(),*a=MBXShieldActivityFile();
 MBXShieldHandOver(p.stringByDeletingLastPathComponent,0755);
 for(NSString *f in @[p,a])for(NSString *x in @[f,[f stringByAppendingString:@".lock"]])if([NSFileManager.defaultManager fileExistsAtPath:x])MBXShieldHandOver(x,[x hasSuffix:@".lock"]?0600:0644);
}
// ---- grant lifecycle ------------------------------------------------------------------------
static inline BOOL MBXShieldSchemeValid(NSString *scheme){
 if(![scheme isKindOfClass:NSString.class]||!scheme.length||scheme.length>32)return NO;
 NSCharacterSet *ok=[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz0123456789+.-"];
 return [scheme rangeOfCharacterFromSet:ok.invertedSet].location==NSNotFound&&[scheme characterAtIndex:0]>='a'&&[scheme characterAtIndex:0]<='z';
}
static inline NSString *MBXShieldNormalScheme(NSString *scheme){NSString *l=[scheme isKindOfClass:NSString.class]?scheme.lowercaseString:nil;return MBXShieldSchemeValid(l)?l:nil;}
static inline NSDictionary *MBXShieldAddGrantFor(NSString *path,NSString *kind,NSString *source,NSString *dest,NSString *mode,NSString *scheme,NSString *attempt){
 dest=dest?:@"";scheme=MBXShieldNormalScheme(scheme);if(kind&&[kind isEqual:@"popup"])source=MBXShieldHost(source);
 if(!MBXShieldKindValid(kind)||!MBXShieldModeValid(mode)||!MBXShieldSourceValid(kind,source)||!MBXShieldDestValid(kind,dest)){MBXShieldSetError(@"the permission request is not valid",0);return nil;}
 MBXShieldSetError(@"",0);int lock=MBXShieldLock(path);if(lock<0)return nil;NSDictionary *result=nil;
 NSMutableArray *grants=MBXShieldReadGrants(path);
 // A new permission replaces the one it supersedes. A one-time grant never replaces a longer-lived one (it could only weaken it).
 BOOL isOnce=[mode isEqual:@"once"];
 for(NSDictionary *g in [grants copy])if([g[@"kind"] isEqual:kind]&&[g[@"source"] isEqual:source]&&[(g[@"dest"]?:@"") isEqual:dest]&&(!isOnce||[g[@"mode"] isEqual:@"once"]))[grants removeObject:g];
 if(grants.count<MBX_SHIELD_MAX_GRANTS){
  if([mode isEqual:@"block"]&&![kind isEqual:@"popup"]&&![kind isEqual:@"appstore"]&&![kind isEqual:@"appredirect"]){MBXShieldSetError(@"this kind cannot have a standing block",0);MBXShieldUnlock(lock);return nil;} // websites and app redirects can have a standing block
  double life=[mode isEqual:@"once"]?MBX_SHIELD_ONCE_SECONDS:MBX_SHIELD_TEMP_SECONDS;
  NSMutableDictionary *g=[@{@"id":NSUUID.UUID.UUIDString,@"kind":kind,@"source":source,@"mode":mode,@"created":@(MBXShieldWall())} mutableCopy];if(dest.length)g[@"dest"]=dest;
  if(isOnce){if(scheme)g[@"scheme"]=scheme;if([attempt isKindOfClass:NSString.class]&&attempt.length&&attempt.length<=64)g[@"attempt"]=attempt;} // what exactly it authorises
  if(![mode isEqual:@"always"]&&![mode isEqual:@"block"])MBXClockStamp(g,life);
  [grants addObject:g];
  if(MBXShieldWriteGrants(path,grants)){
   // Success is reported only after the saved file is read back and holds this exact permission.
   BOOL saved=NO;for(NSDictionary *r in MBXShieldReadGrants(path))if([r[@"id"] isEqual:g[@"id"]]){saved=YES;break;}
   if(saved)result=g;else MBXShieldSetError(@"the permission was written but could not be read back",0);
  }
 }else MBXShieldSetError(@"too many saved permissions",0);
 MBXShieldUnlock(lock);return result;
}
static inline NSDictionary *MBXShieldAddGrant(NSString *path,NSString *kind,NSString *source,NSString *dest,NSString *mode){return MBXShieldAddGrantFor(path,kind,source,dest,mode,nil,nil);}
// Judges one attempt against the saved permissions. Returns @{@"verdict":@"allow"|@"block",@"mode":...} or nil when nothing
// applies (the caller then asks). A one-time grant is consumed only when `consume` is YES and only when no longer-lived
// grant already covers the attempt, so one tap cannot burn a standing permission. The most specific matching website wins
// between a block and an allow; between allows the longer-lived one wins.
static inline NSDictionary *MBXShieldDecideScheme(NSString *path,NSString *kind,NSString *source,NSString *dest,NSString *scheme,BOOL consume){
 if(!MBXShieldKindValid(kind))return nil;dest=dest?:@"";scheme=MBXShieldNormalScheme(scheme);if([kind isEqual:@"popup"])source=MBXShieldHost(source);if(!MBXShieldSourceValid(kind,source))return nil;
 int lock=MBXShieldLock(path);if(lock<0)return nil;NSMutableArray *grants=MBXShieldReadGrants(path);NSDictionary *onceMatch=nil;NSString *allowMode=nil;NSUInteger allowLen=0,blockLen=0;BOOL blocked=NO;
 for(NSDictionary *g in grants){
  if(![g[@"kind"] isEqual:kind])continue;NSString *gs=g[@"source"];BOOL match;
  if([kind isEqual:@"popup"])match=[source isEqual:gs]||[source hasSuffix:[@"." stringByAppendingString:gs]];
  else if([kind isEqual:@"appredirect"])match=[source isEqual:gs]&&[dest isEqual:g[@"dest"]];
  else match=[source isEqual:gs];
  if(!match)continue;
  if([g[@"mode"] isEqual:@"block"]){blocked=YES;blockLen=MAX(blockLen,gs.length);}
  else if([g[@"mode"] isEqual:@"once"]){
   // A one-time grant that names a scheme authorises only that scheme; if the scheme cannot be observed now it does not match.
   NSString *gscheme=g[@"scheme"];if(gscheme.length&&![gscheme isEqual:scheme])continue;
   onceMatch=g;
  }
  else if(!allowMode){allowMode=g[@"mode"];allowLen=gs.length;}
 }
 NSDictionary *result=nil;
 if(blocked&&(!(allowMode||onceMatch)||blockLen>=MAX(allowLen,onceMatch?[onceMatch[@"source"] length]:0)))result=@{@"verdict":@"block",@"mode":@"block"};
 else if(allowMode)result=@{@"verdict":@"allow",@"mode":allowMode};
 else if(onceMatch){result=@{@"verdict":@"allow",@"mode":@"once"};if(consume){
  // Consumed under the lock, and the consumption must reach storage: otherwise the same approval could be used again, so refuse.
  [grants removeObject:onceMatch];if(!MBXShieldWriteGrants(path,grants))result=nil;
 }}
 MBXShieldUnlock(lock);return result;
}
static inline NSDictionary *MBXShieldDecide(NSString *path,NSString *kind,NSString *source,NSString *dest,BOOL consume){return MBXShieldDecideScheme(path,kind,source,dest,nil,consume);}
static inline NSString *MBXShieldAllowsScheme(NSString *path,NSString *kind,NSString *source,NSString *dest,NSString *scheme,BOOL consume){
 NSDictionary *d=MBXShieldDecideScheme(path,kind,source,dest,scheme,consume);return [d[@"verdict"] isEqual:@"allow"]?d[@"mode"]:nil;
}
// Allow-only view of the same decision: the grant mode when the attempt is allowed, nil when it is blocked or undecided.
static inline NSString *MBXShieldAllows(NSString *path,NSString *kind,NSString *source,NSString *dest,BOOL consume){
 NSDictionary *d=MBXShieldDecide(path,kind,source,dest,consume);return [d[@"verdict"] isEqual:@"allow"]?d[@"mode"]:nil;
}
static inline BOOL MBXShieldRevoke(NSString *path,NSString *identifier){
 int lock=MBXShieldLock(path);if(lock<0)return NO;NSMutableArray *grants=MBXShieldReadGrants(path);BOOL changed=NO;
 for(NSDictionary *g in [grants copy])if([g[@"id"] isEqual:identifier]){[grants removeObject:g];changed=YES;}
 BOOL ok=changed?MBXShieldWriteGrants(path,grants):NO;MBXShieldUnlock(lock);return ok;
}
// Removes expired / invalid records from disk; returns live grants for display.
static inline NSArray *MBXShieldLiveGrants(NSString *path){
 int lock=MBXShieldLock(path);NSMutableArray *grants=MBXShieldReadGrants(path);
 if(lock>=0){NSDictionary *root=[NSDictionary dictionaryWithContentsOfFile:path];if([root[@"grants"] count]!=grants.count)MBXShieldWriteGrants(path,grants);MBXShieldUnlock(lock);}
 return grants;
}
// Backup/restore carry only standing permissions. Temporary and one-time grants are never exported or imported.
static inline NSArray *MBXShieldExportPermanent(NSString *path){
 NSMutableArray *out=[NSMutableArray array];for(NSDictionary *g in MBXShieldReadGrants(path))if([g[@"mode"] isEqual:@"always"]||[g[@"mode"] isEqual:@"block"]){
  NSMutableDictionary *e=[@{@"kind":g[@"kind"],@"source":g[@"source"]} mutableCopy];if([g[@"dest"] length])e[@"dest"]=g[@"dest"];if([g[@"mode"] isEqual:@"block"])e[@"mode"]=@"block";
  [out addObject:e];
 }
 return out;
}
// Validates everything first; returns nil (and changes nothing) if any entry is malformed.
static inline NSArray *MBXShieldValidatedPermanent(id raw){
 if(raw==nil)return @[];if(![raw isKindOfClass:NSArray.class]||[raw count]>MBX_SHIELD_MAX_GRANTS)return nil;NSMutableArray *out=[NSMutableArray array];
 for(id e in raw){
  if(![e isKindOfClass:NSDictionary.class])return nil;NSString *k=e[@"kind"],*s=e[@"source"],*d=e[@"dest"]?:@"",*m=e[@"mode"];if([k isEqual:@"popup"])s=MBXShieldHost(s);
  if(m!=nil&&!([m isEqual:@"always"]||[m isEqual:@"block"]))return nil; // older backups have no mode: standing allow
  if(!MBXShieldKindValid(k)||!MBXShieldSourceValid(k,s)||!MBXShieldDestValid(k,d))return nil;NSMutableDictionary *n=[@{@"kind":k,@"source":s} mutableCopy];if(d.length)n[@"dest"]=d;if([m isEqual:@"block"])n[@"mode"]=@"block";[out addObject:n];}
 return out;
}
// Replaces standing permissions with `permanent` while keeping this boot's live temporary grants untouched.
static inline BOOL MBXShieldReplacePermanent(NSString *path,NSArray *permanent){
 int lock=MBXShieldLock(path);if(lock<0)return NO;NSMutableArray *grants=MBXShieldReadGrants(path);
 for(NSDictionary *g in [grants copy])if([g[@"mode"] isEqual:@"always"]||[g[@"mode"] isEqual:@"block"])[grants removeObject:g];
 for(NSDictionary *e in permanent){NSMutableDictionary *g=[@{@"id":NSUUID.UUID.UUIDString,@"kind":e[@"kind"],@"source":e[@"source"],@"mode":[e[@"mode"] isEqual:@"block"]?@"block":@"always",@"created":@(MBXShieldWall())} mutableCopy];if([e[@"dest"] length])g[@"dest"]=e[@"dest"];[grants addObject:g];}
 BOOL ok=MBXShieldWriteGrants(path,grants);MBXShieldUnlock(lock);return ok;
}

// ---- browser website rules have no switch ----------------------------------------------------------------
// Earlier builds had "Use My Browser Rules" (Enabled) and "Blocked Page Notices" (ShowBlocked). Both are gone: rules always apply
// in supported browsers and blocked-page feedback is always on. Nothing reads either key any more, so a stale NO (from an old
// preference file or an old backup) is inert. This keeps the stored values honest as well and returns whether rules had been Off.
//   One thing was coupled: popup blocking also required Enabled. A saved Enabled=NO with BlockPopups=YES therefore meant popups
//   were NOT being blocked. To keep popup decisions exactly as they were, that combination becomes BlockPopups=NO.
//   The user's rules (Blocked, Allowed, URLs) and every other key are returned untouched.
static inline NSDictionary *MBXShieldNormalizedRules(NSDictionary *saved,BOOL *rulesWereOff){
 if(![saved isKindOfClass:NSDictionary.class]){if(rulesWereOff)*rulesWereOff=NO;return saved;}
 BOOL off=saved[@"Enabled"]&&![saved[@"Enabled"] boolValue];
 if(rulesWereOff)*rulesWereOff=off;
 BOOL fine=saved[@"Enabled"]&&[saved[@"Enabled"] boolValue]&&(!saved[@"ShowBlocked"]||[saved[@"ShowBlocked"] boolValue]);
 if(fine)return saved;
 NSMutableDictionary *next=[saved mutableCopy];
 if(off&&saved[@"BlockPopups"]&&[saved[@"BlockPopups"] boolValue])next[@"BlockPopups"]=@NO;
 next[@"Enabled"]=@YES;next[@"ShowBlocked"]=@YES;
 return next;
}
// ---- popup policy ---------------------------------------------------------------------------
// settings: the Shield preferences (BlockPopups, PopupMode). userGesture: -1 unknown, 0 no, 1 yes.
// Standard blocks windows that were not started by a tap/click and windows whose destination the
// user's own rules or the active filter already block. A gesture is NOT treated as proof that a window is wanted
// in Strict. Strict blocks every new window unless the source site has a popup permission.
typedef NS_ENUM(NSInteger,MBXPopupVerdict){MBXPopupAllow=0,MBXPopupBlockStrict,MBXPopupBlockNoGesture,MBXPopupBlockDestination};
static inline BOOL MBXShieldStrict(NSDictionary *settings){return ![settings[@"PopupMode"] isEqual:@"standard"];}
static inline MBXPopupVerdict MBXShieldPopupVerdict(NSDictionary *settings,int userGesture,BOOL destinationBlocked){
 if(![settings[@"BlockPopups"] boolValue])return MBXPopupAllow; // popups follow only their own switch; website rules have none
 if(MBXShieldStrict(settings))return MBXPopupBlockStrict;
 if(userGesture==0)return MBXPopupBlockNoGesture;
 if(destinationBlocked)return MBXPopupBlockDestination;
 return MBXPopupAllow;
}

// ---- recent activity ------------------------------------------------------------------------
// Local, capped, host-only: no paths, queries or fragments are ever stored.
static inline NSString *MBXShieldSafeEndpoint(NSString *value,BOOL bundle){
 if(![value isKindOfClass:NSString.class]||!value.length)return @"";if(bundle)return MBXShieldBundleValid(value)?value:@"";NSString *h=MBXShieldHost(value);return h?:@"";
}
// `scheme` is what the event knows about the link type: nil = not known (an event from before this field, or one that never saw the link),
// @"" = known to have none (an app-open request), otherwise the link scheme. Allow Once from history is offered only when it is known, so it
// is never wider than the live prompt's one-time permission.
static inline void MBXShieldRecordActivityScheme(NSString *path,NSString *type,NSString *source,NSString *dest,NSString *reason,NSString *scheme,BOOL schemeKnown){
 if(![@[@"popup",@"website",@"appstore",@"appredirect"] containsObject:type])return;
 // popup: source site -> destination site; website: source app -> destination site; appstore: source app only; appredirect: source app -> destination app.
 NSString *s=MBXShieldSafeEndpoint(source,![type isEqual:@"popup"]),*d=MBXShieldSafeEndpoint(dest,[type isEqual:@"appredirect"]);if([type isEqual:@"appstore"])d=@"";
 NSString *why=[reason isKindOfClass:NSString.class]&&reason.length<=48?reason:@"blocked";
 int lock=MBXShieldLock(path);if(lock<0)return;
 NSDictionary *root=[NSDictionary dictionaryWithContentsOfFile:path];NSMutableArray *items=[([root[@"items"] isKindOfClass:NSArray.class]?root[@"items"]:@[]) mutableCopy];
 NSString *schemeText=schemeKnown?(MBXShieldNormalScheme(scheme)?:@""):nil;
 NSDictionary *same=nil;for(NSDictionary *i in items)if([i[@"type"] isEqual:type]&&[i[@"source"] isEqual:s]&&[i[@"dest"] isEqual:d]&&[i[@"reason"] isEqual:why]&&((!i[@"scheme"]&&!schemeText)||(schemeText&&[i[@"scheme"] isEqual:schemeText]))){same=i;break;}
 NSMutableDictionary *entry=same?[same mutableCopy]:[@{@"type":type,@"source":s,@"dest":d,@"reason":why,@"count":@0,@"first":@(MBXShieldWall())} mutableCopy];if(!same&&schemeText)entry[@"scheme"]=schemeText;
 if(same)[items removeObject:same];entry[@"count"]=@([entry[@"count"] integerValue]+1);entry[@"last"]=@(MBXShieldWall());[items insertObject:entry atIndex:0];
 while(items.count>MBX_SHIELD_MAX_ACTIVITY)[items removeLastObject];
 NSData *data=[NSPropertyListSerialization dataWithPropertyList:@{@"version":@1,@"items":items} format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];if(data)[data writeToFile:path atomically:YES];MBXShieldUnlock(lock);
}
static inline void MBXShieldRecordActivity(NSString *path,NSString *type,NSString *source,NSString *dest,NSString *reason){MBXShieldRecordActivityScheme(path,type,source,dest,reason,nil,NO);}
static inline NSArray *MBXShieldActivity(NSString *path){NSDictionary *root=[NSDictionary dictionaryWithContentsOfFile:path];return [root[@"items"] isKindOfClass:NSArray.class]?root[@"items"]:@[];}
// Removes exactly one history entry (the one with this identity). Permissions and every other entry are untouched.
static inline BOOL MBXShieldDismissActivity(NSString *path,NSDictionary *entry){
 int lock=MBXShieldLock(path);if(lock<0)return NO;
 NSMutableArray *items=[MBXShieldActivity(path) mutableCopy];BOOL found=NO;
 for(NSDictionary *i in [items copy])if([i[@"type"] isEqual:entry[@"type"]]&&[i[@"source"] isEqual:entry[@"source"]]&&[(i[@"dest"]?:@"") isEqual:(entry[@"dest"]?:@"")]&&[i[@"reason"] isEqual:entry[@"reason"]]&&[(i[@"scheme"]?:@"?") isEqual:(entry[@"scheme"]?:@"?")]&&[i[@"first"] isEqual:entry[@"first"]]){[items removeObject:i];found=YES;break;}
 BOOL ok=YES;
 if(found){if(!items.count)[NSFileManager.defaultManager removeItemAtPath:path error:NULL];else{NSData *data=[NSPropertyListSerialization dataWithPropertyList:@{@"version":@1,@"items":items} format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];ok=data&&[data writeToFile:path atomically:YES];}}
 MBXShieldUnlock(lock);return found&&ok;
}
// One list at a time: the popup screens and the redirect screens each show and clear only their own kinds of event.
static inline NSArray *MBXShieldActivityOfTypes(NSString *path,NSArray *types){
 NSMutableArray *out=[NSMutableArray array];for(NSDictionary *i in MBXShieldActivity(path))if([types containsObject:i[@"type"]])[out addObject:i];return out;
}
static inline BOOL MBXShieldClearActivityTypes(NSString *path,NSArray *types){
 int lock=MBXShieldLock(path);if(lock<0)return NO;
 NSMutableArray *keep=[NSMutableArray array];for(NSDictionary *i in MBXShieldActivity(path))if(![types containsObject:i[@"type"]])[keep addObject:i];
 BOOL ok=YES;
 if(!keep.count)[NSFileManager.defaultManager removeItemAtPath:path error:NULL];
 else{NSData *data=[NSPropertyListSerialization dataWithPropertyList:@{@"version":@1,@"items":keep} format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];ok=data&&[data writeToFile:path atomically:YES];}
 MBXShieldUnlock(lock);return ok;
}
static inline BOOL MBXShieldClearActivity(NSString *path){int lock=MBXShieldLock(path);if(lock<0)return NO;[NSFileManager.defaultManager removeItemAtPath:path error:NULL];MBXShieldUnlock(lock);return YES;}

// Presentation rate limit (per process): same key is announced at most once per `seconds`. It only
// suppresses the notice; it never grants anything and the attempt is still counted in the activity list.
static inline BOOL MBXShieldShouldNotify(NSMutableDictionary *last,NSString *key,double now,double seconds){
 double previous=[last[key] doubleValue];if(previous>0&&now>=previous&&now-previous<seconds)return NO;last[key]=@(now);if(last.count>128)[last removeAllObjects];return YES;
}

// ---- wording ---------------------------------------------------------------------------------
static inline NSString *MBXShieldTitle(NSString *type){
 if([type isEqual:@"popup"])return @"Pop-Up Blocked";if([type isEqual:@"appstore"])return @"App Store Redirect Blocked";if([type isEqual:@"appredirect"])return @"App Redirect Blocked";return @"Website Blocked";
}
static inline NSString *MBXShieldReasonText(NSString *reason){
 NSDictionary *t=@{@"popup-strict":@"Strict pop-up protection blocks every new window until you allow this site.",
  @"popup-nogesture":@"This window opened without a tap or click.",
  @"popup-destination":@"This window was going to a website your rules block.",
  @"popup-saved-block":@"You chose Always Block for this website.",
  @"popup-busy":@"Blocked. Another pop-up question was already on screen.",
  @"popup-block-once":@"You chose Block This Time. Nothing was saved.",
  @"custom-rule":@"A rule you added blocks this website.",
  @"filter-mode":@"The active MYbloXX® One. blocking mode blocks this website.",
  @"appstore":@"Shield stops this app from opening the App Store on its own.",
  @"appredirect":@"Shield stops this app from opening another app on its own.",
  @"prompt-suppressed":@"Blocked. A prompt for this app was already showing or had just been shown, so you were not asked again.",
  @"prompt-unavailable":@"Blocked. No prompt could be shown at that moment, so there was no option to allow it.",
  @"save-failed-access":@"You chose Allow, but MYbloXX\u00ae One. could not open its permissions file, so nothing was allowed.",
  @"save-failed-write":@"You chose Allow, but the permission could not be written to storage, so nothing was allowed. Your earlier permissions are unchanged.",
  @"save-failed-check":@"You chose Allow, but the saved permission could not be confirmed, so nothing was allowed.",
  @"save-failed":@"You chose Allow, but the permission could not be saved, so nothing was allowed."};
 return t[reason]?:@"Blocked by MYbloXX® One.";
}
// The activity list shows a plain reason; the exact system error stays in MBXShieldLastError() and the log.
static inline NSString *MBXShieldSaveFailureReason(void){
 NSString *e=MBXShieldLastError();
 if([e containsString:@"lock"])return @"save-failed-access";if([e containsString:@"cannot be written"]||[e containsString:@"encoded"])return @"save-failed-write";
 if([e containsString:@"read back"])return @"save-failed-check";return @"save-failed";
}
static inline NSString *MBXShieldDurationText(NSString *mode){return [mode isEqual:@"once"]?@"once":[mode isEqual:@"temp"]?@"for 15 minutes":[mode isEqual:@"block"]?@"never (blocked)":@"always";}
