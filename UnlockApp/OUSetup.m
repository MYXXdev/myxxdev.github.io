#import "OUSetup.h"
#import <notify.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import "../Shared/MYBBiometry.h"

// Choices travel to the helper as one number (see Helper/MYBSetupFlow.inc): bit 0 protection, 1 in-app ads, 2 call screening, 3 known scammers,
// 4 community reports, 5 call alert, 6 message filter, 7 text alert, 8 per-app network access, 9 keep hotspot, 10 supervision, 11 automatic
// updates, bits 16-17 blocking mode (0 standard, 1 social networks, 2 adult sites), bit 31 "use the recommended settings".
#define OUS_ASK "one.myxxdev.mybloxx.setup.ask"
#define OUS_SHOWN "one.myxxdev.mybloxx.setup.shown"
#define OUS_ANSWER "one.myxxdev.mybloxx.setup.answer"
#define OUS_PROGRESS "one.myxxdev.mybloxx.setup.progress"

BOOL OUSetupIsWaiting(void) {
    int token = 0;
    if (notify_register_check(OUS_ASK, &token) != NOTIFY_STATUS_OK) return NO;
    uint64_t state = 0; notify_get_state(token, &state); notify_cancel(token);
    return state == 1;
}

static char OUItemKey;
static UIColor *OUViolet(void) { return [UIColor colorWithRed:0.71 green:0.62 blue:1 alpha:1]; }
static UIColor *OUMuted(void) { return [UIColor colorWithRed:0.52 green:0.57 blue:0.66 alpha:1]; }
static UIColor *OUPanel(void) { return [UIColor colorWithRed:0.075 green:0.085 blue:0.125 alpha:1]; }

// One row of a page. kind: 0 switch, 1 choice (one of a group), 2 plain information.
@interface OUSItem : NSObject
@property (nonatomic, copy) NSString *title, *sub, *symbol;
@property (nonatomic, assign) int kind, bit, group, value;   // bit for switches; group + value for choices
@property (nonatomic, assign) BOOL on;
@end
@implementation OUSItem
+ (instancetype)title:(NSString *)t sub:(NSString *)s symbol:(NSString *)i kind:(int)k bit:(int)b on:(BOOL)on {
    OUSItem *x = [OUSItem new]; x.title = t; x.sub = s; x.symbol = i; x.kind = k; x.bit = b; x.on = on; return x;
}
@end

@interface OUSetupController ()
@property (nonatomic, strong) UIView *card, *track, *fill;
@property (nonatomic, strong) UIImageView *logo;
@property (nonatomic, strong) UILabel *heading, *detail, *brand;
@property (nonatomic, strong) UIStackView *rows;
@property (nonatomic, strong) UIButton *primary, *secondary;
@property (nonatomic, strong) UIStackView *pageDots;
@property (nonatomic, strong) NSArray<NSDictionary *> *pages;
@property (nonatomic, assign) int page;
@property (nonatomic, assign) int mode;               // blocking mode choice
@property (nonatomic, assign) BOOL started, applying, finished;
@property (nonatomic, strong) NSLayoutConstraint *fillWidth;
@end

