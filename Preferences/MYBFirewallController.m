#import "MYBMenuBase.h"
#import "MYBTileBase.h"
#import "MYBDesign.h"
#import "MYBTips.h"
#import "../Shared/MYBConnectivity.h"
#import "../Shared/MYBFirewallStore.h"
#import "../Shared/MYBFirewallList.h"
#import "../Shared/MYBMessageFirewallStore.h"
#import "../Shared/MYBMessageFirewallList.h"
#import "../Shared/MYBShieldAlertPoll.h"
#import "../Shared/MYBPCContacts.h"
#import "../Shared/MYBProtectionStats.h"
#import "../Shared/MYBBlockLog.h"
#import "../Shared/MYBNumberMove.h"
#import "../Shared/MYBPrivateCallsStore.h"
#import "../Shared/MYBCallServiceList.h"
#import "MYBRecentPicker.h"
#import <LocalAuthentication/LocalAuthentication.h>
#import "../Shared/MYBJCIndex.h"
#import "../Shared/MYBFeedLive.h"
#import <ContactsUI/ContactsUI.h>
#import <notify.h>
// Call Firewall: general-purpose call blocking, visible in Settings (unlike Private Calls, which moved entirely into Phone's five-tap gesture). Its
// own file, its own switch, its own live channel (Shared/MYBFirewallStore.h, MYBFirewallList.h) -- it shares only the proven number-matching code
// with Private Calls (Shared/MYBPrivateCalls.h), never its list or state. A number can be in both lists, in neither, or in just one.
// Kept to two screens on purpose: a short overview here, with the two open-ended lists (Numbers, Ranges) pushed to their own single-purpose pages --
// the same shape as App Lock's Locked Apps picker -- so no one screen ever shows more than a handful of rows at once.
static NSString *MYBFirewallFile(void){return MYBMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.firewall.plist");}
static NSString *MYBFWRegionNow(void){return [NSLocale.currentLocale objectForKey:NSLocaleCountryCode];}
// Every write funnels through here so the live channel and the mailbox are always told immediately afterward: no reboot is ever needed to see a change.
static void MYBFWAfterChange(void){notify_post(MYB_FW_NOTIFY);MYBFWLPublish(MYBFirewallFile());}
static NSDictionary *MYBFWSettings(void){return MYBFWSettingsRead(MYBFirewallFile());}
static BOOL MYBFWSaveSettings(NSDictionary *changes){BOOL ok=MYBFWSettingsWrite(MYBFirewallFile(),changes);if(ok)MYBFWAfterChange();return ok;}
static BOOL MYBFWSaveEntry(NSString *key,NSString *display,NSString *action,BOOL on){if(on&&MYBNMEntry(MYBPrivPrefsFile(),key))return NO;BOOL ok=MYBFWStoreSet(MYBFirewallFile(),key,display,action,on,NSDate.date.timeIntervalSince1970);if(ok)MYBFWAfterChange();return ok;}
static BOOL MYBFWSaveRanges(NSArray *ranges){BOOL ok=MYBFWRangesWrite(MYBFirewallFile(),ranges);if(ok)MYBFWAfterChange();return ok;}

// Message Firewall: its own file, its own switch, its own two lists (Senders, Keywords) -- shares only MYBPrivateCalls.h's proven phone-number
// normalizing with the Call Firewall above it, never its list or state. Every write republishes the live list immediately, the same no-reboot
// guarantee the Call Firewall already makes; imagent reads it fresh on every incoming text (Companions/MYBMessageFirewall).
static NSString *MYBMessageFirewallFile(void){return MYBMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.msgfirewall.plist");}
static void MYBMFAfterChange(void){MYBMFLPublish(MYBMessageFirewallFile());notify_post(MYB_MF_NOTIFY);}
static BOOL MYBMFSaveSwitch(BOOL on){BOOL ok=MYBMFSwitchWrite(MYBMessageFirewallFile(),on);if(ok)MYBMFAfterChange();return ok;}
static BOOL MYBMFSaveSender(NSString *key,NSString *display,BOOL on){BOOL ok=MYBMFSetSender(MYBMessageFirewallFile(),key,display,on,NSDate.date.timeIntervalSince1970);if(ok)MYBMFAfterChange();return ok;}
static BOOL MYBMFSaveKeyword(NSString *key,NSString *display,BOOL on){BOOL ok=MYBMFSetKeyword(MYBMessageFirewallFile(),key,display,on,NSDate.date.timeIntervalSince1970);if(ok)MYBMFAfterChange();return ok;}
static BOOL MYBMFSaveAllowed(NSString *key,NSString *display,BOOL on){BOOL ok=MYBMFSetAllowed(MYBMessageFirewallFile(),key,display,on,NSDate.date.timeIntervalSince1970);if(ok)MYBMFAfterChange();return ok;}
static NSString *MYBBlockLogFile(void){return MYBMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.blocklog.plist");}
static BOOL MYBMFSavePatternCategory(NSString *key,BOOL on){BOOL ok=MYBMFPatternCategoryWrite(MYBMessageFirewallFile(),key,on);if(ok)MYBMFAfterChange();return ok;}

// Four-way choice sheet (Mute / Decline / Hang up / Allow), reused for every action picker so the wording never drifts between them. allowChoice:
// Allow only makes sense for a number already on the list (it exempts that one number from every blanket rule) -- the blanket rules themselves
// never offer it, since "allow" with no number behind it is just "no rule", which turning the whole blanket rule off already means.
// removeTitle: nil for a blanket rule (there's nothing to delete, only to turn off). When set, the handler is the caller's own already-confirmed
// removal -- the confirm step itself lives at the call site, next to the copy that explains what removing *this* kind of entry actually undoes.
static void MYBFWChooseAction(UIViewController *host,NSString *heading,NSString *message,BOOL allowChoice,NSString *removeTitle,void(^set)(NSString *),void(^remove)(void)){
 NSMutableArray *actions=[NSMutableArray arrayWithObjects:
  [NSDictionary dictionaryWithObjectsAndKeys:@"Mute",@"title",@"Silences the ringer. The caller keeps ringing.",@"detail",@"primary",@"style",^{set(MYB_PC_ACTION_MUTE);},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Decline",@"title",@"Declines the moment it rings.",@"detail",@"secondary",@"style",^{set(MYB_PC_ACTION_DECLINE);},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Hang up",@"title",@"Picks up and hangs up at once.",@"detail",@"secondary",@"style",^{set(MYB_PC_ACTION_HANGUP);},@"handler",nil],nil];
 if(allowChoice)[actions addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Allow",@"title",@"Rings normally, exempt from every rule below.",@"detail",@"secondary",@"style",^{set(MYB_FW_ACTION_ALLOW);},@"handler",nil]];
 if(removeTitle.length)[actions addObject:[NSDictionary dictionaryWithObjectsAndKeys:removeTitle,@"title",@"destructive",@"style",remove,@"handler",nil]];
 [actions addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Cancel",@"title",@"cancel",@"style",nil]];
 MYBShieldChoice(host,heading,message,[NSArray array],@"shield.lefthalf.filled",1,actions);
}

@implementation MYBRecentPicker
- (void)viewDidLoad{
 [super viewDidLoad];self.title=@"Recent Calls";
 self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(close)];
}
- (void)close{[self dismissViewControllerAnimated:YES completion:nil];}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{(void)t;(void)s;return (NSInteger)self.calls.count;}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 (void)t;UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
 NSDictionary *c=self.calls[(NSUInteger)p.row];NSString *name=c[@"name"],*number=c[@"number"];
 NSString *when=[NSDateFormatter localizedStringFromDate:[NSDate dateWithTimeIntervalSince1970:[c[@"time"] doubleValue]] dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle];
 cell.textLabel.text=name.length?name:number;cell.detailTextLabel.text=name.length?[NSString stringWithFormat:@"%@ · %@",number,when]:when;
 cell.imageView.image=[UIImage systemImageNamed:@"phone.fill"];
 return cell;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 (void)t;NSDictionary *c=self.calls[(NSUInteger)p.row];void (^picked)(NSDictionary *)=self.picked;
 [self dismissViewControllerAnimated:YES completion:^{if(picked)picked(c);}];
}
@end
BOOL MYBShowRecentPicker(UIViewController *host,NSArray *hidden,void (^picked)(NSDictionary *call)){
 NSString *region=[NSLocale.currentLocale objectForKey:NSLocaleCountryCode];
 NSMutableArray *calls=[NSMutableArray array];
 for(id c in MYBNMPhoneArray(MYB_NM_RECENTS)){
  if(![c isKindOfClass:NSDictionary.class]||![c[@"number"] isKindOfClass:NSString.class])continue;
  NSString *key=MYBPCKey(c[@"number"],region);
  if(key&&!MYBPCEntryForKeyLoose(hidden,key))[calls addObject:c];
 }
 if(!calls.count)return NO;
 MYBRecentPicker *list=[MYBRecentPicker new];list.calls=calls;list.picked=picked;
 [host presentViewController:[[UINavigationController alloc] initWithRootViewController:list] animated:YES completion:nil];
 return YES;
}

@interface MYBFWContactDelegate : NSObject <CNContactPickerDelegate>
@property(nonatomic,copy) void (^done)(NSArray<NSDictionary *> *numbers);
@end
@implementation MYBFWContactDelegate
- (void)contactPicker:(CNContactPickerViewController *)picker didSelectContactProperty:(CNContactProperty *)property{
 (void)picker;id value=property.value;
 NSString *name=[CNContactFormatter stringFromContact:property.contact style:CNContactFormatterStyleFullName]?:@"";
 if(self.done)self.done([value isKindOfClass:CNPhoneNumber.class]?[NSArray arrayWithObject:[NSDictionary dictionaryWithObjectsAndKeys:[(CNPhoneNumber *)value stringValue],@"number",name,@"name",nil]]:[NSArray array]);
}
@end

// ---- Numbers (its own page, same shape as App Lock's Locked Apps picker) --------------------------------------------------------------------
@interface MYBFWNumbersController : MYBMenuBase @property(nonatomic) BOOL movePrompted; @property(nonatomic,strong) MYBFWContactDelegate *pickerDelegate; @end
@implementation MYBFWNumbersController
- (NSString *)heroTitle{return @"Numbers";}
- (NSString *)heroDetail{return @"Mute silences the ringer, Decline rejects at once, Hang up answers and ends immediately. Allow always rings through.";}
- (void)viewDidLoad{
 [super viewDidLoad];
 UIButton *plus=[UIButton buttonWithType:UIButtonTypeSystem];
 [plus setImage:[UIImage systemImageNamed:@"plus" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
 plus.tintColor=MYBAccent();plus.frame=CGRectMake(0,0,44,44);[plus addTarget:self action:@selector(addNumber) forControlEvents:UIControlEventTouchUpInside];
 plus.accessibilityLabel=@"Add a number";self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithCustomView:plus];
}
- (void)rebuildMenu{
 self.title=@"Numbers";
 NSArray *entries=MYBFWEntries(MYBFirewallFile());
 NSMutableArray *rows=[NSMutableArray array];
 for(NSDictionary *entry in entries){
  NSString *key=[entry objectForKey:@"k"];
  [rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:
   MYBPCLabelWithNumber(entry,MYBPCContactName(key),MYBFWRegionNow()),@"title",
   MYBFWActionName([entry objectForKey:@"a"]),@"value",@"phone.fill",@"icon",key,@"fwKey",@"edit",@"action",nil]];
 }
 if(!rows.count)[rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"No numbers yet",@"title",@"Tap + to add one",@"detail",@"phone.badge.plus",@"icon",nil]];
 self.menuSections=[NSArray arrayWithObject:[NSDictionary dictionaryWithObjectsAndKeys:@"",@"title",rows,@"rows",
  @"Only ordinary phone calls from these exact numbers are affected, never emergency calls, FaceTime or other apps. A caller ID match is a rule match, not proof of who is calling.",@"footer",nil]];
 [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=[[self.menuSections[(NSUInteger)p.section] objectForKey:@"rows"] objectAtIndex:(NSUInteger)p.row];
 if([row objectForKey:@"fwKey"]){[t deselectRowAtIndexPath:p animated:YES];[self chooseActionForKey:[row objectForKey:@"fwKey"]];return;}
 [super tableView:t didSelectRowAtIndexPath:p];
}
- (void)chooseActionForKey:(NSString *)key{
 NSDictionary *entry=MYBFWEntryForKey(MYBFirewallFile(),key);if(!entry)return;
 NSString *shown=MYBPCLabel(entry,MYBPCContactName(key),MYBFWRegionNow()),*stored=[entry objectForKey:@"d"]?:shown;
 __weak typeof(self) weak=self;
 MYBFWChooseAction(self,shown,@"What should happen when this number calls?",YES,@"Remove from Call Firewall",
  ^(NSString *action){if(!MYBFWSaveEntry(key,stored,action,YES))MYBComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];},
  ^{MYBConfirmWithButton(weak,@"Remove this number?",@"Its calls go through normally again. No call record is deleted or changed.",@"Remove",^{
    if(!MYBFWSaveEntry(key,stored,[entry objectForKey:@"a"],NO))MYBComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];});});
}
// Saying that a number is private gives a private thing away, so the phone's owner is checked first.
- (void)offerMove:(NSDictionary *)entry name:(NSString *)name{
 __weak typeof(self) weak=self;
 void (^ask)(void)=^{
  MYBShieldChoice(weak,@"Already in Private Calls",@"A number can only be in one place. Move it to MYXX Shield?",@[],@"arrow.left.arrow.right",1,@[
   @{@"title":@"Move to Shield",@"style":@"primary",@"handler":^{
     NSString *file=MYBPrivPrefsFile(),*key=entry[@"k"];
     if(!MYBPCStoreSet(file,key,entry[@"d"],entry[@"a"],NO,NSDate.date.timeIntervalSince1970,NULL)){MYBComplete(weak,NO,@"Couldn’t move",@"Nothing was changed.");return;}
     notify_post(MYB_PRIV_NOTIFY);MYBCSLPublish(file);
     if(!MYBFWSaveEntry(key,name.length?name:entry[@"d"],entry[@"a"],YES))MYBComplete(weak,NO,@"Couldn’t save",@"Add the number again.");
     [weak rebuildMenu];}},
   @{@"title":@"Cancel",@"style":@"cancel"}]);
 };
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.6*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  LAContext *context=[LAContext new];
  if(![context canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:NULL]){ask();return;}
  [context evaluatePolicy:LAPolicyDeviceOwnerAuthentication localizedReason:@"Confirm it’s you to change this number" reply:^(BOOL ok,NSError *e){
   (void)e;if(ok)dispatch_async(dispatch_get_main_queue(),ask);}];
 });
}
- (BOOL)addRaw:(NSString *)raw name:(NSString *)name quiet:(BOOL)quiet{
 if(MYBPCIsProtectedNumber(raw)){if(!quiet)MYBComplete(self,NO,@"Not allowed",@"Emergency numbers can’t be added.");return NO;}
 NSString *key=MYBPCKey(raw,MYBFWRegionNow());
 if(!key){if(!quiet)MYBComplete(self,NO,@"Not a phone number",@"Type the number the way it shows when they call. A country code is not needed.");return NO;}
 NSString *action=MYB_PC_ACTION_DECLINE;NSDictionary *existing=MYBPCEntryForKeyLoose(MYBFWEntries(MYBFirewallFile()),key);
 if(existing){key=[existing objectForKey:@"k"];action=[existing objectForKey:@"a"];}
 NSDictionary *other=existing?nil:MYBNMEntry(MYBPrivPrefsFile(),key);
 if(other){self.movePrompted=YES;[self offerMove:other name:MYBPCNameOnly(name)];return NO;}
 NSString *label=MYBPCNameOnly(name)?:MYBPCContactName(key)?:MYBPCFormat(key,MYBFWRegionNow());
 if(!MYBFWSaveEntry(key,label,action,YES)){if(!quiet)MYBComplete(self,NO,@"Couldn’t save",@"Nothing was changed.");return NO;}
 return YES;
}
- (void)addNumber{
 __weak typeof(self) weak=self;
 MYBShieldChoice(self,@"Add a Number",nil,[NSArray array],@"phone.badge.plus",1,[NSArray arrayWithObjects:
  [NSDictionary dictionaryWithObjectsAndKeys:@"Type a Number",@"title",@"primary",@"style",^{[weak askNumber];},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Choose from Contacts",@"title",@"secondary",@"style",^{[weak pickContacts];},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Choose from Recent Calls",@"title",@"secondary",@"style",^{[weak pickRecent];},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Cancel",@"title",@"cancel",@"style",nil],nil]);
}
- (void)pickRecent{
 __weak typeof(self) weak=self;
 NSArray *hidden=[MYBFWEntries(MYBFirewallFile()) arrayByAddingObjectsFromArray:MYBPCEffective(MYBPCStoreLog(MYBPrivPrefsFile()),nil)];
 if(!MYBShowRecentPicker(self,hidden,^(NSDictionary *c){[weak addRaw:c[@"number"] name:c[@"name"] quiet:NO];weak.movePrompted=NO;[weak rebuildMenu];}))
  MYBComplete(self,NO,@"No recent calls to add",@"Open the Phone app’s Recents once, then try again.");
}
- (void)askNumber{
 UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Add a Number" message:@"Type it the way it shows when they call. A country code is not needed." preferredStyle:UIAlertControllerStyleAlert];
 [alert addTextFieldWithConfigurationHandler:^(UITextField *field){field.keyboardType=UIKeyboardTypePhonePad;field.placeholder=@"Phone number";field.autocorrectionType=UITextAutocorrectionTypeNo;}];
 [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
 __weak UIAlertController *weak=alert;__weak typeof(self) weakSelf=self;
 [alert addAction:[UIAlertAction actionWithTitle:@"Add" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){(void)a;
  [weakSelf addRaw:weak.textFields.firstObject.text name:nil quiet:NO];[weakSelf rebuildMenu];}]];
 [self presentViewController:alert animated:YES completion:nil];
}
- (void)pickContacts{
 CNContactPickerViewController *picker=[CNContactPickerViewController new];
 picker.displayedPropertyKeys=[NSArray arrayWithObject:CNContactPhoneNumbersKey];
 self.pickerDelegate=[MYBFWContactDelegate new];
 __weak typeof(self) weak=self;
 self.pickerDelegate.done=^(NSArray<NSDictionary *> *numbers){
  NSInteger added=0,refused=0;for(NSDictionary *n in numbers){if([weak addRaw:[n objectForKey:@"number"] name:[n objectForKey:@"name"] quiet:YES])added++;else refused++;}
  [weak rebuildMenu];
  if(weak.movePrompted){weak.movePrompted=NO;return;}
  if(added||refused)MYBComplete(weak,added>0,added?@"Added":@"Not added",[NSString stringWithFormat:@"%ld number%@ added.%@",(long)added,added==1?@"":@"s",refused?[NSString stringWithFormat:@" %ld could not be read as a phone number.",(long)refused]:@""]);
 };
 picker.delegate=self.pickerDelegate;
 [self presentViewController:picker animated:YES completion:nil];
}
@end

// ---- Number Ranges (its own page) -----------------------------------------------------------------------------------------------------------
@interface MYBFWRangesController : MYBMenuBase @end
@implementation MYBFWRangesController
- (NSString *)heroTitle{return @"Number Ranges";}
- (NSString *)heroDetail{return @"Block a whole country code or a premium-rate block at once. The most specific range you add always wins over a broader one.";}
- (void)viewDidLoad{
 [super viewDidLoad];
 UIButton *plus=[UIButton buttonWithType:UIButtonTypeSystem];
 [plus setImage:[UIImage systemImageNamed:@"plus" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
 plus.tintColor=MYBAccent();plus.frame=CGRectMake(0,0,44,44);[plus addTarget:self action:@selector(askRange) forControlEvents:UIControlEventTouchUpInside];
 plus.accessibilityLabel=@"Add a range";self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithCustomView:plus];
}
- (void)rebuildMenu{
 self.title=@"Number Ranges";
 NSArray *ranges=[MYBFWSettings() objectForKey:MYB_FW_KEY_RANGES];
 NSMutableArray *rows=[NSMutableArray array];
 for(NSDictionary *r in ranges)
  [rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:[r objectForKey:@"prefix"],@"title",MYBFWActionName([r objectForKey:@"a"]),@"value",@"number",@"icon",[r objectForKey:@"prefix"],@"fwRange",@"edit",@"action",nil]];
 if(!rows.count)[rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"No ranges yet",@"title",@"Tap + to add one, e.g. +234 or +1900",@"detail",@"number.square",@"icon",nil]];
 self.menuSections=[NSArray arrayWithObject:[NSDictionary dictionaryWithObjectsAndKeys:@"",@"title",rows,@"rows",nil]];
 [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=[[self.menuSections[(NSUInteger)p.section] objectForKey:@"rows"] objectAtIndex:(NSUInteger)p.row];
 if([row objectForKey:@"fwRange"]){[t deselectRowAtIndexPath:p animated:YES];[self chooseActionForRange:[row objectForKey:@"fwRange"]];return;}
 [super tableView:t didSelectRowAtIndexPath:p];
}
- (void)chooseActionForRange:(NSString *)prefix{
 NSArray *ranges=[MYBFWSettings() objectForKey:MYB_FW_KEY_RANGES];
 __weak typeof(self) weak=self;
 MYBFWChooseAction(self,prefix,@"Every number starting with this is handled this way.",NO,@"Remove This Range",
  ^(NSString *action){
   NSMutableArray *next=[NSMutableArray array];for(NSDictionary *r in ranges)if(![[r objectForKey:@"prefix"] isEqual:prefix])[next addObject:r];
   NSDictionary *updated=MYBFWValidRange(prefix,action);if(updated)[next addObject:updated];
   if(!MYBFWSaveRanges(next))MYBComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];},
  ^{MYBConfirmWithButton(weak,@"Remove this range?",@"Numbers in this range are no longer affected by it.",@"Remove",^{
    NSMutableArray *next=[NSMutableArray array];for(NSDictionary *r in ranges)if(![[r objectForKey:@"prefix"] isEqual:prefix])[next addObject:r];
    if(!MYBFWSaveRanges(next))MYBComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];});});
}
- (void)askRange{
 UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Add a Range" message:@"Every number starting with this is handled the way you choose next. For example +234 for a whole country, or +1900 for a premium-rate block." preferredStyle:UIAlertControllerStyleAlert];
 [alert addTextFieldWithConfigurationHandler:^(UITextField *field){field.keyboardType=UIKeyboardTypePhonePad;field.placeholder=@"+234";field.autocorrectionType=UITextAutocorrectionTypeNo;}];
 [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
 __weak UIAlertController *weak=alert;__weak typeof(self) weakSelf=self;
 [alert addAction:[UIAlertAction actionWithTitle:@"Next" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){(void)a;
  NSString *norm=MYBFWNormalizedPrefix(weak.textFields.firstObject.text);
  if(!norm||norm.length<2){MYBComplete(weakSelf,NO,@"Not a usable prefix",@"Type at least a country code, such as +234.");return;}
  [weakSelf chooseActionForRange:norm];
 }]];
 [self presentViewController:alert animated:YES completion:nil];
}
@end

// ---- Blocked Senders (its own page, same shape as Numbers above) ----------------------------------------------------------------------------
@interface MYBMFSendersController : MYBMenuBase @property(nonatomic,strong) MYBFWContactDelegate *pickerDelegate; @end
@implementation MYBMFSendersController
- (NSString *)heroTitle{return @"Blocked Senders";}
- (NSString *)heroDetail{return @"A phone number or an iMessage/email handle. Texts from an exact match never arrive -- no notification, no badge, nothing to see later.";}
- (void)viewDidLoad{
 [super viewDidLoad];
 UIButton *plus=[UIButton buttonWithType:UIButtonTypeSystem];
 [plus setImage:[UIImage systemImageNamed:@"plus" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
 plus.tintColor=MYBAccent();plus.frame=CGRectMake(0,0,44,44);[plus addTarget:self action:@selector(addSender) forControlEvents:UIControlEventTouchUpInside];
 plus.accessibilityLabel=@"Add a blocked sender";self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithCustomView:plus];
}
- (void)rebuildMenu{
 self.title=@"Blocked Senders";
 NSArray *entries=MYBMFEffective(MYBMessageFirewallFile(),MYB_MF_KEY_SENDERS);
 NSMutableArray *rows=[NSMutableArray array];
 for(NSDictionary *entry in entries){
  NSString *key=[entry objectForKey:@"k"];
  NSString *shown=[key hasPrefix:@"h:"]?([entry objectForKey:@"d"] ?: MYBMFDisplaySender(key,MYBFWRegionNow())):MYBPCLabelWithNumber(entry,MYBPCContactName(key),MYBFWRegionNow());
  [rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:shown,@"title",@"Blocked",@"value",[key hasPrefix:@"h:"]?@"at":@"phone.fill",@"icon",key,@"mfKey",@"edit",@"action",nil]];
 }
 if(!rows.count)[rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"No senders yet",@"title",@"Tap + to add one",@"detail",@"message.badge.filled.fill",@"icon",nil]];
 self.menuSections=[NSArray arrayWithObject:[NSDictionary dictionaryWithObjectsAndKeys:@"",@"title",rows,@"rows",
  @"Only iMessage and SMS text content is affected, never phone calls, FaceTime or other apps.",@"footer",nil]];
 [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=[[self.menuSections[(NSUInteger)p.section] objectForKey:@"rows"] objectAtIndex:(NSUInteger)p.row];
 NSString *key=[row objectForKey:@"mfKey"];
 if(key.length){
  [t deselectRowAtIndexPath:p animated:YES];
  __weak typeof(self) weak=self;
  MYBConfirmWithButton(self,@"Remove this sender?",@"Their texts go through normally again.",@"Remove",^{
   if(!MYBMFSaveSender(key,[row objectForKey:@"title"],NO))MYBComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];});
  return;
 }
 [super tableView:t didSelectRowAtIndexPath:p];
}
- (BOOL)addRaw:(NSString *)raw name:(NSString *)name quiet:(BOOL)quiet{
 if(MYBPCIsProtectedNumber(raw)){if(!quiet)MYBComplete(self,NO,@"Not allowed",@"Emergency numbers can’t be added.");return NO;}
 NSString *key=MYBMFSenderKey(raw,MYBFWRegionNow());
 if(!key){if(!quiet)MYBComplete(self,NO,@"Not usable",@"Type a phone number, or an iMessage/email handle.");return NO;}
 NSString *label=MYBPCNameOnly(name)?:([key hasPrefix:@"h:"]?[raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]:(MYBPCContactName(key)?:MYBPCFormat(key,MYBFWRegionNow())));
 if(!MYBMFSaveSender(key,label,YES)){if(!quiet)MYBComplete(self,NO,@"Couldn’t save",@"Nothing was changed.");return NO;}
 return YES;
}
- (void)addSender{
 __weak typeof(self) weak=self;
 MYBShieldChoice(self,@"Block a Sender",nil,[NSArray array],@"message.badge.filled.fill",1,[NSArray arrayWithObjects:
  [NSDictionary dictionaryWithObjectsAndKeys:@"Type a Number or Handle",@"title",@"primary",@"style",^{[weak askSender];},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Choose from Contacts",@"title",@"secondary",@"style",^{[weak pickContacts];},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Cancel",@"title",@"cancel",@"style",nil],nil]);
}
- (void)askSender{
 UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Block a Sender" message:@"A phone number the way it shows when they text, or an iMessage/email handle." preferredStyle:UIAlertControllerStyleAlert];
 [alert addTextFieldWithConfigurationHandler:^(UITextField *field){field.placeholder=@"Number or handle";field.autocorrectionType=UITextAutocorrectionTypeNo;field.keyboardType=UIKeyboardTypeEmailAddress;}];
 [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
 __weak UIAlertController *weak=alert;__weak typeof(self) weakSelf=self;
 [alert addAction:[UIAlertAction actionWithTitle:@"Add" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){(void)a;
  [weakSelf addRaw:weak.textFields.firstObject.text name:nil quiet:NO];[weakSelf rebuildMenu];}]];
 [self presentViewController:alert animated:YES completion:nil];
}
- (void)pickContacts{
 CNContactPickerViewController *picker=[CNContactPickerViewController new];
 picker.displayedPropertyKeys=[NSArray arrayWithObject:CNContactPhoneNumbersKey];
 self.pickerDelegate=[MYBFWContactDelegate new];
 __weak typeof(self) weak=self;
 self.pickerDelegate.done=^(NSArray<NSDictionary *> *numbers){
  NSInteger added=0,refused=0;for(NSDictionary *n in numbers){if([weak addRaw:[n objectForKey:@"number"] name:[n objectForKey:@"name"] quiet:YES])added++;else refused++;}
  [weak rebuildMenu];
  if(added||refused)MYBComplete(weak,added>0,added?@"Added":@"Not added",[NSString stringWithFormat:@"%ld number%@ added.%@",(long)added,added==1?@"":@"s",refused?[NSString stringWithFormat:@" %ld could not be read as a phone number.",(long)refused]:@""]);
 };
 picker.delegate=self.pickerDelegate;
 [self presentViewController:picker animated:YES completion:nil];
}
@end

