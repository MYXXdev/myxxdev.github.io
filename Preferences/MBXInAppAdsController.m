#import "MBXMenuBase.h"
#import "MBXDesign.h"
#import "../Shared/MBXVersion.h"
#import "../Shared/MBXInAppAds.h"
#import "../Shared/MBXAdsReport.h"
#import <objc/message.h>
#import <notify.h>
// In-App Ad Blocking. One switch per supported app that is installed. On by default; a switch changes only that app’s
// module, and the app reads it when it starts, so the app must be reopened. This list is deliberately plain (icon, name,
// switch). Nothing here claims an app is protected; observations live in Status > In-App Ad Blocking. A material failure
// (the module loaded but found none of its hook points in the installed version) is the only thing shown on a row.
@interface MBXInAppAdsController : MBXMenuBase
@property(nonatomic,strong) NSMutableDictionary *prefs;
@property(nonatomic,strong) NSArray<NSDictionary *> *apps; // catalogue entries plus installed version and icon
@property(nonatomic,strong) NSDictionary *status; // module -> record from MYbloXX’s local service; nil when it could not be reached
@property(nonatomic,assign) BOOL loading;
@property(nonatomic,assign) NSUInteger generation;
@end
static NSString *MBXAdsInstalledVersion(NSString *bundle,NSString **name){
 Class cls=NSClassFromString(@"LSApplicationProxy");SEL sel=NSSelectorFromString(@"applicationProxyForIdentifier:");
 id proxy=[cls respondsToSelector:sel]?((id(*)(id,SEL,id))objc_msgSend)(cls,sel,bundle):nil;if(!proxy)return nil;
 NSString *version=[proxy respondsToSelector:NSSelectorFromString(@"shortVersionString")]?[proxy valueForKey:@"shortVersionString"]:nil;
 if(![version isKindOfClass:NSString.class]||!version.length)return nil; // not installed
 NSString *label=[proxy respondsToSelector:NSSelectorFromString(@"localizedName")]?[proxy valueForKey:@"localizedName"]:nil;
 if(name&&[label isKindOfClass:NSString.class]&&label.length)*name=label;return version;
}
static UIImage *MBXAdsIcon(NSString *bundle){
 Class ui=UIImage.class;SEL sel=NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");if(![ui respondsToSelector:sel])return nil;
 CGFloat scale=UIScreen.mainScreen.scale;UIImage *raw=((UIImage *(*)(id,SEL,id,int,CGFloat))objc_msgSend)(ui,sel,bundle,2,scale);if(!raw)return nil;
 UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat preferredFormat];format.scale=scale;format.opaque=NO;
 return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(34,34) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context){(void)context;[raw drawInRect:CGRectMake(0,0,34,34)];}];
}
// The placeholder names every supported app from the catalogue, so it can never fall behind the list.
static NSString *MBXAdsSupportedNames(void){
 NSMutableArray *names=[NSMutableArray array];for(NSDictionary *entry in MBXAdsCatalogue())if(![entry[@"discoveryOnly"] boolValue])[names addObject:entry[@"name"]];
 if(names.count<2)return @"Install a supported app, then reopen this screen";
 NSString *last=names.lastObject;[names removeLastObject];
 return [NSString stringWithFormat:@"Install %@ or %@, then reopen this screen",[names componentsJoinedByString:@", "],last];
}
@implementation MBXInAppAdsController
- (NSString *)file{return MBXMobileFile(MBX_ADS_PREFS_PATH);}
- (NSString *)heroEyebrow{return nil;}
- (NSString *)heroTitle{return @"In-App Ad Blocking";}
- (NSString *)heroDetail{return @"Remove ads in supported apps.";}
- (void)rebuildMenu{self.title=@"In-App Ad Blocking";self.prefs=[[NSDictionary dictionaryWithContentsOfFile:self.file] mutableCopy]?:[NSMutableDictionary dictionary];[self.tableView reloadData];}
- (void)viewDidLoad{[super viewDidLoad];self.apps=@[];[self loadApps];}
// Installed apps and icons are looked up off the main thread; a stale result never replaces a newer one.
- (void)loadApps{
 self.loading=YES;NSUInteger generation=++self.generation;[self.tableView reloadData];__weak typeof(self) weak=self;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
  NSMutableArray *found=[NSMutableArray array];
  for(NSDictionary *entry in MBXAdsCatalogue())for(NSString *bundle in entry[@"bundles"]){
   if([entry[@"discoveryOnly"] boolValue])break; // discovery targets have no everyday switch
   NSString *name=nil;NSString *version=MBXAdsInstalledVersion(bundle,&name);if(!version)continue;
   NSMutableDictionary *row=[entry mutableCopy];row[@"installedBundle"]=bundle;row[@"version"]=version;row[@"label"]=name?:entry[@"name"];
   UIImage *icon=MBXAdsIcon(bundle);if(icon)row[@"icon"]=icon;[found addObject:row];break;
  }
  [found sortUsingComparator:^NSComparisonResult(NSDictionary *x,NSDictionary *y){return [x[@"label"] localizedCaseInsensitiveCompare:y[@"label"]];}];
  dispatch_async(dispatch_get_main_queue(),^{typeof(self) strong=weak;if(!strong||strong.generation!=generation)return;strong.apps=found;strong.loading=NO;[strong.tableView reloadData];});
 });
}
// What the module itself reported, read from MYbloXX’s local service off the main thread. "Loaded" and "hooks found" are
// observations that the module started and located its hook points; only "filtering" means an ad was actually handled.
- (void)refreshStatus{
 __weak typeof(self) weak=self;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
  NSData *data=MBXLoopbackGET(MBX_BRIDGE_PORT,@"/mybloxx-status");id json=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]:nil;
  NSDictionary *ads=[json isKindOfClass:NSDictionary.class]&&[json[@"inAppAds"] isKindOfClass:NSDictionary.class]?json[@"inAppAds"]:nil;
  dispatch_async(dispatch_get_main_queue(),^{typeof(self) strong=weak;if(!strong)return;strong.status=ads;[strong.tableView reloadData];});
 });
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self refreshStatus];}
- (BOOL)showsPlaceholder{return self.loading||!self.apps.count;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table{return 3;}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section{if(section>=1)return 1;return self.showsPlaceholder?1:(NSInteger)self.apps.count;}
- (NSString *)sectionHeaderTitle:(NSInteger)section{return section==2?@"REPORT":section==1?@"OTHER APPS":@"SUPPORTED APPS YOU HAVE INSTALLED";}
- (NSString *)sectionFooterTitle:(NSInteger)section{
 if(section==2)return @"What MYbloXX® One. saw in each app the last time it was opened.";
 if(section==1)return @"For apps not listed above.";
 return @"Close and reopen an app after changing its switch. Only ads are removed; playback, content and accounts are left alone.";
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path{
 MBXPrismCell *cell=[MBXPrismCell cellForTable:table];
 if(path.section==2){
  cell.mybTitleLabel.text=@"What Each App Reported";cell.mybDetailLabel.text=@"See what was filtered in each app";cell.mybIconView.image=[UIImage systemImageNamed:@"waveform.path.ecg"];cell.tone=MBXToneBlue;
  cell.mybAccessoryType=UITableViewCellAccessoryDisclosureIndicator;[cell refreshContent];return cell;
 }
 if(path.section==1){
  cell.mybTitleLabel.text=@"Ad Network Blocking";cell.mybDetailLabel.text=@"Choose other apps";cell.mybIconView.image=[UIImage systemImageNamed:@"slider.horizontal.3"];cell.tone=MBXToneSlate;
  cell.mybAccessoryType=UITableViewCellAccessoryDisclosureIndicator;[cell refreshContent];return cell;
 }
 if(self.showsPlaceholder){
  cell.mybTitleLabel.text=self.loading?@"Looking for supported apps...":@"No supported apps found";
  cell.mybDetailLabel.text=self.loading?@"Reading your installed apps":MBXAdsSupportedNames();
  cell.mybIconView.image=[UIImage systemImageNamed:self.loading?@"hourglass":@"magnifyingglass"];cell.tone=MBXToneSlate;cell.selectionStyle=UITableViewCellSelectionStyleNone;
 }else{
  NSDictionary *app=self.apps[path.row];NSString *module=app[@"module"];BOOL on=MBXAdsModuleEnabled(self.prefs,module);
  cell.mybTitleLabel.text=app[@"label"];cell.mybTitleLabel.numberOfLines=2;
  // Material failure only: enabled, the app ran the module, and none of its hook points exist in this app version.
  BOOL failed=on&&[self.status[module][@"state"] isEqual:@"no-hooks-found"];
  cell.mybDetailLabel.numberOfLines=0;cell.mybDetailLabel.text=failed?@"Doesn\u2019t work with this version of the app yet":nil;
  cell.mybIconView.image=[UIImage systemImageNamed:on?@"nosign":@"app"];cell.tone=on?MBXToneGreen:MBXToneSlate;
  if(app[@"icon"])cell.mybAppIcon=app[@"icon"];
  MBXPrismSwitch *toggle=[MBXPrismSwitch new];toggle.key=module;toggle.on=on;toggle.onTintColor=MBXAccent();[toggle addTarget:self action:@selector(changeModule:) forControlEvents:UIControlEventValueChanged];
  toggle.accessibilityLabel=[NSString stringWithFormat:@"Block ads in %@",app[@"label"]];cell.mybAccessoryView=toggle;
 }
 [cell refreshContent];return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path{
 [table deselectRowAtIndexPath:path animated:YES];
 if(path.section==2){Class page=NSClassFromString(@"MBXInAppAdsStatusController");UIViewController *next=page?[page new]:nil;if(next&&self.navigationController)[self.navigationController pushViewController:next animated:YES];return;}
 if(path.section==1){Class page=NSClassFromString(@"MBXAdSDKController");UIViewController *next=page?[page new]:nil;if(next&&self.navigationController)[self.navigationController pushViewController:next animated:YES];}
}
- (void)changeModule:(MBXPrismSwitch *)toggle{
 NSString *module=toggle.key;if(!module.length||!MBXAdsEntry(module))return;
 NSMutableDictionary *current=[[NSDictionary dictionaryWithContentsOfFile:self.file] mutableCopy]?:[NSMutableDictionary dictionary];
 current[MBXAdsKey(module)]=@(toggle.on);
 if(![current writeToFile:self.file atomically:YES]){[toggle setOn:!toggle.on animated:YES];MBXMessage(self,@"Couldn’t Save",@"Your previous choice is unchanged.");return;}
 self.prefs=current;
 [self silentHelper:@[@"adsfilter"] completion:^(int rc){(void)rc;}];   // the list of apps that load ad blocking follows this switch
 NSUInteger row=[self.apps indexOfObjectPassingTest:^BOOL(NSDictionary *a,NSUInteger i,BOOL *stop){(void)i;(void)stop;return [a[@"module"] isEqual:module];}];
 if(row!=NSNotFound){MBXPrismCell *cell=(MBXPrismCell *)[self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:(NSInteger)row inSection:0]];if([cell isKindOfClass:MBXPrismCell.class]){cell.tone=toggle.on?MBXToneGreen:MBXToneSlate;cell.mybIconView.image=[UIImage systemImageNamed:toggle.on?@"nosign":@"app"];[cell refreshContent];}}
}
@end

// ---- Status > In-App Ad Blocking: what each module reported ----------------------------------------------------------
// Observations only. Nothing here is a Protected/Working badge: "hooks found" means the module started and located its
// hook points; "ad items filtered" counts items it classified as ads. Neither proves every ad is blocked.
@interface MBXInAppAdsStatusController : MBXMenuBase
@property(nonatomic,strong) NSDictionary *status;
@property(nonatomic,assign) BOOL unreachable;
@property(nonatomic,strong) NSDictionary *prefs;
@end
@implementation MBXInAppAdsStatusController
static NSString *MBXAdsTime(NSNumber *seconds){
 if(!seconds)return nil;static NSDateFormatter *f;static dispatch_once_t once;dispatch_once(&once,^{f=[NSDateFormatter new];f.dateStyle=NSDateFormatterMediumStyle;f.timeStyle=NSDateFormatterMediumStyle;});
 return [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:seconds.doubleValue]];
}
static NSString *MBXAdsStateText(NSDictionary *r,BOOL on){
 NSString *state=r[@"state"]?:@"not-observed";
 if([state isEqual:@"not-observed"])return on?@"Not opened yet":@"Off";
 if([state isEqual:@"loaded"])return @"Loaded";
 if([state isEqual:@"no-hooks-found"])return @"Not working with this app version";
 if([state isEqual:@"hooks-found"])return @"Ready, no ad seen yet";
 return @"Filtering";
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self refresh];}
- (void)refresh{
 __weak typeof(self) weak=self;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
  NSData *data=MBXLoopbackGET(MBX_BRIDGE_PORT,@"/mybloxx-status");id json=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]:nil;
  NSDictionary *ads=[json isKindOfClass:NSDictionary.class]&&[json[@"inAppAds"] isKindOfClass:NSDictionary.class]?json[@"inAppAds"]:nil;
  dispatch_async(dispatch_get_main_queue(),^{typeof(self) strong=weak;if(!strong)return;strong.status=ads;strong.unreachable=ads==nil;[strong rebuildMenu];});
 });
}
- (void)rebuildMenu{
 self.title=@"What Each App Reported";
 self.prefs=[NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(MBX_ADS_PREFS_PATH)]?:@{};
 NSMutableArray *sections=[NSMutableArray array];
 if(self.unreachable)[sections addObject:@{@"title":@"STATUS SERVICE",@"rows":@[@{@"title":@"Not reachable",@"value":@"Retry",@"icon":@"exclamationmark.triangle",@"action":@"refresh"}]}];
 for(NSDictionary *entry in MBXAdsCatalogue()){
  if([entry[@"discoveryOnly"] boolValue])continue;
  NSString *module=entry[@"module"];NSDictionary *r=self.status[module];BOOL on=MBXAdsModuleEnabled(self.prefs,module);
  NSMutableArray *rows=[NSMutableArray array];
  [rows addObject:@{@"title":@"Status",@"value":MBXAdsStateText(r,on),@"icon":@"waveform.path.ecg"}];
  if(r[@"loadedAt"]){
   NSDictionary *cats=r[@"categories"];NSMutableArray *bits=[NSMutableArray array];for(NSString *k in [cats.allKeys sortedArrayUsingSelector:@selector(compare:)])[bits addObject:[NSString stringWithFormat:@"%@ %@",k,cats[k]]];
   [rows addObject:@{@"title":@"Ad items filtered",@"value":[NSString stringWithFormat:@"%@%@",r[@"decisions"]?:@0,bits.count?[@" (" stringByAppendingFormat:@"%@)",[bits componentsJoinedByString:@", "]]:@""],@"icon":@"nosign"}];
   if([r[@"passedThrough"] longLongValue]>0)[rows addObject:@{@"title":@"Passed through (too large)",@"value":[r[@"passedThrough"] stringValue],@"icon":@"arrow.right"}];
   NSString *last=MBXAdsTime(r[@"lastDecisionAt"]);
   if(last)[rows addObject:@{@"title":@"Last ad item filtered",@"value":last,@"icon":@"clock"}];
   if([r[@"state"] isEqual:@"no-hooks-found"])[rows addObject:@{@"title":@"Problem",@"value":@"Ad blocking doesn\u2019t work with this version of the app yet",@"icon":@"exclamationmark.triangle"}];
  }
  [sections addObject:@{@"title":[entry[@"name"] uppercaseString],@"rows":rows}];
 }
 if(sections.count){NSMutableDictionary *last=[sections.lastObject mutableCopy];last[@"footer"]=@"Counts show what was removed the last time each app was opened. They do not mean every ad is blocked.";sections[sections.count-1]=last;}
 self.menuSections=sections;[self.tableView reloadData];
}
@end
