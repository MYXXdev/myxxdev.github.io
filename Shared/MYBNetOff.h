#pragma once
// Disable Internet (per-app network, "Off"). iOS keeps cellular(Denied) for an app set to Off but forgets the Wi-Fi half on this kind of iPhone (it reports
// Wi-Fi allowed again), so the Off apps are kept here: one plain list of bundle identifiers. Net Guard (the background service) reads the list and asks
// iOS's own network policy to drop every connection made for those apps, on Wi-Fi and on cellular. The same file holds one more yes/no: Paused, which makes
// Net Guard remove every rule at once (the list itself is kept).
#import <Foundation/Foundation.h>
#import "MYBWebsiteRules.h"
#define MYB_NETOFF_NOTIFY "one.myxxdev.mybloxx.appnet.changed"
static inline NSString *MYBNetOffFile(void){return MYBRuleFile(@"var/mobile/Library/Preferences/one.myxxdev.mybloxx.appnet.plist");}
static inline NSDictionary *MYBNetOffDict(void){NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:MYBNetOffFile()];return [d isKindOfClass:NSDictionary.class]?d:@{};}
static inline NSArray<NSString *> *MYBNetOffRead(void){
 id list=MYBNetOffDict()[@"Off"];
 NSMutableArray *out=[NSMutableArray array];if([list isKindOfClass:NSArray.class])for(id b in list)if([b isKindOfClass:NSString.class]&&[b length]&&[b length]<200)[out addObject:b];
 return out;
}
static inline BOOL MYBNetPausedRead(void){id v=MYBNetOffDict()[@"Paused"];return [v isKindOfClass:NSNumber.class]&&[v boolValue];}
static inline BOOL MYBNetOffWrite(NSArray<NSString *> *list,BOOL paused){return [@{@"Off":list,@"Paused":@(paused)} writeToFile:MYBNetOffFile() atomically:YES];}
// Returns YES when the list changed (and was written).
static inline BOOL MYBNetOffSet(NSString *bundle,BOOL off){
 if(![bundle isKindOfClass:NSString.class]||!bundle.length)return NO;
 NSMutableArray *list=[MYBNetOffRead() mutableCopy];BOOL has=[list containsObject:bundle];
 if(off==has)return NO;
 if(off)[list addObject:bundle];else [list removeObject:bundle];
 [list sortUsingSelector:@selector(compare:)];
 return MYBNetOffWrite(list,MYBNetPausedRead());
}
// Returns YES when the value changed (and was written).
static inline BOOL MYBNetPausedSet(BOOL paused){
 if(MYBNetPausedRead()==paused)return NO;
 return MYBNetOffWrite(MYBNetOffRead(),paused);
}
