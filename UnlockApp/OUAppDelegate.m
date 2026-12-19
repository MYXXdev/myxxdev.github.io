#import "OUAppDelegate.h"
#import "OUSetup.h"
#import <LocalAuthentication/LocalAuthentication.h>
#import <notify.h>
#import <dlfcn.h>
#import "../Shared/MBXUnlockProof.h"
#import "../Shared/MBXBiometry.h"

static void OULog(NSString *stage, NSString *detail) {(void)stage;(void)detail;}

static NSString *OUReason(int kind) {
    return kind == MBXU_KIND_CALLS ? @"Unlock Private Recents" : kind == MBXU_KIND_MESSAGES ? @"Unlock Private Messages" : kind == MBXU_KIND_ALBUM ? @"Unlock Private Album" : @"Show Recently Deleted";
}

@interface OUController : UIViewController
@property (nonatomic, strong) UILabel *headline, *detail;
@property (nonatomic, strong) UIImageView *mark;
- (void)showHeadline:(NSString *)headline detail:(NSString *)detail;
@end

@implementation OUController
- (void)viewDidLoad {
    [super viewDidLoad];
    // The welcome tour and One. Vault look: deep navy ground with a soft violet glow, the app icon on top, and one rounded panel card in the middle.
    // Copied here because this app links no MYbloXX code.
    UIColor *violet = [UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1];
    self.view.backgroundColor = [UIColor colorWithRed:0.015 green:0.015 blue:0.04 alpha:1];
    CAGradientLayer *glow = [CAGradientLayer layer];
    glow.colors = @[(id)[UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:0.35].CGColor, (id)[UIColor clearColor].CGColor];
    glow.startPoint = CGPointMake(.5, 0); glow.endPoint = CGPointMake(.5, .6); glow.frame = self.view.bounds;
    glow.name = @"glow"; [self.view.layer addSublayer:glow];
    UIImageView *logo = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"AppIcon60x60"]];
    logo.layer.cornerRadius = 20; logo.clipsToBounds = YES; logo.layer.cornerCurve = kCACornerCurveContinuous; logo.translatesAutoresizingMaskIntoConstraints = NO; logo.isAccessibilityElement = NO;
    UILabel *brand = [UILabel new]; brand.textAlignment = NSTextAlignmentCenter;
    brand.attributedText = [[NSAttributedString alloc] initWithString:@"MYbloXX® One." attributes:@{NSKernAttributeName:@1.8, NSFontAttributeName:[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold], NSForegroundColorAttributeName:violet}];
    UIView *card = [UIView new];
    card.backgroundColor = [UIColor colorWithRed:0.07 green:0.07 blue:0.13 alpha:1]; card.layer.borderWidth = .8; card.layer.borderColor = [UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:.30].CGColor; card.layer.shadowColor = [UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1].CGColor; card.layer.shadowOpacity = .4; card.layer.shadowRadius = 30; card.layer.shadowOffset = CGSizeMake(0, 10); card.layer.cornerRadius = 26; card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 1; card.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.08].CGColor;
    card.layer.shadowColor = [UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1].CGColor; card.layer.shadowOpacity = 0.28; card.layer.shadowRadius = 30; card.layer.shadowOffset = CGSizeZero;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *disc = [UIView new]; disc.backgroundColor = [violet colorWithAlphaComponent:0.16]; disc.layer.cornerRadius = 36; disc.translatesAutoresizingMaskIntoConstraints = NO;
    self.mark = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:MBXBiometrySymbol() withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:34 weight:UIImageSymbolWeightRegular]]];
    self.mark.tintColor = violet; self.mark.contentMode = UIViewContentModeCenter; self.mark.translatesAutoresizingMaskIntoConstraints = NO; self.mark.isAccessibilityElement = NO;
    [disc addSubview:self.mark];
    self.headline = [UILabel new]; self.headline.font = [UIFont systemFontOfSize:24 weight:UIFontWeightBold]; self.headline.adjustsFontForContentSizeCategory = YES;
    self.headline.textColor = UIColor.whiteColor; self.headline.textAlignment = NSTextAlignmentCenter; self.headline.numberOfLines = 0;
    self.detail = [UILabel new]; self.detail.font = [UIFont systemFontOfSize:15]; self.detail.adjustsFontForContentSizeCategory = YES;
    self.detail.textColor = [UIColor colorWithRed:0.52 green:0.57 blue:0.66 alpha:1]; self.detail.textAlignment = NSTextAlignmentCenter; self.detail.numberOfLines = 0;
    UIStackView *inside = [[UIStackView alloc] initWithArrangedSubviews:@[disc, self.headline, self.detail]];
    inside.axis = UILayoutConstraintAxisVertical; inside.spacing = 12; inside.alignment = UIStackViewAlignmentCenter; inside.translatesAutoresizingMaskIntoConstraints = NO;
    [inside setCustomSpacing:18 afterView:disc];
    [card addSubview:inside];
    UIStackView *top = [[UIStackView alloc] initWithArrangedSubviews:@[logo, brand]]; top.axis = UILayoutConstraintAxisVertical; top.spacing = 8; top.alignment = UIStackViewAlignmentCenter; top.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:top]; [self.view addSubview:card];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [logo.widthAnchor constraintEqualToConstant:76], [logo.heightAnchor constraintEqualToConstant:76],
        [top.topAnchor constraintEqualToAnchor:safe.topAnchor constant:16], [top.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [card.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:20], [card.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:22], [card.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-22],
        [disc.widthAnchor constraintEqualToConstant:72], [disc.heightAnchor constraintEqualToConstant:72],
        [self.mark.centerXAnchor constraintEqualToAnchor:disc.centerXAnchor], [self.mark.centerYAnchor constraintEqualToAnchor:disc.centerYAnchor],
        [inside.topAnchor constraintEqualToAnchor:card.topAnchor constant:28], [inside.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-28],
        [inside.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:22], [inside.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-22]]];
    [self showHeadline:@"One. Unlock" detail:@"Waiting for a request from Phone, Messages or Photos."];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    for (CALayer *l in self.view.layer.sublayers) if ([l.name isEqual:@"glow"]) l.frame = self.view.bounds;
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

