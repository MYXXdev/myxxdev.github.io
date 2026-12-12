#import "MYBMenuBase.h"
#import "MYBDesign.h"
#import "MYBTips.h"
#import <objc/message.h>
#import <notify.h>
#import <dlfcn.h>
#import "../Shared/MYBConnectivity.h"
#import "../Shared/MYBNetOff.h"
#import "../Shared/MYBBiometry.h"
#import "../Shared/MYBAppLockState.h"
#import "../Shared/MYBAccelerationPolicy.h"
// App Lock & Previews (and the app picker it shares with Notification Privacy). Every switch starts OFF and no app is selected until the person chooses one.
// Settings, phone and emergency interfaces, system services and the recovery apps are never listed (MYBLockEligible).
static NSString *LockFile(void){return MYBMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.applock.plist");}
static NSDictionary *LockConfig(void){return [NSDictionary dictionaryWithContentsOfFile:LockFile()]?:@{};}
static BOOL LockSave(NSDictionary *config){BOOL ok=[config writeToFile:LockFile() atomically:YES];if(ok)notify_post("one.myxxdev.mybloxx.applock.changed");return ok;}
static NSString *NotifFile(void){return MYBMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.notifprivacy.plist");}
static NSCache<NSString *,UIImage *> *LockIcons(void){static NSCache *c;static dispatch_once_t once;dispatch_once(&once,^{c=[NSCache new];c.countLimit=160;});return c;}
static UIImage *LockIcon(NSString *bundle){
 UIImage *hit=[LockIcons() objectForKey:bundle];if(hit)return hit;
 SEL sel=NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");if(![UIImage.class respondsToSelector:sel])return nil;
 CGFloat scale=UIScreen.mainScreen.scale;UIImage *raw=((UIImage *(*)(id,SEL,id,int,CGFloat))objc_msgSend)(UIImage.class,sel,bundle,2,scale);if(!raw)return nil;
 UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat preferredFormat];format.scale=scale;format.opaque=NO;
 UIImage *icon=[[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(34,34) format:format] imageWithActions:^(UIGraphicsImageRendererContext *c){(void)c;[raw drawInRect:CGRectMake(0,0,34,34)];}];
 if(icon)[LockIcons() setObject:icon forKey:bundle];return icon;
}
// Installed apps the person can see (User and visible System apps), minus everything that can never be selected.
NSArray<NSDictionary *> *MYBSelectableApps(void){
 NSMutableArray *apps=[NSMutableArray array];Class cls=NSClassFromString(@"LSApplicationWorkspace");
 id workspace=[cls respondsToSelector:NSSelectorFromString(@"defaultWorkspace")]?((id(*)(id,SEL))objc_msgSend)(cls,NSSelectorFromString(@"defaultWorkspace")):nil;SEL all=NSSelectorFromString(@"allApplications");
 if([workspace respondsToSelector:all])for(id app in ((id(*)(id,SEL))objc_msgSend)(workspace,all)){
  NSString *type=[app valueForKey:@"applicationType"],*bid=[app valueForKey:@"applicationIdentifier"],*name=[app valueForKey:@"localizedName"];
  if(!bid.length||!MYBLockEligible(bid))continue;
  BOOL user=[type isEqual:@"User"],system=[type isEqual:@"System"];if(!user&&!system)continue;
  if(system){id tags=[app respondsToSelector:NSSelectorFromString(@"appTags")]?[app valueForKey:@"appTags"]:nil;if([tags isKindOfClass:NSArray.class]&&([tags containsObject:@"hidden"]||[tags containsObject:@"Hidden"]))continue;if(!LockIcon(bid))continue;}
  [apps addObject:@{@"id":bid,@"name":name.length?name:bid}];
 }
 return [apps sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];}];
}

