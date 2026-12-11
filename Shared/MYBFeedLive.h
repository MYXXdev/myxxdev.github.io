#pragma once
// Live feed data as the hooks read it: the SMS junk rules, the known phishing links, and (through MYBJCIndex.h) the caller index. The update helper
// writes these files; this header only reads them, in the call service, in imagent and in Settings. Foundation only, so the same code is built
// by the desktop tests.
//
// Files (relative to the RootHide bootstrap root, all written by the helper as a whole file and swapped in with one rename):
//   usr/share/mybloxx-one/feeds/live/callers.idx      the caller index, "MYJ2" (Shared/MYBJCIndex.h)
//   usr/share/mybloxx-one/feeds/live/sms-rules.json   {"format":"mybloxx-sms-rules","dataVersion":N,"rules":[{id,category,pattern}],"probes":[...]}
//   usr/share/mybloxx-one/feeds/live/sms-urls.txt     "MYSU1 <version> <count>" then one normalized link per line
// The links are held as sorted 64-bit hashes (8 bytes each) rather than strings, so a very large list stays small inside imagent.
#import <Foundation/Foundation.h>
#import <sys/stat.h>
#import <stdint.h>

#define MYB_FEED_LIVE_DIR @"usr/share/mybloxx-one/feeds/live"
#define MYB_FEED_CALLERS_FILE @"callers.idx"
#define MYB_FEED_COMMUNITY_FILE @"community.idx"   // community-reported numbers, compact "MYC1" (the known list is callers.idx)
#define MYB_FEED_RULES_FILE @"sms-rules.json"
#define MYB_FEED_URLS_FILE @"sms-urls.txt"

static inline NSString *MYBFeedLivePath(NSString *root,NSString *file){return [[root stringByAppendingPathComponent:MYB_FEED_LIVE_DIR] stringByAppendingPathComponent:file];}

// A cheap change marker for a live file: inode and modification time. The helper swaps in a new file by rename, so either changes on every update.
#ifdef __APPLE__
#define MYB_ST_MTIME(st) ((st).st_mtimespec)
#else
#define MYB_ST_MTIME(st) ((st).st_mtim)
#endif
static inline NSString *MYBFeedStamp(NSString *path){
 struct stat st;if(stat(path.fileSystemRepresentation,&st)!=0)return @"";
 return [NSString stringWithFormat:@"%llu:%ld:%ld",(unsigned long long)st.st_ino,(long)MYB_ST_MTIME(st).tv_sec,(long)MYB_ST_MTIME(st).tv_nsec];
}

