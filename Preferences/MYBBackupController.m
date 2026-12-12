#import "MYBMenuBase.h"
#import "MYBDesign.h"
#import "../Shared/MYBSetupBackup.h"
#import "../Shared/MYBPACStamp.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
// Backup, Restore & Updates: one screen for keeping the setup safe and the protection fresh. Updates: the switch, what is current, a manual check.
// Backup: save now, export a copy, restore from the saved copy or from a file.
@interface MYBBackupController:MYBMenuBase<UIDocumentPickerDelegate> @end
@implementation MYBBackupController
- (NSDictionary *)state{return [NSDictionary dictionaryWithContentsOfFile:MYBMobileFile(@"/var/mobile/Library/MYbloXXOne/Updates.plist")]?:@{};}

// The date of the rules actually in use, read from the active Default PAC: UTC, whatever format wrote it.
- (NSString *)rulesDate{
 for(NSString *path in @[@"/var/mobile/Library/MYbloXXOne/PACCurrent/Default.pac",@"/var/mobile/Library/MYbloXXOne/PAC/Default.pac"]){
  NSData *data=[NSData dataWithContentsOfFile:MYBMobileFile(path)];long long stamp=MYBPACStamp(data);if(stamp>0)return MYBPACStampText(stamp);
 }
 return @"unknown";
}

