#import "OUSetup.h"
#import <notify.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import "../Shared/MBXBiometry.h"
#import "../Shared/MBXClearBlur.h"

// Choices travel to the helper as one number (see Helper/MBXSetupFlow.inc): bit 0 protection, 1 in-app ads, 2 call screening, 3 known scammers,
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
static UIColor *OUViolet(void) { return [UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1]; }
static UIColor *OUMuted(void) { return [UIColor colorWithRed:0.52 green:0.57 blue:0.66 alpha:1]; }

// One row of a page. kind: 0 switch, 1 choice (one of a group), 2 plain information.
@interface OUSItem : NSObject
@property (nonatomic, copy) NSString *title, *sub, *symbol;
@property (nonatomic, assign) int kind, bit, group, value;   // bit for switches; group + value for choices
@property (nonatomic, strong) NSArray<NSNumber *> *extra;      // more bits that this one switch also sets
@property (nonatomic, assign) BOOL hidden;                      // counted with its default but not shown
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
    // The tour's look: a dark, see-through ground (the installer stays visible, blurred, underneath), a soft violet glow, the logo on top and one card.
    if (self.overlay) {
        self.view.backgroundColor = UIColor.clearColor;   // exactly the tour: the screen behind, clearly blurred, under a light violet-black tint
        UIVisualEffectView *back = MBXGlassBlurView(MBXBlurBackdrop); back.frame = self.view.bounds; back.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight; back.userInteractionEnabled = NO;
        UIView *dim = [[UIView alloc] initWithFrame:back.bounds]; dim.backgroundColor = MBXGlassInk(0.22); dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight; [back.contentView addSubview:dim];
        [self.view insertSubview:back atIndex:0];
    } else self.view.backgroundColor = [UIColor colorWithRed:0.015 green:0.015 blue:0.04 alpha:1];
    UIImage *icon = self.brandImage ?: [UIImage imageNamed:@"AppIcon60x60"];
    self.logo = [[UIImageView alloc] initWithImage:icon];
    self.logo.layer.cornerRadius = 11; self.logo.clipsToBounds = YES; self.logo.layer.cornerCurve = kCACornerCurveContinuous;
    self.logo.translatesAutoresizingMaskIntoConstraints = NO;
    self.brand = [UILabel new]; self.brand.textAlignment = NSTextAlignmentLeft;
    self.brand.attributedText = [[NSAttributedString alloc] initWithString:@"MYbloXX® One." attributes:@{NSKernAttributeName:@1.2, NSFontAttributeName:[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold], NSForegroundColorAttributeName:OUViolet()}];

    self.card = [UIView new];
    self.card.backgroundColor = UIColor.clearColor; self.card.layer.cornerRadius = 28;
    { UIVisualEffectView *glass = MBXGlassBlurView(MBXBlurPanel); glass.userInteractionEnabled = NO; glass.clipsToBounds = YES; glass.layer.cornerRadius = 28; glass.layer.cornerCurve = kCACornerCurveContinuous; glass.frame = CGRectMake(0, 0, 400, 400); glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
      MBXGlassFinish(glass, 0.62);
      [self.card insertSubview:glass atIndex:0]; }
    self.card.layer.cornerRadius = 28; self.card.layer.cornerCurve = kCACornerCurveContinuous;
    self.card.translatesAutoresizingMaskIntoConstraints = NO;

    self.heading = [UILabel new]; self.heading.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold]; { UIFontDescriptor *rounded = [self.heading.font.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded]; if (rounded) self.heading.font = [UIFont fontWithDescriptor:rounded size:22]; } self.heading.textColor = UIColor.whiteColor; self.heading.numberOfLines = 0; self.heading.textAlignment = NSTextAlignmentLeft;
    self.detail = [UILabel new]; self.detail.font = [UIFont systemFontOfSize:15]; self.detail.textColor = [UIColor colorWithWhite:1 alpha:0.68]; self.detail.numberOfLines = 0; self.detail.textAlignment = NSTextAlignmentLeft;
    self.rows = [UIStackView new]; self.rows.axis = UILayoutConstraintAxisVertical; self.rows.spacing = 9;

    // Progress bar (shown at the end).
    self.track = [UIView new]; self.track.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1]; self.track.layer.cornerRadius = 5; self.track.hidden = YES;
    self.fill = [UIView new]; self.fill.backgroundColor = OUViolet(); self.fill.layer.cornerRadius = 5; self.fill.translatesAutoresizingMaskIntoConstraints = NO;
    [self.track addSubview:self.fill];
    self.track.translatesAutoresizingMaskIntoConstraints = NO;
    self.fillWidth = [self.fill.widthAnchor constraintEqualToConstant:0];
    [NSLayoutConstraint activateConstraints:@[[self.track.heightAnchor constraintEqualToConstant:10], [self.fill.leadingAnchor constraintEqualToAnchor:self.track.leadingAnchor],
        [self.fill.topAnchor constraintEqualToAnchor:self.track.topAnchor], [self.fill.bottomAnchor constraintEqualToAnchor:self.track.bottomAnchor], self.fillWidth]];

    self.primary = [self button:YES]; self.secondary = [self button:NO];
    [self.primary addTarget:self action:@selector(primaryTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.secondary addTarget:self action:@selector(secondaryTapped) forControlEvents:UIControlEventTouchUpInside];
    self.pageDots = [UIStackView new]; self.pageDots.spacing = 3; self.pageDots.distribution = UIStackViewDistributionFillEqually; self.pageDots.alignment = UIStackViewAlignmentCenter;

    UIScrollView *scroll = [UIScrollView new]; scroll.translatesAutoresizingMaskIntoConstraints = NO; scroll.showsVerticalScrollIndicator = NO; scroll.alwaysBounceVertical = NO;
    UIStackView *inner = [[UIStackView alloc] initWithArrangedSubviews:@[self.heading, self.detail, self.rows, self.track]];
    inner.axis = UILayoutConstraintAxisVertical; inner.spacing = 10; [inner setCustomSpacing:16 afterView:self.detail];
    inner.translatesAutoresizingMaskIntoConstraints = NO; [scroll addSubview:inner];
    UIStackView *bottom = [[UIStackView alloc] initWithArrangedSubviews:@[self.primary, self.secondary, self.pageDots]];
    bottom.axis = UILayoutConstraintAxisVertical; bottom.spacing = 8; bottom.alignment = UIStackViewAlignmentFill; bottom.translatesAutoresizingMaskIntoConstraints = NO;
    [self.pageDots.heightAnchor constraintEqualToConstant:14].active = YES;
    [self.card addSubview:scroll]; [self.card addSubview:bottom];
    UIStackView *top = [[UIStackView alloc] initWithArrangedSubviews:@[self.logo, self.brand]]; top.axis = UILayoutConstraintAxisHorizontal; top.spacing = 9; top.alignment = UIStackViewAlignmentCenter; top.translatesAutoresizingMaskIntoConstraints = NO;
    [self.card addSubview:top];
    [self.view addSubview:self.card];
    NSLayoutConstraint *fit = [scroll.heightAnchor constraintEqualToAnchor:inner.heightAnchor]; fit.priority = 750;   // the card is only as tall as its content, and scrolls when that is more than the screen
    [NSLayoutConstraint activateConstraints:@[
        [self.logo.widthAnchor constraintEqualToConstant:30], [self.logo.heightAnchor constraintEqualToConstant:30],
        [self.card.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:10], [self.card.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-10],
        [self.card.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-(MAX(MBXScreenBottomInset(), 24) + 4)],
        [self.card.topAnchor constraintGreaterThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:24],
        [top.topAnchor constraintEqualToAnchor:self.card.topAnchor constant:18], [top.leadingAnchor constraintEqualToAnchor:self.card.leadingAnchor constant:20],
        [scroll.topAnchor constraintEqualToAnchor:top.bottomAnchor constant:12], [scroll.leadingAnchor constraintEqualToAnchor:self.card.leadingAnchor constant:18],
        [scroll.trailingAnchor constraintEqualToAnchor:self.card.trailingAnchor constant:-18], [scroll.bottomAnchor constraintEqualToAnchor:bottom.topAnchor constant:-14], fit,
        [bottom.leadingAnchor constraintEqualToAnchor:self.card.leadingAnchor constant:18], [bottom.trailingAnchor constraintEqualToAnchor:self.card.trailingAnchor constant:-18],
        [bottom.bottomAnchor constraintEqualToAnchor:self.card.bottomAnchor constant:-16],
        [inner.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor], [inner.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [inner.leadingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.leadingAnchor], [inner.trailingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.trailingAnchor]]];
    [self buildPages];
    [self showPage:0 animated:NO];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
}

- (UIButton *)button:(BOOL)filled {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold]; b.layer.cornerRadius = filled ? 23 : 18; b.layer.cornerCurve = kCACornerCurveContinuous;
    [b.heightAnchor constraintEqualToConstant:filled ? 46 : 36].active = YES; MBXPressable(b);
    if (filled) { b.backgroundColor = [UIColor colorWithRed:0.608 green:0.42 blue:0.859 alpha:1]; [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal]; }
    else { b.backgroundColor = UIColor.clearColor; [b setTitleColor:[UIColor colorWithWhite:1 alpha:0.62] forState:UIControlStateNormal]; }
    return b;
}

