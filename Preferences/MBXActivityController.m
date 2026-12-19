#import "MBXMenuBase.h"
#import "MBXDesign.h"
#import "MBXTips.h"
#import <objc/message.h>
#import "../Shared/MBXActivityLog.h"
#import "../Shared/MBXWebsiteRules.h"
#import "../Shared/MBXRuleStore.h"
#import "../Shared/MBXDNSWatch.h"
#import "../Shared/MBXActivityWhy.h"
// Activity: what MYbloXX® One. blocked in the last 24 hours, and what apps looked up and were allowed, broken down by app.
// Apps first: tap an app to see its domains, tap a domain to allow or block it. Everything stays on this iPhone and clears itself.
// Allowed domains come from the DNS watch: the lookup service notes which app asked for which name. It is on all the time and there is no proxy.

static NSCache<NSString *,UIImage *> *ActIcons(void){static NSCache *c;static dispatch_once_t once;dispatch_once(&once,^{c=[NSCache new];c.countLimit=120;});return c;}
// An installed app’s own icon (the same system call the app lists use); nil when there is none.
static UIImage *ActIcon(NSString *bundle){
 if(!bundle.length)return nil;UIImage *hit=[ActIcons() objectForKey:bundle];if(hit)return hit;
 Class ui=UIImage.class;SEL sel=NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");if(![ui respondsToSelector:sel])return nil;
 CGFloat scale=UIScreen.mainScreen.scale;UIImage *raw=((UIImage *(*)(id,SEL,id,int,CGFloat))objc_msgSend)(ui,sel,bundle,2,scale);if(!raw)return nil;
 UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat preferredFormat];format.scale=scale;format.opaque=NO;
 UIImage *icon=[[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(34,34) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context){(void)context;[raw drawInRect:CGRectMake(0,0,34,34)];}];
 if(icon)[ActIcons() setObject:icon forKey:bundle];return icon;
}
static NSString *ActAgo(double wall){
 double s=MAX(0,NSDate.date.timeIntervalSince1970-wall);if(s<60)return @"just now";if(s<3600)return [NSString stringWithFormat:@"%d min ago",(int)(s/60)];return [NSString stringWithFormat:@"%d hr ago",(int)(s/3600)];
}
static NSString *ActTimes(NSInteger n){return [NSString stringWithFormat:@"%ld %@",(long)n,n==1?@"time":@"times"];}
// What the row says, from the rules MYbloXX really uses (Shared/MBXActivityWhy.h), not from counts alone:
// @"temp-allow" | @"allowed-rule" | @"blocked-rule" | @"blocked-list" | @"seen-blocked" | @"allowed" | @"blocked".
// "seen-blocked": a name lookup was noted for a name the lists would block; that request did not pass through the blocker, so it is shown as Looked up, not as Allowed.
// A name that was only looked up (no request came through the blocker) is "Looked up", whatever the rules would say: the rule result is shown next to it as a rule match.
static NSString *ActStatusFromWhyL(NSString *why,NSInteger blocked,NSInteger allowed,NSInteger lookups){
 if(blocked==0&&allowed==0&&lookups>0)return @"looked-up";
 if([why isEqual:@"temp-allow"])return @"temp-allow";if([why isEqual:@"site-allow"]||[why isEqual:@"allow-rule"])return @"allowed-rule";if([why isEqual:@"block-rule"])return @"blocked-rule";
 if([why isEqual:@"list-block"])return (allowed>0&&blocked==0)?@"seen-blocked":@"blocked-list";
 return allowed>blocked?@"allowed":@"blocked";
}
static BOOL ActDNSWatching(void){return MBXDNSWatchAlive();}
static BOOL ActIsAllowedStatus(NSString *s){return [s hasPrefix:@"allowed"]||[s isEqual:@"temp-allow"]||[s isEqual:@"seen-blocked"]||[s isEqual:@"looked-up"];}
static NSString *ActStatusText(NSString *s){return [s isEqual:@"temp-allow"]?@"Allowed for now":[s isEqual:@"allowed-rule"]?@"Allowed by you":[s isEqual:@"blocked-rule"]?@"Blocked by you":ActIsAllowedStatus(s)?@"Allowed":@"Blocked";}

