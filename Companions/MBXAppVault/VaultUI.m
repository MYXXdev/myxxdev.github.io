#import "VaultUI.h"
#import <LocalAuthentication/LocalAuthentication.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "../MBXPrivatePhotos/PrivateUI.h"
#import "../../Shared/MBXConnectivity.h"
#import "../../Shared/MBXAppVault.h"
#import "../../Shared/MBXAppLockState.h"
#import "../../Shared/MBXBiometry.h"

// One. Vault: the same full-screen look as Private Album (Done, large title, +, More, the MYbloXX® One. sheets, the same colors and type), with its own
// grid of app icons. Tap an app for Open or Restore App. Everything here only reads and writes the vault's own file (Shared/MBXAppVault.h); hiding,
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
static NSSet<NSString *> *StockApps(void) {
    static NSSet *set; static dispatch_once_t once;
    dispatch_once(&once, ^{ set = [NSSet setWithArray:@[@"com.apple.mobilesafari", @"com.apple.camera", @"com.apple.mobileslideshow", @"com.apple.mobilemail", @"com.apple.Maps", @"com.apple.mobilenotes", @"com.apple.reminders", @"com.apple.mobilecal", @"com.apple.mobiletimer", @"com.apple.weather", @"com.apple.Music", @"com.apple.podcasts", @"com.apple.tv", @"com.apple.iBooks", @"com.apple.Passbook", @"com.apple.Health", @"com.apple.Fitness", @"com.apple.Home", @"com.apple.shortcuts", @"com.apple.DocumentsApp", @"com.apple.MobileAddressBook", @"com.apple.calculator", @"com.apple.compass", @"com.apple.measure", @"com.apple.VoiceMemos", @"com.apple.facetime", @"com.apple.MobileSMS", @"com.apple.mobilephone", @"com.apple.stocks", @"com.apple.Translate", @"com.apple.news", @"com.apple.freeform", @"com.apple.findmy", @"com.apple.tips", @"com.apple.Magnifier", @"com.apple.AppStore", @"com.apple.Bridge", @"com.apple.MobileStore", @"com.apple.Preferences"]]; });
    return set;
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
        if (!bundle.length || !MBXLockEligible(bundle) || [bundle hasPrefix:@"one.myxxdev"]) continue;
        BOOL user = [type isEqual:@"User"], system = [type isEqual:@"System"];
        if (!user && !system) continue;
        if (system) {   // only the apps Apple ships on the Home Screen, never system pieces
            if (![StockApps() containsObject:bundle] || !VaultIcon(bundle)) continue;
        }
        [apps addObject:@{@"id": bundle, @"name": name.length ? name : bundle}];
    }
    return [apps sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]]; }];
}

#pragma mark - Grid cell

