#pragma once
// "Notify Me" for calls: a MYXX Shield banner at the top of the unlocked screen. Tap or pull down for Always Allow, Call Back and Dismiss; swipe up
// to close. Only Firewall blocks reach this (Private Calls never signal a number). Main thread only.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <Contacts/Contacts.h>
#import "../../Shared/MYBFirewallStore.h"
#import "../../Shared/MYBFirewallRules.h"
#import "../../Shared/MYBCallSignal.h"

// Locked phone: a real iOS notification (lock screen and Notification Center), filed under Phone. It is published through SpringBoard's own
// bulletin server, which is picked up as it starts. Raw pointers keep ARC out of the hooked init.
static id MYBBulletinServer;
static dispatch_queue_t MYBBulletinQueue;
static void *(*MYBBulletinInitOrig)(void *,SEL,void *);
static void *MYBBulletinInit(void *self,SEL cmd,void *queue){
 void *made=MYBBulletinInitOrig(self,cmd,queue);
 if(made){MYBBulletinServer=(__bridge id)made;MYBBulletinQueue=(__bridge dispatch_queue_t)queue;}
 return made;
}
// The stock "Missed call" alert for a call Shield just blocked is dropped: same number, or the contact that number belongs to, within two minutes.
// Voicemail alerts and everything else are passed on untouched.
static NSMutableArray *MYBBlockedRecent(void){static NSMutableArray *list;static dispatch_once_t once;dispatch_once(&once,^{list=[NSMutableArray new];});return list;}
static NSString *MYBDigits(NSString *text){
 return [[text componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet] componentsJoinedByString:@""];
}
static void MYBRememberBlocked(NSString *number){
 NSString *digits=MYBDigits(number?:@"");if(digits.length<7)return;
 if(digits.length>9)digits=[digits substringFromIndex:digits.length-9];
 NSMutableSet *names=[NSMutableSet set];
 @try{
  NSArray *keys=@[[CNContactFormatter descriptorForRequiredKeysForStyle:CNContactFormatterStyleFullName],CNContactOrganizationNameKey,CNContactNicknameKey];
  NSArray *found=[[CNContactStore new] unifiedContactsMatchingPredicate:[CNContact predicateForContactsMatchingPhoneNumber:[CNPhoneNumber phoneNumberWithStringValue:number]] keysToFetch:keys error:NULL];
  for(CNContact *c in found){
   NSString *full=[CNContactFormatter stringFromContact:c style:CNContactFormatterStyleFullName];
   if(full.length)[names addObject:full];if(c.organizationName.length)[names addObject:c.organizationName];if(c.nickname.length)[names addObject:c.nickname];
  }
 }@catch(NSException *e){(void)e;}
 @synchronized(MYBBlockedRecent()){[MYBBlockedRecent() addObject:@{@"digits":digits,@"names":names,@"time":[NSDate date]}];}
}
static BOOL MYBIsStockDuplicate(id bulletin){
 @try{
  if(![[bulletin valueForKey:@"sectionID"] isEqual:@"com.apple.mobilephone"])return NO;
  NSString *title=[bulletin valueForKey:@"title"]?:@"";
  if([title hasPrefix:@"MYXX Shield"])return NO;
  NSMutableArray *fields=[NSMutableArray arrayWithObject:title];
  for(NSString *k in @[@"subtitle",@"message",@"categoryID",@"threadID",@"peopleIDs",@"context"]){id v=[bulletin valueForKey:k];if(v)[fields addObject:[v description]];}
  NSString *all=[fields componentsJoinedByString:@"\n"].lowercaseString;
  if([all containsString:@"voicemail"]||[all containsString:@"buzón"])return NO;
  @synchronized(MYBBlockedRecent()){
   for(NSDictionary *r in MYBBlockedRecent().reverseObjectEnumerator.allObjects){
    if(-[r[@"time"] timeIntervalSinceNow]>120){[MYBBlockedRecent() removeObject:r];continue;}
    if([r[@"names"] containsObject:title])return YES;
    for(NSString *f in fields)if([MYBDigits(f) hasSuffix:r[@"digits"]])return YES;
   }
  }
 }@catch(NSException *e){(void)e;}
 return NO;
}
static void MYBBulletinFilter(Class server,NSString *name){
 SEL sel=NSSelectorFromString(name);Method m=class_getInstanceMethod(server,sel);
 if(!m||method_getNumberOfArguments(m)!=4)return;
 IMP orig=method_getImplementation(m);
 method_setImplementation(m,imp_implementationWithBlock(^void(id self_,id bulletin,NSUInteger destinations){
  if(MYBIsStockDuplicate(bulletin))return;
  ((void(*)(id,SEL,id,NSUInteger))orig)(self_,sel,bulletin,destinations);
 }));
}
__attribute__((constructor)) static void MYBBulletinCapture(void){
 Class server=objc_getClass("BBServer");
 Method init=server?class_getInstanceMethod(server,sel_registerName("initWithQueue:")):NULL;
 if(init)MYBBulletinInitOrig=(void *(*)(void *,SEL,void *))method_setImplementation(init,(IMP)MYBBulletinInit);
 if(server){MYBBulletinFilter(server,@"publishBulletin:destinations:");MYBBulletinFilter(server,@"publishBulletinRequest:destinations:");}
}
// Answer a call MYXX Shield muted (it is still ringing), then bring up the call screen once it has connected.
__attribute__((unused)) static void MYBCallShowScreen(int tries){
 Class cls=NSClassFromString(@"TUCallCenter");
 id center=[cls respondsToSelector:NSSelectorFromString(@"sharedInstance")]?[cls valueForKey:@"sharedInstance"]:nil;
 BOOL active=NO;
 @try{for(id call in (NSArray *)[center valueForKey:@"currentCalls"])if([[call valueForKey:@"status"] intValue]==1)active=YES;}@catch(NSException *e){(void)e;}
 if(!active&&tries<20){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{MYBCallShowScreen(tries+1);});return;}
 if(active)MYBOpenCallScreen();
}
static void MYBCallAnswerMuted(void){
 NSString *tag=MYBCSigTag();if(tag)notify_post(MYBCSigName(tag,MYB_CSIG_ANSWER).UTF8String);
 dispatch_async(dispatch_get_main_queue(),^{MYBOpenCallScreen();});   // at once: the call app waits for the connection itself
}
static void MYBCallBulletinPost(NSString *title,NSString *message,NSUInteger destinations,BOOL answers){
 id server=MYBBulletinServer;dispatch_queue_t queue=MYBBulletinQueue;
 SEL publish=NSSelectorFromString(@"publishBulletin:destinations:");
 Class bulletinClass=NSClassFromString(@"BBBulletin"),actionClass=NSClassFromString(@"BBAction");
 if(!queue||!bulletinClass||![server respondsToSelector:publish])return;
 dispatch_async(queue,^{
  @try{
   id bulletin=[bulletinClass new];NSString *ident=[NSUUID UUID].UUIDString;
   [bulletin setValue:@"com.apple.mobilephone" forKey:@"sectionID"];
   for(NSString *k in @[@"bulletinID",@"recordID",@"publisherBulletinID"])[bulletin setValue:ident forKey:k];
   [bulletin setValue:title forKey:@"title"];[bulletin setValue:message forKey:@"message"];
   if(answers){MYBAnswerIds=MYBAnswerIds?:[NSMutableSet set];[MYBAnswerIds addObject:ident];MYBAnswerTapped=^{MYBCallAnswerMuted();};}
   [bulletin setValue:[NSDate date] forKey:@"date"];[bulletin setValue:@YES forKey:@"clearable"];
   id callblock=nil;if(answers)callblock=[^{dispatch_async(dispatch_get_main_queue(),^{MYBCallAnswerMuted();});} copy];
   SEL launch=NSSelectorFromString(@"actionWithLaunchBundleID:callblock:");
   if([actionClass respondsToSelector:launch])[bulletin setValue:((id(*)(id,SEL,id,id))[actionClass methodForSelector:launch])(actionClass,launch,@"com.apple.mobilephone",callblock) forKey:@"defaultAction"];
   ((void(*)(id,SEL,id,NSUInteger))[server methodForSelector:publish])(server,publish,bulletin,destinations);
  }@catch(NSException *e){NSLog(@"MYbloXX: blocked-call notification failed: %@",e.reason);}
 });
}

