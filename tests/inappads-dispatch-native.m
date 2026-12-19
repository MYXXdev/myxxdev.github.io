// The shared ad-blocking dylib's dispatcher: exactly one module starts, only in the app that owns it.
#define MBX_INAPPADS_TESTING 1
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>
static int ran[18];
void MBXAdsRun_youtube(void){ran[0]++;}void MBXAdsRun_instagram(void){ran[1]++;}void MBXAdsRun_tiktok(void){ran[2]++;}void MBXAdsRun_soundcloud(void){ran[3]++;}
void MBXAdsRun_reddit(void){ran[4]++;}void MBXAdsRun_youtubemusic(void){ran[5]++;}void MBXAdsRun_x(void){ran[6]++;}void MBXAdsRun_messenger(void){ran[7]++;}void MBXAdsRun_facebook(void){ran[8]++;}void MBXAdsRun_amazon(void){ran[9]++;}void MBXAdsRun_threads(void){ran[10]++;}void MBXAdsRun_gmail(void){ran[11]++;}void MBXAdsRun_appstore(void){ran[12]++;}void MBXAdsRun_douban(void){ran[13]++;}void MBXAdsRun_qqmusic(void){ran[14]++;}void MBXAdsRun_sogou(void){ran[15]++;}void MBXAdsRun_wechat(void){ran[16]++;}void MBXAdsRun_bilibili(void){ran[17]++;}
#import "../Companions/InAppAds/Dispatcher.m"
static int failures;
#define CHECK(c,m) do{if(c)printf("PASS %s\n",m);else{printf("FAIL %s\n",m);failures++;}}while(0)
static int total(void){int t=0;for(int i=0;i<18;i++)t+=ran[i];return t;}
int main(void){@autoreleasepool{
 NSArray *modules=@[@"youtube",@"instagram",@"tiktok",@"soundcloud",@"reddit",@"youtubemusic",@"x",@"messenger",@"facebook",@"amazon",@"threads",@"gmail",@"appstore",@"douban",@"qqmusic",@"sogou",@"wechat",@"bilibili"];
 // every catalogue bundle maps to its own module and starts that module alone
 for(NSDictionary *entry in MBXAdsCatalogue())for(NSString *bundle in entry[@"bundles"]){
  memset(ran,0,sizeof ran);
  NSString *module=MBXAdsModuleForBundle(bundle);
  CHECK([module isEqual:entry[@"module"]],([[NSString stringWithFormat:@"%@ maps to %@",bundle,entry[@"module"]] UTF8String]));
  CHECK(MBXAdsRunModule(module),"the owning module starts");
  NSUInteger index=[modules indexOfObject:module];
  CHECK(total()==1&&index!=NSNotFound&&ran[index]==1,([[NSString stringWithFormat:@"%@: exactly that one module ran",bundle] UTF8String]));
 }
 memset(ran,0,sizeof ran);
 CHECK(MBXAdsModuleForBundle(@"com.google.ios.youtube.ShareExtension")==nil,"an app extension never matches");
 CHECK(MBXAdsModuleForBundle(@"com.apple.springboard")==nil&&MBXAdsModuleForBundle(@"com.apple.mobilesafari")==nil,"system processes never match");
 CHECK(MBXAdsModuleForBundle(@"")==nil&&MBXAdsModuleForBundle(nil)==nil,"no identifier, no module");
 CHECK(!MBXAdsRunModule(nil)&&!MBXAdsRunModule(@"unknown"),"an unknown module starts nothing");
 CHECK(total()==0,"nothing ran for any of those");
 CHECK([MBXAdsCatalogue() count]==18,"eighteen modules in the shared dylib");
}
 return failures?1:0;}
