#pragma once
// Branded UIKit sheet for Shield permission prompts (popup options in browsers, App Store / app-redirect prompts in
// SpringBoard). A real view controller, not a UIAlertController, so it carries the MYbloXX identity, the glass material,
// and the same accessibility behaviour on every surface. Permission semantics are the caller's: this file decides how a
// choice LOOKS and is announced, never what it grants. Each action's handler runs exactly once; the sheet never grants
// anything by itself, and a sheet that fails to appear reports that to the caller (see +present:...).
//
//  * Reduce Transparency / Darker System Colors: opaque panel, no blur.     * Reduce Motion: no animation at all.
//  * Dynamic Type to the largest accessibility sizes: the card scrolls instead of clipping.
//  * Rotation / iPad widths: the card is at most 520 pt wide, centred, inside the safe area.
//  * VoiceOver: the sheet is modal, announces its title, and every action is a >= 44 pt labelled button.
//  * Stacked prompts: callers present only when nothing else is presented; a sheet never replaces another.
#import <UIKit/UIKit.h>
#import "MBXShieldTheme.h"
#import "MBXShieldMark.h"
#import "MBXBrandIcon.h"
#import "MBXClearBlur.h"
#import "MBXShieldBanner.h"
#ifndef MBX_SHEET_CLASS
#define MBX_SHEET_CLASS MBXShieldSheet
#endif
#ifndef MBX_SHEET_TEST
#define MBX_SHEET_TEST 0
#endif

typedef NS_ENUM(NSInteger,MBXShieldActionStyle){MBXShieldActionPrimary,MBXShieldActionSecondary,MBXShieldActionCancel,MBXShieldActionDestructive};

@interface MBXShieldAction : NSObject
@property(nonatomic,copy) NSString *title;
@property(nonatomic,copy) NSString *detail;                 // optional second line, e.g. the scope of the permission
@property(nonatomic) MBXShieldActionStyle style;
@property(nonatomic,copy) void(^handler)(void);             // runs once, when chosen
@property(nonatomic,copy) NSDictionary *(^result)(void);    // optional: runs once, its {title,message,ok} replaces the sheet's content
+ (instancetype)title:(NSString *)title detail:(NSString *)detail style:(MBXShieldActionStyle)style handler:(void(^)(void))handler;
@end
@implementation MBXShieldAction
+ (instancetype)title:(NSString *)title detail:(NSString *)detail style:(MBXShieldActionStyle)style handler:(void(^)(void))handler{MBXShieldAction *a=[self new];a.title=title;a.detail=detail;a.style=style;a.handler=handler;return a;}
@end

static BOOL MBXSheetSolid(void){return UIAccessibilityIsReduceTransparencyEnabled()||UIAccessibilityDarkerSystemColorsEnabled()||(MBX_SHEET_TEST&&getenv("MBX_SHEET_SOLID"));}
static BOOL MBXSheetStill(void){return UIAccessibilityIsReduceMotionEnabled()||(MBX_SHEET_TEST&&getenv("MBX_SHEET_STILL"));}

@interface MBX_SHEET_CLASS : UIViewController
@property(nonatomic,copy) NSString *heading,*message;
@property(nonatomic,copy) NSString *symbol;                      // the status glyph (an SF Symbol), default the Shield hand
@property(nonatomic,strong) UIColor *tone;                       // the glyph colour, default the warning amber
@property(nonatomic) NSTimeInterval autoClose;                   // > 0 with no actions: a confirmation that closes itself, or on any tap
@property(nonatomic,copy) NSArray<NSArray<NSString *> *> *facts;   // [label, value] pairs, shown as rows
@property(nonatomic,copy) NSArray<MBXShieldAction *> *actions;
@property(nonatomic) BOOL dismissOnBackdrop;                      // tapping outside = the Cancel action
@property(nonatomic,copy) void(^onGone)(void);                    // runs once after the sheet has left the screen, by any route
@property(nonatomic,readonly) NSArray<UIButton *> *buttons;
@property(nonatomic,readonly) UIView *card;
@property(nonatomic,readonly) NSUInteger handlerRuns;
@end

