// The welcome screen. It shows once after an install or upgrade, on the first unlocked Home Screen, and says plainly whether MYbloXX® One. is ready or
// whether a MYbloXX® One. profile that is already installed is in the way, with one button that fixes it. Nothing here runs unless the installer left the
// marker file, and the marker is removed the moment the screen has been shown.
#import <UIKit/UIKit.h>
#import <spawn.h>
#import <sys/wait.h>
#import <objc/message.h>
#import <errno.h>
#import <signal.h>
#import <unistd.h>
#import <math.h>
#import <notify.h>
#import "../../Shared/MBXMYbloXXProfile.h"
#import "../../Shared/MBXBiometry.h"
#import "../../Shared/MBXClearBlur.h"
#import "../../Shared/MBXCCGlyph.h"
#import "../../Shared/MBXOptions.h"
#include "../../UnlockApp/OUSetup.m"
extern char **environ;
static UIWindow *welcomeWindow;
static NSString *welcomeMarker(void){return MBXRuleFile(@"var/mobile/Library/MYbloXXOne/WelcomePending");}
// The Settings link for the MYbloXX® One. page, kept here so the shield indicator opens exactly the page the welcome screen does.
static NSString *welcomeSettingsURL(void){return @"prefs:root=MYbloXX%C2%AE%20One.";}
static NSString *welcomeFile(NSString *name){return MBXRuleFile([@"var/mobile/Library/MYbloXXOne/" stringByAppendingString:name]);}
static void welcomeClose(void){
 UIWindow *window=welcomeWindow;if(!window)return;
 [UIView animateWithDuration:.28 animations:^{window.alpha=0;} completion:^(BOOL done){(void)done;window.hidden=YES;if(welcomeWindow==window)welcomeWindow=nil;}];
}
// The open goes to LaunchServices, which then asks SpringBoard (this process) to launch the app. Calling it from SpringBoard's main thread makes the
// main thread wait on a reply that only the main thread can give, so the Home Screen froze until the request timed out. It runs on its own queue instead.
static void welcomeOpen(NSString *url){
 NSURL *target=[NSURL URLWithString:url];if(!target)return;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
  id workspace=nil;Class cls=NSClassFromString(@"LSApplicationWorkspace");SEL dflt=NSSelectorFromString(@"defaultWorkspace");
  if([cls respondsToSelector:dflt])workspace=((id(*)(id,SEL))objc_msgSend)(cls,dflt);
  SEL sensitive=NSSelectorFromString(@"openSensitiveURL:withOptions:");
  if([workspace respondsToSelector:sensitive])((BOOL(*)(id,SEL,id,id))objc_msgSend)(workspace,sensitive,target,nil);
  else dispatch_async(dispatch_get_main_queue(),^{[UIApplication.sharedApplication openURL:target options:@{} completionHandler:nil];});
 });
}
@interface MBXWelcomeController:UIViewController
@property(nonatomic,strong) UIView *card,*logoGroup,*badge;
@property(nonatomic,strong) UIImageView *logo,*glyph,*intro;
@property(nonatomic,strong) UIView *recBox;
@property(nonatomic,strong) UISwitch *recSwitch;
@property(nonatomic,strong) CAShapeLayer *shield,*check,*ring;
@property(nonatomic,strong) UILabel *wordmark,*heading,*detail;
@property(nonatomic,strong) UIButton *primary,*secondary;
@property(nonatomic,strong) UIStackView *dots;
@property(nonatomic,assign) BOOL profileInstalled,introDone,opening;
@property(nonatomic,assign) NSInteger page;
// The "Checking for rule updates" page: a bar, a percentage and the real update check (the same helper command as Check for Updates in Backup, Restore & Updates).
@property(nonatomic,strong) UIView *progressBox,*track,*fill;
@property(nonatomic,strong) UILabel *percent,*step;
@property(nonatomic,strong) CAGradientLayer *fillGradient;
@property(nonatomic,strong) CADisplayLink *ticker;
@property(nonatomic,strong) NSDate *upBaseAttempt,*upBaseSuccess;
@property(nonatomic,assign) NSInteger upState;            // 0 not started, 1 checking, 2 finished, 3 could not finish
@property(nonatomic,assign) BOOL feedsDone,upChanged;
@property(nonatomic,assign) double shown;
@property(nonatomic,assign) CFTimeInterval upStart,feedsAt,lastPoll,upBusyUntil;   // upBusyUntil: the helper said it was busy a moment ago
@property(nonatomic,assign) int upRC;
@end
@implementation MBXWelcomeController
static UIColor *wc(CGFloat r,CGFloat g,CGFloat b,CGFloat a){return [UIColor colorWithRed:r green:g blue:b alpha:a];}
// Dark liquid glass for a card: the screen behind is blurred through it, with a violet-black tint, a soft violet glow from the top and a bright hairline edge.
static void WCGlass(UIView *card,CGFloat radius){
 card.backgroundColor=UIColor.clearColor;
 UIVisualEffectView *glass=MBXGlassBlurView(MBXBlurPanel);
 glass.translatesAutoresizingMaskIntoConstraints=NO;glass.userInteractionEnabled=NO;glass.layer.cornerRadius=radius;glass.layer.cornerCurve=kCACornerCurveContinuous;glass.clipsToBounds=YES;
 MBXGlassFinish(glass,.62);
 [card insertSubview:glass atIndex:0];
 [NSLayoutConstraint activateConstraints:@[[glass.topAnchor constraintEqualToAnchor:card.topAnchor],[glass.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],[glass.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],[glass.trailingAnchor constraintEqualToAnchor:card.trailingAnchor]]];
}
static UIBezierPath *welcomeShieldPath(CGFloat s){ // a shield outline in a square of side s
 UIBezierPath *p=[UIBezierPath bezierPath];
 [p moveToPoint:CGPointMake(.5*s,.04*s)];
 [p addLineToPoint:CGPointMake(.9*s,.18*s)];
 [p addLineToPoint:CGPointMake(.9*s,.5*s)];
 [p addCurveToPoint:CGPointMake(.5*s,.96*s) controlPoint1:CGPointMake(.9*s,.74*s) controlPoint2:CGPointMake(.7*s,.88*s)];
 [p addCurveToPoint:CGPointMake(.1*s,.5*s) controlPoint1:CGPointMake(.3*s,.88*s) controlPoint2:CGPointMake(.1*s,.74*s)];
 [p addLineToPoint:CGPointMake(.1*s,.18*s)];[p closePath];return p;
}
// A short tour in plain words. Each page: symbol, colour, heading, text.
- (NSArray<NSDictionary *> *)tour{
 return @[
  @{@"s":@"hand.wave.fill",@"c":wc(0.702,0.525,0.929,1),@"h":@"Welcome",@"t":@"Ads, trackers and shady sites are blocked before they reach you. You are already protected. Here is a quick look around."},
  @{@"s":@"nosign",@"c":wc(1,.72,.30,1),@"h":@"Ad Blocking",@"t":@"Choose how strong blocking is, add your own rules and hide ads inside apps."},
  @{@"s":@"phone.down.fill",@"c":wc(.40,.86,.62,1),@"h":@"Calls and Texts",@"t":@"Spam callers never ring and scam texts are swept away. Calls that come in through apps can be blocked too."},
  @{@"s":@"macwindow.on.rectangle",@"c":wc(0.702,0.525,0.929,1),@"h":@"Pop-ups and Links",@"t":@"New windows and links that open other apps wait for your OK."},
  @{@"s":@"lock.fill",@"c":wc(.40,.72,1,1),@"h":@"Private Items",@"t":MBXBiometryWords(@"Hide photos, chats and calls behind Face ID. In Photos, Phone or Messages, tap the screen title five times to open them.")},
  @{@"s":@"arrow.triangle.2.circlepath",@"c":wc(.40,.72,1,1),@"k":@"update",@"h":@"Checking for Rule Updates...",@"t":@"Getting the newest protection rules for you now."},
  @{@"s":@"star.fill",@"c":wc(1,.72,.30,1),@"k":@"rec",@"h":@"Our Recommendation",@"t":@"blockAdSense blocks more ads than Default. The catch is that Facebook and Messenger may stop signing in. Turn it on or off below. You can change it any time."},
  @{@"s":@"checkmark.seal.fill",@"c":wc(.40,.86,.62,1),@"h":@"All set",@"t":@"Everything lives in Settings, under MYbloXX® One. Help can check and fix things any time. A VPN works too."}];
}
- (UIButton *)buttonTitle:(NSString *)title filled:(BOOL)filled action:(SEL)action{
 UIButton *b=[UIButton buttonWithType:UIButtonTypeCustom];[b setTitle:title forState:UIControlStateNormal];b.titleLabel.font=[UIFont systemFontOfSize:filled?16:15 weight:UIFontWeightSemibold];
 b.layer.cornerRadius=filled?25:20;b.layer.cornerCurve=kCACornerCurveContinuous;b.translatesAutoresizingMaskIntoConstraints=NO;
 [b setTitleColor:filled?UIColor.whiteColor:wc(1,1,1,.62) forState:UIControlStateNormal];b.backgroundColor=filled?wc(0.608,0.42,0.859,1):UIColor.clearColor;
 [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
 [b addTarget:self action:@selector(pressDown:) forControlEvents:UIControlEventTouchDown|UIControlEventTouchDragEnter];
 [b addTarget:self action:@selector(pressUp:) forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel|UIControlEventTouchDragExit];
 [b.heightAnchor constraintEqualToConstant:filled?50:40].active=YES;return b;
}
- (void)pressDown:(UIButton *)b{[UIView animateWithDuration:.12 animations:^{b.transform=CGAffineTransformMakeScale(.96,.96);}];}
- (void)pressUp:(UIButton *)b{[UIView animateWithDuration:.3 delay:0 usingSpringWithDamping:.6 initialSpringVelocity:.8 options:0 animations:^{b.transform=CGAffineTransformIdentity;} completion:nil];}
- (void)viewDidLoad{
 [super viewDidLoad];
 self.view.backgroundColor=UIColor.clearColor;
 {UIVisualEffectView *back=MBXGlassBlurView(MBXBlurBackdrop);back.frame=self.view.bounds;back.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;back.userInteractionEnabled=NO;
  UIView *dim=[[UIView alloc] initWithFrame:back.bounds];dim.backgroundColor=MBXGlassInk(.22);dim.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;[back.contentView addSubview:dim];[self.view insertSubview:back atIndex:0];}
 // The card: compact, dark, opaque.
 UIView *card=[UIView new];card.backgroundColor=wc(.07,.07,.13,1);card.layer.cornerRadius=28;card.layer.cornerCurve=kCACornerCurveContinuous;card.layer.borderWidth=0;
 card.translatesAutoresizingMaskIntoConstraints=NO;card.alpha=0;[self.view addSubview:card];self.card=card;WCGlass(card,28);
 UIView *badge=[UIView new];badge.layer.cornerRadius=22;badge.layer.borderWidth=0;badge.translatesAutoresizingMaskIntoConstraints=NO;[card addSubview:badge];self.badge=badge;
 UIImageView *glyph=[UIImageView new];glyph.contentMode=UIViewContentModeScaleAspectFit;glyph.translatesAutoresizingMaskIntoConstraints=NO;[badge addSubview:glyph];self.glyph=glyph;
 UILabel *heading=[UILabel new];heading.font=[UIFont systemFontOfSize:24 weight:UIFontWeightBold];{UIFontDescriptor *rounded=[heading.font.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];if(rounded)heading.font=[UIFont fontWithDescriptor:rounded size:24];}heading.textColor=UIColor.whiteColor;heading.textAlignment=NSTextAlignmentLeft;heading.numberOfLines=0;self.heading=heading;
 UILabel *detail=[UILabel new];detail.font=[UIFont systemFontOfSize:15];detail.textColor=wc(1,1,1,.68);detail.textAlignment=NSTextAlignmentLeft;detail.numberOfLines=0;self.detail=detail;
 UIStackView *dots=[UIStackView new];dots.axis=UILayoutConstraintAxisHorizontal;dots.spacing=3;dots.distribution=UIStackViewDistributionFillEqually;dots.translatesAutoresizingMaskIntoConstraints=NO;dots.userInteractionEnabled=NO;
 for(NSUInteger n=0;n<self.tour.count;n++){UIView *seg=[UIView new];seg.layer.cornerRadius=1.5;seg.backgroundColor=wc(1,1,1,.14);[seg.heightAnchor constraintEqualToConstant:3].active=YES;[dots addArrangedSubview:seg];}
 [card addSubview:dots];self.dots=dots;
 self.primary=[self buttonTitle:@"" filled:YES action:@selector(primaryTapped)];self.secondary=[self buttonTitle:@"" filled:NO action:@selector(secondaryTapped)];
 UIView *tourSpacer=[UIView new];[tourSpacer setContentHuggingPriority:1 forAxis:UILayoutConstraintAxisVertical];[tourSpacer setContentCompressionResistancePriority:1 forAxis:UILayoutConstraintAxisVertical];
 UIView *recBox=[UIView new];recBox.hidden=YES;recBox.backgroundColor=wc(1,1,1,.07);recBox.layer.cornerRadius=16;recBox.layer.cornerCurve=kCACornerCurveContinuous;recBox.translatesAutoresizingMaskIntoConstraints=NO;self.recBox=recBox;
 {UILabel *rl=[UILabel new];rl.text=@"blockAdSense";rl.font=[UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];rl.textColor=UIColor.whiteColor;rl.translatesAutoresizingMaskIntoConstraints=NO;[recBox addSubview:rl];
  UISwitch *rs=[UISwitch new];rs.onTintColor=wc(0.702,0.525,0.929,1);rs.translatesAutoresizingMaskIntoConstraints=NO;[rs addTarget:self action:@selector(recChanged:) forControlEvents:UIControlEventValueChanged];[recBox addSubview:rs];self.recSwitch=rs;
  [NSLayoutConstraint activateConstraints:@[[recBox.heightAnchor constraintEqualToConstant:54],[rl.leadingAnchor constraintEqualToAnchor:recBox.leadingAnchor constant:16],[rl.centerYAnchor constraintEqualToAnchor:recBox.centerYAnchor],[rs.trailingAnchor constraintEqualToAnchor:recBox.trailingAnchor constant:-14],[rs.centerYAnchor constraintEqualToAnchor:recBox.centerYAnchor]]];}
 UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[heading,detail,[self makeProgressBox],recBox,tourSpacer,self.primary,self.secondary]];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=10;[stack setCustomSpacing:6 afterView:heading];[stack setCustomSpacing:2 afterView:detail];
 stack.translatesAutoresizingMaskIntoConstraints=NO;[card addSubview:stack];
 // The logo group sits above the card; during the intro it is moved to the middle of the screen and made large.
 UIView *group=[UIView new];group.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:group];self.logoGroup=group;
 NSString *path=jbroot(@"/Library/PreferenceBundles/MYbloXXOneSettings.bundle/MBXIcon.png");UIImage *icon=[UIImage imageWithContentsOfFile:path];
 UIImageView *logo=[[UIImageView alloc] initWithImage:icon];logo.contentMode=UIViewContentModeScaleAspectFill;logo.layer.cornerRadius=26;logo.layer.cornerCurve=kCACornerCurveContinuous;logo.clipsToBounds=YES;logo.translatesAutoresizingMaskIntoConstraints=NO;logo.alpha=0;[group addSubview:logo];self.logo=logo;
 UILabel *word=[UILabel new];word.text=@"MYbloXX® One.";word.font=[UIFont systemFontOfSize:22 weight:UIFontWeightBold];word.textColor=UIColor.whiteColor;word.translatesAutoresizingMaskIntoConstraints=NO;word.alpha=0;[group addSubview:word];self.wordmark=word;
 NSLayoutConstraint *tourWidth=[card.widthAnchor constraintEqualToConstant:520];tourWidth.priority=750;
 [NSLayoutConstraint activateConstraints:@[
  [card.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],[card.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-(MAX(MBXScreenBottomInset(),20)+4)],
  [card.heightAnchor constraintEqualToConstant:384],tourWidth,[card.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.view.leadingAnchor constant:12],[card.trailingAnchor constraintLessThanOrEqualToAnchor:self.view.trailingAnchor constant:-12],
  [dots.topAnchor constraintEqualToAnchor:card.topAnchor constant:18],[dots.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:20],[dots.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-20],
  [badge.topAnchor constraintEqualToAnchor:dots.bottomAnchor constant:18],[badge.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:20],[badge.widthAnchor constraintEqualToConstant:44],[badge.heightAnchor constraintEqualToConstant:44],
  [glyph.centerXAnchor constraintEqualToAnchor:badge.centerXAnchor],[glyph.centerYAnchor constraintEqualToAnchor:badge.centerYAnchor],[glyph.widthAnchor constraintEqualToConstant:22],[glyph.heightAnchor constraintEqualToConstant:22],
  [stack.topAnchor constraintEqualToAnchor:badge.bottomAnchor constant:12],[stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:20],[stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-20],[stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-18],
  [group.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],[group.bottomAnchor constraintEqualToAnchor:card.topAnchor constant:-26],[group.widthAnchor constraintEqualToConstant:112],[group.heightAnchor constraintEqualToConstant:150],
  [logo.topAnchor constraintEqualToAnchor:group.topAnchor],[logo.centerXAnchor constraintEqualToAnchor:group.centerXAnchor],[logo.widthAnchor constraintEqualToConstant:104],[logo.heightAnchor constraintEqualToConstant:104],
  [word.centerXAnchor constraintEqualToAnchor:group.centerXAnchor],[word.topAnchor constraintEqualToAnchor:logo.bottomAnchor constant:12]]];
 // The shield that is drawn first: an outline, a check, and a ring that bursts when it turns into the logo.
 CAShapeLayer *ring=[CAShapeLayer layer];ring.fillColor=nil;ring.strokeColor=wc(0.702,0.525,0.929,1).CGColor;ring.lineWidth=2;ring.opacity=0;self.ring=ring;
 CAShapeLayer *shield=[CAShapeLayer layer];shield.fillColor=wc(0.702,0.525,0.929,0).CGColor;shield.strokeColor=wc(.78,.74,1,1).CGColor;shield.lineWidth=5;shield.lineCap=kCALineCapRound;shield.lineJoin=kCALineJoinRound;shield.strokeEnd=0;shield.shadowColor=wc(0.702,0.525,0.929,1).CGColor;shield.shadowOpacity=.9;shield.shadowRadius=14;shield.shadowOffset=CGSizeZero;self.shield=shield;
 CAShapeLayer *check=[CAShapeLayer layer];check.fillColor=nil;check.strokeColor=UIColor.whiteColor.CGColor;check.lineWidth=6;check.lineCap=kCALineCapRound;check.lineJoin=kCALineJoinRound;check.strokeEnd=0;self.check=check;
 UIImageView *intro=[[UIImageView alloc] initWithImage:[MBXCCGlyphImage(104) imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];intro.tintColor=wc(.78,.64,1,1);intro.contentMode=UIViewContentModeScaleAspectFit;intro.translatesAutoresizingMaskIntoConstraints=NO;intro.alpha=0;intro.layer.shadowColor=wc(0.702,0.525,0.929,1).CGColor;intro.layer.shadowOpacity=.9;intro.layer.shadowRadius=16;intro.layer.shadowOffset=CGSizeZero;[group addSubview:intro];self.intro=intro;
 [NSLayoutConstraint activateConstraints:@[[intro.topAnchor constraintEqualToAnchor:group.topAnchor],[intro.centerXAnchor constraintEqualToAnchor:group.centerXAnchor],[intro.widthAnchor constraintEqualToConstant:104],[intro.heightAnchor constraintEqualToConstant:104]]];
 [group.layer addSublayer:ring];
 [self showPage];
}
- (void)viewDidLayoutSubviews{
 [super viewDidLayoutSubviews];
 CGFloat S=104;CGRect box=CGRectMake(4,0,S,S);
 for(CAShapeLayer *l in @[self.shield,self.check,self.ring]){l.frame=box;}
 for(CALayer *l in self.view.layer.sublayers){if([l isKindOfClass:CAGradientLayer.class])l.frame=self.view.bounds;}
 UIBezierPath *sp=welcomeShieldPath(S);self.shield.path=sp.CGPath;
 UIBezierPath *cp=[UIBezierPath bezierPath];[cp moveToPoint:CGPointMake(.33*S,.5*S)];[cp addLineToPoint:CGPointMake(.45*S,.63*S)];[cp addLineToPoint:CGPointMake(.69*S,.36*S)];self.check.path=cp.CGPath;
 self.ring.path=[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-10,-10,S+20,S+20)].CGPath;
}
- (UIView *)makeProgressBox{
 UIView *box=[UIView new];box.hidden=YES;box.translatesAutoresizingMaskIntoConstraints=NO;self.progressBox=box;
 UIView *track=[UIView new];track.backgroundColor=wc(1,1,1,.10);track.layer.cornerRadius=4;track.clipsToBounds=YES;track.translatesAutoresizingMaskIntoConstraints=NO;[box addSubview:track];self.track=track;
 UIView *fill=[UIView new];fill.layer.cornerRadius=4;fill.clipsToBounds=YES;[track addSubview:fill];self.fill=fill;
 CAGradientLayer *grad=[CAGradientLayer layer];grad.colors=@[(id)wc(0.702,0.525,0.929,1).CGColor,(id)wc(.40,.72,1,1).CGColor];grad.startPoint=CGPointMake(0,.5);grad.endPoint=CGPointMake(1,.5);[fill.layer addSublayer:grad];self.fillGradient=grad;
 UILabel *step=[UILabel new];step.font=[UIFont systemFontOfSize:12.5];step.textColor=wc(.72,.74,.85,1);step.translatesAutoresizingMaskIntoConstraints=NO;[box addSubview:step];self.step=step;
 UILabel *pct=[UILabel new];pct.font=[UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightSemibold];pct.textColor=UIColor.whiteColor;pct.textAlignment=NSTextAlignmentRight;pct.text=@"0%";pct.translatesAutoresizingMaskIntoConstraints=NO;[box addSubview:pct];self.percent=pct;
 [NSLayoutConstraint activateConstraints:@[
  [track.topAnchor constraintEqualToAnchor:box.topAnchor constant:4],[track.leadingAnchor constraintEqualToAnchor:box.leadingAnchor],[track.trailingAnchor constraintEqualToAnchor:box.trailingAnchor],[track.heightAnchor constraintEqualToConstant:8],
  [step.topAnchor constraintEqualToAnchor:track.bottomAnchor constant:8],[step.leadingAnchor constraintEqualToAnchor:box.leadingAnchor],[step.trailingAnchor constraintEqualToAnchor:pct.leadingAnchor constant:-8],
  [pct.topAnchor constraintEqualToAnchor:track.bottomAnchor constant:7],[pct.trailingAnchor constraintEqualToAnchor:box.trailingAnchor],[pct.widthAnchor constraintEqualToConstant:44],
  [box.bottomAnchor constraintEqualToAnchor:pct.bottomAnchor constant:2]]];
 return box;
}
- (void)renderProgress{
 CGFloat w=self.track.bounds.size.width*(CGFloat)MIN(1.0,MAX(0.0,self.shown));
 [CATransaction begin];[CATransaction setDisableActions:YES];
 self.fill.frame=CGRectMake(0,0,w,8);self.fillGradient.frame=CGRectMake(0,0,MAX(w,1),8);
 [CATransaction commit];
 int pct=(int)floor(self.shown*100+.0001);if(self.upState==2)pct=100;
 self.percent.text=[NSString stringWithFormat:@"%d%%",pct];
 NSString *line;
 if(self.upState==2)line=self.upChanged?@"New rules installed":@"Rules are current";
 else if(self.upState==3)line=@"Could not finish";
 else if(!self.feedsDone)line=self.shown<.12?@"Contacting the update service...":@"Checking junk caller and text rules...";
 else line=@"Checking protection rules...";
 if(self.upState==1&&!self.feedsDone&&CACurrentMediaTime()<self.upBusyUntil)line=@"Getting ready...";
 if(![self.step.text isEqual:line])self.step.text=line;
}
- (void)showUpdateTexts{
 if(self.upState==2){
  self.heading.text=self.upChanged?@"Rules Updated...":@"Rules Are Up to Date";
  self.detail.text=self.upChanged?@"The newest protection rules are installed and working.":@"You already have the newest protection rules.";
 }else if(self.upState==3){
  self.heading.text=@"Could Not Check Right Now";
  self.detail.text=self.upRC==75?@"MYbloXX® One. is still getting ready. Give it a moment and try again.":self.upRC==69?@"The update service could not be reached. The rules that came with MYbloXX® One. are protecting you. You can check again any time in Automatic Updates.":@"An update did not pass its safety check, so your previous rules were kept. You can try again any time in Automatic Updates.";
 }else{self.heading.text=@"Checking for Rule Updates...";self.detail.text=@"Getting the newest protection rules for you now.";}
 if(self.upState==1){[self.primary setTitle:@"Next" forState:UIControlStateNormal];self.primary.enabled=NO;self.primary.alpha=.35;self.primary.backgroundColor=wc(1,1,1,.12);}
 else{[self.primary setTitle:@"Next" forState:UIControlStateNormal];self.primary.enabled=YES;self.primary.alpha=1;self.primary.backgroundColor=wc(0.608,0.42,0.859,1);}
 [self.secondary setTitle:self.upState==3?@"Try Again":@"Skip" forState:UIControlStateNormal];
 self.fillGradient.colors=self.upState==3?@[(id)wc(1,.72,.30,1).CGColor,(id)wc(1,.60,.25,1).CGColor]:@[(id)wc(0.702,0.525,0.929,1).CGColor,(id)(self.upState==2?wc(.40,.86,.62,1):wc(.40,.72,1,1)).CGColor];
 [self.view layoutIfNeeded];[self renderProgress];
}
// Runs the real update check: the same root helper command that Check for Updates in Backup, Restore & Updates runs. The bar is honest about what it knows: it moves
// on its own while a stage is running, steps forward when the first stage (callers and text rules) has really been saved, and reaches 100% only when the check has ended.
- (void)beginUpdate{
 if(self.upState==1)return;
 NSDictionary *before=[NSDictionary dictionaryWithContentsOfFile:welcomeFile(@"Updates.plist")];
 NSDictionary *bf=[before[@"feeds"] isKindOfClass:NSDictionary.class]?before[@"feeds"]:nil;
 self.upBaseAttempt=[bf[@"lastAttempt"] isKindOfClass:NSDate.class]?bf[@"lastAttempt"]:nil;
 self.upBaseSuccess=[before[@"lastSuccess"] isKindOfClass:NSDate.class]?before[@"lastSuccess"]:nil;
 self.upState=1;self.shown=0;self.feedsDone=NO;self.upChanged=NO;self.upStart=CACurrentMediaTime();self.lastPoll=0;
 [self.ticker invalidate];self.ticker=[CADisplayLink displayLinkWithTarget:self selector:@selector(updateTick:)];self.ticker.preferredFramesPerSecond=30;[self.ticker addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
 self.fillGradient.colors=@[(id)wc(0.702,0.525,0.929,1).CGColor,(id)wc(.40,.72,1,1).CGColor];
 __weak typeof(self) weak=self;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
  NSString *helper=jbroot(@"/usr/sbin/MYXXdev/MYbloXXOne/MYXXdev");
  int rc=125;BOOL again=NO;NSDate *giveUp=[NSDate dateWithTimeIntervalSinceNow:60];
  // Right after an install or respring MYbloXX® One. is busy with its own start-up jobs and the helper answers "busy" (75). That is not a failure: wait and ask again.
  for(;;){
   pid_t pid=0;const char *argv[3]={"MYXXdev","updatecheck",NULL};
   rc=posix_spawn(&pid,helper.fileSystemRepresentation,NULL,NULL,(char *const *)argv,environ);
   if(!rc){
    NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:100];int status=0;rc=125;
    for(;;){
     pid_t done=waitpid(pid,&status,WNOHANG);
     if(done==pid){rc=WIFEXITED(status)?WEXITSTATUS(status):125;break;}
     if(done<0&&errno!=EINTR){rc=125;break;}
     if(deadline.timeIntervalSinceNow<0){kill(pid,SIGTERM);usleep(600000);if(waitpid(pid,&status,WNOHANG)==0){kill(pid,SIGKILL);waitpid(pid,&status,0);}rc=124;break;}
     usleep(40000);
    }
   }
   // The very first check after an install can fail only because the connection is still waking up. It is quietly asked once more before anything is shown.
   if(rc==69&&!again&&giveUp.timeIntervalSinceNow>0){again=YES;usleep(3000000);continue;}
   if(rc!=75||giveUp.timeIntervalSinceNow<0)break;
   dispatch_async(dispatch_get_main_queue(),^{typeof(self) me=weak;if(me)me.upBusyUntil=CACurrentMediaTime()+2.0;});
   usleep(1000000);
  }
  dispatch_async(dispatch_get_main_queue(),^{typeof(self) me=weak;if(!me)return;[me updateEnded:rc];});
 });
}
- (void)updateEnded:(int)rc{
 self.upRC=rc;
 NSDictionary *after=[NSDictionary dictionaryWithContentsOfFile:welcomeFile(@"Updates.plist")];
 BOOL changed=NO;NSDate *ok=[after[@"lastSuccess"] isKindOfClass:NSDate.class]?after[@"lastSuccess"]:nil;
 if(ok&&(!self.upBaseSuccess||[ok compare:self.upBaseSuccess]==NSOrderedDescending))changed=YES;
 NSDictionary *feeds=[after[@"feeds"] isKindOfClass:NSDictionary.class]?after[@"feeds"]:nil;NSDictionary *comps=[feeds[@"components"] isKindOfClass:NSDictionary.class]?feeds[@"components"]:nil;
 for(id key in comps){NSDictionary *c=comps[key];if([c isKindOfClass:NSDictionary.class]&&[[c[@"lastResult"] isKindOfClass:NSString.class]?c[@"lastResult"]:@"" hasPrefix:@"Updated"])changed=YES;}
 self.upChanged=changed;self.upState=rc==0?2:3;
 // The ticker finishes the animation (the bar runs on to 100% for a good result, stays where it was for a failed one).
}
- (void)updateTick:(CADisplayLink *)link{
 CFTimeInterval now=CACurrentMediaTime(),t=now-self.upStart;
 if(self.upState==1&&!self.feedsDone&&now-self.lastPoll>.25){
  self.lastPoll=now;
  NSDictionary *st=[NSDictionary dictionaryWithContentsOfFile:welcomeFile(@"Updates.plist")];NSDictionary *f=[st[@"feeds"] isKindOfClass:NSDictionary.class]?st[@"feeds"]:nil;
  NSDate *at=[f[@"lastAttempt"] isKindOfClass:NSDate.class]?f[@"lastAttempt"]:nil;
  if(at&&(!self.upBaseAttempt||[at compare:self.upBaseAttempt]==NSOrderedDescending)){self.feedsDone=YES;self.feedsAt=now;}
 }
 double target,rate=0;
 if(self.upState==1){BOOL waiting=!self.feedsDone&&now<self.upBusyUntil;target=waiting?.15*(1-exp(-t/6.0)):self.feedsDone?.55+.40*(1-exp(-(now-self.feedsAt)/4.0)):.5*(1-exp(-t/5.0));rate=.10;}
 else if(self.upState==2){target=1;rate=.22;}
 else target=self.shown;
 double next=self.shown+(target-self.shown)*rate;if(self.upState==1)next=MIN(next,.95);
 self.shown=MAX(self.shown,next);
 if(self.upState==2&&self.shown>.994)self.shown=1;
 BOOL onPage=[self.tour[(NSUInteger)self.page][@"k"] isEqual:@"update"];
 if(onPage)[self renderProgress];
 if(self.upState==3||(self.upState==2&&self.shown>=1)){
  [link invalidate];self.ticker=nil;
  if(onPage){[[UINotificationFeedbackGenerator new] notificationOccurred:self.upState==2?UINotificationFeedbackTypeSuccess:UINotificationFeedbackTypeWarning];[self swapPage];}
 }
}
// The one place the card's words and colours are decided. With a profile in the way the first page is the warning; the tour follows it.
- (void)showPage{
 BOOL warn=self.profileInstalled&&self.page==0;NSArray *tour=self.tour;NSInteger last=(NSInteger)tour.count-1;
 NSDictionary *p=tour[(NSUInteger)self.page];UIColor *tone=warn?wc(1,.72,.30,1):p[@"c"];
 self.badge.backgroundColor=[tone colorWithAlphaComponent:.16];
 self.glyph.image=[[UIImage systemImageNamed:warn?@"exclamationmark.triangle.fill":p[@"s"]] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];self.glyph.tintColor=tone;
 for(NSUInteger n=0;n<self.dots.arrangedSubviews.count;n++)self.dots.arrangedSubviews[n].backgroundColor=(NSInteger)n<=self.page?wc(0.702,0.525,0.929,1):wc(1,1,1,.16);
 BOOL isUpdate=!warn&&[p[@"k"] isEqual:@"update"];
 if(isUpdate){
  if(self.upState==2){tone=wc(.40,.86,.62,1);self.glyph.image=[[UIImage systemImageNamed:@"checkmark.circle.fill"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];}
  else if(self.upState==3){tone=wc(1,.72,.30,1);self.glyph.image=[[UIImage systemImageNamed:@"wifi.exclamationmark"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];}
  self.badge.backgroundColor=[tone colorWithAlphaComponent:.16];self.glyph.tintColor=tone;
 }
 if(self.progressBox.hidden==isUpdate){[UIView animateWithDuration:.25 animations:^{self.progressBox.hidden=!isUpdate;[self.card layoutIfNeeded];}];}
 BOOL isRec=!warn&&[p[@"k"] isEqual:@"rec"];
 if(self.recBox.hidden==isRec){if(isRec){NSString *now=MBXMigrateModeID([NSDictionary dictionaryWithContentsOfFile:welcomeFile(@"State.plist")][@"mode"])?:@"Default";[self.recSwitch setOn:[MBXOptionsForModeID(now) containsObject:@"blockAdSense"] animated:NO];}[UIView animateWithDuration:.25 animations:^{self.recBox.hidden=!isRec;[self.card layoutIfNeeded];}];}
 if(!warn&&[p[@"k"] isEqual:@"rec"])[@"1" writeToFile:welcomeFile(@"TourSawRecommendation") atomically:YES encoding:NSUTF8StringEncoding error:NULL];
 if(warn){
  self.heading.text=@"One thing to fix first";
  self.detail.text=@"A MYbloXX® One. profile is installed on this iPhone, so MYbloXX® One. cannot protect you the normal way. Tap below and it is removed and native protection turns on. Your settings stay.";
  [self.primary setTitle:@"Fix It in Settings" forState:UIControlStateNormal];[self.secondary setTitle:@"Show Me Around First" forState:UIControlStateNormal];
 }else{
  self.heading.text=p[@"h"];self.detail.text=p[@"t"];
  BOOL end=self.page==last;
  [self.primary setTitle:end?@"Open MYbloXX® One. Settings":(self.page==0?@"Show Me Around":@"Next") forState:UIControlStateNormal];
  [self.secondary setTitle:end?@"Done":@"Skip" forState:UIControlStateNormal];
  self.primary.enabled=YES;self.primary.alpha=1;
  if(isUpdate){[self showUpdateTexts];if(self.upState==0)[self beginUpdate];}
 }
}
- (void)viewDidAppear:(BOOL)animated{
 [super viewDidAppear:animated];
 // The sequence: 1) the shield draws itself in the middle of the screen, 2) it fills and gets a check, 3) it turns into the MYbloXX logo with a ring
 // burst, 4) the name appears, 5) the logo settles above a compact card and the tour begins. Nothing loops.
 [self.view layoutIfNeeded];
 CGFloat dy=CGRectGetMidY(self.view.bounds)-self.logoGroup.center.y-10;
 self.logoGroup.transform=CGAffineTransformMakeTranslation(0,dy);
 self.card.transform=CGAffineTransformMakeTranslation(0,70);
 for(UIView *v in @[self.badge,self.heading,self.detail,self.dots,self.primary,self.secondary]){v.alpha=0;}
 self.intro.transform=CGAffineTransformMakeScale(.4,.4);
 [UIView animateWithDuration:1.0 delay:.1 usingSpringWithDamping:.6 initialSpringVelocity:.8 options:0 animations:^{self.intro.alpha=1;self.intro.transform=CGAffineTransformIdentity;} completion:nil];
 CABasicAnimation *glow=[CABasicAnimation animationWithKeyPath:@"shadowRadius"];glow.fromValue=@4;glow.toValue=@26;glow.duration=.7;glow.beginTime=CACurrentMediaTime()+.5;glow.fillMode=kCAFillModeBoth;glow.autoreverses=YES;[self.intro.layer addAnimation:glow forKey:@"glow"];

 __weak typeof(self) weak=self;
 // Step 3: the shield becomes the logo.
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.55*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  typeof(self) me=weak;if(!me)return;
  [[UIImpactFeedbackGenerator new] impactOccurred];
  CABasicAnimation *burst=[CABasicAnimation animationWithKeyPath:@"transform.scale"];burst.fromValue=@1;burst.toValue=@1.9;burst.duration=.7;
  CABasicAnimation *fade=[CABasicAnimation animationWithKeyPath:@"opacity"];fade.fromValue=@.9;fade.toValue=@0;fade.duration=.7;
  CAAnimationGroup *g=[CAAnimationGroup animation];g.animations=@[burst,fade];g.duration=.7;g.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];[me.ring addAnimation:g forKey:@"burst"];
  [UIView animateWithDuration:.35 animations:^{me.intro.alpha=0;me.intro.transform=CGAffineTransformMakeScale(1.3,1.3);}];
  me.logo.transform=CGAffineTransformMakeScale(.45,.45);
  [UIView animateWithDuration:.8 delay:.1 usingSpringWithDamping:.55 initialSpringVelocity:.9 options:0 animations:^{me.logo.alpha=1;me.logo.transform=CGAffineTransformIdentity;} completion:nil];
  // Step 4: the name.
  me.wordmark.transform=CGAffineTransformMakeTranslation(0,12);
  [UIView animateWithDuration:.5 delay:.45 usingSpringWithDamping:.8 initialSpringVelocity:.2 options:0 animations:^{me.wordmark.alpha=1;me.wordmark.transform=CGAffineTransformIdentity;} completion:nil];
 });
 // Step 5: the logo and name move up, the card rises, the first page appears.
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3.0*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  typeof(self) me=weak;if(!me)return;
  [UIView animateWithDuration:.75 delay:0 usingSpringWithDamping:.82 initialSpringVelocity:.3 options:0 animations:^{me.logoGroup.transform=CGAffineTransformIdentity;me.card.alpha=1;me.card.transform=CGAffineTransformIdentity;} completion:^(BOOL f){(void)f;me.introDone=YES;}];
  NSUInteger i=0;for(UIView *v in @[me.badge,me.heading,me.detail,me.dots,me.primary,me.secondary]){
   v.transform=CGAffineTransformMakeTranslation(0,12);
   [UIView animateWithDuration:.5 delay:.35+.07*i usingSpringWithDamping:.85 initialSpringVelocity:.3 options:0 animations:^{v.alpha=1;v.transform=CGAffineTransformIdentity;} completion:nil];i++;}
  me.badge.transform=CGAffineTransformMakeScale(.5,.5);
  [UIView animateWithDuration:.7 delay:.35 usingSpringWithDamping:.5 initialSpringVelocity:.9 options:0 animations:^{me.badge.transform=CGAffineTransformIdentity;} completion:nil];
 });
 // Is a MYbloXX profile really installed? Asked in the background; if iOS does not say, nothing is claimed and the tour simply continues.
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
  NSDictionary *seen=MBXInstalledMYbloXXProfileSync();
  BOOL yes=[seen[@"known"] boolValue]&&[seen[@"installed"] boolValue];
  dispatch_async(dispatch_get_main_queue(),^{typeof(self) me=weak;if(!me||!yes)return;me.profileInstalled=YES;if(me.page==0)[me swapPage];});
 });
}
// The recommendation switch: adds or removes blockAdSense right here, keeping any other options that are already on.
- (void)recChanged:(UISwitch *)sw{
 NSString *now=MBXMigrateModeID([NSDictionary dictionaryWithContentsOfFile:welcomeFile(@"State.plist")][@"mode"])?:@"Default";
 NSMutableSet *next=[NSMutableSet setWithArray:MBXOptionsForModeID(now)?:@[]];
 if(sw.on)[next addObject:@"blockAdSense"];else [next removeObject:@"blockAdSense"];
 NSString *mode=MBXModeIDForOptions(next)?:@"Default";
 [[UISelectionFeedbackGenerator new] selectionChanged];
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
  NSString *helper=jbroot(@"/usr/sbin/MYXXdev/MYbloXXOne/MYXXdev");
  pid_t pid=0;const char *argv[4]={"MYXXdev","selectmode",mode.UTF8String,NULL};
  if(posix_spawn(&pid,helper.fileSystemRepresentation,NULL,NULL,(char *const *)argv,environ)==0){int status=0;waitpid(pid,&status,0);}
 });
}
// Redraws the current page's words with a soft cross-fade and a badge spring.
- (void)swapPage{
 [UIView animateWithDuration:.14 animations:^{self.heading.alpha=0;self.detail.alpha=0;self.badge.transform=CGAffineTransformConcat(CGAffineTransformMakeScale(.6,.6),CGAffineTransformMakeRotation(-.5));} completion:^(BOOL done){(void)done;
  [self showPage];
  [UIView animateWithDuration:.55 delay:0 usingSpringWithDamping:.5 initialSpringVelocity:.9 options:0 animations:^{self.badge.transform=CGAffineTransformIdentity;} completion:nil];
  self.heading.transform=CGAffineTransformMakeTranslation(0,10);self.detail.transform=CGAffineTransformMakeTranslation(0,10);
  [UIView animateWithDuration:.3 animations:^{self.heading.alpha=1;self.detail.alpha=1;self.heading.transform=CGAffineTransformIdentity;self.detail.transform=CGAffineTransformIdentity;}];
 }];
}
- (void)goToPage:(NSInteger)page{self.page=page;[self swapPage];}
// Opens Settings without looking frozen: the button says so at once, then the welcome fades out while Settings comes up.
- (void)openSettingsFlow:(BOOL)fix{
 if(self.opening)return;self.opening=YES;
 if(fix)[@"1" writeToFile:welcomeFile(@"WelcomeFix") atomically:YES encoding:NSUTF8StringEncoding error:NULL];
 [self.primary setTitle:@"Opening Settings..." forState:UIControlStateNormal];self.primary.enabled=NO;self.secondary.enabled=NO;
 UIActivityIndicatorView *spin=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];spin.color=UIColor.blackColor;spin.translatesAutoresizingMaskIntoConstraints=NO;[self.primary addSubview:spin];
 [NSLayoutConstraint activateConstraints:@[[spin.centerYAnchor constraintEqualToAnchor:self.primary.centerYAnchor],[spin.leadingAnchor constraintEqualToAnchor:self.primary.leadingAnchor constant:18]]];[spin startAnimating];
 welcomeOpen(@"prefs:root=MYbloXX%C2%AE%20One.");
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.2*NSEC_PER_SEC)),dispatch_get_main_queue(),^{welcomeClose();});
}
- (void)primaryTapped{
 NSInteger last=(NSInteger)self.tour.count-1;
 if(self.profileInstalled&&self.page==0){[self openSettingsFlow:YES];return;}
 if(self.upState==1&&[self.tour[(NSUInteger)self.page][@"k"] isEqual:@"update"])return;   // still checking
 if(self.page>=last){[self openSettingsFlow:NO];return;}
 [[UISelectionFeedbackGenerator new] selectionChanged];[self goToPage:self.page+1];
}
- (void)secondaryTapped{
 if(self.profileInstalled&&self.page==0){[self goToPage:1];return;}
 if(self.upState==3&&[self.tour[(NSUInteger)self.page][@"k"] isEqual:@"update"]){self.upState=0;[self swapPage];return;}   // Try Again
 welcomeClose();
}
@end
// Shown at most once per install: the marker is removed before anything is presented.
static void welcomeShowNow(void){
 if(welcomeWindow)return;
 NSString *marker=welcomeMarker();if(![NSFileManager.defaultManager fileExistsAtPath:marker])return;
 // Shown once per install: the marker names the install, and SpringBoard remembers which one it has already shown, so a marker it is not allowed to delete cannot bring the screen back.
 NSString *label=[NSString stringWithContentsOfFile:marker encoding:NSUTF8StringEncoding error:NULL]?:@"";
 NSString *shown=[NSUserDefaults.standardUserDefaults stringForKey:@"MBXWelcomeShown"];
 [NSFileManager.defaultManager removeItemAtPath:marker error:NULL];
 if([shown isEqual:label])return;
 [NSUserDefaults.standardUserDefaults setObject:label forKey:@"MBXWelcomeShown"];[NSUserDefaults.standardUserDefaults synchronize];
 UIWindowScene *scene=nil;for(UIScene *c in UIApplication.sharedApplication.connectedScenes){if([c isKindOfClass:UIWindowScene.class]){scene=(UIWindowScene *)c;if(c.activationState==UISceneActivationStateForegroundActive)break;}}
 UIWindow *window=scene?[[UIWindow alloc] initWithWindowScene:scene]:[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];if(!window)return;
 MBXWelcomeController *controller=[MBXWelcomeController new];
 window.windowLevel=UIWindowLevelAlert+2;window.rootViewController=controller;window.hidden=NO;[window makeKeyAndVisible];welcomeWindow=window;
}
// Replay from Help & Repair: Settings writes a fresh WelcomePending marker (its text is new every time, so the once-per-install guard lets it through) and posts this
// notification; SpringBoard shows the tour straight away because the person is using the phone. Nothing here runs without that marker.
static void welcomeReplayArrived(CFNotificationCenterRef c,void *o,CFNotificationName n,const void *obj,CFDictionaryRef u){
 (void)c;(void)o;(void)n;(void)obj;(void)u;
 dispatch_async(dispatch_get_main_queue(),^{welcomeShowNow();});
}
// Removal of MYbloXX® One.: the removal step needs Photos or Messages open for a moment (only they can give private items back) and then the
// package manager again. It writes the app's name into a file and posts this signal. Only the apps in the list below can ever be opened.
static void uninstallLaunchArrived(CFNotificationCenterRef c,void *o,CFNotificationName n,const void *obj,CFDictionaryRef u){
 (void)c;(void)o;(void)n;(void)obj;(void)u;
 dispatch_async(dispatch_get_main_queue(),^{
  NSDictionary *request=[NSDictionary dictionaryWithContentsOfFile:MBXRuleFile(@"var/mobile/Library/Preferences/one.myxxdev.mybloxx.uninstall-request.plist")];
  NSString *app=[request isKindOfClass:NSDictionary.class]?request[@"app"]:nil;
  if(![app isKindOfClass:NSString.class]||![@[@"com.apple.mobileslideshow",@"com.apple.MobileSMS",@"org.coolstar.SileoStore",@"xyz.willy.Zebra",@"com.saurik.Cydia"] containsObject:app])return;
  SEL launch=NSSelectorFromString(@"launchApplicationWithIdentifier:suspended:");
  UIApplication *application=UIApplication.sharedApplication;
  if([application respondsToSelector:launch])((BOOL(*)(id,SEL,id,BOOL))objc_msgSend)(application,launch,app,NO);
 });
}
// ---- The removal experience -------------------------------------------------------------------------------------------------------------
// Every screen of the removal (the questions, then the progress) is one branded window drawn here, in the look of the welcome tour: the dark
// card, the violet glow and the real MYbloXX® One. logo. The removal step (prerm, through the root helper) talks to it with Darwin signals:
//   ask.<step>      show a question (steps: start, wipe, sure, incomplete); the window says "shown" and answers with answer.<0-3>
//   cover           step * 1000 + percent: 1 getting ready, 2 Messages, 3 Photos, 4 removing, 6 saving photos to Files, 8 wiping; 0 hides the
//                   window (cancelled), 9 hides it (done), 5 lifts it for a moment (a stuck app has to be in front for a moment)
// Once removal has begun, SpringBoard's own writers stop, so they cannot put a file back after a wipe.
static BOOL gUninstallingNow;
// Keeps the screen awake while the cover is up: the phone locking half way would freeze Photos and Messages. SpringBoard's own
// auto-lock timer is reset every few seconds (every known way of doing so is tried), and the idle timer is switched off.
static dispatch_source_t uninstallAwakeTimer;
static void uninstallAwakeTick(void){
 id app=UIApplication.sharedApplication;
 if([app respondsToSelector:@selector(setIdleTimerDisabled:)])[app setIdleTimerDisabled:YES];
 NSArray *targets=@[@"SBBacklightController",@"SBIdleTimerGlobalCoordinator",@"SBIdleTimerService"];
 NSArray *selectors=@[@"resetLockScreenIdleTimer",@"resetIdleTimer",@"_resetLockScreenIdleTimer",@"resetIdleTimerAndUndim",@"turnOnScreenFullyWithBacklightSource:"];
 for(NSString *name in targets){
  Class cls=NSClassFromString(name);if(!cls||![cls respondsToSelector:@selector(sharedInstance)])continue;
  id shared=((id(*)(id,SEL))objc_msgSend)(cls,@selector(sharedInstance));if(!shared)continue;
  for(NSString *sel in selectors){
   SEL one=NSSelectorFromString(sel);if(![shared respondsToSelector:one])continue;
   if([sel hasSuffix:@":"])((void(*)(id,SEL,long))objc_msgSend)(shared,one,0);   // wakes a dimmed screen
   else ((void(*)(id,SEL))objc_msgSend)(shared,one);
  }
 }
}
static void uninstallAwakeStart(void){
 if(uninstallAwakeTimer)return;
 uninstallAwakeTimer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_get_main_queue());
 dispatch_source_set_timer(uninstallAwakeTimer,dispatch_time(DISPATCH_TIME_NOW,0),3*NSEC_PER_SEC,NSEC_PER_SEC/2);
 dispatch_source_set_event_handler(uninstallAwakeTimer,^{uninstallAwakeTick();});
 dispatch_resume(uninstallAwakeTimer);
}
static void uninstallAwakeStop(void){
 if(!uninstallAwakeTimer)return;
 dispatch_source_cancel(uninstallAwakeTimer);uninstallAwakeTimer=nil;
 id app=UIApplication.sharedApplication;if([app respondsToSelector:@selector(setIdleTimerDisabled:)])[app setIdleTimerDisabled:NO];
}

