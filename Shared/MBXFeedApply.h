#pragma once
// The phone's side of the feed update: verify one signed manifest, then bring each component (caller list, SMS junk rules and links) up to date
// on its own. Foundation only, with the download supplied by the caller, so the update helper uses it for real and the desktop tests drive the very
// same code with fake downloads, corrupt files and a failing component.
//
// What is checked before anything on the phone changes, per component, and all of it before the first byte is swapped in:
//   * the manifest is signed by the MYbloXX feed key (Ed25519, Shared/MBXEd25519.h) and its sequence is not older than one already applied;
//   * each artifact has exactly the size and SHA-256 the manifest lists;
//   * the content is structurally valid for what it is: a caller index that expands and validates, SMS rules that all compile in this phone's own
//     regex engine and run within the time budget, a link list whose count and form are exact;
//   * a component whose version is not newer than the installed one is skipped without downloading anything.
// A component that fails is left exactly as it was (its last working files stay live) and records why; the others are unaffected.
#import <Foundation/Foundation.h>
#import <unistd.h>
#import <sys/stat.h>
#import <zlib.h>
#import "MBXEd25519.h"
#import "MBXJCIndex.h"
#import "MBXFeedLive.h"

typedef NSData *(^MBXFeedFetcher)(NSString *name, NSUInteger limit);   // a file of the published feed by name; nil on any failure

#define MBX_FEED_SMS_BUDGET_MS 150.0   // per 500-character text on the phone; the build already enforces a stricter limit on a fast machine

