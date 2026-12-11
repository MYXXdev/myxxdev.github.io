#import <UIKit/UIKit.h>
// The Privacy Check: controlled pages on a loopback server inside this app, loaded through the very configuration real tabs use, and what the SERVER
// actually received is what is judged (not what the page says it did). Nothing leaves the phone; the server listens on 127.0.0.1 only and is stopped afterwards.
@interface MYBPBProbe : NSObject
// Each result: @{@"title":..., @"status":@"pass"|@"fail"|@"info", @"detail":...}. `progress` is called on the main queue as checks complete.
+ (void)runWithProgress:(void(^)(NSArray<NSDictionary *> *results,BOOL finished))progress;
@end