@interface MYBBannerWindow : UIWindow
@property(nonatomic,weak) UIView *card;
@end
@implementation MYBBannerWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event{
 UIView *hit=[super hitTest:point withEvent:event];
 return self.card&&[hit isDescendantOfView:self.card]?hit:nil; // everything outside the card stays usable
}
@end

@interface MYBCallBanner : NSObject
@property(nonatomic,strong) MYBBannerWindow *window;
@property(nonatomic,strong) UIStackView *buttons;
@property(nonatomic,strong) UILabel *detail;
@property(nonatomic,copy) NSString *key,*file;
@property(nonatomic) NSUInteger generation;
@end
@implementation MYBCallBanner
+ (instancetype)shared{static MYBCallBanner *one;static dispatch_once_t once;dispatch_once(&once,^{one=[MYBCallBanner new];});return one;}
- (NSString *)number{return [self.key hasPrefix:@"n:"]?[self.key componentsSeparatedByString:@":"].lastObject:self.key;}
- (UIButton *)button:(NSString *)title action:(SEL)action color:(UIColor *)color{
 UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
 [b setTitle:title forState:UIControlStateNormal];[b setTitleColor:color forState:UIControlStateNormal];
 b.titleLabel.font=[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];b.titleLabel.adjustsFontSizeToFitWidth=YES;
 b.backgroundColor=[UIColor colorWithWhite:1 alpha:.10];b.layer.cornerRadius=12;
 [b.heightAnchor constraintEqualToConstant:40].active=YES;
 [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
 return b;
}
- (void)showKey:(NSString *)key action:(NSString *)action file:(NSString *)file{
 [self remove];
 self.key=key;self.file=file;
 UIWindowScene *scene=nil;
 for(UIScene *s in UIApplication.sharedApplication.connectedScenes){if(![s isKindOfClass:UIWindowScene.class])continue;scene=(UIWindowScene *)s;if(s.activationState==UISceneActivationStateForegroundActive)break;}
 if(!scene)return;
 MYBBannerWindow *window=[[MYBBannerWindow alloc] initWithWindowScene:scene];
 window.windowLevel=UIWindowLevelAlert+2;window.rootViewController=[UIViewController new];window.backgroundColor=UIColor.clearColor;
 UIVisualEffectView *card=[[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThickMaterialDark]];
 card.layer.cornerRadius=24;card.layer.cornerCurve=kCACornerCurveContinuous;card.clipsToBounds=YES;
 card.layer.borderWidth=1;card.layer.borderColor=[UIColor colorWithRed:.62 green:.45 blue:1 alpha:.45].CGColor;
 card.translatesAutoresizingMaskIntoConstraints=NO;
 UIImageView *icon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.shield.fill"]];
 icon.tintColor=[UIColor colorWithRed:.68 green:.52 blue:1 alpha:1];icon.contentMode=UIViewContentModeScaleAspectFit;
 [icon.widthAnchor constraintEqualToConstant:34].active=YES;[icon.heightAnchor constraintEqualToConstant:34].active=YES;
 UILabel *title=[UILabel new];title.textColor=UIColor.whiteColor;title.font=[UIFont systemFontOfSize:15 weight:UIFontWeightBold];
 title.text=[action isEqual:@"mute"]?@"MYXX Shield silenced a call":@"MYXX Shield blocked a call";
 UILabel *detail=[UILabel new];detail.textColor=[UIColor colorWithWhite:1 alpha:.72];detail.font=[UIFont systemFontOfSize:13];detail.adjustsFontSizeToFitWidth=YES;
 NSString *did=[action isEqual:@"mute"]?@"Muted":([action isEqual:@"hangup"]?@"Hung up":@"Declined");
 detail.text=[NSString stringWithFormat:@"%@ · %@",key.length?[self number]:@"No caller ID",did];self.detail=detail;
 UIStackView *words=[[UIStackView alloc] initWithArrangedSubviews:@[title,detail]];words.axis=UILayoutConstraintAxisVertical;words.spacing=2;
 UIImageView *chevron=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.down"]];chevron.tintColor=[UIColor colorWithWhite:1 alpha:.45];
 [chevron setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
 UIStackView *top=[[UIStackView alloc] initWithArrangedSubviews:@[icon,words,chevron]];top.spacing=12;top.alignment=UIStackViewAlignmentCenter;
 NSMutableArray *list=[NSMutableArray array];
 BOOL muted=[action isEqual:@"mute"];
 if(muted)[list addObject:[self button:@"Answer" action:@selector(answer) color:[UIColor colorWithRed:.45 green:.9 blue:.6 alpha:1]]];
 if(key.length){
  [list addObject:[self button:@"Always Allow" action:@selector(allow) color:[UIColor colorWithRed:.45 green:.9 blue:.6 alpha:1]]];
  if(!muted)[list addObject:[self button:@"Call Back" action:@selector(callBack) color:UIColor.whiteColor]]; // a muted call is still ringing
 }
 [list addObject:[self button:@"Dismiss" action:@selector(dismiss) color:[UIColor colorWithWhite:1 alpha:.7]]];
 UIStackView *buttons=[[UIStackView alloc] initWithArrangedSubviews:list];buttons.spacing=8;buttons.distribution=UIStackViewDistributionFillEqually;buttons.hidden=YES;self.buttons=buttons;
 UIStackView *all=[[UIStackView alloc] initWithArrangedSubviews:@[top,buttons]];all.axis=UILayoutConstraintAxisVertical;all.spacing=12;all.translatesAutoresizingMaskIntoConstraints=NO;
 [card.contentView addSubview:all];
 UIView *root=window.rootViewController.view;[root addSubview:card];window.card=card;
 [NSLayoutConstraint activateConstraints:@[
  [card.topAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.topAnchor constant:6],
  [card.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:10],[card.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-10],
  [all.topAnchor constraintEqualToAnchor:card.contentView.topAnchor constant:14],[all.bottomAnchor constraintEqualToAnchor:card.contentView.bottomAnchor constant:-14],
  [all.leadingAnchor constraintEqualToAnchor:card.contentView.leadingAnchor constant:16],[all.trailingAnchor constraintEqualToAnchor:card.contentView.trailingAnchor constant:-16]]];
 [card addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(expand)]];
 UISwipeGestureRecognizer *down=[[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(expand)];down.direction=UISwipeGestureRecognizerDirectionDown;[card addGestureRecognizer:down];
 UISwipeGestureRecognizer *up=[[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(dismiss)];up.direction=UISwipeGestureRecognizerDirectionUp;[card addGestureRecognizer:up];
 self.window=window;window.hidden=NO;[root layoutIfNeeded];
 card.transform=CGAffineTransformMakeTranslation(0,-220);
 [UIView animateWithDuration:.45 delay:0 usingSpringWithDamping:.82 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{card.transform=CGAffineTransformIdentity;} completion:nil];
 // A muted call is still ringing: show the buttons at once and stay while it can still be answered.
 if(muted){self.buttons.hidden=NO;chevron.hidden=YES;}
 [self hideAfter:muted?25:6];
}
- (void)answer{MYBCallAnswerMuted();[self dismiss];}
- (void)hideAfter:(double)seconds{
 NSUInteger mine=++self.generation;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(seconds*NSEC_PER_SEC)),dispatch_get_main_queue(),^{if(mine==self.generation)[self dismiss];});
}
- (void)expand{
 if(!self.window||!self.buttons.hidden)return;
 self.buttons.hidden=NO;[UIView animateWithDuration:.25 animations:^{[self.window.rootViewController.view layoutIfNeeded];}];
 [self hideAfter:15];
}
- (void)allow{
 if(MYBFWStoreSet(self.file,self.key,[self number],MYB_FW_ACTION_ALLOW,YES,[NSDate date].timeIntervalSince1970)){
  notify_post(MYB_FW_NOTIFY);self.detail.text=[NSString stringWithFormat:@"%@ will ring from now on",[self number]];
 }else self.detail.text=@"Could not save. Add it in Settings instead.";
 self.buttons.hidden=YES;[self hideAfter:3];
}
- (void)callBack{
 NSURL *url=[NSURL URLWithString:[@"telprompt://" stringByAppendingString:[self number]]];
 Class workspace=NSClassFromString(@"LSApplicationWorkspace");
 id shared=[workspace respondsToSelector:NSSelectorFromString(@"defaultWorkspace")]?[workspace valueForKey:@"defaultWorkspace"]:nil;
 SEL open=NSSelectorFromString(@"openSensitiveURL:withOptions:");
 if(url&&[shared respondsToSelector:open])((BOOL(*)(id,SEL,id,id))[shared methodForSelector:open])(shared,open,url,nil);
 [self dismiss];
}
- (void)dismiss{
 MYBBannerWindow *window=self.window;if(!window)return;
 self.generation++;self.window=nil;UIView *card=window.card;
 [UIView animateWithDuration:.25 animations:^{card.transform=CGAffineTransformMakeTranslation(0,-320);} completion:^(BOOL done){(void)done;window.hidden=YES;}];
}
- (void)remove{self.generation++;self.window.hidden=YES;self.window=nil;}
@end

static inline void MYBCallBannerPresent(NSString *key,NSString *action,NSString *settingsFile){
 if([[MYBFWSettingsRead(settingsFile) objectForKey:MYB_FW_KEY_NOTIFY_ON] boolValue])MYBRememberBlocked([key hasPrefix:@"n:"]?[key componentsSeparatedByString:@":"].lastObject:key);
 dispatch_async(dispatch_get_main_queue(),^{
  if(![[MYBFWSettingsRead(settingsFile) objectForKey:MYB_FW_KEY_NOTIFY_ON] boolValue])return;
  Class lock=NSClassFromString(@"SBLockScreenManager");
  id manager=[lock respondsToSelector:NSSelectorFromString(@"sharedInstance")]?[lock valueForKey:@"sharedInstance"]:nil;
  BOOL locked=[manager respondsToSelector:NSSelectorFromString(@"isUILocked")]&&[[manager valueForKey:@"isUILocked"] boolValue];
  NSString *number=[key hasPrefix:@"n:"]?[key componentsSeparatedByString:@":"].lastObject:key;
  NSString *did=[action isEqual:@"mute"]?@"Muted":([action isEqual:@"hangup"]?@"Hung up":@"Declined");
  // Locked: lock screen and Notification Center. Unlocked: our banner, plus a quiet Notification Center entry (destination 2).
  MYBCallBulletinPost([action isEqual:@"mute"]?@"MYXX Shield silenced a call":@"MYXX Shield blocked a call",
   [NSString stringWithFormat:@"%@ · %@%@",number.length?number:@"No caller ID",did,[action isEqual:@"mute"]?@" · Tap to answer":@""],locked?14:2,[action isEqual:@"mute"]);
  if(locked)return;
  [[MYBCallBanner shared] showKey:key action:action file:settingsFile];
 });
}
