#pragma once
// Why a website in Activity was blocked or let through, worked out from the rules MYbloXX really uses (not guessed from counts).
// Order is the PAC's own: a website allow (permanent, or a live "Allow for 2 minutes") wins, then your Allowed Domains, then your Blocked Domains,
// then the blocking list of the current mode. Matching is exact name or any name under it, plus wildcards (shared with the PAC meaning, Shared/MBXHostName.h).
// Codes: temp-allow | site-allow | allow-rule | block-rule | list-block | list-pass | unknown.
#import <Foundation/Foundation.h>
#import <JavaScriptCore/JavaScriptCore.h>
#import <dlfcn.h>
#import "MBXHostName.h"
#import "MBXWebsiteRules.h"
static inline BOOL MBXWhyHostIn(NSString *host,NSArray *rules){for(NSString *r in rules)if(MBXHostMatchesRule(host.UTF8String,r.UTF8String))return YES;return NO;}
// The rule-based part (no PAC needed). Returns the code, or nil when none of the person's own rules applies.
static inline NSString *MBXWhyByRules(NSString *host,NSDictionary *applied,NSDictionary *web){
 NSArray *live=MBXWebsiteTempLive(web);for(NSDictionary *e in live)if(MBXWhyHostIn(host,@[e[@"domain"]]))return @"temp-allow";
 if(MBXWhyHostIn(host,MBXRuleArray(web[@"domains"])?:@[]))return @"site-allow";
 if(MBXWhyHostIn(host,MBXRuleArray(applied[@"allowed"])?:@[]))return @"allow-rule";
 if(MBXWhyHostIn(host,MBXRuleArray(applied[@"blocked"])?:@[]))return @"block-rule";
 return nil;
}
static inline bool MBXWhyExpired(JSContextRef ctx,void *data){(void)ctx;(void)data;return true;}
// One evaluator for the base mode PAC, built once per script and reused for every row (parsing a large PAC for each row would be far too slow).
// Returns the PAC's own answer for the host: "DIRECT" or a PROXY line, nil when it cannot be asked.
static inline NSString *MBXWhyPACRoute(NSString *script,NSString *host){
 static JSContext *ctx;static NSUInteger scriptKey;static NSMutableDictionary *cache;
 if(!script.length||script.length>2097152||!host.length)return nil;
 if(!ctx||scriptKey!=script.hash){
  typedef void(*Limit)(JSContextGroupRef,double,bool(*)(JSContextRef,void *),void *);Limit limit=(Limit)dlsym(RTLD_DEFAULT,"JSContextGroupSetExecutionTimeLimit");if(!limit)return nil;
  JSContext *c=[JSContext new];[c evaluateScript:@"function dnsDomainIs(h,d){return h.slice(-d.length)===d;}function isPlainHostName(h){return h.indexOf('.')<0;}function shExpMatch(s,p){var r='^';for(var i=0;i<p.length;i++){var x=p.charAt(i);r+=x==='*'?'.*':x==='?'?'.':/[\\^$+.[\\]{}()|]/.test(x)?'\\\\'+x:x;}return new RegExp(r+'$').test(s);}function dnsResolve(h){return '0.0.0.0';}function isInNet(){return false;}function myIpAddress(){return '127.0.0.1';}"];
  [c evaluateScript:script];if(c.exception)return nil;
  limit(JSContextGetGroup(c.JSGlobalContextRef),.25,MBXWhyExpired,NULL);ctx=c;scriptKey=script.hash;cache=[NSMutableDictionary dictionary];
 }
 NSString *hit=cache[host];if(hit)return hit.length?hit:nil;
 JSValue *v=[ctx[@"FindProxyForURL"] callWithArguments:@[[NSString stringWithFormat:@"https://%@/",host],host]];
 NSString *route=!ctx.exception&&v.isString?v.toString:nil;if(ctx.exception)ctx.exception=nil;
 cache[host]=route?:@"";return route;
}
static inline BOOL MBXWhyRouteBlocks(NSString *route){return [route hasPrefix:@"PROXY 127.0.0.1:"]||[route hasPrefix:@"PROXY 8.8.8.8"];}
// Full answer: rules first, then the mode PAC. `pac` may be nil (code then stays unknown unless a rule decided).
static inline NSString *MBXWhyCode(NSString *host,NSDictionary *applied,NSDictionary *web,NSString *pac){
 NSString *byRule=MBXWhyByRules(host,applied,web);if(byRule)return byRule;
 NSString *route=pac?MBXWhyPACRoute(pac,host):nil;if(!route)return @"unknown";
 return MBXWhyRouteBlocks(route)?@"list-block":@"list-pass";
}
// The base PAC for the mode in State.plist, from the same folders the blocking service reads (PACCurrent, PAC, then the packaged set). Only the base: the person's rules are applied separately above.
static inline NSString *MBXWhyBasePAC(NSString *mode,NSString *dataRoot,NSString *packaged){
 if(![mode isKindOfClass:NSString.class]||!mode.length||[mode containsString:@"/"])return nil;
 for(NSString *folder in @[[dataRoot stringByAppendingPathComponent:@"PACCurrent"],[dataRoot stringByAppendingPathComponent:@"PAC"],packaged]){
  NSData *data=[NSData dataWithContentsOfFile:[folder stringByAppendingPathComponent:[mode stringByAppendingString:@".pac"]]];
  if(data.length<100||data.length>2*1024*1024)continue;
  NSString *text=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];if([text containsString:@"function FindProxyForURL"])return text;
 }
 return nil;
}
