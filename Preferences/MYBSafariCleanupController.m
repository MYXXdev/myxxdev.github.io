#import "MYBMenuBase.h"
#import "MYBDesign.h"
#import "MYBTips.h"
#import "../Shared/MYBConnectivity.h"
#import "../Shared/MYBCleanupRules.h"
#import <notify.h>
// Safari Cleanup: hides named page clutter in Safari. Every switch starts OFF. It only hides things (it never presses Accept for you), it is separate from
// pop-up permissions, redirects and phone-wide domain rules, and it has two ways out for a page that needs its own banner: Pause and a per-site exception.
static NSString *CleanupFile(void){return MYBMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.cleanup.plist");}
// What Safari itself reported: its own preferences domain first (always writable by Safari), then the status file.
static NSDictionary *CleanupStatus(void){
 CFPreferencesAppSynchronize(CFSTR("com.apple.mobilesafari"));
 id value=CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("MYBCleanupStatus"),CFSTR("com.apple.mobilesafari")));
 if([value isKindOfClass:NSDictionary.class]&&[value count])return value;
 return [NSDictionary dictionaryWithContentsOfFile:MYBMobileFile(@"/var/mobile/Library/MYbloXXOne/CleanupStatus.plist")];
}
@interface MYBSafariCleanupController:MYBMenuBase
@property(nonatomic,assign) BOOL cleanupExpanded; // in memory only, like AdTrax and SleepTrax: every launch starts collapsed
@end
@implementation MYBSafariCleanupController
- (NSString *)heroTitle{return @"Safari Cleanup";}
- (NSString *)heroDetail{return @"Hide cookie banners and other clutter in Safari. It only hides; it never clicks Accept for you.";}
- (NSDictionary *)config{return [NSDictionary dictionaryWithContentsOfFile:CleanupFile()]?:@{};}
- (BOOL)saveConfig:(NSDictionary *)config{BOOL ok=[config writeToFile:CleanupFile() atomically:YES];if(ok)notify_post("one.myxxdev.mybloxx.cleanup.changed");return ok;}
- (BOOL)anyCleanupOn{NSDictionary *config=self.config;return MYBCleanupFlag(config,@"CleanupCookies")||MYBCleanupFlag(config,@"CleanupOpenInApp")||MYBCleanupFlag(config,@"CleanupChat")||MYBCleanupFlag(config,@"CleanupNewsletter");}
- (NSString *)statusLine{
 NSDictionary *status=CleanupStatus();NSDictionary *config=self.config;
 if(![self anyCleanupOn])return @"Everything is off";
 if(MYBCleanupPaused(config,NSDate.date.timeIntervalSince1970))return @"Paused";
 if(!status.count)return @"Waiting for Safari. Open Safari once, then come back.";
 NSString *state=status[@"state"];
 if([state isEqual:@"active"])return [NSString stringWithFormat:@"Active in Safari · %@ rules",status[@"rules"]?:@"built-in"];
 if([state isEqual:@"rejected-kept-previous"])return @"The last rule change was refused by Safari. The previous working rules are kept.";
 return @"Safari has not applied your latest change yet. Reopen Safari.";
}
// Collapsed, Safari Cleanup is one purple bar like AdTrax and SleepTrax: the master switch turns every hide-rule
// below on or off together, and the chevron reveals the four individual switches, Pause and Site Exceptions.
- (NSArray *)cleanupSections{
 NSDictionary *config=self.config;double now=NSDate.date.timeIntervalSince1970;BOOL paused=MYBCleanupPaused(config,now);
 BOOL any=[self anyCleanupOn];
 NSMutableArray *sections=[NSMutableArray arrayWithObject:
  @{@"title":@"SAFARI CLEANUP",@"rows":@[
   @{@"title":@"Safari Cleanup",@"detail":any?[self statusLine]:@"Hides cookie banners, chat bubbles and more",@"icon":@"checkmark.shield.fill",@"accent":@YES,@"tone":@(MYBToneViolet),@"cleanupBar":@YES}],
   @"footer":@"Hides known page clutter in Safari. It only hides; it never accepts or rejects anything for you."}];
 if(self.cleanupExpanded){
  NSArray *exceptions=MYBCleanupExceptions(config);
  NSMutableArray *exRows=[NSMutableArray arrayWithObject:@{@"title":@"Add Site Exception",@"detail":@"Cleanup stays off on this site and its subdomains",@"icon":@"plus.circle.fill",@"accent":@YES,@"tone":@(MYBToneGreen),@"action":@"addException"}];
  for(NSString *host in exceptions)[exRows addObject:@{@"title":host,@"detail":@"Cleanup is off here · tap to remove",@"icon":@"checkmark.circle",@"tone":@(MYBToneSlate),@"action":@"removeException"}];
  [sections addObjectsFromArray:@[
   @{@"title":@"HIDE",@"rows":@[
    @{@"title":@"Cookie Banners",@"detail":@"Hides known cookie notices. You are not accepting or rejecting anything.",@"icon":@"checkmark.shield.fill",@"accent":@YES,@"tone":@(MYBToneTeal),@"switch":@"CleanupCookies"},
    @{@"title":@"“Open in App” Banners",@"detail":@"Hides banners a website draws itself",@"icon":@"arrow.up.forward.app.fill",@"accent":@YES,@"tone":@(MYBToneBlue),@"switch":@"CleanupOpenInApp"},
    @{@"title":@"Chat Widgets",@"detail":@"Hides floating support chat bubbles",@"icon":@"bubble.left.fill",@"accent":@YES,@"tone":@(MYBToneViolet),@"switch":@"CleanupChat"},
    @{@"title":@"Newsletter Pop-Ups",@"detail":@"Hides known sign-up overlays",@"icon":@"envelope.badge.fill",@"accent":@YES,@"tone":@(MYBToneRose),@"switch":@"CleanupNewsletter"}],
    @"footer":@"Safari’s own app suggestion banner is not touched. Rules are narrow and named, so they cover known sites and may miss others."},
   @{@"title":@"IF A PAGE BREAKS",@"rows":@[
    @{@"title":paused?@"Resume Cleanup":@"Pause for 10 Minutes",@"detail":paused?@"Paused now":@"Turns cleanup off everywhere, then back on by itself",@"icon":paused?@"play.circle.fill":@"pause.circle.fill",@"accent":@YES,@"tone":@(MYBToneAmber),@"action":@"togglePause"}],
    @"footer":@"Reload the page after pausing. If a page is covered, cannot scroll or will not let you sign in or check out, pause cleanup and add an exception for that site."},
   @{@"title":@"SITE EXCEPTIONS",@"rows":exRows,@"footer":@"Exceptions include subdomains. Only Safari is covered; other browsers are not changed."}]];
 }
 return sections;
}
- (void)rebuildMenu{self.title=@"Safari Cleanup";self.menuSections=[self cleanupSections];[self.tableView reloadData];}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self rebuildMenu];}
- (NSIndexPath *)cleanupBarPath{
 for(NSUInteger s=0;s<self.menuSections.count;s++){NSArray *rows=self.menuSections[s][@"rows"];for(NSUInteger i=0;i<rows.count;i++)if(rows[i][@"cleanupBar"])return [NSIndexPath indexPathForRow:i inSection:s];}
 return nil;
}
- (void)toggleCleanup{self.cleanupExpanded=!self.cleanupExpanded;[self rebuildMenu];}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];NSString *key=row[@"switch"];MYBPrismCell *cell=[self cardForEntry:row table:t];
 if(row[@"cleanupBar"]){
  MYBPrismSwitch *toggle=[MYBPrismSwitch new];toggle.key=@"cleanup";toggle.onTintColor=MYBAccent();toggle.on=[self anyCleanupOn];toggle.accessibilityLabel=@"Safari Cleanup";
  [toggle addTarget:self action:@selector(masterToggled:) forControlEvents:UIControlEventValueChanged];
  UIImageView *chevron=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.down"]];
  chevron.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold];chevron.tintColor=[MYBMuted() colorWithAlphaComponent:.7];chevron.contentMode=UIViewContentModeScaleAspectFit;
  chevron.transform=self.cleanupExpanded?CGAffineTransformMakeRotation(M_PI):CGAffineTransformIdentity;
  UIView *box=[UIView new];chevron.translatesAutoresizingMaskIntoConstraints=NO;toggle.translatesAutoresizingMaskIntoConstraints=NO;[box addSubview:chevron];[box addSubview:toggle];
  [NSLayoutConstraint activateConstraints:@[
   [box.widthAnchor constraintEqualToConstant:84],[box.heightAnchor constraintEqualToConstant:44],
   [chevron.leadingAnchor constraintEqualToAnchor:box.leadingAnchor],[chevron.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],[chevron.widthAnchor constraintEqualToConstant:18],[chevron.heightAnchor constraintEqualToConstant:20],
   [toggle.trailingAnchor constraintEqualToAnchor:box.trailingAnchor],[toggle.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],[toggle.widthAnchor constraintEqualToConstant:56],[toggle.heightAnchor constraintEqualToConstant:44]]];
  cell.mybAccessoryView=box;cell.selectionStyle=UITableViewCellSelectionStyleDefault;
  cell.isAccessibilityElement=YES;cell.accessibilityTraits=UIAccessibilityTraitButton;cell.accessibilityLabel=@"Safari Cleanup";
  cell.accessibilityValue=[NSString stringWithFormat:@"%@, settings %@",toggle.on?@"On":@"Off",self.cleanupExpanded?@"shown":@"hidden"];
  cell.accessibilityHint=@"Double tap to show or hide Safari Cleanup’s settings.";
  [cell refreshContent];return cell;
 }
 if(key.length){MYBPrismSwitch *toggle=[MYBPrismSwitch new];toggle.key=key;toggle.onTintColor=MYBAccent();toggle.on=MYBCleanupFlag(self.config,key);[toggle addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];cell.mybAccessoryView=toggle;cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];}
 return cell;
}
- (void)masterToggled:(MYBPrismSwitch *)toggle{
 NSMutableDictionary *config=[self.config mutableCopy];
 for(NSString *key in @[@"CleanupCookies",@"CleanupOpenInApp",@"CleanupChat",@"CleanupNewsletter"])config[key]=@(toggle.on);
 if(![self saveConfig:config]){toggle.on=!toggle.on;MYBComplete(self,NO,@"Couldn’t save",@"Your previous setting is kept.");}
 [self rebuildMenu];
}
- (void)toggled:(MYBPrismSwitch *)toggle{
 NSMutableDictionary *config=[self.config mutableCopy];config[toggle.key]=@(toggle.on);
 if(![self saveConfig:config])MYBComplete(self,NO,@"Couldn’t save",@"Your previous setting is kept.");
 [self rebuildMenu];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];NSString *action=row[@"action"];
 if(row[@"cleanupBar"]){[t deselectRowAtIndexPath:p animated:YES];[self toggleCleanup];return;}
 if([row[@"page"] length]){[super tableView:t didSelectRowAtIndexPath:p];return;}   // Pop-Up Control and App Redirect Protection on Browser Controls
 [t deselectRowAtIndexPath:p animated:YES];
 NSMutableDictionary *config=[self.config mutableCopy];
 if([action isEqual:@"togglePause"]){
  if(MYBCleanupPaused(config,NSDate.date.timeIntervalSince1970))[config removeObjectForKey:@"CleanupPausedUntil"];else config[@"CleanupPausedUntil"]=@(NSDate.date.timeIntervalSince1970+600);
  if(![self saveConfig:config])MYBComplete(self,NO,@"Couldn’t save",@"Nothing was changed.");[self rebuildMenu];
 }else if([action isEqual:@"addException"]){
  MYBInput(self,@"Add Site Exception",@"Cleanup will be off for this site and its subdomains.",@[@{@"placeholder":@"example.com"}],@"Add",^(NSArray *values){
   NSString *host=MYBCleanupHost(values.firstObject);
   if(!host){MYBMessage(self,@"Not a Website",@"Enter a website such as example.com.");return;}
   NSMutableDictionary *c=[[self config] mutableCopy];NSMutableArray *list=[MYBCleanupExceptions(c) mutableCopy];if(![list containsObject:host])[list addObject:host];c[@"CleanupExceptions"]=list;
   if(![self saveConfig:c])MYBComplete(self,NO,@"Couldn’t save",@"Nothing was changed.");[self rebuildMenu];
  });
 }else if([action isEqual:@"removeException"]){
  NSString *host=row[@"title"];
  MYBConfirmWithButton(self,host,@"Turn cleanup back on for this site?",@"Remove Exception",^{
   NSMutableDictionary *c=[[self config] mutableCopy];NSMutableArray *list=[MYBCleanupExceptions(c) mutableCopy];[list removeObject:host];c[@"CleanupExceptions"]=list;
   if(![self saveConfig:c])MYBComplete(self,NO,@"Couldn’t save",@"Nothing was changed.");[self rebuildMenu];
  });
 }
}
@end

