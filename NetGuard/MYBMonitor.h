#pragma once
#import <Foundation/Foundation.h>
// Per-app traffic monitor. Reads the system's own socket statistics (the same source the "nettop" tool uses) and keeps, per app, how many bytes went over
// Wi-Fi and over cellular, plus a list of recent connections. It runs inside Net Guard, on the queue it is given.
void MYBMonitorStart(dispatch_queue_t queue,void(^log)(NSString *line));
void MYBMonitorSave(void);
