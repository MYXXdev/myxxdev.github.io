#import "MBXMenuBase.h"
#import "MBXDesign.h"
#import "MBXWeb.h"
#import "../Shared/MBXProfiles.h"
#import "../Shared/MBXMYbloXXProfile.h"
#import "../Shared/MBXProfileInstall.h"
#import "../Shared/MBXOutcomeText.h"
#import "../Shared/MBXModeCatalog.h"
#import <notify.h>
// Legacy Mode: profile-based blocking for people who cannot or do not want to use native MYbloXX. It needs iOS to
// believe the device is supervised before it offers a PAC profile, so supervision spoofing is step 1 and the
// profiles are step 2. Profile identifiers (Default, allowY, ...) are unchanged; only the labels are.
static NSString *MBXProfileFile(NSString *mode){return @{@"blockApple":@"noApple",@"blockSocials":@"noSocials",@"blockXXX":@"noXXX"}[mode]?:mode;}
@interface MBXLegacyController : MBXMenuBase @end
@implementation MBXLegacyController
- (void)viewDidLoad{
 [super viewDidLoad];__weak typeof(self) weak=self;
 [NSNotificationCenter.defaultCenter addObserverForName:MBXProfileStateChanged object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[weak rebuildMenu];}];
}
- (void)dealloc{[NSNotificationCenter.defaultCenter removeObserver:self];}
- (BOOL)hasProfile{return [MBXInstalledMYbloXXProfile()[@"installed"] boolValue];}
- (NSDictionary *)state{return [NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.supervision.plist")]?:@{};}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self runHelper:@[@"supervisionstatus"] completion:^(int rc){(void)rc;
  NSMutableArray *files=[NSMutableArray array];for(NSDictionary *m in MBXModeTable())[files addObject:MBXProfileFile(m[@"mode"])];
  MBXRefreshProfileStatus(self,@"profiles",files,nil); // the profiles share one identifier, so each is checked by its own PayloadUUID
 }];}
