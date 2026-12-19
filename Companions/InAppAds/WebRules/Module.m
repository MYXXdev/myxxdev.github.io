// MYbloXX web view blocking: the in-app layer that gives web pages shown INSIDE a selected app the same domain rules the PAC gives the rest of the phone.
// It runs only in an app the person selected under Ad Network Blocking (the one gate, MBXAdSDKSelected). Written for MYbloXX from Apple's public WebKit
// API (WKContentRuleListStore, WKUserContentController); no third-party code, lists or assets are used.
//
// What it does: turns the person's own Blocked Domains into a WebKit content rule list, with their Allowed Domains (and live temporary allows) as
// "ignore previous rules" entries after it, and attaches that list to every WKWebView the app creates. The list only ever blocks sub-resources
// (images, scripts, styles, fonts, fetch/XHR, media, sockets); it never blocks a page the person navigated to, and the app's own rules and scripts are untouched.
// What it does not do: it does not read pages, URLs or content, it does not add the PAC's built-in lists, and it never touches a request outside a web view.
//
// Order of decisions (same as the PAC): this app is bypassed (App Controls, Bypass Blocking) -> no list at all; protection switched off -> no list;
// otherwise allowed domains (permanent or live temporary) win over blocked domains.
// A policy GENERATION counter is bumped on every change; an asynchronous compile may only attach if its generation is still the current one.
#import <Foundation/Foundation.h>
#import <WebKit/WebKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <roothide.h>
#import "../../../Shared/MBXAdSDK.h"
#import "../../../Shared/MBXInAppAds.h"
#import "../../../Shared/MBXWebsiteRules.h"
#import "../../../Shared/MBXWebKitPattern.h"
#import "../../../Shared/MBXVersion.h"
#import <notify.h>

#define MBX_WR_PREFIX @"one.myxxdev.mybloxx.web."
#define MBX_WR_MAX_DOMAINS 5000
static NSHashTable<WKUserContentController *> *gControllers; // every controller seen, weakly held
static WKContentRuleList *gList;                             // the list matching gAttachedHash, nil when nothing should block
static NSString *gAttachedHash;                              // hash of the policy currently attached ("" = nothing attached)
static NSString *gWantedHash;                                // hash of the policy computed last
static NSUInteger gGeneration;                               // bumped for every policy change
static NSString *gBundle;
static BOOL gHasTemp;                                       // a temporary allow is live: it must be followed to its end
static NSString *gSignature;                                 // modification times of the files the policy reads

static void Trace(NSString *line){(void)line;}
static NSDictionary *ReadPlist(NSString *relative){NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:MBXRuleFile(relative)];return [d isKindOfClass:NSDictionary.class]?d:nil;}

