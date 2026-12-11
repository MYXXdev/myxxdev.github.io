#import "../Shared/MYBFeedApply.h"
#import "../Shared/MYBFeedKey.h"
// Caller list and SMS junk rules, updated by the same job as the PAC rules (one Automatic Updates switch, one Check Now). The download comes from the
// one published feed (a signed manifest plus versioned files); everything the phone does with it is in Shared/MYBFeedApply.h, which the desktop
// tests run against fake downloads. This file only adds the real network fetch, the schedule and the saved record. Nothing about calls or
// messages is ever sent: the phone only downloads.
#define MYB_FEED_BASE @"https://raw.githubusercontent.com/MYXXdev/myxxdev.github.io/feeds/"
static NSData *FeedData(NSString *name,NSUInteger limit){
 NSString *url=[MYB_FEED_BASE stringByAppendingString:name];
#ifdef MYB_HELPER_TESTING
 if(gMYBTestFetch){NSData *d=gMYBTestFetch(url);return d.length<=limit?d:nil;}
#endif
 // Up to several of these run back-to-back in one check (manifest, signature, then each component's own files), all synchronously, so a slow or
 // unreachable one does not just cost its own wait: it stacks with every other file still to fetch. None of these files exceeds a few hundred KB,
 // so 15s is still generous for a genuinely working connection -- it only shortens how long one bad file can make the whole check hang for.
 NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:url] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:15];
 [request setValue:@"MYbloXX-Feed-Updater" forHTTPHeaderField:@"User-Agent"];
 [request setValue:@"identity" forHTTPHeaderField:@"Accept-Encoding"];   // files are verified as published, so no transport decoding
 NSURLResponse *response=nil;NSError *error=nil;
 NSData *data=[NSURLConnection sendSynchronousRequest:request returningResponse:&response error:&error];
 if(error||![response isKindOfClass:NSHTTPURLResponse.class]||[(NSHTTPURLResponse *)response statusCode]!=200||!data.length||data.length>limit){
  logLine([NSString stringWithFormat:@"FEEDS_FETCH: %@ code=%ld bytes=%lu",name,(long)([response isKindOfClass:NSHTTPURLResponse.class]?[(NSHTTPURLResponse *)response statusCode]:0),(unsigned long)data.length]);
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
  if(!MYBUpdateDue(probe,now))return 0;
 }
 feeds[@"lastAttempt"]=now;if(automatic)feeds[@"lastAutomaticAttempt"]=now;
 NSString *summary=nil;
 int rc=MYBFeedsApply(MYBBootstrapRoot(),feeds,^NSData *(NSString *name,NSUInteger limit){return FeedData(name,limit);},[NSData dataWithBytes:MYB_FEED_PUBLIC_KEY length:32],now,&summary);
 logLine([NSString stringWithFormat:@"FEEDS: rc=%d %@",rc,summary?:@""]);
 state=UpdateState();state[@"feeds"]=feeds;
 return SaveUpdates(state)?rc:73;
}
// Check Now and the daily job: the PAC rules and the feeds, each independent of the other.
static int updateAll(BOOL automatic){
 int feedsRC=updateFeeds(automatic);
 int pacRC=updatePACs(automatic);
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
