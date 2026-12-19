// Compiled as part of MBXActivityController.m (it shares that class); on its own this file is empty.
#ifdef MBX_ACTIVITY_MERGED_BUILD
#import "MBXMenuBase.h"
#import "MBXDesign.h"
#import "../Shared/MBXConnectivity.h"
#import "../Shared/MBXBlockLog.h"
#import "../Shared/MBXActivityLog.h"
#import "../Shared/MBXNetCounters.h"
#import "../Shared/MBXShield.h"
#import "../Shared/MBXRedirectPolicy.h"
#import "MBXChoiceUI.h"
#import "../Shared/MBXModeNames.h"
#import <objc/runtime.h>
#import <objc/message.h>
// Protection Activity: Web / Calls / Texts, from what really happened on this phone. Nothing here is sampled, estimated or sent anywhere.
//  - Websites: what the blocker stopped in the last 24 hours (that is all the website log keeps), by app.
//  - Calls and Texts: the on-device blocked log (up to 90 days). A call or text counts only when MYbloXX actually stopped it: a reported caller that rang
//    through is not in this log, so it can never be counted as blocked. Private Calls decisions are never logged, so they never appear here.
// Database size and personal rule counts live on the Call Screening and Message Filter overviews; this screen counts only actions.
extern BOOL MBXShieldMasterOn(NSInteger kind);
static NSString *ActivityLogFile(void){return MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.blocklog.plist");}

void MBXActivityToday(NSInteger *web,NSInteger *calls,NSInteger *texts){
 double start=[NSCalendar.currentCalendar startOfDayForDate:NSDate.date].timeIntervalSince1970,now=NSDate.date.timeIntervalSince1970;
 NSInteger c=0,t=0,w=0;
 for(NSDictionary *e in MBXBLVisible(YES,ActivityLogFile()))if([e[@"t"] doubleValue]>=start)c+=MAX(1,[e[@"n"] integerValue]);
 for(NSDictionary *e in MBXBLVisible(NO,ActivityLogFile()))if([e[@"t"] doubleValue]>=start)t+=MAX(1,[e[@"n"] integerValue]);
 for(NSDictionary *h in MBXActivityList(MBXActivityFile(),now))w+=[h[@"b"] integerValue];
 *web=w;*calls=c;*texts=t;
}
NSString *MBXActivitySummaryLine(void){
 double start=[NSCalendar.currentCalendar startOfDayForDate:NSDate.date].timeIntervalSince1970,now=NSDate.date.timeIntervalSince1970;
 NSInteger calls=0,texts=0,web=0;
 for(NSDictionary *e in MBXBLVisible(YES,ActivityLogFile()))if([e[@"t"] doubleValue]>=start)calls+=MAX(1,[e[@"n"] integerValue]);
 for(NSDictionary *e in MBXBLVisible(NO,ActivityLogFile()))if([e[@"t"] doubleValue]>=start)texts+=MAX(1,[e[@"n"] integerValue]);
 for(NSDictionary *h in MBXActivityList(MBXActivityFile(),now))web+=[h[@"b"] integerValue];
 if(!calls&&!texts&&!web)return @"Nothing stopped yet today";
 return [NSString stringWithFormat:@"%ld ads · %ld calls · %ld texts",(long)web,(long)calls,(long)texts];
}

@interface MBXBarChart:UIView
@property(nonatomic,copy) NSArray<NSNumber *> *values;
@property(nonatomic,copy) NSArray<NSString *> *labels;
@property(nonatomic,copy) NSString *summary;
@property(nonatomic,strong) UIColor *barColor;
- (void)reloadAnimated:(BOOL)animated;
@end
@implementation MBXBarChart{NSMutableArray<UIView *> *_bars;NSMutableArray<UILabel *> *_tags;}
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
  UIView *bar=[[UIView alloc] initWithFrame:CGRectMake(x,plotH-(animated&&!MBXReduceMotion()?0:h),barW,animated&&!MBXReduceMotion()?0:h)];
  bar.backgroundColor=self.values[i].doubleValue>0?(self.barColor?:MBXAccent()):[UIColor.tertiaryLabelColor colorWithAlphaComponent:.4];bar.layer.cornerRadius=MIN(4,barW/2);
  bar.isAccessibilityElement=NO;[self addSubview:bar];[_bars addObject:bar];
  if(animated&&!MBXReduceMotion())[UIView animateWithDuration:.45 delay:.02*i options:UIViewAnimationOptionCurveEaseOut animations:^{bar.frame=CGRectMake(x,plotH-h,barW,h);} completion:nil];
  BOOL show=count<=8||i==0||i==count-1||i==count/2;
  if(show&&i<(NSInteger)self.labels.count){
   UILabel *tag=[[UILabel alloc] initWithFrame:CGRectMake(MAX(0,MIN(width-60,x+barW/2-30)),height-labelH,60,labelH)];tag.text=self.labels[i];tag.textAlignment=NSTextAlignmentCenter;
   tag.font=[UIFont preferredFontForTextStyle:UIFontTextStyleCaption2];tag.adjustsFontForContentSizeCategory=YES;tag.textColor=UIColor.secondaryLabelColor;tag.isAccessibilityElement=NO;[self addSubview:tag];[_tags addObject:tag];
  }
 }
 self.accessibilityLabel=self.summary;
}
@end