// Browser Controls: one screen for everything that protects the browser. Pop-Up Control and App Redirect Protection
// are their own screens (they have lists), listed up top; Safari Cleanup is the one purple dropdown bar below them,
// same pattern as AdTrax and SleepTrax, so a busy screen of switches is collapsed until it is needed.
@interface MYBBrowserControlsController:MYBSafariCleanupController @end
@implementation MYBBrowserControlsController
- (NSString *)heroTitle{return @"Browser Controls";}
- (NSString *)heroDetail{return @"Pop-ups, links that open other apps, and page clutter in Safari.";}
- (void)rebuildMenu{
 [super rebuildMenu];
 self.title=@"Browser Controls";
 NSArray *head=@[
  @{@"title":@"",@"rows":@[
   @{@"title":@"Pop-Up Control",@"detail":@"Allow or block pop-ups, per website",@"icon":@"macwindow.on.rectangle",@"accent":@YES,@"tone":@(MYBToneViolet),@"page":@"MYBPopupControlController",@"action":@"openPage"},
   @{@"title":@"App Redirect Protection",@"detail":@"Ask before a link opens another app",@"icon":@"arrow.triangle.branch",@"accent":@YES,@"tone":@(MYBToneBlue),@"page":@"MYBRedirectController",@"action":@"openPage"}],
   @"footer":@"These work on their own, whether or not ad and tracker blocking (AdTrax) is on."}];
 NSMutableArray *sections=[head mutableCopy];
 [sections addObjectsFromArray:self.menuSections];
 self.menuSections=sections;[self.tableView reloadData];
}
@end
