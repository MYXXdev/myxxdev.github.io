// Which biometric sensor this iPhone has, so the words and icons say "Touch ID" on a Touch ID phone and "Face ID" on a Face ID phone.
//
// Asked of the device itself (MobileGestalt), not of LocalAuthentication: Phone, Messages, Photos and Settings are Apple's own bundles, and asking
// LocalAuthentication from inside them is exactly what MYBUnlockProof.h warns against. Anything that is not clearly a Touch ID phone keeps the original
// "Face ID" wording and icon, so a Face ID phone, or an unanswered question, shows what it always showed.
#ifndef MYB_BIOMETRY_H
#define MYB_BIOMETRY_H
#import <Foundation/Foundation.h>
#import <dlfcn.h>

static inline BOOL MYBBiometryIsTouchID(void) {
    static BOOL touch;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *lib = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_LAZY);
        typedef BOOL (*BoolAnswer)(CFStringRef);
        BoolAnswer ask = lib ? (BoolAnswer)dlsym(lib, "MGGetBoolAnswer") : NULL;
        if (!ask) return;
        BOOL face = ask(CFSTR("DeviceSupportsFaceID"));
        BOOL finger = ask(CFSTR("touch-id")) || ask(CFSTR("DeviceSupportsTouchID"));
        touch = finger && !face;
    });
    return touch;
}
// "Face ID" or "Touch ID".
static inline NSString *MYBBiometryName(void) { return MYBBiometryIsTouchID() ? @"Touch ID" : @"Face ID"; }
// The SF Symbol for the sensor: "faceid" or "touchid".
static inline NSString *MYBBiometrySymbol(void) { return MYBBiometryIsTouchID() ? @"touchid" : @"faceid"; }
// Any wording written for Face ID, said for this phone's sensor.
static inline NSString *MYBBiometryWords(NSString *words) {
    return MYBBiometryIsTouchID() ? [words stringByReplacingOccurrencesOfString:@"Face ID" withString:@"Touch ID"] : words;
}
#endif
