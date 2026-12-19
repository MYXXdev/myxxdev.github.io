#import "MBXTips.h"
#import "MBXDesign.h"
#define MBX_SHEET_CLASS MBXSettingsTipSheet
#import "../Shared/MBXShieldSheet.h"

static NSString *TipsFile(void){return MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.tips.plist");}
static BOOL Showing;

void MBXTipShowOnce(UIViewController *host,NSString *key,NSString *heading,NSString *message,NSString *symbol){
 if(Showing||!key.length||!host.view.window||host.presentedViewController)return;
 NSDictionary *dismissed=[NSDictionary dictionaryWithContentsOfFile:TipsFile()][@"Dismissed"];
 if([dismissed[key] boolValue])return;
 Showing=YES;
 MBXSettingsTipSheet *sheet=[MBXSettingsTipSheet new];
 sheet.heading=heading;sheet.message=message;sheet.symbol=symbol.length?symbol:@"lightbulb.fill";sheet.tone=MBXShieldAccent();
 sheet.dismissOnBackdrop=NO; // dismissed only by the button, so a tip that was not read is not counted as read
 sheet.actions=@[[MBXShieldAction title:@"Got It" detail:nil style:MBXShieldActionPrimary handler:^{
  NSMutableDictionary *tips=[([NSDictionary dictionaryWithContentsOfFile:TipsFile()]?:@{}) mutableCopy];
  NSMutableDictionary *seen=[([tips[@"Dismissed"] isKindOfClass:NSDictionary.class]?tips[@"Dismissed"]:@{}) mutableCopy];
  seen[key]=@YES;tips[@"Dismissed"]=seen;[tips writeToFile:TipsFile() atomically:YES];
 }]];
 sheet.onGone=^{Showing=NO;};
 if(![MBXSettingsTipSheet present:sheet from:host completion:nil])Showing=NO;
}

void MBXShieldChoice(UIViewController *host,NSString *heading,NSString *message,NSArray<NSArray<NSString *> *> *facts,NSString *symbol,NSInteger tone,NSArray<NSDictionary *> *actions){
 if(!host.view.window)return;
 UIViewController *top=host;while(top.presentedViewController&&!top.presentedViewController.isBeingDismissed)top=top.presentedViewController;
 MBXSettingsTipSheet *sheet=[MBXSettingsTipSheet new];
 sheet.heading=heading;sheet.message=message;sheet.facts=facts;sheet.symbol=symbol.length?symbol:@"hand.raised.fill";
 sheet.tone=tone==1?MBXShieldPositive():tone==2?MBXShieldWarning():MBXShieldAccent();
 NSMutableArray *built=[NSMutableArray array];BOOL hasCancel=NO;
 for(NSDictionary *a in actions){
  NSString *style=a[@"style"];MBXShieldActionStyle s=[style isEqual:@"primary"]?MBXShieldActionPrimary:[style isEqual:@"destructive"]?MBXShieldActionDestructive:[style isEqual:@"cancel"]?MBXShieldActionCancel:MBXShieldActionSecondary;
  if(s==MBXShieldActionCancel)hasCancel=YES;
  MBXShieldAction *action=[MBXShieldAction title:a[@"title"] detail:a[@"detail"] style:s handler:a[@"handler"]];action.result=a[@"result"];[built addObject:action];
 }
 sheet.actions=built;sheet.dismissOnBackdrop=hasCancel||built.count<=1;
 [MBXSettingsTipSheet present:sheet from:top completion:nil];
}

BOOL MBXTipsReplay(void){
 NSMutableDictionary *tips=[([NSDictionary dictionaryWithContentsOfFile:TipsFile()]?:@{}) mutableCopy];
 [tips removeObjectForKey:@"Dismissed"];
 tips[@"ReplayCount"]=@(MAX([tips[@"ReplayCount"] integerValue]+1,(NSInteger)[[NSDate date] timeIntervalSince1970]));
 return [tips writeToFile:TipsFile() atomically:YES];
}