// ---- Keyword Auto-Delete (its own page) ------------------------------------------------------------------------------------------------------
@interface MYBMFKeywordsController : MYBMenuBase @end
@implementation MYBMFKeywordsController
- (NSString *)heroTitle{return @"Keyword Auto-Delete";}
- (NSString *)heroDetail{return @"A text whose message body contains any word or phrase below never arrives, from anyone. Not case-sensitive, and matches anywhere in the message.";}
- (void)viewDidLoad{
 [super viewDidLoad];
 UIButton *plus=[UIButton buttonWithType:UIButtonTypeSystem];
 [plus setImage:[UIImage systemImageNamed:@"plus" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
 plus.tintColor=MYBAccent();plus.frame=CGRectMake(0,0,44,44);[plus addTarget:self action:@selector(askKeyword) forControlEvents:UIControlEventTouchUpInside];
 plus.accessibilityLabel=@"Add a keyword";self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithCustomView:plus];
}
- (void)rebuildMenu{
 self.title=@"Keyword Auto-Delete";
 NSArray *entries=MYBMFEffective(MYBMessageFirewallFile(),MYB_MF_KEY_KEYWORDS);
 NSMutableArray *rows=[NSMutableArray array];
 for(NSDictionary *entry in entries){
  NSString *key=[entry objectForKey:@"k"];
  [rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:[entry objectForKey:@"d"] ?: key,@"title",@"text.badge.xmark",@"icon",key,@"mfKeyword",@"edit",@"action",nil]];
 }
 if(!rows.count)[rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"No keywords yet",@"title",@"Tap + to add one",@"detail",@"text.badge.plus",@"icon",nil]];
 self.menuSections=[NSArray arrayWithObject:[NSDictionary dictionaryWithObjectsAndKeys:@"",@"title",rows,@"rows",
  @"Checked against the plain text of the message only, never the sender. Up to 200 keywords.",@"footer",nil]];
 [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=[[self.menuSections[(NSUInteger)p.section] objectForKey:@"rows"] objectAtIndex:(NSUInteger)p.row];
 NSString *key=[row objectForKey:@"mfKeyword"];
 if(key.length){
  [t deselectRowAtIndexPath:p animated:YES];
  __weak typeof(self) weak=self;
  MYBConfirmWithButton(self,@"Remove this keyword?",@"Messages containing it will start arriving normally again.",@"Remove",^{
   if(!MYBMFSaveKeyword(key,[row objectForKey:@"title"],NO))MYBComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];});
  return;
 }
 [super tableView:t didSelectRowAtIndexPath:p];
}
- (void)askKeyword{
 if(MYBMFEffective(MYBMessageFirewallFile(),MYB_MF_KEY_KEYWORDS).count>=MYB_MF_MAX_KEYWORDS){MYBComplete(self,NO,@"Limit reached",@"Remove one before adding another.");return;}
 UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Add a Keyword" message:@"A word or short phrase. Any text that contains it, anywhere, is deleted before it arrives." preferredStyle:UIAlertControllerStyleAlert];
 [alert addTextFieldWithConfigurationHandler:^(UITextField *field){field.placeholder=@"Word or phrase";field.autocorrectionType=UITextAutocorrectionTypeNo;}];
 [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
 __weak UIAlertController *weak=alert;__weak typeof(self) weakSelf=self;
 [alert addAction:[UIAlertAction actionWithTitle:@"Add" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){(void)a;
  NSString *raw=weak.textFields.firstObject.text;
  NSString *key=MYBMFKeywordKey(raw);
  if(!key){MYBComplete(weakSelf,NO,@"Not usable",@"Type at least one word.");return;}
  if(!MYBMFSaveKeyword(key,[raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet],YES))MYBComplete(weakSelf,NO,@"Couldn’t save",@"Nothing was changed.");
  [weakSelf rebuildMenu];
 }]];
 [self presentViewController:alert animated:YES completion:nil];
}
@end

