#import "../Shared/MBXSupervision.h"
#import "../Shared/MBXRedirectPolicy.h"
#import "../Shared/MBXPACDecision.h"
static void require(BOOL ok,const char *s){if(!ok){fprintf(stderr,"FAIL %s\n",s);exit(1);}}
static BOOL redirectIntercepted(NSDictionary *settings,NSString *source,NSString *destination,BOOL link){return MBXRedirectClassify(settings,source,destination,link)!=MBXRedirectNone;}
int main(void){@autoreleasepool{
 NSString *url=@"https://adult.example/path",*base=@"function FindProxyForURL(u,h){return h==='ads.example'?'PROXY 127.0.0.1:8788':'DIRECT';}",*adult=@"function FindProxyForURL(u,h){return h==='adult.example'||h==='ads.example'?'PROXY 127.0.0.1:8788':'DIRECT';}";
  {
  __block int rateCalls=0;BOOL(^rate)(void)=^BOOL{rateCalls++;return YES;};BOOL(^noRate)(void)=^BOOL{rateCalls++;return NO;};
  require(MBXRedirectPromptPlan(NO,YES,NO,rate)==MBXPromptLeaveAlone&&rateCalls==0,"locked or unknown lock state: leave the transition alone, no prompt, rate limiter untouched");
  require(MBXRedirectPromptPlan(YES,NO,NO,rate)==MBXPromptUnavailable&&rateCalls==0,"no way to present: declined as 'unavailable' (recorded), never claims an option");
  require(MBXRedirectPromptPlan(YES,YES,YES,rate)==MBXPromptSuppressed&&rateCalls==0,"a prompt already on screen suppresses a second one");
  require(MBXRedirectPromptPlan(YES,YES,NO,noRate)==MBXPromptSuppressed&&rateCalls==1,"rate-limited repeat is suppressed");
  require(MBXRedirectPromptPlan(YES,YES,NO,rate)==MBXPromptShow&&rateCalls==2,"otherwise the prompt is shown");
  require([MBXRedirectPlanReason(MBXPromptUnavailable,@"appstore") isEqual:@"prompt-unavailable"]&&[MBXRedirectPlanReason(MBXPromptSuppressed,@"appredirect") isEqual:@"prompt-suppressed"]&&[MBXRedirectPlanReason(MBXPromptShow,@"appstore") isEqual:@"appstore"],"activity reasons distinguish the three outcomes");
 }
require([MBXBlockAttribution(url,@"blockXXX",adult,base,@{},nil) isEqual:@"Blocked by MYbloXX® One. noXXX rules."],"adult category provenance");
 require([MBXBlockAttribution(@"https://ads.example/",@"blockXXX",adult,base,@{},nil) isEqual:@"Blocked by MYbloXX® One. Default rules."],"Default provenance takes precedence over selected category");
 require([MBXBlockAttribution(url,@"Custom",adult,base,@{@"blocked":@[@"adult.example"]},nil) isEqual:@"Blocked by your MYbloXX® One. rules."],"applied custom provenance");
 require([MBXBlockAttribution(url,@"blockXXX",adult,base,@{@"blocked":@[@"adult.example"]},nil) isEqual:@"Blocked by MYbloXX® One. noXXX rules."],"inactive custom list must not claim block");
 require([MBXBlockAttribution(url,@"blockXXX",nil,base,@{},nil) isEqual:@"Blocked by MYbloXX® One."],"unverified provenance remains neutral");
 require([MBXBlockAttribution(url,nil,nil,nil,nil,@"custom") isEqual:@"Blocked by your MYbloXX® One. rules."],"verified browser custom rule");
 require(MBXEvaluatePAC(@"function FindProxyForURL(u,h){while(true){} }",url,@"adult.example")==nil,"execution deadline");
 require(redirectIntercepted(@{},@"com.apple.mobilesafari",@"com.apple.AppStore",YES),"Safari protected by default");
 require(redirectIntercepted(@{},@"org.mozilla.ios.Firefox",@"com.apple.ios.StoreKitUIService",YES),"Firefox store transitions protected");
 require(!redirectIntercepted(@{},@"com.apple.springboard",@"com.apple.AppStore",YES),"direct App Store launch untouched");
 require(!redirectIntercepted(@{},@"com.apple.mobilesafari",@"com.google.ios.youtube",YES),"other app handoffs untouched");
 require(!redirectIntercepted(@{@"RedirectEnabled":@NO},@"com.apple.mobilesafari",@"com.apple.AppStore",YES),"master off");
 require(!redirectIntercepted(@{@"RedirectApps":@{@"com.apple.mobilesafari":@NO}},@"com.apple.mobilesafari",@"com.apple.AppStore",YES),"per-app exception");
 require(redirectIntercepted(@{@"RedirectApps":@{@"test.app":@YES}},@"test.app",@"com.apple.AppStore",YES),"selected app protected");
 require(!redirectIntercepted(@{},@"com.apple.mobilesafari",@"com.apple.AppStore",NO),"non-link launch untouched");
 require(MBXRedirectClassify(@{},@"com.apple.mobilesafari",@"com.apple.AppStore",YES)==MBXRedirectAppStore,"app store kind");
 require(MBXRedirectClassify(@{@"RedirectOtherApps":@YES},@"com.apple.mobilesafari",@"com.google.ios.youtube",YES)==MBXRedirectApp,"other app redirects are opt-in");
 require(MBXRedirectClassify(@{@"RedirectOtherApps":@YES},@"com.apple.mobilesafari",@"com.apple.springboard",YES)==MBXRedirectNone,"never intercept a move to SpringBoard");
 require(MBXRedirectClassify(@{@"RedirectOtherApps":@YES,@"RedirectApps":@{@"com.apple.mobilesafari":@NO}},@"com.apple.mobilesafari",@"com.google.ios.youtube",YES)==MBXRedirectNone,"unselected source untouched");
 require(MBXRedirectClassify(@{@"RedirectOtherApps":@YES,@"RedirectEnabled":@NO},@"com.apple.mobilesafari",@"com.google.ios.youtube",YES)==MBXRedirectNone,"master off");
 // App Redirect Protection: one switch over the two older keys. Every combination, including absent keys, maps explicitly.
 require(MBXRedirectProtectionState(@{@"RedirectEnabled":@YES,@"RedirectOtherApps":@YES})==MBXRedirectProtectionOn,"both on shows On");
 require(MBXRedirectProtectionState(@{@"RedirectEnabled":@NO,@"RedirectOtherApps":@NO})==MBXRedirectProtectionOff,"both off shows Off");
 require(MBXRedirectProtectionState(@{@"RedirectEnabled":@NO,@"RedirectOtherApps":@YES})==MBXRedirectProtectionOff,"master off wins: other apps was ignored while it was off");
 require(MBXRedirectProtectionState(@{@"RedirectEnabled":@YES,@"RedirectOtherApps":@NO})==MBXRedirectProtectionAppStoreOnly,"mixed state is kept and shown as App Store only");
 require(MBXRedirectProtectionState(@{})==MBXRedirectProtectionAppStoreOnly,"an old install with neither key behaves as before: App Store only");
 require(MBXRedirectProtectionState(@{@"RedirectOtherApps":@YES})==MBXRedirectProtectionOn,"absent master counts as on, as before");
 {
  // The shown state always agrees with what the policy really intercepts (nothing widened, nothing dropped).
  NSArray *values=@[@YES,@NO,[NSNull null]];
  for(id enabled in values)for(id other in values){
   NSMutableDictionary *settings=[NSMutableDictionary dictionary];if(![enabled isKindOfClass:NSNull.class])settings[@"RedirectEnabled"]=enabled;if(![other isKindOfClass:NSNull.class])settings[@"RedirectOtherApps"]=other;
   MBXRedirectProtection shown=MBXRedirectProtectionState(settings);
   BOOL appStore=MBXRedirectClassify(settings,@"com.apple.mobilesafari",@"com.apple.AppStore",YES)==MBXRedirectAppStore;
   BOOL otherApp=MBXRedirectClassify(settings,@"com.apple.mobilesafari",@"com.google.ios.youtube",YES)==MBXRedirectApp;
   require(appStore==(shown!=MBXRedirectProtectionOff)&&otherApp==(shown==MBXRedirectProtectionOn),"displayed state equals real interception");
  }
  NSMutableDictionary *edit=[@{@"RedirectEnabled":@YES,@"RedirectOtherApps":@NO,@"RedirectApps":@{@"x.app":@YES}} mutableCopy];
  MBXRedirectProtectionApply(edit,YES);require([edit[@"RedirectOtherApps"] boolValue]&&MBXRedirectProtectionState(edit)==MBXRedirectProtectionOn,"turning it on ends the mixed state");
  require([edit[@"RedirectApps"][@"x.app"] boolValue],"app choices untouched");
  MBXRedirectProtectionApply(edit,NO);require(MBXRedirectProtectionState(edit)==MBXRedirectProtectionOff&&![edit[@"RedirectOtherApps"] boolValue],"turning it off clears both");
 }
 NSFileManager *fm=NSFileManager.defaultManager;NSString *root=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];[fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];NSString *config=[root stringByAppendingPathComponent:@"config.plist"],*record=[root stringByAppendingPathComponent:@"backup.plist"];
 [@{@"IsSupervised":@NO,@"Unrelated":@"before"} writeToFile:config atomically:YES];require(MBXChangeSupervision(YES,config,record)==0,"enable supervision");require([MBXSupervisionStatus(config,record)[@"owned"] boolValue],"owned value verified");
 NSMutableDictionary *current=[[NSDictionary dictionaryWithContentsOfFile:config] mutableCopy];current[@"Unrelated"]=@"after";[current writeToFile:config atomically:YES];require(MBXChangeSupervision(NO,config,record)==0,"restore supervision value");current=[[NSDictionary dictionaryWithContentsOfFile:config] mutableCopy];require(![current[@"IsSupervised"] boolValue]&&[current[@"Unrelated"] isEqual:@"after"],"preserve unrelated later edits");
 current[@"IsSupervised"]=@YES;[current writeToFile:config atomically:YES];require(MBXChangeSupervision(YES,config,record)==3&&MBXChangeSupervision(NO,config,record)==3,"foreign supervision untouched");
 [@{@"Unrelated":@"retained"} writeToFile:config atomically:YES];require(MBXChangeSupervision(YES,config,record)==0&&MBXChangeSupervision(NO,config,record)==0,"missing-key supervision round trip");require([NSDictionary dictionaryWithContentsOfFile:config][@"IsSupervised"]==nil,"original missing key retained");// A clean unmanaged device can have the directory but no details plist.
 NSString *fresh=[root stringByAppendingPathComponent:@"fresh.plist"];
 NSString *freshRecord=[root stringByAppendingPathComponent:@"fresh-owner.plist"];
 require([MBXSupervisionStatus(fresh,freshRecord)[@"available"] boolValue],"missing plist has a safe writable parent");
 require(MBXChangeSupervision(YES,fresh,freshRecord)==0,"create owned supervision details");
 require([NSDictionary dictionaryWithContentsOfFile:fresh][@"IsSupervised"]!=nil,"owned minimal record created");
 require(MBXChangeSupervision(NO,fresh,freshRecord)==0,"remove owned minimal record");
 require(![fm fileExistsAtPath:fresh] && ![fm fileExistsAtPath:freshRecord],"original file absence restored");
 [fm removeItemAtPath:root error:NULL];
 printf("B22 provenance, redirect policy and reversible supervision checks passed.\n");
 }return 0;}
