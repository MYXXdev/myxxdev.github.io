// Writes the loader filters (action "adsfilter") so a library loads only where it is wanted, never through com.apple.UIKit:
//  * MBXInAppAds.plist: the catalogue apps plus exactly the apps switched on under Ad Network Blocking;
//  * MBXSuperSpeedAds.plist: exactly the apps selected in App Control.
// Each file is replaced atomically and read back; on any failure the previous filter is left in place and the result says so.
// Shared/MBXAdsFilter.h holds the rules (tests/ads-filter-native.m).
#include "../Shared/MBXAdsFilter.h"
static NSString *MBXLoaderFolder(void){return [MBXBootstrapRoot() stringByAppendingPathComponent:@"Library/MobileSubstrate/DynamicLibraries"];}
static int MBXWriteOneFilter(NSString *name,NSData *data){
 return MBXAdsFilterWriteFile(MBXLoaderFolder(),name,data,0,0,^(NSString *what){logLine([NSString stringWithFormat:@"ADSFILTER: %@: %@",name,what]);});
}
// Every bundle identifier found in an installed app's Info.plist (user apps and system apps), or nil if neither location could be read.
static NSSet<NSString *> *MBXInstalledBundleIDs(void){
 NSMutableSet *out=[NSMutableSet set];BOOL scanned=NO;
 NSString *user=@"/var/containers/Bundle/Application";
 NSArray *dirs=[FM() contentsOfDirectoryAtPath:user error:NULL];if(dirs){scanned=YES;
  for(NSString *d in dirs){NSString *base=[user stringByAppendingPathComponent:d];
   for(NSString *app in [FM() contentsOfDirectoryAtPath:base error:NULL])if([app hasSuffix:@".app"]){
    NSString *bid=[NSDictionary dictionaryWithContentsOfFile:[[base stringByAppendingPathComponent:app] stringByAppendingPathComponent:@"Info.plist"]][@"CFBundleIdentifier"];
    if(MBXAdsFilterBundleValid(bid))[out addObject:bid];}}}
 return scanned&&out.count?out:nil;
}
// Apps for the Reserve percentage: user apps, system apps in /Applications and jailbreak apps; nil if nothing could be listed.
static NSSet<NSString *> *MBXAllInstalledBundleIDs(void){
 NSMutableSet *out=[NSMutableSet setWithSet:MBXInstalledBundleIDs()?:[NSSet set]];BOOL scanned=out.count>0;
 for(NSString *root in @[@"/Applications",[MBXBootstrapRoot() stringByAppendingPathComponent:@"Applications"]]){
  NSArray *apps=[FM() contentsOfDirectoryAtPath:root error:NULL];if(apps)scanned=YES;
  for(NSString *app in apps)if([app hasSuffix:@".app"]){
   NSString *bid=[NSDictionary dictionaryWithContentsOfFile:[[root stringByAppendingPathComponent:app] stringByAppendingPathComponent:@"Info.plist"]][@"CFBundleIdentifier"];
   if(MBXAdsFilterBundleValid(bid))[out addObject:bid];}}
 return scanned&&out.count?out:nil;
}
static NSDictionary *MBXReadPrefsFile(NSString *logical){NSString *p=MBXDataPath(logical);return p.length?[NSDictionary dictionaryWithContentsOfFile:p]:nil;} // missing file: nothing selected
static int MBXWriteAdsFilter(void){
 NSDictionary *ads=MBXReadPrefsFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.inappads.plist")?:@{};
 NSDictionary *speedy=MBXReadPrefsFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.speedyads.plist")?:@{};
 NSArray *speedyBundles=MBXSpeedyFilterBundles(speedy);
 NSSet *installed=MBXInstalledBundleIDs();if(!installed)logLine(@"ADSFILTER: installed apps could not be listed; the selection is used as saved");
 NSArray *coverBundles=MBXCoverFilterBundles(MBXReadPrefsFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.applock.plist")?:@{});
 NSDictionary *reserve=MBXReadPrefsFile(@"/var/mobile/Library/Preferences/com.myxxdev.reserve.plist")?:@{};
 BOOL spoofOn=reserve[@"enabled"]==nil||[reserve[@"enabled"] boolValue];   // the adjusted percentage is part of MYXX Reserve, so it follows the one switch
 NSSet *allApps=spoofOn?MBXAllInstalledBundleIDs():nil;if(spoofOn&&!allApps)logLine(@"ADSFILTER: apps could not be listed; the adjusted percentage stays in SpringBoard only");
 int d=MBXWriteOneFilter(@"MBXReserveDisplay.plist",MBXAdsFilterPlist(MBXReserveDisplayBundles(spoofOn,allApps)));
 int a=MBXWriteOneFilter(@"MBXInAppAds.plist",MBXAdsFilterPlist(MBXAdsFilterBundlesInstalled(ads,installed)));
 int b=MBXWriteOneFilter(@"MBXSuperSpeedAds.plist",speedyBundles?MBXAdsFilterPlist(speedyBundles):nil);
 int c=MBXWriteOneFilter(@"MBXPrivacyCover.plist",coverBundles?MBXAdsFilterPlist(coverBundles):nil);
 return a?a:(b?b:(c?c:d));
}
