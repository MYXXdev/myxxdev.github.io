#pragma once
// MYbloXX® One. Message Firewall: THE store. Its own file (never touches the Call Firewall's or Private Calls'), same locked read-merge-write-verify
// cycle they already use (MBXPCLockTake/MBXPCLockGive/MBXPCMerge, all reused as-is since a record here is the exact same {k,d,t,on} shape minus the
// action field neither function actually requires). Two independent lists -- senders and keywords -- in one file, so changing one can never tear
// the file in a way that loses the other, and a switch change is written through the very same lock.
#import <Foundation/Foundation.h>
#import "MBXMessageFirewallRules.h"
#import "MBXMessageFirewallPatterns.h"
#import "MBXPrivateCallsStore.h"

// Which of the three bundled scam-pattern categories (Shared/MBXMessageFirewallPatterns.h) are active. Junk (real scams) defaults on; promotion and
// transaction default off, since neither is actually a scam and deleting one by mistake costs a wanted message, not an unwanted one.
#define MBX_MF_KEY_PATTERNS_JUNK @"MessageFirewallPatternsJunk"
#define MBX_MF_KEY_PATTERNS_PROMOTION @"MessageFirewallPatternsPromotion"
#define MBX_MF_KEY_PATTERNS_TRANSACTION @"MessageFirewallPatternsTransaction"
#define MBX_MF_KEY_NOTIFY_ON @"MessageFirewallNotifyOn"   // brief on-screen alert when a regular (non-Private) text is blocked; default ON

static inline NSDictionary *MBXMFRead(NSString *file){return MBXPCStoreRead(file);}
static inline NSArray *MBXMFLog(NSString *file,NSString *listKey){id log=[MBXMFRead(file) objectForKey:listKey];return [log isKindOfClass:NSArray.class]?log:[NSArray array];}
static inline NSArray *MBXMFEffective(NSString *file,NSString *listKey){return MBXPCEffective(MBXMFLog(file,listKey),nil);}
static inline BOOL MBXMFSwitchOn(NSString *file){return [[MBXMFRead(file) objectForKey:MBX_MF_KEY_SWITCH] boolValue];}

// Locked read-merge-write-verify for one of the two lists, parameterized by which array key is being changed, so a sender change and a keyword
// change can never race or clobber one another -- the same lock Private Calls and the Call Firewall already use.
static inline BOOL MBXMFMutate(NSString *file,NSString *listKey,NSArray *incoming){
 if(!file.length||!listKey.length)return NO;
 int fd=MBXPCLockTake(file);
 BOOL ok=NO;
 @try{
  NSDictionary *current=MBXMFRead(file);
  NSArray *merged=MBXPCMerge([current objectForKey:listKey],incoming);
  NSMutableDictionary *next=[NSMutableDictionary dictionaryWithDictionary:current];
  [next setObject:merged forKey:listKey];
  if([next writeToFile:file atomically:YES]){
   if(geteuid()==0)chown(file.fileSystemRepresentation,501,501);
   chmod(file.fileSystemRepresentation,0644);
   ok=YES;
  }
 }@catch(NSException *e){(void)e;ok=NO;}
 MBXPCLockGive(fd);
 return ok;
}
static inline BOOL MBXMFSwitchWrite(NSString *file,BOOL on){
 if(!file.length)return NO;
 int fd=MBXPCLockTake(file);
 BOOL ok=NO;
 @try{
  NSMutableDictionary *next=[NSMutableDictionary dictionaryWithDictionary:MBXMFRead(file)];
  [next setObject:[NSNumber numberWithBool:on] forKey:MBX_MF_KEY_SWITCH];
  if([next writeToFile:file atomically:YES]){
   if(geteuid()==0)chown(file.fileSystemRepresentation,501,501);
   chmod(file.fileSystemRepresentation,0644);
   ok=YES;
  }
 }@catch(NSException *e){(void)e;ok=NO;}
 MBXPCLockGive(fd);
 return ok;
}
static inline BOOL MBXMFSetSender(NSString *file,NSString *key,NSString *display,BOOL on,double now){
 if(!key.length)return NO;
 return MBXMFMutate(file,MBX_MF_KEY_SENDERS,[NSArray arrayWithObject:MBXMFRecord(key,display,on,now)]);
}
static inline BOOL MBXMFSetAllowed(NSString *file,NSString *key,NSString *display,BOOL on,double now){
 if(!key.length)return NO;
 return MBXMFMutate(file,MBX_MF_KEY_ALLOWED,[NSArray arrayWithObject:MBXMFRecord(key,display,on,now)]);
}
static inline BOOL MBXMFSetKeyword(NSString *file,NSString *key,NSString *display,BOOL on,double now){
 if(!key.length)return NO;
 return MBXMFMutate(file,MBX_MF_KEY_KEYWORDS,[NSArray arrayWithObject:MBXMFRecord(key,display,on,now)]);
}
static inline BOOL MBXMFPatternCategoryOn(NSString *file,NSString *key,BOOL defaultValue){
 id v=[MBXMFRead(file) objectForKey:key];
 return [v isKindOfClass:NSNumber.class]?[v boolValue]:defaultValue;
}
static inline BOOL MBXMFPatternCategoryWrite(NSString *file,NSString *key,BOOL on){
 if(!file.length)return NO;
 int fd=MBXPCLockTake(file);
 BOOL ok=NO;
 @try{
  NSMutableDictionary *next=[NSMutableDictionary dictionaryWithDictionary:MBXMFRead(file)];
  [next setObject:[NSNumber numberWithBool:on] forKey:key];
  if([next writeToFile:file atomically:YES]){
   if(geteuid()==0)chown(file.fileSystemRepresentation,501,501);
   chmod(file.fileSystemRepresentation,0644);
   ok=YES;
  }
 }@catch(NSException *e){(void)e;ok=NO;}
 MBXPCLockGive(fd);
 return ok;
}
// The categories currently active, as the string labels MBXMFCompiledPatternsMatch expects -- junk defaults on, the other two default off.
static inline NSArray *MBXMFEnabledPatternCategories(NSString *file){
 NSMutableArray *cats=[NSMutableArray array];
 if(MBXMFPatternCategoryOn(file,MBX_MF_KEY_PATTERNS_JUNK,YES))[cats addObject:MBX_MF_PATTERN_JUNK];
 if(MBXMFPatternCategoryOn(file,MBX_MF_KEY_PATTERNS_PROMOTION,NO))[cats addObject:MBX_MF_PATTERN_PROMOTION];
 if(MBXMFPatternCategoryOn(file,MBX_MF_KEY_PATTERNS_TRANSACTION,NO))[cats addObject:MBX_MF_PATTERN_TRANSACTION];
 return cats;
}
