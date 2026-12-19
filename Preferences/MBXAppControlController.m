#import "MBXMenuBase.h"
#import "MBXDesign.h"
#import "../Shared/MBXAccelerationPolicy.h"
#import "../Shared/MBXAppSwitchLog.h"
#import <objc/message.h>
#import <notify.h>
@interface MBXAppControlController : MBXMenuBase<UISearchResultsUpdating>
@property(nonatomic,strong) NSMutableDictionary *prefs;
@property(nonatomic,strong) NSArray *apps;
@property(nonatomic,strong) NSArray *filtered;
@property(nonatomic,assign) BOOL loadingApps;
@property(nonatomic,assign) NSUInteger loadGeneration;
@property(nonatomic,strong) UISearchController *search;
@end
// App icons: looked up once per app on a serial background queue, decoded there, cached, and applied to the cell only if it
// still shows that app. Scrolling never triggers a lookup for an icon already cached, and a missing icon keeps the symbol.
static NSCache<NSString *,UIImage *> *MBXIconCache(void){static NSCache *c;static dispatch_once_t once;dispatch_once(&once,^{c=[NSCache new];c.countLimit=160;});return c;}
static NSMutableSet<NSString *> *MBXIconPending(void){static NSMutableSet *s;static dispatch_once_t once;dispatch_once(&once,^{s=[NSMutableSet set];});return s;}
static NSMutableSet<NSString *> *MBXIconMissing(void){static NSMutableSet *s;static dispatch_once_t once;dispatch_once(&once,^{s=[NSMutableSet set];});return s;}
static dispatch_queue_t MBXIconQueue(void){static dispatch_queue_t q;static dispatch_once_t once;dispatch_once(&once,^{q=dispatch_queue_create("one.myxxdev.mybloxx.icons",DISPATCH_QUEUE_SERIAL);});return q;}
static UIImage *MBXLoadAppIcon(NSString *bundle){
 Class ui=UIImage.class;SEL sel=NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
 if(![ui respondsToSelector:sel])return nil;
 CGFloat scale=UIScreen.mainScreen.scale;UIImage *raw=((UIImage *(*)(id,SEL,id,int,CGFloat))objc_msgSend)(ui,sel,bundle,2,scale);if(!raw)return nil;
 UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat preferredFormat];format.scale=scale;format.opaque=NO;
 return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(34,34) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context){(void)context;[raw drawInRect:CGRectMake(0,0,34,34)];}];
}
@implementation MBXAppControlController
- (void)applyIcon:(UIImage *)icon toCellForBundle:(NSString *)bid{
 for(NSIndexPath *path in self.tableView.indexPathsForVisibleRows){
  if(path.section!=[self listSection]||path.row>=(NSInteger)self.filtered.count||self.showsPlaceholder)continue;
  if(![self.filtered[path.row][@"id"] isEqual:bid])continue;
  MBXPrismCell *cell=(MBXPrismCell *)[self.tableView cellForRowAtIndexPath:path];if([cell isKindOfClass:MBXPrismCell.class]&&icon){cell.mybAppIcon=icon;[cell refreshContent];}
 }
}
- (UIImage *)cachedIconForBundle:(NSString *)bid{
 UIImage *hit=[MBXIconCache() objectForKey:bid];if(hit||[MBXIconMissing() containsObject:bid]||[MBXIconPending() containsObject:bid])return hit;
 [MBXIconPending() addObject:bid];__weak typeof(self) weak=self;
 dispatch_async(MBXIconQueue(),^{
  UIImage *icon=MBXLoadAppIcon(bid);
  dispatch_async(dispatch_get_main_queue(),^{
   [MBXIconPending() removeObject:bid];
   if(!icon){[MBXIconMissing() addObject:bid];return;}
   [MBXIconCache() setObject:icon forKey:bid];[weak applyIcon:icon toCellForBundle:bid];
  });
 });
 return nil;
}
- (NSString *)file{return MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.speedyads.plist");}
- (NSString *)heroEyebrow{return @"App Pause";}
- (NSString *)heroTitle{return @"App Pause";}
- (NSString *)heroDetail{return @"Temporarily pauses MYbloXX\u00ae One. website blocking for the whole phone while a selected app is in front.";}
- (void)rebuildMenu{self.title=@"App Pause";self.prefs=[[NSDictionary dictionaryWithContentsOfFile:self.file] mutableCopy]?:[NSMutableDictionary dictionary];[self.tableView reloadData];}
// Installed apps are enumerated off the main thread; the screen shows a loading
// card until they arrive, and a stale result can never overwrite a newer one.
- (void)loadApps{
 self.loadingApps=YES;NSUInteger generation=++self.loadGeneration;[self.tableView reloadData];
 __weak typeof(self) weakSelf=self;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
  NSMutableArray *apps=[NSMutableArray array];Class cls=NSClassFromString(@"LSApplicationWorkspace");
  id workspace=[cls respondsToSelector:NSSelectorFromString(@"defaultWorkspace")]?((id(*)(id,SEL))objc_msgSend)(cls,NSSelectorFromString(@"defaultWorkspace")):nil;SEL all=NSSelectorFromString(@"allApplications");
  if([workspace respondsToSelector:all])for(id app in ((id(*)(id,SEL))objc_msgSend)(workspace,all)){NSString *type=[app valueForKey:@"applicationType"],*bid=[app valueForKey:@"applicationIdentifier"],*name=[app valueForKey:@"localizedName"];if([type isEqual:@"User"]&&bid.length)[apps addObject:@{@"id":bid,@"name":name?:bid}];}
  NSArray *sorted=[apps sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];}];
  dispatch_async(dispatch_get_main_queue(),^{
   typeof(self) strongSelf=weakSelf;if(!strongSelf||strongSelf.loadGeneration!=generation)return;
   strongSelf.apps=sorted;strongSelf.loadingApps=NO;[strongSelf applyFilter];
  });
 });
}
- (BOOL)showsInfoRow{return YES;}                       // the SuperSpeed Ads row above the list (the Ad Network Blocking page does not have it)
- (NSInteger)listSection{return [self showsInfoRow]?1:0;}
- (BOOL)hidesApp:(NSDictionary *)app{(void)app;return NO;}
- (void)applyFilter{
 NSString *query=[self.search.searchBar.text?:@"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 NSArray *shown=[self.apps filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *app,__unused NSDictionary *bindings){return ![self hidesApp:app];}]];
 self.filtered=query.length?[shown filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *app,__unused NSDictionary *bindings){return [app[@"name"] localizedCaseInsensitiveContainsString:query]||[app[@"id"] localizedCaseInsensitiveContainsString:query];}]]:shown;
 [self.tableView reloadData];
}
- (void)viewDidLoad{
 [super viewDidLoad];
 self.apps=@[];self.filtered=@[];
 self.search=[[UISearchController alloc] initWithSearchResultsController:nil];self.search.searchResultsUpdater=self;self.search.obscuresBackgroundDuringPresentation=NO;self.search.searchBar.placeholder=@"Find an app";
 self.navigationItem.searchController=self.search;self.navigationItem.hidesSearchBarWhenScrolling=NO;self.definesPresentationContext=YES;
 self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"Activity" style:UIBarButtonItemStylePlain target:self action:@selector(openActivity)];
 [self loadApps];
}
- (void)openActivity{[self.navigationController pushViewController:[NSClassFromString(@"MBXAppSwitchActivityController") new] animated:YES];}
- (void)updateSearchResultsForSearchController:(UISearchController *)search{(void)search;[self applyFilter];}
- (BOOL)showsPlaceholder{return self.loadingApps||!self.filtered.count;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table{(void)table;return [self showsInfoRow]?2:1;}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section{(void)table;if([self showsInfoRow]&&section==0)return 1;return self.showsPlaceholder?1:self.filtered.count;}
- (NSString *)sectionHeaderTitle:(NSInteger)section{return [self showsInfoRow]&&section==0?@"":@"YOUR APPS";}
- (NSString *)sectionFooterTitle:(NSInteger)section{if([self showsInfoRow]&&section==0)return @"SuperSpeed Ads lets ads load in the app you turn on below, only there, so the app keeps working.";if(self.showsPlaceholder)return @""; // no footer note while the apps are still loading
 return @"Blocking is paused for the whole phone while a selected app is open. It comes back when you leave the app or lock your phone.";}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path{
 if([self showsInfoRow]&&path.section==0){
  MBXPrismCell *cell=[MBXPrismCell cellForTable:table];
  cell.mybTitleLabel.text=@"SuperSpeed Ads";cell.mybDetailLabel.text=@"What it is and how it works";
  cell.mybIconView.image=[UIImage systemImageNamed:@"bolt.fill"];cell.tone=MBXToneAmber;
  cell.mybAccessoryView=nil;cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;cell.selectionStyle=UITableViewCellSelectionStyleDefault;
  [cell refreshContent];return cell;
 }
 MBXPrismCell *cell=[MBXPrismCell cellForTable:table];
 if(self.showsPlaceholder){
  BOOL searching=self.search.searchBar.text.length>0;
  cell.mybTitleLabel.text=self.loadingApps?@"Loading apps...":(searching?@"No matching apps":@"No apps found");
  cell.mybDetailLabel.text=self.loadingApps?@"Reading your installed apps":(searching?@"Try a different name":@"Install an app, then reopen this screen");
  cell.mybIconView.image=[UIImage systemImageNamed:self.loadingApps?@"hourglass":@"magnifyingglass"];cell.tone=MBXToneSlate;cell.selectionStyle=UITableViewCellSelectionStyleNone;
  if(self.loadingApps){UIActivityIndicatorView *spinner=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];spinner.color=MBXMuted();[spinner startAnimating];cell.mybAccessoryView=spinner;}
 }else{
  NSDictionary *app=self.filtered[path.row];NSString *bid=app[@"id"];BOOL on=[self.prefs[[@"enabled-" stringByAppendingString:bid]] boolValue];
  cell.mybTitleLabel.text=app[@"name"];cell.mybTitleLabel.numberOfLines=2;cell.mybDetailLabel.text=on?@"Pauses blocking while open":@"Blocking stays on";
  cell.mybIconView.image=[UIImage systemImageNamed:on?@"bolt.fill":@"app"];cell.tone=on?MBXToneAmber:MBXToneSlate;
  UIImage *icon=[self cachedIconForBundle:bid];if(icon)cell.mybAppIcon=icon;
  MBXPrismSwitch *toggle=[MBXPrismSwitch new];toggle.key=bid;toggle.on=on;toggle.onTintColor=MBXAccent();[toggle addTarget:self action:@selector(changeApp:) forControlEvents:UIControlEventValueChanged];
  cell.mybAccessoryView=toggle;cell.selectionStyle=UITableViewCellSelectionStyleNone;
 }
 [cell refreshContent];return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path{
 [table deselectRowAtIndexPath:path animated:YES];
 if([self showsInfoRow]&&path.section==0&&self.navigationController)[self.navigationController pushViewController:[NSClassFromString(@"MBXSuperSpeedInfoController") new] animated:YES];
}
- (void)changeApp:(MBXPrismSwitch *)toggle{
 NSString *bid=toggle.key;if(!bid.length)return;
 NSDictionary *stored=[NSDictionary dictionaryWithContentsOfFile:self.file]?:@{};NSMutableDictionary *current=[MBXAppControlChoices(stored) mutableCopy];if(stored[@"Uninstalling"])current[@"Uninstalling"]=stored[@"Uninstalling"];current[[@"enabled-" stringByAppendingString:bid]]=@(toggle.on);
 if(![current writeToFile:self.file atomically:YES]){[toggle setOn:!toggle.on animated:YES];MBXMessage(self,@"Couldn’t Save",@"Your previous app choices are unchanged.");return;}
 self.prefs=current;notify_post("one.myxxdev.mybloxx.speedyads.changed");[self refreshFilesBackup];
 // SuperSpeed Ads loads only into the apps selected here: have the helper write that list. App Pause itself works without it, so a failure is
 // reported but the selection is kept.
 [self silentHelper:@[@"adsfilter"] completion:^(int rc){if(rc)MBXMessage(self,@"Saved, Acceleration Not Applied",[NSString stringWithFormat:@"Your choice is saved, but the app list could not be updated (error %d). Tap Repair and try again.",rc]);}];
 // Refresh only this row’s caption and tile; reloading the table would interrupt the switch animation.
 NSUInteger row=[self.filtered indexOfObjectPassingTest:^BOOL(NSDictionary *app,NSUInteger i,BOOL *stop){(void)i;(void)stop;return [app[@"id"] isEqual:bid];}];
 if(row!=NSNotFound){NSIndexPath *path=[NSIndexPath indexPathForRow:(NSInteger)row inSection:[self listSection]];MBXPrismCell *cell=(MBXPrismCell *)[self.tableView cellForRowAtIndexPath:path];if(cell){cell.mybDetailLabel.text=toggle.on?@"Pauses blocking while open":@"Blocking stays on";if(!cell.mybAppIcon){cell.mybIconView.image=[UIImage systemImageNamed:toggle.on?@"bolt.fill":@"app"];cell.tone=toggle.on?MBXToneAmber:MBXToneSlate;}}}
}
@end

// App Pause › Activity: only what it did for the person. Paused blocking, resumed blocking, and the times it couldn’t.
@interface MBXAppSwitchActivityController : MBXMenuBase
@property(nonatomic,strong) NSArray<NSDictionary *> *events;
@end
@implementation MBXAppSwitchActivityController
- (NSString *)heroTitle{return @"App Activity";}
- (NSString *)heroDetail{return @"When blocking was paused and resumed for the whole phone because of a selected app.";}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (void)rebuildMenu{self.title=@"App Activity";self.events=MBXAppSwitchEvents(MBXAppSwitchFile());[self.tableView reloadData];}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{return 1;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return self.events.count?self.events.count+1:1;}
- (NSString *)sectionHeaderTitle:(NSInteger)s{return @"RECENT";}
- (NSString *)sectionFooterTitle:(NSInteger)s{return @"Shows the last 40 times blocking was paused. Clearing it does not change your selected apps.";}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 MBXPrismCell *cell=[MBXPrismCell cellForTable:t];
 if(!self.events.count){cell.mybTitleLabel.text=@"Nothing yet";cell.mybDetailLabel.text=@"Open an app you selected and its pauses will appear here.";cell.mybIconView.image=[UIImage systemImageNamed:@"bolt.slash"];cell.tone=MBXToneSlate;cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];return cell;}
 if(p.row==(NSInteger)self.events.count){cell.mybTitleLabel.text=@"Clear Activity";cell.mybDetailLabel.text=@"Removes this list only. Your selected apps stay.";cell.mybIconView.image=[UIImage systemImageNamed:@"trash"];cell.tone=MBXToneRose;[cell refreshContent];return cell;}
 NSDictionary *e=self.events[p.row];NSString *kind=e[@"kind"];BOOL bad=[kind isEqual:@"failed"]||[kind isEqual:@"resume-failed"];
 NSString *name=[e[@"name"] length]?e[@"name"]:e[@"app"];NSRelativeDateTimeFormatter *f=[NSRelativeDateTimeFormatter new];f.unitsStyle=NSRelativeDateTimeFormatterUnitsStyleShort;
 cell.mybTitleLabel.text=MBXAppSwitchTitle(kind);cell.mybTitleLabel.numberOfLines=2;
 cell.mybDetailLabel.text=[NSString stringWithFormat:@"%@ · %@",name,[f localizedStringForDate:[NSDate dateWithTimeIntervalSince1970:[e[@"time"] doubleValue]] relativeToDate:NSDate.date]];
 cell.mybIconView.image=[UIImage systemImageNamed:bad?@"exclamationmark.triangle.fill":[kind isEqual:@"paused"]?@"pause.circle.fill":@"play.circle.fill"];cell.tone=bad?MBXToneRose:[kind isEqual:@"paused"]?MBXToneAmber:MBXToneGreen;cell.selectionStyle=UITableViewCellSelectionStyleNone;
 [cell refreshContent];return cell;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];
 if(self.events.count&&p.row==(NSInteger)self.events.count)MBXConfirmDestructive(self,@"Clear activity?",@"This removes the list only. The apps you selected stay as they are.",@"Clear Activity",^{MBXAppSwitchClear(MBXAppSwitchFile());[self rebuildMenu];});
}
@end

