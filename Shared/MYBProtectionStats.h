#pragma once
// Protection Center's two all-time counters: calls blocked, messages blocked. Both live processes (callservicesd for
// calls, imagent for messages) are sandboxed and often cannot write ordinary files, so this reuses the exact same
// proven, sandbox-safe mailbox primitive MYBCallServiceChannel.h already uses for its diagnostics report --
// notify_set_state/notify_get_state, kernel-mediated, no filesystem access needed on either side -- just with its
// own two named counters instead of a compressed text blob, since a running total needs nothing fancier than that.
// Only ever a bare count goes through here: never a number, a name, or anything that identifies which call or
// message was blocked, matching the rest of this project's diagnostics.
//
// The increment is a plain read-then-write, not a compare-and-swap: two calls blocked in the same instant could
// occasionally undercount by one. For an all-time, roughly-how-much-has-this-protected-you display figure, that is
// an acceptable, explicitly-chosen tradeoff -- not something a dashboard needs to be exact to the call.
#import <Foundation/Foundation.h>
#import "MYBCallServiceChannel.h"

#define MYB_PS_CALLS_NAME @"one.myxxdev.mybloxx.ps.calls.%u"
#define MYB_PS_MESSAGES_NAME @"one.myxxdev.mybloxx.ps.messages.%u"

#define MYB_PS_CALLS_PREFKEY CFSTR("MYBCallsBlockedTotal")
#define MYB_PS_CALLS_PREFDOMAIN CFSTR("one.myxxdev.mybloxx.calllog")
static inline uint64_t MYBPSCallsPrefCount(void){
 CFPropertyListRef v=CFPreferencesCopyAppValue(MYB_PS_CALLS_PREFKEY,MYB_PS_CALLS_PREFDOMAIN);
 uint64_t n=0;
 if(v&&CFGetTypeID(v)==CFNumberGetTypeID()){long long x=0;CFNumberGetValue((CFNumberRef)v,kCFNumberLongLongType,&x);if(x>0)n=(uint64_t)x;}
 if(v)CFRelease(v);
 return n;
}
static inline void MYBPSBumpCalls(void){
 MYBCSCSetStateIn(MYB_PS_CALLS_NAME,0,MYBCSCGetStateIn(MYB_PS_CALLS_NAME,0)+1);
 long long next=(long long)MYBPSCallsPrefCount()+1;
 CFNumberRef boxed=CFNumberCreate(NULL,kCFNumberLongLongType,&next);
 if(boxed){CFPreferencesSetAppValue(MYB_PS_CALLS_PREFKEY,boxed,MYB_PS_CALLS_PREFDOMAIN);CFPreferencesAppSynchronize(MYB_PS_CALLS_PREFDOMAIN);CFRelease(boxed);}
}
// r77: the text-blocking hook lives in imagent, whose sandbox may refuse the notify mailbox (the diagnostics report already needed a preferences
// fallback for the same reason), so the all-time message count is ALSO kept as a plain number in the same imagent preferences domain the report uses.
// It survives imagent restarts, and the Settings side reads whichever of the two is larger.
#define MYB_PS_MESSAGES_PREFKEY CFSTR("MYBMessagesBlockedTotal")
#define MYB_PS_MESSAGES_PREFDOMAIN CFSTR("com.apple.imagent")
static inline uint64_t MYBPSMessagesPrefCount(void){
 CFPropertyListRef v=CFPreferencesCopyAppValue(MYB_PS_MESSAGES_PREFKEY,MYB_PS_MESSAGES_PREFDOMAIN);
 uint64_t n=0;
 if(v&&CFGetTypeID(v)==CFNumberGetTypeID()){long long x=0;CFNumberGetValue((CFNumberRef)v,kCFNumberLongLongType,&x);if(x>0)n=(uint64_t)x;}
 if(v)CFRelease(v);
 return n;
}
static inline void MYBPSBumpMessages(void){
 MYBCSCSetStateIn(MYB_PS_MESSAGES_NAME,0,MYBCSCGetStateIn(MYB_PS_MESSAGES_NAME,0)+1);
 long long next=(long long)MYBPSMessagesPrefCount()+1;
 CFNumberRef boxed=CFNumberCreate(NULL,kCFNumberLongLongType,&next);
 if(boxed){CFPreferencesSetAppValue(MYB_PS_MESSAGES_PREFKEY,boxed,MYB_PS_MESSAGES_PREFDOMAIN);CFPreferencesAppSynchronize(MYB_PS_MESSAGES_PREFDOMAIN);CFRelease(boxed);}
}
static inline uint64_t MYBPSCallsBlocked(void){uint64_t a=MYBCSCGetStateIn(MYB_PS_CALLS_NAME,0),b=MYBPSCallsPrefCount();return a>b?a:b;}
static inline uint64_t MYBPSMessagesBlocked(void){uint64_t a=MYBCSCGetStateIn(MYB_PS_MESSAGES_NAME,0),b=MYBPSMessagesPrefCount();return a>b?a:b;}
