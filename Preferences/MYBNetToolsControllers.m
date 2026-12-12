#import "MYBMenuBase.h"
#import "MYBDesign.h"
#import "../Shared/MYBNetOff.h"
#import "../Shared/MYBNetCounters.h"
#import "../Shared/MYBNetMonitor.h"
#import "../Shared/MYBDNSServer.h"
#import <notify.h>
#import <objc/message.h>

// The network tools that sit under Network Pulse: Apps (how much each app used), Connections (what apps connected to), This Network (devices on the Wi-Fi) and
// Blocked Servers. Net Guard collects everything (Shared/MYBNetMonitor.h lists its files); these screens only read it, and Blocked Servers writes its own list.

// ---- shared helpers ----------------------------------------------------------------------------------------------------------------------
static NSDictionary *MYBToolsExecMap(void){
 static NSDictionary *map;static NSTimeInterval at;
 NSTimeInterval now=NSDate.date.timeIntervalSince1970;if(map&&now-at<120)return map;
 NSMutableDictionary *m=[NSMutableDictionary dictionary];Class cls=NSClassFromString(@"LSApplicationWorkspace");
 SEL ws=NSSelectorFromString(@"defaultWorkspace"),all=NSSelectorFromString(@"allApplications");
 id workspace=[cls respondsToSelector:ws]?((id(*)(id,SEL))objc_msgSend)(cls,ws):nil;
 if([workspace respondsToSelector:all])for(id app in ((id(*)(id,SEL))objc_msgSend)(workspace,all)){
  @try{
   NSString *exec=[app valueForKey:@"bundleExecutable"],*bid=[app valueForKey:@"applicationIdentifier"],*name=[app valueForKey:@"localizedName"];
   if([exec isKindOfClass:NSString.class]&&exec.length&&[bid isKindOfClass:NSString.class]&&!m[exec])m[exec]=@{@"id":bid,@"name":[name isKindOfClass:NSString.class]&&name.length?name:bid};
  }@catch(NSException *e){(void)e;}
 }
 map=m;at=now;return map;
}
static NSString *MYBToolsAgo(double t){
 double s=NSDate.date.timeIntervalSince1970-t;if(s<0)s=0;
 if(s<60)return @"just now";if(s<3600)return [NSString stringWithFormat:@"%d min ago",(int)(s/60)];
 if(s<86400)return [NSString stringWithFormat:@"%d h ago",(int)(s/3600)];return [NSString stringWithFormat:@"%d d ago",(int)(s/86400)];
}
static UIView *MYBToolsSegmentHero(UIView *badge,UISegmentedControl *control){
 UIView *outer=[UIView new];control.translatesAutoresizingMaskIntoConstraints=NO;
 control.selectedSegmentTintColor=MYBAccent();
 [control setTitleTextAttributes:@{NSForegroundColorAttributeName:MYBMuted(),NSFontAttributeName:MYBFont(12,UIFontWeightSemibold)} forState:UIControlStateNormal];
 [control setTitleTextAttributes:@{NSForegroundColorAttributeName:UIColor.blackColor,NSFontAttributeName:MYBFont(12,UIFontWeightSemibold)} forState:UIControlStateSelected];
 UIView *holder=[UIView new];[holder addSubview:control];
 [NSLayoutConstraint activateConstraints:@[[control.leadingAnchor constraintEqualToAnchor:holder.leadingAnchor constant:MYBMargin],[control.trailingAnchor constraintEqualToAnchor:holder.trailingAnchor constant:-MYBMargin],[control.topAnchor constraintEqualToAnchor:holder.topAnchor],[control.bottomAnchor constraintEqualToAnchor:holder.bottomAnchor]]];
 UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[badge,holder]];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=14;stack.translatesAutoresizingMaskIntoConstraints=NO;
 [outer addSubview:stack];
 [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:outer.topAnchor],[stack.leadingAnchor constraintEqualToAnchor:outer.leadingAnchor],[stack.trailingAnchor constraintEqualToAnchor:outer.trailingAnchor constant:0],[stack.bottomAnchor constraintEqualToAnchor:outer.bottomAnchor constant:-6]]];
 return outer;
}
static NSDictionary *MYBToolsMonitorStatus(void){
 NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:MYBRuleFile(@"var/mobile/Library/MYbloXXOne/NetGuard.monitor.plist")];return [d isKindOfClass:NSDictionary.class]?d:@{};
}
static NSString *MYBToolsMonitorNote(void){
 NSDictionary *m=MYBToolsMonitorStatus();NSString *state=m[@"State"];
 if(!state)return @"The counter has not started yet. It starts with Net Guard. Restart your iPhone if this stays.";
 if([state isEqual:@"running"])return nil;
 if([state isEqual:@"starting"])return @"The counter is starting. Give it a minute.";
 NSString *reason=[m[@"Reason"] isKindOfClass:NSString.class]?m[@"Reason"]:@"";
 return [NSString stringWithFormat:@"The per-app counter is not available on this iPhone. %@",reason];
}
static void MYBToolsBlockServer(UIViewController *owner,NSString *address,void(^done)(void)){
 MYBConfirmWithButton(owner,@"Block This Server?",[NSString stringWithFormat:@"Every app will be stopped from connecting to %@. You can undo this under Blocked Servers.",address],@"Block",^{
  NSMutableArray *list=[MYBServersRead() mutableCopy];if(![list containsObject:address])[list addObject:address];
  if(MYBServersWrite(list)){notify_post(MYB_SERVERS_NOTIFY);if(done)done();}else MYBMessage(owner,@"Couldn’t save",@"The list was not changed.");
 });
}

