#import "PrivateUI.h"
#import <LocalAuthentication/LocalAuthentication.h>
#import <notify.h>
#import <objc/runtime.h>
#define MBX_SHEET_CLASS MBXSheet
#import "../../Shared/MBXShieldSheet.h"
#import "../../Shared/MBXBiometry.h"
#import "../../Shared/MBXConnectivity.h"
#import "../../Shared/MBXUnlockProof.h"
#import <time.h>

UIColor *MBXBackground(void) { return MBXShieldBackground(); }
UIColor *MBXPanel(void) { return MBXShieldPanel(); }
UIColor *MBXAccent(void) { return MBXShieldAccent(); }
UIColor *MBXMuted(void) { return MBXShieldMuted(); }
UIImage *MBXMarkImage(void) { return MBXShieldMarkImage(); }

void MBXStyleNavigation(UINavigationController *navigation) {
    navigation.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    navigation.view.backgroundColor = MBXShieldBackground();
    UINavigationBarAppearance *bar = [UINavigationBarAppearance new];
    [bar configureWithOpaqueBackground];
    bar.backgroundColor = MBXShieldBackground();
    bar.shadowColor = MBXShieldHairline();
    UIFont *base = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    bar.titleTextAttributes = @{NSForegroundColorAttributeName: UIColor.whiteColor,
        NSFontAttributeName: [UIFont systemFontOfSize:base.pointSize weight:UIFontWeightSemibold]};
    UIFont *large = [UIFont preferredFontForTextStyle:UIFontTextStyleLargeTitle];
    bar.largeTitleTextAttributes = @{NSForegroundColorAttributeName: UIColor.whiteColor,
        NSFontAttributeName: [UIFont systemFontOfSize:large.pointSize weight:UIFontWeightBold]};
    navigation.navigationBar.standardAppearance = bar;
    navigation.navigationBar.scrollEdgeAppearance = bar;
    navigation.navigationBar.compactAppearance = bar;
    navigation.navigationBar.tintColor = MBXShieldAccent();
    UIToolbarAppearance *tools = [UIToolbarAppearance new];
    [tools configureWithOpaqueBackground];
    tools.backgroundColor = MBXShieldPanel();
    navigation.toolbar.standardAppearance = tools;
    navigation.toolbar.scrollEdgeAppearance = tools;
    navigation.toolbar.tintColor = MBXShieldAccent();
}

// Sheets never stack: one at a time, the next waits for the one on screen to leave.
static NSMutableArray<void (^)(void)> *Pending;
static BOOL Showing;
static void Drain(void) {
    if (Showing || !Pending.count) return;
    void (^next)(void) = Pending.firstObject;
    [Pending removeObjectAtIndex:0];
    next();
}
static UIViewController *Top(UIViewController *host) {
    UIViewController *top = host;
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) top = top.presentedViewController;
    return top;
}
static void Enqueue(void (^present)(UIViewController *top, void (^done)(void)), UIViewController *host) {
    if (!Pending) Pending = [NSMutableArray array];
    __weak UIViewController *weakHost = host;
    [Pending addObject:^{
        UIViewController *strongHost = weakHost;
        if (!strongHost.view.window) { Drain(); return; } // the screen went away: nothing to show it on
        Showing = YES;
        present(Top(strongHost), ^{ Showing = NO; dispatch_async(dispatch_get_main_queue(), ^{ Drain(); }); });
    }];
    Drain();
}
static MBXShieldActionStyle StyleFor(NSString *name) {
    if ([name isEqual:@"primary"]) return MBXShieldActionPrimary;
    if ([name isEqual:@"destructive"]) return MBXShieldActionDestructive;
    if ([name isEqual:@"cancel"]) return MBXShieldActionCancel;
    return MBXShieldActionSecondary;
}
static void Present(UIViewController *host, MBXSheet *sheet, void (^done)(void)) {
    sheet.onGone = done;
    if (![MBXSheet present:sheet from:host completion:nil]) done();
}

void MBXShowMessage(UIViewController *host, NSString *title, NSString *message, BOOL ok) {
    Enqueue(^(UIViewController *top, void (^done)(void)) {
        MBXSheet *sheet = [MBXSheet new];
        sheet.heading = title; sheet.message = message;
        sheet.symbol = ok ? @"checkmark.shield.fill" : @"exclamationmark.shield.fill";
        sheet.tone = ok ? MBXShieldPositive() : MBXShieldWarning();
        sheet.actions = @[[MBXShieldAction title:@"OK" detail:nil style:MBXShieldActionPrimary handler:nil]];
        sheet.dismissOnBackdrop = YES;
        Present(top, sheet, done);
    }, host);
}

