#import "VaultUI.h"
#import <LocalAuthentication/LocalAuthentication.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "../MYBPrivatePhotos/PrivateUI.h"
#import "../../Shared/MYBConnectivity.h"
#import "../../Shared/MYBAppVault.h"
#import "../../Shared/MYBAppLockState.h"
#import "../../Shared/MYBBiometry.h"

// App Vault: the same full-screen look as Private Album (Done, large title, +, More, the MYbloXX® One. sheets, the same colors and type), with its own
// grid of app icons. Tap an app for Open or Restore App. Everything here only reads and writes the vault's own file (Shared/MYBAppVault.h); hiding,
// holding notifications and blocking launches happen in Tweak.m.

#pragma mark - Icons and the app list

static NSCache<NSString *, UIImage *> *Icons(void) { static NSCache *cache; static dispatch_once_t once; dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 200; }); return cache; }
static UIImage *VaultIcon(NSString *bundle) {
    UIImage *hit = [Icons() objectForKey:bundle]; if (hit) return hit;
    SEL sel = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
    if (![UIImage.class respondsToSelector:sel]) return nil;
    CGFloat scale = UIScreen.mainScreen.scale;
    UIImage *raw = ((UIImage *(*)(id, SEL, id, int, CGFloat))objc_msgSend)(UIImage.class, sel, bundle, 2, scale);
    if (!raw) return nil;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat]; format.scale = scale; format.opaque = NO;
    UIImage *icon = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(60, 60) format:format] imageWithActions:^(UIGraphicsImageRendererContext *c) { (void)c; [raw drawInRect:CGRectMake(0, 0, 60, 60)]; }];
    if (icon) [Icons() setObject:icon forKey:bundle];
    return icon;
}
// Installed apps that can be vaulted (never Settings, phone and emergency screens, system services, the jailbreak recovery apps, or MYbloXX® One. itself).
static NSArray<NSDictionary *> *InstalledApps(void) {
    NSMutableArray *apps = [NSMutableArray array];
    Class cls = NSClassFromString(@"LSApplicationWorkspace");
    id workspace = [cls respondsToSelector:NSSelectorFromString(@"defaultWorkspace")] ? ((id (*)(id, SEL))objc_msgSend)(cls, NSSelectorFromString(@"defaultWorkspace")) : nil;
    SEL all = NSSelectorFromString(@"allApplications");
    if (![workspace respondsToSelector:all]) return @[];
    for (id app in ((id (*)(id, SEL))objc_msgSend)(workspace, all)) {
        NSString *type = [app valueForKey:@"applicationType"], *bundle = [app valueForKey:@"applicationIdentifier"], *name = [app valueForKey:@"localizedName"];
        if (!bundle.length || !MYBLockEligible(bundle) || [bundle hasPrefix:@"one.myxxdev"]) continue;
        BOOL user = [type isEqual:@"User"], system = [type isEqual:@"System"];
        if (!user && !system) continue;
        if (system) {
            id tags = [app respondsToSelector:NSSelectorFromString(@"appTags")] ? [app valueForKey:@"appTags"] : nil;
            if ([tags isKindOfClass:NSArray.class] && ([tags containsObject:@"hidden"] || [tags containsObject:@"Hidden"])) continue;
            if (!VaultIcon(bundle)) continue;
        }
        [apps addObject:@{@"id": bundle, @"name": name.length ? name : bundle}];
    }
    return [apps sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]]; }];
}

#pragma mark - Grid cell

