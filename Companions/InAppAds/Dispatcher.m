// MYbloXX In-App Ad Blocking: the one shared dylib. It is injected into the supported apps named in its bundle filter
// (MBXInAppAds.plist) and into exactly the apps the person selected under Ad Network Blocking (the helper adds them to the filter; com.apple.UIKit is never named). On load it identifies the process and starts exactly one module, the one whose catalogue entry lists this
// app. Every other module stays unloaded in that process: no hooks, no work.
// Each module still reads its own switch (default OFF) and reports its own diagnostics; nothing here changes either.
#import <Foundation/Foundation.h>
#import "../../Shared/MBXInAppAds.h"

void MBXAdsRun_youtube(void);void MBXAdsRun_instagram(void);void MBXAdsRun_tiktok(void);void MBXAdsRun_soundcloud(void);
void MBXAdsRun_reddit(void);void MBXAdsRun_youtubemusic(void);void MBXAdsRun_x(void);void MBXAdsRun_messenger(void);void MBXAdsRun_facebook(void);void MBXAdsRun_amazon(void);void MBXAdsRun_threads(void);void MBXAdsRun_gmail(void);void MBXAdsRun_douban(void);void MBXAdsRun_qqmusic(void);void MBXAdsRun_sogou(void);void MBXAdsRun_wechat(void);void MBXAdsRun_bilibili(void);void MBXAdsRun_appstore(void);
void MBXWebRulesStart(void); // web view blocking (WebRules/Module.m): returns at once unless this app is selected in Settings
void MBXAdSDKStart(void); // Ad Network Blocking (SDK/Module.m): returns at once unless this app is selected in Settings

// The module that owns this app, or nil. Matching is exact: an app extension (its identifier is longer) never matches.
NSString *MBXAdsModuleForBundle(NSString *bundle){
 if(![bundle isKindOfClass:NSString.class]||!bundle.length)return nil;
 for(NSDictionary *entry in MBXAdsCatalogue())if([entry[@"bundles"] containsObject:bundle])return entry[@"module"];
 return nil;
}
BOOL MBXAdsRunModule(NSString *module){
 static NSDictionary<NSString *,NSValue *> *table;
 static dispatch_once_t once;
 dispatch_once(&once,^{table=@{@"youtube":[NSValue valueWithPointer:(void *)MBXAdsRun_youtube],@"instagram":[NSValue valueWithPointer:(void *)MBXAdsRun_instagram],
  @"tiktok":[NSValue valueWithPointer:(void *)MBXAdsRun_tiktok],@"soundcloud":[NSValue valueWithPointer:(void *)MBXAdsRun_soundcloud],
  @"reddit":[NSValue valueWithPointer:(void *)MBXAdsRun_reddit],@"youtubemusic":[NSValue valueWithPointer:(void *)MBXAdsRun_youtubemusic],
  @"x":[NSValue valueWithPointer:(void *)MBXAdsRun_x],@"messenger":[NSValue valueWithPointer:(void *)MBXAdsRun_messenger],@"facebook":[NSValue valueWithPointer:(void *)MBXAdsRun_facebook],@"amazon":[NSValue valueWithPointer:(void *)MBXAdsRun_amazon],
  @"threads":[NSValue valueWithPointer:(void *)MBXAdsRun_threads],@"gmail":[NSValue valueWithPointer:(void *)MBXAdsRun_gmail],@"douban":[NSValue valueWithPointer:(void *)MBXAdsRun_douban],@"qqmusic":[NSValue valueWithPointer:(void *)MBXAdsRun_qqmusic],@"sogou":[NSValue valueWithPointer:(void *)MBXAdsRun_sogou],@"wechat":[NSValue valueWithPointer:(void *)MBXAdsRun_wechat],@"bilibili":[NSValue valueWithPointer:(void *)MBXAdsRun_bilibili],@"appstore":[NSValue valueWithPointer:(void *)MBXAdsRun_appstore]};});
 NSValue *entry=module?table[module]:nil;if(!entry)return NO;
 ((void(*)(void))entry.pointerValue)();return YES;
}
#ifndef MBX_INAPPADS_TESTING
__attribute__((constructor)) static void MBXAdsDispatch(void){
 @autoreleasepool{
  // The filter names only catalogue apps and the apps selected under Ad Network Blocking. This guard is a second line: a process that is
  // somehow loaded anyway (no catalogue module, not selected) does nothing beyond reading one small preferences file inside MBXAdSDKStart.
  MBXAdsRunModule(MBXAdsModuleForBundle(NSBundle.mainBundle.bundleIdentifier));
  MBXAdSDKStart();
  MBXWebRulesStart();
 }
}
#endif