// ---- the pages -----------------------------------------------------------------------------------------------------------------------------
- (void)buildPages {
    NSString *bio = MBXBiometryName();
    OUSItem *(^sw)(NSString *, NSString *, NSString *, int, BOOL) = ^OUSItem *(NSString *t, NSString *s, NSString *i, int b, BOOL on) { return [OUSItem title:t sub:s symbol:i kind:0 bit:b on:on]; };
    OUSItem *(^info)(NSString *, NSString *, NSString *) = ^OUSItem *(NSString *t, NSString *s, NSString *i) { return [OUSItem title:t sub:s symbol:i kind:2 bit:-1 on:YES]; };
    OUSItem *(^pair)(void) = ^OUSItem *{ OUSItem *x = [OUSItem title:@"Redirect Protection" sub:@"Standard asks before an app opens the App Store on its own. Advanced also asks before apps open other apps." symbol:@"arrow.triangle.branch" kind:3 bit:28 on:YES]; x.extra = @[@29]; return x; };
    OUSItem *(^quiet)(int, BOOL) = ^OUSItem *(int b, BOOL on) { OUSItem *x = [OUSItem title:@"" sub:@"" symbol:@"circle" kind:0 bit:b on:on]; x.hidden = YES; return x; };
    OUSItem *(^multi)(NSString *, NSString *, NSString *, int, NSArray *, BOOL) = ^OUSItem *(NSString *t, NSString *s2, NSString *i, int b, NSArray *more, BOOL on) { OUSItem *x = sw(t, s2, i, b, on); x.extra = more; return x; };
    self.pages = @[
        @{@"kind":@"welcome", @"title":@"Set Up Your Protection", @"detail":@"Pick what to switch on. You can change all of it later."},
        @{@"title":@"Ad Blocking", @"detail":@"Blocks ads and trackers in every app and website.", @"items":@[
            sw(@"Ad Blocking", @"Recommended.", @"shield.lefthalf.filled", 0, YES),
            sw(@"blockAdSense", @"Recommended. Blocks more ads. It can stop Facebook and Messenger from signing in.", @"nosign", 19, YES),
            sw(@"Ads Inside Apps", @"Removes ads inside popular apps.", @"rectangle.stack.badge.minus", 1, YES),
            sw(@"Automatic Updates", @"Keeps your blocking rules up to date.", @"arrow.triangle.2.circlepath", 11, YES)]},
        @{@"title":@"More Blocking", @"detail":@"Optional. Add any of these to Default blocking.", @"items":@[
            sw(@"noSocials", @"Blocks social networks.", @"person.2.slash", 21, NO),
            sw(@"noXXX", @"Also blocks adult websites.", @"eye.slash", 22, NO),
            sw(@"noApple", @"Blocks Apple services. Apple ID and iCloud may stop working.", @"apple.logo", 20, NO),
            sw(@"allowY!", @"Keeps Yahoo! working.", @"y.circle", 18, NO)]},
        @{@"title":@"Browser Protection", @"detail":@"Keeps your browser clean and in your control.", @"items":@[
            sw(@"Block Pop-Ups", @"Stops pop-up windows in your browser.", @"rectangle.on.rectangle.slash", 27, YES),
            pair(),
            multi(@"Cleaner Websites", @"Hides cookie notices, app banners, chat bubbles and sign-up pop-ups.", @"sparkles", 23, @[@24, @25, @26], YES)]},
        @{@"title":@"Calls and Texts", @"detail":@"Stops scam and junk calls and texts.", @"items":@[
            multi(@"Call Blocking", @"Recommended. Blocks known scammers.", @"phone.down.circle", 2, @[@3, @4], YES),
            sw(@"Text Blocking", @"Recommended. Moves scam texts out of your way.", @"message.badge", 6, YES),
            multi(@"Notify Me", @"Shows a small alert when a call or text is blocked.", @"bell.badge", 5, @[@7], YES)]},
        @{@"title":@"Phone and Network", @"detail":@"Protects the rest of your iPhone.", @"items":@[
            sw(@"Shield for Supervision", @"Recommended. Keeps other tools from undoing your protection.", @"lock.shield", 10, YES),
            quiet(8, YES), quiet(9, YES), quiet(12, YES), quiet(13, YES), quiet(14, YES)]},
        @{@"title":@"Always On and Locked", @"detail":[NSString stringWithFormat:@"These stay on and open with %@.", bio], @"items":@[
            info(@"Private Calls", @"Tap the Recents title in Phone five times.", @"phone.badge.checkmark"),
            info(@"Private Messages", @"Tap the Messages title in Messages five times.", @"message.badge.filled.fill"),
            info(@"Private Album", @"Tap the Albums title in Photos five times.", @"photo.on.rectangle.angled"),
            info(@"Recently Deleted", @"Tap its title in Photos five times.", @"trash.slash")]},
        @{@"kind":@"summary", @"title":@"Ready to Install", @"detail":@"Tap Install to switch these on."}];
}

