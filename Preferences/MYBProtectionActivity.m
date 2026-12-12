#import "MYBMenuBase.h"
#import "MYBDesign.h"
#import "../Shared/MYBConnectivity.h"
#import "../Shared/MYBBlockLog.h"
#import "../Shared/MYBActivityLog.h"
// Protection Activity: Web / Calls / Texts, from what really happened on this phone. Nothing here is sampled, estimated or sent anywhere.
//  - Websites: what the blocker stopped in the last 24 hours (that is all the website log keeps), by app.
//  - Calls and Texts: the on-device blocked log (up to 90 days). A call or text counts only when MYbloXX actually stopped it: a reported caller that rang
//    through is not in this log, so it can never be counted as blocked. Private Calls decisions are never logged, so they never appear here.
// Database size and personal rule counts live on the Call Screening and Message Filter overviews; this screen counts only actions.
static NSString *ActivityLogFile(void){return MYBMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.blocklog.plist");}

void MYBActivityToday(NSInteger *web,NSInteger *calls,NSInteger *texts){
 double start=[NSCalendar.currentCalendar startOfDayForDate:NSDate.date].timeIntervalSince1970,now=NSDate.date.timeIntervalSince1970;
 NSInteger c=0,t=0,w=0;
 for(NSDictionary *e in MYBBLVisible(YES,ActivityLogFile()))if([e[@"t"] doubleValue]>=start)c+=MAX(1,[e[@"n"] integerValue]);
 for(NSDictionary *e in MYBBLVisible(NO,ActivityLogFile()))if([e[@"t"] doubleValue]>=start)t+=MAX(1,[e[@"n"] integerValue]);
 for(NSDictionary *h in MYBActivityList(MYBActivityFile(),now))w+=[h[@"b"] integerValue];
 *web=w;*calls=c;*texts=t;
}
NSString *MYBActivitySummaryLine(void){
 double start=[NSCalendar.currentCalendar startOfDayForDate:NSDate.date].timeIntervalSince1970,now=NSDate.date.timeIntervalSince1970;
 NSInteger calls=0,texts=0,web=0;
 for(NSDictionary *e in MYBBLVisible(YES,ActivityLogFile()))if([e[@"t"] doubleValue]>=start)calls+=MAX(1,[e[@"n"] integerValue]);
 for(NSDictionary *e in MYBBLVisible(NO,ActivityLogFile()))if([e[@"t"] doubleValue]>=start)texts+=MAX(1,[e[@"n"] integerValue]);
 for(NSDictionary *h in MYBActivityList(MYBActivityFile(),now))web+=[h[@"b"] integerValue];
 if(!calls&&!texts&&!web)return @"Nothing stopped yet today";
 return [NSString stringWithFormat:@"%ld sites · %ld calls · %ld texts",(long)web,(long)calls,(long)texts];
}

@interface MYBBarChart:UIView
@property(nonatomic,copy) NSArray<NSNumber *> *values;
@property(nonatomic,copy) NSArray<NSString *> *labels;
@property(nonatomic,copy) NSString *summary;
- (void)reloadAnimated:(BOOL)animated;
@end
@implementation MYBBarChart{NSMutableArray<UIView *> *_bars;NSMutableArray<UILabel *> *_tags;}
- (instancetype)initWithFrame:(CGRect)frame{
 if((self=[super initWithFrame:frame])){_bars=[NSMutableArray array];_tags=[NSMutableArray array];self.isAccessibilityElement=YES;self.accessibilityTraits=UIAccessibilityTraitImage;}
 return self;
}
- (void)reloadAnimated:(BOOL)animated{
 for(UIView *v in _bars)[v removeFromSuperview];for(UIView *v in _tags)[v removeFromSuperview];[_bars removeAllObjects];[_tags removeAllObjects];
 NSInteger count=self.values.count;if(!count)return;
 double peak=1;for(NSNumber *n in self.values)peak=MAX(peak,n.doubleValue);
 [self layoutIfNeeded];CGFloat width=self.bounds.size.width,height=self.bounds.size.height,labelH=16,gap=count>14?2:6;
 CGFloat barW=MAX(3,(width-gap*(count-1))/count),plotH=height-labelH-4;
 for(NSInteger i=0;i<count;i++){
  CGFloat h=MAX(self.values[i].doubleValue>0?3:0,plotH*self.values[i].doubleValue/peak),x=i*(barW+gap);
  UIView *bar=[[UIView alloc] initWithFrame:CGRectMake(x,plotH-(animated&&!MYBReduceMotion()?0:h),barW,animated&&!MYBReduceMotion()?0:h)];
  bar.backgroundColor=self.values[i].doubleValue>0?MYBAccent():[UIColor.tertiaryLabelColor colorWithAlphaComponent:.4];bar.layer.cornerRadius=MIN(4,barW/2);
  bar.isAccessibilityElement=NO;[self addSubview:bar];[_bars addObject:bar];
  if(animated&&!MYBReduceMotion())[UIView animateWithDuration:.45 delay:.02*i options:UIViewAnimationOptionCurveEaseOut animations:^{bar.frame=CGRectMake(x,plotH-h,barW,h);} completion:nil];
  BOOL show=count<=8||i==0||i==count-1||i==count/2;
  if(show&&i<(NSInteger)self.labels.count){
   UILabel *tag=[[UILabel alloc] initWithFrame:CGRectMake(MAX(0,MIN(width-60,x+barW/2-30)),height-labelH,60,labelH)];tag.text=self.labels[i];tag.textAlignment=NSTextAlignmentCenter;
   tag.font=[UIFont preferredFontForTextStyle:UIFontTextStyleCaption2];tag.adjustsFontForContentSizeCategory=YES;tag.textColor=UIColor.secondaryLabelColor;tag.isAccessibilityElement=NO;[self addSubview:tag];[_tags addObject:tag];
  }
 }
 self.accessibilityLabel=self.summary;
}
@end

@interface MYBProtectionActivityController:MYBMenuBase<UISearchResultsUpdating>
@property(nonatomic,assign) NSInteger kind;   // 0 websites, 1 calls, 2 texts
@property(nonatomic,assign) NSInteger range;  // 0 today, 1 7 days, 2 30 days, 3 all
@property(nonatomic,copy) NSString *query;
@property(nonatomic,strong) UISearchController *search;
@end
@implementation MYBProtectionActivityController
- (NSString *)heroTitle{return @"Protection Activity";}
- (NSString *)heroDetail{return @"What MYbloXX® One. stopped on this iPhone. Kept on this phone only.";}
- (double)cutoff{
 NSCalendar *cal=NSCalendar.currentCalendar;double start=[cal startOfDayForDate:NSDate.date].timeIntervalSince1970;
 return self.range==0?start:self.range==1?start-6*86400.0:self.range==2?start-29*86400.0:0;
}
- (NSArray *)callEntries:(BOOL)calls{
 NSMutableArray *out=[NSMutableArray array];double cutoff=[self cutoff];
 for(NSDictionary *e in MYBBLVisible(calls,ActivityLogFile()))if([e[@"t"] doubleValue]>=cutoff)[out addObject:e];
 return out;
}
- (NSInteger)total:(NSArray *)entries{NSInteger n=0;for(NSDictionary *e in entries)n+=MAX(1,[e[@"n"] integerValue]);return n;}
- (NSArray *)webHosts{
 double now=NSDate.date.timeIntervalSince1970;NSMutableArray *out=[NSMutableArray array];
 for(NSDictionary *h in MYBActivityList(MYBActivityFile(),now))if([h[@"b"] integerValue]>0)[out addObject:h];
 return out;
}
- (BOOL)matches:(NSString *)text{return !self.query.length||[text rangeOfString:self.query options:NSCaseInsensitiveSearch|NSDiacriticInsensitiveSearch].location!=NSNotFound;}
- (NSString *)when:(double)t{
 NSDateFormatter *f=[NSDateFormatter new];BOOL today=[NSCalendar.currentCalendar isDateInToday:[NSDate dateWithTimeIntervalSince1970:t]];
 f.dateStyle=today?NSDateFormatterNoStyle:NSDateFormatterShortStyle;f.timeStyle=NSDateFormatterShortStyle;return [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:t]];
}
- (void)viewDidLoad{
 [super viewDidLoad];
 self.search=[[UISearchController alloc] initWithSearchResultsController:nil];self.search.obscuresBackgroundDuringPresentation=NO;self.search.searchResultsUpdater=self;
 self.search.searchBar.placeholder=@"Search the list below";self.navigationItem.searchController=self.search;self.navigationItem.hidesSearchBarWhenScrolling=YES;self.definesPresentationContext=YES;
}
- (void)updateSearchResultsForSearchController:(UISearchController *)controller{self.query=controller.searchBar.text;[self rebuildMenu];}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (void)rebuildMenu{
 self.title=@"Protection Activity";
 NSArray *callsAll=[self callEntries:YES],*textsAll=[self callEntries:NO],*hosts=[self webHosts];
 NSInteger web=0;for(NSDictionary *h in hosts)web+=[h[@"b"] integerValue];
 NSInteger calls=[self total:callsAll],texts=[self total:textsAll];
 NSString *period=@[@"today",@"in the last 7 days",@"in the last 30 days",@"in the last 90 days"][self.range];
 NSMutableArray *sections=[NSMutableArray array];
 [sections addObject:@{@"title":@"",@"rows":@[@{@"controls":@YES}]}];
 // The three summary cards open the matching filtered log.
 [sections addObject:@{@"title":@"SUMMARY",@"rows":@[
  @{@"title":@"Websites stopped",@"detail":web?[NSString stringWithFormat:@"%ld in the last 24 hours",(long)web]:@"Nothing in the last 24 hours",@"icon":@"safari.fill",@"tone":@(MYBToneViolet),@"accent":@YES,@"open":@"web"},
  @{@"title":@"Calls screened",@"detail":calls?[NSString stringWithFormat:@"%ld %@",(long)calls,period]:[@"None " stringByAppendingString:period],@"icon":@"phone.down.fill",@"tone":@(MYBToneRose),@"accent":@YES,@"open":@"calls"},
  @{@"title":@"Texts filtered",@"detail":texts?[NSString stringWithFormat:@"%ld %@",(long)texts,period]:[@"None " stringByAppendingString:period],@"icon":@"message.badge.filled.fill",@"tone":@(MYBToneBlue),@"accent":@YES,@"open":@"texts"}],
  @"footer":@"Only actions count. A reported caller that rang through is not counted as blocked, and Private Calls are never logged."}];
 NSMutableArray *chartRows=[NSMutableArray array],*listRows=[NSMutableArray array];NSString *chartTitle=@"",*empty=nil,*listTitle=@"RECENT";
 if(self.kind==0){
  chartTitle=@"BY APP · LAST 24 HOURS";
  NSMutableDictionary *byApp=[NSMutableDictionary dictionary];
  for(NSDictionary *h in hosts){NSDictionary *apps=h[@"apps"];for(NSString *app in apps){NSInteger b=[apps[app][@"b"] integerValue];if(b>0)byApp[app]=@([byApp[app] integerValue]+b);}}
  NSArray *apps=[byApp keysSortedByValueUsingComparator:^NSComparisonResult(NSNumber *a,NSNumber *b){return [b compare:a];}];
  if(apps.count){NSMutableArray *v=[NSMutableArray array],*l=[NSMutableArray array];for(NSString *a in [apps subarrayWithRange:NSMakeRange(0,MIN(6,apps.count))]){[v addObject:byApp[a]];[l addObject:[a length]>8?[[a substringToIndex:7] stringByAppendingString:@"..."]:a];}
   [chartRows addObject:@{@"chart":@YES,@"values":v,@"labels":l,@"summary":[NSString stringWithFormat:@"Websites stopped by app: %@",[apps componentsJoinedByString:@", "]]}];}
  else empty=@"No websites have been stopped in the last 24 hours. The website log keeps one day, so older days are not shown.";
  [listRows addObject:@{@"title":@"Website Activity",@"detail":@"Every site, blocked or allowed, by app",@"icon":@"list.bullet.below.rectangle",@"tone":@(MYBToneViolet),@"page":@"MYBActivityController",@"action":@"openPage"}];
  for(NSDictionary *h in hosts){NSString *host=h[@"host"]?:@"";if(![self matches:host])continue;
   [listRows addObject:@{@"title":host,@"detail":[NSString stringWithFormat:@"%@ · stopped %@ time%@ · %@",[[h[@"apps"] allKeys] firstObject]?:@"Unknown app",h[@"b"],[h[@"b"] integerValue]==1?@"":@"s",[self when:[h[@"last"] doubleValue]]],@"icon":@"xmark.circle.fill",@"tone":@(MYBToneRose)}];if(listRows.count>=25)break;}
 }else{
  BOOL isCalls=self.kind==1;NSArray *entries=isCalls?callsAll:textsAll;
  if(isCalls){
   chartTitle=self.range==0?@"CALLS SCREENED · TODAY BY HOUR":@"CALLS SCREENED PER DAY";
   NSMutableArray *v=[NSMutableArray array],*l=[NSMutableArray array];[self buckets:entries values:v labels:l];
   if(entries.count)[chartRows addObject:@{@"chart":@YES,@"values":v,@"labels":l,@"summary":[NSString stringWithFormat:@"%ld calls screened %@",(long)calls,period]}];
   else empty=[NSString stringWithFormat:@"No calls have been screened %@. Calls that were allowed are not logged.",period];
  }else{
   chartTitle=@"TEXTS FILTERED BY REASON";
   NSMutableDictionary *byReason=[NSMutableDictionary dictionary];
   for(NSDictionary *e in entries){NSString *r=MYBBLReasonText(@{@"r":e[@"r"]?:@"rule"});byReason[r]=@([byReason[r] integerValue]+MAX(1,[e[@"n"] integerValue]));}
   NSArray *keys=[byReason keysSortedByValueUsingComparator:^NSComparisonResult(NSNumber *a,NSNumber *b){return [b compare:a];}];
   if(keys.count){NSMutableArray *v=[NSMutableArray array],*l=[NSMutableArray array];for(NSString *k in [keys subarrayWithRange:NSMakeRange(0,MIN(5,keys.count))]){[v addObject:byReason[k]];[l addObject:k.length>9?[[k substringToIndex:8] stringByAppendingString:@"..."]:k];}
    [chartRows addObject:@{@"chart":@YES,@"values":v,@"labels":l,@"summary":[NSString stringWithFormat:@"Texts filtered by reason: %@",[keys componentsJoinedByString:@", "]]}];
    for(NSString *k in keys)[chartRows addObject:@{@"title":k,@"value":[NSString stringWithFormat:@"%@",byReason[k]],@"icon":@"circle.fill",@"tone":@(MYBToneBlue)}];}
   else empty=[NSString stringWithFormat:@"No texts have been filtered %@.",period];
  }
  for(NSDictionary *e in entries){
   NSString *who=e[@"w"]?:@"";if(!who.length)who=isCalls?@"No caller ID":@"Unknown sender";
   NSString *reason=MYBBLReasonText(e);NSString *act=MYBBLActionText(e[@"a"]);
   if(![self matches:[who stringByAppendingString:reason]])continue;
   NSString *count=[e[@"n"] integerValue]>1?[NSString stringWithFormat:@" · %@ times",e[@"n"]]:@"";
   [listRows addObject:@{@"title":who,@"detail":[NSString stringWithFormat:@"%@ · %@%@ · %@",reason,act,count,[self when:[e[@"t"] doubleValue]]],@"icon":isCalls?@"phone.down.fill":@"message.badge.filled.fill",@"tone":@(isCalls?MYBToneRose:MYBToneBlue)}];
   if(listRows.count>=25)break;}
 }
 if(empty)[chartRows addObject:@{@"title":@"Nothing to show yet",@"detail":empty,@"icon":@"chart.bar",@"tone":@(MYBToneSlate)}];
 [sections addObject:@{@"title":chartTitle,@"rows":chartRows}];
 if(listRows.count)[sections addObject:@{@"title":listTitle,@"rows":listRows,@"footer":self.kind==0?@"":@"Open the full log from the summary card above to allow or block a number or sender."}];
 else if(self.query.length)[sections addObject:@{@"title":listTitle,@"rows":@[@{@"title":@"No matches",@"detail":@"Nothing in this list matches your search.",@"icon":@"magnifyingglass",@"tone":@(MYBToneSlate)}]}];
 self.menuSections=sections;[self.tableView reloadData];
}
// Calls: per hour for Today, per day otherwise (last 7 or 30 days, or the 90 the log keeps).
- (void)buckets:(NSArray *)entries values:(NSMutableArray *)values labels:(NSMutableArray *)labels{
 NSCalendar *cal=NSCalendar.currentCalendar;NSDateFormatter *f=[NSDateFormatter new];
 if(self.range==0){
  NSInteger counts[24]={0};for(NSDictionary *e in entries){NSInteger h=[cal component:NSCalendarUnitHour fromDate:[NSDate dateWithTimeIntervalSince1970:[e[@"t"] doubleValue]]];counts[h]+=MAX(1,[e[@"n"] integerValue]);}
  NSInteger last=[cal component:NSCalendarUnitHour fromDate:NSDate.date];for(NSInteger h=0;h<=last;h++){[values addObject:@(counts[h])];[labels addObject:[NSString stringWithFormat:@"%02ld",(long)h]];}return;
 }
 NSInteger days=self.range==1?7:self.range==2?30:90;f.dateFormat=@"d MMM";
 NSDate *startDay=[cal startOfDayForDate:[NSDate dateWithTimeIntervalSinceNow:-(days-1)*86400.0]];
 NSMutableArray *counts=[NSMutableArray array];for(NSInteger i=0;i<days;i++)[counts addObject:@0];
 for(NSDictionary *e in entries){NSInteger i=(NSInteger)floor(([e[@"t"] doubleValue]-startDay.timeIntervalSince1970)/86400.0);if(i>=0&&i<days)counts[i]=@([counts[i] integerValue]+MAX(1,[e[@"n"] integerValue]));}
 for(NSInteger i=0;i<days;i++){[values addObject:counts[i]];[labels addObject:[f stringFromDate:[startDay dateByAddingTimeInterval:i*86400.0+3600]]];}
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];
 if(row[@"controls"]){
  UITableViewCell *cell=[t dequeueReusableCellWithIdentifier:@"controls"]?:[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"controls"];
  for(UIView *v in cell.contentView.subviews)[v removeFromSuperview];cell.backgroundColor=UIColor.clearColor;cell.selectionStyle=UITableViewCellSelectionStyleNone;
  UISegmentedControl *kind=[[UISegmentedControl alloc] initWithItems:@[@"Web",@"Calls",@"Texts"]];kind.selectedSegmentIndex=self.kind;[kind addTarget:self action:@selector(kindChanged:) forControlEvents:UIControlEventValueChanged];
  kind.accessibilityLabel=@"Activity type";
  UISegmentedControl *range=[[UISegmentedControl alloc] initWithItems:@[@"Today",@"7 Days",@"30 Days",@"All"]];range.selectedSegmentIndex=self.range;[range addTarget:self action:@selector(rangeChanged:) forControlEvents:UIControlEventValueChanged];
  range.accessibilityLabel=@"Date range";range.enabled=self.kind!=0;range.alpha=self.kind==0?.4:1;
  UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[kind,range]];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=10;stack.translatesAutoresizingMaskIntoConstraints=NO;[cell.contentView addSubview:stack];
  [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:6],[stack.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-6],[stack.leadingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.leadingAnchor],[stack.trailingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.trailingAnchor]]];
  return cell;
 }
 if(row[@"chart"]){
  UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];cell.backgroundColor=UIColor.clearColor;cell.selectionStyle=UITableViewCellSelectionStyleNone;
  MYBBarChart *chart=[[MYBBarChart alloc] initWithFrame:CGRectMake(0,0,10,150)];chart.translatesAutoresizingMaskIntoConstraints=NO;chart.values=row[@"values"];chart.labels=row[@"labels"];chart.summary=row[@"summary"];
  [cell.contentView addSubview:chart];[NSLayoutConstraint activateConstraints:@[[chart.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:8],[chart.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-8],[chart.heightAnchor constraintEqualToConstant:150],[chart.leadingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.leadingAnchor],[chart.trailingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.trailingAnchor]]];
  dispatch_async(dispatch_get_main_queue(),^{[chart reloadAnimated:YES];});
  return cell;
 }
 MYBPrismCell *cell=[self cardForEntry:row table:t];
 if(row[@"open"]){cell.selectionStyle=UITableViewCellSelectionStyleDefault;cell.accessibilityTraits=UIAccessibilityTraitButton;}
 return cell;
}
- (void)kindChanged:(UISegmentedControl *)c{self.kind=c.selectedSegmentIndex;[self rebuildMenu];}
- (void)rangeChanged:(UISegmentedControl *)c{self.range=c.selectedSegmentIndex;[self rebuildMenu];}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];NSString *open=row[@"open"];
 if(!open){if([row[@"page"] length]){[super tableView:t didSelectRowAtIndexPath:p];return;}[t deselectRowAtIndexPath:p animated:YES];return;}
 [t deselectRowAtIndexPath:p animated:YES];
 if([open isEqual:@"web"]){self.kind=0;[self rebuildMenu];return;}
 // Calls and Texts: switch this screen to that filtered view and open the full log, where a number or sender can be allowed or blocked.
 self.kind=[open isEqual:@"calls"]?1:2;[self rebuildMenu];
 Class log=NSClassFromString([open isEqual:@"calls"]?@"MYBBlockedCallsController":@"MYBBlockedTextsController");
 UIViewController *next=log?[log new]:nil;if(next&&self.navigationController)[self.navigationController pushViewController:next animated:YES];
}
@end
