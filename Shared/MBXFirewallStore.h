#pragma once
// MYbloXX® One. Call Firewall: THE store. Its own file (FirewallStore.h never touches PrivateCallsLog or vice versa), same locked read-merge-write-verify
// cycle Private Calls uses (MBXPCLockTake/MBXPCLockGive, MBXPCMerge, MBXPCStoreLog -- all reused as-is from MBXPrivateCallsStore.h since a Firewall
// record is the exact same {k,d,a,t,on} shape). Settings (switch, Allow List Mode, default/unknown/international actions, ranges) live in the same
// file alongside the list, written through the same lock so a number and a setting changed together can never be torn apart.
#import <Foundation/Foundation.h>
#import "MBXFirewallRules.h"
#import "MBXPrivateCallsStore.h"

static inline NSDictionary *MBXFWSettingsDefaults(void){
 return [NSDictionary dictionaryWithObjectsAndKeys:
  [NSNumber numberWithBool:NO],MBX_FW_KEY_SWITCH,
  [NSNumber numberWithBool:NO],MBX_FW_KEY_ALLOWLIST,
  MBX_PC_ACTION_DECLINE,MBX_FW_KEY_DEFAULT_ACTION,
  @"",MBX_FW_KEY_UNKNOWN_ACTION,
  [NSNumber numberWithBool:NO],MBX_FW_KEY_INTL_BLOCK,
  MBX_PC_ACTION_DECLINE,MBX_FW_KEY_INTL_ACTION,
  [NSArray array],MBX_FW_KEY_RANGES,
  [NSNumber numberWithBool:NO],MBX_FW_KEY_JUNKCALLERS_ON,
  [NSNumber numberWithBool:NO],MBX_FW_KEY_JUNKREPORTED_ON,
  MBX_PC_ACTION_DECLINE,MBX_FW_KEY_JUNKCALLERS_ACTION,
  [NSNumber numberWithBool:YES],MBX_FW_KEY_NOTIFY_ON,nil];
}
// Every Firewall setting, defaulted so a caller never has to nil-check. The list itself is read separately (MBXPCStoreLog / MBXPCEffective).
static inline NSDictionary *MBXFWSettingsRead(NSString *file){
 NSDictionary *stored=MBXPCStoreRead(file);
 NSMutableDictionary *out=[MBXFWSettingsDefaults() mutableCopy];
 for(NSString *k in out.allKeys){id v=[stored objectForKey:k];if(v)[out setObject:v forKey:k];}
 return out;
}
static inline NSArray *MBXFWEntries(NSString *file){return MBXPCEffective(MBXPCStoreLog(file),nil);}
static inline NSDictionary *MBXFWEntryForKey(NSString *file,NSString *key){return MBXPCEntryForKey(MBXFWEntries(file),key);}

// Changes one or more settings in the same locked write MBXPCStoreMutateEx already uses for the list, so a setting change can never race a number
// being added or removed. Only the keys actually passed are touched; everything else in the file (including the list) is left exactly as it was.
static inline BOOL MBXFWSettingsWrite(NSString *file,NSDictionary *changes){
 if(!file.length||!changes.count)return NO;
 int fd=MBXPCLockTake(file);
 BOOL ok=NO;
 @try{
  NSMutableDictionary *next=[NSMutableDictionary dictionaryWithDictionary:MBXPCStoreRead(file)];
  [next addEntriesFromDictionary:changes];
  if([next writeToFile:file atomically:YES]){
   if(geteuid()==0)chown(file.fileSystemRepresentation,501,501);
   chmod(file.fileSystemRepresentation,0644);
   NSDictionary *back=MBXPCStoreRead(file);
   ok=YES;
   for(NSString *k in changes)if(![[back objectForKey:k] isEqual:[changes objectForKey:k]])ok=NO;
  }
 }@catch(NSException *e){ok=NO;}
 MBXPCLockGive(fd);
 return ok;
}
// Add, change or remove one number. YES only when the store itself shows it afterwards (the same verify-by-readback MBXPCStoreSet uses).
static inline BOOL MBXFWStoreSet(NSString *file,NSString *key,NSString *display,NSString *action,BOOL on,double now){
 if(!key.length)return NO;
 NSDictionary *rec=MBXFWRecord(key,display,action,on,now);
 if(!MBXPCStoreMutateEx(file,[NSArray arrayWithObject:rec],NO,NO))return NO;
 NSDictionary *back=MBXPCRecordForKey(MBXPCStoreLog(file),key);
 return back&&[[back objectForKey:@"on"] boolValue]==on&&[[back objectForKey:@"t"] doubleValue]>=now-0.001;
}
// Replaces the whole range-rule list in one write. Capped the same way the per-number list is, so a long press on "add" cannot grow the file forever.
static inline BOOL MBXFWRangesWrite(NSString *file,NSArray *ranges){
 NSMutableArray *clean=[NSMutableArray array];
 for(id r in ranges){
  NSDictionary *v=[r isKindOfClass:NSDictionary.class]?MBXFWValidRange([r objectForKey:@"prefix"],[r objectForKey:@"a"]):nil;
  if(v)[clean addObject:v];
  if(clean.count>=MBX_FW_MAX_RANGES)break;
 }
 return MBXFWSettingsWrite(file,[NSDictionary dictionaryWithObject:clean forKey:MBX_FW_KEY_RANGES]);
}
