// Desktop test of Shared/MBXFirewallRules.h, MBXFirewallStore.h and MBXFirewallWire.h (pure logic + file store; no UIKit, no hooks, no CFPreferences).
// Plain Foundation: no object literals, no subscripting, so this runs under the older GNUstep runtime the other desktop tests already use.
#import <Foundation/Foundation.h>
#import "../Shared/MBXFirewallStore.h"
#import "../Shared/MBXFirewallWire.h"

static int fails=0,checks=0;
#define CHECK(c,m) do{checks++;if(!(c)){fails++;printf("FAIL: %s (line %d)\n",m,__LINE__);}}while(0)

static NSString *TempFile(void){return [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"myb-fw-test-%d.plist",arc4random()]];}
static NSArray *Arr(id a,id b){return [NSArray arrayWithObjects:a,b,nil];}
static NSMutableDictionary *MutCopy(NSDictionary *d){return [d mutableCopy];}

int main(void){@autoreleasepool{
 // ---- range matching ----
 NSDictionary *v=MBXFWValidRange(@"+234",MBX_PC_ACTION_DECLINE);
 CHECK([[v objectForKey:@"prefix"] isEqualToString:@"+234"],"range prefix normalized with +");
 CHECK([[MBXFWValidRange(@"234",MBX_PC_ACTION_DECLINE) objectForKey:@"prefix"] isEqualToString:@"+234"],"range prefix gets + when missing");
 CHECK(MBXFWValidRange(@"",MBX_PC_ACTION_DECLINE)==nil,"empty prefix refused");
 CHECK(MBXFWValidRange(@"+",MBX_PC_ACTION_DECLINE)==nil,"bare + refused (too short to mean anything)");
 NSArray *ranges=Arr(MBXFWValidRange(@"+1",MBX_PC_ACTION_MUTE),MBXFWValidRange(@"+1900",MBX_PC_ACTION_HANGUP));
 CHECK([[MBXFWRangeMatch(ranges,@"+19005551234") objectForKey:@"a"] isEqualToString:@"hangup"],"longest prefix wins (+1900 over +1)");
 CHECK([[MBXFWRangeMatch(ranges,@"+14155550123") objectForKey:@"a"] isEqualToString:@"mute"],"shorter prefix still matches when the longer one does not");
 CHECK(MBXFWRangeMatch(ranges,@"+34612345678")==nil,"no match for an unrelated country code");
 CHECK(MBXFWRangeMatch(ranges,@"n:ES:612345678")==nil,"range rules only ever apply to keys with a country code");

 // ---- decision order: explicit entry always wins, Allow List Mode is absolute next, then unknown/range/international ----
 NSDictionary *base=MBXFWSettingsDefaults();
 #define ARGS1 YES,YES,NO,YES,NO,NO,NO   // switchOn,incoming,answeredOrConnected,ordinaryPhoneCall,emergency,alreadyHandled,otherCallActive
 CHECK(MBXFWDecide(base,nil,@"+34612345678",NO,ARGS1)==MBXFWNothing,"nothing configured: a plain call rings");
 NSDictionary *allowed=MBXFWRecord(@"+34612345678",@"",MBX_FW_ACTION_ALLOW,YES,0);
 NSMutableDictionary *s1=MutCopy(base);
 [s1 setObject:[NSNumber numberWithBool:YES] forKey:MBX_FW_KEY_ALLOWLIST];
 [s1 setObject:MBX_PC_ACTION_DECLINE forKey:MBX_FW_KEY_DEFAULT_ACTION];
 CHECK(MBXFWDecide(s1,allowed,@"+34612345678",NO,ARGS1)==MBXFWNothing,"Allow List Mode: the allowed number still rings");
 CHECK(MBXFWDecide(s1,nil,@"+34699999999",NO,ARGS1)==MBXFWDoDecline,"Allow List Mode: a number with no entry gets the default action");
 NSDictionary *blocked=MBXFWRecord(@"+34611111111",@"",MBX_PC_ACTION_HANGUP,YES,0);
 CHECK(MBXFWDecide(s1,blocked,@"+34611111111",NO,ARGS1)==MBXFWDoHangup,"an explicit block entry still applies even inside Allow List Mode");
 NSMutableDictionary *s2=MutCopy(base);
 [s2 setObject:MBX_PC_ACTION_DECLINE forKey:MBX_FW_KEY_UNKNOWN_ACTION];
 CHECK(MBXFWDecide(s2,nil,nil,YES,ARGS1)==MBXFWDoDecline,"no caller ID at all: the Unknown rule applies");
 CHECK(MBXFWDecide(s2,nil,@"+34612345678",NO,ARGS1)==MBXFWNothing,"Unknown rule never touches a call that does have a caller ID");
 NSMutableDictionary *s3=MutCopy(base);
 [s3 setObject:[NSArray arrayWithObject:MBXFWValidRange(@"+234",MBX_PC_ACTION_DECLINE)] forKey:MBX_FW_KEY_RANGES];
 CHECK(MBXFWDecide(s3,nil,@"+2348012345678",NO,ARGS1)==MBXFWDoDecline,"a range rule applies to a matching number with no entry");
 CHECK(MBXFWDecide(s3,nil,@"+15551234567",NO,ARGS1)==MBXFWNothing,"a range rule leaves every other number alone");
 NSMutableDictionary *s4=MutCopy(base);
 [s4 setObject:[NSNumber numberWithBool:YES] forKey:MBX_FW_KEY_INTL_BLOCK];
 [s4 setObject:MBX_PC_ACTION_MUTE forKey:MBX_FW_KEY_INTL_ACTION];
 CHECK(MBXFWDecide(s4,nil,@"+2348012345678",NO,ARGS1)==MBXFWDoMute,"International Block applies to a number with a foreign country code");
 CHECK(MBXFWDecide(s4,nil,@"n:ES:612345678",NO,ARGS1)==MBXFWNothing,"International Block never touches a national-only key (no settled country code)");
 NSMutableDictionary *s5=MutCopy(base);
 [s5 setObject:[NSArray arrayWithObject:MBXFWValidRange(@"+234",MBX_PC_ACTION_HANGUP)] forKey:MBX_FW_KEY_RANGES];
 [s5 setObject:[NSNumber numberWithBool:YES] forKey:MBX_FW_KEY_INTL_BLOCK];
 [s5 setObject:MBX_PC_ACTION_MUTE forKey:MBX_FW_KEY_INTL_ACTION];
 CHECK(MBXFWDecide(s5,nil,@"+2348012345678",NO,ARGS1)==MBXFWDoHangup,"a specific range rule outranks the broader International Block");
 // call-waiting / already-busy reasoning, same as Private Calls
 CHECK(MBXFWDecide(s1,blocked,@"+34611111111",NO,YES,YES,NO,YES,NO,NO,YES)==MBXFWDoDecline,"Hang up becomes Decline when another call is already active");
 NSDictionary *muted=MBXFWRecord(@"+34622222222",@"",MBX_PC_ACTION_MUTE,YES,0);
 CHECK(MBXFWDecide(base,muted,@"+34622222222",NO,YES,YES,NO,YES,NO,NO,YES)==MBXFWNothing,"Mute does nothing useful with another call active, so it is skipped");
 CHECK(MBXFWDecide(base,nil,@"+34612345678",NO,NO,YES,NO,YES,NO,NO,NO)==MBXFWNothing,"switch off: nothing happens regardless of every other rule");
 CHECK(MBXFWDecide(base,blocked,@"+34611111111",NO,YES,YES,YES,YES,NO,NO,NO)==MBXFWNothing,"a call already answered or connected is never touched");
 CHECK(MBXFWDecide(base,blocked,@"+34611111111",NO,YES,YES,NO,YES,YES,NO,NO)==MBXFWNothing,"an emergency call is never touched");

 // ---- store round-trip ----
 NSString *file=TempFile();
 CHECK(MBXFWStoreSet(file,@"+34612345678",@"Spam",MBX_PC_ACTION_DECLINE,YES,100),"store: add one number");
 CHECK([[MBXFWEntryForKey(file,@"+34612345678") objectForKey:@"a"] isEqualToString:@"decline"],"store: the entry reads back with the action it was given");
 CHECK(MBXFWStoreSet(file,@"+34612345678",@"Spam",MBX_PC_ACTION_MUTE,YES,101),"store: change the same number's action");
 CHECK([[MBXFWEntryForKey(file,@"+34612345678") objectForKey:@"a"] isEqualToString:@"mute"],"store: the newer write wins");
 CHECK(MBXFWStoreSet(file,@"+34612345678",@"Spam",MBX_PC_ACTION_MUTE,NO,102),"store: remove the number");
 CHECK(MBXFWEntryForKey(file,@"+34612345678")==nil,"store: a removed number is no longer an active entry");
 NSMutableDictionary *switchAndAllow=[NSMutableDictionary dictionary];
 [switchAndAllow setObject:[NSNumber numberWithBool:YES] forKey:MBX_FW_KEY_SWITCH];
 [switchAndAllow setObject:[NSNumber numberWithBool:YES] forKey:MBX_FW_KEY_ALLOWLIST];
 CHECK(MBXFWSettingsWrite(file,switchAndAllow),"settings: write switch + allow-list together");
 NSDictionary *read=MBXFWSettingsRead(file);
 CHECK([[read objectForKey:MBX_FW_KEY_SWITCH] boolValue],"settings: switch persisted");
 CHECK([[read objectForKey:MBX_FW_KEY_ALLOWLIST] boolValue],"settings: allow-list mode persisted alongside it");
 CHECK([[read objectForKey:MBX_FW_KEY_DEFAULT_ACTION] isEqualToString:MBX_PC_ACTION_DECLINE],"settings: an untouched key keeps its default");
 NSDictionary *goodRange=[NSDictionary dictionaryWithObjectsAndKeys:@"+234",@"prefix",MBX_PC_ACTION_DECLINE,@"a",nil];
 NSDictionary *secondGoodRange=[NSDictionary dictionaryWithObjectsAndKeys:@"1900",@"prefix",MBX_PC_ACTION_MUTE,@"a",nil];
 NSDictionary *badRange=[NSDictionary dictionaryWithObjectsAndKeys:@"bad",@"prefix",MBX_PC_ACTION_MUTE,@"a",nil];   // no digits at all: not a usable prefix
 CHECK(MBXFWRangesWrite(file,[NSArray arrayWithObjects:goodRange,secondGoodRange,badRange,nil]),"ranges: write accepts a mixed batch");
 NSArray *storedRanges=[MBXFWSettingsRead(file) objectForKey:MBX_FW_KEY_RANGES];
 CHECK(storedRanges.count==2,"ranges: the two valid prefixes are kept and the non-numeric one is dropped");
 [NSFileManager.defaultManager removeItemAtPath:file error:NULL];

 // ---- publish / parse round-trip (the live channel's own wire format) ----
 NSString *file2=TempFile();
 MBXFWStoreSet(file2,@"+34612345678",@"",MBX_PC_ACTION_DECLINE,YES,0);
 NSMutableDictionary *settingsToWrite=[NSMutableDictionary dictionary];
 [settingsToWrite setObject:[NSNumber numberWithBool:YES] forKey:MBX_FW_KEY_SWITCH];
 [settingsToWrite setObject:[NSNumber numberWithBool:YES] forKey:MBX_FW_KEY_INTL_BLOCK];
 [settingsToWrite setObject:MBX_PC_ACTION_MUTE forKey:MBX_FW_KEY_INTL_ACTION];
 MBXFWSettingsWrite(file2,settingsToWrite);
 MBXFWRangesWrite(file2,[NSArray arrayWithObject:[NSDictionary dictionaryWithObjectsAndKeys:@"+234",@"prefix",MBX_PC_ACTION_HANGUP,@"a",nil]]);
 NSString *text=MBXFWPublishedText(file2);
 NSArray *parsedEntries=nil;
 NSDictionary *parsedSettings=MBXFWParsePublished(text,&parsedEntries);
 CHECK([[parsedSettings objectForKey:MBX_FW_KEY_SWITCH] boolValue],"publish/parse: switch survives the round trip");
 CHECK([[parsedSettings objectForKey:MBX_FW_KEY_INTL_BLOCK] boolValue],"publish/parse: international block survives the round trip");
 CHECK([[parsedSettings objectForKey:MBX_FW_KEY_INTL_ACTION] isEqualToString:@"mute"],"publish/parse: international action survives the round trip");
 NSArray *parsedRanges=[parsedSettings objectForKey:MBX_FW_KEY_RANGES];
 CHECK(parsedRanges.count==1,"publish/parse: the range rule survives the round trip");
 CHECK([[(NSDictionary *)[parsedRanges objectAtIndex:0] objectForKey:@"prefix"] isEqualToString:@"+234"],"publish/parse: the range prefix is unchanged");
 CHECK(parsedEntries.count==1&&[[(NSDictionary *)[parsedEntries objectAtIndex:0] objectForKey:@"k"] isEqualToString:@"+34612345678"],"publish/parse: the listed number survives the round trip");
 [NSFileManager.defaultManager removeItemAtPath:file2 error:NULL];

 printf("%d checks, %d failed\n",checks,fails);
 return fails?1:0;
}}
