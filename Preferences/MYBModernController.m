#import "../Shared/MYBMYbloXXProfile.h"
#import "MYBMenuBase.h"
#import <roothide.h>
#import "MYBDesign.h"
#import "MYBTips.h"
#import "MYBReserveBar.h"
#import "../Shared/MYBProxyCheck.h"
#import "../Shared/MYBOutcomeText.h"
#import "../Shared/MYBModeNames.h"
#import "../Shared/MYBOptions.h"
#import "../Shared/MYBModeCatalog.h"
#import "../Shared/MYBRuntimeStatus.h"
#import "../Shared/MYBStatusModel.h"
#import <notify.h>
#if !MYB_PREVIEW_HARNESS
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#endif
#import <math.h>
#import <objc/message.h>
extern NSString *MYBPath(NSString *relativePath);
@protocol MYBDashboardScrollOwner <NSObject>
- (void)mybDashboardDidScroll:(UIScrollView *)scroll;
@end
@interface MYBDashboardController : MYBMenuBase
@property(nonatomic,assign) NSInteger localHealth;
@property(nonatomic,copy) NSString *heroKey;
@property(nonatomic,strong) NSTimer *statusTimer;
@property(nonatomic,assign) int statusNotifyToken;
@property(nonatomic,strong) NSNumber *statusRefreshError;
@property(nonatomic,strong) NSDate *statusRefreshAttempt;
@property(nonatomic,assign) BOOL statusRefreshing;
@property(nonatomic,assign) NSInteger statusRefreshFailures;
@property(nonatomic,strong) NSDictionary *statusCache;
@property(nonatomic,readonly) UITableView *modernTable;
@property(nonatomic,assign) BOOL modesExpanded; // in memory only: every launch starts collapsed
@property(nonatomic,assign) BOOL reserveExpanded; // same for the MYXX Reserve bar
@property(nonatomic,assign) BOOL adBlockExpanded; // same for the AdTrax bar
@property(nonatomic,assign) int reserveLevelCache; // 0 = read again; keeps disk reads out of the open/close animation
@property(nonatomic,assign) int reserveOnCache;    // 0 = read again, 1 = On, 2 = Off
@end
// The scroll position that shows the very end of a table, footer included. Used when a group at the bottom opens, so the new rows are never left below the edge.
static CGFloat MYBBottomOffset(UITableView *table){return MAX(-table.adjustedContentInset.top,table.contentSize.height+table.adjustedContentInset.bottom-table.bounds.size.height);}
@implementation MYBDashboardController
- (UITableView *)modernTable{return self.tableView;}
- (void)scrollViewDidScroll:(UIScrollView *)scroll{
 id<MYBDashboardScrollOwner> owner=(id<MYBDashboardScrollOwner>)self.chromeOwner;
 if([owner respondsToSelector:@selector(mybDashboardDidScroll:)])[owner mybDashboardDidScroll:scroll];
}
- (BOOL)mybHasBrandedHeader{return YES;} // read by MYBStyleNavigation: the bar title stays hidden until this header scrolls away
- (NSDictionary *)state{return [NSDictionary dictionaryWithContentsOfFile:MYBMobileFile(@"/var/mobile/Library/MYbloXXOne/State.plist")]?:@{};}
- (NSString *)mode{NSString *mode=MYBMigrateModeID(self.state[@"mode"])?:@"Default";if([mode isEqual:@"Custom"]){for(NSString *dir in @[@"PACCurrent",@"PAC"]){NSString *path=MYBMobileFile([NSString stringWithFormat:@"/var/mobile/Library/MYbloXXOne/%@/Custom.pac",dir]);NSString *script=[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
  if([script hasPrefix:@"// MYbloXX® One. Proxy Override\n"] || [script hasPrefix:@"// MYbloXX® Proxy Override\n"])return @"Proxy";}}return mode;}
// Real protection only: the managed link is MYbloXX’s AND its temporary inline-PAC target is
// intact. A link whose target has vanished is shown as needing attention, never as enabled.
- (NSDictionary *)runtime{return MYBRuntimeStatusMirrored(MYBMobileFile(@"/var/mobile/Library/MYbloXXOne/RuntimeStatus.plist"));}
- (BOOL)enabled{return [self.runtime[@"enabled"] boolValue];}
// Verified protection only: configured on disk AND confirmed by the helper as the expected rules in the system’s
// effective proxy settings. "Configured" alone is shown as needing confirmation, never as plain Enabled.
- (NSString *)protection{return MYBRuntimeProtection(self.runtime);}
- (BOOL)intendedEnabled{return [self.state[@"enabled"] boolValue];}
// Structured status (Shared/MYBStatusModel.h): explicit state, explanation and tone; never inferred from text.
- (NSDictionary *)computeStatusModel{
 NSDictionary *m=MYBStatusModel(self.runtime,[self intendedEnabled],self.statusRefreshError);
 // A MYbloXX® One. profile (installed by Legacy Mode or by hand) is doing the blocking: say so instead of "another configuration".
 if(![m[@"active"] boolValue]&&[MYBInstalledMYbloXXProfile()[@"installed"] boolValue])
  return @{@"kind":@"profile",@"title":@"Legacy Profile Active",@"detail":@"A MYbloXX® One. profile is installed on this iPhone and is blocking for you. Open Supervision & Legacy Mode to switch to native protection.",@"tone":@"positive",@"active":@NO,@"refresh":@NO};
 return m;
}
- (NSDictionary *)statusModel{return self.statusCache?:[self computeStatusModel];}
- (BOOL)configurationLoaded{return [[self statusModel][@"active"] boolValue];}
- (NSString *)protectionText{NSDictionary *m=[self statusModel];return [NSString stringWithFormat:@"%@: %@",m[@"title"],m[@"detail"]];}
- (NSString *)heroEyebrow{return nil;}
// Five taps on the MYbloXX® One. header open the Private Items page itself. It is not listed anywhere else.
- (void)privateSectionTapped:(UITapGestureRecognizer *)tap{
 if(tap.state!=UIGestureRecognizerStateRecognized||!self.navigationController)return;
 if([self.navigationController.topViewController isKindOfClass:NSClassFromString(@"MYBPrivateItemsController")])return;
 Class page=NSClassFromString(@"MYBPrivateItemsController");UIViewController *next=page?[page new]:nil;if(!next)return;
 UINotificationFeedbackGenerator *haptic=[UINotificationFeedbackGenerator new];[haptic notificationOccurred:UINotificationFeedbackTypeSuccess];
 [self.navigationController pushViewController:next animated:YES];
}
- (UIView *)makeHero{
 NSDictionary *m=[self statusModel];UIView *hero=MYBDashboardHero(m[@"title"],m[@"detail"],m[@"tone"],MYBModeDisplay(self.mode));
 UITapGestureRecognizer *five=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(privateSectionTapped:)];five.numberOfTapsRequired=5;five.cancelsTouchesInView=NO;
 hero.userInteractionEnabled=YES;[hero addGestureRecognizer:five];
 return hero;
}
// The hero only changes when what it shows changes; rebuilding it on every
// refresh re-assigns the table header and makes the page jump while scrolling.
- (void)refreshHeroIfNeeded{
 NSDictionary *m=[self statusModel];
 NSString *key=[NSString stringWithFormat:@"%@|%@|%@|%@",m[@"kind"],m[@"detail"],m[@"tone"],MYBModeDisplay(self.mode)];
 // Another configuration is holding the proxy: if it is an old MYbloXX profile, offer the one-tap switch (once per launch, never nagging).
 static BOOL offeredOldProfile;
 if([m[@"kind"] isEqual:@"foreign"]&&!offeredOldProfile){offeredOldProfile=YES;dispatch_async(dispatch_get_main_queue(),^{[self offerOldProfileIfPresent];});}
 if([key isEqual:self.heroKey]&&self.tableView.tableHeaderView)return;
 // Replacing the header must not move what the user is reading.
 BOOL changed=self.heroKey!=nil;
 CGPoint offset=self.tableView.contentOffset;self.heroKey=key;[self refreshHero];
 if(offset.y>0)[self.tableView setContentOffset:offset animated:NO];
 if(changed)MYBStatusPop([self.tableView.tableHeaderView viewWithTag:91]); // one-shot, only when the status really changed
}
- (void)viewDidLoad{
 [super viewDidLoad];self.title=@"MYbloXX® One.";[self checkLocalHealth];
 // iOS is asked about profiles in the background; when the answer arrives the status card is redrawn.
 __weak typeof(self) weak=self;
 [NSNotificationCenter.defaultCenter addObserverForName:MYBProfileStateChanged object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;typeof(self) me=weak;if(!me)return;me.statusCache=[me computeStatusModel];[me refreshHeroIfNeeded];[me rebuildMenu];}];
}
- (void)dealloc{[NSNotificationCenter.defaultCenter removeObserver:self];}
- (void)viewWillAppear:(BOOL)animated{
 [super viewWillAppear:animated];
 [self rebuildMenu];
 [self checkLocalHealth];
}
static BOOL MYBRestoreTried; // once per Settings process: the first appearance may restore, every later one means the person came back here themselves
- (void)viewDidAppear:(BOOL)animated{
 [super viewDidAppear:animated];[self startLiveStatus];
 if(!MYBRestoreTried){MYBRestoreTried=YES;if(self.navigationController.topViewController==self)MYBNavRestore(self.navigationController);}
 else MYBNavClear();
 // The welcome screen on the Home Screen cannot remove a profile; it opens Settings with this note, and the offer appears straight away.
 // The purple shield on the Home Screen opens Settings with this note: go straight to the MYXX Shield screen (only if the note is fresh).
 NSString *shieldNote=MYBMobileFile(@"/var/mobile/Library/MYbloXXOne/OpenShield");
 if([NSFileManager.defaultManager fileExistsAtPath:shieldNote]){
  NSDate *made=[[NSFileManager.defaultManager attributesOfItemAtPath:shieldNote error:NULL] fileModificationDate];
  [NSFileManager.defaultManager removeItemAtPath:shieldNote error:NULL];
  Class shield=NSClassFromString(@"MYBShieldController");
  if(shield&&made&&-[made timeIntervalSinceNow]<30){
   __weak typeof(self) weak=self;
   dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{typeof(self) me=weak;if(me&&me.navigationController&&me.navigationController.topViewController==me)[me.navigationController pushViewController:[shield new] animated:YES];});
  }
 }
 NSString *note=MYBMobileFile(@"/var/mobile/Library/MYbloXXOne/WelcomeFix");
 if([NSFileManager.defaultManager fileExistsAtPath:note]){
  [NSFileManager.defaultManager removeItemAtPath:note error:NULL];
  __weak typeof(self) weak=self;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.7*NSEC_PER_SEC)),dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{BOOL installed=[MYBInstalledMYbloXXProfileSync()[@"installed"] boolValue];dispatch_async(dispatch_get_main_queue(),^{typeof(self) me=weak;if(me&&installed)[me offerRemoveMYbloXXProfileThen:^(__unused int rc){[me rebuildMenu];}];});});
 }
}
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];[self stopLiveStatus];}
- (void)viewDidDisappear:(BOOL)animated{
 [super viewDidDisappear:animated];
 [self stopLiveStatus]; // no health probe, timer or observer may outlive the screen
}
// ---- live status: helper notification + bounded polling, only while visible and in the foreground ----
- (void)startLiveStatus{
 if(self.statusTimer)return;
 __weak typeof(self) weak=self;
 int token=0;if(notify_register_dispatch("one.myxxdev.mybloxx.statuschanged",&token,dispatch_get_main_queue(),^(__unused int t){[weak statusTick];})==NOTIFY_STATUS_OK)self.statusNotifyToken=token;
 self.statusTimer=[NSTimer scheduledTimerWithTimeInterval:5 repeats:YES block:^(__unused NSTimer *t){[weak statusTick];}];self.statusTimer.tolerance=1;
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(stopLiveStatus) name:UIApplicationDidEnterBackgroundNotification object:nil];
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(resumeLiveStatus) name:UIApplicationWillEnterForegroundNotification object:nil];
 [self statusTick];
}
- (void)resumeLiveStatus{if(self.viewIfLoaded.window)[self startLiveStatus];}
- (void)stopLiveStatus{
 [self.statusTimer invalidate];self.statusTimer=nil;
 if(self.statusNotifyToken){notify_cancel(self.statusNotifyToken);self.statusNotifyToken=0;}
 [NSNotificationCenter.defaultCenter removeObserver:self name:UIApplicationDidEnterBackgroundNotification object:nil];
 [NSNotificationCenter.defaultCenter removeObserver:self name:UIApplicationWillEnterForegroundNotification object:nil];
}
- (void)statusTick{
 if(!self.viewIfLoaded.window||UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
 __weak typeof(self) weak=self;
 // File reads and hashing stay off the main thread.
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
  NSDictionary *m=[weak computeStatusModel];
  dispatch_async(dispatch_get_main_queue(),^{
   typeof(self) me=weak;if(!me||!me.viewIfLoaded.window)return;
   me.statusCache=m;[me refreshHeroIfNeeded];
   if([m[@"refresh"] boolValue])[me requestVerification];
  });
 });
}
// Ask the helper (silently, never blocking the UI) to publish a fresh verification. At most one request in flight,
// one per 15 s, backing off to one per minute after repeated failures. A failure is shown, not hidden.
- (void)requestVerification{
#if !MYB_PREVIEW_HARNESS
 if(self.statusRefreshing||self.busy)return;
 NSTimeInterval gap=self.statusRefreshFailures>=3?60:15;
 if(self.statusRefreshAttempt&&-[self.statusRefreshAttempt timeIntervalSinceNow]<gap)return;
 self.statusRefreshing=YES;self.statusRefreshAttempt=[NSDate date];
 __weak typeof(self) weak=self;
 [self silentHelper:@[@"statuspublish"] completion:^(int rc){
  typeof(self) me=weak;if(!me)return;
  me.statusRefreshing=NO;me.statusRefreshError=rc?@(rc):nil;me.statusRefreshFailures=rc?me.statusRefreshFailures+1:0;
  me.statusCache=[me computeStatusModel];[me refreshHeroIfNeeded];
 }];
#endif
}
// One short list. Every feature keeps a destination, but explanations and detailed status live inside those screens.
// Blocking Mode expands in place: Default is the base and the five options can be combined; collapsed is the default.
- (NSArray *)modeRows{
 NSMutableArray *rows=[NSMutableArray array];
 for(NSDictionary *m in MYBModeTable())[rows addObject:@{@"title":MYBModeName(m[@"mode"]),@"detail":[m[@"mode"] isEqual:@"Default"]?@"Always on. Options below are added to it.":m[@"short"],@"icon":m[@"icon"],@"mode":m[@"mode"],@"recommended":@([m[@"mode"] isEqual:@"blockAdSense"])}];
 [rows addObject:@{@"title":@"Exact Differences",@"icon":@"info.circle",@"page":@"MYBModeInfoController",@"action":@"openPage",@"inline":@YES}];
 return rows;
}
// Proxy Override is a Custom PAC written by MYbloXX® One. that is currently the selected mode (same test as the Proxy Override page).
static BOOL MYBProxyOverrideActive(void){
 NSDictionary *state=[NSDictionary dictionaryWithContentsOfFile:MYBMobileFile(@"/var/mobile/Library/MYbloXXOne/State.plist")];
 if(![state[@"mode"] isEqual:@"Custom"]||![state[@"enabled"] boolValue])return NO;
 for(NSString *dir in @[@"PACCurrent",@"PAC"]){NSString *path=MYBMobileFile([NSString stringWithFormat:@"/var/mobile/Library/MYbloXXOne/%@/Custom.pac",dir]);
  NSString *script=[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
  if([script hasPrefix:@"// MYbloXX® One. Proxy Override\n"] || [script hasPrefix:@"// MYbloXX® Proxy Override\n"])return YES;}
 return NO;
}
extern NSString *MYBActivitySummaryLine(void);
extern void MYBActivityToday(NSInteger *web,NSInteger *calls,NSInteger *texts);
// The Today card: what MYbloXX® One. stopped since midnight, as three bars scaled to the busiest of them.
static NSDictionary *MYBTodayRow(void){
 NSInteger w=0,c=0,t=0;MYBActivityToday(&w,&c,&t);double peak=MAX(1,MAX(w,MAX(c,t)));
 return @{@"title":@"Stopped Today",@"detail":(w+c+t)?[NSString stringWithFormat:@"%ld in total, all kept on this iPhone",(long)(w+c+t)]:@"Nothing yet. It shows up here as it happens.",@"icon":@"chart.bar.xaxis",@"accent":@YES,@"tone":@(MYBToneViolet),@"page":@"MYBProtectionActivityController",@"action":@"openPage",
  @"meters":@[@{@"label":@"Sites",@"fraction":@(w/peak),@"count":[NSString stringWithFormat:@"%ld",(long)w],@"tone":@(MYBToneViolet)},@{@"label":@"Calls",@"fraction":@(c/peak),@"count":[NSString stringWithFormat:@"%ld",(long)c],@"tone":@(MYBToneRose)},@{@"label":@"Texts",@"fraction":@(t/peak),@"count":[NSString stringWithFormat:@"%ld",(long)t],@"tone":@(MYBToneBlue)}]};
}
// The main screen: protection status, one compact activity row, and the destinations in four groups. Nothing here explains itself twice.
- (NSArray *)buildSections{
 NSMutableArray *more=[NSMutableArray array];
 if(MYBProxyOverrideActive())[more addObject:@{@"title":@"Proxy Override is On",@"detail":@"Web traffic goes through your own proxy. Tap to change or turn it off.",@"icon":@"network",@"accent":@YES,@"tone":@(MYBToneAmber),@"page":@"MYBProxyOverrideController",@"action":@"openPage"}];
 [more addObjectsFromArray:@[
  @{@"title":@"Backup, Restore & Updates",@"icon":@"externaldrive.badge.timemachine",@"page":@"MYBBackupController",@"action":@"openPage"},
  @{@"title":@"Advanced",@"detail":@"noXXX PIN, supervision, diagnostics",@"icon":@"gearshape.2.fill",@"page":@"MYBAdvancedSettingsController",@"action":@"openPage"},
  @{@"title":@"Help & Repair",@"icon":@"lifepreserver",@"page":@"MYBTroubleshootingController",@"action":@"openPage"}]];
 // Order: what blocks (AdTrax, browsers), what each app may do, the connection itself, what stays private, the battery, then the housekeeping.
 NSMutableArray *protectionRows=[[self adBlockRows] mutableCopy];
 [protectionRows addObject:@{@"title":@"Browser Controls",@"detail":@"Pop-ups, redirects, Safari cleanup",@"icon":@"safari",@"page":@"MYBBrowserControlsController",@"action":@"openPage"}];
 NSArray *appRows=@[
  @{@"title":@"App Controls",@"detail":@"Per app: internet access and Bypass Blocking",@"icon":@"square.grid.2x2.fill",@"page":@"MYBAppNetworkController",@"action":@"openPage"},
  @{@"title":@"Network",@"detail":@"Speed, usage, DNS, blocked servers",@"icon":@"antenna.radiowaves.left.and.right",@"page":@"MYBNetPulseController",@"action":@"openPage"}];
 NSArray *privacyRows=@[
  @{@"title":@"MYXX Shield",@"detail":@"Calls, texts and private items",@"icon":@"shield.lefthalf.filled",@"page":@"MYBShieldController",@"action":@"openPage"},
  @{@"title":@"App Lock & Previews",@"icon":@"lock.shield.fill",@"page":@"MYBAppLockController",@"action":@"openPage"},
  @{@"title":@"Notification Privacy",@"icon":@"bell.slash.fill",@"page":@"MYBNotifPrivacyController",@"action":@"openPage"}];
 return @[
 @{@"title":@"TODAY",@"rows":@[MYBTodayRow()]},
 @{@"title":@"BLOCKING",@"rows":protectionRows},
 @{@"title":@"APPS & NETWORK",@"rows":appRows},
 @{@"title":@"PRIVACY",@"rows":privacyRows},
 @{@"title":@"BATTERY",@"rows":[self reserveRows],@"footer":@"Tap the bar to choose the battery level. SleepTrax delays a dead battery, it does not prevent one. Plug in power to wake your phone."},
 @{@"title":@"MORE",@"rows":more}];
}
// AdTrax: ad and tracker blocking, folded into one expandable bar with the shared purple switch (same pattern as
// SleepTrax below). Collapsed, it is the on/off switch plus the current mode. Opened, it holds everything that used
// to live on its own separate ad/tracker blocking destination page: Blocking Mode (its own inline expander,
// unchanged), Custom Rules, In-App Ad Blocking, and Protection Activity -- the rules, exceptions, controls and
// status the redesign asks to bring together. Browser Controls stays its own row right after;
// only the old Protection switch and that old separate destination page are gone.
// The rows the bar reveals when opened, regardless of whether it is open right now: toggleAdBlock needs this exact
// count (how many rows are about to be inserted, or were there to be removed) before it flips self.adBlockExpanded.
- (NSArray *)adBlockExpandedRows{
 NSMutableArray *rows=[NSMutableArray arrayWithObject:
  @{@"title":@"Blocking Mode",@"detail":[@"Websites & network: " stringByAppendingString:MYBModeDisplay(self.mode)],@"icon":@"line.3.horizontal.decrease.circle",@"expander":@YES}];
 if(self.modesExpanded)[rows addObjectsFromArray:[self modeRows]];
 [rows addObjectsFromArray:@[
  @{@"title":@"Custom Rules",@"detail":@"Allow or block websites, phone-wide",@"icon":@"list.bullet.rectangle",@"page":@"MYBRulesController",@"action":@"openPage"},
  @{@"title":@"In-App Ad Blocking",@"detail":@"Hide ads inside supported apps",@"icon":@"nosign",@"page":@"MYBInAppAdsController",@"action":@"openPage"},
  @{@"title":@"Protection Activity",@"detail":MYBActivitySummaryLine(),@"icon":@"chart.bar.xaxis",@"page":@"MYBProtectionActivityController",@"action":@"openPage"}]];
 return rows;
}
- (NSArray *)adBlockRows{
 NSMutableArray *rows=[NSMutableArray arrayWithObject:
  @{@"title":@"AdTrax",@"detail":self.busy?@"Applying...":[@"Websites & network: " stringByAppendingString:MYBModeDisplay(self.mode)],@"icon":@"nosign",@"accent":@YES,@"tone":@(MYBToneViolet),@"adBlockBar":@YES}];
 if(self.adBlockExpanded)[rows addObjectsFromArray:[self adBlockExpandedRows]];
 return rows;
}
- (NSIndexPath *)adBlockBarPath{
 for(NSUInteger s=0;s<self.menuSections.count;s++){NSArray *rows=self.menuSections[s][@"rows"];for(NSUInteger i=0;i<rows.count;i++)if(rows[i][@"adBlockBar"])return [NSIndexPath indexPathForRow:i inSection:s];}
 return nil;
}
// Same expand-in-place choreography as toggleReserve: glide the scroll position with the rows instead of snapping,
// squares off the bar's bottom corners while rows hang below it, and the count of rows inserted/removed already
// reflects whether Blocking Mode (nested one level deeper) is itself open.
- (void)toggleAdBlock{
 NSIndexPath *head=[self adBlockBarPath];if(!head)return;
 NSUInteger count=[self adBlockExpandedRows].count; // exactly what is being inserted (opening) or was there (closing)
 NSMutableArray *paths=[NSMutableArray array];
 for(NSUInteger i=0;i<count;i++)[paths addObject:[NSIndexPath indexPathForRow:head.row+1+i inSection:head.section]];
 UITableView *table=self.tableView;
 BOOL open=!self.adBlockExpanded;
 CGFloat settle=table.contentOffset.y;BOOL glide=NO;
 if(!open){
  CGFloat removed=0;for(NSIndexPath *path in paths)removed+=CGRectGetHeight([table rectForRowAtIndexPath:path]);
  CGFloat maxY=MAX(-table.adjustedContentInset.top,table.contentSize.height-removed+table.adjustedContentInset.bottom-table.bounds.size.height);
  if(settle>maxY){settle=maxY;glide=YES;}
 }
 self.adBlockExpanded=open;if(!open)self.modesExpanded=NO; // collapsing the bar collapses Blocking Mode with it
 self.menuSections=[self buildSections];
 UITableViewCell *barCell=[table cellForRowAtIndexPath:head];
 MYBPrismCell *bar=[barCell isKindOfClass:MYBPrismCell.class]?(MYBPrismCell *)barCell:nil;
 if(open)bar.lastInGroup=NO;
 [table performBatchUpdates:^{
  if(open)[table insertRowsAtIndexPaths:paths withRowAnimation:UITableViewRowAnimationFade];
  else [table deleteRowsAtIndexPaths:paths withRowAnimation:UITableViewRowAnimationFade];
 } completion:^(BOOL __unused done){if(!open)bar.lastInGroup=YES;else{CGFloat end=MYBBottomOffset(table);if(end>table.contentOffset.y+1)[UIView animateWithDuration:.2 animations:^{table.contentOffset=CGPointMake(0,end);}];}}];
 if(open){[table layoutIfNeeded];CGFloat want=MYBBottomOffset(table);if(want>table.contentOffset.y+1)settle=want,glide=YES;}
 if(glide)[UIView animateWithDuration:.32 delay:0 options:UIViewAnimationOptionCurveEaseInOut|UIViewAnimationOptionAllowUserInteraction animations:^{table.contentOffset=CGPointMake(0,settle);} completion:nil];
 if(bar)[self styleAdBlockBar:bar animated:YES];
}
- (void)styleAdBlockBar:(MYBPrismCell *)cell animated:(BOOL)animated{
 UIView *box=cell.mybAccessoryView;UIImageView *chevron=nil;MYBPrismSwitch *toggle=nil;
 for(UIView *v in box.subviews){if([v isKindOfClass:UIImageView.class])chevron=(UIImageView *)v;if([v isKindOfClass:MYBPrismSwitch.class])toggle=(MYBPrismSwitch *)v;}
 if(!chevron||!toggle){
  chevron=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.down"]];
  chevron.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold];chevron.tintColor=[MYBMuted() colorWithAlphaComponent:.7];chevron.contentMode=UIViewContentModeScaleAspectFit;
  toggle=[MYBPrismSwitch new];toggle.key=@"protection";toggle.onTintColor=MYBAccent();toggle.on=self.enabled;toggle.enabled=!self.busy;toggle.accessibilityLabel=@"AdTrax";
  [toggle addTarget:self action:@selector(protectionChanged:) forControlEvents:UIControlEventValueChanged];
  box=[UIView new];chevron.translatesAutoresizingMaskIntoConstraints=NO;toggle.translatesAutoresizingMaskIntoConstraints=NO;[box addSubview:chevron];[box addSubview:toggle];
  [NSLayoutConstraint activateConstraints:@[
   [box.widthAnchor constraintEqualToConstant:84],[box.heightAnchor constraintEqualToConstant:44],
   [chevron.leadingAnchor constraintEqualToAnchor:box.leadingAnchor],[chevron.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],[chevron.widthAnchor constraintEqualToConstant:18],[chevron.heightAnchor constraintEqualToConstant:20],
   [toggle.trailingAnchor constraintEqualToAnchor:box.trailingAnchor],[toggle.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],[toggle.widthAnchor constraintEqualToConstant:56],[toggle.heightAnchor constraintEqualToConstant:44]]];
  cell.mybAccessoryView=box;
 }
 CGAffineTransform target=self.adBlockExpanded?CGAffineTransformMakeRotation(M_PI):CGAffineTransformIdentity;
 if(animated&&!MYBReduceMotion())[UIView animateWithDuration:.22 animations:^{chevron.transform=target;}];else chevron.transform=target;
 cell.selectionStyle=UITableViewCellSelectionStyleDefault;cell.isAccessibilityElement=YES;cell.accessibilityTraits=UIAccessibilityTraitButton;
 cell.accessibilityLabel=@"AdTrax";
 cell.accessibilityValue=[NSString stringWithFormat:@"%@, settings %@",toggle.on?@"On":@"Off",self.adBlockExpanded?@"shown":@"hidden"];
 cell.accessibilityHint=@"Double tap to show or hide ad and tracker blocking settings.";
 __weak MYBPrismSwitch *weakToggle=toggle;__weak typeof(self) weak=self;
 cell.accessibilityCustomActions=@[[[UIAccessibilityCustomAction alloc] initWithName:toggle.on?@"Turn Off":@"Turn On" actionHandler:^BOOL(UIAccessibilityCustomAction *__unused a){MYBPrismSwitch *t=weakToggle;if(!t)return NO;t.on=!t.on;[weak protectionChanged:t];return YES;}]];
}
// MYXX Reserve: one bar with the switch. Tapping the bar opens the 5% / 10% / 15% choice in place, the same way Blocking Mode opens.
- (int)reserveLevel{if(!self.reserveLevelCache)self.reserveLevelCache=RSVSavedLevel();return self.reserveLevelCache;}
- (BOOL)reserveOn{if(!self.reserveOnCache)self.reserveOnCache=RSVFlag(@"enabled",YES)?1:2;return self.reserveOnCache==1;}
- (NSArray *)reserveRows{
 NSMutableArray *rows=[NSMutableArray arrayWithObject:
  @{@"title":@"SleepTrax",@"detail":[NSString stringWithFormat:@"Keeps private items hidden by sleeping at %d%% battery",[self reserveLevel]],@"icon":@"battery.25",@"accent":@YES,@"tone":@(MYBToneViolet),@"reserveBar":@YES}];
 if(self.reserveExpanded){
  [rows addObjectsFromArray:MYBReserveLevelRows()];
  [rows addObject:@{@"title":@"How SleepTrax works",@"icon":@"info.circle",@"page":@"MYBReserveInfoController",@"action":@"openPage",@"inline":@YES}];
 }
 return rows;
}
- (NSIndexPath *)reserveBarPath{
 for(NSUInteger s=0;s<self.menuSections.count;s++){NSArray *rows=self.menuSections[s][@"rows"];for(NSUInteger i=0;i<rows.count;i++)if(rows[i][@"reserveBar"])return [NSIndexPath indexPathForRow:i inSection:s];}
 return nil;
}
- (void)toggleReserve{
 NSIndexPath *head=[self reserveBarPath];if(!head)return;
 NSUInteger count=MYBReserveLevelRows().count+1; // the levels and the "How it works" row
 NSMutableArray *paths=[NSMutableArray array];
 for(NSUInteger i=0;i<count;i++)[paths addObject:[NSIndexPath indexPathForRow:head.row+1+i inSection:head.section]];
 UITableView *table=self.tableView;
 BOOL open=!self.reserveExpanded;
 // Closing: work out where the screen has to settle once the rows are gone, so it glides there with the rows instead of snapping when the table shrinks.
 CGFloat settle=table.contentOffset.y;BOOL glide=NO;
 if(!open){
  CGFloat removed=0;for(NSIndexPath *path in paths)removed+=CGRectGetHeight([table rectForRowAtIndexPath:path]);
  CGFloat maxY=MAX(-table.adjustedContentInset.top,table.contentSize.height-removed+table.adjustedContentInset.bottom-table.bounds.size.height);
  if(settle>maxY){settle=maxY;glide=YES;}
 }
 self.reserveExpanded=open;self.menuSections=[self buildSections];
 // The bar squares off its bottom corners while rows hang below it; when closing it rounds them again only after the rows have gone.
 UITableViewCell *barCell=[table cellForRowAtIndexPath:head];
 MYBPrismCell *bar=[barCell isKindOfClass:MYBPrismCell.class]?(MYBPrismCell *)barCell:nil;
 if(open)bar.lastInGroup=NO;
 [table performBatchUpdates:^{
  if(open)[table insertRowsAtIndexPaths:paths withRowAnimation:UITableViewRowAnimationFade];
  else [table deleteRowsAtIndexPaths:paths withRowAnimation:UITableViewRowAnimationFade];
 } completion:^(BOOL __unused done){if(!open)bar.lastInGroup=YES;else{CGFloat end=MYBBottomOffset(table);if(end>table.contentOffset.y+1)[UIView animateWithDuration:.2 animations:^{table.contentOffset=CGPointMake(0,end);}];}}];
 // Opening: this section is last on the screen, so glide to the true bottom (new rows and footer included). Row heights are only exact once laid out, so measure after a layout pass and check once more when the rows have settled.
 if(open){[table layoutIfNeeded];CGFloat want=MYBBottomOffset(table);if(want>table.contentOffset.y+1)settle=want,glide=YES;}
 if(glide)[UIView animateWithDuration:.32 delay:0 options:UIViewAnimationOptionCurveEaseInOut|UIViewAnimationOptionAllowUserInteraction animations:^{table.contentOffset=CGPointMake(0,settle);} completion:nil];
 if(bar)[self styleReserveBar:bar animated:YES];
}
// The chevron says "tap to open", the switch says "on or off"; each is its own tap target in one trailing slot.
- (void)styleReserveBar:(MYBPrismCell *)cell animated:(BOOL)animated{
 UIView *box=cell.mybAccessoryView;UIImageView *chevron=nil;MYBPrismSwitch *toggle=nil;
 for(UIView *v in box.subviews){if([v isKindOfClass:UIImageView.class])chevron=(UIImageView *)v;if([v isKindOfClass:MYBPrismSwitch.class])toggle=(MYBPrismSwitch *)v;}
 if(!chevron||!toggle){
  chevron=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.down"]];
  chevron.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold];chevron.tintColor=[MYBMuted() colorWithAlphaComponent:.7];chevron.contentMode=UIViewContentModeScaleAspectFit;
  toggle=[MYBPrismSwitch new];toggle.key=@"enabled";toggle.onTintColor=MYBAccent();toggle.on=[self reserveOn];toggle.accessibilityLabel=@"SleepTrax";
  [toggle addTarget:self action:@selector(reserveToggled:) forControlEvents:UIControlEventValueChanged];
  box=[UIView new];chevron.translatesAutoresizingMaskIntoConstraints=NO;toggle.translatesAutoresizingMaskIntoConstraints=NO;[box addSubview:chevron];[box addSubview:toggle];
  [NSLayoutConstraint activateConstraints:@[
   [box.widthAnchor constraintEqualToConstant:84],[box.heightAnchor constraintEqualToConstant:44],
   [chevron.leadingAnchor constraintEqualToAnchor:box.leadingAnchor],[chevron.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],[chevron.widthAnchor constraintEqualToConstant:18],[chevron.heightAnchor constraintEqualToConstant:20],
   [toggle.trailingAnchor constraintEqualToAnchor:box.trailingAnchor],[toggle.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],[toggle.widthAnchor constraintEqualToConstant:56],[toggle.heightAnchor constraintEqualToConstant:44]]];
  cell.mybAccessoryView=box;
 }
 CGAffineTransform target=self.reserveExpanded?CGAffineTransformMakeRotation(M_PI):CGAffineTransformIdentity;
 if(animated&&!MYBReduceMotion())[UIView animateWithDuration:.22 animations:^{chevron.transform=target;}];else chevron.transform=target;
 cell.selectionStyle=UITableViewCellSelectionStyleDefault;cell.isAccessibilityElement=YES;cell.accessibilityTraits=UIAccessibilityTraitButton;
 cell.accessibilityLabel=@"SleepTrax";
 cell.accessibilityValue=[NSString stringWithFormat:@"%@, levels %@",toggle.on?@"On":@"Off",self.reserveExpanded?@"shown":@"hidden"];
 cell.accessibilityHint=@"Double tap to show or hide the battery levels.";
 __weak MYBPrismSwitch *weakToggle=toggle;__weak typeof(self) weak=self;
 cell.accessibilityCustomActions=@[[[UIAccessibilityCustomAction alloc] initWithName:toggle.on?@"Turn Off":@"Turn On" actionHandler:^BOOL(UIAccessibilityCustomAction *__unused a){MYBPrismSwitch *t=weakToggle;if(!t)return NO;t.on=!t.on;[weak reserveToggled:t];return YES;}]];
}
- (void)reserveToggled:(MYBPrismSwitch *)toggle{
 RSVSet(@"enabled",[NSNumber numberWithBool:toggle.on]);self.reserveOnCache=toggle.on?1:2;[self syncReserveFilter];
 NSIndexPath *head=[self reserveBarPath];UITableViewCell *cell=head?[self.tableView cellForRowAtIndexPath:head]:nil;
 if([cell isKindOfClass:MYBPrismCell.class])[self styleReserveBar:(MYBPrismCell *)cell animated:NO];
}
- (void)syncReserveFilter{[self silentHelper:@[@"adsfilter"] completion:^(int rc){if(rc)MYBMessage(self,@"Saved, Not Applied Inside Apps",[NSString stringWithFormat:@"Your choice is saved, but MYbloXX® One. could not update which apps show the adjusted percentage (error %d). It still applies on the Home Screen, Lock Screen and Control Center. Use Repair MYbloXX® One. and try again.",rc]);}];}
// Picking a level that is already at or above the real battery while unplugged would put the phone to sleep the moment it is saved: ask first.
- (void)chooseReserveLevel:(int)level{
 if(level==[self reserveLevel])return;
 __weak typeof(self) weak=self;
 void (^save)(void)=^{RSVSet(@"threshold",@(level));weak.reserveLevelCache=level;[weak rebuildMenu];};
 if(![self reserveOn]){save();return;}
 UIDevice *device=UIDevice.currentDevice;BOOL was=device.batteryMonitoringEnabled;device.batteryMonitoringEnabled=YES;
 int percent=RSVPercentFromLevel(device.batteryLevel);UIDeviceBatteryState state=device.batteryState;device.batteryMonitoringEnabled=was;
 if(state==UIDeviceBatteryStateUnplugged&&percent>=0&&percent<=level){
  MYBConfirmWithButton(self,@"Change SleepTrax Level?",[NSString stringWithFormat:@"Your battery is at %d%%. SleepTrax will start right away.",percent],@"Continue",save);
  return;
 }
 save();
}
- (void)rebuildMenu{
 self.title=@"MYbloXX® One.";
 self.reserveLevelCache=0;self.reserveOnCache=0;
 NSArray *next=[self buildSections];
 // Coming back to this screen (from a page, a sheet or another app) changes nothing when nothing changed: the table is not rebuilt, so it cannot jump.
 if(self.menuSections.count&&[self.menuSections isEqual:next]){if(self.isViewLoaded)[self refreshHeroIfNeeded];return;}
 CGPoint offset=self.tableView.contentOffset;BOOL keep=self.menuSections.count>0&&self.isViewLoaded&&self.view.window;
 self.menuSections=next;
 [UIView performWithoutAnimation:^{[self.tableView reloadData];if(keep){[self.tableView layoutIfNeeded];self.tableView.contentOffset=offset;}}];
 if(self.isViewLoaded)[self refreshHeroIfNeeded];
}
// Expand or collapse in place. Only the mode rows are inserted or removed, with a fade; the scroll offset is never
// touched, so nothing jumps or resets. The chevron turns with the rows.
// Scans every section, not just the first: Blocking Mode can sit inside the AdTrax bar, wherever that bar lives.
- (NSIndexPath *)expanderPath{
 for(NSUInteger s=0;s<self.menuSections.count;s++){NSArray *rows=self.menuSections[s][@"rows"];for(NSUInteger i=0;i<rows.count;i++)if(rows[i][@"expander"])return [NSIndexPath indexPathForRow:i inSection:s];}
 return [NSIndexPath indexPathForRow:1 inSection:0];
}
- (void)toggleModes{
 if(self.busy)return;
 NSUInteger count=[self modeRows].count;
 NSMutableArray *paths=[NSMutableArray array];
 NSIndexPath *head=[self expanderPath];
 for(NSUInteger i=0;i<count;i++)[paths addObject:[NSIndexPath indexPathForRow:head.row+1+i inSection:head.section]];
 BOOL open=!self.modesExpanded;
 // First time the options are opened: one short recommendation, unless the welcome tour already gave it. What it says is what the shipped blockAdSense PAC does.
 if(open&&![NSFileManager.defaultManager fileExistsAtPath:MYBMobileFile(@"/var/mobile/Library/MYbloXXOne/TourSawRecommendation")])
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
   MYBTipShowOnce(self,@"blockAdSenseRecommended",@"Recommended: blockAdSense",@"MYXXdev™ recommends it. It blocks one more address than Default, graph.facebook.com, which apps use to talk to Facebook. It can stop Facebook and Messenger sign-in; switch it off then. You choose.",@"star.fill");});
 self.modesExpanded=open;self.menuSections=[self buildSections];
 UITableView *table=self.tableView;
 [table performBatchUpdates:^{
  if(open)[table insertRowsAtIndexPaths:paths withRowAnimation:UITableViewRowAnimationFade];
  else [table deleteRowsAtIndexPaths:paths withRowAnimation:UITableViewRowAnimationFade];
 } completion:nil];
 UITableViewCell *headCell=[table cellForRowAtIndexPath:head];
 if([headCell isKindOfClass:MYBPrismCell.class])[self styleExpander:(MYBPrismCell *)headCell animated:YES];
}
- (void)styleExpander:(MYBPrismCell *)cell animated:(BOOL)animated{
 UIImageView *chevron=[cell.mybAccessoryView isKindOfClass:UIImageView.class]?(UIImageView *)cell.mybAccessoryView:nil;
 if(!chevron){
  // Same glyph size, weight, tint and 18x20 slot as the navigation chevrons (MYBPrismCell), so it sits in the same trailing position.
  chevron=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.down"]];
  chevron.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold];
  chevron.tintColor=[MYBMuted() colorWithAlphaComponent:.7];chevron.contentMode=UIViewContentModeScaleAspectFit;
  chevron.translatesAutoresizingMaskIntoConstraints=NO;[chevron.widthAnchor constraintEqualToConstant:18].active=YES;[chevron.heightAnchor constraintEqualToConstant:20].active=YES;cell.mybAccessoryView=chevron;
 }
 CGAffineTransform target=self.modesExpanded?CGAffineTransformMakeRotation(M_PI):CGAffineTransformIdentity;
 if(animated&&!MYBReduceMotion())[UIView animateWithDuration:.22 animations:^{chevron.transform=target;}];else chevron.transform=target;
 cell.isAccessibilityElement=YES;cell.accessibilityTraits=UIAccessibilityTraitButton;
 cell.accessibilityLabel=[NSString stringWithFormat:@"Blocking Mode, %@",MYBModeDisplay(self.mode)];
 cell.accessibilityValue=self.modesExpanded?@"Expanded":@"Collapsed";
 cell.accessibilityHint=self.modesExpanded?@"Collapses the list of modes":@"Shows the list of modes";
}
// Options combine: tapping one adds or removes it. Default clears them. Adding an option that blocks more shows that option’s
// warning first; removing one, and Default, apply straight away.
- (void)toggleOption:(NSString *)option{
 if(self.busy||!option)return;
 NSArray *chosen=MYBOptionsForModeID(self.mode)?:@[];
 if([option isEqual:@"Default"]){[self selectMode:@"Default"];return;}
 NSMutableSet *next=[NSMutableSet setWithArray:chosen];BOOL adding=![next containsObject:option];
 if(adding)[next addObject:option];else [next removeObject:option];
 NSString *mode=MYBModeIDForOptions(next);
 if(!adding){[self selectMode:mode];return;}
 [self selectMode:mode warnFor:option];
}
- (void)selectMode:(NSString *)mode{[self selectMode:mode warnFor:nil];}
- (void)selectMode:(NSString *)mode warnFor:(NSString *)added{
 if(self.busy||!mode)return;
 __weak typeof(self) weak=self;
 void(^apply)(void)=^{[weak runHelper:@[@"selectmode",mode] completion:^(__unused int rc){[weak rebuildMenu];}];};
 if(!added||[mode isEqual:@"Default"]||[mode isEqual:self.mode]){apply();return;} // removing an option, or Default, never needs a warning
 NSString *warning=MYBModeWarning(added,NO);
 [self confirm:[NSString stringWithFormat:@"Switch to %@?",MYBModeDisplay(mode)] message:warning?:@"This configuration adds more blocking. Some websites or app features may no longer work. You can return to Default at any time." action:apply];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];
 MYBPrismCell *cell=[self cardForEntry:row table:t];
 NSString *kind=row[@"switch"];
 if(kind){
  MYBPrismSwitch *control=[MYBPrismSwitch new];control.key=kind;
  BOOL protection=[kind isEqual:@"protection"];
  control.on=protection?self.enabled:NO;
  control.enabled=!self.busy;control.onTintColor=protection?MYBPositive():MYBAccent();
  [control addTarget:self action:@selector(protectionChanged:) forControlEvents:UIControlEventValueChanged];
  cell.mybAccessoryView=control;cell.selectionStyle=UITableViewCellSelectionStyleNone;
 }
 if(row[@"expander"])[self styleExpander:cell animated:NO];
 if(row[@"reserveBar"]){[cell refreshContent];[self styleReserveBar:cell animated:NO];}
 if(row[@"adBlockBar"]){[cell refreshContent];[self styleAdBlockBar:cell animated:NO];}
 if(row[@"pick"]){
  BOOL chosen=[row[@"pick"] intValue]==[self reserveLevel];
  cell.tone=chosen?MYBToneViolet:MYBToneSlate;cell.mybAccessoryType=chosen?UITableViewCellAccessoryCheckmark:UITableViewCellAccessoryNone;
  cell.selectionStyle=UITableViewCellSelectionStyleDefault;cell.accessibilityTraits=UIAccessibilityTraitButton|(chosen?UIAccessibilityTraitSelected:0);
 }
 if(row[@"mode"]){
  NSArray *chosen=MYBOptionsForModeID(self.mode)?:@[];BOOL isDefault=[row[@"mode"] isEqual:@"Default"];
  BOOL current=isDefault?!chosen.count&&MYBModeIDValid(self.mode):[chosen containsObject:row[@"mode"]];
  cell.mybAccessoryType=current?UITableViewCellAccessoryCheckmark:UITableViewCellAccessoryNone;
  cell.selectionStyle=UITableViewCellSelectionStyleDefault;
 cell.accessibilityTraits=UIAccessibilityTraitButton|(current?UIAccessibilityTraitSelected:0);
 }
 [cell refreshContent];
 // A small "*Recommended" label right after the name (blockAdSense only). VoiceOver reads it as part of the row name.
 if([row[@"recommended"] boolValue]){
  NSString *name=row[@"title"]?:@"";UIFont *base=cell.mybTitleLabel.font?:[UIFont systemFontOfSize:17];
  NSMutableAttributedString *text=[[NSMutableAttributedString alloc] initWithString:name attributes:@{NSFontAttributeName:base,NSForegroundColorAttributeName:cell.mybTitleLabel.textColor?:UIColor.labelColor}];
  [text appendAttributedString:[[NSAttributedString alloc] initWithString:@"  *Recommended" attributes:@{NSFontAttributeName:[UIFont systemFontOfSize:11 weight:UIFontWeightSemibold],NSForegroundColorAttributeName:[UIColor colorWithRed:1 green:.72 blue:.30 alpha:1]}]];
  cell.mybTitleLabel.attributedText=text;cell.accessibilityLabel=[name stringByAppendingString:@", recommended"];
 }
 return cell;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];if(self.busy)return;
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];
 if(row[@"expander"]){[self toggleModes];return;}
 if(row[@"reserveBar"]){[self toggleReserve];return;}
 if(row[@"adBlockBar"]){[self toggleAdBlock];return;}
 if(row[@"pick"]){[self chooseReserveLevel:[row[@"pick"] intValue]];return;}
 if(row[@"mode"]){[self toggleOption:row[@"mode"]];return;}
 if(row[@"page"]){UIViewController *page=[NSClassFromString(row[@"page"]) new];if(page)[self.navigationController pushViewController:page animated:YES];return;}
 [super tableView:t didSelectRowAtIndexPath:p];
}
- (void)protectionChanged:(MYBPrismSwitch *)control{[self runHelper:@[control.on?@"enable":@"disable"] completion:^(__unused int rc){[self checkLocalHealth];}];}
- (void)checkLocalHealth {
 // Verification is local and instant now: there is no PAC server to probe.
 NSInteger previous=self.localHealth,result=[[self computeStatusModel][@"active"] boolValue]?1:0;self.statusCache=nil;
 self.localHealth=result;
 if(previous!=result||!self.menuSections.count)[self rebuildMenu];else [self refreshHeroIfNeeded];
}