// The installer asked for the setup screens (see Helper/MBXSetupFlow.inc): they take over the window until the install finishes.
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
    NSString *where = request.kind == MBXU_KIND_CALLS ? @"Phone" : request.kind == MBXU_KIND_MESSAGES ? @"Messages" : @"Photos";
    if (code == MBXU_OK) [self.controller showHeadline:@"Unlocked" detail:[NSString stringWithFormat:@"Returning to %@.", where]];
    else if (code == MBXU_CANCELLED) [self.controller showHeadline:@"Still locked" detail:@"You cancelled."];
    else if (code == MBXU_UNAVAILABLE) [self.controller showHeadline:@"Still locked" detail:MBXBiometryWords(@"Face ID can't be used right now. Allow Device Passcode in MYbloXX® Settings to use your passcode.")];
    else [self.controller showHeadline:@"Still locked" detail:MBXBiometryWords(@"Face ID did not recognise you.")];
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
    if (![url.scheme isEqualToString:@MBXU_SCHEME]) return;
    int kind = url.host.length == 1 ? (int)[url.host characterAtIndex:0] : 0;
    mybu_request request;
    if (!mybu_parse(kind, url.query.UTF8String, &request)) {
        OULog(@"request", @"A1 refused: not a valid request (nothing was asked)");
        [self.controller showHeadline:@"Request not recognised" detail:@"Nothing was unlocked."];
        return;
    }
    if (!mybu_fresh((long long)time(NULL), request.expires)) {
        OULog(@"request", @"A2 refused: expired or not a fresh request");
        [self answer:&request code:MBXU_REFUSED];
        [self.controller showHeadline:@"Request expired" detail:@"Go back and try again."];
        return;
    }
    if (mybu_seen_contains(&_seen, request.r)) { OULog(@"request", @"A3 refused: this request was already answered"); return; }
    if (_busy) { OULog(@"request", @"A3 refused: another request is in progress"); [self answer:&request code:MBXU_REFUSED]; return; }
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
        OULog(@"auth", [NSString stringWithFormat:@"A3 Face ID did not complete (LAError %d, fallback %@) -> %s", la, request.fallback ? @"On" : @"Off", next == MBXU_STEP_PASSCODE ? "passcode" : mybu_code_name(next)]);
        if (next == MBXU_STEP_PASSCODE) { [strongSelf passcode:request]; return; }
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
            if (success) { OULog(@"auth", @"A3 Face ID succeeded"); [strongSelf finish:request code:MBXU_OK]; return; }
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
