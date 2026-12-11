#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#import <roothide.h>
#import "VaultUI.h"
#import "../../Shared/MYBConnectivity.h"
#import "../../Shared/MYBAppVault.h"

// MYbloXX® One. App Vault. Two places only: SpringBoard (Home Screen, App Library, launches, notifications, the five clock taps) and Settings (its app lists).
// Nothing about an app is ever changed: no files, no data, no sign-in. Everything below is a filter that answers "no" for an app that is in the vault, and every
// filter first checks that the iOS class and method exist with the shape expected, so a different iOS build skips that one filter instead of misbehaving.
// What attached (and what did not) is written to a small status file per process, so a missing piece can be named exactly.

#define MSG(ret, ...) ((ret (*)(id, SEL, ##__VA_ARGS__))objc_msgSend)

static NSMutableArray<NSString *> *Attached, *Missing;
static NSString *Process_, *Refresh_;
static int Blocked_, Dropped_;

static void WriteReport(void) {
    NSDictionary *report = @{@"process": Process_ ?: @"", @"ios": UIDevice.currentDevice.systemVersion, @"attached": Attached ?: @[], @"missing": Missing ?: @[],
        @"homeRefresh": Refresh_ ?: @"", @"launchesBlocked": @(Blocked_), @"notificationsDropped": @(Dropped_), @"vaulted": @(MYBVaultSet().count)};
    NSString *file = [[MYBVaultReportFile().stringByDeletingPathExtension stringByAppendingString:[Process_ isEqual:@"com.apple.springboard"] ? @"-springboard" : @"-settings"] stringByAppendingPathExtension:@"plist"];
    [NSFileManager.defaultManager createDirectoryAtPath:file.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
    [report writeToFile:file atomically:YES];
}

#pragma mark - Small helpers

// A property that returns an object and takes nothing; anything else is treated as not there.
static id Value(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if (!object || ![object respondsToSelector:selector]) return nil;
    NSMethodSignature *signature = [object methodSignatureForSelector:selector];
    if (!signature || signature.numberOfArguments != 2 || signature.methodReturnType[0] != '@') return nil;
    return MSG(id)(object, selector);
}
static BOOL BoolOf(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if (!object || ![object respondsToSelector:selector]) return NO;
    NSMethodSignature *signature = [object methodSignatureForSelector:selector];
    if (!signature || signature.numberOfArguments != 2 || (signature.methodReturnType[0] != 'B' && signature.methodReturnType[0] != 'c')) return NO;
    return MSG(BOOL)(object, selector);
}
// spec: the return type letter, then each argument's type letter (v@@QB = void, object, object, unsigned long long, BOOL).
static BOOL SigIs(Method method, const char *spec) {
    if (!method) return NO;
    char *ret = method_copyReturnType(method); BOOL ok = ret && ret[0] == spec[0]; free(ret);
    if (!ok || method_getNumberOfArguments(method) != strlen(spec) + 1) return NO;
    for (unsigned int i = 0; spec[i + 1]; i++) {
        char *arg = method_copyArgumentType(method, i + 2); BOOL same = arg && arg[0] == spec[i + 1]; free(arg);
        if (!same) return NO;
    }
    return YES;
}
// Replaces a method on exactly this class (never on a parent class that merely inherits it). Returns the old implementation, or NULL if the shape is not as expected.
static IMP Hook(NSString *className, NSString *selectorName, const char *spec, IMP replacement) {
    Class cls = NSClassFromString(className); SEL selector = NSSelectorFromString(selectorName);
    NSString *label = [NSString stringWithFormat:@"%@ %@", className, selectorName];
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    if (!method || !SigIs(method, spec)) { [Missing addObject:label]; return NULL; }
    IMP original = method_getImplementation(method);
    class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method));
    [Attached addObject:label];
    return original;
}

#pragma mark - One-time permission to open a vaulted app

static NSMutableDictionary<NSString *, NSDate *> *Allowed;
static BOOL Authorized(NSString *bundle) {
    @synchronized (Allowed) {
        NSDate *until = Allowed[bundle];
        if (!until) return NO;
        if ([until timeIntervalSinceNow] < 0) { [Allowed removeObjectForKey:bundle]; return NO; }
        return YES;
    }
}

#pragma mark - SpringBoard: Home Screen, App Library, Dock, folders

