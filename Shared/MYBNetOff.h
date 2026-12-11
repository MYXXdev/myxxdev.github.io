#pragma once
// Disable Internet (per-app network, "Off"). iOS keeps cellular(Denied) for an app set to Off but forgets the Wi-Fi half on this kind of iPhone (it reports
// Wi-Fi allowed again), so the Off apps are kept here: the list is the one truth that Settings (stock Cellular screen and the MYbloXX panel) shows,
// and the same list tells the small in-app library (MYBNetOff) which apps must not reach any network. Plain list of bundle identifiers.
#import <Foundation/Foundation.h>
#import "MYBWebsiteRules.h"
#define MYB_NETOFF_NOTIFY "one.myxxdev.mybloxx.appnet.changed"
static inline NSString *MYBNetOffFile(void){return MYBRuleFile(@"var/mobile/Library/Preferences/one.myxxdev.mybloxx.appnet.plist");}
static inline NSArray<NSString *> *MYBNetOffRead(void){
 NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:MYBNetOffFile()];id list=[d isKindOfClass:NSDictionary.class]?d[@"Off"]:nil;
 NSMutableArray *out=[NSMutableArray array];if([list isKindOfClass:NSArray.class])for(id b in list)if([b isKindOfClass:NSString.class]&&[b length]&&[b length]<200)[out addObject:b];
 return out;
}
// Returns YES when the list changed (and was written).
static inline BOOL MYBNetOffSet(NSString *bundle,BOOL off){
 if(![bundle isKindOfClass:NSString.class]||!bundle.length)return NO;
 NSMutableArray *list=[MYBNetOffRead() mutableCopy];BOOL has=[list containsObject:bundle];
 if(off==has)return NO;
 if(off)[list addObject:bundle];else [list removeObject:bundle];
 [list sortUsingSelector:@selector(compare:)];
 return [@{@"Off":list} writeToFile:MYBNetOffFile() atomically:YES];
}
