#import <UIKit/UIKit.h>
// Receives mybloxx-one-unlock://<c|m>?... from Phone or Messages, runs Face ID with this app's own NSFaceIDUsageDescription, answers through one
// verified notify state, and returns to the host. It reads no files of MYbloXX, links no jailbreak library and never browses: it cannot be affected by
// whether One. Browser launches. It never sees call or message data; its diagnostics (UnlockDiagnostics.txt next to the app's Documents) name only stages.
@interface OUAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
