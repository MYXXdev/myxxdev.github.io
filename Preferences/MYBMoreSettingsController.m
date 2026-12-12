#import "MYBMenuBase.h"
#import "MYBDesign.h"
#import "../Shared/MYBMYbloXXProfile.h"
#import "../Shared/MYBConnectivity.h"
#import "../Shared/MYBPrivateCallsStore.h"
#import "MYBTips.h"
#import <notify.h>
// Advanced: the things most people never need. The noXXX PIN guards protection settings; Supervision & Legacy Mode is for older installs.
@interface MYBAdvancedSettingsController : MYBMenuBase @end
@implementation MYBAdvancedSettingsController
- (NSString *)heroTitle{return @"Advanced";}
- (NSString *)heroDetail{return @"Most people never need these.";}
- (NSString *)supervisionLine{
 NSDictionary *state=[NSDictionary dictionaryWithContentsOfFile:MYBMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.supervision.plist")]?:@{};
 BOOL profile=[MYBInstalledMYbloXXProfile()[@"installed"] boolValue],supervised=[state[@"supervised"] boolValue],owned=[state[@"owned"] boolValue],known=state.count>0;
 NSString *sup=!known?@"Supervision: not checked yet":!supervised?@"Supervision: off":owned?@"Supervision: on, turned on by MYbloXX® One.":@"Supervision: on, already set up on this iPhone";
 if(profile)return @"Legacy profile installed. Tap to switch to native protection.";
 return [sup stringByAppendingString:@" · Native protection"];
}
- (void)rebuildMenu{
 self.title=@"Advanced";
 BOOL profile=[MYBInstalledMYbloXXProfile()[@"installed"] boolValue];
 NSMutableDictionary *legacy=[@{@"title":@"Supervision & Legacy Mode",@"detail":[self supervisionLine],@"icon":@"lock.shield",@"page":@"MYBLegacyController",@"action":@"openPage"} mutableCopy];
 if(profile){legacy[@"accent"]=@YES;legacy[@"tone"]=@(MYBToneAmber);}
 self.menuSections=@[@{@"title":@"",@"rows":@[
   @{@"title":@"noXXX PIN",@"detail":@"Ask for a PIN before protection can be weakened",@"icon":@"lock.fill",@"page":@"MYBPinController",@"action":@"openPage"},legacy,
   @{@"title":@"Advanced Diagnostics",@"detail":@"Logs, raw traces, the PAC script and low-level checks",@"icon":@"terminal",@"page":@"MYBDiagnosticsController",@"action":@"openPage"}]}];
 [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated{
 [super viewWillAppear:animated];[self rebuildMenu];
 NSString *before=[self supervisionLine];__weak typeof(self) weak=self;
 [self silentHelper:@[@"supervisionstatus"] completion:^(int rc){(void)rc;typeof(self) me=weak;if(me&&![[me supervisionLine] isEqualToString:before])[me rebuildMenu];}];
}
@end
