#import "MBXMenuBase.h"
#import "MBXTileBase.h"
#import "MBXChoiceUI.h"
#import "MBXDesign.h"
#import "MBXTips.h"
#import "../Shared/MBXConnectivity.h"
#import "../Shared/MBXFirewallStore.h"
#import "../Shared/MBXFirewallList.h"
#import "../Shared/MBXMessageFirewallStore.h"
#import "../Shared/MBXMessageFirewallList.h"
#import "../Shared/MBXShieldAlertPoll.h"
#import "../Shared/MBXPCContacts.h"
#import "../Shared/MBXProtectionStats.h"
#import "../Shared/MBXBlockLog.h"
#import "../Shared/MBXNumberMove.h"
#import "../Shared/MBXPrivateCallsStore.h"
#import "../Shared/MBXCallServiceList.h"
#import "MBXRecentPicker.h"
#import <LocalAuthentication/LocalAuthentication.h>
#import "../Shared/MBXJCIndex.h"
#import "../Shared/MBXFeedLive.h"
#import "../Shared/MBXCommunity.h"
#import <ContactsUI/ContactsUI.h>
#import <notify.h>
// Call Firewall: general-purpose call blocking, visible in Settings (unlike Private Calls, which moved entirely into Phone's five-tap gesture). Its
// own file, its own switch, its own live channel (Shared/MBXFirewallStore.h, MBXFirewallList.h) -- it shares only the proven number-matching code
// with Private Calls (Shared/MBXPrivateCalls.h), never its list or state. A number can be in both lists, in neither, or in just one.
// Kept to two screens on purpose: a short overview here, with the two open-ended lists (Numbers, Ranges) pushed to their own single-purpose pages --
// the same shape as App Lock's Locked Apps picker -- so no one screen ever shows more than a handful of rows at once.
static NSString *MBXFirewallFile(void){return MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.firewall.plist");}
static NSString *MBXFWRegionNow(void){return [NSLocale.currentLocale objectForKey:NSLocaleCountryCode];}
// Every write funnels through here so the live channel and the mailbox are always told immediately afterward: no reboot is ever needed to see a change.
static void MBXFWAfterChange(void){notify_post(MBX_FW_NOTIFY);MBXFWLPublish(MBXFirewallFile());}
static NSDictionary *MBXFWSettings(void){return MBXFWSettingsRead(MBXFirewallFile());}
static BOOL MBXFWSaveSettings(NSDictionary *changes){BOOL ok=MBXFWSettingsWrite(MBXFirewallFile(),changes);if(ok)MBXFWAfterChange();return ok;}
static BOOL MBXFWSaveEntry(NSString *key,NSString *display,NSString *action,BOOL on){if(on&&MBXNMEntry(MBXPrivPrefsFile(),key))return NO;BOOL ok=MBXFWStoreSet(MBXFirewallFile(),key,display,action,on,NSDate.date.timeIntervalSince1970);if(ok)MBXFWAfterChange();if(ok&&on&&![action isEqual:MBX_FW_ACTION_ALLOW])MBXCommunitySend(@"/report",key);return ok;}
static BOOL MBXFWSaveRanges(NSArray *ranges){BOOL ok=MBXFWRangesWrite(MBXFirewallFile(),ranges);if(ok)MBXFWAfterChange();return ok;}

// Message Firewall: its own file, its own switch, its own two lists (Senders, Keywords) -- shares only MBXPrivateCalls.h's proven phone-number
// normalizing with the Call Firewall above it, never its list or state. Every write republishes the live list immediately, the same no-reboot
// guarantee the Call Firewall already makes; imagent reads it fresh on every incoming text (Companions/MBXMessageFirewall).
static NSString *MBXMessageFirewallFile(void){return MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.msgfirewall.plist");}
static void MBXMFAfterChange(void){MBXMFLPublish(MBXMessageFirewallFile());notify_post(MBX_MF_NOTIFY);}
static BOOL MBXMFSaveSwitch(BOOL on){BOOL ok=MBXMFSwitchWrite(MBXMessageFirewallFile(),on);if(ok)MBXMFAfterChange();return ok;}
static BOOL MBXMFSaveSender(NSString *key,NSString *display,BOOL on){BOOL ok=MBXMFSetSender(MBXMessageFirewallFile(),key,display,on,NSDate.date.timeIntervalSince1970);if(ok)MBXMFAfterChange();return ok;}
static BOOL MBXMFSaveKeyword(NSString *key,NSString *display,BOOL on){BOOL ok=MBXMFSetKeyword(MBXMessageFirewallFile(),key,display,on,NSDate.date.timeIntervalSince1970);if(ok)MBXMFAfterChange();return ok;}
static BOOL MBXMFSaveAllowed(NSString *key,NSString *display,BOOL on){BOOL ok=MBXMFSetAllowed(MBXMessageFirewallFile(),key,display,on,NSDate.date.timeIntervalSince1970);if(ok)MBXMFAfterChange();return ok;}
static NSString *MBXBlockLogFile(void){return MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.blocklog.plist");}
static BOOL MBXMFSavePatternCategory(NSString *key,BOOL on){BOOL ok=MBXMFPatternCategoryWrite(MBXMessageFirewallFile(),key,on);if(ok)MBXMFAfterChange();return ok;}

// Four-way choice sheet (Mute / Decline / Hang up / Allow), reused for every action picker so the wording never drifts between them. allowChoice:
// Allow only makes sense for a number already on the list (it exempts that one number from every blanket rule) -- the blanket rules themselves
// never offer it, since "allow" with no number behind it is just "no rule", which turning the whole blanket rule off already means.
// removeTitle: nil for a blanket rule (there's nothing to delete, only to turn off). When set, the handler is the caller's own already-confirmed
// removal -- the confirm step itself lives at the call site, next to the copy that explains what removing *this* kind of entry actually undoes.
static void MBXFWChooseAction(UIViewController *host,NSString *heading,NSString *message,BOOL allowChoice,NSString *removeTitle,void(^set)(NSString *),void(^remove)(void)){
 NSMutableArray *actions=[NSMutableArray arrayWithObjects:
  [NSDictionary dictionaryWithObjectsAndKeys:@"Mute",@"title",@"Silences the ringer. The caller keeps ringing.",@"detail",@"primary",@"style",^{set(MBX_PC_ACTION_MUTE);},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Decline",@"title",@"Declines the moment it rings.",@"detail",@"secondary",@"style",^{set(MBX_PC_ACTION_DECLINE);},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Hang up",@"title",@"Picks up and hangs up at once.",@"detail",@"secondary",@"style",^{set(MBX_PC_ACTION_HANGUP);},@"handler",nil],nil];
 if(allowChoice)[actions addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Allow",@"title",@"Rings normally, exempt from every rule below.",@"detail",@"secondary",@"style",^{set(MBX_FW_ACTION_ALLOW);},@"handler",nil]];
 if(removeTitle.length)[actions addObject:[NSDictionary dictionaryWithObjectsAndKeys:removeTitle,@"title",@"destructive",@"style",remove,@"handler",nil]];
 [actions addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Cancel",@"title",@"cancel",@"style",nil]];
 MBXShieldChoice(host,heading,message,[NSArray array],@"shield.lefthalf.filled",1,actions);
}

@implementation MBXRecentPicker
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
BOOL MBXShowRecentPicker(UIViewController *host,NSArray *hidden,void (^picked)(NSDictionary *call)){
 NSString *region=[NSLocale.currentLocale objectForKey:NSLocaleCountryCode];
 NSMutableArray *calls=[NSMutableArray array];
 for(id c in MBXNMPhoneArray(MBX_NM_RECENTS)){
  if(![c isKindOfClass:NSDictionary.class]||![c[@"number"] isKindOfClass:NSString.class])continue;
  NSString *key=MBXPCKey(c[@"number"],region);
  if(key&&!MBXPCEntryForKeyLoose(hidden,key))[calls addObject:c];
 }
 if(!calls.count)return NO;
 MBXRecentPicker *list=[MBXRecentPicker new];list.calls=calls;list.picked=picked;
 [host presentViewController:[[UINavigationController alloc] initWithRootViewController:list] animated:YES completion:nil];
 return YES;
}

@interface MBXFWContactDelegate : NSObject <CNContactPickerDelegate>
@property(nonatomic,copy) void (^done)(NSArray<NSDictionary *> *numbers);
@end
@implementation MBXFWContactDelegate
- (void)contactPicker:(CNContactPickerViewController *)picker didSelectContactProperty:(CNContactProperty *)property{
 (void)picker;id value=property.value;
 NSString *name=[CNContactFormatter stringFromContact:property.contact style:CNContactFormatterStyleFullName]?:@"";
 if(self.done)self.done([value isKindOfClass:CNPhoneNumber.class]?[NSArray arrayWithObject:[NSDictionary dictionaryWithObjectsAndKeys:[(CNPhoneNumber *)value stringValue],@"number",name,@"name",nil]]:[NSArray array]);
}
@end

// ---- Numbers (its own page, same shape as App Lock's Locked Apps picker) --------------------------------------------------------------------
@interface MBXFWNumbersController : MBXMenuBase @property(nonatomic) NSInteger numberFilter; /* 0 all, 1 blocked, 2 allowed */ @property(nonatomic) BOOL movePrompted; @property(nonatomic,strong) MBXFWContactDelegate *pickerDelegate; @end
@implementation MBXFWNumbersController
- (NSString *)heroTitle{return self.numberFilter==1?@"Blocked Numbers":self.numberFilter==2?@"Allowed Numbers":@"Numbers";}
- (NSString *)heroDetail{return self.numberFilter==2?@"These numbers always ring. Tap one to change it.":@"Choose what happens when each number calls.";}
- (void)viewDidLoad{
 [super viewDidLoad];
 UIButton *plus=[UIButton buttonWithType:UIButtonTypeSystem];
 [plus setImage:[UIImage systemImageNamed:@"plus" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
 plus.tintColor=MBXAccent();plus.frame=CGRectMake(0,0,44,44);[plus addTarget:self action:@selector(addNumber) forControlEvents:UIControlEventTouchUpInside];
 plus.accessibilityLabel=@"Add a number";self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithCustomView:plus];
}
- (void)rebuildMenu{
 self.title=[self heroTitle];
 NSArray *entries=MBXFWEntries(MBXFirewallFile());
 NSMutableArray *rows=[NSMutableArray array];
 for(NSDictionary *entry in entries){
  BOOL allowEntry=[[entry objectForKey:@"a"] isEqual:MBX_FW_ACTION_ALLOW];
  if((self.numberFilter==1&&allowEntry)||(self.numberFilter==2&&!allowEntry))continue;
  NSString *key=[entry objectForKey:@"k"];
  [rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:
   MBXPCLabelWithNumber(entry,MBXPCContactName(key),MBXFWRegionNow()),@"title",
   MBXFWActionName([entry objectForKey:@"a"]),@"value",@"phone.fill",@"icon",key,@"fwKey",@"edit",@"action",nil]];
 }
 if(!rows.count)[rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:self.numberFilter==2?@"No allowed numbers yet":self.numberFilter==1?@"No blocked numbers yet":@"No numbers yet",@"title",@"Tap + to add one",@"detail",@"phone.badge.plus",@"icon",nil]];
 self.menuSections=[NSArray arrayWithObject:[NSDictionary dictionaryWithObjectsAndKeys:@"",@"title",rows,@"rows",
  @"Mute silences the ringer, Decline rejects, Hang up ends the call, Allow always rings. Emergency calls and FaceTime are never affected.",@"footer",nil]];
 [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=[[self.menuSections[(NSUInteger)p.section] objectForKey:@"rows"] objectAtIndex:(NSUInteger)p.row];
 if([row objectForKey:@"fwKey"]){[t deselectRowAtIndexPath:p animated:YES];[self chooseActionForKey:[row objectForKey:@"fwKey"]];return;}
 [super tableView:t didSelectRowAtIndexPath:p];
}
- (void)chooseActionForKey:(NSString *)key{
 NSDictionary *entry=MBXFWEntryForKey(MBXFirewallFile(),key);if(!entry)return;
 NSString *shown=MBXPCLabel(entry,MBXPCContactName(key),MBXFWRegionNow()),*stored=[entry objectForKey:@"d"]?:shown;
 __weak typeof(self) weak=self;
 MBXFWChooseAction(self,shown,@"What should happen when this number calls?",YES,@"Remove from Call Blocking",
  ^(NSString *action){if(!MBXFWSaveEntry(key,stored,action,YES))MBXComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];},
  ^{MBXConfirmWithButton(weak,@"Remove this number?",@"Its calls go through normally again.",@"Remove",^{
    if(!MBXFWSaveEntry(key,stored,[entry objectForKey:@"a"],NO))MBXComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];});});
}
// Saying that a number is private gives a private thing away, so the phone's owner is checked first.
- (void)offerMove:(NSDictionary *)entry name:(NSString *)name{
 __weak typeof(self) weak=self;
 void (^ask)(void)=^{
  MBXShieldChoice(weak,@"Already in Private Calls",@"A number can only be in one place. Move it to Call Blocking?",@[],@"arrow.left.arrow.right",1,@[
   @{@"title":@"Move to Call Blocking",@"style":@"primary",@"handler":^{
     NSString *file=MBXPrivPrefsFile(),*key=entry[@"k"];
     if(!MBXPCStoreSet(file,key,entry[@"d"],entry[@"a"],NO,NSDate.date.timeIntervalSince1970,NULL)){MBXComplete(weak,NO,@"Couldn’t move",@"Nothing was changed.");return;}
     notify_post(MBX_PRIV_NOTIFY);MBXCSLPublish(file);
     if(!MBXFWSaveEntry(key,name.length?name:entry[@"d"],entry[@"a"],YES))MBXComplete(weak,NO,@"Couldn’t save",@"Add the number again.");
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
 if(MBXPCIsProtectedNumber(raw)){if(!quiet)MBXComplete(self,NO,@"Not allowed",@"Emergency numbers can’t be added.");return NO;}
 NSString *key=MBXPCKey(raw,MBXFWRegionNow());
 if(!key){if(!quiet)MBXComplete(self,NO,@"Not a phone number",@"Type the number the way it shows when they call. A country code is not needed.");return NO;}
 NSString *action=MBX_PC_ACTION_DECLINE;NSDictionary *existing=MBXPCEntryForKeyLoose(MBXFWEntries(MBXFirewallFile()),key);
 if(existing){key=[existing objectForKey:@"k"];action=[existing objectForKey:@"a"];}
 NSDictionary *other=existing?nil:MBXNMEntry(MBXPrivPrefsFile(),key);
 if(other){self.movePrompted=YES;[self offerMove:other name:MBXPCNameOnly(name)];return NO;}
 NSString *label=MBXPCNameOnly(name)?:MBXPCContactName(key)?:MBXPCFormat(key,MBXFWRegionNow());
 if(!MBXFWSaveEntry(key,label,action,YES)){if(!quiet)MBXComplete(self,NO,@"Couldn’t save",@"Nothing was changed.");return NO;}
 return YES;
}
- (void)addNumber{
 __weak typeof(self) weak=self;
 MBXShieldChoice(self,@"Add a Number",nil,[NSArray array],@"phone.badge.plus",1,[NSArray arrayWithObjects:
  [NSDictionary dictionaryWithObjectsAndKeys:@"Type a Number",@"title",@"primary",@"style",^{[weak askNumber];},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Choose from Contacts",@"title",@"secondary",@"style",^{[weak pickContacts];},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Choose from Recent Calls",@"title",@"secondary",@"style",^{[weak pickRecent];},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Cancel",@"title",@"cancel",@"style",nil],nil]);
}
- (void)pickRecent{
 __weak typeof(self) weak=self;
 NSArray *hidden=[MBXFWEntries(MBXFirewallFile()) arrayByAddingObjectsFromArray:MBXPCEffective(MBXPCStoreLog(MBXPrivPrefsFile()),nil)];
 if(!MBXShowRecentPicker(self,hidden,^(NSDictionary *c){[weak addRaw:c[@"number"] name:c[@"name"] quiet:NO];weak.movePrompted=NO;[weak rebuildMenu];}))
  MBXComplete(self,NO,@"No recent calls to add",@"Open the Phone app’s Recents once, then try again.");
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
 self.pickerDelegate=[MBXFWContactDelegate new];
 __weak typeof(self) weak=self;
 self.pickerDelegate.done=^(NSArray<NSDictionary *> *numbers){
  NSInteger added=0,refused=0;for(NSDictionary *n in numbers){if([weak addRaw:[n objectForKey:@"number"] name:[n objectForKey:@"name"] quiet:YES])added++;else refused++;}
  [weak rebuildMenu];
  if(weak.movePrompted){weak.movePrompted=NO;return;}
  if(added||refused)MBXComplete(weak,added>0,added?@"Added":@"Not added",[NSString stringWithFormat:@"%ld number%@ added.%@",(long)added,added==1?@"":@"s",refused?[NSString stringWithFormat:@" %ld could not be read as a phone number.",(long)refused]:@""]);
 };
 picker.delegate=self.pickerDelegate;
 [self presentViewController:picker animated:YES completion:nil];
}
@end

// ---- Number Ranges (its own page) -----------------------------------------------------------------------------------------------------------
@interface MBXFWRangesController : MBXMenuBase @end
@implementation MBXFWRangesController
- (NSString *)heroTitle{return @"Number Ranges";}
- (NSString *)heroDetail{return @"Block a whole country code or number block. The most specific range wins.";}
- (void)viewDidLoad{
 [super viewDidLoad];
 UIButton *plus=[UIButton buttonWithType:UIButtonTypeSystem];
 [plus setImage:[UIImage systemImageNamed:@"plus" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
 plus.tintColor=MBXAccent();plus.frame=CGRectMake(0,0,44,44);[plus addTarget:self action:@selector(askRange) forControlEvents:UIControlEventTouchUpInside];
 plus.accessibilityLabel=@"Add a range";self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithCustomView:plus];
}
- (void)rebuildMenu{
 self.title=@"Number Ranges";
 NSArray *ranges=[MBXFWSettings() objectForKey:MBX_FW_KEY_RANGES];
 NSMutableArray *rows=[NSMutableArray array];
 for(NSDictionary *r in ranges)
  [rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:[r objectForKey:@"prefix"],@"title",MBXFWActionName([r objectForKey:@"a"]),@"value",@"number",@"icon",[r objectForKey:@"prefix"],@"fwRange",@"edit",@"action",nil]];
 if(!rows.count)[rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"No ranges yet",@"title",@"Tap + to add one, e.g. +234 or +1900.",@"detail",@"number.square",@"icon",nil]];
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
 NSArray *ranges=[MBXFWSettings() objectForKey:MBX_FW_KEY_RANGES];
 __weak typeof(self) weak=self;
 MBXFWChooseAction(self,prefix,@"Every number starting with this is handled this way.",NO,@"Remove This Range",
  ^(NSString *action){
   NSMutableArray *next=[NSMutableArray array];for(NSDictionary *r in ranges)if(![[r objectForKey:@"prefix"] isEqual:prefix])[next addObject:r];
   NSDictionary *updated=MBXFWValidRange(prefix,action);if(updated)[next addObject:updated];
   if(!MBXFWSaveRanges(next))MBXComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];},
  ^{MBXConfirmWithButton(weak,@"Remove this range?",@"Numbers in this range are no longer affected by it.",@"Remove",^{
    NSMutableArray *next=[NSMutableArray array];for(NSDictionary *r in ranges)if(![[r objectForKey:@"prefix"] isEqual:prefix])[next addObject:r];
    if(!MBXFWSaveRanges(next))MBXComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];});});
}
- (void)askRange{
 UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Add a Range" message:@"Every number starting with this is handled the way you choose next. For example +234 for a whole country, or +1900 for a premium-rate block." preferredStyle:UIAlertControllerStyleAlert];
 [alert addTextFieldWithConfigurationHandler:^(UITextField *field){field.keyboardType=UIKeyboardTypePhonePad;field.placeholder=@"+234";field.autocorrectionType=UITextAutocorrectionTypeNo;}];
 [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
 __weak UIAlertController *weak=alert;__weak typeof(self) weakSelf=self;
 [alert addAction:[UIAlertAction actionWithTitle:@"Next" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){(void)a;
  NSString *norm=MBXFWNormalizedPrefix(weak.textFields.firstObject.text);
  if(!norm||norm.length<2){MBXComplete(weakSelf,NO,@"Not a usable prefix",@"Type at least a country code, such as +234.");return;}
  [weakSelf chooseActionForRange:norm];
 }]];
 [self presentViewController:alert animated:YES completion:nil];
}
@end

// ---- Blocked Senders (its own page, same shape as Numbers above) ----------------------------------------------------------------------------
@interface MBXMFSendersController : MBXMenuBase @property(nonatomic,strong) MBXFWContactDelegate *pickerDelegate; @end
@implementation MBXMFSendersController
- (NSString *)heroTitle{return @"Blocked Senders";}
- (NSString *)heroDetail{return @"Block a number or an iMessage or email address. Their texts never arrive.";}
- (void)viewDidLoad{
 [super viewDidLoad];
 UIButton *plus=[UIButton buttonWithType:UIButtonTypeSystem];
 [plus setImage:[UIImage systemImageNamed:@"plus" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
 plus.tintColor=MBXAccent();plus.frame=CGRectMake(0,0,44,44);[plus addTarget:self action:@selector(addSender) forControlEvents:UIControlEventTouchUpInside];
 plus.accessibilityLabel=@"Add a blocked sender";self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithCustomView:plus];
}
- (void)rebuildMenu{
 self.title=@"Blocked Senders";
 NSArray *entries=MBXMFEffective(MBXMessageFirewallFile(),MBX_MF_KEY_SENDERS);
 NSMutableArray *rows=[NSMutableArray array];
 for(NSDictionary *entry in entries){
  NSString *key=[entry objectForKey:@"k"];
  NSString *shown=[key hasPrefix:@"h:"]?([entry objectForKey:@"d"] ?: MBXMFDisplaySender(key,MBXFWRegionNow())):MBXPCLabelWithNumber(entry,MBXPCContactName(key),MBXFWRegionNow());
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
  MBXConfirmWithButton(self,@"Remove this sender?",@"Their texts go through normally again.",@"Remove",^{
   if(!MBXMFSaveSender(key,[row objectForKey:@"title"],NO))MBXComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];});
  return;
 }
 [super tableView:t didSelectRowAtIndexPath:p];
}
- (BOOL)addRaw:(NSString *)raw name:(NSString *)name quiet:(BOOL)quiet{
 if(MBXPCIsProtectedNumber(raw)){if(!quiet)MBXComplete(self,NO,@"Not allowed",@"Emergency numbers can’t be added.");return NO;}
 NSString *key=MBXMFSenderKey(raw,MBXFWRegionNow());
 if(!key){if(!quiet)MBXComplete(self,NO,@"Not usable",@"Type a phone number, or an iMessage/email handle.");return NO;}
 NSString *label=MBXPCNameOnly(name)?:([key hasPrefix:@"h:"]?[raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]:(MBXPCContactName(key)?:MBXPCFormat(key,MBXFWRegionNow())));
 if(!MBXMFSaveSender(key,label,YES)){if(!quiet)MBXComplete(self,NO,@"Couldn’t save",@"Nothing was changed.");return NO;}
 return YES;
}
- (void)addSender{
 __weak typeof(self) weak=self;
 MBXShieldChoice(self,@"Block a Sender",nil,[NSArray array],@"message.badge.filled.fill",1,[NSArray arrayWithObjects:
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
 self.pickerDelegate=[MBXFWContactDelegate new];
 __weak typeof(self) weak=self;
 self.pickerDelegate.done=^(NSArray<NSDictionary *> *numbers){
  NSInteger added=0,refused=0;for(NSDictionary *n in numbers){if([weak addRaw:[n objectForKey:@"number"] name:[n objectForKey:@"name"] quiet:YES])added++;else refused++;}
  [weak rebuildMenu];
  if(added||refused)MBXComplete(weak,added>0,added?@"Added":@"Not added",[NSString stringWithFormat:@"%ld number%@ added.%@",(long)added,added==1?@"":@"s",refused?[NSString stringWithFormat:@" %ld could not be read as a phone number.",(long)refused]:@""]);
 };
 picker.delegate=self.pickerDelegate;
 [self presentViewController:picker animated:YES completion:nil];
}
@end

// ---- Keyword Auto-Delete (its own page) ------------------------------------------------------------------------------------------------------
@interface MBXMFKeywordsController : MBXMenuBase @end
@implementation MBXMFKeywordsController
- (NSString *)heroTitle{return @"Keyword Auto-Delete";}
- (NSString *)heroDetail{return @"Texts containing any word or phrase below never arrive.";}
- (void)viewDidLoad{
 [super viewDidLoad];
 UIButton *plus=[UIButton buttonWithType:UIButtonTypeSystem];
 [plus setImage:[UIImage systemImageNamed:@"plus" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
 plus.tintColor=MBXAccent();plus.frame=CGRectMake(0,0,44,44);[plus addTarget:self action:@selector(askKeyword) forControlEvents:UIControlEventTouchUpInside];
 plus.accessibilityLabel=@"Add a keyword";self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithCustomView:plus];
}
- (void)rebuildMenu{
 self.title=@"Keyword Auto-Delete";
 NSArray *entries=MBXMFEffective(MBXMessageFirewallFile(),MBX_MF_KEY_KEYWORDS);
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
  MBXConfirmWithButton(self,@"Remove this keyword?",@"Messages containing it will start arriving normally again.",@"Remove",^{
   if(!MBXMFSaveKeyword(key,[row objectForKey:@"title"],NO))MBXComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];});
  return;
 }
 [super tableView:t didSelectRowAtIndexPath:p];
}
- (void)askKeyword{
 if(MBXMFEffective(MBXMessageFirewallFile(),MBX_MF_KEY_KEYWORDS).count>=MBX_MF_MAX_KEYWORDS){MBXComplete(self,NO,@"Limit reached",@"Remove one before adding another.");return;}
 UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Add a Keyword" message:@"A word or short phrase. Any text that contains it, anywhere, is deleted before it arrives." preferredStyle:UIAlertControllerStyleAlert];
 [alert addTextFieldWithConfigurationHandler:^(UITextField *field){field.placeholder=@"Word or phrase";field.autocorrectionType=UITextAutocorrectionTypeNo;}];
 [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
 __weak UIAlertController *weak=alert;__weak typeof(self) weakSelf=self;
 [alert addAction:[UIAlertAction actionWithTitle:@"Add" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){(void)a;
  NSString *raw=weak.textFields.firstObject.text;
  NSString *key=MBXMFKeywordKey(raw);
  if(!key){MBXComplete(weakSelf,NO,@"Not usable",@"Type at least one word.");return;}
  if(!MBXMFSaveKeyword(key,[raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet],YES))MBXComplete(weakSelf,NO,@"Couldn’t save",@"Nothing was changed.");
  [weakSelf rebuildMenu];
 }]];
 [self presentViewController:alert animated:YES completion:nil];
}
@end

// ---- Known Scam Patterns (its own page) -- Mikey's own 55-rule bundled scam detector, three switches, one per category -------------------------
@interface MBXMFPatternsController : MBXMenuBase @end
@implementation MBXMFPatternsController
- (NSString *)heroTitle{return @"Known Scam Patterns";}
- (NSString *)heroDetail{return @"Catches phishing, fake bank and delivery alerts, and gift-card and crypto scams.";}
- (BOOL)flag:(NSString *)key defaultValue:(BOOL)def{return MBXMFPatternCategoryOn(MBXMessageFirewallFile(),key,def);}
- (void)rebuildMenu{
 self.title=@"Known Scam Patterns";
 NSArray *rows=[NSArray arrayWithObjects:
  [NSDictionary dictionaryWithObjectsAndKeys:@"Scam Messages",@"title",@"Phishing, fake bank and delivery alerts, gift-card and crypto scams.",@"detail",@"exclamationmark.shield.fill",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MBXToneRose],@"tone",MBX_MF_KEY_PATTERNS_JUNK,@"switch",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Order & Shipping Confirmations",@"title",@"Off by default, so real orders are never deleted.",@"detail",@"shippingbox.fill",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MBXToneBlue],@"tone",MBX_MF_KEY_PATTERNS_TRANSACTION,@"switch",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Promotional Texts",@"title",@"Opt-in marketing with “reply STOP” language.",@"detail",@"tag.fill",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MBXToneViolet],@"tone",MBX_MF_KEY_PATTERNS_PROMOTION,@"switch",nil],nil];
 self.menuSections=[NSArray arrayWithObject:[NSDictionary dictionaryWithObjectsAndKeys:@"",@"title",rows,@"rows",
  @"A match is deleted before it arrives, with no notification.",@"footer",nil]];
 [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=[[self.menuSections[(NSUInteger)p.section] objectForKey:@"rows"] objectAtIndex:(NSUInteger)p.row];
 NSString *key=[row objectForKey:@"switch"];
 MBXPrismCell *cell=[self cardForEntry:row table:t];MBXClearChoiceViews(cell);
 if(key.length){
  BOOL def=[key isEqualToString:MBX_MF_KEY_PATTERNS_JUNK],on=[self flag:key defaultValue:def];__weak typeof(self) weak=self;
  cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];
  MBXAddChoiceButtons(cell,@[
   @{@"title":@"Off",@"on":@(!on),@"handler":^{[weak setPattern:key on:NO];}},
   @{@"title":@"On",@"on":@(on),@"handler":^{[weak setPattern:key on:YES];}}],(MBXTone)[row[@"tone"] integerValue]);
 }
 return cell;
}
- (void)setPattern:(NSString *)key on:(BOOL)on{
 if(!MBXMFSavePatternCategory(key,on))MBXComplete(self,NO,@"Couldn’t save",@"Your previous setting is kept.");
 [self rebuildMenu];
}
- (void)toggled:(MBXPrismSwitch *)toggle{
 if(!MBXMFSavePatternCategory(toggle.key,toggle.on)){
  [toggle setOn:!toggle.on animated:YES];MBXComplete(self,NO,@"Couldn’t save",@"Your previous setting is kept.");return;
 }
 [self rebuildMenu];
}
@end

// ---- Allowed Senders (its own page): a sender here is never blocked by any rule, whatever their texts say --------------------------------------
@interface MBXMFAllowedController : MBXMFSendersController @end
@implementation MBXMFAllowedController
- (NSString *)heroTitle{return @"Allowed Senders";}
- (NSString *)heroDetail{return @"These senders always get through, even if a keyword or scam pattern matches.";}
- (void)rebuildMenu{
 self.title=@"Allowed Senders";
 NSArray *entries=MBXMFEffective(MBXMessageFirewallFile(),MBX_MF_KEY_ALLOWED);
 NSMutableArray *rows=[NSMutableArray array];
 for(NSDictionary *entry in entries){
  NSString *key=[entry objectForKey:@"k"];
  NSString *shown=[key hasPrefix:@"h:"]?([entry objectForKey:@"d"] ?: MBXMFDisplaySender(key,MBXFWRegionNow())):MBXPCLabelWithNumber(entry,MBXPCContactName(key),MBXFWRegionNow());
  [rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:shown,@"title",@"Allowed",@"value",@"checkmark.circle.fill",@"icon",key,@"mfKey",@"edit",@"action",nil]];
 }
 if(!rows.count)[rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"No allowed senders yet",@"title",@"Tap + to add one, or tap Allow on a message in Blocked Texts.",@"detail",@"person.crop.circle.badge.checkmark",@"icon",nil]];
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
  MBXConfirmWithButton(self,@"Stop allowing this sender?",@"Their texts are checked against your rules again, like everyone else's.",@"Remove",^{
   if(!MBXMFSaveAllowed(key,[row objectForKey:@"title"],NO))MBXComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];});
  return;
 }
 [t deselectRowAtIndexPath:p animated:YES];
}
- (BOOL)addRaw:(NSString *)raw name:(NSString *)name quiet:(BOOL)quiet{
 NSString *key=MBXMFSenderKey(raw,MBXFWRegionNow());
 if(!key){if(!quiet)MBXComplete(self,NO,@"Not usable",@"Type a phone number, or an iMessage/email handle.");return NO;}
 NSString *label=MBXPCNameOnly(name)?:([key hasPrefix:@"h:"]?[raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]:(MBXPCContactName(key)?:MBXPCFormat(key,MBXFWRegionNow())));
 if(!MBXMFSaveAllowed(key,label,YES)){if(!quiet)MBXComplete(self,NO,@"Couldn’t save",@"Nothing was changed.");return NO;}
 return YES;
}
- (void)addSender{
 __weak typeof(self) weak=self;
 MBXShieldChoice(self,@"Allow a Sender",nil,[NSArray array],@"person.crop.circle.badge.checkmark",1,[NSArray arrayWithObjects:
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
// The two hooks keep this log in their own processes (Shared/MBXBlockLog.h); this screen only reads it. Everything stays on the phone.
static NSString *MBXBLWhoText(NSDictionary *entry,BOOL call){
 NSString *raw=[entry objectForKey:@"w"];
 if(![raw isKindOfClass:NSString.class]||!raw.length)return call?@"No caller ID":@"Unknown sender";
 NSString *region=MBXFWRegionNow();
 NSString *key=call?MBXPCKey(raw,region):MBXMFSenderKey(raw,region);
 if(key.length&&![key hasPrefix:@"h:"]){NSString *name=MBXPCContactName(key);return name.length?name:MBXPCFormat(key,region);}
 return raw;
}
@interface MBXBlockedLogController : MBXTileListBase <UISearchResultsUpdating>
@property(nonatomic,strong) UISearchController *search;
@property(nonatomic,strong) NSTimer *timer;
- (BOOL)isCalls;
@end
@implementation MBXBlockedLogController
- (BOOL)isCalls{return NO;}
- (NSString *)heroTitle{return self.isCalls?@"Blocked Calls":@"Blocked Texts";}
- (NSString *)heroDetail{return self.isCalls?@"Every call stopped, newest first. Tap one to always allow or block it.":@"Every text your rules stopped, newest first, with who sent it and why. Tap one to always allow that sender. Kept on this phone only.";}
- (NSString *)heroSymbol{return self.isCalls?@"phone.down.fill":@"message.badge.filled.fill";}
- (MBXTone)heroTone{return self.isCalls?MBXToneRose:MBXToneBlue;}
- (NSArray<NSString *> *)segmentTitles{return @[@"Today",@"7 Days",@"All"];}
- (NSArray<NSDictionary *> *)tileSpecs{
 return @[
  @{@"label":@"Blocked",@"tone":@(self.isCalls?MBXToneRose:MBXToneBlue),@"symbol":self.isCalls?@"phone.down.fill":@"message.badge.filled.fill"},
  @{@"label":self.isCalls?@"Numbers":@"Senders",@"tone":@(MBXToneViolet),@"symbol":@"person.2.fill"},
  @{@"label":@"Repeats",@"tone":@(MBXToneGreen),@"symbol":@"arrow.triangle.2.circlepath"},
 ];
}
- (NSArray *)entriesInRange{
 NSArray *all=MBXBLVisible(self.isCalls,MBXBlockLogFile());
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
 clear.tintColor=MBXAccent();clear.frame=CGRectMake(0,0,44,44);[clear addTarget:self action:@selector(askClear) forControlEvents:UIControlEventTouchUpInside];
 clear.accessibilityLabel=@"Clear the History";self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithCustomView:clear];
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
 MBXConfirmWithButton(self,self.isCalls?@"Clear the call history?":@"Clear the text history?",@"This only clears this list. Your rules, allowed senders and the all-time count are not changed.",@"Clear",^{
  if(!MBXBLClear(weak.isCalls,MBXBlockLogFile()))MBXComplete(weak,NO,@"Couldn’t clear",@"Nothing was changed.");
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
- (MBXTone)toneForEntry:(NSDictionary *)e{
 NSString *r=[e objectForKey:@"r"];
 if([r isEqual:@"keyword"])return MBXToneBlue;
 if([r isEqual:@"pattern"]||[r isEqual:@"junk"]||[r isEqual:@"link"]||[r isEqual:@"reported"])return MBXToneViolet;
 return MBXToneRose;
}
- (BOOL)entry:(NSDictionary *)e matches:(NSString *)q{
 if(!q.length)return YES;
 NSString *hay=[[NSString stringWithFormat:@"%@ %@ %@ %@ %@",MBXBLWhoText(e,self.isCalls),[e objectForKey:@"w"]?:@"",[e objectForKey:@"b"]?:@"",MBXBLReasonText(e),self.isCalls?MBXBLActionText([e objectForKey:@"a"]):@""] lowercaseString];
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
  NSString *clock=MBXTileClock([[e objectForKey:@"t"] doubleValue]);
  NSString *body=[e objectForKey:@"b"];
  NSMutableArray *lines=[NSMutableArray array];
  if(!call)[lines addObject:body.length?[NSString stringWithFormat:@"“%@”",[self flat:body limit:110]]:@"Message text not saved"];
  [lines addObject:call?[NSString stringWithFormat:@"%@ · %@",MBXBLActionText([e objectForKey:@"a"]),MBXBLReasonText(e)]:MBXBLReasonText(e)];
  [rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:MBXBLWhoText(e,call),@"title",[lines componentsJoinedByString:@"\n"],@"detail",
   n>1?[NSString stringWithFormat:@"×%ld · %@",(long)n,clock]:clock,@"value",call?@"phone.down.fill":@"message.badge.filled.fill",@"icon",
   @YES,@"accent",[NSNumber numberWithInteger:[self toneForEntry:e]],@"tone",MBXBLEntryId(e),@"logId",nil]];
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
 for(NSDictionary *e in self.entriesInRange)if([MBXBLEntryId(e) isEqual:logId]){[self offerActionsForEntry:e];return;}
}
- (void)offerActionsForEntry:(NSDictionary *)e{
 BOOL call=self.isCalls;__weak typeof(self) weak=self;
 NSString *who=MBXBLWhoText(e,call),*raw=[e objectForKey:@"w"],*body=[e objectForKey:@"b"],*logId=MBXBLEntryId(e);
 NSDateFormatter *f=[NSDateFormatter new];f.dateStyle=NSDateFormatterMediumStyle;f.timeStyle=NSDateFormatterShortStyle;
 NSMutableArray *facts=[NSMutableArray array];
 [facts addObject:@[call?@"Number":@"From",raw.length?who:(call?@"No caller ID":@"Unknown sender")]];
 [facts addObject:@[@"When",[f stringFromDate:[NSDate dateWithTimeIntervalSince1970:[[e objectForKey:@"t"] doubleValue]]]]];
 [facts addObject:@[@"Why",MBXBLReasonText(e)]];
 if(call)[facts addObject:@[@"Done",MBXBLActionText([e objectForKey:@"a"])]];
 else if(body.length)[facts addObject:@[@"Message",body]];
 NSInteger n=[[e objectForKey:@"n"] integerValue];if(n>1)[facts addObject:@[@"Seen",[NSString stringWithFormat:@"%ld times in a row",(long)n]]];
 NSString *region=MBXFWRegionNow();
 NSString *key=raw.length?(call?MBXPCKey(raw,region):MBXMFSenderKey(raw,region)):nil;
 NSMutableArray *actions=[NSMutableArray array];
 void(^remove)(void)=^{if(!MBXBLHide(call,MBXBlockLogFile(),logId))MBXComplete(weak,NO,@"Couldn’t remove",@"Nothing was changed.");[weak rebuildMenu];[weak updateTiles];};
 if(key.length&&call){
  [actions addObject:@{@"title":@"Always Allow This Number",@"style":@"primary",@"handler":^{
   BOOL allowed=MBXFWSaveEntry(key,who,MBX_FW_ACTION_ALLOW,YES);if(allowed)MBXCommunitySend(@"/notspam",key);
   if(allowed)MBXComplete(weak,YES,@"Allowed",@"Calls from this number ring normally from now on.");else MBXComplete(weak,NO,@"Couldn’t save",@"Nothing was changed.");}}];
  [actions addObject:@{@"title":@"Block This Number",@"style":@"secondary",@"handler":^{
   if(MBXFWSaveEntry(key,who,MBX_PC_ACTION_DECLINE,YES))MBXComplete(weak,YES,@"Blocked",@"Calls from this number are declined from now on.");else MBXComplete(weak,NO,@"Couldn’t save",@"Nothing was changed.");}}];
 }else if(key.length){
  [actions addObject:@{@"title":@"Always Allow This Sender",@"style":@"primary",@"handler":^{
   BOOL ok=MBXMFSaveAllowed(key,who,YES);if(ok)MBXMFSaveSender(key,who,NO);
   if(ok)MBXComplete(weak,YES,@"Allowed",@"Texts from this sender arrive normally from now on. The text you see here was already stopped and is not restored.");else MBXComplete(weak,NO,@"Couldn’t save",@"Nothing was changed.");}}];
  if(![[e objectForKey:@"r"] isEqual:@"sender"])
   [actions addObject:@{@"title":@"Block This Sender",@"style":@"secondary",@"handler":^{
    BOOL ok=MBXMFSaveSender(key,who,YES);if(ok)MBXMFSaveAllowed(key,who,NO);
    if(ok)MBXComplete(weak,YES,@"Blocked",@"Every text from this sender is blocked from now on.");else MBXComplete(weak,NO,@"Couldn’t save",@"Nothing was changed.");}}];
  NSString *kw=[[e objectForKey:@"r"] isEqual:@"keyword"]?[e objectForKey:@"x"]:nil;
  if(kw.length)[actions addObject:@{@"title":[NSString stringWithFormat:@"Stop Blocking “%@”",kw],@"style":@"secondary",@"handler":^{
   if(MBXMFSaveKeyword(kw,kw,NO))MBXComplete(weak,YES,@"Keyword removed",@"Texts containing it arrive normally again.");else MBXComplete(weak,NO,@"Couldn’t save",@"Nothing was changed.");}}];
 }
 if(!call&&body.length)[actions addObject:@{@"title":@"Copy Message",@"style":@"secondary",@"handler":^{UIPasteboard.generalPasteboard.string=body;MBXComplete(weak,YES,@"Copied",@"The message text is on your clipboard.");}}];
 [actions addObject:@{@"title":@"Remove From History",@"style":@"destructive",@"handler":remove}];
 [actions addObject:@{@"title":@"Cancel",@"style":@"cancel"}];
 MBXShieldChoice(self,who,nil,facts,call?@"phone.down.fill":@"message.badge.filled.fill",call?2:1,actions);
}
@end
@interface MBXBlockedCallsController : MBXBlockedLogController @end
@implementation MBXBlockedCallsController
- (BOOL)isCalls{return YES;}
@end
@interface MBXBlockedTextsController : MBXBlockedLogController @end
@implementation MBXBlockedTextsController
- (BOOL)isCalls{return NO;}
@end

// ---- Overview (the only screen most people ever open) ----------------------------------------------------------------------------------------
@interface MBXFirewallController : MBXTileListBase @end
@implementation MBXFirewallController
- (NSString *)heroTitle{return @"Protection Center";}
- (NSString *)heroDetail{return [NSString stringWithFormat:@"Call Blocking and Text Blocking. %ld of %ld protections are on.",(long)self.protectionsOnCount,(long)self.protectionsTotalCount];}
- (NSString *)heroSymbol{return @"shield.lefthalf.filled";}
- (MBXTone)heroTone{return MBXToneGreen;}
// Two real, all-time counters (Shared/MBXProtectionStats.h -- bumped once per call/message actually blocked, read
// back here over the same sandbox-safe mailbox the rest of the call service's diagnostics already use) plus a
// protection score: how many of the protections below are actually switched on right now, out of how many exist.
// No fabricated numbers: a protection that has never blocked anything shows 0, honestly, until it has.
- (NSArray<NSDictionary *> *)tileSpecs{
 return @[
  @{@"label":@"Calls Blocked",@"tone":@(MBXToneRose),@"symbol":@"phone.down.fill"},
  @{@"label":@"Texts Blocked",@"tone":@(MBXToneBlue),@"symbol":@"message.badge.filled.fill"},
  @{@"label":@"Protections On",@"tone":@(MBXToneGreen),@"symbol":@"checkmark.shield.fill"},
 ];
}
// How many of the protections below are switched on right now, out of how many exist -- the number a tile can show
// (MBXCountUp only ever animates a plain integer; "out of N" lives in the hero detail text instead, not the tile).
- (NSInteger)protectionsOnCount{
 NSDictionary *settings=MBXFWSettings();
 NSArray *onKeys=@[MBX_FW_KEY_SWITCH,MBX_FW_KEY_ALLOWLIST,MBX_FW_KEY_INTL_BLOCK,MBX_FW_KEY_JUNKCALLERS_ON];
 NSInteger on=0;for(NSString *k in onKeys)if([[settings objectForKey:k] boolValue])on++;
 if(MBXMFSwitchOn(MBXMessageFirewallFile()))on++;
 if(MBXMFPatternCategoryOn(MBXMessageFirewallFile(),MBX_MF_KEY_PATTERNS_JUNK,YES))on++;
 return on;
}
- (NSInteger)protectionsTotalCount{return 6;}
- (NSArray<NSString *> *)tileValueTexts{
 return @[
  [NSString stringWithFormat:@"%llu",(unsigned long long)MBXPSCallsBlocked()],
  [NSString stringWithFormat:@"%llu",(unsigned long long)MBXPSMessagesBlocked()],
  [NSString stringWithFormat:@"%ld",(long)self.protectionsOnCount],
 ];
}
- (void)tapTile:(NSInteger)index{
 if(index==0&&self.navigationController)[self.navigationController pushViewController:[MBXBlockedCallsController new] animated:YES];
 else if(index==1&&self.navigationController)[self.navigationController pushViewController:[MBXBlockedTextsController new] animated:YES];
}
- (BOOL)flag:(NSString *)key{
 if([key isEqualToString:MBX_MF_KEY_SWITCH])return MBXMFSwitchOn(MBXMessageFirewallFile());
 if([key isEqualToString:MBX_MF_KEY_LOGBODIES]||[key isEqualToString:MBX_MF_KEY_NOTIFY_ON])return MBXMFPatternCategoryOn(MBXMessageFirewallFile(),key,YES);
 return [[MBXFWSettings() objectForKey:key] boolValue];
}
- (void)rebuildMenu{
 self.title=@"Protection Center";
 NSDictionary *settings=MBXFWSettings();
 BOOL allowList=[[settings objectForKey:MBX_FW_KEY_ALLOWLIST] boolValue];
 BOOL intlOn=[[settings objectForKey:MBX_FW_KEY_INTL_BLOCK] boolValue];
 NSString *unknownAction=[settings objectForKey:MBX_FW_KEY_UNKNOWN_ACTION];
 NSUInteger numbers=MBXFWEntries(MBXFirewallFile()).count,ranges=[[settings objectForKey:MBX_FW_KEY_RANGES] count];
 NSUInteger senders=MBXMFEffective(MBXMessageFirewallFile(),MBX_MF_KEY_SENDERS).count,keywords=MBXMFEffective(MBXMessageFirewallFile(),MBX_MF_KEY_KEYWORDS).count;

 NSMutableArray *topRows=[NSMutableArray arrayWithObjects:
  [NSDictionary dictionaryWithObjectsAndKeys:@"Call Blocking",@"title",@"Turns every rule on this screen on or off at once.",@"detail",@"shield.lefthalf.filled",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MBXToneGreen],@"tone",MBX_FW_KEY_SWITCH,@"switch",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Allow List Mode",@"title",allowList?@"Only your own numbers ring":@"Off: the rules below apply on their own.",@"detail",@"checklist",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MBXToneViolet],@"tone",MBX_FW_KEY_ALLOWLIST,@"switch",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Blocked Calls",@"title",MBXBLVisible(YES,MBXBlockLogFile()).count?[NSString stringWithFormat:@"%lu in the log",(unsigned long)MBXBLVisible(YES,MBXBlockLogFile()).count]:@"Nothing blocked yet",@"detail",@"phone.down.fill",@"icon",@"MBXBlockedCallsController",@"page",@"openPage",@"action",nil],nil];
 if(allowList)[topRows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Everyone Else",@"title",MBXFWActionName([settings objectForKey:MBX_FW_KEY_DEFAULT_ACTION]),@"value",@"person.fill.questionmark",@"icon",@"chooseDefault",@"action",nil]];

 NSMutableArray *ruleRows=[NSMutableArray arrayWithObjects:
  [NSDictionary dictionaryWithObjectsAndKeys:@"Numbers",@"title",numbers?[NSString stringWithFormat:@"%lu added",(unsigned long)numbers]:@"None yet",@"detail",@"phone.fill",@"icon",@"MBXFWNumbersController",@"page",@"openPage",@"action",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"No Caller ID",@"title",unknownAction.length?MBXFWActionName(unknownAction):@"No rule",@"value",@"questionmark.circle",@"icon",@"chooseUnknown",@"action",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Block International Numbers",@"title",@"Any number whose country code is not your own.",@"detail",@"globe",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MBXToneBlue],@"tone",MBX_FW_KEY_INTL_BLOCK,@"switch",nil],nil];
 if(intlOn)[ruleRows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"International Action",@"title",MBXFWActionName([settings objectForKey:MBX_FW_KEY_INTL_ACTION]),@"value",@"globe.badge.chevron.backward",@"icon",@"chooseIntl",@"action",nil]];
 {NSUInteger appCount=[[[NSDictionary dictionaryWithContentsOfFile:MBXFirewallFile()] objectForKey:@"FirewallAppCalls"] count];[ruleRows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Block VoIP Calls",@"title",appCount?[NSString stringWithFormat:@"%lu chosen",(unsigned long)appCount]:@"None chosen",@"detail",@"phone.arrow.down.left",@"icon",@"MBXFWAppCallsController",@"page",@"openPage",@"action",nil]];}
 [ruleRows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Number Ranges",@"title",ranges?[NSString stringWithFormat:@"%lu added",(unsigned long)ranges]:@"None yet",@"detail",@"number.square",@"icon",@"MBXFWRangesController",@"page",@"openPage",@"action",nil]];
 [ruleRows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Notify Me",@"title",@"Alerts you when a call is blocked. Private Calls stay silent.",@"detail",@"bell.badge.fill",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MBXToneAmber],@"tone",MBX_FW_KEY_NOTIFY_ON,@"switch",nil]];
 BOOL junkCallersOn=[[settings objectForKey:MBX_FW_KEY_JUNKCALLERS_ON] boolValue];
 [ruleRows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Known Scammers",@"title",@"Over a million known spam callers, kept up to date automatically.",@"detail",@"phone.down.fill",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MBXToneRose],@"tone",MBX_FW_KEY_JUNKCALLERS_ON,@"switch",nil]];
 if(junkCallersOn)[ruleRows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Known Scammers Action",@"title",MBXFWActionName([settings objectForKey:MBX_FW_KEY_JUNKCALLERS_ACTION]),@"value",@"phone.down.circle",@"icon",@"chooseJunkCallers",@"action",nil]];
 if(junkCallersOn){
  [ruleRows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Community Reports",@"title",@"Numbers other people reported. Older reports may have changed hands.",@"detail",@"person.3.fill",@"icon",[NSNumber numberWithInteger:MBXToneAmber],@"tone",MBX_FW_KEY_JUNKREPORTED_ON,@"switch",nil]];
  [ruleRows addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Check a Number",@"title",@"See whether a number is on the list.",@"detail",@"magnifyingglass",@"icon",@"checkJunkNumber",@"action",nil]];
 }

 BOOL patternsJunkOn=MBXMFPatternCategoryOn(MBXMessageFirewallFile(),MBX_MF_KEY_PATTERNS_JUNK,YES);
 NSMutableArray *messageRows=[NSMutableArray arrayWithObjects:
  [NSDictionary dictionaryWithObjectsAndKeys:@"Text Blocking",@"title",@"Turns sender blocking, keyword auto-delete and scam patterns on or off at once.",@"detail",@"message.badge.filled.fill",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MBXToneGreen],@"tone",MBX_MF_KEY_SWITCH,@"switch",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Blocked Texts",@"title",MBXBLVisible(NO,MBXBlockLogFile()).count?[NSString stringWithFormat:@"%lu in the log",(unsigned long)MBXBLVisible(NO,MBXBlockLogFile()).count]:@"Nothing blocked yet",@"detail",@"message.badge.filled.fill",@"icon",@"MBXBlockedTextsController",@"page",@"openPage",@"action",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Blocked Senders",@"title",senders?[NSString stringWithFormat:@"%lu added",(unsigned long)senders]:@"None yet",@"detail",@"person.crop.circle.badge.xmark",@"icon",@"MBXMFSendersController",@"page",@"openPage",@"action",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Allowed Senders",@"title",MBXMFEffective(MBXMessageFirewallFile(),MBX_MF_KEY_ALLOWED).count?[NSString stringWithFormat:@"%lu added",(unsigned long)MBXMFEffective(MBXMessageFirewallFile(),MBX_MF_KEY_ALLOWED).count]:@"None yet",@"detail",@"person.crop.circle.badge.checkmark",@"icon",@"MBXMFAllowedController",@"page",@"openPage",@"action",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Keyword Auto-Delete",@"title",keywords?[NSString stringWithFormat:@"%lu added",(unsigned long)keywords]:@"None yet",@"detail",@"text.badge.xmark",@"icon",@"MBXMFKeywordsController",@"page",@"openPage",@"action",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Known Scam Patterns",@"title",patternsJunkOn?@"Scam detector on":@"Off",@"detail",@"exclamationmark.shield.fill",@"icon",@"MBXMFPatternsController",@"page",@"openPage",@"action",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Keep Message Text",@"title",@"Off - only who sent it is saved, never the text.",@"detail",@"text.quote",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MBXToneBlue],@"tone",MBX_MF_KEY_LOGBODIES,@"switch",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Notify Me",@"title",@"Alerts you when a text is blocked. Private Texts stay silent.",@"detail",@"bell.badge.fill",@"icon",@YES,@"accent",[NSNumber numberWithInteger:MBXToneAmber],@"tone",MBX_MF_KEY_NOTIFY_ON,@"switch",nil],nil];

 self.menuSections=[NSArray arrayWithObjects:
  [NSDictionary dictionaryWithObjectsAndKeys:@"CALLS",@"title",topRows,@"rows",
   @"Mute silences the ringer, Decline rejects at once, Hang up answers and ends immediately.",@"footer",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"RULES",@"title",ruleRows,@"rows",
   @"Only normal phone calls are affected. Emergency calls and FaceTime are never touched.",@"footer",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"MESSAGES",@"title",messageRows,@"rows",
   @"Blocked texts never arrive. No notification and no badge. Only iMessage and SMS are checked.",@"footer",nil],nil];
 [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];[self updateTiles];}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=[[self.menuSections[(NSUInteger)p.section] objectForKey:@"rows"] objectAtIndex:(NSUInteger)p.row];
 NSString *key=[row objectForKey:@"switch"];
 MBXPrismCell *cell=[self cardForEntry:row table:t];
 if(key.length){
  MBXPrismSwitch *toggle=[MBXPrismSwitch new];toggle.key=key;toggle.onTintColor=MBXAccent();toggle.on=[self flag:key];
  [toggle addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
  cell.mybAccessoryView=toggle;cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];
 }
 return cell;
}
- (void)toggled:(MBXPrismSwitch *)toggle{
 BOOL ok=[toggle.key isEqualToString:MBX_MF_KEY_SWITCH]?MBXMFSaveSwitch(toggle.on):((([toggle.key isEqualToString:MBX_MF_KEY_LOGBODIES]||[toggle.key isEqualToString:MBX_MF_KEY_NOTIFY_ON])?MBXMFSavePatternCategory(toggle.key,toggle.on):MBXFWSaveSettings([NSDictionary dictionaryWithObject:[NSNumber numberWithBool:toggle.on] forKey:toggle.key])));
 if(!ok){[toggle setOn:!toggle.on animated:YES];MBXComplete(self,NO,@"Couldn’t save",@"Your previous setting is kept.");return;}
 [self rebuildMenu];[self updateTiles];
}
- (void)chooseDefault{
 __weak typeof(self) weak=self;
 MBXFWChooseAction(self,@"Everyone Else",@"Applied to any call from a number not on your Numbers list, while Allow List Mode is on.",NO,nil,
  ^(NSString *action){if(!MBXFWSaveSettings([NSDictionary dictionaryWithObject:action forKey:MBX_FW_KEY_DEFAULT_ACTION]))MBXComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];},nil);
}
- (void)chooseUnknown{
 __weak typeof(self) weak=self;
 void(^save)(NSString *)=^(NSString *action){if(!MBXFWSaveSettings([NSDictionary dictionaryWithObject:action forKey:MBX_FW_KEY_UNKNOWN_ACTION]))MBXComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];};
 MBXShieldChoice(self,@"No Caller ID",@"Applied to a call that arrives with no number at all. Choose No Rule to leave it alone.",[NSArray array],@"questionmark.circle",1,[NSArray arrayWithObjects:
  [NSDictionary dictionaryWithObjectsAndKeys:@"Mute",@"title",@"primary",@"style",^{save(MBX_PC_ACTION_MUTE);},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Decline",@"title",@"secondary",@"style",^{save(MBX_PC_ACTION_DECLINE);},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Hang up",@"title",@"secondary",@"style",^{save(MBX_PC_ACTION_HANGUP);},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"No Rule",@"title",@"secondary",@"style",^{save(@"");},@"handler",nil],
  [NSDictionary dictionaryWithObjectsAndKeys:@"Cancel",@"title",@"cancel",@"style",nil],nil]);
}
- (void)chooseIntl{
 __weak typeof(self) weak=self;
 MBXFWChooseAction(self,@"International Action",@"Applied to a number whose country code is not your own, while Block International Numbers is on.",NO,nil,
  ^(NSString *action){if(!MBXFWSaveSettings([NSDictionary dictionaryWithObject:action forKey:MBX_FW_KEY_INTL_ACTION]))MBXComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];},nil);
}
// Looks a number up in the list this phone is actually using: the one the update job installed, or the one shipped in the package before the first update.
- (void)checkJunkNumber{
 UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Check a Number" message:@"Type it the way it shows when they call. Include the country code for a number from abroad." preferredStyle:UIAlertControllerStyleAlert];
 [alert addTextFieldWithConfigurationHandler:^(UITextField *field){field.placeholder=@"+1 415 555 0101";field.keyboardType=UIKeyboardTypePhonePad;}];
 __weak typeof(self) weak=self;__weak UIAlertController *weakAlert=alert;
 [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
 [alert addAction:[UIAlertAction actionWithTitle:@"Check" style:UIAlertActionStyleDefault handler:^(UIAlertAction *unused){(void)unused;
  NSString *typed=weakAlert.textFields.firstObject.text?:@"";
  NSString *key=MBXPCKey(typed,MBXFWRegionNow());
  uint64_t number=key.length?mybjci_number(key.UTF8String):0;
  if(!number){[weak showMessage:@"Not a phone number" detail:@"Enter the number with its country code, for example +1 415 555 0101."];return;}
  MBXJCIndex live,priv;memset(&live,0,sizeof live);memset(&priv,0,sizeof priv);
  BOOL haveLive=mybjci_open(MBXMobileFile([@"/" stringByAppendingString:[MBX_FEED_LIVE_DIR stringByAppendingPathComponent:MBX_FEED_CALLERS_FILE]]).fileSystemRepresentation,&live);
  BOOL havePriv=mybjci_open(MBXMobileFile(@MBXJCI_PRIVATE_PATH).fileSystemRepresentation,&priv);
  if(!haveLive&&!havePriv){[weak showMessage:@"List unavailable" detail:@"No caller list is installed yet. Use Check for Updates in Backup, Restore & Updates to download the shared list."];return;}
  int found=mybjci_lookup_both(haveLive?&live:NULL,havePriv?&priv:NULL,number);if(haveLive)mybjci_close(&live);if(havePriv)mybjci_close(&priv);
  BOOL commOn=[[MBXFWSettings() objectForKey:MBX_FW_KEY_JUNKREPORTED_ON] boolValue];
  if(found==MBXJCI_NOTLISTED){for(NSString *path in @[[@"/" stringByAppendingString:[MBX_FEED_LIVE_DIR stringByAppendingPathComponent:MBX_FEED_COMMUNITY_FILE]],@MBXJCI_PRIVATE_COMMUNITY_PATH]){MBXJCIndex comm;memset(&comm,0,sizeof comm);if(mybjci_open(MBXMobileFile(path).fileSystemRepresentation,&comm)){if(mybjci_lookup(&comm,number)!=MBXJCI_NOTLISTED)found=MBXJCI_REPORTED;mybjci_close(&comm);}if(found==MBXJCI_REPORTED)break;}}
  [weak showMessage:found==MBXJCI_JUNK?@"Known scammer":found==MBXJCI_REPORTED?@"Community report":@"Not on the list" detail:found==MBXJCI_JUNK?[key stringByAppendingString:@" is on the Known Scammers list."]:found==MBXJCI_REPORTED?[key stringByAppendingString:commOn?@" is in Community Reports and is blocked.":@" is in Community Reports. It is blocked only while Community Reports is on."]:[key stringByAppendingString:@" is not on the list."]];
 }]];
 [self presentViewController:alert animated:YES completion:nil];
}
- (void)chooseJunkCallers{
 __weak typeof(self) weak=self;
 MBXFWChooseAction(self,@"Known Junk Callers",@"Applied to any number on the known spam-caller list, as long as that number isn't already on your own Numbers list or covered by a rule above.",NO,nil,
  ^(NSString *action){if(!MBXFWSaveSettings([NSDictionary dictionaryWithObject:action forKey:MBX_FW_KEY_JUNKCALLERS_ACTION]))MBXComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];},nil);
}
@end

// ---- The two pages the main screen opens ------------------------------------------------------------------------------------------------------
// Call Screening and Message Filter are the same engines as before, each on its own page with a compact overview on top. Three numbers are kept apart:
// actions (what MYbloXX really did), your own rules, and the size of the shared list. A reported caller that rang through is never an action.
static NSUInteger TodayCount(BOOL calls){
 double start=[NSCalendar.currentCalendar startOfDayForDate:NSDate.date].timeIntervalSince1970;NSUInteger n=0;
 for(NSDictionary *e in MBXBLVisible(calls,MBXBlockLogFile()))if([e[@"t"] doubleValue]>=start)n+=MAX(1,[e[@"n"] integerValue]);return n;
}

// MYXX Shield: one screen for everything that stops junk. Three tiles switch the view (Overview, Calls, Texts). The protection meter shows how much is on guard.
// Call Blocking and Text Blocking are the two bars: each has its own on/off switch and opens, in place, the settings that used to live on separate pages.
// Under them is one feed of what was stopped, newest first. A tap on a feed item opens the full list for details and Undo. Nothing is shown twice.

// What is on guard right now, read from the switches and the files themselves. Level: Off (both bars off), Low (texts only, or calls without the known list),
// Medium (Known Scammers), Maximum (Known Scammers and Community Reports). The count is every number and rule that is actually active at that level.
static unsigned long long ShieldIndexCount(NSString *file,BOOL private,unsigned long long *reportedOut){
 MBXJCIndex ix;memset(&ix,0,sizeof ix);
 NSString *path=private?([file isEqual:@"/community-private"]?@MBXJCI_PRIVATE_COMMUNITY_PATH:@MBXJCI_PRIVATE_PATH):[@"/" stringByAppendingString:[MBX_FEED_LIVE_DIR stringByAppendingPathComponent:file]];
 if(!mybjci_open(MBXMobileFile(path).fileSystemRepresentation,&ix))return 0;
 unsigned long long known=ix.junk;if(reportedOut)*reportedOut+=ix.reported;mybjci_close(&ix);return known;
}
static unsigned long long ShieldRuleCount(void){
 static NSString *stamp;static unsigned long long cached;
 NSString *path=MBXMobileFile([@"/" stringByAppendingString:[MBX_FEED_LIVE_DIR stringByAppendingPathComponent:MBX_FEED_RULES_FILE]]),*now=MBXFeedStamp(path);
 if(stamp&&[stamp isEqual:now])return cached;
 NSData *data=[NSData dataWithContentsOfFile:path];long long v=0;NSArray *rules=MBXFeedCompileRules(data,&v);
 stamp=now;cached=rules.count?rules.count:54;return cached;
}
static void ShieldState(NSInteger *levelOut,unsigned long long *countOut){
 // Opening the big caller lists is the slow part, and the answer only changes when a setting or an update does: keep it for a few seconds.
 static NSInteger keptLevel;static unsigned long long keptCount;static CFAbsoluteTime keptAt;static NSDictionary *keptSettings;
 NSDictionary *settings=MBXFWSettings();
 if(keptAt&&CFAbsoluteTimeGetCurrent()-keptAt<4&&[keptSettings isEqual:settings]){*levelOut=keptLevel;*countOut=keptCount;return;}
 BOOL calls=[[settings objectForKey:MBX_FW_KEY_SWITCH] boolValue],texts=MBXMFSwitchOn(MBXMessageFirewallFile());
 BOOL known=calls&&[[settings objectForKey:MBX_FW_KEY_JUNKCALLERS_ON] boolValue],community=known&&[[settings objectForKey:MBX_FW_KEY_JUNKREPORTED_ON] boolValue];
 unsigned long long n=0,legacyCommunity=0;
 if(calls){n+=MBXFWEntries(MBXFirewallFile()).count+[[settings objectForKey:MBX_FW_KEY_RANGES] count];}
 if(known){n+=ShieldIndexCount(MBX_FEED_CALLERS_FILE,NO,&legacyCommunity)+ShieldIndexCount(nil,YES,&legacyCommunity);}
 if(community){n+=legacyCommunity+ShieldIndexCount(MBX_FEED_COMMUNITY_FILE,NO,NULL)+ShieldIndexCount(@"/community-private",YES,NULL);}
 if(texts){n+=MBXMFEffective(MBXMessageFirewallFile(),MBX_MF_KEY_SENDERS).count+MBXMFEffective(MBXMessageFirewallFile(),MBX_MF_KEY_KEYWORDS).count+ShieldRuleCount();}
 *levelOut=(!calls&&!texts)?0:community?3:known?2:1;
 *countOut=(!calls&&!texts)?0:n;
 keptLevel=*levelOut;keptCount=*countOut;keptAt=CFAbsoluteTimeGetCurrent();keptSettings=[settings copy];
}

BOOL MBXShieldMasterOn(NSInteger kind);
// Call protection level: a ring that sweeps round as more is on guard, the number of numbers and rules on guard counting up in the middle of the card, and three
// pills (Basic, Strong, Maximum) that set the level when tapped. Reduce Motion shows the ring and the number at once.
@interface MBXShieldMeter : UIView
@property(nonatomic,strong) UILabel *levelLabel,*countLabel,*captionLabel;
@property(nonatomic,strong) CAShapeLayer *ringTrack,*ringFill;@property(nonatomic,strong) CAGradientLayer *glow;
@property(nonatomic,strong) UIView *ringBox;@property(nonatomic,strong) UIImageView *ringIcon;
@property(nonatomic,strong) NSArray<UIButton *> *pills;@property(nonatomic,strong) UIActivityIndicatorView *spin;
@property(nonatomic,assign) NSInteger lastLevel;@property(nonatomic,assign) long long lastCount;@property(nonatomic,assign) CGFloat shown;
@property(nonatomic,strong) NSTimer *poll;
@property(nonatomic,assign) BOOL computing,again;
@property(nonatomic,copy) void(^onChange)(void);
- (void)refresh;
@end
@implementation MBXShieldMeter
static NSArray<UIColor *> *MBXLevelColors(void){return @[MBXMuted(),MBXToneColor(MBXToneAmber),MBXToneColor(MBXToneBlue),MBXToneColor(MBXToneGreen)];}
- (instancetype)initWithFrame:(CGRect)frame{
 if(!(self=[super initWithFrame:frame]))return nil;
 self.lastLevel=-1;
 self.backgroundColor=MBXPanel();self.layer.cornerRadius=24;self.layer.cornerCurve=kCACornerCurveContinuous;self.layer.borderWidth=1;self.layer.borderColor=[UIColor colorWithWhite:1 alpha:.08].CGColor;self.clipsToBounds=YES;
 self.glow=[CAGradientLayer layer];self.glow.startPoint=CGPointMake(0,0);self.glow.endPoint=CGPointMake(1,1);self.glow.colors=@[(id)[UIColor colorWithWhite:1 alpha:.06].CGColor,(id)UIColor.clearColor.CGColor];[self.layer insertSublayer:self.glow atIndex:0];
 self.ringBox=[UIView new];self.ringBox.userInteractionEnabled=NO;
 self.ringTrack=[CAShapeLayer layer];self.ringTrack.fillColor=nil;self.ringTrack.strokeColor=[UIColor colorWithWhite:1 alpha:.09].CGColor;self.ringTrack.lineWidth=10;self.ringTrack.lineCap=kCALineCapRound;
 self.ringFill=[CAShapeLayer layer];self.ringFill.fillColor=nil;self.ringFill.lineWidth=10;self.ringFill.lineCap=kCALineCapRound;self.ringFill.strokeEnd=0;self.ringFill.shadowOpacity=.55;self.ringFill.shadowRadius=7;self.ringFill.shadowOffset=CGSizeZero;
 [self.ringBox.layer addSublayer:self.ringTrack];[self.ringBox.layer addSublayer:self.ringFill];
 self.ringIcon=[UIImageView new];self.ringIcon.contentMode=UIViewContentModeScaleAspectFit;self.ringIcon.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:30 weight:UIImageSymbolWeightBold];
 UILabel *kicker=[UILabel new];kicker.text=@"CALL PROTECTION";kicker.font=MBXFont(11,UIFontWeightBold);kicker.textColor=MBXMuted();
 self.levelLabel=[UILabel new];self.levelLabel.font=MBXRoundedFont(24,UIFontWeightHeavy);
 self.countLabel=[UILabel new];self.countLabel.font=MBXRoundedFont(20,UIFontWeightBold);self.countLabel.textColor=UIColor.whiteColor;self.countLabel.text=@"0";
 self.captionLabel=[UILabel new];self.captionLabel.font=MBXFont(12,UIFontWeightMedium);self.captionLabel.textColor=MBXMuted();self.captionLabel.numberOfLines=3;
 UIStackView *words=[[UIStackView alloc] initWithArrangedSubviews:@[kicker,self.levelLabel,self.countLabel,self.captionLabel]];words.axis=UILayoutConstraintAxisVertical;words.spacing=2;[words setCustomSpacing:6 afterView:self.levelLabel];
 NSMutableArray *pills=[NSMutableArray array];UIStackView *row=[UIStackView new];row.axis=UILayoutConstraintAxisHorizontal;row.distribution=UIStackViewDistributionFillEqually;row.spacing=8;
 NSArray *names=@[@"Basic",@"Strong",@"Maximum"];
 for(NSInteger i=0;i<3;i++){
  UIButton *pill=[UIButton buttonWithType:UIButtonTypeCustom];pill.tag=i+1;pill.layer.cornerRadius=14;pill.layer.cornerCurve=kCACornerCurveContinuous;pill.layer.borderWidth=1;
  pill.titleLabel.font=MBXRoundedFont(13,UIFontWeightBold);[pill setTitle:names[(NSUInteger)i] forState:UIControlStateNormal];pill.accessibilityLabel=[names[(NSUInteger)i] stringByAppendingString:@" call protection"];
  [pill.heightAnchor constraintEqualToConstant:40].active=YES;
  [pill addTarget:self action:@selector(pillTapped:) forControlEvents:UIControlEventTouchUpInside];
  [pill addTarget:self action:@selector(pillDown:) forControlEvents:UIControlEventTouchDown|UIControlEventTouchDragEnter];
  [pill addTarget:self action:@selector(pillUp:) forControlEvents:UIControlEventTouchUpOutside|UIControlEventTouchCancel|UIControlEventTouchDragExit];
  [pills addObject:pill];[row addArrangedSubview:pill];
 }
 self.pills=pills;
 self.spin=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];self.spin.color=[UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1];self.spin.hidesWhenStopped=YES;
 for(UIView *v in @[self.ringBox,self.ringIcon,self.spin,words,row]){v.translatesAutoresizingMaskIntoConstraints=NO;[self addSubview:v];}
 [NSLayoutConstraint activateConstraints:@[
  [self.ringBox.topAnchor constraintEqualToAnchor:self.topAnchor constant:20],[self.ringBox.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:20],[self.ringBox.widthAnchor constraintEqualToConstant:112],[self.ringBox.heightAnchor constraintEqualToConstant:112],
  [self.spin.centerXAnchor constraintEqualToAnchor:self.ringBox.centerXAnchor],[self.spin.centerYAnchor constraintEqualToAnchor:self.ringBox.centerYAnchor],
  [self.ringIcon.centerXAnchor constraintEqualToAnchor:self.ringBox.centerXAnchor],[self.ringIcon.centerYAnchor constraintEqualToAnchor:self.ringBox.centerYAnchor constant:-2],[self.ringIcon.widthAnchor constraintEqualToConstant:44],[self.ringIcon.heightAnchor constraintEqualToConstant:44],
  [words.leadingAnchor constraintEqualToAnchor:self.ringBox.trailingAnchor constant:18],[words.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-18],[words.centerYAnchor constraintEqualToAnchor:self.ringBox.centerYAnchor],
  [row.topAnchor constraintEqualToAnchor:self.ringBox.bottomAnchor constant:18],[row.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:18],[row.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-18],[row.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-18]]];
 self.isAccessibilityElement=NO;
 [self showLoading:YES];
 return self;
}
- (void)layoutSubviews{
 [super layoutSubviews];
 self.glow.frame=self.bounds;
 CGRect box=self.ringBox.bounds;if(CGRectIsEmpty(box))return;
 UIBezierPath *path=[UIBezierPath bezierPathWithArcCenter:CGPointMake(CGRectGetMidX(box),CGRectGetMidY(box)) radius:CGRectGetWidth(box)/2-8 startAngle:M_PI*.75 endAngle:M_PI*2.25 clockwise:YES];
 self.ringTrack.frame=box;self.ringFill.frame=box;self.ringTrack.path=path.CGPath;self.ringFill.path=path.CGPath;
}
- (void)didMoveToWindow{
 [super didMoveToWindow];
 [self.poll invalidate];self.poll=nil;
 if(self.window){__weak MBXShieldMeter *weakSelf=self;self.poll=[NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *t){(void)t;[weakSelf refresh];}];   // live: picks up a switch, an update or a new rule within seconds
  self.lastLevel=-1;[self refresh];}   // sweeps round again each time the card appears
}
- (UIViewController *)owner{for(UIResponder *r=self;r;r=r.nextResponder)if([r isKindOfClass:UIViewController.class])return (UIViewController *)r;return nil;}
// Until the first level is worked out the card says so: a pulsing "Loading" with a spinner, and the level pills held back.
- (void)showLoading:(BOOL)on{
 [self.spin stopAnimating];[self.levelLabel.layer removeAllAnimations];self.levelLabel.alpha=1;
 for(UIButton *b in self.pills){b.userInteractionEnabled=!on;b.alpha=on?.35:1;}
 if(!on){self.levelLabel.alpha=1;return;}
 self.levelLabel.text=@"Loading";self.levelLabel.textColor=[UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1];self.countLabel.text=@"";self.captionLabel.text=@"";self.ringIcon.image=nil;
 [self.spin startAnimating];
 if(!UIAccessibilityIsReduceMotionEnabled())[UIView animateWithDuration:.8 delay:0 options:UIViewAnimationOptionRepeat|UIViewAnimationOptionAutoreverse|UIViewAnimationOptionAllowUserInteraction animations:^{self.levelLabel.alpha=.3;} completion:nil];
}
- (void)pillDown:(UIButton *)b{[UIView animateWithDuration:.12 animations:^{b.transform=CGAffineTransformMakeScale(.94,.94);}];}
- (void)pillUp:(UIButton *)b{[UIView animateWithDuration:.18 delay:0 usingSpringWithDamping:.6 initialSpringVelocity:.5 options:0 animations:^{b.transform=CGAffineTransformIdentity;} completion:nil];}
- (void)pillTapped:(UIButton *)b{
 [self pillUp:b];
 if(!MBXShieldMasterOn(0)){MBXMessage([self owner],@"Call Blocking Is Off",@"Switch Call Blocking on from the main screen first, then choose a level.");return;}
 [[UIImpactFeedbackGenerator new] impactOccurred];
 NSInteger target=b.tag;NSDictionary *s=MBXFWSettings();NSMutableDictionary *change=[NSMutableDictionary dictionary];
 if(target<=1){change[MBX_FW_KEY_JUNKCALLERS_ON]=@NO;change[MBX_FW_KEY_JUNKREPORTED_ON]=@NO;}
 else{change[MBX_FW_KEY_JUNKCALLERS_ON]=@YES;if(![[s objectForKey:MBX_FW_KEY_JUNKCALLERS_ACTION] length])change[MBX_FW_KEY_JUNKCALLERS_ACTION]=MBX_PC_ACTION_DECLINE;change[MBX_FW_KEY_JUNKREPORTED_ON]=@(target==3);}
 if(!MBXFWSaveSettings(change)){MBXComplete([self owner],NO,@"Couldn’t save",@"Your previous setting is kept.");return;}
 [self refresh];if(self.onChange)self.onChange();
}
// The call lists are large, so the level is worked out away from the screen. The page opens at once and the card fills in a moment later.
- (void)refresh{
 if(self.computing){self.again=YES;return;}
 self.computing=YES;
 static dispatch_queue_t queue;static dispatch_once_t once;dispatch_once(&once,^{queue=dispatch_queue_create("one.myxxdev.mybloxx.shieldstate",DISPATCH_QUEUE_SERIAL);});
 __weak MBXShieldMeter *weakSelf=self;
 dispatch_async(queue,^{
  NSInteger level=0;unsigned long long count=0;ShieldState(&level,&count);
  dispatch_async(dispatch_get_main_queue(),^{
   MBXShieldMeter *me=weakSelf;if(!me)return;
   me.computing=NO;[me applyLevel:level count:count];
   if(me.again){me.again=NO;[me refresh];}
  });
 });
}
- (void)applyLevel:(NSInteger)level count:(unsigned long long)count{
 BOOL callsOn=MBXShieldMasterOn(0);if(!callsOn)level=0;
 if(level==self.lastLevel&&(long long)count==self.lastCount&&self.countLabel.text.length>1)return;
 if(self.spin.isAnimating)[self showLoading:NO];
 BOOL levelChanged=level!=self.lastLevel;self.lastLevel=level;self.lastCount=(long long)count;
 NSArray *names=@[@"Off",@"Basic",@"Strong",@"Maximum"],*captions=@[@"Switch Call Blocking on from the main screen to start protecting your calls.",
  @"Your own numbers and rules are on guard. Choose Strong to add the known scammer list.",
  @"Known scammers and your own rules are on guard, kept current automatically.",
  @"Known scammers, community reports and your own rules are on guard, kept current automatically."];
 NSArray<UIColor *> *colors=MBXLevelColors();UIColor *tint=colors[(NSUInteger)level];
 self.levelLabel.text=names[(NSUInteger)level];self.levelLabel.textColor=tint;self.captionLabel.text=captions[(NSUInteger)level];
 self.ringFill.strokeColor=tint.CGColor;self.ringFill.shadowColor=tint.CGColor;
 self.ringIcon.image=[UIImage systemImageNamed:level==0?@"shield.slash.fill":@"checkmark.shield.fill"];self.ringIcon.tintColor=tint;
 self.glow.colors=@[(id)[tint colorWithAlphaComponent:level==0?.05:.20].CGColor,(id)UIColor.clearColor.CGColor];
 self.accessibilityLabel=[NSString stringWithFormat:@"Call protection %@, %llu numbers and rules on guard",names[(NSUInteger)level],count];
 for(UIButton *pill in self.pills){
  BOOL reached=level>=pill.tag&&level>0,current=level==pill.tag;UIColor *c=colors[(NSUInteger)pill.tag];
  pill.backgroundColor=reached?[c colorWithAlphaComponent:current?.30:.16]:[UIColor colorWithWhite:1 alpha:.06];
  pill.layer.borderColor=(current?[c colorWithAlphaComponent:.8]:UIColor.clearColor).CGColor;
  [pill setTitleColor:reached?c:MBXMuted() forState:UIControlStateNormal];
  if(current)pill.accessibilityTraits|=UIAccessibilityTraitSelected;else pill.accessibilityTraits&=~UIAccessibilityTraitSelected;
 }
 CGFloat target=level==0?0:(level==1?.34:(level==2?.67:1));
 MBXCountUp(self.countLabel,(NSInteger)count);
 if(MBXReduceMotion()||!levelChanged||!self.window){self.ringFill.strokeEnd=target;return;}
 CASpringAnimation *spring=[CASpringAnimation animationWithKeyPath:@"strokeEnd"];spring.fromValue=@(self.ringFill.presentationLayer?((CAShapeLayer *)self.ringFill.presentationLayer).strokeEnd:0);spring.toValue=@(target);spring.damping=14;spring.stiffness=90;spring.mass=1;spring.duration=spring.settlingDuration;
 self.ringFill.strokeEnd=target;[self.ringFill addAnimation:spring forKey:@"sweep"];
}
@end

// The main page shows Call Blocking and Text Blocking as two features, each with its own switch: kind 0 calls, 1 texts.
BOOL MBXShieldMasterOn(NSInteger kind){return kind==0?[[MBXFWSettings() objectForKey:MBX_FW_KEY_SWITCH] boolValue]:MBXMFSwitchOn(MBXMessageFirewallFile());}
BOOL MBXShieldMasterSet(NSInteger kind,BOOL on){return kind==0?MBXFWSaveSettings([NSDictionary dictionaryWithObject:@(on) forKey:MBX_FW_KEY_SWITCH]):MBXMFSaveSwitch(on);}
@interface MBXShieldController : MBXFirewallController
@property(nonatomic,assign) NSInteger filter;
@property(nonatomic,assign) BOOL callsOpen,textsOpen,callsMore,textsMore;
@property(nonatomic,strong) NSArray *shieldBuilt;
@property(nonatomic,strong) MBXShieldMeter *meter;
@property(nonatomic,strong) NSTimer *liveTimer;
@property(nonatomic,copy) NSString *liveStamp;
@end
@implementation MBXShieldController
// Live counts: while this screen is showing, look every 1.5 seconds and redraw only when something was actually blocked.
- (NSString *)blockStamp{
 NSArray *c=MBXBLVisible(YES,MBXBlockLogFile()),*t=MBXBLVisible(NO,MBXBlockLogFile()); // read first: this also syncs the saved counts
 return [NSString stringWithFormat:@"%llu|%llu|%@|%@",(unsigned long long)MBXPSCallsBlocked(),(unsigned long long)MBXPSMessagesBlocked(),[c.firstObject objectForKey:@"t"],[t.firstObject objectForKey:@"t"]];
}
- (void)liveTick{
 NSString *now=[self blockStamp];
 if([now isEqualToString:self.liveStamp])return;
 self.liveStamp=now;
 [self rebuildMenu];[self updateTiles];[self.meter refresh];
}
- (void)viewDidAppear:(BOOL)animated{
 [super viewDidAppear:animated];
 MBXShieldAlertAcknowledge(MBXBlockLogFile());   // opening this screen counts as having seen what was blocked: the Home Screen shield goes away
 [self.liveTimer invalidate];self.liveStamp=[self blockStamp];
 __weak typeof(self) weak=self;
 self.liveTimer=[NSTimer timerWithTimeInterval:1.5 repeats:YES block:^(NSTimer *timer){if(weak)[weak liveTick];else [timer invalidate];}];
 [NSRunLoop.mainRunLoop addTimer:self.liveTimer forMode:NSRunLoopCommonModes];
}
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];[self.liveTimer invalidate];self.liveTimer=nil;}
- (NSString *)heroTitle{return @"Call & Text Blocking";}
- (NSString *)heroDetail{return [NSString stringWithFormat:@"%lu calls and %lu texts stopped today.",(unsigned long)TodayCount(YES),(unsigned long)TodayCount(NO)];}
- (NSString *)heroSymbol{return @"shield.lefthalf.filled";}
- (MBXTone)heroTone{return MBXToneViolet;}
- (NSArray<NSDictionary *> *)tileSpecs{return @[
  @{@"label":@"Overview",@"tone":@(MBXToneViolet),@"symbol":@"square.grid.2x2.fill"},
  @{@"label":@"Calls",@"tone":@(MBXToneRose),@"symbol":@"phone.down.fill"},
  @{@"label":@"Texts",@"tone":@(MBXToneBlue),@"symbol":@"message.badge.filled.fill"}];}
- (NSArray<NSString *> *)tileValueTexts{
 unsigned long long calls=MBXPSCallsBlocked(),texts=MBXPSMessagesBlocked();
 return @[[NSString stringWithFormat:@"%llu",calls+texts],[NSString stringWithFormat:@"%llu",calls],[NSString stringWithFormat:@"%llu",texts]];}
- (UIView *)makeHero{
 UISegmentedControl *segment=nil;NSArray *values=nil;
 UIView *tiles=MBXStatHero(self.heroSymbol,self.heroTone,self.heroTitle,self.heroDetail,self.tileSpecs,@[],self.filter,self,@selector(tileTapped:),@selector(segmentChanged),&values,&segment);
 self.tileValues=values;
 MBXShieldMeter *meter=[MBXShieldMeter new];self.meter=meter;[meter refresh];
 UIView *wrap=[UIView new];meter.translatesAutoresizingMaskIntoConstraints=NO;[wrap addSubview:meter];
 [NSLayoutConstraint activateConstraints:@[[meter.topAnchor constraintEqualToAnchor:wrap.topAnchor constant:4],[meter.bottomAnchor constraintEqualToAnchor:wrap.bottomAnchor constant:-4],[meter.leadingAnchor constraintEqualToAnchor:wrap.leadingAnchor constant:16],[meter.trailingAnchor constraintEqualToAnchor:wrap.trailingAnchor constant:-16]]];
 UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[tiles,wrap]];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=6;
 return stack;
}
- (void)updateTiles{[super updateTiles];[self.meter refresh];}
- (void)tapTile:(NSInteger)index{
 if(index==self.filter)return;
 self.filter=index;MBXTileApplySelection(self.tableView.tableHeaderView,index);[self mybRebuildKeepingOffset];
}
// The two bars and what opens under them. Kind 0 is calls, 1 is texts. The first row of each section the firewall page builds is its master switch.
- (NSDictionary *)bouncerBar:(NSInteger)kind{
 NSArray *built=self.shieldBuilt;NSDictionary *section=built[kind==0?0:2];
 NSMutableDictionary *bar=[[[section objectForKey:@"rows"] firstObject] mutableCopy];BOOL on=[self flag:bar[@"switch"]];
 bar[@"title"]=kind==0?@"Call Blocking":@"Text Blocking";
 bar[@"detail"]=kind==0?(on?@"Shows junk callers the door":@"Off. Flip the switch to stop junk calls"):(on?@"Sweeps scam texts away before they land":@"Off. Flip the switch to stop scam texts");
 bar[@"icon"]=kind==0?@"phone.down.fill":@"message.badge.filled.fill";bar[@"tone"]=@(kind==0?MBXToneRose:MBXToneBlue);bar[@"accent"]=@YES;
 bar[@"shieldKey"]=kind==0?@"calls":@"texts";bar[@"expander"]=@YES;return bar;
}
// What most people use stays on top; the rest sits behind one "More options" row so the list stays short.
// Everything under one bar, split into what most people use and what sits behind "More".
- (NSArray *)bouncerSplit:(NSInteger)kind{
 NSArray *built=self.shieldBuilt;NSMutableArray *main=[NSMutableArray array],*extra=[NSMutableArray array];
 NSArray *parts=kind==0?@[built[0],built[1]]:@[built[2]];
 NSSet *extras=kind==0?[NSSet setWithArray:@[@"Allow List Mode",@"Everyone Else",@"Block International Numbers",@"International Action",@"Number Ranges",@"Community Reports"]]:[NSSet setWithArray:@[@"Allowed Senders",@"Keep Message Text"]];
 for(NSDictionary *section in parts){
  NSArray *source=[section objectForKey:@"rows"];
  for(NSUInteger i=0;i<source.count;i++){
   NSDictionary *row=source[i];
   if(section==parts.firstObject&&i==0)continue; // the master switch is the bar itself
   if([row[@"title"] isEqual:@"Blocked Calls"]||[row[@"title"] isEqual:@"Blocked Texts"]||[row[@"title"] isEqual:@"Check a Number"])continue; // the feed lists these
   if([row[@"title"] isEqual:@"Numbers"]){NSMutableDictionary *r=[row mutableCopy];r[@"title"]=@"Blocked Numbers";row=r;}
   [([extras containsObject:row[@"title"]]?extra:main) addObject:row];
  }
 }
 return @[main,extra];
}
- (NSArray *)bouncerRows:(NSInteger)kind{
 NSMutableArray *rows=[NSMutableArray arrayWithObject:[self bouncerBar:kind]];
 
 return rows;
}
- (void)composeSections{
 if(self.shieldBuilt.count<3)return;
 NSInteger which=self.filter; // 0 overview, 1 calls, 2 texts
 NSMutableArray *feed=[NSMutableArray array];
 if(which!=2)for(NSDictionary *e in MBXBLVisible(YES,MBXBlockLogFile())){NSMutableDictionary *m=[e mutableCopy];m[@"call"]=@YES;[feed addObject:m];}
 if(which!=1)for(NSDictionary *e in MBXBLVisible(NO,MBXBlockLogFile())){NSMutableDictionary *m=[e mutableCopy];m[@"call"]=@NO;[feed addObject:m];}
 [feed sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [b[@"t"] compare:a[@"t"]];}];
 NSMutableArray *activity=[NSMutableArray array];
 for(NSDictionary *e in feed){
  if(activity.count>=12)break;BOOL call=[e[@"call"] boolValue];NSString *who=[e[@"w"] length]?e[@"w"]:(call?@"No caller ID":@"Unknown sender");
  [activity addObject:@{@"title":who,@"detail":[NSString stringWithFormat:@"%@ · %@",MBXBLReasonText(e),MBXTileAgo([e[@"t"] doubleValue])],@"icon":call?@"phone.down.fill":@"message.badge.filled.fill",@"tone":@(call?MBXToneRose:MBXToneBlue),@"accent":@YES,@"page":call?@"MBXBlockedCallsController":@"MBXBlockedTextsController",@"action":@"openPage"}];
 }
 if(!activity.count)[activity addObject:@{@"title":@"All quiet",@"detail":which==1?@"No calls blocked yet.":which==2?@"No texts blocked yet.":@"Nothing blocked yet. Blocked calls and texts show up here, newest first.",@"icon":@"moon.stars.fill",@"tone":@(MBXToneGreen)}];
 NSMutableArray *bars=[NSMutableArray array];
 if(which!=2)[bars addObjectsFromArray:[self bouncerRows:0]];
 if(which!=1)[bars addObjectsFromArray:[self bouncerRows:1]];
 NSString *footer=which==1?[self.shieldBuilt[0] objectForKey:@"footer"]:which==2?[self.shieldBuilt[2] objectForKey:@"footer"]:nil;
 NSMutableDictionary *barSection=[@{@"title":@"",@"rows":bars} mutableCopy];if(footer.length)barSection[@"footer"]=footer;
 self.menuSections=@[barSection,@{@"title":which==1?@"BLOCKED CALLS":which==2?@"BLOCKED TEXTS":@"ALL BLOCKED, NEWEST FIRST",@"rows":activity,@"footer":feed.count?@"Tap an item to see details or undo.":@""}];
}
- (void)rebuildMenu{
 [super rebuildMenu]; // builds the call, rule and message sections; this page reshapes them
 self.title=@"Call & Text Blocking";
 self.shieldBuilt=self.menuSections;
 [self composeSections];
 [self.tableView reloadData];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 UITableViewCell *base=[super tableView:t cellForRowAtIndexPath:p];
 NSDictionary *row=[[self.menuSections[(NSUInteger)p.section] objectForKey:@"rows"] objectAtIndex:(NSUInteger)p.row];
 if(!row[@"expander"]||![base isKindOfClass:MBXPrismCell.class])return base;
 MBXPrismCell *cell=(MBXPrismCell *)base;MBXPrismSwitch *toggle=[cell.mybAccessoryView isKindOfClass:MBXPrismSwitch.class]?(MBXPrismSwitch *)cell.mybAccessoryView:nil;if(!toggle)return base;
 BOOL open=[row[@"shieldKey"] isEqual:@"calls"]?self.callsOpen:self.textsOpen;
 UIImageView *chevron=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
 chevron.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold];chevron.tintColor=[MBXMuted() colorWithAlphaComponent:.7];chevron.contentMode=UIViewContentModeScaleAspectFit;
 (void)open;
 UIView *box=[UIView new];chevron.translatesAutoresizingMaskIntoConstraints=NO;toggle.translatesAutoresizingMaskIntoConstraints=NO;[box addSubview:chevron];[box addSubview:toggle];
 [NSLayoutConstraint activateConstraints:@[
  [box.widthAnchor constraintEqualToConstant:84],[box.heightAnchor constraintEqualToConstant:44],
  [chevron.leadingAnchor constraintEqualToAnchor:box.leadingAnchor],[chevron.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],[chevron.widthAnchor constraintEqualToConstant:18],[chevron.heightAnchor constraintEqualToConstant:20],
  [toggle.trailingAnchor constraintEqualToAnchor:box.trailingAnchor],[toggle.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],[toggle.widthAnchor constraintEqualToConstant:56],[toggle.heightAnchor constraintEqualToConstant:44]]];
 cell.mybAccessoryView=box;cell.selectionStyle=UITableViewCellSelectionStyleDefault;
 cell.isAccessibilityElement=YES;cell.accessibilityTraits=UIAccessibilityTraitButton;cell.accessibilityLabel=row[@"title"];
 cell.accessibilityValue=toggle.on?@"On":@"Off";cell.accessibilityHint=@"Double tap to open its settings.";
 [cell refreshContent];
 return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=[[self.menuSections[(NSUInteger)p.section] objectForKey:@"rows"] objectAtIndex:(NSUInteger)p.row];
 if(row[@"expander"]){[tableView deselectRowAtIndexPath:p animated:YES];UIViewController *page=[NSClassFromString(@"MBXShieldSettingsController") new];[page setValue:@([row[@"shieldKey"] isEqual:@"calls"]?0:1) forKey:@"kind"];[self.navigationController pushViewController:page animated:YES];return;}
  [super tableView:tableView didSelectRowAtIndexPath:p];
}
@end

// One bar per day for the last week, scaled to the busiest day, from the block log.
NSArray *MBXWeekMeters(BOOL calls,MBXTone tone);
NSArray *MBXWeekMeters(BOOL calls,MBXTone tone){
 NSCalendar *cal=NSCalendar.currentCalendar;NSDate *today=[cal startOfDayForDate:NSDate.date];
 NSInteger counts[7]={0};NSInteger top=1;
 for(NSDictionary *e in MBXBLVisible(calls,MBXBlockLogFile())){
  NSDate *when=[NSDate dateWithTimeIntervalSince1970:[e[@"t"] doubleValue]];
  NSInteger ago=[cal components:NSCalendarUnitDay fromDate:[cal startOfDayForDate:when] toDate:today options:0].day;
  if(ago>=0&&ago<7)counts[ago]++;
 }
 for(int i=0;i<7;i++)top=MAX(top,counts[i]);
 NSDateFormatter *f=[NSDateFormatter new];f.dateFormat=@"EEE";NSMutableArray *out=[NSMutableArray array];
 for(int i=6;i>=0;i--){
  NSDate *day=[cal dateByAddingUnit:NSCalendarUnitDay value:-i toDate:today options:0];
  [out addObject:@{@"label":i==0?@"Today":[f stringFromDate:day],@"fraction":@((double)counts[i]/top),@"count":[NSString stringWithFormat:@"%ld",(long)counts[i]],@"tone":@(tone)}];
 }
 return out;
}

@interface MBXShieldSettingsController : MBXShieldController
@property(nonatomic,assign) NSInteger kind; // 0 Call Blocking, 1 Text Blocking
@end
@implementation MBXShieldSettingsController
- (NSString *)heroTitle{return self.kind==0?@"Call Blocking":@"Text Blocking";}
- (NSString *)heroDetail{return self.kind==0?@"Stops junk and unknown callers before your phone rings.":@"Sweeps scam and junk texts away before you see them.";}
- (NSString *)heroSymbol{return self.kind==0?@"phone.down.fill":@"message.badge.filled.fill";}
- (MBXTone)heroTone{return self.kind==0?MBXToneRose:MBXToneBlue;}
// Three cards that are real buttons: Blocked and Allowed open those exact lists, Overview opens everything that was stopped.
- (NSArray<NSDictionary *> *)tileSpecs{return @[
  @{@"label":@"Blocked",@"tone":@(self.kind==0?MBXToneRose:MBXToneBlue),@"symbol":@"xmark.circle.fill"},
  @{@"label":@"Allowed",@"tone":@(MBXToneGreen),@"symbol":@"checkmark.circle.fill"},
  @{@"label":@"Overview",@"tone":@(MBXToneViolet),@"symbol":@"square.grid.2x2.fill"}];}
- (NSArray<NSString *> *)tileValueTexts{
 NSInteger blocked=0,allowed=0;
 if(self.kind==0){for(NSDictionary *e in MBXFWEntries(MBXFirewallFile())){if([[e objectForKey:@"a"] isEqual:MBX_FW_ACTION_ALLOW])allowed++;else blocked++;}}
 else{blocked=(NSInteger)MBXMFEffective(MBXMessageFirewallFile(),MBX_MF_KEY_SENDERS).count;allowed=(NSInteger)MBXMFEffective(MBXMessageFirewallFile(),MBX_MF_KEY_ALLOWED).count;}
 unsigned long long all=self.kind==0?MBXPSCallsBlocked():MBXPSMessagesBlocked();
 return @[[NSString stringWithFormat:@"%ld",(long)blocked],[NSString stringWithFormat:@"%ld",(long)allowed],[NSString stringWithFormat:@"%llu",all]];}
- (UIView *)makeHero{
 UISegmentedControl *segment=nil;NSArray *values=nil;
 UIView *hero=MBXStatHero(self.heroSymbol,self.heroTone,self.heroTitle,self.heroDetail,self.tileSpecs,@[],0,self,@selector(tileTapped:),@selector(segmentChanged),&values,&segment);
 self.tileValues=values;
 if(self.kind!=0)return hero;   // texts have no level: the card is for calls only
 MBXShieldMeter *meter=[MBXShieldMeter new];self.meter=meter;__weak typeof(self) weak=self;meter.onChange=^{[weak rebuildMenu];};[meter refresh];
 UIView *wrap=[UIView new];meter.translatesAutoresizingMaskIntoConstraints=NO;[wrap addSubview:meter];
 [NSLayoutConstraint activateConstraints:@[[meter.topAnchor constraintEqualToAnchor:wrap.topAnchor constant:4],[meter.bottomAnchor constraintEqualToAnchor:wrap.bottomAnchor constant:-4],[meter.leadingAnchor constraintEqualToAnchor:wrap.leadingAnchor constant:16],[meter.trailingAnchor constraintEqualToAnchor:wrap.trailingAnchor constant:-16]]];
 UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[hero,wrap]];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=6;
 return stack;
}
- (void)updateTiles{[super updateTiles];}
- (void)rebuildMenu{[super rebuildMenu];self.title=self.heroTitle;}
- (void)tapTile:(NSInteger)index{
 if(!self.navigationController)return;
 UIViewController *page=nil;
 if(self.kind==0){
  if(index==2)page=[MBXBlockedCallsController new];
  else{MBXFWNumbersController *numbers=[MBXFWNumbersController new];numbers.numberFilter=index==0?1:2;page=numbers;}
 }else{
  if(index==0)page=[MBXMFSendersController new];else if(index==1)page=[MBXMFAllowedController new];else page=[MBXBlockedTextsController new];
 }
 if(page)[self.navigationController pushViewController:page animated:YES];
}
// Off, Mute, Decline, Hang Up: one card per kind of call. Off leaves that kind of call alone.
- (void)setCallRule:(NSString *)kind action:(NSString *)action{
 NSDictionary *change;
 if([kind isEqual:@"junk"])change=action?@{MBX_FW_KEY_JUNKCALLERS_ON:@YES,MBX_FW_KEY_JUNKCALLERS_ACTION:action}:@{MBX_FW_KEY_JUNKCALLERS_ON:@NO};
 else if([kind isEqual:@"intl"])change=action?@{MBX_FW_KEY_INTL_BLOCK:@YES,MBX_FW_KEY_INTL_ACTION:action}:@{MBX_FW_KEY_INTL_BLOCK:@NO};
 else change=@{MBX_FW_KEY_UNKNOWN_ACTION:action?:@""};
 if(!MBXFWSaveSettings(change))MBXComplete(self,NO,@"Couldn’t save",@"Your previous setting is kept.");
 [self rebuildMenu];
}
- (NSString *)currentCallAction:(NSString *)kind{
 NSDictionary *settings=MBXFWSettings();
 if([kind isEqual:@"junk"])return [[settings objectForKey:MBX_FW_KEY_JUNKCALLERS_ON] boolValue]?[settings objectForKey:MBX_FW_KEY_JUNKCALLERS_ACTION]:nil;
 if([kind isEqual:@"intl"])return [[settings objectForKey:MBX_FW_KEY_INTL_BLOCK] boolValue]?[settings objectForKey:MBX_FW_KEY_INTL_ACTION]:nil;
 NSString *a=[settings objectForKey:MBX_FW_KEY_UNKNOWN_ACTION];return a.length?a:nil;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 UITableViewCell *base=[super tableView:t cellForRowAtIndexPath:p];
 if(![base isKindOfClass:MBXPrismCell.class])return base;
 MBXPrismCell *cell=(MBXPrismCell *)base;MBXClearChoiceViews(cell);
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];NSString *kind=row[@"actionKind"];
 __weak typeof(self) weak=self;
 if(row[@"modeChoice"]){
  cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];
  BOOL whitelist=[[MBXFWSettings() objectForKey:MBX_FW_KEY_ALLOWLIST] boolValue];
  MBXAddChoiceButtons(cell,@[
   @{@"title":@"Blacklist",@"on":@(!whitelist),@"handler":^{if(!MBXFWSaveSettings(@{MBX_FW_KEY_ALLOWLIST:@NO}))MBXComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];}},
   @{@"title":@"Whitelist",@"on":@(whitelist),@"handler":^{if(!MBXFWSaveSettings(@{MBX_FW_KEY_ALLOWLIST:@YES}))MBXComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];}}],MBXToneRose);
  MBXAddToggleLine(cell,@"Notify me when a call is blocked",[[MBXFWSettings() objectForKey:MBX_FW_KEY_NOTIFY_ON] boolValue],MBXToneAmber,^(BOOL on){if(!MBXFWSaveSettings(@{MBX_FW_KEY_NOTIFY_ON:@(on)}))MBXComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];});
  MBXAttachInfoButton(cell,@"What the two modes do",MBXToneRose,^{MBXMessage(weak,@"Blacklist and Whitelist",@"Blacklist (the usual way)\nCalls are blocked by the rules below: known scammers, no caller ID, international numbers and your own blocked numbers. Everyone else rings normally.\n\nWhitelist\nOnly the numbers on your own list ring. Every other call gets the action you choose under Everyone Else. Add the people you want to hear from before you turn it on.");});
  return cell;
 }
 if(row[@"communityKind"]){
  cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];
  MBXAddToggleLine(cell,@"Share and use community reports",MBXCommunityOn(),MBXToneViolet,^(BOOL on){MBXCommunitySetOn(on);[weak rebuildMenu];});
  MBXAttachInfoButton(cell,@"How community reporting works",MBXToneViolet,^{MBXMessage(weak,@"Community Reporting",@"When you block a number, it is shared with a random code and nothing else. When 3 different people have reported the same number, it is blocked for everyone. Turn this off to stop sharing and stop using the community list.");});
  return cell;
 }
 if(row[@"scamKind"]){
  cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];
  NSString *file=MBXMessageFirewallFile();
  NSArray *kinds=@[@[@"Scams",MBX_MF_KEY_PATTERNS_JUNK,@YES],@[@"Orders",MBX_MF_KEY_PATTERNS_TRANSACTION,@NO],@[@"Promos",MBX_MF_KEY_PATTERNS_PROMOTION,@NO]];
  NSMutableArray *choices=[NSMutableArray array];
  for(NSArray *k in kinds){
   NSString *key=k[1];BOOL on=MBXMFPatternCategoryOn(file,key,[k[2] boolValue]);
   [choices addObject:@{@"title":k[0],@"on":@(on),@"handler":^{if(!MBXMFSavePatternCategory(key,!on))MBXComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];}}];
  }
  MBXAddChoiceButtons(cell,choices,MBXToneRose);
  MBXAddToggleLine(cell,@"Keep message text",MBXMFPatternCategoryOn(file,MBX_MF_KEY_LOGBODIES,YES),MBXToneBlue,^(BOOL on){if(!MBXMFSavePatternCategory(MBX_MF_KEY_LOGBODIES,on))MBXComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];});
  MBXAddToggleLine(cell,@"Notify me when a text is blocked",MBXMFPatternCategoryOn(file,MBX_MF_KEY_NOTIFY_ON,YES),MBXToneAmber,^(BOOL on){if(!MBXMFSavePatternCategory(MBX_MF_KEY_NOTIFY_ON,on))MBXComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];});
  MBXAttachInfoButton(cell,@"What the scam message detector catches",MBXToneRose,^{MBXMessage(weak,@"Scam Message Detector",@"Scams\nPhishing, fake bank and delivery alerts, gift-card and crypto scams. On by default.\n\nOrders\nOrder and shipping confirmations. Off by default, so real orders are never deleted.\n\nPromos\nMarketing texts with “reply STOP” language.\n\nA match is deleted before it arrives, with no notification.");});
  return cell;
 }
 if(!kind)return cell;
 cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];
 NSString *current=[self currentCallAction:kind];
 NSArray *options=@[@[@"Off",@""],@[@"Mute",MBX_PC_ACTION_MUTE],@[@"Decline",MBX_PC_ACTION_DECLINE],@[@"Hang Up",MBX_PC_ACTION_HANGUP]];
 NSMutableArray *choices=[NSMutableArray array];
 for(NSArray *o in options){
  BOOL isOff=[o[1] length]==0;BOOL on=isOff?(current==nil):[current isEqual:o[1]];NSString *value=o[1];
  [choices addObject:@{@"title":o[0],@"on":@(on),@"handler":^{[weak setCallRule:kind action:isOff?nil:value];}}];
 }
 MBXAddChoiceButtons(cell,choices,(MBXTone)[row[@"tone"] integerValue]);
 if([kind isEqual:@"junk"]&&current){   // the community list is part of the same protection, so its switch lives inside this card
  BOOL community=[[MBXFWSettings() objectForKey:MBX_FW_KEY_JUNKREPORTED_ON] boolValue];
  MBXAddToggleLine(cell,@"Also block community reports",community,MBXToneRose,^(BOOL on){if(!MBXFWSaveSettings(@{MBX_FW_KEY_JUNKREPORTED_ON:@(on)}))MBXComplete(weak,NO,@"Couldn’t save",@"Your previous setting is kept.");[weak rebuildMenu];});
 }
 return cell;
}
// One row from what the Protection Center built, found by its title inside the calls (0 and 1) or the messages (2) sections, with optional new wording.
- (NSDictionary *)settingRow:(NSString *)title in:(NSArray<NSNumber *> *)sections title:(NSString *)newTitle detail:(NSString *)newDetail{
 for(NSNumber *index in sections){
  if(index.integerValue>=(NSInteger)self.shieldBuilt.count)continue;
  for(NSDictionary *row in [self.shieldBuilt[index.integerValue] objectForKey:@"rows"])if([row[@"title"] isEqual:title]){
   NSMutableDictionary *m=[row mutableCopy];if(newTitle.length)m[@"title"]=newTitle;if(newDetail.length)m[@"detail"]=newDetail;return m;
  }
 }
 return nil;
}
- (void)composeSections{
 if(self.shieldBuilt.count<3)return;
 NSInteger k=self.kind;NSMutableArray *sections=[NSMutableArray array];
 NSDictionary *settings=MBXFWSettings();
 // The main screen already has this protection's on/off switch, so this page has none. Everything here is grouped by what it does.
 void(^add)(NSMutableArray *,NSDictionary *)=^(NSMutableArray *rows,NSDictionary *row){if(row)[rows addObject:row];};
 if(k==0){
  NSArray *calls=@[@0,@1];BOOL whitelist=[[settings objectForKey:MBX_FW_KEY_ALLOWLIST] boolValue];
  [sections addObject:@{@"title":@"MODE",@"rows":@[@{@"title":@"Blocking Mode",@"detail":whitelist?@"Whitelist: only your own numbers ring":@"Blacklist: calls are blocked by the rules below",@"icon":@"list.bullet.rectangle.fill",@"accent":@YES,@"tone":@(MBXToneRose),@"modeChoice":@YES}]}];
  if(whitelist){
   NSMutableArray *rest=[NSMutableArray array];
   add(rest,[self settingRow:@"Everyone Else" in:calls title:nil detail:nil]);
   [sections addObject:@{@"title":@"EVERYONE ELSE",@"rows":rest,@"footer":@"Calls from numbers that are not on your list get this action. Emergency calls and FaceTime are never touched."}];
  }else{
   NSMutableArray *who=[NSMutableArray array];
   [who addObject:@{@"title":@"Known Scammers",@"detail":@"Over a million known spam callers, kept up to date.",@"icon":@"phone.down.fill",@"accent":@YES,@"tone":@(MBXToneRose),@"actionKind":@"junk"}];
   [who addObject:@{@"title":@"No Caller ID",@"detail":@"Calls that arrive with no number at all.",@"icon":@"questionmark.circle.fill",@"accent":@YES,@"tone":@(MBXToneAmber),@"actionKind":@"unknown"}];
   [who addObject:@{@"title":@"International Numbers",@"detail":@"Any number whose country code is not your own.",@"icon":@"globe",@"accent":@YES,@"tone":@(MBXToneBlue),@"actionKind":@"intl"}];
   [sections addObject:@{@"title":@"WHO GETS BLOCKED",@"rows":who,@"footer":@"Pick what happens to each kind of call. Emergency calls and FaceTime are never touched."}];
  }
  [sections addObject:@{@"title":@"COMMUNITY",@"rows":@[@{@"title":@"Community Reporting",@"detail":MBXCommunityOn()?@"On. Numbers you block help protect everyone.":@"Off. Nothing is shared or used.",@"icon":@"person.3.fill",@"accent":@YES,@"tone":@(MBXToneViolet),@"communityKind":@YES}],@"footer":@"Only the number is shared, never your name, contacts or phone number."}];
  NSMutableArray *own=[NSMutableArray array];
  NSUInteger numbers=MBXFWEntries(MBXFirewallFile()).count;
  (void)numbers;
  add(own,[self settingRow:@"Block VoIP Calls" in:calls title:nil detail:@"Decline calls that come in through apps."]);
  if(!whitelist)add(own,[self settingRow:@"Number Ranges" in:calls title:nil detail:nil]);
  add(own,[self settingRow:@"Check a Number" in:calls title:nil detail:@"See whether a number is on the scammer list"]);
  [sections addObject:@{@"title":@"TOOLS",@"rows":own,@"footer":whitelist?@"The Blocked and Allowed cards at the top open your own numbers. Only the allowed numbers ring.":@"The Blocked and Allowed cards at the top open your own numbers. Numbers you add always win over the shared lists."}];
 }else{
  NSArray *texts=@[@2];
  NSMutableArray *what=[NSMutableArray array];
  [what addObject:@{@"title":@"Scam Message Detector",@"detail":@"Choose what the detector sweeps away.",@"icon":@"exclamationmark.bubble.fill",@"accent":@YES,@"tone":@(MBXToneRose),@"scamKind":@YES}];
  add(what,[self settingRow:@"Keyword Auto-Delete" in:texts title:@"Blocked Words" detail:nil]);
  [sections addObject:@{@"title":@"WHAT GETS SWEPT AWAY",@"rows":what,@"footer":@"Blocked texts never arrive. No notification and no badge. Only iMessage and SMS are checked."}];
 }
 NSMutableArray *recent=[NSMutableArray array];
 for(NSDictionary *e in MBXBLVisible(k==0,MBXBlockLogFile())){
  if(recent.count>=6)break;
  NSString *who=[e[@"w"] length]?e[@"w"]:(k==0?@"No caller ID":@"Unknown sender");
  [recent addObject:@{@"title":who,@"detail":[NSString stringWithFormat:@"%@ · %@",MBXBLReasonText(e),MBXTileAgo([e[@"t"] doubleValue])],@"icon":k==0?@"phone.down.fill":@"message.badge.filled.fill",@"tone":@(k==0?MBXToneRose:MBXToneBlue),@"accent":@YES,@"page":k==0?@"MBXBlockedCallsController":@"MBXBlockedTextsController",@"action":@"openPage"}];
 }
 if(recent.count)[sections addObject:@{@"title":@"RECENTLY STOPPED",@"rows":recent,@"footer":@"Tap one to see details or undo."}];
 else [sections addObject:@{@"title":@"RECENTLY STOPPED",@"rows":@[@{@"title":@"All quiet",@"detail":@"Nothing stopped yet.",@"icon":@"moon.stars.fill",@"tone":@(MBXToneGreen)}]}];
 self.menuSections=sections;
}
@end
