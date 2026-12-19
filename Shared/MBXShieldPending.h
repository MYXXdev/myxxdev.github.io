#pragma once
#import <Foundation/Foundation.h>
// The pending App Redirect / App Store attempt that a Shield prompt is about.
//
// WHAT CAN AND CANNOT BE RESUMED. The interception point is SBMainWorkspace -_canExecuteTransitionRequest:forExecution:. Shield ends the
// attempt there with -declineWithReason:. A declined SBMainWorkspaceTransitionRequest is finished; SpringBoard offers no continuation to run it
// later, and re-opening the URL from SpringBoard would be a NEW attempt with a different originator (the source app would be lost, which is what
// the permission is bound to). The Shield prompt therefore passes a resume block that opens the same URL again (only when iOS handed over the URL); without a URL the person sees "Allowed. Try again." and
// taps the link again. That tap is a new attempt: it is let through only because source, destination and scheme match the saved one-time permission (MBXShield.h), which it then consumes. The resume seam below exists so that, if a continuation is
// ever verified on a device, it runs at most once, only after a saved permission, only for the same source/destination/scheme.
//
// State machine (each attempt id moves forward only):  pending -> allowed (saved) | failed (not saved) | cancelled | stale (older than the window)
//                                                       allowed -> resumed (only when a resume block exists and ran)
// A second finish for the same id, or a finish for an unknown id, does nothing and reports MBXPendingNone.
typedef NS_ENUM(NSInteger,MBXPendingOutcome){
 MBXPendingNone=0,          // unknown, already finished, or cancelled: nothing happens, nothing is written
 MBXPendingTryAgain,        // saved; the original attempt cannot be resumed here -> "Allowed. Try again."
 MBXPendingResumed,         // saved; the resume block ran exactly once
 MBXPendingNotSaved,        // the save failed: nothing allowed, nothing resumed
 MBXPendingStale            // too old: nothing allowed
};
#define MBX_PENDING_WINDOW 120.0
#define MBX_PENDING_MAX 8
static inline NSMutableDictionary *MBXPendingStore(void){static NSMutableDictionary *s;static dispatch_once_t o;dispatch_once(&o,^{s=[NSMutableDictionary dictionary];});return s;}
static inline NSString *MBXPendingKey(NSString *source,NSString *dest,NSString *scheme){return [NSString stringWithFormat:@"%@|%@|%@",source?:@"",dest?:@"",scheme?:@""];}
// Registers an attempt. Returns NO (and registers nothing) when the same source/destination/scheme is already pending: a concurrent duplicate
// shares the one prompt instead of creating a second grantable attempt. Old entries are dropped; the table is bounded.
static inline BOOL MBXPendingBegin(NSMutableDictionary *store,NSString *attempt,NSString *source,NSString *dest,NSString *scheme,double now){
 if(!attempt.length||!source.length)return NO;
 @synchronized(store){
  for(NSString *k in [store allKeys]){NSDictionary *e=store[k];if(now-[e[@"t"] doubleValue]>MBX_PENDING_WINDOW*2||[e[@"state"] isEqual:@"done"])[store removeObjectForKey:k];}
  NSString *key=MBXPendingKey(source,dest,scheme);
  for(NSDictionary *e in store.allValues)if([e[@"key"] isEqual:key]&&[e[@"state"] isEqual:@"pending"])return NO;
  if(store.count>=MBX_PENDING_MAX||store[attempt])return NO;
  store[attempt]=[@{@"key":key,@"t":@(now),@"state":@"pending",@"source":source,@"dest":dest?:@"",@"scheme":scheme?:@""} mutableCopy];
  return YES;
 }
}
// Pending AND still inside the window: checked BEFORE a permission is written, so a stale attempt never saves anything.
static inline BOOL MBXPendingIsPending(NSMutableDictionary *store,NSString *attempt,double now){@synchronized(store){NSDictionary *e=store[attempt];double age=now-[e[@"t"] doubleValue];return [e[@"state"] isEqual:@"pending"]&&age>=0&&age<=MBX_PENDING_WINDOW;}}
// Ends the attempt without allowing anything (prompt dismissed, screen locked, the person chose nothing).
static inline void MBXPendingCancel(NSMutableDictionary *store,NSString *attempt){@synchronized(store){NSMutableDictionary *e=store[attempt];if([e[@"state"] isEqual:@"pending"])e[@"state"]=@"done";}}
// saved: whether the permission was written AND read back. resume: optional continuation, run at most once and only after a saved permission.
static inline MBXPendingOutcome MBXPendingFinish(NSMutableDictionary *store,NSString *attempt,BOOL saved,double now,dispatch_block_t resume){
 dispatch_block_t run=nil;MBXPendingOutcome out=MBXPendingNone;
 @synchronized(store){
  NSMutableDictionary *e=store[attempt];if(![e[@"state"] isEqual:@"pending"])return MBXPendingNone;
  e[@"state"]=@"done"; // claimed before anything else runs: a second finish, or a resume that re-enters, finds it finished
  double age=now-[e[@"t"] doubleValue];
  if(age<0||age>MBX_PENDING_WINDOW)out=MBXPendingStale;
  else if(!saved)out=MBXPendingNotSaved;
  else if(resume){out=MBXPendingResumed;run=resume;}
  else out=MBXPendingTryAgain;
 }
 if(run)run();
 return out;
}
static inline NSString *MBXPendingMessage(MBXPendingOutcome o,NSString *from,NSString *to,NSString *duration){
 switch(o){
  case MBXPendingTryAgain:return [NSString stringWithFormat:@"Saved %@. Go back to %@ and tap the link again.",duration,from];
  case MBXPendingResumed:return [NSString stringWithFormat:@"%@ can open %@ %@.",from,to,duration];
  case MBXPendingStale:return @"Too late. Nothing was allowed. Tap the link again.";
  case MBXPendingNotSaved:return @"Could not save that. Nothing was allowed.";
  default:return @"Nothing was allowed.";
 }
}