// The policy now in force: @{blocked:[..],allowed:[..],why:@""} where why is non-empty when nothing should block.
static NSDictionary *CurrentPolicy(void){
 NSDictionary *speedy=[NSDictionary dictionaryWithContentsOfFile:jbroot(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.speedyads.plist")]?:[NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.speedyads.plist"];
 if([speedy[[@"enabled-" stringByAppendingString:gBundle]] boolValue]||[speedy[[@"pause-" stringByAppendingString:gBundle]] boolValue])return @{@"why":@"this app is on Bypass Blocking"};
 NSDictionary *state=ReadPlist(@"var/mobile/Library/MYbloXXOne/State.plist");
 if(state&&state[@"enabled"]&&![state[@"enabled"] boolValue])return @{@"why":@"protection is off"};
 NSDictionary *applied=ReadPlist(@"var/mobile/Library/MYbloXXOne/AppliedRules.plist");
 if(!applied)return @{@"why":@"the rules file cannot be read in this app"};
 NSArray *blocked=MBXRuleArray(applied[@"blocked"])?:@[],*allowed=MBXRuleArray(applied[@"allowed"])?:@[];
 NSDictionary *web=ReadPlist(@"var/mobile/Library/MYbloXXOne/WebsiteAllows.plist");
 gHasTemp=web&&MBXWebsiteTempLive(web).count>0;
 NSMutableArray *allow=[allowed mutableCopy];for(NSString *d in (web?MBXWebsiteLiveDomains(web):@[]))if(![allow containsObject:d])[allow addObject:d];
 if(!blocked.count)return @{@"why":@"no blocked domains"};
 if(blocked.count>MBX_WR_MAX_DOMAINS)blocked=[blocked subarrayWithRange:NSMakeRange(0,MBX_WR_MAX_DOMAINS)];
 return @{@"blocked":blocked,@"allowed":allow,@"why":@""};
}
static NSString *HashOf(NSArray *blocked,NSArray *allowed){
 NSString *text=[NSString stringWithFormat:@"%d|%@|%@",MBX_WK_FORMAT,[[blocked sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","],[[allowed sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","]];
 const char *c=text.UTF8String;unsigned long long h=1469598103934665603ULL;for(;*c;c++){h^=(unsigned char)*c;h*=1099511628211ULL;}
 return [NSString stringWithFormat:@"%@%d.%016llx",MBX_WR_PREFIX,MBX_WK_FORMAT,h];
}
static NSString *RulesJSON(NSArray *blocked,NSArray *allowed){
 NSMutableArray *rules=[NSMutableArray array];char a[800],b[800];
 NSArray *types=@[@"image",@"style-sheet",@"script",@"font",@"raw",@"svg-document",@"media",@"ping",@"fetch",@"websocket",@"other"];
 for(NSString *d in blocked)for(int kind=0;kind<2;kind++){if(!MBXWKPattern(d.UTF8String,kind,a,sizeof a))continue;[rules addObject:@{@"trigger":@{@"url-filter":[NSString stringWithUTF8String:a],@"resource-type":types},@"action":@{@"type":@"block"}}];}
 for(NSString *d in allowed)for(int kind=0;kind<2;kind++){if(!MBXWKPattern(d.UTF8String,kind,b,sizeof b))continue;[rules addObject:@{@"trigger":@{@"url-filter":[NSString stringWithUTF8String:b]},@"action":@{@"type":@"ignore-previous-rules"}}];}
 NSData *data=[NSJSONSerialization dataWithJSONObject:rules options:0 error:NULL];return data?[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]:nil;
}
// Main thread only. Removes our lists from every tracked controller, then adds `list` (nil = just remove). Idempotent: lists of the app itself are never touched.
static void Apply(WKContentRuleList *list){
 for(WKUserContentController *c in gControllers.allObjects){
  if(gList)[c removeContentRuleList:gList];
  if(list)[c addContentRuleList:list];
 }
 gList=list;
}
static void AttachTo(WKUserContentController *c){
 if(!c)return;if(!gControllers)gControllers=[NSHashTable weakObjectsHashTable];
 if(![gControllers containsObject:c])[gControllers addObject:c];
 if(gList)[c addContentRuleList:gList]; // adding the same list twice is harmless: WebKit keeps one entry per list identifier
}
static NSString *FilesSignature(void){
 NSMutableString *sig=[NSMutableString string];
 for(NSString *rel in @[@"var/mobile/Library/MYbloXXOne/State.plist",@"var/mobile/Library/MYbloXXOne/AppliedRules.plist",@"var/mobile/Library/MYbloXXOne/WebsiteAllows.plist",@"var/mobile/Library/Preferences/one.myxxdev.mybloxx.speedyads.plist"]){
  NSDictionary *a=[NSFileManager.defaultManager attributesOfItemAtPath:MBXRuleFile(rel) error:NULL];[sig appendFormat:@"%.3f|",[a.fileModificationDate timeIntervalSince1970]];
 }
 return sig;
}
// Cheap periodic check: reads the policy files only when one of them changed or a temporary allow is running.
static void Refresh(NSString *reason);
static void CheckForChange(void){NSString *sig=FilesSignature();if(!gHasTemp&&[sig isEqual:gSignature])return;gSignature=sig;Refresh(@"check");}
// Computes the policy and brings the attached list in line with it. Main thread. Safe to call as often as wanted: nothing changes when the policy hash is unchanged.
static void Refresh(NSString *reason){
 gSignature=FilesSignature();
 NSDictionary *policy=CurrentPolicy();NSString *why=policy[@"why"];
 if(why.length){
  gGeneration++;gWantedHash=@"";
  if(gList||gAttachedHash.length){Apply(nil);gAttachedHash=@"";Trace([NSString stringWithFormat:@"detached (%@): %@",reason,why]);}
  return;
 }
 NSString *hash=HashOf(policy[@"blocked"],policy[@"allowed"]);
 if([hash isEqual:gWantedHash])return; // already attached, or its compile is still running: never start a second one for the same policy
 gGeneration++;NSUInteger mine=gGeneration;gWantedHash=hash;
 WKContentRuleListStore *store=WKContentRuleListStore.defaultStore;
 void(^attach)(WKContentRuleList *,NSString *)=^(WKContentRuleList *list,NSString *how){
  if(mine!=gGeneration){Trace([NSString stringWithFormat:@"late %@ result dropped (generation %lu, now %lu)",how,(unsigned long)mine,(unsigned long)gGeneration]);return;}
  Apply(list);gAttachedHash=hash;Trace([NSString stringWithFormat:@"attached %@ (%@, %lu blocked, %lu allowed)",hash,how,(unsigned long)[policy[@"blocked"] count],(unsigned long)[policy[@"allowed"] count]]);
 };
 [store lookUpContentRuleListForIdentifier:hash completionHandler:^(WKContentRuleList *found,NSError *error){
  (void)error;
  if(found){attach(found,@"cached");return;}
  NSString *json=RulesJSON(policy[@"blocked"],policy[@"allowed"]);if(!json){Trace(@"compile skipped: no rules could be built");return;}
  double t0=NSProcessInfo.processInfo.systemUptime;
  [store compileContentRuleListForIdentifier:hash encodedContentRuleList:json completionHandler:^(WKContentRuleList *list,NSError *err){
   if(!list){Trace([NSString stringWithFormat:@"compile failed: %@",err.localizedDescription]);if(mine==gGeneration&&gList){Apply(nil);gAttachedHash=@"";}return;} // a failed compile leaves NO extra blocking behind
   Trace([NSString stringWithFormat:@"compiled in %.0f ms",(NSProcessInfo.processInfo.systemUptime-t0)*1000]);attach(list,@"compiled");
   // Old compiled lists of ours are removed so the app's storage does not grow with every rule change.
   [store getAvailableContentRuleListIdentifiers:^(NSArray<NSString *> *ids){for(NSString *i in ids)if([i hasPrefix:MBX_WR_PREFIX]&&![i isEqual:hash])[store removeContentRuleListForIdentifier:i completionHandler:^(__unused NSError *e){}];}];
  }];
 }];
}
// ---- hooks: every way a WKWebView (and so its controller) comes into being -------------------------------------------------------------------------
static IMP gInitFrame,gInitCoder;
static id InitFrame(id self_,SEL _cmd,CGRect frame,WKWebViewConfiguration *config){
 id v=((id(*)(id,SEL,CGRect,WKWebViewConfiguration *))gInitFrame)(self_,_cmd,frame,config);
 if(v)AttachTo(((WKWebView *)v).configuration.userContentController);return v;
}
static id InitCoder(id self_,SEL _cmd,NSCoder *coder){
 id v=((id(*)(id,SEL,NSCoder *))gInitCoder)(self_,_cmd,coder);
 if(v)AttachTo(((WKWebView *)v).configuration.userContentController);return v;
}
// Replaces the method only on WKWebView itself: when the class does not own it, an override is added so UIView (the superclass) is never changed.
static void Swizzle(SEL sel,IMP replacement,IMP *original){
 Method m=class_getInstanceMethod(WKWebView.class,sel);if(!m)return;
 *original=method_getImplementation(m);if(!class_addMethod(WKWebView.class,sel,replacement,method_getTypeEncoding(m)))*original=method_setImplementation(m,replacement);
}
void MBXWebRulesStart(void){
 @autoreleasepool{
  NSString *bundle=NSBundle.mainBundle.bundleIdentifier;if(!bundle.length||[bundle hasPrefix:@"com.apple."]||[bundle hasPrefix:@"net.myxxdev."]||[bundle hasPrefix:@"one.myxxdev.mybloxx"])return;
  NSDictionary *prefs=[NSDictionary dictionaryWithContentsOfFile:jbroot(MBX_ADS_PREFS_PATH)]?:[NSDictionary dictionaryWithContentsOfFile:MBX_ADS_PREFS_PATH];
  if(!MBXAdSDKSelected(prefs,bundle))return;      // the same gate as the SDK blocker: only apps the person selected
  if(!NSClassFromString(@"WKContentRuleListStore"))return;
  gBundle=bundle;gControllers=[NSHashTable weakObjectsHashTable];gAttachedHash=@"";gWantedHash=@"";
  Swizzle(@selector(initWithFrame:configuration:),(IMP)InitFrame,&gInitFrame);Swizzle(@selector(initWithCoder:),(IMP)InitCoder,&gInitCoder);
  // Start on the main thread (WKContentRuleListStore must be used there) as soon as the run loop is running, and follow the existing change signal.
  dispatch_async(dispatch_get_main_queue(),^{Refresh(@"launch");});
  int token=0;notify_register_dispatch("one.myxxdev.mybloxx.safariguard.changed",&token,dispatch_get_main_queue(),^(int t){(void)t;Refresh(@"rules changed");});
  // Coming back to the front re-reads the policy: a temporary allow that ran out, an exception that was added, or Bypass Blocking being switched.
  [NSNotificationCenter.defaultCenter addObserverForName:@"UIApplicationDidBecomeActiveNotification" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;Refresh(@"foreground");}];
  // A short timer follows temporary allows to their end while the app stays in front; it only does work when the policy file contents changed.
  static dispatch_source_t timer;timer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_get_main_queue());
  dispatch_source_set_timer(timer,dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC),5*NSEC_PER_SEC,NSEC_PER_SEC);dispatch_source_set_event_handler(timer,^{CheckForChange();});dispatch_resume(timer);
  Trace(@"web rules armed");
 }
}
