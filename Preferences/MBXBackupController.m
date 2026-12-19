#import "MBXMenuBase.h"
#import "MBXDesign.h"
#import "../Shared/MBXSetupBackup.h"
#import "../Shared/MBXPACStamp.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
// Updates, Backup & Restore: one screen for keeping the setup safe and the protection fresh. Updates: the switch, what is current, a manual check.
// Backup: save now, export a copy, restore from the saved copy or from a file.
@interface MBXBackupController:MBXMenuBase<UIDocumentPickerDelegate>
@property(nonatomic,strong) NSArray<UILabel *> *tileValues;
@end
@implementation MBXBackupController
// Read once per moment, not once per row: one screen draw asks for it a dozen times.
- (NSDictionary *)state{
 static NSDictionary *kept;static CFAbsoluteTime when;
 CFAbsoluteTime now=CFAbsoluteTimeGetCurrent();
 if(kept&&now-when<0.6)return kept;
 kept=[NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/Updates.plist")]?:@{};when=now;return kept;
}

// The date of the rules actually in use, read from the active Default PAC: UTC, whatever format wrote it.
- (NSString *)rulesDate{
 for(NSString *path in @[@"/var/mobile/Library/MYbloXXOne/PACCurrent/Default.pac",@"/var/mobile/Library/MYbloXXOne/PAC/Default.pac"]){
  NSData *data=[NSData dataWithContentsOfFile:MBXMobileFile(path)];long long stamp=MBXPACStamp(data);if(stamp>0)return MBXPACStampText(stamp);
 }
 return @"unknown";
}

// One line per updated item: the version in use and when it last changed. The version is a date (YYYYMMDDNN) and is shown as one.
static NSString *MBXFeedVersionText(long long version){
 if(version<1000000000)return nil;
 long long day=version/100;int y=(int)(day/10000),m=(int)(day/100%100),d=(int)(day%100);
 static NSString *names[]={@"Jan",@"Feb",@"Mar",@"Apr",@"May",@"Jun",@"Jul",@"Aug",@"Sep",@"Oct",@"Nov",@"Dec"};
 if(m<1||m>12)return nil;
 return [NSString stringWithFormat:@"%d %@ %d",d,names[m-1],y];
}

// The newest time anything (rules, caller list or text rules) was actually installed; an unchanged or skipped check never moves it.
- (NSDate *)latestSuccess{
 NSDate *latest=[self.state[@"lastSuccess"] isKindOfClass:NSDate.class]?self.state[@"lastSuccess"]:NSDate.distantPast;
 NSDictionary *components=[self.state[@"feeds"] isKindOfClass:NSDictionary.class]?self.state[@"feeds"][@"components"]:nil;
 if([components isKindOfClass:NSDictionary.class])for(NSString *name in components){NSDate *d=[components[name] isKindOfClass:NSDictionary.class]?components[name][@"lastSuccess"]:nil;if([d isKindOfClass:NSDate.class]&&[d compare:latest]==NSOrderedDescending)latest=d;}
 return latest;
}

- (NSDictionary *)backupStatus{return [NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/BackupStatus.plist")]?:@{};}
- (NSString *)heroTitle{return @"Updates, Backup & Restore";}
- (NSString *)heroDetail{return @"Keep your setup safe and your protection up to date.";}
static NSString *MBXWhen(NSDate *date,NSString *none){return [date isKindOfClass:NSDate.class]?[NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle]:none;}
// When one fetched list was last installed ("Built in" when only the copy that came with the package is in use).
- (NSString *)updatedText:(NSString *)component{
 NSDictionary *feeds=[self.state[@"feeds"] isKindOfClass:NSDictionary.class]?self.state[@"feeds"]:nil;
 NSDictionary *c=[feeds[@"components"] isKindOfClass:NSDictionary.class]?feeds[@"components"][component]:nil;
 NSDate *when=[c isKindOfClass:NSDictionary.class]&&[c[@"lastSuccess"] isKindOfClass:NSDate.class]?c[@"lastSuccess"]:nil;
 if([c isKindOfClass:NSDictionary.class]&&[c[@"failed"] boolValue]&&!when)return @"Last update did not apply. The built-in list is in use";
 return when?[@"Updated " stringByAppendingString:MBXWhen(when,@"")]:@"Built-in list in use. Not updated yet";
}
- (void)rebuildMenu{
 self.title=@"Updates, Backup & Restore";NSDictionary *state=self.state;NSDictionary *status=self.backupStatus;
 NSDate *checked=[state[@"lastCheck"] isKindOfClass:NSDate.class]?state[@"lastCheck"]:state[@"lastSuccess"];
 NSMutableArray *listRows=[NSMutableArray array];
 NSString *rules=[self rulesDate];
 [listRows addObject:@{@"title":@"Blocking Rules",@"detail":[rules isEqual:@"unknown"]?@"Built in":[@"Version " stringByAppendingString:rules],@"icon":@"list.bullet.rectangle.fill",@"tone":@(MBXToneViolet)}];
 [listRows addObject:@{@"title":@"Known Scammers",@"detail":[self updatedText:@"callers"],@"icon":@"phone.down.fill",@"tone":@(MBXToneRose)}];
 [listRows addObject:@{@"title":@"Known Scam Patterns",@"detail":[self updatedText:@"sms"],@"icon":@"message.badge.filled.fill",@"tone":@(MBXToneAmber)}];
 self.menuSections=@[
  @{@"title":@"UPDATES",@"rows":@[
    @{@"title":@"Automatic Updates",@"detail":@"Checks once a day.",@"icon":@"arrow.triangle.2.circlepath",@"tone":@(MBXToneTeal),@"switch":@"automatic"},
    @{@"title":self.busy?@"Checking...":@"Check for Updates",@"detail":[@"Last checked: " stringByAppendingString:MBXWhen(checked,@"not yet")],@"icon":@"arrow.down.circle",@"tone":@(MBXToneBlue),@"action":@"checkNow"}]},
  @{@"title":@"YOUR LISTS",@"rows":listRows,@"footer":@"If an update does not pass its checks, the version you have keeps working."},
  @{@"title":@"BACKUP",@"rows":@[
    @{@"title":@"Back Up Now",@"detail":[@"Last backup: " stringByAppendingString:MBXWhen(status[@"lastSuccess"],@"none yet")],@"icon":@"arrow.down.doc",@"tone":@(MBXToneGreen),@"action":@"backupNow"},
    @{@"title":@"Export Backup",@"detail":@"Share a copy or save it somewhere else.",@"icon":@"square.and.arrow.up",@"tone":@(MBXToneBlue),@"action":@"shareSetup"},
    @{@"title":@"Restore Backup",@"detail":@"Use the saved backup or choose a file.",@"icon":@"arrow.counterclockwise",@"tone":@(MBXToneAmber),@"action":@"restoreOptions"}],
   @"footer":@"Changes save automatically. Your backup is in Files, On My iPhone, MYbloXX® One. It stays if you remove MYbloXX® One."}];
 [self.tableView reloadData];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *entry=self.menuSections[p.section][@"rows"][p.row];
 MBXPrismCell *cell=[self cardForEntry:entry table:t];
 if(entry[@"switch"]){
  MBXPrismSwitch *control=[MBXPrismSwitch new];control.key=@"automatic";control.on=[self.state[@"automatic"] boolValue];control.enabled=!self.busy;control.onTintColor=MBXAccent();
  [control addTarget:self action:@selector(toggleAutomatic:) forControlEvents:UIControlEventValueChanged];cell.mybAccessoryView=control;cell.selectionStyle=UITableViewCellSelectionStyleNone;
 }
 [cell refreshContent];return cell;
}
- (void)toggleAutomatic:(MBXPrismSwitch *)control{
 // Ask the helper for the state the switch now shows, not "the opposite of what is on disk":
 // that way a double tap or a stale file can never leave the switch and the policy disagreeing.
 [self runHelper:@[@"updatepolicy",control.on?@"on":@"off"] completion:nil];
}
// What actually happened to one fetched component, in plain words -- used instead of the one-size-fits-all "latest protection
// rules" line, which named something else entirely (the on-device PAC, never fetched by this check at all). nil when this
// component has never been part of a successful check yet, so there is nothing true to say about it.
- (NSString *)checkNowOutcomeForComponent:(NSString *)name label:(NSString *)label failed:(BOOL *)failed{
 NSDictionary *c=[self.state[@"feeds"] isKindOfClass:NSDictionary.class]&&[self.state[@"feeds"][@"components"] isKindOfClass:NSDictionary.class]?self.state[@"feeds"][@"components"][name]:nil;
 if(![c isKindOfClass:NSDictionary.class])return nil;
 if([c[@"failed"] boolValue]){
  if(failed)*failed=YES;
  NSString *why=[c[@"lastResult"] isKindOfClass:NSString.class]&&[c[@"lastResult"] length]?c[@"lastResult"]:@"the update did not apply";
  return [NSString stringWithFormat:@"%@: %@",label,why];
 }
 NSString *version=MBXFeedVersionText([c[@"version"] longLongValue]);
 BOOL justUpdated=[[c[@"lastResult"] isKindOfClass:NSString.class]?c[@"lastResult"]:@"" hasPrefix:@"Updated"];
 (void)version;
 return [NSString stringWithFormat:@"%@: %@",label,justUpdated?@"updated":@"up to date"];
}
- (void)checkNow{
 NSDate *oldSuccess=[[self latestSuccess] copy];
 [self runHelper:@[@"updatecheck"] completion:^(int rc){
  NSDictionary *feeds=[self.state[@"feeds"] isKindOfClass:NSDictionary.class]?self.state[@"feeds"]:nil;
  NSString *feedsResult=[feeds[@"lastResult"] isKindOfClass:NSString.class]?feeds[@"lastResult"]:nil;
  BOOL feedsReached=feedsResult.length&&![feedsResult isEqual:@"The update service could not be reached"]&&![feedsResult isEqual:@"The update could not be verified"]&&![feedsResult isEqual:@"The update was not in a recognised form"]&&![feedsResult isEqual:@"The update was older than one already applied"];
  NSMutableArray *lines=[NSMutableArray array];BOOL anyFailed=NO;
  if(feedsReached){
   NSString *c1=[self checkNowOutcomeForComponent:@"callers" label:@"Known Scammers" failed:&anyFailed];
   NSString *c2=[self checkNowOutcomeForComponent:@"sms" label:@"Known Scam Patterns" failed:&anyFailed];
   NSString *c3=[feeds[@"components"] isKindOfClass:NSDictionary.class]&&[feeds[@"components"][@"pac"] isKindOfClass:NSDictionary.class]?[self checkNowOutcomeForComponent:@"pac" label:@"Blocking Rules" failed:&anyFailed]:nil;
   if(c1)[lines addObject:c1]; if(c2)[lines addObject:c2]; if(c3)[lines addObject:c3];
  }
  NSString *detail=lines.count?[lines componentsJoinedByString:@"\n"]:(feedsResult.length?feedsResult:(rc?[NSString stringWithFormat:@"The previous rules remain active (error %d).",rc]:@"Nothing to report."));
  BOOL changed=[[self latestSuccess] compare:oldSuccess?:NSDate.distantPast]==NSOrderedDescending;
  NSString *title=(!lines.count&&!feedsReached)?@"Couldn’t Check Updates":(changed?@"Update Installed":(anyFailed?@"Update Incomplete":@"All Up to Date"));
  // The icon follows what actually happened here, not the exit code of whatever ran last.
  BOOL good=feedsReached&&!anyFailed;
  MBXComplete(self,good,title,detail);
 }];
}
- (void)backupInfo{MBXMessage(self,@"Your Saved Setup",@"Files - On My iPhone - MYbloXX One\n\nMYbloXX-One-Settings.plist is your full backup. MYbloXX-One.pac is a copy of your blocking rules. Both stay when MYbloXX® One. is removed.");}
- (void)restoreOptions{if(self.busy)return;MBXChoose(self,@"Restore Backup",@[@"Use Saved Backup",@"Choose a Backup File"],^(NSUInteger choice){if(choice==0)[self restoreSaved];else [self chooseBackup];});}
- (void)backupNow{if(self.busy)return;[self runHelper:@[@"backupfiles"] completion:^(int rc){
 NSString *detail;
 if(rc){NSString *why=self.backupStatus[@"lastResult"];detail=[why isKindOfClass:NSString.class]&&why.length?why:@"The previous saved setup was retained. Please try again.";}
 else detail=@"Your settings and blocking rules are saved in Files → On My iPhone → MYbloXX®.";
 [self showMessage:rc?@"Backup Failed":@"Setup Backed Up" detail:detail];
}];}
- (void)shareSetup{
 if(self.busy)return;
 NSString *folder=MBXPublicFilesFolder();if(!folder){[self showMessage:@"Files Folder Unavailable" detail:@"Try Back Up Now first."];return;}
 NSString *shareFolder=[NSTemporaryDirectory() stringByAppendingPathComponent:[@"MYbloXX-Setup-" stringByAppendingString:NSUUID.UUID.UUIDString]];[NSFileManager.defaultManager createDirectoryAtPath:shareFolder withIntermediateDirectories:YES attributes:nil error:NULL];
 NSMutableArray *urls=[NSMutableArray array];for(NSString *name in @[@"MYbloXX-One-Settings.plist"]){NSString *path=[folder stringByAppendingPathComponent:name];if(![NSFileManager.defaultManager fileExistsAtPath:path]){[self showMessage:@"Backup Not Ready" detail:@"Choose Back Up Now, then share your setup."];return;}NSString *copy=[shareFolder stringByAppendingPathComponent:name];if(![NSFileManager.defaultManager copyItemAtPath:path toPath:copy error:NULL]){[NSFileManager.defaultManager removeItemAtPath:shareFolder error:NULL];[self showMessage:@"Unable to Share" detail:@"The setup files could not be copied. Please try again."];return;}[urls addObject:[NSURL fileURLWithPath:copy]];}
 UIActivityViewController *share=[[UIActivityViewController alloc] initWithActivityItems:urls applicationActivities:nil];share.completionWithItemsHandler=^(__unused UIActivityType type,__unused BOOL completed,__unused NSArray *items,__unused NSError *error){[NSFileManager.defaultManager removeItemAtPath:shareFolder error:NULL];};share.popoverPresentationController.sourceView=self.view;share.popoverPresentationController.sourceRect=CGRectMake(self.view.bounds.size.width/2,self.view.bounds.size.height/2,1,1);[self presentViewController:share animated:YES completion:nil];
}
- (void)confirmRestore:(NSString *)command name:(NSString *)name{
 [self confirm:@"Restore Your Backup?" message:[NSString stringWithFormat:@"Restore %@? This replaces your current settings and rules with the saved ones.",name] action:^{[self runHelper:@[command] completion:^(int rc){NSString *detail=rc==65?@"This is not a complete supported MYbloXX® One. settings backup. Your current setup was retained.":rc==78?@"The saved Legacy Supervision state cannot be safely restored on this device. Your current setup was retained.":rc==74?@"A saved companion component is not installed. Your current setup was retained.":@"Your previous setup was retained. Please check that the backup file and required components are available.";[self showMessage:rc?@"Restore Failed":@"Setup Restored" detail:rc?detail:@"Your saved settings are applied. Close and reopen Safari and affected apps. Restart your iPhone if you changed the Control Center module."];}];}];
}
- (void)restoreSaved{if(self.busy)return;[self confirmRestore:@"restorebackup" name:@"MYbloXX-One-Settings.plist from your MYbloXX One folder"];}
- (void)chooseBackup{if(self.busy)return;UIDocumentPickerViewController *picker=[[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypePropertyList] asCopy:YES];picker.delegate=self;picker.allowsMultipleSelection=NO;[self presentViewController:picker animated:YES completion:nil];}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls{
 NSURL *url=urls.firstObject;if(!url)return;BOOL scoped=[url startAccessingSecurityScopedResource];NSNumber *size=nil;[url getResourceValue:&size forKey:NSURLFileSizeKey error:NULL];
 NSData *data=size && size.unsignedLongLongValue<=48*1024*1024?[NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:NULL]:nil;
 if(scoped)[url stopAccessingSecurityScopedResource];NSString *path=MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.restore-import.plist");
 if(!data.length||data.length>48*1024*1024||![data writeToFile:path atomically:YES]){[self showMessage:@"Unable to Import Backup" detail:@"Choose a readable MYbloXX-One-Settings.plist smaller than 48 MB."];return;}
 [self confirmRestore:@"restoreimport" name:url.lastPathComponent];
}
@end