@interface MYXXVaultCell : UICollectionViewCell
@property(nonatomic, strong) UIImageView *icon;
@property(nonatomic, strong) UILabel *name;
@property(nonatomic, strong) UIImageView *check;
@end
@implementation MYXXVaultCell
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _icon = [UIImageView new]; _icon.translatesAutoresizingMaskIntoConstraints = NO;
    _icon.contentMode = UIViewContentModeScaleAspectFill; _icon.clipsToBounds = YES; _icon.backgroundColor = MYXXPanel();
    _icon.layer.cornerRadius = 14; _icon.layer.cornerCurve = kCACornerCurveContinuous;
    [self.contentView addSubview:_icon];
    _name = [UILabel new]; _name.translatesAutoresizingMaskIntoConstraints = NO;
    _name.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightMedium]; _name.textColor = UIColor.whiteColor;
    _name.textAlignment = NSTextAlignmentCenter; _name.numberOfLines = 2; _name.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.contentView addSubview:_name];
    _check = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle.fill"]];
    _check.translatesAutoresizingMaskIntoConstraints = NO; _check.tintColor = MYXXAccent(); _check.backgroundColor = UIColor.whiteColor; _check.layer.cornerRadius = 10; _check.hidden = YES;
    [self.contentView addSubview:_check];
    [NSLayoutConstraint activateConstraints:@[
        [_icon.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:6],
        [_icon.centerXAnchor constraintEqualToAnchor:self.contentView.centerXAnchor],
        [_icon.widthAnchor constraintEqualToConstant:60], [_icon.heightAnchor constraintEqualToConstant:60],
        [_name.topAnchor constraintEqualToAnchor:_icon.bottomAnchor constant:6],
        [_name.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:2],
        [_name.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-2],
        [_check.widthAnchor constraintEqualToConstant:20], [_check.heightAnchor constraintEqualToConstant:20],
        [_check.trailingAnchor constraintEqualToAnchor:_icon.trailingAnchor constant:6], [_check.topAnchor constraintEqualToAnchor:_icon.topAnchor constant:-6]]];
    return self;
}
- (void)setSelected:(BOOL)selected {
    [super setSelected:selected];
    self.icon.layer.borderColor = MYXXAccent().CGColor; self.icon.layer.borderWidth = selected ? 2 : 0; self.check.hidden = !selected;
}
- (void)prepareForReuse { [super prepareForReuse]; self.icon.image = nil; self.name.text = nil; self.selected = NO; }
@end

#pragma mark - The vault

@interface MYXXVaultController : UICollectionViewController
@property(nonatomic, strong) NSArray<NSDictionary *> *apps, *candidates;
@property(nonatomic, assign) BOOL picking, loading;
@property(nonatomic, strong) UIBarButtonItem *addButton, *moreButton, *confirmButton;
@end

@implementation MYXXVaultController
- (instancetype)init {
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.minimumInteritemSpacing = 6; layout.minimumLineSpacing = 12; layout.sectionInset = UIEdgeInsetsMake(14, 16, 24, 16);
    return [super initWithCollectionViewLayout:layout];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"App Vault";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.collectionView.backgroundColor = MYXXBackground();
    self.collectionView.alwaysBounceVertical = YES;
    [self.collectionView registerClass:MYXXVaultCell.class forCellWithReuseIdentifier:@"App"];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Done" style:UIBarButtonItemStyleDone target:self action:@selector(leave)];
    self.addButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(startPicking)];
    self.addButton.accessibilityLabel = @"Add Apps";
    self.moreButton = [[UIBarButtonItem alloc] initWithTitle:@"More" style:UIBarButtonItemStylePlain target:self action:@selector(more)];
    self.confirmButton = [[UIBarButtonItem alloc] initWithTitle:@"Add" style:UIBarButtonItemStyleDone target:self action:@selector(confirmAdd)];
    [self reloadApps];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self.navigationController setNavigationBarHidden:NO animated:animated]; [self refreshControls]; }

