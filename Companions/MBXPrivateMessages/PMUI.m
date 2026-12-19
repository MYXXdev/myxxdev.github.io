#import "PMUI.h"
#import "PMCore.h"
#import <LocalAuthentication/LocalAuthentication.h>
#import "../MBXPrivatePhotos/PrivateUI.h"
#import "../../Shared/MBXClearBlur.h"
#import "../../Shared/MBXConnectivity.h"
#import "../../Shared/MBXMessageFirewallStore.h"
#import <notify.h>

// The private list, its actions and the lock, in the same MYbloXX® One. look as Private Album (shared sheets, colours and mark).
static UINavigationController *PrivateNav;
static UIWindow *CoverWindow;

static UIViewController *TopController(void) {
    UIViewController *top = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class] || scene.activationState != UISceneActivationStateForegroundActive) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) if (window.isKeyWindow && window.windowLevel == UIWindowLevelNormal) top = window.rootViewController;
    }
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) top = top.presentedViewController;
    return top;
}

// Block a sender: Messages asks SpringBoard to add it to Text Blocking, because Messages may not write that list itself.
void PMUIBlockSender(NSString *address) {
    NSString *region = [NSLocale.currentLocale objectForKey:NSLocaleCountryCode];
    NSString *key = address ? MBXMFSenderKey(address, region) : nil;
    if (!key) { MBXShowMessage(TopController(), @"Not blocked", @"This conversation has no single sender that can be blocked.", NO); return; }
    CFStringRef domain = CFSTR("com.apple.MobileSMS");
    CFPreferencesSetAppValue(CFSTR("MBXTextBlockQueue"), (__bridge CFPropertyListRef)@[@{@"k": key, @"d": MBXMFDisplaySender(key, region), @"t": @([NSDate date].timeIntervalSince1970)}], domain);
    CFPreferencesAppSynchronize(domain);
    notify_post("one.myxxdev.mybloxx.textblock.request");
    MBXShowConfirmation(TopController(), @"Added to Text Blocking", @"checkmark.shield.fill");
}
void PMUIMoveFromMenu(id conversation) {
    UIViewController *host = TopController();
    if (!host) return;
    MBXShowChoice(host, @"Move to Private?", @"Alerts for this conversation will be hidden and it will leave the ordinary list. It stays in Apple Messages and keeps working normally.", @"lock.fill", @[
        @{@"title": @"Move to Private", @"style": @"primary", @"handler": ^{
            PMMove(conversation, ^(BOOL ok, NSString *message) { MBXShowMessage(TopController() ?: host, ok ? @"Moved" : @"Not moved", message, ok); });
        }},
        @{@"title": @"Cancel", @"style": @"cancel"}]);
}

// ---- the list -----------------------------------------------------------------------------------------------------------------------------
@interface PMPickerController : UITableViewController
@property(nonatomic, copy) NSArray *items;
@property(nonatomic, copy) void (^picked)(id conversation);
@end
@implementation PMPickerController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Choose a Conversation";
    self.tableView.backgroundColor = MBXBackground();
    self.tableView.separatorColor = [UIColor.whiteColor colorWithAlphaComponent:0.12];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
}
- (void)cancel { [self.navigationController dismissViewControllerAnimated:YES completion:nil]; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return (NSInteger)self.items.count; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *cell = [t dequeueReusableCellWithIdentifier:@"c"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"c"];
    cell.backgroundColor = MBXPanel(); cell.textLabel.textColor = UIColor.whiteColor;
    cell.textLabel.text = PMTitle(self.items[(NSUInteger)p.row]);
    return cell;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    id conversation = self.items[(NSUInteger)p.row];
    [self.navigationController dismissViewControllerAnimated:YES completion:^{ if (self.picked) self.picked(conversation); }];
}
@end

