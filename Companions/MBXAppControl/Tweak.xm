#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <notify.h>
#import <spawn.h>
#import <sys/wait.h>
#import <signal.h>
#import <unistd.h>
#import <roothide.h>
#import <errno.h>
#import "../../Shared/MBXAppControl.h"
#import "../../Shared/MBXShieldBanner.h"
#import "../../Shared/MBXAppPrep.h"
#import "../../Shared/MBXAppSwitchLog.h"
extern char **environ;
// Event-based implementation. Never call SBS synchronous RPC from SpringBoard.
static NSDictionary *prefs;
static NSString *foreground=@"__none__", *foregroundName, *sentApp, *sentName, *suppressed;
static BOOL pausedActive; // blocking is paused for sentApp because a pause was really needed and succeeded
static MBXAppPrep *prep;
static NSTimeInterval sentAt;
static BOOL pending;
static NSUInteger generation, reloadGeneration;
static NSTimer *heartbeat;
static void MBXSubmit(void);
static BOOL MBXProtectionIntendedOn(void){
 NSDictionary *state=[NSDictionary dictionaryWithContentsOfFile:jbroot(@"/var/mobile/Library/MYbloXXOne/State.plist")];
 return state[@"enabled"]?[state[@"enabled"] boolValue]:YES; // unknown means there may be something to pause
}
// ---- "Preparing App" overlay and confirmation ------------------------------------------------------------------------
// The overlay is shown only while the helper is really pausing MYbloXX for the app that just came to the front, and removed
// when the helper acknowledges, the person cancels, they leave the app or the device locks. A confirmation toast is shown when
// nothing had to be prepared or once preparation finished. Neither holds requests back; they only report what is happening.
// iOS 13 and later attach every window to a UIWindowScene; a window created without one is never drawn by SpringBoard. This
// was the reason the first version of this screen did not appear, so the window is created on the live scene.
@interface MBXPrepWindow : UIWindow
@property(nonatomic) BOOL passthrough;
@end
@implementation MBXPrepWindow
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event{return self.passthrough?NO:[super pointInside:point withEvent:event];}
@end
static UIWindowScene *MBXPrepScene(void){
 UIWindowScene *best=nil;
 for(UIScene *scene in UIApplication.sharedApplication.connectedScenes){
  if(![scene isKindOfClass:UIWindowScene.class])continue;
  if(!best||scene.activationState==UISceneActivationStateForegroundActive)best=(UIWindowScene *)scene;
 }
 return best;
}
static MBXPrepWindow *prepWindow;static UILabel *prepTitle,*prepDetail,*prepToastTitle,*prepToastSub;static UIActivityIndicatorView *prepSpinner;static UIButton *prepCancel,*prepRetry,*prepContinue;static UIView *prepBackdrop,*prepLogoGroup,*prepCard,*prepToast;static NSUInteger toastGeneration;
// The look of the welcome tour: a deep night background with a violet glow, the real MYbloXX logo, and one dark card with a violet edge.
// The card fills the width (less 20 points each side) up to its maximum, instead of shrinking to its text.
static NSLayoutConstraint *MBXFillWidth(UIView *card,UIView *root){NSLayoutConstraint *c=[card.widthAnchor constraintEqualToAnchor:root.widthAnchor constant:-40];c.priority=UILayoutPriorityDefaultHigh+10;return c;}
static UIColor *MBXwc(CGFloat r,CGFloat g,CGFloat b,CGFloat a){return [UIColor colorWithRed:r green:g blue:b alpha:a];}
static UIButton *MBXPrepButton(NSString *title,SEL action,BOOL primary){
 UIButton *b=[UIButton buttonWithType:UIButtonTypeCustom];b.translatesAutoresizingMaskIntoConstraints=NO;
 b.layer.cornerRadius=16;b.layer.cornerCurve=kCACornerCurveContinuous;b.layer.borderWidth=.8;
 b.backgroundColor=primary?MBXwc(.50,.44,1,1):MBXwc(1,1,1,.06);b.layer.borderColor=(primary?MBXwc(1,1,1,.28):MBXwc(1,1,1,.14)).CGColor;
 [b setTitle:title forState:UIControlStateNormal];b.titleLabel.font=[UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
 [b setTitleColor:primary?UIColor.whiteColor:MBXwc(.80,.78,1,1) forState:UIControlStateNormal];
 [b.heightAnchor constraintEqualToConstant:48].active=YES;
 [b addTarget:(id)NSClassFromString(@"MBXPrepActions") action:action forControlEvents:UIControlEventTouchUpInside];return b;
}
static void MBXHidePrep(void){prepWindow.hidden=YES;[prepSpinner stopAnimating];toastGeneration++;}
static void MBXHidePrepAll(void){MBXHidePrep();MBXShieldBannerHideOverlay();}
static void MBXBuildPrepWindow(void){
 if(prepWindow)return;
 UIWindowScene *scene=MBXPrepScene();
 prepWindow=scene?[[MBXPrepWindow alloc] initWithWindowScene:scene]:[[MBXPrepWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
 prepWindow.windowLevel=UIWindowLevelAlert+100;prepWindow.backgroundColor=UIColor.clearColor;
 UIViewController *root=[UIViewController new];prepWindow.rootViewController=root;UIView *rv=root.view;rv.backgroundColor=UIColor.clearColor;
 // Full screen part (preparing and failure).
 prepBackdrop=[[UIView alloc] initWithFrame:rv.bounds];prepBackdrop.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;prepBackdrop.backgroundColor=MBXwc(.015,.015,.04,.97);[rv addSubview:prepBackdrop];
 CAGradientLayer *glow=[CAGradientLayer layer];glow.type=kCAGradientLayerRadial;glow.colors=@[(id)MBXwc(.45,.38,1,.34).CGColor,(id)MBXwc(.45,.38,1,0).CGColor];glow.startPoint=CGPointMake(.5,.4);glow.endPoint=CGPointMake(1,1);glow.frame=UIScreen.mainScreen.bounds;[prepBackdrop.layer addSublayer:glow];
 UIImage *icon=[UIImage imageWithContentsOfFile:jbroot(@"/Library/PreferenceBundles/MYbloXXOneSettings.bundle/MBXIcon.png")];
 UIImageView *logo=[[UIImageView alloc] initWithImage:icon];logo.contentMode=UIViewContentModeScaleAspectFill;logo.layer.cornerRadius=22;logo.layer.cornerCurve=kCACornerCurveContinuous;logo.clipsToBounds=YES;logo.layer.borderWidth=.8;logo.layer.borderColor=MBXwc(1,1,1,.22).CGColor;logo.translatesAutoresizingMaskIntoConstraints=NO;
 UILabel *word=[UILabel new];word.text=@"MYbloXX® One.";word.font=[UIFont systemFontOfSize:18 weight:UIFontWeightBold];word.textColor=UIColor.whiteColor;word.translatesAutoresizingMaskIntoConstraints=NO;
 prepLogoGroup=[UIView new];prepLogoGroup.translatesAutoresizingMaskIntoConstraints=NO;[prepLogoGroup addSubview:logo];[prepLogoGroup addSubview:word];[rv addSubview:prepLogoGroup];
 prepCard=[UIView new];prepCard.backgroundColor=MBXwc(.07,.07,.13,1);prepCard.layer.cornerRadius=26;prepCard.layer.cornerCurve=kCACornerCurveContinuous;prepCard.layer.borderWidth=.8;prepCard.layer.borderColor=MBXwc(.55,.50,1,.30).CGColor;
 prepCard.layer.shadowColor=MBXwc(.45,.40,1,1).CGColor;prepCard.layer.shadowOpacity=.4;prepCard.layer.shadowRadius=30;prepCard.layer.shadowOffset=CGSizeMake(0,10);prepCard.translatesAutoresizingMaskIntoConstraints=NO;[rv addSubview:prepCard];
 prepTitle=[UILabel new];prepTitle.font=[UIFont systemFontOfSize:21 weight:UIFontWeightBold];prepTitle.textColor=UIColor.whiteColor;prepTitle.numberOfLines=0;prepTitle.lineBreakMode=NSLineBreakByWordWrapping;prepTitle.textAlignment=NSTextAlignmentCenter;
 prepDetail=[UILabel new];prepDetail.font=[UIFont systemFontOfSize:14.5];prepDetail.textColor=MBXwc(.72,.74,.85,1);prepDetail.numberOfLines=0;prepDetail.textAlignment=NSTextAlignmentCenter;
 prepSpinner=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];prepSpinner.color=MBXwc(.70,.66,1,1);
 prepCancel=MBXPrepButton(@"Cancel",NSSelectorFromString(@"cancelPrep"),NO);prepRetry=MBXPrepButton(@"Try Again",NSSelectorFromString(@"retryPrep"),YES);prepContinue=MBXPrepButton(@"Open Anyway",NSSelectorFromString(@"continuePrep"),NO);
 UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[prepSpinner,prepTitle,prepDetail,prepRetry,prepContinue,prepCancel]];
 stack.axis=UILayoutConstraintAxisVertical;stack.alignment=UIStackViewAlignmentFill;stack.spacing=10;[stack setCustomSpacing:16 afterView:prepDetail];stack.translatesAutoresizingMaskIntoConstraints=NO;[prepCard addSubview:stack];
 [NSLayoutConstraint activateConstraints:@[
  [logo.centerXAnchor constraintEqualToAnchor:prepLogoGroup.centerXAnchor],[logo.topAnchor constraintEqualToAnchor:prepLogoGroup.topAnchor],[logo.widthAnchor constraintEqualToConstant:84],[logo.heightAnchor constraintEqualToConstant:84],
  [word.centerXAnchor constraintEqualToAnchor:prepLogoGroup.centerXAnchor],[word.topAnchor constraintEqualToAnchor:logo.bottomAnchor constant:10],[word.bottomAnchor constraintEqualToAnchor:prepLogoGroup.bottomAnchor],
  [prepLogoGroup.centerXAnchor constraintEqualToAnchor:rv.centerXAnchor],[prepLogoGroup.bottomAnchor constraintEqualToAnchor:prepCard.topAnchor constant:-22],
  [prepCard.centerXAnchor constraintEqualToAnchor:rv.centerXAnchor],[prepCard.centerYAnchor constraintEqualToAnchor:rv.centerYAnchor constant:70],
  [prepCard.widthAnchor constraintLessThanOrEqualToConstant:350],MBXFillWidth(prepCard,rv),[prepCard.leadingAnchor constraintGreaterThanOrEqualToAnchor:rv.leadingAnchor constant:20],[prepCard.trailingAnchor constraintLessThanOrEqualToAnchor:rv.trailingAnchor constant:-20],
  [stack.topAnchor constraintEqualToAnchor:prepCard.topAnchor constant:22],[stack.leadingAnchor constraintEqualToAnchor:prepCard.leadingAnchor constant:18],[stack.trailingAnchor constraintEqualToAnchor:prepCard.trailingAnchor constant:-18],[stack.bottomAnchor constraintEqualToAnchor:prepCard.bottomAnchor constant:-18]]];
 // The short confirmation: a small dark pill at the top that never blocks touches.
 prepToast=[UIView new];prepToast.backgroundColor=MBXwc(.07,.07,.13,.97);prepToast.layer.cornerRadius=20;prepToast.layer.cornerCurve=kCACornerCurveContinuous;prepToast.layer.borderWidth=.8;prepToast.layer.borderColor=MBXwc(.55,.50,1,.35).CGColor;
 prepToast.layer.shadowColor=MBXwc(.45,.40,1,1).CGColor;prepToast.layer.shadowOpacity=.35;prepToast.layer.shadowRadius=18;prepToast.layer.shadowOffset=CGSizeMake(0,6);prepToast.translatesAutoresizingMaskIntoConstraints=NO;[rv addSubview:prepToast];
 UIImageView *mini=[[UIImageView alloc] initWithImage:icon];mini.contentMode=UIViewContentModeScaleAspectFill;mini.layer.cornerRadius=8;mini.layer.cornerCurve=kCACornerCurveContinuous;mini.clipsToBounds=YES;mini.translatesAutoresizingMaskIntoConstraints=NO;
 prepToastTitle=[UILabel new];prepToastTitle.font=[UIFont systemFontOfSize:14 weight:UIFontWeightBold];prepToastTitle.textColor=UIColor.whiteColor;
 prepToastSub=[UILabel new];prepToastSub.font=[UIFont systemFontOfSize:12];prepToastSub.textColor=MBXwc(.72,.74,.85,1);
 UIStackView *words=[[UIStackView alloc] initWithArrangedSubviews:@[prepToastTitle,prepToastSub]];words.axis=UILayoutConstraintAxisVertical;words.spacing=1;words.translatesAutoresizingMaskIntoConstraints=NO;
 [prepToast addSubview:mini];[prepToast addSubview:words];
 [NSLayoutConstraint activateConstraints:@[
  [prepToast.centerXAnchor constraintEqualToAnchor:rv.centerXAnchor],[prepToast.topAnchor constraintEqualToAnchor:rv.safeAreaLayoutGuide.topAnchor constant:6],[prepToast.widthAnchor constraintLessThanOrEqualToAnchor:rv.widthAnchor constant:-32],
  [mini.leadingAnchor constraintEqualToAnchor:prepToast.leadingAnchor constant:12],[mini.centerYAnchor constraintEqualToAnchor:prepToast.centerYAnchor],[mini.widthAnchor constraintEqualToConstant:30],[mini.heightAnchor constraintEqualToConstant:30],
  [words.leadingAnchor constraintEqualToAnchor:mini.trailingAnchor constant:10],[words.trailingAnchor constraintEqualToAnchor:prepToast.trailingAnchor constant:-16],[words.topAnchor constraintEqualToAnchor:prepToast.topAnchor constant:9],[words.bottomAnchor constraintEqualToAnchor:prepToast.bottomAnchor constant:-9]]];
}
// mode 0 = getting the app ready (a banner that stays while the helper works), 1 = failed (Try Again / Open Anyway), 2 = confirmation banner
static void MBXShowPrep(int mode){
 NSString *name=foregroundName.length?foregroundName:@"this app";
 if(mode==0||mode==2){
  MBXHidePrep();
  if(mode==0)MBXShieldBannerShowOverlay(@"bolt.fill",[NSString stringWithFormat:@"Getting %@ Ready...",name],@"Turning on SuperSpeed Ads for this app.",YES,YES);
  else MBXShieldBannerShowOverlay(@"bolt.fill",@"SuperSpeed Ads On",[NSString stringWithFormat:@"%@ is ready.",name],NO,NO);
  toastGeneration++;return;
 }
 MBXBuildPrepWindow();MBXShieldBannerHideOverlay();
 prepWindow.passthrough=NO;
 prepBackdrop.hidden=prepLogoGroup.hidden=prepCard.hidden=NO;prepToast.hidden=YES;
 prepSpinner.hidden=YES;prepRetry.hidden=prepContinue.hidden=NO;prepCancel.hidden=YES;
 prepTitle.text=[NSString stringWithFormat:@"%@ Isn’t Ready",name];prepDetail.text=@"MYbloXX® One. couldn’t turn on SuperSpeed Ads for this app. Try again, or open the app as it is.";
 [prepSpinner stopAnimating];
 prepWindow.hidden=NO;++toastGeneration;
}
static BOOL MBXLocked(void){
 Class c=NSClassFromString(@"SBLockScreenManager");SEL shared=NSSelectorFromString(@"sharedInstance"),locked=NSSelectorFromString(@"isUILocked");
 if(![c respondsToSelector:shared])return NO;
 id manager=((id(*)(id,SEL))objc_msgSend)(c,shared);
 return [manager respondsToSelector:locked]&&((BOOL(*)(id,SEL))objc_msgSend)(manager,locked);
}
static int MBXRunFocus(NSString *app){
 pid_t pid=0;NSString *helper=jbroot(@"/usr/sbin/MYXXdev/MYbloXXOne/MYXXdev");
 const char *args[]={"MYXXdev","appfocus",app.UTF8String,NULL};
 int rc=posix_spawn(&pid,helper.fileSystemRepresentation,NULL,NULL,(char *const *)args,environ);if(rc)return rc;
 // Bounded, off-main wait. A stuck helper must never stall SpringBoard.
 for(int tick=0;tick<160;tick++){
  int status=0;pid_t result=waitpid(pid,&status,WNOHANG);
  if(result==pid)return WIFEXITED(status)?WEXITSTATUS(status):125;
  if(result<0&&errno!=EINTR)return 125;
  usleep(50000);
 }
 kill(pid,SIGKILL);int status=0;while(waitpid(pid,&status,0)<0&&errno==EINTR){}return 124;
}
static NSString *MBXTarget(void){return MBXAppControlSelected(prefs,foreground)&&!MBXLocked()?foreground:@"__none__";}
static void MBXPrepFinished(MBXPrepState state,BOOL needed){
 if(state==MBXPrepReady){MBXShowPrep(2);(void)needed;} // brief, non-blocking confirmation
 else if(state==MBXPrepFailed){suppressed=[prep.app copy];MBXShowPrep(1);} // no automatic retry loop behind a visible failure
 else if(state!=MBXPrepPreparing){MBXHidePrepAll();}
}
static void MBXSubmit(void){
 if(pending)return;if(!MBXAppControlServiceEnabled(prefs))return;NSString *target=MBXTarget();NSTimeInterval now=NSDate.timeIntervalSinceReferenceDate;
 if([target isEqual:suppressed])return;
 if([target isEqual:sentApp]&&([target isEqual:@"__none__"]||now-sentAt<10))return;
 pending=YES;NSString *event=[target copy];BOOL entering=![event isEqual:@"__none__"];NSUInteger token=0;NSString *wasApp=[sentApp copy],*wasName=[sentName copy],*nowName=[foregroundName copy];
 // A heartbeat refresh for the app that is already prepared is silent. Only a real transition shows feedback.
 BOOL transition=entering&&![event isEqual:sentApp];BOOL needed=transition&&MBXProtectionIntendedOn();
 if(!prep)prep=[[MBXAppPrep alloc] initWithLimit:10];
 if(transition){
  token=[prep beginForApp:event now:now];
  if(needed)MBXShowPrep(0); // drawn immediately: the helper really has work to do, so there is no artificial delay
  // Backstop for the bounded wait: the helper call is already time-limited, this covers anything that never reports back.
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((prep.limit+1)*NSEC_PER_SEC)),dispatch_get_main_queue(),^{if(prep.token==token){MBXPrepState st=[prep expireAt:NSDate.timeIntervalSinceReferenceDate];if(st==MBXPrepFailed&&[MBXTarget() isEqual:event])MBXPrepFinished(st,needed);}});
 }else if(!entering){[prep reset];MBXHidePrepAll();}
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{int rc=MBXRunFocus(event);
  dispatch_async(dispatch_get_main_queue(),^{pending=NO;
   if(!rc){sentApp=event;sentAt=NSDate.timeIntervalSinceReferenceDate;sentName=entering?nowName:nil;}
   // User-facing history: only real pause and resume events. A heartbeat refresh, or a pass through an app while protection was already off, is not an event.
   if(transition){
    if(!rc&&needed){pausedActive=YES;MBXAppSwitchRecord(MBXAppSwitchFile(),@"paused",event,nowName);}
    else if(rc)MBXAppSwitchRecord(MBXAppSwitchFile(),@"failed",event,nowName);
   }else if(!entering&&pausedActive&&wasApp.length&&![wasApp isEqual:@"__none__"]){
    if(!rc){pausedActive=NO;MBXAppSwitchRecord(MBXAppSwitchFile(),@"resumed",wasApp,wasName);}
    else MBXAppSwitchRecord(MBXAppSwitchFile(),@"resume-failed",wasApp,wasName);
   }
   if(transition){
    if(prep.state==MBXPrepCancelled){ // cancelled while the helper was working: put things back instead of leaving MYbloXX paused
     sentApp=nil;dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{(void)MBXRunFocus(@"__none__");});return;
    }
    MBXPrepFinished([prep completeToken:token code:rc foreground:MBXTarget()],needed);
   }
   if(![MBXTarget() isEqual:event])MBXSubmit();
   else if(rc&&!transition){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC),dispatch_get_main_queue(),^{MBXSubmit();});}
  });
 });
}
@interface MBXPrepActions : NSObject
+ (void)cancelPrep;+ (void)retryPrep;+ (void)continuePrep;
@end
@implementation MBXPrepActions
+ (void)cancelPrep{suppressed=[prep.app copy];[prep cancel];MBXHidePrepAll();if(!pending){sentApp=nil;dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{(void)MBXRunFocus(@"__none__");});}}
+ (void)retryPrep{suppressed=nil;sentApp=nil;[prep reset];MBXHidePrepAll();MBXSubmit();}
+ (void)continuePrep{[prep reset];MBXHidePrepAll();} // stays suppressed for this visit; the next foreground change clears it
@end
static void MBXForegroundChanged(id app){
 // frontDisplayDidChange: supplies an SBApplication or nil for Home/lock.
 // Nil is a restore event, never an invitation to query SpringBoardServices.
 NSString *bid=nil;SEL selector=NSSelectorFromString(@"bundleIdentifier");
 if([app respondsToSelector:selector]){id value=((id(*)(id,SEL))objc_msgSend)(app,selector);if([value isKindOfClass:NSString.class])bid=value;}
 foreground=bid.length?[bid copy]:@"__none__";NSUInteger version=++generation;
 foregroundName=nil;if(bid.length&&[app respondsToSelector:NSSelectorFromString(@"displayName")]){id name=((id(*)(id,SEL))objc_msgSend)(app,NSSelectorFromString(@"displayName"));if([name isKindOfClass:NSString.class])foregroundName=[name copy];}
 if(![foreground isEqual:suppressed])suppressed=nil;
 if(prep&&![foreground isEqual:prep.app])MBXHidePrepAll(); // left the app: the overlay never outlives it
 // Entering a selected app starts preparing at once; leaving or locking keeps the short debounce so a quick pass through Home does not toggle blocking.
 if(MBXAppControlSelected(prefs,foreground)&&!MBXLocked()){MBXSubmit();return;}
 // Leaving: blocking comes back after a short grace period. Going out and straight back in changes nothing and costs nothing.
 BOOL wasPrepared=sentApp.length&&![sentApp isEqual:@"__none__"];
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((wasPrepared?3000.0:150.0)*NSEC_PER_MSEC)),dispatch_get_main_queue(),^{if(version==generation)MBXSubmit();});
}
static void MBXReload(void){
 NSUInteger version=++reloadGeneration;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{NSDictionary *loaded=[NSDictionary dictionaryWithContentsOfFile:jbroot(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.speedyads.plist")]?:@{};
  dispatch_async(dispatch_get_main_queue(),^{if(version!=reloadGeneration)return;prefs=loaded;sentApp=nil;MBXSubmit();
   [heartbeat invalidate];heartbeat=nil;
   if(MBXAppControlServiceEnabled(prefs))heartbeat=[NSTimer scheduledTimerWithTimeInterval:10 repeats:YES block:^(__unused NSTimer *t){MBXSubmit();}];
  });
 });
}
%group AppEvents
%hook SpringBoard
- (void)frontDisplayDidChange:(id)application {
 %orig;
 if(NSThread.isMainThread)MBXForegroundChanged(application);
 else dispatch_async(dispatch_get_main_queue(),^{MBXForegroundChanged(application);});
}
%end
%end
%ctor{@autoreleasepool{
 Class cls=NSClassFromString(@"SpringBoard");Method method=class_getInstanceMethod(cls,NSSelectorFromString(@"frontDisplayDidChange:"));
 char result[8]={0},argument[8]={0};if(method){method_getReturnType(method,result,sizeof(result));method_getArgumentType(method,2,argument,sizeof(argument));}
 if(method&&method_getNumberOfArguments(method)==3&&result[0]=='v'&&argument[0]=='@'){%init(AppEvents);}
 dispatch_async(dispatch_get_main_queue(),^{
  MBXReload();int preferencesToken=0,lockToken=0;
  notify_register_dispatch("one.myxxdev.mybloxx.speedyads.changed",&preferencesToken,dispatch_get_main_queue(),^(__unused int token){MBXReload();});
  notify_register_dispatch("com.apple.springboard.lockstate",&lockToken,dispatch_get_main_queue(),^(__unused int token){if(MBXLocked())MBXForegroundChanged(nil);});
 });
}}
