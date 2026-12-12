#import "MYBMenuBase.h"
#import "MYBDesign.h"
#import "../Shared/MYBMYbloXXProfile.h"
#import "../Shared/MYBConnectivity.h"
#import "../Shared/MYBPrivateCallsStore.h"
#import "MYBTips.h"
#import <notify.h>
// Network Settings: everything that changes how this iPhone connects. Network Pulse (live speed, usage graph, Net Guard) and App Network Choices open from here, Personal Hotspot is a switch, then the DNS for the whole phone and your own proxy.
@interface MYBNetworkSettingsController : MYBMenuBase @end
@implementation MYBNetworkSettingsController
- (NSString *)heroTitle{return @"Network Settings";}
- (NSString *)heroDetail{return @"How this iPhone connects.";}
static NSString *MYBConnPath(void){return MYBMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.connectivity.plist");}
- (BOOL)flag:(NSString *)key{return MYBConnFlagInFile(MYBConnPath(),key);}
- (void)rebuildMenu{
 self.title=@"Network Settings";
 NSMutableArray *rows=[NSMutableArray arrayWithObject:@{@"title":@"Network Pulse",@"detail":@"Live speed, Wi-Fi and cellular usage graph, Net Guard status",@"icon":@"waveform.path.ecg",@"accent":@YES,@"tone":@(MYBToneBlue),@"page":@"MYBNetPulseController",@"action":@"openPage"}];
 [rows addObject:@{@"title":@"App Network Choices",@"detail":@"Off, Wi-Fi only or Wi-Fi & Data for each app",@"icon":@"list.bullet.rectangle",@"accent":@YES,@"tone":@(MYBToneBlue),@"page":@"MYBAppNetworkController",@"action":@"openPage"}];
 [rows addObject:@{@"title":@"Keep Personal Hotspot Active",@"detail":@"Keeps the hotspot awake while a device is connected and the iPhone is locked",@"icon":@"personalhotspot",@"accent":@YES,@"tone":@(MYBToneGreen),@"switch":MYB_CONN_KEY_HOTSPOT}];
 self.menuSections=@[
  @{@"title":@"APPS AND HOTSPOT",@"rows":rows,@"footer":@"Off drops every connection of that app on Wi-Fi and cellular. Wi-Fi only and Wi-Fi & Data use the iPhone’s own cellular switch for the app. Keep Personal Hotspot Active never turns the hotspot on or off."},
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
