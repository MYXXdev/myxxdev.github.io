#import "MBXMenuBase.h"
#import "MBXDesign.h"
#import "MBXTips.h"
#import "../Shared/MBXConnectivity.h"
#import "../Shared/MBXBiometry.h"
#import "../Shared/MBXPrivateCallsStore.h"
#import "../Shared/MBXCallServiceChannel.h"
#import "../Shared/MBXCallServiceList.h"
#import "../Shared/MBXPCContacts.h"
#import <ContactsUI/ContactsUI.h>
#import "../Shared/MBXFirewallStore.h"
#import "../Shared/MBXFirewallList.h"
#import "../Shared/MBXNumberMove.h"
#import "MBXRecentPicker.h"
#import <notify.h>
// Advanced: features most people never need, kept off the main page. Every switch is OFF until it is turned on here.
// Connectivity: Hotspot Stay-Awake. Extra Privacy Protection (Photos) has its own row on the main page.
static NSString *MBXPrivFile(void){return MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.privacy.plist");}
static NSArray *MBXPCEffectiveNow(void);
// Saves one switch and tells the tweak. NO means nothing changed and the caller must show the previous state.
static BOOL MBXSaveSwitch(NSString *file,NSString *key,BOOL on,const char *notification){
 int lock=MBXPCLockTake(file);   // the switch and Private Calls list live in one file: never write them at the same time
 BOOL saved=MBXConnWriteFlag(file,key,on);MBXPCLockGive(lock);
 if(!saved)return NO;
 notify_post(notification);return YES;
}

@interface MBXPrivateItemsController : MBXMenuBase @end
@implementation MBXPrivateItemsController
- (NSString *)heroTitle{return @"Private Items";}
- (NSString *)heroDetail{return @"Face ID is always asked for first. Open each one with five taps - the Recently Deleted title, the Albums title, the Recents title in Phone, the Messages title and the clock on your Home Screen for One. Vault. Help - Replay Welcome Tour shows where.\n\nOne. Vault hides the apps you add everywhere on your iPhone and silences their new notifications. They stay installed. Removing an app from the vault puts everything back.\n\nPrivate Album keeps its own copies outside Photos. Removing MYbloXX® One. never deletes your private items. It puts them back for you first and asks if you want everything wiped.";}
// Recently Deleted, Private Album, Private Calls and Private Messages are always on and always locked. Each one is opened and
// managed from its own five-tap spot in Photos, Phone and Messages. The only choice is whether the iPhone passcode may unlock them.
- (BOOL)passcodeAllowed{return MBXPrivPasscodeAllowedInFile(MBXPrivFile());}
- (void)rebuildMenu{
 self.title=@"Private Items";
 self.menuSections=@[
  @{@"title":@"UNLOCKING",@"rows":@[
    @{@"title":@"Allow Device Passcode",@"detail":MBXBiometryWords(@"Off: only Face ID unlocks your private items. On: your iPhone passcode works too."),@"icon":@"key.fill",@"accent":@YES,@"tone":@(MBXToneViolet),@"switch":MBX_PRIV_KEY_PASSCODE}],
   @"footer":MBXBiometryWords(@"Face ID is always asked for first. Open each one with five taps - the Recently Deleted title, the Albums title, the Recents title in Phone, the Messages title and the clock on your Home Screen for One. Vault. Help - Replay Welcome Tour shows where.\n\nOne. Vault hides the apps you add everywhere on your iPhone and silences their new notifications. They stay installed. Removing an app from the vault puts everything back.\n\nPrivate Album keeps its own copies outside Photos. Removing MYbloXX® One. never deletes your private items. It puts them back for you first and asks if you want everything wiped.")}];
 [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];NSString *key=row[@"switch"];
 MBXPrismCell *cell=[self cardForEntry:row table:t];
 if(key.length){
  MBXPrismSwitch *toggle=[MBXPrismSwitch new];toggle.key=key;toggle.onTintColor=MBXAccent();toggle.on=[self passcodeAllowed];
  [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];cell.mybAccessoryView=toggle;cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];
 }
 return cell;
}
- (void)toggleChanged:(MBXPrismSwitch *)toggle{
 if(!MBXSaveSwitch(MBXPrivFile(),MBX_PRIV_KEY_PASSCODE,toggle.on,MBX_PRIV_NOTIFY))MBXComplete(self,NO,@"Couldn’t save",@"Your previous setting is kept.");
 [self rebuildMenu];
}
@end