void MBXShowConfirmation(UIViewController *host, NSString *text, NSString *symbol) {
    Enqueue(^(UIViewController *top, void (^done)(void)) {
        MBXSheet *sheet = [MBXSheet new];
        sheet.heading = text;
        sheet.symbol = symbol ?: @"checkmark.shield.fill";
        sheet.tone = MBXShieldPositive();
        sheet.autoClose = 1.6;
        sheet.dismissOnBackdrop = YES; // a tap anywhere closes it sooner
        sheet.actions = @[];
        Present(top, sheet, done);
    }, host);
}

void MBXShowChoice(UIViewController *host, NSString *title, NSString *message, NSString *symbol, NSArray<NSDictionary *> *choices) {
    Enqueue(^(UIViewController *top, void (^done)(void)) {
        MBXSheet *sheet = [MBXSheet new];
        sheet.heading = title; sheet.message = message;
        sheet.symbol = symbol ?: @"questionmark.circle.fill";
        sheet.tone = MBXShieldAccent();
        NSMutableArray *actions = [NSMutableArray array];
        for (NSDictionary *choice in choices) {
            void (^handler)(void) = choice[@"handler"];
            [actions addObject:[MBXShieldAction title:choice[@"title"] detail:choice[@"detail"]
                style:StyleFor(choice[@"style"]) handler:handler]];
        }
        sheet.actions = actions;
        sheet.dismissOnBackdrop = YES;
        Present(top, sheet, done);
    }, host);
}

// Tips: dismissal is remembered in Photos' own defaults, so it survives upgrades and uninstalls of the tweak. "Replay Tips" in Settings raises
// a counter in the shared tips file; a higher counter than the one Photos last saw clears every remembered tip once.
static NSString *TipKey(NSString *key) { return [@"one.myxxdev.mybloxx.photos.tip." stringByAppendingString:key]; }
static void SyncReplay(void) {
    NSDictionary *tips = [NSDictionary dictionaryWithContentsOfFile:MBXRuleFile(@"var/mobile/Library/Preferences/one.myxxdev.mybloxx.tips.plist")];
    NSInteger wanted = [tips[@"ReplayCount"] integerValue];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSInteger seen = [defaults integerForKey:@"one.myxxdev.mybloxx.photos.tip.replay"];
    if (wanted <= seen) return;
    for (NSString *name in @[@"deleted", @"album", @"photos", @"messages", @"calls"]) [defaults removeObjectForKey:TipKey(name)];
    [defaults setInteger:wanted forKey:@"one.myxxdev.mybloxx.photos.tip.replay"];
}
static UIViewController *TipRootForWindow(UIWindow *window) {
    UIViewController *root = window.rootViewController;
    if (!window.isKeyWindow || window.windowLevel != UIWindowLevelNormal || window.hidden ||
        !root.viewIfLoaded.window || root.presentedViewController || root.transitionCoordinator) return nil;
    return root;
}

static UIViewController *TipPresenter(void) {
    UIApplication *app = UIApplication.sharedApplication;
    for (UIScene *scene in app.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class] || scene.activationState != UISceneActivationStateForegroundActive) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            UIViewController *root = TipRootForWindow(window);
            if (root) return root;
        }
    }
    if (!app.connectedScenes.count && [app.delegate respondsToSelector:@selector(window)])
        return TipRootForWindow(app.delegate.window);
    return nil;
}