// ---- app picker (Locked Apps / App Switcher Previews) -----------------------------------------------------------------------------------
@interface MYBLockAppPicker:MYBMenuBase<UISearchResultsUpdating>
@property(nonatomic,copy) NSString *listKey,*pageTitle,*pageDetail,*onDetail,*offDetail,*configPath;   // configPath nil = the App Lock file
@property(nonatomic,strong) NSArray<NSDictionary *> *apps,*filtered;
@property(nonatomic,strong) UISearchController *search;
@property(nonatomic,assign) BOOL loading;
@end
@implementation MYBLockAppPicker
- (NSString *)heroTitle{return self.pageTitle;}
- (NSString *)heroDetail{return self.pageDetail;}
- (void)viewDidLoad{
 [super viewDidLoad];self.apps=@[];self.filtered=@[];
 self.search=[[UISearchController alloc] initWithSearchResultsController:nil];self.search.searchResultsUpdater=self;self.search.obscuresBackgroundDuringPresentation=NO;self.search.searchBar.placeholder=@"Find an app";
 self.navigationItem.searchController=self.search;self.navigationItem.hidesSearchBarWhenScrolling=NO;self.definesPresentationContext=YES;
 self.loading=YES;__weak typeof(self) weak=self;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{NSArray *apps=MYBSelectableApps();dispatch_async(dispatch_get_main_queue(),^{typeof(self) me=weak;if(!me)return;me.apps=apps;me.loading=NO;[me applyFilter];});});
}
- (void)rebuildMenu{self.title=self.pageTitle;[self.tableView reloadData];}
- (void)updateSearchResultsForSearchController:(UISearchController *)search{(void)search;[self applyFilter];}
- (void)applyFilter{
 NSString *q=[self.search.searchBar.text?:@"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 self.filtered=q.length?[self.apps filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *a,NSDictionary *b){(void)b;return [a[@"name"] localizedCaseInsensitiveContainsString:q];}]]:self.apps;
 [self silentHelper:@[@"adsfilter"] completion:^(int rc){if(rc)MYBMessage(self,@"Saved, Not Applied",[NSString stringWithFormat:@"Your choice is saved, but MYbloXX® One. could not update which apps load App Lock (error %d). Use Repair MYbloXX® One. and try again.",rc]);}];
 [self.tableView reloadData];
}
- (BOOL)placeholder{return self.loading||!self.filtered.count;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{(void)t;return 1;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{(void)t;(void)s;return self.placeholder?1:(NSInteger)self.filtered.count;}
- (NSString *)sectionHeaderTitle:(NSInteger)s{(void)s;return @"YOUR APPS";}
- (NSString *)sectionFooterTitle:(NSInteger)s{(void)s;return @"Settings, phone and emergency screens, system services and recovery apps are never listed. A change applies the next time the app opens.";}
- (NSDictionary *)config{return self.configPath?([NSDictionary dictionaryWithContentsOfFile:self.configPath]?:@{}):LockConfig();}
- (NSArray *)selected{NSArray *list=self.config[self.listKey];return [list isKindOfClass:NSArray.class]?list:@[];}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 MYBPrismCell *cell=[MYBPrismCell cellForTable:t];
 if(self.placeholder){cell.mybTitleLabel.text=self.loading?@"Loading apps...":(self.search.searchBar.text.length?@"No matching apps":@"No apps found");cell.mybDetailLabel.text=self.loading?@"Reading your installed apps":@"";cell.mybIconView.image=[UIImage systemImageNamed:@"magnifyingglass"];cell.tone=MYBToneSlate;cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];return cell;}
 NSDictionary *app=self.filtered[p.row];NSString *bid=app[@"id"];BOOL on=[self.selected containsObject:bid];
 cell.mybTitleLabel.text=app[@"name"];cell.mybTitleLabel.numberOfLines=2;cell.mybDetailLabel.text=on?self.onDetail:self.offDetail;cell.mybIconView.image=[UIImage systemImageNamed:on?@"lock.fill":@"app"];cell.tone=on?MYBToneViolet:MYBToneSlate;
 UIImage *icon=LockIcon(bid);if(icon)cell.mybAppIcon=icon;
 MYBPrismSwitch *toggle=[MYBPrismSwitch new];toggle.key=bid;toggle.on=on;toggle.onTintColor=MYBAccent();[toggle addTarget:self action:@selector(changed:) forControlEvents:UIControlEventValueChanged];cell.mybAccessoryView=toggle;cell.selectionStyle=UITableViewCellSelectionStyleNone;
 [cell refreshContent];return cell;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{[t deselectRowAtIndexPath:p animated:YES];}
- (void)changed:(MYBPrismSwitch *)toggle{
 NSString *bid=toggle.key;if(!bid.length||!MYBLockEligible(bid))return;
 NSMutableDictionary *config=[self.config mutableCopy];NSMutableArray *list=[self.selected mutableCopy];
 if(toggle.on){if(![list containsObject:bid])[list addObject:bid];}else [list removeObject:bid];config[self.listKey]=list;
 if(!(self.configPath?[config writeToFile:self.configPath atomically:YES]:LockSave(config))){[toggle setOn:!toggle.on animated:YES];MYBMessage(self,@"Couldn’t Save",@"Your previous choices are unchanged.");return;}
 [self.tableView reloadData];
}
@end

// ---- App Network Choices (Network Settings > App Network Choices) ---------------------------------------------------------------------
// The same choice as iPhone Settings > Cellular > each app: Off, Wi-Fi only, or Wi-Fi & Data. Wi-Fi only and Wi-Fi & Data are read and written through iOS's own telephony service
// (CoreTelephonyClient getLocalPolicies / setLocalPolicies), exactly the calls the stock Cellular screen makes, so the iPhone does the restricting. Every change
// is read back from iOS; a choice is only shown as changed once iOS reports it.
static NSString *MYBNetDiag=@"";   // what the last lookup saw, shown on screen when the list is empty so a failure is never a mystery
static id MYBTelephony(void){
 static id client;static dispatch_once_t once;
 dispatch_once(&once,^{
  void *handle=dlopen("/System/Library/Frameworks/CoreTelephony.framework/CoreTelephony",RTLD_LAZY);
  Class cls=NSClassFromString(@"CoreTelephonyClient");SEL make=NSSelectorFromString(@"initWithQueue:");
  if(cls&&[cls instancesRespondToSelector:make])client=((id(*)(id,SEL,id))objc_msgSend)([cls alloc],make,dispatch_get_main_queue());
  else if(cls)client=[cls new];
  MYBNetDiag=[NSString stringWithFormat:@"framework %@, client class %@, client %@",handle?@"loaded":@"missing",cls?@"found":@"missing",client?@"created":@"nil"];
 });
 return client;
}
static NSArray *MYBPolicyItems(id wrapper){
 id list=wrapper;
 if([wrapper respondsToSelector:NSSelectorFromString(@"policies")])list=[wrapper valueForKey:@"policies"];
 if([list isKindOfClass:NSDictionary.class])return [list allValues];
 if([list isKindOfClass:NSSet.class])return [list allObjects];
 if([list isKindOfClass:NSArray.class])return list;
 return list?@[list]:@[];
}
// bundle id -> @{@"policy":object, @"choice":0 Off / 1 Wi-Fi / 2 Wi-Fi & Cellular, @"locked":managed or restricted}
static NSDictionary<NSString *,NSDictionary *> *MYBNetworkPoliciesOne(NSSet<NSString *> *ids){
 id client=MYBTelephony();SEL get=NSSelectorFromString(@"getLocalPolicies:error:");
 if(!client||![client respondsToSelector:get]||!ids.count){MYBNetDiag=[NSString stringWithFormat:@"%@; getLocalPolicies %@",MYBNetDiag,client?@"missing":@"not tried"];return @{};}
 NSError *__autoreleasing error=nil;
 id wrapper=((id(*)(id,SEL,id,NSError *__autoreleasing *))objc_msgSend)(client,get,ids,&error);
 NSArray *items=MYBPolicyItems(wrapper);
 NSMutableDictionary *out=[NSMutableDictionary dictionary];
 NSRegularExpression *rx=[NSRegularExpression regularExpressionWithPattern:@"Data Usage Policy:\\s*(\\S+)\\s+cellular\\((\\w+)\\)\\s+wifi\\((\\w+)\\)(?:\\s+isManaged\\((\\w+)\\))?(?:\\s+isRestricted\\((\\w+)\\))?" options:0 error:nil];
 NSString *sample=nil;
 for(id policy in items){
  NSString *text=[policy description];if(!sample)sample=text;
  NSTextCheckingResult *m=[rx firstMatchInString:text options:0 range:NSMakeRange(0,text.length)];if(!m)continue;
  NSString *bid=[text substringWithRange:[m rangeAtIndex:1]];if(![ids containsObject:bid])continue;
  BOOL cell=[[text substringWithRange:[m rangeAtIndex:2]] isEqual:@"Allowed"],wifi=[[text substringWithRange:[m rangeAtIndex:3]] isEqual:@"Allowed"];
  BOOL managed=[m rangeAtIndex:4].location!=NSNotFound&&[[text substringWithRange:[m rangeAtIndex:4]] isEqual:@"YES"];
  BOOL restricted=[m rangeAtIndex:5].location!=NSNotFound&&[[text substringWithRange:[m rangeAtIndex:5]] isEqual:@"YES"];
  out[bid]=@{@"policy":policy,@"choice":@(cell?2:(wifi?1:0)),@"locked":@(managed||restricted)};
 }
 if(!out.count)MYBNetDiag=[NSString stringWithFormat:@"asked for %lu app(s); iOS answered %@, %lu item(s), error %@, first item: %@",(unsigned long)ids.count,wrapper?NSStringFromClass([wrapper class]):@"nothing",(unsigned long)items.count,error.localizedDescription?:@"none",sample.length>110?[sample substringToIndex:110]:(sample?:@"none")];
 return out;
}
// iOS answers "Policy not found" for the whole request if any one app in it has no policy, so (like the stock Cellular screen) ask for one app at a time and keep the ones that answer.
// iOS takes "Disable Internet" exactly as the stock screen sends it (cellular and Wi-Fi both Denied) but keeps only the cellular half, so the apps that are
// Off are kept in one list (Shared/MYBNetOff.h) that this panel writes and Net Guard (the background service) enforces for the whole phone.
static NSSet<NSString *> *MYBOffApps(void){return [NSSet setWithArray:MYBNetOffRead()];}
static void MYBSetOff(NSString *bid,BOOL off){if(MYBNetOffSet(bid,off))notify_post(MYB_NETOFF_NOTIFY);}
static NSDictionary<NSString *,NSDictionary *> *MYBNetworkPolicies(NSSet<NSString *> *ids){
 NSMutableDictionary *all=[NSMutableDictionary dictionary];NSString *lastDiag=@"";NSSet *off=MYBOffApps();
 for(NSString *bid in ids){
  NSDictionary *one=MYBNetworkPoliciesOne([NSSet setWithObject:bid]);
  if(one.count){
   NSInteger choice=[one[bid][@"choice"] integerValue];
   if(choice==1&&[off containsObject:bid]){NSMutableDictionary *m=[one[bid] mutableCopy];m[@"choice"]=@0;one=@{bid:m};}
   else if(choice==2&&[off containsObject:bid])MYBSetOff(bid,NO);
   [all addEntriesFromDictionary:one];
  }else lastDiag=MYBNetDiag;
 }
 if(!all.count)MYBNetDiag=lastDiag; else MYBNetDiag=@"";
 return all;
}
// One attempt: set the listed keys on the app's current policy (in that order), hand it to iOS, then read it back. detail says what iOS answered.
// Settings keeps its own object in front of CoreTelephony (PSAppDataUsagePolicyCache) and the stock screen always goes through it, so it can do more than the bare call.
static id MYBStockCache(void){
 Class cls=NSClassFromString(@"PSAppDataUsagePolicyCache");if(!cls)return nil;
 for(NSString *name in @[@"sharedInstance",@"sharedCache",@"sharedPolicyCache",@"defaultCache",@"shared"]){SEL sel=NSSelectorFromString(name);if([cls respondsToSelector:sel]){id cache=((id(*)(id,SEL))objc_msgSend)(cls,sel);if(cache)return cache;}}
 return nil;
}
static void MYBPolicyAttempt(NSString *bid,NSInteger choice,NSArray<NSString *> *keys,BOOL viaCache,void(^done)(BOOL ok,NSString *detail)){
 id client=MYBTelephony();SEL set=NSSelectorFromString(@"setLocalPolicies:completion:");
 NSDictionary *now=MYBNetworkPolicies([NSSet setWithObject:bid])[bid];id policy=now[@"policy"];
 id cache=viaCache?MYBStockCache():nil;SEL cacheSet=NSSelectorFromString(@"setPolicies:completion:");
 if(viaCache&&(!cache||![cache respondsToSelector:cacheSet])){done(NO,@"Settings' own policy cache is not available");return;}
 if(!client||!policy||![client respondsToSelector:set]){done(NO,@"iOS has no choice stored for this app");return;}
 if([now[@"locked"] boolValue]){done(NO,@"managed by your organization");return;}
 @try{for(NSString *key in keys)[policy setValue:@([key isEqual:@"wifi"]?choice>=1:choice>=2) forKey:key];}@catch(NSException *e){done(NO,e.reason?:@"could not set the value");return;}
 NSString *sent=[[policy description] stringByReplacingOccurrencesOfString:@"Data Usage Policy: " withString:@""];
 void (^completion)(id)=^(id error){
  // iOS applies a change a moment after it accepts it, so the read-back is retried a few times before it counts as refused.
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
   NSInteger got=-1;BOOL ok=NO;
   if(choice==0&&!error){ok=YES;}   // iOS accepted exactly what the stock screen sends; it cannot report Off back (see MYBOffApps)
   for(int tries=0;tries<4&&!error&&!ok;tries++){
    [NSThread sleepForTimeInterval:tries==0?0.3:(tries==1?0.9:1.6)];
    NSDictionary *after=MYBNetworkPolicies([NSSet setWithObject:bid])[bid];got=after?[after[@"choice"] integerValue]:-1;
    if(got==choice){ok=YES;break;}
   }
   NSString *detail=ok?@"":[NSString stringWithFormat:@"iOS %@; it now reports %@. We sent: %@",error?[NSString stringWithFormat:@"answered “%@”",[error respondsToSelector:@selector(localizedDescription)]?[error localizedDescription]:[error description]]:@"accepted it",got==0?@"Off":got==1?@"Wi-Fi only":got==2?@"Wi-Fi & Data":@"nothing",sent];
   dispatch_async(dispatch_get_main_queue(),^{done(ok,detail);});
  });
 };
 if(cache)((void(*)(id,SEL,id,id))objc_msgSend)(cache,cacheSet,policy,completion);
 else ((void(*)(id,SEL,id,id))objc_msgSend)(client,set,[NSSet setWithObject:policy],completion);
}
// Plans run in order until one is confirmed by a read-back. Each step is {choice, keys}. Disable Internet is tried three ways, because iOS can refuse
// a policy for one app that it accepts for another: cellular first then Wi-Fi, Wi-Fi alone (what the stock screen does), and via Wi-Fi-only first.
static void MYBRunPlans(NSString *bid,NSInteger choice,NSArray<NSArray<NSDictionary *> *> *plans,NSUInteger planIndex,NSString *lastDetail,void(^done)(BOOL ok,NSString *detail));
static void MYBRunSteps(NSString *bid,NSInteger choice,NSArray<NSArray<NSDictionary *> *> *plans,NSUInteger planIndex,NSUInteger stepIndex,void(^done)(BOOL ok,NSString *detail)){
 NSArray *steps=plans[planIndex];
 if(stepIndex>=steps.count){done(YES,@"");return;}
 NSDictionary *step=steps[stepIndex];
 MYBPolicyAttempt(bid,[step[@"choice"] integerValue],step[@"keys"],[step[@"cache"] boolValue],^(BOOL ok,NSString *detail){
  if(ok)MYBRunSteps(bid,choice,plans,planIndex,stepIndex+1,done);
  else MYBRunPlans(bid,choice,plans,planIndex+1,detail,done);
 });
}
static void MYBRunPlans(NSString *bid,NSInteger choice,NSArray<NSArray<NSDictionary *> *> *plans,NSUInteger planIndex,NSString *lastDetail,void(^done)(BOOL ok,NSString *detail)){
 if(planIndex>=plans.count){done(NO,lastDetail);return;}
 MYBRunSteps(bid,choice,plans,planIndex,0,done);
}
static void MYBApplyNetworkChoice(NSString *bid,NSInteger choice,void(^done0)(BOOL ok,NSString *detail)){
 void(^done)(BOOL,NSString *)=^(BOOL ok,NSString *detail){if(ok)MYBSetOff(bid,choice==0);done0(ok,detail);};
 if(choice!=0)MYBSetOff(bid,NO);
 NSArray *plans;
 if(choice==0)plans=@[@[@{@"choice":@0,@"keys":@[@"cellular",@"wifi"],@"cache":@YES}],@[@{@"choice":@0,@"keys":@[@"cellular",@"wifi"]}],@[@{@"choice":@0,@"keys":@[@"wifi"]}],@[@{@"choice":@1,@"keys":@[@"wifi",@"cellular"]},@{@"choice":@0,@"keys":@[@"wifi"]}]];
 else plans=@[@[@{@"choice":@(choice),@"keys":@[@"wifi",@"cellular"]}]];
 MYBRunPlans(bid,choice,plans,0,@"",^(BOOL ok,NSString *detail){
  if(ok||choice!=0){done(ok,detail);return;}
  NSMutableArray *names=[NSMutableArray array];
  for(NSString *cn in @[@"PSAppDataUsagePolicyCache",@"CTDataUsagePolicies"]){unsigned int n=0;Method *m=class_copyMethodList(NSClassFromString(cn),&n);for(unsigned int i=0;i<n;i++){NSString *sel=NSStringFromSelector(method_getName(m[i]));if([sel hasPrefix:@"set"]&&![sel hasPrefix:@"setDe"])[names addObject:sel];}free(m);}
  done(NO,[detail stringByAppendingFormat:@" Setters: %@",[names componentsJoinedByString:@" "]]);
 });
}

