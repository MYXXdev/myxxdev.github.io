#import <Photos/Photos.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <notify.h>
#import <mach-o/dyld.h>
#import <roothide.h>
#import "PrivateAlbum.h"
#import "PrivateUI.h"
#import "../../Shared/MYBConnectivity.h"

// MYbloXX® One. Extra Privacy Protection. Two features, always on:
//   RecentlyDeletedPrivacy  five taps on the large Recently Deleted title, on the Recently Deleted screen itself, hides or shows its contents
//   PrivateAlbum            five taps on Albums (or on the My Albums header) opens the Private Album
// A switch only decides whether the hooks act. Turning one off never touches Photos data, the hidden/visible choice, or the Private
// Album storage: the hide choice is remembered and the private copies stay where they are.
static NSDictionary *privacyPrefs;
static void ReloadPrivacyPrefs(void) { privacyPrefs = [NSDictionary dictionaryWithContentsOfFile:MYBPrivPrefsFile()] ?: @{}; }
// Both features and both locks are always on. The only choice left is Allow Device Passcode (one switch for every private area).
static BOOL DeletedSwitchOn(void) { return YES; }
static BOOL AlbumLockOn(void) { return YES; }
static BOOL AlbumPasscodeOn(void) { return MYBPrivPasscodeAllowed(privacyPrefs); }
static BOOL DeletedPasscodeOn(void) { return MYBPrivPasscodeAllowed(privacyPrefs); }
static BOOL DeletedLockOn(void) { return YES; }
static BOOL AlbumSwitchOn(void) { return YES; }

static NSString *const HideRecentlyDeletedKey = @"com.myxxdev.emptyrecentlydeleted.enabled";
static const PHAssetCollectionSubtype RecentlyDeletedSubtype = (PHAssetCollectionSubtype)1000000201;
static char PrivateAlbumControllerKey;

static char ToggleGestureKey;
static char DeletedGestureKey;
static char DeletedDelegateKey;
static NSString *DeletedAlbumTitle;

static BOOL HideChosen(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:HideRecentlyDeletedKey];
}
// Effective state: hidden only while the switch is ON and the user chose Hidden. Switch off = Photos behaves exactly as stock.
static BOOL HideRecentlyDeleted(void) {
    return DeletedSwitchOn() && HideChosen();
}

static BOOL IsRecentlyDeletedCollection(id collection) {
    if (![collection isKindOfClass:PHAssetCollection.class]) return NO;
    PHAssetCollection *album = collection;
    return album.assetCollectionType == PHAssetCollectionTypeSmartAlbum &&
        album.assetCollectionSubtype == RecentlyDeletedSubtype;
}

static BOOL IsDeletedLabel(NSString *label) {
    if (!label.length) return NO;
    return [label isEqualToString:DeletedAlbumTitle] ||
        [label isEqualToString:@"Recently Deleted"] ||
        [label isEqualToString:@"Eliminado recientemente"] ||
        [label isEqualToString:@"Eliminados recientemente"];
}

@interface PXPhotosDataSource : NSObject
+ (PHFetchResult *)_emptyAssetsFetchResult;
@end

static PHFetchResult *DeletedGridEmptyResult;

static PHFetchResult *NativeEmptyResult(void) {
    @synchronized (PHAsset.class) {
        if (DeletedGridEmptyResult) return DeletedGridEmptyResult;
    }
    Class sourceClass = NSClassFromString(@"PXPhotosDataSource");
    if (![sourceClass respondsToSelector:@selector(_emptyAssetsFetchResult)]) return nil;
    PHFetchResult *result = [sourceClass _emptyAssetsFetchResult];
    return [result isKindOfClass:PHFetchResult.class] && result.count == 0 ? result : nil;
}

%hook PHAsset

+ (PHFetchResult *)fetchAssetsInAssetCollection:(PHAssetCollection *)collection options:(PHFetchOptions *)options {
    if (!IsRecentlyDeletedCollection(collection)) return %orig;
    if (NSThread.isMainThread) DeletedAlbumTitle = [collection.localizedTitle copy];
    if (HideRecentlyDeleted()) {
        PHFetchResult *empty = NativeEmptyResult();
        if (empty) return empty;
    }
    return %orig;
}