@implementation OUSetupController {
    int _progressToken;
    int _answerToken;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.035 green:0.043 blue:0.063 alpha:1];
    // Soft violet glow behind the card, like the tour.
    CAGradientLayer *glow = [CAGradientLayer layer];
    glow.colors = @[(id)[UIColor colorWithRed:0.45 green:0.3 blue:0.9 alpha:0.35].CGColor, (id)[UIColor clearColor].CGColor];
    glow.startPoint = CGPointMake(.5, 0); glow.endPoint = CGPointMake(.5, .6);
    glow.frame = self.view.bounds; glow.name = @"glow";
    [self.view.layer addSublayer:glow];

    UIImage *icon = [UIImage imageNamed:@"AppIcon60x60"];
    self.logo = [[UIImageView alloc] initWithImage:icon];
    self.logo.layer.cornerRadius = 20; self.logo.clipsToBounds = YES; self.logo.layer.cornerCurve = kCACornerCurveContinuous;
    self.logo.translatesAutoresizingMaskIntoConstraints = NO;
    self.brand = [UILabel new]; self.brand.textAlignment = NSTextAlignmentCenter;
    self.brand.attributedText = [[NSAttributedString alloc] initWithString:@"MYbloXX® One." attributes:@{NSKernAttributeName:@1.8, NSFontAttributeName:[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold], NSForegroundColorAttributeName:OUViolet()}];

    self.card = [UIView new];
    self.card.backgroundColor = OUPanel(); self.card.layer.cornerRadius = 26; self.card.layer.cornerCurve = kCACornerCurveContinuous;
    self.card.layer.borderWidth = 1; self.card.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.08].CGColor;
    self.card.layer.shadowColor = [UIColor colorWithRed:0.5 green:0.35 blue:1 alpha:1].CGColor; self.card.layer.shadowOpacity = 0.28; self.card.layer.shadowRadius = 30; self.card.layer.shadowOffset = CGSizeZero;
    self.card.translatesAutoresizingMaskIntoConstraints = NO;

    self.heading = [UILabel new]; self.heading.font = [UIFont systemFontOfSize:24 weight:UIFontWeightBold]; self.heading.textColor = UIColor.whiteColor; self.heading.numberOfLines = 0; self.heading.textAlignment = NSTextAlignmentCenter;
    self.detail = [UILabel new]; self.detail.font = [UIFont systemFontOfSize:15]; self.detail.textColor = OUMuted(); self.detail.numberOfLines = 0; self.detail.textAlignment = NSTextAlignmentCenter;
    self.rows = [UIStackView new]; self.rows.axis = UILayoutConstraintAxisVertical; self.rows.spacing = 9;

    // Progress bar (shown at the end).
    self.track = [UIView new]; self.track.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1]; self.track.layer.cornerRadius = 4; self.track.hidden = YES;
    self.fill = [UIView new]; self.fill.backgroundColor = OUViolet(); self.fill.layer.cornerRadius = 4; self.fill.translatesAutoresizingMaskIntoConstraints = NO;
    [self.track addSubview:self.fill];
    self.track.translatesAutoresizingMaskIntoConstraints = NO;
    self.fillWidth = [self.fill.widthAnchor constraintEqualToConstant:0];
    [NSLayoutConstraint activateConstraints:@[[self.track.heightAnchor constraintEqualToConstant:8], [self.fill.leadingAnchor constraintEqualToAnchor:self.track.leadingAnchor],
        [self.fill.topAnchor constraintEqualToAnchor:self.track.topAnchor], [self.fill.bottomAnchor constraintEqualToAnchor:self.track.bottomAnchor], self.fillWidth]];

    self.primary = [self button:YES]; self.secondary = [self button:NO];
    [self.primary addTarget:self action:@selector(primaryTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.secondary addTarget:self action:@selector(secondaryTapped) forControlEvents:UIControlEventTouchUpInside];
    self.pageDots = [UIStackView new]; self.pageDots.spacing = 6; self.pageDots.alignment = UIStackViewAlignmentCenter;

    UIScrollView *scroll = [UIScrollView new]; scroll.translatesAutoresizingMaskIntoConstraints = NO; scroll.showsVerticalScrollIndicator = NO; scroll.alwaysBounceVertical = NO;
    UIStackView *inner = [[UIStackView alloc] initWithArrangedSubviews:@[self.heading, self.detail, self.rows, self.track]];
    inner.axis = UILayoutConstraintAxisVertical; inner.spacing = 10; [inner setCustomSpacing:16 afterView:self.detail];
    inner.translatesAutoresizingMaskIntoConstraints = NO; [scroll addSubview:inner];
    UIStackView *bottom = [[UIStackView alloc] initWithArrangedSubviews:@[self.primary, self.secondary, self.pageDots]];
    bottom.axis = UILayoutConstraintAxisVertical; bottom.spacing = 8; bottom.alignment = UIStackViewAlignmentFill; bottom.translatesAutoresizingMaskIntoConstraints = NO;
    [self.pageDots.heightAnchor constraintEqualToConstant:12].active = YES;
    [self.card addSubview:scroll]; [self.card addSubview:bottom];
    UIStackView *top = [[UIStackView alloc] initWithArrangedSubviews:@[self.logo, self.brand]]; top.axis = UILayoutConstraintAxisVertical; top.spacing = 8; top.alignment = UIStackViewAlignmentCenter; top.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:top]; [self.view addSubview:self.card];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.logo.widthAnchor constraintEqualToConstant:76], [self.logo.heightAnchor constraintEqualToConstant:76],
        [top.topAnchor constraintEqualToAnchor:safe.topAnchor constant:16], [top.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.card.topAnchor constraintEqualToAnchor:top.bottomAnchor constant:14], [self.card.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [self.card.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16], [self.card.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-14],
        [scroll.topAnchor constraintEqualToAnchor:self.card.topAnchor constant:22], [scroll.leadingAnchor constraintEqualToAnchor:self.card.leadingAnchor constant:18],
        [scroll.trailingAnchor constraintEqualToAnchor:self.card.trailingAnchor constant:-18], [scroll.bottomAnchor constraintEqualToAnchor:bottom.topAnchor constant:-12],
        [bottom.leadingAnchor constraintEqualToAnchor:self.card.leadingAnchor constant:18], [bottom.trailingAnchor constraintEqualToAnchor:self.card.trailingAnchor constant:-18],
        [bottom.bottomAnchor constraintEqualToAnchor:self.card.bottomAnchor constant:-16],
        [inner.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor], [inner.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [inner.leadingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.leadingAnchor], [inner.trailingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.trailingAnchor]]];
    [self buildPages];
    [self showPage:0 animated:NO];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    for (CALayer *l in self.view.layer.sublayers) if ([l.name isEqualToString:@"glow"]) l.frame = self.view.bounds;
}