@interface MBXActivityBase:MBXMenuBase<UISearchResultsUpdating>
@property(nonatomic,strong) UISearchController *search;
@property(nonatomic,strong) UISegmentedControl *segment;
@property(nonatomic,strong) NSArray<UILabel *> *tileValues;
@property(nonatomic,strong) NSArray<NSDictionary *> *hosts;
@property(nonatomic,strong) NSDictionary *appIDs;
@property(nonatomic,strong) NSArray<NSString *> *allowRules,*blockRules;
@property(nonatomic,strong) NSDictionary *appliedRules,*webRules; // the saved lists and the website allows, as stored (applyRule writes from these, never from the merged view)
@property(nonatomic,copy) NSString *basePAC;@property(nonatomic,assign) BOOL basePACLoaded;
@property(nonatomic,strong) NSTimer *timer;
- (NSString *)heroSymbol;
- (MBXTone)heroTone;
- (void)tapTile:(NSInteger)index;
@end
@implementation MBXActivityBase
- (NSString *)heroEyebrow{return @"MYbloXX® One.";}
- (NSArray<NSString *> *)segmentTitles{return @[];}
- (NSArray<NSDictionary *> *)tileSpecs{return @[];}
- (NSArray<NSString *> *)tileValueTexts{return @[];}
- (NSString *)searchPlaceholder{return @"Search";}
- (NSInteger)tileSelection{return -1;} // the bright tile on a screen where the tiles pick the view; -1 where they only navigate
- (NSString *)query{return [[self.search.searchBar.text?:@"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];}
// The three summary tiles. Each one is a button: Activity opens the matching list, an app page switches to it.
- (void)tileTapped:(UITapGestureRecognizer *)tap{
 if(tap.state!=UIGestureRecognizerStateEnded)return;
 MBXPressPulse(tap.view);[[UIImpactFeedbackGenerator new] impactOccurred];
 [self tapTile:tap.view.tag-1000];
}
- (void)tapTile:(NSInteger)index{(void)index;}
- (UIView *)makeHero{
 UIView *hero=nil;UISegmentedControl *segment=nil;NSArray *values=nil;
 hero=MBXStatHero(self.heroSymbol,self.heroTone,self.heroTitle,self.heroDetail,self.tileSpecs,self.segmentTitles,self.segmentTitles.count?(self.segment?self.segment.selectedSegmentIndex:0):self.tileSelection,self,@selector(tileTapped:),@selector(segmentChanged),&values,&segment);
 self.tileValues=values;self.segment=segment;return hero;
}
- (NSString *)heroSymbol{return @"waveform.path.ecg";}
- (MBXTone)heroTone{return MBXToneViolet;}
- (void)updateTiles{NSArray *texts=self.tileValueTexts;for(NSUInteger i=0;i<self.tileValues.count&&i<texts.count;i++){MBXCountUp(self.tileValues[i],[texts[i] integerValue]);UIView *tile=[self.tableView.tableHeaderView viewWithTag:1000+i];if(tile)tile.accessibilityValue=texts[i];}if(!self.segmentTitles.count)MBXTileApplySelection(self.tableView.tableHeaderView,self.tileSelection);}
- (void)segmentChanged{[self rebuildMenu];}
- (void)loadSnapshot{
 self.hosts=MBXActivityList(MBXActivityFile(),MBXShieldWall());self.appIDs=MBXActivityAppIDs(MBXActivityFile())?:@{};
 NSDictionary *applied=[NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/AppliedRules.plist")]?:@{};
 NSDictionary *web=[NSDictionary dictionaryWithContentsOfFile:MBXWebsiteFile()]?:@{};
 self.appliedRules=applied;self.webRules=web;
 NSDictionary *eff=MBXEffectiveRulesLive(applied,web); // live temporary allows included, so a host allowed for 2 minutes is not shown as blocked
 self.allowRules=MBXRuleArray(eff[@"allowed"])?:@[];self.blockRules=MBXRuleArray(eff[@"blocked"])?:@[];
}
- (void)viewDidLoad{
 [super viewDidLoad];
 self.search=[[UISearchController alloc] initWithSearchResultsController:nil];self.search.searchResultsUpdater=self;self.search.obscuresBackgroundDuringPresentation=NO;self.search.searchBar.placeholder=self.searchPlaceholder;
 self.search.searchBar.autocapitalizationType=UITextAutocapitalizationTypeNone;self.search.searchBar.autocorrectionType=UITextAutocorrectionTypeNo;
 self.navigationItem.searchController=self.search;self.navigationItem.hidesSearchBarWhenScrolling=NO;self.definesPresentationContext=YES;
}
- (void)updateSearchResultsForSearchController:(UISearchController *)search{(void)search;[self rebuildMenu];}
- (void)viewWillAppear:(BOOL)animated{
 [super viewWillAppear:animated];self.basePACLoaded=NO;[self rebuildMenu];
 // Live: refreshes every few seconds while open, but not while typing in the search bar.
 __weak typeof(self) weak=self;[self.timer invalidate];
 self.timer=[NSTimer scheduledTimerWithTimeInterval:4 repeats:YES block:^(NSTimer *t){typeof(self) me=weak;if(!me){[t invalidate];return;}if(!me.search.isActive&&!me.presentedViewController)[me rebuildMenu];}];
}
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];[self.timer invalidate];self.timer=nil;}
// The mode's blocking list, loaded once per screen. nil when it cannot be read (the row then rests on the rules and the counts, and says so).
- (NSString *)modePAC{
 if(!self.basePACLoaded){
  self.basePACLoaded=YES;NSDictionary *state=[NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/State.plist")];
  self.basePAC=MBXWhyBasePAC(state[@"mode"],MBXMobileFile(@"/var/mobile/Library/MYbloXXOne"),jbroot(@"/usr/share/mybloxx-one/pacs"));
 }
 return self.basePAC;
}
- (NSString *)whyCodeForHost:(NSString *)host{return MBXWhyCode(host,self.appliedRules?:@{},self.webRules?:@{},[self modePAC]);}
- (NSDictionary *)domainRow:(NSDictionary *)h blocked:(NSInteger)blocked allowed:(NSInteger)allowed app:(NSString *)app{
 NSInteger lookups=[h[@"l"] integerValue];NSString *code=[self whyCodeForHost:h[@"host"]];
 NSString *status=ActStatusFromWhyL(code,blocked,allowed,lookups);BOOL ok=ActIsAllowedStatus(status);
 NSMutableArray *bits=[NSMutableArray arrayWithObject:ActStatusText(status)];
 NSInteger n=[status isEqual:@"looked-up"]?lookups:(ok?(allowed?:blocked):(blocked?:allowed));[bits addObject:ActTimes(n)];
 if(app.length)[bits addObject:app];
 [bits addObject:ActAgo([h[@"last"] doubleValue])];
 NSString *main=[self primaryApp:h],*bundle=main.length?self.appIDs[main]:nil;
 return @{@"title":h[@"host"],@"detail":[bits componentsJoinedByString:@" · "],@"icon":ok?@"checkmark.circle.fill":@"hand.raised.fill",@"accent":@YES,@"tone":@(ok?MBXToneGreen:MBXToneRose),@"bundle":bundle?:@"",@"action":@"host",@"status":status};
}
// The app that asked most for this website (its name only), so its icon can lead the row like it does in the apps list.
- (NSString *)primaryApp:(NSDictionary *)h{
 NSDictionary *apps=h[@"apps"];if(!apps.count)return @"";
 NSArray *sorted=[apps.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *x,NSString *y){NSInteger tx=[apps[x][@"b"] integerValue]+MBXActivityAllowedCount(apps[x]),ty=[apps[y][@"b"] integerValue]+MBXActivityAllowedCount(apps[y]);return tx==ty?[x compare:y]:(tx>ty?NSOrderedAscending:NSOrderedDescending);}];
 return sorted[0];
}
- (NSString *)topApp:(NSDictionary *)h{
 NSDictionary *apps=h[@"apps"];if(!apps.count)return @"";
 NSArray *sorted=[apps.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *x,NSString *y){NSInteger tx=[apps[x][@"b"] integerValue]+[apps[x][@"a"] integerValue],ty=[apps[y][@"b"] integerValue]+[apps[y][@"a"] integerValue];return tx==ty?[x compare:y]:(tx>ty?NSOrderedAscending:NSOrderedDescending);}];
 return sorted.count>1?[NSString stringWithFormat:@"%@ +%lu",sorted[0],(unsigned long)sorted.count-1]:sorted[0];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];
 UITableViewCell *cell=[super tableView:t cellForRowAtIndexPath:p];
 NSString *bundle=row[@"bundle"];
 if([cell isKindOfClass:MBXPrismCell.class]&&bundle.length){UIImage *icon=ActIcon(bundle);if(icon){((MBXPrismCell *)cell).mybAppIcon=icon;[(MBXPrismCell *)cell refreshContent];}}
 return cell;
}
// Same helper path as Custom Rules: it replaces both lists, so start from the live ones and change exactly one host.
- (void)applyRuleForHost:(NSString *)host allow:(BOOL)allow{
 NSMutableArray *blocked=[(MBXRuleArray(self.appliedRules[@"blocked"])?:@[]) mutableCopy],*allowed=[(MBXRuleArray(self.appliedRules[@"allowed"])?:@[]) mutableCopy]; // the saved lists only: website allows and temporary allows are not copied into them
 if(allow){[blocked removeObject:host];if(![allowed containsObject:host])[allowed addObject:host];}else{[allowed removeObject:host];if(![blocked containsObject:host])[blocked addObject:host];}
 __weak typeof(self) weak=self;
 [self runHelper:@[@"localcustom",[blocked componentsJoinedByString:@","],[allowed componentsJoinedByString:@","]] completion:^(int rc){
  typeof(self) me=weak;if(!me)return;
  if(rc)[me showMessage:allow?@"Not allowed":@"Not blocked" detail:[NSString stringWithFormat:@"Your previous rules were kept (error %d).",rc]];
  else{
   // Check that the rule really reached the matcher: read the lists back and ask the same matching the PAC uses what now decides this host.
   [me loadSnapshot];NSString *code=MBXWhyByRules(host,me.appliedRules?:@{},me.webRules?:@{});
   BOOL took=allow?([code isEqual:@"allow-rule"]||[code isEqual:@"site-allow"]||[code isEqual:@"temp-allow"]):[code isEqual:@"block-rule"];
   if(took)[me showMessage:allow?@"Allowed":@"Blocked" detail:allow?[NSString stringWithFormat:@"%@ can load now. Reload the page or app; it can take a moment to apply.",host]:[NSString stringWithFormat:@"%@ is blocked from now on. It can take a moment to apply.",host]];
   else [me showMessage:@"Saved, but another rule wins" detail:[NSString stringWithFormat:@"%@ is saved, but %@ decides this name first. Look in Custom Rules to change it.",host,[code isEqual:@"allow-rule"]||[code isEqual:@"site-allow"]?@"an Allow rule (or an allow from a blocked page)":[code isEqual:@"temp-allow"]?@"a temporary allow that ends on its own":@"a more specific rule"]];
  }
  [me rebuildMenu];
 }];
}
// Connection Inspector: what MYbloXX® One. actually saw for this domain, and why. Where the evidence is missing it says so instead of guessing.
- (void)offerRuleForHost:(NSString *)host status:(NSString *)status{
 __weak typeof(self) weak=self;
 NSDictionary *record=nil;for(NSDictionary *h in self.hosts)if([h[@"host"] isEqual:host]){record=h;break;}
 BOOL allowed=ActIsAllowedStatus(status);NSInteger b=[record[@"b"] integerValue],a=[record[@"a"] integerValue];
 NSString *code=[self whyCodeForHost:host];
 if([status isEqual:@"looked-up"])allowed=!([code isEqual:@"block-rule"]||[code isEqual:@"list-block"]); // offer the opposite of what the rules would do with the name
 if([status isEqual:@"looked-up"])a=[record[@"l"] integerValue];
 NSString *why=[status isEqual:@"temp-allow"]?@"Your temporary allow. It ends on its own.":[status isEqual:@"allowed-rule"]?([code isEqual:@"site-allow"]?@"An allow you made from a blocked page":@"Your Allow rule"):[status isEqual:@"blocked-rule"]?@"Your Block rule"
  :[status isEqual:@"looked-up"]?@"Only a name lookup was seen by the lookup watcher. No request came through the blocker, so MYbloXX® One. made no decision. The note beside Looked up shows what your rules and the current list would do with this name."
  :[status isEqual:@"seen-blocked"]?@"Only a name lookup was seen. The blocking list would block this name, but that request did not go through the blocker (an app using its own DNS, an app on Bypass Blocking, or traffic that is not web)."
  :[code isEqual:@"list-block"]?@"The blocking list of the current mode matched it."
  :[code isEqual:@"list-pass"]?@"Not blocked: none of your rules and no list of the current mode matched it."
  :allowed?@"Not blocked. The current lists could not be read here, so the reason is not known.":@"Blocked by MYbloXX® One. The current lists could not be read here, so which one is not known.";
 NSDictionary *apps=record[@"apps"];NSArray *names=[apps isKindOfClass:NSDictionary.class]?[apps.allKeys sortedArrayUsingSelector:@selector(compare:)]:@[];
 NSMutableArray *real=[NSMutableArray array];for(NSString *n in names)if(![n isEqual:@"Unknown app"])[real addObject:n];
 NSString *app=!real.count?@"App unknown":real.count==1?real[0]:[NSString stringWithFormat:@"%@ and %lu more",real[0],(unsigned long)real.count-1];
 NSMutableArray *facts=[NSMutableArray arrayWithObjects:@[@"Decision",ActStatusText(status)],@[@"Because",why],@[@"App",app],@[@"Seen",[NSString stringWithFormat:@"%@ · %@",ActTimes(allowed?(a?:b):(b?:a)),ActAgo([record[@"last"] doubleValue])]],nil];
 NSString *scope=allowed?@"Blocking adds a rule for the whole phone, every app, not only browsers. You can undo it in Custom Rules › Blocked Domains."
                         :@"Allowing adds a rule for the whole phone, every app, not only browsers. You can undo it in Custom Rules › Allowed Domains.";
 MBXShieldChoice(self,host,scope,facts,allowed?@"checkmark.shield.fill":@"hand.raised.fill",allowed?1:2,@[
  @{@"title":allowed?@"Block It":@"Allow It",@"style":@"primary",@"handler":^{[weak applyRuleForHost:host allow:!allowed];}},
  @{@"title":@"Cancel",@"style":@"cancel"}]);
}
@end

