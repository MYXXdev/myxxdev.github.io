// MYbloXX In-App Ad Blocking: Sogou Input. Ads only.
// PROVENANCE: written against interface evidence (class and selector names published by sougouinputNoAds (iOS宝藏, MIT)); no source text is used, but the choice of
// which methods to switch off follows it. See NOTICE.md in usr/share/doc/mybloxx-inappads. Each rule below is a table entry that switches
// off one advertising-only method (see Shared/MBXAdsRules.h). Everything else in the app, including the unlock or jailbreak-detection
// changes some of that project also makes, is deliberately left alone. A rule whose class or method is missing or has a different
// signature in the installed version stays off.
#import <Foundation/Foundation.h>
#import "../../../Shared/MBXInAppAds.h"
#import "../../../Shared/MBXVersion.h"
#import "../../../Shared/MBXAdsReport.h"
#import "../../../Shared/MBXAdsRules.h"
#ifndef MBX_INAPPADS_TESTING
#import <roothide.h>
#endif
static const MBXAdsRule kSogouRules[]={
 {"TGGDTSplashViewController","isShowSplash","B@:",NO,YES,"slot"},
 {"SGSAmsAdCell","initAmsAdViewWithModel:","v@:@",NO,YES,"slot"},
 {"SGSGDTNativeAdMixedBannerView","setupWithUnifiedNativeAdObject:","v@:@",NO,YES,"slot"},
 {"SGSGDTNativeAdMixedCommonView","setupWithUnifiedNativeAdObject:","v@:@",NO,YES,"slot"}};
NSUInteger MBXSogouInstallHooks(NSUInteger *attempted){return MBXAdsInstallRules(@"sogou",kSogouRules,sizeof(kSogouRules)/sizeof(kSogouRules[0]),attempted);}
#ifndef MBX_INAPPADS_TESTING
void MBXAdsRun_sogou(void){
 @autoreleasepool{
  NSDictionary *prefs=[NSDictionary dictionaryWithContentsOfFile:jbroot(MBX_ADS_PREFS_PATH)]?:[NSDictionary dictionaryWithContentsOfFile:MBX_ADS_PREFS_PATH];
  if(!MBXAdsModuleEnabled(prefs,@"sogou"))return;
  MBXAdsReportLoaded(@"sogou",@MBX_COMPONENT_VERSION);NSUInteger attempted=0,ok=MBXSogouInstallHooks(&attempted);MBXAdsReportHooks(@"sogou",ok,attempted,0);
 }
}
#endif
