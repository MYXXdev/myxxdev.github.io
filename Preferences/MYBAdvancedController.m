#import "MYBMenuBase.h"
#import "MYBDesign.h"
#import "MYBTips.h"
#import "../Shared/MYBConnectivity.h"
#import "../Shared/MYBBiometry.h"
#import "../Shared/MYBPrivateCallsStore.h"
#import "../Shared/MYBCallServiceChannel.h"
#import "../Shared/MYBCallServiceList.h"
#import "../Shared/MYBPCContacts.h"
#import <ContactsUI/ContactsUI.h>
#import "../Shared/MYBFirewallStore.h"
#import "../Shared/MYBFirewallList.h"
#import "../Shared/MYBNumberMove.h"
#import "MYBRecentPicker.h"
#import <notify.h>
// Advanced: features most people never need, kept off the main page. Every switch is OFF until it is turned on here.
// Connectivity: Per-App Network Access and Keep Personal Hotspot Active. Extra Privacy Protection (Photos) has its own row on the main page.
static NSString *MYBPrivFile(void){return MYBMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.privacy.plist");}
static NSArray *MYBPCEffectiveNow(void);
// Saves one switch and tells the tweak. NO means nothing changed and the caller must show the previous state.
static BOOL MYBSaveSwitch(NSString *file,NSString *key,BOOL on,const char *notification){
 int lock=MYBPCLockTake(file);   // the switch and the Private Calls list live in one file: never write them at the same time
 BOOL saved=MYBConnWriteFlag(file,key,on);MYBPCLockGive(lock);
 if(!saved)return NO;
 notify_post(notification);return YES;
}

@interface MYBPrivateItemsController : MYBMenuBase @end
@implementation MYBPrivateItemsController
- (NSString *)heroTitle{return @"Private Items";}
- (NSString *)heroDetail{return @"One switch for Recently Deleted, Private Album, Private Calls and Private Conversations.";}
// Recently Deleted, Private Album, Private Calls and Private Conversations are always on and always locked. Each one is opened and
// managed from its own five-tap spot in Photos, Phone and Messages. The only choice is whether the iPhone passcode may unlock them.
- (BOOL)passcodeAllowed{return MYBPrivPasscodeAllowedInFile(MYBPrivFile());}
- (void)rebuildMenu{
 self.title=@"Private Items";
 self.menuSections=@[
  @{@"title":@"UNLOCKING",@"rows":@[
    @{@"title":@"Allow Device Passcode",@"detail":MYBBiometryWords(@"Off: only Face ID unlocks your private items. On: your iPhone passcode works too."),@"icon":@"key.fill",@"accent":@YES,@"tone":@(MYBToneViolet),@"switch":MYB_PRIV_KEY_PASSCODE}],
   @"footer":MYBBiometryWords(@"One switch for Recently Deleted, Private Album, Private Calls, Private Conversations and App Vault. Each one always asks for Face ID first. Open them with five taps: the Recently Deleted title, the Albums title or My Albums header, the Recents title in Phone, the Messages title, and the clock at the top of your Home Screen for App Vault. Help & Repair, then Replay Welcome Tour, shows where.\n\nApp Vault hides the apps you add (Home Screen, App Library, search, Siri suggestions, Settings lists), silences their new notifications, and opens them only from the vault. They stay installed with their data and sign-in, and Restore App puts everything back.\n\nPrivate Album keeps its own copies outside your Photos library, and moving a photo in removes the original only after the copy is checked. Updating or removing MYbloXX® One. never deletes your private items. Private conversations stay in Apple Messages and are hidden only while MYbloXX® One. is active. In Spotlight search they are hidden on screen as far as this iOS version allows, which is still being verified. Siri suggestions, the search index itself, Apple Watch, Mac and iPad alerts are not covered. When you remove MYbloXX® One., it puts your private items back for you first and asks if you want everything wiped.")}];
 [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];NSString *key=row[@"switch"];
 MYBPrismCell *cell=[self cardForEntry:row table:t];
 if(key.length){
  MYBPrismSwitch *toggle=[MYBPrismSwitch new];toggle.key=key;toggle.onTintColor=MYBAccent();toggle.on=[self passcodeAllowed];
  [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];cell.mybAccessoryView=toggle;cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];
 }
 return cell;
}
- (void)toggleChanged:(MYBPrismSwitch *)toggle{
 if(!MYBSaveSwitch(MYBPrivFile(),MYB_PRIV_KEY_PASSCODE,toggle.on,MYB_PRIV_NOTIFY))MYBComplete(self,NO,@"Couldn’t save",@"Your previous setting is kept.");
 [self rebuildMenu];
}
@end