// ---- Private Calls: the numbers --------------------------------------------------------------------------------------------------------------
// ONE store: PrivateCallsLog in the privacy preference file, changed only through MBXPCStoreMutate (Shared/MBXPrivateCallsStore.h). Phone and the
// incoming-call component read the same file; Phone's own requests and the r18 Phone list are merged in by the root helper ("pcapply").
static NSArray *MBXPCEffectiveNow(void){return MBXPCEffective(MBXPCStoreLog(MBXPrivFile()),nil);}
static BOOL MBXPCWrite(NSString *key,NSString *display,NSString *action,BOOL on){
 if(!MBXPCStoreSet(MBXPrivFile(),key,display,action,on,NSDate.date.timeIntervalSince1970,NULL))return NO;   // read back inside: only a verified write counts
 notify_post(MBX_PRIV_NOTIFY);
 MBXCSLPublish(MBXPrivFile());   // the call service gets the new list at once
 return YES;
}
static NSString *MBXPCRegionNow(void){return [NSLocale.currentLocale objectForKey:NSLocaleCountryCode];}

@interface MBXPCContactDelegate : NSObject <CNContactPickerDelegate>
@property(nonatomic,copy) void (^done)(NSArray<NSDictionary *> *numbers);
@end
@implementation MBXPCContactDelegate
- (void)contactPicker:(CNContactPickerViewController *)picker didSelectContactProperty:(CNContactProperty *)property{   // tapping a number adds it
 (void)picker;id value=property.value;
 NSString *name=[CNContactFormatter stringFromContact:property.contact style:CNContactFormatterStyleFullName]?:@"";
 if(self.done)self.done([value isKindOfClass:CNPhoneNumber.class]?[NSArray arrayWithObject:[NSDictionary dictionaryWithObjectsAndKeys:[(CNPhoneNumber *)value stringValue],@"number",name,@"name",nil]]:[NSArray array]);
}
@end