// ---- the inbox ---------------------------------------------------------------------------------------------------------------------------
// A real inbox in system colours (light or dark with the phone): avatar, name, who said the last line and what it was, when, and an unread dot, newest first, with
// search. Nothing here is stored: every row is read live from Messages while the list is on screen.
static UIColor *Tint(NSString *seed) {
    static NSArray *palette; static dispatch_once_t once;
    dispatch_once(&once, ^{ palette = @[[UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1], [UIColor colorWithRed:.36 green:.55 blue:.85 alpha:1], [UIColor colorWithRed:.30 green:.68 blue:.62 alpha:1],
        [UIColor colorWithRed:.85 green:.52 blue:.38 alpha:1], [UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1], [UIColor colorWithRed:.55 green:.60 blue:.66 alpha:1]]; });
    return palette[seed.hash % palette.count];
}
static NSString *Initials(NSString *title) {
    NSMutableString *out = [NSMutableString string];
    for (NSString *word in [title componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet]) {
        if (!word.length) continue;
        unichar c = [word characterAtIndex:0];
        if (![NSCharacterSet.letterCharacterSet characterIsMember:c]) continue;
        [out appendString:[[word substringToIndex:1] uppercaseString]];
        if (out.length >= 2) break;
    }
    return out.length ? out : @"#";
}
static NSString *WhenText(NSDate *date) {
    if (!date) return @"";
    NSCalendar *cal = NSCalendar.currentCalendar;
    NSDateFormatter *f = [NSDateFormatter new];
    if ([cal isDateInToday:date]) { f.dateStyle = NSDateFormatterNoStyle; f.timeStyle = NSDateFormatterShortStyle; }
    else if ([cal isDateInYesterday:date]) return @"Yesterday";
    else if ([date timeIntervalSinceNow] > -6 * 86400.0) { f.dateFormat = @"EEEE"; }
    else { f.dateStyle = NSDateFormatterShortStyle; f.timeStyle = NSDateFormatterNoStyle; }
    return [f stringFromDate:date];
}
@interface PMInboxCell : UITableViewCell
@property(nonatomic, strong) UILabel *avatar, *nameLabel, *previewLabel, *timeLabel;
@property(nonatomic, strong) UIView *unreadDot;
@end
@implementation PMInboxCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuse {
    if ((self = [super initWithStyle:style reuseIdentifier:reuse])) {
        self.backgroundColor = UIColor.clearColor;
        self.avatar = [UILabel new]; self.avatar.textAlignment = NSTextAlignmentCenter; self.avatar.textColor = UIColor.whiteColor;
        self.avatar.font = [UIFont systemFontOfSize:19 weight:UIFontWeightSemibold]; self.avatar.layer.cornerRadius = 25; self.avatar.clipsToBounds = YES; self.avatar.isAccessibilityElement = NO;
        self.nameLabel = [UILabel new]; self.nameLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline]; self.nameLabel.adjustsFontForContentSizeCategory = YES; self.nameLabel.textColor = UIColor.labelColor;
        self.timeLabel = [UILabel new]; self.timeLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]; self.timeLabel.adjustsFontForContentSizeCategory = YES; self.timeLabel.textColor = UIColor.secondaryLabelColor;
        [self.timeLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal]; [self.timeLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        self.previewLabel = [UILabel new]; self.previewLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline]; self.previewLabel.adjustsFontForContentSizeCategory = YES; self.previewLabel.textColor = UIColor.secondaryLabelColor; self.previewLabel.numberOfLines = 2;
        self.unreadDot = [UIView new]; self.unreadDot.backgroundColor = UIColor.systemBlueColor; self.unreadDot.layer.cornerRadius = 5; self.unreadDot.isAccessibilityElement = NO;
        UIStackView *head = [[UIStackView alloc] initWithArrangedSubviews:@[self.nameLabel, self.timeLabel]]; head.spacing = 8;
        UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[head, self.previewLabel]]; text.axis = UILayoutConstraintAxisVertical; text.spacing = 2;
        for (UIView *v in @[self.unreadDot, self.avatar, text]) { v.translatesAutoresizingMaskIntoConstraints = NO; [self.contentView addSubview:v]; }
        UILayoutGuide *m = self.contentView.layoutMarginsGuide;
        [NSLayoutConstraint activateConstraints:@[
            [self.unreadDot.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:6], [self.unreadDot.centerYAnchor constraintEqualToAnchor:self.avatar.centerYAnchor], [self.unreadDot.widthAnchor constraintEqualToConstant:10], [self.unreadDot.heightAnchor constraintEqualToConstant:10],
            [self.avatar.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:22], [self.avatar.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:10], [self.avatar.widthAnchor constraintEqualToConstant:50], [self.avatar.heightAnchor constraintEqualToConstant:50],
            [text.leadingAnchor constraintEqualToAnchor:self.avatar.trailingAnchor constant:12], [text.trailingAnchor constraintEqualToAnchor:m.trailingAnchor], [text.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:10], [text.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-10],
            [self.contentView.heightAnchor constraintGreaterThanOrEqualToConstant:70]]];
    }
    return self;
}
- (void)configure:(NSDictionary *)info {
    NSString *title = info[@"title"] ?: @"Conversation";
    self.nameLabel.text = title; self.avatar.text = Initials(title); self.avatar.backgroundColor = Tint(title);
    NSString *preview = info[@"preview"];
    if (preview.length) {
        // Who said it: your own lines start with "You:", and in a group chat the sender's name comes first.
        if ([info[@"fromMe"] boolValue]) preview = [@"You: " stringByAppendingString:preview];
        else if ([info[@"group"] boolValue] && [info[@"sender"] length]) preview = [NSString stringWithFormat:@"%@: %@", info[@"sender"], preview];
    }
    self.previewLabel.text = preview.length ? preview : @"No messages to show";
    self.timeLabel.text = WhenText(info[@"date"]);
    NSInteger unread = [info[@"unread"] integerValue];
    self.unreadDot.hidden = unread <= 0;
    self.nameLabel.font = unread > 0 ? [UIFont systemFontOfSize:self.nameLabel.font.pointSize weight:UIFontWeightBold] : [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    self.accessibilityLabel = [NSString stringWithFormat:@"%@%@, %@, %@", unread > 0 ? @"Unread, " : @"", title, self.previewLabel.text, self.timeLabel.text];
}
@end

@interface PMListController : UITableViewController <UISearchResultsUpdating>
@property(nonatomic, copy) NSArray *items;        // newest first
@property(nonatomic, copy) NSArray *shown;        // after search
@property(nonatomic, copy) NSDictionary *info;    // identity -> summary, read once per reload
@property(nonatomic, strong) UISearchController *search;
@end
@implementation PMListController
- (instancetype)init { return [super initWithStyle:UITableViewStylePlain]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Private Messages";
    self.navigationController.navigationBar.prefersLargeTitles = YES;
    self.tableView.backgroundColor = UIColor.systemBackgroundColor;
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 72;
    [self.tableView registerClass:PMInboxCell.class forCellReuseIdentifier:@"inbox"];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(done)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"plus"] style:UIBarButtonItemStylePlain target:self action:@selector(add)];
    self.navigationItem.rightBarButtonItem.accessibilityLabel = @"Add a conversation";
    self.search = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.search.obscuresBackgroundDuringPresentation = NO; self.search.searchResultsUpdater = self; self.search.searchBar.placeholder = @"Search";
    self.navigationItem.searchController = self.search; self.navigationItem.hidesSearchBarWhenScrolling = NO; self.definesPresentationContext = YES;
    [self reload];
}
- (void)reload {
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    for (id c in PMPrivateConversations()) { NSString *key = PMIdentity(c); if (key) info[key] = PMSummary(c); }
    self.info = info;
    self.items = [PMPrivateConversations() sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
        NSDate *da = self.info[PMIdentity(a) ?: @""][@"date"] ?: NSDate.distantPast, *db = self.info[PMIdentity(b) ?: @""][@"date"] ?: NSDate.distantPast;
        return [db compare:da];
    }];
    [self applySearch];
}
- (void)applySearch {
    NSString *q = [self.search.searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (!q.length) self.shown = self.items;
    else {
        NSMutableArray *out = [NSMutableArray array];
        for (id c in self.items) {
            NSDictionary *i = self.info[PMIdentity(c) ?: @""];
            NSString *hay = [NSString stringWithFormat:@"%@ %@ %@", i[@"title"] ?: @"", i[@"preview"] ?: @"", i[@"sender"] ?: @""];
            if ([hay rangeOfString:q options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound) [out addObject:c];
        }
        self.shown = out;
    }
    [self.tableView reloadData]; [self syncEmpty];
}
- (void)updateSearchResultsForSearchController:(UISearchController *)controller { (void)controller; [self applySearch]; }
- (void)syncEmpty {
    if (self.shown.count) { self.tableView.backgroundView = nil; return; }
    BOOL searching = self.search.searchBar.text.length > 0;
    UILabel *label = [UILabel new];
    label.text = searching ? @"No conversations match your search." : @"Nothing here yet.\nGo back to Messages, swipe a conversation to the right and tap Private.";
    label.numberOfLines = 0; label.textAlignment = NSTextAlignmentCenter; label.textColor = UIColor.secondaryLabelColor;
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline]; label.adjustsFontForContentSizeCategory = YES;
    UIView *host = [UIView new];
    label.translatesAutoresizingMaskIntoConstraints = NO; [host addSubview:label];
    [NSLayoutConstraint activateConstraints:@[[label.leadingAnchor constraintEqualToAnchor:host.leadingAnchor constant:32], [label.trailingAnchor constraintEqualToAnchor:host.trailingAnchor constant:-32],
        [label.centerYAnchor constraintEqualToAnchor:host.centerYAnchor constant:-40]]];
    self.tableView.backgroundView = host;
}
- (void)done { PrivateNav = nil; [self.navigationController dismissViewControllerAnimated:YES completion:nil]; }   // the session stays open until Messages leaves the screen
- (void)add {
    PMPickerController *picker = [PMPickerController new];
    picker.items = PMOrdinaryConversations();
    __weak PMListController *weak = self;
    picker.picked = ^(id conversation) {
        PMMove(conversation, ^(BOOL ok, NSString *message) { MBXShowMessage(TopController(), ok ? @"Moved" : @"Not moved", message, ok); [weak reload]; });
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:picker];
    MBXStyleNavigation(nav);
    [self presentViewController:nav animated:YES completion:nil];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { (void)t; (void)s; return (NSInteger)self.shown.count; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    PMInboxCell *cell = [t dequeueReusableCellWithIdentifier:@"inbox" forIndexPath:p];
    id conversation = self.shown[(NSUInteger)p.row];
    [cell configure:self.info[PMIdentity(conversation) ?: @""] ?: @{@"title": PMTitle(conversation)}];
    return cell;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    id conversation = self.shown[(NSUInteger)p.row];
    [t deselectRowAtIndexPath:p animated:YES];
    UINavigationController *nav = self.navigationController;
    [nav dismissViewControllerAnimated:YES completion:^{
        PrivateNav = nil;
        if (!PMOpenNative(conversation)) MBXShowMessage(TopController(), @"Couldn't open it", @"This conversation could not be opened from here. Nothing was changed.", NO);
    }];
}
- (void)confirmReturn:(id)conversation {
    MBXShowChoice(self, @"Return to Messages?", @"It goes back to the ordinary list with its history intact, and Hide Alerts goes back to what it was before.", @"arrow.uturn.backward", @[
        @{@"title": @"Return to Messages", @"style": @"primary", @"handler": ^{
            PMReturn(conversation, ^(BOOL ok, NSString *message) { MBXShowMessage(TopController() ?: self, ok ? @"Returned" : @"Returned, with a note", message, ok); [self reload]; });
        }},
        @{@"title": @"Cancel", @"style": @"cancel"}]);
}
- (UISwipeActionsConfiguration *)tableView:(UITableView *)t trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)p {
    id conversation = self.shown[(NSUInteger)p.row];
    UIContextualAction *back = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"Return" handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
        (void)a; (void)v; [self confirmReturn:conversation]; done(YES);
    }];
    back.backgroundColor = MBXAccent();
    return [UISwipeActionsConfiguration configurationWithActions:@[back]];
}
- (UIContextMenuConfiguration *)tableView:(UITableView *)t contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)p point:(CGPoint)point {
    id conversation = self.shown[(NSUInteger)p.row];
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray *s) {
        (void)s;
        return [UIMenu menuWithChildren:@[[UIAction actionWithTitle:@"Return to Messages" image:[UIImage systemImageNamed:@"arrow.uturn.backward"] identifier:nil handler:^(UIAction *a) { (void)a; [self confirmReturn:conversation]; }]]];
    }];
}
@end

