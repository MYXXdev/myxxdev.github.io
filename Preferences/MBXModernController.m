#import "../Shared/MBXMYbloXXProfile.h"
#import "MBXMenuBase.h"
extern void MBXPinPopup(UIViewController *host);
#import "MBXChoiceUI.h"
#import <roothide.h>
#import "MBXDesign.h"
#import "MBXTips.h"
#import "MBXReserveBar.h"
#import "../Shared/MBXProxyCheck.h"
#import "../Shared/MBXNetOff.h"
#import "../Shared/MBXOutcomeText.h"
#import "../Shared/MBXModeNames.h"
#import "../Shared/MBXOptions.h"
#import "../Shared/MBXModeCatalog.h"
#import "../Shared/MBXRuntimeStatus.h"
#import "../Shared/MBXStatusModel.h"
#import <notify.h>
#if !MBX_PREVIEW_HARNESS
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#endif
#import <math.h>
#import <objc/message.h>
extern NSString *MBXPath(NSString *relativePath);
@protocol MBXDashboardScrollOwner <NSObject>
- (void)mybDashboardDidScroll:(UIScrollView *)scroll;
@end
@interface MBXDashboardController : MBXMenuBase
@property(nonatomic,assign) NSInteger localHealth;
@property(nonatomic,assign) BOOL pendingXXX;
@property(nonatomic,strong) NSNumber *noXXXAsked;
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
@property(nonatomic,assign) BOOL adBlockExpanded; // same for the Ad Blocking bar
@property(nonatomic,assign) int reserveLevelCache; // 0 = read again; keeps disk reads out of the open/close animation
@property(nonatomic,assign) int reserveOnCache;    // 0 = read again, 1 = On, 2 = Off
@end
// The scroll position that shows the very end of a table, footer included. Used when a group at the bottom opens, so the new rows are never left below the edge.
@implementation MBXDashboardController
- (UITableView *)modernTable{return self.tableView;}
- (void)scrollViewDidScroll:(UIScrollView *)scroll{
 id<MBXDashboardScrollOwner> owner=(id<MBXDashboardScrollOwner>)self.chromeOwner;
 if([owner respondsToSelector:@selector(mybDashboardDidScroll:)])[owner mybDashboardDidScroll:scroll];
}
- (BOOL)mybHasBrandedHeader{return YES;} // read by MBXStyleNavigation: the bar title stays hidden until this header scrolls away
- (NSDictionary *)state{return [NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/State.plist")]?:@{};}
- (NSString *)mode{NSString *mode=MBXMigrateModeID(self.state[@"mode"])?:@"Default";if([mode isEqual:@"Custom"]){for(NSString *dir in @[@"PACCurrent",@"PAC"]){NSString *path=MBXMobileFile([NSString stringWithFormat:@"/var/mobile/Library/MYbloXXOne/%@/Custom.pac",dir]);NSString *script=[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
  if([script hasPrefix:@"// MYbloXX® One. Proxy Override\n"] || [script hasPrefix:@"// MYbloXX® Proxy Override\n"])return @"Proxy";}}return mode;}
// Real protection only: the managed link is MYbloXX’s AND its temporary inline-PAC target is
// intact. A link whose target has vanished is shown as needing attention, never as enabled.
- (NSDictionary *)runtime{return MBXRuntimeStatusMirrored(MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/RuntimeStatus.plist"));}
- (BOOL)enabled{return [self.runtime[@"enabled"] boolValue];}
// Verified protection only: configured on disk AND confirmed by the helper as the expected rules in the system’s
// effective proxy settings. "Configured" alone is shown as needing confirmation, never as plain Enabled.
- (NSString *)protection{return MBXRuntimeProtection(self.runtime);}
- (BOOL)intendedEnabled{return [self.state[@"enabled"] boolValue];}
// Structured status (Shared/MBXStatusModel.h): explicit state, explanation and tone; never inferred from text.
- (NSDictionary *)computeStatusModel{
 NSDictionary *m=MBXStatusModel(self.runtime,[self intendedEnabled],self.statusRefreshError);
 // A MYbloXX® One. profile (installed by Legacy Mode or by hand) is doing the blocking: say so instead of "another configuration".
 if(![m[@"active"] boolValue]&&[MBXInstalledMYbloXXProfile()[@"installed"] boolValue])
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
 if([self.navigationController.topViewController isKindOfClass:NSClassFromString(@"MBXPrivateItemsController")])return;
 Class page=NSClassFromString(@"MBXPrivateItemsController");UIViewController *next=page?[page new]:nil;if(!next)return;
 UINotificationFeedbackGenerator *haptic=[UINotificationFeedbackGenerator new];[haptic notificationOccurred:UINotificationFeedbackTypeSuccess];
 [self.navigationController pushViewController:next animated:YES];
}
- (UIView *)makeHero{
 NSDictionary *m=[self statusModel];UIView *hero=MBXDashboardHero(m[@"title"],m[@"detail"],m[@"tone"],MBXModeDisplay(self.mode));
 UITapGestureRecognizer *five=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(privateSectionTapped:)];five.numberOfTapsRequired=5;five.cancelsTouchesInView=NO;
 hero.userInteractionEnabled=YES;[hero addGestureRecognizer:five];
 return hero;
}
// The hero only changes when what it shows changes; rebuilding it on every
// refresh re-assigns the table header and makes the page jump while scrolling.
- (void)refreshHeroIfNeeded{
 NSDictionary *m=[self statusModel];
 NSString *key=[NSString stringWithFormat:@"%@|%@|%@|%@",m[@"kind"],m[@"detail"],m[@"tone"],MBXModeDisplay(self.mode)];
 // Another configuration is holding the proxy: if it is an old MYbloXX profile, offer the one-tap switch (once per launch, never nagging).
 static BOOL offeredOldProfile;
 if([m[@"kind"] isEqual:@"foreign"]&&!offeredOldProfile){offeredOldProfile=YES;dispatch_async(dispatch_get_main_queue(),^{[self offerOldProfileIfPresent];});}
 if([key isEqual:self.heroKey]&&self.tableView.tableHeaderView)return;
 // Replacing the header must not move what the user is reading.
 BOOL changed=self.heroKey!=nil;
 // A changed header fades into the new one, so nothing jumps or flickers.
 UIView *old=changed&&self.tableView.tableHeaderView.window&&!MBXReduceMotion()?[self.tableView.tableHeaderView snapshotViewAfterScreenUpdates:NO]:nil;
 CGRect oldFrame=self.tableView.tableHeaderView.frame;
 CGPoint offset=self.tableView.contentOffset;self.heroKey=key;[self refreshHero];
 if(offset.y>0)[self.tableView setContentOffset:offset animated:NO];
 if(old){old.frame=oldFrame;[self.tableView addSubview:old];[UIView animateWithDuration:.25 animations:^{old.alpha=0;} completion:^(__unused BOOL done){[old removeFromSuperview];}];}
}
- (void)viewDidLoad{
 [super viewDidLoad];self.title=@"MYbloXX® One.";[self checkLocalHealth];
 // iOS is asked about profiles in the background; when the answer arrives the status card is redrawn.
 __weak typeof(self) weak=self;
 [NSNotificationCenter.defaultCenter addObserverForName:MBXProfileStateChanged object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;typeof(self) me=weak;if(!me)return;me.statusCache=[me computeStatusModel];[me refreshHeroIfNeeded];[me rebuildMenu];}];
}
- (void)dealloc{[NSNotificationCenter.defaultCenter removeObserver:self];}
- (void)viewWillAppear:(BOOL)animated{
 [super viewWillAppear:animated];
 [self rebuildMenu];
 [self checkLocalHealth];
 if(self.pendingXXX){   // back from the PIN page after choosing to set one up: now turn noXXX on
  self.pendingXXX=NO;NSArray *now=MBXOptionsForModeID(self.mode)?:@[];
  if(![now containsObject:@"blockXXX"])dispatch_async(dispatch_get_main_queue(),^{[self toggleOption:@"blockXXX"];});
 }
 {NSString *before=[self supervisionLine];__weak typeof(self) weak=self;
  [self silentHelper:@[@"supervisionstatus"] completion:^(int rc){(void)rc;typeof(self) me=weak;if(me&&![[me supervisionLine] isEqualToString:before])[me rebuildMenu];}];}
}
- (NSString *)supervisionLine{
 NSDictionary *state=[NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.supervision.plist")]?:@{};
 BOOL profile=[MBXInstalledMYbloXXProfile()[@"installed"] boolValue],supervised=[state[@"supervised"] boolValue],owned=[state[@"owned"] boolValue],known=state.count>0;
 NSString *sup=!known?@"Supervision: not checked yet":!supervised?@"Supervision: off":owned?@"Supervision: on, turned on by MYbloXX® One.":@"Supervision: on, already set up on this iPhone";
 if(profile)return @"Legacy profile installed. Tap to switch to native protection.";
 return sup;
}
- (BOOL)pinIsOn{return [[NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/PinState.plist")][@"enabled"] boolValue];}
// Leaving Settings for another app can end the Settings process; iOS then starts it again at its own main list. The pane writes a note when it goes to the
// background while on screen, and the small Settings hook (Companions/MBXSupervisionSign) reopens the pane from that note. Coming back to a live Settings
// removes the note, so only a restart ever uses it.
static NSString *MBXPaneMarkFile(void){return MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.pane.plist");}
static __weak UIViewController *MBXPaneAnchor;
static void MBXPaneWatch(void){
 static dispatch_once_t once;dispatch_once(&once,^{
  [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(NSNotification *n){(void)n;
   UIViewController *anchor=MBXPaneAnchor;UINavigationController *nav=anchor.navigationController;
   if(anchor&&nav&&nav.viewIfLoaded.window&&[nav.viewControllers containsObject:anchor])[@{@"time":@(NSDate.date.timeIntervalSince1970)} writeToFile:MBXPaneMarkFile() atomically:YES];}];
 });
}
static __weak UIViewController *MBXRestoreOwner;static BOOL MBXRestoreDone,MBXRootLeft; // once per Settings process: the first appearance may restore, every later one means the person came back here themselves
- (void)viewDidAppear:(BOOL)animated{
 [super viewDidAppear:animated];[self startLiveStatus];MBXPaneAnchor=self;MBXPaneWatch();[@{@"time":@(NSDate.date.timeIntervalSince1970)} writeToFile:MBXPaneMarkFile() atomically:YES];
 // Settings may bring this screen back on its own while it starts, so the saved page is replayed the first time this screen is really on top, not just the first time it appears.
 if(MBXRestoreOwner!=self){MBXRestoreOwner=self;MBXRestoreDone=NO;MBXRootLeft=NO;}
 if(!MBXRestoreDone){if(self.navigationController.topViewController==self){MBXRestoreDone=YES;MBXNavRestore(self.navigationController);}}
 else if(MBXRootLeft&&self.navigationController.topViewController==self){MBXRootLeft=NO;MBXNavClear();} // came back to the main screen by hand
 // The welcome screen on the Home Screen cannot remove a profile; it opens Settings with this note, and the offer appears straight away.
 // The purple shield on the Home Screen opens Settings with this note: go straight to the MYXX Shield screen (only if the note is fresh).
 [self openShieldNote];
 NSString *note=MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/WelcomeFix");
 if([NSFileManager.defaultManager fileExistsAtPath:note]){
  [NSFileManager.defaultManager removeItemAtPath:note error:NULL];
  __weak typeof(self) weak=self;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.7*NSEC_PER_SEC)),dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{BOOL installed=[MBXInstalledMYbloXXProfileSync()[@"installed"] boolValue];dispatch_async(dispatch_get_main_queue(),^{typeof(self) me=weak;if(me&&installed)[me offerRemoveMYbloXXProfileThen:^(__unused int rc){[me rebuildMenu];}];});});
 }
}
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];[self stopLiveStatus];}
- (void)viewDidDisappear:(BOOL)animated{
 [super viewDidDisappear:animated];
 if(MBXRestoreOwner==self&&MBXRestoreDone&&self.navigationController&&self.navigationController.topViewController!=self)MBXRootLeft=YES;
 if(self.isMovingFromParentViewController||!self.navigationController)[NSFileManager.defaultManager removeItemAtPath:MBXPaneMarkFile() error:NULL]; // the person left MYbloXX® One. on purpose
 [self stopLiveStatus]; // no health probe, timer or observer may outlive the screen
}
// ---- live status: helper notification + bounded polling, only while visible and in the foreground ----
// The purple shield in the status bar writes this note and opens Settings. Handled when the screen appears and when Settings comes back to the front.
- (void)openShieldNote{
 NSString *shieldNote=MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/OpenShield");
 if(![NSFileManager.defaultManager fileExistsAtPath:shieldNote])return;
 NSDate *made=[[NSFileManager.defaultManager attributesOfItemAtPath:shieldNote error:NULL] fileModificationDate];
 [NSFileManager.defaultManager removeItemAtPath:shieldNote error:NULL];
 Class shield=NSClassFromString(@"MBXShieldController");
 if(!shield||!made||-[made timeIntervalSinceNow]>=30)return;
 __weak typeof(self) weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  typeof(self) me=weak;if(!me||!me.navigationController||!me.viewIfLoaded.window)return;
  UINavigationController *nav=me.navigationController;
  if(nav.topViewController!=me)[nav popToViewController:me animated:NO];
  [nav pushViewController:[shield new] animated:YES];
 });
}
- (void)startLiveStatus{
 if(self.statusTimer)return;
 __weak typeof(self) weak=self;
 int token=0;if(notify_register_dispatch("one.myxxdev.mybloxx.statuschanged",&token,dispatch_get_main_queue(),^(__unused int t){[weak statusTick];})==NOTIFY_STATUS_OK)self.statusNotifyToken=token;
 self.statusTimer=[NSTimer scheduledTimerWithTimeInterval:5 repeats:YES block:^(__unused NSTimer *t){[weak statusTick];}];self.statusTimer.tolerance=1;
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(stopLiveStatus) name:UIApplicationDidEnterBackgroundNotification object:nil];
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(resumeLiveStatus) name:UIApplicationWillEnterForegroundNotification object:nil];
 [self statusTick];
}
- (void)resumeLiveStatus{if(self.viewIfLoaded.window){[self startLiveStatus];[self openShieldNote];}}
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
#if !MBX_PREVIEW_HARNESS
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
 for(NSDictionary *m in MBXModeTable())[rows addObject:@{@"title":MBXModeName(m[@"mode"]),@"detail":[m[@"mode"] isEqual:@"Default"]?@"Always on. Options below are added to it.":m[@"short"],@"icon":m[@"icon"],@"mode":m[@"mode"],@"recommended":@([m[@"mode"] isEqual:@"blockAdSense"])}];
 return rows;
}
// Proxy Override is a Custom PAC written by MYbloXX® One. that is currently the selected mode (same test as the Proxy Override page).
static BOOL MBXProxyOverrideActive(void){
 NSDictionary *state=[NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/State.plist")];
 if(![state[@"mode"] isEqual:@"Custom"]||![state[@"enabled"] boolValue])return NO;
 for(NSString *dir in @[@"PACCurrent",@"PAC"]){NSString *path=MBXMobileFile([NSString stringWithFormat:@"/var/mobile/Library/MYbloXXOne/%@/Custom.pac",dir]);
  NSString *script=[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
  if([script hasPrefix:@"// MYbloXX® One. Proxy Override\n"] || [script hasPrefix:@"// MYbloXX® Proxy Override\n"])return YES;}
 return NO;
}
extern BOOL MBXShieldMasterOn(NSInteger kind);
extern BOOL MBXShieldMasterSet(NSInteger kind,BOOL on);
extern NSString *MBXActivitySummaryLine(void);
extern void MBXActivityToday(NSInteger *web,NSInteger *calls,NSInteger *texts);
// The Today card: what MYbloXX® One. stopped since midnight, as three bars scaled to the busiest of them.
static NSDictionary *MBXTodayRow(void){
 NSInteger w=0,c=0,t=0;MBXActivityToday(&w,&c,&t);double peak=MAX(1,MAX(w,MAX(c,t)));
 return @{@"title":@"Recent Activity",@"detail":(w+c+t)?[NSString stringWithFormat:@"Total: %ld Blocked Items",(long)(w+c+t)]:@"Nothing yet. It shows up here as it happens.",@"icon":@"chart.bar.xaxis",@"accent":@YES,@"tone":@(MBXToneViolet),@"page":@"MBXProtectionActivityController",@"action":@"openPage",
  @"meters":@[@{@"label":@"Ads",@"fraction":@(w/peak),@"count":[NSString stringWithFormat:@"%ld",(long)w],@"tone":@(MBXToneViolet)},@{@"label":@"Calls",@"fraction":@(c/peak),@"count":[NSString stringWithFormat:@"%ld",(long)c],@"tone":@(MBXToneRose)},@{@"label":@"Texts",@"fraction":@(t/peak),@"count":[NSString stringWithFormat:@"%ld",(long)t],@"tone":@(MBXToneBlue)}]};
}
// The main screen: protection status, one compact activity row, and the destinations in four groups. Nothing here explains itself twice.
- (NSArray *)buildSections{
 NSMutableArray *more=[NSMutableArray array];
 if(MBXProxyOverrideActive())[more addObject:@{@"title":@"Proxy Override is On",@"detail":@"Web traffic goes through your own proxy. Tap to change or turn it off.",@"icon":@"network",@"accent":@YES,@"tone":@(MBXToneAmber),@"page":@"MBXProxyOverrideController",@"action":@"openPage"}];
 [more addObjectsFromArray:@[
  @{@"title":@"Extras",@"detail":@"Bonus features to enhance your experience.",@"icon":@"sparkles",@"page":@"MBXExtrasController",@"action":@"openPage"},
  @{@"title":@"Updates, Backup & Restore",@"detail":@"Automatic updates, plus backup and restore.",@"icon":@"externaldrive.badge.timemachine",@"page":@"MBXBackupController",@"action":@"openPage",@"autoToggle":@YES},
  @{@"title":@"Supervision & Legacy Mode",@"detail":@"Spoofing control and legacy profile installs.",@"icon":@"person.badge.key.fill",@"page":@"MBXLegacyController",@"action":@"openPage",@"supToggle":@YES,@"accent":@([MBXInstalledMYbloXXProfile()[@"installed"] boolValue]),@"tone":@(MBXToneAmber)},
  @{@"title":@"Help",@"detail":@"Guides, checks and one-tap repair.",@"icon":@"lifepreserver",@"page":@"MBXTroubleshootingController",@"action":@"openPage"}]];
 // Order: what blocks (Ad Blocking, browsers), what each app may do, the connection itself, what stays private, the battery, then the housekeeping.
 NSMutableArray *protectionRows=[[self adBlockRows] mutableCopy];
 [protectionRows addObject:@{@"title":@"Pop-Up Control",@"detail":@"Blocks pop-ups and hides page clutter.",@"icon":@"macwindow.on.rectangle",@"accent":@YES,@"tone":@(MBXToneRose),@"page":@"MBXPopupControlController",@"action":@"openPage",@"popupToggle":@YES}];
 [protectionRows addObject:@{@"title":@"Redirect Protection",@"detail":MBXRedirectLevelDetail(),@"icon":@"arrow.triangle.branch",@"tone":@(MBXToneViolet),@"page":@"MBXRedirectController",@"action":@"openPage",@"redirectButtons":@YES}];
 NSArray *appRows=@[
  @{@"title":@"App Controls",@"detail":@"Per-app ad and data control, plus SuperSpeed Ads.",@"icon":@"square.grid.2x2.fill",@"page":@"MBXAppNetworkController",@"action":@"openPage"}];
 NSArray *privacyRows=@[
  @{@"title":@"Call Blocking",@"detail":@"Stop spam and unknown callers.",@"icon":@"phone.down.fill",@"accent":@YES,@"tone":@(MBXToneRose),@"shieldKind":@0},
  @{@"title":@"Text Blocking",@"detail":@"Filter scam and junk texts.",@"icon":@"message.badge.filled.fill",@"accent":@YES,@"tone":@(MBXToneBlue),@"shieldKind":@1},
  @{@"title":@"App Lock & Previews",@"detail":@"Lock apps and hide their previews.",@"icon":@"lock.fill",@"page":@"MBXAppLockController",@"action":@"openPage"},
  @{@"title":@"Notification Privacy",@"detail":@"Hide message previews and silence alerts.",@"icon":@"bell.slash.fill",@"page":@"MBXNotifPrivacyController",@"action":@"openPage"}];
 return @[
 @{@"title":@"TODAY",@"rows":@[MBXTodayRow()]},
 @{@"title":@"ADS",@"rows":protectionRows},
 @{@"title":@"APPS",@"rows":appRows},
 @{@"title":@"PRIVACY",@"rows":privacyRows},
 @{@"title":@"BATTERY",@"rows":[self reserveRows],@"footer":@"Tap a battery level. Privacy Protector delays a dead battery, it does not prevent one. Plug in power to wake your phone."},
 @{@"title":@"MORE",@"rows":more}];
}
// Ad Blocking: ad and tracker blocking, folded into one expandable bar with the shared purple switch (same pattern as
// Privacy Protector below). Collapsed, it is the on/off switch plus the current mode. Opened, it holds everything that used
// to live on its own separate ad/tracker blocking destination page: Blocking Mode (its own inline expander,
// unchanged), Custom Rules, In-App Ad Blocking, and Protection Activity -- the rules, exceptions, controls and
// status the redesign asks to bring together. Browser Controls stays its own row right after;
// only the old Protection switch and that old separate destination page are gone.
// The rows the bar reveals when opened, regardless of whether it is open right now: toggleAdBlock needs this exact
// count (how many rows are about to be inserted, or were there to be removed) before it flips self.adBlockExpanded.
- (NSArray *)adBlockExpandedRows{
 // Blocking Mode is one card with buttons (same look as the other button rows): Default plus the five options, which can be combined.
 NSMutableArray *rows=[NSMutableArray arrayWithObject:
  @{@"title":@"Blocking Mode",@"detail":[[@"Mode: " stringByAppendingString:MBXModeDisplay(self.mode)] stringByAppendingString:@"."],@"icon":@"line.3.horizontal.decrease.circle",@"modeButtons":@YES}];
 [rows addObjectsFromArray:@[
  @{@"title":@"Custom Rules",@"detail":@"Allow or block websites, phone-wide.",@"icon":@"list.bullet.rectangle",@"page":@"MBXRulesController",@"action":@"openPage"},
  @{@"title":@"In-App Ad Blocking",@"detail":@"Hide ads inside supported apps.",@"icon":@"nosign",@"page":@"MBXInAppAdsController",@"action":@"openPage"}]];
 return rows;
}
- (NSArray *)adBlockRows{
 NSMutableArray *rows=[NSMutableArray arrayWithObject:
  @{@"title":@"Ad Blocking",@"detail":self.busy?@"Applying...":[[@"Mode: " stringByAppendingString:MBXModeDisplay(self.mode)] stringByAppendingString:@"."],@"icon":@"nosign",@"accent":@YES,@"tone":@(MBXToneViolet),@"adBlockBar":@YES}];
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
 MBXPrismCell *bar=[barCell isKindOfClass:MBXPrismCell.class]?(MBXPrismCell *)barCell:nil;
 if(open)bar.lastInGroup=NO;
 [table performBatchUpdates:^{
  if(open)[table insertRowsAtIndexPaths:paths withRowAnimation:UITableViewRowAnimationFade];
  else [table deleteRowsAtIndexPaths:paths withRowAnimation:UITableViewRowAnimationFade];
 } completion:^(BOOL __unused done){if(!open)bar.lastInGroup=YES;else MBXScrollToReveal(table,head,paths.lastObject);}];
 if(glide)[UIView animateWithDuration:.32 delay:0 options:UIViewAnimationOptionCurveEaseInOut|UIViewAnimationOptionAllowUserInteraction animations:^{table.contentOffset=CGPointMake(0,settle);} completion:nil];
 if(bar)[self styleAdBlockBar:bar animated:YES];
}
- (void)styleAdBlockBar:(MBXPrismCell *)cell animated:(BOOL)animated{
 UIView *box=cell.mybAccessoryView;UIImageView *chevron=nil;MBXPrismSwitch *toggle=nil;
 for(UIView *v in box.subviews){if([v isKindOfClass:UIImageView.class])chevron=(UIImageView *)v;if([v isKindOfClass:MBXPrismSwitch.class])toggle=(MBXPrismSwitch *)v;}
 if(!chevron||!toggle){
  chevron=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
  chevron.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold];chevron.tintColor=[MBXMuted() colorWithAlphaComponent:.7];chevron.contentMode=UIViewContentModeScaleAspectFit;
  toggle=[MBXPrismSwitch new];toggle.key=@"protection";toggle.onTintColor=MBXAccent();toggle.on=self.enabled;toggle.enabled=!self.busy;toggle.accessibilityLabel=@"Ad Blocking";
  [toggle addTarget:self action:@selector(protectionChanged:) forControlEvents:UIControlEventValueChanged];
  box=[UIView new];chevron.translatesAutoresizingMaskIntoConstraints=NO;toggle.translatesAutoresizingMaskIntoConstraints=NO;[box addSubview:chevron];[box addSubview:toggle];
  [NSLayoutConstraint activateConstraints:@[
   [box.widthAnchor constraintEqualToConstant:84],[box.heightAnchor constraintEqualToConstant:44],
   [chevron.leadingAnchor constraintEqualToAnchor:box.leadingAnchor],[chevron.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],[chevron.widthAnchor constraintEqualToConstant:18],[chevron.heightAnchor constraintEqualToConstant:20],
   [toggle.trailingAnchor constraintEqualToAnchor:box.trailingAnchor],[toggle.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],[toggle.widthAnchor constraintEqualToConstant:56],[toggle.heightAnchor constraintEqualToConstant:44]]];
  cell.mybAccessoryView=box;
 }
 CGAffineTransform target=CGAffineTransformIdentity;
 if(animated&&!MBXReduceMotion())[UIView animateWithDuration:.22 animations:^{chevron.transform=target;}];else chevron.transform=target;
 cell.selectionStyle=UITableViewCellSelectionStyleDefault;cell.isAccessibilityElement=YES;cell.accessibilityTraits=UIAccessibilityTraitButton;
 cell.accessibilityLabel=@"Ad Blocking";
 cell.accessibilityValue=toggle.on?@"On":@"Off";
 cell.accessibilityHint=@"Double tap to open ad blocking settings.";
 __weak MBXPrismSwitch *weakToggle=toggle;__weak typeof(self) weak=self;
 cell.accessibilityCustomActions=@[[[UIAccessibilityCustomAction alloc] initWithName:toggle.on?@"Turn Off":@"Turn On" actionHandler:^BOOL(UIAccessibilityCustomAction *__unused a){MBXPrismSwitch *t=weakToggle;if(!t)return NO;t.on=!t.on;[weak protectionChanged:t];return YES;}]];
}
// MYXX Reserve: one bar with the switch. Tapping the bar opens the 5% / 10% / 15% choice in place, the same way Blocking Mode opens.
- (int)reserveLevel{if(!self.reserveLevelCache)self.reserveLevelCache=RSVSavedLevel();return self.reserveLevelCache;}
- (BOOL)reserveOn{return YES;} // Privacy Protector is always on; rebuildMenu writes that down if an older install left it off.
- (NSArray *)reserveRows{
 // Privacy Protector is always on: one card with the three battery levels as buttons (same look as App Controls). The explanation sits behind the info circle in its top right corner.
 return @[
  @{@"title":@"Privacy Protector",@"detail":[NSString stringWithFormat:@"Keeps private items hidden by sleeping at %d%% battery.",[self reserveLevel]],@"icon":@"battery.25",@"accent":@YES,@"tone":@(MBXToneViolet),@"reserveButtons":@YES}];
}
- (void)syncReserveFilter{[self silentHelper:@[@"adsfilter"] completion:^(int rc){if(rc)MBXMessage(self,@"Saved, Not Applied Inside Apps",[NSString stringWithFormat:@"Your choice is saved, but the app list could not be updated (error %d). Tap Repair and try again.",rc]);}];}
// A small "i" inside the card's top right corner (on the card itself, not on the row behind it). It opens a themed popup, not another page.
- (void)attachInfo:(MBXPrismCell *)cell label:(NSString *)label action:(SEL)action tone:(MBXTone)tone{
 UIView *panel=[cell mybPanelView];if(!panel)return;
 for(UIView *v in panel.subviews.copy)if(v.tag==9188)[v removeFromSuperview];
 UIButton *info=[UIButton buttonWithType:UIButtonTypeSystem];info.tag=9188;info.translatesAutoresizingMaskIntoConstraints=NO;
 [info setImage:[UIImage systemImageNamed:@"info.circle" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightRegular]] forState:UIControlStateNormal];info.tintColor=[MBXToneColor(tone) colorWithAlphaComponent:.85];
 info.accessibilityLabel=label;[info addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
 [panel addSubview:info];
 [NSLayoutConstraint activateConstraints:@[[info.topAnchor constraintEqualToAnchor:panel.topAnchor constant:6],[info.trailingAnchor constraintEqualToAnchor:panel.trailingAnchor constant:-8],[info.widthAnchor constraintEqualToConstant:28],[info.heightAnchor constraintEqualToConstant:28]]];
}
- (void)attachReserveInfo:(MBXPrismCell *)cell{[self attachInfo:cell label:@"How Privacy Protector works" action:@selector(openReserveInfo) tone:MBXToneViolet];cell.mybAccessoryView=nil;}
- (void)openReserveInfo{MBXMessage(self,@"How Privacy Protector Works",@"At the battery level you choose, the screen goes black and your phone sleeps before it runs out of power. This keeps your private items hidden if it shuts down.");}
- (void)openModeInfo{
 NSMutableArray *parts=[NSMutableArray array];
 for(NSDictionary *m in MBXModeTable())[parts addObject:[NSString stringWithFormat:@"%@\n%@",MBXModeName(m[@"mode"]),m[@"long"]?:m[@"short"]?:@""]];
 [parts addObject:[NSString stringWithFormat:@"%@ is the recommended mode.",MBXModeName(@"blockAdSense")]];
 MBXMessage(self,@"What Each Mode Does",[parts componentsJoinedByString:@"\n\n"]);
}
// Blocking Mode as buttons: Default and the five options in two rows of three. An option adds to Default, so several can be on; Default clears them.
- (void)addModeButtons:(MBXPrismCell *)cell{
 UIStackView *words=(UIStackView *)cell.mybDetailLabel.superview;if(![words isKindOfClass:UIStackView.class])return;
 NSArray *table=MBXModeTable();NSArray *chosen=MBXOptionsForModeID(self.mode)?:@[];BOOL validDefault=!chosen.count&&MBXModeIDValid(self.mode);
 UIColor *tint=MBXToneColor(MBXToneViolet);__weak typeof(self) weak=self;
 for(NSUInteger start=0;start<table.count;start+=3){
  UIStackView *line=[UIStackView new];line.axis=UILayoutConstraintAxisHorizontal;line.distribution=UIStackViewDistributionFillEqually;line.spacing=6;line.tag=9187;
  [line.heightAnchor constraintEqualToConstant:30].active=YES;
  for(NSUInteger i=start;i<MIN(table.count,start+3);i++){
   NSString *mode=table[i][@"mode"];BOOL isDefault=[mode isEqual:@"Default"],on=isDefault?(validDefault||chosen.count>0):[chosen containsObject:mode]; // Default is always part of the protection, so it always keeps its colour
   UIButton *button=[UIButton buttonWithType:UIButtonTypeCustom];
   button.layer.cornerRadius=9;button.layer.cornerCurve=kCACornerCurveContinuous;button.layer.borderWidth=on?1:0;button.layer.borderColor=[tint colorWithAlphaComponent:.55].CGColor;
   button.backgroundColor=on?[tint colorWithAlphaComponent:.22]:[UIColor colorWithWhite:1 alpha:.07];
   button.titleLabel.font=MBXFont(11,UIFontWeightSemibold);button.titleLabel.adjustsFontSizeToFitWidth=YES;button.titleLabel.minimumScaleFactor=.7;button.titleLabel.lineBreakMode=NSLineBreakByClipping;
   [button setTitle:MBXModeName(mode) forState:UIControlStateNormal];[button setTitleColor:on?tint:MBXMuted() forState:UIControlStateNormal];
   button.accessibilityLabel=[NSString stringWithFormat:@"%@%@, %@",MBXModeName(mode),[mode isEqual:@"blockAdSense"]?@", recommended":@"",table[i][@"short"]];if(on)button.accessibilityTraits|=UIAccessibilityTraitSelected;
   [button addAction:[UIAction actionWithHandler:^(__kindof UIAction *action){(void)action;[weak toggleOption:mode];}] forControlEvents:UIControlEventTouchUpInside];
   if([mode isEqual:@"blockXXX"]){
    UIButton *gear=[UIButton buttonWithType:UIButtonTypeCustom];gear.translatesAutoresizingMaskIntoConstraints=NO;gear.tintColor=on?tint:MBXMuted();
    [gear setImage:[UIImage systemImageNamed:@"gearshape.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:10 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
    gear.accessibilityLabel=@"noXXX PIN settings";
    [gear addAction:[UIAction actionWithHandler:^(__kindof UIAction *action){(void)action;MBXPinPopup(weak);}] forControlEvents:UIControlEventTouchUpInside];
    [button addSubview:gear];[NSLayoutConstraint activateConstraints:@[[gear.trailingAnchor constraintEqualToAnchor:button.trailingAnchor constant:-1],[gear.centerYAnchor constraintEqualToAnchor:button.centerYAnchor],[gear.widthAnchor constraintEqualToConstant:24],[gear.heightAnchor constraintEqualToConstant:30]]];
   }
   [line addArrangedSubview:button];
  }
  [words addArrangedSubview:line];[words setCustomSpacing:start==0?8:6 afterView:start==0?cell.mybDetailLabel:words.arrangedSubviews[words.arrangedSubviews.count-2]];
 }
}
- (void)addReserveButtons:(MBXPrismCell *)cell{
 UIStackView *words=(UIStackView *)cell.mybDetailLabel.superview;if(![words isKindOfClass:UIStackView.class])return;
 UIStackView *buttons=[UIStackView new];buttons.axis=UILayoutConstraintAxisHorizontal;buttons.distribution=UIStackViewDistributionFillEqually;buttons.spacing=6;buttons.tag=9187;
 [buttons.heightAnchor constraintEqualToConstant:30].active=YES;
 __weak typeof(self) weak=self;NSArray *levels=@[@5,@10,@15];int current=[self reserveLevel];UIColor *tint=MBXToneColor(MBXToneViolet);
 for(NSNumber *level in levels){
  BOOL on=level.intValue==current;
  UIButton *button=[UIButton buttonWithType:UIButtonTypeCustom];
  button.layer.cornerRadius=9;button.layer.cornerCurve=kCACornerCurveContinuous;button.layer.borderWidth=on?1:0;button.layer.borderColor=[tint colorWithAlphaComponent:.55].CGColor;
  button.backgroundColor=on?[tint colorWithAlphaComponent:.22]:[UIColor colorWithWhite:1 alpha:.07];
  button.titleLabel.font=MBXFont(12,UIFontWeightSemibold);
  [button setTitle:[NSString stringWithFormat:@"%d%%",level.intValue] forState:UIControlStateNormal];[button setTitleColor:on?tint:MBXMuted() forState:UIControlStateNormal];
  button.accessibilityLabel=[NSString stringWithFormat:@"Privacy Protector at %d percent",level.intValue];if(on)button.accessibilityTraits|=UIAccessibilityTraitSelected;
  int value=level.intValue;
  [button addAction:[UIAction actionWithHandler:^(__kindof UIAction *action){(void)action;[weak chooseReserveLevel:value];}] forControlEvents:UIControlEventTouchUpInside];
  [buttons addArrangedSubview:button];
 }
 [words addArrangedSubview:buttons];[words setCustomSpacing:8 afterView:cell.mybDetailLabel];
}
// Picking a level that is already at or above the real battery while unplugged would put the phone to sleep the moment it is saved: ask first.
- (void)chooseReserveLevel:(int)level{
 if(level==[self reserveLevel])return;
 __weak typeof(self) weak=self;
 void (^save)(void)=^{RSVSet(@"threshold",@(level));weak.reserveLevelCache=level;[weak rebuildMenu];};
 if(![self reserveOn]){save();return;}
 UIDevice *device=UIDevice.currentDevice;BOOL was=device.batteryMonitoringEnabled;device.batteryMonitoringEnabled=YES;
 int percent=RSVPercentFromLevel(device.batteryLevel);UIDeviceBatteryState state=device.batteryState;device.batteryMonitoringEnabled=was;
 if(state==UIDeviceBatteryStateUnplugged&&percent>=0&&percent<=level){
  MBXConfirmWithButton(self,@"Change Privacy Protector Level?",[NSString stringWithFormat:@"Your battery is at %d%%. Privacy Protector will start right away.",percent],@"Continue",save);
  return;
 }
 save();
}
- (void)rebuildMenu{
 self.title=@"MYbloXX® One.";
 self.reserveLevelCache=0;self.reserveOnCache=0;
 // Pause Blocking is gone from the app. If an older build left it on, switch blocking back on so nothing stays paused with no way to resume.
 if(MBXNetPausedRead()&&MBXNetPausedSet(NO))notify_post(MBX_NETOFF_NOTIFY);
 if(!RSVFlag(@"enabled",YES)){RSVSet(@"enabled",@YES);[self syncReserveFilter];}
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
// Scans every section, not just the first: Blocking Mode can sit inside the Ad Blocking bar, wherever that bar lives.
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
 if(open&&![NSFileManager.defaultManager fileExistsAtPath:MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/TourSawRecommendation")])
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
   MBXTipShowOnce(self,@"blockAdSenseRecommended",@"Recommended: blockAdSense",@"Recommended. Also blocks graph.facebook.com. It can stop Facebook and Messenger from signing in. Switch it off if that happens.",@"star.fill");});
 self.modesExpanded=open;self.menuSections=[self buildSections];
 UITableView *table=self.tableView;
 [table performBatchUpdates:^{
  if(open)[table insertRowsAtIndexPaths:paths withRowAnimation:UITableViewRowAnimationFade];
  else [table deleteRowsAtIndexPaths:paths withRowAnimation:UITableViewRowAnimationFade];
 } completion:^(BOOL __unused done){if(open)MBXScrollToReveal(table,head,paths.lastObject);}];
 UITableViewCell *headCell=[table cellForRowAtIndexPath:head];
 if([headCell isKindOfClass:MBXPrismCell.class])[self styleExpander:(MBXPrismCell *)headCell animated:YES];
}
- (void)styleExpander:(MBXPrismCell *)cell animated:(BOOL)animated{
 UIImageView *chevron=[cell.mybAccessoryView isKindOfClass:UIImageView.class]?(UIImageView *)cell.mybAccessoryView:nil;
 if(!chevron){
  // Same glyph size, weight, tint and 18x20 slot as the navigation chevrons (MBXPrismCell), so it sits in the same trailing position.
  chevron=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.down"]];
  chevron.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold];
  chevron.tintColor=[MBXMuted() colorWithAlphaComponent:.7];chevron.contentMode=UIViewContentModeScaleAspectFit;
  chevron.translatesAutoresizingMaskIntoConstraints=NO;[chevron.widthAnchor constraintEqualToConstant:18].active=YES;[chevron.heightAnchor constraintEqualToConstant:20].active=YES;cell.mybAccessoryView=chevron;
 }
 CGAffineTransform target=self.modesExpanded?CGAffineTransformMakeRotation(M_PI):CGAffineTransformIdentity;
 if(animated&&!MBXReduceMotion())[UIView animateWithDuration:.22 animations:^{chevron.transform=target;}];else chevron.transform=target;
 cell.isAccessibilityElement=YES;cell.accessibilityTraits=UIAccessibilityTraitButton;
 cell.accessibilityLabel=[NSString stringWithFormat:@"Blocking Mode, %@",MBXModeDisplay(self.mode)];
 cell.accessibilityValue=self.modesExpanded?@"Expanded":@"Collapsed";
 cell.accessibilityHint=self.modesExpanded?@"Collapses the list of modes":@"Shows the list of modes";
}
// Options combine: tapping one adds or removes it. Default clears them. Adding an option that blocks more shows that option’s
// warning first; removing one, and Default, apply straight away.
- (void)toggleOption:(NSString *)option{
 if(self.busy||!option)return;
 NSArray *chosen=MBXOptionsForModeID(self.mode)?:@[];
 if([option isEqual:@"Default"]){[self selectMode:@"Default"];return;}
 NSMutableSet *next=[NSMutableSet setWithArray:chosen];BOOL adding=![next containsObject:option];
 if(adding)[next addObject:option];else [next removeObject:option];
 if(adding&&[option isEqual:@"blockXXX"]&&![self pinIsOn]&&![self.noXXXAsked boolValue]){
  __weak typeof(self) weak=self;self.noXXXAsked=@YES;
  MBXShieldChoice(self,@"Protect noXXX With a PIN?",@"A four-digit PIN means noXXX cannot be turned off, and protection cannot be weakened, without it. You can set it up now, or change it later with the small gear on the noXXX button.",@[],@"lock.fill",1,@[
   @{@"title":@"Set Up PIN",@"style":@"primary",@"handler":^{weak.pendingXXX=YES;UIViewController *page=[NSClassFromString(@"MBXPinController") new];if(page)[weak.navigationController pushViewController:page animated:YES];}},
   @{@"title":@"Turn On Without a PIN",@"style":@"secondary",@"handler":^{[weak toggleOption:@"blockXXX"];}},
   @{@"title":@"Cancel",@"style":@"cancel",@"handler":^{weak.noXXXAsked=nil;}}]);
  return;
 }
 self.noXXXAsked=nil;
 NSString *mode=MBXModeIDForOptions(next);
 if(!adding){[self selectMode:mode];return;}
 [self selectMode:mode warnFor:option];
}
- (void)selectMode:(NSString *)mode{[self selectMode:mode warnFor:nil];}
- (void)selectMode:(NSString *)mode warnFor:(NSString *)added{
 if(self.busy||!mode)return;
 __weak typeof(self) weak=self;
 void(^apply)(void)=^{[weak runHelper:@[@"selectmode",mode] completion:^(__unused int rc){[weak rebuildMenu];}];};
 if(!added||[mode isEqual:@"Default"]||[mode isEqual:self.mode]){apply();return;} // removing an option, or Default, never needs a warning
 NSString *warning=MBXModeWarning(added,NO);
 [self confirm:[NSString stringWithFormat:@"Switch to %@?",MBXModeDisplay(mode)] message:warning?:@"This configuration adds more blocking. Some websites or app features may no longer work. You can return to Default at any time." action:apply];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];
 MBXPrismCell *cell=[self cardForEntry:row table:t];
 {UIView *panel=[cell mybPanelView];for(UIView *v in panel.subviews.copy)if(v.tag==9188)[v removeFromSuperview];}
 {UIView *words=cell.mybDetailLabel.superview;if([words isKindOfClass:UIStackView.class])for(UIView *v in [(UIStackView *)words arrangedSubviews].copy)if(v.tag==9187){[(UIStackView *)words removeArrangedSubview:v];[v removeFromSuperview];}}
 NSString *kind=row[@"switch"];
 if(kind){
  MBXPrismSwitch *control=[MBXPrismSwitch new];control.key=kind;
  BOOL protection=[kind isEqual:@"protection"];
  control.on=protection?self.enabled:NO;
  control.enabled=!self.busy;control.onTintColor=protection?MBXPositive():MBXAccent();
  [control addTarget:self action:@selector(protectionChanged:) forControlEvents:UIControlEventValueChanged];
  cell.mybAccessoryView=control;cell.selectionStyle=UITableViewCellSelectionStyleNone;
 }
 if(row[@"expander"])[self styleExpander:cell animated:NO];
 if(row[@"modeButtons"]){[cell refreshContent];[self addModeButtons:cell];[self attachInfo:cell label:@"What each blocking mode does" action:@selector(openModeInfo) tone:MBXToneViolet];}
 if(row[@"redirectButtons"]){
  [cell refreshContent];__weak typeof(self) weakSelf=self;int level=MBXRedirectLevel();
  MBXAddChoiceButtons(cell,@[
   @{@"title":@"Standard Protection",@"on":@(level==1),@"handler":^{MBXChooseRedirectLevel(weakSelf,1,^{[weakSelf refreshFilesBackup];[weakSelf rebuildMenu];});}},
   @{@"title":@"Advanced Protection",@"on":@(level==2),@"handler":^{MBXChooseRedirectLevel(weakSelf,2,^{[weakSelf refreshFilesBackup];[weakSelf rebuildMenu];});}}],MBXToneViolet);
  MBXAttachInfoButton(cell,@"How Redirect Protection works",MBXToneViolet,^{MBXShowRedirectInfo(weakSelf);});
 }
 if(row[@"reserveButtons"]){[self attachReserveInfo:cell];[cell refreshContent];[self addReserveButtons:cell];}
 if(row[@"adBlockBar"]){[cell refreshContent];[self styleAdBlockBar:cell animated:NO];}
 if(row[@"shieldKind"]||row[@"popupToggle"]||row[@"autoToggle"]||row[@"supToggle"]){
  // A feature of its own: its own switch, and the row opens its settings (the same look as the Shield bars).
  NSInteger shieldKind=[row[@"shieldKind"] integerValue];BOOL popupRow=[row[@"popupToggle"] boolValue],autoRow=[row[@"autoToggle"] boolValue],supRow=[row[@"supToggle"] boolValue];
  MBXPrismSwitch *toggle=[MBXPrismSwitch new];toggle.key=popupRow?@"popup":autoRow?@"auto":supRow?@"sup":[NSString stringWithFormat:@"%ld",(long)shieldKind];toggle.onTintColor=MBXAccent();
  if(autoRow)toggle.on=[[NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/Updates.plist")][@"automatic"] boolValue];
  else if(supRow)toggle.on=[[NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.supervision.plist")][@"owned"] boolValue];
  else toggle.on=popupRow?MBXPopupsOn():MBXShieldMasterOn(shieldKind);
  [toggle addTarget:self action:@selector(shieldChanged:) forControlEvents:UIControlEventValueChanged];
  UIImageView *chevron=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
  chevron.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold];chevron.tintColor=[MBXMuted() colorWithAlphaComponent:.7];chevron.contentMode=UIViewContentModeScaleAspectFit;
  UIView *box=[UIView new];chevron.translatesAutoresizingMaskIntoConstraints=NO;toggle.translatesAutoresizingMaskIntoConstraints=NO;[box addSubview:chevron];[box addSubview:toggle];
  [NSLayoutConstraint activateConstraints:@[[box.widthAnchor constraintEqualToConstant:84],[box.heightAnchor constraintEqualToConstant:44],
   [chevron.leadingAnchor constraintEqualToAnchor:box.leadingAnchor],[chevron.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],[chevron.widthAnchor constraintEqualToConstant:18],[chevron.heightAnchor constraintEqualToConstant:20],
   [toggle.trailingAnchor constraintEqualToAnchor:box.trailingAnchor],[toggle.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],[toggle.widthAnchor constraintEqualToConstant:56],[toggle.heightAnchor constraintEqualToConstant:44]]];
  cell.mybAccessoryView=box;cell.selectionStyle=UITableViewCellSelectionStyleDefault;[cell refreshContent];
 }
 if(row[@"mode"]){
  NSArray *chosen=MBXOptionsForModeID(self.mode)?:@[];BOOL isDefault=[row[@"mode"] isEqual:@"Default"];
  BOOL current=isDefault?!chosen.count&&MBXModeIDValid(self.mode):[chosen containsObject:row[@"mode"]];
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
 if(row[@"adBlockBar"]){UIViewController *page=[NSClassFromString(@"MBXAdBlockingController") new];if(page)[self.navigationController pushViewController:page animated:YES];return;}
 if(row[@"shieldKind"]){UIViewController *page=[NSClassFromString(@"MBXShieldSettingsController") new];[page setValue:row[@"shieldKind"] forKey:@"kind"];if(page)[self.navigationController pushViewController:page animated:YES];return;}
 if(row[@"mode"]){[self toggleOption:row[@"mode"]];return;}
 if(row[@"page"]){UIViewController *page=[NSClassFromString(row[@"page"]) new];if(page)[self.navigationController pushViewController:page animated:YES];return;}
 [super tableView:t didSelectRowAtIndexPath:p];
}
- (void)shieldChanged:(MBXPrismSwitch *)toggle{
 if([toggle.key isEqual:@"auto"]){[self runHelper:@[@"updatepolicy",toggle.on?@"on":@"off"] completion:nil];return;}
 if([toggle.key isEqual:@"sup"]){
  BOOL enable=toggle.on;[toggle setOn:!enable animated:YES];__weak typeof(self) weak=self;
  MBXConfirmWithButton(self,enable?@"Spoof Supervision?":@"Stop Spoofing Supervision?",enable?@"This turns supervision on so profiles can install. Your original setting is saved and handed back when you turn this off.":@"This puts back the supervision setting saved before spoofing was turned on. Your protection and rules stay the same.",enable?@"Turn On":@"Turn Off",^{
   [weak runHelper:@[enable?@"spoof":@"unspoof"] completion:^(int rc){(void)rc;[weak runHelper:@[@"supervisionstatus"] completion:^(int status){(void)status;weak.menuSections=[weak buildSections];[weak.tableView reloadData];}];}];});
  return;
 }
 if([toggle.key isEqual:@"popup"]){
  if(!MBXPopupsSet(toggle.on)){[toggle setOn:!toggle.on animated:YES];MBXMessage(self,@"Couldn’t Save",@"Your previous setting is kept.");return;}
  [self refreshFilesBackup];self.menuSections=[self buildSections];[self.tableView reloadData];return;
 }
 NSInteger kind=toggle.key.integerValue;
 if(!MBXShieldMasterSet(kind,toggle.on)){[toggle setOn:!toggle.on animated:YES];MBXMessage(self,@"Couldn’t Save",@"Your previous setting is kept.");return;}
 self.menuSections=[self buildSections];[self.tableView reloadData];
}
- (void)protectionChanged:(MBXPrismSwitch *)control{[self runHelper:@[control.on?@"enable":@"disable"] completion:^(__unused int rc){[self checkLocalHealth];}];}
- (void)checkLocalHealth {
 // Verification is local and instant now: there is no PAC server to probe.
 NSInteger previous=self.localHealth,result=[[self computeStatusModel][@"active"] boolValue]?1:0;self.statusCache=nil;
 self.localHealth=result;
 if(previous!=result||!self.menuSections.count)[self rebuildMenu];else [self refreshHeroIfNeeded];
}

@end

#if !MBX_PREVIEW_HARNESS
// PreferenceLoader requires a real PSListController. Its own table is left
// completely alone; the UIKit dashboard is embedded as a child and laid out
// with explicit frames. Auto Layout anchors on a UIScrollView/UITableView host
// resolve against its scrolling content area, not its visible frame, which is
// what made the previous embedding drift and bleed into the home-indicator area.
@interface MBXModernController : PSListController <MBXDashboardScrollOwner>
@property (nonatomic,assign) BOOL userScrolled; // latched by the first real touch scroll: until then the bar title stays at alpha 0, whatever the layout offsets are
@property (nonatomic,strong) UILabel *barTitle; // the bar title: invisible at rest, fades in as the header’s own MYbloXX name scrolls under the bar
@property (nonatomic,strong) UIView *titleHost; // what the bar holds: UIKit changes the alpha of a titleView during a push, so the fade is done on the label inside it, which UIKit never touches
@property (nonatomic,strong) UIView *topScrim; // fixed cover over the status and navigation bar area, faded in as the dashboard scrolls
@property (nonatomic,strong) MBXDashboardController *dashboard;
@property (nonatomic,assign) BOOL dashboardPlaced; // the first layout puts the header below the bar once, never again
@end
@implementation MBXModernController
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
 MBXStyleNavigationItem(self); // the clear title look is in place before the push starts, so no title text is ever drawn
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
 self.view.backgroundColor=MBXBackground();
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
 MBXBackdropView *backdrop=[MBXBackdropView new];
 if([host isKindOfClass:UITableView.class])((UITableView *)host).backgroundView=backdrop;
 else{backdrop.frame=host.bounds;backdrop.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;[host insertSubview:backdrop atIndex:0];}
 MBXDashboardController *dashboard=[MBXDashboardController new];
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
 if(!MBXReduceTransparency()){UIVisualEffectView *blur=[[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark]];blur.frame=scrim.bounds;blur.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;[scrim addSubview:blur];}
 scrim.backgroundColor=[MBXBackground() colorWithAlphaComponent:MBXReduceTransparency()?1:.62];
 self.topScrim=scrim;[host addSubview:scrim];
 // UIKit never sees this hosted table scroll, so it cannot switch the bar from its at-rest look (title hidden) to its scrolled look.
 // The title is therefore driven here, from the same scroll position as the scrim.
 [self mybEnsureBarTitle];
}
static UILabel *MBXHeaderName(UIView *root,int depth){
 if([root isKindOfClass:UILabel.class]&&[((UILabel *)root).text hasPrefix:@"MYbloXX\u00ae One."]&&((UILabel *)root).font.pointSize>=24)return (UILabel *)root;
 if(depth>6)return nil;
 for(UIView *sub in root.subviews){UILabel *found=MBXHeaderName(sub,depth+1);if(found)return found;}
 return nil;
}
- (void)mybDashboardDidScroll:(UIScrollView *)scroll{
 CGFloat moved=scroll.contentOffset.y+scroll.adjustedContentInset.top; // 0 at rest
 CGFloat alpha=MAX(0,MIN(1,moved/10));
 if(self.topScrim.alpha!=alpha)self.topScrim.alpha=alpha;
 // The bar title appears as the header’s large MYbloXX name passes under the bar: from its middle (starting) to its bottom edge (fully shown).
 CGFloat start=34,end=64;UITableView *table=[scroll isKindOfClass:UITableView.class]?(UITableView *)scroll:nil;
 UILabel *name=table.tableHeaderView?MBXHeaderName(table.tableHeaderView,0):nil;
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
 MBXStyleNavigation(self);
 if(self.titleHost)self.navigationItem.titleView=self.titleHost; // the faded bar title is the only title drawn, from the first appearance
 self.navigationItem.backButtonTitle=@"MYbloXX\u00ae One.";self.navigationItem.title=@""; // child pages keep their back label; no system title can draw
}
@end
#endif