// ---- Apps --------------------------------------------------------------------------------------------------------------------------------
@interface MYBNetAppsController : MYBMenuBase
@property(nonatomic,strong) UISegmentedControl *range;
@property(nonatomic,assign) NSInteger rangeIndex;
@property(nonatomic,strong) NSArray<NSDictionary *> *entries;
@end
@implementation MYBNetAppsController
- (NSString *)heroTitle{return @"Apps";}
- (NSString *)heroDetail{return @"Which apps used the data.";}
- (UIView *)makeHero{
 self.range=[[UISegmentedControl alloc] initWithItems:@[@"1 Hour",@"24 Hours",@"7 Days"]];self.range.selectedSegmentIndex=self.rangeIndex;
 [self.range addTarget:self action:@selector(rangeChanged:) forControlEvents:UIControlEventValueChanged];
 UIView *inner=MYBToolsSegmentHero(MYBHeroBadge(@"chart.bar.xaxis",MYBToneViolet,[self heroTitle],[self heroDetail]),self.range);
 return inner;
}
- (void)rangeChanged:(UISegmentedControl *)c{self.rangeIndex=c.selectedSegmentIndex;[self rebuildMenu];}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (void)rebuildMenu{
 self.title=@"Apps";
 NSDictionary *file=[NSDictionary dictionaryWithContentsOfFile:MYBNetAppsFile()];if(![file isKindOfClass:NSDictionary.class])file=@{};
 long now=(long)time(NULL);NSMutableDictionary<NSString *,NSMutableArray *> *sum=[NSMutableDictionary dictionary];
 NSDictionary *buckets=self.rangeIndex==0?file[@"Fives"]:file[@"Hours"];long span=self.rangeIndex==0?12:(self.rangeIndex==1?24:168),unit=self.rangeIndex==0?300:3600;
 if([buckets isKindOfClass:NSDictionary.class])for(NSString *key in buckets){
  long age=now/unit-key.longLongValue;if(age<0||age>=span)continue;NSDictionary *bucket=buckets[key];if(![bucket isKindOfClass:NSDictionary.class])continue;
  for(NSString *proc in bucket){
   NSArray *v=bucket[proc];if(![v isKindOfClass:NSArray.class]||v.count!=6)continue;
   NSMutableArray *t=sum[proc];if(!t){t=[NSMutableArray arrayWithObjects:@0,@0,@0,@0,@0,@0,nil];sum[proc]=t;}
   for(int i=0;i<6;i++)t[i]=@([t[i] unsignedLongLongValue]+[v[i] unsignedLongLongValue]);
  }
 }
 NSMutableArray *entries=[NSMutableArray array];NSDictionary *map=MYBToolsExecMap();
 for(NSString *proc in sum){
  NSArray *t=sum[proc];unsigned long long total=0;for(NSNumber *n in t)total+=n.unsignedLongLongValue;if(!total)continue;
  NSDictionary *app=map[proc];[entries addObject:@{@"proc":proc,@"name":app[@"name"]?:proc,@"id":app[@"id"]?:@"",@"t":t,@"total":@(total)}];
 }
 [entries sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [b[@"total"] compare:a[@"total"]];}];
 if(entries.count>60)[entries removeObjectsInRange:NSMakeRange(60,entries.count-60)];
 self.entries=entries;
 NSSet *off=[NSSet setWithArray:MYBNetOffRead()];
 NSMutableArray *rows=[NSMutableArray array];
 for(NSDictionary *e in entries){
  NSArray *t=e[@"t"];BOOL isOff=[off containsObject:e[@"id"]];
  NSString *detail=[NSString stringWithFormat:@"Wi-Fi ↓ %@ ↑ %@  ·  Cellular ↓ %@ ↑ %@%@",MYBBytesText([t[0] doubleValue]),MYBBytesText([t[1] doubleValue]),MYBBytesText([t[2] doubleValue]),MYBBytesText([t[3] doubleValue]),isOff?@"  ·  Off":@""];
  [rows addObject:@{@"title":e[@"name"],@"detail":detail,@"value":MYBBytesText([e[@"total"] doubleValue]),@"icon":[e[@"id"] length]?@"app.fill":@"gearshape.fill",@"accent":@YES,@"tone":@([e[@"id"] length]?MYBToneBlue:MYBToneSlate),@"meter":@[@([e[@"total"] doubleValue]/MAX(1.0,[[entries.firstObject objectForKey:@"total"] doubleValue]))],@"meterTones":@[@([e[@"id"] length]?MYBToneBlue:MYBToneSlate)]}];
 }
 NSString *note=MYBToolsMonitorNote();
 if(!rows.count)[rows addObject:@{@"title":note?@"Counter not ready":@"No traffic yet",@"detail":note?:@"Nothing was recorded in this period. Usage appears here as apps use the network.",@"icon":@"chart.bar.xaxis"}];
 // Used while the screen was locked: the same period, from the hourly totals that carry the lock state.
 NSMutableDictionary *lockedSum=[NSMutableDictionary dictionary];NSDictionary *lockedHours=file[@"LockedHours"];long lockedSpan=self.rangeIndex==0?1:(self.rangeIndex==1?24:168);
 if([lockedHours isKindOfClass:NSDictionary.class])for(NSString *key in lockedHours){
  long age=now/3600-key.longLongValue;if(age<0||age>=lockedSpan)continue;NSDictionary *bucket=lockedHours[key];if(![bucket isKindOfClass:NSDictionary.class])continue;
  for(NSString *proc in bucket){NSArray *v=bucket[proc];if([v isKindOfClass:NSArray.class]&&v.count==6)lockedSum[proc]=@([lockedSum[proc] unsignedLongLongValue]+[v[0] unsignedLongLongValue]);}
 }
 NSArray *lockedOrder=[lockedSum keysSortedByValueUsingComparator:^NSComparisonResult(NSNumber *a,NSNumber *b){return [b compare:a];}];
 NSMutableArray *lockedRows=[NSMutableArray array];
 for(NSString *proc in lockedOrder){
  if(lockedRows.count>=8)break;if(![lockedSum[proc] unsignedLongLongValue])continue;
  NSDictionary *app=map[proc];
  [lockedRows addObject:@{@"title":app[@"name"]?:proc,@"detail":@"Wi-Fi and cellular while the screen was locked",@"value":MYBBytesText([lockedSum[proc] doubleValue]),@"icon":@"moon.zzz.fill",@"accent":@YES,@"tone":@(MYBToneViolet)}];
 }
 NSMutableArray *sections=[NSMutableArray arrayWithObject:@{@"title":@"MOST DATA FIRST",@"rows":rows,@"footer":@"Counted by the system while apps use Wi-Fi and cellular, per app and period. System services show under their own names. Tap an app to set it to Off. The counter starts when Net Guard starts, so older use is not shown."}];
 if(lockedRows.count)[sections addObject:@{@"title":@"USED WHILE LOCKED",@"rows":lockedRows,@"footer":@"Data an app moved while the screen was locked, for the period above. Apps near the top here are working in the background."}];
 self.menuSections=sections;
 [self.tableView reloadData];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)p{
 [tableView deselectRowAtIndexPath:p animated:YES];
 if(p.section!=0||p.row>=(NSInteger)self.entries.count)return;
 NSDictionary *e=self.entries[(NSUInteger)p.row];NSString *bid=e[@"id"];
 if(!bid.length){MYBMessage(self,e[@"name"],@"This is a system service, not an app you can switch off here.");return;}
 if([MYBNetOffRead() containsObject:bid]){MYBMessage(self,e[@"name"],@"This app is already set to Off. Change it in App Controls.");return;}
 __weak typeof(self) weak=self;
 MYBConfirmWithButton(self,[NSString stringWithFormat:@"Disable Internet for %@?",e[@"name"]],@"It will not be able to use Wi-Fi or cellular until you change this in App Controls. Close it and open it again if it still connects.",@"Disable Internet",^{
  if(MYBNetOffSet(bid,YES))notify_post(MYB_NETOFF_NOTIFY);[weak rebuildMenu];
 });
}
@end

