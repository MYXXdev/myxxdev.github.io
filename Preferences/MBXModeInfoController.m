#import "MBXMenuBase.h"
#import "MBXDesign.h"
#import "../Shared/MBXModeCatalog.h"
// Exact Differences: what each blocking mode adds to Default. The modes themselves are chosen inline on the dashboard
// (MBXModernController.m); PAC contents and stored mode identifiers are untouched by that presentation.
@interface MBXModeInfoController : MBXMenuBase @end
@implementation MBXModeInfoController
- (NSString *)heroDetail{return @"What each mode adds to the Default protection.";}
- (void)rebuildMenu{
 self.title=@"Exact Differences";
 NSMutableArray *rows=[NSMutableArray array];
 for(NSDictionary *m in MBXModeTable())[rows addObject:@{@"title":MBXModeName(m[@"mode"]),@"detail":m[@"long"],@"icon":m[@"icon"]}];
 self.menuSections=@[@{@"title":@"",@"rows":rows}];
 [self.tableView reloadData];
}
@end