// One app’s domains.
@interface MBXActivityAppController:MBXActivityBase
@property(nonatomic,copy) NSString *appName;
@property(nonatomic,assign) NSInteger filter; // 0 all domains, 1 blocked, 2 allowed: chosen with the tiles
@end
@implementation MBXActivityAppController
- (NSString *)heroTitle{return self.appName?:@"App";}
- (NSString *)heroDetail{return @"The websites this app asked for. Tap one to allow or block it on the whole phone.";}
- (NSString *)heroSymbol{return @"app.badge.fill";}
- (MBXTone)heroTone{return MBXToneIndigo;}
- (NSString *)searchPlaceholder{return @"Find a domain";}
- (NSArray<NSString *> *)segmentTitles{return @[];} // the tiles pick the view; no second control repeats them
- (NSInteger)tileSelection{return self.filter==1?0:(self.filter==2?1:2);}
- (NSArray<NSDictionary *> *)tileSpecs{return @[@{@"label":@"Blocked",@"tone":@(MBXToneRose),@"symbol":@"xmark.circle.fill"},@{@"label":@"Allowed",@"tone":@(MBXToneGreen),@"symbol":@"checkmark.circle.fill"},@{@"label":@"Domains",@"tone":@(MBXToneViolet),@"symbol":@"globe"}];}
- (NSArray<NSString *> *)tileValueTexts{
 NSInteger b=0,a=0,sites=0;for(NSDictionary *h in self.hosts){NSDictionary *c=h[@"apps"][self.appName];if(!c)continue;b+=[c[@"b"] integerValue];a+=MBXActivityAllowedCount(c);sites++;}
 return @[[NSString stringWithFormat:@"%ld",(long)b],[NSString stringWithFormat:@"%ld",(long)a],[NSString stringWithFormat:@"%ld",(long)sites]];
}
// Tapping a tile shows that part of the list.
- (void)tapTile:(NSInteger)index{self.filter=index==0?1:(index==1?2:0);[self rebuildMenu];}
- (NSDictionary *)mybNavExtras{return @{@"filter":@(self.filter)};}
- (void)mybApplyNavExtras:(NSDictionary *)extras{NSInteger f=[extras[@"filter"] integerValue];if(f>=0&&f<=2&&f!=self.filter){self.filter=f;[self rebuildMenu];}}
- (void)rebuildMenu{
 self.title=self.appName?:@"App";[self loadSnapshot];[self updateTiles];
 NSString *q=self.query;NSInteger mode=self.filter;NSMutableArray *rows=[NSMutableArray array];
 for(NSDictionary *h in self.hosts){
  NSDictionary *c=h[@"apps"][self.appName];if(!c)continue;if(q.length&&![h[@"host"] containsString:q])continue;
  NSInteger b=[c[@"b"] integerValue],a=[c[@"a"] integerValue],l=[c[@"l"] integerValue];if((mode==1&&!b)||(mode==2&&!a&&!l))continue;
  [rows addObject:[self domainRow:h blocked:b allowed:a app:nil]];
 }
 if(!rows.count)rows=[@[@{@"title":q.length?@"No match":(mode==2?@"Nothing allowed yet":@"All quiet"),@"detail":q.length?@"No domain here matches that.":(mode==2?@"Allowed domains appear here while lookups are being watched.":@"Nothing from this app in the last 24 hours.")}] mutableCopy];
 self.menuSections=@[@{@"title":mode==1?@"BLOCKED DOMAINS":(mode==2?@"ALLOWED DOMAINS":@"DOMAINS"),@"rows":rows,@"footer":@"Allowing or blocking applies to the whole phone, not only this app."}];
 [self.tableView reloadData];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];if(self.busy)return;NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];
 if([row[@"action"] isEqual:@"host"])[self offerRuleForHost:row[@"title"] status:row[@"status"]];
}
@end