// ---- Connections ------------------------------------------------------------------------------------------------------------------------
@interface MYBNetConnectionsController : MYBMenuBase<UISearchResultsUpdating>
@property(nonatomic,strong) UISegmentedControl *filter;
@property(nonatomic,assign) NSInteger filterIndex;
@property(nonatomic,strong) UISearchController *search;
@property(nonatomic,strong) NSArray<NSDictionary *> *shown;
@end
@implementation MYBNetConnectionsController
- (NSString *)heroTitle{return @"Connections";}
- (NSString *)heroDetail{return @"What your apps connected to.";}
- (UIView *)makeHero{
 self.filter=[[UISegmentedControl alloc] initWithItems:@[@"Open",@"Recent"]];self.filter.selectedSegmentIndex=self.filterIndex;
 [self.filter addTarget:self action:@selector(filterChanged:) forControlEvents:UIControlEventValueChanged];
 return MYBToolsSegmentHero(MYBHeroBadge(@"point.3.connected.trianglepath.dotted",MYBToneBlue,[self heroTitle],[self heroDetail]),self.filter);
}
- (void)viewDidLoad{
 [super viewDidLoad];
 self.search=[[UISearchController alloc] initWithSearchResultsController:nil];self.search.searchResultsUpdater=self;self.search.obscuresBackgroundDuringPresentation=NO;self.search.searchBar.placeholder=@"Find an app or address";
 self.navigationItem.searchController=self.search;self.navigationItem.hidesSearchBarWhenScrolling=NO;self.definesPresentationContext=YES;
 self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"Export" style:UIBarButtonItemStylePlain target:self action:@selector(exportCSV)];
}
- (void)updateSearchResultsForSearchController:(UISearchController *)s{(void)s;[self rebuildMenu];}
- (void)filterChanged:(UISegmentedControl *)c{self.filterIndex=c.selectedSegmentIndex;[self rebuildMenu];}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (NSArray<NSDictionary *> *)loadAll{
 NSDictionary *file=[NSDictionary dictionaryWithContentsOfFile:MYBNetAppsFile()];id list=[file isKindOfClass:NSDictionary.class]?file[@"Connections"]:nil;
 NSMutableArray *out=[NSMutableArray array];if([list isKindOfClass:NSArray.class])for(id e in list)if([e isKindOfClass:NSDictionary.class])[out addObject:e];
 [out sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [b[@"Last"] compare:a[@"Last"]];}];return out;
}
- (void)rebuildMenu{
 self.title=@"Connections";
 NSDictionary *map=MYBToolsExecMap();NSString *q=[self.search.searchBar.text?:@"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
 NSMutableArray *shown=[NSMutableArray array],*rows=[NSMutableArray array];
 for(NSDictionary *c in [self loadAll]){
  if(self.filterIndex==0&&![c[@"Open"] boolValue])continue;
  NSString *name=map[c[@"P"]][@"name"]?:c[@"P"];NSString *host=c[@"H"];
  if(q.length&&![name.lowercaseString containsString:q]&&![host containsString:q])continue;
  if(shown.count>=150)break;
  NSString *where=[c[@"I"] isEqual:@"wifi"]?@"Wi-Fi":([c[@"I"] isEqual:@"cell"]?@"Cellular":@"Other");
  NSString *address=[host containsString:@":"]?[NSString stringWithFormat:@"[%@]:%@",host,c[@"Port"]]:[NSString stringWithFormat:@"%@:%@",host,c[@"Port"]];
  [shown addObject:c];
  [rows addObject:@{@"title":name,@"detail":[NSString stringWithFormat:@"%@  ·  %@  ·  %@  ·  ↓ %@ ↑ %@  ·  %@",address,c[@"T"],where,MYBBytesText([c[@"Rx"] doubleValue]),MYBBytesText([c[@"Tx"] doubleValue]),[c[@"Open"] boolValue]?@"open":MYBToolsAgo([c[@"Last"] doubleValue])],@"icon":[c[@"Open"] boolValue]?@"arrow.left.arrow.right.circle.fill":@"clock.fill",@"accent":@YES,@"tone":@([c[@"Open"] boolValue]?MYBToneGreen:MYBToneSlate)}];
 }
 self.shown=shown;
 NSString *note=MYBToolsMonitorNote();
 if(!rows.count)[rows addObject:@{@"title":note?@"Counter not ready":(q.length?@"No match":@"Nothing here yet"),@"detail":note?:(self.filterIndex==0?@"No connection is open right now.":@"Connections appear here as apps use the network."),@"icon":@"point.3.connected.trianglepath.dotted"}];
 self.menuSections=@[@{@"title":self.filterIndex==0?@"OPEN NOW":@"MOST RECENT FIRST",@"rows":rows,@"footer":@"Shows the address each app connected to, not the website name: the system does not report names. Tap a connection to block that address for every app. Export saves the list as a file."}];
 [self.tableView reloadData];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)p{
 [tableView deselectRowAtIndexPath:p animated:YES];
 if(p.section!=0||p.row>=(NSInteger)self.shown.count)return;
 NSString *host=self.shown[(NSUInteger)p.row][@"H"];if(!host.length)return;
 MYBToolsBlockServer(self,host,nil);
}
- (void)exportCSV{
 NSMutableString *csv=[NSMutableString stringWithString:@"time,app,address,port,protocol,network,received_bytes,sent_bytes,open\n"];
 NSDateFormatter *f=[NSDateFormatter new];f.dateFormat=@"yyyy-MM-dd HH:mm:ss";
 for(NSDictionary *c in [self loadAll]){
  NSString *app=[c[@"P"] description]?:@"";app=[app stringByReplacingOccurrencesOfString:@"\"" withString:@"\"\""];
  [csv appendFormat:@"%@,\"%@\",%@,%@,%@,%@,%@,%@,%@\n",[f stringFromDate:[NSDate dateWithTimeIntervalSince1970:[c[@"First"] doubleValue]]],app,c[@"H"],c[@"Port"],c[@"T"],c[@"I"],c[@"Rx"],c[@"Tx"],[c[@"Open"] boolValue]?@"yes":@"no"];
 }
 NSString *path=[NSTemporaryDirectory() stringByAppendingPathComponent:@"MYbloXX-connections.csv"];
 if(![csv writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL]){MYBMessage(self,@"Couldn’t export",@"The file could not be written.");return;}
 UIActivityViewController *share=[[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:path]] applicationActivities:nil];
 share.popoverPresentationController.barButtonItem=self.navigationItem.rightBarButtonItem;
 [self presentViewController:share animated:YES completion:nil];
}
@end

