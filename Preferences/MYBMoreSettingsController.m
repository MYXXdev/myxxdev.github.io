#import "MYBMenuBase.h"
#import "MYBDesign.h"
#import "../Shared/MYBMYbloXXProfile.h"
#import "../Shared/MYBConnectivity.h"
#import "../Shared/MYBPrivateCallsStore.h"
#import "MYBTips.h"
#import <notify.h>
// Network Settings: everything that changes how this iPhone connects. Per-App Network Access and Personal Hotspot are switches right here, then the DNS for the whole phone and your own proxy.
@interface MYBNetworkSettingsController : MYBMenuBase @end
@implementation MYBNetworkSettingsController
- (NSString *)heroTitle{return @"Network Settings";}
- (NSString *)heroDetail{return @"How this iPhone connects.";}
static NSString *MYBConnPath(void){return MYBMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.connectivity.plist");}
- (BOOL)flag:(NSString *)key{return MYBConnFlagInFile(MYBConnPath(),key);}
- (void)rebuildMenu{
 self.title=@"Network Settings";
 NSMutableArray *rows=[NSMutableArray arrayWithObject:@{@"title":@"Per-App Network Access",@"detail":@"Choose Off, Wi-Fi or Wi-Fi & Cellular Data for each app, right here",@"icon":@"antenna.radiowaves.left.and.right",@"accent":@YES,@"tone":@(MYBToneBlue),@"switch":MYB_CONN_KEY_NETWORK_MENU}];
 if([self flag:MYB_CONN_KEY_NETWORK_MENU])[rows addObject:@{@"title":@"App Network Choices",@"detail":@"Off, Wi-Fi or Wi-Fi & Cellular Data for each app",@"icon":@"list.bullet.rectangle",@"tone":@(MYBToneBlue),@"page":@"MYBAppNetworkController"}];
 [rows addObject:@{@"title":@"Keep Personal Hotspot Active",@"detail":@"Keeps the hotspot awake while a device is connected and the iPhone is locked",@"icon":@"personalhotspot",@"accent":@YES,@"tone":@(MYBToneGreen),@"switch":MYB_CONN_KEY_HOTSPOT}];
 self.menuSections=@[
  @{@"title":@"APPS AND HOTSPOT",@"rows":rows,@"footer":@"These use the iPhone’s own network controls, so the same three choices also show in iPhone Settings > Cellular (close and reopen Settings after turning it on). Turning Per-App Network Access off hides the list but keeps any choice you already made. Keep Personal Hotspot Active never turns the hotspot on or off."},
  @{@"title":@"NETWORK",@"rows":@[
   @{@"title":@"DNS Profiles",@"detail":@"Choose the DNS for the whole iPhone",@"icon":@"globe",@"page":@"MYBDNSController",@"action":@"openPage"},
   @{@"title":@"Proxy Override",@"detail":@"Send web traffic through your own proxy",@"icon":@"network",@"page":@"MYBProxyOverrideController",@"action":@"openPage"}],
  @"footer":@"These change how your iPhone connects. If something stops working after a change, open Help & Repair."}];
 [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];NSString *key=row[@"switch"];
 MYBPrismCell *cell=[self cardForEntry:row table:t];
 if(key.length){
  MYBPrismSwitch *toggle=[MYBPrismSwitch new];toggle.key=key;toggle.onTintColor=MYBAccent();toggle.on=[self flag:key];
  [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];cell.mybAccessoryView=toggle;cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];
 }
 return cell;
}
- (void)toggleChanged:(MYBPrismSwitch *)toggle{
 NSString *key=toggle.key;if(!key.length)return;
 if([key isEqual:MYB_CONN_KEY_NETWORK_MENU]&&!toggle.on){
  // Hiding the menu does not remove restrictions iOS already stored. Say so, and offer the way to review them first.
  MYBShieldChoice(self,@"Hide Per-App Network Access?",@"Apps you set to Off or Wi-Fi only keep that restriction after the list is hidden, and you will not be able to see or change it here. Review them first if you are not sure.",nil,@"antenna.radiowaves.left.and.right",MYBToneBlue,@[
   @{@"title":@"Review Apps",@"style":@"primary",@"handler":^{[self rebuildMenu];[self.navigationController pushViewController:[NSClassFromString(@"MYBAppNetworkController") new] animated:YES];}},
   @{@"title":@"Turn Off Anyway",@"style":@"destructive",@"handler":^{[self commit:key on:NO];}},
   @{@"title":@"Cancel",@"style":@"cancel",@"handler":^{[self rebuildMenu];}}]);return;
 }
 [self commit:key on:toggle.on];
}
- (void)commit:(NSString *)key on:(BOOL)on{
 NSString *file=MYBConnPath();int lock=MYBPCLockTake(file);BOOL saved=MYBConnWriteFlag(file,key,on);MYBPCLockGive(lock);
 if(saved)notify_post(MYB_CONN_NOTIFY);else MYBComplete(self,NO,@"Couldn’t save",@"Your previous setting is kept.");
 [self rebuildMenu];
}
@end

// Advanced Settings: the two things most people never need. The noXXX PIN guards protection settings; Supervision & Legacy Mode is for older installs.
@interface MYBAdvancedSettingsController : MYBMenuBase @end
@implementation MYBAdvancedSettingsController
- (NSString *)heroTitle{return @"Advanced Settings";}
- (NSString *)heroDetail{return @"Most people never need these.";}
- (NSString *)supervisionLine{
 NSDictionary *state=[NSDictionary dictionaryWithContentsOfFile:MYBMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.supervision.plist")]?:@{};
 BOOL profile=[MYBInstalledMYbloXXProfile()[@"installed"] boolValue],supervised=[state[@"supervised"] boolValue],owned=[state[@"owned"] boolValue],known=state.count>0;
 NSString *sup=!known?@"Supervision: not checked yet":!supervised?@"Supervision: off":owned?@"Supervision: on, turned on by MYbloXX® One.":@"Supervision: on, already set up on this iPhone";
 if(profile)return @"Legacy profile installed. Tap to switch to native protection.";
 return [sup stringByAppendingString:@" · Native protection"];
}
- (void)rebuildMenu{
 self.title=@"Advanced Settings";
 BOOL profile=[MYBInstalledMYbloXXProfile()[@"installed"] boolValue];
 NSMutableDictionary *legacy=[@{@"title":@"Supervision & Legacy Mode",@"detail":[self supervisionLine],@"icon":@"lock.shield",@"page":@"MYBLegacyController",@"action":@"openPage"} mutableCopy];
 if(profile){legacy[@"accent"]=@YES;legacy[@"tone"]=@(MYBToneAmber);}
 self.menuSections=@[@{@"title":@"",@"rows":@[
   @{@"title":@"noXXX PIN",@"detail":@"Ask for a PIN before protection can be weakened",@"icon":@"lock.fill",@"page":@"MYBPinController",@"action":@"openPage"},legacy]}];
 [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated{
 [super viewWillAppear:animated];[self rebuildMenu];
 NSString *before=[self supervisionLine];__weak typeof(self) weak=self;
 [self silentHelper:@[@"supervisionstatus"] completion:^(int rc){(void)rc;typeof(self) me=weak;if(me&&![[me supervisionLine] isEqualToString:before])[me rebuildMenu];}];
}
@end
