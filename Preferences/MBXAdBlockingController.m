#import <objc/runtime.h>
#import <objc/message.h>
#import "MBXMenuBase.h"
#import "MBXChoiceUI.h"
#import "MBXTips.h"
#import "MBXDesign.h"
#import "../Shared/MBXModeNames.h"
#import "../Shared/MBXOptions.h"
#import "../Shared/MBXModeCatalog.h"
#import "../Shared/MBXActivityLog.h"
extern void MBXPinPopup(UIViewController *host);
extern NSArray *MBXActivityRecentSections(void);
extern void MBXActivityDecorateCell(UITableViewCell *cell,NSDictionary *row);
extern void MBXActivityOpenApp(UINavigationController *nav,NSString *name);
// Ad Blocking: its own page. Blocking Mode as buttons, then the rules and the in-app blocking that used to open under the old drop-down.
@interface MBXAdBlockingController : MBXMenuBase @property(nonatomic,strong) NSArray<UILabel *> *tileValues;@property(nonatomic,strong) NSNumber *noXXXAsked;@property(nonatomic,assign) BOOL pendingXXX; @end
@implementation MBXAdBlockingController
- (NSString *)heroTitle{return @"Ad Blocking";}
- (NSString *)heroDetail{return @"Blocks ads and trackers in websites, apps and the network. The on/off switch is on the main screen.";}
- (NSString *)currentMode{
 NSDictionary *state=[NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/State.plist")]?:@{};
 return MBXMigrateModeID(state[@"mode"])?:@"Default";
}
// Blocked, Allowed and Activity: what the last 24 hours looked like. Each tile opens the same screens the Activity page uses, so the numbers match everywhere.
- (UIView *)makeHero{
 NSArray *specs=@[@{@"label":@"Blocked",@"tone":@(MBXToneRose),@"symbol":@"xmark.circle.fill"},@{@"label":@"Allowed",@"tone":@(MBXToneGreen),@"symbol":@"checkmark.circle.fill"},@{@"label":@"Activity",@"tone":@(MBXToneViolet),@"symbol":@"waveform.path.ecg"}];
 NSArray *values=nil;UISegmentedControl *segment=nil;
 UIView *hero=MBXStatHero(@"nosign",MBXToneViolet,self.heroTitle,self.heroDetail,specs,@[],-1,self,@selector(tileTapped:),@selector(rebuildMenu),&values,&segment);
 self.tileValues=values;return hero;
}
- (void)updateTiles{
 NSArray *hosts=MBXActivityList(MBXActivityFile(),MBXShieldWall());NSInteger b=0,a=0;
 MBXActivityTotals(hosts,&b,&a,NULL);
 NSArray *numbers=@[@(b),@(a),@(b+a)];
 for(NSUInteger i=0;i<self.tileValues.count&&i<numbers.count;i++)MBXCountUp(self.tileValues[i],[numbers[i] integerValue]);
}
- (void)tileTapped:(UITapGestureRecognizer *)tap{
 if(tap.state!=UIGestureRecognizerStateEnded)return;
 MBXPressPulse(tap.view);[[UIImpactFeedbackGenerator new] impactOccurred];
 NSInteger index=tap.view.tag-1000;
 Class page=NSClassFromString(index==2?@"MBXActivityController":@"MBXActivityDomainsController");UIViewController *vc=page?[page new]:nil;if(!vc)return;
 if(index!=2)[vc setValue:@(index==1) forKey:@"allowed"];
 [self.navigationController pushViewController:vc animated:YES];
}
- (void)viewWillAppear:(BOOL)animated{
 [super viewWillAppear:animated];[self rebuildMenu];
 if(self.pendingXXX){   // back from the PIN page after choosing to set one up: now turn noXXX on
  self.pendingXXX=NO;NSArray *now=MBXOptionsForModeID([self currentMode])?:@[];
  if(![now containsObject:@"blockXXX"])dispatch_async(dispatch_get_main_queue(),^{[self toggleOption:@"blockXXX"];});
 }
}
- (BOOL)pinIsOn{return [[NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/PinState.plist")][@"enabled"] boolValue];}
- (void)openPinPage{MBXPinPopup(self);}
- (void)rebuildMenu{
 self.title=@"Ad Blocking";
 self.menuSections=@[
  @{@"title":@"BLOCKING MODE",@"rows":@[
   @{@"title":@"Blocking Mode",@"detail":[[@"Mode: " stringByAppendingString:MBXModeDisplay([self currentMode])] stringByAppendingString:@"."],@"icon":@"line.3.horizontal.decrease.circle",@"accent":@YES,@"tone":@(MBXToneViolet),@"modeButtons":@YES}],
   @"footer":@"Default is always on. The other options add more blocking, and you can combine them. We suggest blockAdSense. It can stop Facebook and Messenger from signing in."},
  @{@"title":@"RULES AND APPS",@"rows":@[
   @{@"title":@"Custom Rules",@"detail":@"Allow or block websites, phone-wide.",@"icon":@"list.bullet.rectangle",@"page":@"MBXRulesController",@"action":@"openPage"},
   @{@"title":@"In-App Ad Blocking",@"detail":@"Hide ads inside supported apps.",@"icon":@"nosign",@"page":@"MBXInAppAdsController",@"action":@"openPage"}]}];
 self.menuSections=[self.menuSections arrayByAddingObjectsFromArray:MBXActivityRecentSections()];
 [self.tableView reloadData];[self updateTiles];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];
 if([row[@"action"] isEqual:@"app"]){[t deselectRowAtIndexPath:p animated:YES];MBXActivityOpenApp(self.navigationController,row[@"title"]);return;}
 [super tableView:t didSelectRowAtIndexPath:p];
}
- (void)openModeInfo{
 NSMutableArray *parts=[NSMutableArray array];
 for(NSDictionary *m in MBXModeTable())[parts addObject:[NSString stringWithFormat:@"%@\n%@",MBXModeName(m[@"mode"]),m[@"long"]?:m[@"short"]?:@""]];
 [parts addObject:[NSString stringWithFormat:@"★ %@ is the recommended mode.",MBXModeName(@"blockAdSense")]];
 MBXMessage(self,@"What Each Mode Does",[parts componentsJoinedByString:@"\n\n"]);
}
- (void)toggleOption:(NSString *)option{
 if(self.busy||!option)return;
 NSArray *chosen=MBXOptionsForModeID([self currentMode])?:@[];
 if([option isEqual:@"Default"]){[self selectMode:@"Default" warnFor:nil];return;}
 NSMutableSet *next=[NSMutableSet setWithArray:chosen];BOOL adding=![next containsObject:option];
 if(adding)[next addObject:option];else [next removeObject:option];
 // Turning noXXX on offers a PIN first, once per attempt: set one up now, or turn it on without one.
 if(adding&&[option isEqual:@"blockXXX"]&&![self pinIsOn]&&![self.noXXXAsked boolValue]){
  __weak typeof(self) weakSelf=self;self.noXXXAsked=@YES;
  MBXShieldChoice(self,@"Protect noXXX With a PIN?",@"A four-digit PIN means noXXX cannot be turned off, and protection cannot be weakened, without it. You can set it up now, or change it later with the small gear on the noXXX button.",@[],@"lock.fill",1,@[
   @{@"title":@"Set Up PIN",@"style":@"primary",@"handler":^{weakSelf.pendingXXX=YES;[weakSelf openPinPage];}},
   @{@"title":@"Turn On Without a PIN",@"style":@"secondary",@"handler":^{[weakSelf toggleOption:@"blockXXX"];}},
   @{@"title":@"Cancel",@"style":@"cancel",@"handler":^{weakSelf.noXXXAsked=nil;}}]);
  return;
 }
 self.noXXXAsked=nil;
 [self selectMode:MBXModeIDForOptions(next) warnFor:adding?option:nil];
}
- (void)selectMode:(NSString *)mode warnFor:(NSString *)added{
 if(self.busy||!mode)return;
 __weak typeof(self) weak=self;
 void(^apply)(void)=^{[weak runHelper:@[@"selectmode",mode] completion:^(__unused int rc){[weak rebuildMenu];}];};
 if(!added||[mode isEqual:@"Default"]||[mode isEqual:[self currentMode]]){apply();return;}
 NSString *warning=MBXModeWarning(added,NO);
 [self confirm:[NSString stringWithFormat:@"Switch to %@?",MBXModeDisplay(mode)] message:warning?:@"This configuration adds more blocking. Some websites or app features may no longer work. You can return to Default at any time." action:apply];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 MBXPrismCell *cell=(MBXPrismCell *)[super tableView:t cellForRowAtIndexPath:p];
 if(![cell isKindOfClass:MBXPrismCell.class])return cell;
 MBXClearChoiceViews(cell);
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];
 MBXActivityDecorateCell(cell,row);
 if(!row[@"modeButtons"])return cell;
 [cell refreshContent];
 NSArray *table=MBXModeTable();NSArray *chosen=MBXOptionsForModeID([self currentMode])?:@[];
 BOOL validDefault=!chosen.count&&MBXModeIDValid([self currentMode]);
 __weak typeof(self) weak=self;
 for(NSUInteger start=0;start<table.count;start+=3){
  NSMutableArray *choices=[NSMutableArray array];
  for(NSUInteger i=start;i<MIN(table.count,start+3);i++){
   NSString *mode=table[i][@"mode"];BOOL isDefault=[mode isEqual:@"Default"];
   BOOL on=isDefault?(validDefault||chosen.count>0):[chosen containsObject:mode];
   NSMutableDictionary *choice=[@{@"title":MBXModeName(mode),@"on":@(on),@"star":@([mode isEqual:@"blockAdSense"]),@"handler":^{[weak toggleOption:mode];}} mutableCopy];
   if([mode isEqual:@"blockXXX"])choice[@"gear"]=^{[weak openPinPage];};
   [choices addObject:choice];
  }
  MBXAddChoiceButtons(cell,choices,MBXToneViolet);
 }
 MBXAttachInfoButton(cell,@"What each blocking mode does",MBXToneViolet,^{[weak openModeInfo];});
 return cell;
}
@end
