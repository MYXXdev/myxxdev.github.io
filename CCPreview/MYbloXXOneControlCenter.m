#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <spawn.h>
#import <sys/wait.h>
#import <unistd.h>
#import "../Shared/MBXRuntimeStatus.h"
extern char **environ;

// Use Apple's actual CCUIToggleModule superclass. The old UIViewController
// substitute compiled but was not runtime-safe.
#if __has_include(<ControlCenterUIKit/CCUIToggleModule.h>)
#import <ControlCenterUIKit/CCUIToggleModule.h>
#else
@interface CCUIToggleModule : NSObject
- (void)refreshState;
@end
#endif

@interface MYbloXXOneControlCenter : CCUIToggleModule
@property (nonatomic, assign) BOOL busy;
@property (nonatomic, assign) NSInteger shown; // 0 = follow the real status, 1 = show Off, 2 = show On, right after a tap
@end

@implementation MYbloXXOneControlCenter

// Live system configuration, shared with the Settings toggle.
// Live system configuration: protection is "on" only when MYbloXX's managed link points at an
// intact inline-PAC runtime target (SpringBoard can read it directly).
static NSString *dynamicHelper(void) {
 NSString *bundle=[[NSBundle bundleForClass:[MYbloXXOneControlCenter class]] bundlePath];
 NSRange boundary=[bundle rangeOfString:@"/Library/ControlCenter/Bundles/"];
 if(boundary.location!=NSNotFound) {
  NSString *candidate=[[bundle substringToIndex:boundary.location] stringByAppendingPathComponent:@"usr/sbin/MYXXdev/MYbloXXOne/MYXXdev"];
  if([[NSFileManager defaultManager] isExecutableFileAtPath:candidate])return candidate;
 }
 return @"/var/jb/usr/sbin/MYXXdev/MYbloXXOne/MYXXdev";
}

static NSString *mirrorPath(void) {
 NSString *bundle=[[NSBundle bundleForClass:[MYbloXXOneControlCenter class]] bundlePath];
 NSRange boundary=[bundle rangeOfString:@"/Library/ControlCenter/Bundles/"];
 if(boundary.location==NSNotFound)return nil;
 return [[bundle substringToIndex:boundary.location] stringByAppendingPathComponent:@"var/mobile/Library/MYbloXXOne/RuntimeStatus.plist"];
}
- (BOOL)isSelected {
    if(self.shown)return self.shown==2;
    return [MBXRuntimeStatusMirrored(mirrorPath())[@"enabled"] boolValue];
}
- (UIColor *)selectedColor {
    return [UIColor colorWithRed:0.608 green:0.42 blue:0.859 alpha:1.0];
}
- (UIImage *)iconGlyph {
    UIImage *glyph=[UIImage imageNamed:@"icon" inBundle:[NSBundle bundleForClass:[self class]] compatibleWithTraitCollection:nil];
    return [glyph imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}
- (void)setSelected:(BOOL)selected {
    if (self.busy || selected == [self isSelected]) {
        [self refreshState];
        return;
    }
    // The switch answers the tap at once. The real status takes over as soon as the change has finished.
    self.busy = YES;
    self.shown = selected ? 2 : 1;
    [self refreshState];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        const char *action = selected ? "enable" : "disable";
        const char *args[] = {"MYXXdev",action,NULL};
        pid_t pid=0;
        int rc=posix_spawn(&pid,dynamicHelper().fileSystemRepresentation,NULL,NULL,(char *const *)args,environ);
        if(rc==0) {
            int status=0;
            if(waitpid(pid,&status,0)<0) rc=125;
            else rc=WIFEXITED(status)?WEXITSTATUS(status):126;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self.busy=NO;
            self.shown=0;
            [self refreshState]; // The real status replaces what the tap showed.
        });
    });
}
@end


