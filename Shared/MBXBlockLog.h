#pragma once
// Blocked-items log: what the Call Firewall and the Message Firewall actually stopped, kept on the phone so the person can check who it was, what a
// text said, when, and why -- and undo a mistake with one tap. Entirely local: nothing here ever leaves the device.
//
// Written by the two hooks from inside their own sandboxed processes (imagent for texts, callservicesd for calls) with CFPreferences into each
// process's own domain -- the one path confirmed reliable on-device from both (the plain notify mailbox and plain file writes are refused there).
// Read back by Settings. Settings never writes into those domains: "Clear" and "Remove" are tombstones kept in Settings' own file (a cut-off time
// and a list of hidden entries), so the sandbox never matters for them and the hooks never need to read anything back.
//
// A log entry is a plain dictionary: t = time (seconds since 1970), w = who (the number or handle exactly as seen), r = why (a short code),
// x = detail for the reason (the keyword that matched), b = the message text (texts only; absent when the person turned text saving off),
// a = what was done to a call (decline / mute / hangup), n = how many times in a row (the same sender and text repeating within two minutes
// is one entry, not twenty). Newest first, at most MBX_BL_MAX entries, nothing older than 90 days.
#import <Foundation/Foundation.h>
#import <unistd.h>
#import <sys/stat.h>

#define MBX_BL_MSG_DOMAIN CFSTR("com.apple.imagent")
#define MBX_BL_MSG_KEY CFSTR("MBXBlockedLogMessages")
#define MBX_BL_CALL_DOMAIN CFSTR("one.myxxdev.mybloxx.calllog")
#define MBX_BL_CALL_KEY CFSTR("MBXBlockedLogCalls")
#define MBX_BL_MAX 300
#define MBX_BL_BODY_MAX 240
#define MBX_BL_DAYS 90

static inline NSArray *MBXBLRaw(BOOL call){
 CFStringRef domain=call?MBX_BL_CALL_DOMAIN:MBX_BL_MSG_DOMAIN,key=call?MBX_BL_CALL_KEY:MBX_BL_MSG_KEY;
 CFPreferencesAppSynchronize(domain);
 id value=CFBridgingRelease(CFPreferencesCopyAppValue(key,domain));
 return [value isKindOfClass:NSArray.class]?value:[NSArray array];
}
// Called from the hooks, once per blocked item. Never throws, never blocks the caller for long.
static inline void MBXBLAppend(BOOL call,NSString *who,NSString *body,NSString *reason,NSString *detail,NSString *action){
 static NSObject *gate;static dispatch_once_t once;dispatch_once(&once,^{gate=[NSObject new];});
 @synchronized(gate){
  @autoreleasepool{
   @try{
    CFStringRef domain=call?MBX_BL_CALL_DOMAIN:MBX_BL_MSG_DOMAIN,key=call?MBX_BL_CALL_KEY:MBX_BL_MSG_KEY;
    NSArray *old=MBXBLRaw(call);
    double now=[NSDate date].timeIntervalSince1970;
    NSString *w=who.length?who:@"";
    NSString *b=body.length?(body.length>MBX_BL_BODY_MAX?[body substringToIndex:MBX_BL_BODY_MAX]:body):nil;
    NSDictionary *top=[old.firstObject isKindOfClass:NSDictionary.class]?old.firstObject:nil;
    if(top&&now-[top[@"t"] doubleValue]<120&&[top[@"w"] isEqual:w]&&(action.length?[top[@"a"] isEqual:action]:YES)&&(b?[top[@"b"] isEqual:b]:![top objectForKey:@"b"])){
     NSMutableDictionary *same=[top mutableCopy];same[@"n"]=@([top[@"n"] integerValue]>0?[top[@"n"] integerValue]+1:2);same[@"t"]=@(now);
     NSMutableArray *next=[old mutableCopy];next[0]=same;
     CFPreferencesSetAppValue(key,(__bridge CFPropertyListRef)next,domain);CFPreferencesAppSynchronize(domain);
     return;
    }
    NSMutableDictionary *entry=[NSMutableDictionary dictionaryWithObjectsAndKeys:@(now),@"t",w,@"w",reason.length?reason:@"rule",@"r",nil];
    if(b)entry[@"b"]=b;
    if(detail.length)entry[@"x"]=detail.length>80?[detail substringToIndex:80]:detail;
    if(action.length)entry[@"a"]=action;
    NSMutableArray *next=[NSMutableArray arrayWithObject:entry];
    double oldest=now-MBX_BL_DAYS*86400.0;
    for(id e in old){if(next.count>=MBX_BL_MAX)break;if([e isKindOfClass:NSDictionary.class]&&[e[@"t"] doubleValue]>=oldest)[next addObject:e];}
    CFPreferencesSetAppValue(key,(__bridge CFPropertyListRef)next,domain);CFPreferencesAppSynchronize(domain);
   }@catch(NSException *e){(void)e;}
  }
 }
}

