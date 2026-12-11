#import "OUAppDelegate.h"
#import "OUSetup.h"
#import <LocalAuthentication/LocalAuthentication.h>
#import <notify.h>
#import <dlfcn.h>
#import "../Shared/MYBUnlockProof.h"
#import "../Shared/MYBBiometry.h"

static void OULog(NSString *stage, NSString *detail) {
    NSString *line = [NSString stringWithFormat:@"%@ %@ %@\n", [NSDateFormatter localizedStringFromDate:NSDate.date dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterMediumStyle], stage, detail ?: @""];
    NSLog(@"One. Unlock: %@ %@", stage, detail ?: @"");
    NSString *folder = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    if (!folder) return;
    NSString *path = [folder stringByAppendingPathComponent:@"UnlockDiagnostics.txt"];
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!handle) { [line writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL]; return; }
    if (handle.seekToEndOfFile > 20000) { [handle truncateFileAtOffset:0]; }
    [handle writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
    [handle closeFile];
}

static NSString *OUReason(int kind) {
    return kind == MYBU_KIND_CALLS ? @"Unlock Private Recents" : kind == MYBU_KIND_MESSAGES ? @"Unlock Private Conversations" : kind == MYBU_KIND_ALBUM ? @"Unlock Private Album" : @"Show Recently Deleted";
}

@interface OUController : UIViewController
@property (nonatomic, strong) UILabel *headline, *detail;
@property (nonatomic, strong) UIImageView *mark;
- (void)showHeadline:(NSString *)headline detail:(NSString *)detail;
@end

@implementation OUController
- (void)viewDidLoad {
    [super viewDidLoad];
    // MYbloXX's own palette (Shared/MYBShieldTheme.h): deep navy ground, panel card, violet accent. Copied here because this app links no MYbloXX code.
    self.view.backgroundColor = [UIColor colorWithRed:0.035 green:0.043 blue:0.063 alpha:1];
    self.mark = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:MYBBiometrySymbol()]];
    self.mark.tintColor = [UIColor colorWithRed:0.71 green:0.62 blue:1 alpha:1];
    self.mark.contentMode = UIViewContentModeScaleAspectFit;
    self.headline = [UILabel new]; self.headline.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle3]; self.headline.adjustsFontForContentSizeCategory = YES;
    self.headline.textColor = UIColor.whiteColor; self.headline.textAlignment = NSTextAlignmentCenter; self.headline.numberOfLines = 0;
    self.detail = [UILabel new]; self.detail.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline]; self.detail.adjustsFontForContentSizeCategory = YES;
    self.detail.textColor = [UIColor colorWithRed:0.52 green:0.57 blue:0.66 alpha:1]; self.detail.textAlignment = NSTextAlignmentCenter; self.detail.numberOfLines = 0;
    UILabel *brand = [UILabel new]; brand.textAlignment = NSTextAlignmentCenter;
    brand.attributedText = [[NSAttributedString alloc] initWithString:@"MYbloXX® One." attributes:@{NSKernAttributeName:@1.6, NSFontAttributeName:[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold], NSForegroundColorAttributeName:[UIColor colorWithRed:0.71 green:0.62 blue:1 alpha:1]}];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[brand, self.mark, self.headline, self.detail]];
    stack.axis = UILayoutConstraintAxisVertical; stack.spacing = 14; stack.alignment = UIStackViewAlignmentCenter; stack.translatesAutoresizingMaskIntoConstraints = NO;
    self.mark.translatesAutoresizingMaskIntoConstraints = NO;
    [stack setCustomSpacing:22 afterView:brand];
    [self.view addSubview:stack];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.mark.widthAnchor constraintEqualToConstant:56], [self.mark.heightAnchor constraintEqualToConstant:56],
        [stack.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor], [stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:32],
        [stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-32]]];
    self.mark.isAccessibilityElement = NO;
    [self showHeadline:@"One. Unlock" detail:@"Waiting for a request from Phone, Messages or Photos."];
}
- (void)showHeadline:(NSString *)headline detail:(NSString *)detail {
    self.headline.text = headline; self.detail.text = detail;
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, [NSString stringWithFormat:@"%@. %@", headline, detail]);
}
@end

