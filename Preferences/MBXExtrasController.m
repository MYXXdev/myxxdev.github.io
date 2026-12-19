#import "MBXMenuBase.h"
#import "MBXDesign.h"
#import "../Shared/MBXCleanupRules.h"
#import "../Shared/MBXConnectivity.h"
#import "../Shared/MBXPrivateCallsStore.h"
#import "../Shared/MBXAppVault.h"
#import <notify.h>
// Extras: small helpful things that do not belong to one protection. Page clutter in browsers, the hotspot, and the proxy.
@interface MBXExtrasController : MBXMenuBase @end
@implementation MBXExtrasController
static NSString *MBXExtrasCleanupFile(void){return MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.cleanup.plist");}
static NSString *MBXExtrasHotspotFile(void){return MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.connectivity.plist");}
// What the browser itself reported: Safari's own preferences domain first (always writable by Safari), then the status file every browser writes.
static NSDictionary *MBXExtrasCleanupStatus(void){
 CFPreferencesAppSynchronize(CFSTR("com.apple.mobilesafari"));
 id value=CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("MBXCleanupStatus"),CFSTR("com.apple.mobilesafari")));
 if([value isKindOfClass:NSDictionary.class]&&[value count])return value;
 return [NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/CleanupStatus.plist")];
}
- (NSString *)heroTitle{return @"Extras";}
- (NSString *)heroDetail{return @"Helpful extras: cleaner web pages, a hotspot that stays awake and your own proxy.";}
- (NSDictionary *)cleanup{return [NSDictionary dictionaryWithContentsOfFile:MBXExtrasCleanupFile()]?:@{};}
- (BOOL)anyCleanupOn{NSDictionary *c=self.cleanup;for(NSString *k in @[@"CleanupCookies",@"CleanupOpenInApp",@"CleanupChat",@"CleanupNewsletter"])if(MBXCleanupFlag(c,k))return YES;return NO;}
- (NSString *)cleanupStatusLine{
 if(![self anyCleanupOn])return @"Hides only. It never taps Accept for you. Works in Safari, Firefox, Chrome, Edge, Brave, Opera and DuckDuckGo. Reload a page after changing a switch.";
 NSDictionary *status=MBXExtrasCleanupStatus();if(!status.count)return @"Waiting for a browser to report in. Open a supported browser once, then come back.";
 NSString *state=status[@"state"];
 if([state isEqual:@"active"])return @"Active. Reload a page after changing a switch.";
 if([state isEqual:@"rejected-kept-previous"])return @"The last rule change was refused by the browser. The previous working rules are kept.";
 return @"Waiting for your browser to apply the latest change. Reopen it.";
}
- (void)rebuildMenu{
 self.title=@"Extras";
 self.menuSections=@[
  @{@"title":@"CLEANER WEB PAGES",@"rows":@[
   @{@"title":@"Cookie Banners",@"detail":@"Hides the notice. Never accepts or rejects for you.",@"icon":@"eye.slash.fill",@"accent":@YES,@"tone":@(MBXToneTeal),@"switch":@"CleanupCookies"},
   @{@"title":@"“Open in App” Banners",@"detail":@"Hides banners a website draws itself.",@"icon":@"arrow.up.forward.app.fill",@"accent":@YES,@"tone":@(MBXToneBlue),@"switch":@"CleanupOpenInApp"},
   @{@"title":@"Chat Widgets",@"detail":@"Hides floating support chat bubbles.",@"icon":@"bubble.left.fill",@"accent":@YES,@"tone":@(MBXToneViolet),@"switch":@"CleanupChat"},
   @{@"title":@"Newsletter Pop-Ups",@"detail":@"Hides sign-up overlays",@"icon":@"envelope.badge.fill",@"accent":@YES,@"tone":@(MBXToneRose),@"switch":@"CleanupNewsletter"}],
   @"footer":[self cleanupStatusLine]},
  @{@"title":@"HOTSPOT",@"rows":@[
   @{@"title":@"Hotspot Stay-Awake",@"detail":@"Keeps Personal Hotspot connected while the iPhone is locked and a device is using it.",@"icon":@"personalhotspot",@"accent":@YES,@"tone":@(MBXToneGreen),@"switch":MBX_CONN_KEY_HOTSPOT}],
   @"footer":@"It never turns Personal Hotspot on or off. Turn the hotspot on in iOS Settings as usual."},
  @{@"title":@"BROWSER",@"rows":@[
   @{@"title":@"One. Browser",@"detail":@"Show the private browser on your Home Screen.",@"icon":@"mbx.browser",@"switch":@"BrowserOn"}],
   @"footer":@"Turn it off and the app disappears from the Home Screen, App Library and search. Turn it on and it comes back. Nothing inside it is deleted."},
  @{@"title":@"DNS",@"rows":@[
   @{@"title":@"Encrypted DNS",@"detail":@"One tap, every network, no profile.",@"icon":@"server.rack",@"accent":@YES,@"tone":@(MBXToneAmber),@"page":@"MBXNetDNSController",@"action":@"openPage"}],
   @"footer":@"Cloudflare, Google, Quad9 or your own server for the whole iPhone."},
  @{@"title":@"CONNECTION",@"rows":@[
   @{@"title":@"Proxy Override",@"detail":@"Send web traffic through your own proxy.",@"icon":@"network",@"accent":@YES,@"tone":@(MBXToneIndigo),@"page":@"MBXProxyOverrideController",@"action":@"openPage"}]}];
 [self.tableView reloadData];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];NSString *key=row[@"switch"];
 MBXPrismCell *cell=[self cardForEntry:row table:t];
 if(key.length){
  BOOL cleanup=[key hasPrefix:@"Cleanup"];
  BOOL browser=[key isEqual:@"BrowserOn"];
  MBXPrismSwitch *toggle=[MBXPrismSwitch new];toggle.key=key;toggle.onTintColor=MBXAccent();
  toggle.on=browser?![MBXVaultConfig()[@"BrowserHidden"] boolValue]:cleanup?MBXCleanupFlag(self.cleanup,key):MBXConnFlagInFile(MBXExtrasHotspotFile(),key);
  [toggle addTarget:self action:@selector(extraChanged:) forControlEvents:UIControlEventValueChanged];cell.mybAccessoryView=toggle;cell.selectionStyle=UITableViewCellSelectionStyleNone;[cell refreshContent];
 }
 return cell;
}
- (void)extraChanged:(MBXPrismSwitch *)toggle{
 if(!toggle.key.length)return;
 if([toggle.key isEqual:@"BrowserOn"]){
  NSMutableDictionary *config=[MBXVaultConfig() mutableCopy];config[@"BrowserHidden"]=@(!toggle.on);
  if(!MBXVaultWrite(config)){toggle.on=!toggle.on;MBXComplete(self,NO,@"Couldn’t save",@"Your previous setting is kept.");return;}
  notify_post(MBX_BROWSER_VISIBILITY_NOTIFY);return;
 }
 if([toggle.key hasPrefix:@"Cleanup"]){
  NSMutableDictionary *config=[self.cleanup mutableCopy];config[toggle.key]=@(toggle.on);
  if(![config writeToFile:MBXExtrasCleanupFile() atomically:YES]){toggle.on=!toggle.on;MBXComplete(self,NO,@"Couldn’t save",@"Your previous setting is kept.");return;}
  notify_post("one.myxxdev.mybloxx.cleanup.changed");[self refreshFilesBackup];[self rebuildMenu];return;
 }
 NSString *file=MBXExtrasHotspotFile();int lock=MBXPCLockTake(file);BOOL saved=MBXConnWriteFlag(file,toggle.key,toggle.on);MBXPCLockGive(lock);
 if(saved)notify_post(MBX_CONN_NOTIFY);else MBXComplete(self,NO,@"Couldn’t save",@"Your previous setting is kept.");
 [self rebuildMenu];
}
@end
