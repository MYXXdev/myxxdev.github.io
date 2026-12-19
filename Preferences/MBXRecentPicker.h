#pragma once
// The "Choose from Recent Calls" list used by both add menus. Implemented in MBXFirewallController.m.
#import <UIKit/UIKit.h>
@interface MBXRecentPicker : UITableViewController
@property(nonatomic,copy) NSArray *calls;
@property(nonatomic,copy) void (^picked)(NSDictionary *call);
@end
// NO when there is nothing to show.
BOOL MBXShowRecentPicker(UIViewController *host,NSArray *hidden,void (^picked)(NSDictionary *call));