@interface OUAppDelegate ()
@property (nonatomic, strong) NSURL *pendingURL;
@property (nonatomic, strong) OUController *controller;
@property (nonatomic, strong) OUSetupController *setup;
@end

@implementation OUAppDelegate {
    BOOL _busy;
    mybu_seen _seen;
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    (void)application;
    memset(&_seen, 0, sizeof(_seen));
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.controller = [OUController new];
    self.window.rootViewController = self.controller;
    [self.window makeKeyAndVisible];
    [self showSetupIfWaiting];
    self.pendingURL = launchOptions[UIApplicationLaunchOptionsURLKey];
    if (self.pendingURL) OULog(@"launch", @"started by a request URL");
    return YES;
}

- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {
    (void)options;
    OULog(@"launch", @"request URL received");
    if (app.applicationState == UIApplicationStateActive) [self handle:url]; else self.pendingURL = url;
    return YES;
}

// The installer asked for the setup screens (see Helper/MYBSetupFlow.inc): they take over the window until the install finishes.
- (void)showSetupIfWaiting {
    if (self.setup) { [self.setup begin]; return; }
    if (!OUSetupIsWaiting()) return;
    self.setup = [OUSetupController new];
    self.setup.modalPresentationStyle = UIModalPresentationFullScreen;
    self.window.rootViewController = self.setup;
    [self.setup begin];
}

- (void)applicationDidBecomeActive:(UIApplication *)application {
    (void)application;
    [self showSetupIfWaiting];
    NSURL *url = self.pendingURL;
    self.pendingURL = nil;
    if (url) [self handle:url];
}

// Answer on the notify name derived from R. The host holds a registration for that name, so the state outlives this process.
- (void)answer:(const mybu_request *)request code:(int)code {
    char name[64]; mybu_name(request->r, name);
    int token = 0;
    uint32_t status = notify_register_check(name, &token);
    if (status != NOTIFY_STATUS_OK) { OULog(@"answer", [NSString stringWithFormat:@"A5 notify_register_check failed (%u)", status]); return; }
    status = notify_set_state(token, mybu_pack(request->r, request->kind, code));
    uint32_t posted = notify_post(name);
    OULog(@"answer", [NSString stringWithFormat:@"A4 %s kind=%c set_state=%u post=%u", mybu_code_name(code), request->kind, status, posted]);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ notify_cancel(token); });
}

- (void)finish:(mybu_request)request code:(int)code {
    [self answer:&request code:code];
    _busy = NO;
    NSString *where = request.kind == MYBU_KIND_CALLS ? @"Phone" : request.kind == MYBU_KIND_MESSAGES ? @"Messages" : @"Photos";
    if (code == MYBU_OK) [self.controller showHeadline:@"Unlocked" detail:[NSString stringWithFormat:@"Returning to %@.", where]];
    else if (code == MYBU_CANCELLED) [self.controller showHeadline:@"Still locked" detail:@"You cancelled."];
    else if (code == MYBU_UNAVAILABLE) [self.controller showHeadline:@"Still locked" detail:MYBBiometryWords(@"Face ID can't be used right now. Allow Device Passcode in MYbloXX Settings to use your passcode.")];
    else [self.controller showHeadline:@"Still locked" detail:MYBBiometryWords(@"Face ID did not recognise you.")];
    NSString *bundle = [NSString stringWithUTF8String:request.bundle];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self returnTo:bundle]; });
}

// Back to Phone or Messages. SpringBoardServices needs this app's launch entitlement; if iOS refuses, the person returns with the breadcrumb or a swipe.
- (void)returnTo:(NSString *)bundle {
    int result = -1;
    void *handle = dlopen("/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices", RTLD_LAZY);
    typedef int (*Launch)(CFStringRef, Boolean);
    Launch launch = handle ? (Launch)dlsym(handle, "SBSLaunchApplicationWithIdentifier") : NULL;
    if (launch) result = launch((__bridge CFStringRef)bundle, NO);
    if (result != 0) {
        Class workspace = NSClassFromString(@"LSApplicationWorkspace");
        id shared = [workspace respondsToSelector:@selector(defaultWorkspace)] ? [workspace performSelector:@selector(defaultWorkspace)] : nil;
        SEL open = NSSelectorFromString(@"openApplicationWithBundleID:");
        if (shared && [shared respondsToSelector:open]) {
            #pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
            id ok = [shared performSelector:open withObject:bundle];
#pragma clang diagnostic pop
            result = ok ? 0 : -2;
        }
    }
    OULog(@"return", [NSString stringWithFormat:@"R1 launch of the host %@", result == 0 ? @"worked" : [NSString stringWithFormat:@"was refused (%d); return by hand", result]]);
}