- (void)rebuildMenu{
 self.title=@"Supervision & Legacy Mode";NSDictionary *state=self.state;BOOL enabled=[state[@"supervised"] boolValue],owned=[state[@"owned"] boolValue];
 NSMutableArray *profiles=[NSMutableArray array];
 for(NSDictionary *m in MBXModeTable())[profiles addObject:@{@"title":[MBXModeName(m[@"mode"]) stringByAppendingString:@" Profile"],@"detail":m[@"short"],@"icon":m[@"icon"],@"profile":MBXProfileFile(m[@"mode"]),@"mode":m[@"mode"]}];
 NSString *spoofDetail=![state[@"available"] boolValue]?(state[@"reason"]?:@"Apple system-group storage cannot be accessed"):(owned?@"On, held by MYbloXX® One.":(enabled?@"Supervised outside MYbloXX® One. Turn on to take it over":@"Off"));
 self.menuSections=@[
  @{@"title":@"STEP 1 · SUPERVISION",@"rows":@[
    @{@"title":@"Spoof Supervision",@"detail":spoofDetail,@"icon":@"theatermasks.fill"},
    @{@"title":@"Hide Supervision Message",@"detail":@"Hides the banner in Settings.",@"icon":@"eye.slash"}],
    @"footer":@"iOS only offers these profiles on a supervised device. Your original setting is saved and restored when you turn this off."},
  @{@"title":[NSString stringWithFormat:@"STEP 2 · PROFILES · MYbloXX® One. PROFILE %@",MBXProfileStatusText(@"profiles",MBXProfileFile(MBXModeTable().firstObject[@"mode"])).uppercaseString],@"rows":profiles,@"footer":@"Install one at a time. iOS asks you to review it in Settings. Installing one turns normal blocking off until you return."}];
 if(self.hasProfile)self.menuSections=[self.menuSections arrayByAddingObject:@{@"title":@"BACK TO NATIVE PROTECTION",@"rows":@[@{@"title":@"Return to Native Protection.",@"detail":@"Removes the MYbloXX\u00ae One. profile.",@"icon":@"arrow.uturn.backward",@"accent":@(YES),@"tone":@(MBXToneBlue),@"action":@"return"}],@"footer":@"Other profiles (DNS, VPN, work or school) are never touched."}];
 [self.tableView reloadData];
}
- (NSString *)heroEyebrow{return @"Supervision & Legacy Mode";}
- (NSString *)heroTitle{return @"Supervision & Legacy Mode";}
- (NSString *)heroDetail{return @"Profile-based blocking instead of the normal on-device method. Use it only if normal blocking does not suit your setup.";}
// A profile chosen while supervision is off is remembered here, if the person leaves before supervision is confirmed. When Legacy Mode is opened again and the supervision record shows it is on, the same profile continues.
- (NSString *)pendingPath{return MBXMobileFile(@"/var/mobile/Library/Preferences/net.myxxdev.mybloxx.legacypending.plist");}
// The Legacy transaction. iOS refuses to install a proxy profile while MYbloXX’s own managed link is in place, so native protection is turned
// OFF the moment a profile is chosen (legacyprepare), before the profile is handed to iOS. If the install is cancelled, fails or never happens,
// native protection is turned back on automatically: here as soon as the profile is seen not to be installed, and by the helper’s watch loop
// after 15 minutes if this screen is never reopened. The record only says which profile is being waited for.
- (NSString *)transactionPath{return MBXMobileFile(@"/var/mobile/Library/Preferences/net.myxxdev.mybloxx.legacytransaction.plist");}
- (void)finishLegacySwitch:(NSString *)name{
 [NSFileManager.defaultManager removeItemAtPath:self.transactionPath error:NULL];[self rebuildMenu];
 MBXComplete(self,YES,@"Switched to the Legacy Profile",@"The profile is installed. Normal blocking is paused while it is on. Tap Return to Normal Blocking to switch back.");
}
// The switch did not complete (cancelled, failed, or iOS does not show the profile): native protection comes straight back.
- (void)restoreNativeAfterCancelledSwitch:(NSString *)why{
 [NSFileManager.defaultManager removeItemAtPath:self.transactionPath error:NULL];
 [self runHelper:@[@"enable"] completion:^(int rc){
  [self rebuildMenu];
  if(rc==0)MBXMessage(self,@"Native Protection Restored",why);
  else MBXMessage(self,@"Turn Protection Back On",@"The profile was not installed, but native protection could not be turned back on automatically. Use Return to Native Protection to turn it on.");
 }];
}
- (void)checkLegacyTransaction{
 NSDictionary *txn=[NSDictionary dictionaryWithContentsOfFile:self.transactionPath];NSString *name=txn[@"profile"];
 if(![name isKindOfClass:NSString.class]||self.busy)return;
 MBXRefreshProfileStatus(self,@"profiles",@[name],^{
  NSString *label=MBXProfileStatusText(@"profiles",name);
  if([@[@"Installed",@"Installed, Contents Not Checked"] containsObject:label]){[self finishLegacySwitch:name];return;}
  [self restoreNativeAfterCancelledSwitch:@"The profile was not installed, so MYbloXX\u00ae One. turned native protection back on. Nothing else changed."];
 });
}
- (void)viewDidAppear:(BOOL)animated{
 [super viewDidAppear:animated];
 if([NSFileManager.defaultManager fileExistsAtPath:self.transactionPath]){[self checkLegacyTransaction];return;}
 NSString *path=self.pendingPath;NSDictionary *pending=[NSDictionary dictionaryWithContentsOfFile:path];
 if(!pending)return;
 [NSFileManager.defaultManager removeItemAtPath:path error:NULL];
 NSDate *made=pending[@"time"];NSString *name=pending[@"profile"];
 NSString *wanted=[pending[@"key"] isKindOfClass:NSString.class]?pending[@"key"]:@"";
 if(wanted.length&&![wanted isEqual:MBXProfileInfo([NSData dataWithContentsOfFile:MBXPath([NSString stringWithFormat:@"/usr/share/mybloxx-one/profiles/%@.mobileconfig",name])])[@"key"]])return; // the profile changed since it was chosen (identifier AND PayloadUUID)
 if(![made isKindOfClass:NSDate.class]||made.timeIntervalSinceNow<-900||![name isKindOfClass:NSString.class])return;
 NSDictionary *state=self.state;
 if(![state[@"supervised"] boolValue]){[self showMessage:@"Supervision Is Still Off" detail:@"Supervision could not be confirmed, so no profile was downloaded. Turn on Spoof Supervision in step 1 and choose the profile again."];return;}
 for(NSDictionary *row in self.menuSections[1][@"rows"])if([row[@"profile"] isEqual:name]){[self downloadProfile:row];return;}
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];if(self.busy)return;
 if(p.section==2){if(self.hasProfile)[self returnToNative];return;}
 if(p.section!=1)return;
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];NSDictionary *state=self.state;
 if(![state[@"available"] boolValue]){[self showMessage:@"Supervision Unavailable" detail:@"Apple’s system-group storage could not be accessed, so the supervision step cannot run. Use Repair MYbloXX® One., then try again."];return;}
 if(![state[@"supervised"] boolValue]){
  MBXConfirmWithButton(self,@"Supervision Needed First",@"Profiles only install on a supervised device. MYbloXX® One. can switch supervision on for you and puts it back the way it was when you turn it off.",@"Enable Supervision & Continue",^{[self enableSupervisionThenContinue:row];});
  return;
 }
 [self downloadProfile:row];
}
- (void)enableSupervisionThenContinue:(NSDictionary *)row{
 {NSData *bundled=[NSData dataWithContentsOfFile:MBXPath([NSString stringWithFormat:@"/usr/share/mybloxx-one/profiles/%@.mobileconfig",row[@"profile"]])];NSString *identifier=MBXProfileIdentifier(bundled);NSString *key=MBXProfileInfo(bundled)[@"key"];
 [@{@"profile":row[@"profile"],@"identifier":identifier?:@"",@"key":key?:@"",@"time":[NSDate date]} writeToFile:self.pendingPath atomically:YES];}
 [self runHelper:@[@"spoof"] completion:^(int rc){
  if(rc){[NSFileManager.defaultManager removeItemAtPath:self.pendingPath error:NULL];[self showMessage:@"Supervision Not Enabled" detail:@"MYbloXX® One. could not switch supervision on, so nothing was downloaded. Open Help to see why, then try again."];return;}
  [self runHelper:@[@"supervisionstatus"] completion:^(int status){
   if(status||![self.state[@"supervised"] boolValue]){[NSFileManager.defaultManager removeItemAtPath:self.pendingPath error:NULL];[self showMessage:@"Supervision Not Confirmed" detail:@"The change was requested but the supervision record does not show it as on, so nothing was downloaded."];return;}
   [NSFileManager.defaultManager removeItemAtPath:self.pendingPath error:NULL];[self rebuildMenu];[self downloadProfile:row]; // Settings stays open: the chosen profile continues straight away
  }];
 }];
}
- (void)downloadProfile:(NSDictionary *)row{
 NSString *name=row[@"profile"],*mode=row[@"mode"];
 NSString *warning=MBXModeWarning(mode,YES);
 NSString *message=[(warning?[warning stringByAppendingString:@"\n\n"]:@"") stringByAppendingString:@"Normal blocking pauses while you install the profile and comes back if you cancel. iOS asks you to review and install it with your passcode. When you return, MYbloXX® One. checks that it installed and then turns normal blocking off, because iOS allows only one at a time."];
 [self confirm:[@"Get " stringByAppendingString:row[@"title"]] message:message action:^{
  MBXProgress(self,@"Preparing Profile"); // one status sheet for the whole flow: no separate Applied sheet can cover the delivery options
  [self runHelper:@[@"legacyprepare"] completion:^(int gate){ // PIN check, then native protection off so iOS accepts the profile
   if(gate==90||gate==91){[self showMessage:@"Profile Not Prepared" detail:@"A noXXX PIN is set, so the PIN is required. A standalone profile cannot check a PIN once installed, so it would bypass noXXX. Nothing was changed."];return;}
   if(gate){[self showMessage:@"Profile Not Prepared" detail:@"Native protection could not be paused for the install, so nothing was changed. Open Help to see why."];return;}
   {NSData *bundled=[NSData dataWithContentsOfFile:MBXPath([NSString stringWithFormat:@"/usr/share/mybloxx-one/profiles/%@.mobileconfig",name])];
    [@{@"profile":name,@"key":MBXProfileInfo(bundled)[@"key"]?:@"",@"time":[NSDate date]} writeToFile:self.transactionPath atomically:YES];}
   MBXDeliverProfileFile(self,@"profiles",name,row[@"title"],MBXLegacyProfileLink(name));
   // If iOS never takes the profile (the hand-over itself failed), there is nothing to wait for: native protection comes straight back.
   dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(12*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
    if(![NSFileManager.defaultManager fileExistsAtPath:self.transactionPath])return;
    NSDictionary *record=[NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.profileinstall.plist")];
    NSString *state=[record[@"state"] description];
    if([@[@"failed",@"restricted",@"invalid",@"unavailable"] containsObject:state])[self restoreNativeAfterCancelledSwitch:@"The profile could not be handed to iOS, so MYbloXX\u00ae One. turned native protection back on. Nothing else changed."];
   });
  }];
 }];
}
// The way back: native protection turns on only when iOS no longer holds a profile-made configuration. The helper refuses (exit 3) while one is present.
- (void)returnToNative{
 __weak typeof(self) weak=self;
 [self offerRemoveMYbloXXProfileThen:^(__unused int rc){[weak rebuildMenu];}];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 MBXPrismCell *cell=(MBXPrismCell *)[super tableView:t cellForRowAtIndexPath:p];
 if(p.section==0&&p.row==1){
  cell.tone=MBXToneIndigo;
  MBXPrismSwitch *hide=[MBXPrismSwitch new];hide.key=@"HideSupervisionSign";hide.onTintColor=MBXAccent();hide.enabled=!self.busy;
  hide.on=[[[NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.appearance.plist")] objectForKey:@"HideSupervisionSign"] boolValue];
  [hide addTarget:self action:@selector(hideSign:) forControlEvents:UIControlEventValueChanged];cell.mybAccessoryView=hide;cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];return cell;
 }
 if(p.section==1){cell.tone=MBXToneSlate;cell.mybAccessoryType=UITableViewCellAccessoryDisclosureIndicator;cell.selectionStyle=UITableViewCellSelectionStyleDefault;[cell refreshContent];return cell;}
 cell.tone=MBXToneAmber;
 MBXPrismSwitch *control=[MBXPrismSwitch new];control.key=@"supervision";NSDictionary *state=self.state;control.on=[state[@"owned"] boolValue]; // on means MYbloXX® holds it; a device something else supervises shows Off and can be taken over
 control.enabled=!self.busy&&[state[@"available"] boolValue];control.onTintColor=MBXAccent();
 [control addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged];cell.mybAccessoryView=control;cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];return cell;
}
- (void)hideSign:(MBXPrismSwitch *)control{NSString *path=MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.appearance.plist");if(![@{@"HideSupervisionSign":@(control.on)} writeToFile:path atomically:YES]){[control setOn:!control.on animated:YES];[self showMessage:@"Unable to Save" detail:@"Try Repair MYbloXX® One., then change the option again."];return;}notify_post("one.myxxdev.mybloxx.appearance.changed");[self showMessage:@"Appearance Saved" detail:@"Close Settings from the app switcher and reopen it. Your supervision state has not changed."];}
- (void)change:(MBXPrismSwitch *)control{
 if(![self.state[@"available"] boolValue]) {
  [control setOn:NO animated:YES];
  [self showMessage:@"Supervision Unavailable" detail:@"Apple’s system-group storage could not be accessed. Check Status after Repair MYbloXX® One."];
  return;
 }
 BOOL enable=control.on;[control setOn:!enable animated:YES];[self confirm:enable?@"Spoof Supervision Status?":@"Disable Supervision Spoofing?" message:enable?@"This turns supervision on so profiles can install. Your original setting is saved and handed back when you turn this off or remove MYbloXX® One.":@"This restores the supervision value saved before MYbloXX® One. enabled spoofing. Your MYbloXX® One. protection and rules will remain unchanged." action:^{[self runHelper:@[enable?@"spoof":@"unspoof"] completion:^(int rc){if(!rc)[self runHelper:@[@"supervisionstatus"] completion:^(int status){if(!status)[self rebuildMenu];}];}];}];}
@end

