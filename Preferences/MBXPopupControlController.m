#import "MBXRulesController.h"
#import "MBXTileBase.h"
#import "MBXDesign.h"
#import "MBXChoiceUI.h"
#import "../Shared/MBXDefaults.h"
#import "MBXTips.h"
#import "../Shared/MBXShield.h"
#import "../Shared/MBXWebsiteRules.h"
#import <notify.h>
// Pop-Up Control: the pop-up mode (Strict or Standard), then the three pop-up lists as tiles, and one link to Browser Rules.
// A browser website rule decides whether a page or address loads. A popup permission decides whether a site may open another window.
// Browser rules always apply in supported browsers: there is no switch for them, and no switch for blocked-page notices.
static NSString *MBXPopupShieldFile(void){return MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.safariguard.plist");}
static NSArray *MBXPopupGrants(BOOL blocked){
 NSMutableArray *out=[NSMutableArray array];
 for(NSDictionary *g in MBXShieldLiveGrants(MBXShieldPermissionsFile()))if([g[@"kind"] isEqual:@"popup"]&&([g[@"mode"] isEqual:@"block"]==blocked))[out addObject:g];
 return out;
}

// ---- the three lists ---------------------------------------------------------------------------------------------------------------
@interface MBXPopupListController : MBXTileListBase
@property(nonatomic,copy) NSString *listKind; // allowed | blocked | recent
@property(nonatomic,strong) NSArray<NSDictionary *> *items;
@end
@implementation MBXPopupListController
- (NSString *)heroTitle{return [self.listKind isEqual:@"allowed"]?@"Allowed Pop-Up Sites":[self.listKind isEqual:@"blocked"]?@"Always Blocked Pop-Up Sites":@"Recent Pop-Ups";}
- (NSString *)heroDetail{
 return [self.listKind isEqual:@"allowed"]?@"Websites you let open new windows, and when each permission ends."
  :[self.listKind isEqual:@"blocked"]?@"Websites you chose Always Block for. Only saved rules are listed here."
  :@"New windows MYbloXX® One. stopped recently.";
}
- (NSString *)heroSymbol{return [self.listKind isEqual:@"allowed"]?@"checkmark.circle.fill":[self.listKind isEqual:@"blocked"]?@"nosign":@"clock.arrow.circlepath";}
- (MBXTone)heroTone{return [self.listKind isEqual:@"allowed"]?MBXToneGreen:[self.listKind isEqual:@"blocked"]?MBXToneRose:MBXToneIndigo;}
- (void)rebuildMenu{
 self.title=self.heroTitle;
 self.items=[self.listKind isEqual:@"recent"]?MBXShieldActivityOfTypes(MBXShieldActivityFile(),@[@"popup"]):MBXPopupGrants([self.listKind isEqual:@"blocked"]);
 [self.tableView reloadData];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{return 1;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return self.items.count?self.items.count+1:1;}
- (NSString *)sectionHeaderTitle:(NSInteger)s{return [self.listKind isEqual:@"allowed"]?@"ALLOWED":[self.listKind isEqual:@"blocked"]?@"ALWAYS BLOCKED":@"RECENT";}
- (NSString *)sectionFooterTitle:(NSInteger)s{
 if([self.listKind isEqual:@"allowed"])return @"Each permission covers exactly one website and only lets it open new windows. It does not change which websites those windows may open. Temporary permissions end by themselves. Tap a row to revoke it and be asked again.";
 if([self.listKind isEqual:@"blocked"])return @"A saved Always Block stops that website from opening windows without asking. A one-time Block This Time is never saved here. Tap a row to remove the rule.";
 return @"Clearing this list does not remove any saved permission or Always Block rule. The latest 40 events are kept, with the website and the reason, never full addresses.";
}
- (void)tileTapped:(UITapGestureRecognizer *)tap{
 [super tileTapped:tap];
 if(tap.state==UIGestureRecognizerStateEnded&&self.menuSections.count>1)[self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1] atScrollPosition:UITableViewScrollPositionTop animated:YES];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 BOOL recent=[self.listKind isEqual:@"recent"];
 if(!self.items.count){
  return MBXTileInfoCell(t,recent?@"No recent pop-ups":[self.listKind isEqual:@"blocked"]?@"No Always Block rules":@"No allowed pop-up sites",recent?@"Blocked pop-ups appear here.":[self.listKind isEqual:@"blocked"]?@"Choose Always Block on a pop-up question to add one.":@"Pop-ups ask each time.",@"checkmark.shield",MBXToneSlate,NO);
 }
 if(p.row==(NSInteger)self.items.count){
  return MBXTileInfoCell(t,recent?@"Clear Recent Pop-Ups":[self.listKind isEqual:@"blocked"]?@"Remove All Always Block Rules":@"Revoke All Allowed Sites",recent?@"Removes this history only. Saved permissions and rules stay.":@"Removes these saved rules. Pop-up history stays.",@"trash",MBXToneRose,YES);
 }
 NSDictionary *i=self.items[p.row];
 if(recent){
  NSString *reason=i[@"reason"];BOOL once=[reason isEqual:@"popup-block-once"],rule=[reason isEqual:@"popup-saved-block"];NSInteger count=[i[@"count"] integerValue];
  NSString *state=once?@"Blocked this time":rule?@"Blocked by Always Block":@"Blocked";
  return MBXTileInfoCell(t,[i[@"source"] length]?i[@"source"]:@"Unknown website",[NSString stringWithFormat:@"%@ · %@%@%@ · %@",state,MBXShieldReasonText(reason),[i[@"dest"] length]?[@" → " stringByAppendingString:i[@"dest"]]:@"",count>1?[NSString stringWithFormat:@" · %ld×",(long)count]:@"",MBXTileAgo([i[@"last"] doubleValue])],@"macwindow",MBXToneRose,NO);
 }
 BOOL block=[self.listKind isEqual:@"blocked"];
 return MBXTileInfoCell(t,i[@"source"],block?@"This website · Always blocked from opening windows · tap to remove":[NSString stringWithFormat:@"This website · %@ · tap to revoke",MBXTileDuration(i[@"mode"],[i[@"wallExpiry"] doubleValue])],block?@"nosign":@"macwindow",block?MBXToneRose:[i[@"mode"] isEqual:@"always"]?MBXToneGreen:MBXToneAmber,YES);
}
- (void)revokeIDs:(NSArray<NSString *> *)ids{for(NSString *ident in ids)MBXShieldRevoke(MBXShieldPermissionsFile(),ident);[self rebuildMenu];}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];if(!self.items.count)return;
 BOOL recent=[self.listKind isEqual:@"recent"],block=[self.listKind isEqual:@"blocked"];
 if(p.row==(NSInteger)self.items.count){
  if(recent){MBXConfirmDestructive(self,@"Clear recent pop-ups?",@"This removes the history list only. Saved permissions and Always Block rules stay as they are.",@"Clear History",^{MBXShieldClearActivityTypes(MBXShieldActivityFile(),@[@"popup"]);[self rebuildMenu];});return;}
  NSMutableArray *ids=[NSMutableArray array];for(NSDictionary *g in self.items)if(g[@"id"])[ids addObject:g[@"id"]];
  MBXConfirmDestructive(self,block?@"Remove all Always Block rules?":@"Revoke all allowed sites?",block?@"These websites will be asked about again. Pop-up history is not affected.":@"These websites will be asked about again. Pop-up history is not affected.",block?@"Remove All":@"Revoke All",^{[self revokeIDs:ids];});return;
 }
 if(recent)return;
 NSDictionary *g=self.items[p.row];NSString *ident=g[@"id"];if(!ident)return;
 MBXConfirmDestructive(self,block?@"Remove this rule?":@"Revoke permission?",block?@"This website will be asked about again next time.":@"It stops working immediately. You will be asked again next time.",block?@"Remove":@"Revoke",^{[self revokeIDs:@[ident]];});
}
@end