- (void)handle:(NSURL *)url {
    if (![url.scheme isEqualToString:@MYBU_SCHEME]) return;
    int kind = url.host.length == 1 ? (int)[url.host characterAtIndex:0] : 0;
    mybu_request request;
    if (!mybu_parse(kind, url.query.UTF8String, &request)) {
        OULog(@"request", @"A1 refused: not a valid request (nothing was asked)");
        [self.controller showHeadline:@"Request not recognised" detail:@"Nothing was unlocked."];
        return;
    }
    if (!mybu_fresh((long long)time(NULL), request.expires)) {
        OULog(@"request", @"A2 refused: expired or not a fresh request");
        [self answer:&request code:MYBU_REFUSED];
        [self.controller showHeadline:@"Request expired" detail:@"Go back and try again."];
        return;
    }
    if (mybu_seen_contains(&_seen, request.r)) { OULog(@"request", @"A3 refused: this request was already answered"); return; }
    if (_busy) { OULog(@"request", @"A3 refused: another request is in progress"); [self answer:&request code:MYBU_REFUSED]; return; }
    mybu_seen_add(&_seen, request.r);
    _busy = YES;
    [self authenticate:request];
}

- (void)authenticate:(mybu_request)request {
    NSString *reason = OUReason(request.kind);
    [self.controller showHeadline:@"Confirm it's you" detail:reason];
    LAContext *context = [LAContext new];
    context.localizedFallbackTitle = request.fallback ? @"Use Device Passcode" : @"";
    NSError *error = nil;
    __weak OUAppDelegate *weakSelf = self;
    void (^afterBiometrics)(NSError *) = ^(NSError *failure) {
        OUAppDelegate *strongSelf = weakSelf; if (!strongSelf) return;
        int la = [failure.domain isEqualToString:LAErrorDomain] ? (int)failure.code : -9999;
        int next = mybu_after_biometrics(la, request.fallback);
        OULog(@"auth", [NSString stringWithFormat:@"A3 Face ID did not complete (LAError %d, fallback %@) -> %s", la, request.fallback ? @"On" : @"Off", next == MYBU_STEP_PASSCODE ? "passcode" : mybu_code_name(next)]);
        if (next == MYBU_STEP_PASSCODE) { [strongSelf passcode:request]; return; }
        [strongSelf finish:request code:next];
    };
    if (![context canEvaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics error:&error]) {
        OULog(@"auth", @"A2 Face ID cannot be evaluated here");
        afterBiometrics(error);
        return;
    }
    [context evaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics localizedReason:reason reply:^(BOOL success, NSError *failure) {
        dispatch_async(dispatch_get_main_queue(), ^{
            OUAppDelegate *strongSelf = weakSelf; if (!strongSelf) return;
            if (success) { OULog(@"auth", @"A3 Face ID succeeded"); [strongSelf finish:request code:MYBU_OK]; return; }
            afterBiometrics(failure);
        });
    }];
}

- (void)passcode:(mybu_request)request {
    LAContext *context = [LAContext new];
    NSString *reason = OUReason(request.kind);
    __weak OUAppDelegate *weakSelf = self;
    [context evaluatePolicy:LAPolicyDeviceOwnerAuthentication localizedReason:reason reply:^(BOOL success, NSError *failure) {
        dispatch_async(dispatch_get_main_queue(), ^{
            OUAppDelegate *strongSelf = weakSelf; if (!strongSelf) return;
            int la = [failure.domain isEqualToString:LAErrorDomain] ? (int)failure.code : -9999;
            int code = mybu_after_passcode(success, la);
            OULog(@"auth", [NSString stringWithFormat:@"A3 device passcode step -> %s (LAError %d)", mybu_code_name(code), success ? 0 : la]);
            [strongSelf finish:request code:code];
        });
    }];
}
@end
