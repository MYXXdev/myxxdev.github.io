#pragma once
// Shared by several Settings pages: a row of choice buttons inside a card, a small "i" in the card's top right corner that opens a themed popup,
// and the Redirect Protection level (Off, Standard, Advanced) kept in the same preferences file the two old switches used.
#import "MBXMenuBase.h"
#import "MBXDesign.h"
#import "../Shared/MBXWebsiteRules.h"
#import "../Shared/MBXRedirectPolicy.h"
#import <notify.h>
#import "../Shared/MBXClearBlur.h"
#define MBX_CHOICE_LINE_TAG 9187
#define MBX_CHOICE_INFO_TAG 9188
// Removes anything a reused cell still carries from an earlier row.
static inline void MBXClearChoiceViews(MBXPrismCell *cell){
 UIView *panel=[cell mybPanelView];if(panel)for(UIView *v in panel.subviews.copy)if(v.tag==MBX_CHOICE_INFO_TAG)[v removeFromSuperview];
 UIView *words=cell.mybDetailLabel.superview;
 if([words isKindOfClass:UIStackView.class])for(UIView *v in [(UIStackView *)words arrangedSubviews].copy)if(v.tag==MBX_CHOICE_LINE_TAG){[(UIStackView *)words removeArrangedSubview:v];[v removeFromSuperview];}
}
// choices: @{@"title":NSString,@"on":@(BOOL),@"handler":void(^)(void),@"star":@(BOOL) optional,@"gear":void(^)(void) optional}
static inline void MBXAddChoiceButtons(MBXPrismCell *cell,NSArray<NSDictionary *> *choices,MBXTone tone){
 UIStackView *words=(UIStackView *)cell.mybDetailLabel.superview;if(![words isKindOfClass:UIStackView.class])return;
 UIStackView *line=[UIStackView new];line.axis=UILayoutConstraintAxisHorizontal;line.distribution=UIStackViewDistributionFillEqually;line.spacing=8;line.tag=MBX_CHOICE_LINE_TAG;
 [line.heightAnchor constraintEqualToConstant:36].active=YES;
 UIColor *tint=MBXToneColor(tone);
 for(NSDictionary *choice in choices){
  BOOL on=[choice[@"on"] boolValue];void(^handler)(void)=choice[@"handler"];NSString *title=choice[@"title"];
  UIButton *button=[UIButton buttonWithType:UIButtonTypeCustom];
  button.layer.cornerRadius=17;button.layer.cornerCurve=kCACornerCurveContinuous;button.layer.borderWidth=0;
  button.backgroundColor=on?[tint colorWithAlphaComponent:.30]:[UIColor colorWithWhite:1 alpha:.07];MBXPressable(button);
  button.titleLabel.font=MBXFont(13,UIFontWeightSemibold);button.titleLabel.adjustsFontSizeToFitWidth=YES;button.titleLabel.minimumScaleFactor=.75;button.titleLabel.lineBreakMode=NSLineBreakByClipping;
  [button setTitle:title forState:UIControlStateNormal];[button setTitleColor:on?tint:MBXMuted() forState:UIControlStateNormal];
  button.accessibilityLabel=title;if(on)button.accessibilityTraits|=UIAccessibilityTraitSelected;
  [button addAction:[UIAction actionWithHandler:^(__kindof UIAction *action){(void)action;if(handler)handler();}] forControlEvents:UIControlEventTouchUpInside];
  // A small settings gear inside the button, for a choice that has its own settings (noXXX and its PIN).
  id gearValue=choice[@"gear"];void(^gearHandler)(void)=[gearValue isKindOfClass:NSNull.class]?nil:gearValue;
  if(gearHandler){
   UIButton *gear=[UIButton buttonWithType:UIButtonTypeCustom];gear.translatesAutoresizingMaskIntoConstraints=NO;gear.tintColor=on?tint:MBXMuted();
   [gear setImage:[UIImage systemImageNamed:@"gearshape.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
   gear.accessibilityLabel=[title stringByAppendingString:@" settings"];
   [gear addAction:[UIAction actionWithHandler:^(__kindof UIAction *action){(void)action;gearHandler();}] forControlEvents:UIControlEventTouchUpInside];
   [button addSubview:gear];[NSLayoutConstraint activateConstraints:@[[gear.trailingAnchor constraintEqualToAnchor:button.trailingAnchor constant:-2],[gear.centerYAnchor constraintEqualToAnchor:button.centerYAnchor],[gear.widthAnchor constraintEqualToConstant:28],[gear.heightAnchor constraintEqualToConstant:34]]];
  }
  [line addArrangedSubview:button];
 }
 [words addArrangedSubview:line];[words setCustomSpacing:8 afterView:cell.mybDetailLabel];
}
// A labelled switch line inside a card, under the choice buttons (for example "Also block community reports").
static inline void MBXAddToggleLine(MBXPrismCell *cell,NSString *title,BOOL on,MBXTone tone,void(^handler)(BOOL on)){
 UIStackView *words=(UIStackView *)cell.mybDetailLabel.superview;if(![words isKindOfClass:UIStackView.class])return;
 UILabel *label=[UILabel new];label.text=title;label.font=MBXFont(13,UIFontWeightSemibold);label.textColor=MBXMuted();label.numberOfLines=2;
 MBXPrismSwitch *toggle=[MBXPrismSwitch new];toggle.on=on;toggle.onTintColor=MBXToneColor(tone);toggle.accessibilityLabel=title;
 __weak MBXPrismSwitch *weakToggle=toggle;
 [toggle addAction:[UIAction actionWithHandler:^(__kindof UIAction *action){(void)action;if(handler&&weakToggle)handler(weakToggle.on);}] forControlEvents:UIControlEventValueChanged];
 [label setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];[toggle setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
 UIStackView *line=[[UIStackView alloc] initWithArrangedSubviews:@[label,toggle]];line.axis=UILayoutConstraintAxisHorizontal;line.alignment=UIStackViewAlignmentCenter;line.spacing=10;line.tag=MBX_CHOICE_LINE_TAG;
 UIView *last=words.arrangedSubviews.lastObject;if(last)[words setCustomSpacing:10 afterView:last];
 [words addArrangedSubview:line];
}
// A small "i" inside the card's top right corner. The handler normally shows MBXMessage.
static inline void MBXAttachInfoButton(MBXPrismCell *cell,NSString *label,MBXTone tone,void(^handler)(void)){
 UIView *panel=[cell mybPanelView];if(!panel)return;
 for(UIView *v in panel.subviews.copy)if(v.tag==MBX_CHOICE_INFO_TAG)[v removeFromSuperview];
 UIButton *info=[UIButton buttonWithType:UIButtonTypeSystem];info.tag=MBX_CHOICE_INFO_TAG;info.translatesAutoresizingMaskIntoConstraints=NO;
 [info setImage:[UIImage systemImageNamed:@"info.circle" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightRegular]] forState:UIControlStateNormal];
 info.tintColor=[MBXToneColor(tone) colorWithAlphaComponent:.85];info.accessibilityLabel=label;
 [info addAction:[UIAction actionWithHandler:^(__kindof UIAction *action){(void)action;if(handler)handler();}] forControlEvents:UIControlEventTouchUpInside];
 [panel addSubview:info];
 [NSLayoutConstraint activateConstraints:@[[info.topAnchor constraintEqualToAnchor:panel.topAnchor constant:6],[info.trailingAnchor constraintEqualToAnchor:panel.trailingAnchor constant:-8],[info.widthAnchor constraintEqualToConstant:28],[info.heightAnchor constraintEqualToConstant:28]]];
}
// ---- Redirect Protection levels --------------------------------------------------------------------------------------------------------
// 0 Off, 1 Standard (asks when an app opens the App Store by itself), 2 Advanced (Standard, plus asks before links open other apps and background requests).
static inline NSString *MBXRedirectPrefsFile(void){return MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.safariguard.plist");}
static inline int MBXRedirectLevel(void){
 NSDictionary *s=[NSDictionary dictionaryWithContentsOfFile:MBXRedirectPrefsFile()]?:@{};
 return MBXRedirectAskOtherApps(s)?2:(MBXRedirectAskAppStore(s)?1:0);
}
static inline BOOL MBXRedirectSetLevel(int level){
 NSMutableDictionary *s=[[NSDictionary dictionaryWithContentsOfFile:MBXRedirectPrefsFile()] mutableCopy]?:[NSMutableDictionary dictionary];
 MBXRedirectSetAskAppStore(s,level>=1);MBXRedirectSetAskOtherApps(s,level>=2);  // the store switch first: setting the other one rewrites both keys from what is in effect
 if(![s writeToFile:MBXRedirectPrefsFile() atomically:YES])return NO;
 notify_post("one.myxxdev.mybloxx.safariguard.changed");return YES;
}
static inline NSString *MBXRedirectLevelDetail(void){
 int level=MBXRedirectLevel();
 (void)level;return @"Asks before apps open the App Store or other apps.";
}
static inline void MBXShowRedirectInfo(UIViewController *owner){
 MBXMessage(owner,@"How Redirect Protection Works",@"Some apps and links try to open the App Store or another app without being asked. Redirect Protection stops them and asks you first.\n\nStandard Protection\nAsks when an app opens the App Store by itself. Opening the App Store from your Home Screen works as normal.\n\nAdvanced Protection\nEverything in Standard, plus it asks when a link in one app opens a different app. It can also ask about background services that reach for things like your location.\n\nTap a level again to turn it off. Calls, Settings and the lock screen are never interrupted.");
}
static inline void MBXChooseRedirectLevel(UIViewController *owner,int wanted,void(^done)(void)){
 int current=MBXRedirectLevel();int target=(current==wanted)?0:wanted;
 void(^apply)(void)=^{
  if(!MBXRedirectSetLevel(target)){MBXComplete(owner,NO,@"Couldn’t save",@"Your previous setting is kept.");}
  if(done)done();
 };
 if(target==2){
  MBXConfirmWithButton(owner,@"Turn On Advanced Protection?",@"Advanced Protection takes a little while to teach your iPhone what you want and don’t want. At first you will be asked about a lot of things.\n\nEach time, choose Always Allow or Always Block. MYbloXX® One. remembers every answer, so the questions fade away as it learns your preferences.",@"Turn On",apply);
  return;
 }
 apply();
}
// The pop-up blocking switch on the main screen (the same file Pop-Up Control reads).
static inline BOOL MBXPopupsOn(void){return [[[NSDictionary dictionaryWithContentsOfFile:MBXRedirectPrefsFile()] objectForKey:@"BlockPopups"] boolValue];}
static inline BOOL MBXPopupsSet(BOOL on){
 NSMutableDictionary *s=[[NSDictionary dictionaryWithContentsOfFile:MBXRedirectPrefsFile()] mutableCopy]?:[NSMutableDictionary dictionary];
 s[@"BlockPopups"]=@(on);if(![s writeToFile:MBXRedirectPrefsFile() atomically:YES])return NO;
 notify_post("one.myxxdev.mybloxx.safariguard.changed");return YES;
}
