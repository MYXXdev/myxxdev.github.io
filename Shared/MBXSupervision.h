#pragma once
#import <Foundation/Foundation.h>
#import <sys/stat.h>
#import <errno.h>
#import "MBXSupervisionKeys.h"

// Only touch the known original iOS configuration file. Never synthesize
// directories or overwrite a configuration belonging to another owner.
static inline BOOL MBXSupervisionParentSafe(NSString *path) {
 NSString *parent=[path stringByDeletingLastPathComponent];
 struct stat st={0};
 return lstat(parent.fileSystemRepresentation,&st)==0 &&
        S_ISDIR(st.st_mode) && !S_ISLNK(st.st_mode);
}
static inline BOOL MBXSupervisionContainerSafe(NSString *path){
 if(![path.lastPathComponent isEqual:@"CloudConfigurationDetails.plist"]||![path.stringByDeletingLastPathComponent.lastPathComponent isEqual:@"ConfigurationProfiles"])return NO;
 NSString *library=path.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
 if(![library.lastPathComponent isEqual:@"Library"])return NO;
 NSString *group=library.stringByDeletingLastPathComponent;struct stat st;
 NSDictionary *meta=[NSDictionary dictionaryWithContentsOfFile:[group stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"]];
 if(lstat(group.fileSystemRepresentation,&st)==0 && S_ISDIR(st.st_mode) && !S_ISLNK(st.st_mode) && [meta[@"MCMMetadataIdentifier"] isEqual:@"systemgroup.com.apple.configurationprofiles"])return YES;
 // Original MYbloXX/defaults fallback, only at Apple's fixed named group.
 return [group isEqual:@"/var/containers/Shared/SystemGroup/systemgroup.com.apple.configurationprofiles"] &&
 lstat(group.stringByDeletingLastPathComponent.fileSystemRepresentation,&st)==0 && S_ISDIR(st.st_mode) && !S_ISLNK(st.st_mode);
}
static inline BOOL MBXEnsureSupervisionParent(NSString *path){
 if(MBXSupervisionParentSafe(path))return YES;
 if(!MBXSupervisionContainerSafe(path))return NO;
 NSString *group=path.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
 for(NSString *part in @[group,[group stringByAppendingPathComponent:@"Library"],path.stringByDeletingLastPathComponent]){struct stat st;if(lstat(part.fileSystemRepresentation,&st)==0 && (!S_ISDIR(st.st_mode)||S_ISLNK(st.st_mode)))return NO;}
 return [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0755} error:NULL]&&MBXSupervisionParentSafe(path);
}
// MYbloXX® One. marks the file it switched supervision on in. If its own record is ever lost (for example the folder is deleted before a
// reinstall), the mark still proves the supervision is its own, so removal can switch it off instead of mistaking it for the iPhone own.
#define MBX_SUPERVISION_TAG @"MYbloXXOneSupervision"
static inline NSDictionary *MBXSupervisionStatus(NSString *path,NSString *record) {
 NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:path];
 NSDictionary *r=[NSDictionary dictionaryWithContentsOfFile:record];
 BOOL tagged=[d[MBX_SUPERVISION_TAG] boolValue]&&[d[@"IsSupervised"] boolValue];
 BOOL ours=[r[@"owner"] isEqualToString:@"net.myxxdev.mybloxx"]||tagged;
 BOOL available=[d isKindOfClass:NSDictionary.class] || MBXSupervisionParentSafe(path) || MBXSupervisionContainerSafe(path);
 BOOL enabled=[d[@"IsSupervised"] boolValue];
 return @{@"available":@(available),@"supervised":@(enabled),
          @"owned":@(ours && enabled),
          @"takeover":@(ours && [r[@"takeover"] boolValue]), // MYbloXX® took over an existing supervision; Settings may not read the record itself, so the status carries this
          @"managed":@(MBXSupervisionHasManagementKeys(d)), // an organisation, enrolment or MDM key is present; lets Settings decide without reading the system file itself
          @"creatable":@(!d && MBXSupervisionParentSafe(path)),
          @"parentExists":@(MBXSupervisionParentSafe(path))};
}
// Fresh-install default: MYbloXX(R) supervision is ON from the first install. A device that is already supervised (by another tweak, a profile or MDM) is
// taken over, not skipped: the original state is recorded first (MBXChangeSupervision) so removal hands it back exactly. Not eligible only when a
// MYbloXX record already exists (an explicit earlier choice), the iOS configuration file exists but cannot be read, or the iOS configuration folder
// is not available at all. reason (optional) says why not, in a few words, for the log.
static inline BOOL MBXSupervisionEligibleForDefault(NSString *path,NSString *record,NSString **reason){
 NSString *why=nil;NSFileManager *fm=NSFileManager.defaultManager;struct stat st={0};BOOL exists=lstat(path.fileSystemRepresentation,&st)==0;
 NSDictionary *details=exists?[NSDictionary dictionaryWithContentsOfFile:path]:nil;
 if([fm fileExistsAtPath:record])why=@"a MYbloXX® supervision record already exists";
 else if(exists&&![details isKindOfClass:NSDictionary.class])why=@"the iOS configuration file can't be read";
 else if(!exists&&!(MBXSupervisionParentSafe(path)||MBXSupervisionContainerSafe(path)))why=@"the iOS configuration folder is not available";
 if(reason)*reason=why;return why==nil;
}
static inline int MBXChangeSupervision(BOOL enable,NSString *path,NSString *record) {
 NSFileManager *fm=NSFileManager.defaultManager;
 if(enable?!MBXEnsureSupervisionParent(path):!MBXSupervisionParentSafe(path))return 74;
 struct stat st={0};
 BOOL exists=lstat(path.fileSystemRepresentation,&st)==0;
 if(exists && (!S_ISREG(st.st_mode) || S_ISLNK(st.st_mode)))return 73;
 if(!exists && errno!=ENOENT)return 73;
 NSDictionary *original=exists?[NSDictionary dictionaryWithContentsOfFile:path]:nil;
 if(exists && ![original isKindOfClass:NSDictionary.class])return 74;
 NSDictionary *r=[NSDictionary dictionaryWithContentsOfFile:record];
 BOOL ours=[r[@"owner"] isEqualToString:@"net.myxxdev.mybloxx"];
 if(enable) {
  BOOL tagged=[original[MBX_SUPERVISION_TAG] boolValue];
  BOOL takeover=[original[@"IsSupervised"] boolValue]&&!tagged;
  if(takeover&&ours)return 0;
  if(ours || [fm fileExistsAtPath:record])return 3;
  // Record the original absence/value first, to support exact rollback.
  NSMutableDictionary *backup=[@{@"owner":@"net.myxxdev.mybloxx",
                                 @"createdFile":@(!exists),
                                 @"hadValue":@(!tagged&&original[@"IsSupervised"]!=nil)} mutableCopy];
  if(!tagged&&original[@"IsSupervised"])backup[@"value"]=original[@"IsSupervised"];
  // Taking over a device something else already supervises: MYbloXX keeps the whole original file so removal can hand it back untouched.
  if(takeover){backup[@"takeover"]=@YES;backup[@"originalDetails"]=original;}
  NSError *error=nil;
  [fm createDirectoryAtPath:[record stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:&error];
  if(error || ![backup writeToFile:record atomically:YES])return 73;
  NSDictionary *originalAttributes=exists?[fm attributesOfItemAtPath:path error:NULL]:nil;
  NSMutableDictionary *next=original?[original mutableCopy]:[NSMutableDictionary dictionary];
  next[@"IsSupervised"]=@YES;
  if(!takeover)next[MBX_SUPERVISION_TAG]=@YES;
  if(takeover)return 0; // already supervised: the file is left exactly as it is; only the record (the original state) is new
  if(![next writeToFile:path atomically:YES]) {
   [fm removeItemAtPath:record error:NULL];
   return 73;
  }
  if(exists) {
   for(NSString *key in @[NSFilePosixPermissions,NSFileOwnerAccountID,NSFileGroupOwnerAccountID])
    if(originalAttributes[key])[fm setAttributes:@{key:originalAttributes[key]} ofItemAtPath:path error:NULL];
  } else {
   [fm setAttributes:@{NSFileOwnerAccountID:@0,NSFileGroupOwnerAccountID:@0,NSFilePosixPermissions:@0644} ofItemAtPath:path error:NULL];
  }
  return 0;
 }
 if(ours&&[r[@"takeover"] boolValue]) {
  // Hand it back. If the file still says supervised it is left untouched: whoever supervised the device before MYbloXX still does. If that owner
  // has since switched it off, MYbloXX does not turn it on again. Either way the record (the only trace) is removed.
  [fm removeItemAtPath:record error:NULL];
  return 0;
 }
 if(!ours || ![original[@"IsSupervised"] boolValue])return 3;
 if([r[@"createdFile"] boolValue]) {
  // Delete only a file created by MYbloXX with exactly our minimal contents.
  if(original.count-([original[MBX_SUPERVISION_TAG] boolValue]?1:0)==1){if(![fm removeItemAtPath:path error:NULL])return 73;}
  else {
   // Apple may have added unrelated configuration after MYbloXX created the
   // file. Revert only our flag rather than deleting those later values.
   NSMutableDictionary *next=[original mutableCopy];[next removeObjectForKey:@"IsSupervised"];[next removeObjectForKey:MBX_SUPERVISION_TAG];
   NSDictionary *attrs=[fm attributesOfItemAtPath:path error:NULL];
   if(![next writeToFile:path atomically:YES])return 73;
   for(NSString *key in @[NSFilePosixPermissions,NSFileOwnerAccountID,NSFileGroupOwnerAccountID])if(attrs[key])[fm setAttributes:@{key:attrs[key]} ofItemAtPath:path error:NULL];
  }
 } else {
  NSMutableDictionary *next=[original mutableCopy];[next removeObjectForKey:MBX_SUPERVISION_TAG];
  if([r[@"hadValue"] boolValue])next[@"IsSupervised"]=r[@"value"]?:@NO;
  else [next removeObjectForKey:@"IsSupervised"];
  if(![next writeToFile:path atomically:YES])return 73;
 }
 [fm removeItemAtPath:record error:NULL];
 return 0;
}

