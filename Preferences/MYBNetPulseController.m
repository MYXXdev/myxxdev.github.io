#import "MYBMenuBase.h"
#import "MYBDesign.h"
#import "../Shared/MYBNetOff.h"
#import "../Shared/MYBNetCounters.h"
#import "../Shared/MYBNetMonitor.h"
#import "../Shared/MYBDNSWatch.h"
#import <notify.h>
#import <QuartzCore/QuartzCore.h>

// Network Pulse: a live look at how much this iPhone is sending and receiving, over Wi-Fi and over cellular, with a short history, plus the status of
// Net Guard (the service that keeps apps set to Off off the network) and a pause switch. The history is kept by Net Guard (Shared/MYBNetCounters.h):
// only byte totals per minute and hour, never an app, an address or a website. The live speed is read here, once a second, only while this screen is open.

static unsigned long long PulseDelta(unsigned long long now,unsigned long long before){return now>=before?now-before:now;}
static UILabel *PulseLabel(NSString *text,CGFloat size,UIFontWeight weight,UIColor *color){
 UILabel *l=[UILabel new];l.text=text;l.font=MYBFont(size,weight);l.textColor=color;l.numberOfLines=1;l.adjustsFontSizeToFitWidth=YES;l.minimumScaleFactor=.75;return l;
}
static UIView *PulseCard(void){
 UIView *card=[UIView new];card.backgroundColor=MYBGroupFill();card.layer.cornerRadius=MYBCardRadius;card.layer.cornerCurve=kCACornerCurveContinuous;
 card.layer.borderWidth=1;card.layer.borderColor=MYBHairline().CGColor;return card;
}
static UIView *PulseInset(UIView *inner,CGFloat top,CGFloat bottom){
 UIView *wrap=[UIView new];inner.translatesAutoresizingMaskIntoConstraints=NO;[wrap addSubview:inner];
 [NSLayoutConstraint activateConstraints:@[[inner.leadingAnchor constraintEqualToAnchor:wrap.leadingAnchor constant:MYBMargin],[inner.trailingAnchor constraintEqualToAnchor:wrap.trailingAnchor constant:-MYBMargin],[inner.topAnchor constraintEqualToAnchor:wrap.topAnchor constant:top],[inner.bottomAnchor constraintEqualToAnchor:wrap.bottomAnchor constant:-bottom]]];
 return wrap;
}
static void PulsePad(UIView *card,UIView *content,CGFloat pad){
 content.translatesAutoresizingMaskIntoConstraints=NO;[card addSubview:content];
 [NSLayoutConstraint activateConstraints:@[[content.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:pad],[content.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-pad],[content.topAnchor constraintEqualToAnchor:card.topAnchor constant:pad],[content.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-pad]]];
}

