#import "MBXMenuBase.h"
#import "MBXDesign.h"
// How Privacy Protector works: plain words, no settings. Opened from the Privacy Protector page.
@interface MBXReserveInfoController : MBXMenuBase @end
@implementation MBXReserveInfoController
- (NSString *)heroTitle{return @"How Privacy Protector works";}
- (NSString *)heroDetail{return @"Keeps your private items private when your battery runs low.";}
- (void)rebuildMenu{
 self.title=@"How It Works";
 self.menuSections=@[@{@"title":@"",@"rows":@[
  @{@"title":@"What it does",@"detail":@"At the battery level you choose (5%, 10% or 15%), the screen goes black and your phone goes to sleep before it can run out of power.",@"icon":@"battery.25",@"tone":@(MBXToneViolet)},
  @{@"title":@"Why it matters",@"detail":@"If your phone shuts down, private items could show up in Messages, Photos and Phone until MYbloXX® One. loads again. Privacy Protector stops that.",@"icon":@"lock.shield.fill",@"tone":@(MBXToneViolet)},
  @{@"title":@"What you’ll see",@"detail":@"A plain black screen. Plug in power to wake your phone.",@"icon":@"moon.fill",@"tone":@(MBXToneViolet)},
  @{@"title":@"To wake it",@"detail":@"Plug in a charger. That is the only way.",@"icon":@"bolt.fill",@"tone":@(MBXToneViolet)},
  @{@"title":@"The battery number",@"detail":@"It shows 100% when your phone is full and 0% at the level you chose. Inside an app it updates the next time the app opens.",@"icon":@"percent",@"tone":@(MBXToneViolet)},
  @{@"title":@"What it can’t do",@"detail":@"Privacy Protector can’t stop your battery from dying. It just keeps your private items hidden for longer.",@"icon":@"exclamationmark.triangle.fill",@"tone":@(MBXToneAmber)},
  @{@"title":@"What it never touches",@"detail":@"Calls, your SIM, eSIM and carrier settings.",@"icon":@"checkmark.shield.fill",@"tone":@(MBXToneViolet)}]}];
 [self.tableView reloadData];
}
@end