// Every blocked, or every allowed, domain from all apps in one list.
@interface MBXActivityDomainsController:MBXActivityBase
@property(nonatomic,assign) BOOL allowed; // NO: the blocked list. YES: the allowed list
@end
@implementation MBXActivityDomainsController
- (NSString *)heroTitle{return self.allowed?@"Allowed Domains":@"Blocked Domains";}
- (NSString *)heroDetail{return self.allowed?@"Everything your apps were allowed to reach. Tap a domain to block it.":@"Everything MYbloXX® One. blocked in the last 24 hours. Tap a domain to allow it.";}
- (NSString *)heroSymbol{return self.allowed?@"checkmark.circle.fill":@"hand.raised.fill";}
- (MBXTone)heroTone{return self.allowed?MBXToneGreen:MBXToneRose;}
- (NSString *)searchPlaceholder{return @"Find a domain or app";}
- (void)rebuildMenu{
 self.title=[self heroTitle];[self loadSnapshot];
 NSString *q=self.query;NSMutableArray *rows=[NSMutableArray array];
 if(self.allowed){
  // The one place allowed sites are listed: every app with its icon and how many allowed sites it reached. Tap an app for its sites.
  NSMutableDictionary *counts=[NSMutableDictionary dictionary],*sites=[NSMutableDictionary dictionary];
  for(NSDictionary *h in self.hosts){
   NSInteger a=[h[@"a"] integerValue],l=[h[@"l"] integerValue];if(!a&&!l)continue;
   NSDictionary *apps=h[@"apps"];
   for(NSString *name in (apps.count?apps.allKeys:@[@"Unknown app"])){
    NSDictionary *c=apps[name];NSInteger n=c?MBXActivityAllowedCount(c):(a?:l);if(n<=0)continue;
    counts[name]=@([counts[name] integerValue]+n);sites[name]=@([sites[name] integerValue]+1);
   }
  }
  NSArray *names=[counts keysSortedByValueUsingComparator:^NSComparisonResult(NSNumber *x,NSNumber *y){return [y compare:x];}];
  for(NSString *name in names){
   if(q.length&&![name.lowercaseString containsString:q]){BOOL hit=NO;for(NSDictionary *h in self.hosts)if(h[@"apps"][name]&&[h[@"host"] containsString:q]){hit=YES;break;}if(!hit)continue;}
   BOOL system=([name isEqual:@"iOS"]||[name isEqual:@"iOS system"]),unknown=[name isEqual:@"Unknown app"];NSString *bundle=self.appIDs[name];
   [rows addObject:@{@"title":name,@"detail":[NSString stringWithFormat:@"%ld allowed · %ld %@",(long)[counts[name] integerValue],(long)[sites[name] integerValue],[sites[name] integerValue]==1?@"site":@"sites"],@"icon":unknown?@"questionmark.circle.fill":(system?@"gearshape.fill":@"app.fill"),@"accent":@YES,@"tone":@(MBXToneGreen),@"bundle":bundle?:@"",@"action":@"allowedApp"}];
  }
  if(!rows.count)rows=[@[@{@"title":q.length?@"No match":@"All quiet",@"detail":q.length?@"Nothing in the last 24 hours matches that.":(ActDNSWatching()?@"Allowed sites are being watched and none have been seen yet.":@"Allowed sites are not being recorded right now.")}] mutableCopy];
  self.menuSections=@[@{@"title":@"ALLOWED · BY APP · LAST 24 HOURS",@"rows":rows,@"footer":@"Tap an app to see its allowed sites and block any of them."}];
  [self.tableView reloadData];return;
 }
 for(NSDictionary *h in self.hosts){
  NSInteger b=[h[@"b"] integerValue],a=[h[@"a"] integerValue],l=[h[@"l"] integerValue];if(self.allowed?(!a&&!l):!b)continue;
  BOOL match=!q.length||[h[@"host"] containsString:q];if(!match)for(NSString *app in h[@"apps"])if([app.lowercaseString containsString:q]){match=YES;break;}if(!match)continue;
  [rows addObject:[self domainRow:h blocked:self.allowed?0:b allowed:self.allowed?a:0 app:[self topApp:h]]];
 }
 NSMutableArray *sections=[NSMutableArray array];
 if(!rows.count)rows=[@[@{@"title":q.length?@"No match":@"All quiet",@"detail":q.length?@"Nothing in the last 24 hours matches that.":(self.allowed?(ActDNSWatching()?@"Allowed lookups are being watched and none have been seen yet.":@"Allowed lookups are not being recorded right now."):@"Nothing has been blocked yet.")}] mutableCopy];
 [sections addObject:@{@"title":self.allowed?@"ALLOWED · LAST 24 HOURS":@"BLOCKED · LAST 24 HOURS",@"rows":rows,@"footer":rows.count>1||[rows.firstObject[@"action"] length]?@"Tap a domain to change it.":@""}];
 self.menuSections=sections;[self.tableView reloadData];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];if(self.busy)return;NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];
 if([row[@"action"] isEqual:@"allowedApp"]){MBXActivityAppController *page=[MBXActivityAppController new];page.appName=row[@"title"];page.filter=2;[self.navigationController pushViewController:page animated:YES];return;}
 if([row[@"action"] isEqual:@"host"])[self offerRuleForHost:row[@"title"] status:row[@"status"]];
}
@end

