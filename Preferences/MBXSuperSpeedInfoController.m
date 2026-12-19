#import "MBXMenuBase.h"
#import "MBXDesign.h"
// What SuperSpeed Ads does: plain words, no settings. Opened from the App Pause page.
@interface MBXSuperSpeedInfoController : MBXMenuBase @end
@implementation MBXSuperSpeedInfoController
- (NSString *)heroTitle{return @"SuperSpeed Ads";}
- (NSString *)heroDetail{return @"Lets ads load in one chosen app, only there, so the app keeps working.";}
- (void)rebuildMenu{
 self.title=@"SuperSpeed Ads";
 self.menuSections=@[@{@"title":@"",@"rows":@[
  @{@"title":@"What it does",@"detail":@"For the app you turn on below, SuperSpeed Ads lets that app's own ads load normally while you're using it.",@"icon":@"bolt.fill",@"tone":@(MBXToneAmber)},
  @{@"title":@"Why it exists",@"detail":@"A few apps break when their ads are blocked. SuperSpeed Ads fixes just those apps and leaves blocking on everywhere else.",@"icon":@"exclamationmark.triangle.fill",@"tone":@(MBXToneAmber)},
  @{@"title":@"Where it applies",@"detail":@"Only inside the app you choose. MYbloXX® One. keeps blocking ads and trackers everywhere else on your phone, including in every other app and Safari.",@"icon":@"checkmark.shield.fill",@"tone":@(MBXToneViolet)},
  @{@"title":@"Turning it off",@"detail":@"Turn the app's switch back off below at any time to block its ads again.",@"icon":@"arrow.uturn.backward",@"tone":@(MBXToneSlate)}]}];
 [self.tableView reloadData];
}
@end