- (UIButton *)button:(BOOL)filled {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold]; b.layer.cornerRadius = 15; b.layer.cornerCurve = kCACornerCurveContinuous;
    [b.heightAnchor constraintEqualToConstant:filled ? 52 : 44].active = YES;
    if (filled) { b.backgroundColor = [UIColor colorWithRed:0.55 green:0.4 blue:0.98 alpha:1]; [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal]; }
    else { b.backgroundColor = UIColor.clearColor; [b setTitleColor:OUViolet() forState:UIControlStateNormal]; }
    return b;
}

// ---- the pages -----------------------------------------------------------------------------------------------------------------------------
- (void)buildPages {
    NSString *bio = MYBBiometryName();
    OUSItem *(^sw)(NSString *, NSString *, NSString *, int, BOOL) = ^OUSItem *(NSString *t, NSString *s, NSString *i, int b, BOOL on) { return [OUSItem title:t sub:s symbol:i kind:0 bit:b on:on]; };
    OUSItem *(^info)(NSString *, NSString *, NSString *) = ^OUSItem *(NSString *t, NSString *s, NSString *i) { return [OUSItem title:t sub:s symbol:i kind:2 bit:-1 on:YES]; };
    OUSItem *(^pick)(NSString *, NSString *, NSString *, int) = ^OUSItem *(NSString *t, NSString *s, NSString *i, int v) { OUSItem *x = [OUSItem title:t sub:s symbol:i kind:1 bit:-1 on:NO]; x.value = v; return x; };
    self.pages = @[
        @{@"kind":@"welcome", @"title":@"Set up your protection", @"detail":@"Choose what MYbloXX® One. switches on. It takes about a minute, and you can change every choice later in Settings."},
        @{@"title":@"Ads and trackers", @"detail":@"The main protection. It blocks ads and trackers on every app and website on this iPhone.", @"items":@[
            sw(@"Block ads and trackers", @"Recommended. Turn this off only if you want MYbloXX® One. installed with blocking switched off.", @"shield.lefthalf.filled", 0, YES),
            pick(@"Standard", @"Ads and trackers only. Nothing else is blocked.", @"checkmark.shield", 0),
            pick(@"Also block social networks", @"Adds Facebook, Instagram, TikTok, Snapchat, X, Reddit and similar. Those apps may not load.", @"person.2.slash", 1),
            pick(@"Also block adult sites", @"Adds a list of adult websites. No list can cover every site.", @"eye.slash", 2),
            sw(@"Ads inside apps", @"Removes ads from inside YouTube, Instagram, TikTok, SoundCloud, Reddit, X and other apps. Takes effect the next time an app opens.", @"rectangle.stack.badge.minus", 1, YES)]},
        @{@"title":@"Calls", @"detail":@"Stops scam and junk calls before they ring.", @"items":@[
            sw(@"Call blocking", @"Recommended. Blocks the numbers in the lists below.", @"phone.down.circle", 2, YES),
            sw(@"Known scammers", @"A built-in list of numbers known for scams.", @"exclamationmark.shield", 3, YES),
            sw(@"Community reports", @"Also blocks numbers that other people reported. Catches more, but can block a real number by mistake.", @"person.3", 4, NO),
            sw(@"Tell me when a call is blocked", @"Shows a small indicator each time.", @"bell.badge", 5, YES)]},
        @{@"title":@"Texts", @"detail":@"Filters scam and junk texts in Messages.", @"items":@[
            sw(@"Text filtering", @"Recommended. Moves scam and junk texts out of your way.", @"message.badge", 6, YES),
            sw(@"Tell me when a text is blocked", @"Shows a small indicator each time.", @"bell.badge", 7, YES)]},
        @{@"title":@"Phone and network", @"detail":@"A few extras that make MYbloXX® One. work better with the rest of your iPhone.", @"items":@[
            sw(@"Shield for supervision", @"Recommended. Lets MYbloXX® One. take over supervision so other tools cannot undo your protection. It is handed back when you remove it.", @"lock.shield", 10, YES),
            sw(@"Per-app network access", @"Adds a control to choose which apps may use Wi-Fi or cellular data.", @"antenna.radiowaves.left.and.right", 8, YES),
            sw(@"Keep Personal Hotspot active", @"Stops the hotspot from switching itself off.", @"personalhotspot", 9, YES),
            sw(@"Automatic updates", @"Keeps the block lists fresh, with no action from you.", @"arrow.triangle.2.circlepath", 11, YES)]},
        @{@"title":@"Always on, always locked", @"detail":[NSString stringWithFormat:@"These four are always on. They stay locked with %@, and you can use your passcode as a back-up in Settings.", bio], @"items":@[
            info(@"Private Calls", @"Calls and numbers only you can see.", @"phone.badge.checkmark"),
            info(@"Private Conversations", @"Hide whole conversations in Messages.", @"message.badge.filled.fill"),
            info(@"Private Album", @"A hidden album for photos and videos.", @"photo.on.rectangle.angled"),
            info(@"Recently Deleted privacy", @"Locks Recently Deleted in Photos.", @"trash.slash")]},
        @{@"kind":@"summary", @"title":@"Ready to install", @"detail":@"This is what will be switched on. Settings always lets you change it later."}];
}

