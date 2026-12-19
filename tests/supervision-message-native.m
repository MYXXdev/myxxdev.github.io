// Branded supervision message: when it applies, and what it says. Pure logic; the Settings view rewrite itself is device-only.
#import <Foundation/Foundation.h>
#include "../Shared/MBXSupervisionMessage.h"
static int failures=0;
#define REQUIRE(c,m) do{if(!(c)){fprintf(stderr,"FAIL: %s\n",m);failures++;}}while(0)
int main(void){@autoreleasepool{
 NSDictionary *ours=@{@"owner":@"net.myxxdev.mybloxx",@"createdFile":@YES,@"hadValue":@NO};
 NSDictionary *spoofOnly=@{@"IsSupervised":@YES};
 NSDictionary *on=@{@"enabled":@YES},*off=@{@"enabled":@NO};
 REQUIRE([MBXSupervisionMessage(spoofOnly,ours,on,nil) isEqual:@"Supervised & protected by MYbloXX® One."],"protected: enabled text, exact");
 REQUIRE([MBXSupervisionMessage(spoofOnly,ours,off,nil) isEqual:@"MYbloXX® One. protection is disabled."],"not protected: disabled text, exact");
 REQUIRE([MBXSupervisionMessage(spoofOnly,ours,nil,nil) isEqual:MBX_SUPERVISION_TEXT_OFF],"no state file: reads as not protected");
 NSDictionary *installed=@{@"checks":@{@"net.myxxdev.mybloxx":@{@"state":@"installed"}}},*staged=@{@"state":@"staged",@"checks":@{@"net.myxxdev.mybloxx":@{@"state":@"notinstalled"}}};
 REQUIRE([MBXSupervisionMessage(spoofOnly,ours,off,installed) isEqual:MBX_SUPERVISION_TEXT_LEGACY],"a Legacy profile that iOS reports as installed counts as protection");
 REQUIRE([MBXSupervisionMessage(spoofOnly,ours,off,staged) isEqual:MBX_SUPERVISION_TEXT_OFF],"a staged or not-installed profile is not protection");
 // Supervision ownership and additional configuration keys do not affect the footer.
 NSDictionary *device=@{@"AllowPairing":@YES,@"CloudConfigurationUIComplete":@YES,@"ConfigurationSource":@1,
                       @"IsSupervised":@YES,@"PostSetupProfileWasInstalled":@YES};
 REQUIRE([MBXSupervisionMessage(device,ours,on,nil) isEqual:MBX_SUPERVISION_TEXT_ON],"r83 regression: existing owned record without takeover");
 REQUIRE([MBXSupervisionMessage(device,nil,on,nil) isEqual:MBX_SUPERVISION_TEXT_ON],"missing ownership record does not prevent branding");
 NSDictionary *managed=@{@"IsSupervised":@YES,@"OrganizationName":@"Example", @"MDMEnrolled":@YES};
 REQUIRE([MBXSupervisionMessage(managed,@{@"owner":@"com.example.other"},on,nil) isEqual:MBX_SUPERVISION_TEXT_ON],"another owner does not prevent branding");
 REQUIRE([MBXSupervisionMessage(managed,nil,off,nil) isEqual:MBX_SUPERVISION_TEXT_OFF],"external supervision does not imply protection is enabled");
 REQUIRE([MBXSupervisionMessage(managed,nil,off,installed) isEqual:MBX_SUPERVISION_TEXT_LEGACY],"external supervision can show real Legacy protection");
 REQUIRE(MBXSupervisionMessage(@{@"IsSupervised":@NO},ours,on,nil)==nil&&MBXSupervisionMessage(@{},ours,on,nil)==nil&&MBXSupervisionMessage(nil,ours,on,nil)==nil,"an unsupervised device gets no message");
 REQUIRE(![MBX_SUPERVISION_TEXT_ON containsString:@"—"]&&![MBX_SUPERVISION_TEXT_OFF containsString:@"—"],"no em dashes");
 if(failures)return 1;printf("Branded supervision message checks passed.\n");return 0;}}