static BOOL (*oIsIconVisible)(id, SEL, id);
static BOOL rIsIconVisible(id self, SEL _cmd, id icon) {
    BOOL visible = oIsIconVisible(self, _cmd, icon);
    if (!visible) return NO;
    NSSet *vault = MYBVaultSet();
    if (!vault.count) return YES;
    for (NSString *name in @[@"applicationBundleID", @"leafIdentifier", @"bundleIdentifier"]) {
        id value = Value(icon, name);
        if ([value isKindOfClass:NSString.class] && [vault containsObject:value]) return NO;
    }
    return YES;
}
// The app's own "hidden" flag: also keeps it out of the App Library and its search.
static BOOL (*oHasHiddenTag)(id, SEL);
static BOOL rHasHiddenTag(id self, SEL _cmd) {
    if (oHasHiddenTag(self, _cmd)) return YES;
    NSSet *vault = MYBVaultSet();
    if (!vault.count) return NO;
    id value = Value(self, @"bundleIdentifier");
    return [value isKindOfClass:NSString.class] && [vault containsObject:value];
}

#pragma mark - SpringBoard: the only way in is the vault

static id RequestApps(id source, NSString *key) {
    id value = Value(source, key);
    return [value isKindOfClass:NSSet.class] || [value isKindOfClass:NSArray.class] ? value : nil;
}
static NSString *VaultedTarget(id request) {
    NSSet *vault = MYBVaultSet();
    if (!vault.count) return nil;
    id context = Value(request, @"applicationContext");
    for (id source in @[request ?: NSNull.null, context ?: NSNull.null]) {
        if (source == NSNull.null) continue;
        for (NSString *key in @[@"toApplicationSceneEntities", @"toEntities"]) {
            for (id entity in RequestApps(source, key) ?: @[]) {
                id app = Value(entity, @"application");
                id bundle = Value(app, @"bundleIdentifier") ?: Value(entity, @"bundleIdentifier");
                if ([bundle isKindOfClass:NSString.class] && MYBVaultMatches(vault, bundle)) return bundle;
            }
        }
    }
    return nil;
}
static BOOL (*oCanExecute)(id, SEL, id, BOOL);
static BOOL rCanExecute(id self, SEL _cmd, id request, BOOL forExecution) {
    NSString *bundle = VaultedTarget(request);
    if (bundle && !Authorized(bundle)) {
        Blocked_++;
        if ([request respondsToSelector:NSSelectorFromString(@"declineWithReason:")]) MSG(void, id)(request, NSSelectorFromString(@"declineWithReason:"), @"App Vault");
        return NO;
    }
    return oCanExecute(self, _cmd, request, forExecution);
}

void MYXXVaultOpenApp(NSString *bundle) {
    if (!bundle.length) return;
    @synchronized (Allowed) { Allowed[bundle] = [NSDate dateWithTimeIntervalSinceNow:12]; }
    Class workspaceClass = NSClassFromString(@"LSApplicationWorkspace");
    id workspace = [workspaceClass respondsToSelector:NSSelectorFromString(@"defaultWorkspace")] ? MSG(id)(workspaceClass, NSSelectorFromString(@"defaultWorkspace")) : nil;
    SEL open = NSSelectorFromString(@"openApplicationWithBundleID:");
    if ([workspace respondsToSelector:open]) MSG(BOOL, id)(workspace, open, bundle);
}

#pragma mark - SpringBoard: silence (sounds, banners, Lock Screen, Notification Center)

static void (*oPublish1)(id, SEL, id, id, unsigned long long, BOOL);
static void rPublish1(id self, SEL _cmd, id request, id section, unsigned long long destinations, BOOL lockScreen) {
    if ([section isKindOfClass:NSString.class] && MYBVaultMatches(MYBVaultSet(), section)) { Dropped_++; return; }
    oPublish1(self, _cmd, request, section, destinations, lockScreen);
}
static void (*oPublish2)(id, SEL, id, unsigned long long);
static void rPublish2(id self, SEL _cmd, id request, unsigned long long destinations) {
    id section = Value(request, @"sectionID");
    if ([section isKindOfClass:NSString.class] && MYBVaultMatches(MYBVaultSet(), section)) { Dropped_++; return; }
    oPublish2(self, _cmd, request, destinations);
}

#pragma mark - SpringBoard: close a vaulted app when it is left (keeps it out of the app switcher)

