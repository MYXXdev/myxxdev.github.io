#import "MBXMenuBase.h"
#import "MBXDesign.h"
#import "MBXTips.h"
#import "MBXChoiceUI.h"
#import <objc/message.h>
#import <notify.h>
#import <dlfcn.h>
#import "../Shared/MBXConnectivity.h"
#import "../Shared/MBXNetOff.h"
#import "../Shared/MBXBiometry.h"
#import "../Shared/MBXAppLockState.h"
#import "../Shared/MBXNotifPrivacy.h"
#import "../Shared/MBXAccelerationPolicy.h"
// App Lock & Previews (and the app picker it shares with Notification Privacy). Every switch starts OFF and no app is selected until the person chooses one.
// Settings, phone and emergency interfaces, system services and the recovery apps are never listed (MBXLockEligible).
static NSString *LockFile(void){return MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.applock.plist");}
static NSDictionary *LockConfig(void){return [NSDictionary dictionaryWithContentsOfFile:LockFile()]?:@{};}
static BOOL LockSave(NSDictionary *config){BOOL ok=[config writeToFile:LockFile() atomically:YES];if(ok)notify_post("one.myxxdev.mybloxx.applock.changed");return ok;}
static NSString *NotifFile(void){return MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.notifprivacy.plist");}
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
NSArray<NSDictionary *> *MBXSelectableApps(void){
 NSMutableArray *apps=[NSMutableArray array];Class cls=NSClassFromString(@"LSApplicationWorkspace");
 id workspace=[cls respondsToSelector:NSSelectorFromString(@"defaultWorkspace")]?((id(*)(id,SEL))objc_msgSend)(cls,NSSelectorFromString(@"defaultWorkspace")):nil;SEL all=NSSelectorFromString(@"allApplications");
 if([workspace respondsToSelector:all])for(id app in ((id(*)(id,SEL))objc_msgSend)(workspace,all)){
  NSString *type=[app valueForKey:@"applicationType"],*bid=[app valueForKey:@"applicationIdentifier"],*name=[app valueForKey:@"localizedName"];
  if(!bid.length||!MBXLockEligible(bid)||!name.length||[name isEqual:bid]||!LockIcon(bid))continue;   // internal wrappers and extensions have no name or icon and are never listed
  BOOL user=[type isEqual:@"User"],system=[type isEqual:@"System"];if(!user&&!system)continue;
  if(system){id urlObj=[app respondsToSelector:NSSelectorFromString(@"bundleURL")]?[app valueForKey:@"bundleURL"]:nil;NSString *where=[urlObj isKindOfClass:NSURL.class]?[(NSURL *)urlObj path]:@"";if(!where.length||![where containsString:@"/Applications/"]||[where hasPrefix:@"/System/"])continue;} // internal system helpers live outside /Applications
  if(system){ // stock apps only: skip hidden helpers (no proper name, hidden tag, background-only, launch-prohibited)
   if([name isEqualToString:name.lowercaseString]||![name rangeOfCharacterFromSet:NSCharacterSet.uppercaseLetterCharacterSet].length)continue;
   id urlObj=[app respondsToSelector:NSSelectorFromString(@"bundleURL")]?[app valueForKey:@"bundleURL"]:nil;
   NSDictionary *info=[urlObj isKindOfClass:NSURL.class]?[NSDictionary dictionaryWithContentsOfURL:[(NSURL *)urlObj URLByAppendingPathComponent:@"Info.plist"]]:nil;
   id infoTags=info[@"SBAppTags"];
   if([infoTags isKindOfClass:NSArray.class]&&([infoTags containsObject:@"hidden"]||[infoTags containsObject:@"Hidden"]))continue;
   if([info[@"LSBackgroundOnly"] boolValue]||[info[@"LSApplicationLaunchProhibited"] boolValue]||[info[@"UIApplicationLaunchProhibited"] boolValue])continue;
  }
  if(system){id tags=[app respondsToSelector:NSSelectorFromString(@"appTags")]?[app valueForKey:@"appTags"]:nil;if([tags isKindOfClass:NSArray.class]&&([tags containsObject:@"hidden"]||[tags containsObject:@"Hidden"]))continue;if(!LockIcon(bid))continue;}
  [apps addObject:@{@"id":bid,@"name":name.length?name:bid}];
 }
 return [apps sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];}];
}