// ---- Settings side ---------------------------------------------------------------------------------------------------------------------------
static inline NSString *MBXBLEntryId(NSDictionary *entry){return [NSString stringWithFormat:@"%.0f|%@",[entry[@"t"] doubleValue],entry[@"w"]?:@""];}
static inline NSDictionary *MBXBLTombstones(NSString *file){return file.length?([NSDictionary dictionaryWithContentsOfFile:file]?:@{}):@{};}
// The Settings screens ask for this list many times while one screen is drawn. Reading it hits the disk and the preferences service each time,
// so the answer is kept for a moment and dropped the instant anything is cleared or hidden.
static double MBXBLCacheTime[2];static NSArray *MBXBLCacheValue[2];static NSString *MBXBLCacheFile[2];
static inline void MBXBLDropCache(void){MBXBLCacheTime[0]=MBXBLCacheTime[1]=0;}
static inline NSArray *MBXBLVisible(BOOL call,NSString *file){
 NSInteger slot=call?1:0;double now=CFAbsoluteTimeGetCurrent();
 @synchronized(NSNull.null){
  if(MBXBLCacheValue[slot]&&now-MBXBLCacheTime[slot]<0.8&&[MBXBLCacheFile[slot] isEqual:file?:@""])return MBXBLCacheValue[slot];
 }
 NSDictionary *tomb=MBXBLTombstones(file);
 double cleared=[tomb[call?@"clearedCalls":@"clearedTexts"] doubleValue];
 NSArray *hiddenList=[tomb[call?@"hiddenCalls":@"hiddenTexts"] isKindOfClass:NSArray.class]?tomb[call?@"hiddenCalls":@"hiddenTexts"]:@[];
 NSSet *hidden=[NSSet setWithArray:hiddenList];
 NSMutableArray *out=[NSMutableArray array];
 for(id e in MBXBLRaw(call)){
  if(![e isKindOfClass:NSDictionary.class]||[e[@"t"] doubleValue]<=cleared||[hidden containsObject:MBXBLEntryId(e)])continue;
  [out addObject:e];
 }
 @synchronized(NSNull.null){MBXBLCacheValue[slot]=out;MBXBLCacheTime[slot]=now;MBXBLCacheFile[slot]=file?:@"";}
 return out;
}
static inline BOOL MBXBLWrite(NSString *file,NSDictionary *next){
 MBXBLDropCache();
 if(!file.length)return NO;
 if(![next writeToFile:file atomically:YES])return NO;
 if(geteuid()==0)chown(file.fileSystemRepresentation,501,501);
 chmod(file.fileSystemRepresentation,0644);
 return YES;
}
static inline BOOL MBXBLClear(BOOL call,NSString *file){
 NSMutableDictionary *next=[MBXBLTombstones(file) mutableCopy];
 next[call?@"clearedCalls":@"clearedTexts"]=@([NSDate date].timeIntervalSince1970+1);
 [next removeObjectForKey:call?@"hiddenCalls":@"hiddenTexts"];
 return MBXBLWrite(file,next);
}
static inline BOOL MBXBLHide(BOOL call,NSString *file,NSString *entryId){
 if(!entryId.length)return NO;
 NSMutableDictionary *next=[MBXBLTombstones(file) mutableCopy];
 NSString *key=call?@"hiddenCalls":@"hiddenTexts";
 NSArray *existing=[next[key] isKindOfClass:NSArray.class]?next[key]:@[];
 NSMutableArray *hidden=[existing mutableCopy];
 if(![hidden containsObject:entryId])[hidden addObject:entryId];
 while(hidden.count>MBX_BL_MAX*2)[hidden removeObjectAtIndex:0];
 next[key]=hidden;
 return MBXBLWrite(file,next);
}
// The words shown for a reason code.
static inline NSString *MBXBLReasonText(NSDictionary *entry){
 NSString *r=entry[@"r"],*x=entry[@"x"];
 if([r isEqual:@"sender"])return @"Blocked sender";
 if([r isEqual:@"keyword"])return x.length?[NSString stringWithFormat:@"Keyword: %@",x]:@"Blocked keyword";
 if([r isEqual:@"pattern"])return @"Known scam pattern";
 if([r isEqual:@"link"])return @"Known phishing link";
 if([r isEqual:@"number"])return @"On your Numbers list";
 if([r isEqual:@"noid"])return @"No caller ID";
 if([r isEqual:@"junk"])return @"Known junk caller";
 if([r isEqual:@"reported"])return @"Community report";
 return @"Your rules";
}
static inline NSString *MBXBLActionText(NSString *action){
 if([action isEqual:@"decline"])return @"Declined";
 if([action isEqual:@"mute"])return @"Muted";
 if([action isEqual:@"hangup"])return @"Hung up";
 return @"Stopped";
}
