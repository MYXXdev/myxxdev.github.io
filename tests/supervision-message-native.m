// Branded supervision message: when it applies, and what it says. Pure logic; the Settings view rewrite itself is device-only.
#import <Foundation/Foundation.h>
#include "../Shared/MYBSupervisionMessage.h"
static int failures=0;
#define REQUIRE(c,m) do{if(!(c)){fprintf(stderr,"FAIL: %s\n",m);failures++;}}while(0)
int main(void){@autoreleasepool{
 NSDictionary *ours=@{@"owner":@"net.myxxdev.mybloxx",@"createdFile":@YES,@"hadValue":@NO};
 NSDictionary *spoofOnly=@{@"IsSupervised":@YES};
 NSDictionary *on=@{@"enabled":@YES},*off=@{@"enabled":@NO};
 REQUIRE([MYBSupervisionMessage(spoofOnly,ours,on,nil) isEqual:@"Supervised & protected by MYbloXX® One."],"protected: enabled text, exact");
 REQUIRE([MYBSupervisionMessage(spoofOnly,ours,off,nil) isEqual:@"MYbloXX® One. protection is disabled."],"not protected: disabled text, exact");
 REQUIRE([MYBSupervisionMessage(spoofOnly,ours,nil,nil) isEqual:MYB_SUPERVISION_TEXT_OFF],"no state file: reads as not protected");
 NSDictionary *installed=@{@"checks":@{@"net.myxxdev.mybloxx":@{@"state":@"installed"}}},*staged=@{@"state":@"staged",@"checks":@{@"net.myxxdev.mybloxx":@{@"state":@"notinstalled"}}};
 REQUIRE([MYBSupervisionMessage(spoofOnly,ours,off,installed) isEqual:MYB_SUPERVISION_TEXT_LEGACY],"a Legacy profile that iOS reports as installed counts as protection");
 REQUIRE([MYBSupervisionMessage(spoofOnly,ours,off,staged) isEqual:MYB_SUPERVISION_TEXT_OFF],"a staged or not-installed profile is not protection");
 // Supervision ownership and additional configuration keys do not affect the footer.
 NSDictionary *device=@{@"AllowPairing":@YES,@"CloudConfigurationUIComplete":@YES,@"ConfigurationSource":@1,
                       @"IsSupervised":@YES,@"PostSetupProfileWasInstalled":@YES};
 REQUIRE([MYBSupervisionMessage(device,ours,on,nil) isEqual:MYB_SUPERVISION_TEXT_ON],"r83 regression: existing owned record without takeover");
 REQUIRE([MYBSupervisionMessage(device,nil,on,nil) isEqual:MYB_SUPERVISION_TEXT_ON],"missing ownership record does not prevent branding");
 NSDictionary *managed=@{@"IsSupervised":@YES,@"OrganizationName":@"Example", @"MDMEnrolled":@YES};
 REQUIRE([MYBSupervisionMessage(managed,@{@"owner":@"com.example.other"},on,nil) isEqual:MYB_SUPERVISION_TEXT_ON],"another owner does not prevent branding");
 REQUIRE([MYBSupervisionMessage(managed,nil,off,nil) isEqual:MYB_SUPERVISION_TEXT_OFF],"external supervision does not imply protection is enabled");
 REQUIRE([MYBSupervisionMessage(managed,nil,off,installed) isEqual:MYB_SUPERVISION_TEXT_LEGACY],"external supervision can show real Legacy protection");
 REQUIRE(MYBSupervisionMessage(@{@"IsSupervised":@NO},ours,on,nil)==nil&&MYBSupervisionMessage(@{},ours,on,nil)==nil&&MYBSupervisionMessage(nil,ours,on,nil)==nil,"an unsupervised device gets no message");
 REQUIRE(![MYB_SUPERVISION_TEXT_ON containsString:@"—"]&&![MYB_SUPERVISION_TEXT_OFF containsString:@"—"],"no em dashes");
 if(failures)return 1;printf("Branded supervision message checks passed.\n");return 0;}}