%end

static BOOL IsAlbumsList(UINavigationController *navigation) {
    UITabBarController *tabs = navigation.tabBarController;
    return tabs.viewControllers.count == 4 && tabs.viewControllers[2] == navigation &&
        navigation.viewControllers.count == 1;
}

// True when the touch lands on a visible label (or accessibility element) whose words match, e.g. the large "Recently Deleted" title or the "My Albums" header.
static BOOL LabelHitAtPoint(UIView *candidate, UIView *root, CGPoint point, BOOL (*matches)(NSString *), int depth) {
    if (depth > 14 || candidate.hidden || candidate.alpha < 0.01) return NO;
    CGRect rect = [candidate convertRect:candidate.bounds toView:root];
    if (CGRectGetHeight(rect) <= 90 && CGRectGetHeight(rect) > 0 &&
        (matches(candidate.accessibilityLabel) ||
         ([candidate isKindOfClass:UILabel.class] && matches(((UILabel *)candidate).text))) &&
        CGRectContainsPoint(CGRectInset(rect, -12, -10), point)) {
        return YES;
    }
    for (UIView *child in candidate.subviews) {
        if (LabelHitAtPoint(child, root, point, matches, depth + 1)) return YES;
    }
    return NO;
}
// Photos draws some screen titles itself inside its own grid view, so there is no label view to find. Those are still announced to VoiceOver as elements with
// a label and an on-screen frame, which is what this looks for.
static BOOL AccessibilityHitAtPoint(UIView *view, CGPoint screenPoint, BOOL (*matches)(NSString *), int depth) {
    if (depth > 14 || view.hidden || view.alpha < 0.01) return NO;
    CGRect own = view.accessibilityFrame;
    if (matches(view.accessibilityLabel) && CGRectGetHeight(own) <= 90 && CGRectContainsPoint(CGRectInset(own, -12, -10), screenPoint)) return YES;
    NSArray *elements = view.accessibilityElements;
    if (!elements.count && !view.isAccessibilityElement) {
        NSInteger count = view.accessibilityElementCount;
        if (count != NSNotFound && count > 0 && count <= 400) {
            NSMutableArray *built = [NSMutableArray array];
            for (NSInteger i = 0; i < count; i++) { id element = [view accessibilityElementAtIndex:i]; if (element) [built addObject:element]; }
            elements = built;
        }
    }
    for (id element in elements) {
        CGRect frame = [element accessibilityFrame];
        if (matches([element accessibilityLabel]) && CGRectGetHeight(frame) <= 90 && CGRectContainsPoint(CGRectInset(frame, -12, -10), screenPoint)) return YES;
    }
    for (UIView *child in view.subviews) {
        if (AccessibilityHitAtPoint(child, screenPoint, matches, depth + 1)) return YES;
    }
    return NO;
}
static BOOL IsMyAlbumsLabel(NSString *label) {
    if (!label.length) return NO;
    return [label hasPrefix:@"My Albums"] || [label hasPrefix:@"Mis álbumes"] || [label hasPrefix:@"Mis albumes"];
}
static char MyAlbumsGestureKey;
static char MyAlbumsDelegateKey;

@interface PXPhotosDataSource (MYXXRefresh)
- (void)refetchResultsForAssetCollection:(PHAssetCollection *)collection;
- (void)_publishReloadChange;
@end

static char AppliedDeletedStateKey;

static id ReadObjectIvar(id object, const char *name) {
    if (!object) return nil;
    Ivar ivar = class_getInstanceVariable(object_getClass(object), name);
    const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
    return type && type[0] == '@' ? object_getIvar(object, ivar) : nil;
}