// ---- the graph ---------------------------------------------------------------------------------------------------------------------------
@interface MYBPulseChart : UIView
@property(nonatomic,copy) NSArray<NSNumber *> *wifiValues,*cellValues;
@property(nonatomic,copy) NSString *leftText,*rightText,*emptyText;
@end
@implementation MYBPulseChart
- (instancetype)initWithFrame:(CGRect)frame{
 self=[super initWithFrame:frame];
 if(self){self.backgroundColor=UIColor.clearColor;self.opaque=NO;self.isAccessibilityElement=YES;self.accessibilityTraits=UIAccessibilityTraitImage;}
 return self;
}
- (void)drawSeries:(NSArray<NSNumber *> *)values color:(UIColor *)color plot:(CGRect)plot peak:(double)peak context:(CGContextRef)g{
 NSUInteger n=values.count;if(n<2)return;
 CGPoint *pts=(CGPoint *)malloc(sizeof(CGPoint)*n);if(!pts)return;
 for(NSUInteger i=0;i<n;i++){
  double v=values[i].doubleValue;if(v<0)v=0;
  pts[i]=CGPointMake(plot.origin.x+plot.size.width*(CGFloat)i/(CGFloat)(n-1),CGRectGetMaxY(plot)-(CGFloat)(v/peak)*(plot.size.height-4));
 }
 CGMutablePathRef line=CGPathCreateMutable();CGPathMoveToPoint(line,NULL,pts[0].x,pts[0].y);
 for(NSUInteger i=1;i<n;i++){CGPoint mid=CGPointMake((pts[i-1].x+pts[i].x)/2,(pts[i-1].y+pts[i].y)/2);CGPathAddQuadCurveToPoint(line,NULL,pts[i-1].x,pts[i-1].y,mid.x,mid.y);}
 CGPathAddLineToPoint(line,NULL,pts[n-1].x,pts[n-1].y);
 CGMutablePathRef fill=CGPathCreateMutableCopy(line);CGPathAddLineToPoint(fill,NULL,pts[n-1].x,CGRectGetMaxY(plot));CGPathAddLineToPoint(fill,NULL,pts[0].x,CGRectGetMaxY(plot));CGPathCloseSubpath(fill);
 CGContextSaveGState(g);CGContextAddPath(g,fill);CGContextClip(g);
 CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
 CGGradientRef gradient=CGGradientCreateWithColors(space,(__bridge CFArrayRef)@[(id)[color colorWithAlphaComponent:.34].CGColor,(id)[color colorWithAlphaComponent:0].CGColor],NULL);
 CGContextDrawLinearGradient(g,gradient,CGPointMake(0,plot.origin.y),CGPointMake(0,CGRectGetMaxY(plot)),0);
 CGGradientRelease(gradient);CGColorSpaceRelease(space);CGContextRestoreGState(g);
 CGContextSaveGState(g);CGContextAddPath(g,line);CGContextSetStrokeColorWithColor(g,color.CGColor);CGContextSetLineWidth(g,2);CGContextSetLineJoin(g,kCGLineJoinRound);CGContextSetLineCap(g,kCGLineCapRound);CGContextStrokePath(g);CGContextRestoreGState(g);
 CGPathRelease(line);CGPathRelease(fill);free(pts);
}
- (void)drawRect:(CGRect)rect{
 (void)rect;CGContextRef g=UIGraphicsGetCurrentContext();if(!g)return;
 CGFloat labelHeight=16;CGRect plot=CGRectMake(0,4,self.bounds.size.width,self.bounds.size.height-4-labelHeight);
 CGContextSetStrokeColorWithColor(g,[UIColor colorWithWhite:1 alpha:.08].CGColor);CGContextSetLineWidth(g,1);
 for(int i=0;i<=3;i++){CGFloat y=round(plot.origin.y+plot.size.height*i/3.0)+.5;CGContextMoveToPoint(g,0,y);CGContextAddLineToPoint(g,plot.size.width,y);}
 CGContextStrokePath(g);
 double peak=0;for(NSNumber *v in self.wifiValues)peak=MAX(peak,v.doubleValue);for(NSNumber *v in self.cellValues)peak=MAX(peak,v.doubleValue);
 NSDictionary *small=@{NSFontAttributeName:MYBFont(10,UIFontWeightMedium),NSForegroundColorAttributeName:MYBMuted()};
 if(peak>0){
  [self drawSeries:self.cellValues color:MYBToneColor(MYBToneGreen) plot:plot peak:peak context:g];
  [self drawSeries:self.wifiValues color:MYBToneColor(MYBToneBlue) plot:plot peak:peak context:g];
  NSString *top=[NSString stringWithFormat:@"peak %@",MYBBytesText(peak)];[top drawAtPoint:CGPointMake(2,plot.origin.y+2) withAttributes:small];
 }else if(self.emptyText.length){
  CGSize size=[self.emptyText sizeWithAttributes:small];[self.emptyText drawAtPoint:CGPointMake((self.bounds.size.width-size.width)/2,plot.origin.y+(plot.size.height-size.height)/2) withAttributes:small];
 }
 CGFloat y=self.bounds.size.height-labelHeight+3;
 [self.leftText drawAtPoint:CGPointMake(0,y) withAttributes:small];
 CGSize rs=[self.rightText sizeWithAttributes:small];[self.rightText drawAtPoint:CGPointMake(self.bounds.size.width-rs.width,y) withAttributes:small];
}
@end

