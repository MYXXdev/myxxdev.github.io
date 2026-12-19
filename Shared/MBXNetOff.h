#pragma once
// Disable Internet (per-app network, "Off"). iOS keeps cellular(Denied) for an app set to Off but forgets the Wi-Fi half on this kind of iPhone (it reports
// Wi-Fi allowed again), so the Off apps are kept here: one plain list of bundle identifiers. Net Guard (the background service) reads the list and asks
// iOS's own network policy to drop every connection made for those apps, on Wi-Fi and on cellular. The same file holds one more yes/no: Paused, which makes
// Net Guard remove every rule at once (the list itself is kept).
#import <Foundation/Foundation.h>
#import "MBXWebsiteRules.h"
#define MBX_NETOFF_NOTIFY "one.myxxdev.mybloxx.appnet.changed"
static inline NSString *MBXNetOffFile(void){return MBXRuleFile(@"var/mobile/Library/Preferences/one.myxxdev.mybloxx.appnet.plist");}
static inline NSDictionary *MBXNetOffDict(void){NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:MBXNetOffFile()];return [d isKindOfClass:NSDictionary.class]?d:@{};}
static inline NSArray<NSString *> *MBXNetOffRead(void){
 id list=MBXNetOffDict()[@"Off"];
 NSMutableArray *out=[NSMutableArray array];if([list isKindOfClass:NSArray.class])for(id b in list)if([b isKindOfClass:NSString.class]&&[b length]&&[b length]<200)[out addObject:b];
 return out;
}
static inline BOOL MBXNetPausedRead(void){id v=MBXNetOffDict()[@"Paused"];return [v isKindOfClass:NSNumber.class]&&[v boolValue];}
static inline BOOL MBXNetOffWrite(NSArray<NSString *> *list,BOOL paused){return [@{@"Off":list,@"Paused":@(paused)} writeToFile:MBXNetOffFile() atomically:YES];}
// Returns YES when the list changed (and was written).
static inline BOOL MBXNetOffSet(NSString *bundle,BOOL off){
 if(![bundle isKindOfClass:NSString.class]||!bundle.length)return NO;
 NSMutableArray *list=[MBXNetOffRead() mutableCopy];BOOL has=[list containsObject:bundle];
 if(off==has)return NO;
 if(off)[list addObject:bundle];else [list removeObject:bundle];
 [list sortUsingSelector:@selector(compare:)];
 return MBXNetOffWrite(list,MBXNetPausedRead());
}
// Returns YES when the value changed (and was written).
static inline BOOL MBXNetPausedSet(BOOL paused){
 if(MBXNetPausedRead()==paused)return NO;
 return MBXNetOffWrite(MBXNetOffRead(),paused);
}