static void UpdateNativeDeletedGrid(UIViewController *controller) {
    Class gridClass = NSClassFromString(@"PXPhotosUIViewController");
    if (!gridClass || ![controller isKindOfClass:gridClass]) return;

    id content = ReadObjectIvar(controller, "_contentController");
    id model = ReadObjectIvar(content, "_viewModel");
    id wrapper = ReadObjectIvar(model, "_currentDataSource");
    PXPhotosDataSource *source = ReadObjectIvar(wrapper, "_photosDataSource");
    PHAssetCollection *collection = ReadObjectIvar(source, "_containerCollection");
    if (!IsRecentlyDeletedCollection(collection) ||
        ![source respondsToSelector:@selector(refetchResultsForAssetCollection:)]) return;

    PHFetchResult *empty = ReadObjectIvar(source, "_emptyAssetsFetchResult");
    if ([empty isKindOfClass:PHFetchResult.class] && empty.count == 0) {
        @synchronized (PHAsset.class) {
            DeletedGridEmptyResult = empty;
        }
    }

    BOOL hidden = HideRecentlyDeleted();
    if (hidden && !NativeEmptyResult()) return;

    NSNumber *applied = objc_getAssociatedObject(source, &AppliedDeletedStateKey);
    if (applied && applied.boolValue == hidden) return;
    objc_setAssociatedObject(source, &AppliedDeletedStateKey, @(hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    PXPhotosDataSource *parent = ReadObjectIvar(source, "_parentDataSource");
    if ([parent respondsToSelector:@selector(refetchResultsForAssetCollection:)]) {
        [parent refetchResultsForAssetCollection:collection];
    }
    [source refetchResultsForAssetCollection:collection];
    if ([source respondsToSelector:@selector(_publishReloadChange)]) {
        [source _publishReloadChange];
    }
}

// Is this view controller the native Recently Deleted grid? (The same ivar chain UpdateNativeDeletedGrid reads, so it does not depend on any title text.)
static BOOL IsDeletedGridController(UIViewController *controller) {
    Class gridClass = NSClassFromString(@"PXPhotosUIViewController");
    if (!controller || !gridClass || ![controller isKindOfClass:gridClass]) return NO;
    id content = ReadObjectIvar(controller, "_contentController");
    id model = ReadObjectIvar(content, "_viewModel");
    id wrapper = ReadObjectIvar(model, "_currentDataSource");
    PXPhotosDataSource *source = ReadObjectIvar(wrapper, "_photosDataSource");
    return IsRecentlyDeletedCollection(ReadObjectIvar(source, "_containerCollection"));
}
// A short note of what the five-tap detector saw, kept next to the privacy settings (first 60 lines per Photos launch) so a failure can be diagnosed.
// Only screen class names, titles and screen positions: nothing from the photo library.
static void DeletedTrace(NSString *line) {
    static int count;
    if (count >= 60) return;
    NSArray *paths = @[[[MYBPrivPrefsFile() stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"PhotosDeletedTap.txt"],
                       [NSTemporaryDirectory() stringByAppendingPathComponent:@"PhotosDeletedTap.txt"]];   // Photos may not be allowed to write the first one
    for (NSString *path in paths) {
        NSString *old = count == 0 ? @"" : ([NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL] ?: @"");
        [[old stringByAppendingFormat:@"%@\n", line] writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    }
    count++;
}
// Does this touch (a point in the navigation controller's view) land on the Recently Deleted screen's own title? Tried in order: a label view, an
// element Photos announces to VoiceOver, and finally the title band on the screen itself (known by its own data, or by its title) when Photos draws the
// title some other way. The band skips the bar's own back button at the left of the top row.
static BOOL DeletedTitleHit(UINavigationController *navigation, CGPoint point, NSString **how) {
    UIView *view = navigation.view;
    if (LabelHitAtPoint(view, view, point, IsDeletedLabel, 0)) { if (how) *how = @"label"; return YES; }
    CGPoint screenPoint = [view convertPoint:point toCoordinateSpace:UIScreen.mainScreen.coordinateSpace];
    if (navigation.viewControllers.count >= 2 && AccessibilityHitAtPoint(view, screenPoint, IsDeletedLabel, 0)) { if (how) *how = @"voiceover"; return YES; }
    UIViewController *top = navigation.topViewController;
    BOOL known = IsDeletedGridController(top) || IsDeletedLabel(top.navigationItem.title) || IsDeletedLabel(top.title) || IsDeletedLabel(navigation.navigationBar.topItem.title);
    if (known) {
        CGRect bar = [navigation.navigationBar convertRect:navigation.navigationBar.bounds toView:view];
        CGFloat bottom = CGRectGetMaxY(bar), width = CGRectGetWidth(view.bounds);
        BOOL large = CGRectGetHeight(bar) > 120;
        CGFloat top0 = large ? bottom - 60 : bottom, bottom0 = bottom + 60;
        BOOL inBand = point.y >= top0 && point.y <= bottom0 && point.x <= width * 0.8;
        if (inBand) { if (how) *how = @"band"; return YES; }
    }
    if (how) *how = known ? @"known screen, outside band" : @"not recognised as Recently Deleted";
    return NO;
}

// ---- five taps on the Albums title ------------------------------------------------------------------------------------------------------
// The title is found by what is on screen (a visible label that reads the Albums screen's own title, large or collapsed), never by a fixed
// position, so it follows scrolling, rotation and Dynamic Type. Only touches that start on that label count; the bar's buttons are never
// involved. If no such label can be found on this iOS build, the older Albums-tab gesture stays active as the fallback (see myxx_handleAlbumTaps:).
static char TitleGestureKey;
static char TitleDelegateKey;
static UILabel *AlbumsTitleLabel(UIView *root, NSString *title, int depth) {
    if (depth > 8 || root.hidden || root.alpha < 0.05) return nil;
    if ([root isKindOfClass:UILabel.class] && [((UILabel *)root).text isEqualToString:title] && root.window) return (UILabel *)root;
    for (UIView *child in root.subviews) {
        UILabel *found = AlbumsTitleLabel(child, title, depth + 1);
        if (found) return found;
    }
    return nil;
}
static BOOL TouchOnAlbumsTitle(UINavigationController *navigation, UITouch *touch) {
    NSString *title = navigation.topViewController.navigationItem.title ?: navigation.topViewController.title;
    if (!title.length) return NO;
    UILabel *label = AlbumsTitleLabel(navigation.navigationBar, title, 0);
    if (!label) return NO;
    CGRect frame = CGRectInset([label convertRect:label.bounds toView:navigation.navigationBar], -8, -6);
    return CGRectContainsPoint(frame, [touch locationInView:navigation.navigationBar]);
}
@interface MYXXTitleTapDelegate : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic, weak) UINavigationController *navigation;
@end
@implementation MYXXTitleTapDelegate
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    UINavigationController *navigation = self.navigation;
    return navigation && AlbumSwitchOn() && IsAlbumsList(navigation) && navigation.tabBarController.selectedViewController == navigation &&
        !navigation.presentedViewController && TouchOnAlbumsTitle(navigation, touch);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other { return YES; }
@end

@interface UINavigationController (MYXXDeletedGesture)
- (void)myxx_tapRecentlyDeleted:(UITapGestureRecognizer *)gesture;
- (void)myxx_titleTaps:(UITapGestureRecognizer *)gesture;
- (void)myxx_tapMyAlbums:(UITapGestureRecognizer *)gesture;
@end

// ---- five taps on the Recently Deleted row's own label, same choreography as the five taps on the Albums title above ----------------------
// Five taps on the large "Recently Deleted" title on the Recently Deleted screen itself (it sits under the bar, not in it, so the whole navigation view is searched).
@interface MYXXDeletedTapDelegate : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic, weak) UINavigationController *navigation;
@end
@implementation MYXXDeletedTapDelegate
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    UINavigationController *navigation = self.navigation;
    if (!navigation || !DeletedSwitchOn() || IsAlbumsList(navigation)) return NO;
    CGPoint point = [touch locationInView:navigation.view];
    NSString *how = nil;
    BOOL tabOK = navigation.tabBarController.selectedViewController == navigation, free = !navigation.presentedViewController;
    BOOL hit = tabOK && free && DeletedTitleHit(navigation, point, &how);
    if (navigation.viewControllers.count == 2) DeletedTrace([NSString stringWithFormat:@"touch at %.0f,%.0f nav=%@ depth=%lu top=%@ title=%@ barTitle=%@ tab=%d free=%d -> %@ (%@)", point.x, point.y,
        NSStringFromClass(navigation.class), (unsigned long)navigation.viewControllers.count, NSStringFromClass(navigation.topViewController.class),
        navigation.topViewController.navigationItem.title ?: navigation.topViewController.title ?: @"-", navigation.navigationBar.topItem.title ?: @"-", tabOK, free, hit ? @"COUNTS" : @"ignored", how ?: @"-"]);
    return hit;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other { return YES; }
@end

@interface MYXXMyAlbumsTapDelegate : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic, weak) UIView *list;
@end
@implementation MYXXMyAlbumsTapDelegate
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    UIView *list = self.list;
    return list && AlbumSwitchOn() && LabelHitAtPoint(list, list, [touch locationInView:list], IsMyAlbumsLabel, 0);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other { return YES; }
@end

@interface UITabBarController (MYXXPrivatePhotosOpen)
- (void)myxx_openPrivateAlbum;
@end

static BOOL AlbumsTitleAvailable(UINavigationController *navigation) {
    NSString *title = navigation.topViewController.navigationItem.title ?: navigation.topViewController.title;
    return title.length && AlbumsTitleLabel(navigation.navigationBar, title, 0) != nil;
}

%hook UINavigationController

- (void)viewDidLayoutSubviews {
    %orig;
    UIViewController *top = self.topViewController;

    UpdateNativeDeletedGrid(top);

    BOOL onAlbums = IsAlbumsList(self);
    UITapGestureRecognizer *titleTaps = objc_getAssociatedObject(self.navigationBar, &TitleGestureKey);
    if (!onAlbums && titleTaps.enabled) { titleTaps.enabled = NO; titleTaps.enabled = YES; } // leaving Albums: any half-counted taps are dropped
    if (onAlbums && AlbumSwitchOn() && !titleTaps) {
        MYXXTitleTapDelegate *delegate = [MYXXTitleTapDelegate new];
        delegate.navigation = self;
        UITapGestureRecognizer *taps = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(myxx_titleTaps:)];
        taps.numberOfTapsRequired = 5;
        taps.cancelsTouchesInView = NO;
        taps.delaysTouchesEnded = NO;
        taps.delegate = delegate;
        [self.navigationBar addGestureRecognizer:taps];
        objc_setAssociatedObject(self.navigationBar, &TitleGestureKey, taps, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(self.navigationBar, &TitleDelegateKey, delegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC); // the recognizer holds its delegate weakly
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil
            usingBlock:^(NSNotification *note) { (void)note; taps.enabled = NO; taps.enabled = YES; }]; // backgrounding resets the count
    }

    // Recently Deleted: the gesture lives on the navigation controller's whole view; it only ever accepts touches on the screen's own "Recently Deleted" title.
    UITapGestureRecognizer *deletedTaps = objc_getAssociatedObject(self.view, &DeletedGestureKey);
    if (onAlbums && deletedTaps.enabled) { deletedTaps.enabled = NO; deletedTaps.enabled = YES; } // back on Albums: any half-counted taps are dropped
    if (DeletedSwitchOn() && !deletedTaps) {
        MYXXDeletedTapDelegate *delegate = [MYXXDeletedTapDelegate new];
        delegate.navigation = self;
        UITapGestureRecognizer *taps = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(myxx_tapRecentlyDeleted:)];
        taps.numberOfTapsRequired = 5;
        taps.cancelsTouchesInView = NO;
        taps.delaysTouchesEnded = NO;
        taps.delegate = delegate;
        [self.view addGestureRecognizer:taps];
        DeletedTrace([NSString stringWithFormat:@"five-tap detector installed on %@ (tab bar controller %@)", NSStringFromClass(self.class), self.tabBarController ? @"yes" : @"no"]);
        objc_setAssociatedObject(self.view, &DeletedGestureKey, taps, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(self.view, &DeletedDelegateKey, delegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC); // the recognizer holds its delegate weakly
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil
            usingBlock:^(NSNotification *note) { (void)note; taps.enabled = NO; taps.enabled = YES; }]; // backgrounding resets the count
    }

    // Private Album: five taps on the "My Albums" header opens it too (the Albums title keeps working as before).
    UIView *list = onAlbums ? top.viewIfLoaded : nil;
    UITapGestureRecognizer *headerTaps = list ? objc_getAssociatedObject(list, &MyAlbumsGestureKey) : nil;
    if (!onAlbums && headerTaps.enabled) { headerTaps.enabled = NO; headerTaps.enabled = YES; }
    if (list && AlbumSwitchOn() && !headerTaps) {
        MYXXMyAlbumsTapDelegate *delegate = [MYXXMyAlbumsTapDelegate new];
        delegate.list = list;
        UITapGestureRecognizer *taps = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(myxx_tapMyAlbums:)];
        taps.numberOfTapsRequired = 5;
        taps.cancelsTouchesInView = NO;
        taps.delaysTouchesEnded = NO;
        taps.delegate = delegate;
        [list addGestureRecognizer:taps];
        objc_setAssociatedObject(list, &MyAlbumsGestureKey, taps, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(list, &MyAlbumsDelegateKey, delegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil
            usingBlock:^(NSNotification *note) { (void)note; taps.enabled = NO; taps.enabled = YES; }];
    }
}

