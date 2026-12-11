#import <UIKit/UIKit.h>
#import "PCStore.h"
#import "PCPhone.h"
#import "PCCall.h"
#import "PCShow.h"

// MYbloXX® One. Private Calls. Two small, separate parts in one component: Phone (Recents) and the incoming-call app (actions). Nothing here is loaded in any other
// process, and nothing touches CommCenter, carrier or SIM settings, call delivery, outgoing calls, emergency calls, FaceTime or other apps' calls.
// Everything stays OFF until the switch in MYbloXX® One. Settings is turned on, and on any iOS other than 16 both parts do nothing at all.
__attribute__((constructor)) static void PCInit(void) {
    @autoreleasepool {
        NSString *bundle = NSBundle.mainBundle.bundleIdentifier;
        if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion != 16) return;
        if ([bundle isEqualToString:@"com.apple.InCallService"]) { PCCallInstall(); PCShowInstall(); return; }
        if (![bundle isEqualToString:@"com.apple.mobilephone"]) return;
        PCPhoneInstall();
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { (void)n; PCPhoneCoverIfNeeded(); }];
        [center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { (void)n; PCPhoneLockAll(); PCPublishRecents(); }];
        [center addObserverForName:UIApplicationProtectedDataWillBecomeUnavailable object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { (void)n; PCPhoneCoverIfNeeded(); PCPhoneLockAll(); }];
        [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { (void)n; PCPhoneUncover(); PCReload(); dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ PCPublishRecents(); }); }];
    }
}