// ---- Private Calls: the numbers --------------------------------------------------------------------------------------------------------------
// ONE store: PrivateCallsLog in the privacy preference file, changed only through MYBPCStoreMutate (Shared/MYBPrivateCallsStore.h). Phone and the
// incoming-call component read the same file; Phone's own requests and the r18 Phone list are merged in by the root helper ("pcapply").
static NSArray *MYBPCEffectiveNow(void){return MYBPCEffective(MYBPCStoreLog(MYBPrivFile()),nil);}
static BOOL MYBPCWrite(NSString *key,NSString *display,NSString *action,BOOL on){
 if(!MYBPCStoreSet(MYBPrivFile(),key,display,action,on,NSDate.date.timeIntervalSince1970,NULL))return NO;   // read back inside: only a verified write counts
 notify_post(MYB_PRIV_NOTIFY);
 MYBCSLPublish(MYBPrivFile());   // the call service gets the new list at once
 return YES;
}
static NSString *MYBPCRegionNow(void){return [NSLocale.currentLocale objectForKey:NSLocaleCountryCode];}

@interface MYBPCContactDelegate : NSObject <CNContactPickerDelegate>
@property(nonatomic,copy) void (^done)(NSArray<NSDictionary *> *numbers);
@end
@implementation MYBPCContactDelegate
- (void)contactPicker:(CNContactPickerViewController *)picker didSelectContactProperty:(CNContactProperty *)property{   // tapping a number adds it
 (void)picker;id value=property.value;
 NSString *name=[CNContactFormatter stringFromContact:property.contact style:CNContactFormatterStyleFullName]?:@"";
 if(self.done)self.done([value isKindOfClass:CNPhoneNumber.class]?[NSArray arrayWithObject:[NSDictionary dictionaryWithObjectsAndKeys:[(CNPhoneNumber *)value stringValue],@"number",name,@"name",nil]]:[NSArray array]);
}
@end