@interface MBXVaultCell : UICollectionViewCell
@property(nonatomic, strong) UIImageView *icon;
@property(nonatomic, strong) UILabel *name;
@property(nonatomic, strong) UIImageView *check;
@property(nonatomic, strong) UIButton *remove;
@property(nonatomic, copy) void (^onRemove)(void);
- (void)setWiggling:(BOOL)on animated:(BOOL)animated;
@end
@implementation MBXVaultCell
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _icon = [UIImageView new]; _icon.translatesAutoresizingMaskIntoConstraints = NO;
    _icon.contentMode = UIViewContentModeScaleAspectFill; _icon.clipsToBounds = YES; _icon.backgroundColor = MBXPanel();
    _icon.layer.cornerRadius = 14; _icon.layer.cornerCurve = kCACornerCurveContinuous;
    [self.contentView addSubview:_icon];
    _name = [UILabel new]; _name.translatesAutoresizingMaskIntoConstraints = NO;
    _name.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightMedium]; _name.textColor = UIColor.whiteColor;
    _name.textAlignment = NSTextAlignmentCenter; _name.numberOfLines = 2; _name.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.contentView addSubview:_name];
    _check = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle.fill"]];
    _check.translatesAutoresizingMaskIntoConstraints = NO; _check.tintColor = MBXAccent(); _check.backgroundColor = UIColor.whiteColor; _check.layer.cornerRadius = 10; _check.hidden = YES;
    [self.contentView addSubview:_check];
    // The remove badge that shows while the apps wiggle (press and hold an app to start).
    _remove = [UIButton buttonWithType:UIButtonTypeCustom]; _remove.translatesAutoresizingMaskIntoConstraints = NO; _remove.hidden = YES;
    _remove.backgroundColor = [UIColor colorWithRed:.16 green:.16 blue:.22 alpha:1]; _remove.layer.cornerRadius = 11; _remove.layer.borderWidth = 1; _remove.layer.borderColor = [UIColor colorWithWhite:1 alpha:.35].CGColor;
    [_remove setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightBold]] forState:UIControlStateNormal]; _remove.tintColor = UIColor.whiteColor;
    _remove.accessibilityLabel = @"Remove from One. Vault"; [_remove addTarget:self action:@selector(removeTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:_remove];
    [NSLayoutConstraint activateConstraints:@[
        [_remove.widthAnchor constraintEqualToConstant:22], [_remove.heightAnchor constraintEqualToConstant:22],
        [_remove.leadingAnchor constraintEqualToAnchor:_icon.leadingAnchor constant:-7], [_remove.topAnchor constraintEqualToAnchor:_icon.topAnchor constant:-7],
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
    self.icon.layer.borderColor = MBXAccent().CGColor; self.icon.layer.borderWidth = selected ? 2 : 0; self.check.hidden = !selected;
}
- (void)removeTapped { if (self.onRemove) self.onRemove(); }
- (void)setWiggling:(BOOL)on animated:(BOOL)animated {
    (void)animated;
    self.remove.hidden = !on;
    [self.contentView.layer removeAnimationForKey:@"wiggle"];
    if (!on || UIAccessibilityIsReduceMotionEnabled()) return;
    CAKeyframeAnimation *a = [CAKeyframeAnimation animationWithKeyPath:@"transform.rotation.z"];
    a.values = @[@(-0.035), @(0.035), @(-0.035)]; a.duration = 0.26 + (arc4random_uniform(40) / 1000.0); a.repeatCount = HUGE_VALF;
    a.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [self.contentView.layer addAnimation:a forKey:@"wiggle"];
}
- (void)prepareForReuse { [super prepareForReuse]; self.icon.image = nil; self.name.text = nil; self.selected = NO; self.onRemove = nil; [self setWiggling:NO animated:NO]; }
@end

#pragma mark - The vault

@interface MBXVaultController : UICollectionViewController
@property(nonatomic, strong) NSArray<NSDictionary *> *apps, *candidates;
@property(nonatomic, assign) BOOL picking, loading, wiggling;
@property(nonatomic, strong) UIBarButtonItem *addButton, *moreButton, *confirmButton;
@end

@implementation MBXVaultController
- (instancetype)init {
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.minimumInteritemSpacing = 6; layout.minimumLineSpacing = 12; layout.sectionInset = UIEdgeInsetsMake(14, 16, 24, 16);
    return [super initWithCollectionViewLayout:layout];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"One. Vault";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.view.backgroundColor = UIColor.clearColor;
    self.collectionView.backgroundColor = UIColor.clearColor;   // the Home Screen shows through, blurred, exactly like the tour
    self.collectionView.alwaysBounceVertical = YES;
    UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(held:)]; hold.minimumPressDuration = 0.45;
    [self.collectionView addGestureRecognizer:hold];
    UIPanGestureRecognizer *home = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(swipedHome:)]; home.delegate = (id<UIGestureRecognizerDelegate>)self; home.cancelsTouchesInView = NO;
    [self.view addGestureRecognizer:home];
    [self.collectionView registerClass:MBXVaultCell.class forCellWithReuseIdentifier:@"App"];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Done" style:UIBarButtonItemStyleDone target:self action:@selector(leave)];
    self.addButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(startPicking)];
    self.addButton.accessibilityLabel = @"Add Apps";
    self.moreButton = [[UIBarButtonItem alloc] initWithTitle:@"More" style:UIBarButtonItemStylePlain target:self action:@selector(more)];
    self.confirmButton = [[UIBarButtonItem alloc] initWithTitle:@"Add" style:UIBarButtonItemStyleDone target:self action:@selector(confirmAdd)];
    [self reloadApps];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
}
// Swiping up from the bottom edge leaves the vault, like leaving any app.
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    if (![gesture isKindOfClass:UIPanGestureRecognizer.class] || self.picking) return NO;
    CGPoint start = [gesture locationInView:self.view], move = [(UIPanGestureRecognizer *)gesture velocityInView:self.view];
    return start.y > self.view.bounds.size.height - 90 && move.y < 0 && fabs(move.y) > fabs(move.x);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)b { (void)a; (void)b; return YES; }
