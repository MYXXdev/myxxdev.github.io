// MYbloXX In-App Ad Blocking: App Store. DISCOVERY ONLY, nothing is blocked.
// When the person switches on "Collect discovery details" in Settings > In-App Ad Blocking > Status, it writes bounded class, selector and
// view-type names to the system log (see Shared/MBXAdsDiscovery.h for exactly what is and is not collected) so sponsored placements can be
// identified from one device log and a real hook written. With that switch off it does nothing.
// It never reads account data, search text, app names, prices, images or any other content.
#import <Foundation/Foundation.h>
#import "../../../Shared/MBXInAppAds.h"
#import "../../../Shared/MBXVersion.h"
#ifndef MBX_ADS_COUNTER
#define MBX_ADS_COUNTER MBXAppStoreDiscoveryCounter // one class per module: they share one dylib (a test that includes several modules in one file keeps the first name)
#endif
#import "../../../Shared/MBXAdsDiscovery.h"
#ifndef MBX_INAPPADS_TESTING
#import <roothide.h>
#endif

// One collection. imageFragments limits class names to the App Store's own images; tests pass none.
NSDictionary *MBXAppStoreDiscoveryInfo(NSUInteger phase,NSArray<NSString *> *imageFragments,NSArray *windows,NSString *appVersion,NSString *osVersion){
 NSArray *classes=MBXAdsDiscoveryAdLikeClasses(imageFragments,MBX_ADS_DISCOVERY_MAX_ITEMS);
 NSMutableDictionary *selectors=[NSMutableDictionary dictionary];
 NSArray *keys=@[@"sponsor",@"advert",@"placement",@"impression",@"lockup",@"shelf",@"searchresult",@"model"];
 for(NSString *name in classes){
  if(selectors.count>=10)break;
  Class cls=NSClassFromString(name);NSArray *list=MBXAdsDiscoverySelectors(cls,keys,20);
  if(list.count)selectors[name]=@{@"chain":MBXAdsDiscoveryChain(cls),@"selectors":list};
 }
 NSDictionary *views=MBXAdsDiscoveryViewClasses(windows,4000);
 NSMutableDictionary *adViews=[NSMutableDictionary dictionary];
 for(NSString *name in views)if(MBXAdsDiscoveryNameLooksAdLike(name)&&adViews.count<15)adViews[name]=@{@"count":views[name],@"chain":MBXAdsDiscoveryChain(NSClassFromString(name))};
 return @{@"phase":@(phase),@"appVersion":appVersion?:@"",@"os":osVersion?:@"",@"adLikeClasses":classes,@"classSelectors":selectors,@"viewClasses":views,@"adLikeViews":adViews};
}
#ifndef MBX_INAPPADS_TESTING
#import <UIKit/UIKit.h>
// Started by the shared dispatcher only in the App Store's own process. A session starts it now, or later while the App Store is already open.
void MBXAdsRun_appstore(void){
 @autoreleasepool{
  MBXAdsDiscoveryWatch(@"appstore",^(NSString *session){
   MBXAdsDiscoveryStarted(@"appstore",[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]); // proves the collector ran and reached the service, not that Search was opened
   // 30 s and 100 s after the session starts: long enough to open the Search tab and scroll once between the two
   for(NSNumber *delay in @[@30,@100]){
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay.intValue*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
     NSString *version=[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
     MBXAdsDiscoveryLog(@"appstore",MBXAppStoreDiscoveryInfo(delay.unsignedIntegerValue,@[@"AppStore",@"JetEngine",@"AMSUI"],MBXAdsDiscoveryWindows(),version,UIDevice.currentDevice.systemVersion));
    });
   }
  });
 }
}
#endif