- (NSArray<OUSItem *> *)allItems {
    NSMutableArray *all = [NSMutableArray array];
    for (NSDictionary *p in self.pages) for (OUSItem *x in p[@"items"] ?: @[]) [all addObject:x];
    return all;
}
- (BOOL)isOn:(int)bit { for (OUSItem *x in [self allItems]) if (x.kind == 0 && x.bit == bit) return x.on; return NO; }

- (unsigned long long)mask {
    unsigned long long m = 0;
    for (OUSItem *x in [self allItems]) if (x.kind == 0 && x.on) m |= (1ull << x.bit);
    m |= ((unsigned long long)(self.mode & 3)) << 16;
    return m;
}

- (void)showPage:(int)index animated:(BOOL)animated {
    self.page = index;
    void (^apply)(void) = ^{
        NSDictionary *p = self.pages[index]; NSString *kind = p[@"kind"];
        self.heading.text = p[@"title"]; self.detail.text = p[@"detail"];
        for (UIView *v in [self.rows.arrangedSubviews copy]) { [self.rows removeArrangedSubview:v]; [v removeFromSuperview]; }
        self.track.hidden = YES; self.rows.hidden = NO;
        if ([kind isEqualToString:@"welcome"]) {
            [self.primary setTitle:@"Use recommended settings" forState:UIControlStateNormal];
            [self.secondary setTitle:@"Customize" forState:UIControlStateNormal]; self.secondary.hidden = NO;
            [self addFeatureLine:@"Blocks ads, trackers and scam calls and texts" symbol:@"shield.lefthalf.filled"];
            [self addFeatureLine:@"Keeps your private items private" symbol:@"lock.fill"];
            [self addFeatureLine:@"You stay in control: every choice can be changed later" symbol:@"slider.horizontal.3"];
        } else if ([kind isEqualToString:@"summary"]) {
            [self.primary setTitle:@"Install with these settings" forState:UIControlStateNormal];
            [self.secondary setTitle:@"Back" forState:UIControlStateNormal]; self.secondary.hidden = NO;
            [self addSummary];
        } else {
            [self.primary setTitle:@"Continue" forState:UIControlStateNormal];
            [self.secondary setTitle:@"Back" forState:UIControlStateNormal]; self.secondary.hidden = NO;
            for (OUSItem *x in p[@"items"]) [self.rows addArrangedSubview:[self rowFor:x]];
        }
        [self rebuildDots]; [self refreshRows];
    };
    if (animated) [UIView transitionWithView:self.card duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve animations:apply completion:nil]; else apply();
}

