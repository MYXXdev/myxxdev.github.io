#pragma once
#import <Foundation/Foundation.h>
// Reads the DNS watch log (Shared/MBXDNSWatch.h) and adds what apps looked up to Activity as allowed. Runs on Net Guard's queue.
void MBXDNSPoll(void(^log)(NSString *line));
// Asks the system for an encrypted DNS server (one tap, no profile). The request comes from Settings as a small file; the answer is written back as a file.
void MBXDNSServerApply(void(^log)(NSString *line));