- (NSArray<NSDictionary *> *)shown { return self.picking ? self.candidates : self.apps; }
- (void)reloadApps {
    NSDictionary *config = MYBVaultConfig(); NSMutableArray *list = [NSMutableArray array];
    for (NSString *bundle in MYBVaultAppsIn(config)) [list addObject:@{@"id": bundle, @"name": MYBVaultNameIn(config, bundle)}];
    self.apps = [list sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]]; }];
    [self refreshView];
}
- (void)refreshView {
    self.collectionView.backgroundView = [self shown].count ? nil : [self emptyState];
    [self.collectionView reloadData];
    [self refreshControls];
}
- (void)refreshControls {
    if (self.picking) {
        NSUInteger count = self.collectionView.indexPathsForSelectedItems.count;
        self.title = count ? [NSString stringWithFormat:@"%lu Selected", (unsigned long)count] : @"Add Apps";
        self.navigationItem.leftBarButtonItem.title = @"Cancel";
        self.navigationItem.rightBarButtonItems = @[self.confirmButton];
        self.confirmButton.enabled = count > 0;
        return;
    }
    self.title = @"App Vault";
    self.navigationItem.leftBarButtonItem.title = @"Done";
    self.navigationItem.rightBarButtonItems = @[self.addButton, self.moreButton];
    self.moreButton.enabled = YES;
}
- (UIView *)emptyState {
    UIImageView *mark = [[UIImageView alloc] initWithImage:MYXXMarkImage()];
    mark.contentMode = UIViewContentModeScaleAspectFit; mark.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[[mark.widthAnchor constraintEqualToConstant:64], [mark.heightAnchor constraintEqualToConstant:64]]];
    UILabel *title = [UILabel new]; title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle3]; title.adjustsFontForContentSizeCategory = YES;
    title.textColor = UIColor.whiteColor; title.numberOfLines = 0; title.textAlignment = NSTextAlignmentCenter;
    UILabel *detail = [UILabel new]; detail.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline]; detail.adjustsFontForContentSizeCategory = YES;
    detail.textColor = MYXXMuted(); detail.numberOfLines = 0; detail.textAlignment = NSTextAlignmentCenter;
    if (self.picking) {
        title.text = self.loading ? @"Loading apps..." : @"No other apps to add";
        detail.text = self.loading ? @"Reading your installed apps." : @"Every app that can be vaulted is already in the vault.";
    } else {
        title.text = @"App Vault is empty";
        detail.text = @"Tap + to add apps. They stay installed and signed in, but disappear from your iPhone until you open them here.";
    }
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[mark, title, detail]];
    stack.axis = UILayoutConstraintAxisVertical; stack.alignment = UIStackViewAlignmentCenter; stack.spacing = 10; stack.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *host = [UIView new]; [host addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.centerXAnchor constraintEqualToAnchor:host.centerXAnchor], [stack.centerYAnchor constraintEqualToAnchor:host.centerYAnchor constant:-40],
        [stack.leadingAnchor constraintGreaterThanOrEqualToAnchor:host.leadingAnchor constant:32], [stack.trailingAnchor constraintLessThanOrEqualToAnchor:host.trailingAnchor constant:-32]]];
    return host;
}

#pragma mark Grid
- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section { (void)collectionView; (void)section; return (NSInteger)[self shown].count; }
- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout *)layout sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    (void)layout; (void)indexPath;
    CGFloat width = floor((collectionView.bounds.size.width - 32 - 3 * 6) / 4);
    return CGSizeMake(MAX(width, 70), 104);
}
- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    MYXXVaultCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"App" forIndexPath:indexPath];
    NSDictionary *app = [self shown][indexPath.item];
    cell.name.text = app[@"name"]; cell.icon.image = VaultIcon(app[@"id"]);
    cell.isAccessibilityElement = YES; cell.accessibilityLabel = app[@"name"];
    return cell;
}
- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    if (self.picking) { [self refreshControls]; return; }
    [collectionView deselectItemAtIndexPath:indexPath animated:YES];
    NSDictionary *app = [self shown][indexPath.item];
    [self appTapped:app[@"id"] name:app[@"name"]];
}
- (void)collectionView:(UICollectionView *)collectionView didDeselectItemAtIndexPath:(NSIndexPath *)indexPath { (void)collectionView; (void)indexPath; if (self.picking) [self refreshControls]; }