- (NSArray<OUSItem *> *)allItems {
    NSMutableArray *all = [NSMutableArray array];
    for (NSDictionary *p in self.pages) for (OUSItem *x in p[@"items"] ?: @[]) [all addObject:x];
    return all;
}
- (BOOL)isOn:(int)bit { for (OUSItem *x in [self allItems]) if ((x.kind == 0 || x.kind == 3) && x.bit == bit) return x.on; return NO; }

- (unsigned long long)mask {
    unsigned long long m = 0;
    for (OUSItem *x in [self allItems]) {
        if (x.kind == 3) { m |= (1ull << x.bit) & (x.on ? ~0ull : 0ull); if (x.on && x.value == 1) m |= (1ull << 29); continue; }
        if (x.kind != 0 || !x.on) continue;
        m |= (1ull << x.bit);
        for (NSNumber *e in x.extra) m |= (1ull << e.intValue);
    }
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
            [self.primary setTitle:@"Use Recommended Settings" forState:UIControlStateNormal];
            [self.secondary setTitle:@"Customize" forState:UIControlStateNormal]; self.secondary.hidden = NO;
            [self addFeatureLine:@"Blocks ads, trackers and scam calls and texts." symbol:@"shield.lefthalf.filled"];
            [self addFeatureLine:@"Keeps your private items private." symbol:@"lock.fill"];
        } else if ([kind isEqualToString:@"summary"]) {
            [self.primary setTitle:@"Install With These Settings" forState:UIControlStateNormal];
            [self.secondary setTitle:@"Back" forState:UIControlStateNormal]; self.secondary.hidden = NO;
            [self addSummary];
        } else {
            [self.primary setTitle:@"Continue" forState:UIControlStateNormal];
            [self.secondary setTitle:@"Back" forState:UIControlStateNormal]; self.secondary.hidden = NO;
            for (OUSItem *x in p[@"items"]) if (!x.hidden) [self.rows addArrangedSubview:[self rowFor:x]];
        }
        [self rebuildDots]; [self refreshRows];
        if (animated) MBXStagger(self.rows.arrangedSubviews, 0.04);
    };
    if (animated) [UIView transitionWithView:self.card duration:0.22 options:UIViewAnimationOptionTransitionCrossDissolve animations:apply completion:nil]; else apply();
}

