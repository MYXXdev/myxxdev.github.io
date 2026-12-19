#import "MBXMenuBase.h"
#import "MBXDesign.h"
#import "../Shared/MBXNetOff.h"
#import "../Shared/MBXNetCounters.h"
#import "../Shared/MBXNetMonitor.h"
#import "../Shared/MBXMYbloXXProfile.h"
#import "../Shared/MBXConnectivity.h"
#import "../Shared/MBXPrivateCallsStore.h"
#import <notify.h>
#import <QuartzCore/QuartzCore.h>

// Data view (shown inside Protection Activity, Data tab): a live look at how much this iPhone is sending and receiving, over Wi-Fi and over cellular, with a short history, plus the status of
// Net Guard (the service that keeps apps set to Off off the network) and a pause switch. The history is kept by Net Guard (Shared/MBXNetCounters.h):
// only byte totals per minute and hour, never an app, an address or a website. The live speed is read here, once a second, only while this screen is open.

static UILabel *PulseLabel(NSString *text,CGFloat size,UIFontWeight weight,UIColor *color){
 UILabel *l=[UILabel new];l.text=text;l.font=MBXFont(size,weight);l.textColor=color;l.numberOfLines=1;l.adjustsFontSizeToFitWidth=YES;l.minimumScaleFactor=.75;return l;
}
static UIView *PulseCard(void){
 UIView *card=[UIView new];card.backgroundColor=MBXGroupFill();card.layer.cornerRadius=MBXCardRadius;card.layer.cornerCurve=kCACornerCurveContinuous;
 card.layer.borderWidth=1;card.layer.borderColor=MBXHairline().CGColor;return card;
}
static void PulsePad(UIView *card,UIView *content,CGFloat pad){
 content.translatesAutoresizingMaskIntoConstraints=NO;[card addSubview:content];
 [NSLayoutConstraint activateConstraints:@[[content.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:pad],[content.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-pad],[content.topAnchor constraintEqualToAnchor:card.topAnchor constant:pad],[content.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-pad]]];
}

// ---- the graph ---------------------------------------------------------------------------------------------------------------------------
@interface MBXPulseChart : UIView
@property(nonatomic,copy) NSArray<NSNumber *> *wifiValues,*cellValues;
@property(nonatomic,copy) NSString *leftText,*rightText,*emptyText;
@end
@implementation MBXPulseChart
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
 NSDictionary *small=@{NSFontAttributeName:MBXFont(10,UIFontWeightMedium),NSForegroundColorAttributeName:MBXMuted()};
 if(peak>0){
  [self drawSeries:self.cellValues color:MBXToneColor(MBXToneGreen) plot:plot peak:peak context:g];
  [self drawSeries:self.wifiValues color:MBXToneColor(MBXToneBlue) plot:plot peak:peak context:g];
  NSString *top=[NSString stringWithFormat:@"peak %@",MBXBytesText(peak)];[top drawAtPoint:CGPointMake(2,plot.origin.y+2) withAttributes:small];
 }else if(self.emptyText.length){
  CGSize size=[self.emptyText sizeWithAttributes:small];[self.emptyText drawAtPoint:CGPointMake((self.bounds.size.width-size.width)/2,plot.origin.y+(plot.size.height-size.height)/2) withAttributes:small];
 }
 CGFloat y=self.bounds.size.height-labelHeight+3;
 [self.leftText drawAtPoint:CGPointMake(0,y) withAttributes:small];
 CGSize rs=[self.rightText sizeWithAttributes:small];[self.rightText drawAtPoint:CGPointMake(self.bounds.size.width-rs.width,y) withAttributes:small];
}
@end