- (void)swipedHome:(UIPanGestureRecognizer *)pan {
    if (pan.state != UIGestureRecognizerStateEnded && pan.state != UIGestureRecognizerStateChanged) return;
    if ([pan translationInView:self.view].y < -70 || (pan.state == UIGestureRecognizerStateEnded && [pan velocityInView:self.view].y < -500)) { pan.enabled = NO; pan.enabled = YES; [self leave]; }
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self.navigationController setNavigationBarHidden:NO animated:animated]; [self refreshControls]; }

- (NSArray<NSDictionary *> *)shown { return self.picking ? self.candidates : self.apps; }
- (void)reloadApps {
    NSDictionary *config = MBXVaultConfig(); NSMutableArray *list = [NSMutableArray array];
    for (NSString *bundle in MBXVaultAppsIn(config)) [list addObject:@{@"id": bundle, @"name": MBXVaultNameIn(config, bundle)}];
    self.apps = list;   // in the order they were added, filling from the top
    [self refreshView];
}
- (void)refreshView {
    [self.view setNeedsLayout];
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
    self.title = @"One. Vault";
    self.navigationItem.leftBarButtonItem.title = @"Done";
    self.navigationItem.rightBarButtonItems = self.wiggling ? @[] : @[self.addButton, self.moreButton];
    self.moreButton.enabled = YES;
}
- (UIView *)emptyState {
    UIImageView *mark = [[UIImageView alloc] initWithImage:MBXMarkImage()];
    mark.contentMode = UIViewContentModeScaleAspectFit; mark.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[[mark.widthAnchor constraintEqualToConstant:64], [mark.heightAnchor constraintEqualToConstant:64]]];
    UILabel *title = [UILabel new]; title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle3]; title.adjustsFontForContentSizeCategory = YES;
    title.textColor = UIColor.whiteColor; title.numberOfLines = 0; title.textAlignment = NSTextAlignmentCenter;
    UILabel *detail = [UILabel new]; detail.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline]; detail.adjustsFontForContentSizeCategory = YES;
    detail.textColor = MBXMuted(); detail.numberOfLines = 0; detail.textAlignment = NSTextAlignmentCenter;
    if (self.picking) {
        title.text = self.loading ? @"Loading apps..." : @"No other apps to add";
        detail.text = self.loading ? @"Reading your installed apps." : @"Every app that can be vaulted is already in the vault.";
    } else {
        title.text = @"One. Vault is empty";
        detail.text = @"Tap + to add apps. They stay installed and signed in, but disappear from your iPhone until you open them here. Tap an app to open it. Press and hold to remove it.";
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
    MBXVaultCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"App" forIndexPath:indexPath];
    NSDictionary *app = [self shown][indexPath.item];
    cell.name.text = app[@"name"]; cell.icon.image = VaultIcon(app[@"id"]);
    cell.isAccessibilityElement = YES; cell.accessibilityLabel = app[@"name"];
    BOOL wiggle = self.wiggling && !self.picking; [cell setWiggling:wiggle animated:NO];
    __weak typeof(self) weak = self; NSString *bundle = app[@"id"], *name = app[@"name"];
    cell.onRemove = ^{ [weak confirmRestore:@[bundle] name:name]; };
    return cell;
}
- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    if (self.picking) { [self refreshControls]; return; }
    [collectionView deselectItemAtIndexPath:indexPath animated:NO];
    if (self.wiggling) { [self stopWiggling]; return; }   // a tap on an icon while they wiggle just puts them still
    NSDictionary *app = [self shown][indexPath.item];
    [self appTapped:app[@"id"] name:app[@"name"]];
}
- (void)collectionView:(UICollectionView *)collectionView didDeselectItemAtIndexPath:(NSIndexPath *)indexPath { (void)collectionView; (void)indexPath; if (self.picking) [self refreshControls]; }