// ---- This Network -----------------------------------------------------------------------------------------------------------------------
@interface MYBNetLanController : MYBMenuBase
@property(nonatomic,assign) BOOL scanning;
@property(nonatomic,assign) double scanStart;
@property(nonatomic,strong) NSTimer *poll;
@end
@implementation MYBNetLanController
- (NSString *)heroTitle{return @"This Network";}
- (NSString *)heroDetail{return @"Devices on the Wi-Fi you are joined to.";}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];[self.poll invalidate];self.poll=nil;}
- (void)dealloc{[self.poll invalidate];}
- (NSDictionary *)lan{NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:MYBNetLanFile()];return [d isKindOfClass:NSDictionary.class]?d:nil;}
- (void)rebuildMenu{
 self.title=@"This Network";
 NSDictionary *lan=[self lan];NSMutableArray *devices=[NSMutableArray array];
 if([lan[@"Devices"] isKindOfClass:NSArray.class])for(NSDictionary *d in lan[@"Devices"])if([d isKindOfClass:NSDictionary.class])[devices addObject:d];
 NSMutableArray *top=[NSMutableArray array];
 NSString *state=lan[@"State"];
 if([state isEqual:@"no-wifi"])[top addObject:@{@"title":@"Not on Wi-Fi",@"detail":@"Join a Wi-Fi network to see its devices.",@"icon":@"wifi.slash"}];
 else if([lan[@"Mine"] length])[top addObject:@{@"title":@"This iPhone",@"detail":lan[@"Mine"],@"icon":@"iphone",@"accent":@YES,@"tone":@(MYBToneBlue)}];
 [top addObject:@{@"title":self.scanning?@"Scanning…":(lan?@"Scan Again":@"Scan Network"),@"detail":self.scanning?@"This takes about ten seconds.":(lan?[NSString stringWithFormat:@"Last scan %@",MYBToolsAgo([lan[@"Time"] doubleValue])]:@"Finds the devices that answer on your Wi-Fi."),@"icon":@"dot.radiowaves.left.and.right",@"primary":@YES,@"action":self.scanning?@"":@"scanNow"}];
 NSMutableArray *rows=[NSMutableArray array];
 for(NSDictionary *d in devices){
  BOOL router=[d[@"Router"] boolValue],priv=[d[@"Private"] boolValue];NSString *name=d[@"Name"];
  NSString *title=router?@"Router":(name.length?name:d[@"IP"]);
  NSString *detail=[NSString stringWithFormat:@"%@  ·  %@%@",d[@"IP"],d[@"MAC"],priv&&!router?@"  ·  private Wi-Fi address":@""];
  [rows addObject:@{@"title":title,@"detail":detail,@"icon":router?@"wifi.router.fill":(priv?@"iphone.gen3":@"desktopcomputer"),@"accent":@YES,@"tone":@(router?MYBToneGreen:MYBToneViolet)}];
 }
 NSMutableArray *sections=[NSMutableArray arrayWithObject:@{@"title":@"SCAN",@"rows":top}];
 if(rows.count)[sections addObject:@{@"title":[NSString stringWithFormat:@"%lu DEVICES",(unsigned long)rows.count],@"rows":rows,@"footer":@"Only devices that answer on the network are listed, so a sleeping device can be missing. A private Wi-Fi address is what phones and laptops use to hide their real hardware address, so those cannot be recognised by it."}];
 else if(lan&&![state isEqual:@"no-wifi"])[sections addObject:@{@"title":@"DEVICES",@"rows":@[@{@"title":@"No other devices answered",@"detail":@"Try Scan Again in a moment.",@"icon":@"questionmark.circle"}]}];
 self.menuSections=sections;[self.tableView reloadData];
}
- (void)scanNow{
 if(self.scanning)return;
 self.scanning=YES;self.scanStart=NSDate.date.timeIntervalSince1970;[self rebuildMenu];
 notify_post(MYB_LAN_SCAN_NOTIFY);
 __weak typeof(self) weak=self;
 self.poll=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer){
  typeof(self) me=weak;if(!me){[timer invalidate];return;}
  double t=[[me lan][@"Time"] doubleValue],waited=NSDate.date.timeIntervalSince1970-me.scanStart;
  if(t>=me.scanStart||waited>30){
   [timer invalidate];me.poll=nil;me.scanning=NO;[me rebuildMenu];
   if(t<me.scanStart)MYBMessage(me,@"No answer",@"Net Guard did not answer the scan. Restart your iPhone and try again, or send NetGuard.log.");
  }
 }];
}
@end

