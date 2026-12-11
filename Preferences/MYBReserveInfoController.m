#import "MYBMenuBase.h"
#import "MYBDesign.h"
// How SleepTrax works: plain words, no settings. Opened from the SleepTrax page.
@interface MYBReserveInfoController : MYBMenuBase @end
@implementation MYBReserveInfoController
- (NSString *)heroTitle{return @"How SleepTrax works";}
- (NSString *)heroDetail{return @"Keeps your private items private when your battery runs low.";}
- (void)rebuildMenu{
 self.title=@"How It Works";
 self.menuSections=@[@{@"title":@"",@"rows":@[
  @{@"title":@"What it does",@"detail":@"At the battery level you choose (5%, 10% or 15%), the screen goes black and your phone goes to sleep before it can run out of power.",@"icon":@"battery.25",@"tone":@(MYBToneViolet)},
  @{@"title":@"Why it matters",@"detail":@"A phone that shuts down restarts without MYbloXX® One. running. Until it loads again, private conversations, albums and calls could show up in the normal Messages, Photos and Phone apps. SleepTrax stops that from happening.",@"icon":@"lock.shield.fill",@"tone":@(MYBToneViolet)},
  @{@"title":@"What you’ll see",@"detail":@"A black screen that says “Plug in power to wake”.",@"icon":@"moon.fill",@"tone":@(MYBToneViolet)},
  @{@"title":@"To wake it",@"detail":@"Plug in a charger. That is the only way.",@"icon":@"bolt.fill",@"tone":@(MYBToneViolet)},
  @{@"title":@"The battery number",@"detail":@"It reads 100% when your phone is full and 0% at the level you chose, so it matches the moment SleepTrax starts. Inside an app, the new number appears the next time the app opens.",@"icon":@"percent",@"tone":@(MYBToneViolet)},
  @{@"title":@"What it can’t do",@"detail":@"SleepTrax delays a dead battery, it can’t prevent one. It doesn’t encrypt anything. It only keeps MYbloXX® One. running so your private items stay hidden for longer.",@"icon":@"exclamationmark.triangle.fill",@"tone":@(MYBToneAmber)},
  @{@"title":@"What it never touches",@"detail":@"Calls, your SIM, eSIM and carrier settings.",@"icon":@"checkmark.shield.fill",@"tone":@(MYBToneViolet)}]}];
 [self.tableView reloadData];
}
@end
