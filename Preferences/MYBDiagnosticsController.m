#import "MYBMenuBase.h"
#import "MYBDesign.h"
#import "../Shared/MYBModeNames.h"
#import "../Shared/MYBRuntimeStatus.h"
#import "../Shared/MYBStatusModel.h"
#import "../Shared/MYBCallServiceChannel.h"
#import <notify.h>
// Local Network Check: read-only. iOS gives no supported way to read another app's Local Network permission, so this does not pretend to: it explains how to
// read the three states in iOS itself and opens the right place. It scans nothing, disconnects nothing and changes no permission, firewall, hotspot or carrier state.
@interface MYBLocalNetworkController : MYBMenuBase @end
@implementation MYBLocalNetworkController
- (NSString *)heroTitle{return @"Local Network Check";}
- (NSString *)heroDetail{return @"Review which apps may talk to devices on your Wi-Fi. This page only explains and opens Settings.";}
- (void)rebuildMenu{
 self.title=@"Local Network Check";
 self.menuSections=@[
  @{@"title":@"WHERE TO LOOK",@"rows":@[
   @{@"title":@"Open Privacy & Security",@"detail":@"Then tap Local Network",@"icon":@"hand.raised.fill",@"accent":@YES,@"tone":@(MYBToneBlue),@"action":@"openPrivacy"},
   @{@"title":@"Settings › Privacy & Security › Local Network",@"detail":@"If the button above does not open it, follow this path yourself",@"icon":@"signpost.right.fill"}],
   @"footer":@"MYbloXX® One. cannot read these choices for you: iOS does not let one app see another app’s permission, so nothing here is guessed."},
  @{@"title":@"HOW TO READ THE LIST",@"rows":@[
   @{@"title":@"Switch on",@"detail":@"Allowed: the app may find and talk to devices on your network",@"icon":@"checkmark.circle.fill",@"tone":@(MYBToneGreen)},
   @{@"title":@"Switch off",@"detail":@"Denied: the app asked and was told no, or you turned it off",@"icon":@"xmark.circle.fill",@"tone":@(MYBToneRose)},
   @{@"title":@"App not in the list",@"detail":@"Undetermined: the app has not asked yet, so iOS has no answer to show",@"icon":@"questionmark.circle.fill",@"tone":@(MYBToneSlate)}],
   @"footer":@"Turning a switch off or on changes only that app’s own permission, and only in iOS Settings."}];
 [self.tableView reloadData];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];
 if(![self.menuSections[p.section][@"rows"][p.row][@"action"] isEqual:@"openPrivacy"])return;
 [UIApplication.sharedApplication openURL:[NSURL URLWithString:@"App-prefs:Privacy"] options:@{} completionHandler:^(BOOL opened){
  if(!opened)dispatch_async(dispatch_get_main_queue(),^{[self showMessage:@"Couldn’t open Settings page" detail:@"Open the Settings app, then Privacy & Security, then Local Network."];});
 }];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
@end

@interface MYBDiagnosticsController : MYBMenuBase @end
@implementation MYBDiagnosticsController
- (NSDictionary *)state{return [NSDictionary dictionaryWithContentsOfFile:MYBMobileFile(@"/var/mobile/Library/MYbloXXOne/State.plist")]?:@{};}
- (BOOL)systemEnabled{return [MYBStatusModel(MYBRuntimeStatusMirrored(MYBMobileFile(@"/var/mobile/Library/MYbloXXOne/RuntimeStatus.plist")),YES,nil)[@"active"] boolValue];}
- (void)rebuildMenu{
 self.title=@"Advanced Diagnostics";NSDictionary *state=self.state;
 self.menuSections=@[@{@"title":@"PROTECTION STATUS",@"rows":@[
 @{@"title":@"Protection",@"value":self.systemEnabled?@"Enabled":@"Disabled",@"icon":@"shield.lefthalf.filled"},
 @{@"title":@"Selected Mode",@"value":MYBModeDisplay(state[@"mode"]),@"icon":@"slider.horizontal.3"}]},
 @{@"title":@"LOW-LEVEL CHECKS",@"rows":@[
 @{@"title":@"Check a Website",@"icon":@"globe",@"action":@"testDomain"},
 @{@"title":@"In-App Ad Blocking",@"detail":@"What each app module reported",@"icon":@"nosign",@"page":@"MYBInAppAdsStatusController"},
 @{@"title":@"App Switch Raw Trace",@"detail":@"Technical foreground log for support",@"icon":@"bolt.fill",@"page":@"MYBAppControlTraceController"},
 @{@"title":@"Local Network Check",@"detail":@"How to review each app’s Local Network permission",@"icon":@"network",@"page":@"MYBLocalNetworkController"},
 @{@"title":@"PAC Script",@"detail":@"Read-only view of the generated script",@"icon":@"doc.plaintext",@"page":@"MYBPACViewController"}]}];[self.tableView reloadData];
}
- (void)testDomain{
 MYBInput(self,@"Check a Website",@"See how your current rules handle a website.",@[@{@"placeholder":@"example.com"}],@"Check Website",^(NSArray *values){NSString *input=[values.firstObject stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  [self runHelper:@[@"testrule",input] completion:^(int rc){
   if(rc){MYBMessage(self,@"Unable to Check",rc==64?@"Enter a valid domain, such as example.com.":@"Your current configuration could not be checked. Please try again.");return;}
   NSDictionary *result=[NSDictionary dictionaryWithContentsOfFile:MYBMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.ruletest.plist")];BOOL allowed=[result[@"result"] isEqual:@"DIRECT"];MYBDecision(self,allowed,result[@"domain"],allowed?(self.systemEnabled?@"Your current rules allow this website.":@"Protection is paused."):@"Your current rules block this website.");
  }];
 });
}
@end
