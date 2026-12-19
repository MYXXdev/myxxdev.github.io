#pragma once
// The Firewall's wire format: settings + list packed into one block of text, and parsed back out of it. Plain Foundation only (no CFPreferences, no
// notify.h), so the exact same code that builds and reads the live channel's payload also runs in the desktop tests. MBXFirewallList.h is the thin
// layer on top of this that actually publishes it (the same split MBXPrivateCallsStore.h / MBXCallServiceList.h already use for Private Calls).
#import <Foundation/Foundation.h>
#import "MBXFirewallStore.h"

// One line per setting, then one "range" line per range rule, then one "entry" line per listed number. Parsed back by MBXFWParsePublished below.
static inline NSString *MBXFWPublishedText(NSString *file){
 NSDictionary *settings=MBXFWSettingsRead(file);
 NSMutableString *text=[NSMutableString string];
 [text appendFormat:@"sw=%d\n",[[settings objectForKey:MBX_FW_KEY_SWITCH] boolValue]?1:0];
 [text appendFormat:@"allow=%d\n",[[settings objectForKey:MBX_FW_KEY_ALLOWLIST] boolValue]?1:0];
 [text appendFormat:@"default=%@\n",MBXFWNormalizeAction([settings objectForKey:MBX_FW_KEY_DEFAULT_ACTION])];
 NSString *unk=[settings objectForKey:MBX_FW_KEY_UNKNOWN_ACTION];
 [text appendFormat:@"unknown=%@\n",unk.length?MBXFWNormalizeAction(unk):@""];
 [text appendFormat:@"intl=%d\n",[[settings objectForKey:MBX_FW_KEY_INTL_BLOCK] boolValue]?1:0];
 [text appendFormat:@"intlaction=%@\n",MBXFWNormalizeAction([settings objectForKey:MBX_FW_KEY_INTL_ACTION])];
 [text appendFormat:@"junkcallers=%d\n",[[settings objectForKey:MBX_FW_KEY_JUNKCALLERS_ON] boolValue]?1:0];
 [text appendFormat:@"junkreported=%d\n",[[settings objectForKey:MBX_FW_KEY_JUNKREPORTED_ON] boolValue]?1:0];
 [text appendFormat:@"junkcallersaction=%@\n",MBXFWNormalizeAction([settings objectForKey:MBX_FW_KEY_JUNKCALLERS_ACTION])];
 for(NSDictionary *r in [settings objectForKey:MBX_FW_KEY_RANGES])
  if([r isKindOfClass:NSDictionary.class])[text appendFormat:@"range\t%@\t%@\n",[r objectForKey:@"prefix"],MBXFWNormalizeAction([r objectForKey:@"a"])];
 for(NSDictionary *e in MBXPCEffective(MBXPCStoreLog(file),nil)){
  NSString *k=[e objectForKey:@"k"];
  if([k isKindOfClass:NSString.class]&&k.length)[text appendFormat:@"entry\t%@\t%@\n",k,MBXFWNormalizeAction([e objectForKey:@"a"])];
 }
 return text;
}
// The call service side: settings dict + list of records, from whichever copy of the published text it could read (live domain, then mailbox).
static inline NSDictionary *MBXFWParsePublished(NSString *text,NSArray **entriesOut){
 NSMutableDictionary *settings=[MBXFWSettingsDefaults() mutableCopy];
 [settings setObject:[NSMutableArray array] forKey:MBX_FW_KEY_RANGES];   // defaults hands back an immutable array; replace it before appending ranges into it
 NSMutableArray *entries=[NSMutableArray array];
 for(NSString *line in [text componentsSeparatedByString:@"\n"]){
  if(!line.length)continue;
  if([line hasPrefix:@"sw="])[settings setObject:[NSNumber numberWithBool:[[line substringFromIndex:3] isEqual:@"1"]] forKey:MBX_FW_KEY_SWITCH];
  else if([line hasPrefix:@"allow="])[settings setObject:[NSNumber numberWithBool:[[line substringFromIndex:6] isEqual:@"1"]] forKey:MBX_FW_KEY_ALLOWLIST];
  else if([line hasPrefix:@"default="])[settings setObject:[line substringFromIndex:8] forKey:MBX_FW_KEY_DEFAULT_ACTION];
  else if([line hasPrefix:@"unknown="])[settings setObject:[line substringFromIndex:8] forKey:MBX_FW_KEY_UNKNOWN_ACTION];
  else if([line hasPrefix:@"intl="])[settings setObject:[NSNumber numberWithBool:[[line substringFromIndex:5] isEqual:@"1"]] forKey:MBX_FW_KEY_INTL_BLOCK];
  else if([line hasPrefix:@"intlaction="])[settings setObject:[line substringFromIndex:11] forKey:MBX_FW_KEY_INTL_ACTION];
  else if([line hasPrefix:@"junkcallers="])[settings setObject:[NSNumber numberWithBool:[[line substringFromIndex:12] isEqual:@"1"]] forKey:MBX_FW_KEY_JUNKCALLERS_ON];
  else if([line hasPrefix:@"junkreported="])[settings setObject:[NSNumber numberWithBool:[[line substringFromIndex:13] isEqual:@"1"]] forKey:MBX_FW_KEY_JUNKREPORTED_ON];
  else if([line hasPrefix:@"junkcallersaction="])[settings setObject:[line substringFromIndex:18] forKey:MBX_FW_KEY_JUNKCALLERS_ACTION];
  else if([line hasPrefix:@"range\t"]){
   NSArray *parts=[line componentsSeparatedByString:@"\t"];
   if(parts.count>=3){NSDictionary *v=MBXFWValidRange([parts objectAtIndex:1],[parts objectAtIndex:2]);if(v)[(NSMutableArray *)[settings objectForKey:MBX_FW_KEY_RANGES] addObject:v];}
  }else if([line hasPrefix:@"entry\t"]){
   NSArray *parts=[line componentsSeparatedByString:@"\t"];
   if(parts.count>=3&&[[parts objectAtIndex:1] length])[entries addObject:MBXFWRecord([parts objectAtIndex:1],@"",[parts objectAtIndex:2],YES,0)];
  }
 }
 if(entriesOut)*entriesOut=entries;
 return settings;
}
