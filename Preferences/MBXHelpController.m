#import "MBXMenuBase.h"
#import "MBXDesign.h"
#import "../Shared/MBXHelp.h"
// One help guide page: bundled, offline text for the current build. The Help & Repair screen (MBXTroubleshootingController) lists the guides.
@interface MBXHelpTopicController : MBXMenuBase
@property(nonatomic,assign) NSUInteger index;
@end
@implementation MBXHelpTopicController
- (NSDictionary *)topic{NSArray *all=MBXHelpTopics();return self.index<all.count?all[self.index]:@{};}
- (NSString *)heroEyebrow{return @"Help";}
- (NSString *)heroTitle{return self.topic[@"title"]?:@"Help";}
- (NSString *)heroDetail{return self.topic[@"detail"]?:@"";}
- (void)rebuildMenu{
 self.title=self.topic[@"title"]?:@"Help";
 NSMutableArray *sections=[NSMutableArray array];
 for(NSDictionary *block in self.topic[@"blocks"])[sections addObject:@{@"title":block[@"h"],@"rows":@[],@"footer":block[@"t"]}];
 self.menuSections=sections;[self.tableView reloadData];
}
@end