// ---- Blocked Servers --------------------------------------------------------------------------------------------------------------------
@interface MYBNetServersController : MYBMenuBase
@end
@implementation MYBNetServersController
- (NSString *)heroTitle{return @"Blocked Servers";}
- (NSString *)heroDetail{return @"Addresses and websites no app can reach.";}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (void)rebuildMenu{
 self.title=@"Blocked Servers";
 NSDictionary *st=[NSDictionary dictionaryWithContentsOfFile:MYBNetStatusFile()];
 NSInteger active=[st[@"ServerRules"] integerValue],refused=[st[@"ServerRefused"] integerValue];
 NSArray *list=MYBServersRead();NSMutableArray *rows=[NSMutableArray array];
 for(NSString *s in list){
  int kind=0,prefix=0;MYBServerClean(s,&kind,&prefix);
  NSString *what=kind==1?@"Website name":([s containsString:@"/"]?@"Range of addresses":@"Address");
  [rows addObject:@{@"title":s,@"detail":what,@"icon":kind==1?@"globe":@"server.rack",@"accent":@YES,@"tone":@(MYBToneRose)}];
 }
 NSString *status=!list.count?@"Nothing is blocked.":(refused>0?[NSString stringWithFormat:@"%ld rule%@ active, %ld refused by iOS. Send NetGuard.log to the developer.",(long)active,active==1?@"":@"s",(long)refused]:[NSString stringWithFormat:@"%ld rule%@ active in Net Guard.",(long)active,active==1?@"":@"s"]);
 NSMutableArray *sections=[NSMutableArray arrayWithObject:@{@"title":@"ADD",@"rows":@[@{@"title":@"Add Server or Address",@"detail":@"A website name, an address, or a range such as 203.0.113.0/24",@"icon":@"plus.circle.fill",@"primary":@YES,@"action":@"addServer"}]}];
 [sections addObject:rows.count?@{@"title":@"BLOCKED",@"rows":rows,@"footer":[status stringByAppendingString:@" Swipe a row to remove it. Blocking applies to every app. A website name is looked up and all of its current addresses are blocked, again every fifteen minutes. Sites that share addresses with other sites on the same service may block those too. Pause Blocking on Network Pulse turns all of this off at once."]}:@{@"title":@"BLOCKED",@"rows":@[@{@"title":@"Nothing blocked",@"detail":status,@"icon":@"checkmark.shield.fill"}]}];
 self.menuSections=sections;[self.tableView reloadData];
}
- (void)addServer{
 UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Block a Server" message:@"Type a website name (example.com), an address, or a range (203.0.113.0/24)." preferredStyle:UIAlertControllerStyleAlert];
 [alert addTextFieldWithConfigurationHandler:^(UITextField *field){field.placeholder=@"example.com";field.autocapitalizationType=UITextAutocapitalizationTypeNone;field.autocorrectionType=UITextAutocorrectionTypeNo;field.keyboardType=UIKeyboardTypeURL;}];
 __weak typeof(self) weak=self;__weak UIAlertController *weakAlert=alert;
 [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
 [alert addAction:[UIAlertAction actionWithTitle:@"Block" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
  (void)a;typeof(self) me=weak;if(!me)return;
  NSString *clean=MYBServerClean(weakAlert.textFields.firstObject.text,NULL,NULL);
  if(!clean){MYBMessage(me,@"That isn’t usable",@"Use a website name like example.com, an address like 203.0.113.7, or a range like 203.0.113.0/24. Very wide ranges are not accepted.");return;}
  NSMutableArray *list=[MYBServersRead() mutableCopy];if([list containsObject:clean]){MYBMessage(me,@"Already blocked",clean);return;}
  if(list.count>=200){MYBMessage(me,@"List is full",@"Remove a server first.");return;}
  [list addObject:clean];
  if(MYBServersWrite(list)){notify_post(MYB_SERVERS_NOTIFY);[me rebuildMenu];dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(2*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[weak rebuildMenu];});}
  else MYBMessage(me,@"Couldn’t save",@"The list was not changed.");
 }]];
 [self presentViewController:alert animated:YES completion:nil];
}
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)p{(void)t;return p.section==1&&MYBServersRead().count>0;}
- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)p{
 (void)t;if(style!=UITableViewCellEditingStyleDelete||p.section!=1)return;
 NSMutableArray *list=[MYBServersRead() mutableCopy];if((NSUInteger)p.row>=list.count)return;
 [list removeObjectAtIndex:(NSUInteger)p.row];
 if(MYBServersWrite(list)){notify_post(MYB_SERVERS_NOTIFY);[self rebuildMenu];__weak typeof(self) weak=self;dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(2*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[weak rebuildMenu];});}
}
@end