- (void)rebuildDots {
    for (UIView *v in [self.pageDots.arrangedSubviews copy]) { [self.pageDots removeArrangedSubview:v]; [v removeFromSuperview]; }
    for (int i = 0; i < (int)self.pages.count; i++) {
        UIView *d = [UIView new]; d.layer.cornerRadius = 2; d.backgroundColor = i <= self.page ? OUViolet() : [UIColor colorWithWhite:1 alpha:0.16];
        [d.heightAnchor constraintEqualToConstant:4].active = YES;
        [self.pageDots addArrangedSubview:d];
    }
}

- (void)addFeatureLine:(NSString *)text symbol:(NSString *)symbol {
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]]; icon.tintColor = OUViolet(); icon.contentMode = UIViewContentModeScaleAspectFit;
    [icon.widthAnchor constraintEqualToConstant:28].active = YES;
    UILabel *l = [UILabel new]; l.text = text; l.textColor = UIColor.whiteColor; l.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium]; l.numberOfLines = 0;
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[icon, l]]; row.spacing = 12; row.alignment = UIStackViewAlignmentCenter;
    row.layoutMargins = UIEdgeInsetsMake(12, 14, 12, 14); row.layoutMarginsRelativeArrangement = YES;
    row.backgroundColor = [UIColor colorWithWhite:1 alpha:0.07]; row.layer.cornerRadius = 16;
    [self.rows addArrangedSubview:row];
}