- (void)rebuildDots {
    for (UIView *v in [self.pageDots.arrangedSubviews copy]) { [self.pageDots removeArrangedSubview:v]; [v removeFromSuperview]; }
    for (int i = 0; i < (int)self.pages.count; i++) {
        UIView *d = [UIView new]; d.layer.cornerRadius = 3; d.backgroundColor = i == self.page ? OUViolet() : [UIColor colorWithWhite:1 alpha:0.2];
        [d.widthAnchor constraintEqualToConstant:i == self.page ? 18 : 6].active = YES; [d.heightAnchor constraintEqualToConstant:6].active = YES;
        [self.pageDots addArrangedSubview:d];
    }
}

- (void)addFeatureLine:(NSString *)text symbol:(NSString *)symbol {
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]]; icon.tintColor = OUViolet(); icon.contentMode = UIViewContentModeScaleAspectFit;
    [icon.widthAnchor constraintEqualToConstant:28].active = YES;
    UILabel *l = [UILabel new]; l.text = text; l.textColor = UIColor.whiteColor; l.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium]; l.numberOfLines = 0;
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[icon, l]]; row.spacing = 12; row.alignment = UIStackViewAlignmentCenter;
    row.layoutMargins = UIEdgeInsetsMake(12, 14, 12, 14); row.layoutMarginsRelativeArrangement = YES;
    row.backgroundColor = [UIColor colorWithWhite:1 alpha:0.05]; row.layer.cornerRadius = 14;
    [self.rows addArrangedSubview:row];
}

- (void)addSummary {
    NSMutableArray<NSString *> *on = [NSMutableArray array], *off = [NSMutableArray array];
    NSString *protection = [self isOn:0] ? (self.mode == 1 ? @"Block ads and trackers, and social networks" : self.mode == 2 ? @"Block ads and trackers, and adult sites" : @"Block ads and trackers") : nil;
    if (protection) [on addObject:protection]; else [off addObject:@"Block ads and trackers"];
    NSDictionary *names = @{@1:@"Ads inside apps", @2:@"Call blocking", @3:@"Known scammers", @4:@"Community reports", @5:@"Call alerts", @6:@"Text filtering", @7:@"Text alerts", @8:@"Per-app network access", @9:@"Keep Personal Hotspot active", @10:@"Shield for supervision", @11:@"Automatic updates"};
    for (int b = 1; b <= 11; b++) { if (![self isOn:b]) { [off addObject:names[@(b)]]; } else [on addObject:names[@(b)]]; }
    [on addObject:@"Private Calls, Conversations, Album and Recently Deleted (always on)"];
    [self addSummaryBlock:@"On" items:on symbol:@"checkmark.circle.fill" tint:OUViolet()];
    if (off.count) [self addSummaryBlock:@"Off" items:off symbol:@"minus.circle" tint:OUMuted()];
}
- (void)addSummaryBlock:(NSString *)title items:(NSArray<NSString *> *)items symbol:(NSString *)symbol tint:(UIColor *)tint {
    UILabel *h = [UILabel new]; h.text = title.uppercaseString; h.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]; h.textColor = OUMuted();
    [self.rows addArrangedSubview:h];
    for (NSString *t in items) {
        UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]]; icon.tintColor = tint; [icon.widthAnchor constraintEqualToConstant:22].active = YES; icon.contentMode = UIViewContentModeScaleAspectFit;
        UILabel *l = [UILabel new]; l.text = t; l.textColor = UIColor.whiteColor; l.font = [UIFont systemFontOfSize:15]; l.numberOfLines = 0;
        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[icon, l]]; row.spacing = 10; row.alignment = UIStackViewAlignmentTop;
        [self.rows addArrangedSubview:row];
    }
}