%new
- (void)myxx_tapMyAlbums:(UITapGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateRecognized || !AlbumSwitchOn() || !IsAlbumsList(self)) return;
    UIView *list = self.topViewController.viewIfLoaded;
    if (list != gesture.view || !LabelHitAtPoint(list, list, [gesture locationInView:list], IsMyAlbumsLabel, 0)) return;
    [self.tabBarController myxx_openPrivateAlbum];
}

%new
- (void)myxx_titleTaps:(UITapGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateRecognized || !AlbumSwitchOn() || !IsAlbumsList(self)) return;
    [self.tabBarController myxx_openPrivateAlbum];
}

%new
- (void)myxx_tapRecentlyDeleted:(UITapGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateRecognized || !DeletedSwitchOn() || IsAlbumsList(self) || gesture.view != self.view) return;
    UIViewController *top = self.topViewController;
    DeletedTrace(@"five taps recognised");
    if (!DeletedTitleHit(self, [gesture locationInView:self.view], NULL)) return;

    BOOL hidden = !HideChosen();
    void (^apply)(void) = ^{
        [NSUserDefaults.standardUserDefaults setBool:hidden forKey:HideRecentlyDeletedKey];
        // The five taps happen ON the Recently Deleted screen, so refresh what it shows right now (before, the refresh only ran when the screen was next laid out).
        UpdateNativeDeletedGrid(top);
        [top.view setNeedsLayout];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ UpdateNativeDeletedGrid(top); });
        // The centered MYbloXX® One. confirmation, with the exact words.
        NSString *words = hidden ? @"Recently Deleted: Hidden" : @"Recently Deleted: Visible";
        MYXXShowConfirmation(top, words, hidden ? @"eye.slash.fill" : @"eye.fill");
    };
    if (!hidden && DeletedLockOn()) MYXXAuthenticateViaUnlock(top, 'd', DeletedPasscodeOn(), apply);   // only showing needs the check; hiding never does
    else apply();
}

