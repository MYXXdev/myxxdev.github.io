#pragma once
// A small themed banner for short status messages: "Applying changes...", "Applied", "Saved". It carries no choices, so it never covers the
// screen. It floats under the status bar on the same dark glass as the pop-ups, leaves everything else tappable, and tucks itself away.
// A banner that is still working (sticky) stays until the next banner replaces it or MBXShieldBannerHide is called.
// Reduce Transparency gives a solid pill and Reduce Motion removes the slide.
#import <UIKit/UIKit.h>
#import "MBXShieldTheme.h"
#import "MBXClearBlur.h"

static inline void MBXShieldBannerHide(UIWindow *window){
 for(UIView *old in [window.subviews copy])if(old.tag==7742){UIView *v=old;[UIView animateWithDuration:.2 animations:^{v.alpha=0;v.transform=CGAffineTransformMakeTranslation(0,-60);} completion:^(__unused BOOL done){[v removeFromSuperview];}];}
}
static inline BOOL MBXShieldBannerShow(UIWindow *window,NSString *symbol,NSString *title,NSString *message,BOOL spinner,BOOL sticky,void(^onGone)(void)){
 if(!window)return NO;
 for(UIView *old in [window.subviews copy])if(old.tag==7742)[old removeFromSuperview];
 BOOL solid=UIAccessibilityIsReduceTransparencyEnabled()||UIAccessibilityDarkerSystemColorsEnabled(),still=UIAccessibilityIsReduceMotionEnabled();
 UIColor *accent=MBXShieldAccent();
 UIButton *banner=[UIButton buttonWithType:UIButtonTypeCustom];banner.tag=7742;banner.translatesAutoresizingMaskIntoConstraints=NO;banner.layer.zPosition=10000;
 banner.layer.shadowColor=accent.CGColor;banner.layer.shadowOpacity=0;
 UIView *glass=[UIView new];glass.translatesAutoresizingMaskIntoConstraints=NO;glass.userInteractionEnabled=NO;glass.layer.cornerRadius=22;glass.layer.cornerCurve=kCACornerCurveContinuous;glass.clipsToBounds=YES;[banner addSubview:glass];
 if(solid)glass.backgroundColor=[UIColor colorWithRed:.075 green:.05 blue:.125 alpha:1];
 else{
  UIVisualEffectView *blur=MBXGlassBlurView(MBXBlurPanel);blur.translatesAutoresizingMaskIntoConstraints=NO;blur.userInteractionEnabled=NO;[glass addSubview:blur];
  UIView *ink=[UIView new];ink.translatesAutoresizingMaskIntoConstraints=NO;ink.backgroundColor=MBXGlassInk(.66);[blur.contentView addSubview:ink];
  [NSLayoutConstraint activateConstraints:@[[blur.topAnchor constraintEqualToAnchor:glass.topAnchor],[blur.bottomAnchor constraintEqualToAnchor:glass.bottomAnchor],[blur.leadingAnchor constraintEqualToAnchor:glass.leadingAnchor],[blur.trailingAnchor constraintEqualToAnchor:glass.trailingAnchor],
   [ink.topAnchor constraintEqualToAnchor:blur.contentView.topAnchor],[ink.bottomAnchor constraintEqualToAnchor:blur.contentView.bottomAnchor],[ink.leadingAnchor constraintEqualToAnchor:blur.contentView.leadingAnchor],[ink.trailingAnchor constraintEqualToAnchor:blur.contentView.trailingAnchor]]];
 }
 UIView *lead;
 if(spinner){UIActivityIndicatorView *wait=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];wait.color=accent;[wait startAnimating];lead=wait;}
 else{UIImageView *g=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol.length?symbol:@"checkmark.circle.fill"]];g.tintColor=accent;g.contentMode=UIViewContentModeScaleAspectFit;g.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightSemibold];lead=g;}
 lead.translatesAutoresizingMaskIntoConstraints=NO;[lead.widthAnchor constraintEqualToConstant:24].active=YES;[lead.heightAnchor constraintEqualToConstant:24].active=YES;
 UILabel *head=[UILabel new];head.text=title;head.font=[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];head.textColor=UIColor.whiteColor;head.numberOfLines=0;
 UILabel *body=[UILabel new];body.text=message;body.font=[UIFont systemFontOfSize:12.5];body.textColor=[UIColor colorWithWhite:1 alpha:.70];body.numberOfLines=0;body.hidden=!message.length;
 UIStackView *words=[[UIStackView alloc] initWithArrangedSubviews:@[head,body]];words.axis=UILayoutConstraintAxisVertical;words.spacing=1;
 UIStackView *row=[[UIStackView alloc] initWithArrangedSubviews:@[lead,words]];row.translatesAutoresizingMaskIntoConstraints=NO;row.axis=UILayoutConstraintAxisHorizontal;row.spacing=11;row.alignment=UIStackViewAlignmentCenter;row.userInteractionEnabled=NO;[banner addSubview:row];
 banner.isAccessibilityElement=YES;banner.accessibilityLabel=message.length?[NSString stringWithFormat:@"%@. %@",title,message]:title;banner.accessibilityTraits=UIAccessibilityTraitStaticText;
 [window addSubview:banner];
 NSLayoutConstraint *limit=[banner.widthAnchor constraintLessThanOrEqualToAnchor:window.widthAnchor constant:-32];
 [NSLayoutConstraint activateConstraints:@[limit,[banner.widthAnchor constraintLessThanOrEqualToConstant:380],[banner.centerXAnchor constraintEqualToAnchor:window.centerXAnchor],[banner.topAnchor constraintEqualToAnchor:window.safeAreaLayoutGuide.topAnchor constant:6],
  [glass.topAnchor constraintEqualToAnchor:banner.topAnchor],[glass.bottomAnchor constraintEqualToAnchor:banner.bottomAnchor],[glass.leadingAnchor constraintEqualToAnchor:banner.leadingAnchor],[glass.trailingAnchor constraintEqualToAnchor:banner.trailingAnchor],
  [row.topAnchor constraintEqualToAnchor:banner.topAnchor constant:10],[row.bottomAnchor constraintEqualToAnchor:banner.bottomAnchor constant:-10],[row.leadingAnchor constraintEqualToAnchor:banner.leadingAnchor constant:16],[row.trailingAnchor constraintEqualToAnchor:banner.trailingAnchor constant:-20]]];
 __block BOOL gone=NO;__weak UIButton *weak=banner;
 void(^close)(void)=^{
  if(gone)return;gone=YES;UIButton *b=weak;if(!b){if(onGone)onGone();return;}
  void(^finish)(void)=^{[b removeFromSuperview];if(onGone)onGone();};
  if(still){finish();return;}
  [UIView animateWithDuration:.26 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{b.transform=CGAffineTransformMakeTranslation(0,-90);b.alpha=0;} completion:^(__unused BOOL done){finish();}];
 };
 [banner addAction:[UIAction actionWithHandler:^(__unused UIAction *action){close();}] forControlEvents:UIControlEventTouchUpInside];
 [window layoutIfNeeded];
 if(!still){banner.transform=CGAffineTransformMakeTranslation(0,-90);banner.alpha=0;[UIView animateWithDuration:.5 delay:0 usingSpringWithDamping:.82 initialSpringVelocity:0 options:0 animations:^{banner.transform=CGAffineTransformIdentity;banner.alpha=1;} completion:nil];}
 UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,banner.accessibilityLabel);
 NSTimeInterval wait=sticky?90:(message.length?4.5:2.6);
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(wait*NSEC_PER_SEC)),dispatch_get_main_queue(),^{close();});
 return YES;
}