#pragma mark Actions
- (void)held:(UILongPressGestureRecognizer *)press {
    if (press.state != UIGestureRecognizerStateBegan || self.picking || self.wiggling || !self.apps.count) return;
    if ([self.collectionView indexPathForItemAtPoint:[press locationInView:self.collectionView]] == nil) return;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
    self.wiggling = YES; self.navigationItem.leftBarButtonItem.title = @"Done"; [self refreshControls]; [self refreshWiggle];
}
- (void)stopWiggling { self.wiggling = NO; [self refreshControls]; [self refreshWiggle]; }
- (void)refreshWiggle {
    for (MBXVaultCell *cell in self.collectionView.visibleCells) if ([cell isKindOfClass:MBXVaultCell.class]) [cell setWiggling:self.wiggling && !self.picking animated:YES];
}
- (void)leave {
    if (self.picking) { [self stopPicking]; return; }
    if (self.wiggling) { [self stopWiggling]; return; }
    MBXVaultCloseNow(YES);
}
- (void)appTapped:(NSString *)bundle name:(NSString *)name {
    (void)name;
    // One tap opens it: the vault goes away first so nothing waits on the screen, then the app is launched.
    MBXVaultCloseNow(NO);
    MBXVaultOpenApp(bundle);
}
- (void)confirmRestore:(NSArray<NSString *> *)bundles name:(NSString *)name {
    __weak typeof(self) weak = self;
    NSString *title = bundles.count == 1 ? [NSString stringWithFormat:@"Remove %@ from One. Vault?", name] : [NSString stringWithFormat:@"Remove all %lu apps from One. Vault?", (unsigned long)bundles.count];
    MBXShowChoice(self, title, @"It comes back to the Home Screen, App Library, search and your Settings lists, and notifies you again. Nothing inside the app changes.", @"arrow.uturn.backward.circle.fill", @[
        @{@"title": @"Remove", @"style": @"destructive", @"handler": ^{ [weak restore:bundles]; }},
        @{@"title": @"Cancel", @"style": @"cancel"}]);
}
- (void)restore:(NSArray<NSString *> *)bundles {
    NSMutableDictionary *config = [MBXVaultConfig() mutableCopy];
    NSMutableArray *apps = [MBXVaultAppsIn(config) mutableCopy]; NSMutableDictionary *names = [config[@"Names"] mutableCopy] ?: [NSMutableDictionary dictionary];
    [apps removeObjectsInArray:bundles]; for (NSString *bundle in bundles) [names removeObjectForKey:bundle];
    config[@"Apps"] = apps; config[@"Names"] = names;
    if (!MBXVaultWrite(config)) { MBXShowMessage(self, @"Couldn’t remove", @"Nothing was changed. Try again.", NO); return; }
    MBXVaultChanged(@[], bundles);
    [self reloadApps];
    if (!self.apps.count) [self stopWiggling]; else [self refreshWiggle];
    MBXShowConfirmation(self, bundles.count == 1 ? @"Removed from One. Vault" : @"Removed from One. Vault", @"arrow.uturn.backward.circle.fill");
}
- (void)more {
    __weak typeof(self) weak = self;
    BOOL closes = MBXVaultCloseOnLeaveIn(MBXVaultConfig());
    NSMutableArray *choices = [NSMutableArray arrayWithObjects:
        @{@"title": @"Add Apps", @"style": @"primary", @"handler": ^{ [weak startPicking]; }},
        @{@"title": closes ? @"Close Apps When I Leave Them: On" : @"Close Apps When I Leave Them: Off", @"detail": @"Keeps a vaulted app out of the app switcher once you leave it.", @"style": @"secondary", @"handler": ^{ [weak toggleClose]; }}, nil];
    if (self.apps.count) [choices addObject:@{@"title": @"Remove All Apps", @"style": @"destructive", @"handler": ^{
        NSMutableArray *all = [NSMutableArray array]; for (NSDictionary *app in weak.apps) [all addObject:app[@"id"]];
        [weak confirmRestore:all name:@""]; }}];
    [choices addObject:@{@"title": @"Cancel", @"style": @"cancel"}];
    MBXShowChoice(self, @"One. Vault", @"Apps here stay installed and signed in. They are hidden everywhere and open only from this screen. Tap an app to open it, or press and hold to remove it.", @"lock.shield.fill", choices);
}
- (void)toggleClose {
    NSMutableDictionary *config = [MBXVaultConfig() mutableCopy];
    config[@"CloseOnLeave"] = @(!MBXVaultCloseOnLeaveIn(config));
    if (!MBXVaultWrite(config)) MBXShowMessage(self, @"Couldn’t save", @"Your previous setting is kept.", NO);
    else MBXShowConfirmation(self, [config[@"CloseOnLeave"] boolValue] ? @"Apps close when you leave them" : @"Apps stay open when you leave them", @"lock.shield.fill");
}

