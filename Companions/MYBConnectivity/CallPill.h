#pragma once
// SpringBoard: while an ordinary phone call is ringing, a "Block" control sits with Apple's own: unlocked, a black tab under the banner; locked, between Remind Me and Message.
// Choosing an action saves the number to MYXX Shield and applies it to the ringing call. Private and already listed numbers get no button.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <notify.h>
#import "../../Shared/MYBConnectivity.h"
#import "../../Shared/MYBPrivateCalls.h"
#import "../../Shared/MYBPCContacts.h"
#import "../../Shared/MYBNumberMove.h"
#define MYB_SHEET_CLASS MYBCallSheet
#import "../../Shared/MYBShieldSheet.h"

// The Control Center mark (CCPreview/Resources/icon@3x.png, trimmed), as a white template.
static UIImage *MYBPillGlyph(CGFloat height){
 NSData *data=[[NSData alloc] initWithBase64EncodedString:@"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" options:0];
 UIImage *mark=[UIImage imageWithData:data];if(!mark.size.height)return nil;
 CGSize size=CGSizeMake(mark.size.width*height/mark.size.height,height);
 UIImage *scaled=[[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *x){(void)x;[mark drawInRect:CGRectMake(0,0,size.width,size.height)];}];
 return [scaled imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}
static id MYBPillGet(id object,NSString *name){SEL s=NSSelectorFromString(name);return [object respondsToSelector:s]?((id(*)(id,SEL))objc_msgSend)(object,s):nil;}
static BOOL MYBPillBool(id object,NSString *name){SEL s=NSSelectorFromString(name);return [object respondsToSelector:s]&&((BOOL(*)(id,SEL))objc_msgSend)(object,s);}
static void MYBPillDo(id object,NSString *name){SEL s=NSSelectorFromString(name);if([object respondsToSelector:s])((void(*)(id,SEL))objc_msgSend)(object,s);}
static void MYBPillCallDo(id center,NSString *name,id call){SEL s=NSSelectorFromString(name);if([center respondsToSelector:s])((void(*)(id,SEL,id))objc_msgSend)(center,s,call);}
static BOOL MYBPillLocked(void){
 id manager=MYBPillGet((id)NSClassFromString(@"SBLockScreenManager"),@"sharedInstance");
 return MYBPillBool(manager,@"isUILocked");
}
static int MYBPillStatus(id call){SEL s=NSSelectorFromString(@"status");return [call respondsToSelector:s]?((int(*)(id,SEL))objc_msgSend)(call,s):-1;}   // 4 = ringing

@interface MYBPillWindow : UIWindow @end
@implementation MYBPillWindow
- (BOOL)_shouldCreateContextAsSecure{return YES;}   // so it also draws over the lock screen
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event{
 UIView *hit=[super hitTest:point withEvent:event];
 return (hit==self||hit==self.rootViewController.view)?nil:hit;
}
@end

@interface MYBCallPill : NSObject
@property(nonatomic,strong) MYBPillWindow *window;
@property(nonatomic,strong) id center,call;
@property(nonatomic,copy) NSString *key,*label;
@property(nonatomic) BOOL choosing;
@end
@implementation MYBCallPill
+ (instancetype)shared{static MYBCallPill *one;static dispatch_once_t t;dispatch_once(&t,^{one=[MYBCallPill new];});return one;}
- (void)hide{if(self.choosing)return;self.window.hidden=YES;self.window=nil;self.call=nil;}
- (void)close{self.choosing=NO;[self hide];}
- (void)show{
 if(self.window)return;
 UIWindowScene *scene=nil;
 for(UIScene *s in UIApplication.sharedApplication.connectedScenes){if(![s isKindOfClass:UIWindowScene.class])continue;scene=(UIWindowScene *)s;if(s.activationState==UISceneActivationStateForegroundActive)break;}
 if(!scene)return;
 MYBPillWindow *window=[[MYBPillWindow alloc] initWithWindowScene:scene];
 window.windowLevel=100000;window.backgroundColor=UIColor.clearColor;window.rootViewController=[UIViewController new];
 window.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
 UIView *root=window.rootViewController.view;
 CGSize screen=scene.screen.bounds.size;
 UIImage *shield=MYBPillGlyph(MYBPillLocked()?20:15);
 UIButton *button;
 button=[UIButton buttonWithType:UIButtonTypeCustom];button.tintColor=UIColor.whiteColor;button.accessibilityLabel=@"Block caller";
 [button addTarget:self action:@selector(choose) forControlEvents:UIControlEventTouchUpInside];
 if(MYBPillLocked()){   // full screen: the same shape as Remind Me and Message, in the gap between them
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
 if(!MYBFWStoreSet(MYBFirewallPrefsFile(),key,label,action,YES,[NSDate date].timeIntervalSince1970))return;
 notify_post(MYB_FW_NOTIFY);
 id center=self.center;
 @try{
  if(MYBPillStatus(call)!=4)return;   // no longer ringing: saved for next time
  MYBPillDo(call,@"suppressRingtone");
  if([action isEqualToString:MYB_PC_ACTION_DECLINE])MYBPillCallDo(center,@"disconnectCall:",call);
  else if([action isEqualToString:MYB_PC_ACTION_HANGUP]){
   MYBPillCallDo(center,@"answerCall:",call);
   dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.35*NSEC_PER_SEC)),dispatch_get_main_queue(),^{MYBPillCallDo(center,@"disconnectCall:",call);});
  }
 }@catch(NSException *e){(void)e;}
}
- (void)choose{
 if(self.choosing||!self.key)return;
 self.choosing=YES;
 NSString *key=self.key,*label=self.label;id call=self.call;
 MYBCallSheet *sheet=[MYBCallSheet new];
 sheet.heading=label;sheet.message=@"What should happen when this number calls?";
 sheet.symbol=@"checkmark.shield.fill";sheet.tone=MYBShieldAccent();sheet.dismissOnBackdrop=YES;
 sheet.actions=@[
  [MYBShieldAction title:@"Decline" detail:nil style:MYBShieldActionPrimary handler:^{[self apply:MYB_PC_ACTION_DECLINE key:key label:label call:call];}],
  [MYBShieldAction title:@"Mute" detail:nil style:MYBShieldActionSecondary handler:^{[self apply:MYB_PC_ACTION_MUTE key:key label:label call:call];}],
  [MYBShieldAction title:@"Hang up" detail:nil style:MYBShieldActionSecondary handler:^{[self apply:MYB_PC_ACTION_HANGUP key:key label:label call:call];}],
  [MYBShieldAction title:@"Cancel" detail:nil style:MYBShieldActionCancel handler:nil]];
 sheet.onGone=^{[self close];[self look];};
 for(UIView *v in self.window.rootViewController.view.subviews)v.hidden=YES;
 if(![MYBCallSheet present:sheet from:self.window.rootViewController completion:nil])[self close];
}
- (void)look{
 @try{
  id found=nil;
  NSArray *incoming=MYBPillGet(self.center,@"incomingCalls");
  if([incoming isKindOfClass:NSArray.class])for(id c in incoming)if(MYBPillStatus(c)==4){found=c;break;}
  if(!found){[self hide];return;}
  id provider=MYBPillGet(found,@"provider"),handle=MYBPillGet(found,@"handle");
  NSString *raw=MYBPillGet(handle,@"value"),*region=MYBPillGet(handle,@"isoCountryCode");
  if(!MYBPillBool(provider,@"isTelephonyProvider")||MYBPillBool(found,@"isEmergency")||MYBPillBool(found,@"shouldSuppressRingtone")||![raw isKindOfClass:NSString.class]||MYBPCIsProtectedNumber(raw)){[self hide];return;}
  if(![region isKindOfClass:NSString.class]||region.length!=2)region=[NSLocale.currentLocale objectForKey:NSLocaleCountryCode];
  NSString *key=MYBPCKey(raw,region);
  if(!key||MYBNMEntry(MYBFirewallPrefsFile(),key)||MYBNMEntry(MYBPrivPrefsFile(),key)){[self hide];return;}
  self.call=found;self.key=key;self.label=MYBPCContactName(key)?:MYBPCFormat(key,region);
  [self show];
 }@catch(NSException *e){(void)e;}
}
// shown at once (the lists are checked first); the later looks catch a late number and take it down if the call turns out silenced
- (void)changed{
 for(NSNumber *delay in @[@0.0,@0.3,@1.0,@2.0])dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay.doubleValue*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[self look];});
 dispatch_async(dispatch_get_main_queue(),^{if(self.call&&MYBPillStatus(self.call)!=4)[self hide];});
}
@end

static void MYBCallPillInstall(void){
 if(NSProcessInfo.processInfo.operatingSystemVersion.majorVersion!=16)return;
 dlopen("/System/Library/PrivateFrameworks/TelephonyUtilities.framework/TelephonyUtilities",RTLD_NOW);
 Class cls=objc_getClass("TUCallCenter");
 id center=MYBPillGet((id)cls,@"sharedInstance");
 if(!center)return;
 [MYBCallPill shared].center=center;
 [NSNotificationCenter.defaultCenter addObserverForName:@"TUCallCenterCallStatusChangedNotification" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[[MYBCallPill shared] changed];}];
 [[MYBCallPill shared] changed];
}