// For moments when no window of ours stays on screen (a pop-up has just closed): the banner gets a small window of its own, only as tall as itself, so the rest of the screen keeps working.
static UIWindow *MBXBannerOverlay;
static inline void MBXShieldBannerHideOverlay(void){UIWindow *w=MBXBannerOverlay;if(w){MBXShieldBannerHide(w);UIWindow *keep=w;dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{if(MBXBannerOverlay==keep){keep.hidden=YES;MBXBannerOverlay=nil;}});}}
static inline void MBXShieldBannerShowOverlay(NSString *symbol,NSString *title,NSString *message,BOOL spinner,BOOL sticky){
 UIWindowScene *scene=nil;
 for(UIScene *candidate in UIApplication.sharedApplication.connectedScenes){if(![candidate isKindOfClass:UIWindowScene.class])continue;scene=(UIWindowScene *)candidate;if(candidate.activationState==UISceneActivationStateForegroundActive)break;}
 CGFloat top=44;for(UIWindow *w in scene.windows){if(w.safeAreaInsets.top>top)top=w.safeAreaInsets.top;}
 UIWindow *window=scene?[[UIWindow alloc] initWithWindowScene:scene]:[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
 CGRect bounds=scene?scene.coordinateSpace.bounds:UIScreen.mainScreen.bounds;
 window.frame=CGRectMake(0,top-4,bounds.size.width,92);window.windowLevel=UIWindowLevelAlert+60;window.backgroundColor=UIColor.clearColor;
 UIViewController *root=[UIViewController new];root.view.backgroundColor=UIColor.clearColor;window.rootViewController=root;window.hidden=NO;
 UIWindow *old=MBXBannerOverlay;MBXBannerOverlay=window;old.hidden=YES;
 __weak UIWindow *weak=window;
 if(!MBXShieldBannerShow(window,symbol,title,message,spinner,sticky,^{UIWindow *w=weak;if(w){w.hidden=YES;if(MBXBannerOverlay==w)MBXBannerOverlay=nil;}})){window.hidden=YES;MBXBannerOverlay=nil;}
}