@interface MYBAppNetworkController:MYBMenuBase<UISearchResultsUpdating>
@property(nonatomic,strong) NSArray<NSDictionary *> *apps,*filtered;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSNumber *> *choices;
@property(nonatomic,strong) NSMutableSet<NSString *> *lockedApps;
@property(nonatomic,strong) NSMutableDictionary *bypass; // speedyads.plist: enabled-<bundle id> = YES while blocking steps aside for that app
@property(nonatomic,strong) UISearchController *search;
@property(nonatomic,assign) BOOL loading,unavailable;
@end
@implementation MYBAppNetworkController
// App Controls: one list of apps. Under each app, what it may reach (Off, Wi-Fi only, Wi-Fi & Data, kept by Net Guard and iOS) and whether
// MYbloXX® One. website blocking steps aside while that app is open (Bypass Blocking, the FastTrax setting that used to be App Pause).
static NSString *BypassFile(void){return MYBMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.speedyads.plist");}
- (NSString *)heroTitle{return @"App Controls";}
- (NSString *)heroDetail{return @"For each app: what it can reach, and when blocking steps aside.";}
- (void)viewDidLoad{
 [super viewDidLoad];self.apps=@[];self.filtered=@[];self.choices=[NSMutableDictionary dictionary];self.lockedApps=[NSMutableSet set];self.bypass=[NSMutableDictionary dictionary];
 self.search=[[UISearchController alloc] initWithSearchResultsController:nil];self.search.searchResultsUpdater=self;self.search.obscuresBackgroundDuringPresentation=NO;self.search.searchBar.placeholder=@"Find an app";
 self.navigationItem.searchController=self.search;self.navigationItem.hidesSearchBarWhenScrolling=NO;self.definesPresentationContext=YES;
 self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"Activity" style:UIBarButtonItemStylePlain target:self action:@selector(openBypassActivity)];
 [self reloadApps];
}
- (void)openBypassActivity{[self.navigationController pushViewController:[NSClassFromString(@"MYBAppSwitchActivityController") new] animated:YES];}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (void)rebuildMenu{self.title=@"App Controls";self.bypass=[[NSDictionary dictionaryWithContentsOfFile:BypassFile()] mutableCopy]?:[NSMutableDictionary dictionary];[self.tableView reloadData];}
- (void)reloadApps{
 self.loading=YES;__weak typeof(self) weak=self;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
  NSArray *all=MYBSelectableApps();NSMutableSet *ids=[NSMutableSet set];for(NSDictionary *a in all)[ids addObject:a[@"id"]];
  NSDictionary *policies=MYBNetworkPolicies(ids);
  dispatch_async(dispatch_get_main_queue(),^{
   typeof(self) me=weak;if(!me)return;
   [me.choices removeAllObjects];[me.lockedApps removeAllObjects];
   for(NSString *bid in policies){me.choices[bid]=policies[bid][@"choice"];if([policies[bid][@"locked"] boolValue])[me.lockedApps addObject:bid];}
   me.apps=all;me.unavailable=!policies.count;me.loading=NO;[me applyFilter];
  });
 });
}
- (void)updateSearchResultsForSearchController:(UISearchController *)search{(void)search;[self applyFilter];}
- (void)applyFilter{
 NSString *q=[self.search.searchBar.text?:@"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 self.filtered=q.length?[self.apps filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *a,NSDictionary *b){(void)b;return [a[@"name"] localizedCaseInsensitiveContainsString:q];}]]:self.apps;
 [self.tableView reloadData];
}
- (BOOL)placeholder{return self.loading||!self.filtered.count;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{(void)t;return 2;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{(void)t;if(s==0)return 1;return self.placeholder?1:(NSInteger)self.filtered.count;}
- (NSString *)sectionHeaderTitle:(NSInteger)s{return s==0?@"":@"YOUR APPS";}
- (NSString *)sectionFooterTitle:(NSInteger)s{
 if(s==0)return @"FastTrax: with Bypass Blocking on for an app, ads can load in that app only, so it keeps working.";
 return @"Disable Internet blocks the app on Wi-Fi and cellular. Wi-Fi Only and Wi-Fi & Data are the same choice as iPhone Settings > Cellular. Bypass Blocking pauses MYbloXX® One. website blocking for the whole phone while that app is in front, and blocking comes back when you leave it or lock the phone. Tap Activity to see when that happened. Settings, phone and emergency screens, system services and recovery apps are not listed.";
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 MYBPrismCell *cell=[MYBPrismCell cellForTable:t];
 {UIView *words=cell.mybDetailLabel.superview;for(UIView *v in words.subviews)if(v.tag==9187){[(UIStackView *)words removeArrangedSubview:v];[v removeFromSuperview];}}
 if(p.section==0){
  cell.mybTitleLabel.text=@"What is FastTrax?";cell.mybDetailLabel.text=@"How Bypass Blocking works";
  cell.mybIconView.image=[UIImage systemImageNamed:@"bolt.fill"];cell.tone=MYBToneAmber;
  cell.mybAccessoryView=nil;cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;cell.selectionStyle=UITableViewCellSelectionStyleDefault;
  [cell refreshContent];return cell;
 }
 if(self.placeholder){
  cell.mybTitleLabel.text=self.loading?@"Loading apps...":(self.search.searchBar.text.length?@"No matching apps":@"No apps found");
  cell.mybDetailLabel.text=self.loading?@"Reading your installed apps":@"";cell.mybDetailLabel.numberOfLines=0;
  cell.mybIconView.image=[UIImage systemImageNamed:@"app"];cell.tone=MYBToneSlate;cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];return cell;
 }
 NSDictionary *app=self.filtered[p.row];NSString *bid=app[@"id"];BOOL hasChoice=self.choices[bid]!=nil;NSInteger choice=self.choices[bid].integerValue;BOOL locked=[self.lockedApps containsObject:bid];
 BOOL bypassOn=[self.bypass[[@"enabled-" stringByAppendingString:bid]] boolValue];
 cell.mybTitleLabel.text=app[@"name"];cell.mybTitleLabel.numberOfLines=2;
 cell.mybDetailLabel.text=locked?@"Network managed by your organization":nil;
 cell.mybIconView.image=[UIImage systemImageNamed:@"app"];cell.tone=MYBToneBlue;
 UIImage *icon=LockIcon(bid);if(icon)cell.mybAppIcon=icon;
 cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];
 UIStackView *words=(UIStackView *)cell.mybDetailLabel.superview;
 if(![words isKindOfClass:UIStackView.class])return cell;
 if(hasChoice&&!locked){
  // Three small buttons side by side under the app's name; the one that is active is tinted.
  NSArray *labels=@[@"Disable Internet",@"Wi-Fi Only",@"Wi-Fi & Data"];NSArray *tones=@[@(MYBToneRose),@(MYBToneBlue),@(MYBToneGreen)];
  UIStackView *buttons=[UIStackView new];buttons.axis=UILayoutConstraintAxisHorizontal;buttons.distribution=UIStackViewDistributionFillEqually;buttons.spacing=6;buttons.tag=9187;
  [buttons.heightAnchor constraintEqualToConstant:30].active=YES;
  __weak typeof(self) weak=self;NSString *name=app[@"name"];
  for(NSInteger i=0;i<3;i++){
   BOOL on=i==choice;UIColor *tint=MYBToneColor((MYBTone)[tones[i] integerValue]);
   UIButton *button=[UIButton buttonWithType:UIButtonTypeCustom];
   button.layer.cornerRadius=9;button.layer.cornerCurve=kCACornerCurveContinuous;button.layer.borderWidth=on?1:0;button.layer.borderColor=[tint colorWithAlphaComponent:.55].CGColor;
   button.backgroundColor=on?[tint colorWithAlphaComponent:.22]:[UIColor colorWithWhite:1 alpha:.07];
   button.titleLabel.font=MYBFont(11,UIFontWeightSemibold);button.titleLabel.adjustsFontSizeToFitWidth=YES;button.titleLabel.minimumScaleFactor=.7;button.titleLabel.lineBreakMode=NSLineBreakByClipping;
   [button setTitle:labels[i] forState:UIControlStateNormal];[button setTitleColor:on?tint:MYBMuted() forState:UIControlStateNormal];
   button.accessibilityLabel=[NSString stringWithFormat:@"%@, %@",name,labels[i]];if(on)button.accessibilityTraits|=UIAccessibilityTraitSelected;
   NSInteger value=i;
   [button addAction:[UIAction actionWithHandler:^(__kindof UIAction *action){(void)action;typeof(self) me=weak;if(me&&value!=choice)[me choose:value forApp:bid name:name];}] forControlEvents:UIControlEventTouchUpInside];
   [buttons addArrangedSubview:button];
  }
  [words addArrangedSubview:buttons];[words setCustomSpacing:8 afterView:cell.mybDetailLabel];
 }
 // Bypass Blocking: one plain row with its own switch, under the network buttons.
 UIStackView *bypassRow=[UIStackView new];bypassRow.axis=UILayoutConstraintAxisHorizontal;bypassRow.alignment=UIStackViewAlignmentCenter;bypassRow.spacing=8;bypassRow.tag=9187;
 UILabel *caption=[UILabel new];caption.text=bypassOn?@"Bypass Blocking: on while open":@"Bypass Blocking";caption.font=MYBFont(12,UIFontWeightMedium);caption.textColor=bypassOn?MYBToneColor(MYBToneAmber):MYBMuted();
 MYBPrismSwitch *toggle=[MYBPrismSwitch new];toggle.key=bid;toggle.on=bypassOn;toggle.onTintColor=MYBAccent();toggle.accessibilityLabel=[app[@"name"] stringByAppendingString:@", Bypass Blocking"];
 [toggle addTarget:self action:@selector(bypassChanged:) forControlEvents:UIControlEventValueChanged];
 [toggle.widthAnchor constraintEqualToConstant:56].active=YES;[toggle.heightAnchor constraintEqualToConstant:32].active=YES;
 [bypassRow addArrangedSubview:caption];[bypassRow addArrangedSubview:toggle];
 [words addArrangedSubview:bypassRow];[words setCustomSpacing:6 afterView:words.arrangedSubviews[words.arrangedSubviews.count-2]];
 return cell;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];
 if(p.section==0&&self.navigationController)[self.navigationController pushViewController:[NSClassFromString(@"MYBFastTraxInfoController") new] animated:YES];
}
- (void)bypassChanged:(MYBPrismSwitch *)toggle{
 NSString *bid=toggle.key;if(!bid.length)return;NSString *file=BypassFile();
 NSDictionary *stored=[NSDictionary dictionaryWithContentsOfFile:file]?:@{};NSMutableDictionary *current=[MYBAppControlChoices(stored) mutableCopy];if(stored[@"Uninstalling"])current[@"Uninstalling"]=stored[@"Uninstalling"];current[[@"enabled-" stringByAppendingString:bid]]=@(toggle.on);
 if(![current writeToFile:file atomically:YES]){[toggle setOn:!toggle.on animated:YES];MYBMessage(self,@"Couldn’t Save",@"Your previous app choices are unchanged.");return;}
 self.bypass=current;notify_post("one.myxxdev.mybloxx.speedyads.changed");[self refreshFilesBackup];
 // FastTrax loads only into the apps selected here: have the helper write that list. Bypass itself works without it, so a failure is reported but the choice is kept.
 [self silentHelper:@[@"adsfilter"] completion:^(int rc){if(rc)MYBMessage(self,@"Saved, Acceleration Not Applied",[NSString stringWithFormat:@"Your choice is saved, but MYbloXX® One. could not update the list of apps that load ad acceleration (error %d). Use Repair MYbloXX® One. and try again.",rc]);}];
 [self.tableView reloadData];
}
- (void)choose:(NSInteger)choice forApp:(NSString *)bid name:(NSString *)name{
 __weak typeof(self) weak=self;
 MYBApplyNetworkChoice(bid,choice,^(BOOL ok,NSString *detail){
  typeof(self) me=weak;if(!me)return;
  if(ok){
   me.choices[bid]=@(choice);[me.tableView reloadData];
   if(choice==0)MYBMessage(me,@"Cellular Is Off Now",[NSString stringWithFormat:@"%@ is switched off. If it can still reach the internet, close it and open it again.",name]);
   return;
  }
  [me reloadApps];
  MYBMessage(me,@"Couldn’t change it",[NSString stringWithFormat:@"iOS did not accept the change for %@. Its choice is unchanged. (%@)",name,detail.length?detail:@"no reason given"]);
 });
}
@end

