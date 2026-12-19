#import "MBXMenuBase.h"
#import "MBXDesign.h"
#import "../Shared/MBXProxyCheck.h"
#import "../Shared/MBXOutcomeText.h"
@interface MBXProxyOverrideController:MBXMenuBase @end
@implementation MBXProxyOverrideController
- (NSString *)file{return MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.user.plist");}
- (NSString *)proxy{NSDictionary *prefs=[NSDictionary dictionaryWithContentsOfFile:self.file];id value=prefs?prefs[@"MYB2-proxy"]:[NSUserDefaults.standardUserDefaults objectForKey:@"MYB2-proxy"];return [value isKindOfClass:NSString.class]?value:@"";}
- (BOOL)valid:(NSString *)text{if(MBXProxyURLValid(text))return YES;return NO;}
- (BOOL)overrideSelected{NSDictionary *state=[NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/State.plist")];if(![state[@"mode"] isEqual:@"Custom"])return NO;for(NSString *dir in @[@"PACCurrent",@"PAC"]){NSString *path=MBXMobileFile([NSString stringWithFormat:@"/var/mobile/Library/MYbloXXOne/%@/Custom.pac",dir]);if([[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL] hasPrefix:@"// MYbloXX® One. Proxy Override\n"])return YES;}return NO;}
- (void)rebuildMenu{
 self.title=@"Proxy Override";
 NSString *saved=self.proxy;BOOL credentials=MBXProxyHasCredentials(saved),valid=MBXProxyURLValid(saved);NSURLComponents *url=valid?[NSURLComponents componentsWithString:saved]:nil;
 BOOL selected=self.overrideSelected;NSDictionary *state=[NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/State.plist")];BOOL on=[state[@"enabled"] boolValue];
 NSString *route=selected?(on?@"Override is ON":@"Override is selected, protection is off"):@"Override is OFF";
 NSString *routeDetail=selected?(on?[NSString stringWithFormat:@"All traffic goes through %@:%@. MYbloXX® One. blocking rules are not applied.",url.host?:@"your server",url.port?:@""]:@"Turn MYbloXX® One. protection on for the override to take effect."):@"MYbloXX® One. is filtering with its normal blocking rules.";
 NSString *serverDetail=credentials?@"The saved address has a username or password, which MYbloXX® One. doesn’t use. Enter the server again.":(valid?[NSString stringWithFormat:@"%@ · port %@",url.host,url.port]:@"Not set");
 self.menuSections=@[
 @{@"title":@"CURRENT STATE",@"rows":@[@{@"title":route,@"detail":routeDetail,@"icon":selected?@"network":@"checkmark.shield"}],
   @"footer":@"Sends your web traffic through a server you choose, like a work or school proxy. While it is on, MYbloXX® One. blocking is not used."},
 @{@"title":@"YOUR PROXY SERVER",@"rows":@[@{@"title":@"Server",@"detail":serverDetail,@"icon":@"server.rack",@"action":@"editServer"}],
   @"footer":@"Example: proxy.example.com, port 8080. Plain HTTP proxies without a login only. Saving does not turn it on."},
 @{@"title":@"TURN ON OR OFF",@"rows":@[
   @{@"title":@"Use This Proxy",@"detail":valid?(selected?@"Apply the saved server again":@"Route traffic through your server"):@"Set a server first",@"icon":@"arrow.triangle.branch",@"action":valid?@"applyProxy":@""},
   @{@"title":@"Return to MYbloXX® One. Filtering.",@"detail":selected?@"Turn the override off and use Default mode":@"The override is already off",@"icon":@"shield.lefthalf.filled",@"action":selected?@"restoreDefault":@""}],
   @"footer":@"If the server can’t be reached, sites and apps will not load until you turn this off here."}];
 [self.tableView reloadData];
}
- (void)editServer{
 if(self.busy)return;NSURLComponents *current=[NSURLComponents componentsWithString:self.proxy];
 MBXInput(self,@"Proxy Server",@"Enter a server you trust.",@[@{@"placeholder":@"proxy.example.com",@"value":current.host?:@""},@{@"placeholder":@"Port",@"value":current.port.stringValue?:@"8080",@"keyboard":@(UIKeyboardTypeNumberPad)}],@"Save Server",^(NSArray *values){
  NSString *host=[values[0] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet],*port=[values[1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  NSString *problem=MBXProxyFieldProblem(host,port);if(problem){MBXMessage(self,@"Check Server Details",problem);return;}
  NSURLComponents *url=[NSURLComponents new];url.scheme=@"http";url.host=host;url.port=@(port.integerValue);if(![self valid:url.string]){MBXMessage(self,@"Check Server Details",@"Use a hostname or IP address without a path, username or password.");return;}
  NSMutableDictionary *prefs=[[NSDictionary dictionaryWithContentsOfFile:self.file] mutableCopy]?:[NSMutableDictionary dictionary];prefs[@"MYB2-proxy"]=url.string;
  if(![prefs writeToFile:self.file atomically:YES]){MBXMessage(self,@"Couldn’t Save",@"Your previous server is unchanged.");return;}[self refreshFilesBackup];[self rebuildMenu];
 });
}
- (void)applyProxy{
 if(self.busy||![self valid:self.proxy])return;NSString *address=self.proxy;NSURLComponents *u=[NSURLComponents componentsWithString:address];
 void(^apply)(void)=^{[self runHelper:@[@"proxy",address] completion:^(int rc){if(rc){NSDictionary *o=MBXProxyOutcome(rc);MBXMessage(self,o[@"title"],o[@"detail"]);}[self rebuildMenu];}];};
 [self confirm:@"Use This Proxy?" message:@"Your web traffic will go through your server instead of MYbloXX® One. You can switch back on this screen." action:^{
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
   BOOL reachable=MBXProxyReachable(u.host,u.port.integerValue,4);
   dispatch_async(dispatch_get_main_queue(),^{
    if(reachable)apply();
    else MBXConfirmDestructive(self,@"Can’t Reach This Server",[NSString stringWithFormat:@"This iPhone couldn’t reach %@ port %@. If you use it anyway, websites and apps stop loading until you switch back.",u.host,u.port],@"Apply Anyway",apply);
   });
  });
 }];
}
- (void)restoreDefault{if(self.busy)return;[self runHelper:@[@"selectmode",@"Default"] completion:^(int rc){if(rc)MBXMessage(self,@"Couldn’t Turn the Override Off",[NSString stringWithFormat:@"Nothing was changed. (error %d)",rc]);[self rebuildMenu];}];}
@end
