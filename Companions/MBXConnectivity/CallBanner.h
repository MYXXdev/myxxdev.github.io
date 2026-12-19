#pragma once
// "Notify Me" for calls: a MYbloXX\u00ae One. banner at the top of the unlocked screen. Tap or pull down for Always Allow, Call Back and Dismiss; swipe up
// to close. Only Firewall blocks reach this (Private Calls never signal a number). Main thread only.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <Contacts/Contacts.h>
#import "../../Shared/MBXFirewallStore.h"
#import "../../Shared/MBXClearBlur.h"
#import "../../Shared/MBXFirewallRules.h"
#import "../../Shared/MBXCallSignal.h"
#import "../../Shared/MBXBrandIcon.h"

// Locked phone: a real iOS notification (lock screen and Notification Center), filed under Phone. It is published through SpringBoard's own
// bulletin server, which is picked up as it starts. Raw pointers keep ARC out of the hooked init.
static id MBXBulletinServer;
static dispatch_queue_t MBXBulletinQueue;
static void *(*MBXBulletinInitOrig)(void *,SEL,void *);
static void *MBXBulletinInit(void *self,SEL cmd,void *queue){
 void *made=MBXBulletinInitOrig(self,cmd,queue);
 if(made){MBXBulletinServer=(__bridge id)made;MBXBulletinQueue=(__bridge dispatch_queue_t)queue;}
 return made;
}
// The stock "Missed call" alert for a call MYbloXX\u00ae One. just blocked is dropped: same number, or the contact that number belongs to, within two minutes.
// Voicemail alerts and everything else are passed on untouched.
static NSMutableArray *MBXBlockedRecent(void){static NSMutableArray *list;static dispatch_once_t once;dispatch_once(&once,^{list=[NSMutableArray new];});return list;}
static NSString *MBXDigits(NSString *text){
 return [[text componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet] componentsJoinedByString:@""];
}
static void MBXRememberBlocked(NSString *number){
 NSString *digits=MBXDigits(number?:@"");if(digits.length<7)return;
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
 @synchronized(MBXBlockedRecent()){[MBXBlockedRecent() addObject:@{@"digits":digits,@"names":names,@"time":[NSDate date]}];}
}
static BOOL MBXIsStockDuplicate(id bulletin){
 @try{
  if(![[bulletin valueForKey:@"sectionID"] isEqual:@"com.apple.mobilephone"])return NO;
  NSString *title=[bulletin valueForKey:@"title"]?:@"";
  if([title hasPrefix:@"MYbloXX"])return NO;
  NSMutableArray *fields=[NSMutableArray arrayWithObject:title];
  for(NSString *k in @[@"subtitle",@"message",@"categoryID",@"threadID",@"peopleIDs",@"context"]){id v=[bulletin valueForKey:k];if(v)[fields addObject:[v description]];}
  NSString *all=[fields componentsJoinedByString:@"\n"].lowercaseString;
  if([all containsString:@"voicemail"]||[all containsString:@"buzón"])return NO;
  @synchronized(MBXBlockedRecent()){
   for(NSDictionary *r in MBXBlockedRecent().reverseObjectEnumerator.allObjects){
    if(-[r[@"time"] timeIntervalSinceNow]>120){[MBXBlockedRecent() removeObject:r];continue;}
    if([r[@"names"] containsObject:title])return YES;
    for(NSString *f in fields)if([MBXDigits(f) hasSuffix:r[@"digits"]])return YES;
   }
  }
 }@catch(NSException *e){(void)e;}
 return NO;
}
static void MBXBulletinFilter(Class server,NSString *name){
 SEL sel=NSSelectorFromString(name);Method m=class_getInstanceMethod(server,sel);
 if(!m||method_getNumberOfArguments(m)!=4)return;
 IMP orig=method_getImplementation(m);
 method_setImplementation(m,imp_implementationWithBlock(^void(id self_,id bulletin,NSUInteger destinations){
  if(MBXIsStockDuplicate(bulletin))return;
  ((void(*)(id,SEL,id,NSUInteger))orig)(self_,sel,bulletin,destinations);
 }));
}
__attribute__((constructor)) static void MBXBulletinCapture(void){
 Class server=objc_getClass("BBServer");
 Method init=server?class_getInstanceMethod(server,sel_registerName("initWithQueue:")):NULL;
 if(init)MBXBulletinInitOrig=(void *(*)(void *,SEL,void *))method_setImplementation(init,(IMP)MBXBulletinInit);
 if(server){MBXBulletinFilter(server,@"publishBulletin:destinations:");MBXBulletinFilter(server,@"publishBulletinRequest:destinations:");}
}
// Answer a call MYbloXX\u00ae One. muted (it is still ringing), then bring up the call screen once it has connected.
__attribute__((unused)) static void MBXCallShowScreen(int tries){
 Class cls=NSClassFromString(@"TUCallCenter");
 id center=[cls respondsToSelector:NSSelectorFromString(@"sharedInstance")]?[cls valueForKey:@"sharedInstance"]:nil;
 BOOL active=NO;
 @try{for(id call in (NSArray *)[center valueForKey:@"currentCalls"])if([[call valueForKey:@"status"] intValue]==1)active=YES;}@catch(NSException *e){(void)e;}
 if(!active&&tries<20){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{MBXCallShowScreen(tries+1);});return;}
 if(active)MBXOpenCallScreen();
}
static void MBXCallAnswerMuted(void){
 NSString *tag=MBXCSigTag();if(tag)notify_post(MBXCSigName(tag,MBX_CSIG_ANSWER).UTF8String);
 dispatch_async(dispatch_get_main_queue(),^{MBXOpenCallScreen();});   // at once: the call app waits for the connection itself
}
static void MBXMutedWatchStart(NSString *ident);
// What the lock screen entry for the current muted call said, so that when the call ends the same entry can be rewritten (see MBXMutedBulletinEnded).
static NSString *MBXMutedNumberText;static NSUInteger MBXMutedDestinations;
static void MBXCallBulletinPublish(NSString *fixedIdent,NSString *title,NSString *subtitle,NSString *message,NSUInteger destinations,BOOL answers);
static void MBXCallBulletinPost(NSString *title,NSString *message,NSUInteger destinations,BOOL answers){
 MBXCallBulletinPublish(nil,title,@"Call Blocking",message,destinations,answers);
}
static void MBXCallBulletinPublish(NSString *fixedIdent,NSString *title,NSString *subtitle,NSString *message,NSUInteger destinations,BOOL answers){
 id server=MBXBulletinServer;dispatch_queue_t queue=MBXBulletinQueue;
 SEL publish=NSSelectorFromString(@"publishBulletin:destinations:");
 Class bulletinClass=NSClassFromString(@"BBBulletin"),actionClass=NSClassFromString(@"BBAction");
 if(!queue||!bulletinClass||![server respondsToSelector:publish])return;
 dispatch_async(queue,^{
  @try{
   id bulletin=[bulletinClass new];NSString *ident=fixedIdent.length?fixedIdent:[NSUUID UUID].UUIDString;
   [bulletin setValue:@"com.apple.mobilephone" forKey:@"sectionID"];
   for(NSString *k in @[@"bulletinID",@"recordID",@"publisherBulletinID"])[bulletin setValue:ident forKey:k];
   [bulletin setValue:title forKey:@"title"];[bulletin setValue:message forKey:@"message"];if(subtitle.length&&[bulletin respondsToSelector:NSSelectorFromString(@"setSubtitle:")])[bulletin setValue:subtitle forKey:@"subtitle"];
   if(answers){MBXAnswerIds=MBXAnswerIds?:[NSMutableSet set];[MBXAnswerIds addObject:ident];MBXAnswerTapped=^{MBXCallAnswerMuted();};}
   [bulletin setValue:[NSDate date] forKey:@"date"];[bulletin setValue:@YES forKey:@"clearable"];
   id callblock=nil;if(answers)callblock=[^{dispatch_async(dispatch_get_main_queue(),^{MBXCallAnswerMuted();});} copy];
   SEL launch=NSSelectorFromString(@"actionWithLaunchBundleID:callblock:");
   if([actionClass respondsToSelector:launch])[bulletin setValue:((id(*)(id,SEL,id,id))[actionClass methodForSelector:launch])(actionClass,launch,@"com.apple.mobilephone",callblock) forKey:@"defaultAction"];
   ((void(*)(id,SEL,id,NSUInteger))[server methodForSelector:publish])(server,publish,bulletin,destinations);
   if(answers){dispatch_async(dispatch_get_main_queue(),^{MBXMutedDestinations=destinations;MBXMutedWatchStart(ident);});}   // the alert must not outlive the ringing
  }@catch(NSException *e){(void)e;}
 });
}