static inline NSData *MBXFeedUnhex(NSString *hex){
 NSString *s=[hex stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 if(s.length%2)return nil;NSMutableData *d=[NSMutableData dataWithCapacity:s.length/2];
 for(NSUInteger i=0;i<s.length;i+=2){unsigned v=0;if(sscanf([[s substringWithRange:NSMakeRange(i,2)] UTF8String],"%2x",&v)!=1)return nil;uint8_t b=(uint8_t)v;[d appendBytes:&b length:1];}
 return d;
}
static inline NSString *MBXFeedSHA256Hex(NSData *data){
 uint8_t digest[32];mybed_sha256((const uint8_t *)data.bytes,data.length,digest);
 NSMutableString *hex=[NSMutableString string];for(int i=0;i<32;i++)[hex appendFormat:@"%02x",digest[i]];return hex;
}
static inline BOOL MBXFeedSafeName(id name){
 if(![name isKindOfClass:NSString.class]||![name length]||[name length]>96)return NO;
 for(NSUInteger i=0;i<[name length];i++){unichar c=[name characterAtIndex:i];BOOL ok=(c>='a'&&c<='z')||(c>='A'&&c<='Z')||(c>='0'&&c<='9')||c=='.'||c=='-'||c=='_';if(!ok)return NO;}
 return ![name hasPrefix:@"."];
}

// Downloads and verifies the manifest. nil (with `why`) when it is missing, badly signed, malformed or older than what was already applied.
static inline NSDictionary *MBXFeedVerifiedManifest(MBXFeedFetcher fetch,NSData *publicKey,long long lastSequence,NSString **why){
 NSData *body=fetch(@"manifest.json",512*1024),*sigText=fetch(@"manifest.sig",1024);
 if(!body.length||!sigText.length){if(why)*why=@"The update service could not be reached";return nil;}
 NSData *sig=MBXFeedUnhex([[NSString alloc] initWithData:sigText encoding:NSUTF8StringEncoding]?:@"");
 if(sig.length!=64||publicKey.length!=32||!myb_ed25519_verify(sig.bytes,body.bytes,body.length,publicKey.bytes)){if(why)*why=@"The update could not be verified";return nil;}
 id m=[NSJSONSerialization JSONObjectWithData:body options:0 error:NULL];
 if(![m isKindOfClass:NSDictionary.class]||![m[@"format"] isEqual:@1]||![m[@"sequence"] isKindOfClass:NSNumber.class]||![m[@"components"] isKindOfClass:NSDictionary.class]){if(why)*why=@"The update was not in a recognised form";return nil;}
 if([m[@"sequence"] longLongValue]<1||[m[@"sequence"] longLongValue]<lastSequence){if(why)*why=@"The update was older than one already applied";return nil;}
 return m;
}
// Downloads one artifact and checks it against the manifest entry: exact size and SHA-256.
static inline NSData *MBXFeedArtifact(NSDictionary *component,NSString *name,NSString *kind,NSUInteger cap,MBXFeedFetcher fetch){
 for(id a in component[@"artifacts"]){
  if(![a isKindOfClass:NSDictionary.class]||![a[@"name"] isEqual:name]||![a[@"kind"] isEqual:kind])continue;
  if(!MBXFeedSafeName(a[@"file"])||![a[@"size"] isKindOfClass:NSNumber.class]||![a[@"sha256"] isKindOfClass:NSString.class])return nil;
  NSUInteger size=[a[@"size"] unsignedIntegerValue];if(!size||size>cap)return nil;
  NSData *data=fetch(a[@"file"],size);
  if(data.length!=size||![[MBXFeedSHA256Hex(data) lowercaseString] isEqual:[a[@"sha256"] lowercaseString]])return nil;
  return data;
 }
 return nil;
}
// A gzip artifact is published and verified as opaque bytes (size and SHA-256 of the file itself, checked before anything is decoded). Only then is it
// expanded, never past `limit` bytes, and it must end cleanly: a truncated, oversized, trailing-garbage or malformed stream returns nil.
static inline NSData *MBXFeedInflate(NSData *gz,NSUInteger limit){
 if(gz.length<18||limit==0)return nil;
 z_stream z;memset(&z,0,sizeof z);if(inflateInit2(&z,15+16)!=Z_OK)return nil;
 NSMutableData *out=[NSMutableData data];uint8_t buf[32768];int rc=Z_OK;
 z.next_in=(Bytef *)gz.bytes;z.avail_in=(uInt)gz.length;
 while(rc==Z_OK){
  z.next_out=buf;z.avail_out=sizeof buf;rc=inflate(&z,Z_NO_FLUSH);
  NSUInteger n=sizeof buf-z.avail_out;
  if(out.length+n>limit){rc=Z_DATA_ERROR;break;}
  [out appendBytes:buf length:n];
 }
 BOOL clean=rc==Z_STREAM_END&&z.avail_in==0;inflateEnd(&z);
 return clean?out:nil;
}
// The gzip form of an artifact: `name` of kind `kind` (published beside the plain one), verified as bytes, expanded within `cap`, and the expanded
// content must match the decodedSize and decodedSha256 the signed manifest lists. nil when absent or anything fails (the caller falls back to the plain file).
static inline NSData *MBXFeedGzipArtifact(NSDictionary *component,NSString *name,NSString *kind,NSUInteger cap,MBXFeedFetcher fetch){
 for(id a in component[@"artifacts"]){
  if(![a isKindOfClass:NSDictionary.class]||![a[@"name"] isEqual:name]||![a[@"kind"] isEqual:kind])continue;
  if(![a[@"decodedSize"] isKindOfClass:NSNumber.class]||![a[@"decodedSha256"] isKindOfClass:NSString.class])return nil;
  NSUInteger decodedSize=[a[@"decodedSize"] unsignedIntegerValue];if(!decodedSize||decodedSize>cap)return nil;
  NSData *gz=MBXFeedArtifact(component,name,kind,cap,fetch);if(!gz)return nil;
  NSData *plain=MBXFeedInflate(gz,decodedSize);
  if(plain.length!=decodedSize||![[MBXFeedSHA256Hex(plain) lowercaseString] isEqual:[a[@"decodedSha256"] lowercaseString]])return nil;
  return plain;
 }
 return nil;
}
static inline BOOL MBXFeedSwap(NSString *live,NSData *data){
 [[NSFileManager defaultManager] createDirectoryAtPath:[live stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0755} error:NULL];
 NSString *tmp=[live stringByAppendingString:@".new"],*prev=[live stringByAppendingString:@".prev"];
 if(![data writeToFile:tmp options:0 error:NULL])return NO;
 chmod(tmp.fileSystemRepresentation,0644);
 if(access(live.fileSystemRepresentation,F_OK)==0){unlink(prev.fileSystemRepresentation);link(live.fileSystemRepresentation,prev.fileSystemRepresentation);}
 if(rename(tmp.fileSystemRepresentation,live.fileSystemRepresentation)!=0){unlink(tmp.fileSystemRepresentation);return NO;}
 return YES;
}
// Undoes a swap: the previous file comes back, or (when there was none) the new one is removed.
static inline void MBXFeedUndoSwap(NSString *live){
 NSString *prev=[live stringByAppendingString:@".prev"];
 if(access(prev.fileSystemRepresentation,F_OK)==0)rename(prev.fileSystemRepresentation,live.fileSystemRepresentation);else unlink(live.fileSystemRepresentation);
}

// ---- one component each -----------------------------------------------------------------------------------------------------------------------
// Each returns YES when the component is in a good state (updated or already current) and NO when its update failed and the old data was kept.
static inline BOOL MBXFeedHasArtifact(NSDictionary *component,NSString *kind){
 for(id a in component[@"artifacts"])if([a isKindOfClass:NSDictionary.class]&&[a[@"kind"] isEqual:kind])return YES;
 return NO;
}
// The caller component is two compact lists published together under one version: the known scammers (callers.idx) and the community reports
// (community.idx, only when there are any). Both are verified and validated before either is swapped in.
static inline BOOL MBXFeedApplyCallers(NSString *root,NSDictionary *component,MBXFeedFetcher fetch,NSMutableDictionary *cs,NSString **result){
 long long version=[component[@"version"] longLongValue];
 NSString *live=MBXFeedLivePath(root,MBX_FEED_CALLERS_FILE),*communityLive=MBXFeedLivePath(root,MBX_FEED_COMMUNITY_FILE);
 MBXJCIndex current;memset(&current,0,sizeof current);
 BOOL haveLive=mybjci_open(live.fileSystemRepresentation,&current);
 // A compact snapshot carries no version of its own: the update record does. An older two-tier file carries it in its header.
 long long installed=haveLive?(current.myc?[cs[@"version"] longLongValue]:(long long)current.version):0;if(haveLive)mybjci_close(&current);
 BOOL communityPublished=MBXFeedHasArtifact(component,@"community-myc"),haveCommunity=access(communityLive.fileSystemRepresentation,F_OK)==0;
 if(haveLive&&installed>=version&&(!communityPublished||haveCommunity)){*result=[NSString stringWithFormat:@"Already up to date (%lld)",installed];cs[@"version"]=@(installed);return YES;}
 NSDictionary *counts=[component[@"counts"] isKindOfClass:NSDictionary.class]?component[@"counts"]:nil;
 long long wantKnown=counts?[counts[@"junk"] longLongValue]:0,wantCommunity=counts?[counts[@"reported"] longLongValue]:0;
 // The compact lists (kinds callers-myc and community-myc) are preferred; the older transport stays published for phones that do not know them and is the fallback.
 // Either way every byte is checked against the signed size and hash, then each list is validated, before anything is swapped in.
 NSData *known=MBXFeedArtifact(component,@"callers-myc",@"callers-myc",32u*1024*1024,fetch),*community=nil;
 MBXJCIndex check,commCheck;memset(&check,0,sizeof check);memset(&commCheck,0,sizeof commCheck);
 if(known&&(!mybjci_validate(known.bytes,known.length,&check)||!check.myc||(wantKnown>0&&(long long)check.junk!=wantKnown)))known=nil;
 if(known&&communityPublished){
  community=MBXFeedArtifact(component,@"community",@"community-myc",32u*1024*1024,fetch);
  if(community&&(!mybjci_validate(community.bytes,community.length,&commCheck)||!commCheck.myc||(wantCommunity>0&&(long long)commCheck.junk!=wantCommunity)))community=nil;
  if(!community)known=nil;
 }
 BOOL legacy=NO;
 if(!known){
  NSData *transport=MBXFeedArtifact(component,@"callers",@"callers-transport",96u*1024*1024,fetch);
  if(!transport){*result=@"The download could not be verified; kept the working list";return NO;}
  size_t size=0;uint8_t *expanded=mybjci_expand(transport.bytes,transport.length,&size);
  memset(&check,0,sizeof check);
  if(!expanded||!mybjci_validate(expanded,size,&check)||(long long)check.version!=version){if(expanded)free(expanded);*result=@"The downloaded list was not valid; kept the working list";return NO;}
  known=[NSData dataWithBytesNoCopy:expanded length:size freeWhenDone:YES];legacy=YES;community=nil;
 }
 if(!MBXFeedSwap(live,known)){*result=@"The new list could not be saved; kept the working list";return NO;}
 if(community){if(!MBXFeedSwap(communityLive,community)){MBXFeedUndoSwap(live);*result=@"The new list could not be saved; kept the working list";return NO;}}
 else if(!communityPublished||legacy)unlink(communityLive.fileSystemRepresentation);   // nothing published for it (or the older file carries it): no stale copy stays behind
 cs[@"version"]=@(version);cs[@"counts"]=@{@"junk":@(check.junk),@"reported":@(community?commCheck.junk:check.reported)};
 *result=[NSString stringWithFormat:@"Updated to %lld",version];return YES;
}
static inline BOOL MBXFeedApplySMS(NSString *root,NSDictionary *component,MBXFeedFetcher fetch,NSMutableDictionary *cs,NSString **result){
 long long version=[component[@"version"] longLongValue];
 NSString *rulesPath=MBXFeedLivePath(root,MBX_FEED_RULES_FILE),*urlsPath=MBXFeedLivePath(root,MBX_FEED_URLS_FILE);
 long long installed=[cs[@"version"] longLongValue];
 BOOL filesThere=access(rulesPath.fileSystemRepresentation,F_OK)==0&&access(urlsPath.fileSystemRepresentation,F_OK)==0;
 if(filesThere&&installed>=version){*result=[NSString stringWithFormat:@"Already up to date (%lld)",installed];return YES;}
 NSData *rules=MBXFeedGzipArtifact(component,@"rules-gz",@"sms-rules-gz",4u*1024*1024,fetch);   // compact form first; the plain file is the fallback and what older phones use
 if(!rules)rules=MBXFeedArtifact(component,@"rules",@"sms-rules",4u*1024*1024,fetch);
 NSData *urls=rules?MBXFeedArtifact(component,@"urls",@"sms-urls",96u*1024*1024,fetch):nil;
 if(!rules||!urls){*result=@"The download could not be verified; kept the working rules";return NO;}
 long long rulesVersion=0,urlsVersion=0;NSUInteger urlCount=0;
 NSArray *compiled=MBXFeedCompileRules(rules,&rulesVersion);
 NSData *hashes=MBXFeedParseURLList(urls,&urlsVersion,&urlCount);
 if(!compiled||!hashes||rulesVersion!=version||urlsVersion!=version){*result=@"The downloaded rules were not valid on this phone; kept the working rules";return NO;}
 double measuredMs=0;
 if(!MBXFeedRulesWithinBudgetMeasured(compiled,rules,MBX_FEED_SMS_BUDGET_MS,&measuredMs)){*result=[NSString stringWithFormat:@"The new rules run too slowly on this phone (%.0fms/text, budget %.0fms); kept the working rules",measuredMs,MBX_FEED_SMS_BUDGET_MS];return NO;}
 if(!MBXFeedSwap(rulesPath,rules)){*result=@"The new rules could not be saved; kept the working rules";return NO;}
 if(!MBXFeedSwap(urlsPath,urls)){MBXFeedUndoSwap(rulesPath);*result=@"The new rules could not be saved; kept the working rules";return NO;}
 cs[@"version"]=@(version);cs[@"counts"]=@{@"rules":@(compiled.count),@"urls":@(urlCount)};
 *result=[NSString stringWithFormat:@"Updated to %lld",version];return YES;
}

// ---- the PAC rules component ---------------------------------------------------------------------------------------------------------------------
// One signed file: the canonical RAGGR rules document. Everything after the download (validating it, generating every PAC mode on this phone, switching the
// generation atomically and putting the previous one back on any failure) is the PAC updater's own transaction in the helper, supplied as a block so
// this file stays Foundation-only and the desktop tests can drive it. Without a block (or on an older phone, which never reads this component) nothing happens.
// The block returns YES when the phone is in a good state (installed, or the installed rules are already as new or newer) and NO when the install failed.
typedef BOOL (^MBXFeedPACInstaller)(NSData *canonical,long long version,NSString **result);
static MBXFeedPACInstaller gMBXFeedPACInstaller;
static inline BOOL MBXFeedApplyPAC(NSDictionary *component,MBXFeedFetcher fetch,NSMutableDictionary *cs,NSString **result){
 long long version=[component[@"version"] longLongValue],installed=[cs[@"version"] longLongValue];
 if(!gMBXFeedPACInstaller){*result=@"Not used by this version";return YES;}
 if(installed>=version){*result=[NSString stringWithFormat:@"Already up to date (%lld)",installed];return YES;}
 NSData *canonical=MBXFeedGzipArtifact(component,@"rules-gz",@"pac-rules-gz",4u*1024*1024,fetch);
 if(!canonical){*result=@"The download could not be verified; kept the working rules";return NO;}
 NSString *why=nil;
 if(!gMBXFeedPACInstaller(canonical,version,&why)){*result=why?:@"The new rules could not be applied; kept the working rules";return NO;}
 cs[@"version"]=@(version);if([component[@"counts"] isKindOfClass:NSDictionary.class])cs[@"counts"]=component[@"counts"];
 *result=why?:[NSString stringWithFormat:@"Updated to %lld",version];return YES;
}

// ---- the whole job --------------------------------------------------------------------------------------------------------------------------------
// `feedState` is the persisted record: {sequence, lastCheck, components:{callers|sms:{version, counts, lastAttempt, lastSuccess, lastResult, failed}}}.
// Returns 0 when every component is in a good state, 65 when at least one component's update failed (its old data was kept), 69 when the feed
// could not be reached or verified at all (nothing changed). `summary` is a plain sentence for the Settings screen.
static inline int MBXFeedsApply(NSString *root,NSMutableDictionary *feedState,MBXFeedFetcher fetch,NSData *publicKey,NSDate *now,NSString **summary){
 NSMutableDictionary *all=[[feedState[@"components"] isKindOfClass:NSDictionary.class]?feedState[@"components"]:@{} mutableCopy];
 NSString *why=nil;
 NSDictionary *manifest=MBXFeedVerifiedManifest(fetch,publicKey,[feedState[@"sequence"] longLongValue],&why);
 if(!manifest){feedState[@"lastCheck"]=now;feedState[@"lastResult"]=why?:@"The update could not be checked";if(summary)*summary=feedState[@"lastResult"];return 69;}
 int worst=0;
 NSDictionary *components=manifest[@"components"];
 for(NSString *name in @[@"callers",@"sms",@"pac"]){
  NSDictionary *component=components[name];
  if(![component isKindOfClass:NSDictionary.class]||![component[@"version"] isKindOfClass:NSNumber.class]||![component[@"artifacts"] isKindOfClass:NSArray.class])continue;   // not published: nothing to do for it
  NSMutableDictionary *cs=[[all[name] isKindOfClass:NSDictionary.class]?all[name]:@{} mutableCopy];
  NSString *result=nil;BOOL ok=NO;
  @try{ok=[name isEqual:@"callers"]?MBXFeedApplyCallers(root,component,fetch,cs,&result):([name isEqual:@"sms"]?MBXFeedApplySMS(root,component,fetch,cs,&result):MBXFeedApplyPAC(component,fetch,cs,&result));}
  @catch(NSException *e){(void)e;ok=NO;result=@"The update failed; kept the working version";}
  cs[@"lastAttempt"]=now;cs[@"lastResult"]=result?:@"";cs[@"failed"]=@(!ok);
  if(ok&&[result hasPrefix:@"Updated"])cs[@"lastSuccess"]=now;
  if(!ok)worst=65;
  all[name]=cs;
 }
 feedState[@"components"]=all;feedState[@"lastCheck"]=now;
 // The sequence is remembered only when nothing failed, so a failed component is retried against the same manifest next time and an older
 // manifest can never be accepted after a newer one was fully applied.
 if(!worst)feedState[@"sequence"]=manifest[@"sequence"];
 feedState[@"lastResult"]=worst?@"Some updates could not be applied; the working versions were kept":@"Up to date";
 if(summary)*summary=feedState[@"lastResult"];
 return worst;
}
