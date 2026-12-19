// MYbloXX SuperSpeedAds: per-app ad acceleration for App Control.
// Fixed per-app acceleration policy (MYbloXX change). No SDK ad-blocking tables, inline
// overrides, all-native-video mode, master switch or user tuning remain.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <substrate.h>
#import <mach-o/dyld.h>
#import <notify.h>
#import <roothide.h>
#import "../../Shared/MBXLoopback.h"
#import "../../Shared/MBXShieldTheme.h"
#import "../../Shared/MBXClearBlur.h"
#import "../../Shared/MBXCCGlyph.h"
#import "../../Shared/MBXAppControl.h"
#import "Acceleration.generated.h"
static BOOL active;
static NSInteger adDepth;
static NSHashTable<WKWebView *> *webviews;
static NSMutableDictionary<NSString *,NSValue *> *originalJB;
static char scriptInstalled;
static NSDictionary *loadPrefs(void){
 for(NSString *path in @[jbroot(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.speedyads.plist"),@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.speedyads.plist"]){NSDictionary *prefs=[NSDictionary dictionaryWithContentsOfFile:path];if(prefs)return prefs;}return @{};
}
static NSString *hookKey(Class cls,SEL selector){return [NSString stringWithFormat:@"%@%@/%@",class_isMetaClass(cls)?@"+":@"-",NSStringFromClass(cls),NSStringFromSelector(selector)];}
static BOOL compatibilityFlag(id object,SEL selector){
 if(active)return NO;
 for(Class cls=object_getClass(object);cls;cls=class_getSuperclass(cls)){
  IMP original=(IMP)[originalJB[hookKey(cls,selector)] pointerValue];if(original)return ((BOOL(*)(id,SEL))original)(object,selector);
 }return NO;
}
static void installCompatibility(void){
 if(!active)return;
 const char *classes[]={"BUDeviceHelper","EBAppLogDeviceHelper","HMDBUInfo","MobClick","MobClick","SSEDeviceStatus","UMUtils","UMUtils"};
 const char *selectors[]={"bu_isJailBroken","isJailBroken","isJailBroken","isJailbroken","isPirated","jailBroken","isDeviceJailBreak","isAppPirate"};
 for(NSUInteger i=0;i<8;i++){
  Class typeClass=objc_getClass(classes[i]);if(!typeClass)continue;
  for(int kind=0;kind<2;kind++){
   Class cls=kind?object_getClass(typeClass):typeClass;SEL selector=sel_registerName(selectors[i]);Method method=class_getInstanceMethod(cls,selector);if(!method||method_getNumberOfArguments(method)!=2)continue;
   char type[8]={0};method_getReturnType(method,type,sizeof(type));if(type[0]!='B'&&type[0]!='c')continue;
   if(class_getMethodImplementation(cls,selector)==(IMP)compatibilityFlag)continue;
   IMP previous=NULL;MSHookMessageEx(cls,selector,(IMP)compatibilityFlag,&previous);if(previous)originalJB[hookKey(cls,selector)]=[NSValue valueWithPointer:(const void *)previous];
  }
 }
}
static BOOL updateScripts(WKUserContentController *controller,BOOL enabled){
 NSString *source=MBXAccelerationScript(enabled);NSArray *scripts=controller.userScripts;BOOL found=NO;
 for(WKUserScript *script in scripts)if([script.source hasPrefix:@"/* MYbloXX App Control 49 */"]){found=YES;if([script.source isEqual:source])return YES;}
 if(!enabled&&!found)return NO;
 // Replace only our script; preserve the SDK's scripts and message handlers.
 [controller removeAllUserScripts];
 for(WKUserScript *script in scripts)if(![script.source hasPrefix:@"/* MYbloXX App Control 49 */"])[controller addUserScript:script];
 [controller addUserScript:[[WKUserScript alloc] initWithSource:source injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:NO]];
 return YES;
}
static void updateWebview(WKWebView *view){
 if(updateScripts(view.configuration.userContentController,active)){objc_setAssociatedObject(view,&scriptInstalled,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);[view evaluateJavaScript:MBXAccelerationScript(active) completionHandler:nil];}
}
static void refreshRuntime(NSDictionary *prefs){
 active=MBXAppControlSelected(prefs,NSBundle.mainBundle.bundleIdentifier)&&UIApplication.sharedApplication.applicationState!=UIApplicationStateBackground; // Inactive counts: a launching app is Inactive until it becomes active, and ads can be requested in that window
 installCompatibility();for(WKWebView *view in webviews.allObjects)updateWebview(view);
}
static void refreshFromBridge(void){
 refreshRuntime(loadPrefs());NSString *bid=NSBundle.mainBundle.bundleIdentifier?:@"";
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{NSData *data=MBXLoopbackGET(8787,[@"/app-config?app=" stringByAppendingString:bid]);id prefs=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]:nil;if([prefs isKindOfClass:NSDictionary.class])dispatch_async(dispatch_get_main_queue(),^{refreshRuntime(prefs);});});
}
static void imageAdded(__unused const struct mach_header *image,__unused intptr_t slide){dispatch_async(dispatch_get_main_queue(),^{installCompatibility();});}

