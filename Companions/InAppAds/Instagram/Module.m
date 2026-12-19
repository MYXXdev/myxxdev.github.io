// MYbloXX In-App Ad Blocking: Instagram. Ads only.
// Credits and licence terms for the techniques this module builds on: usr/share/doc/mybloxx-inappads/NOTICE.md.
// Keeps only ad handling: sponsored items are dropped and the ad pipeline is not created. Shopping, suggestions and downloads
// are untouched. It skips any hook whose class or selector is missing and reports counts to MYbloXX's local service.
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import "../../../Shared/MBXInAppAds.h"
#import "../../../Shared/MBXVersion.h"
#import "../../../Shared/MBXAdsReport.h"
#ifndef MBX_INAPPADS_TESTING
#import <roothide.h>
#endif

static IMP origMain,origSundial,origContextual,origVideo,origChaining,origExplore,origExploreSwift;
static IMP origStoryPoolInit,origStoryMgrInit,origStoryFetchInit,origStoryParse,origSundialParse;

static BOOL MBXIGBool(id object,const char *selector){
 SEL sel=sel_registerName(selector);return [object respondsToSelector:sel]&&((BOOL(*)(id,SEL))objc_msgSend)(object,sel);
}
// An item is an ad only when the app itself says so: a feed item flagged sponsored, or an ad model object.
BOOL MBXInstagramItemIsAd(id item){
 if(!item)return NO;
 Class feedItem=objc_getClass("IGFeedItem"),adItem=objc_getClass("IGAdItem"),grid=objc_getClass("IGDiscoveryGridItem");
 if(adItem&&[item isKindOfClass:adItem])return YES;
 if(feedItem&&[item isKindOfClass:feedItem]&&(MBXIGBool(item,"isSponsored")||MBXIGBool(item,"isSponsoredApp")))return YES;
 if(grid&&[item isKindOfClass:grid]){
  id model=[item respondsToSelector:sel_registerName("model")]?((id(*)(id,SEL))objc_msgSend)(item,sel_registerName("model")):nil;
  if(adItem&&model&&[model isKindOfClass:adItem])return YES;
 }
 return NO;
}
static NSArray *filterList(IMP original,id self_,SEL _cmd,id adapter){
 NSArray *list=original?((NSArray *(*)(id,SEL,id))original)(self_,_cmd,adapter):nil;
 NSArray *kept=MBXAdsFilter(list,^BOOL(id item){return MBXInstagramItemIsAd(item);});
 if(kept!=list)MBXAdsNoteDecisions(@"instagram",@"feed",list.count-kept.count);
 return kept;
}
#define LIST_HOOK(NAME,ORIG) static NSArray *NAME(id self_,SEL _cmd,id adapter){return filterList(ORIG,self_,_cmd,adapter);}
LIST_HOOK(hookMain,origMain)LIST_HOOK(hookSundial,origSundial)LIST_HOOK(hookContextual,origContextual)
LIST_HOOK(hookVideo,origVideo)LIST_HOOK(hookChaining,origChaining)LIST_HOOK(hookExplore,origExplore)LIST_HOOK(hookExploreSwift,origExploreSwift)
// Ad pipelines: not created at all, so no ad is fetched and no slot is reserved. The originals are not called, so
// nothing is half-initialised. The never-initialised instance is deliberately not released: running dealloc on an
// object whose initialiser never ran is the riskier choice, and one small object per launch is the whole cost.
static id hookNilInit2(id self_,SEL _cmd,id a,id b){MBXAdsNoteDecisions(@"instagram",@"story",1);return nil;}
static id hookNilInit1(id self_,SEL _cmd,id a){MBXAdsNoteDecisions(@"instagram",@"story",1);return nil;}
static id hookNilParse(id self_,SEL _cmd,id response){MBXAdsNoteDecisions(@"instagram",@"reel",1);return nil;}

NSUInteger MBXInstagramInstallHooks(NSUInteger *attempted){
 struct H{const char *cls,*sel;IMP imp;IMP *orig;} table[]={
  {"IGMainFeedListAdapterDataSource","objectsForListAdapter:",(IMP)hookMain,&origMain},
  {"IGSundialFeedDataSource","objectsForListAdapter:",(IMP)hookSundial,&origSundial},
  {"IGContextualFeedViewController","objectsForListAdapter:",(IMP)hookContextual,&origContextual},
  {"IGVideoFeedViewController","objectsForListAdapter:",(IMP)hookVideo,&origVideo},
  {"IGChainingFeedViewController","objectsForListAdapter:",(IMP)hookChaining,&origChaining},
  {"IGExploreListKitDataSource","objectsForListAdapter:",(IMP)hookExplore,&origExplore},
  {"_TtC28IGExploreViewControllerSwift26IGExploreListKitDataSource","objectsForListAdapter:",(IMP)hookExploreSwift,&origExploreSwift},
  {"IGStoryAdPool","initWithUserSession:",(IMP)hookNilInit1,&origStoryPoolInit},
  {"IGStoryAdsManager","initWithUserSession:storyViewerLoggingContext:storyFullscreenSectionLoggingContext:viewController:",(IMP)hookNilInit2,&origStoryMgrInit},
  {"IGStoryAdsFetcher","initWithUserSession:delegate:",(IMP)hookNilInit2,&origStoryFetchInit},
  {"IGStoryAdsResponseParser","parsedObjectFromResponse:",(IMP)hookNilParse,&origStoryParse},
  {"IGSundialAdsResponseParser","parsedObjectFromResponse:",(IMP)hookNilParse,&origSundialParse}};
 NSUInteger count=sizeof(table)/sizeof(table[0]),ok=0;
 for(NSUInteger i=0;i<count;i++)if(MBXAdsHookNamed(table[i].cls,table[i].sel,NO,table[i].imp,table[i].orig))ok++;
 if(attempted)*attempted=count;return ok;
}
#ifndef MBX_INAPPADS_TESTING
// Started by the shared dispatcher (Companions/InAppAds/Dispatcher.m) only in this app's own process.
void MBXAdsRun_instagram(void){
 @autoreleasepool{
  NSDictionary *prefs=[NSDictionary dictionaryWithContentsOfFile:jbroot(MBX_ADS_PREFS_PATH)]?:[NSDictionary dictionaryWithContentsOfFile:MBX_ADS_PREFS_PATH];
  if(!MBXAdsModuleEnabled(prefs,@"instagram"))return;
  MBXAdsReportLoaded(@"instagram",@MBX_COMPONENT_VERSION);NSUInteger attempted=0,ok=MBXInstagramInstallHooks(&attempted);MBXAdsReportHooks(@"instagram",ok,attempted,0);
 }
}
#endif