// The Activity screen.
@interface MBXActivityController:MBXActivityBase
@property(nonatomic,assign) NSInteger appsSection;
- (NSInteger)webMode;
- (NSArray *)webSections;
@end
@implementation MBXActivityController
- (NSString *)heroTitle{return @"Activity";}
- (NSString *)heroDetail{return @"Website activity: what MYbloXX® One. blocked, which app asked, and rules you can change. A rule applies to the whole phone, not just one app.";}
- (NSString *)heroSymbol{return @"waveform.path.ecg";}
- (MBXTone)heroTone{return MBXToneViolet;}
- (NSString *)searchPlaceholder{return @"Find an app or domain";}
- (NSArray<NSString *> *)segmentTitles{return @[@"Apps",@"Domains"];}
- (NSArray<NSDictionary *> *)tileSpecs{return @[@{@"label":@"Blocked",@"tone":@(MBXToneRose),@"symbol":@"xmark.circle.fill"},@{@"label":@"Allowed",@"tone":@(MBXToneGreen),@"symbol":@"checkmark.circle.fill"},@{@"label":@"Apps",@"tone":@(MBXToneViolet),@"symbol":@"square.grid.2x2.fill"}];}
- (NSArray<NSString *> *)tileValueTexts{
 NSInteger b=0,a=0,apps=0;MBXActivityTotals(self.hosts,&b,&a,&apps);
 return @[[NSString stringWithFormat:@"%ld",(long)b],[NSString stringWithFormat:@"%ld",(long)a],[NSString stringWithFormat:@"%ld",(long)apps]];
}
// Blocked and Allowed open the full list of each; Apps jumps down to the apps.
- (void)tapTile:(NSInteger)index{
 if(index==2){
  if(self.segment.selectedSegmentIndex!=0){self.segment.selectedSegmentIndex=0;[self rebuildMenu];}
  NSInteger section=self.appsSection;
  if(section<(NSInteger)self.menuSections.count&&[self.menuSections[section][@"rows"] count])[self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:section] atScrollPosition:UITableViewScrollPositionTop animated:YES];
  return;
 }
 MBXActivityDomainsController *page=[MBXActivityDomainsController new];page.allowed=index==1;[self.navigationController pushViewController:page animated:YES];
}
- (NSInteger)webMode{return self.segment.selectedSegmentIndex;}
- (void)rebuildMenu{
 self.title=@"Activity";[self loadSnapshot];[self updateTiles];
 self.menuSections=[self webSections];[self.tableView reloadData];
}
// Everything the website activity list shows: the apps or the domains and Clear List Now.
// Protection Activity puts these under its own summary, so there is one activity screen.
- (NSArray *)webSections{
 NSString *q=self.query;NSMutableArray *sections=[NSMutableArray array];
 NSMutableArray *rows=[NSMutableArray array];NSString *header=nil,*footer=@"";
 if([self webMode]==0){
  header=@"APPS · LAST 24 HOURS";
  NSInteger peak=1;for(NSDictionary *app in MBXActivityApps(self.hosts))peak=MAX(peak,[app[@"b"] integerValue]+[app[@"a"] integerValue]);
  for(NSDictionary *app in MBXActivityApps(self.hosts)){
   NSString *name=app[@"name"];
   if(q.length&&![name.lowercaseString containsString:q]){BOOL siteMatch=NO;for(NSDictionary *h in self.hosts)if(h[@"apps"][name]&&[h[@"host"] containsString:q]){siteMatch=YES;break;}if(!siteMatch)continue;}
   NSInteger b=[app[@"b"] integerValue],a=[app[@"a"] integerValue],sites=[app[@"sites"] integerValue];
   NSMutableArray *bits=[NSMutableArray arrayWithObject:[NSString stringWithFormat:@"%ld blocked",(long)b]];[bits addObject:[NSString stringWithFormat:@"%ld allowed",(long)a]];[bits addObject:[NSString stringWithFormat:@"%ld %@",(long)sites,sites==1?@"domain":@"domains"]];
   NSString *bundle=self.appIDs[name];BOOL system=([name isEqual:@"iOS"]||[name isEqual:@"iOS system"]),unknown=[name isEqual:@"Unknown app"];
   [rows addObject:@{@"title":name,@"detail":[bits componentsJoinedByString:@" · "],@"icon":unknown?@"questionmark.circle.fill":(system?@"gearshape.fill":@"app.fill"),@"accent":@YES,@"tone":@(MBXToneSlate),@"bundle":bundle?:@"",@"action":@"app",@"meter":@[@((double)b/peak),@((double)a/peak)]}];
  }
  footer=rows.count?@"Tap an app to see its domains. “Safari & web pages” covers Safari and web pages shown inside apps. Some requests can’t be matched to an app.":@"";
 }else{
  header=@"DOMAINS · LAST 24 HOURS";
  for(NSDictionary *h in self.hosts){
   BOOL match=!q.length||[h[@"host"] containsString:q];if(!match)for(NSString *a in h[@"apps"])if([a.lowercaseString containsString:q]){match=YES;break;}if(!match)continue;
   [rows addObject:[self domainRow:h blocked:[h[@"b"] integerValue] allowed:[h[@"a"] integerValue] app:[self topApp:h]]];
  }
  footer=rows.count?@"Tap a domain to allow or block it.":@"";
 }
 if(!rows.count)rows=[@[@{@"title":q.length?@"No match":@"All quiet",@"detail":q.length?@"Nothing in the last 24 hours matches that.":@"Nothing has been blocked yet. Apps and domains show up here as MYbloXX® One. blocks them."}] mutableCopy];
 self.appsSection=sections.count;
 [sections addObject:@{@"title":header,@"rows":rows,@"footer":footer}];
 if(self.hosts.count&&!q.length)[sections addObject:@{@"title":@"",@"rows":@[@{@"title":@"Clear List Now",@"icon":@"trash",@"destructive":@YES,@"action":@"clear"}],
}];
 return sections;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];if(self.busy)return;
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];NSString *action=row[@"action"];
 if([action isEqual:@"clear"]){__weak typeof(self) weak=self;MBXConfirmDestructive(self,@"Clear the list?",@"The list is cleared now. It keeps filling as domains are blocked.",@"Clear",^{MBXActivityClear(MBXActivityFile());[weak rebuildMenu];});return;}
 if([action isEqual:@"app"]){MBXActivityAppController *page=[MBXActivityAppController new];page.appName=row[@"title"];[self.navigationController pushViewController:page animated:YES];return;}
 if([action isEqual:@"host"])[self offerRuleForHost:row[@"title"] status:row[@"status"]];
}
@end

