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
// is one entry, not twenty). Newest first, at most MYB_BL_MAX entries, nothing older than 90 days.
#import <Foundation/Foundation.h>
#import <unistd.h>
#import <sys/stat.h>

#define MYB_BL_MSG_DOMAIN CFSTR("com.apple.imagent")
#define MYB_BL_MSG_KEY CFSTR("MYBBlockedLogMessages")
#define MYB_BL_CALL_DOMAIN CFSTR("one.myxxdev.mybloxx.calllog")
#define MYB_BL_CALL_KEY CFSTR("MYBBlockedLogCalls")
#define MYB_BL_MAX 300
#define MYB_BL_BODY_MAX 240
#define MYB_BL_DAYS 90

static inline NSArray *MYBBLRaw(BOOL call){
 CFStringRef domain=call?MYB_BL_CALL_DOMAIN:MYB_BL_MSG_DOMAIN,key=call?MYB_BL_CALL_KEY:MYB_BL_MSG_KEY;
 CFPreferencesAppSynchronize(domain);
 id value=CFBridgingRelease(CFPreferencesCopyAppValue(key,domain));
 return [value isKindOfClass:NSArray.class]?value:[NSArray array];
}
// Called from the hooks, once per blocked item. Never throws, never blocks the caller for long.
static inline void MYBBLAppend(BOOL call,NSString *who,NSString *body,NSString *reason,NSString *detail,NSString *action){
 static NSObject *gate;static dispatch_once_t once;dispatch_once(&once,^{gate=[NSObject new];});
 @synchronized(gate){
  @autoreleasepool{
   @try{
    CFStringRef domain=call?MYB_BL_CALL_DOMAIN:MYB_BL_MSG_DOMAIN,key=call?MYB_BL_CALL_KEY:MYB_BL_MSG_KEY;
    NSArray *old=MYBBLRaw(call);
    double now=[NSDate date].timeIntervalSince1970;
    NSString *w=who.length?who:@"";
    NSString *b=body.length?(body.length>MYB_BL_BODY_MAX?[body substringToIndex:MYB_BL_BODY_MAX]:body):nil;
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
    double oldest=now-MYB_BL_DAYS*86400.0;
    for(id e in old){if(next.count>=MYB_BL_MAX)break;if([e isKindOfClass:NSDictionary.class]&&[e[@"t"] doubleValue]>=oldest)[next addObject:e];}
    CFPreferencesSetAppValue(key,(__bridge CFPropertyListRef)next,domain);CFPreferencesAppSynchronize(domain);
   }@catch(NSException *e){(void)e;}
  }
 }
}

// ---- Settings side ---------------------------------------------------------------------------------------------------------------------------
static inline NSString *MYBBLEntryId(NSDictionary *entry){return [NSString stringWithFormat:@"%.0f|%@",[entry[@"t"] doubleValue],entry[@"w"]?:@""];}
static inline NSDictionary *MYBBLTombstones(NSString *file){return file.length?([NSDictionary dictionaryWithContentsOfFile:file]?:@{}):@{};}
static inline NSArray *MYBBLVisible(BOOL call,NSString *file){
 NSDictionary *tomb=MYBBLTombstones(file);
 double cleared=[tomb[call?@"clearedCalls":@"clearedTexts"] doubleValue];
 NSArray *hidden=[tomb[call?@"hiddenCalls":@"hiddenTexts"] isKindOfClass:NSArray.class]?tomb[call?@"hiddenCalls":@"hiddenTexts"]:@[];
 NSMutableArray *out=[NSMutableArray array];
 for(id e in MYBBLRaw(call)){
  if(![e isKindOfClass:NSDictionary.class]||[e[@"t"] doubleValue]<=cleared||[hidden containsObject:MYBBLEntryId(e)])continue;
  [out addObject:e];
 }
 return out;
}
static inline BOOL MYBBLWrite(NSString *file,NSDictionary *next){
 if(!file.length)return NO;
 if(![next writeToFile:file atomically:YES])return NO;
 if(geteuid()==0)chown(file.fileSystemRepresentation,501,501);
 chmod(file.fileSystemRepresentation,0644);
 return YES;
}
static inline BOOL MYBBLClear(BOOL call,NSString *file){
 NSMutableDictionary *next=[MYBBLTombstones(file) mutableCopy];
 next[call?@"clearedCalls":@"clearedTexts"]=@([NSDate date].timeIntervalSince1970+1);
 [next removeObjectForKey:call?@"hiddenCalls":@"hiddenTexts"];
 return MYBBLWrite(file,next);
}
static inline BOOL MYBBLHide(BOOL call,NSString *file,NSString *entryId){
 if(!entryId.length)return NO;
 NSMutableDictionary *next=[MYBBLTombstones(file) mutableCopy];
 NSString *key=call?@"hiddenCalls":@"hiddenTexts";
 NSArray *existing=[next[key] isKindOfClass:NSArray.class]?next[key]:@[];
 NSMutableArray *hidden=[existing mutableCopy];
 if(![hidden containsObject:entryId])[hidden addObject:entryId];
 while(hidden.count>MYB_BL_MAX*2)[hidden removeObjectAtIndex:0];
 next[key]=hidden;
 return MYBBLWrite(file,next);
}
// The words shown for a reason code.
static inline NSString *MYBBLReasonText(NSDictionary *entry){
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
static inline NSString *MYBBLActionText(NSString *action){
 if([action isEqual:@"decline"])return @"Declined";
 if([action isEqual:@"mute"])return @"Muted";
 if([action isEqual:@"hangup"])return @"Hung up";
 return @"Stopped";
}
