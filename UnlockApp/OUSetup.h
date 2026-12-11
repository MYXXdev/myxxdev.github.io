#import <UIKit/UIKit.h>
// The install-time setup: branded screens shown while the package manager installs MYbloXX® One.
@interface OUSetupController : UIViewController
// Called by the app when the helper says a setup is waiting (and again if the app comes to the front during it).
- (void)begin;
@end
// YES while the helper is waiting for a setup answer (the app asks this when it opens).
BOOL OUSetupIsWaiting(void);
