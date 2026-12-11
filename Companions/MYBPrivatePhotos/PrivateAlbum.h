#import <UIKit/UIKit.h>

UIViewController *MYXXCreatePrivateAlbum(void);
void MYXXReturnAllPrivateItems(void (^progress)(NSUInteger remaining), void (^finished)(BOOL ok, NSUInteger remaining));

void MYXXReturnLog(NSString *line);