// The three pop-up lists open from Pop-Up Permissions. Each one is the same list controller with its kind fixed.
@interface MBXPopupAllowedController : MBXPopupListController @end
@implementation MBXPopupAllowedController
- (instancetype)init{self=[super init];if(self)self.listKind=@"allowed";return self;}
@end
@interface MBXPopupBlockedController : MBXPopupListController @end
@implementation MBXPopupBlockedController
- (instancetype)init{self=[super init];if(self)self.listKind=@"blocked";return self;}
@end
@interface MBXPopupRecentController : MBXPopupListController @end
@implementation MBXPopupRecentController
- (instancetype)init{self=[super init];if(self)self.listKind=@"recent";return self;}
@end

// ---- Browser Rules ------------------------------------------------------------------------------------------------------------------
// The websites and page addresses a browser always blocks or always allows. Separate from pop-ups: these decide whether a page loads at all.
@interface MBXBrowserRulesController : MBXRulesController @end
@implementation MBXBrowserRulesController
- (BOOL)isShieldRules{return YES;}
- (NSString *)heroTitle{return @"Browser Rules";}
- (NSString *)heroDetail{return @"Websites and page addresses your browsers always block or always allow.";}
@end

// ---- Pop-Up Control ----------------------------------------------------------------------------------------------------------------
// The three tiles are the three real pop-up lists: sites always blocked, sites allowed to open windows, and the recent attempts. Each tile opens its list.
@interface MBXPopupControlController : MBXRulesController @end
@implementation MBXPopupControlController
- (BOOL)isShieldRules{return YES;}
- (BOOL)usesStatHero{return YES;}
- (BOOL)usesSearch{return NO;}
- (NSInteger)tileSelection{return -1;}
- (NSString *)heroTitle{return @"Pop-Up Control";}
- (NSString *)heroDetail{return @"Tap Blocked, Allowed or Activity to see your pop-up sites and the recent attempts.";}
- (NSArray<NSDictionary *> *)tileSpecs{return @[@{@"label":@"Blocked",@"tone":@(MBXToneRose),@"symbol":@"nosign"},@{@"label":@"Allowed",@"tone":@(MBXToneGreen),@"symbol":@"checkmark.circle.fill"},@{@"label":@"Activity",@"tone":@(MBXToneIndigo),@"symbol":@"clock.arrow.circlepath"}];}
- (UIView *)makeHero{
 NSArray *values=nil;UISegmentedControl *segment=nil;
 UIView *hero=MBXStatHero(@"macwindow.on.rectangle",MBXToneRose,self.heroTitle,self.heroDetail,self.tileSpecs,@[],-1,self,@selector(tileTapped:),@selector(segmentChanged),&values,&segment);
 [self setValue:values forKey:@"tileValues"];return hero;
}
- (void)updateTiles{
 NSArray *counts=@[@([MBXPopupGrants(YES) count]),@([MBXPopupGrants(NO) count]),@([MBXShieldActivityOfTypes(MBXShieldActivityFile(),@[@"popup"]) count])];
 NSArray<UILabel *> *labels=[self valueForKey:@"tileValues"];
 for(NSUInteger i=0;i<labels.count&&i<counts.count;i++)MBXCountUp(labels[i],[counts[i] integerValue]);
}
- (void)tileTapped:(UITapGestureRecognizer *)tap{
 if(tap.state!=UIGestureRecognizerStateEnded)return;
 MBXPressPulse(tap.view);[[UIImpactFeedbackGenerator new] impactOccurred];
 NSInteger index=tap.view.tag-1000;if(index<0||index>2||!self.navigationController)return;
 Class page=NSClassFromString(@[@"MBXPopupBlockedController",@"MBXPopupAllowedController",@"MBXPopupRecentController"][index]);
 if(page)[self.navigationController pushViewController:[page new] animated:YES];
}
- (NSMutableDictionary *)shieldNow{return [[NSDictionary dictionaryWithContentsOfFile:MBXPopupShieldFile()] mutableCopy]?:[NSMutableDictionary dictionary];}
- (void)viewDidAppear:(BOOL)animated{
 [super viewDidAppear:animated];
 MBXTipShowOnce(self,@"popup",@"Pop-Up Control",@"Pop-ups live here. Tap Blocked, Allowed or Activity to see your sites. Page clutter is in Extras. The “i” buttons explain each choice.",@"macwindow.on.rectangle");
}
- (void)openModeInfo{MBXMessage(self,@"Pop-Up Mode",@"Strict\nBlocks every new window until you allow the website. This is the safest choice and the default.\n\nStandard\nLets through a window you opened with a tap, unless it goes to a website your rules block. Blocks windows that open on their own.\n\nWhichever you pick, a notice appears when a window is blocked and you can allow that website once, for a while, or always.");}
- (void)setMode:(NSString *)mode{
 NSMutableDictionary *shield=self.shieldNow;if([MBXShieldPopupMode(shield) isEqual:mode])return;shield[@"PopupMode"]=mode;
 if(![shield writeToFile:MBXPopupShieldFile() atomically:YES]){MBXComplete(self,NO,@"Couldn’t save",@"Your previous settings are retained.");[self rebuildMenu];return;}
 notify_post("one.myxxdev.mybloxx.safariguard.changed");[self refreshFilesBackup];[self rebuildMenu];
}
- (void)rebuildMenu{
 self.title=@"Pop-Up Control";
 NSDictionary *shield=self.shieldNow;BOOL standard=[MBXShieldPopupMode(shield) isEqual:@"standard"];
 NSArray *mode=@[@{@"title":@"Pop-Up Mode",@"detail":standard?@"Standard. A window you opened with a tap is let through.":@"Strict. Every new window is blocked until you allow it.",@"icon":@"slider.horizontal.3",@"accent":@(YES),@"tone":@(MBXToneRose),@"modeButtons":@YES}];
 NSUInteger ruleCount=0;for(NSString *key in @[@"Blocked",@"Allowed",@"URLs"]){id list=shield[key];if([list isKindOfClass:NSArray.class])ruleCount+=[list count];}
 self.menuSections=@[
  @{@"title":@"POP-UPS",@"rows":mode,@"footer":@"Turn pop-up blocking on or off from the main screen. When a website tries to open a window you are asked: Allow Once, Allow for 15 Minutes, Always Allow, Always Block or Block This Time."},
  @{@"title":@"BROWSER RULES",@"rows":@[@{@"title":@"Browser Rules",@"detail":ruleCount?[NSString stringWithFormat:@"%lu saved · pages your browsers always block or allow",(unsigned long)ruleCount]:@"Pages your browsers always block or allow",@"icon":@"safari.fill",@"tone":@(MBXToneBlue),@"page":@"MBXBrowserRulesController",@"action":@"openPage"}],
   @"footer":@"These decide whether a page loads at all. They are separate from pop-ups, which are only about new windows."}];
 [self.tableView reloadData];[self updateTiles];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];NSString *key=row[@"switch"];
 MBXPrismCell *cell=[self cardForEntry:row table:t];
 MBXClearChoiceViews(cell);
 if(row[@"modeButtons"]){
  [cell refreshContent];__weak typeof(self) weak=self;BOOL standard=[MBXShieldPopupMode(self.shieldNow) isEqual:@"standard"];
  MBXAddChoiceButtons(cell,@[@{@"title":@"Strict",@"on":@(!standard),@"handler":^{[weak setMode:@"strict"];}},@{@"title":@"Standard",@"on":@(standard),@"handler":^{[weak setMode:@"standard"];}}],MBXToneRose);
  MBXAttachInfoButton(cell,@"What the pop-up modes do",MBXToneRose,^{[weak openModeInfo];});cell.selectionStyle=UITableViewCellSelectionStyleNone;
 }
 if(key.length){
  MBXPrismSwitch *toggle=[MBXPrismSwitch new];toggle.key=key;toggle.onTintColor=MBXAccent();
  toggle.on=[self.shieldNow[key] boolValue];
  [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];cell.mybAccessoryView=toggle;cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];
 }
 return cell;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];
 if(row[@"modeButtons"]||row[@"switch"]){[t deselectRowAtIndexPath:p animated:YES];return;}
 if(row[@"page"]){[t deselectRowAtIndexPath:p animated:YES];Class page=NSClassFromString(row[@"page"]);if(page&&self.navigationController)[self.navigationController pushViewController:[page new] animated:YES];return;}
 [super tableView:t didSelectRowAtIndexPath:p];
}
- (void)toggleChanged:(MBXPrismSwitch *)toggle{
 if(!toggle.key.length)return;
 NSMutableDictionary *shield=self.shieldNow;shield[toggle.key]=@(toggle.on);
 if(![shield writeToFile:MBXPopupShieldFile() atomically:YES]){MBXComplete(self,NO,@"Couldn’t save",@"Your previous settings are retained.");[self rebuildMenu];return;}
 notify_post("one.myxxdev.mybloxx.safariguard.changed");[self refreshFilesBackup];[self rebuildMenu];
}
@end
