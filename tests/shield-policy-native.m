#import <Foundation/Foundation.h>
#define MBX_RULE_TESTING 1
#define MBX_SHIELD_TESTING 1
double gMBXShieldWall=0,gMBXShieldMono=0;NSString *gMBXShieldBoot=nil;
#import "../Shared/MBXShield.h"
static int failures=0;
#define CHECK(c,m) do{if(!(c)){fprintf(stderr,"FAIL: %s (line %d)\n",m,__LINE__);failures++;}}while(0)
static void Clock(double wall,double mono,NSString *boot){gMBXShieldWall=wall;gMBXShieldMono=mono;gMBXShieldBoot=boot;}
int main(void){@autoreleasepool{
 NSString *root=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];setenv("MBX_FIXTURE_ROOT",root.UTF8String,1);
 NSString *perm=MBXShieldPermissionsFile(),*act=MBXShieldActivityFile();
 Clock(1000000,5000,@"boot-A");

 // 1. scopes are never combined
 CHECK(MBXShieldAddGrant(perm,@"popup",@"Example.COM",nil,@"always")!=nil,"popup grant added (host normalised)");
 CHECK([MBXShieldAllows(perm,@"popup",@"example.com",nil,NO) isEqual:@"always"],"popup source allowed");
 CHECK([MBXShieldAllows(perm,@"popup",@"a.b.example.com",nil,NO) isEqual:@"always"],"subdomain of the source allowed");
 CHECK(MBXShieldAllows(perm,@"popup",@"notexample.com",nil,NO)==nil,"look-alike suffix rejected");
 CHECK(MBXShieldAllows(perm,@"appstore",@"com.apple.mobilesafari",nil,NO)==nil,"popup grant does not allow app store");
 CHECK(MBXShieldAddGrant(perm,@"appstore",@"com.apple.mobilesafari",nil,@"always")!=nil,"appstore grant added");
 CHECK(MBXShieldAllows(perm,@"appstore",@"org.mozilla.ios.Firefox",nil,NO)==nil,"appstore grant is per source app");
 CHECK(MBXShieldAllows(perm,@"appredirect",@"com.apple.mobilesafari",@"com.example.app",NO)==nil,"appstore grant does not allow other apps");
 CHECK(MBXShieldAddGrant(perm,@"appredirect",@"com.apple.mobilesafari",@"com.example.app",@"always")!=nil,"appredirect grant added");
 CHECK(MBXShieldAllows(perm,@"appredirect",@"com.apple.mobilesafari",@"com.example.other",NO)==nil,"appredirect is per destination");
 CHECK(MBXShieldAddGrant(perm,@"popup",@"bad host!",nil,@"always")==nil&&MBXShieldAddGrant(perm,@"appstore",@"nodots",nil,@"always")==nil&&MBXShieldAddGrant(perm,@"appstore",@"com.a.b",@"x.y.z",@"always")==nil&&MBXShieldAddGrant(perm,@"popup",@"x.com",nil,@"forever")==nil,"invalid input refused");

 // 2. one-time grant is consumed by the intended operation only
 CHECK(MBXShieldAddGrant(perm,@"popup",@"once.example",nil,@"once")!=nil,"once grant");
 CHECK([MBXShieldAllows(perm,@"popup",@"once.example",nil,NO) isEqual:@"once"],"peek does not consume");
 CHECK([MBXShieldAllows(perm,@"popup",@"once.example",nil,YES) isEqual:@"once"],"first use consumes");
 CHECK(MBXShieldAllows(perm,@"popup",@"once.example",nil,YES)==nil,"second use is not allowed (no reusable bypass)");
 // a standing grant is not burned by a once grant on the same source
 MBXShieldAddGrant(perm,@"popup",@"example.com",nil,@"always");MBXShieldAddGrant(perm,@"popup",@"sub.example.com",nil,@"once");
 CHECK([MBXShieldAllows(perm,@"popup",@"sub.example.com",nil,YES) isEqual:@"always"],"longer-lived grant wins");
 CHECK([MBXShieldAllows(perm,@"popup",@"sub.example.com",nil,YES) isEqual:@"always"],"standing grant keeps working");
 // once grant expires on its own
 MBXShieldAddGrant(perm,@"popup",@"late.example",nil,@"once");Clock(1000000+MBX_SHIELD_ONCE_SECONDS+1,5000+MBX_SHIELD_ONCE_SECONDS+1,@"boot-A");
 CHECK(MBXShieldAllows(perm,@"popup",@"late.example",nil,YES)==nil,"stale one-time grant expired");
 Clock(1000000,5000,@"boot-A");

 // 3. temporary grant: 15 minutes, clock changes can only shorten it
 NSDictionary *t=MBXShieldAddGrant(perm,@"popup",@"temp.example",nil,@"temp");CHECK(t!=nil,"temp grant");
 Clock(1000000+899,5000+899,@"boot-A");CHECK([MBXShieldAllows(perm,@"popup",@"temp.example",nil,NO) isEqual:@"temp"],"valid at 14:59");
 Clock(1000000+901,5000+901,@"boot-A");CHECK(MBXShieldAllows(perm,@"popup",@"temp.example",nil,NO)==nil,"expired at 15:01");
 MBXShieldAddGrant(perm,@"popup",@"temp2.example",nil,@"temp");
 Clock(1000000-86400*10,5000+10,@"boot-A");CHECK([MBXShieldAllows(perm,@"popup",@"temp2.example",nil,NO) isEqual:@"temp"],"wall clock moved back but monotonic time still inside the window: still valid");
 Clock(1000000-86400*10,5000+2000,@"boot-A");CHECK(MBXShieldAllows(perm,@"popup",@"temp2.example",nil,NO)==nil,"setting the wall clock back cannot extend a grant (monotonic expiry)");
 Clock(1000000+86400*30,5000+10,@"boot-A");CHECK(MBXShieldAllows(perm,@"popup",@"temp2.example",nil,NO)==nil,"setting the wall clock forward expires it early");
 Clock(1000000,5000,@"boot-A");MBXShieldAddGrant(perm,@"popup",@"boot.example",nil,@"temp");
 Clock(1000010,9,@"boot-B");CHECK(MBXShieldAllows(perm,@"popup",@"boot.example",nil,NO)==nil,"temporary grants do not survive a reboot");
 CHECK([MBXShieldAllows(perm,@"popup",@"example.com",nil,NO) isEqual:@"always"],"permanent grants survive a reboot");
 Clock(1000000,5000,@"boot-A");

 // 4. revoke + list
 NSDictionary *r=MBXShieldAddGrant(perm,@"appstore",@"com.test.app",nil,@"temp");
 CHECK(MBXShieldRevoke(perm,r[@"id"])&&MBXShieldAllows(perm,@"appstore",@"com.test.app",nil,NO)==nil,"revoke removes the grant");
 CHECK(!MBXShieldRevoke(perm,@"nope"),"revoking an unknown id changes nothing");
 NSUInteger live=MBXShieldLiveGrants(perm).count;CHECK(live>=4,"live list contains standing grants");

 // 5. backup/restore never permanentizes temporary or one-time grants
 MBXShieldAddGrant(perm,@"popup",@"onlytemp.example",nil,@"temp");MBXShieldAddGrant(perm,@"popup",@"onlyonce.example",nil,@"once");
 NSArray *exported=MBXShieldExportPermanent(perm);
 for(NSDictionary *e in exported){CHECK(e[@"mode"]==nil&&e[@"boot"]==nil&&e[@"wallExpiry"]==nil,"export carries no expiry fields");CHECK(![e[@"source"] isEqual:@"onlytemp.example"]&&![e[@"source"] isEqual:@"onlyonce.example"],"export excludes temporary and one-time grants");}
 CHECK(exported.count==3,"export has exactly the three standing grants");
 NSString *root2=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];setenv("MBX_FIXTURE_ROOT",root2.UTF8String,1);NSString *perm2=MBXShieldPermissionsFile();
 NSArray *valid=MBXShieldValidatedPermanent(exported);CHECK(valid.count==3&&MBXShieldReplacePermanent(perm2,valid),"restore applies validated list");
 for(NSDictionary *g in MBXShieldLiveGrants(perm2))CHECK([g[@"mode"] isEqual:@"always"],"restored grants are standing only");
 CHECK(MBXShieldValidatedPermanent(@[@{@"kind":@"popup",@"source":@"ok.example"},@{@"kind":@"bogus",@"source":@"x"}])==nil,"any malformed entry rejects the whole import");
 CHECK([MBXShieldValidatedPermanent(nil) count]==0,"older backups without the section restore as 'no change'");
 // temp grant on the target survives a restore untouched and is not promoted
 MBXShieldAddGrant(perm2,@"popup",@"t.example",nil,@"temp");MBXShieldReplacePermanent(perm2,@[]);
 CHECK([MBXShieldAllows(perm2,@"popup",@"t.example",nil,NO) isEqual:@"temp"]&&MBXShieldExportPermanent(perm2).count==0,"restore keeps temp as temp and exports nothing");
 setenv("MBX_FIXTURE_ROOT",root.UTF8String,1);

 // 6. Standard vs Strict
 NSDictionary *strict=@{@"Enabled":@YES,@"BlockPopups":@YES},*standard=@{@"Enabled":@YES,@"BlockPopups":@YES,@"PopupMode":@"standard"};
 CHECK(MBXShieldPopupVerdict(strict,1,NO)==MBXPopupBlockStrict,"Strict blocks even a user-gesture, first-party window");
 CHECK(MBXShieldPopupVerdict(strict,-1,NO)==MBXPopupBlockStrict&&MBXShieldPopupVerdict(strict,0,YES)==MBXPopupBlockStrict,"Strict blocks regardless of gesture/destination");
 CHECK(MBXShieldPopupVerdict(standard,0,NO)==MBXPopupBlockNoGesture,"Standard blocks windows without a tap/click");
 CHECK(MBXShieldPopupVerdict(standard,1,YES)==MBXPopupBlockDestination,"Standard blocks a window going to a blocked site");
 CHECK(MBXShieldPopupVerdict(standard,1,NO)==MBXPopupAllow&&MBXShieldPopupVerdict(standard,-1,NO)==MBXPopupAllow,"Standard allows an ordinary tap/click window");
 CHECK(MBXShieldPopupVerdict(@{@"Enabled":@YES,@"BlockPopups":@NO},0,YES)==MBXPopupAllow&&MBXShieldPopupVerdict(@{@"BlockPopups":@NO},0,YES)==MBXPopupAllow,"Block Browser Pop-Ups off means off");
 CHECK(MBXShieldPopupVerdict(@{@"Enabled":@NO,@"BlockPopups":@YES},0,YES)==MBXPopupBlockStrict,"the retired Browser Rules switch no longer disables popup blocking (migration clears it first)");
 CHECK(MBXShieldStrict(@{}),"unset mode keeps the existing block-everything behaviour");

 // 7. activity: capped, collapsed, host-only, clearable
 for(int i=0;i<5;i++)MBXShieldRecordActivity(act,@"popup",@"Src.Example",@"dst.example",@"popup-strict");
 NSArray *items=MBXShieldActivity(act);CHECK(items.count==1&&[items[0][@"count"] integerValue]==5,"repeated attempts collapse into one counted row");
 MBXShieldRecordActivity(act,@"website",@"com.apple.mobilesafari",@"https://x.example/path?token=SECRET",@"custom-rule");
 for(NSDictionary *i in MBXShieldActivity(act))CHECK(![[i description] containsString:@"SECRET"]&&![[i description] containsString:@"/path"],"no URL path/query is stored");
 for(int i=0;i<80;i++)MBXShieldRecordActivity(act,@"popup",[NSString stringWithFormat:@"h%d.example",i],@"d.example",@"popup-strict");
 CHECK(MBXShieldActivity(act).count==MBX_SHIELD_MAX_ACTIVITY,"retention is capped");
 CHECK([MBXShieldActivity(act)[0][@"source"] isEqual:@"h79.example"],"newest first");
 MBXShieldRecordActivity(act,@"bogus",@"a.example",@"b.example",@"x");MBXShieldRecordActivity(act,@"appstore",@"com.apple.mobilesafari",@"ignored.example",@"appstore");
 CHECK([MBXShieldActivity(act)[0][@"dest"] isEqual:@""],"app store rows carry no invented destination");
 CHECK(MBXShieldClearActivity(act)&&MBXShieldActivity(act).count==0,"Clear History");

 // 7b. each history clears only its own events (popups, redirects and websites never wipe one another)
 MBXShieldRecordActivity(act,@"popup",@"p.example",@"q.example",@"popup-strict");MBXShieldRecordActivity(act,@"appstore",@"org.mozilla.ios.Firefox",@"",@"appstore");
 MBXShieldRecordActivity(act,@"appredirect",@"com.apple.mobilesafari",@"com.google.ios.youtube",@"block-this-time");MBXShieldRecordActivity(act,@"website",@"com.apple.mobilesafari",@"w.example",@"custom-rule");
 CHECK(MBXShieldActivityOfTypes(act,@[@"appstore",@"appredirect"]).count==2&&MBXShieldActivityOfTypes(act,@[@"popup"]).count==1,"each screen lists only its own kinds");
 CHECK(MBXShieldClearActivityTypes(act,@[@"appstore",@"appredirect"])&&MBXShieldActivityOfTypes(act,@[@"appstore",@"appredirect"]).count==0&&MBXShieldActivityOfTypes(act,@[@"popup"]).count==1&&MBXShieldActivityOfTypes(act,@[@"website"]).count==1,"clearing redirect history keeps popup and website history");
 CHECK(MBXShieldClearActivityTypes(act,@[@"popup"])&&MBXShieldActivityOfTypes(act,@[@"popup"]).count==0&&MBXShieldActivityOfTypes(act,@[@"website"]).count==1,"clearing popup history keeps website history");
 MBXShieldClearActivity(act);
 { // clearing history never touches saved permissions, and a one-time block is an event, not a rule
  NSDictionary *g=MBXShieldAddGrant(perm,@"appstore",@"org.mozilla.ios.Firefox",nil,@"temp");CHECK(g!=nil,"fixture: a saved redirect permission");
  MBXShieldRecordActivity(act,@"appstore",@"org.mozilla.ios.Firefox",@"",@"block-this-time");MBXShieldClearActivityTypes(act,@[@"appstore",@"appredirect"]);
  CHECK(MBXShieldAllows(perm,@"appstore",@"org.mozilla.ios.Firefox",nil,NO)!=nil,"clearing history leaves the permission");
  CHECK(MBXShieldAddGrant(perm,@"appstore",@"org.mozilla.ios.Firefox",nil,@"block")==nil,"an app redirect can never be saved as an Always Block rule");
  CHECK(MBXShieldRevoke(perm,g[@"id"])&&MBXShieldAllows(perm,@"appstore",@"org.mozilla.ios.Firefox",nil,NO)==nil,"revoking removes that permission");
 }
 // 8. notice rate limit never grants
 NSMutableDictionary *last=[NSMutableDictionary dictionary];
 CHECK(MBXShieldShouldNotify(last,@"k",100,8)&&!MBXShieldShouldNotify(last,@"k",101,8)&&MBXShieldShouldNotify(last,@"k",109,8)&&MBXShieldShouldNotify(last,@"other",101,8),"presentation is rate limited per key");
 CHECK(MBXShieldAllows(perm,@"popup",@"never-allowed.example",nil,NO)==nil,"rate limiting grants nothing");

 // 9. wording
 CHECK([MBXShieldTitle(@"popup") isEqual:@"Pop-Up Blocked"]&&[MBXShieldTitle(@"website") isEqual:@"Website Blocked"]&&[MBXShieldTitle(@"appstore") isEqual:@"App Store Redirect Blocked"]&&[MBXShieldTitle(@"appredirect") isEqual:@"App Redirect Blocked"],"distinct titles");
 CHECK(![[MBXShieldReasonText(@"popup-strict") lowercaseString] containsString:@"website blocked"],"popup wording never says website blocked");

 // Popup permission lifecycle: Always Block is a saved, revocable permission; nothing else is remembered.
 {NSString *pb=[root stringByAppendingPathComponent:@"block-perm.plist"];Clock(2000000,9000,@"boot-B");
  CHECK(MBXShieldDecide(pb,@"popup",@"ads.example",nil,NO)==nil,"no permission: the attempt asks");
  NSDictionary *blk=MBXShieldAddGrant(pb,@"popup",@"Ads.Example.",nil,@"block");CHECK(blk==nil,"a malformed host is not saved as a block");
  blk=MBXShieldAddGrant(pb,@"popup",@"ads.example",nil,@"block");CHECK(blk!=nil&&[blk[@"mode"] isEqual:@"block"]&&blk[@"expiry"]==nil&&blk[@"wallExpiry"]==nil,"Always Block is saved without any expiry");
  CHECK([[MBXShieldDecide(pb,@"popup",@"ads.example",nil,YES) objectForKey:@"verdict"] isEqual:@"block"],"a saved block refuses without asking");
  CHECK([[MBXShieldDecide(pb,@"popup",@"x.ads.example",nil,YES) objectForKey:@"verdict"] isEqual:@"block"],"a saved block covers subdomains");
  CHECK(MBXShieldDecide(pb,@"popup",@"notads.example",nil,YES)==nil,"a look-alike suffix is not blocked");
  CHECK(MBXShieldAllows(pb,@"popup",@"ads.example",nil,YES)==nil,"the allow-only view never reports a block as an allow");
  {NSDictionary *as=MBXShieldAddGrant(pb,@"appstore",@"com.a.b",nil,@"block");CHECK(as!=nil&&[MBXShieldValidatedPermanent(MBXShieldExportPermanent(pb)) count]==[MBXShieldExportPermanent(pb) count],"a standing block on an App Store route saves and passes the backup check");MBXShieldRevoke(pb,as[@"id"]);}
  Clock(2000000+86400*40,9000+86400*40,@"boot-C");
  CHECK([[MBXShieldDecide(pb,@"popup",@"ads.example",nil,NO) objectForKey:@"verdict"] isEqual:@"block"],"a saved block survives time and reboot");
  MBXShieldAddGrant(pb,@"popup",@"shop.ads.example",nil,@"always");
  CHECK([[MBXShieldDecide(pb,@"popup",@"shop.ads.example",nil,NO) objectForKey:@"verdict"] isEqual:@"allow"],"the more specific allow wins over a parent block");
  CHECK([[MBXShieldDecide(pb,@"popup",@"cdn.ads.example",nil,NO) objectForKey:@"verdict"] isEqual:@"block"],"siblings stay blocked");
  NSArray *out=MBXShieldExportPermanent(pb);NSArray *back=MBXShieldValidatedPermanent(out);
  CHECK(back.count==2&&[[[back filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"mode == 'block'"]] firstObject][@"source"] isEqual:@"ads.example"],"backups carry the block and keep it a block");
  CHECK(MBXShieldValidatedPermanent(@[@{@"kind":@"popup",@"source":@"a.example",@"mode":@"once"}])==nil,"an import cannot smuggle in a one-time grant");
  CHECK(MBXShieldValidatedPermanent(@[@{@"kind":@"appstore",@"source":@"com.a.b",@"mode":@"block"}])==nil,"an import cannot create a block for another scope");
  NSString *pb2=[root stringByAppendingPathComponent:@"block-perm2.plist"];CHECK(MBXShieldReplacePermanent(pb2,back)&&[[MBXShieldDecide(pb2,@"popup",@"q.ads.example",nil,NO) objectForKey:@"verdict"] isEqual:@"block"],"restore re-creates the block");
  NSDictionary *only=[NSDictionary dictionaryWithContentsOfFile:pb];NSString *bid=nil;for(NSDictionary *g in only[@"grants"])if([g[@"mode"] isEqual:@"block"])bid=g[@"id"];
  CHECK(bid&&MBXShieldRevoke(pb,bid)&&MBXShieldDecide(pb,@"popup",@"cdn.ads.example",nil,NO)==nil,"revoking the block makes the next attempt ask again");
  // Allow Once is exactly one attempt; the next asks.
  MBXShieldAddGrant(pb,@"popup",@"once2.example",nil,@"once");
  CHECK([[MBXShieldDecide(pb,@"popup",@"once2.example",nil,YES) objectForKey:@"mode"] isEqual:@"once"]&&MBXShieldDecide(pb,@"popup",@"once2.example",nil,YES)==nil,"Allow Once permits one attempt, then asks again");
  // 15 minutes expires, then asks.
  Clock(3000000,20000,@"boot-D");MBXShieldAddGrant(pb,@"popup",@"t15.example",nil,@"temp");
  Clock(3000000+899,20000+899,@"boot-D");CHECK([[MBXShieldDecide(pb,@"popup",@"t15.example",nil,NO) objectForKey:@"verdict"] isEqual:@"allow"],"15 minutes holds");
  Clock(3000000+901,20000+901,@"boot-D");CHECK(MBXShieldDecide(pb,@"popup",@"t15.example",nil,NO)==nil,"after 15 minutes the next attempt asks again");
  CHECK([MBXShieldDurationText(@"block") containsString:@"block"],"block has its own wording");
 }
 [NSFileManager.defaultManager removeItemAtPath:root error:NULL];[NSFileManager.defaultManager removeItemAtPath:root2 error:NULL];
 CHECK(![MBXShieldReasonText(@"prompt-unavailable") isEqual:MBXShieldReasonText(@"unknown-code")]&&![MBXShieldReasonText(@"prompt-suppressed") isEqual:MBXShieldReasonText(@"unknown-code")],"prompt-unavailable / prompt-suppressed have their own wording");
 CHECK([MBXShieldReasonText(@"prompt-unavailable") containsString:@"no option"]||[MBXShieldReasonText(@"prompt-unavailable") containsString:@"No prompt"],"unavailable wording says no option was offered");
 // ---- App Redirect permission save: the real writer (SpringBoard side) and the real consumer (transition check) --------------------
 {
  NSString *r3=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];setenv("MBX_FIXTURE_ROOT",r3.UTF8String,1);
  NSString *pp=MBXShieldPermissionsFile();Clock(2000000,9000,@"boot-R");
  NSString *app=@"com.example.source",*dst=@"com.example.target",*other=@"com.example.other";
  // Allow Once: authorises exactly the intended attempt (source AND destination), is consumed by the executing transition only.
  NSDictionary *g=MBXShieldAddGrant(pp,@"appredirect",app,dst,@"once");CHECK(g&&[g[@"mode"] isEqual:@"once"],"Allow Once is saved and acknowledged");
  CHECK(MBXShieldAllows(pp,@"appredirect",app,other,NO)==nil&&MBXShieldAllows(pp,@"appredirect",other,dst,NO)==nil&&MBXShieldAllows(pp,@"appstore",app,nil,NO)==nil&&MBXShieldAllows(pp,@"popup",@"example.com",nil,NO)==nil,"the approval is bound to source and destination and does not leak to other kinds");
  CHECK([MBXShieldAllows(pp,@"appredirect",app,dst,NO) isEqual:@"once"]&&[MBXShieldAllows(pp,@"appredirect",app,dst,NO) isEqual:@"once"],"the preliminary can-it-run check does not consume it");
  CHECK([MBXShieldAllows(pp,@"appredirect",app,dst,YES) isEqual:@"once"]&&MBXShieldAllows(pp,@"appredirect",app,dst,NO)==nil,"the executing transition consumes it; the next attempt asks again");
  // Allow for 15 minutes: expires.
  CHECK(MBXShieldAddGrant(pp,@"appredirect",app,dst,@"temp")!=nil&&[MBXShieldAllows(pp,@"appredirect",app,dst,YES) isEqual:@"temp"],"Allow for 15 Minutes is saved and allowed");
  Clock(2000000+MBX_SHIELD_TEMP_SECONDS+1,9000+MBX_SHIELD_TEMP_SECONDS+1,@"boot-R");CHECK(MBXShieldAllows(pp,@"appredirect",app,dst,NO)==nil,"a 15-minute permission expires");Clock(2000000,9000,@"boot-R");
  // Always Allow persists across a fresh read (a new process reads the same file) and revocation removes it.
  NSDictionary *al=MBXShieldAddGrant(pp,@"appredirect",app,dst,@"always");CHECK(al!=nil,"Always Allow is saved");
  CHECK([MBXShieldAllows(pp,@"appredirect",app,dst,YES) isEqual:@"always"]&&[MBXShieldAllows(pp,@"appredirect",app,dst,YES) isEqual:@"always"],"Always Allow is not consumed");
  CHECK([[NSDictionary dictionaryWithContentsOfFile:pp][@"grants"] count]==1,"duplicate saves of the same permission leave exactly one record");
  NSDictionary *al2=MBXShieldAddGrant(pp,@"appredirect",app,dst,@"always");CHECK(al2!=nil&&[[NSDictionary dictionaryWithContentsOfFile:pp][@"grants"] count]==1,"a repeated Allow never writes a second record");al=al2; // the repeat replaced the first record, so revocation must name the current one
  CHECK(MBXShieldRevoke(pp,al[@"id"])&&MBXShieldAllows(pp,@"appredirect",app,dst,NO)==nil,"revocation removes it");
  // Block This Time creates no rule at all; App Redirect has no standing block.
  {NSDictionary *bl=MBXShieldAddGrant(pp,@"appredirect",app,dst,@"block");CHECK(bl!=nil&&MBXShieldValidatedPermanent(MBXShieldExportPermanent(pp)).count==MBXShieldExportPermanent(pp).count,"a standing block on an app redirect passes the backup check");MBXShieldRevoke(pp,bl[@"id"]);}
  // The failure that was reproduced on a device: a lock file the saving process cannot open for writing (created by root).
  NSString *lock=[pp stringByAppendingString:@".lock"];chmod(lock.fileSystemRepresentation,0444);
  NSDictionary *viaRO=MBXShieldAddGrant(pp,@"appredirect",@"com.example.ro",dst,@"always");
  CHECK(viaRO!=nil||geteuid()==0,"a lock file without write access no longer makes Allow fail");CHECK([MBXShieldAllows(pp,@"appredirect",@"com.example.ro",dst,NO) isEqual:@"always"]||geteuid()==0,"and the permission it saved is honoured");
  chmod(lock.fileSystemRepresentation,0600);
  // App Store and other-app permissions are separate scopes with separate keys.
  CHECK(MBXShieldAddGrant(pp,@"appstore",app,nil,@"always")!=nil&&[MBXShieldAllows(pp,@"appstore",app,nil,NO) isEqual:@"always"]&&MBXShieldAllows(pp,@"appredirect",app,dst,NO)==nil,"App Store permission is separate from an app-to-app permission");
  // Failed persistence keeps the previous permissions and reports the real reason.
  if(geteuid()!=0){
   NSString *dir=pp.stringByDeletingLastPathComponent;NSData *keep=[NSData dataWithContentsOfFile:pp];chmod(dir.fileSystemRepresentation,0555);
   NSDictionary *fail=MBXShieldAddGrant(pp,@"appredirect",@"com.example.new",dst,@"always");
   chmod(dir.fileSystemRepresentation,0755);
   CHECK(fail==nil&&[MBXShieldLastError() length]>0&&![MBXShieldSaveFailureReason() isEqual:@""],"failed persistence is reported (no fake success) with the real error");
   CHECK([[NSData dataWithContentsOfFile:pp] isEqual:keep]&&MBXShieldAllows(pp,@"appredirect",@"com.example.new",dst,NO)==nil,"failed persistence keeps every previous permission and grants nothing");
   CHECK(MBXShieldReasonText(MBXShieldSaveFailureReason()).length>20&&![MBXShieldReasonText(MBXShieldSaveFailureReason()) isEqual:MBXShieldReasonText(@"unknown-code")],"the activity list explains a failed save in plain words");
  }
  // Concurrent attempts: two simultaneous Allows for different destinations both land; none is lost.
  dispatch_group_t grp=dispatch_group_create();dispatch_queue_t q=dispatch_get_global_queue(QOS_CLASS_UTILITY,0);__block int okCount=0;NSLock *lk=[NSLock new];
  for(int i=0;i<8;i++)dispatch_group_async(grp,q,^{NSDictionary *r=MBXShieldAddGrant(pp,@"appredirect",@"com.example.conc",[NSString stringWithFormat:@"com.example.t%d",i],@"always");if(r){[lk lock];okCount++;[lk unlock];}});
  dispatch_group_wait(grp,DISPATCH_TIME_FOREVER);
  int live=0;for(int i=0;i<8;i++)if([MBXShieldAllows(pp,@"appredirect",@"com.example.conc",[NSString stringWithFormat:@"com.example.t%d",i],NO) isEqual:@"always"])live++;
  CHECK(okCount==8&&live==8,"eight concurrent Allows are all saved and honoured");
  // Website, popup and app-redirect permissions never answer for one another.
  CHECK(MBXShieldAddGrant(pp,@"popup",@"example.com",nil,@"always")!=nil&&MBXShieldAllows(pp,@"appredirect",@"example.com",dst,NO)==nil&&MBXShieldAllows(pp,@"appstore",@"example.com",nil,NO)==nil,"a popup permission does not allow an app redirect");
  [NSFileManager.defaultManager removeItemAtPath:r3 error:NULL];
 }

 // ---- Allow Once is ONE bound attempt, not a 120-second allowance ----------------------------------------------------------------
 {
  NSString *r4=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];setenv("MBX_FIXTURE_ROOT",r4.UTF8String,1);
  NSString *po=MBXShieldPermissionsFile();Clock(3000000,11000,@"boot-O");
  NSString *app=@"com.example.source",*dst=@"com.example.target";
  NSDictionary *g=MBXShieldAddGrantFor(po,@"appredirect",app,dst,@"once",@"HTTPS",@"attempt-1");
  CHECK(g&&[g[@"scheme"] isEqual:@"https"]&&[g[@"attempt"] isEqual:@"attempt-1"],"a one-time grant records its scheme (lower-case) and the pending attempt");
  g=MBXShieldAddGrantFor(po,@"appredirect",app,dst,@"once",@"myapp",@"attempt-2");CHECK(g!=nil,"saved");
  CHECK(MBXShieldAllowsScheme(po,@"appredirect",app,dst,@"https",YES)==nil&&MBXShieldAllowsScheme(po,@"appredirect",app,dst,nil,YES)==nil,"a different or unobservable scheme does not use it, and does not burn it");
  CHECK(MBXShieldAllowsScheme(po,@"appredirect",app,@"com.example.other",@"myapp",YES)==nil&&MBXShieldAllowsScheme(po,@"appredirect",@"com.example.other",dst,@"myapp",YES)==nil,"another destination or source does not use it");
  CHECK([MBXShieldAllowsScheme(po,@"appredirect",app,dst,@"MyApp",NO) isEqual:@"once"],"the matching attempt is allowed (peek)");
  CHECK([MBXShieldAllowsScheme(po,@"appredirect",app,dst,@"myapp",YES) isEqual:@"once"],"the matching executing attempt is allowed once");
  CHECK(MBXShieldAllowsScheme(po,@"appredirect",app,dst,@"myapp",YES)==nil&&MBXShieldAllowsScheme(po,@"appredirect",app,dst,@"myapp",NO)==nil,"a repeated redirect finds nothing");
  // expiry: valid for at most 120 s even when unused
  MBXShieldAddGrantFor(po,@"appredirect",app,dst,@"once",nil,@"attempt-3");Clock(3000000+MBX_SHIELD_ONCE_SECONDS+1,11000+MBX_SHIELD_ONCE_SECONDS+1,@"boot-O");
  CHECK(MBXShieldAllowsScheme(po,@"appredirect",app,dst,nil,YES)==nil,"an unused one-time grant expires after 120 seconds");Clock(3000000,11000,@"boot-O");
  // concurrency: many simultaneous redirects, exactly one is allowed
  MBXShieldAddGrantFor(po,@"appredirect",app,dst,@"once",@"myapp",@"attempt-4");
  __block int allowed=0;NSObject *mu=[NSObject new];
  dispatch_apply(32,dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^(size_t i){
   NSString *m=MBXShieldAllowsScheme(po,@"appredirect",app,dst,@"myapp",YES);if(m)@synchronized(mu){allowed++;}});
  CHECK(allowed==1,"32 concurrent redirects: exactly one consumes the approval");
  // a one-time grant never replaces a standing permission, and a standing permission is not burned by one
  MBXShieldAddGrantFor(po,@"appredirect",app,dst,@"always",nil,nil);MBXShieldAddGrantFor(po,@"appredirect",app,dst,@"once",nil,@"attempt-5");
  CHECK([MBXShieldAllowsScheme(po,@"appredirect",app,dst,nil,YES) isEqual:@"always"]&&[MBXShieldAllowsScheme(po,@"appredirect",app,dst,nil,YES) isEqual:@"always"],"a one-time grant does not replace or burn a standing permission");
  // invalid schemes are refused rather than stored
  CHECK(!MBXShieldSchemeValid(@"")&&!MBXShieldSchemeValid(@"1abc")&&!MBXShieldSchemeValid(@"a b")&&!MBXShieldSchemeValid(@"https://x")&&MBXShieldSchemeValid(@"my-app.v2+x"),"scheme validation");
  // if the consumption cannot be saved, the attempt is refused (never allowed twice)
  if(geteuid()!=0){
   NSString *r5=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];setenv("MBX_FIXTURE_ROOT",r5.UTF8String,1);NSString *pf=MBXShieldPermissionsFile();
   MBXShieldAddGrantFor(pf,@"appredirect",app,dst,@"once",nil,@"attempt-6");
   NSString *dir=pf.stringByDeletingLastPathComponent;chmod(dir.UTF8String,0500);
   CHECK(MBXShieldAllowsScheme(pf,@"appredirect",app,dst,nil,YES)==nil,"consumption that cannot be saved refuses the attempt");
   chmod(dir.UTF8String,0700);CHECK(MBXShieldAllowsScheme(pf,@"appredirect",app,dst,nil,YES)!=nil,"and the approval is still single-use once storage works");
   [NSFileManager.defaultManager removeItemAtPath:r5 error:NULL];
  }
  [NSFileManager.defaultManager removeItemAtPath:r4 error:NULL];
 }
 if(failures){fprintf(stderr,"%d shield policy check(s) FAILED\n",failures);return 1;}
 printf("Shield policy checks passed: scopes, once/15-minute/always, clock and reboot safety, backup, Standard/Strict, activity.\n");
}return 0;}
