// MYbloXX In-App Ad Blocking: Gmail. Ads only.
// PROVENANCE: written against interface evidence (the AdsCell and GBTAdsCellImpl class names and their row-height methods, published by
// gmail-no-ads by Hao Nguyen; no source text is used). The inbox's advertisement rows
// are given zero height, so they take no space; mail, labels, search and accounts are left alone. A rule whose class or method is
// missing or reshaped stays off.
#import <Foundation/Foundation.h>
#import "../../../Shared/MBXInAppAds.h"
#import "../../../Shared/MBXVersion.h"
#import "../../../Shared/MBXAdsReport.h"
#import "../../../Shared/MBXAdsRules.h"
#ifndef MBX_INAPPADS_TESTING
#import <roothide.h>
#endif
static const MBXAdsRule kGmailRules[]={
 {"AdsCell","heightForObject:width:expansionState:","d@:@d@",YES,NO,"slot"},
 {"AdsCell","heightForObject:width:","d@:@d",YES,NO,"slot"},
 {"GBTAdsCellImpl","heightForObject:width:expansionState:","d@:@d@",YES,NO,"slot"},
 {"GBTAdsCellImpl","heightForObject:width:","d@:@d",YES,NO,"slot"}};
NSUInteger MBXGmailInstallHooks(NSUInteger *attempted){return MBXAdsInstallRules(@"gmail",kGmailRules,sizeof(kGmailRules)/sizeof(kGmailRules[0]),attempted);}
#ifndef MBX_INAPPADS_TESTING
void MBXAdsRun_gmail(void){
 @autoreleasepool{
  NSDictionary *prefs=[NSDictionary dictionaryWithContentsOfFile:jbroot(MBX_ADS_PREFS_PATH)]?:[NSDictionary dictionaryWithContentsOfFile:MBX_ADS_PREFS_PATH];
  if(!MBXAdsModuleEnabled(prefs,@"gmail"))return;
  MBXAdsReportLoaded(@"gmail",@MBX_COMPONENT_VERSION);NSUInteger attempted=0,ok=MBXGmailInstallHooks(&attempted);MBXAdsReportHooks(@"gmail",ok,attempted,0);
 }
}
#endif