// One line per updated item: the version in use and when it last changed. The version is a date (YYYYMMDDNN) and is shown as one.
static NSString *MYBFeedVersionText(long long version){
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

- (NSDictionary *)backupStatus{return [NSDictionary dictionaryWithContentsOfFile:MYBMobileFile(@"/var/mobile/Library/MYbloXXOne/BackupStatus.plist")]?:@{};}
- (NSString *)heroTitle{return @"Backup, Restore & Updates";}
- (NSString *)heroDetail{return @"Keep your setup safe and your protection up to date.";}
static NSString *MYBWhen(NSDate *date,NSString *none){return [date isKindOfClass:NSDate.class]?[NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle]:none;}
// When one fetched list was last installed ("Built in" when only the copy that came with the package is in use).
- (NSString *)updatedText:(NSString *)component{
 NSDictionary *feeds=[self.state[@"feeds"] isKindOfClass:NSDictionary.class]?self.state[@"feeds"]:nil;
 NSDictionary *c=[feeds[@"components"] isKindOfClass:NSDictionary.class]?feeds[@"components"][component]:nil;
 NSDate *when=[c isKindOfClass:NSDictionary.class]&&[c[@"lastSuccess"] isKindOfClass:NSDate.class]?c[@"lastSuccess"]:nil;
 if([c isKindOfClass:NSDictionary.class]&&[c[@"failed"] boolValue]&&!when)return @"Last update did not apply. The built-in list is in use";
 return when?[@"Updated " stringByAppendingString:MYBWhen(when,@"")]:@"Built-in list in use. Not updated yet";
}
- (void)rebuildMenu{
 self.title=@"Backup, Restore & Updates";NSDictionary *state=self.state;NSDictionary *status=self.backupStatus;
 NSDate *checked=[state[@"lastCheck"] isKindOfClass:NSDate.class]?state[@"lastCheck"]:state[@"lastSuccess"];
 NSString *rulesStamp=[self rulesDate];
 NSString *rulesLine=[rulesStamp isEqual:@"unknown"]?@"Built-in rules in use":[@"Dated " stringByAppendingString:rulesStamp];
 self.menuSections=@[
  @{@"title":@"UPDATES",@"rows":@[
    @{@"title":@"Automatic Updates",@"detail":@"Check once a day while jailbroken",@"icon":@"arrow.triangle.2.circlepath",@"tone":@(MYBToneTeal),@"switch":@"automatic"},
    @{@"title":@"Protection Rules",@"detail":rulesLine,@"icon":@"shield.lefthalf.filled",@"tone":@(MYBToneViolet)},
    @{@"title":@"Known Spam Callers",@"detail":[self updatedText:@"callers"],@"icon":@"phone.down.fill",@"tone":@(MYBToneRose)},
    @{@"title":@"Spam Texts",@"detail":[self updatedText:@"sms"],@"icon":@"message.badge.filled.fill",@"tone":@(MYBToneAmber)},
    @{@"title":self.busy?@"Checking Updates":@"Check for Updates",@"detail":[@"Last checked: " stringByAppendingString:MYBWhen(checked,@"not yet")],@"icon":@"arrow.down.circle",@"tone":@(MYBToneBlue),@"action":@"checkNow"}],
   @"footer":@"If an update does not pass its checks, the version you have keeps working. Your own rules are always kept."},
  @{@"title":@"BACK UP",@"rows":@[
    @{@"title":@"Back Up Now",@"detail":[@"Last backup: " stringByAppendingString:MYBWhen(status[@"lastSuccess"],@"none yet")],@"icon":@"arrow.down.doc",@"tone":@(MYBToneGreen),@"action":@"backupNow"},
    @{@"title":@"Export Backup",@"detail":@"Share a copy or save it somewhere else",@"icon":@"square.and.arrow.up",@"tone":@(MYBToneBlue),@"action":@"shareSetup"}],
   @"footer":@"Changes also save automatically. Your backup stays in Files, On My iPhone, MYbloXX One, and is kept if you remove MYbloXX® One."},
  @{@"title":@"RESTORE",@"rows":@[
    @{@"title":@"Restore Backup",@"detail":@"Use the saved backup or choose a file",@"icon":@"arrow.counterclockwise",@"tone":@(MYBToneAmber),@"action":@"restoreOptions"},
    @{@"title":@"Where Your Backup Is",@"detail":@"Files, On My iPhone, MYbloXX One",@"icon":@"folder",@"tone":@(MYBToneSlate),@"action":@"backupInfo"}]}];
 [self.tableView reloadData];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *entry=self.menuSections[p.section][@"rows"][p.row];
 MYBPrismCell *cell=[self cardForEntry:entry table:t];
 if(entry[@"switch"]){
  MYBPrismSwitch *control=[MYBPrismSwitch new];control.key=@"automatic";control.on=[self.state[@"automatic"] boolValue];control.enabled=!self.busy;control.onTintColor=MYBAccent();
  [control addTarget:self action:@selector(toggleAutomatic:) forControlEvents:UIControlEventValueChanged];cell.mybAccessoryView=control;cell.selectionStyle=UITableViewCellSelectionStyleNone;
 }
 [cell refreshContent];return cell;
}
- (void)toggleAutomatic:(MYBPrismSwitch *)control{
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
 NSString *version=MYBFeedVersionText([c[@"version"] longLongValue]);
 BOOL justUpdated=[[c[@"lastResult"] isKindOfClass:NSString.class]?c[@"lastResult"]:@"" hasPrefix:@"Updated"];
 return [NSString stringWithFormat:@"%@ %@%@",label,justUpdated?@"updated to version":@"already current, version",version?:@"unknown"];
}
- (void)checkNow{
 NSDate *oldSuccess=[[self latestSuccess] copy];
 [self runHelper:@[@"updatecheck"] completion:^(int rc){
  NSDictionary *feeds=[self.state[@"feeds"] isKindOfClass:NSDictionary.class]?self.state[@"feeds"]:nil;
  NSString *feedsResult=[feeds[@"lastResult"] isKindOfClass:NSString.class]?feeds[@"lastResult"]:nil;
  BOOL feedsReached=feedsResult.length&&![feedsResult isEqual:@"The update service could not be reached"]&&![feedsResult isEqual:@"The update could not be verified"]&&![feedsResult isEqual:@"The update was not in a recognised form"]&&![feedsResult isEqual:@"The update was older than one already applied"];
  NSMutableArray *lines=[NSMutableArray array];BOOL anyFailed=NO;
  if(feedsReached){
   NSString *c1=[self checkNowOutcomeForComponent:@"callers" label:@"Known Spam Callers" failed:&anyFailed];
   NSString *c2=[self checkNowOutcomeForComponent:@"sms" label:@"Spam Texts" failed:&anyFailed];
   if(c1)[lines addObject:c1]; if(c2)[lines addObject:c2];
  }
  NSString *detail=lines.count?[lines componentsJoinedByString:@"\n"]:(feedsResult.length?feedsResult:(rc?[NSString stringWithFormat:@"The previous rules remain active (error %d). See control.log.",rc]:@"Nothing to report."));
  BOOL changed=[[self latestSuccess] compare:oldSuccess?:NSDate.distantPast]==NSOrderedDescending;
  NSString *title=(!lines.count&&!feedsReached)?@"Couldn’t Check Updates":(changed?@"Update Installed":(anyFailed?@"Update Incomplete":@"No Update Available"));
  [self showMessage:title detail:detail];
 }];
}
- (void)backupInfo{MYBMessage(self,@"Your Saved Setup",@"Files → On My iPhone → MYbloXX One\n\nMYbloXX-One-Settings.plist contains your complete backup. MYbloXX-One.pac is a copy of your blocking rules. These files are kept when MYbloXX® One. is removed.");}
- (void)restoreOptions{if(self.busy)return;MYBChoose(self,@"Restore Backup",@[@"Use Saved Backup",@"Choose a Backup File"],^(NSUInteger choice){if(choice==0)[self restoreSaved];else [self chooseBackup];});}
- (void)backupNow{if(self.busy)return;[self runHelper:@[@"backupfiles"] completion:^(int rc){
 NSString *detail;
 if(rc){NSString *why=self.backupStatus[@"lastResult"];detail=[why isKindOfClass:NSString.class]&&why.length?why:@"The previous saved setup was retained. Please try again.";}
 else detail=@"Your settings and blocking rules are saved in Files → On My iPhone → MYbloXX.";
 [self showMessage:rc?@"Backup Failed":@"Setup Backed Up" detail:detail];
}];}
- (void)shareSetup{
 if(self.busy)return;
 NSString *folder=MYBPublicFilesFolder();if(!folder){[self showMessage:@"Files Folder Unavailable" detail:@"Try Back Up Now first."];return;}
 NSString *shareFolder=[NSTemporaryDirectory() stringByAppendingPathComponent:[@"MYbloXX-Setup-" stringByAppendingString:NSUUID.UUID.UUIDString]];[NSFileManager.defaultManager createDirectoryAtPath:shareFolder withIntermediateDirectories:YES attributes:nil error:NULL];
 NSMutableArray *urls=[NSMutableArray array];for(NSString *name in @[@"MYbloXX-One-Settings.plist"]){NSString *path=[folder stringByAppendingPathComponent:name];if(![NSFileManager.defaultManager fileExistsAtPath:path]){[self showMessage:@"Backup Not Ready" detail:@"Choose Back Up Now, then share your setup."];return;}NSString *copy=[shareFolder stringByAppendingPathComponent:name];if(![NSFileManager.defaultManager copyItemAtPath:path toPath:copy error:NULL]){[NSFileManager.defaultManager removeItemAtPath:shareFolder error:NULL];[self showMessage:@"Unable to Share" detail:@"The setup files could not be copied. Please try again."];return;}[urls addObject:[NSURL fileURLWithPath:copy]];}
 UIActivityViewController *share=[[UIActivityViewController alloc] initWithActivityItems:urls applicationActivities:nil];share.completionWithItemsHandler=^(__unused UIActivityType type,__unused BOOL completed,__unused NSArray *items,__unused NSError *error){[NSFileManager.defaultManager removeItemAtPath:shareFolder error:NULL];};share.popoverPresentationController.sourceView=self.view;share.popoverPresentationController.sourceRect=CGRectMake(self.view.bounds.size.width/2,self.view.bounds.size.height/2,1,1);[self presentViewController:share animated:YES completion:nil];
}
- (void)confirmRestore:(NSString *)command name:(NSString *)name{
 [self confirm:@"Restore Your Backup?" message:[NSString stringWithFormat:@"Restore %@? This replaces all MYbloXX® One. settings, your own rules and blocking mode with the saved setup, including its enabled/disabled state. The backup is checked before changes are applied.",name] action:^{[self runHelper:@[command] completion:^(int rc){NSString *detail=rc==65?@"This is not a complete supported MYbloXX® One. settings backup. Your current setup was retained.":rc==78?@"The saved Legacy Supervision state cannot be safely restored on this device. Your current setup was retained.":rc==74?@"A saved companion component is not installed. Your current setup was retained.":@"Your previous setup was retained. Please check that the backup file and required components are available.";[self showMessage:rc?@"Restore Failed":@"Setup Restored" detail:rc?detail:@"Your saved settings are applied. Close and reopen Safari and affected apps. Restart your iPhone if you changed the Control Center module."];}];}];
}
- (void)restoreSaved{if(self.busy)return;[self confirmRestore:@"restorebackup" name:@"MYbloXX-One-Settings.plist from your MYbloXX One folder"];}
- (void)chooseBackup{if(self.busy)return;UIDocumentPickerViewController *picker=[[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypePropertyList] asCopy:YES];picker.delegate=self;picker.allowsMultipleSelection=NO;[self presentViewController:picker animated:YES completion:nil];}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls{
 NSURL *url=urls.firstObject;if(!url)return;BOOL scoped=[url startAccessingSecurityScopedResource];NSNumber *size=nil;[url getResourceValue:&size forKey:NSURLFileSizeKey error:NULL];
 NSData *data=size && size.unsignedLongLongValue<=48*1024*1024?[NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:NULL]:nil;
 if(scoped)[url stopAccessingSecurityScopedResource];NSString *path=MYBMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.restore-import.plist");
 if(!data.length||data.length>48*1024*1024||![data writeToFile:path atomically:YES]){[self showMessage:@"Unable to Import Backup" detail:@"Choose a readable MYbloXX-One-Settings.plist smaller than 48 MB."];return;}
 [self confirmRestore:@"restoreimport" name:url.lastPathComponent];
}
@end