@interface MBXProtectionDetailController:MBXActivityController
@property(nonatomic,assign) NSInteger kind;     // 0 websites, 1 calls, 2 texts
@property(nonatomic,assign) NSInteger range;    // 0 today, 1 7 days, 2 30 days, 3 all
@property(nonatomic,assign) NSInteger webView;  // websites: 0 apps, 1 domains
@property(nonatomic,assign) NSInteger dataRange; // data: 0 1 hour, 1 24 hours, 2 7 days
@property(nonatomic,copy) NSString *lastSignature,*lastShape;@property(nonatomic,assign) BOOL chartsAnimate;
@end
@implementation MBXProtectionDetailController
- (NSString *)heroTitle{return @"Recent Activity";}
- (NSString *)searchPlaceholder{return @"Search";}
- (NSInteger)webMode{return self.webView;}
// This screen keeps the plain badge header; the Activity tiles are replaced by the summary cards below it.
- (UIView *)makeHero{
 IMP plain=class_getMethodImplementation(MBXMenuBase.class,@selector(makeHero));
 return ((UIView *(*)(id,SEL))plain)(self,@selector(makeHero));
}
- (NSArray<NSString *> *)segmentTitles{return @[];}
- (NSArray<NSDictionary *> *)tileSpecs{return @[];}
- (NSString *)heroDetail{return @"What MYbloXX® One. stopped, and how much data your apps used. Kept on this phone only.";}
- (double)cutoff{
 NSCalendar *cal=NSCalendar.currentCalendar;double start=[cal startOfDayForDate:NSDate.date].timeIntervalSince1970;
 return self.range==0?start:self.range==1?start-6*86400.0:self.range==2?start-29*86400.0:0;
}
- (NSArray *)callEntries:(BOOL)calls{
 NSMutableArray *out=[NSMutableArray array];double cutoff=[self cutoff];
 for(NSDictionary *e in MBXBLVisible(calls,ActivityLogFile()))if([e[@"t"] doubleValue]>=cutoff)[out addObject:e];
 return out;
}
- (NSInteger)total:(NSArray *)entries{NSInteger n=0;for(NSDictionary *e in entries)n+=MAX(1,[e[@"n"] integerValue]);return n;}
- (NSArray *)webHosts{
 double now=NSDate.date.timeIntervalSince1970;NSMutableArray *out=[NSMutableArray array];
 for(NSDictionary *h in MBXActivityList(MBXActivityFile(),now))if([h[@"b"] integerValue]>0)[out addObject:h];
 return out;
}
- (BOOL)matches:(NSString *)text{return !self.query.length||[text rangeOfString:self.query options:NSCaseInsensitiveSearch|NSDiacriticInsensitiveSearch].location!=NSNotFound;}
- (NSString *)when:(double)t{
 NSDateFormatter *f=[NSDateFormatter new];BOOL today=[NSCalendar.currentCalendar isDateInToday:[NSDate dateWithTimeIntervalSince1970:t]];
 f.dateStyle=today?NSDateFormatterNoStyle:NSDateFormatterShortStyle;f.timeStyle=NSDateFormatterShortStyle;return [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:t]];
}
- (void)rebuildMenu{
 self.title=@"Recent Activity";[self loadSnapshot];
 NSArray *callsAll=[self callEntries:YES],*textsAll=[self callEntries:NO],*hosts=[self webHosts];
 NSInteger calls=[self total:callsAll],texts=[self total:textsAll];
 NSString *period=@[@"today",@"in the last 7 days",@"in the last 30 days",@"in the last 90 days"][self.range];
 NSInteger blockedWeb=0,allowedWeb=0;for(NSDictionary *h in self.hosts){blockedWeb+=[h[@"b"] integerValue];allowedWeb+=[h[@"a"] integerValue];}
 NSMutableArray *sections=[NSMutableArray array];
 [sections addObject:@{@"title":@"",@"rows":@[@{@"controls":@YES}]}];
 // One headline for the tab you are on. It says only what belongs to this tab (the overview page has the rest).
 NSString *headTitle=nil,*headDetail=nil,*headIcon=nil;MBXTone headTone=MBXToneViolet;
 if(self.kind==0){headTitle=[NSString stringWithFormat:@"%ld domains blocked",(long)blockedWeb];headDetail=allowedWeb?[NSString stringWithFormat:@"%ld domains were allowed through. The log keeps the last 24 hours.",(long)allowedWeb]:@"Domains blocked in the last 24 hours, by app.";headIcon=@"safari.fill";headTone=MBXToneRose;}
 else if(self.kind==1){headTitle=[NSString stringWithFormat:@"%ld call%@ blocked",(long)calls,calls==1?@"":@"s"];headDetail=[NSString stringWithFormat:@"%@. Only calls MYbloXX® One. really stopped count.",[period capitalizedString]];headIcon=@"phone.down.fill";headTone=MBXToneRose;}
 else if(self.kind==2){headTitle=[NSString stringWithFormat:@"%ld text%@ blocked",(long)texts,texts==1?@"":@"s"];headDetail=[NSString stringWithFormat:@"%@. Only texts MYbloXX® One. really stopped count.",[period capitalizedString]];headIcon=@"message.badge.filled.fill";headTone=MBXToneBlue;}
 if(headTitle)[sections addObject:@{@"title":@"",@"rows":@[@{@"title":headTitle,@"detail":headDetail,@"icon":headIcon,@"tone":@(headTone),@"accent":@YES}]}];
 if(self.kind==0){[sections addObjectsFromArray:[self webSections]];[self commit:sections];return;}
 if(self.kind==3){
  // Data: how much this iPhone is sending and receiving right now, the usage chart, and which apps used the data.
  [sections addObject:@{@"title":@"THIS IPHONE",@"rows":@[@{@"pulse":@YES}],@"footer":@"Counted by the system as totals only. Nothing leaves this iPhone."}];
  Class apps=NSClassFromString(@"MBXNetAppsController");SEL usage=NSSelectorFromString(@"usageSectionsForRange:");
  if([apps respondsToSelector:usage])[sections addObjectsFromArray:((NSArray *(*)(id,SEL,NSInteger))objc_msgSend)(apps,usage,self.dataRange)];
  [self commit:sections];return;
 }
 NSMutableArray *chartRows=[NSMutableArray array],*listRows=[NSMutableArray array];NSString *chartTitle=@"",*empty=nil,*listTitle=@"RECENT";
 if(self.kind==0){
  chartTitle=@"BY APP · LAST 24 HOURS";
  NSMutableDictionary *byApp=[NSMutableDictionary dictionary];
  for(NSDictionary *h in hosts){NSDictionary *apps=h[@"apps"];for(NSString *app in apps){NSInteger b=[apps[app][@"b"] integerValue];if(b>0)byApp[app]=@([byApp[app] integerValue]+b);}}
  NSArray *apps=[byApp keysSortedByValueUsingComparator:^NSComparisonResult(NSNumber *a,NSNumber *b){return [b compare:a];}];
  if(apps.count){NSMutableArray *v=[NSMutableArray array],*l=[NSMutableArray array];for(NSString *a in [apps subarrayWithRange:NSMakeRange(0,MIN(6,apps.count))]){[v addObject:byApp[a]];[l addObject:[a length]>8?[[a substringToIndex:7] stringByAppendingString:@"..."]:a];}
   [chartRows addObject:@{@"chart":@YES,@"values":v,@"labels":l,@"summary":[NSString stringWithFormat:@"Websites stopped by app: %@",[apps componentsJoinedByString:@", "]]}];}
  else empty=@"No websites blocked in the last 24 hours.";
  [listRows addObject:@{@"title":@"Website Activity",@"detail":@"Every site, blocked or allowed, by app.",@"icon":@"list.bullet.below.rectangle",@"tone":@(MBXToneViolet),@"page":@"MBXActivityController",@"action":@"openPage"}];
  for(NSDictionary *h in hosts){NSString *host=h[@"host"]?:@"";if(![self matches:host])continue;
   [listRows addObject:@{@"title":host,@"detail":[NSString stringWithFormat:@"%@ · stopped %@ time%@ · %@",[[h[@"apps"] allKeys] firstObject]?:@"Unknown app",h[@"b"],[h[@"b"] integerValue]==1?@"":@"s",[self when:[h[@"last"] doubleValue]]],@"icon":@"xmark.circle.fill",@"tone":@(MBXToneRose)}];if(listRows.count>=25)break;}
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
   for(NSDictionary *e in entries){NSString *r=MBXBLReasonText(@{@"r":e[@"r"]?:@"rule"});byReason[r]=@([byReason[r] integerValue]+MAX(1,[e[@"n"] integerValue]));}
   NSArray *keys=[byReason keysSortedByValueUsingComparator:^NSComparisonResult(NSNumber *a,NSNumber *b){return [b compare:a];}];
   if(keys.count){NSMutableArray *v=[NSMutableArray array],*l=[NSMutableArray array];for(NSString *k in [keys subarrayWithRange:NSMakeRange(0,MIN(5,keys.count))]){[v addObject:byReason[k]];[l addObject:k.length>9?[[k substringToIndex:8] stringByAppendingString:@"..."]:k];}
    [chartRows addObject:@{@"chart":@YES,@"values":v,@"labels":l,@"summary":[NSString stringWithFormat:@"Texts filtered by reason: %@",[keys componentsJoinedByString:@", "]]}];
    for(NSString *k in keys)[chartRows addObject:@{@"title":k,@"value":[NSString stringWithFormat:@"%@",byReason[k]],@"icon":@"circle.fill",@"tone":@(MBXToneBlue)}];}
   else empty=[NSString stringWithFormat:@"No texts have been filtered %@.",period];
  }
  for(NSDictionary *e in entries){
   NSString *who=e[@"w"]?:@"";if(!who.length)who=isCalls?@"No caller ID":@"Unknown sender";
   NSString *reason=MBXBLReasonText(e);NSString *act=MBXBLActionText(e[@"a"]);
   if(![self matches:[who stringByAppendingString:reason]])continue;
   NSString *count=[e[@"n"] integerValue]>1?[NSString stringWithFormat:@" · %@ times",e[@"n"]]:@"";
   [listRows addObject:@{@"title":who,@"detail":[NSString stringWithFormat:@"%@ · %@%@ · %@",reason,act,count,[self when:[e[@"t"] doubleValue]]],@"icon":isCalls?@"phone.down.fill":@"message.badge.filled.fill",@"tone":@(isCalls?MBXToneRose:MBXToneBlue)}];
   if(listRows.count>=25)break;}
 }
 if(empty)[chartRows addObject:@{@"title":@"Nothing to show yet",@"detail":empty,@"icon":@"chart.bar",@"tone":@(MBXToneSlate)}];
 [sections addObject:@{@"title":chartTitle,@"rows":chartRows}];
 if(listRows.count)[sections addObject:@{@"title":listTitle,@"rows":listRows,@"footer":self.kind==0?@"":@"Tap the card above to allow or block a number or sender."}];
 else if(self.query.length)[sections addObject:@{@"title":listTitle,@"rows":@[@{@"title":@"No matches",@"detail":@"Nothing in this list matches your search.",@"icon":@"magnifyingglass",@"tone":@(MBXToneSlate)}]}];
 [self commit:sections];
}
// Replaces the table only when something on it really changed. The screen re-reads every few seconds; reloading identical rows made the bars restart,
// the speed readout fall back to its placeholder and the whole list flash.
- (void)commit:(NSArray *)sections{
 NSString *signature=[NSString stringWithFormat:@"%ld|%ld|%ld|%ld|%@|%@",(long)self.kind,(long)self.range,(long)self.webView,(long)self.dataRange,self.query?:@"",sections];
 if([signature isEqual:self.lastSignature]&&self.menuSections.count)return;
 BOOL sameShape=self.lastShape&&[self.lastShape isEqual:[NSString stringWithFormat:@"%ld|%ld|%ld|%ld",(long)self.kind,(long)self.range,(long)self.webView,(long)self.dataRange]];
 self.lastSignature=signature;self.lastShape=[NSString stringWithFormat:@"%ld|%ld|%ld|%ld",(long)self.kind,(long)self.range,(long)self.webView,(long)self.dataRange];
 self.chartsAnimate=!sameShape; // bars grow in only when you switch tab or period, never on a refresh of the same one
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
  UISegmentedControl *range=self.kind==0?[[UISegmentedControl alloc] initWithItems:@[@"Apps",@"Domains"]]:(self.kind==3?[[UISegmentedControl alloc] initWithItems:@[@"1 Hour",@"24 Hours",@"7 Days"]]:[[UISegmentedControl alloc] initWithItems:@[@"Today",@"7 Days",@"30 Days",@"All"]]);
  range.selectedSegmentIndex=self.kind==0?self.webView:(self.kind==3?self.dataRange:self.range);[range addTarget:self action:self.kind==0?@selector(webViewChanged:):(self.kind==3?@selector(dataRangeChanged:):@selector(rangeChanged:)) forControlEvents:UIControlEventValueChanged];
  range.accessibilityLabel=self.kind==0?@"Show apps or domains":(self.kind==3?@"Data period":@"Date range");
  UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[range]];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=10;stack.translatesAutoresizingMaskIntoConstraints=NO;[cell.contentView addSubview:stack];
  [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:6],[stack.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-6],[stack.leadingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.leadingAnchor],[stack.trailingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.trailingAnchor]]];
  return cell;
 }
 if(row[@"pulse"]){
  UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];cell.backgroundColor=UIColor.clearColor;cell.selectionStyle=UITableViewCellSelectionStyleNone;
  Class viewClass=NSClassFromString(@"MBXPulseView");UIView *pulse=nil;
  if(viewClass){pulse=((UIView *(*)(id,SEL,NSInteger))objc_msgSend)([viewClass alloc],NSSelectorFromString(@"initWithRange:"),self.dataRange);}
  if(pulse){
   pulse.translatesAutoresizingMaskIntoConstraints=NO;[cell.contentView addSubview:pulse];
   [NSLayoutConstraint activateConstraints:@[[pulse.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:4],[pulse.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-4],[pulse.leadingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.leadingAnchor],[pulse.trailingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.trailingAnchor]]];
  }
  return cell;
 }
 if(row[@"chart"]){
  UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];cell.backgroundColor=UIColor.clearColor;cell.selectionStyle=UITableViewCellSelectionStyleNone;
  MBXBarChart *chart=[[MBXBarChart alloc] initWithFrame:CGRectMake(0,0,10,150)];chart.translatesAutoresizingMaskIntoConstraints=NO;chart.values=row[@"values"];chart.labels=row[@"labels"];chart.summary=row[@"summary"];
  [cell.contentView addSubview:chart];[NSLayoutConstraint activateConstraints:@[[chart.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:8],[chart.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-8],[chart.heightAnchor constraintEqualToConstant:150],[chart.leadingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.leadingAnchor],[chart.trailingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.trailingAnchor]]];
  BOOL grow=self.chartsAnimate;dispatch_async(dispatch_get_main_queue(),^{[chart reloadAnimated:grow];});
  return cell;
 }
 UITableViewCell *cell=[super tableView:t cellForRowAtIndexPath:p];
 if(row[@"open"]){cell.selectionStyle=UITableViewCellSelectionStyleDefault;cell.accessibilityTraits=UIAccessibilityTraitButton;}
 return cell;
}
- (void)kindChanged:(UISegmentedControl *)c{self.kind=c.selectedSegmentIndex;[self rebuildMenu];}
- (void)rangeChanged:(UISegmentedControl *)c{self.range=c.selectedSegmentIndex;[self rebuildMenu];}
- (void)dataRangeChanged:(UISegmentedControl *)c{self.dataRange=c.selectedSegmentIndex;[self rebuildMenu];}
- (void)webViewChanged:(UISegmentedControl *)c{self.webView=c.selectedSegmentIndex;[self rebuildMenu];}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];NSString *open=row[@"open"];
 if(!open){[super tableView:t didSelectRowAtIndexPath:p];return;}
 [t deselectRowAtIndexPath:p animated:YES];
 if([open isEqual:@"web"]){self.kind=0;[self rebuildMenu];return;}
 if([open isEqual:@"data"]){self.kind=3;[self rebuildMenu];return;}
 // Calls and Texts: switch this screen to that filtered view and open the full log, where a number or sender can be allowed or blocked.
 self.kind=[open isEqual:@"calls"]?1:2;[self rebuildMenu];
 Class log=NSClassFromString([open isEqual:@"calls"]?@"MBXBlockedCallsController":@"MBXBlockedTextsController");
 UIViewController *next=log?[log new]:nil;if(next&&self.navigationController)[self.navigationController pushViewController:next animated:YES];
}
@end
// The same screen, opened straight on the Data tab from the main page.
@interface MBXDataUsageController:MBXProtectionDetailController @end
@implementation MBXDataUsageController
- (NSString *)heroTitle{return @"Data Usage";}
- (NSString *)heroDetail{return @"What this iPhone is sending and receiving, and which apps used the data.";}
- (void)viewDidLoad{self.kind=3;[super viewDidLoad];}
@end
// ---- the overview: everything at a glance, each card leads to its own detail screen -----------------------------------------------------------------
@interface MBXDashSpark:UIView
@property(nonatomic,copy) NSArray<NSNumber *> *values;
@property(nonatomic,strong) UIColor *color;
@end
@implementation MBXDashSpark
- (instancetype)initWithFrame:(CGRect)frame{self=[super initWithFrame:frame];if(self){self.backgroundColor=UIColor.clearColor;self.opaque=NO;self.isAccessibilityElement=NO;self.userInteractionEnabled=NO;}return self;}
- (void)drawRect:(CGRect)rect{
 (void)rect;NSInteger n=self.values.count;if(n<1)return;CGContextRef g=UIGraphicsGetCurrentContext();if(!g)return;
 double peak=1;for(NSNumber *v in self.values)peak=MAX(peak,v.doubleValue);
 CGFloat gap=3,w=MAX(2,(self.bounds.size.width-gap*(n-1))/n),h=self.bounds.size.height;
 for(NSInteger i=0;i<n;i++){
  double v=self.values[i].doubleValue;CGFloat bh=v>0?MAX(3,(h-2)*v/peak):2;
  UIColor *c=v>0?self.color:[UIColor colorWithWhite:1 alpha:.14];[c setFill];
  [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(i*(w+gap),h-bh,w,bh) cornerRadius:MIN(3,w/2)] fill];
 }
}
@end
@interface MBXDashCard:UIControl
- (instancetype)initWithSymbol:(NSString *)symbol caption:(NSString *)caption value:(NSString *)value detail:(NSString *)detail tone:(MBXTone)tone spark:(NSArray<NSNumber *> *)spark;
@end
@implementation MBXDashCard
- (instancetype)initWithSymbol:(NSString *)symbol caption:(NSString *)caption value:(NSString *)value detail:(NSString *)detail tone:(MBXTone)tone spark:(NSArray<NSNumber *> *)spark{
 self=[super initWithFrame:CGRectZero];if(!self)return nil;
 UIColor *accent=MBXToneColor(tone);
 self.backgroundColor=MBXGroupFill();self.layer.cornerRadius=MBXCardRadius;self.layer.cornerCurve=kCACornerCurveContinuous;self.layer.borderWidth=1;self.layer.borderColor=MBXHairline().CGColor;
 UIImageView *icon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold]]];icon.tintColor=accent;
 icon.contentMode=UIViewContentModeScaleAspectFit;icon.translatesAutoresizingMaskIntoConstraints=NO;[icon.widthAnchor constraintEqualToConstant:18].active=YES;[icon.heightAnchor constraintEqualToConstant:18].active=YES; // a fixed small icon, never stretched by the label next to it
 UILabel *cap=[UILabel new];cap.text=[caption uppercaseString];cap.font=MBXFont(11,UIFontWeightSemibold);cap.textColor=MBXMuted();
 UIStackView *top=[[UIStackView alloc] initWithArrangedSubviews:@[icon,cap]];top.spacing=6;top.alignment=UIStackViewAlignmentCenter;
 UILabel *big=[UILabel new];big.text=value;big.font=MBXRoundedFont(30,UIFontWeightBold);big.textColor=UIColor.whiteColor;big.adjustsFontSizeToFitWidth=YES;big.minimumScaleFactor=.6;
 UILabel *small=[UILabel new];small.text=detail;small.font=MBXFont(12,UIFontWeightRegular);small.textColor=MBXMuted();small.numberOfLines=2;
 MBXDashSpark *bars=[MBXDashSpark new];bars.values=spark;bars.color=accent;bars.translatesAutoresizingMaskIntoConstraints=NO;[bars.heightAnchor constraintEqualToConstant:26].active=YES;
 UIStackView *col=[[UIStackView alloc] initWithArrangedSubviews:spark.count?@[top,big,small,bars]:@[top,big,small]];col.axis=UILayoutConstraintAxisVertical;col.spacing=6;col.userInteractionEnabled=NO;col.translatesAutoresizingMaskIntoConstraints=NO;
 UIView *room=[UIView new];[room setContentHuggingPriority:1 forAxis:UILayoutConstraintAxisVertical];[room setContentCompressionResistancePriority:1 forAxis:UILayoutConstraintAxisVertical];[col addArrangedSubview:room];
 for(UIView *v in @[top,big,small])[v setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
 [self addSubview:col];
 [NSLayoutConstraint activateConstraints:@[[col.topAnchor constraintEqualToAnchor:self.topAnchor constant:14],[col.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-14],[col.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:14],[col.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-14]]];
 self.isAccessibilityElement=YES;self.accessibilityTraits=UIAccessibilityTraitButton;self.accessibilityLabel=[NSString stringWithFormat:@"%@, %@. %@",caption,value,detail];
 return self;
}
- (void)setHighlighted:(BOOL)highlighted{[super setHighlighted:highlighted];[UIView animateWithDuration:.12 animations:^{self.alpha=highlighted?.7:1;self.transform=highlighted?CGAffineTransformMakeScale(.98,.98):CGAffineTransformIdentity;}];}
@end

