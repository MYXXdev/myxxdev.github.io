// noXXX PIN logic: format, key derivation, persistent throttle, scoped one-use grants, and when a PIN is required.
#import <Foundation/Foundation.h>
#define MBX_SHIELD_TESTING 1
double gMBXShieldWall=0,gMBXShieldMono=0;NSString *gMBXShieldBoot=nil;
#import "../Shared/MBXPin.h"
static int failures=0;
#define CHECK(c,m) do{if(!(c)){fprintf(stderr,"FAIL: %s (line %d)\n",m,__LINE__);failures++;}}while(0)
static void Clock(double wall,double mono,NSString *boot){gMBXShieldWall=wall;gMBXShieldMono=mono;gMBXShieldBoot=boot;}
int main(void){@autoreleasepool{
 Clock(1000000,5000,@"boot-A");
 for(NSString *ok in @[@"0000",@"1234",@"9999"])CHECK(MBXPinFormatValid(ok),"four digits are valid");
 for(NSString *bad in @[@"",@"123",@"12345",@"12a4",@" 123",@"１２３４",@"12.4",@"-123"])CHECK(!MBXPinFormatValid(bad),"anything else is refused");
 CHECK(!MBXPinFormatValid((id)@1234)&&!MBXPinFormatValid(nil),"non-strings refused");
 NSData *secret=MBXPinRandom(32);CHECK(secret.length==32&&![secret isEqual:MBXPinRandom(32)],"random secrets differ");
 NSDictionary *rec=MBXPinRecordNew(@"4821",secret,2000);CHECK(rec&&MBXPinRecordNew(@"48",secret,2000)==nil,"a record exists only for a valid PIN");
 CHECK(![[[NSString alloc] initWithData:[NSPropertyListSerialization dataWithPropertyList:rec format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL] encoding:NSUTF8StringEncoding] containsString:@"4821"],"the PIN itself is never stored");
 { NSMutableDictionary *z=[MBXPinRecordNew(@"0042",secret,2000) mutableCopy];double rr=0;Clock(3000000,7000,@"boot-Z");
  CHECK(MBXPinVerify(z,@"0042",secret,&rr)==MBXPinOK,"a PIN with leading zeroes verifies");
  CHECK(MBXPinVerify([z mutableCopy],@"0420",secret,&rr)==MBXPinWrong&&MBXPinVerify([z mutableCopy],@"4200",secret,&rr)==MBXPinWrong&&MBXPinVerify([z mutableCopy],@"0043",secret,&rr)==MBXPinWrong,"digits moved, dropped or changed are wrong");
  CHECK(MBXPinVerify([z mutableCopy],@"42",secret,&rr)==MBXPinBadFormat&&MBXPinVerify([z mutableCopy],@"00042",secret,&rr)==MBXPinBadFormat,"a PIN whose zeroes were dropped or added is malformed, never accepted"); Clock(1000000,5000,@"boot-A"); }
 NSData *d1=MBXPinDerive(@"4821",rec[@"salt"],secret,2000),*d2=MBXPinDerive(@"4821",rec[@"salt"],secret,2000);CHECK([d1 isEqual:d2]&&d1.length==32,"derivation is deterministic");
 CHECK(![d1 isEqual:MBXPinDerive(@"4822",rec[@"salt"],secret,2000)],"another PIN derives another value");
 CHECK(![d1 isEqual:MBXPinDerive(@"4821",rec[@"salt"],MBXPinRandom(32),2000)],"the device secret is part of the derivation");
 CHECK(![d1 isEqual:MBXPinDerive(@"4821",MBXPinRandom(16),secret,2000)],"the salt is part of the derivation");
 CHECK(MBXPinRecordNew(@"4821",secret,2000)[@"salt"]!=nil&&![[MBXPinRecordNew(@"4821",secret,2000)[@"salt"] description] isEqual:[rec[@"salt"] description]],"every record has its own salt");
 // verification and persistent throttling
 NSMutableDictionary *m=[rec mutableCopy];double retry=0;
 CHECK(MBXPinVerify(m,@"4821",secret,&retry)==MBXPinOK,"the right PIN opens");
 CHECK(MBXPinVerify(m,@"0000",secret,&retry)==MBXPinWrong&&MBXPinVerify(m,@"0001",secret,&retry)==MBXPinWrong,"two wrong PINs are only wrong");
 CHECK(MBXPinVerify(m,@"0002",secret,&retry)==MBXPinLocked&&retry==30,"the third wrong PIN locks for 30 seconds");
 CHECK(MBXPinVerify(m,@"4821",secret,&retry)==MBXPinLocked&&retry>29,"the right PIN is refused while locked (no oracle)");
 CHECK([m[@"failures"] integerValue]==3,"attempts while locked are not counted");
 Clock(1000031,5031,@"boot-A");CHECK(MBXPinVerify(m,@"0003",secret,&retry)==MBXPinLocked&&retry==60,"after the wait, the fourth wrong PIN locks for a minute");
 // the lockout survives a "restart of the helper": it lives in the record, which is persisted
 NSData *saved=[NSPropertyListSerialization dataWithPropertyList:m format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];NSMutableDictionary *m2=[[NSPropertyListSerialization propertyListWithData:saved options:NSPropertyListMutableContainers format:NULL error:NULL] mutableCopy];
 CHECK(MBXPinVerify(m2,@"4821",secret,&retry)==MBXPinLocked,"a persisted lockout still holds");
 // moving the system clock forward inside the same boot does not end it
 Clock(1000000+99999,5031.5,@"boot-A");CHECK(MBXPinLockRemaining(m2)>50,"a forward clock change inside one boot does not shorten the lockout");
 // a reboot keeps the wall-clock deadline
 Clock(1000031+30,10,@"boot-B");CHECK(MBXPinLockRemaining(m2)>0,"after a reboot the wall-clock deadline still applies");
 Clock(1000031+61,20,@"boot-B");CHECK(MBXPinLockRemaining(m2)==0&&MBXPinVerify(m2,@"4821",secret,&retry)==MBXPinOK&&[m2[@"failures"] integerValue]==0,"after the wait the right PIN opens and clears the count");
 CHECK(MBXPinDelayForFailures(1)==0&&MBXPinDelayForFailures(2)==0&&MBXPinDelayForFailures(5)==300&&MBXPinDelayForFailures(6)==900&&MBXPinDelayForFailures(7)==3600&&MBXPinDelayForFailures(8)==7200&&MBXPinDelayForFailures(60)==86400,"the schedule grows to a day and stops");
 NSMutableDictionary *none=[NSMutableDictionary dictionary];CHECK(MBXPinVerify(none,@"1234",secret,&retry)==MBXPinNotSet,"no record means no PIN is set");
 Clock(2000000,9000,@"boot-C");NSMutableDictionary *r3=[MBXPinRecordNew(@"1111",secret,2000) mutableCopy];CHECK(MBXPinVerify(r3,@"11x1",secret,&retry)==MBXPinBadFormat,"a malformed attempt is refused without counting");
 CHECK([r3[@"failures"] integerValue]==0,"a malformed attempt is not a failure");
 // grants
 NSMutableArray *g=MBXPinGrantIssue(@[],@"mode");CHECK(g.count==1,"a grant is issued");
 g=MBXPinGrantIssue(g,MBXPinAllowScope(@"Example.COM."));CHECK(g.count==2&&MBXPinScopeValid(@"allow:example.com"),"a site grant is scoped to the normalised host");
 CHECK(!MBXPinGrantConsume(g,@"disable"),"a grant for another scope is not accepted");
 CHECK(!MBXPinGrantConsume(g,@"allow:other.com"),"a grant for another site is not accepted");
 CHECK(MBXPinGrantConsume(g,@"allow:example.com")&&!MBXPinGrantConsume(g,@"allow:example.com"),"a grant works once");
 CHECK(MBXPinGrantConsume(g,@"mode"),"the other grant is still there");
 g=MBXPinGrantIssue(@[],@"rules");Clock(2000000+MBX_PIN_GRANT_SECONDS+1,9000+MBX_PIN_GRANT_SECONDS+1,@"boot-C");CHECK(!MBXPinGrantConsume(g,@"rules"),"a grant expires");
 Clock(2000000,9000,@"boot-C");g=MBXPinGrantIssue(@[],@"rules");Clock(2000001,9001,@"boot-D");CHECK(!MBXPinGrantConsume(g,@"rules"),"a grant does not survive a reboot");
 Clock(2000000,9000,@"boot-C");NSMutableArray *many=[NSMutableArray array];for(int i=0;i<40;i++)many=MBXPinGrantIssue(many,[NSString stringWithFormat:@"allow:h%d.example",i]);CHECK(many.count<=16,"outstanding grants are bounded");
 for(NSString *bad in @[@"",@"allow:",@"allow:UPPER.com",@"allow:a b.com",@"allow:../x",@"mode ",@"everything",@"allow:a/b.com"])CHECK(!MBXPinScopeValid(bad),"malformed scope refused");
 CHECK(MBXPinGrantIssue(@[],@"allow:../x").count==0,"an invalid scope never gets a grant");
 // policy
 CHECK(MBXPinProtectedNow(YES,YES,@"blockXXX")&&MBXPinProtectedNow(YES,YES,@"allowY+blockXXX"),"noXXX with a PIN and protection on is protected");
 CHECK(!MBXPinProtectedNow(NO,YES,@"blockXXX")&&!MBXPinProtectedNow(YES,NO,@"blockXXX")&&!MBXPinProtectedNow(YES,YES,@"allowY+blockApple"),"no PIN, protection off, or no noXXX: nothing is protected");
 CHECK(MBXPinChangeWeakens(YES,YES,@"blockXXX",YES,@"Default")&&MBXPinChangeWeakens(YES,YES,@"blockXXX",NO,@"blockXXX")&&MBXPinChangeWeakens(YES,YES,@"allowY+blockXXX",YES,@"allowY"),"leaving noXXX or turning protection off needs the PIN");
 CHECK(!MBXPinChangeWeakens(YES,YES,@"blockXXX",YES,@"blockApple+blockXXX")&&!MBXPinChangeWeakens(YES,YES,@"blockXXX",YES,@"allowY+blockXXX"),"adding options while keeping noXXX does not");
 CHECK(!MBXPinChangeWeakens(YES,NO,@"blockXXX",YES,@"Default")&&!MBXPinChangeWeakens(YES,YES,@"Default",YES,@"blockApple"),"changes that do not leave noXXX do not");
 if(failures){fprintf(stderr,"%d PIN check(s) FAILED\n",failures);return 1;}
 printf("noXXX PIN logic checks passed.\n");
}return 0;}