#pragma mark Actions
- (void)leave {
    if (self.picking) { [self stopPicking]; return; }
    MYXXVaultCloseNow(YES);
}
- (void)appTapped:(NSString *)bundle name:(NSString *)name {
    __weak typeof(self) weak = self;
    MYXXShowChoice(self, name, @"This app is hidden from your iPhone. Open it from here, or restore it so it shows up again.", @"lock.shield.fill", @[
        @{@"title": @"Open", @"style": @"primary", @"handler": ^{ MYXXVaultOpenApp(bundle); MYXXVaultCloseNow(NO); }},
        @{@"title": @"Restore App", @"style": @"secondary", @"handler": ^{ [weak confirmRestore:@[bundle] name:name]; }},
        @{@"title": @"Cancel", @"style": @"cancel"}]);
}
- (void)confirmRestore:(NSArray<NSString *> *)bundles name:(NSString *)name {
    __weak typeof(self) weak = self;
    NSString *title = bundles.count == 1 ? [NSString stringWithFormat:@"Restore %@?", name] : [NSString stringWithFormat:@"Restore all %lu apps?", (unsigned long)bundles.count];
    MYXXShowChoice(self, title, @"It comes back to the Home Screen, App Library, search and your Settings lists, and notifies you again. Nothing inside the app changes.", @"arrow.uturn.backward.circle.fill", @[
        @{@"title": bundles.count == 1 ? @"Restore App" : @"Restore All", @"style": @"primary", @"handler": ^{ [weak restore:bundles]; }},
        @{@"title": @"Cancel", @"style": @"cancel"}]);
}
- (void)restore:(NSArray<NSString *> *)bundles {
    NSMutableDictionary *config = [MYBVaultConfig() mutableCopy];
    NSMutableArray *apps = [MYBVaultAppsIn(config) mutableCopy]; NSMutableDictionary *names = [config[@"Names"] mutableCopy] ?: [NSMutableDictionary dictionary];
    [apps removeObjectsInArray:bundles]; for (NSString *bundle in bundles) [names removeObjectForKey:bundle];
    config[@"Apps"] = apps; config[@"Names"] = names;
    if (!MYBVaultWrite(config)) { MYXXShowMessage(self, @"Couldn’t restore", @"Nothing was changed. Try again.", NO); return; }
    MYXXVaultChanged(@[], bundles);
    [self reloadApps];
    MYXXShowConfirmation(self, bundles.count == 1 ? @"App restored" : @"Apps restored", @"arrow.uturn.backward.circle.fill");
}
- (void)more {
    __weak typeof(self) weak = self;
    BOOL closes = MYBVaultCloseOnLeaveIn(MYBVaultConfig());
    NSMutableArray *choices = [NSMutableArray arrayWithObjects:
        @{@"title": @"Add Apps", @"style": @"primary", @"handler": ^{ [weak startPicking]; }},
        @{@"title": closes ? @"Close Apps When I Leave Them: On" : @"Close Apps When I Leave Them: Off", @"detail": @"Keeps a vaulted app out of the app switcher once you leave it.", @"style": @"secondary", @"handler": ^{ [weak toggleClose]; }}, nil];
    if (self.apps.count) [choices addObject:@{@"title": @"Restore All Apps", @"style": @"destructive", @"handler": ^{
        NSMutableArray *all = [NSMutableArray array]; for (NSDictionary *app in weak.apps) [all addObject:app[@"id"]];
        [weak confirmRestore:all name:@""]; }}];
    [choices addObject:@{@"title": @"Cancel", @"style": @"cancel"}];
    MYXXShowChoice(self, @"App Vault", @"Apps here stay installed and signed in. They are hidden everywhere and open only from this screen.", @"lock.shield.fill", choices);
}
- (void)toggleClose {
    NSMutableDictionary *config = [MYBVaultConfig() mutableCopy];
    config[@"CloseOnLeave"] = @(!MYBVaultCloseOnLeaveIn(config));
    if (!MYBVaultWrite(config)) MYXXShowMessage(self, @"Couldn’t save", @"Your previous setting is kept.", NO);
    else MYXXShowConfirmation(self, [config[@"CloseOnLeave"] boolValue] ? @"Apps close when you leave them" : @"Apps stay open when you leave them", @"lock.shield.fill");
}