// ---- the screen --------------------------------------------------------------------------------------------------------------------------
@interface MYBNetPulseController : MYBMenuBase
@property(nonatomic,strong) UILabel *downLabel,*upLabel,*wifiTotal,*cellTotal;
@property(nonatomic,strong) MYBPulseChart *chart;
@property(nonatomic,strong) UISegmentedControl *range;
@property(nonatomic,strong) NSTimer *liveTimer;
@property(nonatomic,assign) MYBNetTotals lastTotals;
@property(nonatomic,assign) CFTimeInterval lastTime;
@property(nonatomic,assign) NSInteger rangeIndex;
@property(nonatomic,assign) NSInteger chartTick;
@end
@implementation MYBNetPulseController
- (NSString *)heroTitle{return @"Network Pulse";}
- (NSString *)heroDetail{return @"What this iPhone sends and receives.";}
- (UIView *)liveCard{
 UIView *card=PulseCard();
 self.downLabel=PulseLabel(@"—",26,UIFontWeightBold,UIColor.whiteColor);self.downLabel.font=MYBRoundedFont(26,UIFontWeightBold);
 self.upLabel=PulseLabel(@"—",26,UIFontWeightBold,UIColor.whiteColor);self.upLabel.font=MYBRoundedFont(26,UIFontWeightBold);
 UILabel *downCap=PulseLabel(@"↓  RECEIVING",11,UIFontWeightSemibold,MYBToneColor(MYBToneBlue));
 UILabel *upCap=PulseLabel(@"↑  SENDING",11,UIFontWeightSemibold,MYBToneColor(MYBToneGreen));
 UIStackView *left=[[UIStackView alloc] initWithArrangedSubviews:@[downCap,self.downLabel]];left.axis=UILayoutConstraintAxisVertical;left.spacing=4;
 UIStackView *right=[[UIStackView alloc] initWithArrangedSubviews:@[upCap,self.upLabel]];right.axis=UILayoutConstraintAxisVertical;right.spacing=4;
 UIView *divider=[UIView new];divider.backgroundColor=MYBHairline();[divider.widthAnchor constraintEqualToConstant:1].active=YES;
 UIStackView *row=[[UIStackView alloc] initWithArrangedSubviews:@[left,divider,right]];row.axis=UILayoutConstraintAxisHorizontal;row.spacing=16;row.distribution=UIStackViewDistributionFill;
 [left.widthAnchor constraintEqualToAnchor:right.widthAnchor].active=YES;
 PulsePad(card,row,16);
 card.isAccessibilityElement=NO;
 return card;
}
- (UIView *)graphCard{
 UIView *card=PulseCard();
 UILabel *title=PulseLabel(@"Usage",17,UIFontWeightSemibold,UIColor.whiteColor);
 self.range=[[UISegmentedControl alloc] initWithItems:@[@"1 Hour",@"24 Hours",@"7 Days"]];self.range.selectedSegmentIndex=self.rangeIndex;
 self.range.selectedSegmentTintColor=MYBAccent();
 [self.range setTitleTextAttributes:@{NSForegroundColorAttributeName:MYBMuted(),NSFontAttributeName:MYBFont(12,UIFontWeightSemibold)} forState:UIControlStateNormal];
 [self.range setTitleTextAttributes:@{NSForegroundColorAttributeName:UIColor.blackColor,NSFontAttributeName:MYBFont(12,UIFontWeightSemibold)} forState:UIControlStateSelected];
 [self.range addTarget:self action:@selector(rangeChanged:) forControlEvents:UIControlEventValueChanged];
 [title setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
 UIStackView *head=[[UIStackView alloc] initWithArrangedSubviews:@[title,self.range]];head.axis=UILayoutConstraintAxisHorizontal;head.spacing=12;head.alignment=UIStackViewAlignmentCenter;
 self.chart=[MYBPulseChart new];[self.chart.heightAnchor constraintEqualToConstant:132].active=YES;
 self.wifiTotal=PulseLabel(@"Wi-Fi",12,UIFontWeightMedium,MYBToneColor(MYBToneBlue));self.cellTotal=PulseLabel(@"Cellular",12,UIFontWeightMedium,MYBToneColor(MYBToneGreen));
 self.cellTotal.textAlignment=NSTextAlignmentRight;
 UIStackView *legend=[[UIStackView alloc] initWithArrangedSubviews:@[self.wifiTotal,self.cellTotal]];legend.axis=UILayoutConstraintAxisHorizontal;legend.spacing=8;legend.distribution=UIStackViewDistributionFillEqually;
 UIStackView *column=[[UIStackView alloc] initWithArrangedSubviews:@[head,self.chart,legend]];column.axis=UILayoutConstraintAxisVertical;column.spacing=12;
 PulsePad(card,column,16);
 return card;
}
- (UIView *)makeHero{
 UIView *outer=[UIView new];
 UIView *badge=MYBHeroBadge(@"waveform.path.ecg",MYBToneBlue,[self heroTitle],[self heroDetail]);
 UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[badge,PulseInset([self liveCard],0,0),PulseInset([self graphCard],0,0)]];
 stack.axis=UILayoutConstraintAxisVertical;stack.spacing=14;stack.translatesAutoresizingMaskIntoConstraints=NO;
 [outer addSubview:stack];
 [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:outer.topAnchor],[stack.leadingAnchor constraintEqualToAnchor:outer.leadingAnchor],[stack.trailingAnchor constraintEqualToAnchor:outer.trailingAnchor],[stack.bottomAnchor constraintEqualToAnchor:outer.bottomAnchor constant:-6]]];
 [self reloadChart];
 return outer;
}
- (void)rangeChanged:(UISegmentedControl *)control{self.rangeIndex=control.selectedSegmentIndex;[self reloadChart];}
// Turns Net Guard's saved totals into the points of the chosen range (oldest first) and the totals under the graph.
- (void)reloadChart{
 NSDictionary *file=[NSDictionary dictionaryWithContentsOfFile:MYBNetHistoryFile()];BOOL haveFile=[file isKindOfClass:NSDictionary.class];
 NSDictionary *minutes=haveFile&&[file[@"Minutes"] isKindOfClass:NSDictionary.class]?file[@"Minutes"]:@{},*hours=haveFile&&[file[@"Hours"] isKindOfClass:NSDictionary.class]?file[@"Hours"]:@{};
 long nowSeconds=(long)time(NULL),nowMinute=nowSeconds/60,nowHour=nowMinute/60;
 NSInteger n=self.rangeIndex==0?60:(self.rangeIndex==1?24:7);
 __block struct{double wifi[60],cell[60];unsigned long long total[4];}acc;memset(&acc,0,sizeof acc);
 void (^add)(NSInteger,id)=^(NSInteger slot,id value){
  __typeof__(acc) *a=&acc;
  if(slot<0||slot>=n||![value isKindOfClass:NSArray.class]||[value count]!=4)return;
  unsigned long long v[4];for(int i=0;i<4;i++)v[i]=[[value objectAtIndex:i] unsignedLongLongValue];
  a->wifi[slot]+=(double)(v[0]+v[1]);a->cell[slot]+=(double)(v[2]+v[3]);for(int i=0;i<4;i++)a->total[i]+=v[i];
 };
 if(self.rangeIndex==0){for(NSInteger i=0;i<n;i++)add(i,minutes[[NSString stringWithFormat:@"%ld",nowMinute-(n-1-i)]]);}
 else if(self.rangeIndex==1){for(NSInteger i=0;i<n;i++)add(i,hours[[NSString stringWithFormat:@"%ld",nowHour-(n-1-i)]]);}
 else{
  long zone=(long)NSTimeZone.localTimeZone.secondsFromGMT,today=(nowSeconds+zone)/86400;
  for(NSString *key in hours){long day=(key.longLongValue*3600+zone)/86400;long age=today-day;if(age>=0&&age<n)add(n-1-age,hours[key]);}
 }
 NSMutableArray *w=[NSMutableArray arrayWithCapacity:n],*c=[NSMutableArray arrayWithCapacity:n];
 for(NSInteger i=0;i<n;i++){[w addObject:@(acc.wifi[i])];[c addObject:@(acc.cell[i])];}
 self.chart.wifiValues=w;self.chart.cellValues=c;
 self.chart.leftText=self.rangeIndex==0?@"60 min ago":(self.rangeIndex==1?@"24 h ago":@"7 days ago");self.chart.rightText=@"now";
 self.chart.emptyText=haveFile?@"No traffic in this period":@"Collecting data, the first points appear within a minute";
 self.chart.accessibilityLabel=[NSString stringWithFormat:@"Usage graph. Wi-Fi %@ received, %@ sent. Cellular %@ received, %@ sent.",MYBBytesText((double)acc.total[0]),MYBBytesText((double)acc.total[1]),MYBBytesText((double)acc.total[2]),MYBBytesText((double)acc.total[3])];
 self.wifiTotal.text=[NSString stringWithFormat:@"Wi-Fi  ↓ %@  ↑ %@",MYBBytesText((double)acc.total[0]),MYBBytesText((double)acc.total[1])];
 self.cellTotal.text=[NSString stringWithFormat:@"Cellular  ↓ %@  ↑ %@",MYBBytesText((double)acc.total[2]),MYBBytesText((double)acc.total[3])];
 [self.chart setNeedsDisplay];
}
- (void)tick{
 MYBNetTotals now=MYBNetReadTotals();CFTimeInterval t=CACurrentMediaTime();
 if(!now.ok){self.downLabel.text=@"—";self.upLabel.text=@"—";self.lastTime=0;return;}
 if(self.lastTime>0&&t-self.lastTime>.2){
  MYBNetTotals p=self.lastTotals;double dt=t-self.lastTime;
  double down=(double)(PulseDelta(now.wifiRx,p.wifiRx)+PulseDelta(now.cellRx,p.cellRx))/dt,up=(double)(PulseDelta(now.wifiTx,p.wifiTx)+PulseDelta(now.cellTx,p.cellTx))/dt;
  self.downLabel.text=[MYBBytesText(down) stringByAppendingString:@"/s"];self.upLabel.text=[MYBBytesText(up) stringByAppendingString:@"/s"];
 }
 self.lastTotals=now;self.lastTime=t;
 if(++self.chartTick%15==0)[self reloadChart];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];[self reloadChart];}