// ---- opening, with the optional device lock -----------------------------------------------------------------------------------------------
static void Present(UIViewController *host) {
    if (PrivateNav && !PrivateNav.presentingViewController) PrivateNav = nil;   // a list that is no longer on screen never blocks the gesture
    if (PrivateNav || host.presentedViewController) return;
    PMSessionBegin();
    PMListController *list = [PMListController new];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:list];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    nav.navigationBar.tintColor = [UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1];   // follows the phone's light or dark setting; only the tint is MYbloXX
    PrivateNav = nav;
    [host presentViewController:nav animated:YES completion:nil];
}
void PMOpenFromGesture(UIViewController *host) {
    if (PrivateNav && !PrivateNav.presentingViewController) PrivateNav = nil;
    if (!PMActive() || !host || PrivateNav) return;
    if (!PMLockOn()) { Present(host); return; }
    // Shared with Private Calls and Private Photos (PrivateUI.m, compiled into this dylib too) so all three ask the same way, with Face ID actually
    // offered rather than the passcode-only fallback a bare LAContext call gets in a host app that declares no NSFaceIDUsageDescription of its own.
    BOOL passcodeAllowed = MBXPrivPasscodeAllowedInFile(MBXPrivPrefsFile());   // one switch for all private areas, default Off
    MBXAuthenticateViaUnlock(host, 'm', passcodeAllowed, ^{ if (PMActive()) Present(TopController() ?: host); });
}