#pragma mark Add Apps
- (void)startPicking {
    self.picking = YES; self.loading = YES; self.candidates = @[];
    self.collectionView.allowsMultipleSelection = YES;
    [self refreshView];
    __weak typeof(self) weak = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray *all = InstalledApps(); NSSet *vaulted = [NSSet setWithArray:MBXVaultAppsIn(MBXVaultConfig())]; NSMutableArray *left = [NSMutableArray array];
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
    MBXShowChoice(self, title, @"They stay installed with their data and sign-in. They disappear from your Home Screen, App Library, search and Settings lists, stop making any sound or notification, and open only from this vault.", @"lock.shield.fill", @[
        @{@"title": @"Add to Vault", @"style": @"primary", @"handler": ^{ [weak commitAdd:chosen]; }},
        @{@"title": @"Cancel", @"style": @"cancel"}]);
}
- (void)commitAdd:(NSArray<NSDictionary *> *)chosen {
    NSMutableDictionary *config = [MBXVaultConfig() mutableCopy];
    NSMutableArray *apps = [MBXVaultAppsIn(config) mutableCopy]; NSMutableDictionary *names = [config[@"Names"] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableArray *added = [NSMutableArray array];
    for (NSDictionary *app in chosen) { if (![apps containsObject:app[@"id"]]) { [apps addObject:app[@"id"]]; [added addObject:app[@"id"]]; } names[app[@"id"]] = app[@"name"]; }
    config[@"Apps"] = apps; config[@"Names"] = names;
    if (!MBXVaultWrite(config)) { MBXShowMessage(self, @"Couldn’t add", @"Nothing was changed. Try again.", NO); return; }
    MBXVaultChanged(added, @[]);
    [self stopPicking]; [self reloadApps];
    MBXShowConfirmation(self, added.count == 1 ? @"Added to One. Vault" : @"Apps added to One. Vault", @"lock.shield.fill");
}
@end

#pragma mark - The confirmation splash (same look as One. Unlock's "Confirm it's you")

@interface MBXVaultSplash : UIViewController
@end
@implementation MBXVaultSplash
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.015 green:0.015 blue:0.04 alpha:1];
    UIImageView *mark = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:MBXBiometrySymbol()]];
    mark.tintColor = [UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1]; mark.contentMode = UIViewContentModeScaleAspectFit; mark.translatesAutoresizingMaskIntoConstraints = NO; mark.isAccessibilityElement = NO;
    UILabel *headline = [UILabel new]; headline.text = @"Confirm it’s you"; headline.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle3]; headline.adjustsFontForContentSizeCategory = YES;
    headline.textColor = UIColor.whiteColor; headline.textAlignment = NSTextAlignmentCenter; headline.numberOfLines = 0;
    UILabel *detail = [UILabel new]; detail.text = @"Open One. Vault"; detail.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline]; detail.adjustsFontForContentSizeCategory = YES;
    detail.textColor = [UIColor colorWithRed:0.52 green:0.57 blue:0.66 alpha:1]; detail.textAlignment = NSTextAlignmentCenter; detail.numberOfLines = 0;
    UILabel *brand = [UILabel new]; brand.textAlignment = NSTextAlignmentCenter;
    brand.attributedText = [[NSAttributedString alloc] initWithString:@"MYbloXX® One." attributes:@{NSKernAttributeName: @1.6, NSFontAttributeName: [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold], NSForegroundColorAttributeName: [UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1]}];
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
    UIViewController *root = splash ? [MBXVaultSplash new] : [UIViewController new]; if (!splash) root.view.backgroundColor = UIColor.clearColor;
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
    MBXShowMessage(root, title, message, NO);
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
    MBXPrepareFaceID();
    BOOL passcode = MBXPrivPasscodeAllowedInFile(MBXPrivPrefsFile());
    LAContext *context = [LAContext new]; Context = context;
    LAPolicy policy = passcode ? LAPolicyDeviceOwnerAuthentication : LAPolicyDeviceOwnerAuthenticationWithBiometrics;
    if (!passcode) context.localizedFallbackTitle = @"";
    NSError *error = nil;
    if (![context canEvaluatePolicy:policy error:&error]) {
        Context = nil;
        done(NO, passcode ? MBXBiometryWords(@"This phone can't check Face ID or a passcode right now, so One. Vault stays locked.")
                          : MBXBiometryWords(@"Face ID can't be used right now, so One. Vault stays locked. Turn on Allow Device Passcode in Private Items to use your passcode instead."));
        return;
    }
    [context evaluatePolicy:policy localizedReason:@"Open One. Vault" reply:^(BOOL success, NSError *failure) {
        dispatch_async(dispatch_get_main_queue(), ^{
            Context = nil;
            if (success) { done(YES, nil); return; }
            BOOL cancelled = failure.code == LAErrorUserCancel || failure.code == LAErrorAppCancel || failure.code == LAErrorSystemCancel;
            done(NO, cancelled ? nil : MBXBiometryWords(@"Face ID didn't recognize you, so One. Vault stays locked."));
        });
    }];
}

