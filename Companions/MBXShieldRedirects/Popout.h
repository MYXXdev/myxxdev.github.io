// The window that opens when the shield in the status bar is tapped: what MYXX Shield has stopped lately (calls and texts, newest first), with Open Shield,
// Clear and Close. SpringBoard only; it reads the same on-device log Settings reads (Shared/MBXBlockLog.h) and writes nothing except the same "cleared" marker
// Settings' own Clear writes. Nothing here leaves the phone.
#import <UIKit/UIKit.h>
#import "../../Shared/MBXBlockLog.h"
#import "../../Shared/MBXClearBlur.h"
#import "../../Shared/MBXCCGlyph.h"

@interface MBXShieldPopoutWindow : UIWindow
@property(nonatomic,weak) UIView *card;
@end
@implementation MBXShieldPopoutWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event{
 UIView *hit=[super hitTest:point withEvent:event];
 if(self.card&&[hit isDescendantOfView:self.card])return hit;
 return hit==self.rootViewController.view?hit:nil; // the dimmed area closes it; nothing else is caught
}
@end
@interface MBXShieldPopout : NSObject
+ (instancetype)shared;
- (void)showWithLog:(NSString *)logFile open:(void(^)(void))open changed:(void(^)(void))changed;
- (void)close;
@end
static NSString *MBXPopoutAgo(double t){
 double s=MAX(0,NSDate.date.timeIntervalSince1970-t);if(s<60)return @"just now";if(s<3600)return [NSString stringWithFormat:@"%d min ago",(int)(s/60)];if(s<86400)return [NSString stringWithFormat:@"%d hr ago",(int)(s/3600)];return [NSString stringWithFormat:@"%d d ago",(int)(s/86400)];
}
@implementation MBXShieldPopout{MBXShieldPopoutWindow *_window;NSString *_log;void(^_open)(void);void(^_changed)(void);}
+ (instancetype)shared{static MBXShieldPopout *one;static dispatch_once_t once;dispatch_once(&once,^{one=[MBXShieldPopout new];});return one;}
- (UIButton *)button:(NSString *)title color:(UIColor *)color action:(SEL)action{
 UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];[b setTitle:title forState:UIControlStateNormal];[b setTitleColor:color forState:UIControlStateNormal];
 b.titleLabel.font=[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];b.backgroundColor=[UIColor colorWithWhite:1 alpha:.10];b.layer.cornerRadius=13;
 [b.heightAnchor constraintEqualToConstant:44].active=YES;[b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];return b;
}
- (UIView *)rowFor:(NSDictionary *)e call:(BOOL)call{
 UIImageView *icon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:call?@"phone.down.fill":@"message.fill"]];icon.tintColor=[UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1];
 [icon.widthAnchor constraintEqualToConstant:22].active=YES;icon.contentMode=UIViewContentModeScaleAspectFit;
 NSString *who=[e[@"w"] isKindOfClass:NSString.class]&&[e[@"w"] length]?e[@"w"]:@"No caller ID";
 UILabel *title=[UILabel new];title.text=who;title.textColor=UIColor.whiteColor;title.font=[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
 NSString *did=call?MBXBLActionText(e[@"a"]):@"Text stopped";
 UILabel *detail=[UILabel new];detail.text=[NSString stringWithFormat:@"%@ · %@ · %@",did,MBXBLReasonText(e),MBXPopoutAgo([e[@"t"] doubleValue])];detail.textColor=[UIColor colorWithWhite:1 alpha:.62];detail.font=[UIFont systemFontOfSize:12];
 UIStackView *words=[[UIStackView alloc] initWithArrangedSubviews:@[title,detail]];words.axis=UILayoutConstraintAxisVertical;words.spacing=1;
 UIStackView *row=[[UIStackView alloc] initWithArrangedSubviews:@[icon,words]];row.spacing=12;row.alignment=UIStackViewAlignmentCenter;return row;
}
- (void)showWithLog:(NSString *)logFile open:(void(^)(void))open changed:(void(^)(void))changed{
 [self close];_log=logFile;_open=open;_changed=changed;
 UIWindowScene *scene=nil;for(UIScene *c in UIApplication.sharedApplication.connectedScenes)if([c isKindOfClass:UIWindowScene.class]){scene=(UIWindowScene *)c;if(c.activationState==UISceneActivationStateForegroundActive)break;}
 MBXShieldPopoutWindow *window=scene?[[MBXShieldPopoutWindow alloc] initWithWindowScene:scene]:[[MBXShieldPopoutWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
 window.frame=UIScreen.mainScreen.bounds;window.windowLevel=UIWindowLevelAlert+4;window.backgroundColor=UIColor.clearColor;
 UIViewController *root=[UIViewController new];root.view.backgroundColor=UIColor.clearColor;
 {UIVisualEffectView *back=MBXGlassBlurView(MBXBlurBackdrop);back.frame=root.view.bounds;back.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;back.userInteractionEnabled=NO;
  UIView *dim=[[UIView alloc] initWithFrame:back.bounds];dim.backgroundColor=MBXGlassInk(.22);dim.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;[back.contentView addSubview:dim];[root.view addSubview:back];}window.rootViewController=root;
 [root.view addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(close)]];
 UIVisualEffectView *card=MBXGlassBlurView(MBXBlurPanel);
 card.layer.cornerRadius=40;card.layer.cornerCurve=kCACornerCurveContinuous;card.clipsToBounds=YES;card.layer.borderWidth=0;card.layer.borderColor=[UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:.30].CGColor;card.translatesAutoresizingMaskIntoConstraints=NO;
 {UIView *ink=[[UIView alloc] initWithFrame:CGRectZero];ink.backgroundColor=MBXGlassInk(.42);ink.userInteractionEnabled=NO;ink.translatesAutoresizingMaskIntoConstraints=NO;[card.contentView addSubview:ink];
  [NSLayoutConstraint activateConstraints:@[[ink.topAnchor constraintEqualToAnchor:card.contentView.topAnchor],[ink.bottomAnchor constraintEqualToAnchor:card.contentView.bottomAnchor],[ink.leadingAnchor constraintEqualToAnchor:card.contentView.leadingAnchor],[ink.trailingAnchor constraintEqualToAnchor:card.contentView.trailingAnchor]]];}
 // Header: the MYbloXX mark, the feature name and the count.
 NSArray *calls=MBXBLVisible(YES,_log),*texts=MBXBLVisible(NO,_log);
 UIImage *mark=MBXCCGlyphImage(26);UIImageView *logo=[[UIImageView alloc] initWithImage:mark];logo.tintColor=[UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1];logo.contentMode=UIViewContentModeScaleAspectFit;
 [logo.widthAnchor constraintEqualToConstant:40].active=YES;[logo.heightAnchor constraintEqualToConstant:40].active=YES;
 UILabel *title=[UILabel new];title.text=@"MYbloXX\u00ae One.";title.textColor=UIColor.whiteColor;title.font=[UIFont systemFontOfSize:24 weight:UIFontWeightHeavy];{UIFontDescriptor *rounded=[title.font.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];if(rounded)title.font=[UIFont fontWithDescriptor:rounded size:24];}
 UILabel *sub=[UILabel new];sub.textColor=[UIColor colorWithWhite:1 alpha:.65];sub.font=[UIFont systemFontOfSize:13];
 sub.text=(calls.count+texts.count)?[NSString stringWithFormat:@"%lu call%@ and %lu text%@ stopped",(unsigned long)calls.count,calls.count==1?@"":@"s",(unsigned long)texts.count,texts.count==1?@"":@"s"]:@"Nothing stopped lately";
 UIStackView *words=[[UIStackView alloc] initWithArrangedSubviews:@[title,sub]];words.axis=UILayoutConstraintAxisVertical;words.spacing=1;
 UIStackView *head=[[UIStackView alloc] initWithArrangedSubviews:@[logo,words]];head.spacing=12;head.alignment=UIStackViewAlignmentCenter;
 // The newest few of both kinds, in time order.
 NSMutableArray *merged=[NSMutableArray array];for(NSDictionary *e in calls)[merged addObject:@{@"e":e,@"c":@YES}];for(NSDictionary *e in texts)[merged addObject:@{@"e":e,@"c":@NO}];
 [merged sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [b[@"e"][@"t"] compare:a[@"e"][@"t"]];}];
 NSMutableArray *rows=[NSMutableArray array];NSUInteger shown=0;
 for(NSDictionary *m in merged){if(shown++>=5)break;[rows addObject:[self rowFor:m[@"e"] call:[m[@"c"] boolValue]]];}
 if(merged.count>5){UILabel *more=[UILabel new];more.text=[NSString stringWithFormat:@"+ %lu more in Shield",(unsigned long)merged.count-5];more.textColor=[UIColor colorWithWhite:1 alpha:.55];more.font=[UIFont systemFontOfSize:12];[rows addObject:more];}
 if(!merged.count){UILabel *none=[UILabel new];none.text=@"Calls and texts MYbloXX\u00ae One. blocks will show up here.";none.textColor=[UIColor colorWithWhite:1 alpha:.7];none.font=[UIFont systemFontOfSize:14];none.numberOfLines=0;[rows addObject:none];}
 UIStackView *list=[[UIStackView alloc] initWithArrangedSubviews:rows];list.axis=UILayoutConstraintAxisVertical;list.spacing=14;list.layoutMargins=UIEdgeInsetsMake(16,18,16,18);list.layoutMarginsRelativeArrangement=YES;list.layer.backgroundColor=[UIColor colorWithWhite:1 alpha:.06].CGColor;list.layer.cornerRadius=24;list.layer.cornerCurve=kCACornerCurveContinuous;
 NSMutableArray *buttons=[NSMutableArray array];
 [buttons addObject:[self button:@"Open Shield" color:[UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1] action:@selector(openTapped)]];
 if(merged.count)[buttons addObject:[self button:@"Clear" color:[UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1] action:@selector(clearTapped)]];
 [buttons addObject:[self button:@"Close" color:[UIColor colorWithWhite:1 alpha:.75] action:@selector(close)]];
 UIStackView *bar=[[UIStackView alloc] initWithArrangedSubviews:buttons];bar.spacing=10;bar.distribution=UIStackViewDistributionFillEqually;
 UIStackView *all=[[UIStackView alloc] initWithArrangedSubviews:@[head,list,bar]];all.axis=UILayoutConstraintAxisVertical;all.spacing=16;all.translatesAutoresizingMaskIntoConstraints=NO;
 [card.contentView addSubview:all];[root.view addSubview:card];window.card=card;
 [NSLayoutConstraint activateConstraints:@[
  [card.topAnchor constraintEqualToAnchor:root.view.safeAreaLayoutGuide.topAnchor constant:48],
  [card.leadingAnchor constraintEqualToAnchor:root.view.leadingAnchor constant:14],[card.trailingAnchor constraintEqualToAnchor:root.view.trailingAnchor constant:-14],
  [all.topAnchor constraintEqualToAnchor:card.contentView.topAnchor constant:18],[all.bottomAnchor constraintEqualToAnchor:card.contentView.bottomAnchor constant:-16],
  [all.leadingAnchor constraintEqualToAnchor:card.contentView.leadingAnchor constant:18],[all.trailingAnchor constraintEqualToAnchor:card.contentView.trailingAnchor constant:-18]]];
 _window=window;window.hidden=NO;[root.view layoutIfNeeded];
 card.alpha=0;card.transform=CGAffineTransformMakeScale(.94,.94);
 [UIView animateWithDuration:.28 delay:0 usingSpringWithDamping:.85 initialSpringVelocity:0 options:0 animations:^{card.alpha=1;card.transform=CGAffineTransformIdentity;} completion:nil];
}
- (void)openTapped{void(^open)(void)=_open;[self close];if(open)open();}
- (void)clearTapped{MBXBLClear(YES,_log);MBXBLClear(NO,_log);void(^changed)(void)=_changed;if(changed)changed();[self close];}
- (void)close{
 MBXShieldPopoutWindow *window=_window;if(!window)return;_window=nil;
 [UIView animateWithDuration:.18 animations:^{window.card.alpha=0;window.card.transform=CGAffineTransformMakeScale(.96,.96);window.alpha=0;} completion:^(BOOL done){(void)done;window.hidden=YES;}];
}
@end