- (UIView *)rowFor:(OUSItem *)x {
    UIControl *row = [UIControl new];
    row.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06]; row.layer.cornerRadius = 16; row.layer.cornerCurve = kCACornerCurveContinuous; row.layer.borderWidth = 1; row.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.07].CGColor;
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:x.symbol]]; icon.tintColor = OUViolet(); icon.contentMode = UIViewContentModeScaleAspectFit; icon.translatesAutoresizingMaskIntoConstraints = NO; icon.tag = 11;
    UILabel *t = [UILabel new]; t.text = x.title; t.textColor = UIColor.whiteColor; t.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold]; t.numberOfLines = 0;
    UILabel *s = [UILabel new]; s.text = x.sub; s.textColor = OUMuted(); s.font = [UIFont systemFontOfSize:13]; s.numberOfLines = 0;
    UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[t, s]]; text.axis = UILayoutConstraintAxisVertical; text.spacing = 2; text.userInteractionEnabled = NO; text.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:icon]; [row addSubview:text];
    NSMutableArray *cs = [NSMutableArray arrayWithArray:@[
        [icon.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:14], [icon.topAnchor constraintEqualToAnchor:row.topAnchor constant:15],
        [icon.widthAnchor constraintEqualToConstant:26], [icon.heightAnchor constraintEqualToConstant:26],
        [text.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:12], [text.topAnchor constraintEqualToAnchor:row.topAnchor constant:12], [text.bottomAnchor constraintEqualToAnchor:row.bottomAnchor constant:-12]]];
    if (x.kind == 0) {
        UISwitch *sw = [UISwitch new]; sw.onTintColor = [UIColor colorWithRed:0.55 green:0.4 blue:0.98 alpha:1]; sw.on = x.on; sw.tag = 10; sw.translatesAutoresizingMaskIntoConstraints = NO;
        [sw addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged]; [row addSubview:sw];
        [cs addObjectsFromArray:@[[sw.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-14], [sw.centerYAnchor constraintEqualToAnchor:row.centerYAnchor], [text.trailingAnchor constraintEqualToAnchor:sw.leadingAnchor constant:-12]]];
        objc_setAssociatedObject(sw, &OUItemKey, x, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [row addTarget:self action:@selector(rowTapped:) forControlEvents:UIControlEventTouchUpInside];
    } else if (x.kind == 1) {
        UIImageView *mark = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"circle"]]; mark.tag = 12; mark.tintColor = OUViolet(); mark.translatesAutoresizingMaskIntoConstraints = NO; [row addSubview:mark];
        [cs addObjectsFromArray:@[[mark.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-14], [mark.centerYAnchor constraintEqualToAnchor:row.centerYAnchor], [mark.widthAnchor constraintEqualToConstant:24], [mark.heightAnchor constraintEqualToConstant:24], [text.trailingAnchor constraintEqualToAnchor:mark.leadingAnchor constant:-12]]];
        [row addTarget:self action:@selector(rowTapped:) forControlEvents:UIControlEventTouchUpInside];
    } else {
        [cs addObject:[text.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-14]];
    }
    [NSLayoutConstraint activateConstraints:cs];
    objc_setAssociatedObject(row, &OUItemKey, x, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return row;
}

- (OUSItem *)itemOf:(UIView *)v { return objc_getAssociatedObject(v, &OUItemKey); }
- (void)switchChanged:(UISwitch *)sw { OUSItem *x = [self itemOf:sw]; x.on = sw.on; [self refreshRows]; }
- (void)rowTapped:(UIControl *)row {
    OUSItem *x = [self itemOf:row]; if (!x) return;
    UIImpactFeedbackGenerator *haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight]; [haptic impactOccurred];
    if (x.kind == 0) { x.on = !x.on; UISwitch *sw = [row viewWithTag:10]; [sw setOn:x.on animated:YES]; }
    else if (x.kind == 1) self.mode = x.value;
    [self refreshRows];
}
// Rows that depend on another: the blocking mode only matters while protection is on, community reports and the scammers list only while call blocking is on.
- (void)refreshRows {
    BOOL protection = [self isOn:0], calls = [self isOn:2];
    for (UIView *v in self.rows.arrangedSubviews) {
        OUSItem *x = [self itemOf:v]; if (!x) continue;
        BOOL enabled = YES;
        if (x.kind == 1) { enabled = protection; UIImageView *m = [v viewWithTag:12]; m.image = [UIImage systemImageNamed:(x.value == self.mode) ? @"largecircle.fill.circle" : @"circle"]; }
        if (x.kind == 0 && (x.bit == 3 || x.bit == 4 || x.bit == 5)) enabled = calls;
        v.alpha = enabled || x.kind == 2 ? 1 : 0.4; v.userInteractionEnabled = enabled || x.kind == 2;
        UISwitch *sw = [v viewWithTag:10]; if (sw) sw.enabled = enabled;
    }
}