// ---- DNS Servers ------------------------------------------------------------------------------------------------------------------------
@interface MYBNetDNSController : MYBMenuBase
@property(nonatomic,strong) NSTimer *poll;
@property(nonatomic,assign) double requestedAt;
@end
@implementation MYBNetDNSController
static NSArray<NSDictionary *> *MYBDNSProviders(void){
 return @[
  @{@"name":@"Cloudflare 1.1.1.1",@"short":@"Cloudflare",@"detail":@"Fast, privacy-focused",@"url":@"https://cloudflare-dns.com/dns-query",@"addresses":@[@"1.1.1.1",@"1.0.0.1",@"2606:4700:4700::1111",@"2606:4700:4700::1001"]},
  @{@"name":@"Google Public DNS",@"short":@"Google",@"detail":@"Widely available",@"url":@"https://dns.google/dns-query",@"addresses":@[@"8.8.8.8",@"8.8.4.4",@"2001:4860:4860::8888",@"2001:4860:4860::8844"]},
  @{@"name":@"Quad9 (secured)",@"short":@"Quad9",@"detail":@"Blocks known malicious sites",@"url":@"https://dns.quad9.net/dns-query",@"addresses":@[@"9.9.9.9",@"149.112.112.112",@"2620:fe::fe",@"2620:fe::9"]}];
}
- (NSString *)heroTitle{return @"DNS Servers";}
- (NSString *)heroDetail{return @"Encrypted DNS for every network, in one tap.";}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];[self.poll invalidate];self.poll=nil;}
- (void)dealloc{[self.poll invalidate];}
- (NSDictionary *)status{NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:MYBDNSServerStatusFile()];return [d isKindOfClass:NSDictionary.class]?d:nil;}
- (void)rebuildMenu{
 self.title=@"DNS Servers";
 NSDictionary *st=[self status];NSString *state=st[@"State"],*who=st[@"Provider"],*detail=st[@"Detail"];
 NSString *line=@"Not set. The network’s own DNS is used.";NSString *icon=@"circle.dashed";MYBTone tone=MYBToneSlate;
 if([state isEqual:@"working"]){line=@"Asking iOS…";icon=@"hourglass";tone=MYBToneAmber;}
 else if([state isEqual:@"enabled"]){line=[NSString stringWithFormat:@"On: %@ answers every lookup, on Wi-Fi and cellular.",who];icon=@"checkmark.shield.fill";tone=MYBToneGreen;}
 else if([state isEqual:@"saved"]){line=[NSString stringWithFormat:@"Saved: %@. iOS asks you to switch it on once. Open Settings > General > VPN & Device Management > DNS and choose it.",who];icon=@"exclamationmark.shield.fill";tone=MYBToneAmber;}
 else if([state isEqual:@"off"]){line=@"Turned off. The network’s own DNS is used.";}
 else if([state isEqual:@"unsupported"]){line=[@"Not available on this iPhone. " stringByAppendingString:detail?:@""];icon=@"xmark.shield.fill";tone=MYBToneRose;}
 else if([state isEqual:@"error"]){line=[@"iOS refused. " stringByAppendingString:detail?:@""];icon=@"xmark.shield.fill";tone=MYBToneRose;}
 NSMutableArray *rows=[NSMutableArray array];
 for(NSDictionary *p in MYBDNSProviders())[rows addObject:@{@"title":p[@"name"],@"detail":p[@"detail"],@"icon":@"lock.shield.fill",@"accent":@YES,@"tone":@(MYBToneBlue),@"provider":p[@"short"],@"action":@"choose"}];
 [rows addObject:@{@"title":@"Your Own Server",@"detail":@"A DNS-over-HTTPS address you provide",@"icon":@"slider.horizontal.3",@"accent":@YES,@"tone":@(MYBToneViolet),@"provider":@"custom",@"action":@"choose"}];
 self.menuSections=@[
  @{@"title":@"STATUS",@"rows":@[@{@"title":@"Encrypted DNS",@"detail":line,@"icon":icon,@"accent":@YES,@"tone":@(tone)}]},
  @{@"title":@"CHOOSE A SERVER",@"rows":rows,@"footer":@"This asks iOS for the same setting a DNS profile creates, without installing a profile. Apps that use their own encrypted DNS ignore it. The existing DNS Profiles still work as before."},
  @{@"title":@"TURN OFF",@"rows":@[@{@"title":@"Use the Network’s DNS",@"detail":@"Removes the setting MYbloXX® One. made",@"icon":@"arrow.uturn.backward.circle.fill",@"accent":@YES,@"tone":@(MYBToneSlate),@"provider":@"off",@"action":@"choose"}]}];
 [self.tableView reloadData];
}
- (void)send:(NSDictionary *)request{
 if(![request writeToFile:MYBDNSServerRequestFile() atomically:YES]){MYBMessage(self,@"Couldn’t send",@"The request could not be saved. Restart your iPhone and try again.");return;}
 [[NSFileManager defaultManager] setAttributes:@{NSFilePosixPermissions:@0666} ofItemAtPath:MYBDNSServerRequestFile() error:NULL];
 self.requestedAt=NSDate.date.timeIntervalSince1970;notify_post(MYB_DNS_SERVER_NOTIFY);
 [@{@"State":@"working",@"Provider":request[@"Provider"]?:@"",@"Detail":@"",@"Time":@(self.requestedAt)} writeToFile:MYBDNSServerStatusFile() atomically:YES];[self rebuildMenu];
 __weak typeof(self) weak=self;[self.poll invalidate];
 self.poll=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer){
  typeof(self) me=weak;if(!me){[timer invalidate];return;}
  NSDictionary *st=[me status];BOOL done=st&&![st[@"State"] isEqual:@"working"]&&[st[@"Time"] doubleValue]>=me.requestedAt;
  if(done||NSDate.date.timeIntervalSince1970-me.requestedAt>30){[timer invalidate];me.poll=nil;
   if(!done)[@{@"State":@"error",@"Provider":request[@"Provider"]?:@"",@"Detail":@"Net Guard did not answer. Restart your iPhone and try again.",@"Time":@(NSDate.date.timeIntervalSince1970)} writeToFile:MYBDNSServerStatusFile() atomically:YES];}
  [me rebuildMenu];
 }];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)p{
 [tableView deselectRowAtIndexPath:p animated:YES];
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];NSString *key=row[@"provider"];if(!key.length)return;
 if([key isEqual:@"off"]){[self send:@{@"Action":@"off",@"Provider":@"Network DNS"}];return;}
 if([key isEqual:@"custom"]){[self askCustom];return;}
 for(NSDictionary *prov in MYBDNSProviders())if([prov[@"short"] isEqual:key]){[self send:@{@"Action":@"on",@"Provider":prov[@"short"],@"URL":prov[@"url"],@"Addresses":prov[@"addresses"]}];return;}
}
- (void)askCustom{
 UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Your Own Server" message:@"The https address of the server, and its IP addresses separated by commas." preferredStyle:UIAlertControllerStyleAlert];
 [alert addTextFieldWithConfigurationHandler:^(UITextField *f){f.placeholder=@"https://dns.example.com/dns-query";f.keyboardType=UIKeyboardTypeURL;f.autocapitalizationType=UITextAutocapitalizationTypeNone;f.autocorrectionType=UITextAutocorrectionTypeNo;}];
 [alert addTextFieldWithConfigurationHandler:^(UITextField *f){f.placeholder=@"203.0.113.5, 203.0.113.6";f.autocapitalizationType=UITextAutocapitalizationTypeNone;f.autocorrectionType=UITextAutocorrectionTypeNo;}];
 __weak typeof(self) weak=self;__weak UIAlertController *weakAlert=alert;
 [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
 [alert addAction:[UIAlertAction actionWithTitle:@"Use" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
  (void)a;typeof(self) me=weak;if(!me)return;
  NSString *url=[weakAlert.textFields[0].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  NSMutableArray *addresses=[NSMutableArray array];
  for(NSString *piece in [weakAlert.textFields[1].text componentsSeparatedByString:@","]){
   NSString *t=[piece stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];int kind=0,prefix=0;
   NSString *clean=MYBServerClean(t,&kind,&prefix);if(clean&&kind!=1&&![clean containsString:@"/"])[addresses addObject:clean];
  }
  NSURL *u=[NSURL URLWithString:url];
  if(![u.scheme isEqual:@"https"]||!u.host.length||!addresses.count){MYBMessage(me,@"That isn’t usable",@"Use an https address and at least one IP address, for example 203.0.113.5.");return;}
  [me send:@{@"Action":@"on",@"Provider":u.host,@"URL":url,@"Addresses":addresses}];
 }]];
 [self presentViewController:alert animated:YES completion:nil];
}
@end