- (void)viewDidAppear:(BOOL)animated{
 [super viewDidAppear:animated];
 [self.liveTimer invalidate];self.lastTime=0;self.chartTick=0;
 __weak typeof(self) weak=self;
 self.liveTimer=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer){(void)timer;[weak tick];}];
 [self tick];
}
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];[self.liveTimer invalidate];self.liveTimer=nil;}
- (void)dealloc{[self.liveTimer invalidate];}

// Net Guard's own report (Net Guard writes it each time it applies the list).
- (NSDictionary *)guardLine{
 NSDictionary *s=[NSDictionary dictionaryWithContentsOfFile:MYBNetStatusFile()];
 NSString *state=[s[@"State"] isKindOfClass:NSString.class]?s[@"State"]:@"";NSInteger apps=[s[@"Apps"] integerValue],rules=[s[@"Rules"] integerValue],refused=[s[@"Refused"] integerValue];
 NSInteger offCount=(NSInteger)MYBNetOffRead().count;
 if(!s)return @{@"detail":@"Starting up. If this stays, open Help & Repair.",@"tone":@(MYBToneAmber),@"icon":@"shield.lefthalf.filled"};
 if([state isEqual:@"enforcing"])return @{@"detail":[NSString stringWithFormat:@"Blocking %ld app%@ on Wi-Fi and cellular (%ld rules).",(long)apps,apps==1?@"":@"s",(long)rules],@"tone":@(MYBToneGreen),@"icon":@"checkmark.shield.fill"};
 if([state isEqual:@"idle"])return @{@"detail":@"Ready. No app is set to Off.",@"tone":@(MYBToneGreen),@"icon":@"checkmark.shield.fill"};
 if([state isEqual:@"paused"])return @{@"detail":[NSString stringWithFormat:@"Paused. %ld app%@ set to Off can reach the internet until you resume.",(long)offCount,offCount==1?@"":@"s"],@"tone":@(MYBToneAmber),@"icon":@"pause.circle.fill"};
 if([state isEqual:@"off-switch"])return @{@"detail":@"The emergency switch file is present, so nothing is blocked. Delete NetGuard.off to resume.",@"tone":@(MYBToneAmber),@"icon":@"exclamationmark.shield.fill"};
 if([state isEqual:@"partial"])return @{@"detail":[NSString stringWithFormat:@"%ld rule%@ applied, %ld refused by iOS. Send NetGuard.log from the MYbloXXOne folder to the developer.",(long)rules,rules==1?@"":@"s",(long)refused],@"tone":@(MYBToneAmber),@"icon":@"exclamationmark.shield.fill"};
 if([state isEqual:@"breaker"])return @{@"detail":@"Net Guard restarted too often and is resting for ten minutes. Nothing is blocked meanwhile.",@"tone":@(MYBToneRose),@"icon":@"exclamationmark.shield.fill"};
 if([state isEqual:@"too-many"])return @{@"detail":@"Too many rules were needed. Nothing is blocked. Set fewer apps to Off.",@"tone":@(MYBToneRose),@"icon":@"exclamationmark.shield.fill"};
 return @{@"detail":@"iOS did not accept the blocking rules, so Off cannot be enforced. Send NetGuard.log from the MYbloXXOne folder to the developer.",@"tone":@(MYBToneRose),@"icon":@"xmark.shield.fill"};
}
- (void)rebuildMenu{
 self.title=@"Network Pulse";
 NSDictionary *line=[self guardLine];NSInteger offCount=(NSInteger)MYBNetOffRead().count;
 self.menuSections=@[
  @{@"title":@"NET GUARD",@"rows":@[
   @{@"title":@"Disable Internet",@"detail":line[@"detail"],@"icon":line[@"icon"],@"accent":@YES,@"tone":line[@"tone"]},
   @{@"title":@"Record Allowed Lookups",@"detail":[self dnsWatchLine],@"icon":@"eye.fill",@"accent":@YES,@"tone":@(MYBToneTeal),@"switch":@"dnswatch"},
   @{@"title":@"Pause Blocking",@"detail":@"Lets every app online again until you switch this off. Your choices are kept.",@"icon":@"pause.circle.fill",@"accent":@YES,@"tone":@(MYBToneAmber),@"switch":@"paused"}],
   @"footer":@"Net Guard asks iOS itself to drop every connection made for an app set to Off, on Wi-Fi and cellular. If anything ever goes wrong, Pause Blocking undoes all of it at once."},
  @{@"title":@"TOOLS",@"rows":@[
   @{@"title":@"Apps",@"detail":@"Which apps used how much, on Wi-Fi and on cellular",@"icon":@"chart.bar.xaxis",@"accent":@YES,@"tone":@(MYBToneViolet),@"page":@"MYBNetAppsController",@"action":@"openPage"},
   @{@"title":@"Connections",@"detail":@"What each app connected to, open now and recent",@"icon":@"point.3.connected.trianglepath.dotted",@"accent":@YES,@"tone":@(MYBToneBlue),@"page":@"MYBNetConnectionsController",@"action":@"openPage"},
   @{@"title":@"This Network",@"detail":@"Devices on the Wi-Fi you are joined to",@"icon":@"wifi.router.fill",@"accent":@YES,@"tone":@(MYBToneGreen),@"page":@"MYBNetLanController",@"action":@"openPage"},
   @{@"title":@"DNS Servers",@"detail":@"Encrypted DNS for every network, no profile needed",@"icon":@"lock.shield.fill",@"accent":@YES,@"tone":@(MYBToneAmber),@"page":@"MYBNetDNSController",@"action":@"openPage"},
   @{@"title":@"Blocked Servers",@"detail":MYBServersRead().count?[NSString stringWithFormat:@"%lu blocked for every app",(unsigned long)MYBServersRead().count]:@"Stop every app from reaching an address or website",@"icon":@"server.rack",@"accent":@YES,@"tone":@(MYBToneRose),@"page":@"MYBNetServersController",@"action":@"openPage"}]},
  @{@"title":@"APPS",@"rows":@[
   @{@"title":@"App Network Choices",@"detail":offCount?[NSString stringWithFormat:@"%ld app%@ set to Off",(long)offCount,offCount==1?@"":@"s"]:@"Off, Wi-Fi only or Wi-Fi & Data for each app",@"icon":@"list.bullet.rectangle",@"accent":@YES,@"tone":@(MYBToneBlue),@"page":@"MYBAppNetworkController",@"action":@"openPage"}],
   @"footer":@"The graph counts only how many bytes went over Wi-Fi and cellular. It does not know which app or website they belong to, and nothing leaves this iPhone."}];
 [self.tableView reloadData];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];NSString *key=row[@"switch"];
 MYBPrismCell *cell=[self cardForEntry:row table:t];
 if(key.length){
  MYBPrismSwitch *toggle=[MYBPrismSwitch new];toggle.key=key;toggle.onTintColor=MYBAccent();toggle.on=[key isEqual:@"dnswatch"]?MYBDNSWatchOn():MYBNetPausedRead();
  [toggle addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];cell.mybAccessoryView=toggle;cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];
 }
 return cell;
}
- (NSString *)dnsWatchLine{
 NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:MYBDNSStatusFile()];NSString *state=[d isKindOfClass:NSDictionary.class]?d[@"State"]:nil;
 if(!MYBDNSWatchOn())return @"Off. Activity lists blocked sites only.";
 if([state isEqual:@"watching"])return [NSString stringWithFormat:@"On. %ld lookups noted since Net Guard started.",(long)[d[@"Lookups"] integerValue]];
 if([state isEqual:@"quiet"])return @"On. Waiting for the first lookup.";
 if([state isEqual:@"unknown-layout"])return @"The lookup service sends messages this iOS version does not match. Send NetGuard.log to the developer.";
 if([state isEqual:@"no-hook"])return @"Not running yet. Restart the iPhone’s lookup service by respringing or rebooting once.";
 return @"On. Shows every site an app looked up as allowed in Activity.";
}
- (void)switchChanged:(MYBPrismSwitch *)toggle{
 if([toggle.key isEqual:@"dnswatch"]){
  if(!MYBDNSWatchSet(toggle.on))MYBMessage(self,@"Couldn’t change it",@"Your previous setting is kept.");
  [self rebuildMenu];return;
 }
 [self pauseChanged:toggle];
}
- (void)pauseChanged:(MYBPrismSwitch *)toggle{
 if(MYBNetPausedSet(toggle.on))notify_post(MYB_NETOFF_NOTIFY);
 else if(MYBNetPausedRead()!=toggle.on)MYBMessage(self,@"Couldn’t save",@"Your previous setting is kept.");
 // Net Guard answers within a moment; show its new state shortly after.
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.2*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[self rebuildMenu];});
}
@end
