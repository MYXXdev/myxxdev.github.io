#import "MYBMenuBase.h"
#import "MYBDesign.h"
// What FastTrax does: plain words, no settings. Opened from the App Pause page.
@interface MYBFastTraxInfoController : MYBMenuBase @end
@implementation MYBFastTraxInfoController
- (NSString *)heroTitle{return @"FastTrax";}
- (NSString *)heroDetail{return @"Lets ads load in one chosen app, only there, so the app keeps working.";}
- (void)rebuildMenu{
 self.title=@"FastTrax";
 self.menuSections=@[@{@"title":@"",@"rows":@[
  @{@"title":@"What it does",@"detail":@"For the app you turn on below, FastTrax lets that app's own ads load normally while you're using it.",@"icon":@"bolt.fill",@"tone":@(MYBToneAmber)},
  @{@"title":@"Why it exists",@"detail":@"A few apps break, freeze or won't load content when their ads are blocked. FastTrax is the fix for just those apps, without turning blocking off everywhere else.",@"icon":@"exclamationmark.triangle.fill",@"tone":@(MYBToneAmber)},
  @{@"title":@"Where it applies",@"detail":@"Only inside the app you choose. MYbloXX® One. keeps blocking ads and trackers everywhere else on your phone, including in every other app and Safari.",@"icon":@"checkmark.shield.fill",@"tone":@(MYBToneViolet)},
  @{@"title":@"Turning it off",@"detail":@"Turn the app's switch back off below at any time to block its ads again.",@"icon":@"arrow.uturn.backward",@"tone":@(MYBToneSlate)}]}];
 [self.tableView reloadData];
}
@end
