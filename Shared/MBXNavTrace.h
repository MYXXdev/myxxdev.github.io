#pragma once
#import <UIKit/UIKit.h>
// Navigation tracing is gone: nothing is recorded. The calls remain no-ops until the callers are cleaned up.
static inline void MBXTraceNav(NSString *event,UINavigationController *nav,UIViewController *controller){(void)event;(void)nav;(void)controller;}