// ---- buttons ------------------------------------------------------------------------------------------------------------------------------
- (void)primaryTapped {
    if (self.applying) return;
    NSString *kind = self.pages[self.page][@"kind"];
    if ([kind isEqualToString:@"welcome"]) { [self answer:(1ull << 31)]; return; }   // recommended: nothing to choose
    if ([kind isEqualToString:@"summary"]) { [self answer:[self mask]]; return; }
    [self showPage:self.page + 1 animated:YES];
}
- (void)secondaryTapped {
    if (self.applying) return;
    NSString *kind = self.pages[self.page][@"kind"];
    if ([kind isEqualToString:@"welcome"]) { [self showPage:1 animated:YES]; return; }
    if (self.page > 0) [self showPage:self.page - 1 animated:YES];
}

// ---- answer and progress ------------------------------------------------------------------------------------------------------------------
- (void)begin {
    if (self.started) return;
    self.started = YES;
    notify_post(OUS_SHOWN);
    // Watch the progress the installer reports once the choices are in.
    notify_register_dispatch(OUS_PROGRESS, &_progressToken, dispatch_get_main_queue(), ^(int token) {
        uint64_t state = 0; notify_get_state(token, &state);
        [self showProgress:(int)state];
    });
}

- (void)answer:(unsigned long long)mask {
    self.applying = YES;
    if (notify_register_check(OUS_ANSWER, &_answerToken) == NOTIFY_STATUS_OK) {
        notify_set_state(_answerToken, mask | (1ull << 30));   // bit 30: "answered"
        notify_post(OUS_ANSWER);
    }
    [self showProgress:2];
}

- (void)showProgress:(int)percent {
    if (percent < 0) percent = 0; if (percent > 100) percent = 100;
    self.applying = YES;
    if (self.track.hidden) {
        self.heading.text = @"Setting things up"; self.detail.text = @"Please keep this screen open.";
        for (UIView *v in [self.rows.arrangedSubviews copy]) { [self.rows removeArrangedSubview:v]; [v removeFromSuperview]; }
        self.rows.hidden = YES; self.track.hidden = NO; self.primary.hidden = YES; self.secondary.hidden = YES;
        self.pageDots.hidden = YES;
    }
    [self.view layoutIfNeeded];
    CGFloat width = MAX(self.track.bounds.size.width, 1) * percent / 100.0;
    self.fillWidth.constant = width;
    [UIView animateWithDuration:0.4 animations:^{ [self.view layoutIfNeeded]; }];
    if (percent >= 100 && !self.finished) {
        self.finished = YES;
        self.heading.text = @"All set"; self.detail.text = @"Returning to the installer.";
        UIImageView *check = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle.fill"]]; check.tintColor = OUViolet(); check.contentMode = UIViewContentModeScaleAspectFit;
        [check.heightAnchor constraintEqualToConstant:56].active = YES;
        self.rows.hidden = NO; [self.rows addArrangedSubview:check];
        UINotificationFeedbackGenerator *haptic = [UINotificationFeedbackGenerator new]; [haptic notificationOccurred:UINotificationFeedbackTypeSuccess];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self returnToInstaller]; });
    }
}

// Back to the package manager that is installing: the first of these that is installed.
- (void)returnToInstaller {
    void *handle = dlopen("/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices", RTLD_LAZY);
    typedef int (*Launch)(CFStringRef, Boolean);
    Launch launch = handle ? (Launch)dlsym(handle, "SBSLaunchApplicationWithIdentifier") : NULL;
    if (!launch) return;
    for (NSString *bundle in @[@"org.coolstar.SileoStore", @"xyz.willy.Zebra", @"com.saurik.Cydia", @"me.apptapp.installer"]) {
        if (launch((__bridge CFStringRef)bundle, NO) == 0) return;
    }
}
@end
