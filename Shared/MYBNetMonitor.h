#pragma once
// Files shared by Net Guard (the background service) and the Network screens. Net Guard writes the per-app usage, the recent connections and the list of
// devices on the Wi-Fi network; the screens only read them. The list of blocked servers is the one thing the screens write.
#import <Foundation/Foundation.h>
#import <arpa/inet.h>
#import "MYBWebsiteRules.h"
#define MYB_SERVERS_NOTIFY "one.myxxdev.mybloxx.servers.changed"
#define MYB_LAN_SCAN_NOTIFY "one.myxxdev.mybloxx.lan.scan"
static inline NSString *MYBNetAppsFile(void){return MYBRuleFile(@"var/mobile/Library/MYbloXXOne/NetGuard.apps.plist");}
static inline NSString *MYBNetLanFile(void){return MYBRuleFile(@"var/mobile/Library/MYbloXXOne/NetGuard.lan.plist");}
static inline NSString *MYBServersFile(void){return MYBRuleFile(@"var/mobile/Library/Preferences/one.myxxdev.mybloxx.servers.plist");}
// Per-app usage file: {Fives:{"<5 minute number>":{"<process>":[wifiRx,wifiTx,cellRx,cellTx,otherRx,otherTx]}}, Hours:{same keyed by hour number},
//   Connections:[{P:process,H:address,Port:n,T:"TCP"|"UDP",I:"wifi"|"cell"|"other",First:time,Last:time,Rx:n,Tx:n,Open:bool}], Monitor:{State,Reason,Sources,Time}}.

// A server entry is an IPv4 or IPv6 address (optionally with /prefix) or a host name. Returns the cleaned text, or nil when it is not usable.
// kind: 4 or 6 for an address, 1 for a host name. prefix is filled for addresses.
static inline NSString *MYBServerClean(NSString *text,int *kind,int *prefix){
 if(![text isKindOfClass:NSString.class])return nil;
 NSString *t=[[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
 for(NSString *p in @[@"https://",@"http://"])if([t hasPrefix:p])t=[t substringFromIndex:p.length];
 NSRange slash=[t rangeOfString:@"/"];NSString *addr=t,*pre=nil;
 if(slash.location!=NSNotFound){addr=[t substringToIndex:slash.location];pre=[t substringFromIndex:slash.location+1];}
 if(!addr.length||addr.length>253)return nil;
 struct in_addr a4;struct in6_addr a6;
 if(inet_pton(AF_INET,addr.UTF8String,&a4)==1){
  int bits=32;if(pre.length){NSScanner *s=[NSScanner scannerWithString:pre];if(![s scanInt:&bits]||!s.atEnd||bits<8||bits>32)return nil;}
  if(kind)*kind=4;if(prefix)*prefix=bits;return bits==32?addr:[NSString stringWithFormat:@"%@/%d",addr,bits];
 }
 if(inet_pton(AF_INET6,addr.UTF8String,&a6)==1){
  int bits=128;if(pre.length){NSScanner *s=[NSScanner scannerWithString:pre];if(![s scanInt:&bits]||!s.atEnd||bits<16||bits>128)return nil;}
  if(kind)*kind=6;if(prefix)*prefix=bits;return bits==128?addr:[NSString stringWithFormat:@"%@/%d",addr,bits];
 }
 if(pre.length)return nil;
 NSCharacterSet *ok=[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz0123456789-._"];
 if([addr rangeOfCharacterFromSet:ok.invertedSet].location!=NSNotFound||![addr containsString:@"."]||[addr hasPrefix:@"."]||[addr hasSuffix:@"."])return nil;
 if([addr isEqual:@"localhost"])return nil;
 if(kind)*kind=1;if(prefix)*prefix=0;return addr;
}
static inline NSArray<NSString *> *MYBServersRead(void){
 NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:MYBServersFile()];id list=[d isKindOfClass:NSDictionary.class]?d[@"Servers"]:nil;
 NSMutableArray *out=[NSMutableArray array];
 if([list isKindOfClass:NSArray.class])for(id e in list){NSString *c=MYBServerClean(e,NULL,NULL);if(c&&![out containsObject:c]&&out.count<200)[out addObject:c];}
 return out;
}
static inline BOOL MYBServersWrite(NSArray<NSString *> *list){return [@{@"Servers":list} writeToFile:MYBServersFile() atomically:YES];}
