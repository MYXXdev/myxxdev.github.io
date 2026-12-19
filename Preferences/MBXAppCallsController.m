#import "MBXMenuBase.h"
#import "MBXDesign.h"
#import "../Shared/MBXConnectivity.h"
#import "../Shared/MBXFirewallStore.h"
#import "../Shared/MBXFirewallList.h"
#import <objc/message.h>
#import <notify.h>
// Extras > Block VoIP Calls. One switch per installed app that can place calls over the internet. A chosen app's incoming calls are
// declined by the same call engine that handles Private Calls (Companions/MBXPrivateCalls/PCCall.m), which reads the list from the Call Blocking's
// own file. Off by default, incoming calls only, never emergency calls, and the Call Blocking switch must be on. Phone calls, FaceTime and Wi-Fi
// Calling are never touched by this list.
#define MBX_APPCALLS_KEY @"FirewallAppCalls"
@interface MBXFWAppCallsController : MBXMenuBase
@property(nonatomic,strong) NSArray<NSDictionary *> *apps;
@property(nonatomic,strong) NSMutableSet<NSString *> *chosen;
@property(nonatomic,assign) BOOL loading;
@end
static NSString *MBXAppCallsFile(void){return MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.firewall.plist");}
// Messaging and calling apps people commonly use. They are listed when installed even if iOS does not report the voice-over-IP capability.
static NSArray<NSString *> *MBXAppCallsKnown(void){return @[@"net.whatsapp.WhatsApp",@"ph.telegra.Telegraph",@"com.facebook.Messenger",@"com.toyopagroup.picaboo",@"org.whispersystems.signal",@"com.viber",@"com.hammerandchisel.discord",@"com.skype.skype",@"com.microsoft.skype.teams",@"us.zoom.videomeetings",@"com.google.Meet",@"jp.naver.line",@"com.tencent.xin",@"com.burbn.instagram",@"com.google.Duo"];}
static BOOL MBXAppCallsEligible(NSString *bundle,id proxy){
 if(!bundle.length||[bundle hasPrefix:@"com.apple."]||[bundle hasPrefix:@"one.myxxdev."]||[bundle hasPrefix:@"net.myxxdev."])return NO;
 NSString *type=[proxy respondsToSelector:NSSelectorFromString(@"applicationType")]?[proxy valueForKey:@"applicationType"]:nil;
 if([type isKindOfClass:NSString.class]&&![type isEqual:@"User"])return NO; // App Store apps only, no system internals
 if([MBXAppCallsKnown() containsObject:bundle])return YES;
 id modes=[proxy respondsToSelector:NSSelectorFromString(@"UIBackgroundModes")]?[proxy valueForKey:@"UIBackgroundModes"]:nil;
 return [modes isKindOfClass:NSArray.class]&&[modes containsObject:@"voip"];
}
static UIImage *MBXAppCallsIcon(NSString *bundle){
 Class ui=UIImage.class;SEL sel=NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");if(![ui respondsToSelector:sel])return nil;
 CGFloat scale=UIScreen.mainScreen.scale;UIImage *raw=((UIImage *(*)(id,SEL,id,int,CGFloat))objc_msgSend)(ui,sel,bundle,2,scale);if(!raw)return nil;
 UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat preferredFormat];format.scale=scale;format.opaque=NO;
 return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(34,34) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context){(void)context;[raw drawInRect:CGRectMake(0,0,34,34)];}];
}
@implementation MBXFWAppCallsController
- (NSString *)heroEyebrow{return nil;}
- (NSString *)heroTitle{return @"Block VoIP Calls";}
- (NSString *)heroDetail{return @"Decline incoming calls that come in through an app, like WhatsApp or Messenger.";}
- (void)rebuildMenu{
 self.title=@"Block VoIP Calls";
 NSArray *list=[[NSDictionary dictionaryWithContentsOfFile:MBXAppCallsFile()] objectForKey:MBX_APPCALLS_KEY];
 self.chosen=[NSMutableSet set];if([list isKindOfClass:NSArray.class])for(id b in list)if([b isKindOfClass:NSString.class])[self.chosen addObject:b];
 [self.tableView reloadData];
}
- (void)viewDidLoad{[super viewDidLoad];self.apps=@[];[self loadApps];}
- (void)loadApps{
 self.loading=YES;__weak typeof(self) weak=self;[self.tableView reloadData];
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
  NSMutableArray *found=[NSMutableArray array];
  Class wsClass=NSClassFromString(@"LSApplicationWorkspace");id ws=[wsClass respondsToSelector:NSSelectorFromString(@"defaultWorkspace")]?((id(*)(id,SEL))objc_msgSend)(wsClass,NSSelectorFromString(@"defaultWorkspace")):nil;
  NSArray *all=[ws respondsToSelector:NSSelectorFromString(@"allInstalledApplications")]?((id(*)(id,SEL))objc_msgSend)(ws,NSSelectorFromString(@"allInstalledApplications")):nil;
  for(id proxy in [all isKindOfClass:NSArray.class]?all:@[]){
   NSString *bundle=[proxy respondsToSelector:NSSelectorFromString(@"applicationIdentifier")]?[proxy valueForKey:@"applicationIdentifier"]:nil;
   if(![bundle isKindOfClass:NSString.class]||!MBXAppCallsEligible(bundle,proxy))continue;
   NSString *name=[proxy respondsToSelector:NSSelectorFromString(@"localizedName")]?[proxy valueForKey:@"localizedName"]:nil;
   NSMutableDictionary *row=[@{@"bundle":bundle,@"label":[name isKindOfClass:NSString.class]&&name.length?name:bundle} mutableCopy];
   UIImage *icon=MBXAppCallsIcon(bundle);if(icon)row[@"icon"]=icon;[found addObject:row];
  }
  [found sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [a[@"label"] caseInsensitiveCompare:b[@"label"]];}];
  dispatch_async(dispatch_get_main_queue(),^{typeof(self) strong=weak;if(!strong)return;strong.apps=found;strong.loading=NO;[strong.tableView reloadData];});
 });
}
- (BOOL)showsPlaceholder{return self.loading||!self.apps.count;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table{return 1;}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section{return self.showsPlaceholder?1:(NSInteger)self.apps.count;}
- (NSString *)sectionHeaderTitle:(NSInteger)section{return @"APPS THAT CAN CALL";}
- (NSString *)sectionFooterTitle:(NSInteger)section{return @"A chosen app’s incoming calls are declined, even when it is closed or the phone is locked. Outgoing calls, phone calls, FaceTime and emergency calls are never touched. Works only while the Call Blocking is on. An app that shows its own call screen without telling iOS about the call cannot be stopped this way.";}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path{
 MBXPrismCell *cell=[MBXPrismCell cellForTable:table];
 if(self.showsPlaceholder){
  cell.mybTitleLabel.text=self.loading?@"Looking for apps...":@"No calling apps found";
  cell.mybDetailLabel.text=self.loading?@"Reading your installed apps":@"Apps that place calls over the internet appear here";
  cell.mybIconView.image=[UIImage systemImageNamed:self.loading?@"hourglass":@"magnifyingglass"];cell.tone=MBXToneSlate;cell.selectionStyle=UITableViewCellSelectionStyleNone;
 }else{
  NSDictionary *app=self.apps[path.row];BOOL on=[self.chosen containsObject:app[@"bundle"]];
  cell.mybTitleLabel.text=app[@"label"];cell.mybTitleLabel.numberOfLines=2;cell.mybDetailLabel.text=nil;
  cell.mybIconView.image=[UIImage systemImageNamed:on?@"phone.down.fill":@"phone"];cell.tone=on?MBXToneRose:MBXToneSlate;
  if(app[@"icon"])cell.mybAppIcon=app[@"icon"];
  MBXPrismSwitch *toggle=[MBXPrismSwitch new];toggle.key=app[@"bundle"];toggle.on=on;toggle.onTintColor=MBXAccent();[toggle addTarget:self action:@selector(changeApp:) forControlEvents:UIControlEventValueChanged];
  toggle.accessibilityLabel=[NSString stringWithFormat:@"Block incoming calls from %@",app[@"label"]];cell.mybAccessoryView=toggle;
 }
 [cell refreshContent];return cell;
}
- (void)changeApp:(MBXPrismSwitch *)toggle{
 NSString *bundle=toggle.key;if(!bundle.length)return;
 NSMutableSet *next=[self.chosen mutableCopy];if(toggle.on)[next addObject:bundle];else [next removeObject:bundle];
 NSArray *list=[next.allObjects sortedArrayUsingSelector:@selector(compare:)];
 if(!MBXFWSettingsWrite(MBXAppCallsFile(),@{MBX_APPCALLS_KEY:list})){[toggle setOn:!toggle.on animated:YES];MBXMessage(self,@"Couldn’t Save",@"Your previous choice is unchanged.");return;}
 self.chosen=next;notify_post(MBX_FW_NOTIFY);MBXFWLPublish(MBXAppCallsFile());
 NSUInteger row=[self.apps indexOfObjectPassingTest:^BOOL(NSDictionary *a,NSUInteger i,BOOL *stop){(void)i;(void)stop;return [a[@"bundle"] isEqual:bundle];}];
 if(row!=NSNotFound){MBXPrismCell *cell=(MBXPrismCell *)[self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:(NSInteger)row inSection:0]];if([cell isKindOfClass:MBXPrismCell.class]){cell.tone=toggle.on?MBXToneRose:MBXToneSlate;cell.mybIconView.image=[UIImage systemImageNamed:toggle.on?@"phone.down.fill":@"phone"];[cell refreshContent];}}
}
@end
