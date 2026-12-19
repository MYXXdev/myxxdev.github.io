#pragma once
// SpringBoard: while an ordinary phone call is ringing, a "Block" control sits with Apple's own: unlocked, a black tab under the banner; locked, between Remind Me and Message.
// Choosing an action saves the number to MYXX Shield and applies it to the ringing call. Private and already listed numbers get no button.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <notify.h>
#import "../../Shared/MBXConnectivity.h"
#import "../../Shared/MBXPrivateCalls.h"
#import "../../Shared/MBXPCContacts.h"
#import "../../Shared/MBXNumberMove.h"
#define MBX_SHEET_CLASS MBXCallSheet
#import "../../Shared/MBXShieldSheet.h"
#import "../../Shared/MBXCCGlyph.h"

// The MYbloXX One mark (the shield with the 1) as a white template.
static UIImage *MBXPillGlyph(CGFloat height){
 UIImage *mark=MBXCCGlyphImage(height);
 return mark?[mark imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]:nil;
}
static id MBXPillGet(id object,NSString *name){SEL s=NSSelectorFromString(name);return [object respondsToSelector:s]?((id(*)(id,SEL))objc_msgSend)(object,s):nil;}
static BOOL MBXPillBool(id object,NSString *name){SEL s=NSSelectorFromString(name);return [object respondsToSelector:s]&&((BOOL(*)(id,SEL))objc_msgSend)(object,s);}
static void MBXPillDo(id object,NSString *name){SEL s=NSSelectorFromString(name);if([object respondsToSelector:s])((void(*)(id,SEL))objc_msgSend)(object,s);}
static void MBXPillCallDo(id center,NSString *name,id call){SEL s=NSSelectorFromString(name);if([center respondsToSelector:s])((void(*)(id,SEL,id))objc_msgSend)(center,s,call);}
static BOOL MBXPillLocked(void){
 id manager=MBXPillGet((id)NSClassFromString(@"SBLockScreenManager"),@"sharedInstance");
 return MBXPillBool(manager,@"isUILocked");
}
static int MBXPillStatus(id call){SEL s=NSSelectorFromString(@"status");return [call respondsToSelector:s]?((int(*)(id,SEL))objc_msgSend)(call,s):-1;}   // 4 = ringing

@interface MBXPillWindow : UIWindow @end
@implementation MBXPillWindow
- (BOOL)_shouldCreateContextAsSecure{return YES;}   // so it also draws over the lock screen
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event{
 UIView *hit=[super hitTest:point withEvent:event];
 return (hit==self||hit==self.rootViewController.view)?nil:hit;
}
@end

