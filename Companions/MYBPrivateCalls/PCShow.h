#pragma once
// In the call app: run the same command the app runs when the Dynamic Island / call pill is tapped (recorded on iOS 16.5.1):
// -[ICSApplicationDelegate requestSpringBoardPresentationForCall:dialRequest:tappedPill:] with tappedPill YES.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#import "../../Shared/MYBShowCall.h"

static void PCShowTry(int tries) {
    BOOL done = NO;
    @try {
        Class cls = objc_getClass("TUCallCenter");
        id center = [cls respondsToSelector:NSSelectorFromString(@"sharedInstance")] ? [cls valueForKey:@"sharedInstance"] : nil;
        id delegate = UIApplication.sharedApplication.delegate;
        SEL show = NSSelectorFromString(@"requestSpringBoardPresentationForCall:dialRequest:tappedPill:");
        id active = nil;
        for (id call in (NSArray *)[center valueForKey:@"currentCalls"]) if ([[call valueForKey:@"status"] intValue] == 1) active = call;
        if (active && [delegate respondsToSelector:show]) {
            ((void (*)(id, SEL, id, id, BOOL))objc_msgSend)(delegate, show, active, nil, YES);
            notify_post(MYB_SHOWCALL_DONE);
            done = YES;
        }
    } @catch (NSException *e) { (void)e; }
    if (!done && tries < 200) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.03 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ PCShowTry(tries + 1); });
}
static void PCShowInstall(void) {
    // leftovers of the temporary recording builds
    CFPreferencesSetAppValue(CFSTR("MYBTrace"), NULL, CFSTR("com.apple.InCallService"));
    CFPreferencesSetAppValue(CFSTR("MYBMethods"), NULL, CFSTR("com.apple.InCallService"));
    static int token;
    notify_register_dispatch(MYB_SHOWCALL, &token, dispatch_get_main_queue(), ^(int t) { (void)t; PCShowTry(0); });
    uint64_t asked = 0; int check = 0;
    if (notify_register_check(MYB_SHOWCALL, &check) == NOTIFY_STATUS_OK) {
        notify_get_state(check, &asked); notify_cancel(check);
        if (asked && (uint64_t)NSDate.date.timeIntervalSince1970 - asked < 8) dispatch_async(dispatch_get_main_queue(), ^{ PCShowTry(0); });
    }
}