- (void)addSummary {
    UIStackView *box = [UIStackView new]; box.axis = UILayoutConstraintAxisVertical; box.spacing = 11;
    box.layoutMargins = UIEdgeInsetsMake(14, 16, 14, 16); box.layoutMarginsRelativeArrangement = YES; box.backgroundColor = [UIColor colorWithWhite:0 alpha:0.28]; box.layer.cornerRadius = 18; box.layer.cornerCurve = kCACornerCurveContinuous;
    for (OUSItem *x in [self allItems]) {
        if (x.hidden || x.kind == 2) continue;
        BOOL on = x.on; NSString *state = on ? @"On" : @"Off"; NSString *name = x.title;
        if (x.kind == 3) { state = !on ? @"Off" : (x.value == 1 ? @"Advanced" : @"Standard"); }
        UILabel *l = [UILabel new]; l.text = name; l.textColor = on ? UIColor.whiteColor : [UIColor colorWithWhite:1 alpha:0.5]; l.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        UILabel *r = [UILabel new]; r.text = state; r.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold]; r.textColor = on ? OUViolet() : OUMuted(); r.textAlignment = NSTextAlignmentRight; [r setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        UIStackView *line = [[UIStackView alloc] initWithArrangedSubviews:@[l, r]]; line.spacing = 10;
        [box addArrangedSubview:line];
    }
    [self.rows addArrangedSubview:box];
}

