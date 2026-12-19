// Drives Shared/MBXFeedApply.h with fake downloads. argv[1] is a directory holding feeds v1, v2, badsms and pub.hex made by tests/feeds-apply.py.
#import <Foundation/Foundation.h>
#import "../Shared/MBXFeedApply.h"
static int fails=0;
#define CHECK(c,m) do{if(!(c)){printf("FAIL: %s\n",m);fails++;}else printf("ok   : %s\n",m);}while(0)
static NSString *Dir;
static NSData *FetchImpl(NSString *feed,NSString *corrupt,NSString *tamperManifest,NSString *name,NSUInteger limit){
 NSMutableData *d=[[NSData dataWithContentsOfFile:[[Dir stringByAppendingPathComponent:feed] stringByAppendingPathComponent:name]] mutableCopy];
 if(!d||d.length>limit)return nil;
 if(corrupt&&[name hasPrefix:corrupt]){((uint8_t *)d.mutableBytes)[d.length/2]^=0x40;}
 if(tamperManifest&&[name isEqual:@"manifest.json"]){((uint8_t *)d.mutableBytes)[20]^=0x01;}
 return d;
}
#define Fetch(feed,corrupt,tamper) (^NSData *(NSString *name,NSUInteger limit){return FetchImpl(feed,corrupt,tamper,name,limit);})
static int Comm(NSString *root,NSString *k){MBXJCIndex ix;if(!mybjci_open(MBXFeedLivePath(root,MBX_FEED_COMMUNITY_FILE).fileSystemRepresentation,&ix))return -1;int r=mybjci_lookup(&ix,mybjci_number(k.UTF8String));mybjci_close(&ix);return r;}
static uint64_t Num(NSString *k){return mybjci_number(k.UTF8String);}
static int Lookup(NSString *root,NSString *k){MBXJCIndex ix;if(!mybjci_open(MBXFeedLivePath(root,MBX_FEED_CALLERS_FILE).fileSystemRepresentation,&ix))return -1;int r=mybjci_lookup(&ix,Num(k));mybjci_close(&ix);return r;}
int main(int argc,char **argv){@autoreleasepool{
 (void)argc;Dir=[NSString stringWithUTF8String:argv[1]];
 NSData *pub=MBXFeedUnhex([NSString stringWithContentsOfFile:[Dir stringByAppendingPathComponent:@"pub.hex"] encoding:NSUTF8StringEncoding error:NULL]);
 NSString *root=[Dir stringByAppendingPathComponent:@"phone"];[[NSFileManager defaultManager] createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
 NSString *personal=[root stringByAppendingPathComponent:@"personal-rules.plist"];[@"mine" writeToFile:personal atomically:YES encoding:NSUTF8StringEncoding error:NULL];
 NSMutableDictionary *st=[NSMutableDictionary dictionary];NSString *sum=nil;NSDate *now=[NSDate date];
 // 1. first install
 int rc=MBXFeedsApply(root,st,Fetch(@"v1",nil,nil),pub,now,&sum);
 CHECK(rc==0,"first install succeeds"); CHECK(Lookup(root,@"+14155550101")==1&&Lookup(root,@"+14155550199")==0&&Comm(root,@"+14155550199")==1&&Comm(root,@"+14155550101")==0&&Lookup(root,@"+14155550000")==0,"caller lookups: known junk 1, community 0 in the known list, unlisted not");
 NSData *rules=[NSData dataWithContentsOfFile:MBXFeedLivePath(root,MBX_FEED_RULES_FILE)];long long rv=0;NSArray *compiled=MBXFeedCompileRules(rules,&rv);
 CHECK(compiled.count==1&&rv==2026112901,"live SMS rules compile and carry their version");
 NSData *urls=[NSData dataWithContentsOfFile:MBXFeedLivePath(root,MBX_FEED_URLS_FILE)];NSData *h=MBXFeedParseURLList(urls,NULL,NULL);
 CHECK(MBXFeedTextHasListedURL(@"Verify now: https://EVIL.example/login?id=1#frag, thanks",h)&&!MBXFeedTextHasListedURL(@"see https://evil.example/login?id=2",h)&&MBXFeedTextHasListedURL(@"http://phish.example/a.",h),"link check: normalised, exact path and query");
 CHECK([st[@"components"][@"callers"][@"version"] longLongValue]==2026112901&&st[@"components"][@"sms"][@"lastSuccess"]!=nil,"per-component version and last success recorded");
 // 2. unchanged: skip
 rc=MBXFeedsApply(root,st,Fetch(@"v1",nil,nil),pub,now,&sum);
 CHECK(rc==0&&[st[@"components"][@"callers"][@"lastResult"] hasPrefix:@"Already up to date"]&&[st[@"components"][@"sms"][@"lastResult"] hasPrefix:@"Already up to date"],"unchanged data is skipped");
 // 3. corrupt callers download next to a good sms update: callers keeps v1, sms moves to v2
 rc=MBXFeedsApply(root,st,Fetch(@"v2",@"callers-",nil),pub,now,&sum);
 CHECK(rc==65&&Lookup(root,@"+442071838750")==0&&Lookup(root,@"+14155550101")==1,"corrupt caller download: working list kept");
 CHECK([st[@"components"][@"sms"][@"version"] longLongValue]==2026112902&&[st[@"components"][@"callers"][@"failed"] boolValue]&&![st[@"components"][@"sms"][@"failed"] boolValue],"one component failed while the other succeeded");
 CHECK([st[@"sequence"] longLongValue]==1,"sequence not advanced while a component is outstanding");
 // 4. retry: callers now succeed
 rc=MBXFeedsApply(root,st,Fetch(@"v2",nil,nil),pub,now,&sum);
 CHECK(rc==0&&Lookup(root,@"+442071838750")==1&&[st[@"sequence"] longLongValue]==2,"retry applies the outstanding component");
 // 5. bad signature (manifest altered): nothing changes
 rc=MBXFeedsApply(root,st,Fetch(@"badsms",nil,@"x"),pub,now,&sum);
 CHECK(rc==69&&Lookup(root,@"+33123456789")==0,"altered manifest is refused");
 // 6. rules that do not compile on the phone: sms kept, callers still update
 rc=MBXFeedsApply(root,st,Fetch(@"badsms",nil,nil),pub,now,&sum);
 CHECK(rc==65&&Lookup(root,@"+33123456789")==1&&[st[@"components"][@"sms"][@"version"] longLongValue]==2026112902,"uncompilable SMS rules refused, callers updated");
 rules=[NSData dataWithContentsOfFile:MBXFeedLivePath(root,MBX_FEED_RULES_FILE)];compiled=MBXFeedCompileRules(rules,&rv);
 CHECK(compiled.count==2&&rv==2026112902,"previous SMS rules still live");
 // 7. older manifest after a newer one was applied
 NSMutableDictionary *st2=[NSMutableDictionary dictionaryWithDictionary:@{@"sequence":@2}];
 rc=MBXFeedsApply(root,st2,Fetch(@"v1",nil,nil),pub,now,&sum);
 CHECK(rc==69&&Lookup(root,@"+442071838750")==1,"an older manifest is not accepted");
 // 8. wrong key
 uint8_t other[32];memcpy(other,pub.bytes,32);other[3]^=1;
 rc=MBXFeedsApply(root,[NSMutableDictionary dictionary],Fetch(@"v2",nil,nil),[NSData dataWithBytes:other length:32],now,&sum);
 CHECK(rc==69,"a manifest signed by another key is refused");
 CHECK([[NSString stringWithContentsOfFile:personal encoding:NSUTF8StringEncoding error:NULL] isEqual:@"mine"],"personal files untouched");
 // 9. unreachable
 rc=MBXFeedsApply(root,[NSMutableDictionary dictionary],^NSData *(NSString *n,NSUInteger l){(void)n;(void)l;return nil;},pub,now,&sum);
 CHECK(rc==69&&Lookup(root,@"+14155550101")==1,"feed unreachable: everything stays");
 // 10. gzip rules: used when sound, plain file is the fallback, bad streams are refused
 {
  NSString *r2=[[Dir stringByAppendingPathComponent:@"phone2"] copy];[[NSFileManager defaultManager] createDirectoryAtPath:r2 withIntermediateDirectories:YES attributes:nil error:NULL];
  NSMutableDictionary *s2=[NSMutableDictionary dictionary];
  rc=MBXFeedsApply(r2,s2,Fetch(@"v2",@"sms-rules-2026112902.json.gz",nil),pub,now,&sum);
  NSData *plainRules=[NSData dataWithContentsOfFile:[[Dir stringByAppendingPathComponent:@"v2"] stringByAppendingPathComponent:@"sms-rules-2026112902.json"]];
  CHECK(rc==0&&[[NSData dataWithContentsOfFile:MBXFeedLivePath(r2,MBX_FEED_RULES_FILE)] isEqualToData:plainRules],"corrupt gzip rules: plain file used, update still applies");
  NSString *r3=[Dir stringByAppendingPathComponent:@"phone3"];[[NSFileManager defaultManager] createDirectoryAtPath:r3 withIntermediateDirectories:YES attributes:nil error:NULL];
  rc=MBXFeedsApply(r3,[NSMutableDictionary dictionary],Fetch(@"v2",@"sms-rules-2026112902.json\x01",nil),pub,now,&sum);
  CHECK([[NSData dataWithContentsOfFile:MBXFeedLivePath(r3,MBX_FEED_RULES_FILE)] isEqualToData:plainRules],"gzip rules expand to exactly the published bytes");
  NSData *gz=[NSData dataWithContentsOfFile:[[Dir stringByAppendingPathComponent:@"v2"] stringByAppendingPathComponent:@"sms-rules-2026112902.json.gz"]];
  CHECK([MBXFeedInflate(gz,plainRules.length)isEqualToData:plainRules],"inflate returns the original bytes");
  CHECK(MBXFeedInflate(gz,plainRules.length-1)==nil,"inflate refuses output past the bound");
  CHECK(MBXFeedInflate([gz subdataWithRange:NSMakeRange(0,gz.length-9)],plainRules.length)==nil,"truncated gzip is refused");
  NSMutableData *trail=[gz mutableCopy];uint8_t z=0;[trail appendBytes:&z length:1];
  CHECK(MBXFeedInflate(trail,plainRules.length)==nil,"gzip with trailing bytes is refused");
  CHECK(MBXFeedInflate([NSData dataWithBytes:"not gzip at all, just text.." length:28],100)==nil,"non-gzip is refused");
 }
 // 11. compact caller snapshot: used, live file is MYC1, corrupt one falls back to the older transport
 {
  NSData *live=[NSData dataWithContentsOfFile:MBXFeedLivePath(root,MBX_FEED_CALLERS_FILE)];
  NSString *r4=[Dir stringByAppendingPathComponent:@"phone4"];[[NSFileManager defaultManager] createDirectoryAtPath:r4 withIntermediateDirectories:YES attributes:nil error:NULL];
  NSMutableDictionary *s4=[NSMutableDictionary dictionary];
  rc=MBXFeedsApply(r4,s4,Fetch(@"v2",nil,nil),pub,now,&sum);
  NSData *l4=[NSData dataWithContentsOfFile:MBXFeedLivePath(r4,MBX_FEED_CALLERS_FILE)];
  CHECK(rc==0&&l4.length>4&&memcmp(l4.bytes,"MYC1",4)==0&&Lookup(r4,@"+442071838750")==1&&Lookup(r4,@"+14155550199")==0&&Comm(r4,@"+14155550199")==1&&Lookup(r4,@"+14155550000")==0,"compact snapshots installed: known and community lists answer separately");
  rc=MBXFeedsApply(r4,s4,Fetch(@"v2",nil,nil),pub,now,&sum);
  CHECK(rc==0&&[s4[@"components"][@"callers"][@"lastResult"] hasPrefix:@"Already up to date"],"compact snapshot: unchanged version is skipped");
  NSString *r5=[Dir stringByAppendingPathComponent:@"phone5"];[[NSFileManager defaultManager] createDirectoryAtPath:r5 withIntermediateDirectories:YES attributes:nil error:NULL];
  rc=MBXFeedsApply(r5,[NSMutableDictionary dictionary],Fetch(@"v2",@"callers-2026112902.myc",nil),pub,now,&sum);
  NSData *l5=[NSData dataWithContentsOfFile:MBXFeedLivePath(r5,MBX_FEED_CALLERS_FILE)];
  CHECK(rc==0&&l5.length>4&&memcmp(l5.bytes,"MYJ2",4)==0&&Lookup(r5,@"+442071838750")==1&&Lookup(r5,@"+14155550199")==2&&Comm(r5,@"+14155550199")==-1,"corrupt compact snapshot: older transport used instead (tiers kept, no stale community file)");
  NSMutableData *trunc=[[l4 subdataWithRange:NSMakeRange(0,l4.length-1)] mutableCopy];MBXJCIndex t;
  CHECK(!mybjci_validate(trunc.bytes,trunc.length,&t),"truncated compact snapshot is refused");
  (void)live;
 }
 // normalization parity with the build (tools/feeds/sms.py normalize_url)
 CHECK([MBXFeedNormalizeURL(@"HTTP://Example.COM:80/A?b=1#x") isEqualToString:@"example.com/A?b=1"]&&[MBXFeedNormalizeURL(@"https://example.com:8443") isEqualToString:@"example.com:8443/"]&&MBXFeedNormalizeURL(@"https://user:pw@example.com/x")==nil&&MBXFeedNormalizeURL(@"https://localhost/x")==nil,"URL normalisation matches the build");
 int bad=0,total=0;
 for(NSString *line in [[NSString stringWithContentsOfFile:[Dir stringByAppendingPathComponent:@"urlcases.tsv"] encoding:NSUTF8StringEncoding error:NULL] componentsSeparatedByString:@"\n"]){
  NSArray *head=[line componentsSeparatedByString:@"\t"];if(head.count!=2)continue;total++;
  NSString *got=MBXFeedNormalizeURL(head[0])?:@"NONE";if(![got isEqual:head[1]]){bad++;printf("  mismatch: %s -> %s, build says %s\n",[head[0] UTF8String],[got UTF8String],[head[1] UTF8String]);}
 }
 CHECK(total>10&&bad==0,"URL normalisation agrees with the build on every sample");

 // 9. the PAC rules component: handed to the installer verified; a tampered download, a failing install and a repeat never disturb the other components
 {
  NSData *doc=[NSData dataWithContentsOfFile:[Dir stringByAppendingPathComponent:@"pacdoc.json"]];
  NSString *r6=[Dir stringByAppendingPathComponent:@"phone6"];[[NSFileManager defaultManager] createDirectoryAtPath:r6 withIntermediateDirectories:YES attributes:nil error:NULL];
  NSMutableDictionary *s6=[NSMutableDictionary dictionary];__block int calls=0;__block NSData *got=nil;__block BOOL installOK=YES;
  gMBXFeedPACInstaller=nil;
  rc=MBXFeedsApply(r6,s6,Fetch(@"v3",nil,nil),pub,now,&sum);
  CHECK(rc==0&&Lookup(r6,@"+14155550101")==1&&[s6[@"components"][@"pac"][@"version"] longLongValue]==0,"no PAC installer: the component is left alone, calls and texts still update");
  gMBXFeedPACInstaller=^BOOL(NSData *canonical,long long version,NSString **result){(void)version;calls++;got=canonical;if(!installOK){*result=@"install failed";return NO;}return YES;};
  rc=MBXFeedsApply(r6,s6,Fetch(@"v3",@"pac-rules-",nil),pub,now,&sum);
  CHECK(rc==65&&calls==0&&[s6[@"components"][@"pac"][@"failed"] boolValue]&&Lookup(r6,@"+442071838750")==1,"tampered PAC download is refused before the installer runs; callers and texts unaffected");
  installOK=NO;
  rc=MBXFeedsApply(r6,s6,Fetch(@"v3",nil,nil),pub,now,&sum);
  CHECK(rc==65&&calls==1&&[s6[@"components"][@"pac"][@"version"] longLongValue]==0&&[s6[@"components"][@"pac"][@"lastResult"] isEqual:@"install failed"],"a failing PAC install records the failure and does not claim the version");
  installOK=YES;
  rc=MBXFeedsApply(r6,s6,Fetch(@"v3",nil,nil),pub,now,&sum);
  CHECK(rc==0&&calls==2&&[got isEqualToData:doc]&&[s6[@"components"][@"pac"][@"version"] longLongValue]==2026112904&&[s6[@"sequence"] longLongValue]==4,"verified canonical rules reach the installer byte for byte; version and sequence recorded");
  rc=MBXFeedsApply(r6,s6,Fetch(@"v3",nil,nil),pub,now,&sum);
  CHECK(rc==0&&calls==2&&[s6[@"components"][@"pac"][@"lastResult"] hasPrefix:@"Already up to date"],"an unchanged PAC version is skipped without a download or an install");
  rc=MBXFeedsApply(r6,[NSMutableDictionary dictionary],Fetch(@"v2",nil,nil),pub,now,&sum);
  CHECK(rc==0,"a feed without the PAC component (older publisher) is accepted unchanged");
  gMBXFeedPACInstaller=nil;
 }
 printf("%s\n",fails?"FAILED":"all ok");
 return fails?1:0;
}}