void MBXInstallFirstUseTip(NSString *key, NSString *heading, NSString *message, NSString *symbol,
                            NSArray<NSArray<NSString *> *> *(^enabledFacts)(void)) {
    // One scheduler per app. Keep the tip pending while the foreground scene or presenter is settling.
    static NSUInteger generation;
    static void (^attempt)(NSUInteger, NSUInteger);
    attempt = ^(NSUInteger expected, NSUInteger remaining) {
        if (expected != generation || UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) return;
        SyncReplay();
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        if ([defaults boolForKey:TipKey(key)]) return;
        NSArray *facts = enabledFacts();
        UIViewController *host = UIApplication.sharedApplication.applicationState == UIApplicationStateActive ? TipPresenter() : nil;
        if (host && facts.count && !Showing && !Pending.count) {
            MBXSheet *sheet = [MBXSheet new];
            sheet.heading = heading; sheet.message = message; sheet.facts = facts;
            sheet.symbol = symbol; sheet.tone = MBXShieldAccent(); sheet.dismissOnBackdrop = NO;
            sheet.actions = @[[MBXShieldAction title:@"Got It" detail:nil style:MBXShieldActionPrimary handler:^{
                [defaults setBool:YES forKey:TipKey(key)];
            }]];
            Showing = YES;
            sheet.onGone = ^{ Showing = NO; Drain(); };
            if ([MBXSheet present:sheet from:host completion:nil]) return;
            Showing = NO;
            Drain();
        }
        if (!remaining) return;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
            attempt(expected, remaining - 1);
        });
    };
    void (^schedule)(void) = ^{
        NSUInteger expected = ++generation;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
            attempt(expected, 90);
        });
    };
    for (NSNotificationName name in @[UIApplicationDidBecomeActiveNotification, UISceneDidActivateNotification, UIWindowDidBecomeKeyNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(__unused NSNotification *note) { schedule(); }];
    }
    // Start after the host app has returned from its injection-time initialization.
    dispatch_async(dispatch_get_main_queue(), schedule);
}

// LocalAuthentication only offers Face ID to a process whose own Info.plist declares NSFaceIDUsageDescription; MobileSMS, mobileslideshow and
// mobilephone/InCallService are Apple's own bundles and declare no such thing, so without this LAContext silently treats Face ID as unavailable and
// goes straight to the passcode sheet every time, in every one of these three hosts -- not a permissions problem the person can fix, and not a sign
// Face ID is off: the host app simply never says it wants to use it. Supplying the one string iOS asks for, only for the key that is missing and only
// read back from this process's own main bundle, is what actually turns Face ID on here; it changes nothing about what the system Face ID prompt itself
// shows or how it is authorized.
static void MBXEnsureFaceIDDescription(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *reason = @"Confirm it's you to open this.";
        Method objectForKey = class_getInstanceMethod(NSBundle.class, @selector(objectForInfoDictionaryKey:));
        if (objectForKey) {
            IMP orig = method_getImplementation(objectForKey);
            IMP replacement = imp_implementationWithBlock(^id(NSBundle *self_, NSString *key) {
                id value = ((id (*)(id, SEL, id))orig)(self_, @selector(objectForInfoDictionaryKey:), key);
                if (!value && self_ == NSBundle.mainBundle && [key isEqualToString:@"NSFaceIDUsageDescription"]) return reason;
                return value;
            });
            method_setImplementation(objectForKey, replacement);
        }
        Method infoDict = class_getInstanceMethod(NSBundle.class, @selector(infoDictionary));
        if (infoDict) {
            IMP orig = method_getImplementation(infoDict);
            IMP replacement = imp_implementationWithBlock(^NSDictionary *(NSBundle *self_) {
                NSDictionary *value = ((NSDictionary * (*)(id, SEL))orig)(self_, @selector(infoDictionary));
                if (self_ == NSBundle.mainBundle && !value[@"NSFaceIDUsageDescription"]) {
                    NSMutableDictionary *merged = [NSMutableDictionary dictionaryWithDictionary:value ?: @{}];
                    merged[@"NSFaceIDUsageDescription"] = reason;
                    return merged;
                }
                return value;
            });
            method_setImplementation(infoDict, replacement);
        }
    });
}

void MBXPrepareFaceID(void) { MBXEnsureFaceIDDescription(); }

void MBXAuthenticate(UIViewController *host, NSString *reason, void (^proceed)(void)) {
    MBXEnsureFaceIDDescription();
    LAContext *context = [LAContext new];
    NSError *error = nil;
    if (![context canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:&error]) {
        MBXShowMessage(host, @"Device lock needed", MBXBiometryWords(@"This is set to ask for Face ID or your passcode, but this phone can't check either. Set a passcode, or turn the lock off in MYbloXX® One. Settings."), NO);
        return;
    }
    [context evaluatePolicy:LAPolicyDeviceOwnerAuthentication localizedReason:reason reply:^(BOOL success, NSError *failure) {
        (void)failure;
        dispatch_async(dispatch_get_main_queue(), ^{ if (success && proceed) proceed(); });
    }];
}