- (UIView *)rowFor:(OUSItem *)x {
    if (x.kind == 3) return [self pairRowFor:x];
    UIControl *row = [UIControl new];
    row.backgroundColor = [UIColor colorWithWhite:1 alpha:0.07]; row.layer.cornerRadius = 16; row.layer.cornerCurve = kCACornerCurveContinuous;
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:x.symbol]]; icon.tintColor = OUViolet(); icon.contentMode = UIViewContentModeScaleAspectFit; icon.translatesAutoresizingMaskIntoConstraints = NO; icon.tag = 11;
    UILabel *t = [UILabel new]; t.text = x.title; t.textColor = UIColor.whiteColor; t.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]; t.numberOfLines = 0;
    UILabel *s = [UILabel new]; s.text = x.sub; s.textColor = [UIColor colorWithWhite:1 alpha:0.58]; s.font = [UIFont systemFontOfSize:12.5]; s.numberOfLines = 0;
    UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[t, s]]; text.axis = UILayoutConstraintAxisVertical; text.spacing = 2; text.userInteractionEnabled = NO; text.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:icon]; [row addSubview:text];
    NSMutableArray *cs = [NSMutableArray arrayWithArray:@[
        [icon.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:14], [icon.topAnchor constraintEqualToAnchor:row.topAnchor constant:13],
        [icon.widthAnchor constraintEqualToConstant:24], [icon.heightAnchor constraintEqualToConstant:24],
        [text.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:12], [text.topAnchor constraintEqualToAnchor:row.topAnchor constant:10], [text.bottomAnchor constraintEqualToAnchor:row.bottomAnchor constant:-10]]];
    if (x.kind == 0) {
        UISwitch *sw = [UISwitch new]; sw.onTintColor = [UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1]; sw.on = x.on; sw.tag = 10; sw.translatesAutoresizingMaskIntoConstraints = NO;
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

// Standard and Advanced as two buttons. Picking one switches the other off. Tapping the picked one turns protection off.
- (UIView *)pairRowFor:(OUSItem *)x {
    UILabel *t = [UILabel new]; t.text = x.title; t.textColor = UIColor.whiteColor; t.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    UILabel *s2 = [UILabel new]; s2.text = x.sub; s2.textColor = [UIColor colorWithWhite:1 alpha:0.58]; s2.font = [UIFont systemFontOfSize:12.5]; s2.numberOfLines = 0;
    UIStackView *buttons = [UIStackView new]; buttons.spacing = 8; buttons.distribution = UIStackViewDistributionFillEqually;
    for (int i = 0; i < 2; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom]; b.tag = 100 + i; [b setTitle:i == 0 ? @"Standard" : @"Advanced" forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightSemibold]; b.layer.cornerRadius = 15; b.layer.cornerCurve = kCACornerCurveContinuous; [b.heightAnchor constraintEqualToConstant:40].active = YES; MBXPressable(b);
        [b addTarget:self action:@selector(pairTapped:) forControlEvents:UIControlEventTouchUpInside];
        [buttons addArrangedSubview:b];
    }
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[t, s2, buttons]]; row.axis = UILayoutConstraintAxisVertical; row.spacing = 6; [row setCustomSpacing:10 afterView:s2];
    row.layoutMargins = UIEdgeInsetsMake(12, 14, 14, 14); row.layoutMarginsRelativeArrangement = YES; row.backgroundColor = [UIColor colorWithWhite:1 alpha:0.07]; row.layer.cornerRadius = 16; row.layer.cornerCurve = kCACornerCurveContinuous;
    objc_setAssociatedObject(row, &OUItemKey, x, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return row;
}
- (void)pairTapped:(UIButton *)b {
    UIView *row = b.superview; while (row && ![self itemOf:row]) row = row.superview;
    OUSItem *x = [self itemOf:row]; if (!x) return;
    int pick = (int)b.tag - 100;
    if (x.on && x.value == pick) x.on = NO; else { x.on = YES; x.value = pick; }
    UIImpactFeedbackGenerator *haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight]; [haptic impactOccurred];
    [self refreshRows];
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
    for (UIView *v in self.rows.arrangedSubviews) {
        OUSItem *x = [self itemOf:v]; if (!x) continue;
        if (x.kind == 3) {
            for (int i = 0; i < 2; i++) {
                UIButton *b = [v viewWithTag:100 + i]; BOOL picked = x.on && x.value == i;
                b.backgroundColor = picked ? [UIColor colorWithRed:0.608 green:0.42 blue:0.859 alpha:1] : [UIColor colorWithWhite:1 alpha:0.08];
                [b setTitleColor:picked ? UIColor.whiteColor : [UIColor colorWithWhite:1 alpha:0.4] forState:UIControlStateNormal];
            }
        }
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
        self.heading.text = @"Setting Things Up..."; self.detail.text = @"Please keep this screen open.";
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
        self.heading.text = @"All Set"; self.detail.text = @"Returning to the installer...";
        UIImageView *check = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle.fill"]]; check.tintColor = OUViolet(); check.contentMode = UIViewContentModeScaleAspectFit;
        [check.heightAnchor constraintEqualToConstant:56].active = YES;
        self.rows.hidden = NO; [self.rows addArrangedSubview:check];
        UINotificationFeedbackGenerator *haptic = [UINotificationFeedbackGenerator new]; [haptic notificationOccurred:UINotificationFeedbackTypeSuccess];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self returnToInstaller]; });
    }
}

// Back to the package manager that is installing: the first of these that is installed.
- (void)returnToInstaller {
    if (self.onFinish) { self.onFinish(); return; }   // shown over the installer by SpringBoard: just fade away, the installer is already underneath
    void *handle = dlopen("/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices", RTLD_LAZY);
    typedef int (*Launch)(CFStringRef, Boolean);
    Launch launch = handle ? (Launch)dlsym(handle, "SBSLaunchApplicationWithIdentifier") : NULL;
    if (!launch) return;
    for (NSString *bundle in @[@"org.coolstar.SileoStore", @"xyz.willy.Zebra", @"com.saurik.Cydia", @"me.apptapp.installer"]) {
        if (launch((__bridge CFStringRef)bundle, NO) == 0) return;
    }
}
@end
