// MYbloXX In-App Ad Blocking: Amazon Shopping (web content inside the app). Ads only.
//
// PROVENANCE: the choice of page markers (the ad-placement and ad-feedback data attributes that mark a sponsored result) comes from the
// "amznkiller" selector list named in the project brief. That project was NOT available to read or pin here, so this module is written
// from the marker names alone; no source text is used and its revision is not recorded. See NOTICE.md (usr/share/doc/mybloxx-inappads).
//
// How it works: a small bundled content rule list (WebKit's own, no JavaScript and nothing fetched from the internet) hides the elements
// that carry those markers, and is added to every WKWebView the Amazon app creates. Only this app loads this module.
//   Covered: sponsored results in Amazon's web-rendered pages (search, product pages) where they carry the confirmed markers.
//   NOT covered: native (non-web) cells, video ads, and the markers whose exact form is unconfirmed (isSponsoredProduct,
//   puis-sponsored-label-text, sponsored-products-detail-mobile). Hiding by a label alone could hide organic content, so those are only
//   counted by the opt-in discovery below, never hidden.
// Discovery (Status > Collect discovery details, off by default): a few times shortly after a page loads, counts how many elements match each
// candidate marker and logs the numbers only (never page text). That is the one focused device collection step that decides whether the
// unconfirmed markers can be used.
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "../../../Shared/MBXInAppAds.h"
#import "../../../Shared/MBXVersion.h"
#import "../../../Shared/MBXAdsReport.h"
#ifndef MBX_ADS_COUNTER
#define MBX_ADS_COUNTER MBXAmazonDiscoveryCounter // one class per module: they share one dylib (a test that includes several modules in one file keeps the first name)
#endif
#import "../../../Shared/MBXAdsDiscovery.h"
#ifndef MBX_INAPPADS_TESTING
#import <roothide.h>
#import <UIKit/UIKit.h>
#pragma clang diagnostic ignored "-Wdeprecated-declarations" // UIApplication.windows: the discovery walk only needs every window
#endif

static IMP origInitWithConfig;
static id MBXAmazonRuleList; // the compiled WKContentRuleList, once WebKit has compiled it
static NSHashTable *MBXAmazonControllers;

// The markers that are hidden (confirmed form: data attributes on the sponsored result).
NSArray<NSString *> *MBXAmazonHiddenSelectors(void){return @[@"[data-ad-placement-metadata]",@"[data-ad-feedback-label-id]"];}
// Candidates that are only counted, never hidden, until a device collection confirms how they appear.
NSArray<NSString *> *MBXAmazonCandidateSelectors(void){return @[@"[isSponsoredProduct]",@".isSponsoredProduct",@".puis-sponsored-label-text",@"[class*='sponsored-products-detail-mobile']",@"[id*='sponsored-products-detail-mobile']"];}
NSString *MBXAmazonRuleJSON(void){
 NSArray *rules=@[@{@"trigger":@{@"url-filter":@".*"},@"action":@{@"type":@"css-display-none",@"selector":[MBXAmazonHiddenSelectors() componentsJoinedByString:@", "]}}];
 NSData *data=[NSJSONSerialization dataWithJSONObject:rules options:0 error:NULL];
 return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}