%end

@interface UITabBarController (MYXXPrivatePhotos)
- (void)myxx_handleAlbumTaps:(UITapGestureRecognizer *)gesture;
- (void)myxx_openPrivateAlbum;
- (void)myxx_lockPrivateAlbum:(NSNotification *)notification;
@end

%hook UITabBarController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    UITabBar *tabBar = self.tabBar;
    if (objc_getAssociatedObject(tabBar, &ToggleGestureKey)) {
        return;
    }
    if (!AlbumSwitchOn()) return; // re-checked on the next appearance after the switch is turned on

    UITapGestureRecognizer *gesture = [[UITapGestureRecognizer alloc]
        initWithTarget:self action:@selector(myxx_handleAlbumTaps:)];
    gesture.numberOfTapsRequired = 5;
    gesture.cancelsTouchesInView = NO;
    gesture.delaysTouchesEnded = NO;
    [tabBar addGestureRecognizer:gesture];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(myxx_lockPrivateAlbum:)
        name:UIApplicationDidEnterBackgroundNotification object:nil];
    objc_setAssociatedObject(tabBar, &ToggleGestureKey, gesture, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

%new
- (void)myxx_openPrivateAlbum {
    if (self.presentedViewController) return;
    void (^open)(void) = ^{
        if (self.presentedViewController) return;
        UIViewController *album = MYXXCreatePrivateAlbum();
        objc_setAssociatedObject(self, &PrivateAlbumControllerKey, album, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [self presentViewController:album animated:YES completion:nil];
    };
    if (AlbumLockOn()) MYXXAuthenticateViaUnlock(self, 'a', AlbumPasscodeOn(), open);   // optional lock; the five taps themselves are unchanged
    else open();
}

%new
- (void)myxx_handleAlbumTaps:(UITapGestureRecognizer *)gesture {
    UITabBar *tabBar = self.tabBar;
    if (gesture.state != UIGestureRecognizerStateRecognized ||
        self.presentedViewController || !AlbumSwitchOn() || tabBar.items.count != 4) return;
    CGFloat width = CGRectGetWidth(tabBar.bounds) / 4;
    CGFloat x = [gesture locationInView:tabBar].x;
    if (width <= 0 || x < 0 || x >= width * 4) return;
    NSInteger slot = (NSInteger)(x / width);
    if (tabBar.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft) slot = 3 - slot;
    if (slot != 2) return;
    // The five taps belong to the Albums title. This tab gesture is only the fallback for a build where that title cannot be found.
    UIViewController *albums = self.viewControllers[2];
    if ([albums isKindOfClass:UINavigationController.class] && AlbumsTitleAvailable((UINavigationController *)albums)) return;
    self.selectedIndex = 2;
    [self myxx_openPrivateAlbum];
}

%new
- (void)myxx_lockPrivateAlbum:(NSNotification *)notification {
    (void)notification;
    UIViewController *album = objc_getAssociatedObject(self, &PrivateAlbumControllerKey);
    if (album && self.presentedViewController == album) {
        album.view.hidden = YES;
        [self dismissViewControllerAnimated:NO completion:nil];
    }
    objc_setAssociatedObject(self, &PrivateAlbumControllerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

%end

// MYbloXX® One. is being removed and asked Photos to give the private items back (the removal step opens Photos for this).
// The request is a file written by the removal step; the answer goes into Photos' own preferences, where the removal step reads it.
static long long ReturnHandled;
static BOOL ReturnRunning;
static void WriteReturnStatus(long long ident, NSString *state, NSUInteger remaining) {
    [NSUserDefaults.standardUserDefaults setObject:@{@"id": @(ident), @"state": state, @"remaining": @(remaining)} forKey:@"MYBPrivateReturn"];
    [NSUserDefaults.standardUserDefaults synchronize];
    // The preferences file reaches the disk late, so the answer is also sent as a signal the helper can read at once:
    // (id mod 100000) * 1e8 + remaining * 10 + code (1 working, 2 done, 3 failed).
    static int statusToken = 0;
    if (!statusToken) notify_register_check("one.myxxdev.mybloxx.uninstall.photosstatus", &statusToken);
    uint64_t code = [state isEqualToString:@"done"] ? 2 : [state isEqualToString:@"failed"] ? 3 : 1;
    notify_set_state(statusToken, (uint64_t)(ident % 100000) * 100000000ULL + (uint64_t)MIN(remaining, (NSUInteger)9999999) * 10 + code);
    notify_post("one.myxxdev.mybloxx.uninstall.photosstatus");
}
static void HandleReturnRequest(void) {
    if (ReturnRunning) return;
    NSDictionary *request = [NSDictionary dictionaryWithContentsOfFile:MYBRuleFile(@"var/mobile/Library/Preferences/one.myxxdev.mybloxx.uninstall-request.plist")];
    if (![request isKindOfClass:NSDictionary.class] || ![request[@"photos"] boolValue]) return;
    long long ident = [request[@"id"] longLongValue];
    if (ident <= 0 || ident == ReturnHandled) return;
    MYXXReturnLog([NSString stringWithFormat:@"request seen id=%lld appState=%ld", ident, (long)UIApplication.sharedApplication.applicationState]);
    ReturnRunning = YES;
    ReturnHandled = ident;
    // Keep running if the app is sent to the background while the photos are saved, and keep the screen awake.
    __block UIBackgroundTaskIdentifier keepAlive = UIBackgroundTaskInvalid;
    keepAlive = [UIApplication.sharedApplication beginBackgroundTaskWithName:@"MYbloXXReturn" expirationHandler:^{
        [UIApplication.sharedApplication endBackgroundTask:keepAlive]; keepAlive = UIBackgroundTaskInvalid; }];
    UIApplication.sharedApplication.idleTimerDisabled = YES;
    WriteReturnStatus(ident, @"working", 1);
    MYXXReturnAllPrivateItems(^(NSUInteger remaining) {
        WriteReturnStatus(ident, @"working", remaining ?: 1);
    }, ^(BOOL ok, NSUInteger remaining) {
        MYXXReturnLog([NSString stringWithFormat:@"finished ok=%d remaining=%lu", ok, (unsigned long)remaining]);
        WriteReturnStatus(ident, ok ? @"done" : @"failed", remaining);
        ReturnRunning = NO;
        dispatch_async(dispatch_get_main_queue(), ^{ UIApplication.sharedApplication.idleTimerDisabled = NO; });
        if (keepAlive != UIBackgroundTaskInvalid) { [UIApplication.sharedApplication endBackgroundTask:keepAlive]; keepAlive = UIBackgroundTaskInvalid; }
    });
}

%ctor {
    ReloadPrivacyPrefs();
    static int privacyToken = 0;
    notify_register_dispatch(MYB_PRIV_NOTIFY, &privacyToken, dispatch_get_main_queue(), ^(int token) {
        (void)token;
        ReloadPrivacyPrefs();
    });
    // The standalone "MYXX Private Photos" package hooks the same methods. Never install both: if it is loaded, MYbloXX® One. stays out of the way.
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *name = _dyld_get_image_name(i);
        if (name && strstr(name, "MYXXEmptyRecentlyDeleted")) return;
    }
    if ([[NSBundle mainBundle].bundleIdentifier isEqualToString:@"com.apple.mobileslideshow"] &&
        [NSProcessInfo processInfo].operatingSystemVersion.majorVersion == 16) {
        %init;
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(NSNotification *note) { (void)note; HandleReturnRequest(); }];
        // The removal step can reach Photos in several ways (it may already be open, or open quietly behind the removal screen), so the
        // request is also picked up on a signal from the helper, when the app comes to the front, and shortly after it starts.
        static int returnToken = 0;
        notify_register_dispatch("one.myxxdev.mybloxx.uninstall.photos", &returnToken, dispatch_get_main_queue(), ^(int token) { (void)token; HandleReturnRequest(); });
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillEnterForegroundNotification object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(NSNotification *note) { (void)note; HandleReturnRequest(); }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ HandleReturnRequest(); });
        MYXXInstallFirstUseTip(@"photos", @"Photos Privacy", @"Open the private features in Photos.", @"hand.raised.fill", ^{
            NSMutableArray *facts = [NSMutableArray array];
            if (DeletedSwitchOn()) [facts addObject:@[@"Recently Deleted", @"Open Recently Deleted (Albums → Utilities), then tap its title five times."]];
            if (AlbumSwitchOn()) [facts addObject:@[@"Private Album", @"Tap the Albums title, or the My Albums header, five times."]];
            return facts;
        });
    }
}