BOOL MBXVaultIsOpen(void) { return Window != nil; }

void MBXVaultCloseNow(BOOL animated) {
    UIWindow *window = Window; UIViewController *root = Root;
    Window = nil; Root = nil;
    if (!window) return;
    if (animated && root.presentedViewController) { [root dismissViewControllerAnimated:YES completion:^{ window.hidden = YES; }]; return; }
    window.hidden = YES;
}

// Closing by swiping up, the way every other app closes.
@interface MBXVaultSwipe : NSObject
+ (void)swiped:(UIScreenEdgePanGestureRecognizer *)pan;
@end
@implementation MBXVaultSwipe
+ (void)swiped:(UIScreenEdgePanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateChanged && [pan translationInView:pan.view].y < -70) { pan.enabled = NO; MBXVaultCloseNow(YES); }
}
@end

void MBXVaultPresent(void) {
    if (Window || Asking || NoticeWindow) return;
    Asking = YES;
    UIViewController *root = nil; UIWindow *window = MakeWindow(&root, YES);
    Window = window; Root = root; window.alpha = 0; window.hidden = NO; [window makeKeyAndVisible];
    [UIView animateWithDuration:0.18 animations:^{ window.alpha = 1; }];
    UIScreenEdgePanGestureRecognizer *edge = [[UIScreenEdgePanGestureRecognizer alloc] initWithTarget:MBXVaultSwipe.class action:@selector(swiped:)];
    edge.edges = UIRectEdgeBottom; edge.cancelsTouchesInView = NO; [window addGestureRecognizer:edge];
    Authenticate(^(BOOL ok, NSString *message) {
        Asking = NO;
        if (Window != window) return;   // closed (phone locked) while asking
        if (!ok) { Window = nil; Root = nil; window.hidden = YES; if (message.length) ShowNotice(@"One. Vault", message); return; }
        MBXVaultController *vault = [MBXVaultController new];
        UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:vault];
        navigation.navigationBar.prefersLargeTitles = YES;
        navigation.modalPresentationStyle = UIModalPresentationOverFullScreen;
        MBXStyleNavigation(navigation);
        // The tour look: the Home Screen stays visible underneath, dimmed and blurred, with a violet glow, and the bars are see-through.
        navigation.view.backgroundColor = UIColor.clearColor;
        UINavigationBarAppearance *clear = [UINavigationBarAppearance new]; [clear configureWithTransparentBackground];
        clear.titleTextAttributes = navigation.navigationBar.standardAppearance.titleTextAttributes; clear.largeTitleTextAttributes = navigation.navigationBar.standardAppearance.largeTitleTextAttributes;
        navigation.navigationBar.standardAppearance = clear; navigation.navigationBar.scrollEdgeAppearance = clear; navigation.navigationBar.compactAppearance = clear;
        UIView *ground = [UIView new]; ground.userInteractionEnabled = NO; ground.frame = navigation.view.bounds; ground.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        ground.backgroundColor = [UIColor colorWithRed:.015 green:.015 blue:.04 alpha:.92];   // exactly the tour's ground
        CAGradientLayer *glow = [CAGradientLayer layer]; glow.type = kCAGradientLayerRadial; glow.colors = @[(id)[UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:.34].CGColor, (id)[UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:0].CGColor];
        glow.startPoint = CGPointMake(.5, .4); glow.endPoint = CGPointMake(1, 1); glow.frame = CGRectMake(-80, -120, UIScreen.mainScreen.bounds.size.width + 160, UIScreen.mainScreen.bounds.size.height + 240); [ground.layer addSublayer:glow];
        [navigation.view insertSubview:ground atIndex:0];
        for (UIView *v in root.view.subviews) v.hidden = YES;   // the confirmation screen steps aside
        root.view.backgroundColor = UIColor.clearColor;
        [root presentViewController:navigation animated:YES completion:nil];
    });
}