// ---- Known Scam Patterns (its own page) -- Mikey's own 55-rule bundled scam detector, three switches, one per category -------------------------
@interface MYBMFPatternsController : MYBMenuBase @end
@implementation MYBMFPatternsController
- (NSString *)heroTitle{return @"Known Scam Patterns";}
- (NSString *)heroDetail{return @"A 55-rule scam detector covering phishing, fake bank/delivery alerts, and gift-card and crypto scams in English, Spanish and more. Scam messages are blocked by default; order confirmations and marketing texts are left alone unless you turn them on.";}
- (BOOL)flag:(NSString *)key defaultValue:(BOOL)def{return MYBMFPatternCategoryOn(MYBMessageFirewallFile(),key,def);}
- (void)rebuildMenu{
 self.title=@"Known Scam Patterns";
 NSArray *rows=[NSArray arrayWithObjects:
  [NSDictionary dictionaryWithObjectsAndKeys:@"Scam Messages",@"title",@"Phishing, fake bank/Apple/USPS alerts, gift-card and crypto scams",@"detail",@"exclamationmark.shield.fill",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MYBToneRose],@"tone",MYB_MF_KEY_PATTERNS_JUNK,@"switch",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Order & Shipping Confirmations",@"title",@"Off by default, so a real order or statement text is never deleted",@"detail",@"shippingbox.fill",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MYBToneBlue],@"tone",MYB_MF_KEY_PATTERNS_TRANSACTION,@"switch",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Promotional Texts",@"title",@"Opt-in marketing with “reply STOP” language",@"detail",@"tag.fill",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MYBToneViolet],@"tone",MYB_MF_KEY_PATTERNS_PROMOTION,@"switch",nil],nil];
 self.menuSections=[NSArray arrayWithObject:[NSDictionary dictionaryWithObjectsAndKeys:@"",@"title",rows,@"rows",
  @"Checked against the plain text of the message only, never the sender. A match is deleted before it arrives -- no notification, no badge.",@"footer",nil]];
 [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=[[self.menuSections[(NSUInteger)p.section] objectForKey:@"rows"] objectAtIndex:(NSUInteger)p.row];
 NSString *key=[row objectForKey:@"switch"];
 MYBPrismCell *cell=[self cardForEntry:row table:t];
 if(key.length){
  BOOL def=[key isEqualToString:MYB_MF_KEY_PATTERNS_JUNK];
  MYBPrismSwitch *toggle=[MYBPrismSwitch new];toggle.key=key;toggle.onTintColor=MYBAccent();toggle.on=[self flag:key defaultValue:def];
  [toggle addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
  cell.mybAccessoryView=toggle;cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];
 }
 return cell;
}
- (void)toggled:(MYBPrismSwitch *)toggle{
 if(!MYBMFSavePatternCategory(toggle.key,toggle.on)){
  [toggle setOn:!toggle.on animated:YES];MYBComplete(self,NO,@"Couldn’t save",@"Your previous setting is kept.");return;
 }
 [self rebuildMenu];
}
@end

