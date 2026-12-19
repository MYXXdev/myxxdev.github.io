// One. Browser: a standalone, lightweight, privacy-first browser. See MBXPBAppDelegate.h for what "private" actually
// guarantees, and MBXPBBrowserController.h for the browsing UI itself.
#import <UIKit/UIKit.h>
#import "MBXPBAppDelegate.h"

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(MBXPBAppDelegate.class));
    }
}