// ---- Face ID through One. Unlock ------------------------------------------------------------------------------------------------------------------
static BOOL MBXUnlockBusy;

void MBXAuthenticateViaUnlock(UIViewController *host, int kind, BOOL passcodeAllowed, void (^proceed)(void)) {
    if (!mybu_kind_valid(kind)) return;
    NSString *where = kind == MBXU_KIND_CALLS ? @"Private Recents" : kind == MBXU_KIND_MESSAGES ? @"Private Messages" : kind == MBXU_KIND_ALBUM ? @"Private Album" : @"Recently Deleted";
    if (MBXUnlockBusy) return;
    mybu_request rq; memset(&rq, 0, sizeof(rq)); arc4random_buf(rq.r, sizeof(rq.r));   // a struct, so the blocks below capture a copy
    char name[64]; mybu_name(rq.r, name);
    int token = 0;
    uint32_t status = notify_register_check(name, &token);
    if (status != NOTIFY_STATUS_OK) {
        if (passcodeAllowed) { MBXAuthenticate(host, [NSString stringWithFormat:@"Open %@", where], proceed); return; }
        MBXShowMessage(host, MBXBiometryWords(@"Face ID unavailable"), MBXBiometryWords(@"Face ID couldn't start, so this stays locked. "), NO);
        return;
    }
    notify_set_state(token, 0);
    long long expires = (long long)time(NULL) + MBXU_LIFETIME_SECONDS;
    const char *bundle = kind == MBXU_KIND_CALLS ? "com.apple.mobilephone" : kind == MBXU_KIND_MESSAGES ? "com.apple.MobileSMS" : "com.apple.mobileslideshow";
    char url[200]; mybu_format_url(rq.r, kind, expires, passcodeAllowed, bundle, url, sizeof(url));
    MBXUnlockBusy = YES;
    __block BOOL finished = NO;
    __block dispatch_source_t timer = NULL;
    void (^done)(void) = ^{ finished = YES; MBXUnlockBusy = NO; if (timer) { dispatch_source_cancel(timer); timer = NULL; } notify_set_state(token, 0); notify_cancel(token); };
    void (^startWaiting)(void) = ^{
        timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 0), (uint64_t)(0.2 * NSEC_PER_SEC), (uint64_t)(0.05 * NSEC_PER_SEC));
        dispatch_source_set_event_handler(timer, ^{
            if (finished) return;
            uint64_t state = 0;
            if (notify_get_state(token, &state) == NOTIFY_STATUS_OK && state != 0) {
                int code = mybu_verify(rq.r, kind, state);
                if (code == 0) { /* an answer that is not for this request: ignored */ }
                else {
                    done();
                    if (code == MBXU_OK) { if (proceed) proceed(); }
                    else if (code == MBXU_CANCELLED) { /* stays locked, nothing to say */ }
                    else if (code == MBXU_UNAVAILABLE) MBXShowMessage(host, MBXBiometryWords(@"Face ID unavailable"), MBXBiometryWords(@"Face ID can't be used right now, so this stays locked. Turn on Allow Device Passcode for this in MYbloXX® One. Settings to use your passcode instead."), NO);
                    else if (code == MBXU_REFUSED) MBXShowMessage(host, @"Try again", @"That request expired. Start it again to get a new one.", NO);
                    else MBXShowMessage(host, @"Not unlocked", MBXBiometryWords(@"Face ID didn't recognize you, so this stays locked."), NO);
                    return;
                }
            }
            if ((long long)time(NULL) >= expires + 2) {
                done();
                MBXShowMessage(host, MBXBiometryWords(@"Face ID didn't answer"), @"One. Unlock didn't respond in time, so this stays locked. Try again.", NO);
            }
        });
        dispatch_resume(timer);
    };
    NSURL *target = [NSURL URLWithString:[NSString stringWithUTF8String:url]];
    UIApplication *application = UIApplication.sharedApplication;
    [application openURL:target options:@{} completionHandler:^(BOOL opened) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (finished) return;
            if (opened) return;
            done();
            if (mybu_host_fallback_allowed(0, passcodeAllowed)) { MBXAuthenticate(host, [NSString stringWithFormat:@"Open %@", where], proceed); return; }
            MBXShowMessage(host, MBXBiometryWords(@"Face ID unavailable"), @"One. Unlock couldn't be opened, so this stays locked. Reinstall MYbloXX® One. if this keeps happening. ", NO);
        });
    }];
    startWaiting();
}