static NSString *Frontmost(void) {
    id springboard = UIApplication.sharedApplication;
    SEL selector = NSSelectorFromString(@"_accessibilityFrontMostApplication");
    if (![springboard respondsToSelector:selector]) return nil;
    id app = MSG(id)(springboard, selector);
    id bundle = Value(app, @"bundleIdentifier");
    return [bundle isKindOfClass:NSString.class] ? bundle : nil;
}
static id AppObject(NSString *bundle) {
    Class cls = NSClassFromString(@"SBApplicationController");
    id controller = [cls respondsToSelector:NSSelectorFromString(@"sharedInstanceIfExists")] ? MSG(id)(cls, NSSelectorFromString(@"sharedInstanceIfExists")) : nil;
    SEL lookup = NSSelectorFromString(@"applicationWithBundleIdentifier:");
    return [controller respondsToSelector:lookup] ? MSG(id, id)(controller, lookup, bundle) : nil;
}
static void Terminate(NSString *bundle) {
    Class cls = NSClassFromString(@"FBSSystemService");
    id service = [cls respondsToSelector:@selector(sharedService)] ? MSG(id)(cls, @selector(sharedService)) : nil;
    SEL kill = NSSelectorFromString(@"terminateApplication:forReason:andReport:withDescription:");
    if ([service respondsToSelector:kill]) MSG(void, id, int, BOOL, id)(service, kill, bundle, 1, NO, @"App Vault");
}
static void CloseLeftApps(void) {
    NSSet *vault = MYBVaultSet();
    if (!vault.count || !MYBVaultCloseOnLeaveIn(MYBVaultConfig())) return;
    NSString *front = Frontmost();
    for (NSString *bundle in vault) {
        if ([bundle isEqualToString:front] || Authorized(bundle)) continue;
        id app = AppObject(bundle);
        if (app && BoolOf(app, @"isRunning")) Terminate(bundle);
    }
}

#pragma mark - SpringBoard: put icons away / back without a respring where iOS allows it

static void RefreshHome(NSArray<NSString *> *added, NSArray<NSString *> *removed) {
    Class cls = NSClassFromString(@"SBIconController");
    id controller = [cls respondsToSelector:NSSelectorFromString(@"sharedInstance")] ? MSG(id)(cls, NSSelectorFromString(@"sharedInstance")) : nil;
    id manager = Value(controller, @"iconManager"), model = Value(manager, @"iconModel");
    SEL update = NSSelectorFromString(@"updateVisibleIconsToShowLeafIcons:hideLeafIcons:forceRelayout:");
    Method method = manager ? class_getInstanceMethod([manager class], update) : NULL;
    if (!model || !SigIs(method, "v@@B")) { Refresh_ = @"icon refresh not available on this iOS; the Home Screen changes after the next respring"; return; }
    NSMutableSet *hide = [NSMutableSet set], *show = [NSMutableSet set];
    for (NSArray *pair in @[@[added ?: @[], hide], @[removed ?: @[], show]]) {
        for (NSString *bundle in pair[0]) {
            id icon = nil;
            for (NSString *name in @[@"applicationIconForBundleIdentifier:", @"leafIconForIdentifier:"]) {
                SEL lookup = NSSelectorFromString(name);
                if ([model respondsToSelector:lookup]) { icon = MSG(id, id)(model, lookup, bundle); if (icon) break; }
            }
            if (icon) [pair[1] addObject:icon];
        }
    }
    @try { MSG(void, id, id, BOOL)(manager, update, show, hide, YES); Refresh_ = [NSString stringWithFormat:@"icons refreshed live (%lu hidden, %lu shown)", (unsigned long)hide.count, (unsigned long)show.count]; }
    @catch (NSException *exception) { Refresh_ = [@"icon refresh refused: " stringByAppendingString:exception.name ?: @"?"]; }
}

void MYXXVaultChanged(NSArray<NSString *> *added, NSArray<NSString *> *removed) {
    dispatch_async(dispatch_get_main_queue(), ^{
        for (NSString *bundle in added) { id app = AppObject(bundle); if (app && BoolOf(app, @"isRunning")) Terminate(bundle); }
        RefreshHome(added, removed);
        WriteReport();
    });
}

#pragma mark - SpringBoard: five quick taps on the clock

