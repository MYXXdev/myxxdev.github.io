#pragma once
// One-tap encrypted DNS. Settings writes a request file and posts a notification; Net Guard asks the system (the same service a DNS profile feeds) to use the
// server, and writes the answer to a status file. States: working, saved (stored, switch it on once in Settings), enabled, off, unsupported, error.
#import <Foundation/Foundation.h>
#import "MBXWebsiteRules.h"
#define MBX_DNS_SERVER_NOTIFY "one.myxxdev.mybloxx.dnsserver.apply"
static inline NSString *MBXDNSServerRequestFile(void){return MBXRuleFile(@"var/mobile/Library/MYbloXXOne/DNSServer.request.plist");}
static inline NSString *MBXDNSServerStatusFile(void){return MBXRuleFile(@"var/mobile/Library/MYbloXXOne/DNSServer.status.plist");}