#pragma mark Add Apps
- (void)startPicking {
    self.picking = YES; self.loading = YES; self.candidates = @[];
    self.collectionView.allowsMultipleSelection = YES;
    [self refreshView];
    __weak typeof(self) weak = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray *all = InstalledApps(); NSSet *vaulted = [NSSet setWithArray:MYBVaultAppsIn(MYBVaultConfig())]; NSMutableArray *left = [NSMutableArray array];
        for (NSDictionary *app in all) if (![vaulted containsObject:app[@"id"]]) [left addObject:app];
        dispatch_async(dispatch_get_main_queue(), ^{ typeof(self) me = weak; if (!me || !me.picking) return; me.candidates = left; me.loading = NO; [me refreshView]; });
    });
}
- (void)stopPicking {
    self.picking = NO; self.loading = NO; self.candidates = @[];
    self.collectionView.allowsMultipleSelection = NO;
    [self refreshView];
}
- (void)confirmAdd {
    NSMutableArray *chosen = [NSMutableArray array];
    for (NSIndexPath *path in self.collectionView.indexPathsForSelectedItems) [chosen addObject:self.candidates[path.item]];
    if (!chosen.count) return;
    __weak typeof(self) weak = self;
    NSString *title = chosen.count == 1 ? [NSString stringWithFormat:@"Add %@ to the vault?", chosen.firstObject[@"name"]] : [NSString stringWithFormat:@"Add %lu apps to the vault?", (unsigned long)chosen.count];
    MYXXShowChoice(self, title, @"They stay installed with their data and sign-in. They disappear from your Home Screen, App Library, search and Settings lists, stop making any sound or notification, and open only from this vault.", @"lock.shield.fill", @[
        @{@"title": @"Add to Vault", @"style": @"primary", @"handler": ^{ [weak commitAdd:chosen]; }},
        @{@"title": @"Cancel", @"style": @"cancel"}]);
}
- (void)commitAdd:(NSArray<NSDictionary *> *)chosen {
    NSMutableDictionary *config = [MYBVaultConfig() mutableCopy];
    NSMutableArray *apps = [MYBVaultAppsIn(config) mutableCopy]; NSMutableDictionary *names = [config[@"Names"] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableArray *added = [NSMutableArray array];
    for (NSDictionary *app in chosen) { if (![apps containsObject:app[@"id"]]) { [apps addObject:app[@"id"]]; [added addObject:app[@"id"]]; } names[app[@"id"]] = app[@"name"]; }
    config[@"Apps"] = apps; config[@"Names"] = names;
    if (!MYBVaultWrite(config)) { MYXXShowMessage(self, @"Couldn’t add", @"Nothing was changed. Try again.", NO); return; }
    MYXXVaultChanged(added, @[]);
    [self stopPicking]; [self reloadApps];
    MYXXShowConfirmation(self, added.count == 1 ? @"Added to App Vault" : @"Apps added to App Vault", @"lock.shield.fill");
}
@end

#pragma mark - The confirmation splash (same look as One. Unlock's "Confirm it's you")

@interface MYXXVaultSplash : UIViewController
@end
@implementation MYXXVaultSplash
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.035 green:0.043 blue:0.063 alpha:1];
    UIImageView *mark = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:MYBBiometrySymbol()]];
    mark.tintColor = [UIColor colorWithRed:0.71 green:0.62 blue:1 alpha:1]; mark.contentMode = UIViewContentModeScaleAspectFit; mark.translatesAutoresizingMaskIntoConstraints = NO; mark.isAccessibilityElement = NO;
    UILabel *headline = [UILabel new]; headline.text = @"Confirm it’s you"; headline.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle3]; headline.adjustsFontForContentSizeCategory = YES;
    headline.textColor = UIColor.whiteColor; headline.textAlignment = NSTextAlignmentCenter; headline.numberOfLines = 0;
    UILabel *detail = [UILabel new]; detail.text = @"Open App Vault"; detail.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline]; detail.adjustsFontForContentSizeCategory = YES;
    detail.textColor = [UIColor colorWithRed:0.52 green:0.57 blue:0.66 alpha:1]; detail.textAlignment = NSTextAlignmentCenter; detail.numberOfLines = 0;
    UILabel *brand = [UILabel new]; brand.textAlignment = NSTextAlignmentCenter;
    brand.attributedText = [[NSAttributedString alloc] initWithString:@"MYbloXX® One." attributes:@{NSKernAttributeName: @1.6, NSFontAttributeName: [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold], NSForegroundColorAttributeName: [UIColor colorWithRed:0.71 green:0.62 blue:1 alpha:1]}];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[brand, mark, headline, detail]];
    stack.axis = UILayoutConstraintAxisVertical; stack.spacing = 14; stack.alignment = UIStackViewAlignmentCenter; stack.translatesAutoresizingMaskIntoConstraints = NO;
    [stack setCustomSpacing:22 afterView:brand];
    [self.view addSubview:stack];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [mark.widthAnchor constraintEqualToConstant:56], [mark.heightAnchor constraintEqualToConstant:56],
        [stack.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor], [stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:32],
        [stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-32]]];
}
@end

#pragma mark - Opening, asking, closing

static UIWindow *Window, *NoticeWindow;
static UIViewController *Root;
static BOOL Asking;
static LAContext *Context;

static UIWindowScene *Scene(void) {
    UIWindowScene *best = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        if (!best || scene.activationState == UISceneActivationStateForegroundActive) best = (UIWindowScene *)scene;
    }
    return best;
}
static UIWindow *MakeWindow(UIViewController **rootOut, BOOL splash) {
    UIWindowScene *scene = Scene();
    UIWindow *window = scene ? [[UIWindow alloc] initWithWindowScene:scene] : [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    UIViewController *root = splash ? [MYXXVaultSplash new] : [UIViewController new]; if (!splash) root.view.backgroundColor = UIColor.clearColor;
    window.windowLevel = UIWindowLevelAlert + 4; window.backgroundColor = UIColor.clearColor; window.rootViewController = root;
    window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    if (rootOut) *rootOut = root;
    return window;
}

// A notice (Face ID unavailable) needs a screen to stand on. It closes by itself once its sheet has been seen and gone.
static void ShowNotice(NSString *title, NSString *message) {
    if (NoticeWindow || Window) return;
    UIViewController *root = nil; UIWindow *window = MakeWindow(&root, NO);
    NoticeWindow = window; window.hidden = NO; [window makeKeyAndVisible];
    MYXXShowMessage(root, title, message, NO);
    __block BOOL seen = NO; __block int ticks = 0;
    __block void (^watch)(void) = ^{
        ticks++;
        if (root.presentedViewController) seen = YES;
        if ((seen && !root.presentedViewController) || ticks > 160) { window.hidden = YES; if (NoticeWindow == window) NoticeWindow = nil; watch = nil; return; }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), watch);
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), watch);
}