static void (*oSendEvent)(id, SEL, id);
static BOOL ClockTap(UITouch *touch) {
    if (touch.phase != UITouchPhaseEnded || touch.tapCount != 5) return NO;
    CGPoint point = [touch locationInView:nil];
    CGFloat width = UIScreen.mainScreen.bounds.size.width, top = touch.window ? touch.window.safeAreaInsets.top : 0;
    BOOL notch = top > 24;
    if (point.y > MAX(top, 24) + 4) return NO;
    return notch ? point.x < width * 0.42 : fabs(point.x - width / 2) < width * 0.2;
}
static CGFloat SwipeStart = -1;
static void rSendEvent(id self, SEL _cmd, id event) {
    oSendEvent(self, _cmd, event);
    if (![event isKindOfClass:UIEvent.class] || [(UIEvent *)event type] != UIEventTypeTouches) return;
    if (MYXXVaultIsOpen()) {   // a swipe up from the bottom edge closes the open vault
        CGFloat height = UIScreen.mainScreen.bounds.size.height;
        for (UITouch *touch in [(UIEvent *)event allTouches]) {
            CGFloat y = [touch locationInView:nil].y;
            if (touch.phase == UITouchPhaseBegan) SwipeStart = y > height - 60 ? y : -1;
            else if (touch.phase == UITouchPhaseEnded && SwipeStart >= 0 && SwipeStart - y > 90) { SwipeStart = -1; MYXXVaultCloseNow(YES); }
            else if (touch.phase == UITouchPhaseEnded || touch.phase == UITouchPhaseCancelled) SwipeStart = -1;
        }
        return;
    }
    for (UITouch *touch in [(UIEvent *)event allTouches]) {
        if (!ClockTap(touch)) continue;
        Class lock = NSClassFromString(@"SBLockScreenManager");
        id manager = [lock respondsToSelector:NSSelectorFromString(@"sharedInstance")] ? MSG(id)(lock, NSSelectorFromString(@"sharedInstance")) : nil;
        if (BoolOf(manager, @"isUILocked")) return;
        dispatch_async(dispatch_get_main_queue(), ^{ MYXXVaultPresent(); });
        return;
    }
}

#pragma mark - Settings: its app lists

static BOOL ProxyVaulted(id proxy, NSSet *vault) {
    id bundle = Value(proxy, @"applicationIdentifier") ?: Value(proxy, @"bundleIdentifier");
    return [bundle isKindOfClass:NSString.class] && MYBVaultMatches(vault, bundle);
}
static id FilterProxies(id list) {
    NSSet *vault = MYBVaultSet();
    if (!vault.count || ![list isKindOfClass:NSArray.class]) return list;
    NSMutableArray *kept = [NSMutableArray arrayWithCapacity:[list count]];
    for (id proxy in list) if (!ProxyVaulted(proxy, vault)) [kept addObject:proxy];
    return kept.count == [list count] ? list : kept;
}
static id (*oAllInstalled)(id, SEL);
static id rAllInstalled(id self, SEL _cmd) { return FilterProxies(oAllInstalled(self, _cmd)); }
static id (*oAllApplications)(id, SEL);
static id rAllApplications(id self, SEL _cmd) { return FilterProxies(oAllApplications(self, _cmd)); }
static id (*oOfType)(id, SEL, unsigned long long);
static id rOfType(id self, SEL _cmd, unsigned long long type) { return FilterProxies(oOfType(self, _cmd, type)); }

static BOOL SpecifierVaulted(id specifier, NSSet *vault) {
    id identifier = Value(specifier, @"identifier");
    if ([identifier isKindOfClass:NSString.class] && MYBVaultMatches(vault, identifier)) return YES;
    SEL property = NSSelectorFromString(@"propertyForKey:");
    if (![specifier respondsToSelector:property]) return NO;
    for (NSString *key in @[@"appIDForLaunching", @"bundleID", @"BUNDLE_ID", @"bundleIdentifier", @"appBundleID", @"appIdentifier", @"applicationIdentifier", @"sectionID", @"sectionInfo", @"BBSectionInfo"]) {
        id value = MSG(id, id)(specifier, property, key);
        if ([value isKindOfClass:NSString.class]) { if (MYBVaultMatches(vault, value)) return YES; continue; }
        for (NSString *inner in @[@"sectionID", @"bundleIdentifier", @"applicationIdentifier"]) {
            id nested = value ? Value(value, inner) : nil;
            if ([nested isKindOfClass:NSString.class] && MYBVaultMatches(vault, nested)) return YES;
        }
    }
    return NO;
}
static id FilterSpecifiers(id list) {
    NSSet *vault = MYBVaultSet();
    if (!vault.count || ![list isKindOfClass:NSArray.class]) return list;
    NSMutableArray *kept = [NSMutableArray arrayWithCapacity:[list count]];
    for (id specifier in list) if (!SpecifierVaulted(specifier, vault)) [kept addObject:specifier];
    if (kept.count == [list count]) return list;
    Dropped_ += (int)([list count] - kept.count);
    return [list isKindOfClass:NSMutableArray.class] ? kept : [kept copy];
}
static void (*oSetSpecifiers)(id, SEL, id);
static void rSetSpecifiers(id self, SEL _cmd, id list) { oSetSpecifiers(self, _cmd, FilterSpecifiers(list)); }
static void (*oAddSpecifiers)(id, SEL, id);
static void rAddSpecifiers(id self, SEL _cmd, id list) { oAddSpecifiers(self, _cmd, FilterSpecifiers(list)); }
static void (*oAddSpecifiersAnimated)(id, SEL, id, BOOL);
static void rAddSpecifiersAnimated(id self, SEL _cmd, id list, BOOL animated) { oAddSpecifiersAnimated(self, _cmd, FilterSpecifiers(list), animated); }

