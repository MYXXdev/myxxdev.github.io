#import "MBXMenuBase.h"
#import <roothide.h>
#import "MBXDesign.h"
#import "../Shared/MBXLoopback.h"
#import "MBXWeb.h"
#import "../Shared/MBXProxyCheck.h"
#import "../Shared/MBXOutcomeText.h"
#import "../Shared/MBXHelp.h"
#import "../Shared/MBXVersion.h"
#import "MBXTips.h"
#import "../Shared/MBXModeNames.h"
#import "../Shared/MBXRuntimeStatus.h"
#import "../Shared/MBXStatusModel.h"
#import <notify.h>
// Help & Repair: the one place for checking, repairing, testing and learning. Technical logs and traces are one level
// down, under Advanced Diagnostics. Check & Repair and Advanced stay visible (what people actually tap); Support,
// test links and guides are rarely needed, so they fold into one chevron bar, same drop-down idea as the rest of the
// app, instead of three more sections always on screen.
@interface MBXTroubleshootingController : MBXMenuBase
@end
@implementation MBXTroubleshootingController
- (NSString *)heroEyebrow{return @"MYbloXX® One.";}
- (NSString *)heroTitle{return @"Help";}
- (NSString *)heroDetail{return @"Guides, checks and repair.";}
- (void)rebuildMenu{
 self.title=@"Help";
 NSMutableArray *sections=[NSMutableArray arrayWithArray:@[
  @{@"title":@"CHECK & REPAIR",@"rows":@[
   @{@"title":@"Check Protection",@"detail":@"Confirm protection matches your settings.",@"icon":@"checkmark.seal.fill",@"accent":@(YES),@"tone":@(MBXToneGreen),@"action":@"localHealth"},
   @{@"title":@"Repair MYbloXX® One.",@"detail":@"Rebuild protection from your saved settings.",@"icon":@"wrench.adjustable.fill",@"primary":@(YES),@"action":@"repair"},
   @{@"title":@"Refresh Connections.",@"detail":@"Refresh Wi-Fi and cellular connections.",@"icon":@"arrow.triangle.2.circlepath",@"action":@"resetConnection"},
   @{@"title":@"Restore Default Settings",@"detail":@"Back to the fresh-install setup. Backups are kept.",@"icon":@"arrow.counterclockwise",@"destructive":@(YES),@"action":@"restoreDefaults"}]},
  @{@"title":@"TRY IT",@"rows":@[
   @{@"title":@"Check a Website",@"detail":@"See how your rules treat a website.",@"icon":@"globe",@"action":@"testDomain"},
   @{@"title":@"Live Status",@"detail":@"See how protection is doing now.",@"icon":@"waveform.path.ecg",@"action":@"openStatusPage"},
   @{@"title":@"AdBlock Test",@"detail":@"See how many ads get blocked.",@"icon":@"checkmark.seal",@"action":@"openAdTest"},
   @{@"title":@"Pop-Up Test",@"detail":@"Opens in Safari",@"icon":@"macwindow.on.rectangle",@"action":@"openPopupTest"},
   @{@"title":@"Replay Welcome Tour",@"detail":@"Show the short tour again",@"icon":@"play.circle",@"action":@"replayTour"}]}]];
 // The guides, listed under their own headings so everything is visible without opening anything first.
 NSString *group=nil;NSMutableArray *rows=nil;NSUInteger i=0;
 for(NSDictionary *t in MBXHelpTopics()){
  if(![t[@"group"] isEqual:group]){if(rows)[sections addObject:@{@"title":[@"GUIDES: " stringByAppendingString:group],@"rows":rows}];group=t[@"group"];rows=[NSMutableArray array];}
  [rows addObject:@{@"title":t[@"title"],@"detail":t[@"detail"],@"icon":t[@"icon"],@"topic":@(i)}];i++;
 }
 if(rows)[sections addObject:@{@"title":[@"GUIDES: " stringByAppendingString:group],@"rows":rows}];
 [sections addObject:@{@"title":@"SUPPORT",@"rows":@[
  @{@"title":@"Discord",@"detail":@"Chat with MYXXdev™ and other users.",@"icon":@"bubble.left.and.bubble.right.fill",@"url":@"https://discord.gg/s33Xn4sX5f",@"action":@"openLink"},
  @{@"title":@"Telegram",@"detail":@"MYXXdevSupport",@"icon":@"paperplane.fill",@"url":@"https://t.me/MYXXdevSupport",@"action":@"openLink"},
  @{@"title":@"Support MYXXdev™",@"detail":@"Help support the development of MYbloXX® One.",@"icon":@"heart.fill",@"url":@"https://myxxfm.com/donate",@"action":@"openLink"}],@"footer":@MBX_RELEASE_LABEL}];
 self.menuSections=sections;
 [self.tableView reloadData];
}
- (BOOL)systemEnabled{return [MBXStatusModel(MBXRuntimeStatusMirrored(MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/RuntimeStatus.plist")),YES,nil)[@"active"] boolValue];}
- (void)testDomain{
 MBXInput(self,@"Check a Website",@"See how your current rules handle a website.",@[@{@"placeholder":@"example.com"}],@"Check Website",^(NSArray *values){NSString *input=[values.firstObject stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  [self runHelper:@[@"testrule",input] completion:^(int rc){
   if(rc){MBXMessage(self,@"Unable to Check",rc==64?@"Enter a valid domain, such as example.com.":@"Your current configuration could not be checked. Please try again.");return;}
   NSDictionary *result=[NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.ruletest.plist")];BOOL allowed=[result[@"result"] isEqual:@"DIRECT"];MBXDecision(self,allowed,result[@"domain"],allowed?(self.systemEnabled?@"Your current rules allow this website.":@"Protection is paused."):@"Your current rules block this website.");
  }];
 });
}
- (void)localHealth{[self runHelper:@[@"systemcheck"] completion:^(int rc){[self showMessage:rc?@"MYbloXX® One. Needs Attention":@"MYbloXX® One. Is Ready" detail:rc?@"Your protection could not be checked. Tap Repair MYbloXX® One., then check again.":@"Protection is switched on and matches your settings. Confirm blocking in other applications too."];}];}
// Replays the tour on this screen’s own phone: a fresh marker (new text each time) and a notification SpringBoard listens for. Tips come back too.
- (void)replayTour{
 BOOL tips=MBXTipsReplay();
 NSString *marker=MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/WelcomePending"),*dir=marker.stringByDeletingLastPathComponent;
 [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
 NSString *label=[NSString stringWithFormat:@"replay-%.0f",NSDate.date.timeIntervalSince1970];
 BOOL wrote=[label writeToFile:marker atomically:YES encoding:NSUTF8StringEncoding error:NULL];
 if(!wrote){MBXComplete(self,NO,@"Couldn’t Start the Tour",@"The tour could not be started from here. Nothing was changed.");return;}
 [NSFileManager.defaultManager removeItemAtPath:[dir stringByAppendingPathComponent:@"TourSawRecommendation"] error:NULL];
 notify_post("one.myxxdev.mybloxx.welcome.replay");
 (void)tips;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];
 if(row[@"url"]){[t deselectRowAtIndexPath:p animated:YES];MBXPushWeb(self,row[@"url"],row[@"title"],nil);return;}
 if(row[@"topic"]){[t deselectRowAtIndexPath:p animated:YES];UIViewController *page=[NSClassFromString(@"MBXHelpTopicController") new];[page setValue:row[@"topic"] forKey:@"index"];[self.navigationController pushViewController:page animated:YES];return;}
 if(row[@"page"]&&!self.busy){[t deselectRowAtIndexPath:p animated:YES];UIViewController *page=[NSClassFromString(row[@"page"]) new];if(page)[self.navigationController pushViewController:page animated:YES];return;}
 [super tableView:t didSelectRowAtIndexPath:p];
}
- (void)openAdTest{MBXPushWeb(self,@"https://superadblocktest.com",@"AdBlock Test",nil);} // loads directly, no confirmation
// The popup test runs in the browser the person actually uses, so it leaves the app for their default browser (no embedded web view, which
// handles popups differently). The page is MYbloXX® One.'s own, served from this iPhone (127.0.0.1), so it needs the local service to be running.
- (void)openPopupTest{
 // The listener is checked by asking it for the test page itself, not just by connecting to the port: the right service must answer the right route with the page.
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
  NSData *page=MBXLoopbackGET(8788,@"/mybloxx-window-test");
  NSString *html=page.length?[[NSString alloc] initWithData:page encoding:NSUTF8StringEncoding]:nil;
  BOOL up=[html containsString:@"Pop-Up Test"]&&[html containsString:@"</html>"];
  dispatch_async(dispatch_get_main_queue(),^{
   if(up){[UIApplication.sharedApplication openURL:[NSURL URLWithString:@"http://127.0.0.1:8788/mybloxx-window-test"] options:@{} completionHandler:nil];return;}
   MBXConfirmWithButton(self,@"Pop-Up Test Isn’t Ready",@"MYbloXX® One. did not answer. This usually happens after a restart. Tap Repair to start it again.",@"Repair Now",^{[self runHelper:@[@"repair"] completion:^(__unused int rc){[self rebuildMenu];}];});});});
}
- (void)resetConnection{[self confirm:@"Refresh Connections?" message:@"This will refresh your Wi-Fi and cellular connections. Any active connection may briefly disconnect." action:^{[self runHelper:@[@"connectionreset"] completion:^(__unused int rc){[self rebuildMenu];}];}];}
- (void)repair{[self confirm:@"Repair MYbloXX® One.?" message:@"This rebuilds the protection from your saved settings and refreshes iOS networking. Your rules and exceptions are retained." action:^{[self runHelper:@[@"repair"] completion:^(__unused int rc){[self rebuildMenu];}];}];}
- (void)restoreDefaults{MBXConfirmDestructive(self,@"Restore Default Settings?",@"MYbloXX® One. goes back to how it was when first installed. Your custom rules, exceptions, App Control choices, Proxy Override and recent activity are cleared. Your backups are kept.",@"Restore Defaults",^{[self runHelper:@[@"restoredefaults"] completion:^(int rc){[self rebuildMenu];
  NSDictionary *record=[NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/Defaults.plist")]?:@{};
  NSDictionary *o=MBXResetOutcome(rc,record,[record[@"needsRespring"] boolValue]);[self showMessage:o[@"title"] detail:o[@"detail"]];[self rebuildMenu];}];});}
- (void)openStatusPage{
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
  BOOL up=MBXProxyReachable(@"127.0.0.1",8788,1.0);
  dispatch_async(dispatch_get_main_queue(),^{
   if(up){MBXPushWeb(self,@"http://127.0.0.1:8788/mybloxx-status-page",@"Live Status",nil);return;}
   MBXConfirmWithButton(self,@"Live Status Isn’t Running",@"The local status service on this iPhone isn’t answering. This usually means it stopped after a restart. Repair MYbloXX® One. starts it again.",@"Repair Now",^{[self repair];});});});
}
@end