@interface MBXCallPill : NSObject
@property(nonatomic,strong) MBXPillWindow *window;
@property(nonatomic,strong) id center,call;
@property(nonatomic,copy) NSString *key,*label;
@property(nonatomic) BOOL choosing;
@end
@implementation MBXCallPill
+ (instancetype)shared{static MBXCallPill *one;static dispatch_once_t t;dispatch_once(&t,^{one=[MBXCallPill new];});return one;}
- (void)hide{if(self.choosing)return;self.window.hidden=YES;self.window=nil;self.call=nil;}
- (void)close{self.choosing=NO;[self hide];}
- (void)show{
 if(self.window)return;
 UIWindowScene *scene=nil;
 for(UIScene *s in UIApplication.sharedApplication.connectedScenes){if(![s isKindOfClass:UIWindowScene.class])continue;scene=(UIWindowScene *)s;if(s.activationState==UISceneActivationStateForegroundActive)break;}
 if(!scene)return;
 MBXPillWindow *window=[[MBXPillWindow alloc] initWithWindowScene:scene];
 window.windowLevel=100000;window.backgroundColor=UIColor.clearColor;window.rootViewController=[UIViewController new];
 window.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
 UIView *root=window.rootViewController.view;
 CGSize screen=scene.screen.bounds.size;
 UIImage *shield=MBXPillGlyph(MBXPillLocked()?20:15);
 UIButton *button;
 button=[UIButton buttonWithType:UIButtonTypeCustom];button.tintColor=UIColor.whiteColor;button.accessibilityLabel=@"Block caller";
 [button addTarget:self action:@selector(choose) forControlEvents:UIControlEventTouchUpInside];
 if(MBXPillLocked()){   // full screen: the same shape as Remind Me and Message, in the gap between them
  UIImageView *icon=[[UIImageView alloc] initWithImage:shield];icon.tintColor=UIColor.whiteColor;icon.contentMode=UIViewContentModeCenter;
  UILabel *text=[UILabel new];text.text=@"Block";text.textColor=UIColor.whiteColor;text.font=[UIFont systemFontOfSize:16];text.textAlignment=NSTextAlignmentCenter;
  button.frame=CGRectMake((screen.width-90)/2,screen.height*0.682-30,90,60);
  icon.frame=CGRectMake(0,0,90,28);text.frame=CGRectMake(0,33,90,20);
  [button addSubview:icon];[button addSubview:text];
  [root addSubview:button];
 }else{   // banner: a tab in the banner's own black, grown out of its bottom edge with curved shoulders
  CGFloat w=132,h=32,s=12,r=16,top=94;
  UIView *clip=[[UIView alloc] initWithFrame:CGRectMake((screen.width-w)/2,top,w,h)];clip.clipsToBounds=YES;
  button.frame=clip.bounds;
  UIBezierPath *path=[UIBezierPath bezierPath];
  [path moveToPoint:CGPointMake(0,0)];
  [path addQuadCurveToPoint:CGPointMake(s,s) controlPoint:CGPointMake(s,0)];
  [path addLineToPoint:CGPointMake(s,h-r)];
  [path addQuadCurveToPoint:CGPointMake(s+r,h) controlPoint:CGPointMake(s,h)];
  [path addLineToPoint:CGPointMake(w-s-r,h)];
  [path addQuadCurveToPoint:CGPointMake(w-s,h-r) controlPoint:CGPointMake(w-s,h)];
  [path addLineToPoint:CGPointMake(w-s,s)];
  [path addQuadCurveToPoint:CGPointMake(w,0) controlPoint:CGPointMake(w-s,0)];
  [path closePath];
  CAShapeLayer *shape=[CAShapeLayer layer];shape.path=path.CGPath;shape.fillColor=UIColor.blackColor.CGColor;
  [button.layer insertSublayer:shape atIndex:0];
  // own icon and label, drawn over the black shape (a button's built-in image ended up hidden behind it)
  UIImageView *icon=[[UIImageView alloc] initWithImage:shield];icon.tintColor=UIColor.whiteColor;
  UILabel *text=[UILabel new];text.text=@"Block";text.textColor=UIColor.whiteColor;text.font=[UIFont systemFontOfSize:15 weight:UIFontWeightMedium];[text sizeToFit];
  CGFloat gap=7,total=shield.size.width+gap+text.bounds.size.width,x=(w-total)/2,mid=(h-4)/2;
  icon.frame=CGRectMake(x,mid-shield.size.height/2,shield.size.width,shield.size.height);
  text.frame=CGRectMake(x+shield.size.width+gap,mid-text.bounds.size.height/2,text.bounds.size.width,text.bounds.size.height);
  [button addSubview:icon];[button addSubview:text];
  [clip addSubview:button];[root addSubview:clip];
  button.transform=CGAffineTransformMakeTranslation(0,-h);
  [UIView animateWithDuration:.3 delay:.35 options:UIViewAnimationOptionCurveEaseOut|UIViewAnimationOptionAllowUserInteraction animations:^{button.transform=CGAffineTransformIdentity;} completion:nil];
 }
 self.window=window;window.hidden=NO;
}
- (void)apply:(NSString *)action key:(NSString *)key label:(NSString *)label call:(id)call{
 if(!MBXFWStoreSet(MBXFirewallPrefsFile(),key,label,action,YES,[NSDate date].timeIntervalSince1970))return;
 notify_post(MBX_FW_NOTIFY);
 id center=self.center;
 @try{
  if(MBXPillStatus(call)!=4)return;   // no longer ringing: saved for next time
  MBXPillDo(call,@"suppressRingtone");
  if([action isEqualToString:MBX_PC_ACTION_DECLINE])MBXPillCallDo(center,@"disconnectCall:",call);
  else if([action isEqualToString:MBX_PC_ACTION_HANGUP]){
   MBXPillCallDo(center,@"answerCall:",call);
   dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.35*NSEC_PER_SEC)),dispatch_get_main_queue(),^{MBXPillCallDo(center,@"disconnectCall:",call);});
  }
 }@catch(NSException *e){(void)e;}
}
- (void)choose{
 if(self.choosing||!self.key)return;
 self.choosing=YES;
 NSString *key=self.key,*label=self.label;id call=self.call;
 MBXCallSheet *sheet=[MBXCallSheet new];
 sheet.heading=label;sheet.message=@"What should happen when this number calls?";
 sheet.symbol=@"checkmark.shield.fill";sheet.tone=MBXShieldAccent();sheet.dismissOnBackdrop=YES;
 sheet.actions=@[
  [MBXShieldAction title:@"Decline" detail:nil style:MBXShieldActionPrimary handler:^{[self apply:MBX_PC_ACTION_DECLINE key:key label:label call:call];}],
  [MBXShieldAction title:@"Mute" detail:nil style:MBXShieldActionSecondary handler:^{[self apply:MBX_PC_ACTION_MUTE key:key label:label call:call];}],
  [MBXShieldAction title:@"Hang up" detail:nil style:MBXShieldActionSecondary handler:^{[self apply:MBX_PC_ACTION_HANGUP key:key label:label call:call];}],
  [MBXShieldAction title:@"Cancel" detail:nil style:MBXShieldActionCancel handler:nil]];
 sheet.onGone=^{[self close];[self look];};
 for(UIView *v in self.window.rootViewController.view.subviews)v.hidden=YES;
 if(![MBXCallSheet present:sheet from:self.window.rootViewController completion:nil])[self close];
}
- (void)look{
 @try{
  id found=nil;
  NSArray *incoming=MBXPillGet(self.center,@"incomingCalls");
  if([incoming isKindOfClass:NSArray.class])for(id c in incoming)if(MBXPillStatus(c)==4){found=c;break;}
  if(!found){[self hide];return;}
  id provider=MBXPillGet(found,@"provider"),handle=MBXPillGet(found,@"handle");
  NSString *raw=MBXPillGet(handle,@"value"),*region=MBXPillGet(handle,@"isoCountryCode");
  if(!MBXPillBool(provider,@"isTelephonyProvider")||MBXPillBool(found,@"isEmergency")||MBXPillBool(found,@"shouldSuppressRingtone")||![raw isKindOfClass:NSString.class]||MBXPCIsProtectedNumber(raw)){[self hide];return;}
  if(![region isKindOfClass:NSString.class]||region.length!=2)region=[NSLocale.currentLocale objectForKey:NSLocaleCountryCode];
  NSString *key=MBXPCKey(raw,region);
  if(!key||MBXNMEntry(MBXFirewallPrefsFile(),key)||MBXNMEntry(MBXPrivPrefsFile(),key)){[self hide];return;}
  self.call=found;self.key=key;self.label=MBXPCContactName(key)?:MBXPCFormat(key,region);
  [self show];
 }@catch(NSException *e){(void)e;}
}
// shown at once (the lists are checked first); the later looks catch a late number and take it down if the call turns out silenced
- (void)changed{
 for(NSNumber *delay in @[@0.0,@0.3,@1.0,@2.0])dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay.doubleValue*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[self look];});
 dispatch_async(dispatch_get_main_queue(),^{if(self.call&&MBXPillStatus(self.call)!=4)[self hide];});
}
@end

static void MBXCallPillInstall(void){
 if(NSProcessInfo.processInfo.operatingSystemVersion.majorVersion!=16)return;
 dlopen("/System/Library/PrivateFrameworks/TelephonyUtilities.framework/TelephonyUtilities",RTLD_NOW);
 Class cls=objc_getClass("TUCallCenter");
 id center=MBXPillGet((id)cls,@"sharedInstance");
 if(!center)return;
 [MBXCallPill shared].center=center;
 [NSNotificationCenter.defaultCenter addObserverForName:@"TUCallCenterCallStatusChangedNotification" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[[MBXCallPill shared] changed];}];
 [[MBXCallPill shared] changed];
}