// ---- App Lock & Previews --------------------------------------------------------------------------------------------------------------------
@interface MYBAppLockController:MYBMenuBase @end
@implementation MYBAppLockController
- (NSString *)heroTitle{return @"App Lock & Previews";}
- (NSString *)heroDetail{return MYBBiometryWords(@"Cover an app until Face ID unlocks it, and hide app previews in the app switcher.");}
- (BOOL)flag:(NSString *)key{return MYBConnFlag(LockConfig(),key);}
- (void)rebuildMenu{
 self.title=@"App Lock & Previews";NSDictionary *config=LockConfig();
 NSUInteger locked=[config[@"AppLockApps"] isKindOfClass:NSArray.class]?[config[@"AppLockApps"] count]:0,masked=[config[@"AppLockPreviewApps"] isKindOfClass:NSArray.class]?[config[@"AppLockPreviewApps"] count]:0;
 id until=config[@"AppLockPausedUntil"];BOOL paused=[until isKindOfClass:NSNumber.class]&&[until doubleValue]>NSDate.date.timeIntervalSince1970;
 self.menuSections=@[
  @{@"title":@"APP LOCK",@"rows":@[
   @{@"title":@"App Lock",@"detail":MYBBiometryWords(@"Cover chosen apps until you unlock with Face ID"),@"icon":@"lock.shield.fill",@"accent":@YES,@"tone":@(MYBToneViolet),@"switch":@"AppLockEnabled"},
   @{@"title":@"Allow Device Passcode",@"detail":MYBBiometryWords(@"Lets the passcode unlock an app when Face ID does not work"),@"icon":@"key.fill",@"switch":@"AppLockPasscodeFallback"},
   @{@"title":@"Locked Apps",@"detail":locked?[NSString stringWithFormat:@"%lu chosen · none by default",(unsigned long)locked]:@"None chosen",@"icon":@"checklist",@"accent":@YES,@"tone":@(MYBToneViolet),@"action":@"lockedApps"},
   @{@"title":paused?@"Resume App Lock":@"Pause App Lock for 10 Minutes",@"detail":paused?@"Paused now":@"If a locked app misbehaves, pause here or switch App Lock off",@"icon":paused?@"play.circle.fill":@"pause.circle.fill",@"tone":@(MYBToneAmber),@"action":@"pause"}],
   @"footer":@"The unlock prompt is iOS’s own; MYbloXX® One. never sees your face data or passcode. Locks again every time you leave the app and when the phone locks. Which launch routes are covered (Home Screen, App Library, Spotlight, notification taps, links, widgets, app switcher) is still being checked on a real phone, so this is not yet a promise for every route. It never covers Settings, calls or emergency screens."},
  @{@"title":@"PREVIEWS",@"rows":@[
   @{@"title":@"App Switcher Previews",@"detail":masked?[NSString stringWithFormat:@"%lu chosen",(unsigned long)masked]:@"None chosen",@"icon":@"rectangle.on.rectangle.slash",@"accent":@YES,@"tone":@(MYBToneBlue),@"action":@"previewApps"},
   @{@"title":@"Photos and Messages",@"detail":@"Private Album and Private Conversations are already covered when you leave them",@"icon":@"checkmark.circle",@"tone":@(MYBToneSlate)}],
   @"footer":@"A chosen app shows a MYbloXX® One. cover instead of its content in the app switcher. This does not stop screenshots or screen recording, and it only works while MYbloXX® One. and the jailbreak are running."}];
 [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];NSString *key=row[@"switch"];MYBPrismCell *cell=[self cardForEntry:row table:t];
 if(key.length){MYBPrismSwitch *toggle=[MYBPrismSwitch new];toggle.key=key;toggle.onTintColor=MYBAccent();toggle.on=[self flag:key];[toggle addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];cell.mybAccessoryView=toggle;cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];}
 return cell;
}
- (void)toggled:(MYBPrismSwitch *)toggle{
 NSMutableDictionary *config=[LockConfig() mutableCopy];config[toggle.key]=@(toggle.on);
 if(!LockSave(config))MYBComplete(self,NO,@"Couldn’t save",@"Your previous setting is kept.");
 [self silentHelper:@[@"adsfilter"] completion:^(int rc){if(rc)MYBMessage(self,@"Saved, Not Applied",[NSString stringWithFormat:@"Your choice is saved, but MYbloXX® One. could not update which apps load App Lock (error %d). Use Repair MYbloXX® One. and try again.",rc]);}];
 [self rebuildMenu];
}
- (MYBLockAppPicker *)picker{MYBLockAppPicker *p=[MYBLockAppPicker new];return p;}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];NSString *action=self.menuSections[p.section][@"rows"][p.row][@"action"];
 if([action isEqual:@"lockedApps"]){MYBLockAppPicker *pick=[self picker];pick.listKey=@"AppLockApps";pick.pageTitle=@"Locked Apps";pick.pageDetail=@"Choose the apps that stay covered until you unlock them.";pick.onDetail=@"Locked";pick.offDetail=@"Not locked";[self.navigationController pushViewController:pick animated:YES];}
 else if([action isEqual:@"previewApps"]){MYBLockAppPicker *pick=[self picker];pick.listKey=@"AppLockPreviewApps";pick.pageTitle=@"App Switcher Previews";pick.pageDetail=@"Choose the apps whose preview is hidden in the app switcher.";pick.onDetail=@"Preview hidden";pick.offDetail=@"Preview shown";[self.navigationController pushViewController:pick animated:YES];}
 else if([action isEqual:@"pause"]){
  NSMutableDictionary *config=[LockConfig() mutableCopy];id until=config[@"AppLockPausedUntil"];BOOL paused=[until isKindOfClass:NSNumber.class]&&[until doubleValue]>NSDate.date.timeIntervalSince1970;
  if(paused)[config removeObjectForKey:@"AppLockPausedUntil"];else config[@"AppLockPausedUntil"]=@(NSDate.date.timeIntervalSince1970+600);
  if(!LockSave(config))MYBComplete(self,NO,@"Couldn’t save",@"Nothing was changed.");[self rebuildMenu];
 }
}
@end

