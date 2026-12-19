#pragma once
// "Notify Me" for the Call Firewall and Message Firewall (never for Private Calls/Private Texts, which stay silent by design). SpringBoard-side
// only: nothing here runs inside callservicesd or imagent. Those two processes already write every block to the on-device Blocked Calls/Blocked
// Texts log (Shared/MBXBlockLog.h, MBXBLAppend) through the one path already proven reliable from inside their sandboxes (CFPreferences into each
// process's own domain -- see MBXBlockLog.h's own notes: a notify-state mailbox and a plain file write are both refused there). So this file does
// not add a second, unproven channel out of those processes; it just watches the same log Settings already reads, from a process (SpringBoard)
// that is not sandboxed the same way and can already present UI (MBXShieldSheet is already used here for Shield's redirect prompts).
//
// This also doubles as a live, honest check on the "is it actually blocking" question: an alert can only ever fire for an entry MBXBLAppend wrote.
// If a test call is truly blocked but nothing appears here, that points at the block-decision code never reaching MBXBLAppend in the first place --
// not at this file, which has nothing to show unless the log already has something in it.
#import <Foundation/Foundation.h>
#import "MBXBlockLog.h"
#import "MBXFirewallStore.h"
#import "MBXFirewallRules.h"
#import "MBXMessageFirewallStore.h"

// Where SpringBoard remembers how far it has already shown. Its own file, in its own (unsandboxed) preferences -- never written by the hooks, so
// a hook never needs to coordinate with it.
static inline NSString *MBXShieldAlertSeenFile(void){
 return [NSString stringWithFormat:@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.shieldalert.plist"];
}
static inline double MBXShieldAlertLastSeen(BOOL call){
 NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:MBXShieldAlertSeenFile()];
 return [[d objectForKey:call?@"lastCall":@"lastText"] doubleValue];
}
static inline void MBXShieldAlertSetLastSeen(BOOL call,double t){
 NSString *file=MBXShieldAlertSeenFile();
 NSMutableDictionary *next=[[NSDictionary dictionaryWithContentsOfFile:file] mutableCopy]?:[NSMutableDictionary dictionary];
 next[call?@"lastCall":@"lastText"]=@(t);
 [next writeToFile:file atomically:YES];
}

// Builds the alert text for one poll tick, or nil if there is nothing new to say (Notify Me off, or no new entries since last time). Only ever
// looks at entries MBXBLAppend already wrote -- never a new write of its own, never a new mailbox, never a guess.
// settingsFile is the Call Firewall's own file (one.myxxdev.mybloxx.firewall.plist) when call==YES, the Message Firewall's own file
// (one.myxxdev.mybloxx.msgfirewall.plist) when call==NO -- the caller resolves the real on-disk path (jbroot, container, etc.), this file never
// guesses one, matching how MBXBLVisible already takes its file as a parameter rather than assuming a location.
static inline NSString *MBXShieldAlertPending(BOOL call,NSString *blockLogFile,NSString *settingsFile){
 BOOL on=call?[[MBXFWSettingsRead(settingsFile) objectForKey:MBX_FW_KEY_NOTIFY_ON] boolValue]
             :MBXMFPatternCategoryOn(settingsFile,MBX_MF_KEY_NOTIFY_ON,YES);
 if(!on)return nil;
 double last=MBXShieldAlertLastSeen(call);
 NSArray *visible=MBXBLVisible(call,blockLogFile); // newest first
 NSMutableArray *fresh=[NSMutableArray array];
 double newest=last;
 for(NSDictionary *e in visible){
  double t=[e[@"t"] doubleValue];
  if(t<=last)break; // newest-first: the first one at or before "last seen" ends the run
  if(t>newest)newest=t;
  [fresh addObject:e];
 }
 if(!fresh.count)return nil;
 MBXShieldAlertSetLastSeen(call,newest);
 if(fresh.count==1){
  NSDictionary *e=fresh.firstObject;
  NSString *who=[e[@"w"] length]?e[@"w"]:(call?@"An unknown caller":@"An unknown sender");
  return call?[NSString stringWithFormat:@"%@ was blocked -- %@.",who,MBXBLActionText(e[@"a"])]
             :[NSString stringWithFormat:@"A text from %@ was blocked.",who];
 }
 return call?[NSString stringWithFormat:@"%lu calls were just blocked.",(unsigned long)fresh.count]
            :[NSString stringWithFormat:@"%lu texts were just blocked.",(unsigned long)fresh.count];
}

// ---- The Shield indicator (build 148): replaces the pop-up. A small purple shield stays on screen until the person has seen what was blocked. ----
// "Seen" means: they tapped the shield, or they opened the MYXX Shield screen. Only Shield's own blocks count (the Blocked Calls and Blocked Texts
// logs); Private Calls and Private Messages never write to those logs, so they never light it. Each kind still obeys its own Notify Me switch.
// The two "seen up to" times live in the same small file the old pop-up used, under their own names.
static inline BOOL MBXShieldAlertNotifyOn(BOOL call,NSString *settingsFile){
 if(call){id v=[MBXFWSettingsRead(settingsFile) objectForKey:MBX_FW_KEY_NOTIFY_ON];return v?[v boolValue]:YES;}
 return MBXMFPatternCategoryOn(settingsFile,MBX_MF_KEY_NOTIFY_ON,YES);
}
static inline double MBXShieldAlertNewest(BOOL call,NSString *blockLogFile){
 NSArray *visible=MBXBLVisible(call,blockLogFile);
 return visible.count?[[visible.firstObject objectForKey:@"t"] doubleValue]:0;
}
// How many blocks of this kind are newer than the last time the person looked. The first time it ever runs there is nothing to compare with,
// so it starts from what is already in the log (or from the old pop-up's own mark): earlier blocks never light a new indicator.
static inline NSUInteger MBXShieldAlertUnseen(BOOL call,NSString *blockLogFile,NSString *settingsFile){
 if(!MBXShieldAlertNotifyOn(call,settingsFile))return 0;
 NSString *file=MBXShieldAlertSeenFile();
 NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:file];
 NSString *key=call?@"ackCall":@"ackText";
 id stored=[d objectForKey:key];
 if(!stored){
  double base=MAX(MBXShieldAlertLastSeen(call),MBXShieldAlertNewest(call,blockLogFile));
  NSMutableDictionary *next=[d mutableCopy]?:[NSMutableDictionary dictionary];
  next[key]=@(base);[next writeToFile:file atomically:YES];
  return 0;
 }
 double ack=[stored doubleValue];NSUInteger n=0;
 for(NSDictionary *e in MBXBLVisible(call,blockLogFile)){if([[e objectForKey:@"t"] doubleValue]>ack)n++;else break;}
 return n;
}
// Marks everything blocked so far as seen. Called when the shield is tapped and when the MYXX Shield screen opens.
static inline void MBXShieldAlertAcknowledge(NSString *blockLogFile){
 NSString *file=MBXShieldAlertSeenFile();
 NSMutableDictionary *next=[[NSDictionary dictionaryWithContentsOfFile:file] mutableCopy]?:[NSMutableDictionary dictionary];
 next[@"ackCall"]=@(MBXShieldAlertNewest(YES,blockLogFile));
 next[@"ackText"]=@(MBXShieldAlertNewest(NO,blockLogFile));
 [next writeToFile:file atomically:YES];
}