@interface MBXProtectionActivityController:MBXMenuBase
@property(nonatomic,strong) NSTimer *refreshTimer;
@property(nonatomic,copy) NSString *lastSignature;
@property(nonatomic,assign) BOOL week;
@end
@implementation MBXProtectionActivityController
- (NSString *)heroTitle{return @"Recent Activity";}
- (NSString *)heroDetail{return @"Everything MYbloXX® One. has done for you.";}
- (void)viewWillAppear:(BOOL)animated{
 [super viewWillAppear:animated];[self rebuildMenu];
 // Slow, quiet refresh of the counts only; the live speed card updates itself and is never rebuilt.
 __weak typeof(self) weak=self;[self.refreshTimer invalidate];
 self.refreshTimer=[NSTimer scheduledTimerWithTimeInterval:10 repeats:YES block:^(NSTimer *t){typeof(self) me=weak;if(!me){[t invalidate];return;}[me rebuildMenu];}];
}
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];[self.refreshTimer invalidate];self.refreshTimer=nil;}
// Seven day totals, oldest first, for calls and texts.
- (NSArray<NSNumber *> *)weekFor:(BOOL)calls{
 NSCalendar *cal=NSCalendar.currentCalendar;NSDate *start=[cal startOfDayForDate:[NSDate dateWithTimeIntervalSinceNow:-6*86400.0]];
 NSMutableArray *out=[NSMutableArray array];for(int i=0;i<7;i++)[out addObject:@0];
 for(NSDictionary *e in MBXBLVisible(calls,ActivityLogFile())){NSInteger i=(NSInteger)floor(([e[@"t"] doubleValue]-start.timeIntervalSince1970)/86400.0);if(i>=0&&i<7)out[i]=@([out[i] integerValue]+MAX(1,[e[@"n"] integerValue]));}
 return out;
}
- (NSInteger)sum:(NSArray<NSNumber *> *)v{NSInteger n=0;for(NSNumber *x in v)n+=x.integerValue;return n;}
- (NSArray *)dashSnapshot{
 double now=NSDate.date.timeIntervalSince1970;NSArray *hosts=MBXActivityList(MBXActivityFile(),now);
 NSInteger web=0,allowed=0,appCount=0;MBXActivityTotals(hosts,&web,&allowed,&appCount);
 NSArray<NSNumber *> *calls=[self weekFor:YES],*texts=[self weekFor:NO];
 NSInteger popB=0,redB=0,redA=0;
 for(NSDictionary *e in MBXShieldActivity(MBXShieldActivityFile())){
  NSString *type=e[@"type"];NSInteger n=MAX(1,[e[@"count"] integerValue]);
  if([type isEqual:@"popup"])popB+=n;
  else if([type isEqual:@"appstore"]||[type isEqual:@"appredirect"]){if(MBXRedirectOutcomeForReason(e[@"reason"])==MBXOutcomeBlocked)redB+=n;else redA+=n;}
 }
 NSInteger popA=0;for(NSDictionary *g in MBXShieldLiveGrants(MBXShieldPermissionsFile()))if([g[@"kind"] isEqual:@"popup"]&&![g[@"mode"] isEqual:@"block"])popA++;
 return @[@(web),@(allowed),MBXActivityApps(hosts),calls,texts,@(appCount),@(popB),@(popA),@(redB),@(redA)];
}
- (void)rebuildMenu{
 self.title=@"Recent Activity";
 NSArray *snap=[self dashSnapshot];NSArray *appList=snap[2];NSArray<NSNumber *> *calls=snap[3],*texts=snap[4];
 NSMutableArray *sections=[NSMutableArray array];
 // Ten cards in pairs. Every card opens the list behind it, so there are no extra buttons.
 [sections addObject:@{@"title":@"LAST 24 HOURS",@"rows":@[@{@"dash":@"grid",@"pair":@[@0,@1]},@{@"dash":@"grid",@"pair":@[@2,@3]},@{@"dash":@"grid",@"pair":@[@4,@5]},@{@"dash":@"grid",@"pair":@[@6,@7]},@{@"dash":@"grid",@"pair":@[@8,@9]}]}];
 // The five apps with the most ads blocked, in the same look as the Activity list: app icon, name and the details.
 NSArray *topApps=[appList sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *x,NSDictionary *y){NSInteger bx=[x[@"b"] integerValue],by=[y[@"b"] integerValue];return bx==by?[x[@"name"] compare:y[@"name"]]:(bx>by?NSOrderedAscending:NSOrderedDescending);}];
 NSDictionary *ids=MBXActivityAppIDs(MBXActivityFile());
 NSMutableArray *topRows=[NSMutableArray array];
 for(NSDictionary *app in topApps){
  if(topRows.count>=5||[app[@"b"] integerValue]<=0)break;
  NSString *name=app[@"name"];NSInteger sites=[app[@"sites"] integerValue];BOOL unknown=[name isEqual:@"Unknown app"],system=([name isEqual:@"iOS"]||[name isEqual:@"iOS system"]);
  [topRows addObject:@{@"title":name,@"detail":[NSString stringWithFormat:@"%ld blocked · %ld allowed · %ld %@",(long)[app[@"b"] integerValue],(long)[app[@"a"] integerValue],(long)sites,sites==1?@"domain":@"domains"],@"icon":unknown?@"questionmark.circle.fill":(system?@"gearshape.fill":@"app.fill"),@"accent":@YES,@"tone":@(MBXToneRose),@"bundle":ids[name]?:@"",@"open":@"app",@"appName":name}];
 }
 if(topRows.count)[sections addObject:@{@"title":@"MOST ADS BLOCKED BY APP",@"rows":topRows}];
 [sections addObject:@{@"title":@"DATA",@"rows":@[@{@"dash":@"pulse",@"open":@"data"}]}];
 NSCalendar *cal=NSCalendar.currentCalendar;NSDateFormatter *f=[NSDateFormatter new];f.dateFormat=@"EEE";NSMutableArray *labels=[NSMutableArray array];
 for(int i=0;i<7;i++)[labels addObject:[f stringFromDate:[cal startOfDayForDate:[NSDate dateWithTimeIntervalSinceNow:-(6-i)*86400.0+3600]]]];
 NSInteger callTotal=[self sum:calls],textTotal=[self sum:texts];
 if(callTotal)[sections addObject:@{@"title":@"CALLS STOPPED · LAST 7 DAYS",@"rows":@[@{@"dash":@"week",@"values":calls,@"labels":labels,@"open":@"calls",@"tone":@(MBXToneRose),@"summary":[NSString stringWithFormat:@"%ld calls stopped in the last 7 days",(long)callTotal]}]}];
 if(textTotal)[sections addObject:@{@"title":@"TEXTS STOPPED · LAST 7 DAYS",@"rows":@[@{@"dash":@"week",@"values":texts,@"labels":labels,@"open":@"texts",@"tone":@(MBXToneBlue),@"summary":[NSString stringWithFormat:@"%ld texts stopped in the last 7 days",(long)textTotal]}]}];
 // Reload only when the numbers changed: the cards redraw once, not every few seconds.
 NSString *signature=[sections description];if([signature isEqual:self.lastSignature]&&self.menuSections.count)return;
 self.lastSignature=signature;self.menuSections=sections;[self.tableView reloadData];
}
- (void)openKind:(NSString *)open{
 if([open isEqual:@"popups"]||[open isEqual:@"popupsallowed"]||[open isEqual:@"redirects"]||[open isEqual:@"redirectsallowed"]){
  NSString *cls=[open isEqual:@"popups"]?@"MBXPopupRecentController":[open isEqual:@"popupsallowed"]?@"MBXPopupAllowedController":@"MBXRedirectController";
  Class page=NSClassFromString(cls);UIViewController *vc=page?[page new]:nil;if(!vc)return;
  if([open isEqual:@"redirects"])[vc setValue:@1 forKey:@"listIndex"];else if([open isEqual:@"redirectsallowed"])[vc setValue:@0 forKey:@"listIndex"];
  [self.navigationController pushViewController:vc animated:YES];return;
 }
 NSString *name=[open isEqual:@"calls"]?@"MBXBlockedCallsController":[open isEqual:@"texts"]?@"MBXBlockedTextsController":[open isEqual:@"data"]?@"MBXDataUsageController":[open isEqual:@"apps"]?@"MBXActivityController":@"MBXActivityDomainsController";
 Class page=NSClassFromString(name);UIViewController *vc=page?[page new]:nil;if(!vc)return;
 if([name isEqual:@"MBXActivityDomainsController"])[vc setValue:@([open isEqual:@"allowed"]) forKey:@"allowed"];
 [self.navigationController pushViewController:vc animated:YES];
}
- (void)cardTapped:(UIControl *)card{[self openKind:@[@"web",@"allowed",@"popups",@"popupsallowed",@"redirects",@"redirectsallowed",@"calls",@"texts",@"data",@"apps"][MAX(0,MIN(9,card.tag))]];}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];NSString *dash=row[@"dash"];
 if(!dash){UITableViewCell *cell=[super tableView:t cellForRowAtIndexPath:p];if(row[@"open"]){cell.selectionStyle=UITableViewCellSelectionStyleDefault;cell.accessibilityTraits=UIAccessibilityTraitButton;}
  NSString *bundle=row[@"bundle"];if([cell isKindOfClass:MBXPrismCell.class]&&bundle.length){UIImage *icon=ActIcon(bundle);if(icon){((MBXPrismCell *)cell).mybAppIcon=icon;[(MBXPrismCell *)cell refreshContent];}}
  return cell;}
 UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];cell.backgroundColor=UIColor.clearColor;cell.selectionStyle=UITableViewCellSelectionStyleNone;
 UIView *content=nil;
 if([dash isEqual:@"grid"]){
  NSArray *snap=[self dashSnapshot];NSArray<NSNumber *> *calls=snap[3],*texts=snap[4];NSInteger web=[snap[0] integerValue],allowed=[snap[1] integerValue],apps=[snap[5] integerValue],popB=[snap[6] integerValue],popA=[snap[7] integerValue],redB=[snap[8] integerValue],redA=[snap[9] integerValue];
  NSInteger callsToday=calls.lastObject.integerValue,textsToday=texts.lastObject.integerValue;
  // Data used in the last 24 hours, straight from the saved totals (byte totals only).
  NSDictionary *file=[NSDictionary dictionaryWithContentsOfFile:MBXNetHistoryFile()];NSDictionary *hours=[file isKindOfClass:NSDictionary.class]&&[file[@"Hours"] isKindOfClass:NSDictionary.class]?file[@"Hours"]:@{};
  long nowHour=(long)time(NULL)/3600;double total=0;NSMutableArray *per=[NSMutableArray array];
  for(long i=23;i>=0;i--){id v=hours[[NSString stringWithFormat:@"%ld",nowHour-i]];double sum=0;if([v isKindOfClass:NSArray.class]&&[v count]==4)for(NSNumber *x in v)sum+=x.doubleValue;total+=sum;[per addObject:@(sum)];}
  NSArray *cards=@[
   [[MBXDashCard alloc] initWithSymbol:@"hand.raised.fill" caption:@"Domains Blocked" value:[NSString stringWithFormat:@"%ld",(long)web] detail:@"ads and trackers" tone:MBXToneRose spark:nil],
   [[MBXDashCard alloc] initWithSymbol:@"checkmark.circle.fill" caption:@"Domains Allowed" value:[NSString stringWithFormat:@"%ld",(long)allowed] detail:@"let through" tone:MBXToneGreen spark:nil],
   [[MBXDashCard alloc] initWithSymbol:@"macwindow.on.rectangle" caption:@"Pop-ups Blocked" value:[NSString stringWithFormat:@"%ld",(long)popB] detail:@"new windows stopped" tone:MBXToneRose spark:nil],
   [[MBXDashCard alloc] initWithSymbol:@"macwindow" caption:@"Pop-ups Allowed" value:[NSString stringWithFormat:@"%ld",(long)popA] detail:@"sites you allowed" tone:MBXToneGreen spark:nil],
   [[MBXDashCard alloc] initWithSymbol:@"arrow.triangle.branch" caption:@"Redirects Blocked" value:[NSString stringWithFormat:@"%ld",(long)redB] detail:@"app opens stopped" tone:MBXToneViolet spark:nil],
   [[MBXDashCard alloc] initWithSymbol:@"arrow.up.forward.app" caption:@"Redirects Allowed" value:[NSString stringWithFormat:@"%ld",(long)redA] detail:@"app opens let through" tone:MBXToneGreen spark:nil],
   [[MBXDashCard alloc] initWithSymbol:@"phone.down.fill" caption:@"Calls Blocked" value:[NSString stringWithFormat:@"%ld",(long)callsToday] detail:@"today" tone:MBXToneRose spark:calls],
   [[MBXDashCard alloc] initWithSymbol:@"message.badge.filled.fill" caption:@"Texts Blocked" value:[NSString stringWithFormat:@"%ld",(long)textsToday] detail:@"today" tone:MBXToneBlue spark:texts],
   [[MBXDashCard alloc] initWithSymbol:@"chart.line.uptrend.xyaxis" caption:@"Data" value:MBXBytesText(total) detail:@"used" tone:MBXToneTeal spark:total>0?per:nil],
   [[MBXDashCard alloc] initWithSymbol:@"waveform.path.ecg" caption:@"Activity" value:[NSString stringWithFormat:@"%ld",(long)apps] detail:@"apps reached the internet" tone:MBXToneViolet spark:nil]];
  NSArray *pair=row[@"pair"];NSMutableArray *chosen=[NSMutableArray array];
  for(NSNumber *n in pair){UIControl *card=cards[n.unsignedIntegerValue];card.tag=n.integerValue;[card addTarget:self action:@selector(cardTapped:) forControlEvents:UIControlEventTouchUpInside];[chosen addObject:card];}
  UIStackView *grid=[[UIStackView alloc] initWithArrangedSubviews:chosen];grid.axis=UILayoutConstraintAxisHorizontal;grid.spacing=12;grid.distribution=UIStackViewDistributionFillEqually;content=grid;
 }else if([dash isEqual:@"pulse"]){
  Class viewClass=NSClassFromString(@"MBXPulseView");
  if(viewClass)content=((UIView *(*)(id,SEL,NSInteger))objc_msgSend)([viewClass alloc],NSSelectorFromString(@"initWithRange:"),1);
  cell.selectionStyle=UITableViewCellSelectionStyleDefault;
 }else if([dash isEqual:@"week"]){
  UIView *card=[UIView new];card.backgroundColor=MBXGroupFill();card.layer.cornerRadius=MBXCardRadius;card.layer.cornerCurve=kCACornerCurveContinuous;card.layer.borderWidth=1;card.layer.borderColor=MBXHairline().CGColor;
  MBXBarChart *chart=[[MBXBarChart alloc] initWithFrame:CGRectMake(0,0,10,140)];chart.translatesAutoresizingMaskIntoConstraints=NO;chart.values=row[@"values"];chart.labels=row[@"labels"];chart.summary=row[@"summary"];chart.barColor=MBXToneColor((MBXTone)[row[@"tone"] integerValue]);
  [card addSubview:chart];[NSLayoutConstraint activateConstraints:@[[chart.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],[chart.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],[chart.heightAnchor constraintEqualToConstant:140],[chart.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],[chart.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14]]];
  content=card;BOOL grow=!self.week;self.week=YES;dispatch_async(dispatch_get_main_queue(),^{[chart reloadAnimated:grow];});cell.selectionStyle=UITableViewCellSelectionStyleDefault;
 }
 if(content){
  content.translatesAutoresizingMaskIntoConstraints=NO;[cell.contentView addSubview:content];
  [NSLayoutConstraint activateConstraints:@[[content.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:4],[content.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-4],[content.leadingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.leadingAnchor],[content.trailingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.trailingAnchor]]];
 }
 return cell;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];NSString *open=row[@"open"];
 if(!open){[super tableView:t didSelectRowAtIndexPath:p];return;}
 [t deselectRowAtIndexPath:p animated:YES];
 if([open isEqual:@"app"]){MBXActivityAppController *page=[MBXActivityAppController new];page.appName=row[@"appName"];[self.navigationController pushViewController:page animated:YES];return;}
 [self openKind:open];
}
@end

#endif
