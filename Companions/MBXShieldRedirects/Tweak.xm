// MYbloXX Shield redirect protection.
#import <objc/message.h>
#import <UIKit/UIKit.h>
#import "../../Shared/MBXRedirectPolicy.h"
#import "../../Shared/MBXWebsiteRules.h"
#import "../../Shared/MBXShield.h"
#import "../../Shared/MBXShieldPending.h"
#import "../../Shared/MBXShieldTheme.h"
#import "../../Shared/MBXShieldSheet.h"
#import "../../Shared/MBXShieldAlertPoll.h"
#import <roothide.h>
#import "Welcome.h"
#import "../../Shared/MBXCCGlyph.h"
#import "Popout.h"
#import <dlfcn.h>
@interface MBXShieldApplication:NSObject
@property(nonatomic,copy) NSString *bundleIdentifier;
@end
@interface MBXShieldEntity:NSObject
@property(nonatomic,strong) MBXShieldApplication *application;
@property(nonatomic,copy) NSSet *actions;
@end
@interface MBXShieldProcess:NSObject
@property(nonatomic,copy) NSString *bundleIdentifier;
@property(nonatomic,copy) NSString *name;
@end
@interface MBXShieldLayoutElement:NSObject
@property(nonatomic,copy) NSString *uniqueIdentifier;
@end
@interface MBXShieldLayout:NSObject
- (MBXShieldLayoutElement *)elementWithRole:(long long)role;
@end
@interface MBXShieldTransitionContext:NSObject
@property(nonatomic,strong) MBXShieldLayout *previousLayoutState;
@end
@interface MBXShieldTransition:NSObject
@property(nonatomic,copy) NSSet<MBXShieldEntity *> *fromApplicationSceneEntities;
@property(nonatomic,copy) NSSet<MBXShieldEntity *> *toApplicationSceneEntities;
@property(nonatomic,copy) NSString *eventLabel;
@property(nonatomic,strong) MBXShieldProcess *originatingProcess;
@property(nonatomic,strong) MBXShieldTransitionContext *applicationContext;
- (void)declineWithReason:(id)reason;
@end
@interface MBXLSProxy:NSObject
+ (instancetype)applicationProxyForIdentifier:(NSString *)identifier;
@property(nonatomic,readonly) NSString *localizedName;
@property(nonatomic,readonly) NSString *applicationType;
@end
@interface MBXLockManager:NSObject
+ (instancetype)sharedInstance;
- (BOOL)isUILocked;
@end
static NSDictionary *redirectSettings;
static void readRedirectSettings(void){redirectSettings=[NSDictionary dictionaryWithContentsOfFile:MBXRuleFile(@"var/mobile/Library/Preferences/one.myxxdev.mybloxx.safariguard.plist")]?:@{};}
static void changed(CFNotificationCenterRef c,void *o,CFStringRef n,const void *v,CFDictionaryRef i){(void)c;(void)o;(void)n;(void)v;(void)i;dispatch_async(dispatch_get_main_queue(),^{readRedirectSettings();});}
static NSString *appName(NSString *bundle){
 Class proxy=NSClassFromString(@"LSApplicationProxy");NSString *name=nil;
 if([proxy respondsToSelector:@selector(applicationProxyForIdentifier:)])name=[(id)[(Class)proxy applicationProxyForIdentifier:bundle] localizedName];
 // Behind-the-scenes helpers (a "ViewService", a bare bundle identifier) mean nothing to a person, so they are called what they are: another app.
 if(!name.length||[name rangeOfString:@"Service" options:NSCaseInsensitiveSearch].location!=NSNotFound||[name rangeOfString:@"." ].location!=NSNotFound)return @"another app";
 return name;
}
// Device lock state decides whether we may show anything. If it cannot be determined the transition is left alone.
static NSString *gDroppedSource;static NSTimeInterval gDroppedAt; // the app whose App Store request was just dropped at the door
static BOOL deviceUnlocked(void){
 Class lock=NSClassFromString(@"SBLockScreenManager");id manager=[lock respondsToSelector:@selector(sharedInstance)]?[(id)lock sharedInstance]:nil;
 return [manager respondsToSelector:@selector(isUILocked)]&&![(MBXLockManager *)manager isUILocked];
}
static UIWindow *promptWindow;
static NSString *promptKey;                 // what the sheet on screen is asking about
static NSMutableDictionary *promptLast;
static dispatch_source_t gShieldAlertTimer;  // kept alive here under ARC; a local would be released as soon as the %ctor block returns
static void closePrompt(void){promptWindow.hidden=YES;promptWindow=nil;promptKey=nil;}
// A window for SpringBoard-level UI. Prefers a foreground-active window scene; SpringBoard may expose its main
// display's scene in another activation state (or none), so any window scene is accepted next, and finally a plain
// frame-based window on the main screen, which UIKit attaches to the default scene. Returns nil only if UIKit
// itself cannot create one, and that is reported to the caller BEFORE the transition is declined.
static UIWindow *makePromptWindow(void){
 UIWindowScene *scene=nil,*any=nil;
 for(UIScene *c in UIApplication.sharedApplication.connectedScenes){if(![c isKindOfClass:UIWindowScene.class])continue;any=any?:(UIWindowScene *)c;if(c.activationState==UISceneActivationStateForegroundActive){scene=(UIWindowScene *)c;break;}}
 scene=scene?:any;
 UIWindow *window=scene?[[UIWindow alloc] initWithWindowScene:scene]:[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
 if(!window)return nil;window.windowLevel=UIWindowLevelAlert+1;window.rootViewController=[UIViewController new];return window;
}

// "Notify Me" (Shared/MBXShieldAlertPoll.h): a brief, self-dismissing confirmation when the Call Firewall or Message Firewall blocks something.
// Reads the same on-device Blocked Calls/Blocked Texts log Settings already shows -- never a new channel out of callservicesd/imagent. Never
// shown over a redirect/App Store prompt (the "never stack" rule every Shield prompt already follows): skipped whenever promptWindow is set.
static NSString *MBXShieldBlockLogFile(void){return jbroot(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.blocklog.plist");}
static NSString *MBXShieldMessageFirewallFile(void){return jbroot(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.msgfirewall.plist");}
// The indicator (Shared/MBXShieldAlertPoll.h): a small purple shield that stays until the person has seen what was blocked. It replaces the old pop-up.
// It sits just under the status bar at the right-hand edge, which is where the battery is on every iPhone, with or without a notch. Tapping it marks
// everything as seen and opens the MYXX Shield screen in Settings. Hidden while the phone is locked.
static NSString *MBXShieldCallFirewallFile(void){return jbroot(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.firewall.plist");}
@interface MBXShieldDotTarget : NSObject
+ (instancetype)shared;
- (void)tapped;
- (void)frame;
@end
static UIButton *gShieldDotButton;
// Catches a touch only on the shield's own button; every other touch goes through to whatever is underneath.
@interface MBXShieldTapWindow : UIWindow
@end
@implementation MBXShieldTapWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event{
 // The button is 56 points square and a touch anywhere in it counts.
 UIView *button=gShieldDotButton;if(!button)return nil;
 BOOL inside=CGRectContainsPoint(CGRectInset(button.frame,-6,-6),point);
 return inside?button:nil;
}
@end
static UIWindow *gShieldDotWindow;static NSTimer *gShieldDotTimer;static BOOL gShieldDotBlack;static BOOL gShieldDotTinted;static void *gShieldDotSurface;
// How light is the picture behind the shield? 0 (black) to 1 (white), or -1 if it could not be read. The display is drawn into a small memory surface
// and four patches around the shield are averaged. Everything is looked up at run time, so a missing piece means "unknown" and never a crash.
static double MBXShieldDotBackdropLuma(CGRect box){
 typedef int (*RenderFn)(unsigned int,CFStringRef,void *,int,int);typedef void *(*CreateFn)(CFDictionaryRef);typedef int (*LockFn)(void *,uint32_t,uint32_t *);
 typedef void *(*BaseFn)(void *);typedef size_t (*BytesFn)(void *);
 static RenderFn render;static CreateFn create;static LockFn lock,unlock;static BaseFn base;static BytesFn rowBytes;static dispatch_once_t once;
 dispatch_once(&once,^{render=(RenderFn)dlsym(RTLD_DEFAULT,"CARenderServerRenderDisplay");create=(CreateFn)dlsym(RTLD_DEFAULT,"IOSurfaceCreate");lock=(LockFn)dlsym(RTLD_DEFAULT,"IOSurfaceLock");unlock=(LockFn)dlsym(RTLD_DEFAULT,"IOSurfaceUnlock");base=(BaseFn)dlsym(RTLD_DEFAULT,"IOSurfaceGetBaseAddress");rowBytes=(BytesFn)dlsym(RTLD_DEFAULT,"IOSurfaceGetBytesPerRow");});
 if(!render||!create||!lock||!unlock||!base||!rowBytes)return -1;
 CGSize px=UIScreen.mainScreen.nativeBounds.size;size_t w=(size_t)px.width,h=(size_t)px.height,bpr=((w*4+63)/64)*64;
 if(!gShieldDotSurface){
  NSDictionary *props=@{@"IOSurfaceWidth":@(w),@"IOSurfaceHeight":@(h),@"IOSurfaceBytesPerElement":@4,@"IOSurfaceBytesPerRow":@(bpr),@"IOSurfacePixelFormat":@(0x42475241),@"IOSurfaceAllocSize":@(bpr*h)};
  gShieldDotSurface=create((__bridge CFDictionaryRef)props);
 }
 if(!gShieldDotSurface)return -1;
 render(0,CFSTR("LCD"),gShieldDotSurface,0,0);
 if(lock(gShieldDotSurface,1,NULL)!=0)return -1;
 const uint8_t *bytes=(const uint8_t *)base(gShieldDotSurface);size_t stride=rowBytes(gShieldDotSurface);
 double total=0;int count=0;CGFloat scale=px.width/UIScreen.mainScreen.bounds.size.width;
 CGPoint corners[4]={{0,0},{box.size.width-6,0},{0,box.size.height-6},{box.size.width-6,box.size.height-6}};
 if(bytes)for(int i=0;i<4;i++){
  size_t x0=(size_t)((box.origin.x+corners[i].x)*scale),y0=(size_t)((box.origin.y+corners[i].y)*scale),span=(size_t)(6*scale);
  for(size_t y=y0;y<y0+span&&y<h;y+=3)for(size_t x=x0;x<x0+span&&x<w;x+=3){const uint8_t *q=bytes+y*stride+x*4;total+=(0.114*q[0]+0.587*q[1]+0.299*q[2])/255.0;count++;}
 }
 unlock(gShieldDotSurface,1,NULL);
 return count?total/count:-1;
}
// White on a dark picture, black on a light one, the way the status bar itself switches. A little hysteresis so it does not flicker on mid-tones.
// The indicator lives INSIDE the real status bar: a small shield image added next to every battery icon SpringBoard draws (the home screen bar, Control
// Center's copy, the blurred copies used in transitions). Because it is part of the same view tree it moves, resizes, fades, blurs and hides exactly with the
// status bar, with nothing to imitate. Tapping is handled by a small see-through window that is parked over whichever copy is currently visible.
@interface _UIBatteryView : UIView
@end
static const NSInteger kShieldDotTag=0x4D59;
static NSHashTable *gShieldDotBatteries;static NSHashTable *gShieldDotGlyphs;static BOOL gShieldDotActive;static CADisplayLink *gShieldDotLink;static NSString *gShieldDotLastState;
static const void *kShieldDotBatteryKey=&kShieldDotBatteryKey;
// The stock colour: the battery icon next to the shield is drawn by the status bar in exactly the colour of everything else in it, in the same frame it changes.
// Its own body/pin/fill colours carry that colour (with a different transparency), so the shield takes their RGB and is always opaque. Nil when unreadable.
static UIColor *MBXShieldDotStockColor(UIView *battery){
 for(NSString *name in @[@"bodyColor",@"pinColor",@"fillColor"]){
  id value=nil;@try{value=[battery respondsToSelector:NSSelectorFromString(name)]?[battery valueForKey:name]:nil;}@catch(__unused NSException *e){value=nil;}
  if(![value isKindOfClass:UIColor.class])continue;
  CGFloat r=0,g=0,b=0,a=0;
  if(![(UIColor *)value getRed:&r green:&g blue:&b alpha:&a]){CGFloat w=0;if(![(UIColor *)value getWhite:&w alpha:&a])continue;r=g=b=w;}
  if(a<0.05)continue;
  if(MAX(r,MAX(g,b))-MIN(r,MIN(g,b))>0.25)continue;   // green, yellow or red (charging, low power) is the battery's own state, not the bar's colour
  return [UIColor colorWithRed:r green:g blue:b alpha:1];
 }
 return nil;
}
static CGFloat MBXShieldDotChainAlpha(UIView *view){
 CGFloat a=1;
 for(UIView *v=view;v;v=v.superview){if(v.hidden)return 0;CALayer *l=v.layer.presentationLayer?:v.layer;a*=l.opacity;}
 return a;
}
static CGRect MBXShieldDotScreenRect(UIView *view){return [view convertRect:view.bounds toCoordinateSpace:UIScreen.mainScreen.coordinateSpace];}
static UIImageView *MBXShieldDotBestGlyph(CGFloat *alphaOut){
 UIImageView *best=nil;CGFloat top=0;
 for(UIImageView *g in gShieldDotGlyphs.allObjects){
  if(!g.window||!g.superview)continue;
  CGRect r=MBXShieldDotScreenRect(g);if(r.origin.y>100||r.origin.y<-20)continue;
  CGFloat a=MBXShieldDotChainAlpha(g);if(a>top){top=a;best=g;}
 }
 if(alphaOut)*alphaOut=top;return best;
}
static void MBXShieldDotPaint(UIImageView *glyph){
 UIView *battery=objc_getAssociatedObject(glyph,kShieldDotBatteryKey);UIColor *stock=battery?MBXShieldDotStockColor(battery):nil;
 CGFloat white=0,alpha=0;BOOL dark=stock&&[stock getWhite:&white alpha:&alpha]?white<0.5:gShieldDotBlack;
 if(stock){CGFloat r,g,b,a;if([stock getRed:&r green:&g blue:&b alpha:&a])dark=(0.299*r+0.587*g+0.114*b)<0.5;}
 UIColor *tint=stock?:(gShieldDotBlack?UIColor.blackColor:UIColor.whiteColor);
 glyph.layer.shadowColor=(dark?UIColor.whiteColor:UIColor.blackColor).CGColor;
 if(![glyph.tintColor isEqual:tint])glyph.tintColor=tint;
}
static void MBXShieldDotAdapt(void){
 if(!gShieldDotActive)return;
 UIImageView *glyph=MBXShieldDotBestGlyph(NULL);if(!glyph)return;
 CGRect box=MBXShieldDotScreenRect(glyph);box=CGRectInset(box,(box.size.width-34)/2,(box.size.height-34)/2);
 double luma=MBXShieldDotBackdropLuma(box);
 BOOL black=gShieldDotBlack;
 if(luma>=0){if(luma>0.62)black=YES;else if(luma<0.45)black=NO;}
 if(black==gShieldDotBlack&&gShieldDotTinted)return;
 
 gShieldDotBlack=black;gShieldDotTinted=YES;
 for(UIImageView *g in gShieldDotGlyphs.allObjects)MBXShieldDotPaint(g);
}
// Adds, positions or removes the shield beside one battery icon. Called when the icon is laid out and on every tick, so a status bar that rebuilds its views
// gets the shield back at once.
static void MBXShieldDotAttach(UIView *battery){
 UIView *parent=battery.superview;if(!parent)return;
 UIImageView *g=nil;for(UIView *sub in parent.subviews)if(sub.tag==kShieldDotTag&&[sub isKindOfClass:UIImageView.class]){g=(UIImageView *)sub;break;}
 CGRect r=battery.window?MBXShieldDotScreenRect(battery):CGRectZero;
 BOOL fit=battery.window&&r.size.width>=8&&r.size.width<=60&&r.origin.y<100&&r.origin.y>-20;
 if(!gShieldDotActive||!fit){if(g){[gShieldDotGlyphs removeObject:g];[g removeFromSuperview];}return;}
 if(!g){
  UIImage *mark=MBXCCGlyphImage(13);
  if(!mark)mark=[[UIImage systemImageNamed:@"checkmark.shield.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold]] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
  g=[[UIImageView alloc] initWithImage:mark];g.tag=kShieldDotTag;g.contentMode=UIViewContentModeCenter;g.userInteractionEnabled=NO;
  g.layer.shadowOpacity=0.35;g.layer.shadowRadius=1.5;g.layer.shadowOffset=CGSizeMake(0,0.5);
  g.alpha=0;objc_setAssociatedObject(g,kShieldDotBatteryKey,battery,OBJC_ASSOCIATION_ASSIGN);MBXShieldDotPaint(g);[parent addSubview:g];
  [UIView animateWithDuration:0.25 animations:^{g.alpha=0.95;}];
 }
 if(!gShieldDotGlyphs)gShieldDotGlyphs=[NSHashTable weakObjectsHashTable];
 [gShieldDotGlyphs addObject:g];
 CGFloat width=UIScreen.mainScreen.bounds.size.width,gapRight=width-CGRectGetMaxX(r),dx;
 if(gapRight>=16)dx=MIN(14.0,gapRight/2.0);   // right of the battery, centred in the gap
 else dx=-(3+7.0);                              // no room on the right (phones without a notch): just left of the battery
 g.bounds=CGRectMake(0,0,16,16);
 g.center=CGPointMake(CGRectGetMaxX(battery.frame)+dx,CGRectGetMidY(battery.frame));
 if(parent.clipsToBounds)parent.clipsToBounds=NO;
}
static void MBXShieldDotFollow(void){
 UIWindow *window=gShieldDotWindow;if(!window)return;
 for(UIView *b in gShieldDotBatteries.allObjects)MBXShieldDotAttach(b);
 for(UIImageView *each in gShieldDotGlyphs.allObjects)MBXShieldDotPaint(each);   // follows the status bar colour in the same frame
 CGFloat a=0;UIImageView *g=MBXShieldDotBestGlyph(&a);
 if(g&&a>0.5){
  CGRect r=MBXShieldDotScreenRect(g);
  gShieldDotButton.center=CGPointMake(CGRectGetMidX(r),CGRectGetMidY(r));window.hidden=NO;
 }else window.hidden=YES;
}
static void MBXShieldDotHide(void){
 if(!gShieldDotActive&&!gShieldDotWindow)return;
 gShieldDotActive=NO;gShieldDotTinted=NO;[gShieldDotTimer invalidate];gShieldDotTimer=nil;[gShieldDotLink invalidate];gShieldDotLink=nil;gShieldDotLastState=nil;
 for(UIView *b in gShieldDotBatteries.allObjects)MBXShieldDotAttach(b);
 for(UIImageView *g in gShieldDotGlyphs.allObjects)[g removeFromSuperview];
 UIWindow *window=gShieldDotWindow;gShieldDotWindow=nil;gShieldDotButton=nil;window.hidden=YES;
 if(gShieldDotSurface){CFRelease(gShieldDotSurface);gShieldDotSurface=NULL;}
}
static void MBXShieldDotShow(void){
 if(gShieldDotActive)return;
 UIWindowScene *scene=nil,*any=nil;
 for(UIScene *c in UIApplication.sharedApplication.connectedScenes){if(![c isKindOfClass:UIWindowScene.class])continue;any=any?:(UIWindowScene *)c;if(c.activationState==UISceneActivationStateForegroundActive){scene=(UIWindowScene *)c;break;}}
 scene=scene?:any;
 UIWindow *window=scene?[[MBXShieldTapWindow alloc] initWithWindowScene:scene]:[[MBXShieldTapWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
 if(!window)return;
 // Only the tap target. A full-screen see-through window (the same shape as the call banner's window, whose buttons are known to take touches) that catches a
 // touch ONLY on a 44 point real button parked over the visible shield; everything else passes straight through. It draws nothing.
 window.frame=UIScreen.mainScreen.bounds;window.windowLevel=UIWindowLevelAlert+3;window.backgroundColor=UIColor.clearColor;
 UIViewController *root=[UIViewController new];root.view.backgroundColor=UIColor.clearColor;window.rootViewController=root;
 UIButton *dot=[UIButton buttonWithType:UIButtonTypeCustom];dot.frame=CGRectMake(0,0,56,56);dot.backgroundColor=UIColor.clearColor;
 [dot addTarget:MBXShieldDotTarget.shared action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
 dot.accessibilityLabel=@"MYbloXX\u00ae One. blocked something. Tap to see.";dot.isAccessibilityElement=YES;
 [root.view addSubview:dot];gShieldDotButton=dot;
 window.hidden=YES;gShieldDotWindow=window;gShieldDotActive=YES;gShieldDotTinted=NO;gShieldDotLastState=nil;
 if(!gShieldDotGlyphs)gShieldDotGlyphs=[NSHashTable weakObjectsHashTable];
 for(UIView *b in gShieldDotBatteries.allObjects)MBXShieldDotAttach(b);
 gShieldDotLink=[CADisplayLink displayLinkWithTarget:MBXShieldDotTarget.shared selector:@selector(frame)];gShieldDotLink.preferredFramesPerSecond=30;[gShieldDotLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
 gShieldDotTimer=[NSTimer scheduledTimerWithTimeInterval:1.5 repeats:YES block:^(NSTimer *timer){(void)timer;MBXShieldDotAdapt();}];
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{MBXShieldDotAdapt();});
}
@implementation MBXShieldDotTarget
- (void)frame{MBXShieldDotFollow();}
+ (instancetype)shared{static MBXShieldDotTarget *t;static dispatch_once_t once;dispatch_once(&once,^{t=[MBXShieldDotTarget new];});return t;}
- (void)tapped{
 // Shows what was stopped. Opening it counts as seeing it, so the shield goes away; Open Shield goes on into Settings, Clear empties both lists.
 MBXShieldAlertAcknowledge(MBXShieldBlockLogFile());
 MBXShieldDotHide();
 [[MBXShieldPopout shared] showWithLog:MBXShieldBlockLogFile() open:^{
  [@"1" writeToFile:welcomeFile(@"OpenShield") atomically:YES encoding:NSUTF8StringEncoding error:NULL];
  welcomeOpen(welcomeSettingsURL());
 } changed:^{MBXShieldAlertAcknowledge(MBXShieldBlockLogFile());}];
}
@end
static void MBXShieldAlertPollTick(void){
 if(gUninstallingNow)return;   // MYbloXX® One. is being removed: write nothing more
 if(!deviceUnlocked()){MBXShieldDotHide();return;}
 NSString *log=MBXShieldBlockLogFile();
 NSUInteger count=MBXShieldAlertUnseen(NO,log,MBXShieldMessageFirewallFile())+MBXShieldAlertUnseen(YES,log,MBXShieldCallFirewallFile());
 if(count)MBXShieldDotShow();else MBXShieldDotHide();
}
// The link type of the attempt being judged, for the history entry: nil = not seen, @"" = an app-open request with no link, else the scheme.
static NSString *gEventScheme;static BOOL gEventSchemeKnown;
static void recordActivity(NSString *type,NSString *source,NSString *target,NSString *reason){MBXShieldRecordActivityScheme(MBXShieldActivityFile(),type,source,target,reason,gEventScheme,gEventSchemeKnown);}
// Scoped permission, never combined: the App Store permission is per source app; an app-to-app permission is per
// source AND destination. A grant is made only here, from SpringBoard's own UI, never from a web page. The lock
// state is checked again when the prompt is about to be shown and again when a choice is made: nothing is shown
// or granted on a locked device.
// Re-opens the link the person just allowed. The declined transition cannot be resumed, so the same URL is opened again through LaunchServices
// while the source app is still in front. That attempt is judged like any other: it is let through only by the permission that was just saved
// (same source, destination and scheme), and a request whose sender cannot be identified is not touched at all. There is no separate
// time-window allowance: nothing but the saved permission can let a later request through. The URL exists only in memory, only for this one
// pending attempt, and is never written or logged.
static void reopenAllowedURL(NSURL *url,NSString *type,NSString *source,NSString *target){
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  id workspace=nil;Class cls=NSClassFromString(@"LSApplicationWorkspace");SEL dflt=NSSelectorFromString(@"defaultWorkspace");
  if([cls respondsToSelector:dflt])workspace=((id(*)(id,SEL))objc_msgSend)(cls,dflt);
  SEL sensitive=NSSelectorFromString(@"openSensitiveURL:withOptions:"),plain=NSSelectorFromString(@"openURL:withOptions:");
  BOOL ok=NO;
  if([workspace respondsToSelector:sensitive])ok=((BOOL(*)(id,SEL,id,id))objc_msgSend)(workspace,sensitive,url,nil);
  else if([workspace respondsToSelector:plain])ok=((BOOL(*)(id,SEL,id,id))objc_msgSend)(workspace,plain,url,nil);
  if(!ok){ // LaunchServices refused: the system application object is the second route
   UIApplication *app=UIApplication.sharedApplication;if([app respondsToSelector:@selector(openURL:options:completionHandler:)]){[app openURL:url options:@{} completionHandler:nil];ok=YES;}
  }
  recordActivity(type,source,target,ok?@"allowed-reopened":@"allowed-reopen-failed");
 });
}
// ---- who asked, and is it really a link ------------------------------------------------------------------------------------------
// Only a sender MYbloXX® One. can name with confidence is ever asked about (see Shared/MBXRedirectPolicy.h). A previous-scene guess, a daemon, SpringBoard,
// Spotlight, Settings, calls and the lock screen are left alone, and so is any request that cannot be matched. A cached answer is kept for a minute.
static BOOL isInstalledApp(NSString *bundle){
 if(![bundle isKindOfClass:NSString.class]||!bundle.length)return NO;
 static NSMutableDictionary *cache;if(!cache)cache=[NSMutableDictionary dictionary];
 NSArray *hit=cache[bundle];double now=NSDate.timeIntervalSinceReferenceDate;
 if(hit&&now-[hit[1] doubleValue]<60)return [hit[0] boolValue];
 Class proxy=NSClassFromString(@"LSApplicationProxy");id found=[proxy respondsToSelector:@selector(applicationProxyForIdentifier:)]?[(Class)proxy applicationProxyForIdentifier:bundle]:nil;
 NSString *type=[found respondsToSelector:@selector(applicationType)]?[(MBXLSProxy *)found applicationType]:nil;
 BOOL app=[type isEqual:@"User"]||[type isEqual:@"System"];
 if(cache.count>200)[cache removeAllObjects];cache[bundle]=@[@(app),@(now)];return app;
}
static NSString *frontApp(void){
 id application=UIApplication.sharedApplication;SEL front=NSSelectorFromString(@"_accessibilityFrontMostApplication");
 id app=[application respondsToSelector:front]?((id(*)(id,SEL))objc_msgSend)(application,front):nil;
 NSString *name=[app respondsToSelector:@selector(bundleIdentifier)]?[(MBXShieldApplication *)app bundleIdentifier]:nil;
 return [name isKindOfClass:NSString.class]&&name.length?name:nil;
}
// The options of an open request: does it carry a link or a user activity, and does it name the app that sent it? Only keys are matched by
// meaning and only strings that are valid bundle identifiers count; the values are never logged.
static BOOL optionsCarryLink(id value,int depth){
 if(depth>2||![value isKindOfClass:NSDictionary.class])return NO;
 for(id key in value){NSString *k=[key isKindOfClass:NSString.class]?[key lowercaseString]:@"";
  if([k containsString:@"url"]||[k containsString:@"useractivity"]||[k containsString:@"userinfoactivity"])return YES;
  if(optionsCarryLink(value[key],depth+1))return YES;}
 return NO;
}
static NSString *optionsNamedSource(id value,int depth){
 if(depth>2||![value isKindOfClass:NSDictionary.class])return nil;
 for(id key in value){NSString *k=[key isKindOfClass:NSString.class]?[key lowercaseString]:@"";id v=value[key];
  if([k containsString:@"source"]&&[v isKindOfClass:NSString.class]&&MBXShieldBundleValid(v))return v;
  NSString *inner=optionsNamedSource(v,depth+1);if(inner.length)return inner;}
 return nil;
}
// Entry hold-back (SBMainWorkspace _handleOpenApplicationRequest:...). The sender is the requesting process when that is an installed app;
// for a request LaunchServices (lsd) sends on an app's behalf it is the app the request itself names, if that app is also the one in front;
// the app in front alone, with an explicit link payload, is accepted for the App Store only. Anything else has no usable sender.
static NSString *entrySource(id origin,NSDictionary *options,MBXSourceTrust *trust){
 *trust=MBXSourceNone;
 NSString *bundle=[origin respondsToSelector:@selector(bundleIdentifier)]?[(MBXShieldProcess *)origin bundleIdentifier]:nil;
 if(bundle.length){if(MBXRedirectSystemSurface(bundle)||!isInstalledApp(bundle))return nil;*trust=MBXSourceProcess;return bundle;}
 NSString *name=[origin respondsToSelector:@selector(name)]?[(MBXShieldProcess *)origin name]:nil;
 if(![name isEqual:@"lsd"])return nil; // SpringBoard itself or another daemon: a direct launch is never touched
 NSString *front=frontApp();if(!front.length||MBXRedirectSystemSurface(front)||!isInstalledApp(front))return nil;
 NSString *named=optionsNamedSource(options,0);
 if(named.length&&[named isEqual:front]){*trust=MBXSourceBroker;return front;}
 if(optionsCarryLink(options,0)||MBXRedirectAskOtherApps(redirectSettings)){*trust=MBXSourceFront;return front;} // Advanced: the app in front is the sender even with no link attached
 return nil;
}
static NSString *attemptKey(NSString *type,NSString *source,NSString *target){return [NSString stringWithFormat:@"%@|%@|%@",type,source,target?:@""];}
static NSMutableDictionary *outcomeAt;      // attempt key -> when its outcome was recorded, so a repeated refused open is not recorded twice
static void noteOutcome(NSString *key){if(!outcomeAt)outcomeAt=[NSMutableDictionary dictionary];outcomeAt[key]=@(NSDate.timeIntervalSinceReferenceDate);if(outcomeAt.count>64)[outcomeAt removeAllObjects];}
static BOOL recentOutcome(NSString *key){double at=[outcomeAt[key] doubleValue];return at>0&&NSDate.timeIntervalSinceReferenceDate-at<8;}
static void recordOutcome(NSString *type,NSString *source,NSString *target,NSString *reason){noteOutcome(attemptKey(type,source,target));recordActivity(type,source,target,reason);}
// `held` is the original open request when it was held back at its entry (see the MBXEntry group): it is released exactly once, whatever the
// outcome (allowed, not allowed, dismissed, locked, no prompt, or the time limit), so the requesting app is never left waiting.
// Every prompt ends in exactly one recorded outcome: Block This Time, closed without an answer, Allow saved (and what was done with it), or a failed save.
static void presentPrompt(UIWindow *window,MBXRedirectKind kind,NSString *source,NSString *dest,NSString *scheme,NSURL *resumeURL,NSString *actionKinds,dispatch_block_t held){
 (void)actionKinds;
 gEventScheme=scheme;gEventSchemeKnown=YES; // every outcome recorded for this prompt carries its link type
 NSString *attempt=NSUUID.UUID.UUIDString; // this prompt is for one pending attempt; a one-time permission made here is stored as a retry approval (matched by source, destination and scheme) and keeps this id only as a label
 BOOL store=kind==MBXRedirectAppStore;NSString *type=store?@"appstore":@"appredirect",*target=store?nil:dest;
 promptWindow=window;promptKey=attemptKey(type,source,target); // held from now on, so a second attempt sees "already visible"
 if(!MBXPendingBegin(MBXPendingStore(),attempt,source,dest,scheme,NSDate.timeIntervalSinceReferenceDate)){closePrompt();if(held)held();return;}
 // Nobody answering is never "yes": the request waits for as long as the question is on screen, and is dropped (never passed on) if it is closed without an Allow.
 dispatch_async(dispatch_get_main_queue(),^{
  if(promptWindow!=window){if(held)held();return;}
  if(!deviceUnlocked()){closePrompt();MBXPendingCancel(MBXPendingStore(),attempt);recordActivity(type,source,target,@"dismissed");return;} // locked meanwhile: nothing was allowed, so the held request is dropped // locked meanwhile: no prompt, nothing declined here
  NSString *from=appName(source),*to=store?@"the App Store":appName(dest);
  window.hidden=NO;
  NSString *perms=MBXShieldPermissionsFile();
  __block BOOL recorded=NO; // one outcome per prompt
  MBXShieldSheet *sheet=[MBXShieldSheet new];sheet.heading=MBXShieldTitle(type);
  sheet.message=[NSString stringWithFormat:@"%@ tried to open %@.",from,to];
  sheet.facts=@[@[@"From",from],@[@"Opening",store?@"App Store":to]];
  NSMutableArray *actions=[NSMutableArray array];
  for(NSArray *entry in @[@[@"Allow Once",@"once"],@[@"Allow for 15 minutes",@"temp"],@[@"Always Allow",@"always"]]){
   NSString *mode=entry[1];__block NSDictionary *grant=nil;__block BOOL attempted=NO;__block MBXPendingOutcome pendingOutcome=MBXPendingNone;
   MBXShieldAction *a=[MBXShieldAction title:entry[0] detail:nil style:MBXShieldActionSecondary handler:^{
    if(attempted)return; // a repeated tap never writes twice
    attempted=YES;
    grant=deviceUnlocked()&&MBXPendingIsPending(MBXPendingStore(),attempt,NSDate.timeIntervalSinceReferenceDate)?MBXShieldAddGrantFor(perms,type,source,target,mode,scheme,attempt):nil; // lock state and the pending attempt re-checked at action time
    // The declined transition has no continuation; the link is opened again instead (reopenAllowedURL), run at most once and only after a saved permission.
    dispatch_block_t resume=nil;if(held)resume=held;else if(resumeURL)resume=^{reopenAllowedURL(resumeURL,type,source,target);};
    pendingOutcome=MBXPendingFinish(MBXPendingStore(),attempt,grant!=nil,NSDate.timeIntervalSinceReferenceDate,resume);
    if(held&&grant)held(); // allowed: the very same request goes on (once). Not allowed: it is dropped, never passed on
    if(grant){
     recorded=YES;
     if(held&&pendingOutcome==MBXPendingResumed)recordOutcome(type,source,target,@"allowed-released");
     else if(!held&&resumeURL&&pendingOutcome==MBXPendingResumed)noteOutcome(attemptKey(type,source,target)); // reopenAllowedURL records what happened to the link
     else recordOutcome(type,source,target,[@"permission-saved-" stringByAppendingString:mode]); // the person taps the link again
    }else if(deviceUnlocked()){
     // Failure keeps the previous permissions (the writer replaces the file only after a complete write) and records the real reason.
     recorded=YES;recordOutcome(type,source,target,MBXShieldSaveFailureReason());
    }
   }];
   a.result=^NSDictionary *{
    NSString *shown=(!grant&&!deviceUnlocked())?@"The device was locked. Nothing was allowed.":MBXPendingMessage(pendingOutcome,from,to,MBXShieldDurationText(mode));
    return @{@"ok":@(grant!=nil),@"title":grant?(pendingOutcome==MBXPendingResumed?@"Allowed":@"Saved"):@"Not allowed",@"message":shown};
   };
   [actions addObject:a];
  }
  ((MBXShieldAction *)actions.firstObject).style=MBXShieldActionPrimary;
  { // Always Block: saves a standing block for this route, the same way Always Allow saves a permission.
   __block NSDictionary *blockGrant=nil;__block BOOL blockTried=NO;
   MBXShieldAction *blockAlways=[MBXShieldAction title:@"Always Block" detail:nil style:MBXShieldActionDestructive handler:^{
    if(blockTried)return;blockTried=YES;
    blockGrant=deviceUnlocked()?MBXShieldAddGrantFor(perms,type,source,target,@"block",scheme,attempt):nil;
    MBXPendingFinish(MBXPendingStore(),attempt,NO,NSDate.timeIntervalSinceReferenceDate,nil);
    // The held request is dropped here, so it can never open the App Store or the other app; later attempts are stopped before they are even asked about.
    recorded=YES;recordOutcome(type,source,target,blockGrant?@"blocked-always":@"save-failed");
   }];
   blockAlways.result=^NSDictionary *{return blockGrant?@{@"ok":@YES,@"title":@"Blocked for good",@"message":store?[NSString stringWithFormat:@"%@ can no longer open the App Store. Change this under Saved Permissions.",from]:[NSString stringWithFormat:@"%@ can no longer open %@. Change this under Saved Permissions.",from,to]}:@{@"ok":@NO,@"title":@"Not saved",@"message":@"The block could not be saved. This time it was still stopped."};};
   [actions addObject:blockAlways];
  }
  sheet.actions=actions;sheet.dismissOnBackdrop=YES; // tapping outside closes it: nothing is allowed this time
  sheet.onGone=^{MBXPendingCancel(MBXPendingStore(),attempt);if(!recorded){recorded=YES;recordOutcome(type,source,target,@"dismissed");}closePrompt();}; // dismissed, cancelled or locked: the attempt ends and nothing is allowed
  if(![MBXShieldSheet present:sheet from:window.rootViewController completion:^(BOOL shown){
   // A prompt that did not actually appear must not leave the window claiming the slot.
   if(!shown){recorded=YES;if(held)held();closePrompt();recordActivity(type,source,target,@"prompt-unavailable");}
  }]){recorded=YES;if(held)held();closePrompt();recordActivity(type,source,target,@"prompt-unavailable");}
 });
}
// Entry hold-back for the App Store and, when switched on, for other apps. A device capture showed the original request arriving at
// -[SBMainWorkspace _handleOpenApplicationRequest:options:activationSettings:origin:withResult:] (bundle id, options dictionary, activation settings, the
// requesting process, the result block) before its transition exists, and that the App Store open carries a user activity, not a link, so it can
// never be re-opened by URL. Here the call is held back instead: MYbloXX® One. asks first, and on Allow the very same call is passed on unchanged, so the
// first tap opens the App Store. Not allowed, dismissed or unanswered: the same call is passed on and the transition check judges it as before.
// Everything MYbloXX® One. cannot name with confidence, and every case where no prompt can be shown, is passed on untouched.
// The result block is never called or inspected here.
static MBXRedirectKind entryKind(NSString *dest,NSString *source,MBXSourceTrust trust,NSDictionary *options){
 if(!dest.length||!source.length||![options isKindOfClass:NSDictionary.class])return MBXRedirectNone;
 return MBXRedirectDecide(redirectSettings,source,trust,dest,YES,^BOOL(NSString *b){return isInstalledApp(b);});
}
static BOOL entryWantsHold(MBXRedirectKind kind,NSString *dest,NSString *source){
 if(kind==MBXRedirectNone||!NSThread.isMainThread||promptWindow||!deviceUnlocked())return NO;
 if(MBXRedirectPromptPlan(deviceUnlocked(),YES,NO,^BOOL{return YES;})==MBXPromptLeaveAlone)return NO;
 BOOL store=kind==MBXRedirectAppStore;
 if(MBXShieldAllowsScheme(MBXShieldPermissionsFile(),store?@"appstore":@"appredirect",source,store?nil:dest,nil,NO))return NO; // already allowed: untouched
 if([MBXShieldDecideScheme(MBXShieldPermissionsFile(),store?@"appstore":@"appredirect",source,store?nil:dest,nil,NO)[@"verdict"] isEqual:@"block"])return NO; // always blocked: nothing to ask, the transition check below stops it
 return YES;
}
%hook _UIBatteryView
- (void)didMoveToWindow{%orig;if(!gShieldDotBatteries)gShieldDotBatteries=[NSHashTable weakObjectsHashTable];[gShieldDotBatteries addObject:self];MBXShieldDotAttach(self);}
- (void)layoutSubviews{%orig;if(!gShieldDotBatteries)gShieldDotBatteries=[NSHashTable weakObjectsHashTable];[gShieldDotBatteries addObject:self];if(gShieldDotActive)MBXShieldDotAttach(self);}
%end
%group MBXEntry
%hook SBMainWorkspace
- (void)_handleOpenApplicationRequest:(NSString *)bundle options:(NSDictionary *)options activationSettings:(id)activation origin:(id)origin withResult:(id)result{
 NSString *dest=[bundle isKindOfClass:NSString.class]?bundle:nil;
 MBXSourceTrust trust=MBXSourceNone;NSString *source=entrySource(origin,options,&trust);
 MBXRedirectKind kind=entryKind(dest,source,trust,options);
 if(kind!=MBXRedirectNone&&NSThread.isMainThread&&deviceUnlocked()&&![MBXShieldAllowsScheme(MBXShieldPermissionsFile(),kind==MBXRedirectAppStore?@"appstore":@"appredirect",source,kind==MBXRedirectAppStore?nil:dest,nil,NO) length]
  &&[MBXShieldDecideScheme(MBXShieldPermissionsFile(),kind==MBXRedirectAppStore?@"appstore":@"appredirect",source,kind==MBXRedirectAppStore?nil:dest,nil,NO)[@"verdict"] isEqual:@"block"]){
  // Always Block: stopped right here, before anything opens, without asking again. The request is dropped, not passed on.
  NSString *bt=kind==MBXRedirectAppStore?@"appstore":@"appredirect",*btarget=kind==MBXRedirectAppStore?nil:dest;
  if(kind==MBXRedirectAppStore&&source.length){gDroppedSource=source;gDroppedAt=NSDate.timeIntervalSinceReferenceDate;}
  static NSMutableDictionary *blockSeen;if(!blockSeen)blockSeen=[NSMutableDictionary dictionary];
  if(MBXShieldShouldNotify(blockSeen,attemptKey(bt,source,btarget),NSDate.timeIntervalSinceReferenceDate,3)){gEventScheme=nil;gEventSchemeKnown=YES;recordActivity(bt,source,btarget,@"blocked-always");}
  return;
 }
 if(!entryWantsHold(kind,dest,source)){%orig;return;}
 UIWindow *window=makePromptWindow();if(!window){%orig;recordActivity(kind==MBXRedirectAppStore?@"appstore":@"appredirect",source,kind==MBXRedirectAppStore?nil:dest,@"prompt-unavailable");return;}
 BOOL store=kind==MBXRedirectAppStore;
 NSString *type=store?@"appstore":@"appredirect",*target=store?nil:dest;
 gEventScheme=nil;gEventSchemeKnown=YES; // an app-open request has no link
 id heldResult=[result copy]; // a block that outlives this call must be on the heap; it is only held and handed back, never called here
 __block BOOL released=NO;
 dispatch_block_t original=^{
  if(released)return;released=YES;
  // Not allowed: iOS follows a refused open with a second request for the same app a few milliseconds later. It must not raise a second prompt,
  // so the prompt gap for this source is started now, exactly as it is when the transition check declines.
  if(!MBXShieldAllowsScheme(MBXShieldPermissionsFile(),type,source,target,nil,NO)){if(!promptLast)promptLast=[NSMutableDictionary dictionary];MBXShieldShouldNotify(promptLast,attemptKey(type,source,target),NSDate.timeIntervalSinceReferenceDate,8);}
  %orig(bundle,options,activation,origin,heldResult);}; // the same call, once
 presentPrompt(window,kind,source,dest,nil,nil,@"entry-held",original);
}
%end
%end
%hook SBMainWorkspace
- (BOOL)_canExecuteTransitionRequest:(id)requestObject forExecution:(BOOL)execute{
 if(![requestObject isKindOfClass:%c(SBMainWorkspaceTransitionRequest)])return %orig;
 MBXShieldTransition *request=requestObject;NSString *label=request.eventLabel;
 if([label containsString:@"ActivateFromBreadcrumb"])return %orig;
 MBXShieldEntity *from=request.fromApplicationSceneEntities.anyObject,*to=request.toApplicationSceneEntities.anyObject;
 BOOL storeDest=MBXRedirectIsAppStore(to.application.bundleIdentifier);
 // Second route to the App Store: when the first request was dropped, the App Store can still be started by a transition that has no label and no link
 // action (seen on a device). It is stopped here, but only for an app the person chose Always Block for, and only a transition with no label of its own:
 // anything the person does (switcher, home screen, breadcrumb) always has one.
 if(storeDest&&label.length==0&&NSThread.isMainThread&&deviceUnlocked()&&MBXRedirectAskAppStore(redirectSettings)){
  NSString *left=from.application.bundleIdentifier;
  // The leaving app is often missing on this route (seen on a device), so fall back to the app just dropped at the door.
  if((!left.length||MBXRedirectSystemSurface(left)||!isInstalledApp(left))&&gDroppedSource.length&&NSDate.timeIntervalSinceReferenceDate-gDroppedAt<20)left=gDroppedSource;
  if(left.length&&!MBXRedirectSystemSurface(left)&&isInstalledApp(left)&&[MBXShieldDecideScheme(MBXShieldPermissionsFile(),@"appstore",left,nil,nil,NO)[@"verdict"] isEqual:@"block"]){
   [request declineWithReason:@"MYbloXX® One. Shield"];
   static NSMutableDictionary *routeSeen;if(!routeSeen)routeSeen=[NSMutableDictionary dictionary];
   if(MBXShieldShouldNotify(routeSeen,attemptKey(@"appstore",left,nil),NSDate.timeIntervalSinceReferenceDate,3)){gEventScheme=nil;gEventSchemeKnown=YES;recordActivity(@"appstore",left,nil,@"blocked-always");}
   return NO;
  }
 }
 id action=from.actions.anyObject;if(action&&![action isKindOfClass:%c(UIOpenURLAction)]){return %orig;}
 // The link to open again, and positive evidence this is an app opening something: an open-URL action on either scene, or an explicit open request from a requester.
 // A transition with neither (a screen change, a switcher move, a notification tap) is not a link.
 NSURL *resumeURL=nil;NSString *scheme=nil;NSMutableArray *seenKinds=[NSMutableArray array];BOOL openAction=NO;
 for(MBXShieldEntity *entity in @[from?:(id)NSNull.null,to?:(id)NSNull.null]){
  if(![(id)entity respondsToSelector:@selector(actions)])continue;
  for(id candidate in entity.actions){
   [seenKinds addObject:NSStringFromClass([candidate class])];
   if(![candidate isKindOfClass:%c(UIOpenURLAction)])continue;openAction=YES;
   if(resumeURL)continue;
   id u=((id(*)(id,SEL))objc_msgSend)(candidate,NSSelectorFromString(@"url"));if([u isKindOfClass:NSURL.class]){resumeURL=u;scheme=MBXShieldNormalScheme([(NSURL *)u scheme]);} // the permission scheme and the link come from the same action
  }
 }
 BOOL requested=[label containsString:@"OpenApplication"]&&[label containsString:@"ForRequester"];
 if(!requested&&!openAction){return %orig;}
 // Who sent it: the requesting process when it is an installed app. A request LaunchServices sends has no app of its own; the app being left is then
 // used for the App Store only, and only with an open-URL action. A previous-scene guess is never used.
 NSString *source=nil;MBXSourceTrust trust=MBXSourceNone;
 NSString *originBundle=request.originatingProcess.bundleIdentifier;
 if(originBundle.length){if(!MBXRedirectSystemSurface(originBundle)&&isInstalledApp(originBundle)){source=originBundle;trust=MBXSourceProcess;}}
 else if([request.originatingProcess.name isEqual:@"lsd"]&&(openAction||MBXRedirectAskOtherApps(redirectSettings))){NSString *left=from.application.bundleIdentifier;if(left.length&&!MBXRedirectSystemSurface(left)&&isInstalledApp(left)){source=left;trust=MBXSourceFront;}}
 NSString *destination=to.application.bundleIdentifier;
 MBXRedirectKind kind=MBXRedirectDecide(redirectSettings,source,trust,destination,YES,^BOOL(NSString *b){return isInstalledApp(b);});
 
 if(kind==MBXRedirectNone||MBXRedirectPromptPlan(deviceUnlocked(),YES,NO,^BOOL{return YES;})==MBXPromptLeaveAlone)return %orig; // not ours, or the device is locked / its state unknown: never interfere
 NSString *type=kind==MBXRedirectAppStore?@"appstore":@"appredirect",*target=kind==MBXRedirectAppStore?nil:destination;
 gEventScheme=scheme;gEventSchemeKnown=YES; // the first history entry for this attempt (blocked, suppressed, unavailable) records the link type
 // A one-time grant is consumed only by the transition that actually executes, not by the preliminary "can it run" check.
 if(MBXShieldAllowsScheme(MBXShieldPermissionsFile(),type,source,target,scheme,execute))return %orig;
 if([MBXShieldDecideScheme(MBXShieldPermissionsFile(),type,source,target,scheme,NO)[@"verdict"] isEqual:@"block"]){ // Always Block: stopped without asking
  [request declineWithReason:@"MYbloXX® One. Shield"];
  static NSMutableDictionary *alwaysSeen;if(!alwaysSeen)alwaysSeen=[NSMutableDictionary dictionary];
  if(MBXShieldShouldNotify(alwaysSeen,attemptKey(type,source,target),NSDate.timeIntervalSinceReferenceDate,3))recordActivity(type,source,target,@"blocked-always");
  return NO;
 }
 // Decide whether the person can be asked BEFORE declining. SpringBoard evaluates a transition on its main thread; anything else cannot present UI.
 // If no question can be shown, the request is NOT declined: it goes ahead and that is recorded.
 UIWindow *window=nil;
 static NSMutableDictionary *seen;if(!seen)seen=[NSMutableDictionary dictionary];if(!promptLast)promptLast=[NSMutableDictionary dictionary];
 NSString *key=attemptKey(type,source,target);
 // The same attempt is evaluated more than once (can it run, then run): it is counted and announced once.
 BOOL firstSight=MBXShieldShouldNotify(seen,key,NSDate.timeIntervalSinceReferenceDate,1.5);
 if(NSThread.isMainThread&&!promptWindow)window=makePromptWindow();
 MBXPromptPlan plan=MBXRedirectPlanFor(YES,window!=nil,promptWindow?promptKey:nil,key,^BOOL{return MBXShieldShouldNotify(promptLast,key,NSDate.timeIntervalSinceReferenceDate,8);});
 if(plan==MBXPromptShow&&!window)plan=MBXPromptUnavailable;
 if(plan==MBXPromptUnavailable){if(firstSight)recordActivity(type,source,target,@"prompt-unavailable");return %orig;}
 [request declineWithReason:@"MYbloXX® One. Shield"];
 if(plan==MBXPromptSuppressed){if(firstSight&&!recentOutcome(key))recordActivity(type,source,target,@"prompt-suppressed");return NO;}
 presentPrompt(window,kind,source,destination,scheme,resumeURL,[seenKinds componentsJoinedByString:@","],nil);
 return NO;
}
%end
%ctor{if([NSBundle.mainBundle.bundleIdentifier isEqual:@"com.apple.springboard"]){readRedirectSettings();welcomeObserveReplay();setupObserve();uninstallObserveLaunch();welcomeStart(^(BOOL *ready){*ready=deviceUnlocked()&&!promptWindow;});{Method entry=class_getInstanceMethod(NSClassFromString(@"SBMainWorkspace"),NSSelectorFromString(@"_handleOpenApplicationRequest:options:activationSettings:origin:withResult:"));const char *enc=entry?method_getTypeEncoding(entry):NULL;if(enc&&strcmp(enc,"v56@0:8@16@24@32@40@?48")==0){%init(MBXEntry);}} CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),NULL,changed,CFSTR("one.myxxdev.mybloxx.safariguard.changed"),NULL,CFNotificationSuspensionBehaviorCoalesce);
 // "Notify Me": checked every few seconds, not pushed -- the two sandboxed hooks already proved they cannot reliably signal SpringBoard directly
 // (Shared/MBXBlockLog.h), so this polls the same log Settings reads instead of adding a new, unproven channel out of them.
gShieldAlertTimer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_get_main_queue());
 if(gShieldAlertTimer){
  dispatch_source_set_timer(gShieldAlertTimer,dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC),3*NSEC_PER_SEC,1*NSEC_PER_SEC);
  dispatch_source_set_event_handler(gShieldAlertTimer,^{@try{MBXShieldAlertPollTick();}@catch(NSException *e){(void)e;}});
  dispatch_resume(gShieldAlertTimer);
 }
%init;}}
