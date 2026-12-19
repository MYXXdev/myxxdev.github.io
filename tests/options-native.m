#import <Foundation/Foundation.h>
#import "../Shared/MBXOptions.h"
#import "../Shared/MBXModeNames.h"
static int failures=0;
#define CHECK(c,m) do{if(!(c)){fprintf(stderr,"FAIL: %s (line %d)\n",m,__LINE__);failures++;}}while(0)
int main(void){@autoreleasepool{
 NSArray *ids=MBXModeIDs();CHECK(ids.count==32&&[NSSet setWithArray:ids].count==32,"32 distinct identifiers");
 for(NSString *i in ids)CHECK(MBXModeIDValid(i)&&[MBXModeIDForOptions(MBXOptionsForModeID(i))isEqual:i],"every identifier round-trips");
 CHECK([MBXModeIDForOptions(@[])isEqual:@"Default"],"no option is Default");
 for(NSString *o in MBXOptionOrder())CHECK([MBXModeIDForOptions(@[o])isEqual:o]&&MBXModeIDValid(o),"a single option keeps its historical identifier");
 CHECK([MBXModeIDForOptions(@[@"blockXXX",@"allowY",@"allowY"])isEqual:@"allowY+blockXXX"],"order and duplicates are normalised");
 CHECK([MBXModeIDForOptions([NSSet setWithObjects:@"blockAdSense",@"bogus",nil])isEqual:@"blockAdSense"],"unknown options are ignored");
 for(NSString *bad in @[@"",@"blockXXX+allowY",@"allowY+allowY",@"allowY+",@"+allowY",@"Default+allowY",@"allowY+bogus",@"../Default",@"allowY/..",@"Custom",@"MYbloXX"])CHECK(!MBXModeIDValid(bad),"malformed identifier rejected");
 CHECK(!MBXModeIDValid((id)@42)&&!MBXModeIDValid(nil),"non-strings rejected");
 CHECK([MBXModeSummary(@"Default")isEqual:@"Default"]&&[MBXModeSummary(@"blockAdSense+blockXXX")isEqual:@"Default + blockAdSense + noXXX"],"summary reads Default + options");
 CHECK([MBXModeName(@"allowY+blockApple")isEqual:@"Default + allowY! + noApple"]&&[MBXModeName(@"blockXXX")isEqual:@"noXXX"],"display names");
 // saved-mode migration: identity for current ids, history and labels mapped, junk refused, nothing guessed
 for(NSString *i in ids)CHECK([MBXMigrateModeID(i)isEqual:i],"a current identifier migrates to itself");
 NSDictionary *hist=@{@"MYbloXX":@"Default",@"MYbloXXTest":@"Default",@"MYbloXXallowFB":@"Default",@"MYbloXXnoFB":@"Default",@"MYbloXXallowY":@"allowY",@"MYbloXXnoApple":@"blockApple",@"MYbloXXnoSocials":@"blockSocials",@"MYbloXXnoXXX":@"blockXXX",
  @"noXXX":@"blockXXX",@"allowY!":@"allowY",@"noApple":@"blockApple",@"noSocials":@"blockSocials",@"blockXXX+allowY":@"allowY+blockXXX",@"noXXX, allowY!":@"allowY+blockXXX",@"Default + blockAdSense + noXXX":@"blockAdSense+blockXXX",@" Default ":@"Default",@"Custom":@"Custom"};
 for(NSString *k in hist)CHECK([MBXMigrateModeID(k)isEqual:hist[k]],"historical value maps to its current identifier");
 for(id bad in @[@"",@"../Default",@"allowY+bogus",@"Safari",@"blockXXX/../x",@42,[NSNull null]])CHECK(MBXMigrateModeID(bad)==nil,"unknown or hostile saved mode is refused");
 CHECK(MBXMigrateModeID([@"" stringByPaddingToLength:200 withString:@"a" startingAtIndex:0])==nil,"overlong saved mode refused");
 if(failures){fprintf(stderr,"%d option check(s) FAILED\n",failures);return 1;}
 printf("Option identifier checks passed.\n");
}return 0;}