// ---- lock, cover ---------------------------------------------------------------------------------------------------------------------------
void PMLockAll(void) {
    PMSessionEnd();
    if (PrivateNav) {
        PrivateNav.view.hidden = YES;
        UIViewController *presenter = PrivateNav.presentingViewController;
        PrivateNav = nil;
        [presenter dismissViewControllerAnimated:NO completion:nil];
    }
    if (PMPrivateThreadVisible()) PMPopPrivateThread();
}
void PMCoverIfNeeded(void) {
    if (CoverWindow || !(PMSessionUnlocked() || PrivateNav || PMPrivateThreadVisible())) return;
    UIWindowScene *scene = nil;
    for (UIScene *candidate in UIApplication.sharedApplication.connectedScenes) if ([candidate isKindOfClass:UIWindowScene.class]) { scene = (UIWindowScene *)candidate; break; }
    if (!scene) return;
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    window.windowLevel = UIWindowLevelAlert + 1000;
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.clearColor;
    UIVisualEffectView *blur = MBXGlassBlurView(MBXBlurCover);   // the screen behind, softly blurred
    blur.frame = root.view.bounds; blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    UIView *tint = [[UIView alloc] initWithFrame:blur.bounds]; tint.backgroundColor = MBXGlassInk(0.46); tint.autoresizingMask = blur.autoresizingMask;
    [blur.contentView addSubview:tint];
    [root.view addSubview:blur];
    UIImageView *mark = [[UIImageView alloc] initWithImage:MBXMarkImage()];
    mark.contentMode = UIViewContentModeScaleAspectFit;
    mark.frame = CGRectMake(0, 0, 124, 124);
    mark.center = CGPointMake(CGRectGetMidX(root.view.bounds), CGRectGetMidY(root.view.bounds) - 14);
    mark.layer.shadowColor = [UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1].CGColor; mark.layer.shadowOpacity = 0.75; mark.layer.shadowRadius = 34; mark.layer.shadowOffset = CGSizeZero;
    mark.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin | UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    [root.view addSubview:mark];
    UILabel *word = [UILabel new]; word.attributedText = [[NSAttributedString alloc] initWithString:@"MYbloXX® One." attributes:@{NSKernAttributeName:@2.4, NSFontAttributeName:[UIFont systemFontOfSize:13 weight:UIFontWeightBold], NSForegroundColorAttributeName:[UIColor colorWithRed:0.702 green:0.525 blue:0.929 alpha:1]}];
    [word sizeToFit]; word.center = CGPointMake(CGRectGetMidX(root.view.bounds), CGRectGetMaxY(mark.frame) + 22);
    word.autoresizingMask = mark.autoresizingMask; [root.view addSubview:word];
    window.rootViewController = root;
    window.hidden = NO;
    CoverWindow = window;
}
void PMUncover(void) { CoverWindow.hidden = YES; CoverWindow = nil; }

// Onboarding follows the enabled setting even when the first screen is a restored conversation.
void PMInstallFirstUseTip(void) {
    MBXInstallFirstUseTip(@"messages", @"Private Messages", @"Keep chosen conversations in a separate, locked spot.", @"lock.fill", ^{
        return @[
            @[@"Open", @"In Messages, tap the Messages title at the top five times. Face ID opens Private Messages."],
            @[@"Move a conversation", @"Open Private Messages first, then go back to Messages. Swipe a conversation to the right and tap Private. It moves into Private Messages."],
            @[@"Bring it back", @"Open Private Messages, swipe the conversation and tap Return."],
            @[@"Block a sender", @"Swipe a conversation to the right and tap Block. Blocked senders show in purple."]
        ];
    });


}
