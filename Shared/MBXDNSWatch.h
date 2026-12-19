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
#import "MBXWebsiteRules.h"
#import <sys/stat.h>
#import <errno.h>
#import <fcntl.h>
#import <unistd.h>
#define MBX_DNS_LOG "/private/var/tmp/mybloxx-dns.log"
#define MBX_DNS_OFF "/private/var/tmp/mybloxx-dns.off"
#define MBX_DNS_HELLO "/private/var/tmp/mybloxx-dns.hello"
#define MBX_DNS_SHAPES "/private/var/tmp/mybloxx-dns.shapes"
#define MBX_DNS_STARTS "/private/var/tmp/mybloxx-dns.starts"
// Always on: every lookup is noted so the activity lists show allowed sites too. It only looks; blocking is unchanged.
static inline BOOL MBXDNSWatchOn(void){return YES;}
static inline BOOL MBXDNSWatchSet(BOOL on){
 if(on){if(unlink(MBX_DNS_OFF)==0||errno==ENOENT)return YES;return NO;}
 int fd=open(MBX_DNS_OFF,O_WRONLY|O_CREAT,0666);if(fd<0)return NO;fchmod(fd,0666);close(fd);return YES;
}
static inline NSString *MBXDNSStatusFile(void){return MBXRuleFile(@"var/mobile/Library/MYbloXXOne/NetGuard.dns.plist");}
// True once the companion has been heard from, so allowed names are arriving on their own.
static inline BOOL MBXDNSWatchAlive(void){
 if(!MBXDNSWatchOn())return NO;NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:MBXDNSStatusFile()];NSString *state=[d isKindOfClass:NSDictionary.class]?d[@"State"]:nil;
 return [state isEqual:@"watching"]||[state isEqual:@"quiet"];
}