// ---- app picker (Locked Apps / App Switcher Previews) -----------------------------------------------------------------------------------
@interface MBXLockAppPicker:MBXMenuBase<UISearchResultsUpdating>
@property(nonatomic,copy) NSString *listKey,*pageTitle,*pageDetail,*onDetail,*offDetail,*configPath;   // configPath nil = the App Lock file
@property(nonatomic,strong) NSArray<NSDictionary *> *apps,*filtered;
@property(nonatomic,strong) UISearchController *search;
@property(nonatomic,assign) BOOL loading;
@end
@implementation MBXLockAppPicker
- (NSString *)heroTitle{return self.pageTitle;}
- (NSString *)heroDetail{return self.pageDetail;}
- (void)viewDidLoad{
 [super viewDidLoad];self.apps=@[];self.filtered=@[];
 self.search=[[UISearchController alloc] initWithSearchResultsController:nil];self.search.searchResultsUpdater=self;self.search.obscuresBackgroundDuringPresentation=NO;self.search.searchBar.placeholder=@"Find an app";
 self.navigationItem.searchController=self.search;self.navigationItem.hidesSearchBarWhenScrolling=NO;self.definesPresentationContext=YES;
 self.loading=YES;__weak typeof(self) weak=self;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{NSArray *apps=MBXSelectableApps();dispatch_async(dispatch_get_main_queue(),^{typeof(self) me=weak;if(!me)return;me.apps=apps;me.loading=NO;[me applyFilter];});});
}
- (void)rebuildMenu{self.title=self.pageTitle;[self.tableView reloadData];}
- (void)updateSearchResultsForSearchController:(UISearchController *)search{(void)search;[self applyFilter];}
- (void)applyFilter{
 NSString *q=[self.search.searchBar.text?:@"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 self.filtered=q.length?[self.apps filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *a,NSDictionary *b){(void)b;return [a[@"name"] localizedCaseInsensitiveContainsString:q];}]]:self.apps;
 [self.tableView reloadData];
}
- (BOOL)placeholder{return self.loading||!self.filtered.count;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{(void)t;return 1;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{(void)t;(void)s;return self.placeholder?1:(NSInteger)self.filtered.count;}
- (NSString *)sectionHeaderTitle:(NSInteger)s{(void)s;return @"YOUR APPS";}
- (NSString *)sectionFooterTitle:(NSInteger)s{(void)s;if(self.placeholder)return @"";return @"Settings, phone and emergency screens, system services and recovery apps are never listed. A change applies the next time the app opens.";}
- (NSDictionary *)config{return self.configPath?([NSDictionary dictionaryWithContentsOfFile:self.configPath]?:@{}):LockConfig();}
- (NSArray *)selected{NSArray *list=self.config[self.listKey];return [list isKindOfClass:NSArray.class]?list:@[];}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 MBXPrismCell *cell=[MBXPrismCell cellForTable:t];
 if(self.placeholder){cell.mybTitleLabel.text=self.loading?@"Loading apps...":(self.search.searchBar.text.length?@"No matching apps":@"No apps found");cell.mybDetailLabel.text=self.loading?@"Reading your installed apps":@"";cell.mybIconView.image=[UIImage systemImageNamed:@"magnifyingglass"];cell.tone=MBXToneSlate;cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];return cell;}
 NSDictionary *app=self.filtered[p.row];NSString *bid=app[@"id"];BOOL on=[self.selected containsObject:bid];
 cell.mybTitleLabel.text=app[@"name"];cell.mybTitleLabel.numberOfLines=2;cell.mybDetailLabel.text=on?self.onDetail:self.offDetail;cell.mybIconView.image=[UIImage systemImageNamed:on?@"lock.fill":@"app"];cell.tone=on?MBXToneViolet:MBXToneSlate;
 UIImage *icon=LockIcon(bid);if(icon)cell.mybAppIcon=icon;
 MBXPrismSwitch *toggle=[MBXPrismSwitch new];toggle.key=bid;toggle.on=on;toggle.onTintColor=MBXAccent();[toggle addTarget:self action:@selector(changed:) forControlEvents:UIControlEventValueChanged];cell.mybAccessoryView=toggle;cell.selectionStyle=UITableViewCellSelectionStyleNone;
 [cell refreshContent];return cell;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{[t deselectRowAtIndexPath:p animated:YES];}
- (void)changed:(MBXPrismSwitch *)toggle{
 NSString *bid=toggle.key;if(!bid.length||!MBXLockEligible(bid))return;
 NSMutableDictionary *config=[self.config mutableCopy];NSMutableArray *list=[self.selected mutableCopy];
 if(toggle.on){if(![list containsObject:bid])[list addObject:bid];}else [list removeObject:bid];config[self.listKey]=list;
 if(!(self.configPath?[config writeToFile:self.configPath atomically:YES]:LockSave(config))){[toggle setOn:!toggle.on animated:YES];MBXMessage(self,@"Couldn’t Save",@"Your previous choices are unchanged.");return;}
 [self.tableView reloadData];
 // The apps that load App Lock are chosen by a filter file the helper writes from this list, so it has to run right after every change.
 if(!self.configPath)[self silentHelper:@[@"adsfilter"] completion:^(int rc){if(rc)MBXMessage(self,@"Saved, Not Applied",[NSString stringWithFormat:@"Your choice is saved, but MYbloXX® One. could not update which apps load App Lock (error %d). Use Repair MYbloXX® One. and try again.",rc]);}];
}
@end

// ---- Internet Access (Network Settings > Internet Access) ---------------------------------------------------------------------
// The same choice as iPhone Settings > Cellular > each app: Off, Wi-Fi only, or Wi-Fi & Data. Wi-Fi only and Wi-Fi & Data are read and written through iOS's own telephony service
// (CoreTelephonyClient getLocalPolicies / setLocalPolicies), exactly the calls the stock Cellular screen makes, so the iPhone does the restricting. Every change
// is read back from iOS; a choice is only shown as changed once iOS reports it.
static NSString *MBXNetDiag=@"";   // what the last lookup saw, shown on screen when the list is empty so a failure is never a mystery
static id MBXTelephony(void){
 static id client;static dispatch_once_t once;
 dispatch_once(&once,^{
  void *handle=dlopen("/System/Library/Frameworks/CoreTelephony.framework/CoreTelephony",RTLD_LAZY);
  Class cls=NSClassFromString(@"CoreTelephonyClient");SEL make=NSSelectorFromString(@"initWithQueue:");
  if(cls&&[cls instancesRespondToSelector:make])client=((id(*)(id,SEL,id))objc_msgSend)([cls alloc],make,dispatch_get_main_queue());
  else if(cls)client=[cls new];
  MBXNetDiag=[NSString stringWithFormat:@"framework %@, client class %@, client %@",handle?@"loaded":@"missing",cls?@"found":@"missing",client?@"created":@"nil"];
 });
 return client;
}
static NSArray *MBXPolicyItems(id wrapper){
 id list=wrapper;
 if([wrapper respondsToSelector:NSSelectorFromString(@"policies")])list=[wrapper valueForKey:@"policies"];
 if([list isKindOfClass:NSDictionary.class])return [list allValues];
 if([list isKindOfClass:NSSet.class])return [list allObjects];
 if([list isKindOfClass:NSArray.class])return list;
 return list?@[list]:@[];
}
// bundle id -> @{@"policy":object, @"choice":0 Off / 1 Wi-Fi / 2 Wi-Fi & Cellular, @"locked":managed or restricted}
static NSDictionary<NSString *,NSDictionary *> *MBXNetworkPoliciesOne(NSSet<NSString *> *ids){
 id client=MBXTelephony();SEL get=NSSelectorFromString(@"getLocalPolicies:error:");
 if(!client||![client respondsToSelector:get]||!ids.count){MBXNetDiag=[NSString stringWithFormat:@"%@; getLocalPolicies %@",MBXNetDiag,client?@"missing":@"not tried"];return @{};}
 NSError *__autoreleasing error=nil;
 id wrapper=((id(*)(id,SEL,id,NSError *__autoreleasing *))objc_msgSend)(client,get,ids,&error);
 NSArray *items=MBXPolicyItems(wrapper);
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
 if(!out.count)MBXNetDiag=[NSString stringWithFormat:@"asked for %lu app(s); iOS answered %@, %lu item(s), error %@, first item: %@",(unsigned long)ids.count,wrapper?NSStringFromClass([wrapper class]):@"nothing",(unsigned long)items.count,error.localizedDescription?:@"none",sample.length>110?[sample substringToIndex:110]:(sample?:@"none")];
 return out;
}
// iOS answers "Policy not found" for the whole request if any one app in it has no policy, so (like the stock Cellular screen) ask for one app at a time and keep the ones that answer.
// iOS takes "Disable Internet" exactly as the stock screen sends it (cellular and Wi-Fi both Denied) but keeps only the cellular half, so the apps that are
// Off are kept in one list (Shared/MBXNetOff.h) that this panel writes and Net Guard (the background service) enforces for the whole phone.
static NSSet<NSString *> *MBXOffApps(void){return [NSSet setWithArray:MBXNetOffRead()];}
static void MBXSetOff(NSString *bid,BOOL off){if(MBXNetOffSet(bid,off))notify_post(MBX_NETOFF_NOTIFY);}
static NSDictionary<NSString *,NSDictionary *> *MBXNetworkPolicies(NSSet<NSString *> *ids){
 NSMutableDictionary *all=[NSMutableDictionary dictionary];NSString *lastDiag=@"";NSSet *off=MBXOffApps();
 for(NSString *bid in ids){
  NSDictionary *one=MBXNetworkPoliciesOne([NSSet setWithObject:bid]);
  if(one.count){
   NSInteger choice=[one[bid][@"choice"] integerValue];
   if(choice==1&&[off containsObject:bid]){NSMutableDictionary *m=[one[bid] mutableCopy];m[@"choice"]=@0;one=@{bid:m};}
   else if(choice==2&&[off containsObject:bid])MBXSetOff(bid,NO);
   [all addEntriesFromDictionary:one];
  }else lastDiag=MBXNetDiag;
 }
 if(!all.count)MBXNetDiag=lastDiag; else MBXNetDiag=@"";
 return all;
}
// One attempt: set the listed keys on the app's current policy (in that order), hand it to iOS, then read it back. detail says what iOS answered.
// Settings keeps its own object in front of CoreTelephony (PSAppDataUsagePolicyCache) and the stock screen always goes through it, so it can do more than the bare call.
static id MBXStockCache(void){
 Class cls=NSClassFromString(@"PSAppDataUsagePolicyCache");if(!cls)return nil;
 for(NSString *name in @[@"sharedInstance",@"sharedCache",@"sharedPolicyCache",@"defaultCache",@"shared"]){SEL sel=NSSelectorFromString(name);if([cls respondsToSelector:sel]){id cache=((id(*)(id,SEL))objc_msgSend)(cls,sel);if(cache)return cache;}}
 return nil;
}
static void MBXPolicyAttempt(NSString *bid,NSInteger choice,NSArray<NSString *> *keys,BOOL viaCache,void(^done)(BOOL ok,NSString *detail)){
 id client=MBXTelephony();SEL set=NSSelectorFromString(@"setLocalPolicies:completion:");
 NSDictionary *now=MBXNetworkPolicies([NSSet setWithObject:bid])[bid];id policy=now[@"policy"];
 id cache=viaCache?MBXStockCache():nil;SEL cacheSet=NSSelectorFromString(@"setPolicies:completion:");
 if(viaCache&&(!cache||![cache respondsToSelector:cacheSet])){done(NO,@"Settings' own policy cache is not available");return;}
 if(!client||!policy||![client respondsToSelector:set]){done(NO,@"iOS has no choice stored for this app");return;}
 if([now[@"locked"] boolValue]){done(NO,@"managed by your organization");return;}
 @try{for(NSString *key in keys)[policy setValue:@([key isEqual:@"wifi"]?choice>=1:choice>=2) forKey:key];}@catch(NSException *e){done(NO,e.reason?:@"could not set the value");return;}
 NSString *sent=[[policy description] stringByReplacingOccurrencesOfString:@"Data Usage Policy: " withString:@""];
 void (^completion)(id)=^(id error){
  // iOS applies a change a moment after it accepts it, so the read-back is retried a few times before it counts as refused.
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
   NSInteger got=-1;BOOL ok=NO;
   if(choice==0&&!error){ok=YES;}   // iOS accepted exactly what the stock screen sends; it cannot report Off back (see MBXOffApps)
   for(int tries=0;tries<4&&!error&&!ok;tries++){
    [NSThread sleepForTimeInterval:tries==0?0.3:(tries==1?0.9:1.6)];
    NSDictionary *after=MBXNetworkPolicies([NSSet setWithObject:bid])[bid];got=after?[after[@"choice"] integerValue]:-1;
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
static void MBXRunPlans(NSString *bid,NSInteger choice,NSArray<NSArray<NSDictionary *> *> *plans,NSUInteger planIndex,NSString *lastDetail,void(^done)(BOOL ok,NSString *detail));
static void MBXRunSteps(NSString *bid,NSInteger choice,NSArray<NSArray<NSDictionary *> *> *plans,NSUInteger planIndex,NSUInteger stepIndex,void(^done)(BOOL ok,NSString *detail)){
 NSArray *steps=plans[planIndex];
 if(stepIndex>=steps.count){done(YES,@"");return;}
 NSDictionary *step=steps[stepIndex];
 MBXPolicyAttempt(bid,[step[@"choice"] integerValue],step[@"keys"],[step[@"cache"] boolValue],^(BOOL ok,NSString *detail){
  if(ok)MBXRunSteps(bid,choice,plans,planIndex,stepIndex+1,done);
  else MBXRunPlans(bid,choice,plans,planIndex+1,detail,done);
 });
}
static void MBXRunPlans(NSString *bid,NSInteger choice,NSArray<NSArray<NSDictionary *> *> *plans,NSUInteger planIndex,NSString *lastDetail,void(^done)(BOOL ok,NSString *detail)){
 if(planIndex>=plans.count){done(NO,lastDetail);return;}
 MBXRunSteps(bid,choice,plans,planIndex,0,done);
}
static void MBXApplyNetworkChoice(NSString *bid,NSInteger choice,void(^done0)(BOOL ok,NSString *detail)){
 void(^done)(BOOL,NSString *)=^(BOOL ok,NSString *detail){if(ok)MBXSetOff(bid,choice==0);done0(ok,detail);};
 if(choice!=0)MBXSetOff(bid,NO);
 NSArray *plans;
 if(choice==0)plans=@[@[@{@"choice":@0,@"keys":@[@"cellular",@"wifi"],@"cache":@YES}],@[@{@"choice":@0,@"keys":@[@"cellular",@"wifi"]}],@[@{@"choice":@0,@"keys":@[@"wifi"]}],@[@{@"choice":@1,@"keys":@[@"wifi",@"cellular"]},@{@"choice":@0,@"keys":@[@"wifi"]}]];
 else plans=@[@[@{@"choice":@(choice),@"keys":@[@"wifi",@"cellular"]}]];
 MBXRunPlans(bid,choice,plans,0,@"",^(BOOL ok,NSString *detail){
  if(ok||choice!=0){done(ok,detail);return;}
  NSMutableArray *names=[NSMutableArray array];
  for(NSString *cn in @[@"PSAppDataUsagePolicyCache",@"CTDataUsagePolicies"]){unsigned int n=0;Method *m=class_copyMethodList(NSClassFromString(cn),&n);for(unsigned int i=0;i<n;i++){NSString *sel=NSStringFromSelector(method_getName(m[i]));if([sel hasPrefix:@"set"]&&![sel hasPrefix:@"setDe"])[names addObject:sel];}free(m);}
  done(NO,[detail stringByAppendingFormat:@" Setters: %@",[names componentsJoinedByString:@" "]]);
 });
}

@interface MBXAppNetworkController:MBXMenuBase<UISearchResultsUpdating>
@property(nonatomic,strong) NSArray<NSDictionary *> *apps,*filtered;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSNumber *> *choices;
@property(nonatomic,strong) NSMutableSet<NSString *> *lockedApps;
@property(nonatomic,strong) NSMutableDictionary *bypass; // speedyads.plist: enabled-<bundle id> = YES while blocking steps aside for that app
@property(nonatomic,strong) UISearchController *search;
@property(nonatomic,assign) BOOL loading,unavailable;
@end
@implementation MBXAppNetworkController
// App Controls: what each app may reach (the choice logic above is untouched) and, as its own separate saved setting, Bypass Blocking (SuperSpeed Ads).
static NSString *BypassFile(void){return MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.speedyads.plist");}
- (NSString *)heroTitle{return @"App Controls";}
- (NSString *)heroDetail{return @"For each app: what it can reach, and when blocking steps aside.";}
- (void)viewDidLoad{
 [super viewDidLoad];self.apps=@[];self.filtered=@[];self.choices=[NSMutableDictionary dictionary];self.lockedApps=[NSMutableSet set];
 self.search=[[UISearchController alloc] initWithSearchResultsController:nil];self.search.searchResultsUpdater=self;self.search.obscuresBackgroundDuringPresentation=NO;self.search.searchBar.placeholder=@"Find an app";
 self.navigationItem.searchController=self.search;self.navigationItem.hidesSearchBarWhenScrolling=NO;self.definesPresentationContext=YES;self.bypass=[NSMutableDictionary dictionary];
 self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"Activity" style:UIBarButtonItemStylePlain target:self action:@selector(openBypassActivity)];
 [self reloadApps];
}
- (void)openBypassActivity{[self.navigationController pushViewController:[NSClassFromString(@"MBXAppSwitchActivityController") new] animated:YES];}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (void)rebuildMenu{self.title=@"App Controls";self.bypass=[[NSDictionary dictionaryWithContentsOfFile:BypassFile()] mutableCopy]?:[NSMutableDictionary dictionary];[self.tableView reloadData];}
- (void)reloadApps{
 self.loading=YES;__weak typeof(self) weak=self;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
  NSArray *all=MBXSelectableApps();NSMutableSet *ids=[NSMutableSet set];for(NSDictionary *a in all)[ids addObject:a[@"id"]];
  NSDictionary *policies=MBXNetworkPolicies(ids);NSMutableArray *apps=[NSMutableArray array];
  for(NSDictionary *a in all)if(policies[a[@"id"]])[apps addObject:a];
  dispatch_async(dispatch_get_main_queue(),^{
   typeof(self) me=weak;if(!me)return;
   [me.choices removeAllObjects];[me.lockedApps removeAllObjects];
   for(NSString *bid in policies){me.choices[bid]=policies[bid][@"choice"];if([policies[bid][@"locked"] boolValue])[me.lockedApps addObject:bid];}
   me.apps=apps;me.unavailable=!apps.count;me.loading=NO;[me applyFilter];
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
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{(void)t;return 1;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{(void)t;(void)s;return self.placeholder?1:(NSInteger)self.filtered.count;}
- (NSString *)sectionHeaderTitle:(NSInteger)s{(void)s;return @"YOUR APPS";}
- (NSString *)sectionFooterTitle:(NSInteger)s{(void)s;if(self.placeholder)return @"";return @"No Internet blocks the app on Wi-Fi and cellular. Wi-Fi Only and Wi-Fi & Data match iPhone Settings - Cellular. SuperSpeed Ads turns MYbloXX® One. off for that app only, so its ads load fast. Blocking comes back a few seconds after you leave the app.";}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 MBXPrismCell *cell=[MBXPrismCell cellForTable:t];
 {UIView *words=cell.mybDetailLabel.superview;for(UIView *v in words.subviews)if(v.tag==9187){[(UIStackView *)words removeArrangedSubview:v];[v removeFromSuperview];}}
 if(self.placeholder){
  cell.mybTitleLabel.text=self.loading?@"Loading apps...":(self.search.searchBar.text.length?@"No matching apps":(self.unavailable?@"Choices aren’t available":@"No apps found"));
  cell.mybDetailLabel.text=self.loading?@"Reading your installed apps":(self.unavailable?[@"iOS did not return any app choices. " stringByAppendingString:MBXNetDiag]:@"");cell.mybDetailLabel.numberOfLines=0;
  cell.mybIconView.image=[UIImage systemImageNamed:@"antenna.radiowaves.left.and.right"];cell.tone=MBXToneSlate;cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];return cell;
 }
 NSDictionary *app=self.filtered[p.row];NSString *bid=app[@"id"];NSInteger choice=self.choices[bid].integerValue;BOOL locked=[self.lockedApps containsObject:bid];
 cell.mybTitleLabel.text=app[@"name"];cell.mybTitleLabel.numberOfLines=2;
 cell.mybDetailLabel.text=locked?@"Managed by your organization":nil;
 cell.mybIconView.image=[UIImage systemImageNamed:@"antenna.radiowaves.left.and.right"];cell.tone=MBXToneBlue;
 UIImage *icon=LockIcon(bid);if(icon)cell.mybAppIcon=icon;
 cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];
 if(!locked){
  // Three small buttons side by side under the app's name; the one that is active is tinted.
  NSArray *labels=@[@"No Internet",@"Wi-Fi Only",@"Wi-Fi & Data"];NSArray *tones=@[@(MBXToneRose),@(MBXToneBlue),@(MBXToneGreen)];
  UIStackView *buttons=[UIStackView new];buttons.axis=UILayoutConstraintAxisHorizontal;buttons.distribution=UIStackViewDistributionFillEqually;buttons.spacing=6;buttons.tag=9187;
  [buttons.heightAnchor constraintEqualToConstant:30].active=YES;
  __weak typeof(self) weak=self;NSString *name=app[@"name"];
  for(NSInteger i=0;i<3;i++){
   BOOL on=i==choice;UIColor *tint=MBXToneColor((MBXTone)[tones[i] integerValue]);
   UIButton *button=[UIButton buttonWithType:UIButtonTypeCustom];
   button.layer.cornerRadius=9;button.layer.cornerCurve=kCACornerCurveContinuous;button.layer.borderWidth=on?1:0;button.layer.borderColor=[tint colorWithAlphaComponent:.55].CGColor;
   button.backgroundColor=on?[tint colorWithAlphaComponent:.22]:[UIColor colorWithWhite:1 alpha:.07];
   button.titleLabel.font=MBXFont(11,UIFontWeightSemibold);button.titleLabel.adjustsFontSizeToFitWidth=YES;button.titleLabel.minimumScaleFactor=.7;button.titleLabel.lineBreakMode=NSLineBreakByClipping;
   [button setTitle:labels[i] forState:UIControlStateNormal];[button setTitleColor:on?tint:MBXMuted() forState:UIControlStateNormal];
   button.accessibilityLabel=[NSString stringWithFormat:@"%@, %@",name,labels[i]];if(on)button.accessibilityTraits|=UIAccessibilityTraitSelected;
   NSInteger value=i;
   [button addAction:[UIAction actionWithHandler:^(__kindof UIAction *action){(void)action;typeof(self) me=weak;if(me&&value!=choice)[me choose:value forApp:bid name:name];}] forControlEvents:UIControlEventTouchUpInside];
   [buttons addArrangedSubview:button];
  }
  UIStackView *words=(UIStackView *)cell.mybDetailLabel.superview;
  if([words isKindOfClass:UIStackView.class]){[words addArrangedSubview:buttons];[words setCustomSpacing:8 afterView:cell.mybDetailLabel];}
 }
 // Two buttons side by side, same look as the three above: on the left "Disable MYbloXX®" (blocking steps aside for this app, nothing else changes),
 // on the right "Enable SuperSpeed Ads" (which also steps blocking aside). Amber while on.
 {
  UIStackView *words=(UIStackView *)cell.mybDetailLabel.superview;
  if([words isKindOfClass:UIStackView.class]){
   BOOL speedyOn=[self.bypass[[@"enabled-" stringByAppendingString:bid]] boolValue],pausedOn=speedyOn||[self.bypass[[@"pause-" stringByAppendingString:bid]] boolValue];
   UIColor *amber=MBXToneColor(MBXToneAmber);
   UIStackView *pair=[UIStackView new];pair.axis=UILayoutConstraintAxisHorizontal;pair.distribution=UIStackViewDistributionFillEqually;pair.spacing=6;pair.tag=9187;
   [pair.heightAnchor constraintEqualToConstant:30].active=YES;
   NSArray *titles=@[pausedOn?@"MYbloXX® Off":@"Disable MYbloXX®",speedyOn?@"SuperSpeed Ads On":@"Enable SuperSpeed Ads"],*symbols=@[@"power",@"hare.fill"],*states=@[@(pausedOn),@(speedyOn)];
   NSArray *speech=@[@", disable MYbloXX® in this app",@", enable SuperSpeed Ads"];
   __weak typeof(self) weakSelf=self;
   for(NSInteger i=0;i<2;i++){
    BOOL on=[states[i] boolValue];
    UIButton *button=[UIButton buttonWithType:UIButtonTypeCustom];
    button.layer.cornerRadius=9;button.layer.cornerCurve=kCACornerCurveContinuous;button.layer.borderWidth=on?1:0;button.layer.borderColor=[amber colorWithAlphaComponent:.55].CGColor;
    button.backgroundColor=on?[amber colorWithAlphaComponent:.22]:[UIColor colorWithWhite:1 alpha:.07];
    UIButtonConfiguration *config=[UIButtonConfiguration plainButtonConfiguration];
    config.image=[UIImage systemImageNamed:symbols[i] withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:10 weight:UIImageSymbolWeightSemibold]];config.imagePadding=4;
    config.contentInsets=NSDirectionalEdgeInsetsMake(0,4,0,4);config.baseForegroundColor=on?amber:MBXMuted();
    config.attributedTitle=[[NSAttributedString alloc] initWithString:titles[i] attributes:@{NSFontAttributeName:MBXFont(10,UIFontWeightSemibold)}];
    button.configuration=config;button.titleLabel.adjustsFontSizeToFitWidth=YES;button.titleLabel.minimumScaleFactor=.7;
    button.accessibilityLabel=[app[@"name"] stringByAppendingString:speech[i]];if(on)button.accessibilityTraits|=UIAccessibilityTraitSelected;
    NSInteger which=i;
    [button addAction:[UIAction actionWithHandler:^(__kindof UIAction *action){(void)action;[weakSelf toggleSide:which forApp:bid];}] forControlEvents:UIControlEventTouchUpInside];
    [pair addArrangedSubview:button];
   }
   [words addArrangedSubview:pair];
   if(words.arrangedSubviews.count>=2)[words setCustomSpacing:6 afterView:words.arrangedSubviews[words.arrangedSubviews.count-2]];
  }
 }
 return cell;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{[t deselectRowAtIndexPath:p animated:YES];}
// which 0: Disable MYbloXX (pause-<id>); 1: SuperSpeed Ads (enabled-<id>). Turning MYbloXX back on while SuperSpeed Ads is on turns SuperSpeed Ads off but keeps MYbloXX off, so the left button never changes more than it says.
- (void)toggleSide:(NSInteger)which forApp:(NSString *)bid{
 BOOL speedy=[self.bypass[[@"enabled-" stringByAppendingString:bid]] boolValue],paused=[self.bypass[[@"pause-" stringByAppendingString:bid]] boolValue];
 if(which==1)speedy=!speedy;
 else if(speedy){speedy=NO;paused=YES;}
 else paused=!paused;
 [self setBypass:speedy pause:paused forApp:bid];
}
- (void)setBypass:(BOOL)on pause:(BOOL)pause forApp:(NSString *)bid{
 if(!bid.length)return;NSString *file=BypassFile();
 NSDictionary *stored=[NSDictionary dictionaryWithContentsOfFile:file]?:@{};NSMutableDictionary *current=[MBXAppControlChoices(stored) mutableCopy];if(stored[@"Uninstalling"])current[@"Uninstalling"]=stored[@"Uninstalling"];current[[@"enabled-" stringByAppendingString:bid]]=@(on);current[[@"pause-" stringByAppendingString:bid]]=@(pause);
 if(![current writeToFile:file atomically:YES]){MBXMessage(self,@"Couldn’t Save",@"Your previous app choices are unchanged.");return;}
 self.bypass=current;notify_post("one.myxxdev.mybloxx.speedyads.changed");[self refreshFilesBackup];
 [self silentHelper:@[@"adsfilter"] completion:^(int rc){if(rc)MBXMessage(self,@"Saved, Acceleration Not Applied",[NSString stringWithFormat:@"Your choice is saved, but the app list could not be updated (error %d). Tap Repair and try again.",rc]);}];
 [self.tableView reloadData];
}
- (void)choose:(NSInteger)choice forApp:(NSString *)bid name:(NSString *)name{
 __weak typeof(self) weak=self;
 MBXApplyNetworkChoice(bid,choice,^(BOOL ok,NSString *detail){
  typeof(self) me=weak;if(!me)return;
  if(ok){
   me.choices[bid]=@(choice);[me.tableView reloadData];
   if(choice==0)MBXMessage(me,@"No Internet",[NSString stringWithFormat:@"%@ is switched off. If it can still reach the internet, close it and open it again.",name]);
   return;
  }
  [me reloadApps];
  MBXMessage(me,@"Couldn’t change it",[NSString stringWithFormat:@"iOS did not accept the change for %@. Its choice is unchanged. (%@)",name,detail.length?detail:@"no reason given"]);
 });
}
@end

// ---- App Lock & Previews --------------------------------------------------------------------------------------------------------------------
// One list of apps, two buttons under each (used by App Lock & Previews and by Notification Privacy).
@interface MBXAppChoicePicker:MBXLockAppPicker
@property(nonatomic,copy) NSString *keyA,*labelA,*keyB,*labelB,*iconA,*iconB;
@end
@implementation MBXAppChoicePicker
- (NSString *)sectionHeaderTitle:(NSInteger)s{(void)s;return @"YOUR APPS";}
- (BOOL)isOn:(NSString *)key app:(NSString *)bid{NSArray *l=self.config[key];return [l isKindOfClass:NSArray.class]&&[l containsObject:bid];}
- (void)afterTurningOn:(NSString *)key app:(NSDictionary *)app{(void)key;(void)app;}
// After a choice is saved: App Lock tells the helper which apps load it (a filter file, so this must run right after every change).
- (void)applyChange:(NSString *)key app:(NSDictionary *)app turnedOn:(BOOL)on{
 (void)key;(void)app;(void)on;
 if(self.configPath)return;
 [self silentHelper:@[@"adsfilter"] completion:^(int rc){if(rc)MBXMessage(self,@"Saved, Not Applied",[NSString stringWithFormat:@"Your choice is saved, but MYbloXX® One. could not update which apps load App Lock (error %d). Use Repair MYbloXX® One. and try again.",rc]);}];
}
- (void)flip:(NSString *)key app:(NSDictionary *)app{
 NSString *bid=app[@"id"];if(!bid.length||!MBXLockEligible(bid))return;
 NSMutableDictionary *config=[self.config mutableCopy];id old=config[key];NSMutableArray *list=[old isKindOfClass:NSArray.class]?[old mutableCopy]:[NSMutableArray array];
 BOOL turnOn=![list containsObject:bid];if(turnOn)[list addObject:bid];else [list removeObject:bid];config[key]=list;
 BOOL ok=self.configPath?[config writeToFile:self.configPath atomically:YES]:LockSave(config);
 if(!ok){MBXMessage(self,@"Couldn’t Save",@"Your previous choices are unchanged.");return;}
 [self.tableView reloadData];[self applyChange:key app:app turnedOn:turnOn];if(turnOn)[self afterTurningOn:key app:app];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 if(self.placeholder)return [super tableView:t cellForRowAtIndexPath:p];
 NSDictionary *app=self.filtered[p.row];NSString *bid=app[@"id"];
 MBXPrismCell *cell=[MBXPrismCell cellForTable:t];MBXClearChoiceViews(cell);
 BOOL a=[self isOn:self.keyA app:bid],b=[self isOn:self.keyB app:bid];
 cell.mybTitleLabel.text=app[@"name"];cell.mybTitleLabel.numberOfLines=2;
 cell.mybDetailLabel.text=(a&&b)?[NSString stringWithFormat:@"%@ and %@",self.labelA,self.labelB]:a?self.labelA:b?self.labelB:@"Nothing chosen";
 cell.mybIconView.image=[UIImage systemImageNamed:(a||b)?self.iconA:@"app"];cell.tone=(a||b)?MBXToneViolet:MBXToneSlate;
 UIImage *icon=LockIcon(bid);if(icon)cell.mybAppIcon=icon;
 cell.mybAccessoryView=nil;cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];
 __weak typeof(self) weak=self;
 MBXAddChoiceButtons(cell,@[
  @{@"title":self.labelA,@"on":@(a),@"handler":^{[weak flip:weak.keyA app:app];}},
  @{@"title":self.labelB,@"on":@(b),@"handler":^{[weak flip:weak.keyB app:app];}}],MBXToneViolet);
 return cell;
}
@end

@interface MBXAppLockController:MBXAppChoicePicker @end
@implementation MBXAppLockController
- (void)viewDidLoad{
 self.pageTitle=@"App Lock & Previews";self.pageDetail=MBXBiometryWords(@"Lock an app until Face ID opens it, and hide its preview in the app switcher. Pick either or both. A hidden preview does not stop screenshots or screen recording.");
 self.keyA=@"AppLockApps";self.labelA=@"Lock App";self.iconA=@"lock.fill";self.keyB=@"AppLockPreviewApps";self.labelB=@"Hide Preview";self.iconB=@"rectangle.on.rectangle.slash";
 [super viewDidLoad];
}
- (NSString *)sectionFooterTitle:(NSInteger)s{(void)s;if(self.placeholder)return @"";return @"A locked app is covered each time you leave it. A change works the next time the app opens.";}
- (void)viewWillAppear:(BOOL)animated{
 [super viewWillAppear:animated];
 // App Lock is simply on. Older installs may have it off or paused; make it match, and let Face ID fall back to the passcode so nobody is locked out.
 NSMutableDictionary *config=[LockConfig() mutableCopy];BOOL change=NO;
 if(![config[@"AppLockEnabled"] boolValue]){config[@"AppLockEnabled"]=@YES;change=YES;}
 if(config[@"AppLockPausedUntil"]){[config removeObjectForKey:@"AppLockPausedUntil"];change=YES;}
 if(!config[@"AppLockPasscodeFallback"]){config[@"AppLockPasscodeFallback"]=@YES;change=YES;}
 if(change){LockSave(config);[self silentHelper:@[@"adsfilter"] completion:^(__unused int rc){}];}
}
@end

// ---- Notification Privacy ------------------------------------------------------------------------------------------------------------------
// Each app has two buttons that really change the app's own iOS notification setting, no trip to Settings needed. Hide Preview turns Show Previews off for the
// app. Silence Alerts turns only the notification sound off, and leaves banners, Lock Screen and Notification Center as they were. What each app was set to is
// saved first and put back exactly when the button is turned off. Calls, emergency alerts and system notifications are never listed or touched.
@interface MBXNotifPrivacyController:MBXAppChoicePicker @end
@implementation MBXNotifPrivacyController
- (void)viewDidLoad{
 self.configPath=NotifFile();self.pageTitle=@"Notification Privacy";self.pageDetail=@"Hide what an app's notifications say, or make an app's alerts silent. It takes effect right away.";
 self.keyA=@"NotifHidePreviewApps";self.labelA=@"Hide Preview";self.iconA=@"eye.slash.fill";self.keyB=@"NotifSilenceApps";self.labelB=@"Silence Alerts";self.iconB=@"bell.slash.fill";
 [super viewDidLoad];
}
- (NSString *)sectionFooterTitle:(NSInteger)s{(void)s;if(self.placeholder)return @"";return @"Hide Preview hides what a message says. Silence Alerts only turns the sound off. Switch a button off to put the app back as it was.";}
- (void)applyChange:(NSString *)key app:(NSDictionary *)app turnedOn:(BOOL)on{
 NSString *bundle=app[@"id"];BOOL hide=[key isEqual:@"NotifHidePreviewApps"];
 double started=NSDate.date.timeIntervalSince1970;notify_post(MBX_NOTIF_NOTIFY);
 __weak typeof(self) weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3.0*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  typeof(self) me=weak;if(!me)return;
  NSDictionary *status=[NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/NotifStatus.plist")];
  BOOL fresh=[status[@"time"] doubleValue]>=started-1;
  NSString *result=fresh?status[@"apps"][bundle][hide?@"preview":@"quiet"]:nil;
  if(fresh&&![result isEqual:@"failed"])return;                                   // applied (or nothing to change)
  // iOS did not take it: put the button back so the screen never claims something that is not true.
  NSMutableDictionary *config=[[NSDictionary dictionaryWithContentsOfFile:NotifFile()] mutableCopy]?:[NSMutableDictionary dictionary];
  NSMutableArray *list=[config[key] mutableCopy]?:[NSMutableArray array];if(on)[list removeObject:bundle];else if(![list containsObject:bundle])[list addObject:bundle];
  config[key]=list;[config writeToFile:NotifFile() atomically:YES];[me.tableView reloadData];
  MBXMessage(me,fresh?@"Couldn’t Change It":@"Not Applied Yet",fresh?[NSString stringWithFormat:@"iOS did not accept the change for %@. Nothing was changed.",app[@"name"]]:@"MYbloXX® One. could not reach the notification service. Respring, then try again.");
 });
}
@end