// Ad closer: once an ad is on screen in a selected app, press its own close/skip button the moment it is
// visible and usable. Independent implementation: it reads the visible ad screen and taps the button the ad
// itself provides. Countdown buttons ("Close in 5") are left alone until they turn into a real close button.
static char closeStampKey;
static BOOL adClassName(NSString *name){
 static NSArray *parts;static dispatch_once_t once;dispatch_once(&once,^{parts=@[@"GADFullScreen",@"GADInterstitial",@"GADRewarded",@"MAFullscreen",@"MAInterstitial",@"ALInterstitial",@"ALFullscreen",@"AppLovin",@"UADS",@"UnityAds",@"USRV",@"IronSource",@"ISNAd",@"ISDemand",@"Vungle",@"VNG",@"AdColony",@"Chartboost",@"FBInterstitial",@"FBRewarded",@"FBAudience",@"Mintegral",@"MTGInterstitial",@"MTGReward",@"BUFullscreen",@"BURewarded",@"BUInterstitial",@"PAGInterstitial",@"PAGRewarded",@"Pangle",@"InMobi",@"Bigo",@"StartApp",@"Fyber",@"Tapjoy",@"Smaato",@"Yandex",@"Mobvista",@"AdMob",@"Liftoff",@"HyprMX",@"Moloco",@"DTExchange",@"Inneractive",@"OguryFullscreen",@"SKStoreProduct",@"SKRemoteProduct",@"SKOverlay"];});
 for(NSString *part in parts)if([name containsString:part])return YES;
 return NO;
}
static UIViewController *adControllerIn(UIViewController *controller,int depth){
 if(!controller||depth>8)return nil;
 if(adClassName(NSStringFromClass(controller.class)))return controller;
 UIViewController *found=adControllerIn(controller.presentedViewController,depth+1);if(found)return found;
 for(UIViewController *child in controller.childViewControllers){found=adControllerIn(child,depth+1);if(found)return found;}
 return nil;
}
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
static UIViewController *visibleAdController(void){
 UIApplication *app=UIApplication.sharedApplication;
 for(UIWindow *window in app.windows.reverseObjectEnumerator){if(window.hidden)continue;UIViewController *found=adControllerIn(window.rootViewController,0);if(found)return found;}
 return nil;
}
#pragma clang diagnostic pop
static BOOL closeWord(NSString *text){
 NSString *t=[[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];if(!t.length||t.length>24)return NO;
 if([t rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location!=NSNotFound)return NO; // countdown, not yet a button
 if([@[@"x",@"×",@"✕",@"✖",@"✗",@"╳",@"close",@"skip",@"dismiss",@"done"] containsObject:t])return YES;
 for(NSString *word in @[@"close ad",@"skip ad",@"skip video",@"close button",@"skip button",@"close_button",@"closebutton",@"skipbutton",@"skip_button",@"btnclose",@"btn_close",@"closeicon",@"close_icon",@"skip"])if([t containsString:word])return YES;
 return NO;
}
static BOOL closeCandidate(UIView *view,UIView *root){
 if(view.hidden||view.alpha<0.2||!view.window)return NO;
 CGRect box=[view convertRect:view.bounds toView:nil];if(box.size.width<10||box.size.height<10||box.size.width>140||box.size.height>140)return NO;
 if(!CGRectIntersectsRect(box,view.window.bounds))return NO;
 BOOL usable=view.userInteractionEnabled&&([view isKindOfClass:UIControl.class]?((UIControl *)view).enabled:(view.isAccessibilityElement||view.gestureRecognizers.count>0||(view.accessibilityTraits&UIAccessibilityTraitButton)));
 if(!usable)return NO;
 NSString *title=[view isKindOfClass:UIButton.class]?[(UIButton *)view titleForState:UIControlStateNormal]:nil;
 if(closeWord(view.accessibilityLabel)||closeWord(view.accessibilityIdentifier)||closeWord(title))return YES;
 NSString *cls=NSStringFromClass(view.class);
 return ([cls containsString:@"Close"]||[cls containsString:@"Skip"])&&![cls containsString:@"Closed"];
}
static UIView *findCloseButton(UIView *view,UIView *root,int depth){
 if(!view||depth>14||view.hidden||view.alpha<0.05)return nil;
 for(UIView *child in view.subviews.reverseObjectEnumerator){UIView *found=findCloseButton(child,root,depth+1);if(found)return found;}
 return closeCandidate(view,root)?view:nil;
}
static void closeInsideWebviews(void){
 for(WKWebView *view in webviews.allObjects){if(!view.window||view.hidden)continue;[view evaluateJavaScript:@"try{window.postMessage({mybCloseAd:true},'*');for(var i=0;i<window.frames.length;i++){try{window.frames[i].postMessage({mybCloseAd:true},'*')}catch(e){}}}catch(e){}" completionHandler:nil];}
}

@interface MBXAdVeil : UIWindow
@end
@implementation MBXAdVeil
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event{return NO;} // taps always reach what is underneath
@end
static MBXAdVeil *adVeil;static UIActivityIndicatorView *adVeilSpinner;static UIView *adVeilBody;static NSUInteger adVeilToken;
static UIColor *adColor(CGFloat r,CGFloat g,CGFloat b,CGFloat a){return [UIColor colorWithRed:r green:g blue:b alpha:a];}
static void hideAdVeil(void);
// The cover shown while the ad is closed for the person: truly blurred dark glass over the ad, a small card in the middle, a quick fade in and out.
static void showAdVeil(void){
 NSUInteger token=++adVeilToken;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(2.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{if(token==adVeilToken)hideAdVeil();}); // failsafe: the cover never stays longer
 if(adVeil){
  if(adVeil.hidden||adVeilBody.alpha<1){adVeil.hidden=NO;[adVeilSpinner startAnimating];[UIView animateWithDuration:.16 animations:^{adVeilBody.alpha=1;}];}
  return;
 }
 UIWindowScene *scene=nil;for(UIScene *candidate in UIApplication.sharedApplication.connectedScenes){if(![candidate isKindOfClass:UIWindowScene.class])continue;if(!scene||candidate.activationState==UISceneActivationStateForegroundActive)scene=(UIWindowScene *)candidate;}
 adVeil=scene?[[MBXAdVeil alloc] initWithWindowScene:scene]:[[MBXAdVeil alloc] initWithFrame:UIScreen.mainScreen.bounds];
 adVeil.windowLevel=UIWindowLevelAlert+200;adVeil.backgroundColor=UIColor.clearColor;
 UIViewController *root=[UIViewController new];adVeil.rootViewController=root;UIView *rv=root.view;rv.backgroundColor=UIColor.clearColor;
 UIView *body=[[UIView alloc] initWithFrame:rv.bounds];body.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;body.alpha=0;[rv addSubview:body];adVeilBody=body;
 BOOL solid=UIAccessibilityIsReduceTransparencyEnabled();
 if(solid)body.backgroundColor=adColor(.04,.03,.08,.97);
 else{
  UIVisualEffectView *blur=MBXGlassBlurView(MBXBlurCover);blur.frame=body.bounds;blur.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;[body addSubview:blur];
  UIView *ink=[[UIView alloc] initWithFrame:blur.contentView.bounds];ink.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;ink.backgroundColor=MBXGlassInk(.62);[blur.contentView addSubview:ink];
 }
 UIImageView *logo=[[UIImageView alloc] initWithImage:[MBXCCGlyphImage(56) imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];logo.tintColor=adColor(.78,.64,1,1);logo.contentMode=UIViewContentModeScaleAspectFit;
 UILabel *brand=[UILabel new];brand.text=@"MYbloXX® One.";brand.font=[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];brand.textColor=adColor(1,1,1,.78);
 adVeilSpinner=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];adVeilSpinner.color=adColor(.78,.64,1,1);[adVeilSpinner startAnimating];
 UILabel *title=[UILabel new];title.text=@"Skipping This Ad...";title.font=[UIFont systemFontOfSize:22 weight:UIFontWeightBold];title.textColor=UIColor.whiteColor;title.textAlignment=NSTextAlignmentCenter;
 UILabel *detail=[UILabel new];detail.text=@"MYbloXX® One. will close it for you.";detail.font=[UIFont systemFontOfSize:14.5];detail.textColor=adColor(1,1,1,.66);detail.numberOfLines=0;detail.textAlignment=NSTextAlignmentCenter;
 UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[logo,brand,title,detail,adVeilSpinner]];stack.axis=UILayoutConstraintAxisVertical;stack.alignment=UIStackViewAlignmentCenter;stack.spacing=8;[stack setCustomSpacing:18 afterView:brand];[stack setCustomSpacing:14 afterView:detail];stack.translatesAutoresizingMaskIntoConstraints=NO;[body addSubview:stack];
 [NSLayoutConstraint activateConstraints:@[[stack.centerXAnchor constraintEqualToAnchor:body.centerXAnchor],[stack.centerYAnchor constraintEqualToAnchor:body.centerYAnchor],[stack.leadingAnchor constraintGreaterThanOrEqualToAnchor:body.leadingAnchor constant:28],[stack.trailingAnchor constraintLessThanOrEqualToAnchor:body.trailingAnchor constant:-28],[logo.heightAnchor constraintEqualToConstant:56]]];
 adVeil.hidden=NO;
 [UIView animateWithDuration:.16 animations:^{body.alpha=1;}];
}
static void hideAdVeil(void){
 if(!adVeil||adVeil.hidden)return;adVeilToken++;
 [UIView animateWithDuration:.18 animations:^{adVeilBody.alpha=0;} completion:^(__unused BOOL done){if(adVeilBody.alpha<.05){adVeil.hidden=YES;[adVeilSpinner stopAnimating];}}];
}
static void adTrace(NSString *line){
 for(NSString *path in @[jbroot(@"/var/mobile/Library/MYbloXXOne/AdClose.txt"),[NSTemporaryDirectory() stringByAppendingPathComponent:@"AdClose.txt"]]){
  NSString *old=[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL]?:@"";if(old.length>6000)old=@"";
  NSString *text=[old stringByAppendingFormat:@"%@ %@ %@\n",@((long)NSDate.date.timeIntervalSince1970),NSBundle.mainBundle.bundleIdentifier?:@"?",line];
  if([text writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL])return;
 }
}
static char adForcedKey;
static __weak UIViewController *currentAd;static double currentAdSince;static BOOL currentAdForced;
static void tryCloseAd(void){
 if(!active){hideAdVeil();return;}
 UIViewController *ad=visibleAdController();if(!ad){currentAd=nil;hideAdVeil();return;}
 double now=CACurrentMediaTime();
 // One ad session lasts until no ad screen has been seen for a full second, so a screen that is swapped for another
 // one (or rebuilt) does not restart the clock.
 static double lastSeenAt;
 if(now-lastSeenAt>1.0||!currentAd){currentAd=ad;currentAdSince=now;currentAdForced=NO;adTrace([NSString stringWithFormat:@"ad screen %@",NSStringFromClass(ad.class)]);}
 currentAd=ad;lastSeenAt=now;
 double age=now-currentAdSince;
 // The MYbloXX screen covers the ad for at most 6 seconds. If the ad is still there after that (a second button, an end card, a button that did
 // not react) the cover goes away and the ad is visible and usable again.
 if(age<1.4)showAdVeil();else hideAdVeil();
 closeInsideWebviews();
 UIView *button=findCloseButton(ad.view,ad.view,0);
 if(button){
  NSNumber *last=objc_getAssociatedObject(button,&closeStampKey);
  if(!last||now-last.doubleValue>=0.4){
   objc_setAssociatedObject(button,&closeStampKey,@(now),OBJC_ASSOCIATION_RETAIN_NONATOMIC);adTrace([NSString stringWithFormat:@"pressed %@ label=%@ age=%.1f",NSStringFromClass(button.class),button.accessibilityLabel?:@"-",age]);
   if([button isKindOfClass:UIControl.class]){[(UIControl *)button sendActionsForControlEvents:UIControlEventTouchUpInside];if(![objc_getAssociatedObject(button,&adForcedKey) boolValue]){objc_setAssociatedObject(button,&adForcedKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}else [button accessibilityActivate];}
   else [button accessibilityActivate];
  }
 }
 // Fast path: the ad screen is taken down directly 1.2 seconds after it appears if its own button has not done it yet.
 if(age>0.45&&!currentAdForced){
  currentAdForced=YES;
  if(ad.presentingViewController){adTrace(@"dismissed directly");[ad dismissViewControllerAnimated:NO completion:nil];}
  else if(ad.view.window&&ad.view.window.windowLevel>UIWindowLevelNormal){adTrace(@"ad window hidden");ad.view.window.hidden=YES;}
  else adTrace(@"no way to take it down (not presented, normal window)");
 }
}
static void startAdCloser(void){
 static dispatch_source_t timer;if(timer)return;
 timer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_get_main_queue());
 dispatch_source_set_timer(timer,dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),(uint64_t)(0.05*NSEC_PER_SEC),(uint64_t)(0.01*NSEC_PER_SEC));
 dispatch_source_set_event_handler(timer,^{tryCloseAd();});
 dispatch_resume(timer);
}
%group AdContext
%hook GADFullScreenAdViewController
- (void)viewDidAppear:(BOOL)animated{%orig;adDepth++;dispatch_async(dispatch_get_main_queue(),^{tryCloseAd();});}
- (void)viewDidDisappear:(BOOL)animated{%orig;if(adDepth>0)adDepth--;}
%end
%hook MAFullscreenAdViewController
- (void)viewDidAppear:(BOOL)animated{%orig;adDepth++;dispatch_async(dispatch_get_main_queue(),^{tryCloseAd();});}
- (void)viewDidDisappear:(BOOL)animated{%orig;if(adDepth>0)adDepth--;}
%end
%end
%hook NSTimer
+ (NSTimer *)scheduledTimerWithTimeInterval:(NSTimeInterval)interval repeats:(BOOL)repeats block:(void (^)(NSTimer *))block{
 return %orig(active&&currentAd&&interval>=0.9?interval/10.0:interval,repeats,block);
}
+ (NSTimer *)scheduledTimerWithTimeInterval:(NSTimeInterval)interval target:(id)target selector:(SEL)selector userInfo:(id)userInfo repeats:(BOOL)repeats{
 return %orig(active&&currentAd&&interval>=0.9?interval/10.0:interval,target,selector,userInfo,repeats);
}
%end
%hook AVPlayer
- (void)setRate:(float)rate{
 if(active&&adDepth>0&&rate>0){%orig((float)MBXAccelerationMultiplier);}else {%orig(rate);}
}
%end
%hook WKWebView
- (instancetype)initWithFrame:(CGRect)frame configuration:(WKWebViewConfiguration *)configuration{
 BOOL inject=configuration?updateScripts(configuration.userContentController,active):NO;
 WKWebView *view=%orig;
 if(view){[webviews addObject:view];if(inject)objc_setAssociatedObject(view,&scriptInstalled,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}return view;
}
%end
%ctor{@autoreleasepool{
 webviews=[NSHashTable weakObjectsHashTable];originalJB=[NSMutableDictionary dictionary];%init;%init(AdContext);
 _dyld_register_func_for_add_image(imageAdded);startAdCloser();
 refreshRuntime(loadPrefs()); // selected apps are armed as the library loads, not only after the first main-queue turn
 dispatch_async(dispatch_get_main_queue(),^{
  refreshFromBridge();int token=0;notify_register_dispatch("one.myxxdev.mybloxx.speedyads.changed",&token,dispatch_get_main_queue(),^(__unused int value){refreshFromBridge();});
  [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *notification){refreshFromBridge();}];
  [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *notification){active=NO;adDepth=0;for(WKWebView *view in webviews.allObjects)updateWebview(view);}];
 });
}}