// Adds the compiled list to a user content controller (anything that answers addContentRuleList:). Returns YES when added.
BOOL MBXAmazonApply(id controller){
 SEL sel=sel_registerName("addContentRuleList:");
 if(!MBXAmazonRuleList||!controller||![controller respondsToSelector:sel])return NO;
 ((void(*)(id,SEL,id))objc_msgSend)(controller,sel,MBXAmazonRuleList);return YES;
}
static void MBXAmazonRegister(id controller){
 if(!controller)return;
 @synchronized(MBXAmazonControllers){[MBXAmazonControllers addObject:controller];}
 MBXAmazonApply(controller);
}
static id hookInitWithConfig(id self,SEL _cmd,CGRect frame,id configuration){
 id controller=[configuration respondsToSelector:sel_registerName("userContentController")]?((id(*)(id,SEL))objc_msgSend)(configuration,sel_registerName("userContentController")):nil;
 MBXAmazonRegister(controller); // before the web view exists, so even its first page is filtered
 return ((id(*)(id,SEL,CGRect,id))origInitWithConfig)(self,_cmd,frame,configuration);
}
// Called when WebKit has compiled the rules: controllers created earlier receive the list now.
void MBXAmazonListReady(id list){
 if(!list)return;
 MBXAmazonRuleList=list;
 NSArray *all;@synchronized(MBXAmazonControllers){all=MBXAmazonControllers.allObjects;}
 for(id c in all)MBXAmazonApply(c);
}
// WebKit compiles the rule list asynchronously; controllers created before it is ready receive it as soon as it is.
static void MBXAmazonCompile(void){
 Class store=NSClassFromString(@"WKContentRuleListStore");SEL def=sel_registerName("defaultStore");
 if(!store||![store respondsToSelector:def])return;
 id s=((id(*)(id,SEL))objc_msgSend)(store,def);
 SEL compile=sel_registerName("compileContentRuleListForIdentifier:encodedContentRuleList:completionHandler:");
 if(![s respondsToSelector:compile])return;
 void(^done)(id,NSError *)=^(id list,NSError *error){
  MBXAmazonListReady(list); // a refusal (nil) hides nothing and leaves the app untouched
 };
 ((void(*)(id,SEL,id,id,id))objc_msgSend)(s,compile,@"one.myxxdev.mybloxx.amazon",MBXAmazonRuleJSON(),done);
}
NSUInteger MBXAmazonInstallHooks(NSUInteger *attempted){
 if(!MBXAmazonControllers)MBXAmazonControllers=[NSHashTable weakObjectsHashTable];
 NSUInteger ok=0;
 if(MBXAdsHookNamed("WKWebView","initWithFrame:configuration:",NO,(IMP)hookInitWithConfig,&origInitWithConfig))ok++;
 if(attempted)*attempted=1;
 return ok;
}
// The counting script for discovery: numbers only.
NSString *MBXAmazonDiscoveryScript(void){
 NSMutableArray *parts=[NSMutableArray array];
 for(NSString *s in [MBXAmazonHiddenSelectors() arrayByAddingObjectsFromArray:MBXAmazonCandidateSelectors()]){
  NSData *quoted=[NSJSONSerialization dataWithJSONObject:@[s] options:0 error:NULL];
  NSString *lit=[[NSString alloc] initWithData:[quoted subdataWithRange:NSMakeRange(1,quoted.length-2)] encoding:NSUTF8StringEncoding];
  [parts addObject:[NSString stringWithFormat:@"(function(){try{return document.querySelectorAll(%@).length}catch(e){return -1}})()",lit]];
 }
 return [NSString stringWithFormat:@"[%@].join(',')",[parts componentsJoinedByString:@","]];
}
#ifndef MBX_INAPPADS_TESTING
// Discovery is its own thing: it needs no hook, no rule list and no ad switch. It looks at every web view the app has, counts markers, and
// stops by itself when the session ends. Six samples, 20 seconds apart, starting when the session starts.
static void MBXAmazonDiscover(void){
 NSArray *names=[MBXAmazonHiddenSelectors() arrayByAddingObjectsFromArray:MBXAmazonCandidateSelectors()];
 for(int i=1;i<=6;i++){
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(i*20*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
   if(!MBXAdsDiscoveryLive(@"amazon"))return; // ended, stopped or replaced: no more samples
   for(UIWindow *w in UIApplication.sharedApplication.windows){
    NSMutableArray *queue=[NSMutableArray arrayWithObject:w];NSUInteger visited=0;
    while(queue.count&&visited<3000){
     UIView *v=queue.firstObject;[queue removeObjectAtIndex:0];visited++;
     Class web=NSClassFromString(@"WKWebView"); // looked up by name so WebKit is not linked into every app this dylib loads in
     if(web&&[v isKindOfClass:web]){
      void(^reply)(id,NSError *)=^(id result,NSError *error){
       if(![result isKindOfClass:NSString.class])return;
       NSArray *counts=[(NSString *)result componentsSeparatedByString:@","];
       NSMutableDictionary *seen=[NSMutableDictionary dictionary];
       for(NSUInteger k=0;k<names.count&&k<counts.count;k++)seen[names[k]]=@([counts[k] integerValue]); // our own selector text and a count each; nothing from the page
       MBXAdsDiscoveryLog(@"amazon",@{@"phase":@"counts",@"selectorCounts":seen});
      };
      ((void(*)(id,SEL,id,id))objc_msgSend)(v,sel_registerName("evaluateJavaScript:completionHandler:"),MBXAmazonDiscoveryScript(),reply);
     }
     [queue addObjectsFromArray:v.subviews];
    }
   }
  });
 }
}
// Started by the shared dispatcher (Companions/InAppAds/Dispatcher.m) only in this app's own process.
void MBXAdsRun_amazon(void){
 @autoreleasepool{
  // Discovery first and unconditionally: a session works with the ad switch off, and starts in an app that is already open.
  MBXAdsDiscoveryWatch(@"amazon",^(NSString *session){
   MBXAdsDiscoveryStarted(@"amazon",[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]);MBXAmazonDiscover();
  });
  NSDictionary *prefs=[NSDictionary dictionaryWithContentsOfFile:jbroot(MBX_ADS_PREFS_PATH)]?:[NSDictionary dictionaryWithContentsOfFile:MBX_ADS_PREFS_PATH];
  if(!MBXAdsModuleEnabled(prefs,@"amazon"))return;
  MBXAdsReportLoaded(@"amazon",@MBX_COMPONENT_VERSION);
  NSUInteger attempted=0,ok=MBXAmazonInstallHooks(&attempted);
  MBXAdsReportHooks(@"amazon",ok,attempted,0);
  if(ok)dispatch_async(dispatch_get_main_queue(),^{MBXAmazonCompile();});
 }
}
#else
void MBXAmazonCompileForTesting(void){MBXAmazonCompile();}
#endif
