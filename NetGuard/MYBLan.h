#pragma once
#import <Foundation/Foundation.h>
// Finds the devices on the Wi-Fi network the iPhone is joined to: sends a tiny packet to every address of the local network, then reads the system's list
// of neighbours (the ARP table). Runs on request only, never in the background.
void MYBLanScan(void(^log)(NSString *line));