// Ad Network Blocking (advanced): the apps whose Google Mobile Ads, Meta Audience Network, Vungle/Liftoff, Unity Ads, Mintegral and LevelPlay loads are answered "no ad". Default: none.
// Same app list as App Control; a separate switch per app in the In-App Ad Blocking preferences ("ads-sdk-<bundle id>"). The app reads
// its switch when it starts, so it must be reopened. Not covered and not confirmed on a device: see Shared/MBXAdSDK.h.
#import "../Shared/MBXAdSDK.h"
#import "../Shared/MBXInAppAds.h"
#import <sys/stat.h>
#import <roothide.h>
#import "../Shared/MBXAdsFilter.h"
#import "../Shared/MBXAdsReport.h"
#import "../Shared/MBXAdSDKStatus.h"
#import "../Shared/MBXVersion.h"
@interface MBXAdSDKController : MBXAppControlController
@property(nonatomic,strong) NSDictionary *seen; // apps whose copy of the library has reported in (from MYbloXX\u00ae One.\u2019s service); nil when unreachable
@end
@implementation MBXAdSDKController
- (NSString *)file{return MBXMobileFile(MBX_ADS_PREFS_PATH);}
- (BOOL)showsInfoRow{return NO;}
- (BOOL)hidesApp:(NSDictionary *)app{return MBXAdSDKHasOwnModule(app[@"id"]);}   // apps with their own In-App Ad Blocking switch are managed there
- (NSString *)heroEyebrow{return @"In-App Ad Blocking";}
- (NSString *)heroTitle{return @"Ad Network Blocking";}
- (NSString *)heroDetail{return @"Blocks ads from the big ad networks inside your apps. New apps are added automatically.";}
- (void)rebuildMenu{self.title=@"Ad Network Blocking";self.prefs=[[NSDictionary dictionaryWithContentsOfFile:self.file] mutableCopy]?:[NSMutableDictionary dictionary];[self.tableView reloadData];[self loadSeen];}
// Which apps' copies of the library have reported in. Only the library itself, running in the app, can prove it loaded.
- (void)loadSeen{
 __weak typeof(self) weak=self;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
  NSData *d=MBXLoopbackGET(MBX_BRIDGE_PORT,@"/mybloxx-ads-sdk-read");id j=d?[NSJSONSerialization JSONObjectWithData:d options:0 error:NULL]:nil;
  NSDictionary *apps=[j isKindOfClass:NSDictionary.class]&&[j[@"ok"] boolValue]&&[j[@"apps"] isKindOfClass:NSDictionary.class]?j[@"apps"]:nil;
  dispatch_async(dispatch_get_main_queue(),^{typeof(self) strong=weak;if(!strong)return;if(![strong.seen isEqual:apps]){strong.seen=apps;[strong.tableView reloadData];}});
 });
}
- (NSString *)sectionFooterTitle:(NSInteger)section{(void)section;return @"Every app is on automatically, including apps you install later. Close and reopen an app after changing its switch. If an app misbehaves, switch it off here.";}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path{
 UITableViewCell *base=[super tableView:table cellForRowAtIndexPath:path];
 if(self.showsPlaceholder||![base isKindOfClass:MBXPrismCell.class])return base;
 MBXPrismCell *cell=(MBXPrismCell *)base;NSDictionary *app=self.filtered[path.row];NSString *bid=app[@"id"];
 BOOL on=MBXAdSDKSelected(self.prefs,bid);
 // "Active" only once the library itself has reported from inside the app; a saved switch and a written filter are not proof it loaded.
 NSDictionary *seenApp=self.seen[bid];MBXSDKState state=MBXAdSDKStatus(on,MBXAdSDKChangedAt(self.prefs,bid),seenApp,self.seen!=nil,@MBX_COMPONENT_VERSION);
 BOOL active=state==MBXSDKBlocking||state==MBXSDKHooksInstalled||state==MBXSDKLoadedNoSDK;
 cell.mybDetailLabel.text=MBXAdSDKStatusText(state,seenApp);
 cell.mybIconView.image=[UIImage systemImageNamed:state==MBXSDKBlocking?@"nosign":(on?(active?@"checkmark.circle":@"hourglass"):@"app")];cell.tone=state==MBXSDKBlocking?MBXToneGreen:MBXToneSlate;
 MBXPrismSwitch *toggle=[MBXPrismSwitch new];toggle.key=bid;toggle.on=on;toggle.onTintColor=MBXAccent();[toggle addTarget:self action:@selector(changeApp:) forControlEvents:UIControlEventValueChanged];
 toggle.accessibilityLabel=[NSString stringWithFormat:@"Block ad SDK loads in %@",app[@"name"]];cell.mybAccessoryView=toggle;[cell refreshContent];return cell;
}
- (void)changeApp:(MBXPrismSwitch *)toggle{
 NSString *bid=toggle.key;if(!bid.length||!MBXAdSDKSelected(@{[MBX_ADSDK_PREFIX stringByAppendingString:bid]:@YES},bid)){[toggle setOn:NO animated:YES];return;} // system apps are never selectable
 NSMutableDictionary *current=[[NSDictionary dictionaryWithContentsOfFile:self.file] mutableCopy]?:[NSMutableDictionary dictionary];
 current[[MBX_ADSDK_PREFIX stringByAppendingString:bid]]=@(toggle.on);
 current[[MBX_ADSDK_CHANGED_PREFIX stringByAppendingString:bid]]=@(NSDate.date.timeIntervalSince1970); // reports from before this moment describe an older choice
 NSDictionary *previous=[NSDictionary dictionaryWithContentsOfFile:self.file];
 if(![current writeToFile:self.file atomically:YES]){[toggle setOn:!toggle.on animated:YES];MBXMessage(self,@"Couldn’t Save",@"Your previous choice is unchanged.");return;}
 self.prefs=current;[self.tableView reloadData];
 // The loader reads its list of apps when an app starts: ask the helper to write exactly the catalogue plus the selected apps. Only after the helper
 // has written and read that list back is the choice kept; otherwise the previous choice is restored.
 BOOL wanted=toggle.on;
 [self silentHelper:@[@"adsfilter"] completion:^(int rc){
  if(rc==0)return;
  NSMutableDictionary *back=[previous mutableCopy]?:[NSMutableDictionary dictionary];[back writeToFile:self.file atomically:YES];self.prefs=back;[self.tableView reloadData];
  MBXMessage(self,@"Couldn’t Apply the Change",[NSString stringWithFormat:@"The app list could not be updated (error %d), so your last choice was kept. %@Tap Repair and try again.",rc,wanted?@"":@""]);
 }];
}
@end
