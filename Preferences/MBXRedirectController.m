#import "MBXTileBase.h"
#import "MBXChoiceUI.h"
#import "MBXTips.h"
#import "../Shared/MBXShield.h"
#import "../Shared/MBXRedirectPolicy.h"
#import <notify.h>
// App Redirect Protection: two independent switches (App Store, other apps) and three tiles that open the saved permissions, the blocked
// attempts and the recent redirects. Clearing history never touches permissions; revoking one permission touches only that permission.
// Nothing here says an app "opened": MYbloXX® One. only knows what it stopped, what the person allowed and what it passed on to iOS.
static NSString *MBXRedirectShieldFile(void){return MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.safariguard.plist");}
static NSArray *MBXRedirectGrants(NSString *filter){ // filter: all | appstore | appredirect
 NSMutableArray *out=[NSMutableArray array];
 for(NSDictionary *g in MBXShieldLiveGrants(MBXShieldPermissionsFile())){
  if(!MBXRedirectKindIsRedirect(g[@"kind"]))continue;
  if(![filter isEqual:@"all"]&&![g[@"kind"] isEqual:filter])continue;[out addObject:g];
 }
 return out;
}
static NSArray *MBXRedirectEvents(NSString *filter,BOOL blockedOnly){
 NSMutableArray *out=[NSMutableArray array];
 NSArray *types=[filter isEqual:@"all"]?@[@"appstore",@"appredirect"]:@[filter];
 for(NSDictionary *i in MBXShieldActivityOfTypes(MBXShieldActivityFile(),types))if(!blockedOnly||MBXRedirectOutcomeForReason(i[@"reason"])==MBXOutcomeBlocked)[out addObject:i];
 return out;
}
static NSString *MBXRedirectRoute(NSString *kind,NSString *source,NSString *dest){
 NSString *from=MBXTileAppName(source);return [kind isEqual:@"appstore"]?[from stringByAppendingString:@" → App Store"]:[NSString stringWithFormat:@"%@ → %@",from,MBXTileAppName(dest)];
}

// ---- App Redirect Protection ----------------------------------------------------------------------------------------------------------
// Two switches, three tiles above ONE shared list. A tile filters the list in place. The list never claims an app "opened": MYbloXX® One. only
// knows what it stopped, what you allowed and what it passed on to iOS. Allowing a blocked route from history saves a permission for that
// one source (and destination) only; the launch itself waits for the next matching attempt.
// Can this history entry be turned into a permission without guessing? It needs the kind, a valid source and, for an app-to-app route, a valid destination.
static BOOL MBXRedirectEntryEligible(NSDictionary *e){
 NSString *type=e[@"type"],*source=e[@"source"],*dest=e[@"dest"];
 if(!MBXRedirectKindIsRedirect(type)||MBXRedirectOutcomeForReason(e[@"reason"])!=MBXOutcomeBlocked)return NO;
 return MBXShieldSourceValid(type,source)&&MBXShieldDestValid(type,[type isEqual:@"appstore"]?@"":dest)&&([type isEqual:@"appstore"]||dest.length);
}
@interface MBXRedirectController : MBXTileListBase
@property(nonatomic,strong) NSMutableDictionary *shield;
@property(nonatomic,assign) NSInteger listIndex; // 0 Allowed, 1 Blocked, 2 Recent. In memory only.
@property(nonatomic,strong) NSArray<NSDictionary *> *items;
@end
@implementation MBXRedirectController
- (NSString *)heroTitle{return @"Redirect Protection";}
- (NSString *)heroDetail{return @"Asks before an app opens the App Store or another app.";}
- (NSString *)heroSymbol{return @"arrow.triangle.branch";}
- (MBXTone)heroTone{return MBXToneViolet;}
- (NSArray<NSDictionary *> *)tileSpecs{return @[@{@"label":@"Allowed",@"tone":@(MBXToneGreen),@"symbol":@"checkmark.circle.fill"},@{@"label":@"Blocked",@"tone":@(MBXToneRose),@"symbol":@"hand.raised.fill"},@{@"label":@"Recent",@"tone":@(MBXToneIndigo),@"symbol":@"clock.arrow.circlepath"}];}
- (NSArray<NSString *> *)tileValueTexts{return @[@([MBXRedirectGrants(@"all") count]).stringValue,@([MBXRedirectEvents(@"all",YES) count]).stringValue,@([MBXRedirectEvents(@"all",NO) count]).stringValue];}
- (void)updateTiles{
 [super updateTiles];
 MBXTileApplySelection(self.tableView.tableHeaderView,self.listIndex);
}
- (NSDictionary *)mybNavExtras{return @{@"list":@(self.listIndex)};}
- (void)mybApplyNavExtras:(NSDictionary *)extras{NSInteger index=[extras[@"list"] integerValue];if(index>=0&&index<=2&&index!=self.listIndex){self.listIndex=index;[self rebuildMenu];}}
- (void)tapTile:(NSInteger)index{
 if(index<0||index>2||index==self.listIndex)return;
 self.listIndex=index;[self rebuildMenu];
}
- (NSArray *)listRows{
 NSInteger k=self.listIndex;
 self.items=k==0?MBXRedirectGrants(@"all"):MBXRedirectEvents(@"all",k==1);
 return self.items;
}
- (void)viewDidAppear:(BOOL)animated{
 [super viewDidAppear:animated];
 MBXTipShowOnce(self,@"redirect",@"Redirect Protection",@"To allow a blocked app open, tap it under Blocked and choose how long; to undo, tap it under Allowed.",@"arrow.triangle.branch");
}
- (void)rebuildMenu{
 self.title=@"Redirect Protection";
 self.shield=[[NSDictionary dictionaryWithContentsOfFile:MBXRedirectShieldFile()] mutableCopy]?:[NSMutableDictionary dictionary];
 [self listRows];
 NSInteger k=self.listIndex;NSMutableArray *rows=[NSMutableArray array];
 NSString *empty=k==0?@"No saved permissions":k==1?@"No blocked attempts":@"No recent redirects";
 if(!self.items.count)[rows addObject:@{@"title":empty,@"detail":k==0?@"MYbloXX® One. asks each time.":@"Redirects MYbloXX® One. asks about will appear here.",@"icon":@"checkmark.shield",@"tone":@(MBXToneSlate),@"info":@YES}];
 for(NSUInteger i=0;i<self.items.count;i++)[rows addObject:@{@"item":@(i)}];
 if(self.items.count&&k>0)[rows addObject:@{@"clear":@YES}];
 NSString *header=@[@"ALLOWED",@"BLOCKED ATTEMPTS",@"RECENT"][k];
 NSString *footer=k==0?@"Each permission covers one app opening the App Store or one other app. Tap one to remove it. Temporary ones end by themselves."
  :k==1?@"These are events, not rules. Tap one to allow that exact route, or swipe to dismiss it. Clearing history never removes a permission."
  :@"Newest first. Permission Saved means you allowed it. Tap the link again if it did not open.";
 // The protection level (Off, Standard, Advanced) is chosen on the main screen only. This page is just the three lists.
 self.menuSections=@[@{@"title":header,@"rows":rows,@"footer":footer}];
 [self.tableView reloadData];[self updateTiles];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];
 if(row[@"info"])return MBXTileInfoCell(t,row[@"title"],row[@"detail"],row[@"icon"],MBXToneSlate,NO);
 if(row[@"clear"])return MBXTileInfoCell(t,@"Clear History",@"Removes events only. Saved permissions stay.",@"trash",MBXToneRose,YES);
 NSDictionary *i=self.items[[row[@"item"] integerValue]];
 if(self.listIndex==0){
  NSString *kind=i[@"kind"];NSString *mode=i[@"mode"];
  NSString *length=[mode isEqual:@"block"]?@"Always blocked":[mode isEqual:@"always"]?@"Always allowed":[mode isEqual:@"once"]?@"Allowed once":[NSString stringWithFormat:@"Allowed for 15 minutes · until %@",MBXTileClock([i[@"wallExpiry"] doubleValue])];
  NSString *scope=[kind isEqual:@"appstore"]?@"Any App Store request from this app":@"This app opening this app only";
  return MBXTileInfoCell(t,MBXRedirectRoute(kind,i[@"source"],i[@"dest"]),[NSString stringWithFormat:@"%@ · %@ · tap to revoke",length,scope],[kind isEqual:@"appstore"]?@"bag":@"arrow.up.forward.app",[mode isEqual:@"block"]?MBXToneRose:([mode isEqual:@"always"]?MBXToneGreen:MBXToneViolet),YES);
 }
 NSString *kind=i[@"type"];NSString *reason=i[@"reason"];MBXRedirectOutcome outcome=MBXRedirectOutcomeForReason(reason);NSInteger count=[i[@"count"] integerValue];
 NSString *state=MBXRedirectOutcomeTitle(outcome);if([reason isEqual:@"block-this-time"])state=@"Blocked this time";
 if([reason hasPrefix:@"permission-saved"])state=[reason hasPrefix:@"permission-saved-history"]?@"Allowed · tap the original link again":@"Permission saved · tap the link again";
 NSString *detail=[NSString stringWithFormat:@"%@ · %@%@ · %@",state,MBXRedirectReasonText(reason),count>1?[NSString stringWithFormat:@" · %ld×",(long)count]:@"",MBXTileAgo([i[@"last"] doubleValue])];
 if(outcome==MBXOutcomeBlocked){ // a blocked event can already have been allowed since: say so, so the list is not misleading
  NSDictionary *covered=MBXShieldDecideScheme(MBXShieldPermissionsFile(),kind,i[@"source"],[kind isEqual:@"appstore"]?nil:i[@"dest"],nil,NO);
  if([covered[@"verdict"] isEqual:@"allow"])detail=[detail stringByAppendingString:@" · Allowed now"];
  else if(MBXRedirectEntryEligible(i))detail=[detail stringByAppendingString:@" · tap to allow"];
 }
 return MBXTileInfoCell(t,MBXRedirectRoute(kind,i[@"source"],i[@"dest"]),detail,outcome==MBXOutcomeBlocked?@"hand.raised.fill":outcome==MBXOutcomeSaved?@"checkmark.seal.fill":@"arrow.right.circle.fill",outcome==MBXOutcomeBlocked?MBXToneRose:outcome==MBXOutcomeSaved?MBXToneGreen:MBXToneViolet,outcome==MBXOutcomeBlocked);
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];
 if(row[@"clear"]){
  MBXConfirmDestructive(self,@"Clear redirect history?",@"This removes the history list only. Your saved permissions stay as they are.",@"Clear History",^{MBXShieldClearActivityTypes(MBXShieldActivityFile(),@[@"appstore",@"appredirect"]);[self rebuildMenu];});return;
 }
 if(!row[@"item"])return;
 NSDictionary *i=self.items[[row[@"item"] integerValue]];
 if(self.listIndex==0){
  NSString *ident=i[@"id"];if(!ident)return;
  MBXConfirmDestructive(self,@"Revoke permission?",[NSString stringWithFormat:@"%@ will be asked about again next time. Nothing else changes.",MBXRedirectRoute(i[@"kind"],i[@"source"],i[@"dest"])],@"Revoke",^{MBXShieldRevoke(MBXShieldPermissionsFile(),ident);[self rebuildMenu];});
  return;
 }
 if(MBXRedirectOutcomeForReason(i[@"reason"])==MBXOutcomeBlocked)[self offerAllowForEntry:i];
}
// The action sheet for one blocked attempt. It names the source and destination, saves through the same permission store as the live prompt, and
// covers exactly that route. Allow Once is offered only when the event recorded its link type, so it is never wider than the live question’s.
- (void)offerAllowForEntry:(NSDictionary *)entry{
 NSString *type=entry[@"type"];BOOL store=[type isEqual:@"appstore"];NSString *route=MBXRedirectRoute(type,entry[@"source"],entry[@"dest"]);
 NSArray *facts=@[@[@"From",MBXTileAppName(entry[@"source"])],@[@"To",store?@"App Store":MBXTileAppName(entry[@"dest"])]];
 if(!MBXRedirectEntryEligible(entry)){
  MBXShieldChoice(self,@"Can’t Allow From Here",@"This attempt doesn’t say enough to allow it safely. Tap the original link again and answer the question that appears.",facts,@"exclamationmark.shield.fill",2,@[@{@"title":@"OK",@"style":@"primary"}]);return;
 }
 BOOL onceOK=entry[@"scheme"]!=nil;NSString *scheme=[entry[@"scheme"] length]?entry[@"scheme"]:nil;
 NSMutableArray *actions=[NSMutableArray array];
 void(^add)(NSString *,NSString *,NSString *,NSString *)=^(NSString *title,NSString *detail,NSString *mode,NSString *style){
  __block BOOL saved=NO;
  [actions addObject:@{@"title":title,@"detail":detail,@"style":style,
   @"handler":^{saved=[self saveAllowQuietly:entry mode:mode scheme:scheme];},
   @"result":^NSDictionary *{return saved?@{@"title":@"Allowed",@"message":@"Tap the original link again. This route is now under Allowed.",@"ok":@YES}:@{@"title":@"Couldn’t Save",@"message":[NSString stringWithFormat:@"%@ Nothing was allowed.",MBXShieldSaveFailureReason()],@"ok":@NO};}}];
 };
 if(onceOK)add(@"Allow Once",@"Only the next time, for this exact link",@"once",@"primary");
 add(@"Allow for 15 Minutes",store?@"Any App Store request from this app":@"This app opening this app only",@"temp",onceOK?@"secondary":@"primary");
 add(store?[NSString stringWithFormat:@"Always Allow from %@",MBXTileAppName(entry[@"source"])]:@"Always Allow This Route",store?@"Any App Store request from this app":@"This app opening this app only",@"always",@"secondary");
 [actions addObject:@{@"title":@"Dismiss This Entry",@"style":@"destructive",@"handler":^{MBXShieldDismissActivity(MBXShieldActivityFile(),entry);[self rebuildMenu];}}];
 [actions addObject:@{@"title":@"Cancel",@"style":@"cancel"}];
 NSString *note=onceOK?@"":@" Allow Once is only offered on the live question, because it is tied to the exact link.";
 MBXShieldChoice(self,[@"Allow " stringByAppendingString:route],[NSString stringWithFormat:@"This saves a permission for this route only. The link does not open now: you need to tap the original link again.%@",note],facts,@"arrow.triangle.branch",0,actions);
}
// Saves through the same permission store as the live prompt. Returns whether it was saved; the sheet shows the outcome.
- (BOOL)saveAllowQuietly:(NSDictionary *)entry mode:(NSString *)mode scheme:(NSString *)scheme{
 NSString *type=entry[@"type"],*dest=[type isEqual:@"appstore"]?nil:entry[@"dest"];
 NSDictionary *grant=MBXShieldAddGrantFor(MBXShieldPermissionsFile(),type,entry[@"source"],dest,mode,[mode isEqual:@"once"]?scheme:nil,nil);
 if(grant)MBXShieldRecordActivityScheme(MBXShieldActivityFile(),type,entry[@"source"],dest,[@"permission-saved-history-" stringByAppendingString:mode],nil,NO);
 [self rebuildMenu];return grant!=nil;
}
- (UISwipeActionsConfiguration *)tableView:(UITableView *)t trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)p{
 if(self.listIndex==0)return nil;
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];if(!row[@"item"])return nil;
 NSDictionary *entry=self.items[[row[@"item"] integerValue]];
 UIContextualAction *dismiss=[UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Dismiss" handler:^(UIContextualAction *a,UIView *v,void(^done)(BOOL)){(void)a;(void)v;BOOL ok=MBXShieldDismissActivity(MBXShieldActivityFile(),entry);[self rebuildMenu];done(ok);}];
 return [UISwipeActionsConfiguration configurationWithActions:@[dismiss]];
}
@end