static void Authenticate(void (^done)(BOOL ok, NSString *message)) {
    MYXXPrepareFaceID();
    BOOL passcode = MYBPrivPasscodeAllowedInFile(MYBPrivPrefsFile());
    LAContext *context = [LAContext new]; Context = context;
    LAPolicy policy = passcode ? LAPolicyDeviceOwnerAuthentication : LAPolicyDeviceOwnerAuthenticationWithBiometrics;
    if (!passcode) context.localizedFallbackTitle = @"";
    NSError *error = nil;
    if (![context canEvaluatePolicy:policy error:&error]) {
        Context = nil;
        done(NO, passcode ? MYBBiometryWords(@"This phone can't check Face ID or a passcode right now, so the App Vault stays locked.")
                          : MYBBiometryWords(@"Face ID can't be used right now, so the App Vault stays locked. Turn on Allow Device Passcode in Private Items to use your passcode instead."));
        return;
    }
    [context evaluatePolicy:policy localizedReason:@"Open App Vault" reply:^(BOOL success, NSError *failure) {
        dispatch_async(dispatch_get_main_queue(), ^{
            Context = nil;
            if (success) { done(YES, nil); return; }
            BOOL cancelled = failure.code == LAErrorUserCancel || failure.code == LAErrorAppCancel || failure.code == LAErrorSystemCancel;
            done(NO, cancelled ? nil : MYBBiometryWords(@"Face ID didn't recognize you, so the App Vault stays locked."));
        });
    }];
}

BOOL MYXXVaultIsOpen(void) { return Window != nil; }

void MYXXVaultCloseNow(BOOL animated) {
    UIWindow *window = Window; UIViewController *root = Root;
    Window = nil; Root = nil;
    if (!window) return;
    if (animated && root.presentedViewController) { [root dismissViewControllerAnimated:YES completion:^{ window.hidden = YES; }]; return; }
    window.hidden = YES;
}

// Closing by swiping up, the way every other app closes.
@interface MYXXVaultSwipe : NSObject
+ (void)swiped:(UIScreenEdgePanGestureRecognizer *)pan;
@end
@implementation MYXXVaultSwipe
+ (void)swiped:(UIScreenEdgePanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateChanged && [pan translationInView:pan.view].y < -70) { pan.enabled = NO; MYXXVaultCloseNow(YES); }
}
@end

void MYXXVaultPresent(void) {
    if (Window || Asking || NoticeWindow) return;
    Asking = YES;
    UIViewController *root = nil; UIWindow *window = MakeWindow(&root, YES);
    Window = window; Root = root; window.alpha = 0; window.hidden = NO; [window makeKeyAndVisible];
    [UIView animateWithDuration:0.18 animations:^{ window.alpha = 1; }];
    UIScreenEdgePanGestureRecognizer *edge = [[UIScreenEdgePanGestureRecognizer alloc] initWithTarget:MYXXVaultSwipe.class action:@selector(swiped:)];
    edge.edges = UIRectEdgeBottom; edge.cancelsTouchesInView = NO; [window addGestureRecognizer:edge];
    Authenticate(^(BOOL ok, NSString *message) {
        Asking = NO;
        if (Window != window) return;   // closed (phone locked) while asking
        if (!ok) { Window = nil; Root = nil; window.hidden = YES; if (message.length) ShowNotice(@"App Vault", message); return; }
        MYXXVaultController *vault = [MYXXVaultController new];
        UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:vault];
        navigation.navigationBar.prefersLargeTitles = YES;
        navigation.modalPresentationStyle = UIModalPresentationFullScreen;
        MYXXStyleNavigation(navigation);
        [root presentViewController:navigation animated:YES completion:nil];
    });
}
