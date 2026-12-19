// MYbloXX In-App Ad Blocking: Threads. Ads only.
// PROVENANCE: written against interface evidence (class and selector names published by ThreadsPulse's Tweak.x, a class-dump based tweak;
// its repository carries no licence file, so no source text is used). Each rule below is an independent table entry that refuses one
// advertising-only call: the ad request, the sponsored items that come back, and their insertion into the feed. Posts, replies,
// follows, search and everything else are left alone. A rule whose class or method is missing or reshaped stays off.
#import <Foundation/Foundation.h>
#import "../../../Shared/MBXInAppAds.h"
#import "../../../Shared/MBXVersion.h"
#import "../../../Shared/MBXAdsReport.h"
#import "../../../Shared/MBXAdsRules.h"
#ifndef MBX_INAPPADS_TESTING
#import <roothide.h>
#endif
static const MBXAdsRule kThreadsRules[]={
 {"_TtC15IGBCNAdsManager15IGBCNAdsManager","startNewAdDeliveryWithSurfaceDelegate:sessionId:analyticsModule:","v@:@@@",NO,YES,"request"},
 {"_TtC15IGBCNAdsManager15IGBCNAdsManager","processSponsoredItems:projectedItems:analyticsModule:","v@:@@@",NO,YES,"feed"},
 {"_TtC15IGBCNAdsManager37BCNMainFeedAdsInsertionSurfaceHandler","adInsertionHandler:shouldTryToInsertSponsoredItem:atInsertionIndex:focusedIndex:insertionContext:","v@:@@qq@",NO,YES,"feed"},
 {"_TtC15IGBCNAdsManager37BCNMainFeedAdsInsertionSurfaceHandler","receivedSponsoredItems:intentAwareData:","v@:@@",NO,YES,"feed"},
 {"_TtC15IGBCNAdsManager37BCNMainFeedAdsInsertionSurfaceHandler","adPlatformDidDeliverSponsoredItem:atAdRequestIndex:","v@:@q",NO,YES,"feed"},
 {"IGAdFetcherManager","adFetcher:didReturnAdsResponse:paginationInfo:requestMetadata:isFromCache:adRequestExtraInfo:","v@:@@@@B@",NO,YES,"request"}};
NSUInteger MBXThreadsInstallHooks(NSUInteger *attempted){return MBXAdsInstallRules(@"threads",kThreadsRules,sizeof(kThreadsRules)/sizeof(kThreadsRules[0]),attempted);}
#ifndef MBX_INAPPADS_TESTING
void MBXAdsRun_threads(void){
 @autoreleasepool{
  NSDictionary *prefs=[NSDictionary dictionaryWithContentsOfFile:jbroot(MBX_ADS_PREFS_PATH)]?:[NSDictionary dictionaryWithContentsOfFile:MBX_ADS_PREFS_PATH];
  if(!MBXAdsModuleEnabled(prefs,@"threads"))return;
  MBXAdsReportLoaded(@"threads",@MBX_COMPONENT_VERSION);NSUInteger attempted=0,ok=MBXThreadsInstallHooks(&attempted);MBXAdsReportHooks(@"threads",ok,attempted,0);
 }
}
#endif
