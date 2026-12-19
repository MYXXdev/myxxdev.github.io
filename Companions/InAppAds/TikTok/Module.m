// MYbloXX In-App Ad Blocking: TikTok. Ads only.
// Credits and licence terms for the techniques this module builds on: usr/share/doc/mybloxx-inappads/NOTICE.md.
// Hooks the ad test on the video model and the initialisers that create an ad model, and discards it. LIVE, downloads,
// auto-scroll and everything else are untouched. No filesystem paths are used.
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import "../../../Shared/MBXInAppAds.h"
#import "../../../Shared/MBXVersion.h"
#import "../../../Shared/MBXAdsReport.h"
#ifndef MBX_INAPPADS_TESTING
#import <roothide.h>
#endif

static IMP origInit,origInitDict;

static BOOL sendBool(id o,const char *s){SEL sel=sel_registerName(s);return [o respondsToSelector:sel]&&((BOOL(*)(id,SEL))objc_msgSend)(o,sel);}
static id sendObject(id o,const char *s){SEL sel=sel_registerName(s);return [o respondsToSelector:sel]?((id(*)(id,SEL))objc_msgSend)(o,sel):nil;}
BOOL MBXTikTokAwemeIsAd(id aweme){
 if(!aweme)return NO;
 if(sendBool(aweme,"isAds")||sendBool(aweme,"isAdsOrPseudoAds"))return YES;
 if(sendBool(aweme,"checkIsAd")||sendBool(aweme,"isHardAdModel")||sendBool(aweme,"isHardAd"))return YES; // Douyin names the same decision differently (DYYY's classifier)
 if(sendObject(aweme,"adInfo")||sendObject(aweme,"adOrPseudoAdModel"))return YES;
 SEL adType=sel_registerName("adType");
 return [aweme respondsToSelector:adType]&&((long(*)(id,SEL))objc_msgSend)(aweme,adType)!=0;
}
// An ad model is never handed to the feed: the initialiser answers nil and the half-built object is released. An initialiser returns an
// owned (+1) object, so both the original call and these replacements are declared that way and ARC keeps the counts balanced: the
// object is released here when it is an ad, and ownership passes to the caller when it is not.
typedef __attribute__((ns_returns_retained)) id (*MBXTikTokInitIMP)(id,SEL);
typedef __attribute__((ns_returns_retained)) id (*MBXTikTokInitDictIMP)(id,SEL,id,NSError **);
__attribute__((ns_returns_retained)) static id hookInit(id self,SEL _cmd){
 id result=((MBXTikTokInitIMP)origInit)(self,_cmd);
 if(result&&MBXTikTokAwemeIsAd(result)){MBXAdsNoteDecisions(@"tiktok",@"video",1);return nil;}
 return result;
}
__attribute__((ns_returns_retained)) static id hookInitDict(id self,SEL _cmd,id dictionary,NSError **error){
 id result=((MBXTikTokInitDictIMP)origInitDict)(self,_cmd,dictionary,error);
 if(result&&MBXTikTokAwemeIsAd(result)){MBXAdsNoteDecisions(@"tiktok",@"video",1);return nil;}
 return result;
}
NSUInteger MBXTikTokInstallHooks(NSUInteger *attempted){
 NSUInteger ok=0;
 if(MBXAdsHookNamed("AWEAwemeModel","init",NO,(IMP)hookInit,&origInit))ok++;
 if(MBXAdsHookNamed("AWEAwemeModel","initWithDictionary:error:",NO,(IMP)hookInitDict,&origInitDict))ok++;
 if(attempted)*attempted=2;return ok;
}
#ifndef MBX_INAPPADS_TESTING
// Started by the shared dispatcher (Companions/InAppAds/Dispatcher.m) only in this app's own process.
void MBXAdsRun_tiktok(void){
 @autoreleasepool{
  NSDictionary *prefs=[NSDictionary dictionaryWithContentsOfFile:jbroot(MBX_ADS_PREFS_PATH)]?:[NSDictionary dictionaryWithContentsOfFile:MBX_ADS_PREFS_PATH];
  if(!MBXAdsModuleEnabled(prefs,@"tiktok"))return;
  MBXAdsReportLoaded(@"tiktok",@MBX_COMPONENT_VERSION);NSUInteger attempted=0,ok=MBXTikTokInstallHooks(&attempted);MBXAdsReportHooks(@"tiktok",ok,attempted,0);
 }
}
#endif
