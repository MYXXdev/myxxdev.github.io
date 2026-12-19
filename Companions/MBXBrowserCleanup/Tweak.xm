#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <notify.h>
#import <roothide.h>
#import <CommonCrypto/CommonDigest.h>
#import "../../Shared/MBXCleanupRules.h"
#import "../../Shared/MBXConnectivity.h"
#import "../../Shared/MBXBrowserPolicy.h"

// MYbloXX® One. Browser Cleanup. Safari and every browser MYbloXX supports (the filter plist), and separate from popup permissions, redirects and phone-wide domain rules. It adds one WebKit
// content-rule list that HIDES named page elements with CSS. It never clicks, accepts or dismisses anything, never reads page content, and writes no URLs.
static NSString *PrefsFile(void){return MBXRuleFile(@"var/mobile/Library/Preferences/one.myxxdev.mybloxx.cleanup.plist");}
static NSString *RulesFile(void){return MBXRuleFile(@"var/mobile/Library/MYbloXXOne/CleanupRules.json");}
static NSString *GoodFile(void){return MBXRuleFile(@"var/mobile/Library/MYbloXXOne/CleanupRulesLastGood.json");}
static NSString *StatusFile(void){return MBXRuleFile(@"var/mobile/Library/MYbloXXOne/CleanupStatus.plist");}
static NSHashTable<WKWebView *> *Views;
static WKContentRuleList *Current;
static NSString *CurrentID,*Source=@"built-in";
static NSUInteger Generation,Applied;
static WKUserScript *CurrentScript;