// ---- Notification Privacy ------------------------------------------------------------------------------------------------------------------
// MYbloXX® One. does not hook notification delivery. For each app you choose, it opens that app's own page in iOS Settings (the native controls) and tells you the exact
// setting to change, so calls, emergency alerts and system notifications are never touched. Nothing is changed for you, so what you had before stays recoverable:
// set the same option back in the same place.
@interface MYBNotifPrivacyController:MYBMenuBase @end
@implementation MYBNotifPrivacyController
- (NSString *)heroTitle{return @"Notification Privacy";}
- (NSString *)heroDetail{return @"Choose apps, then change their alerts with iOS’s own controls.";}
- (NSDictionary *)config{return [NSDictionary dictionaryWithContentsOfFile:NotifFile()]?:@{};}
- (NSArray *)listFor:(NSString *)key{NSArray *l=self.config[key];return [l isKindOfClass:NSArray.class]?l:@[];}
- (void)rebuildMenu{
 self.title=@"Notification Privacy";
 NSArray *hide=[self listFor:@"NotifHidePreviewApps"],*silence=[self listFor:@"NotifSilenceApps"];
 NSMutableDictionary *names=[NSMutableDictionary dictionary];for(NSDictionary *a in MYBSelectableApps())names[a[@"id"]]=a[@"name"];
 NSMutableArray *mine=[NSMutableArray array];
 for(NSString *b in hide)[mine addObject:@{@"title":names[b]?:b,@"detail":@"Hide Preview · tap for the steps",@"icon":@"eye.slash.fill",@"tone":@(MYBToneBlue),@"bundle":b,@"mode":@"hide",@"action":@"app"}];
 for(NSString *b in silence)[mine addObject:@{@"title":names[b]?:b,@"detail":@"Silence Alerts · tap for the steps",@"icon":@"bell.slash.fill",@"tone":@(MYBToneRose),@"bundle":b,@"mode":@"silence",@"action":@"app"}];
 if(!mine.count)[mine addObject:@{@"title":@"No apps chosen",@"detail":@"Nothing is changed until you choose an app and make the change in Settings",@"icon":@"bell",@"tone":@(MYBToneSlate)}];
 self.menuSections=@[
  @{@"title":@"CHOOSE APPS",@"rows":@[
   @{@"title":@"Hide Preview",@"detail":[NSString stringWithFormat:@"Keeps the notification, hides what it says · %lu chosen",(unsigned long)hide.count],@"icon":@"eye.slash.fill",@"accent":@YES,@"tone":@(MYBToneBlue),@"action":@"pickHide"},
   @{@"title":@"Silence Alerts",@"detail":[NSString stringWithFormat:@"Stops the alert on the surfaces you turn off · %lu chosen",(unsigned long)silence.count],@"icon":@"bell.slash.fill",@"accent":@YES,@"tone":@(MYBToneRose),@"action":@"pickSilence"}],
   @"footer":@"Calls, FaceTime, emergency alerts, Settings and system services are never listed. Choosing an app here changes nothing by itself."},
  @{@"title":@"YOUR APPS",@"rows":mine,@"footer":@"MYbloXX® One. does not touch notification delivery. iOS applies these settings itself, so only future notifications change: notifications already delivered stay in Notification Center until you clear them, and the red badge is a separate switch in the same Settings page. A rule for one app never affects another app or a Messages private conversation."}];
 [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (void)openNativePage:(NSString *)bundle{
 NSURL *specific=[NSURL URLWithString:[@"App-prefs:NOTIFICATIONS_ID&path=" stringByAppendingString:bundle]];
 [UIApplication.sharedApplication openURL:specific options:@{} completionHandler:^(BOOL opened){
  if(opened)return;
  [UIApplication.sharedApplication openURL:[NSURL URLWithString:@"App-prefs:NOTIFICATIONS_ID"] options:@{} completionHandler:^(BOOL second){
   if(!second)dispatch_async(dispatch_get_main_queue(),^{[self showMessage:@"Couldn’t open Settings page" detail:@"Open the Settings app, then Notifications, then the app."];});
  }];
 }];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];NSString *action=row[@"action"];
 if([action isEqual:@"pickHide"]||[action isEqual:@"pickSilence"]){
  BOOL hide=[action isEqual:@"pickHide"];MYBLockAppPicker *pick=[MYBLockAppPicker new];pick.configPath=NotifFile();pick.listKey=hide?@"NotifHidePreviewApps":@"NotifSilenceApps";
  pick.pageTitle=hide?@"Hide Preview":@"Silence Alerts";pick.pageDetail=hide?@"Choose apps whose notifications should hide their contents.":@"Choose apps whose alerts you want to turn off.";pick.onDetail=hide?@"Hide Preview":@"Silence Alerts";pick.offDetail=@"Not chosen";
  [self.navigationController pushViewController:pick animated:YES];return;
 }
 if(![action isEqual:@"app"])return;
 NSString *bundle=row[@"bundle"],*name=row[@"title"];BOOL hide=[row[@"mode"] isEqual:@"hide"];
 NSString *steps=hide?@"Tap Show Previews, then choose Never. Notifications still arrive and still make a sound; only their text is hidden.":@"Turn off the surfaces you want quiet: Lock Screen, Notification Center and Banners, plus Sounds and Badges. Turning off Allow Notifications silences the app completely.";
 __weak typeof(self) weak=self;
 MYBShieldChoice(self,name,[steps stringByAppendingString:@" Note what it was set to first. To undo, set it back in the same place."],nil,hide?@"eye.slash.fill":@"bell.slash.fill",0,@[
  @{@"title":@"Open Notification Settings",@"style":@"primary",@"handler":^{[weak openNativePage:bundle];}},
  @{@"title":@"Remove From My List",@"style":@"secondary",@"handler":^{
    NSMutableDictionary *c=[weak.config mutableCopy];NSString *key=hide?@"NotifHidePreviewApps":@"NotifSilenceApps";NSMutableArray *l=[[weak listFor:key] mutableCopy];[l removeObject:bundle];c[key]=l;[c writeToFile:NotifFile() atomically:YES];[weak rebuildMenu];}},
  @{@"title":@"Cancel",@"style":@"cancel"}]);
}
@end
