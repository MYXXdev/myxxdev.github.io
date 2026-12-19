#import "MBXPBAppDelegate.h"
#import "MBXPBBrowserController.h"

@interface MBXPBAppDelegate ()
@property(nonatomic,strong) UIView *privacyCurtain;   // hides page content from the app switcher snapshot
@end

@implementation MBXPBAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    (void)application; (void)launchOptions;
    // No URL cache of any kind, not even in memory beyond what a page needs while it loads.
    [NSURLCache setSharedURLCache:[[NSURLCache alloc] initWithMemoryCapacity:0 diskCapacity:0 diskPath:nil]];
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [MBXPBBrowserController new];
    self.window.backgroundColor = [UIColor colorWithRed:.078 green:.055 blue:.119 alpha:1];
    [self.window makeKeyAndVisible];
    [self playLaunch];
    return YES;
}

// The launch animation: the shield draws in with a glow, bursts in a ring of sparks, then swells and fades so the browser appears to open from inside it.
// Touches pass straight through while it plays, and it always removes itself, also when Reduce Motion is on (then it is a plain quick fade).
- (void)playLaunch {
    UIView *host = self.window.rootViewController.view;
    UIColor *ground = [UIColor colorWithRed:.078 green:.055 blue:.119 alpha:1], *mint = [UIColor colorWithRed:.40 green:.86 blue:.74 alpha:1];
    UIView *cover = [[UIView alloc] initWithFrame:self.window.bounds];
    cover.backgroundColor = ground; cover.userInteractionEnabled = NO; cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.window addSubview:cover];
    CGPoint mid = CGPointMake(CGRectGetMidX(cover.bounds), CGRectGetMidY(cover.bounds));
    UIImageView *shield = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"BrowserShield"]];
    shield.contentMode = UIViewContentModeScaleAspectFit; shield.frame = CGRectMake(0, 0, 112, 112); shield.center = mid;
    shield.layer.shadowColor = mint.CGColor; shield.layer.shadowRadius = 26; shield.layer.shadowOpacity = 0; shield.layer.shadowOffset = CGSizeZero;
    CAGradientLayer *glow = [CAGradientLayer layer]; glow.type = kCAGradientLayerRadial;
    glow.colors = @[(id)[mint colorWithAlphaComponent:.38].CGColor, (id)[mint colorWithAlphaComponent:0].CGColor];
    glow.startPoint = CGPointMake(.5, .5); glow.endPoint = CGPointMake(1, 1); glow.frame = CGRectMake(mid.x - 220, mid.y - 220, 440, 440); glow.opacity = 0;
    [cover.layer addSublayer:glow]; [cover addSubview:shield];
    void (^finish)(void) = ^{ [cover removeFromSuperview]; };
    if (UIAccessibilityIsReduceMotionEnabled()) {
        shield.alpha = 0; [UIView animateWithDuration:.25 animations:^{ shield.alpha = 1; } completion:^(BOOL done) { (void)done;
            [UIView animateWithDuration:.25 delay:.15 options:0 animations:^{ cover.alpha = 0; } completion:^(BOOL d2) { (void)d2; finish(); }]; }];
        return;
    }
    (void)host;
    shield.transform = CGAffineTransformMakeScale(.55, .55); shield.alpha = 0;
    // 1. the shield arrives with a glow
    [UIView animateWithDuration:.55 delay:0 usingSpringWithDamping:.62 initialSpringVelocity:.9 options:0 animations:^{ shield.transform = CGAffineTransformIdentity; shield.alpha = 1; } completion:nil];
    CABasicAnimation *glowIn = [CABasicAnimation animationWithKeyPath:@"opacity"]; glowIn.fromValue = @0; glowIn.toValue = @1; glowIn.duration = .5; glowIn.fillMode = kCAFillModeForwards; glowIn.removedOnCompletion = NO; [glow addAnimation:glowIn forKey:@"in"];
    CABasicAnimation *halo = [CABasicAnimation animationWithKeyPath:@"shadowOpacity"]; halo.fromValue = @0; halo.toValue = @.95; halo.duration = .5; halo.fillMode = kCAFillModeForwards; halo.removedOnCompletion = NO; [shield.layer addAnimation:halo forKey:@"halo"];
    // 2. the burst: a ring and a circle of sparks leave the shield
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.62 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleSoft] impactOccurred];
        CAShapeLayer *ring = [CAShapeLayer layer]; ring.path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(-60, -60, 120, 120)].CGPath; ring.position = mid;
        ring.fillColor = nil; ring.strokeColor = mint.CGColor; ring.lineWidth = 3; ring.opacity = 0; [cover.layer insertSublayer:ring below:shield.layer];
        CABasicAnimation *grow = [CABasicAnimation animationWithKeyPath:@"transform.scale"]; grow.fromValue = @.7; grow.toValue = @5.2;
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"]; fade.fromValue = @.9; fade.toValue = @0;
        CAAnimationGroup *burst = [CAAnimationGroup animation]; burst.animations = @[grow, fade]; burst.duration = .75; burst.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]; burst.removedOnCompletion = YES;
        [ring addAnimation:burst forKey:@"burst"]; ring.opacity = 0;
        for (int i = 0; i < 16; i++) {
            CGFloat angle = (CGFloat)i / 16 * (CGFloat)M_PI * 2, reach = 150 + (i % 3) * 55;
            CAShapeLayer *spark = [CAShapeLayer layer]; CGFloat size = (i % 2) ? 5 : 3.2;
            spark.path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(-size / 2, -size / 2, size, size)].CGPath; spark.fillColor = (i % 4 ? mint : UIColor.whiteColor).CGColor; spark.position = mid; spark.opacity = 0;
            [cover.layer insertSublayer:spark below:shield.layer];
            CABasicAnimation *fly = [CABasicAnimation animationWithKeyPath:@"position"]; fly.fromValue = [NSValue valueWithCGPoint:mid];
            fly.toValue = [NSValue valueWithCGPoint:CGPointMake(mid.x + cosf((float)angle) * reach, mid.y + sinf((float)angle) * reach)];
            CABasicAnimation *dim = [CABasicAnimation animationWithKeyPath:@"opacity"]; dim.fromValue = @1; dim.toValue = @0;
            CAAnimationGroup *g = [CAAnimationGroup animation]; g.animations = @[fly, dim]; g.duration = .7 + (i % 3) * .08; g.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]; [spark addAnimation:g forKey:@"fly"];
        }
        // 3. the shield swells and dissolves, and the ground fades with it: the browser is revealed from inside
        [UIView animateWithDuration:.62 delay:.08 options:UIViewAnimationOptionCurveEaseIn animations:^{ shield.transform = CGAffineTransformMakeScale(11, 11); shield.alpha = 0; } completion:nil];
        [UIView animateWithDuration:.5 delay:.22 options:UIViewAnimationOptionCurveEaseInOut animations:^{ cover.backgroundColor = [ground colorWithAlphaComponent:0]; } completion:^(BOOL done) { (void)done; finish(); }];
        CABasicAnimation *glowOut = [CABasicAnimation animationWithKeyPath:@"opacity"]; glowOut.fromValue = @1; glowOut.toValue = @0; glowOut.duration = .55; glowOut.fillMode = kCAFillModeForwards; glowOut.removedOnCompletion = NO; [glow addAnimation:glowOut forKey:@"out"];
    });
}