@interface MBXPrivateCallsController : MBXMenuBase @property(nonatomic) BOOL movePrompted; @property(nonatomic,strong) MBXPCContactDelegate *pickerDelegate; @end
@implementation MBXPrivateCallsController
- (NSString *)heroTitle{return @"Private Numbers";}
- (NSString *)heroDetail{return @"Calls from these numbers leave Recents and open in Private Recents. Choose what happens when one rings.";}
- (void)rebuildMenu{
 self.title=@"Private Numbers";
 NSMutableArray *rows=[NSMutableArray array];
 for(NSDictionary *entry in MBXPCEffectiveNow())
  [rows addObject:@{@"title":MBXPCLabelWithNumber(entry,MBXPCContactName(entry[@"k"]),MBXPCRegionNow()),@"value":MBXPCActionName(entry[@"a"]),@"icon":@"phone.fill",@"pcKey":entry[@"k"],@"action":@"editNumber"}];
 if(!rows.count)[rows addObject:@{@"title":@"No private numbers yet",@"detail":@"Add one below, or press and hold a call in Phone → Recents.",@"icon":@"phone.badge.plus"}];
 NSMutableArray *add=[NSMutableArray arrayWithArray:@[
  @{@"title":@"Add a Number",@"detail":@"Type it with its country code.",@"icon":@"plus.circle.fill",@"action":@"askNumber"},
  @{@"title":@"Choose from Contacts",@"detail":@"Tap one of a contact’s numbers.",@"icon":@"person.crop.circle.badge.plus",@"action":@"pickContacts"},
  @{@"title":@"Choose from Recent Calls",@"detail":@"Pick a recent caller",@"icon":@"clock.arrow.circlepath",@"action":@"pickRecent"}]];
 NSMutableArray *help=[NSMutableArray array];
 self.menuSections=@[
  @{@"title":@"NUMBERS",@"rows":rows,@"footer":@"Mute - the caller hears it ring and you see nothing. Decline - the call is rejected and the caller goes to voicemail. Hang Up - the call is answered and ended at once."},
  @{@"title":@"ADD",@"rows":add},
  @{@"title":@"",@"rows":help.count?help:@[]}];
 [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];
 __weak typeof(self) weak=self;[self silentHelper:@[@"pcapply"] completion:^(int rc){(void)rc;[weak rebuildMenu];}];}   // merge anything Phone left for the helper, then show the one list
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *entry=self.menuSections[p.section][@"rows"][p.row];
 if(entry[@"pcKey"]){[tableView deselectRowAtIndexPath:p animated:YES];[self chooseActionForKey:entry[@"pcKey"]];return;}
 [super tableView:tableView didSelectRowAtIndexPath:p];
}
- (void)chooseActionForKey:(NSString *)key{
 NSDictionary *entry=MBXPCEntryForKey(MBXPCEffectiveNow(),key);if(!entry)return;
 NSString *shown=MBXPCLabel(entry,MBXPCContactName(entry[@"k"]),MBXPCRegionNow()),*stored=entry[@"d"]?:shown;
 void (^set)(NSString *)=^(NSString *action){if(!MBXPCWrite(key,stored,action,YES))MBXComplete(self,NO,@"Couldn’t save",@"Your previous setting is kept.");[self rebuildMenu];};
 MBXShieldChoice(self,shown,@"What should happen when this number calls?",@[@[@"Mute",@"Silences the ringer. The caller keeps ringing"],@[@"Decline",@"Declines the moment it rings"],@[@"Hang up",@"Picks up and hangs up at once"]],@"phone.badge.waveform",1,@[
  @{@"title":@"Mute",@"style":@"primary",@"handler":^{set(MBX_PC_ACTION_MUTE);}},
  @{@"title":@"Decline",@"style":@"secondary",@"handler":^{set(MBX_PC_ACTION_DECLINE);}},
  @{@"title":@"Hang up",@"style":@"secondary",@"handler":^{set(MBX_PC_ACTION_HANGUP);}},
  @{@"title":@"Remove from Private Calls",@"style":@"destructive",@"handler":^{
    MBXConfirmWithButton(self,@"Remove this number?",@"Its calls show in normal Recents again.",@"Remove",^{
     if(!MBXPCWrite(key,stored,entry[@"a"],NO))MBXComplete(self,NO,@"Couldn’t save",@"Your previous setting is kept.");[self rebuildMenu];});}},
  @{@"title":@"Cancel",@"style":@"cancel"}]);
}
- (void)offerMove:(NSDictionary *)shield name:(NSString *)name{
 __weak typeof(self) weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.6*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  MBXShieldChoice(weak,@"Already in Call Blocking",@"A number can only be in one place. Move it to Private Calls?",@[],@"arrow.left.arrow.right",1,@[
   @{@"title":@"Move to Private",@"style":@"primary",@"handler":^{
     NSString *file=MBXFirewallPrefsFile(),*key=shield[@"k"],*old=shield[@"a"];
     if(!MBXFWStoreSet(file,key,shield[@"d"],old,NO,NSDate.date.timeIntervalSince1970)){MBXComplete(weak,NO,@"Couldn’t move",@"Nothing was changed.");return;}
     notify_post(MBX_FW_NOTIFY);MBXFWLPublish(file);
     if(!MBXPCWrite(key,name.length?name:shield[@"d"],[old isEqual:MBX_FW_ACTION_ALLOW]?MBX_PC_ACTION_MUTE:old,YES))MBXComplete(weak,NO,@"Couldn’t save",@"Add the number again.");
     [weak rebuildMenu];}},
   @{@"title":@"Cancel",@"style":@"cancel"}]);
 });
}
- (void)pickRecent{
 __weak typeof(self) weak=self;
 if(!MBXShowRecentPicker(self,MBXPCEffectiveNow(),^(NSDictionary *c){[weak addRaw:c[@"number"] name:c[@"name"] quiet:NO];weak.movePrompted=NO;[weak rebuildMenu];}))
  MBXComplete(self,NO,@"No recent calls to add",@"Open the Phone app’s Recents once, then try again.");
}
- (BOOL)addRaw:(NSString *)raw name:(NSString *)name quiet:(BOOL)quiet{   // with or without a country code: one number either way
 if(MBXPCIsProtectedNumber(raw)){if(!quiet)MBXComplete(self,NO,@"Not allowed",@"Emergency numbers can’t be made private.");return NO;}
 NSString *key=MBXPCKey(raw,MBXPCRegionNow());
 if(!key){if(!quiet)MBXComplete(self,NO,@"Not a phone number",@"Type the number the way it shows when they call. A country code is not needed.");return NO;}
 NSString *action=MBX_PC_ACTION_MUTE;NSDictionary *existing=MBXPCEntryForKeyLoose(MBXPCEffectiveNow(),key);
 if(existing){key=existing[@"k"];action=existing[@"a"];}   // already private under another spelling: kept, not duplicated
 NSDictionary *shield=existing?nil:MBXNMEntry(MBXFirewallPrefsFile(),key);
 if(shield){self.movePrompted=YES;[self offerMove:shield name:MBXPCNameOnly(name)];return NO;}
 NSString *label=MBXPCNameOnly(name)?:MBXPCContactName(key)?:MBXPCFormat(key,MBXPCRegionNow());
 if(!MBXPCWrite(key,label,action,YES)){if(!quiet)MBXComplete(self,NO,@"Couldn’t save",@"Nothing was changed.");return NO;}
 return YES;
}
- (void)askNumber{
 UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Add a Number" message:@"Type it the way it shows when they call. A country code is not needed." preferredStyle:UIAlertControllerStyleAlert];
 [alert addTextFieldWithConfigurationHandler:^(UITextField *field){field.keyboardType=UIKeyboardTypePhonePad;field.placeholder=@"Phone number";field.autocorrectionType=UITextAutocorrectionTypeNo;}];
 [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
 __weak UIAlertController *weak=alert;
 [alert addAction:[UIAlertAction actionWithTitle:@"Add" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){(void)a;
  [self addRaw:weak.textFields.firstObject.text name:nil quiet:NO];[self rebuildMenu];}]];
 [self presentViewController:alert animated:YES completion:nil];
}
- (void)pickContacts{
 CNContactPickerViewController *picker=[CNContactPickerViewController new];
 picker.displayedPropertyKeys=@[CNContactPhoneNumbersKey];
 self.pickerDelegate=[MBXPCContactDelegate new];
 __weak typeof(self) weak=self;
 self.pickerDelegate.done=^(NSArray<NSDictionary *> *numbers){
  NSInteger added=0,refused=0;for(NSDictionary *n in numbers){if([weak addRaw:n[@"number"] name:n[@"name"] quiet:YES])added++;else refused++;}
  [weak rebuildMenu];
  if(weak.movePrompted){weak.movePrompted=NO;return;}
  if(added||refused)MBXComplete(weak,added>0,added?@"Added":@"Not added",[NSString stringWithFormat:@"%ld number%@ added.%@",(long)added,added==1?@"":@"s",refused?[NSString stringWithFormat:@" %ld could not be read as a phone number.",(long)refused]:@""]);
 };
 picker.delegate=self.pickerDelegate;
 [self presentViewController:picker animated:YES completion:nil];
}
@end