@interface MBXBannerWindow : UIWindow
@property(nonatomic,weak) UIView *card;
@end
@implementation MBXBannerWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event{
 UIView *hit=[super hitTest:point withEvent:event];
 return self.card&&[hit isDescendantOfView:self.card]?hit:nil; // everything outside the card stays usable
}
@end

@interface MBXCallBanner : NSObject
@property(nonatomic,strong) MBXBannerWindow *window;
@property(nonatomic,strong) UIStackView *buttons;
@property(nonatomic,strong) UILabel *detail;
@property(nonatomic,copy) NSString *key,*file;
@property(nonatomic) NSUInteger generation;
@end
@implementation MBXCallBanner
+ (instancetype)shared{static MBXCallBanner *one;static dispatch_once_t once;dispatch_once(&once,^{one=[MBXCallBanner new];});return one;}
- (NSString *)number{return [self.key hasPrefix:@"n:"]?[self.key componentsSeparatedByString:@":"].lastObject:self.key;}
- (UIButton *)pill:(NSString *)title action:(SEL)action fill:(UIColor *)fill text:(UIColor *)text{
 UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];[b setTitle:title forState:UIControlStateNormal];[b setTitleColor:text forState:UIControlStateNormal];
 b.titleLabel.font=[UIFont systemFontOfSize:15 weight:UIFontWeightBold];b.titleLabel.adjustsFontSizeToFitWidth=YES;b.backgroundColor=fill;b.layer.cornerRadius=25;b.layer.cornerCurve=kCACornerCurveContinuous;b.layer.borderWidth=0;
 [b.heightAnchor constraintEqualToConstant:52].active=YES;[b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];return b;
}
- (UIButton *)button:(NSString *)title action:(SEL)action color:(UIColor *)color{
 UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
 [b setTitle:title forState:UIControlStateNormal];[b setTitleColor:color forState:UIControlStateNormal];
 b.titleLabel.font=[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];b.titleLabel.adjustsFontSizeToFitWidth=YES;
 b.backgroundColor=[UIColor colorWithWhite:1 alpha:.10];b.layer.cornerRadius=20;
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
 MBXBannerWindow *window=[[MBXBannerWindow alloc] initWithWindowScene:scene];
 window.windowLevel=UIWindowLevelAlert+2;window.rootViewController=[UIViewController new];window.backgroundColor=UIColor.clearColor;
 BOOL muted=[action isEqual:@"mute"];
 UIColor *violet=[UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1],*green=[UIColor colorWithRed:.36 green:.86 blue:.55 alpha:1];
 UIVisualEffectView *card=MBXGlassBlurView(MBXBlurPanel);
 card.layer.cornerRadius=40;card.layer.cornerCurve=kCACornerCurveContinuous;card.clipsToBounds=YES;
 card.layer.borderWidth=0;card.layer.borderColor=[UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:.38].CGColor;
 UIView *ink=[UIView new];ink.backgroundColor=MBXGlassInk(.42);ink.translatesAutoresizingMaskIntoConstraints=NO;ink.userInteractionEnabled=NO;[card.contentView addSubview:ink];
 [NSLayoutConstraint activateConstraints:@[[ink.topAnchor constraintEqualToAnchor:card.contentView.topAnchor],[ink.bottomAnchor constraintEqualToAnchor:card.contentView.bottomAnchor],[ink.leadingAnchor constraintEqualToAnchor:card.contentView.leadingAnchor],[ink.trailingAnchor constraintEqualToAnchor:card.contentView.trailingAnchor]]];
 card.translatesAutoresizingMaskIntoConstraints=NO;
 // The same purple glow the rest of MYbloXX One. uses, drawn under the content.
 CAGradientLayer *glow=[CAGradientLayer layer];glow.colors=@[(id)[UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:.50].CGColor,(id)[UIColor colorWithRed:.14 green:.08 blue:.35 alpha:.14].CGColor,(id)[UIColor colorWithRed:0 green:0 blue:0 alpha:0].CGColor];glow.locations=@[@0,@.55,@1];
 glow.startPoint=CGPointMake(0,0);glow.endPoint=CGPointMake(1,1);glow.frame=CGRectMake(0,0,700,400);[card.contentView.layer insertSublayer:glow atIndex:1];
 CAGradientLayer *sheen=[CAGradientLayer layer];sheen.colors=@[(id)[UIColor colorWithWhite:1 alpha:.16].CGColor,(id)[UIColor colorWithWhite:1 alpha:0].CGColor];sheen.frame=CGRectMake(0,0,700,34);[card.contentView.layer insertSublayer:sheen atIndex:2];
 // Identity: the MYbloXX mark on a rounded tile, the product name in small capitals, then what happened in plain words.
 UIView *tile=[UIView new];tile.backgroundColor=[violet colorWithAlphaComponent:.22];tile.layer.borderWidth=0;tile.layer.cornerRadius=23;tile.layer.cornerCurve=kCACornerCurveContinuous;tile.translatesAutoresizingMaskIntoConstraints=NO;
 UIImageView *icon=[[UIImageView alloc] initWithImage:MBXBrandSymbolImage(@"checkmark.shield.fill")];icon.translatesAutoresizingMaskIntoConstraints=NO;
 icon.tintColor=violet;icon.contentMode=UIViewContentModeScaleAspectFit;[tile addSubview:icon];
 [NSLayoutConstraint activateConstraints:@[[tile.widthAnchor constraintEqualToConstant:46],[tile.heightAnchor constraintEqualToConstant:46],[icon.centerXAnchor constraintEqualToAnchor:tile.centerXAnchor],[icon.centerYAnchor constraintEqualToAnchor:tile.centerYAnchor],[icon.heightAnchor constraintEqualToConstant:28],[icon.widthAnchor constraintEqualToConstant:24]]];
 UILabel *brand=[UILabel new];brand.attributedText=[[NSAttributedString alloc] initWithString:@"MYBLOXX\u00ae ONE." attributes:@{NSKernAttributeName:@1.6,NSFontAttributeName:[UIFont systemFontOfSize:10.5 weight:UIFontWeightSemibold],NSForegroundColorAttributeName:violet}];
 UILabel *title=[UILabel new];title.textColor=UIColor.whiteColor;title.font=[UIFont systemFontOfSize:19 weight:UIFontWeightBold];
 title.text=muted?@"Call silenced":@"Call blocked";
 UILabel *detail=[UILabel new];detail.textColor=[UIColor colorWithWhite:1 alpha:.78];detail.font=[UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightMedium];detail.adjustsFontSizeToFitWidth=YES;
 NSString *did=muted?@"Muted":([action isEqual:@"hangup"]?@"Hung up":@"Declined");
 detail.text=[NSString stringWithFormat:@"%@ \u00b7 %@",key.length?[self number]:@"No caller ID",did];self.detail=detail;
 UIStackView *words=[[UIStackView alloc] initWithArrangedSubviews:@[brand,title,detail]];words.axis=UILayoutConstraintAxisVertical;words.spacing=2;
 UILabel *chip=[UILabel new];chip.text=muted?@"  RINGING  ":@"  STOPPED  ";chip.font=[UIFont systemFontOfSize:10.5 weight:UIFontWeightBold];chip.textColor=muted?green:violet;
 chip.backgroundColor=[(muted?green:violet) colorWithAlphaComponent:.16];chip.layer.cornerRadius=9;chip.clipsToBounds=YES;[chip setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
 UIImageView *chevron=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.down"]];chevron.tintColor=[UIColor colorWithWhite:1 alpha:.45];
 [chevron setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
 UIStackView *top=[[UIStackView alloc] initWithArrangedSubviews:@[tile,words,muted?chip:chevron]];top.spacing=14;top.alignment=UIStackViewAlignmentCenter;
 NSMutableArray *list=[NSMutableArray array];
 if(muted)[list addObject:[self pill:@"Answer" action:@selector(answer) fill:green text:[UIColor colorWithRed:.03 green:.18 blue:.09 alpha:1]]];
 if(key.length)[list addObject:[self pill:@"Always Allow" action:@selector(allow) fill:[violet colorWithAlphaComponent:.28] text:UIColor.whiteColor]];
 [list addObject:[self pill:@"Dismiss" action:@selector(dismiss) fill:[UIColor colorWithWhite:1 alpha:.10] text:[UIColor colorWithWhite:1 alpha:.8]]];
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
 if(muted){self.buttons.hidden=NO;}
 [self hideAfter:muted?25:6];
}
- (void)answer{MBXCallAnswerMuted();[self dismiss];}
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
 if(MBXFWStoreSet(self.file,self.key,[self number],MBX_FW_ACTION_ALLOW,YES,[NSDate date].timeIntervalSince1970)){
  notify_post(MBX_FW_NOTIFY);self.detail.text=[NSString stringWithFormat:@"%@ will ring from now on",[self number]];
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
 MBXBannerWindow *window=self.window;if(!window)return;
 self.generation++;self.window=nil;UIView *card=window.card;
 [UIView animateWithDuration:.25 animations:^{card.transform=CGAffineTransformMakeTranslation(0,-320);} completion:^(BOOL done){(void)done;window.hidden=YES;}];
}
- (void)remove{self.generation++;self.window.hidden=YES;self.window=nil;}
@end

// A muted call is still ringing. The alert and its Answer button are only true while it rings: as soon as the caller hangs up (or the call is answered
// some other way) the banner is closed and the Notification Center / lock screen entry is withdrawn. Checked twice a second, for at most a minute.
static NSUInteger MBXMutedWatchGen;
static NSString *MBXMutedWatchIdent;
static NSUInteger MBXLiveCallCount(BOOL *answered){
 NSUInteger live=0;if(answered)*answered=NO;
 @try{
  Class cls=NSClassFromString(@"TUCallCenter");
  id center=[cls respondsToSelector:NSSelectorFromString(@"sharedInstance")]?[cls valueForKey:@"sharedInstance"]:nil;
  if(!center)return NSUIntegerMax; // cannot tell: never close the alert on a guess
  for(id call in (NSArray *)[center valueForKey:@"currentCalls"]){
   int status=[[call valueForKey:@"status"] intValue];
   if(status==5||status==6)continue; // disconnected or disconnecting
   live++;if(status==1&&answered)*answered=YES;
  }
 }@catch(NSException *e){(void)e;return NSUIntegerMax;}
 return live;
}
static void MBXMutedWatchWithdraw(NSString *ident){
 id server=MBXBulletinServer;dispatch_queue_t queue=MBXBulletinQueue;SEL withdraw=NSSelectorFromString(@"withdrawBulletinRequestsWithRecordID:forSectionID:");
 if(ident.length&&queue&&[server respondsToSelector:withdraw])dispatch_async(queue,^{@try{((void(*)(id,SEL,id,id))[server methodForSelector:withdraw])(server,withdraw,ident,@"com.apple.mobilephone");}@catch(NSException *e){(void)e;}});
}
// When the caller hangs up (or the call is answered elsewhere) the lock screen entry must stop saying "Tap to answer". The same entry (same identifiers) is
// published again as a plain record of what happened, with no answer action. A withdraw alone was not enough on a locked phone: the old text stayed.
static void MBXMutedBulletinEnded(NSString *ident){
 NSString *when=[NSDateFormatter localizedStringFromDate:[NSDate date] dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterShortStyle];
 MBXCallBulletinPublish(ident,@"MYbloXX\u00ae One. silenced a call",@"Call Blocking",[NSString stringWithFormat:@"%@ \u00b7 Muted \u00b7 call ended %@",MBXMutedNumberText.length?MBXMutedNumberText:@"No caller ID",when],MBXMutedDestinations?:14,NO);
}
static void MBXMutedWatchEnd(NSString *ident){[[MBXCallBanner shared] dismiss];MBXMutedBulletinEnded(ident);}
static void MBXMutedWatchTick(NSString *ident,NSUInteger gen,NSUInteger n){
 if(gen!=MBXMutedWatchGen)return;
 BOOL answered=NO;NSUInteger live=MBXLiveCallCount(&answered);
 if(n>=4&&live!=NSUIntegerMax&&(live==0||answered)){if(answered){[[MBXCallBanner shared] dismiss];MBXMutedWatchWithdraw(ident);}else MBXMutedWatchEnd(ident);return;} // answered: the entry simply goes; hung up: it is rewritten as a record
 if(n>=120){MBXMutedWatchEnd(ident);return;}
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.5*NSEC_PER_SEC)),dispatch_get_main_queue(),^{MBXMutedWatchTick(ident,gen,n+1);});
}
static void MBXMutedWatchStart(NSString *ident){
 if(MBXMutedWatchIdent.length&&![MBXMutedWatchIdent isEqual:ident])MBXMutedWatchWithdraw(MBXMutedWatchIdent); // an older alert is replaced
 MBXMutedWatchIdent=ident;NSUInteger gen=++MBXMutedWatchGen;
 MBXMutedWatchTick(ident,gen,0);
}