// ---- Allowed Senders (its own page): a sender here is never blocked by any rule, whatever their texts say --------------------------------------
@interface MYBMFAllowedController : MYBMFSendersController @end
@implementation MYBMFAllowedController
- (NSString *)heroTitle{return @"Allowed Senders";}
- (NSString *)heroDetail{return @"Texts from these senders always arrive, even if a keyword or scam pattern would have blocked them. Add someone here when a good message was caught by mistake.";}
- (void)rebuildMenu{
 self.title=@"Allowed Senders";
 NSArray *entries=MYBMFEffective(MYBMessageFirewallFile(),MYB_MF_KEY_ALLOWED);
 NSMutableArray *rows=[NSMutableArray array];
 for(NSDictionary *entry in entries){
  NSString *key=[entry objectForKey:@"k"];
  NSString *shown=[key hasPrefix:@"h:"]?([entry objectForKey:@"d"] ?: MYBMFDisplaySender(key,MYBFWRegionNow())):MYBPCLabelWithNumber(entry,MYBPCContactName(key),MYBFWRegionNow());
  [rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:shown,@"title",@"Allowed",@"value",@"checkmark.circle.fill",@"icon",key,@"mfKey",@"edit",@"action",nil]];
 }
 if(!rows.count)[rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"No allowed senders yet",@"title",@"Tap + to add one, or tap Allow on a message in Blocked Texts",@"detail",@"person.crop.circle.badge.checkmark",@"icon",nil]];
 self.menuSections=[NSArray arrayWithObject:[NSDictionary dictionaryWithObjectsAndKeys:@"",@"title",rows,@"rows",
  @"An allowed sender is checked before every other rule. Only iMessage and SMS text content is affected.",@"footer",nil]];
 [self.tableView reloadData];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=[[self.menuSections[(NSUInteger)p.section] objectForKey:@"rows"] objectAtIndex:(NSUInteger)p.row];
 NSString *key=[row objectForKey:@"mfKey"];
 if(key.length){
  [t deselectRowAtIndexPath:p animated:YES];
  __weak typeof(self) weak=self;
  MYBConfirmWithButton(self,@"Stop allowing this sender?",@"Their texts are checked against your rules again, like everyone else's.",@"Remove",^{
   if(!MYBMFSaveAllowed(key,[row objectForKey:@"title"],NO))MYBComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];});
  return;
 }
 [t deselectRowAtIndexPath:p animated:YES];
}
- (BOOL)addRaw:(NSString *)raw name:(NSString *)name quiet:(BOOL)quiet{
 NSString *key=MYBMFSenderKey(raw,MYBFWRegionNow());
 if(!key){if(!quiet)MYBComplete(self,NO,@"Not usable",@"Type a phone number, or an iMessage/email handle.");return NO;}
 NSString *label=MYBPCNameOnly(name)?:([key hasPrefix:@"h:"]?[raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]:(MYBPCContactName(key)?:MYBPCFormat(key,MYBFWRegionNow())));
 if(!MYBMFSaveAllowed(key,label,YES)){if(!quiet)MYBComplete(self,NO,@"Couldn’t save",@"Nothing was changed.");return NO;}
 return YES;
}
- (void)addSender{
 __weak typeof(self) weak=self;
 MYBShieldChoice(self,@"Allow a Sender",nil,[NSArray array],@"person.crop.circle.badge.checkmark",1,[NSArray arrayWithObjects:
  [NSDictionary dictionaryWithObjectsAndKeys:@"Type a Number or Handle",@"title",@"primary",@"style",^{[weak askSender];},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Choose from Contacts",@"title",@"secondary",@"style",^{[weak pickContacts];},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Cancel",@"title",@"cancel",@"style",nil],nil]);
}
- (void)askSender{
 UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Allow a Sender" message:@"A phone number the way it shows when they text, or an iMessage/email handle." preferredStyle:UIAlertControllerStyleAlert];
 [alert addTextFieldWithConfigurationHandler:^(UITextField *field){field.placeholder=@"Number or handle";field.autocorrectionType=UITextAutocorrectionTypeNo;field.keyboardType=UIKeyboardTypeEmailAddress;}];
 [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
 __weak UIAlertController *weak=alert;__weak typeof(self) weakSelf=self;
 [alert addAction:[UIAlertAction actionWithTitle:@"Allow" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){(void)a;
  [weakSelf addRaw:weak.textFields.firstObject.text name:nil quiet:NO];[weakSelf rebuildMenu];}]];
 [self presentViewController:alert animated:YES completion:nil];
}
@end

// ---- Blocked Calls / Blocked Texts: what was actually stopped, newest first, searchable, one tap to allow or block ----------------------------
// The two hooks keep this log in their own processes (Shared/MYBBlockLog.h); this screen only reads it. Everything stays on the phone.
static NSString *MYBBLWhoText(NSDictionary *entry,BOOL call){
 NSString *raw=[entry objectForKey:@"w"];
 if(![raw isKindOfClass:NSString.class]||!raw.length)return call?@"No caller ID":@"Unknown sender";
 NSString *region=MYBFWRegionNow();
 NSString *key=call?MYBPCKey(raw,region):MYBMFSenderKey(raw,region);
 if(key.length&&![key hasPrefix:@"h:"]){NSString *name=MYBPCContactName(key);return name.length?name:MYBPCFormat(key,region);}
 return raw;
}
@interface MYBBlockedLogController : MYBTileListBase <UISearchResultsUpdating>
@property(nonatomic,strong) UISearchController *search;
@property(nonatomic,strong) NSTimer *timer;
- (BOOL)isCalls;
@end
@implementation MYBBlockedLogController
- (BOOL)isCalls{return NO;}
- (NSString *)heroTitle{return self.isCalls?@"Blocked Calls":@"Blocked Texts";}
- (NSString *)heroDetail{return self.isCalls?@"Every call your rules stopped, newest first. Tap one to always allow or block that number. Kept on this phone only.":@"Every text your rules stopped, newest first, with who sent it and why. Tap one to always allow that sender. Kept on this phone only.";}
- (NSString *)heroSymbol{return self.isCalls?@"phone.down.fill":@"message.badge.filled.fill";}
- (MYBTone)heroTone{return self.isCalls?MYBToneRose:MYBToneBlue;}
- (NSArray<NSString *> *)segmentTitles{return @[@"Today",@"7 Days",@"All"];}
- (NSArray<NSDictionary *> *)tileSpecs{
 return @[
  @{@"label":@"Blocked",@"tone":@(self.isCalls?MYBToneRose:MYBToneBlue),@"symbol":self.isCalls?@"phone.down.fill":@"message.badge.filled.fill"},
  @{@"label":self.isCalls?@"Numbers":@"Senders",@"tone":@(MYBToneViolet),@"symbol":@"person.2.fill"},
  @{@"label":@"Repeats",@"tone":@(MYBToneGreen),@"symbol":@"arrow.triangle.2.circlepath"},
 ];
}
- (NSArray *)entriesInRange{
 NSArray *all=MYBBLVisible(self.isCalls,MYBBlockLogFile());
 NSInteger range=self.segment?self.segment.selectedSegmentIndex:0;
 double cutoff=0;
 if(range==0)cutoff=[NSCalendar.currentCalendar startOfDayForDate:NSDate.date].timeIntervalSince1970;
 else if(range==1)cutoff=NSDate.date.timeIntervalSince1970-7*86400.0;
 if(cutoff<=0)return all;
 NSMutableArray *out=[NSMutableArray array];
 for(NSDictionary *e in all)if([[e objectForKey:@"t"] doubleValue]>=cutoff)[out addObject:e];
 return out;
}
- (NSArray<NSString *> *)tileValueTexts{
 NSArray *list=self.entriesInRange;
 NSMutableSet *who=[NSMutableSet set];NSInteger repeats=0;
 for(NSDictionary *e in list){[who addObject:[e objectForKey:@"w"]?:@""];NSInteger n=[[e objectForKey:@"n"] integerValue];if(n>1)repeats+=n-1;}
 return @[[NSString stringWithFormat:@"%lu",(unsigned long)list.count],[NSString stringWithFormat:@"%lu",(unsigned long)who.count],[NSString stringWithFormat:@"%ld",(long)repeats]];
}
- (void)segmentChanged{[self rebuildMenu];[self updateTiles];}
- (NSString *)query{return [[self.search.searchBar.text?:@"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];}
- (void)viewDidLoad{
 [super viewDidLoad];
 self.search=[[UISearchController alloc] initWithSearchResultsController:nil];self.search.searchResultsUpdater=self;self.search.obscuresBackgroundDuringPresentation=NO;
 self.search.searchBar.placeholder=self.isCalls?@"Search numbers":@"Search senders and messages";
 self.search.searchBar.autocapitalizationType=UITextAutocapitalizationTypeNone;self.search.searchBar.autocorrectionType=UITextAutocorrectionTypeNo;
 self.navigationItem.searchController=self.search;self.navigationItem.hidesSearchBarWhenScrolling=NO;self.definesPresentationContext=YES;
 UIButton *clear=[UIButton buttonWithType:UIButtonTypeSystem];
 [clear setImage:[UIImage systemImageNamed:@"trash" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
 clear.tintColor=MYBAccent();clear.frame=CGRectMake(0,0,44,44);[clear addTarget:self action:@selector(askClear) forControlEvents:UIControlEventTouchUpInside];
 clear.accessibilityLabel=@"Clear the log";self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithCustomView:clear];
}
- (void)updateSearchResultsForSearchController:(UISearchController *)search{(void)search;[self rebuildMenu];}
- (void)viewWillAppear:(BOOL)animated{
 [super viewWillAppear:animated];[self rebuildMenu];[self updateTiles];
 __weak typeof(self) weak=self;[self.timer invalidate];
 self.timer=[NSTimer scheduledTimerWithTimeInterval:4 repeats:YES block:^(NSTimer *t){typeof(self) me=weak;if(!me){[t invalidate];return;}if(!me.search.isActive&&!me.presentedViewController){[me rebuildMenu];[me updateTiles];}}];
}
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];[self.timer invalidate];self.timer=nil;}
- (void)askClear{
 __weak typeof(self) weak=self;
 MYBConfirmWithButton(self,self.isCalls?@"Clear the call log?":@"Clear the text log?",@"This only clears this list. Your rules, allowed senders and the all-time count are not changed.",@"Clear",^{
  if(!MYBBLClear(weak.isCalls,MYBBlockLogFile()))MYBComplete(weak,NO,@"Couldn’t clear",@"Nothing was changed.");
  [weak rebuildMenu];[weak updateTiles];});
}
- (NSString *)dayTitle:(double)wall{
 NSDate *date=[NSDate dateWithTimeIntervalSince1970:wall];NSCalendar *cal=NSCalendar.currentCalendar;
 if([cal isDateInToday:date])return @"TODAY";if([cal isDateInYesterday:date])return @"YESTERDAY";
 NSDateFormatter *f=[NSDateFormatter new];f.dateFormat=@"EEEE d MMMM";return [f stringFromDate:date].uppercaseString;
}
- (NSString *)flat:(NSString *)text limit:(NSUInteger)limit{
 NSString *one=[[text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet] componentsJoinedByString:@" "];
 return one.length>limit?[[one substringToIndex:limit] stringByAppendingString:@"..."]:one;
}
- (MYBTone)toneForEntry:(NSDictionary *)e{
 NSString *r=[e objectForKey:@"r"];
 if([r isEqual:@"keyword"])return MYBToneBlue;
 if([r isEqual:@"pattern"]||[r isEqual:@"junk"]||[r isEqual:@"link"]||[r isEqual:@"reported"])return MYBToneViolet;
 return MYBToneRose;
}
- (BOOL)entry:(NSDictionary *)e matches:(NSString *)q{
 if(!q.length)return YES;
 NSString *hay=[[NSString stringWithFormat:@"%@ %@ %@ %@ %@",MYBBLWhoText(e,self.isCalls),[e objectForKey:@"w"]?:@"",[e objectForKey:@"b"]?:@"",MYBBLReasonText(e),self.isCalls?MYBBLActionText([e objectForKey:@"a"]):@""] lowercaseString];
 return [hay containsString:q];
}
- (void)rebuildMenu{
 self.title=self.heroTitle;
 NSString *q=self.query;BOOL call=self.isCalls;
 NSMutableArray *sections=[NSMutableArray array];NSMutableArray *rows=nil;NSString *lastDay=nil;NSInteger count=0;
 for(NSDictionary *e in self.entriesInRange){
  if(![self entry:e matches:q])continue;
  NSString *day=[self dayTitle:[[e objectForKey:@"t"] doubleValue]];
  if(!lastDay||![day isEqual:lastDay]){rows=[NSMutableArray array];[sections addObject:[NSDictionary dictionaryWithObjectsAndKeys:day,@"title",rows,@"rows",nil]];lastDay=day;}
  NSInteger n=[[e objectForKey:@"n"] integerValue];
  NSString *clock=MYBTileClock([[e objectForKey:@"t"] doubleValue]);
  NSString *body=[e objectForKey:@"b"];
  NSMutableArray *lines=[NSMutableArray array];
  if(!call)[lines addObject:body.length?[NSString stringWithFormat:@"“%@”",[self flat:body limit:110]]:@"Message text not saved"];
  [lines addObject:call?[NSString stringWithFormat:@"%@ · %@",MYBBLActionText([e objectForKey:@"a"]),MYBBLReasonText(e)]:MYBBLReasonText(e)];
  [rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:MYBBLWhoText(e,call),@"title",[lines componentsJoinedByString:@"\n"],@"detail",
   n>1?[NSString stringWithFormat:@"×%ld · %@",(long)n,clock]:clock,@"value",call?@"phone.down.fill":@"message.badge.filled.fill",@"icon",
   @YES,@"accent",[NSNumber numberWithInteger:[self toneForEntry:e]],@"tone",MYBBLEntryId(e),@"logId",nil]];
  count++;
 }
 if(!count){
  BOOL searching=q.length>0;
  NSString *title=searching?@"Nothing found":(call?@"No blocked calls":@"No blocked texts");
  NSString *detail=searching?@"Try a different name, number or word":@"Anything your rules stop will show up here";
  [sections addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"",@"title",[NSArray arrayWithObject:[NSDictionary dictionaryWithObjectsAndKeys:title,@"title",detail,@"detail",searching?@"magnifyingglass":@"checkmark.shield.fill",@"icon",nil]],@"rows",nil]];
 }
 self.menuSections=sections;
 [self.tableView reloadData];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=[[self.menuSections[(NSUInteger)p.section] objectForKey:@"rows"] objectAtIndex:(NSUInteger)p.row];
 NSString *logId=[row objectForKey:@"logId"];
 [t deselectRowAtIndexPath:p animated:YES];
 if(!logId.length)return;
 for(NSDictionary *e in self.entriesInRange)if([MYBBLEntryId(e) isEqual:logId]){[self offerActionsForEntry:e];return;}
}
- (void)offerActionsForEntry:(NSDictionary *)e{
 BOOL call=self.isCalls;__weak typeof(self) weak=self;
 NSString *who=MYBBLWhoText(e,call),*raw=[e objectForKey:@"w"],*body=[e objectForKey:@"b"],*logId=MYBBLEntryId(e);
 NSDateFormatter *f=[NSDateFormatter new];f.dateStyle=NSDateFormatterMediumStyle;f.timeStyle=NSDateFormatterShortStyle;
 NSMutableArray *facts=[NSMutableArray array];
 [facts addObject:@[call?@"Number":@"From",raw.length?who:(call?@"No caller ID":@"Unknown sender")]];
 [facts addObject:@[@"When",[f stringFromDate:[NSDate dateWithTimeIntervalSince1970:[[e objectForKey:@"t"] doubleValue]]]]];
 [facts addObject:@[@"Why",MYBBLReasonText(e)]];
 if(call)[facts addObject:@[@"Done",MYBBLActionText([e objectForKey:@"a"])]];
 else if(body.length)[facts addObject:@[@"Message",body]];
 NSInteger n=[[e objectForKey:@"n"] integerValue];if(n>1)[facts addObject:@[@"Seen",[NSString stringWithFormat:@"%ld times in a row",(long)n]]];
 NSString *region=MYBFWRegionNow();
 NSString *key=raw.length?(call?MYBPCKey(raw,region):MYBMFSenderKey(raw,region)):nil;
 NSMutableArray *actions=[NSMutableArray array];
 void(^remove)(void)=^{if(!MYBBLHide(call,MYBBlockLogFile(),logId))MYBComplete(weak,NO,@"Couldn’t remove",@"Nothing was changed.");[weak rebuildMenu];[weak updateTiles];};
 if(key.length&&call){
  [actions addObject:@{@"title":@"Always Allow This Number",@"style":@"primary",@"handler":^{
   if(MYBFWSaveEntry(key,who,MYB_FW_ACTION_ALLOW,YES))MYBComplete(weak,YES,@"Allowed",@"Calls from this number ring normally from now on.");else MYBComplete(weak,NO,@"Couldn’t save",@"Nothing was changed.");}}];
  [actions addObject:@{@"title":@"Block This Number",@"style":@"secondary",@"handler":^{
   if(MYBFWSaveEntry(key,who,MYB_PC_ACTION_DECLINE,YES))MYBComplete(weak,YES,@"Blocked",@"Calls from this number are declined from now on.");else MYBComplete(weak,NO,@"Couldn’t save",@"Nothing was changed.");}}];
 }else if(key.length){
  [actions addObject:@{@"title":@"Always Allow This Sender",@"style":@"primary",@"handler":^{
   BOOL ok=MYBMFSaveAllowed(key,who,YES);if(ok)MYBMFSaveSender(key,who,NO);
   if(ok)MYBComplete(weak,YES,@"Allowed",@"Texts from this sender arrive normally from now on. The text you see here was already stopped and is not restored.");else MYBComplete(weak,NO,@"Couldn’t save",@"Nothing was changed.");}}];
  if(![[e objectForKey:@"r"] isEqual:@"sender"])
   [actions addObject:@{@"title":@"Block This Sender",@"style":@"secondary",@"handler":^{
    BOOL ok=MYBMFSaveSender(key,who,YES);if(ok)MYBMFSaveAllowed(key,who,NO);
    if(ok)MYBComplete(weak,YES,@"Blocked",@"Every text from this sender is blocked from now on.");else MYBComplete(weak,NO,@"Couldn’t save",@"Nothing was changed.");}}];
  NSString *kw=[[e objectForKey:@"r"] isEqual:@"keyword"]?[e objectForKey:@"x"]:nil;
  if(kw.length)[actions addObject:@{@"title":[NSString stringWithFormat:@"Stop Blocking “%@”",kw],@"style":@"secondary",@"handler":^{
   if(MYBMFSaveKeyword(kw,kw,NO))MYBComplete(weak,YES,@"Keyword removed",@"Texts containing it arrive normally again.");else MYBComplete(weak,NO,@"Couldn’t save",@"Nothing was changed.");}}];
 }
 if(!call&&body.length)[actions addObject:@{@"title":@"Copy Message",@"style":@"secondary",@"handler":^{UIPasteboard.generalPasteboard.string=body;MYBComplete(weak,YES,@"Copied",@"The message text is on your clipboard.");}}];
 [actions addObject:@{@"title":@"Remove From Log",@"style":@"destructive",@"handler":remove}];
 [actions addObject:@{@"title":@"Cancel",@"style":@"cancel"}];
 MYBShieldChoice(self,who,nil,facts,call?@"phone.down.fill":@"message.badge.filled.fill",call?2:1,actions);
}
@end
@interface MYBBlockedCallsController : MYBBlockedLogController @end
@implementation MYBBlockedCallsController
- (BOOL)isCalls{return YES;}
@end
@interface MYBBlockedTextsController : MYBBlockedLogController @end
@implementation MYBBlockedTextsController
- (BOOL)isCalls{return NO;}
@end

