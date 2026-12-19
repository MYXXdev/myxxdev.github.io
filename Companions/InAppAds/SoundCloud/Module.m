// MYbloXX In-App Ad Blocking: SoundCloud. Ads only.
// Credits and licence terms for the techniques this module builds on: usr/share/doc/mybloxx-inappads/NOTICE.md.
// Answers "no" to the app's two ad-permission checks (ads request permitter and banner feature provider). It does not touch
// the subscriber flag and reports counts to MYbloXX's local service. Class names are Swift-mangled and version specific; a
// rename leaves the hook off.
#import <Foundation/Foundation.h>
#import "../../../Shared/MBXInAppAds.h"
#import "../../../Shared/MBXVersion.h"
#import "../../../Shared/MBXAdsReport.h"
#ifndef MBX_INAPPADS_TESTING
#import <roothide.h>
#endif
static IMP origPermit,origBanner,origProtocolClasses;
// SoundCloud fetches its audio and video ads from soundcloud.com/ads/... : the same host as the app's own API, so the network layer
// (which sees hosts, not paths, inside HTTPS) cannot tell them apart. Those requests are refused here with an ordinary connection
// failure, so the app sees a failed ad request, never a fake ad. Nothing else on soundcloud.com is touched.
BOOL MBXSoundCloudRequestIsAd(NSURLRequest *request){
 NSURL *url=request.URL;NSString *host=url.host.lowercaseString;if(!host.length)return NO;
 if([host isEqualToString:@"promoted.soundcloud.com"])return YES;
 if(![host isEqualToString:@"soundcloud.com"]&&![host hasSuffix:@".soundcloud.com"])return NO;
 NSString *path=url.path;return [path isEqualToString:@"/ads"]||[path hasPrefix:@"/ads/"];
}
@interface MBXSoundCloudAdProtocol:NSURLProtocol
@end
@implementation MBXSoundCloudAdProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request{return MBXSoundCloudRequestIsAd(request);}
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request{return request;}
- (void)startLoading{
 MBXAdsNoteDecisions(@"soundcloud",@"request",1);
 [self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotConnectToHost userInfo:nil]];
}
- (void)stopLoading{}
@end
// Sessions only consult the protocol classes in their own configuration, so ours is added to each (once).
static NSArray *hookProtocolClasses(id self_,SEL _cmd){
 NSArray *classes=origProtocolClasses?((NSArray *(*)(id,SEL))origProtocolClasses)(self_,_cmd):nil;
 if(![classes isKindOfClass:NSArray.class])classes=@[];
 if([classes containsObject:MBXSoundCloudAdProtocol.class])return classes;
 return [@[MBXSoundCloudAdProtocol.class] arrayByAddingObjectsFromArray:classes];
}
// The original answer tells whether the app was about to request ads; only then is a decision counted.
static BOOL answer(IMP original,id self_,SEL _cmd){
 BOOL wanted=original?((BOOL(*)(id,SEL))original)(self_,_cmd):NO;
 if(wanted)MBXAdsNoteDecisions(@"soundcloud",@"request",1);
 return NO;
}
static BOOL answerPermit(id self_,SEL _cmd){return answer(origPermit,self_,_cmd);}
static BOOL answerBanner(id self_,SEL _cmd){return answer(origBanner,self_,_cmd);}
NSUInteger MBXSoundCloudInstallHooks(NSUInteger *attempted){
 NSUInteger ok=0;
 // Asked before any ad request: audio ads in the queue, banners and interstitials.
 if(MBXAdsHookNamed("_TtC10SoundCloud19AdsRequestPermitter","shouldRequestAds",NO,(IMP)answerPermit,&origPermit))ok++;
 // Banner slots on track, playlist, profile and search pages: not asked for, so no empty box is left.
 if(MBXAdsHookNamed("_TtC3Ads30DisplayAdBannerFeatureProvider","canRequestAdBanner",NO,(IMP)answerBanner,&origBanner))ok++;
 // Requests made through the shared session and older APIs, and through every session configuration.
 [NSURLProtocol registerClass:MBXSoundCloudAdProtocol.class];
 if(MBXAdsHookNamed("NSURLSessionConfiguration","protocolClasses",NO,(IMP)hookProtocolClasses,&origProtocolClasses))ok++;
 if(attempted)*attempted=3;return ok;
}
#ifndef MBX_INAPPADS_TESTING
// Started by the shared dispatcher (Companions/InAppAds/Dispatcher.m) only in this app's own process.
void MBXAdsRun_soundcloud(void){
 @autoreleasepool{
  NSDictionary *prefs=[NSDictionary dictionaryWithContentsOfFile:jbroot(MBX_ADS_PREFS_PATH)]?:[NSDictionary dictionaryWithContentsOfFile:MBX_ADS_PREFS_PATH];
  if(!MBXAdsModuleEnabled(prefs,@"soundcloud"))return;
  MBXAdsReportLoaded(@"soundcloud",@MBX_COMPONENT_VERSION);NSUInteger attempted=0,ok=MBXSoundCloudInstallHooks(&attempted);MBXAdsReportHooks(@"soundcloud",ok,attempted,0);
 }
}
#endif