static inline void MBXCallBannerPresent(NSString *key,NSString *action,NSString *settingsFile){
 if([[MBXFWSettingsRead(settingsFile) objectForKey:MBX_FW_KEY_NOTIFY_ON] boolValue])MBXRememberBlocked([key hasPrefix:@"n:"]?[key componentsSeparatedByString:@":"].lastObject:key);
 dispatch_async(dispatch_get_main_queue(),^{
  if(![[MBXFWSettingsRead(settingsFile) objectForKey:MBX_FW_KEY_NOTIFY_ON] boolValue])return;
  Class lock=NSClassFromString(@"SBLockScreenManager");
  id manager=[lock respondsToSelector:NSSelectorFromString(@"sharedInstance")]?[lock valueForKey:@"sharedInstance"]:nil;
  BOOL locked=[manager respondsToSelector:NSSelectorFromString(@"isUILocked")]&&[[manager valueForKey:@"isUILocked"] boolValue];
  NSString *number=[key hasPrefix:@"n:"]?[key componentsSeparatedByString:@":"].lastObject:key;
  NSString *did=[action isEqual:@"mute"]?@"Muted":([action isEqual:@"hangup"]?@"Hung up":@"Declined");
  // Locked: lock screen and Notification Center. Unlocked: our banner, plus a quiet Notification Center entry (destination 2).
  MBXMutedNumberText=number.length?number:@"No caller ID";
  MBXCallBulletinPost([action isEqual:@"mute"]?@"MYbloXX\u00ae One. silenced a call":@"MYbloXX\u00ae One. blocked a call",
   [NSString stringWithFormat:@"%@ · %@%@",number.length?number:@"No caller ID",did,[action isEqual:@"mute"]?@" · Tap to answer":@""],locked?14:2,[action isEqual:@"mute"]);
  if(locked)return;
  [[MBXCallBanner shared] showKey:key action:action file:settingsFile];
 });
}