// ---- the view ----------------------------------------------------------------------------------------------------------------------------
// One view with the live speed card and the usage chart. The owner sets rangeIndex (0 = 1 hour, 1 = 24 hours, 2 = 7 days). The one-second timer runs only while the view is on screen.
@interface MBXPulseView : UIView
@property(nonatomic,strong) UILabel *downLabel,*upLabel,*wifiTotal,*cellTotal;
@property(nonatomic,strong) MBXPulseChart *chart;
@property(nonatomic,strong) NSTimer *liveTimer;
@property(nonatomic,assign) MBXNetTotals lastTotals;
@property(nonatomic,assign) CFTimeInterval lastTime;
@property(nonatomic,assign) NSInteger rangeIndex;
@property(nonatomic,assign) NSInteger chartTick;
@property(nonatomic,strong) NSMutableArray *samples;
- (instancetype)initWithRange:(NSInteger)range;
@end
@implementation MBXPulseView
- (instancetype)initWithRange:(NSInteger)range{
 self=[super initWithFrame:CGRectZero];
 if(self){
  self.rangeIndex=range;
  UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[[self liveCard],[self graphCard]]];
  stack.axis=UILayoutConstraintAxisVertical;stack.spacing=14;stack.translatesAutoresizingMaskIntoConstraints=NO;
  [self addSubview:stack];
  [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:self.topAnchor],[stack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],[stack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],[stack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor]]];
  [self reloadChart];
 }
 return self;
}
- (UIView *)liveCard{
 UIView *card=PulseCard();
 self.downLabel=PulseLabel(@"...",26,UIFontWeightBold,UIColor.whiteColor);self.downLabel.font=MBXRoundedFont(26,UIFontWeightBold);
 self.upLabel=PulseLabel(@"...",26,UIFontWeightBold,UIColor.whiteColor);self.upLabel.font=MBXRoundedFont(26,UIFontWeightBold);
 UILabel *downCap=PulseLabel(@"↓  RECEIVING",11,UIFontWeightSemibold,MBXToneColor(MBXToneBlue));
 UILabel *upCap=PulseLabel(@"↑  SENDING",11,UIFontWeightSemibold,MBXToneColor(MBXToneGreen));
 UIStackView *left=[[UIStackView alloc] initWithArrangedSubviews:@[downCap,self.downLabel]];left.axis=UILayoutConstraintAxisVertical;left.spacing=4;
 UIStackView *right=[[UIStackView alloc] initWithArrangedSubviews:@[upCap,self.upLabel]];right.axis=UILayoutConstraintAxisVertical;right.spacing=4;
 UIView *divider=[UIView new];divider.backgroundColor=MBXHairline();[divider.widthAnchor constraintEqualToConstant:1].active=YES;
 UIStackView *row=[[UIStackView alloc] initWithArrangedSubviews:@[left,divider,right]];row.axis=UILayoutConstraintAxisHorizontal;row.spacing=16;row.distribution=UIStackViewDistributionFill;
 [left.widthAnchor constraintEqualToAnchor:right.widthAnchor].active=YES;
 PulsePad(card,row,16);
 card.isAccessibilityElement=NO;
 return card;
}
- (UIView *)graphCard{
 UIView *card=PulseCard();
 UILabel *title=PulseLabel(@"Usage",17,UIFontWeightSemibold,UIColor.whiteColor);
 self.chart=[MBXPulseChart new];[self.chart.heightAnchor constraintEqualToConstant:132].active=YES;
 self.wifiTotal=PulseLabel(@"Wi-Fi",12,UIFontWeightMedium,MBXToneColor(MBXToneBlue));self.cellTotal=PulseLabel(@"Cellular",12,UIFontWeightMedium,MBXToneColor(MBXToneGreen));
 self.cellTotal.textAlignment=NSTextAlignmentRight;
 UIStackView *legend=[[UIStackView alloc] initWithArrangedSubviews:@[self.wifiTotal,self.cellTotal]];legend.axis=UILayoutConstraintAxisHorizontal;legend.spacing=8;legend.distribution=UIStackViewDistributionFillEqually;
 UIStackView *column=[[UIStackView alloc] initWithArrangedSubviews:@[title,self.chart,legend]];column.axis=UILayoutConstraintAxisVertical;column.spacing=12;
 PulsePad(card,column,16);
 return card;
}
// Turns Net Guard's saved totals into the points of the chosen range (oldest first) and the totals under the graph.
- (void)reloadChart{
 NSDictionary *file=[NSDictionary dictionaryWithContentsOfFile:MBXNetHistoryFile()];BOOL haveFile=[file isKindOfClass:NSDictionary.class];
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
 self.chart.accessibilityLabel=[NSString stringWithFormat:@"Usage graph. Wi-Fi %@ received, %@ sent. Cellular %@ received, %@ sent.",MBXBytesText((double)acc.total[0]),MBXBytesText((double)acc.total[1]),MBXBytesText((double)acc.total[2]),MBXBytesText((double)acc.total[3])];
 self.wifiTotal.text=[NSString stringWithFormat:@"Wi-Fi  ↓ %@  ↑ %@",MBXBytesText((double)acc.total[0]),MBXBytesText((double)acc.total[1])];
 self.cellTotal.text=[NSString stringWithFormat:@"Cellular  ↓ %@  ↑ %@",MBXBytesText((double)acc.total[2]),MBXBytesText((double)acc.total[3])];
 [self.chart setNeedsDisplay];
}
// The speed is the average of the last few seconds (a moving window of the system's totals), not the difference between two single readings: the system
// updates its counters in coarse steps, so a one second difference jumped between a number and 0. A counter that goes backwards starts the window again.
- (void)tick{
 MBXNetTotals now=MBXNetReadTotals();CFTimeInterval t=CACurrentMediaTime();
 if(!now.ok){self.lastTime=0;return;} // keep what is shown; a missed reading is not a speed of zero
 double down=(double)(now.wifiRx+now.cellRx),up=(double)(now.wifiTx+now.cellTx);
 NSMutableArray *window=self.samples?:(self.samples=[NSMutableArray array]);
 NSDictionary *last=window.lastObject;
 if(last&&(down<[last[@"d"] doubleValue]||up<[last[@"u"] doubleValue]))[window removeAllObjects];
 [window addObject:@{@"t":@(t),@"d":@(down),@"u":@(up)}];
 while(window.count>1&&t-[window[0][@"t"] doubleValue]>5)[window removeObjectAtIndex:0];
 NSDictionary *first=window.firstObject;double span=t-[first[@"t"] doubleValue];
 if(span>=1.4){
  double downRate=(down-[first[@"d"] doubleValue])/span,upRate=(up-[first[@"u"] doubleValue])/span;
  self.downLabel.text=[MBXBytesText(MAX(0,downRate)) stringByAppendingString:@"/s"];self.upLabel.text=[MBXBytesText(MAX(0,upRate)) stringByAppendingString:@"/s"];
 }
 self.lastTotals=now;self.lastTime=t;
 if(++self.chartTick%15==0)[self reloadChart];
}
- (void)didMoveToWindow{
 [super didMoveToWindow];
 [self.liveTimer invalidate];self.liveTimer=nil;
 if(!self.window)return;
 self.lastTime=0;self.chartTick=0;[self.samples removeAllObjects];
 __weak typeof(self) weak=self;
 self.liveTimer=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer){(void)timer;[weak tick];}];
 [self tick];
}
- (void)dealloc{[self.liveTimer invalidate];}
@end