// The Ad Blocking page shows the same app list under its own heading: what was blocked and allowed per app in the last 24 hours.
NSArray *MBXActivityRecentSections(void){
 MBXActivityController *source=[MBXActivityController new];[source loadSnapshot];
 NSArray *all=[source webSections];if(!all.count)return @[];
 NSMutableDictionary *section=[all.firstObject mutableCopy];
 section[@"title"]=@"RECENT ACTIVITY";
 NSArray *rows=section[@"rows"];if(rows.count>12)section[@"rows"]=[rows subarrayWithRange:NSMakeRange(0,12)];
 return @[section];
}
void MBXActivityDecorateCell(UITableViewCell *cell,NSDictionary *row){
 NSString *bundle=row[@"bundle"];
 if([cell isKindOfClass:MBXPrismCell.class]&&bundle.length){UIImage *icon=ActIcon(bundle);if(icon){((MBXPrismCell *)cell).mybAppIcon=icon;[(MBXPrismCell *)cell refreshContent];}}
}
void MBXActivityOpenApp(UINavigationController *nav,NSString *name){
 MBXActivityAppController *page=[MBXActivityAppController new];page.appName=name;[nav pushViewController:page animated:YES];
}

// Protection Activity is the same screen with calls and texts added, so it lives in this file and shares what the website list knows.
#define MBX_ACTIVITY_MERGED_BUILD 1
#include "MBXProtectionActivity.m"
