#import "../Shared/MBXLoopback.h"
#import "../Shared/MBXWebsiteRules.h"
#import "../Shared/MBXBrowserPolicy.h"
#import "../Shared/MBXVersion.h"
#import "../Shared/MBXAdsReport.h"
#if !defined(MBX_BRIDGE_TESTING)
#import <roothide.h>
#endif
static NSMutableDictionary *browserEvents;
static NSString *bridgeFile(NSString *relative){
#ifdef MBX_BRIDGE_TESTING
 NSString *fixture=NSProcessInfo.processInfo.environment[@"MBX_FIXTURE_ROOT"];if(fixture.length)return [fixture stringByAppendingPathComponent:relative];
#endif
 NSString *path=[@"/" stringByAppendingString:relative];
#if defined(MBX_BRIDGE_TESTING)
 return path;
#else
 // MYbloXX-owned preferences live inside the writable jailbreak root.
 // The stock managed preference path is read-only from RootHide and used
 // for detection only, never for a write.
 if([path hasPrefix:@"/var/Managed Preferences/"])
  return path; // Native process: the actual iOS managed-preferences location.
 return jbroot(path);
#endif
}
#import "../Shared/MBXProxyCheck.h"
static NSDictionary *guardPreferences(void){return [NSDictionary dictionaryWithContentsOfFile:bridgeFile(@"var/mobile/Library/Preferences/one.myxxdev.mybloxx.safariguard.plist")]?:@{};}
// What the Status page shows: plain facts read from what the components recorded, nothing guessed from a switch or an open port.
// No secret, address, log line or internal name is included.
static NSDictionary *bridgePlist(NSString *rel){NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:bridgeFile(rel)];return [d isKindOfClass:NSDictionary.class]?d:@{};}
static NSNumber *bridgeEpoch(id v){return [v isKindOfClass:NSDate.class]?@((long long)[(NSDate *)v timeIntervalSince1970]):nil;}
static NSDictionary *statusSnapshot(void){
 NSString *base=@"var/mobile/Library/MYbloXXOne/";
 NSDictionary *state=bridgePlist([base stringByAppendingString:@"State.plist"]),*rt=bridgePlist([base stringByAppendingString:@"RuntimeStatus.plist"]),*up=bridgePlist([base stringByAppendingString:@"Updates.plist"]),*ac=bridgePlist([base stringByAppendingString:@"AppControlSession.plist"]);
 NSDictionary *rules=guardPreferences();
 NSMutableDictionary *o=[NSMutableDictionary dictionary];
 o[@"release"]=@MBX_RELEASE_LABEL;o[@"now"]=@((long long)[NSDate.date timeIntervalSince1970]);
 o[@"known"]=@(state[@"enabled"]!=nil);o[@"enabled"]=@([state[@"enabled"] boolValue]);
 o[@"mode"]=[state[@"mode"] isKindOfClass:NSString.class]?state[@"mode"]:@"";
 NSMutableDictionary *r=[NSMutableDictionary dictionary];for(NSString *k in @[@"state",@"verification"])if([rt[k] isKindOfClass:NSString.class])r[k]=rt[k];
 if(bridgeEpoch(rt[@"time"]))r[@"publishedAt"]=bridgeEpoch(rt[@"time"]);if(bridgeEpoch(rt[@"verifiedAt"]))r[@"verifiedAt"]=bridgeEpoch(rt[@"verifiedAt"]);
 o[@"runtime"]=r;o[@"paused"]=@([ac[@"active"] boolValue]);
 o[@"pin"]=@([bridgePlist([base stringByAppendingString:@"PinState.plist"])[@"enabled"] boolValue]); // on or off only
 NSMutableDictionary *u=[NSMutableDictionary dictionary];u[@"known"]=@(up[@"automatic"]!=nil);u[@"automatic"]=@([up[@"automatic"] boolValue]);
 if(bridgeEpoch(up[@"lastAttempt"]))u[@"lastAttempt"]=bridgeEpoch(up[@"lastAttempt"]);o[@"updates"]=u;
 o[@"popups"]=@{@"on":@([rules[@"BlockPopups"] boolValue]),@"blocked":@([rules[@"Blocked"] isKindOfClass:NSArray.class]?[rules[@"Blocked"] count]:0),@"allowed":@([rules[@"Allowed"] isKindOfClass:NSArray.class]?[rules[@"Allowed"] count]:0)};
 return o;
}
static NSDictionary *browserConfig(void){
 NSDictionary *settings=guardPreferences();NSMutableDictionary *pac=[@{@"active":@NO,@"reason":@"Protection is disabled"} mutableCopy];
 { // The runtime configuration iOS actually reads is authoritative, not stale saved state.
  NSDictionary *runtime=MBXRuntimeStatus();NSString *state=runtime[@"state"];
  NSDictionary *reasons=@{@"disabled":@"Protection is disabled",@"target-missing":@"Runtime configuration is missing",@"target-invalid":@"Runtime configuration is invalid",@"legacy-url":@"Legacy PAC-URL configuration; repair to the inline PAC",@"experiment":@"Inline-PAC experiment is active",@"foreign":@"Managed link is not MYbloXX-owned",@"unverified":@"Runtime configuration could not be verified"};
  pac[@"reason"]=reasons[state]?:@"Managed link is not MYbloXX-owned";
  NSString *script=[runtime[@"script"] isKindOfClass:NSString.class]?runtime[@"script"]:nil;
  if([runtime[@"enabled"] boolValue]&&[script containsString:@"function FindProxyForURL"]){
   NSDictionary *saved=[NSDictionary dictionaryWithContentsOfFile:bridgeFile(@"var/mobile/Library/MYbloXXOne/State.plist")];
   NSString *mode=[saved[@"mode"] isKindOfClass:NSString.class]?saved[@"mode"]:@"Default";
   pac[@"active"]=@YES;pac[@"reason"]=@"Configured inline PAC (attribution source)";pac[@"script"]=script;pac[@"mode"]=mode;
  }
 }
 // Domain exceptions (permanent + unexpired temporary) also override Shield's own custom block rules.
 return @{@"version":@MBX_COMPONENT_VERSION,@"rules":settings,@"pac":pac,@"siteExceptions":MBXWebsiteLiveDomains([NSDictionary dictionaryWithContentsOfFile:MBXWebsiteFile()])};
}
static BOOL boundedToken(NSString *v,NSString *allowed,NSUInteger max){if(![v isKindOfClass:NSString.class]||v.length>max)return NO;NSCharacterSet *ok=[NSCharacterSet characterSetWithCharactersInString:allowed];return [v rangeOfCharacterFromSet:ok.invertedSet].location==NSNotFound;}
static BOOL recordBrowserEvent(NSArray<NSURLQueryItem *> *items){
 NSMutableDictionary *q=[NSMutableDictionary dictionary];for(NSURLQueryItem *item in items)if(item.value.length<=100)q[item.name]=item.value;
 NSString *app=q[@"app"],*phase=q[@"phase"];BOOL probe=[app isEqual:@"mybloxx.networkprobe"];
 // Every name the components can send is listed here; an unknown name is refused, so a new event must be added deliberately.
 NSArray *phases=@[@"loaded",@"hook_enabled",@"proxy_query",@"proxy_resolve",@"navigation_seen",@"bridge_ready",@"bridge_failed",@"blocked_rule",@"blocked_pac",@"redirected",@"js_unavailable",@"js_error",@"ui_fallback",
  @"window_hook_seen",@"popup_allowed",@"popup_blocked",@"permission_consumed",@"host_unsupported",@"shield_off"];
 if(!(probe||MBXBrowserInjects(app))||![phases containsObject:phase])return NO;
 NSString *ver=boundedToken(q[@"ver"],@"0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ.-_",40)?q[@"ver"]:@"unknown";
 @synchronized(browserEvents){
  NSMutableDictionary *event=[browserEvents[app] mutableCopy]?:[NSMutableDictionary dictionary];
  event[@"loaded"]=@YES;if([phase hasPrefix:@"blocked_"])event[@"lastBlock"]=phase;event[@"phase"]=phase;event[@"time"]=[NSDate.date description];event[@"version"]=ver;
  if([phase isEqual:@"loaded"])event[@"loaded"]=@YES;
  if([phase isEqual:@"navigation_seen"]){event[@"navigationSeen"]=@YES;event[@"navigation"]=@YES;}
  if([phase isEqual:@"redirected"])event[@"redirected"]=@YES;
  if([phase isEqual:@"window_hook_seen"])event[@"windowHook"]=@YES;
  if([phase isEqual:@"host_unsupported"])event[@"hostUnsupported"]=@YES;
  if([phase isEqual:@"bridge_ready"]){event[@"bridgeReady"]=@YES;event[@"bridgeFailed"]=@NO;}
  if([phase isEqual:@"bridge_failed"]){event[@"bridgeReady"]=@NO;event[@"bridgeFailed"]=@YES;}
  if([phase isEqual:@"shield_off"])event[@"shieldOff"]=@YES;
  if([phase isEqual:@"popup_allowed"]||[phase isEqual:@"popup_blocked"]||[phase isEqual:@"permission_consumed"]){event[@"shieldOff"]=@NO;NSString *k=[phase isEqual:@"popup_allowed"]?@"popupAllowedCount":[phase isEqual:@"popup_blocked"]?@"popupBlockedCount":@"permissionConsumedCount";event[k]=@([event[k] integerValue]+1);}
  if(probe){if([phase isEqual:@"proxy_query"])event[@"proxyQueryObserved"]=@YES;if([phase isEqual:@"proxy_resolve"])event[@"proxyResolveObserved"]=@YES;if([phase isEqual:@"hook_enabled"])event[@"hookEnabled"]=@YES;
   NSString *process=q[@"process"]?:@"",*bundle=q[@"bundle"]?:@"";if(process.length<=80&&bundle.length<=100){event[@"process"]=process;event[@"bundle"]=bundle;event[@"cfnetworkEnabled"]=@([q[@"enabled"] isEqual:@"1"]);event[@"localhostPAC"]=@([q[@"local"] isEqual:@"1"]);}}
  browserEvents[app]=event;
 }
 return YES;
}