// ---- links ---------------------------------------------------------------------------------------------------------------------------------------
// The one canonical form, identical to tools/feeds/sms.py normalize_url: no scheme, lowercase host, no fragment, no credentials, path and query
// kept exactly. nil for anything that is not an ordinary http(s) link.
static inline NSString *MYBFeedNormalizeURL(NSString *raw){
 if(![raw isKindOfClass:NSString.class])return nil;
 NSString *s=[raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 if(s.length<10||s.length>1500)return nil;
 for(NSUInteger i=0;i<s.length;i++){unichar c=[s characterAtIndex:i];if(c<'!'||c>'~'||c=='\\'||c=='<'||c=='>'||c=='"')return nil;}
 NSString *lower=s.lowercaseString;NSUInteger schemeLen=0;
 if([lower hasPrefix:@"https://"])schemeLen=8;else if([lower hasPrefix:@"http://"])schemeLen=7;else return nil;
 NSString *rest=[s substringFromIndex:schemeLen];
 NSRange hash=[rest rangeOfString:@"#"];if(hash.location!=NSNotFound)rest=[rest substringToIndex:hash.location];
 NSUInteger cut=rest.length;
 for(NSString *d in @[@"/",@"?"]){NSRange r=[rest rangeOfString:d];if(r.location!=NSNotFound&&r.location<cut)cut=r.location;}
 NSString *netloc=[rest substringToIndex:cut],*tail=[rest substringFromIndex:cut];
 if(!netloc.length||[netloc rangeOfString:@"@"].location!=NSNotFound)return nil;
 NSString *host=netloc,*port=nil;
 NSRange colon=[netloc rangeOfString:@":" options:NSBackwardsSearch];
 if(colon.location!=NSNotFound){host=[netloc substringToIndex:colon.location];port=[netloc substringFromIndex:colon.location+1];
  if(!port.length||port.length>5)return nil;for(NSUInteger i=0;i<port.length;i++){unichar c=[port characterAtIndex:i];if(c<'0'||c>'9')return nil;}
  if([port integerValue]==0||[port integerValue]>65535)return nil;}
 if(!host.length||[host rangeOfString:@"."].location==NSNotFound)return nil;
 for(NSUInteger i=0;i<host.length;i++){unichar c=[host characterAtIndex:i];BOOL ok=(c>='a'&&c<='z')||(c>='A'&&c<='Z')||(c>='0'&&c<='9')||c=='.'||c=='-';if(!ok)return nil;}
 if(!tail.length)tail=@"/";else if([tail hasPrefix:@"?"])tail=[@"/" stringByAppendingString:tail];
 BOOL defaultPort=!port||[port integerValue]==80||[port integerValue]==443;
 return [NSString stringWithFormat:@"%@%@%@",host.lowercaseString,defaultPort?@"":[@":" stringByAppendingString:[NSString stringWithFormat:@"%ld",(long)[port integerValue]]],tail];
}
// FNV-1a over the UTF-8 bytes. The build never needs it: both sides derive it from the same normalized text.
static inline uint64_t MYBFeedHash(NSString *s){
 const char *p=s.UTF8String;uint64_t h=1469598103934665603ULL;
 for(;p&&*p;p++){h^=(uint8_t)*p;h*=1099511628211ULL;}
 return h;
}
static int MYBFeedCompare64(const void *a,const void *b){uint64_t x=*(const uint64_t *)a,y=*(const uint64_t *)b;return x<y?-1:(x>y?1:0);}
// Parses a "MYSU1 <version> <count>" artifact. The declared count must match the lines present. Returns the sorted hashes (NSData of uint64_t) and
// the data version, or nil when the file is malformed.
static inline NSData *MYBFeedParseURLList(NSData *data,long long *version,NSUInteger *count){
 NSString *text=data.length?[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]:nil;
 if(!text)return nil;
 NSArray *lines=[text componentsSeparatedByString:@"\n"];
 NSArray *head=[(NSString *)lines.firstObject componentsSeparatedByString:@" "];
 if(head.count!=3||![head[0] isEqual:@"MYSU1"])return nil;
 long long ver=[head[1] longLongValue];long long declared=[head[2] longLongValue];
 if(ver<=0||declared<0||declared>20000000)return nil;
 NSMutableData *hashes=[NSMutableData dataWithCapacity:(NSUInteger)declared*8];
 NSUInteger n=0;
 for(NSUInteger i=1;i<lines.count;i++){
  NSString *line=lines[i];if(!line.length)continue;
  NSString *norm=MYBFeedNormalizeURL([@"http://" stringByAppendingString:line]);
  if(!norm||![norm isEqual:line])return nil;   // the build wrote it normalized; anything else is damage
  uint64_t h=MYBFeedHash(line);[hashes appendBytes:&h length:8];n++;
 }
 if((long long)n!=declared)return nil;
 qsort(hashes.mutableBytes,n,8,MYBFeedCompare64);
 if(version)*version=ver;if(count)*count=n;
 return hashes;
}
static inline BOOL MYBFeedHashListed(NSData *hashes,uint64_t h){
 const uint64_t *a=hashes.bytes;size_t lo=0,hi=hashes.length/8;
 while(lo<hi){size_t mid=lo+(hi-lo)/2;if(a[mid]<h)lo=mid+1;else hi=mid;}
 return lo<hashes.length/8&&a[lo]==h;
}
// Whether any link in a message is on the list. Links are found the way a reader would see them and cleaned of trailing punctuation.
static inline BOOL MYBFeedTextHasListedURL(NSString *text,NSData *hashes){
 if(![text isKindOfClass:NSString.class]||!text.length||hashes.length<8)return NO;
 static NSRegularExpression *re;static dispatch_once_t once;
 dispatch_once(&once,^{re=[NSRegularExpression regularExpressionWithPattern:@"https?://[^\\s<>\"']{4,1500}" options:NSRegularExpressionCaseInsensitive error:NULL];});
 NSCharacterSet *trail=[NSCharacterSet characterSetWithCharactersInString:@".,;:!?)]}>"];
 for(NSTextCheckingResult *m in [re matchesInString:text options:0 range:NSMakeRange(0,text.length)]){
  NSString *link=[text substringWithRange:m.range];
  while(link.length&&[trail characterIsMember:[link characterAtIndex:link.length-1]])link=[link substringToIndex:link.length-1];
  NSString *norm=MYBFeedNormalizeURL(link);
  if(norm&&MYBFeedHashListed(hashes,MYBFeedHash(norm)))return YES;
 }
 return NO;
}

// ---- rules -----------------------------------------------------------------------------------------------------------------------------------------
// Compiles a published rules document into {category, regex} entries, the shape MYBMFCompiledPatternsMatch reads. nil when the document is not
// valid or any single pattern does not compile in this device's own regex engine (the update is then refused whole, never partly applied).
static inline NSArray *MYBFeedCompileRules(NSData *data,long long *version){
 id doc=data.length?[NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]:nil;
 if(![doc isKindOfClass:NSDictionary.class]||![doc[@"format"] isEqual:@"mybloxx-sms-rules"]||![doc[@"rules"] isKindOfClass:NSArray.class])return nil;
 NSArray *rules=doc[@"rules"];if(!rules.count||rules.count>2000)return nil;
 NSMutableArray *out=[NSMutableArray array];
 for(id r in rules){
  if(![r isKindOfClass:NSDictionary.class]||![r[@"pattern"] isKindOfClass:NSString.class]||![r[@"category"] isKindOfClass:NSString.class]||[r[@"pattern"] length]>4000)return nil;
  NSRegularExpression *re=[NSRegularExpression regularExpressionWithPattern:r[@"pattern"] options:0 error:NULL];
  if(!re)return nil;
  [out addObject:@{@"category":r[@"category"],@"regex":re,@"id":([r[@"id"] isKindOfClass:NSString.class]?r[@"id"]:@"")}];
 }
 if(version)*version=[doc[@"dataVersion"] respondsToSelector:@selector(longLongValue)]?[doc[@"dataVersion"] longLongValue]:0;
 return out;
}
// The same compiled set, timed over the build's own probe texts: a device that runs the rules too slowly refuses the update and keeps the last one.
// `measuredOut`, when given, always receives the measured ms/text (even when the budget passes), so a failure message can show the real number
// instead of just "too slow" -- useful for diagnosing a budget trip without needing device logs.
static inline BOOL MYBFeedRulesWithinBudgetMeasured(NSArray *compiled,NSData *data,double maxMsPerText,double *measuredOut){
 id doc=[NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
 NSArray *probes=[doc isKindOfClass:NSDictionary.class]?doc[@"probes"]:nil;
 if(measuredOut)*measuredOut=0;
 if(![probes isKindOfClass:NSArray.class]||!probes.count)return YES;
 NSDate *started=[NSDate date];NSUInteger n=0;
 for(id t in probes){if(![t isKindOfClass:NSString.class])continue;n++;NSRange whole=NSMakeRange(0,[t length]);
  for(NSDictionary *e in compiled)[(NSRegularExpression *)e[@"regex"] firstMatchInString:t options:0 range:whole];}
 double measured=n?(-[started timeIntervalSinceNow]*1000.0/n):0;
 if(measuredOut)*measuredOut=measured;
 return n==0||measured<=maxMsPerText;
}
static inline BOOL MYBFeedRulesWithinBudget(NSArray *compiled,NSData *data,double maxMsPerText){
 return MYBFeedRulesWithinBudgetMeasured(compiled,data,maxMsPerText,NULL);
}
