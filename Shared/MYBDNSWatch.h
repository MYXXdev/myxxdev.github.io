#pragma once
// DNS watch: the system's name-lookup service (mDNSResponder) is loaded with a small companion that notes, for each lookup, which app asked for which name.
// It only looks. Every lookup goes on exactly as before. The notes go to a plain log file in the shared temporary folder, because the lookup service is
// not allowed to talk to MYbloXX any other way. Net Guard reads the log every ten seconds, adds the names to Activity as allowed, and empties it.
// Files (all in /private/var/tmp):
//   mybloxx-dns.log      one line per lookup: time <tab> pid <tab> name <tab> program path
//   mybloxx-dns.off      exists = the person turned this off; the companion stops writing at once
//   mybloxx-dns.hello    written when the companion loads: proves it is running inside the lookup service and can write files
//   mybloxx-dns.shapes   the first few message layouts the companion did not recognise (key names only), for diagnosis on a different iOS
//   mybloxx-dns.starts   start times; more than three starts in a minute makes the companion stay out of the way
#import <Foundation/Foundation.h>
#import "MYBWebsiteRules.h"
#import <sys/stat.h>
#import <errno.h>
#import <fcntl.h>
#import <unistd.h>
#define MYB_DNS_LOG "/private/var/tmp/mybloxx-dns.log"
#define MYB_DNS_OFF "/private/var/tmp/mybloxx-dns.off"
#define MYB_DNS_HELLO "/private/var/tmp/mybloxx-dns.hello"
#define MYB_DNS_SHAPES "/private/var/tmp/mybloxx-dns.shapes"
#define MYB_DNS_STARTS "/private/var/tmp/mybloxx-dns.starts"
static inline BOOL MYBDNSWatchOn(void){struct stat st;return stat(MYB_DNS_OFF,&st)!=0;}
static inline BOOL MYBDNSWatchSet(BOOL on){
 if(on){if(unlink(MYB_DNS_OFF)==0||errno==ENOENT)return YES;return NO;}
 int fd=open(MYB_DNS_OFF,O_WRONLY|O_CREAT,0666);if(fd<0)return NO;fchmod(fd,0666);close(fd);return YES;
}
static inline NSString *MYBDNSStatusFile(void){return MYBRuleFile(@"var/mobile/Library/MYbloXXOne/NetGuard.dns.plist");}
// The sentence shown under the Record Allowed Lookups switch.
static inline NSString *MYBDNSWatchLine(void){
 NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:MYBDNSStatusFile()];NSString *state=[d isKindOfClass:NSDictionary.class]?d[@"State"]:nil;
 if(!MYBDNSWatchOn())return @"Off. Activity lists blocked sites only.";
 if([state isEqual:@"watching"])return [NSString stringWithFormat:@"On. %ld lookups noted since Net Guard started.",(long)[d[@"Lookups"] integerValue]];
 if([state isEqual:@"quiet"])return @"On. Waiting for the first lookup.";
 if([state isEqual:@"unknown-layout"])return @"On, but this iOS sends lookups in a layout the watch does not know yet. Send NetGuard.log to the developer.";
 if([state isEqual:@"no-hook"])return @"On, starting. Net Guard is restarting the lookup service. Check again in a minute.";
 return @"On. Starting.";
}
// True once the companion has been heard from, so allowed names are arriving on their own.
static inline BOOL MYBDNSWatchAlive(void){
 if(!MYBDNSWatchOn())return NO;NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:MYBDNSStatusFile()];NSString *state=[d isKindOfClass:NSDictionary.class]?d[@"State"]:nil;
 return [state isEqual:@"watching"]||[state isEqual:@"quiet"];
}