@interface MBXRemovalController:UIViewController
@property(nonatomic,strong) UIView *card,*progressBox,*track,*fill,*dim;
@property(nonatomic,strong) UIStackView *optionsBox;
@property(nonatomic,strong) UIImageView *logo;
@property(nonatomic,strong) UILabel *heading,*detail,*status,*percent,*note;
@property(nonatomic,strong) CAGradientLayer *fillGradient;
@property(nonatomic,strong) NSArray *current;
@property(nonatomic,assign) double shownPercent;
@end
static UIWindow *removalWindow;
static MBXRemovalController *removalController;
static int removalGeneration;
static void removalAnswer(int n);
@implementation MBXRemovalController
- (void)viewDidLoad{
 [super viewDidLoad];
 self.view.backgroundColor=wc(.015,.015,.04,.78);
 NSString *path=jbroot(@"/Library/PreferenceBundles/MYbloXXOneSettings.bundle/MBXIcon.png");UIImage *icon=[UIImage imageWithContentsOfFile:path];
 UIImageView *logo=[[UIImageView alloc] initWithImage:icon];logo.contentMode=UIViewContentModeScaleAspectFill;logo.layer.cornerRadius=22;logo.layer.cornerCurve=kCACornerCurveContinuous;logo.clipsToBounds=YES;logo.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:logo];self.logo=logo;
 UILabel *word=[UILabel new];word.text=@"MYbloXX® One.";word.font=[UIFont systemFontOfSize:18 weight:UIFontWeightBold];word.textColor=UIColor.whiteColor;word.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:word];
 UIView *card=[UIView new];card.backgroundColor=wc(.07,.07,.13,1);card.layer.cornerRadius=28;card.layer.cornerCurve=kCACornerCurveContinuous;card.layer.borderWidth=0;
 card.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:card];self.card=card;WCGlass(card,28);
 UILabel *heading=[UILabel new];heading.font=[UIFont systemFontOfSize:21 weight:UIFontWeightBold];heading.textColor=UIColor.whiteColor;heading.textAlignment=NSTextAlignmentCenter;heading.numberOfLines=0;self.heading=heading;
 UILabel *detail=[UILabel new];detail.font=[UIFont systemFontOfSize:14.5];detail.textColor=wc(.72,.74,.85,1);detail.textAlignment=NSTextAlignmentCenter;detail.numberOfLines=0;self.detail=detail;
 UIStackView *options=[UIStackView new];options.axis=UILayoutConstraintAxisVertical;options.spacing=9;self.optionsBox=options;
 // progress area
 UIView *box=[UIView new];box.translatesAutoresizingMaskIntoConstraints=NO;self.progressBox=box;
 UIView *track=[UIView new];track.backgroundColor=wc(1,1,1,.10);track.layer.cornerRadius=4;track.clipsToBounds=YES;track.translatesAutoresizingMaskIntoConstraints=NO;[box addSubview:track];self.track=track;
 UIView *fill=[UIView new];fill.layer.cornerRadius=4;fill.clipsToBounds=YES;[track addSubview:fill];self.fill=fill;
 CAGradientLayer *grad=[CAGradientLayer layer];grad.colors=@[(id)wc(0.702,0.525,0.929,1).CGColor,(id)wc(.40,.72,1,1).CGColor];grad.startPoint=CGPointMake(0,.5);grad.endPoint=CGPointMake(1,.5);[fill.layer addSublayer:grad];self.fillGradient=grad;
 UILabel *status=[UILabel new];status.font=[UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];status.textColor=UIColor.whiteColor;status.numberOfLines=0;status.translatesAutoresizingMaskIntoConstraints=NO;[box addSubview:status];self.status=status;
 UILabel *pct=[UILabel new];pct.font=[UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightSemibold];pct.textColor=UIColor.whiteColor;pct.textAlignment=NSTextAlignmentRight;pct.text=@"0%";pct.translatesAutoresizingMaskIntoConstraints=NO;[box addSubview:pct];self.percent=pct;
 UILabel *note=[UILabel new];note.font=[UIFont systemFontOfSize:12.5];note.textColor=wc(.72,.74,.85,1);note.numberOfLines=0;note.text=@"Please keep your iPhone unlocked. This only takes a moment.";note.translatesAutoresizingMaskIntoConstraints=NO;[box addSubview:note];self.note=note;
 [NSLayoutConstraint activateConstraints:@[
  [track.topAnchor constraintEqualToAnchor:box.topAnchor constant:2],[track.leadingAnchor constraintEqualToAnchor:box.leadingAnchor],[track.trailingAnchor constraintEqualToAnchor:box.trailingAnchor],[track.heightAnchor constraintEqualToConstant:8],
  [status.topAnchor constraintEqualToAnchor:track.bottomAnchor constant:10],[status.leadingAnchor constraintEqualToAnchor:box.leadingAnchor],[status.trailingAnchor constraintEqualToAnchor:pct.leadingAnchor constant:-8],
  [pct.topAnchor constraintEqualToAnchor:track.bottomAnchor constant:9],[pct.trailingAnchor constraintEqualToAnchor:box.trailingAnchor],[pct.widthAnchor constraintEqualToConstant:46],
  [note.topAnchor constraintEqualToAnchor:status.bottomAnchor constant:10],[note.leadingAnchor constraintEqualToAnchor:box.leadingAnchor],[note.trailingAnchor constraintEqualToAnchor:box.trailingAnchor],[box.bottomAnchor constraintEqualToAnchor:note.bottomAnchor]]];
 UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[heading,detail,options,box]];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=10;[stack setCustomSpacing:14 afterView:detail];stack.translatesAutoresizingMaskIntoConstraints=NO;[card addSubview:stack];
 [NSLayoutConstraint activateConstraints:@[
  [logo.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],[logo.widthAnchor constraintEqualToConstant:84],[logo.heightAnchor constraintEqualToConstant:84],[logo.bottomAnchor constraintEqualToAnchor:word.topAnchor constant:-10],
  [word.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],[word.bottomAnchor constraintEqualToAnchor:card.topAnchor constant:-22],
  [card.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],[card.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-6],
  [card.widthAnchor constraintLessThanOrEqualToConstant:520],[card.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.view.leadingAnchor constant:10],[card.trailingAnchor constraintLessThanOrEqualToAnchor:self.view.trailingAnchor constant:-10],
  [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:22],[stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],[stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],[stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-18]]];
 self.progressBox.hidden=YES;self.optionsBox.hidden=YES;
}
- (UIControl *)optionTitle:(NSString *)title sub:(NSString *)sub symbol:(NSString *)symbol style:(int)style tag:(int)tag{
 // style: 0 recommended (gradient), 1 normal, 2 destructive, 3 quiet text button
 UIButton *b=[UIButton buttonWithType:UIButtonTypeCustom];b.tag=tag;b.translatesAutoresizingMaskIntoConstraints=NO;
 if(style==3){[b setTitle:title forState:UIControlStateNormal];b.titleLabel.font=[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];[b setTitleColor:wc(0.702,0.525,0.929,1) forState:UIControlStateNormal];[b.heightAnchor constraintEqualToConstant:40].active=YES;[b addTarget:self action:@selector(optionTapped:) forControlEvents:UIControlEventTouchUpInside];return b;}
 b.layer.cornerRadius=18;b.layer.cornerCurve=kCACornerCurveContinuous;b.layer.borderWidth=0;
 UIColor *tint=style==2?wc(1,.45,.45,1):wc(0.702,0.525,0.929,1);
 if(style==0){b.backgroundColor=wc(0.608,0.42,0.859,1);tint=UIColor.whiteColor;}
 else{b.backgroundColor=style==2?wc(1,.45,.45,.14):wc(1,1,1,.08);}
 UIImageView *iv=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightSemibold]]];iv.tintColor=tint;iv.contentMode=UIViewContentModeScaleAspectFit;iv.userInteractionEnabled=NO;iv.translatesAutoresizingMaskIntoConstraints=NO;[b addSubview:iv];
 UILabel *t=[UILabel new];t.text=title;t.font=[UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];t.textColor=style==2?wc(1,.55,.55,1):UIColor.whiteColor;t.numberOfLines=0;t.userInteractionEnabled=NO;
 UILabel *s=[UILabel new];s.text=sub;s.font=[UIFont systemFontOfSize:12.5];s.textColor=style==0?wc(1,1,1,.85):wc(.72,.74,.85,1);s.numberOfLines=0;s.userInteractionEnabled=NO;
 UIStackView *text=[[UIStackView alloc] initWithArrangedSubviews:sub.length?@[t,s]:@[t]];text.axis=UILayoutConstraintAxisVertical;text.spacing=2;text.userInteractionEnabled=NO;text.translatesAutoresizingMaskIntoConstraints=NO;[b addSubview:text];
 [NSLayoutConstraint activateConstraints:@[[iv.leadingAnchor constraintEqualToAnchor:b.leadingAnchor constant:14],[iv.centerYAnchor constraintEqualToAnchor:b.centerYAnchor],[iv.widthAnchor constraintEqualToConstant:26],[iv.heightAnchor constraintEqualToConstant:26],
  [text.leadingAnchor constraintEqualToAnchor:iv.trailingAnchor constant:12],[text.trailingAnchor constraintEqualToAnchor:b.trailingAnchor constant:-14],[text.topAnchor constraintEqualToAnchor:b.topAnchor constant:12],[text.bottomAnchor constraintEqualToAnchor:b.bottomAnchor constant:-12]]];
 [b addTarget:self action:@selector(optionTapped:) forControlEvents:UIControlEventTouchUpInside];
 [b addTarget:self action:@selector(pressDown:) forControlEvents:UIControlEventTouchDown];[b addTarget:self action:@selector(pressUp:) forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel];
 return b;
}
- (void)pressDown:(UIControl *)b{[UIView animateWithDuration:.12 animations:^{b.transform=CGAffineTransformMakeScale(.97,.97);}];}
- (void)pressUp:(UIControl *)b{[UIView animateWithDuration:.25 delay:0 usingSpringWithDamping:.6 initialSpringVelocity:.8 options:0 animations:^{b.transform=CGAffineTransformIdentity;} completion:nil];}
- (void)optionTapped:(UIControl *)b{
 UIImpactFeedbackGenerator *haptic=[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];[haptic impactOccurred];
 self.optionsBox.userInteractionEnabled=NO;self.optionsBox.alpha=.5;   // one answer per question
 removalAnswer((int)b.tag);
}
// A question: heading, one line, then rows. options: @[@{t,s,i,k}] (title, subtitle, symbol, style) - the row's index is its answer number.
- (void)showTitle:(NSString *)title detail:(NSString *)detail options:(NSArray *)options{
 [self loadViewIfNeeded];
 void(^apply)(void)=^{
  self.heading.text=title;self.detail.text=detail;
  for(UIView *v in [self.optionsBox.arrangedSubviews copy]){[self.optionsBox removeArrangedSubview:v];[v removeFromSuperview];}
  int i=0;for(NSDictionary *o in options){[self.optionsBox addArrangedSubview:[self optionTitle:o[@"t"] sub:o[@"s"] symbol:o[@"i"] style:[o[@"k"] intValue] tag:i]];i++;}
  self.optionsBox.userInteractionEnabled=YES;self.optionsBox.alpha=1;self.optionsBox.hidden=NO;self.progressBox.hidden=YES;
  [self.view layoutIfNeeded];
 };
 if(self.card.alpha>0&&!self.optionsBox.hidden){[UIView transitionWithView:self.card duration:.22 options:UIViewAnimationOptionTransitionCrossDissolve animations:apply completion:nil];}else apply();
}
- (void)showProgress:(NSString *)text percent:(int)percent{
 [self loadViewIfNeeded];
 if(!self.optionsBox.hidden||self.progressBox.hidden){
  self.heading.text=@"Removing MYbloXX® One.";self.detail.text=@"";
  void(^apply)(void)=^{self.optionsBox.hidden=YES;self.progressBox.hidden=NO;[self.view layoutIfNeeded];};
  [UIView transitionWithView:self.card duration:.22 options:UIViewAnimationOptionTransitionCrossDissolve animations:apply completion:nil];
 }
 self.status.text=text;self.percent.text=[NSString stringWithFormat:@"%d%%",percent];
 CGFloat target=self.track.bounds.size.width*percent/100.0;
 [UIView animateWithDuration:.35 animations:^{self.fill.frame=CGRectMake(0,0,target,8);self.fillGradient.frame=CGRectMake(0,0,MAX(target,1),8);}];
}
@end
static void removalAnswer(int n){
 char name[96];snprintf(name,sizeof name,"one.myxxdev.mybloxx.uninstall.answer.%d",n);notify_post(name);
}
static void removalHide(void){
 uninstallAwakeStop();
 UIWindow *window=removalWindow;removalWindow=nil;removalController=nil;
 if(!window)return;
 [UIView animateWithDuration:.25 animations:^{window.alpha=0;} completion:^(BOOL done){(void)done;window.hidden=YES;}];
}
static void removalWatchdog(void){   // a stuck removal can never leave the screen covered for good: 15 minutes without any news hides it
 int generation=++removalGeneration;UIWindow *window=removalWindow;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(15*60*NSEC_PER_SEC)),dispatch_get_main_queue(),^{if(generation==removalGeneration&&removalWindow==window)removalHide();});
}
static MBXRemovalController *removalShow(void){
 if(!removalWindow){
  UIWindowScene *scene=nil;for(UIScene *c in UIApplication.sharedApplication.connectedScenes){if([c isKindOfClass:UIWindowScene.class]){scene=(UIWindowScene *)c;if(c.activationState==UISceneActivationStateForegroundActive)break;}}
  UIWindow *window=scene?[[UIWindow alloc] initWithWindowScene:scene]:[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];if(!window)return nil;
  window.frame=UIScreen.mainScreen.bounds;
  MBXRemovalController *host=[MBXRemovalController new];window.windowLevel=UIWindowLevelAlert+3;window.rootViewController=host;window.alpha=0;window.hidden=NO;[window makeKeyAndVisible];
  [UIView animateWithDuration:.3 animations:^{window.alpha=1;}];
  removalWindow=window;removalController=host;
 }
 removalWatchdog();
 return removalController;
}
// The questions. Texts are plain and say what each choice does; the helper turns the answers into what prerm does.
static void uninstallAsk(NSString *step){
 MBXRemovalController *ui=removalShow();if(!ui)return;
 gUninstallingNow=NO;
 if([step isEqual:@"start"])[ui showTitle:@"Remove MYbloXX® One.?" detail:@"Choose what happens to the photos in your Private Album. Your private conversations always go back to Messages." options:@[
  @{@"t":@"Put photos back in Photos",@"s":@"Recommended. They return to your Photos library.",@"i":@"photo.on.rectangle.angled",@"k":@0},
  @{@"t":@"Save photos to Files as a ZIP",@"s":@"Saved in Files, On My iPhone, Private Photos from MYbloXX®. They are then removed from MYbloXX® One.",@"i":@"folder.badge.plus",@"k":@1},
  @{@"t":@"Cancel",@"s":@"",@"i":@"",@"k":@3}]];
 else if([step isEqual:@"wipe"])[ui showTitle:@"Clean up afterwards?" detail:@"Choose what stays on your iPhone once MYbloXX® One. is gone." options:@[
  @{@"t":@"Just remove",@"s":@"Keeps your settings and backups, so a reinstall brings everything back.",@"i":@"arrow.uturn.backward.circle",@"k":@0},
  @{@"t":@"Wipe, keep my backups",@"s":@"Deletes every MYbloXX® and MYXXdev™ file except your saved backups.",@"i":@"trash",@"k":@1},
  @{@"t":@"Wipe everything",@"s":@"Deletes all of it, backups included. This cannot be undone.",@"i":@"trash.fill",@"k":@2},
  @{@"t":@"Back",@"s":@"",@"i":@"",@"k":@3}]];
 else if([step isEqual:@"sure"])[ui showTitle:@"Delete your backups too?" detail:@"This also deletes your saved settings backup in the Files app. You will not be able to restore it." options:@[
  @{@"t":@"Delete everything",@"s":@"Wipe every file, backups included.",@"i":@"trash.fill",@"k":@2},
  @{@"t":@"Keep my backups",@"s":@"Wipe everything else.",@"i":@"checkmark.shield",@"k":@0},
  @{@"t":@"Back",@"s":@"",@"i":@"",@"k":@3}]];
 else if([step isEqual:@"incomplete"])[ui showTitle:@"Some items were not saved" detail:@"MYbloXX® One. could not finish with every private item. If you remove it anyway, the items stay hidden in their storage until you install it again." options:@[
  @{@"t":@"Cancel removal",@"s":@"Nothing is changed.",@"i":@"xmark.circle",@"k":@0},
  @{@"t":@"Remove anyway",@"s":@"Your items stay hidden and safe. Nothing is wiped.",@"i":@"exclamationmark.triangle",@"k":@1}]];
 else return;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{notify_post("one.myxxdev.mybloxx.uninstall.shown");});
}
static void uninstallAskArrived(CFNotificationCenterRef c,void *o,CFNotificationName n,const void *obj,CFDictionaryRef u){
 (void)c;(void)o;(void)obj;(void)u;
 NSString *name=(__bridge NSString *)n;NSString *prefix=@"one.myxxdev.mybloxx.uninstall.ask.";
 if(![name hasPrefix:prefix])return;
 NSString *step=[name substringFromIndex:prefix.length];
 dispatch_async(dispatch_get_main_queue(),^{uninstallAsk(step);});
}
// Progress: the same window turns from the questions into the bar.
static void uninstallCoverUpdate(int phase,int percent){
 if(phase==0||phase==9){gUninstallingNow=(phase==9);removalHide();return;}
 if(phase==5){removalHide();uninstallAwakeStart();return;}   // briefly uncovered; the next progress step covers again
 gUninstallingNow=YES;uninstallAwakeStart();
 if(percent<0)percent=0;if(percent>100)percent=100;
 MBXRemovalController *ui=removalShow();if(!ui)return;
 NSString *text=phase==2?@"Putting your private conversations back in Messages…":phase==3?@"Putting your private photos back in Photos…":phase==6?@"Saving your private photos to Files…":phase==8?@"Wiping every MYbloXX® file…":phase==10?@"Clearing settings and preferences…":phase==11?@"Clearing history...":phase==12?@"Removing app folders…":phase==13?@"Clearing leftover files…":phase==14?@"Finishing up…":phase==4?@"Removing MYbloXX® One…":@"Getting ready…";
 [ui showProgress:text percent:percent];
}
static void uninstallObserveLaunch(void){
 CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),NULL,uninstallLaunchArrived,CFSTR("one.myxxdev.mybloxx.uninstall.launch"),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
 static int coverToken;
 notify_register_dispatch("one.myxxdev.mybloxx.uninstall.cover",&coverToken,dispatch_get_main_queue(),^(int token){uint64_t state=0;notify_get_state(token,&state);uninstallCoverUpdate((int)(state/1000),(int)(state%1000));});
 for(NSString *step in @[@"start",@"wipe",@"sure",@"incomplete"])
  CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),NULL,uninstallAskArrived,(__bridge CFStringRef)[@"one.myxxdev.mybloxx.uninstall.ask." stringByAppendingString:step],NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
}
// The install-time setup: shown here, over the package manager, so the installer stays visible underneath (the same look as the tour).
// If this cannot show for any reason the helper falls back to opening the One. Unlock app after a few seconds, exactly as before.
static UIWindow *setupWindow;
static void setupShowIfAsked(void){
 if(setupWindow||!OUSetupIsWaiting())return;
 UIWindowScene *scene=nil;for(UIScene *c in UIApplication.sharedApplication.connectedScenes){if([c isKindOfClass:UIWindowScene.class]){scene=(UIWindowScene *)c;if(c.activationState==UISceneActivationStateForegroundActive)break;}}
 UIWindow *window=scene?[[UIWindow alloc] initWithWindowScene:scene]:[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];if(!window)return;
 OUSetupController *controller=[OUSetupController new];controller.overlay=YES;
 controller.brandImage=[UIImage imageWithContentsOfFile:jbroot(@"/Library/PreferenceBundles/MYbloXXOneSettings.bundle/MBXIcon.png")];
 controller.onFinish=^{UIWindow *w=setupWindow;setupWindow=nil;[UIView animateWithDuration:.4 animations:^{w.alpha=0;} completion:^(BOOL done){(void)done;w.hidden=YES;}];};
 window.frame=UIScreen.mainScreen.bounds;controller.view.frame=window.bounds;window.windowLevel=UIWindowLevelAlert+3;window.rootViewController=controller;window.hidden=NO;[window makeKeyAndVisible];setupWindow=window;
 [controller begin];
}
static void setupAskArrived(CFNotificationCenterRef c,void *o,CFNotificationName n,const void *obj,CFDictionaryRef u){
 (void)c;(void)o;(void)n;(void)obj;(void)u;dispatch_async(dispatch_get_main_queue(),^{setupShowIfAsked();});
}
static void setupObserve(void){CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),NULL,setupAskArrived,CFSTR("one.myxxdev.mybloxx.setup.ask"),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);}
static void welcomeObserveReplay(void){
 CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),NULL,welcomeReplayArrived,CFSTR("one.myxxdev.mybloxx.welcome.replay"),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
}
// Waits for an unlocked Home Screen; stops by itself as soon as the marker is gone.
static void welcomeStart(void(^unlocked)(BOOL *ready)){
 if(![NSFileManager.defaultManager fileExistsAtPath:welcomeMarker()])return;
 [NSTimer scheduledTimerWithTimeInterval:4 repeats:YES block:^(NSTimer *t){
  if(![NSFileManager.defaultManager fileExistsAtPath:welcomeMarker()]){[t invalidate];return;}
  BOOL ready=NO;unlocked(&ready);if(ready){[t invalidate];welcomeShowNow();}
 }];
}
