#import <UIKit/UIKit.h>

UIViewController *MBXCreatePrivateAlbum(void);
void MBXReturnAllPrivateItems(void (^progress)(NSUInteger remaining), void (^finished)(BOOL ok, NSUInteger remaining));

void MBXReturnLog(NSString *line);