@implementation MBX_SHEET_CLASS{
 UIStackView *_content;UILabel *_headingLabel,*_messageLabel;UIView *_card,*_blur,*_tile;UIImageView *_glyph;NSMutableArray<UIButton *> *_buttons;BOOL _fired,_gone,_success;NSUInteger _runs;
}
- (NSArray<UIButton *> *)buttons{return _buttons;}
- (UIView *)card{return _card;}
- (NSUInteger)handlerRuns{return _runs;}
static UIFont *MBXSheetRounded(CGFloat size,UIFontWeight weight){
 UIFont *f=[UIFont systemFontOfSize:size weight:weight];UIFontDescriptor *d=[f.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
 return d?[UIFont fontWithDescriptor:d size:size]:f;
}
static UILabel *MBXSheetLabel(NSString *text,UIFontTextStyle style,UIFontWeight weight,UIColor *color){
 UILabel *l=[UILabel new];l.numberOfLines=0;l.adjustsFontForContentSizeCategory=YES;l.textColor=color;l.text=text;
 UIFont *base=[UIFont preferredFontForTextStyle:style];l.font=[UIFont systemFontOfSize:base.pointSize weight:weight];return l;
}
- (void)viewDidLoad{
 [super viewDidLoad];
 self.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;self.view.backgroundColor=UIColor.clearColor;
 UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(backdropTapped:)];[self.view addGestureRecognizer:tap];
 _card=[UIView new];_card.translatesAutoresizingMaskIntoConstraints=NO;_card.layer.cornerRadius=28;_card.layer.cornerCurve=kCACornerCurveContinuous;_card.layer.masksToBounds=YES;_card.layer.borderWidth=0;
 _card.accessibilityViewIsModal=YES;[self.view addSubview:_card];
 [self applyMaterial];
 UIScrollView *scroll=[UIScrollView new];scroll.translatesAutoresizingMaskIntoConstraints=NO;scroll.alwaysBounceVertical=NO;scroll.showsVerticalScrollIndicator=NO;[_card addSubview:scroll];
 // Header: the shield and the product name on the left, the status badge on the right. Everything below is left-aligned and compact.
 UIImageView *logo=[[UIImageView alloc] initWithImage:MBXShieldMarkImage()];logo.translatesAutoresizingMaskIntoConstraints=NO;logo.contentMode=UIViewContentModeScaleAspectFit;logo.isAccessibilityElement=NO;
 [NSLayoutConstraint activateConstraints:@[[logo.widthAnchor constraintEqualToConstant:30],[logo.heightAnchor constraintEqualToConstant:30]]];
 UILabel *brand=[UILabel new];brand.isAccessibilityElement=NO;
 brand.attributedText=[[NSAttributedString alloc] initWithString:@"MYbloXX® One." attributes:@{NSKernAttributeName:@1.6,NSFontAttributeName:[UIFont systemFontOfSize:11.5 weight:UIFontWeightBold],NSForegroundColorAttributeName:MBXShieldAccent()}];
 _tile=[UIView new];_tile.translatesAutoresizingMaskIntoConstraints=NO;_tile.layer.cornerRadius=17;_tile.layer.cornerCurve=kCACornerCurveContinuous;_tile.isAccessibilityElement=NO;
 _glyph=[UIImageView new];_glyph.translatesAutoresizingMaskIntoConstraints=NO;_glyph.contentMode=UIViewContentModeScaleAspectFit;_glyph.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];[_tile addSubview:_glyph];
 [NSLayoutConstraint activateConstraints:@[[_tile.widthAnchor constraintEqualToConstant:34],[_tile.heightAnchor constraintEqualToConstant:34],[_glyph.centerXAnchor constraintEqualToAnchor:_tile.centerXAnchor],[_glyph.centerYAnchor constraintEqualToAnchor:_tile.centerYAnchor]]];
 UIView *gap=[UIView new];[gap setContentHuggingPriority:1 forAxis:UILayoutConstraintAxisHorizontal];
 UIStackView *header=[[UIStackView alloc] initWithArrangedSubviews:@[logo,brand,gap,_tile]];header.axis=UILayoutConstraintAxisHorizontal;header.spacing=8;header.alignment=UIStackViewAlignmentCenter;header.isAccessibilityElement=NO;
 UIView *brandRow=header;
 _headingLabel=MBXSheetLabel(nil,UIFontTextStyleTitle3,UIFontWeightBold,UIColor.whiteColor);_headingLabel.font=MBXSheetRounded(22,UIFontWeightBold);_headingLabel.textAlignment=NSTextAlignmentLeft;
 _messageLabel=MBXSheetLabel(nil,UIFontTextStyleSubheadline,UIFontWeightRegular,[UIColor colorWithWhite:1 alpha:.68]);_messageLabel.font=[UIFont systemFontOfSize:14.5];_messageLabel.textAlignment=NSTextAlignmentLeft;
 _content=[[UIStackView alloc] initWithArrangedSubviews:@[brandRow,_headingLabel,_messageLabel]];_content.axis=UILayoutConstraintAxisVertical;_content.spacing=7;_content.translatesAutoresizingMaskIntoConstraints=NO;[_content setCustomSpacing:16 afterView:brandRow];
 [scroll addSubview:_content];
 NSLayoutConstraint *w=[_card.widthAnchor constraintEqualToConstant:520];w.priority=UILayoutPriorityDefaultHigh;
 [NSLayoutConstraint activateConstraints:@[
  w,[_card.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
  [_card.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.view.leadingAnchor constant:12],[_card.trailingAnchor constraintLessThanOrEqualToAnchor:self.view.trailingAnchor constant:-12],
  [_card.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-(MAX(MBXScreenBottomInset(),20)+4)],[_card.topAnchor constraintGreaterThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:14],
  [scroll.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor],[scroll.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor],[scroll.topAnchor constraintEqualToAnchor:_card.topAnchor],[scroll.bottomAnchor constraintEqualToAnchor:_card.bottomAnchor],
  [_content.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:20],[_content.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-20],
  [_content.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:18],[_content.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-18],
  [_content.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-40]]];
 NSLayoutConstraint *fit=[scroll.heightAnchor constraintEqualToAnchor:_content.heightAnchor constant:36];fit.priority=UILayoutPriorityDefaultLow;fit.active=YES; // hug content, then scroll
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(applyMaterial) name:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
 [self rebuild];
}
- (void)dealloc{[NSNotificationCenter.defaultCenter removeObserver:self];}
- (void)applyMaterial{
 BOOL solid=MBXSheetSolid();[_blur removeFromSuperview];_blur=nil;
 // Dark glass: the screen behind stays visible but soft, under a near-black violet tint with a faint violet wash and a hairline of light on its top edge. Solid when transparency is reduced.
 _card.layer.borderColor=[UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:.40].CGColor;_card.layer.borderWidth=solid?.8:0;_card.layer.cornerRadius=28;
 if(solid){_card.backgroundColor=[UIColor colorWithRed:.07 green:.05 blue:.12 alpha:1];}
 else{
  _card.backgroundColor=UIColor.clearColor;
  UIVisualEffectView *glass=MBXGlassBlurView(MBXBlurPanel);
  glass.translatesAutoresizingMaskIntoConstraints=NO;glass.userInteractionEnabled=NO;
  MBXGlassFinish(glass,.62);
  [_card insertSubview:glass atIndex:0];_blur=glass;
  [NSLayoutConstraint activateConstraints:@[[glass.topAnchor constraintEqualToAnchor:_card.topAnchor],[glass.bottomAnchor constraintEqualToAnchor:_card.bottomAnchor],[glass.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor],[glass.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor]]];
 }
 // The screen behind the sheet: blurred and dimmed, so the pop-up is the only thing that reads.
 [[self.view viewWithTag:7731] removeFromSuperview];
 self.view.backgroundColor=solid?[UIColor colorWithRed:.01 green:.01 blue:.04 alpha:.80]:UIColor.clearColor;
 if(!solid){
  UIVisualEffectView *back=MBXGlassBlurView(MBXBlurBackdrop);
  back.tag=7731;back.frame=self.view.bounds;back.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;back.userInteractionEnabled=NO;
  UIView *dim=[[UIView alloc] initWithFrame:back.bounds];dim.backgroundColor=MBXGlassInk(.40);dim.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;[back.contentView addSubview:dim];
  [self.view insertSubview:back atIndex:0];
 }
}
- (void)styleTile:(UIColor *)tone symbol:(NSString *)symbol{
 if(MBXBrandSymbolIsShield(symbol)&&![symbol hasPrefix:@"xmark"])tone=MBXShieldAccent();   // the green shield belongs to One. Browser only
 _tile.backgroundColor=[tone colorWithAlphaComponent:.16];_glyph.image=MBXBrandSymbolImage(symbol);_glyph.tintColor=tone;
}
- (void)rebuild{
 for(UIView *v in [_content.arrangedSubviews copy])if(v!=_content.arrangedSubviews[0]&&v!=_headingLabel&&v!=_messageLabel){[_content removeArrangedSubview:v];[v removeFromSuperview];}
 _headingLabel.text=self.heading;_messageLabel.text=self.message;_messageLabel.hidden=!self.message.length;_headingLabel.accessibilityTraits=UIAccessibilityTraitHeader;
 [self styleTile:self.tone?:MBXShieldWarning() symbol:self.symbol.length?self.symbol:@"hand.raised.fill"];
 if(self.facts.count){
  UIView *panel=[UIView new];panel.backgroundColor=[UIColor colorWithWhite:0 alpha:.30];panel.layer.cornerRadius=16;panel.layer.cornerCurve=kCACornerCurveContinuous;
  UIStackView *rows=[UIStackView new];rows.axis=UILayoutConstraintAxisVertical;rows.spacing=10;rows.translatesAutoresizingMaskIntoConstraints=NO;[panel addSubview:rows];
  [NSLayoutConstraint activateConstraints:@[[rows.topAnchor constraintEqualToAnchor:panel.topAnchor constant:12],[rows.bottomAnchor constraintEqualToAnchor:panel.bottomAnchor constant:-12],[rows.leadingAnchor constraintEqualToAnchor:panel.leadingAnchor constant:14],[rows.trailingAnchor constraintEqualToAnchor:panel.trailingAnchor constant:-14]]];
  for(NSArray *f in self.facts){
   UILabel *k=[UILabel new];k.text=f[0];k.font=[UIFont systemFontOfSize:13];k.textColor=[UIColor colorWithWhite:1 alpha:.5];[k setContentHuggingPriority:900 forAxis:UILayoutConstraintAxisHorizontal];[k setContentCompressionResistancePriority:800 forAxis:UILayoutConstraintAxisHorizontal];
   UILabel *val=[UILabel new];val.text=f[1];val.font=[UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];val.textColor=UIColor.whiteColor;val.textAlignment=NSTextAlignmentRight;val.numberOfLines=0;
   UIStackView *row=[[UIStackView alloc] initWithArrangedSubviews:@[k,val]];row.axis=UILayoutConstraintAxisHorizontal;row.spacing=12;row.alignment=UIStackViewAlignmentFirstBaseline;row.isAccessibilityElement=YES;row.accessibilityLabel=[NSString stringWithFormat:@"%@, %@",f[0],f[1]];
   [rows addArrangedSubview:row];
  }
  [_content addArrangedSubview:panel];[_content setCustomSpacing:12 afterView:_messageLabel];
 }
 _buttons=[NSMutableArray array];UIStackView *stack=[UIStackView new];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=8;
 NSMutableArray<UIButton *> *mids=[NSMutableArray array];UIButton *cancelButton=nil;
 for(MBXShieldAction *a in self.actions){UIButton *b=[self buttonFor:a];[_buttons addObject:b];
  if(a.style==MBXShieldActionPrimary)[stack addArrangedSubview:b];else if(a.style==MBXShieldActionCancel)cancelButton=b;else [mids addObject:b];}
 for(NSUInteger i=0;i<mids.count;i+=2){
  if(i+1<mids.count){UIStackView *pair=[[UIStackView alloc] initWithArrangedSubviews:@[mids[i],mids[i+1]]];pair.axis=UILayoutConstraintAxisHorizontal;pair.distribution=UIStackViewDistributionFillEqually;pair.spacing=8;[stack addArrangedSubview:pair];}
  else [stack addArrangedSubview:mids[i]];
 }
 if(cancelButton)[stack addArrangedSubview:cancelButton];
 [_content addArrangedSubview:stack];if(_content.arrangedSubviews.count>1)[_content setCustomSpacing:16 afterView:_content.arrangedSubviews[_content.arrangedSubviews.count-2]];
 UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification,_headingLabel);
}
- (UIButton *)buttonFor:(MBXShieldAction *)action{
 UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];UIButtonConfiguration *c=[UIButtonConfiguration plainButtonConfiguration];
 BOOL primary=action.style==MBXShieldActionPrimary,destructive=action.style==MBXShieldActionDestructive,cancel=action.style==MBXShieldActionCancel;
 UIColor *fg=primary?UIColor.whiteColor:destructive?MBXShieldDanger():cancel?[UIColor colorWithWhite:1 alpha:.62]:UIColor.whiteColor;
 c.background.backgroundColor=primary?[UIColor colorWithRed:0.608 green:0.42 blue:0.859 alpha:1]:destructive?[MBXShieldDanger() colorWithAlphaComponent:.14]:cancel?UIColor.clearColor:[UIColor colorWithWhite:1 alpha:.08];
 c.background.cornerRadius=24;
 c.contentInsets=NSDirectionalEdgeInsetsMake(12,16,12,16);c.titleAlignment=UIButtonConfigurationTitleAlignmentCenter;
 UIFont *tf=[UIFont systemFontOfSize:cancel?15:15.5 weight:UIFontWeightSemibold];
 NSMutableAttributedString *t=[[NSMutableAttributedString alloc] initWithString:action.title attributes:@{NSFontAttributeName:tf,NSForegroundColorAttributeName:fg}];
 if(action.detail.length){[t appendAttributedString:[[NSAttributedString alloc] initWithString:[@"\n" stringByAppendingString:action.detail] attributes:@{NSFontAttributeName:[UIFont systemFontOfSize:12],NSForegroundColorAttributeName:[fg colorWithAlphaComponent:.7]}]];}
 c.attributedTitle=t;b.configuration=c;b.titleLabel.numberOfLines=0;b.titleLabel.textAlignment=NSTextAlignmentCenter;
 b.accessibilityLabel=action.detail.length?[NSString stringWithFormat:@"%@. %@",action.title,action.detail]:action.title;b.accessibilityTraits=UIAccessibilityTraitButton;
 NSLayoutConstraint *min=[b.heightAnchor constraintGreaterThanOrEqualToConstant:cancel?40:48];min.priority=999;min.active=YES;
 MBXPressable(b);
 __weak typeof(self) weak=self;
 [b addAction:[UIAction actionWithHandler:^(__unused UIAction *x){[weak choose:action];}] forControlEvents:UIControlEventTouchUpInside];
 return b;
}
// Exactly once: a double tap, a tap during dismissal or a backdrop tap after a choice cannot run a second handler.
- (void)choose:(MBXShieldAction *)action{
 if(_fired)return;_fired=YES;_runs++;
 for(UIButton *b in _buttons)b.enabled=NO;
 if(!action.result){
  // This action has no result screen of its own, so it is what finishes the sheet. Dismiss first, THEN run the
  // handler: a handler that wants to present its own UI (a text-entry alert, a contacts picker) was racing this
  // sheet's own still-in-flight dismissal here, and iOS silently refuses to present on a view controller that is
  // itself still presenting something -- the tap looked like it did nothing. Waiting for onGone (which fires once
  // the sheet has actually left the screen, by any route) means the host is free to present again by the time the
  // handler runs. Any existing onGone (MBXTipShowOnce uses one) still runs too, just before the handler.
  void(^handler)(void)=action.handler;
  void(^existing)(void)=self.onGone;
  self.onGone=^{if(existing)existing();if(handler)handler();};
  [self finish];
  return;
 }
 if(action.handler)action.handler();
 NSDictionary *r=action.result();
 if(r){
  BOOL ok=[r[@"ok"] boolValue];
  if(ok){ // a success has nothing left to choose, so it is a short banner and the sheet leaves at once
   NSString *title=r[@"title"],*message=r[@"message"];
   NSString *line=(message.length&&message.length<=90)?message:nil;
   void(^existing)(void)=self.onGone;
   self.onGone=^{if(existing)existing();MBXShieldBannerShowOverlay(@"checkmark.circle.fill",title.length?title:@"Done",line,NO,NO);};
   [self finish];return;
  }
  _headingLabel.text=r[@"title"];_messageLabel.text=r[@"message"];_messageLabel.hidden=NO;
  [self styleTile:MBXShieldDanger() symbol:@"xmark.shield.fill"];
  for(UIView *v in [_content.arrangedSubviews copy])if(v!=_content.arrangedSubviews[0]&&v!=_headingLabel&&v!=_messageLabel){[_content removeArrangedSubview:v];[v removeFromSuperview];}
  __weak typeof(self) weak=self; // _fired stays set: the choice is final
  MBXShieldAction *okAction=[MBXShieldAction title:@"OK" detail:nil style:MBXShieldActionPrimary handler:nil];
  UIButton *b=[self buttonFor:okAction];[b removeTarget:nil action:NULL forControlEvents:UIControlEventTouchUpInside];[b addAction:[UIAction actionWithHandler:^(__unused UIAction *x){[weak finish];}] forControlEvents:UIControlEventTouchUpInside];
  _buttons=[NSMutableArray arrayWithObject:b];[_content addArrangedSubview:b];
  UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification,_headingLabel);return;
 }
 [self finish];
}
- (void)finish{
 if(_gone)return;_gone=YES;
 __weak typeof(self) weak=self;
 [self dismissViewControllerAnimated:!MBXSheetStill() completion:^{typeof(self) s=weak;if(s&&s.onGone){void(^g)(void)=s.onGone;s.onGone=nil;g();}}];
}
- (void)backdropTapped:(UITapGestureRecognizer *)tap{
 if(_gone)return;
 if(_success){[self finish];return;} // the confirmation after a choice: tapping away (or on it) closes it straight away
 if(!self.dismissOnBackdrop||_fired)return;if(CGRectContainsPoint(_card.frame,[tap locationInView:self.view]))return;
 for(MBXShieldAction *a in self.actions)if(a.style==MBXShieldActionCancel){[self choose:a];return;}
 [self finish];
}
- (void)viewWillAppear:(BOOL)animated{
 [super viewWillAppear:animated];
 if(!MBXSheetStill()){_card.alpha=0;_card.transform=CGAffineTransformConcat(CGAffineTransformMakeTranslation(0,40),CGAffineTransformMakeScale(.96,.96));[UIView animateWithDuration:.5 delay:0 usingSpringWithDamping:.82 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{self->_card.alpha=1;self->_card.transform=CGAffineTransformIdentity;} completion:nil];MBXStagger(_content.arrangedSubviews,.08);}
}
// A sheet taken down by something other than its own buttons (the host went away, the system dismissed it) still reports
// that it is gone, once, so whatever was waiting on it can clear its state.
- (void)viewDidDisappear:(BOOL)animated{
 [super viewDidDisappear:animated];
 if(!_gone&&self.isBeingDismissed){_gone=YES;if(self.onGone){void(^g)(void)=self.onGone;self.onGone=nil;g();}}
}
- (void)viewDidAppear:(BOOL)animated{
 [super viewDidAppear:animated];_card.alpha=1;_card.transform=CGAffineTransformIdentity; // hard end state
 for(UIView *v in _content.arrangedSubviews){v.alpha=1;v.transform=CGAffineTransformIdentity;}
 if(self.autoClose>0&&!self.actions.count&&!_gone){ // a confirmation: a tap anywhere closes it at once, otherwise it closes by itself (longer with VoiceOver)
  _success=YES;NSTimeInterval wait=UIAccessibilityIsVoiceOverRunning()?MAX(self.autoClose,3.5):self.autoClose;__weak typeof(self) weak=self;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(wait*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[weak finish];});
 }
}
// Presents over `host` without animation under Reduce Motion. Returns NO (and calls nothing) when something is already
// presented, so prompts never stack; the caller decides what that means for the transition it was protecting.
+ (BOOL)present:(MBX_SHEET_CLASS *)sheet from:(UIViewController *)host completion:(void(^)(BOOL shown))completion{
 if(!host||host.presentedViewController){return NO;}
 sheet.modalPresentationStyle=UIModalPresentationOverFullScreen;sheet.modalTransitionStyle=UIModalTransitionStyleCrossDissolve;
 [host presentViewController:sheet animated:!MBXSheetStill() completion:^{if(completion)completion(host.presentedViewController==sheet);}];return YES;
}
@end