// Privacy-first: a browser's app-switcher snapshot is itself a leak (whatever page was on screen sits in the
// snapshot cache until the next launch). Covering the window the instant the app resigns active, and removing the
// cover only once it's genuinely active again, keeps that snapshot blank no matter what was being browsed.
// Nothing about this app is ever saved for restoration: not the open pages, not the address, not the tab list. A relaunch always starts on an empty tab.
- (BOOL)application:(UIApplication *)application shouldSaveSecureApplicationState:(NSCoder *)coder{(void)application;(void)coder;return NO;}
- (BOOL)application:(UIApplication *)application shouldRestoreSecureApplicationState:(NSCoder *)coder{(void)application;(void)coder;return NO;}
- (BOOL)application:(UIApplication *)application shouldSaveApplicationState:(NSCoder *)coder{(void)application;(void)coder;return NO;}
- (BOOL)application:(UIApplication *)application shouldRestoreApplicationState:(NSCoder *)coder{(void)application;(void)coder;return NO;}
- (void)applicationDidEnterBackground:(UIApplication *)application{(void)application;[self applicationWillResignActive:application];}
- (void)applicationWillResignActive:(UIApplication *)application {
    (void)application;
    if (self.privacyCurtain) return;
    UIView *curtain = [[UIView alloc] initWithFrame:self.window.bounds];
    curtain.backgroundColor = [UIColor colorWithRed:.078 green:.055 blue:.119 alpha:1];
    UIImageView *mark = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"BrowserShield"]];
    mark.frame = CGRectMake(0, 0, 72, 72);
    mark.center = CGPointMake(CGRectGetMidX(curtain.bounds), CGRectGetMidY(curtain.bounds));
    mark.contentMode = UIViewContentModeScaleAspectFit;
    mark.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin | UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    [curtain addSubview:mark];
    curtain.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.window addSubview:curtain];
    self.privacyCurtain = curtain;
}
- (void)applicationDidBecomeActive:(UIApplication *)application {
    (void)application;
    [self.privacyCurtain removeFromSuperview];
    self.privacyCurtain = nil;
}

// Belt and suspenders beyond the ephemeral data store itself (which never touches disk to begin with): on a real
// quit, actively drop every in-memory record too, so nothing lingers a moment longer than the process does.
- (void)applicationWillTerminate:(UIApplication *)application {
    (void)application;
    [MBXPBBrowserController purgeEphemeralData];
}

@end
