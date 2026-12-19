#import "../Shared/MBXFeedApply.h"
#import "../Shared/MBXFeedKey.h"
// Caller list and SMS junk rules, updated by the same job as the PAC rules (one Automatic Updates switch, one Check Now). The download comes from the
// one published feed (a signed manifest plus versioned files); everything the phone does with it is in Shared/MBXFeedApply.h, which the desktop
// tests run against fake downloads. This file only adds the real network fetch, the schedule and the saved record. Nothing about calls or
// messages is ever sent: the phone only downloads.
#define MBX_FEED_BASE @"https://raw.githubusercontent.com/MYXXdev/myxxdev.github.io/feeds/"
static NSData *FeedData(NSString *name,NSUInteger limit){
 NSString *url=[MBX_FEED_BASE stringByAppendingString:name];
#ifdef MBX_HELPER_TESTING
 if(gMBXTestFetch){NSData *d=gMBXTestFetch(url);return d.length<=limit?d:nil;}
#endif
 // Up to several of these run back-to-back in one check (manifest, signature, then each component's own files), all synchronously, so a slow or
 // unreachable one does not just cost its own wait: it stacks with every other file still to fetch. None of these files exceeds a few hundred KB,
 // so 15s is still generous for a genuinely working connection -- it only shortens how long one bad file can make the whole check hang for.
 NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:url] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:15];
 [request setValue:@"MYbloXX-Feed-Updater" forHTTPHeaderField:@"User-Agent"];
 [request setValue:@"identity" forHTTPHeaderField:@"Accept-Encoding"];   // files are verified as published, so no transport decoding
 NSURLResponse *response=nil;NSError *error=nil;NSData *data=nil;
 // The first attempt after the connection has been idle often fails while the phone wakes its network, so one failed try is repeated before giving up.
 for(int attempt=0;attempt<5;attempt++){
  response=nil;error=nil;
  data=[NSURLConnection sendSynchronousRequest:request returningResponse:&response error:&error];
  if(!error&&[response isKindOfClass:NSHTTPURLResponse.class]&&[(NSHTTPURLResponse *)response statusCode]==200&&data.length)break;
  if(attempt<4)sleep(2);
 }
 if(error||![response isKindOfClass:NSHTTPURLResponse.class]||[(NSHTTPURLResponse *)response statusCode]!=200||!data.length||data.length>limit){
  return nil;
 }
 return data;
}
// Brings the caller list and the SMS junk rules up to date. Each applies on its own, an unchanged one is skipped without a download, and one that fails
// keeps its last working version. Returns 0 when nothing failed, 65 when a component's update failed, 69 when the feed could not be reached or verified.
static int updateFeeds(BOOL automatic){
 NSMutableDictionary *state=UpdateState();
 NSMutableDictionary *feeds=[state[@"feeds"] isKindOfClass:NSDictionary.class]?[state[@"feeds"] mutableCopy]:[NSMutableDictionary dictionary];
 NSDate *now=[NSDate date];
 if(automatic){
  if(![state[@"automatic"] boolValue])return 0;
  NSMutableDictionary *probe=[@{@"automatic":@YES} mutableCopy];
  if([feeds[@"lastAutomaticAttempt"] isKindOfClass:NSDate.class])probe[@"lastAutomaticAttempt"]=feeds[@"lastAutomaticAttempt"];
  if(!MBXUpdateDue(probe,now))return 0;
 }
 feeds[@"lastAttempt"]=now;if(automatic)feeds[@"lastAutomaticAttempt"]=now;
 NSString *summary=nil;
 gMBXFeedPACInstaller=^BOOL(NSData *canonical,long long version,NSString **result){(void)version;return InstallSignedCanonical(canonical,result);};
 int rc=MBXFeedsApply(MBXBootstrapRoot(),feeds,^NSData *(NSString *name,NSUInteger limit){return FeedData(name,limit);},[NSData dataWithBytes:MBX_FEED_PUBLIC_KEY length:32],now,&summary);
 logLine([NSString stringWithFormat:@"FEEDS: rc=%d %@",rc,summary?:@""]);
 state=UpdateState();state[@"feeds"]=feeds;
 return SaveUpdates(state)?rc:73;
}
// Check Now and the daily job: the PAC rules and the feeds, each independent of the other.
// The newest time anything (the rules, the caller list or the text rules) was successfully updated.
static NSTimeInterval UpdatedStamp(void){
 NSMutableDictionary *state=UpdateState();NSTimeInterval best=0;
 if([state[@"lastSuccess"] isKindOfClass:NSDate.class])best=[state[@"lastSuccess"] timeIntervalSince1970];
 NSDictionary *components=[state[@"feeds"] isKindOfClass:NSDictionary.class]?state[@"feeds"][@"components"]:nil;
 if([components isKindOfClass:NSDictionary.class])for(id key in components){
  NSDictionary *one=components[key];if(![one isKindOfClass:NSDictionary.class]||![one[@"lastSuccess"] isKindOfClass:NSDate.class])continue;
  best=MAX(best,[one[@"lastSuccess"] timeIntervalSince1970]);
 }
 return best;
}
// The numbers that enough different people reported: one plain list from the same feed branch. Only valid numbers are kept, and nothing is
// downloaded while Community Reporting is off. A missing list (nobody confirmed yet) or a failed download leaves the last list as it was.
static void updateCommunity(void){
 NSString *dir=jbroot(@"/var/mobile/Library/MYbloXXOne");
 if([NSFileManager.defaultManager fileExistsAtPath:[dir stringByAppendingPathComponent:@"CommunityReportingOff"]])return;
 NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:[MBX_FEED_BASE stringByAppendingString:@"community-confirmed.txt"]] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:10];
 [request setValue:@"MYbloXX-Feed-Updater" forHTTPHeaderField:@"User-Agent"];[request setValue:@"identity" forHTTPHeaderField:@"Accept-Encoding"];
 NSURLResponse *response=nil;NSError *error=nil;
 NSData *data=[NSURLConnection sendSynchronousRequest:request returningResponse:&response error:&error];
 if(!data||error||![response isKindOfClass:NSHTTPURLResponse.class])return;
 NSInteger status=[(NSHTTPURLResponse *)response statusCode];
 if(status!=200&&status!=404)return;
 NSMutableString *clean=[NSMutableString string];
 if(status==200&&data.length<=1024*1024){
  NSString *text=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]?:@"";
  for(NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]){
   BOOL ok=line.length>=8&&line.length<=16&&[line hasPrefix:@"+"]&&[line characterAtIndex:1]!='0';
   for(NSUInteger i=1;ok&&i<line.length;i++){unichar c=[line characterAtIndex:i];if(c<'0'||c>'9')ok=NO;}
   if(ok)[clean appendFormat:@"%@\n",line];
  }
 }
 NSString *file=[dir stringByAppendingPathComponent:@"CommunityConfirmed.txt"];
 [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
 if([clean writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL])chmod(file.fileSystemRepresentation,0644);
}
static int updateAll(BOOL automatic){
 NSTimeInterval before=UpdatedStamp();
 int feedsRC=updateFeeds(automatic);
 int pacRC=updatePACs(automatic);
 updateCommunity();
 // An automatic update that really changed the rules tells the person, so they know it happened. SpringBoard shows the notification.
 if(automatic&&UpdatedStamp()>before)notify_post("one.myxxdev.mybloxx.rules.updated");
 return pacRC?pacRC:feedsRC;
}
// Forgets only the remembered feed versions (and the sequence that tracks them) -- never the live files themselves and never any
// custom rules. With no "already installed" version to compare against, the very next check has no choice but to really
// re-download, re-verify and reinstall both Known Junk Callers and Text Message Junk Rules from scratch: a genuine way to prove
// the whole pipeline still works end to end, on demand, instead of only after they happen to change upstream.
static int forgetFeedVersions(void){
 NSMutableDictionary *state=UpdateState();
 NSMutableDictionary *feeds=[state[@"feeds"] isKindOfClass:NSDictionary.class]?[state[@"feeds"] mutableCopy]:[NSMutableDictionary dictionary];
 feeds[@"components"]=@{};feeds[@"sequence"]=@0;
 state[@"feeds"]=feeds;
 return SaveUpdates(state)?0:73;
}
