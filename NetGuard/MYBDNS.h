#pragma once
#import <Foundation/Foundation.h>
// Reads the DNS watch log (Shared/MYBDNSWatch.h) and adds what apps looked up to Activity as allowed. Runs on Net Guard's queue.
void MYBDNSPoll(void(^log)(NSString *line));
// Asks the system for an encrypted DNS server (one tap, no profile). The request comes from Settings as a small file; the answer is written back as a file.
void MYBDNSServerApply(void(^log)(NSString *line));