@interface MYBPrivateCallsController : MYBMenuBase @property(nonatomic) BOOL movePrompted; @property(nonatomic,strong) MYBPCContactDelegate *pickerDelegate; @end
@implementation MYBPrivateCallsController
- (NSString *)heroTitle{return @"Private Numbers";}
- (NSString *)heroDetail{return @"Calls from these numbers leave Recents and open in Private Recents. Choose what happens when one rings.";}
- (void)rebuildMenu{
 self.title=@"Private Numbers";
 NSMutableArray *rows=[NSMutableArray array];
 for(NSDictionary *entry in MYBPCEffectiveNow())
  [rows addObject:@{@"title":MYBPCLabelWithNumber(entry,MYBPCContactName(entry[@"k"]),MYBPCRegionNow()),@"value":MYBPCActionName(entry[@"a"]),@"icon":@"phone.fill",@"pcKey":entry[@"k"],@"action":@"editNumber"}];
 if(!rows.count)[rows addObject:@{@"title":@"No private numbers yet",@"detail":@"Add one below, or press and hold a call in Phone → Recents.",@"icon":@"phone.badge.plus"}];
 NSMutableArray *add=[NSMutableArray arrayWithArray:@[
  @{@"title":@"Add a Number",@"detail":@"Type it with its country code",@"icon":@"plus.circle.fill",@"action":@"askNumber"},
  @{@"title":@"Choose from Contacts",@"detail":@"Tap one of a contact’s numbers",@"icon":@"person.crop.circle.badge.plus",@"action":@"pickContacts"},
  @{@"title":@"Choose from Recent Calls",@"detail":@"Pick a recent caller",@"icon":@"clock.arrow.circlepath",@"action":@"pickRecent"}]];
 NSMutableArray *help=[NSMutableArray array];
 self.menuSections=@[
  @{@"title":@"NUMBERS",@"rows":rows,@"footer":@"Mute lets the call ring for the caller while your phone shows and plays nothing. Decline rejects the call the moment it rings and the caller goes to voicemail. Hang up picks the call up and ends it at once, with nothing shown on your phone. The missed-call notice and badge are still being worked on. Only ordinary phone calls from these exact numbers are affected, never emergency calls, unknown or withheld numbers, FaceTime or other apps. A caller ID match is a rule match and does not prove who is calling."},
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
 NSDictionary *entry=MYBPCEntryForKey(MYBPCEffectiveNow(),key);if(!entry)return;
 NSString *shown=MYBPCLabel(entry,MYBPCContactName(entry[@"k"]),MYBPCRegionNow()),*stored=entry[@"d"]?:shown;
 void (^set)(NSString *)=^(NSString *action){if(!MYBPCWrite(key,stored,action,YES))MYBComplete(self,NO,@"Couldn’t save",@"Your previous setting is kept.");[self rebuildMenu];};
 MYBShieldChoice(self,shown,@"What should happen when this number calls?",@[@[@"Mute",@"Silences the ringer. The caller keeps ringing"],@[@"Decline",@"Declines the moment it rings"],@[@"Hang up",@"Picks up and hangs up at once"]],@"phone.badge.waveform",1,@[
  @{@"title":@"Mute",@"style":@"primary",@"handler":^{set(MYB_PC_ACTION_MUTE);}},
  @{@"title":@"Decline",@"style":@"secondary",@"handler":^{set(MYB_PC_ACTION_DECLINE);}},
  @{@"title":@"Hang up",@"style":@"secondary",@"handler":^{set(MYB_PC_ACTION_HANGUP);}},
  @{@"title":@"Remove from Private Calls",@"style":@"destructive",@"handler":^{
    MYBConfirmWithButton(self,@"Remove this number?",@"Its calls show in normal Recents again. No call record is deleted or changed.",@"Remove",^{
     if(!MYBPCWrite(key,stored,entry[@"a"],NO))MYBComplete(self,NO,@"Couldn’t save",@"Your previous setting is kept.");[self rebuildMenu];});}},
  @{@"title":@"Cancel",@"style":@"cancel"}]);
}
- (void)offerMove:(NSDictionary *)shield name:(NSString *)name{
 __weak typeof(self) weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.6*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  MYBShieldChoice(weak,@"Already in MYXX Shield",@"A number can only be in one place. Move it to Private Calls?",@[],@"arrow.left.arrow.right",1,@[
   @{@"title":@"Move to Private",@"style":@"primary",@"handler":^{
     NSString *file=MYBFirewallPrefsFile(),*key=shield[@"k"],*old=shield[@"a"];
     if(!MYBFWStoreSet(file,key,shield[@"d"],old,NO,NSDate.date.timeIntervalSince1970)){MYBComplete(weak,NO,@"Couldn’t move",@"Nothing was changed.");return;}
     notify_post(MYB_FW_NOTIFY);MYBFWLPublish(file);
     if(!MYBPCWrite(key,name.length?name:shield[@"d"],[old isEqual:MYB_FW_ACTION_ALLOW]?MYB_PC_ACTION_MUTE:old,YES))MYBComplete(weak,NO,@"Couldn’t save",@"Add the number again.");
     [weak rebuildMenu];}},
   @{@"title":@"Cancel",@"style":@"cancel"}]);
 });
}
- (void)pickRecent{
 __weak typeof(self) weak=self;
 if(!MYBShowRecentPicker(self,MYBPCEffectiveNow(),^(NSDictionary *c){[weak addRaw:c[@"number"] name:c[@"name"] quiet:NO];weak.movePrompted=NO;[weak rebuildMenu];}))
  MYBComplete(self,NO,@"No recent calls to add",@"Open the Phone app’s Recents once, then try again.");
}
- (BOOL)addRaw:(NSString *)raw name:(NSString *)name quiet:(BOOL)quiet{   // with or without a country code: one number either way
 if(MYBPCIsProtectedNumber(raw)){if(!quiet)MYBComplete(self,NO,@"Not allowed",@"Emergency numbers can’t be made private.");return NO;}
 NSString *key=MYBPCKey(raw,MYBPCRegionNow());
 if(!key){if(!quiet)MYBComplete(self,NO,@"Not a phone number",@"Type the number the way it shows when they call. A country code is not needed.");return NO;}
 NSString *action=MYB_PC_ACTION_MUTE;NSDictionary *existing=MYBPCEntryForKeyLoose(MYBPCEffectiveNow(),key);
 if(existing){key=existing[@"k"];action=existing[@"a"];}   // already private under another spelling: kept, not duplicated
 NSDictionary *shield=existing?nil:MYBNMEntry(MYBFirewallPrefsFile(),key);
 if(shield){self.movePrompted=YES;[self offerMove:shield name:MYBPCNameOnly(name)];return NO;}
 NSString *label=MYBPCNameOnly(name)?:MYBPCContactName(key)?:MYBPCFormat(key,MYBPCRegionNow());
 if(!MYBPCWrite(key,label,action,YES)){if(!quiet)MYBComplete(self,NO,@"Couldn’t save",@"Nothing was changed.");return NO;}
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
 self.pickerDelegate=[MYBPCContactDelegate new];
 __weak typeof(self) weak=self;
 self.pickerDelegate.done=^(NSArray<NSDictionary *> *numbers){
  NSInteger added=0,refused=0;for(NSDictionary *n in numbers){if([weak addRaw:n[@"number"] name:n[@"name"] quiet:YES])added++;else refused++;}
  [weak rebuildMenu];
  if(weak.movePrompted){weak.movePrompted=NO;return;}
  if(added||refused)MYBComplete(weak,added>0,added?@"Added":@"Not added",[NSString stringWithFormat:@"%ld number%@ added.%@",(long)added,added==1?@"":@"s",refused?[NSString stringWithFormat:@" %ld could not be read as a phone number.",(long)refused]:@""]);
 };
 picker.delegate=self.pickerDelegate;
 [self presentViewController:picker animated:YES completion:nil];
}
@end