// ---- Overview (the only screen most people ever open) ----------------------------------------------------------------------------------------
@interface MYBFirewallController : MYBTileListBase @end
@implementation MYBFirewallController
- (NSString *)heroTitle{return @"Protection Center";}
- (NSString *)heroDetail{return [NSString stringWithFormat:@"Call Firewall and Message Firewall, together. %ld of %ld protections are on right now.",(long)self.protectionsOnCount,(long)self.protectionsTotalCount];}
- (NSString *)heroSymbol{return @"shield.lefthalf.filled";}
- (MYBTone)heroTone{return MYBToneGreen;}
// Two real, all-time counters (Shared/MYBProtectionStats.h -- bumped once per call/message actually blocked, read
// back here over the same sandbox-safe mailbox the rest of the call service's diagnostics already use) plus a
// protection score: how many of the protections below are actually switched on right now, out of how many exist.
// No fabricated numbers: a protection that has never blocked anything shows 0, honestly, until it has.
- (NSArray<NSDictionary *> *)tileSpecs{
 return @[
  @{@"label":@"Calls Blocked",@"tone":@(MYBToneRose),@"symbol":@"phone.down.fill"},
  @{@"label":@"Texts Blocked",@"tone":@(MYBToneBlue),@"symbol":@"message.badge.filled.fill"},
  @{@"label":@"Protections On",@"tone":@(MYBToneGreen),@"symbol":@"checkmark.shield.fill"},
 ];
}
// How many of the protections below are switched on right now, out of how many exist -- the number a tile can show
// (MYBCountUp only ever animates a plain integer; "out of N" lives in the hero detail text instead, not the tile).
- (NSInteger)protectionsOnCount{
 NSDictionary *settings=MYBFWSettings();
 NSArray *onKeys=@[MYB_FW_KEY_SWITCH,MYB_FW_KEY_ALLOWLIST,MYB_FW_KEY_INTL_BLOCK,MYB_FW_KEY_JUNKCALLERS_ON];
 NSInteger on=0;for(NSString *k in onKeys)if([[settings objectForKey:k] boolValue])on++;
 if(MYBMFSwitchOn(MYBMessageFirewallFile()))on++;
 if(MYBMFPatternCategoryOn(MYBMessageFirewallFile(),MYB_MF_KEY_PATTERNS_JUNK,YES))on++;
 return on;
}
- (NSInteger)protectionsTotalCount{return 6;}
- (NSArray<NSString *> *)tileValueTexts{
 return @[
  [NSString stringWithFormat:@"%llu",(unsigned long long)MYBPSCallsBlocked()],
  [NSString stringWithFormat:@"%llu",(unsigned long long)MYBPSMessagesBlocked()],
  [NSString stringWithFormat:@"%ld",(long)self.protectionsOnCount],
 ];
}
- (void)tapTile:(NSInteger)index{
 if(index==0&&self.navigationController)[self.navigationController pushViewController:[MYBBlockedCallsController new] animated:YES];
 else if(index==1&&self.navigationController)[self.navigationController pushViewController:[MYBBlockedTextsController new] animated:YES];
}
- (BOOL)flag:(NSString *)key{
 if([key isEqualToString:MYB_MF_KEY_SWITCH])return MYBMFSwitchOn(MYBMessageFirewallFile());
 if([key isEqualToString:MYB_MF_KEY_LOGBODIES]||[key isEqualToString:MYB_MF_KEY_NOTIFY_ON])return MYBMFPatternCategoryOn(MYBMessageFirewallFile(),key,YES);
 return [[MYBFWSettings() objectForKey:key] boolValue];
}
- (void)rebuildMenu{
 self.title=@"Protection Center";
 NSDictionary *settings=MYBFWSettings();
 BOOL allowList=[[settings objectForKey:MYB_FW_KEY_ALLOWLIST] boolValue];
 BOOL intlOn=[[settings objectForKey:MYB_FW_KEY_INTL_BLOCK] boolValue];
 NSString *unknownAction=[settings objectForKey:MYB_FW_KEY_UNKNOWN_ACTION];
 NSUInteger numbers=MYBFWEntries(MYBFirewallFile()).count,ranges=[[settings objectForKey:MYB_FW_KEY_RANGES] count];
 NSUInteger senders=MYBMFEffective(MYBMessageFirewallFile(),MYB_MF_KEY_SENDERS).count,keywords=MYBMFEffective(MYBMessageFirewallFile(),MYB_MF_KEY_KEYWORDS).count;

 NSMutableArray *topRows=[NSMutableArray arrayWithObjects:
  [NSDictionary dictionaryWithObjectsAndKeys:@"Call Firewall",@"title",@"Turns every rule on this screen on or off at once",@"detail",@"shield.lefthalf.filled",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MYBToneGreen],@"tone",MYB_FW_KEY_SWITCH,@"switch",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Allow List Mode",@"title",allowList?@"Only your own numbers ring":@"Off: the rules below apply on their own",@"detail",@"checklist",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MYBToneViolet],@"tone",MYB_FW_KEY_ALLOWLIST,@"switch",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Blocked Calls",@"title",MYBBLVisible(YES,MYBBlockLogFile()).count?[NSString stringWithFormat:@"%lu in the log",(unsigned long)MYBBLVisible(YES,MYBBlockLogFile()).count]:@"Nothing blocked yet",@"detail",@"phone.down.fill",@"icon",@"MYBBlockedCallsController",@"page",@"openPage",@"action",nil],nil];
 if(allowList)[topRows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Everyone Else",@"title",MYBFWActionName([settings objectForKey:MYB_FW_KEY_DEFAULT_ACTION]),@"value",@"person.fill.questionmark",@"icon",@"chooseDefault",@"action",nil]];

 NSMutableArray *ruleRows=[NSMutableArray arrayWithObjects:
  [NSDictionary dictionaryWithObjectsAndKeys:@"Numbers",@"title",numbers?[NSString stringWithFormat:@"%lu added",(unsigned long)numbers]:@"None yet",@"detail",@"phone.fill",@"icon",@"MYBFWNumbersController",@"page",@"openPage",@"action",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"No Caller ID",@"title",unknownAction.length?MYBFWActionName(unknownAction):@"No rule",@"value",@"questionmark.circle",@"icon",@"chooseUnknown",@"action",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Block International Numbers",@"title",@"Any number whose country code is not your own",@"detail",@"globe",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MYBToneBlue],@"tone",MYB_FW_KEY_INTL_BLOCK,@"switch",nil],nil];
 if(intlOn)[ruleRows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"International Action",@"title",MYBFWActionName([settings objectForKey:MYB_FW_KEY_INTL_ACTION]),@"value",@"globe.badge.chevron.backward",@"icon",@"chooseIntl",@"action",nil]];
 [ruleRows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Number Ranges",@"title",ranges?[NSString stringWithFormat:@"%lu added",(unsigned long)ranges]:@"None yet",@"detail",@"number.square",@"icon",@"MYBFWRangesController",@"page",@"openPage",@"action",nil]];
 [ruleRows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Notify Me",@"title",@"A banner when a call is blocked, or a notification if locked. Private Calls stay silent",@"detail",@"bell.badge.fill",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MYBToneAmber],@"tone",MYB_FW_KEY_NOTIFY_ON,@"switch",nil]];
 BOOL junkCallersOn=[[settings objectForKey:MYB_FW_KEY_JUNKCALLERS_ON] boolValue];
 [ruleRows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Known Scammers",@"title",@"Over a million confirmed spam callers, kept current by Automatic Updates",@"detail",@"phone.down.fill",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MYBToneRose],@"tone",MYB_FW_KEY_JUNKCALLERS_ON,@"switch",nil]];
 if(junkCallersOn)[ruleRows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Known Scammers Action",@"title",MYBFWActionName([settings objectForKey:MYB_FW_KEY_JUNKCALLERS_ACTION]),@"value",@"phone.down.circle",@"icon",@"chooseJunkCallers",@"action",nil]];
 if(junkCallersOn){
  [ruleRows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Community Reports",@"title",@"Numbers flagged by people and sources over time, including older reports. Some may have changed hands",@"detail",@"person.3.fill",@"icon",[NSNumber numberWithInteger:MYBToneAmber],@"tone",MYB_FW_KEY_JUNKREPORTED_ON,@"switch",nil]];
  [ruleRows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Check a Number",@"title",@"See whether a number is on the list",@"detail",@"magnifyingglass",@"icon",@"checkJunkNumber",@"action",nil]];
 }

 BOOL patternsJunkOn=MYBMFPatternCategoryOn(MYBMessageFirewallFile(),MYB_MF_KEY_PATTERNS_JUNK,YES);
 NSMutableArray *messageRows=[NSMutableArray arrayWithObjects:
  [NSDictionary dictionaryWithObjectsAndKeys:@"Message Firewall",@"title",@"Turns sender blocking, keyword auto-delete and scam patterns on or off at once",@"detail",@"message.badge.filled.fill",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MYBToneGreen],@"tone",MYB_MF_KEY_SWITCH,@"switch",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Blocked Texts",@"title",MYBBLVisible(NO,MYBBlockLogFile()).count?[NSString stringWithFormat:@"%lu in the log",(unsigned long)MYBBLVisible(NO,MYBBlockLogFile()).count]:@"Nothing blocked yet",@"detail",@"message.badge.filled.fill",@"icon",@"MYBBlockedTextsController",@"page",@"openPage",@"action",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Blocked Senders",@"title",senders?[NSString stringWithFormat:@"%lu added",(unsigned long)senders]:@"None yet",@"detail",@"person.crop.circle.badge.xmark",@"icon",@"MYBMFSendersController",@"page",@"openPage",@"action",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Allowed Senders",@"title",MYBMFEffective(MYBMessageFirewallFile(),MYB_MF_KEY_ALLOWED).count?[NSString stringWithFormat:@"%lu added",(unsigned long)MYBMFEffective(MYBMessageFirewallFile(),MYB_MF_KEY_ALLOWED).count]:@"None yet",@"detail",@"person.crop.circle.badge.checkmark",@"icon",@"MYBMFAllowedController",@"page",@"openPage",@"action",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Keyword Auto-Delete",@"title",keywords?[NSString stringWithFormat:@"%lu added",(unsigned long)keywords]:@"None yet",@"detail",@"text.badge.xmark",@"icon",@"MYBMFKeywordsController",@"page",@"openPage",@"action",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Known Scam Patterns",@"title",patternsJunkOn?@"Scam detector on":@"Off",@"detail",@"exclamationmark.shield.fill",@"icon",@"MYBMFPatternsController",@"page",@"openPage",@"action",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Keep Message Text in Log",@"title",@"Off: the log still shows who and why, but never what the text said",@"detail",@"text.quote",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MYBToneBlue],@"tone",MYB_MF_KEY_LOGBODIES,@"switch",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Notify Me",@"title",@"A brief on-screen alert when a text is blocked. Private Texts stay silent, on purpose",@"detail",@"bell.badge.fill",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MYBToneAmber],@"tone",MYB_MF_KEY_NOTIFY_ON,@"switch",nil],nil];

 self.menuSections=[NSArray arrayWithObjects:
  [NSDictionary dictionaryWithObjectsAndKeys:@"CALLS",@"title",topRows,@"rows",
   @"Mute silences the ringer, Decline rejects at once, Hang up answers and ends immediately.",@"footer",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"RULES",@"title",ruleRows,@"rows",
   @"Only ordinary phone calls are affected, never emergency calls or FaceTime. Known Junk Callers is checked last, after every rule above -- a number on your own Numbers list always wins.",@"footer",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"MESSAGES",@"title",messageRows,@"rows",
   @"Blocked texts never arrive -- no notification, no badge. Blocked Texts keeps a short record on this phone (who, when, why, and the text unless you turn that off) so you can check it and allow a sender. Only iMessage and SMS content is affected.",@"footer",nil],nil];
 [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];[self updateTiles];}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=[[self.menuSections[(NSUInteger)p.section] objectForKey:@"rows"] objectAtIndex:(NSUInteger)p.row];
 NSString *key=[row objectForKey:@"switch"];
 MYBPrismCell *cell=[self cardForEntry:row table:t];
 if(key.length){
  MYBPrismSwitch *toggle=[MYBPrismSwitch new];toggle.key=key;toggle.onTintColor=MYBAccent();toggle.on=[self flag:key];
  [toggle addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
  cell.mybAccessoryView=toggle;cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];
 }
 return cell;
}
- (void)toggled:(MYBPrismSwitch *)toggle{
 BOOL ok=[toggle.key isEqualToString:MYB_MF_KEY_SWITCH]?MYBMFSaveSwitch(toggle.on):((([toggle.key isEqualToString:MYB_MF_KEY_LOGBODIES]||[toggle.key isEqualToString:MYB_MF_KEY_NOTIFY_ON])?MYBMFSavePatternCategory(toggle.key,toggle.on):MYBFWSaveSettings([NSDictionary dictionaryWithObject:[NSNumber numberWithBool:toggle.on] forKey:toggle.key])));
 if(!ok){[toggle setOn:!toggle.on animated:YES];MYBComplete(self,NO,@"Couldn’t save",@"Your previous setting is kept.");return;}
 [self rebuildMenu];[self updateTiles];
}
- (void)chooseDefault{
 __weak typeof(self) weak=self;
 MYBFWChooseAction(self,@"Everyone Else",@"Applied to any call from a number not on your Numbers list, while Allow List Mode is on.",NO,nil,
  ^(NSString *action){if(!MYBFWSaveSettings([NSDictionary dictionaryWithObject:action forKey:MYB_FW_KEY_DEFAULT_ACTION]))MYBComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];},nil);
}
- (void)chooseUnknown{
 __weak typeof(self) weak=self;
 void(^save)(NSString *)=^(NSString *action){if(!MYBFWSaveSettings([NSDictionary dictionaryWithObject:action forKey:MYB_FW_KEY_UNKNOWN_ACTION]))MYBComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];};
 MYBShieldChoice(self,@"No Caller ID",@"Applied to a call that arrives with no number at all. Choose No Rule to leave it alone.",[NSArray array],@"questionmark.circle",1,[NSArray arrayWithObjects:
  [NSDictionary dictionaryWithObjectsAndKeys:@"Mute",@"title",@"primary",@"style",^{save(MYB_PC_ACTION_MUTE);},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Decline",@"title",@"secondary",@"style",^{save(MYB_PC_ACTION_DECLINE);},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Hang up",@"title",@"secondary",@"style",^{save(MYB_PC_ACTION_HANGUP);},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"No Rule",@"title",@"secondary",@"style",^{save(@"");},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Cancel",@"title",@"cancel",@"style",nil],nil]);
}
- (void)chooseIntl{
 __weak typeof(self) weak=self;
 MYBFWChooseAction(self,@"International Action",@"Applied to a number whose country code is not your own, while Block International Numbers is on.",NO,nil,
  ^(NSString *action){if(!MYBFWSaveSettings([NSDictionary dictionaryWithObject:action forKey:MYB_FW_KEY_INTL_ACTION]))MYBComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];},nil);
}
// Looks a number up in the list this phone is actually using: the one the update job installed, or the one shipped in the package before the first update.
- (void)checkJunkNumber{
 UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Check a Number" message:@"Type it the way it shows when they call. Include the country code for a number from abroad." preferredStyle:UIAlertControllerStyleAlert];
 [alert addTextFieldWithConfigurationHandler:^(UITextField *field){field.placeholder=@"+1 415 555 0101";field.keyboardType=UIKeyboardTypePhonePad;}];
 __weak typeof(self) weak=self;__weak UIAlertController *weakAlert=alert;
 [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
 [alert addAction:[UIAlertAction actionWithTitle:@"Check" style:UIAlertActionStyleDefault handler:^(UIAlertAction *unused){(void)unused;
  NSString *typed=weakAlert.textFields.firstObject.text?:@"";
  NSString *key=MYBPCKey(typed,MYBFWRegionNow());
  uint64_t number=key.length?mybjci_number(key.UTF8String):0;
  if(!number){[weak showMessage:@"Not a phone number" detail:@"Enter the number with its country code, for example +1 415 555 0101."];return;}
  MYBJCIndex live,priv;memset(&live,0,sizeof live);memset(&priv,0,sizeof priv);
  BOOL haveLive=mybjci_open(MYBMobileFile([@"/" stringByAppendingString:[MYB_FEED_LIVE_DIR stringByAppendingPathComponent:MYB_FEED_CALLERS_FILE]]).fileSystemRepresentation,&live);
  BOOL havePriv=mybjci_open(MYBMobileFile(@MYBJCI_PRIVATE_PATH).fileSystemRepresentation,&priv);
  if(!haveLive&&!havePriv){[weak showMessage:@"List unavailable" detail:@"No caller list is installed yet. Use Check for Updates in Backup, Restore & Updates to download the shared list."];return;}
  int found=mybjci_lookup_both(haveLive?&live:NULL,havePriv?&priv:NULL,number);if(haveLive)mybjci_close(&live);if(havePriv)mybjci_close(&priv);
  BOOL commOn=[[MYBFWSettings() objectForKey:MYB_FW_KEY_JUNKREPORTED_ON] boolValue];
  if(found==MYBJCI_NOTLISTED){for(NSString *path in @[[@"/" stringByAppendingString:[MYB_FEED_LIVE_DIR stringByAppendingPathComponent:MYB_FEED_COMMUNITY_FILE]],@MYBJCI_PRIVATE_COMMUNITY_PATH]){MYBJCIndex comm;memset(&comm,0,sizeof comm);if(mybjci_open(MYBMobileFile(path).fileSystemRepresentation,&comm)){if(mybjci_lookup(&comm,number)!=MYBJCI_NOTLISTED)found=MYBJCI_REPORTED;mybjci_close(&comm);}if(found==MYBJCI_REPORTED)break;}}
  [weak showMessage:found==MYBJCI_JUNK?@"Known scammer":found==MYBJCI_REPORTED?@"Community report":@"Not on the list" detail:found==MYBJCI_JUNK?[key stringByAppendingString:@" is on the Known Scammers list."]:found==MYBJCI_REPORTED?[key stringByAppendingString:commOn?@" is in Community Reports and is blocked.":@" is in Community Reports. It is blocked only while Community Reports is on."]:[key stringByAppendingString:@" is not on the list."]];
 }]];
 [self presentViewController:alert animated:YES completion:nil];
}
- (void)chooseJunkCallers{
 __weak typeof(self) weak=self;
 MYBFWChooseAction(self,@"Known Junk Callers",@"Applied to any number on the known spam-caller list, as long as that number isn't already on your own Numbers list or covered by a rule above.",NO,nil,
  ^(NSString *action){if(!MYBFWSaveSettings([NSDictionary dictionaryWithObject:action forKey:MYB_FW_KEY_JUNKCALLERS_ACTION]))MYBComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];},nil);
}
@end

// ---- The two pages the main screen opens ------------------------------------------------------------------------------------------------------
// Call Screening and Message Filter are the same engines as before, each on its own page with a compact overview on top. Three numbers are kept apart:
// actions (what MYbloXX really did), your own rules, and the size of the shared list. A reported caller that rang through is never an action.
static NSUInteger TodayCount(BOOL calls){
 double start=[NSCalendar.currentCalendar startOfDayForDate:NSDate.date].timeIntervalSince1970;NSUInteger n=0;
 for(NSDictionary *e in MYBBLVisible(calls,MYBBlockLogFile()))if([e[@"t"] doubleValue]>=start)n+=MAX(1,[e[@"n"] integerValue]);return n;
}

// MYXX Shield: one screen for everything that stops junk. Three tiles switch the view (Overview, Calls, Texts). The protection meter shows how much is on guard.
// Call Bouncer and Spam Sweeper are the two bars: each has its own on/off switch and opens, in place, the settings that used to live on separate pages.
// Under them is one feed of what was stopped, newest first. A tap on a feed item opens the full list for details and Undo. Nothing is shown twice.

// What is on guard right now, read from the switches and the files themselves. Level: Off (both bars off), Low (texts only, or calls without the known list),
// Medium (Known Scammers), Maximum (Known Scammers and Community Reports). The count is every number and rule that is actually active at that level.
static unsigned long long ShieldIndexCount(NSString *file,BOOL private,unsigned long long *reportedOut){
 MYBJCIndex ix;memset(&ix,0,sizeof ix);
 NSString *path=private?([file isEqual:@"/community-private"]?@MYBJCI_PRIVATE_COMMUNITY_PATH:@MYBJCI_PRIVATE_PATH):[@"/" stringByAppendingString:[MYB_FEED_LIVE_DIR stringByAppendingPathComponent:file]];
 if(!mybjci_open(MYBMobileFile(path).fileSystemRepresentation,&ix))return 0;
 unsigned long long known=ix.junk;if(reportedOut)*reportedOut+=ix.reported;mybjci_close(&ix);return known;
}
static unsigned long long ShieldRuleCount(void){
 static NSString *stamp;static unsigned long long cached;
 NSString *path=MYBMobileFile([@"/" stringByAppendingString:[MYB_FEED_LIVE_DIR stringByAppendingPathComponent:MYB_FEED_RULES_FILE]]),*now=MYBFeedStamp(path);
 if(stamp&&[stamp isEqual:now])return cached;
 NSData *data=[NSData dataWithContentsOfFile:path];long long v=0;NSArray *rules=MYBFeedCompileRules(data,&v);
 stamp=now;cached=rules.count?rules.count:54;return cached;
}
static void ShieldState(NSInteger *levelOut,unsigned long long *countOut){
 NSDictionary *settings=MYBFWSettings();
 BOOL calls=[[settings objectForKey:MYB_FW_KEY_SWITCH] boolValue],texts=MYBMFSwitchOn(MYBMessageFirewallFile());
 BOOL known=calls&&[[settings objectForKey:MYB_FW_KEY_JUNKCALLERS_ON] boolValue],community=known&&[[settings objectForKey:MYB_FW_KEY_JUNKREPORTED_ON] boolValue];
 unsigned long long n=0,legacyCommunity=0;
 if(calls){n+=MYBFWEntries(MYBFirewallFile()).count+[[settings objectForKey:MYB_FW_KEY_RANGES] count];}
 if(known){n+=ShieldIndexCount(MYB_FEED_CALLERS_FILE,NO,&legacyCommunity)+ShieldIndexCount(nil,YES,&legacyCommunity);}
 if(community){n+=legacyCommunity+ShieldIndexCount(MYB_FEED_COMMUNITY_FILE,NO,NULL)+ShieldIndexCount(@"/community-private",YES,NULL);}
 if(texts){n+=MYBMFEffective(MYBMessageFirewallFile(),MYB_MF_KEY_SENDERS).count+MYBMFEffective(MYBMessageFirewallFile(),MYB_MF_KEY_KEYWORDS).count+ShieldRuleCount();}
 *levelOut=(!calls&&!texts)?0:community?3:known?2:1;
 *countOut=(!calls&&!texts)?0:n;
}

// The bar that fills as more is on guard. The fill grows with a spring; the number counts up. Reduce Motion shows both at once.
@interface MYBShieldFill : UIView @end
@implementation MYBShieldFill
+ (Class)layerClass{return CAGradientLayer.class;}
@end
@interface MYBShieldMeter : UIView
@property(nonatomic,strong) UILabel *levelLabel,*countLabel,*captionLabel;
@property(nonatomic,strong) UIView *track;
@property(nonatomic,strong) MYBShieldFill *fill;
@property(nonatomic,assign) CGFloat shown,pending;
@property(nonatomic,assign) NSInteger lastLevel;@property(nonatomic,assign) long long lastCount;
@property(nonatomic,strong) NSTimer *poll;
- (void)refresh;
@end
@implementation MYBShieldMeter
- (instancetype)initWithFrame:(CGRect)frame{
 if(!(self=[super initWithFrame:frame]))return nil;
 self.backgroundColor=MYBPanel();self.layer.cornerRadius=22;self.layer.cornerCurve=kCACornerCurveContinuous;self.layer.borderWidth=1;self.layer.borderColor=[UIColor colorWithWhite:1 alpha:.07].CGColor;
 UILabel *kicker=[UILabel new];kicker.text=@"PROTECTION LEVEL";kicker.font=MYBFont(11,UIFontWeightBold);kicker.textColor=MYBMuted();
 self.levelLabel=[UILabel new];self.levelLabel.font=MYBRoundedFont(15,UIFontWeightHeavy);self.levelLabel.textAlignment=NSTextAlignmentRight;
 self.countLabel=[UILabel new];self.countLabel.font=MYBRoundedFont(38,UIFontWeightHeavy);self.countLabel.textColor=UIColor.whiteColor;self.countLabel.text=@"0";
 self.captionLabel=[UILabel new];self.captionLabel.font=MYBFont(13,UIFontWeightMedium);self.captionLabel.textColor=MYBMuted();self.captionLabel.numberOfLines=2;
 self.track=[UIView new];self.track.backgroundColor=[UIColor colorWithWhite:1 alpha:.09];self.track.layer.cornerRadius=6;self.track.clipsToBounds=YES;
 self.fill=[MYBShieldFill new];self.fill.layer.cornerRadius=6;self.fill.clipsToBounds=YES;
 CAGradientLayer *g=(CAGradientLayer *)self.fill.layer;g.colors=@[(id)MYBToneColor(MYBToneRose).CGColor,(id)MYBToneColor(MYBToneAmber).CGColor,(id)MYBToneColor(MYBToneTeal).CGColor,(id)MYBToneColor(MYBToneGreen).CGColor];g.startPoint=CGPointMake(0,.5);g.endPoint=CGPointMake(1,.5);
 [self.track addSubview:self.fill];
 UIStackView *ticks=[UIStackView new];ticks.distribution=UIStackViewDistributionEqualSpacing;
 for(NSString *name in @[@"Off",@"Low",@"Medium",@"Maximum"]){UILabel *t=[UILabel new];t.text=name;t.font=MYBFont(10,UIFontWeightSemibold);t.textColor=[MYBMuted() colorWithAlphaComponent:.8];[ticks addArrangedSubview:t];}
 for(UIView *v in @[kicker,self.levelLabel,self.countLabel,self.captionLabel,self.track,ticks]){v.translatesAutoresizingMaskIntoConstraints=NO;[self addSubview:v];}
 [NSLayoutConstraint activateConstraints:@[
  [kicker.topAnchor constraintEqualToAnchor:self.topAnchor constant:16],[kicker.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:18],
  [self.levelLabel.centerYAnchor constraintEqualToAnchor:kicker.centerYAnchor],[self.levelLabel.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-18],
  [self.countLabel.topAnchor constraintEqualToAnchor:kicker.bottomAnchor constant:6],[self.countLabel.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:18],
  [self.captionLabel.topAnchor constraintEqualToAnchor:self.countLabel.bottomAnchor constant:0],[self.captionLabel.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:18],[self.captionLabel.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-18],
  [self.track.topAnchor constraintEqualToAnchor:self.captionLabel.bottomAnchor constant:14],[self.track.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:18],[self.track.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-18],[self.track.heightAnchor constraintEqualToConstant:12],
  [ticks.topAnchor constraintEqualToAnchor:self.track.bottomAnchor constant:6],[ticks.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:18],[ticks.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-18],[ticks.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-14]]];
 self.isAccessibilityElement=YES;
 return self;
}
- (void)didMoveToWindow{
 [super didMoveToWindow];
 [self.poll invalidate];self.poll=nil;
 if(self.window){__weak MYBShieldMeter *weakSelf=self;self.poll=[NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *t){(void)t;[weakSelf refresh];}];}   // live: picks up a switch, an update or a new rule within seconds
 if(!self.window||self.pending<=0)return;
 CGFloat target=self.pending;self.pending=0;
 [UIView animateWithDuration:1.1 delay:.25 usingSpringWithDamping:.82 initialSpringVelocity:.2 options:0 animations:^{self.shown=target;[self layoutIfNeeded];} completion:nil];
}
- (void)layoutSubviews{[super layoutSubviews];self.fill.frame=CGRectMake(0,0,self.track.bounds.size.width*self.shown,self.track.bounds.size.height);}
- (void)refresh{
 NSInteger level=0;unsigned long long count=0;ShieldState(&level,&count);
 if(level==self.lastLevel&&(long long)count==self.lastCount&&self.countLabel.text.length&&self.levelLabel.text.length)return;
 self.lastLevel=level;self.lastCount=(long long)count;
 NSArray *names=@[@"Off",@"Low",@"Medium",@"Maximum"],*captions=@[@"Switch on Call Bouncer or Spam Sweeper to start protecting this iPhone.",
  @"Your own rules and scam-text rules are on guard. Turn on Known Scammers for calls.",
  @"Known scammers and your own rules are on guard, kept current by Automatic Updates.",
  @"Known scammers and community reports are on guard, kept current by Automatic Updates."];
 NSArray *colors=@[MYBMuted(),MYBToneColor(MYBToneAmber),MYBToneColor(MYBToneBlue),MYBToneColor(MYBToneGreen)];
 self.levelLabel.text=names[level];self.levelLabel.textColor=colors[level];self.captionLabel.text=captions[level];
 self.accessibilityLabel=[NSString stringWithFormat:@"Protection level %@, %llu numbers and rules on guard",names[level],count];
 CGFloat target=level==0?.02:level/3.0;
 MYBCountUp(self.countLabel,(NSInteger)count);
 if(MYBReduceMotion()){self.shown=target;[self setNeedsLayout];return;}
 if(self.window==nil){self.pending=target;self.shown=0;[self setNeedsLayout];return;} // grows as it first appears on screen
 [UIView animateWithDuration:1.1 delay:.15 usingSpringWithDamping:.82 initialSpringVelocity:.2 options:UIViewAnimationOptionBeginFromCurrentState animations:^{self.shown=target;[self layoutIfNeeded];} completion:nil];
}
@end

@interface MYBShieldController : MYBFirewallController
@property(nonatomic,assign) NSInteger filter;
@property(nonatomic,assign) BOOL callsOpen,textsOpen,callsMore,textsMore;
@property(nonatomic,strong) NSArray *shieldBuilt;
@property(nonatomic,strong) MYBShieldMeter *meter;
@property(nonatomic,strong) NSTimer *liveTimer;
@property(nonatomic,copy) NSString *liveStamp;
@end
@implementation MYBShieldController
// Live counts: while this screen is showing, look every 1.5 seconds and redraw only when something was actually blocked.
- (NSString *)blockStamp{
 NSArray *c=MYBBLVisible(YES,MYBBlockLogFile()),*t=MYBBLVisible(NO,MYBBlockLogFile()); // read first: this also syncs the saved counts
 return [NSString stringWithFormat:@"%llu|%llu|%@|%@",(unsigned long long)MYBPSCallsBlocked(),(unsigned long long)MYBPSMessagesBlocked(),[c.firstObject objectForKey:@"t"],[t.firstObject objectForKey:@"t"]];
}
- (void)liveTick{
 NSString *now=[self blockStamp];
 if([now isEqualToString:self.liveStamp])return;
 self.liveStamp=now;
 [self rebuildMenu];[self updateTiles];[self.meter refresh];
}
- (void)viewDidAppear:(BOOL)animated{
 [super viewDidAppear:animated];
 MYBShieldAlertAcknowledge(MYBBlockLogFile());   // opening this screen counts as having seen what was blocked: the Home Screen shield goes away
 [self.liveTimer invalidate];self.liveStamp=[self blockStamp];
 __weak typeof(self) weak=self;
 self.liveTimer=[NSTimer timerWithTimeInterval:1.5 repeats:YES block:^(NSTimer *timer){if(weak)[weak liveTick];else [timer invalidate];}];
 [NSRunLoop.mainRunLoop addTimer:self.liveTimer forMode:NSRunLoopCommonModes];
}
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];[self.liveTimer invalidate];self.liveTimer=nil;}
- (NSString *)heroTitle{return @"MYXX Shield";}
- (NSString *)heroDetail{return [NSString stringWithFormat:@"Today: %lu calls and %lu texts stopped. Everything stays on this iPhone.",(unsigned long)TodayCount(YES),(unsigned long)TodayCount(NO)];}
- (NSString *)heroSymbol{return @"shield.lefthalf.filled";}
- (MYBTone)heroTone{return MYBToneViolet;}
- (NSArray<NSDictionary *> *)tileSpecs{return @[
  @{@"label":@"Overview",@"tone":@(MYBToneViolet),@"symbol":@"square.grid.2x2.fill"},
  @{@"label":@"Calls",@"tone":@(MYBToneRose),@"symbol":@"phone.down.fill"},
  @{@"label":@"Texts",@"tone":@(MYBToneBlue),@"symbol":@"message.badge.filled.fill"}];}
- (NSArray<NSString *> *)tileValueTexts{
 unsigned long long calls=MYBPSCallsBlocked(),texts=MYBPSMessagesBlocked();
 return @[[NSString stringWithFormat:@"%llu",calls+texts],[NSString stringWithFormat:@"%llu",calls],[NSString stringWithFormat:@"%llu",texts]];}
- (UIView *)makeHero{
 UISegmentedControl *segment=nil;NSArray *values=nil;
 UIView *tiles=MYBStatHero(self.heroSymbol,self.heroTone,self.heroTitle,self.heroDetail,self.tileSpecs,@[],self.filter,self,@selector(tileTapped:),@selector(segmentChanged),&values,&segment);
 self.tileValues=values;
 MYBShieldMeter *meter=[MYBShieldMeter new];self.meter=meter;[meter refresh];
 UIView *wrap=[UIView new];meter.translatesAutoresizingMaskIntoConstraints=NO;[wrap addSubview:meter];
 [NSLayoutConstraint activateConstraints:@[[meter.topAnchor constraintEqualToAnchor:wrap.topAnchor constant:4],[meter.bottomAnchor constraintEqualToAnchor:wrap.bottomAnchor constant:-4],[meter.leadingAnchor constraintEqualToAnchor:wrap.leadingAnchor constant:16],[meter.trailingAnchor constraintEqualToAnchor:wrap.trailingAnchor constant:-16]]];
 UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[tiles,wrap]];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=6;
 return stack;
}
- (void)updateTiles{[super updateTiles];[self.meter refresh];}
- (void)tapTile:(NSInteger)index{
 if(index==self.filter)return;
 self.filter=index;MYBTileApplySelection(self.tableView.tableHeaderView,index);[self mybRebuildKeepingOffset];
}
// The two bars and what opens under them. Kind 0 is calls, 1 is texts. The first row of each section the firewall page builds is its master switch.
- (NSDictionary *)bouncerBar:(NSInteger)kind{
 NSArray *built=self.shieldBuilt;NSDictionary *section=built[kind==0?0:2];
 NSMutableDictionary *bar=[[[section objectForKey:@"rows"] firstObject] mutableCopy];BOOL on=[self flag:bar[@"switch"]];
 bar[@"title"]=kind==0?@"Call Bouncer":@"Spam Sweeper";
 bar[@"detail"]=kind==0?(on?@"Shows junk callers the door":@"Off. Flip the switch to stop junk calls"):(on?@"Sweeps scam texts away before they land":@"Off. Flip the switch to stop scam texts");
 bar[@"icon"]=kind==0?@"phone.down.fill":@"message.badge.filled.fill";bar[@"tone"]=@(kind==0?MYBToneRose:MYBToneBlue);bar[@"accent"]=@YES;
 bar[@"shieldKey"]=kind==0?@"calls":@"texts";bar[@"expander"]=@YES;return bar;
}
// What most people use stays on top; the rest sits behind one "More options" row so the list stays short.
- (NSArray *)bouncerSettings:(NSInteger)kind{
 NSArray *built=self.shieldBuilt;NSMutableArray *main=[NSMutableArray array],*extra=[NSMutableArray array];
 NSArray *parts=kind==0?@[built[0],built[1]]:@[built[2]];
 NSSet *extras=kind==0?[NSSet setWithArray:@[@"Allow List Mode",@"Everyone Else",@"Block International Numbers",@"International Action",@"Number Ranges",@"Community Reports",@"Check a Number"]]:[NSSet setWithArray:@[@"Allowed Senders",@"Keep Message Text in Log"]];
 for(NSDictionary *section in parts){
  NSArray *source=[section objectForKey:@"rows"];
  for(NSUInteger i=0;i<source.count;i++){
   NSDictionary *row=source[i];
   if(section==parts.firstObject&&i==0)continue; // the master switch is the bar itself
   if([row[@"title"] isEqual:@"Blocked Calls"]||[row[@"title"] isEqual:@"Blocked Texts"])continue; // the feed lists these
   NSMutableDictionary *copy=[row mutableCopy];copy[@"inline"]=@YES;[([extras containsObject:row[@"title"]]?extra:main) addObject:copy];
  }
 }
 BOOL open=kind==0?self.callsMore:self.textsMore;
 [main addObject:@{@"title":open?@"Fewer options":@"More options",@"detail":open?@"":@"Allow list, international numbers, ranges and more",@"icon":open?@"chevron.up.circle":@"ellipsis.circle",@"inline":@YES,@"shieldMore":kind==0?@"calls":@"texts"}];
 if(open)[main addObjectsFromArray:extra];
 return main;
}
- (NSArray *)bouncerRows:(NSInteger)kind{
 NSMutableArray *rows=[NSMutableArray arrayWithObject:[self bouncerBar:kind]];
 if(kind==0?self.callsOpen:self.textsOpen)[rows addObjectsFromArray:[self bouncerSettings:kind]];
 return rows;
}
- (void)composeSections{
 if(self.shieldBuilt.count<3)return;
 NSInteger which=self.filter; // 0 overview, 1 calls, 2 texts
 NSMutableArray *feed=[NSMutableArray array];
 if(which!=2)for(NSDictionary *e in MYBBLVisible(YES,MYBBlockLogFile())){NSMutableDictionary *m=[e mutableCopy];m[@"call"]=@YES;[feed addObject:m];}
 if(which!=1)for(NSDictionary *e in MYBBLVisible(NO,MYBBlockLogFile())){NSMutableDictionary *m=[e mutableCopy];m[@"call"]=@NO;[feed addObject:m];}
 [feed sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [b[@"t"] compare:a[@"t"]];}];
 NSMutableArray *activity=[NSMutableArray array];
 for(NSDictionary *e in feed){
  if(activity.count>=12)break;BOOL call=[e[@"call"] boolValue];NSString *who=[e[@"w"] length]?e[@"w"]:(call?@"No caller ID":@"Unknown sender");
  [activity addObject:@{@"title":who,@"detail":[NSString stringWithFormat:@"%@ · %@",MYBBLReasonText(e),MYBTileAgo([e[@"t"] doubleValue])],@"icon":call?@"phone.down.fill":@"message.badge.filled.fill",@"tone":@(call?MYBToneRose:MYBToneBlue),@"accent":@YES,@"page":call?@"MYBBlockedCallsController":@"MYBBlockedTextsController",@"action":@"openPage"}];
 }
 if(!activity.count)[activity addObject:@{@"title":@"All quiet",@"detail":which==1?@"No calls blocked yet.":which==2?@"No texts blocked yet.":@"Nothing blocked yet. Blocked calls and texts show up here, newest first.",@"icon":@"checkmark.shield.fill",@"tone":@(MYBToneGreen)}];
 NSMutableArray *bars=[NSMutableArray array];
 if(which!=2)[bars addObjectsFromArray:[self bouncerRows:0]];
 if(which!=1)[bars addObjectsFromArray:[self bouncerRows:1]];
 NSString *footer=which==1?[self.shieldBuilt[0] objectForKey:@"footer"]:which==2?[self.shieldBuilt[2] objectForKey:@"footer"]:nil;
 NSMutableDictionary *barSection=[@{@"title":@"",@"rows":bars} mutableCopy];if(footer.length)barSection[@"footer"]=footer;
 self.menuSections=@[barSection,@{@"title":which==1?@"BLOCKED CALLS":which==2?@"BLOCKED TEXTS":@"ALL BLOCKED, NEWEST FIRST",@"rows":activity,@"footer":feed.count?@"Tap an item to see details or undo.":@""}];
}
- (void)rebuildMenu{
 [super rebuildMenu]; // builds the call, rule and message sections; this page reshapes them
 self.title=@"MYXX Shield";
 self.shieldBuilt=self.menuSections;
 [self composeSections];
 [self.tableView reloadData];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 UITableViewCell *base=[super tableView:t cellForRowAtIndexPath:p];
 NSDictionary *row=[[self.menuSections[(NSUInteger)p.section] objectForKey:@"rows"] objectAtIndex:(NSUInteger)p.row];
 if(!row[@"expander"]||![base isKindOfClass:MYBPrismCell.class])return base;
 MYBPrismCell *cell=(MYBPrismCell *)base;MYBPrismSwitch *toggle=[cell.mybAccessoryView isKindOfClass:MYBPrismSwitch.class]?(MYBPrismSwitch *)cell.mybAccessoryView:nil;if(!toggle)return base;
 BOOL open=[row[@"shieldKey"] isEqual:@"calls"]?self.callsOpen:self.textsOpen;
 UIImageView *chevron=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.down"]];
 chevron.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold];chevron.tintColor=[MYBMuted() colorWithAlphaComponent:.7];chevron.contentMode=UIViewContentModeScaleAspectFit;
 chevron.transform=open?CGAffineTransformMakeRotation(M_PI):CGAffineTransformIdentity;
 UIView *box=[UIView new];chevron.translatesAutoresizingMaskIntoConstraints=NO;toggle.translatesAutoresizingMaskIntoConstraints=NO;[box addSubview:chevron];[box addSubview:toggle];
 [NSLayoutConstraint activateConstraints:@[
  [box.widthAnchor constraintEqualToConstant:84],[box.heightAnchor constraintEqualToConstant:44],
  [chevron.leadingAnchor constraintEqualToAnchor:box.leadingAnchor],[chevron.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],[chevron.widthAnchor constraintEqualToConstant:18],[chevron.heightAnchor constraintEqualToConstant:20],
  [toggle.trailingAnchor constraintEqualToAnchor:box.trailingAnchor],[toggle.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],[toggle.widthAnchor constraintEqualToConstant:56],[toggle.heightAnchor constraintEqualToConstant:44]]];
 cell.mybAccessoryView=box;cell.selectionStyle=UITableViewCellSelectionStyleDefault;
 cell.isAccessibilityElement=YES;cell.accessibilityTraits=UIAccessibilityTraitButton;cell.accessibilityLabel=row[@"title"];
 cell.accessibilityValue=[NSString stringWithFormat:@"%@, settings %@",toggle.on?@"On":@"Off",open?@"shown":@"hidden"];cell.accessibilityHint=@"Double tap to show or hide the settings.";
 [cell refreshContent];
 return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=[[self.menuSections[(NSUInteger)p.section] objectForKey:@"rows"] objectAtIndex:(NSUInteger)p.row];
 if(row[@"expander"]){[tableView deselectRowAtIndexPath:p animated:YES];[self toggleBouncer:[row[@"shieldKey"] isEqual:@"calls"]?0:1];return;}
 if(row[@"shieldMore"]){[tableView deselectRowAtIndexPath:p animated:YES];if([row[@"shieldMore"] isEqual:@"calls"])self.callsMore=!self.callsMore;else self.textsMore=!self.textsMore;[self composeSections];[self.tableView reloadData];return;}
 [super tableView:tableView didSelectRowAtIndexPath:p];
}
// Opens or closes one bar in place with the same fade the other dropdowns use. The bar squares off its bottom corners while rows hang below it.
- (void)toggleBouncer:(NSInteger)kind{
 NSIndexPath *head=nil;NSString *key=kind==0?@"calls":@"texts";
 NSArray *rows=[self.menuSections.firstObject objectForKey:@"rows"];
 for(NSUInteger i=0;i<rows.count;i++)if([rows[i][@"shieldKey"] isEqual:key])head=[NSIndexPath indexPathForRow:i inSection:0];
 if(!head)return;
 NSUInteger count=[self bouncerSettings:kind].count;NSMutableArray *paths=[NSMutableArray array];
 for(NSUInteger i=0;i<count;i++)[paths addObject:[NSIndexPath indexPathForRow:head.row+1+i inSection:0]];
 BOOL open=kind==0?!self.callsOpen:!self.textsOpen;
 if(kind==0)self.callsOpen=open;else self.textsOpen=open;
 [self composeSections];
 UITableView *table=self.tableView;
 UITableViewCell *barCell=[table cellForRowAtIndexPath:head];MYBPrismCell *bar=[barCell isKindOfClass:MYBPrismCell.class]?(MYBPrismCell *)barCell:nil;
 BOOL barIsLast=head.row+1+(open?count:0)>=[[self.menuSections.firstObject objectForKey:@"rows"] count];
 if(open)bar.lastInGroup=NO;
 [table performBatchUpdates:^{
  if(open)[table insertRowsAtIndexPaths:paths withRowAnimation:UITableViewRowAnimationFade];
  else [table deleteRowsAtIndexPaths:paths withRowAnimation:UITableViewRowAnimationFade];
 } completion:^(BOOL __unused done){if(!open)bar.lastInGroup=barIsLast;}];
 UIImageView *chevron=nil;for(UIView *v in bar.mybAccessoryView.subviews)if([v isKindOfClass:UIImageView.class])chevron=(UIImageView *)v;
 CGAffineTransform target=open?CGAffineTransformMakeRotation(M_PI):CGAffineTransformIdentity;
 if(!MYBReduceMotion())[UIView animateWithDuration:.22 animations:^{chevron.transform=target;}];else chevron.transform=target;
}
@end