#pragma mark - Start

static void ConstructSpringBoard(void) {
    Allowed = [NSMutableDictionary dictionary];
    Class model = NSClassFromString(@"SBHIconModel") ?: NSClassFromString(@"SBIconModel");
    oIsIconVisible = (BOOL (*)(id, SEL, id))Hook(NSStringFromClass(model) ?: @"SBHIconModel", @"isIconVisible:", "B@", (IMP)rIsIconVisible);
    oHasHiddenTag = (BOOL (*)(id, SEL))Hook(@"SBApplicationInfo", @"hasHiddenTag", "B", (IMP)rHasHiddenTag);
    oCanExecute = (BOOL (*)(id, SEL, id, BOOL))Hook(@"SBMainWorkspace", @"_canExecuteTransitionRequest:forExecution:", "B@B", (IMP)rCanExecute);
    oPublish1 = (void (*)(id, SEL, id, id, unsigned long long, BOOL))Hook(@"BBServer", @"_publishBulletinRequest:forSectionID:forDestinations:alwaysToLockScreen:", "v@@QB", (IMP)rPublish1);
    oPublish2 = (void (*)(id, SEL, id, unsigned long long))Hook(@"BBServer", @"publishBulletinRequest:destinations:", "v@Q", (IMP)rPublish2);
    oSendEvent = (void (*)(id, SEL, id))Hook(@"SpringBoard", @"sendEvent:", "v@", (IMP)rSendEvent);

    // The phone locking closes the vault at once, so it is locked again the next time.
    static int lockToken;
    notify_register_dispatch("com.apple.springboard.lockstate", &lockToken, dispatch_get_main_queue(), ^(int token) {
        uint64_t state = 0; notify_get_state(token, &state);
        if (state) MYXXVaultCloseNow(NO);
    });
    // Leaving a vaulted app closes it, which keeps it out of the app switcher.
    static dispatch_source_t timer;
    timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), 2 * NSEC_PER_SEC, 500 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(timer, ^{ CloseLeftApps(); });
    dispatch_resume(timer);
}
static void ConstructSettings(void) {
    oAllInstalled = (id (*)(id, SEL))Hook(@"LSApplicationWorkspace", @"allInstalledApplications", "@", (IMP)rAllInstalled);
    oAllApplications = (id (*)(id, SEL))Hook(@"LSApplicationWorkspace", @"allApplications", "@", (IMP)rAllApplications);
    oOfType = (id (*)(id, SEL, unsigned long long))Hook(@"LSApplicationWorkspace", @"applicationsOfType:", "@Q", (IMP)rOfType);
    oSetSpecifiers = (void (*)(id, SEL, id))Hook(@"PSListController", @"setSpecifiers:", "v@", (IMP)rSetSpecifiers);
    oAddSpecifiers = (void (*)(id, SEL, id))Hook(@"PSListController", @"addSpecifiersFromArray:", "v@", (IMP)rAddSpecifiers);
    oAddSpecifiersAnimated = (void (*)(id, SEL, id, BOOL))Hook(@"PSListController", @"addSpecifiersFromArray:animated:", "v@B", (IMP)rAddSpecifiersAnimated);
}

__attribute__((constructor)) static void MYXXAppVaultInit(void) {
    NSString *bundle = NSBundle.mainBundle.bundleIdentifier;
    BOOL springboard = [bundle isEqualToString:@"com.apple.springboard"], settings = [bundle isEqualToString:@"com.apple.Preferences"];
    if (!springboard && !settings) return;   // hard scope: only these two
    Process_ = bundle; Attached = [NSMutableArray array]; Missing = [NSMutableArray array];
    if (springboard) ConstructSpringBoard(); else ConstructSettings();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ WriteReport(); });
}