@end

#if !MYB_PREVIEW_HARNESS
// PreferenceLoader requires a real PSListController. Its own table is left
// completely alone; the UIKit dashboard is embedded as a child and laid out
// with explicit frames. Auto Layout anchors on a UIScrollView/UITableView host
// resolve against its scrolling content area, not its visible frame, which is
// what made the previous embedding drift and bleed into the home-indicator area.
@interface MYBModernController : PSListController <MYBDashboardScrollOwner>
@property (nonatomic,assign) BOOL userScrolled; // latched by the first real touch scroll: until then the bar title stays at alpha 0, whatever the layout offsets are
@property (nonatomic,strong) UILabel *barTitle; // the bar title: invisible at rest, fades in as the header’s own MYbloXX name scrolls under the bar
@property (nonatomic,strong) UIView *titleHost; // what the bar holds: UIKit changes the alpha of a titleView during a push, so the fade is done on the label inside it, which UIKit never touches
@property (nonatomic,strong) UIView *topScrim; // fixed cover over the status and navigation bar area, faded in as the dashboard scrolls
@property (nonatomic,strong) MYBDashboardController *dashboard;
@property (nonatomic,assign) BOOL dashboardPlaced; // the first layout puts the header below the bar once, never again
@end
@implementation MYBModernController
- (BOOL)mybHasBrandedHeader{return YES;}
// The bar reads this screen’s navigation item when it is pushed, before viewDidLoad. The faded title view must already be in place
// then, or the bar draws the stock "MYbloXX® One." title for the first moments. So it is created as early as the object exists.
- (void)mybEnsureBarTitle{
 if(!self.barTitle){
  UILabel *barTitle=[UILabel new];barTitle.text=@"MYbloXX\u00ae One.";barTitle.textColor=UIColor.whiteColor;barTitle.font=[UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];barTitle.alpha=0;barTitle.isAccessibilityElement=NO;[barTitle sizeToFit];
  self.barTitle=barTitle;
  UIView *host=[[UIView alloc] initWithFrame:barTitle.bounds];host.isAccessibilityElement=NO;[host addSubview:barTitle];self.titleHost=host;
 }
 if(self.navigationItem.titleView!=self.titleHost)self.navigationItem.titleView=self.titleHost;
 MYBStyleNavigationItem(self); // the clear title look is in place before the push starts, so no title text is ever drawn
 self.navigationItem.title=@"";
}
- (void)setSpecifier:(PSSpecifier *)specifier{[super setSpecifier:specifier];[self mybEnsureBarTitle];}
- (void)setTitle:(NSString *)title{[super setTitle:title];[self mybEnsureBarTitle];}
- (NSArray *)specifiers {
 if(!_specifiers) {
  PSSpecifier *section=[PSSpecifier preferenceSpecifierNamed:@"MYbloXX® One." target:nil set:NULL get:NULL detail:nil cell:PSGroupCell edit:nil];
  _specifiers=[NSMutableArray arrayWithObject:section];
 }
 return _specifiers;
}
- (void)viewDidLoad {
 [super viewDidLoad];
 self.title=@"MYbloXX® One.";
 self.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
 self.view.backgroundColor=MYBBackground();
 UIView *host=self.view;
 if([host isKindOfClass:UIScrollView.class]){
  // The stock table is hidden behind the dashboard: it must not scroll, bounce or inset.
  UIScrollView *scroll=(UIScrollView *)host;
  scroll.scrollEnabled=NO;scroll.bounces=NO;scroll.alwaysBounceVertical=NO;scroll.showsVerticalScrollIndicator=NO;
  scroll.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
  if([host isKindOfClass:UITableView.class])((UITableView *)host).separatorStyle=UITableViewCellSeparatorStyleNone;
 }
 // The dashboard background runs behind the status bar and navigation bar. The host paints the same backdrop the
 // dashboard uses, so neither the bar area nor a push/pop transition ever shows a flat dark fill.
 MYBBackdropView *backdrop=[MYBBackdropView new];
 if([host isKindOfClass:UITableView.class])((UITableView *)host).backgroundView=backdrop;
 else{backdrop.frame=host.bounds;backdrop.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;[host insertSubview:backdrop atIndex:0];}
 MYBDashboardController *dashboard=[MYBDashboardController new];
 dashboard.chromeOwner=self;
 self.dashboard=dashboard;
 [self addChildViewController:dashboard];
 dashboard.view.translatesAutoresizingMaskIntoConstraints=YES;
 dashboard.view.autoresizingMask=UIViewAutoresizingNone;
 [host addSubview:dashboard.view];
 [dashboard didMoveToParentViewController:self];
 // The bar’s scroll-edge appearance follows the dashboard’s scrolling, not the hidden stock table.
 [self setContentScrollView:dashboard.tableView forEdge:NSDirectionalRectEdgeTop];
 // The dashboard scrolls full-bleed under a transparent bar, so rows could show through the status area. This fixed cover has
 // the same dark blur the other screens' bars use. It is invisible at rest (the purple background shows) and fades in as
 // soon as content moves under the bar. It does not rely on UIKit’s scroll-edge detection, which does not see this hosted table.
 UIView *scrim=[UIView new];scrim.userInteractionEnabled=NO;scrim.alpha=0;scrim.isAccessibilityElement=NO;
 if(!MYBReduceTransparency()){UIVisualEffectView *blur=[[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark]];blur.frame=scrim.bounds;blur.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;[scrim addSubview:blur];}
 scrim.backgroundColor=[MYBBackground() colorWithAlphaComponent:MYBReduceTransparency()?1:.62];
 self.topScrim=scrim;[host addSubview:scrim];
 // UIKit never sees this hosted table scroll, so it cannot switch the bar from its at-rest look (title hidden) to its scrolled look.
 // The title is therefore driven here, from the same scroll position as the scrim.
 [self mybEnsureBarTitle];
}
static UILabel *MYBHeaderName(UIView *root,int depth){
 if([root isKindOfClass:UILabel.class]&&[((UILabel *)root).text hasPrefix:@"MYbloXX\u00ae One."]&&((UILabel *)root).font.pointSize>=24)return (UILabel *)root;
 if(depth>6)return nil;
 for(UIView *sub in root.subviews){UILabel *found=MYBHeaderName(sub,depth+1);if(found)return found;}
 return nil;
}
- (void)mybDashboardDidScroll:(UIScrollView *)scroll{
 CGFloat moved=scroll.contentOffset.y+scroll.adjustedContentInset.top; // 0 at rest
 CGFloat alpha=MAX(0,MIN(1,moved/10));
 if(self.topScrim.alpha!=alpha)self.topScrim.alpha=alpha;
 // The bar title appears as the header’s large MYbloXX name passes under the bar: from its middle (starting) to its bottom edge (fully shown).
 CGFloat start=34,end=64;UITableView *table=[scroll isKindOfClass:UITableView.class]?(UITableView *)scroll:nil;
 UILabel *name=table.tableHeaderView?MYBHeaderName(table.tableHeaderView,0):nil;
 if(name&&name.window){CGRect r=[name convertRect:name.bounds toView:table.tableHeaderView];CGRect h=[table.tableHeaderView convertRect:r toView:table];start=CGRectGetMidY(h);end=MAX(start+1,CGRectGetMaxY(h));}
 if(scroll.isTracking||scroll.isDragging||scroll.isDecelerating)self.userScrolled=YES;
 CGFloat titleAlpha=self.userScrolled?MAX(0,MIN(1,(moved-start)/(end-start))):0;
 if(self.titleHost&&self.navigationItem.titleView!=self.titleHost)self.navigationItem.titleView=self.titleHost; // Settings can clear it; the faded title is the only one drawn
 if(self.barTitle&&self.barTitle.alpha!=titleAlpha)self.barTitle.alpha=titleAlpha;
}
- (void)viewDidLayoutSubviews {
 [super viewDidLayoutSubviews];
 UIView *host=self.view;
 if([host isKindOfClass:UIScrollView.class]){
  UIScrollView *scroll=(UIScrollView *)host;
  if(!CGPointEqualToPoint(scroll.contentOffset,CGPointZero))scroll.contentOffset=CGPointZero;
  if(!UIEdgeInsetsEqualToEdgeInsets(scroll.contentInset,UIEdgeInsetsZero))scroll.contentInset=UIEdgeInsetsZero;
 }
 // Full-bleed: the dashboard starts at the top of the screen and keeps the system’s safe-area inset, so its background
 // fills the status and navigation bar area and the bar’s scroll-edge appearance follows its scrolling.
 CGRect frame=host.bounds;
 if(!CGRectEqualToRect(self.dashboard.view.frame,frame)){self.dashboard.view.frame=frame;}
 UITableView *table=self.dashboard.tableView;
 table.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentAlways;
 if(!self.dashboardPlaced&&table.adjustedContentInset.top>0){table.contentOffset=CGPointMake(0,-table.adjustedContentInset.top);self.dashboardPlaced=YES;}
 [host bringSubviewToFront:self.dashboard.view];
 CGFloat top=MAX(self.dashboard.tableView.safeAreaInsets.top,host.safeAreaInsets.top);
 self.topScrim.frame=CGRectMake(0,0,host.bounds.size.width,top);[host bringSubviewToFront:self.topScrim];
 [self mybDashboardDidScroll:self.dashboard.tableView];
}
- (void)viewWillAppear:(BOOL)animated {
 [super viewWillAppear:animated];
 MYBStyleNavigation(self);
 if(self.titleHost)self.navigationItem.titleView=self.titleHost; // the faded bar title is the only title drawn, from the first appearance
 self.navigationItem.backButtonTitle=@"MYbloXX\u00ae One.";self.navigationItem.title=@""; // child pages keep their back label; no system title can draw
}
@end
#endif
