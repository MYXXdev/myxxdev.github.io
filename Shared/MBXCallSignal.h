#pragma once
// The call service cannot save the blocked-call count or log (nothing it writes ever appears on disk). So it only sends signals, and SpringBoard does
// the saving. The record travels as one Darwin notification per set bit; every bit has its own name, so order and coalescing do not matter. The names
// carry a random tag that SpringBoard keeps in the Firewall's live preference domain, which the call service can already read.
#import <Foundation/Foundation.h>
#import <notify.h>
#import "MBXFirewallList.h"
#import "MBXBlockLog.h"
#import "MBXProtectionStats.h"

#define MBX_CSIG_BYTES 32          // [0] flags (2 = valid, 1 = log it) [1] action [2] reason [3] key length [4...] key
#define MBX_CSIG_TAG CFSTR("SignalTag")
static inline NSArray *MBXCSigActions(void){return @[@"",@"decline",@"mute",@"hangup"];}
static inline NSArray *MBXCSigReasons(void){return @[@"rule",@"noid",@"reported",@"junk",@"number"];}
static inline NSString *MBXCSigName(NSString *tag,int bit){return [NSString stringWithFormat:@"one.myxxdev.mybloxx.cs.%@.%d",tag,bit];}
static inline NSString *MBXCSigTag(void){
 CFPreferencesAppSynchronize(MBX_FWL_LIVE_DOMAIN);
 id tag=CFBridgingRelease(CFPreferencesCopyAppValue(MBX_CSIG_TAG,MBX_FWL_LIVE_DOMAIN));
 return [tag isKindOfClass:NSString.class]&&[tag length]?tag:nil;
}
#define MBX_CSIG_ANSWER 1000      // SpringBoard to call service: the person tapped Answer on a muted call
// Call service side. Bit number MBX_CSIG_BYTES*8 means "record complete".
static inline void MBXCSigSendNow(NSString *key,NSString *action,NSString *reason,BOOL log){
 NSString *tag=MBXCSigTag();if(!tag)return;
 unsigned char p[MBX_CSIG_BYTES]={0};
 NSData *k=[key?:@"" dataUsingEncoding:NSUTF8StringEncoding];
 NSUInteger n=MIN(k.length,(NSUInteger)(MBX_CSIG_BYTES-4)),a=[MBXCSigActions() indexOfObject:action?:@""],r=[MBXCSigReasons() indexOfObject:reason?:@""];
 p[0]=log?3:2;p[1]=a==NSNotFound?0:(unsigned char)a;p[2]=r==NSNotFound?0:(unsigned char)r;p[3]=(unsigned char)n;
 if(n)memcpy(p+4,k.bytes,n);
 for(int i=0;i<MBX_CSIG_BYTES*8;i++)if(p[i/8]&(1<<(i%8)))notify_post(MBXCSigName(tag,i).UTF8String);
 notify_post(MBXCSigName(tag,MBX_CSIG_BYTES*8).UTF8String);
}
// Sent off the call path, one record at a time, so reporting never delays how a call is handled.
static inline void MBXCSigSend(NSString *key,NSString *action,NSString *reason,BOOL log){
 static dispatch_queue_t q;static dispatch_once_t once;dispatch_once(&once,^{q=dispatch_queue_create("one.myxxdev.mybloxx.callsignal.send",DISPATCH_QUEUE_SERIAL);});
 dispatch_async(q,^{MBXCSigSendNow(key,action,reason,log);});
}
// SpringBoard side.
static inline void MBXCSigListen(void (^saved)(NSString *key,NSString *action)){
 static unsigned char bits[MBX_CSIG_BYTES];
 dispatch_queue_t q=dispatch_queue_create("one.myxxdev.mybloxx.callsignal",DISPATCH_QUEUE_SERIAL);
 NSString *tag=MBXCSigTag();
 if(!tag){
  tag=[[NSUUID UUID].UUIDString substringToIndex:8];
  CFPreferencesSetValue(MBX_CSIG_TAG,(__bridge CFPropertyListRef)tag,MBX_FWL_LIVE_DOMAIN,kCFPreferencesCurrentUser,kCFPreferencesAnyHost);
  CFPreferencesSynchronize(MBX_FWL_LIVE_DOMAIN,kCFPreferencesCurrentUser,kCFPreferencesAnyHost);
 }
 for(int i=0;i<MBX_CSIG_BYTES*8;i++){
  int token=0;
  notify_register_dispatch(MBXCSigName(tag,i).UTF8String,&token,q,^(int t){(void)t;bits[i/8]|=(unsigned char)(1<<(i%8));});
 }
 int done=0;
 notify_register_dispatch(MBXCSigName(tag,MBX_CSIG_BYTES*8).UTF8String,&done,q,^(int t){(void)t;
  // A short wait lets the last bits arrive. A call reported twice at once merges into the same record and is saved once.
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.7*NSEC_PER_SEC)),q,^{
   unsigned char p[MBX_CSIG_BYTES];memcpy(p,bits,sizeof p);memset(bits,0,sizeof bits);
   if(!(p[0]&2))return;
   MBXPSBumpCalls();
   if(!(p[0]&1)||p[1]>=MBXCSigActions().count||p[2]>=MBXCSigReasons().count||p[3]>MBX_CSIG_BYTES-4)return;
   NSString *key=[[NSString alloc] initWithBytes:p+4 length:p[3] encoding:NSUTF8StringEncoding];
   MBXBLAppend(YES,key,nil,MBXCSigReasons()[p[2]],nil,MBXCSigActions()[p[1]]);
   if(saved)saved(key,MBXCSigActions()[p[1]]);
  });
 });
}