static void WriteStatus(NSString *state){
 NSDictionary *status=@{@"loaded":@YES,@"state":state?:@"",@"rules":Source?:@"",@"views":@(Views.count),@"applied":@(Applied),@"time":@(NSDate.date.timeIntervalSince1970)};
 // Safari is sandboxed and may not be allowed to write into the jailbreak folder, so the status is ALSO kept in Safari's own preferences domain, which it can
 // always write; Settings reads that first. The file write stays as a second route.
 CFPreferencesSetAppValue(CFSTR("MBXCleanupStatus"),(__bridge CFPropertyListRef)status,CFSTR("com.apple.mobilesafari"));CFPreferencesAppSynchronize(CFSTR("com.apple.mobilesafari"));
 NSString *file=StatusFile();[NSFileManager.defaultManager createDirectoryAtPath:file.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];[status writeToFile:file atomically:YES];
}
static void Attach(WKWebView *view){
 WKContentRuleList *list=Current;if(!list)return;
 WKUserContentController *controller=view.configuration.userContentController;if(!controller)return;
 [controller addContentRuleList:list];Applied++;
}
// Second route: a style sheet added at document start. It also hides elements a page adds later, and it still works if a browser ignores content rules.
static void AttachScript(WKWebView *view){
 WKUserScript *script=CurrentScript;if(!script)return;
 WKUserContentController *controller=view.configuration.userContentController;if(!controller)return;
 [controller addUserScript:script];
}
static void ReplaceScripts(WKUserScript *old,WKUserScript *fresh){
 for(WKWebView *view in Views.allObjects){
  WKUserContentController *c=view.configuration.userContentController;if(!c)continue;
  NSMutableArray *keep=[NSMutableArray array];for(WKUserScript *s in c.userScripts)if(s!=old)[keep addObject:s];
  [c removeAllUserScripts];for(WKUserScript *s in keep)[c addUserScript:s];
  if(fresh)[c addUserScript:fresh];
 }
}
static NSString *CSSFromRules(NSDictionary *rules,NSDictionary *config){
 NSDictionary *switches=@{@"cookies":@"CleanupCookies",@"openInApp":@"CleanupOpenInApp",@"chat":@"CleanupChat",@"newsletter":@"CleanupNewsletter"};
 NSMutableArray *selectors=[NSMutableArray array];
 for(NSString *cat in MBXCleanupCategories())if(MBXCleanupFlag(config,switches[cat]))for(NSString *s in rules[cat])if(![selectors containsObject:s])[selectors addObject:s];
 if(!selectors.count)return nil;
 return [NSString stringWithFormat:@"%@{display:none !important;visibility:hidden !important}",[selectors componentsJoinedByString:@","]];
}
static void Detach(WKContentRuleList *list){
 if(!list)return;for(WKWebView *view in Views.allObjects)[view.configuration.userContentController removeContentRuleList:list];
}
static void Reload(void){
 NSUInteger generation=++Generation;
 NSDictionary *config=[NSDictionary dictionaryWithContentsOfFile:PrefsFile()]?:@{};
 NSString *source=nil;NSDictionary *rules=MBXCleanupLoad(RulesFile(),GoodFile(),&source);Source=source;
 double now=NSDate.date.timeIntervalSince1970;
 NSString *json=MBXCleanupRuleJSON(rules,config,now);
 if(!json){WKContentRuleList *old=Current;Current=nil;Detach(old);WKUserScript *oldScript=CurrentScript;CurrentScript=nil;ReplaceScripts(oldScript,nil);WriteStatus(@"off");return;}
 {NSString *css=CSSFromRules(rules,config);WKUserScript *oldScript=CurrentScript;WKUserScript *fresh=nil;
  if(css.length){
   NSData *enc=[NSJSONSerialization dataWithJSONObject:@[css] options:0 error:NULL];NSString *arr=enc?[[NSString alloc] initWithData:enc encoding:NSUTF8StringEncoding]:nil;
   NSString *literal=arr.length>2?[arr substringWithRange:NSMakeRange(1,arr.length-2)]:@"\"\""; // the JSON text of one string, quotes included
   NSString *js=[NSString stringWithFormat:@"(function(){try{var s=document.createElement('style');s.setAttribute('data-mybloxx','1');s.textContent=%@;(document.head||document.documentElement).appendChild(s);}catch(e){}})();",literal];
   fresh=[[WKUserScript alloc] initWithSource:js injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:NO];}
  CurrentScript=fresh;ReplaceScripts(oldScript,fresh);}
 unsigned char digest[CC_SHA256_DIGEST_LENGTH];NSData *bytes=[json dataUsingEncoding:NSUTF8StringEncoding];CC_SHA256(bytes.bytes,(CC_LONG)bytes.length,digest);
 NSMutableString *hex=[NSMutableString stringWithString:@"MBXCleanup-"];for(int i=0;i<8;i++)[hex appendFormat:@"%02x",digest[i]];
 NSString *identifier=hex;
 [WKContentRuleListStore.defaultStore compileContentRuleListForIdentifier:identifier encodedContentRuleList:json completionHandler:^(WKContentRuleList *list,NSError *error){
  dispatch_async(dispatch_get_main_queue(),^{
   if(generation!=Generation)return;                                     // a newer change already took over
   if(!list||error){WriteStatus(@"rejected-kept-previous");return;}       // a rule WebKit refuses never replaces the working set
   WKContentRuleList *old=Current;NSString *oldID=CurrentID;
   Current=list;CurrentID=identifier;for(WKWebView *view in Views.allObjects){if(old)[view.configuration.userContentController removeContentRuleList:old];Attach(view);}
   if(oldID&&![oldID isEqual:identifier])[WKContentRuleListStore.defaultStore removeContentRuleListForIdentifier:oldID completionHandler:^(NSError *e){(void)e;}];
   WriteStatus(@"active");
  });
 }];
}
%hook WKWebView
- (instancetype)initWithFrame:(CGRect)frame configuration:(WKWebViewConfiguration *)configuration {
 WKWebView *view=%orig;
 if(view){[Views addObject:view];Attach(view);AttachScript(view);}
 return view;
}
- (void)didMoveToWindow {
 %orig;
 if(self.window&&Views&&![Views containsObject:self]){[Views addObject:self];Attach(self);AttachScript(self);} // a web view built another way is covered when it appears
}
%end
%ctor {
 if(!MBXBrowserInjects(NSBundle.mainBundle.bundleIdentifier))return;   // Safari and the other supported browsers; the plist filter lists the same set
 Views=[NSHashTable weakObjectsHashTable];
 %init;
 dispatch_async(dispatch_get_main_queue(),^{Reload();});
 static int token=0;
 notify_register_dispatch("one.myxxdev.mybloxx.cleanup.changed",&token,dispatch_get_main_queue(),^(int t){(void)t;Reload();});
}
