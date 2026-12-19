#import "MBXMenuBase.h"
#import "MBXDesign.h"
#import "../Shared/MBXDefaults.h"
#import <notify.h>
// Pop-Up Mode: pick one policy. The wording mirrors MBXShieldPopupVerdict (Shared/MBXShield.h) exactly:
//   Strict   blocks every new window until the site is allowed.
//   Standard allows a window opened by a tap; blocks one opened without a tap, or going to a site you block.
@interface MBXPopupStrictnessController : MBXMenuBase @end
@implementation MBXPopupStrictnessController
- (NSString *)file{return MBXMobileFile(@"/var/mobile/Library/Preferences/one.myxxdev.mybloxx.safariguard.plist");}
- (NSString *)heroEyebrow{return @"Pop-Up Control";}
- (NSString *)heroTitle{return @"Pop-Up Mode";}
- (NSString *)heroDetail{return @"Choose how new browser windows are handled when Block Browser Pop-Ups is on.";}
- (NSString *)selected{return MBXShieldPopupMode([NSDictionary dictionaryWithContentsOfFile:self.file]?:@{});}
- (void)rebuildMenu{
 self.title=@"Pop-Up Mode";
 self.menuSections=@[@{@"title":@"",@"rows":@[
   @{@"title":@"Strict",@"detail":@"Blocks every new window until you allow the site.",@"icon":@"shield.lefthalf.filled",@"mode":@"strict"},
   @{@"title":@"Standard",@"detail":@"Lets a window you opened with a tap through. Blocks windows that open on their own, and windows going to sites you block.",@"icon":@"hand.tap",@"mode":@"standard"}],
  @"footer":@"Whatever you choose, you can allow a site once or always from the notice that appears when a window is blocked. Strict is the recommended default."}];
 [self.tableView reloadData];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *row=self.menuSections[p.section][@"rows"][p.row];MBXPrismCell *cell=[self cardForEntry:row table:t];
 BOOL on=[[self selected] isEqual:row[@"mode"]];
 cell.tone=on?MBXToneViolet:MBXToneSlate;cell.mybAccessoryType=on?UITableViewCellAccessoryCheckmark:UITableViewCellAccessoryNone;
 cell.selectionStyle=UITableViewCellSelectionStyleDefault;cell.accessibilityTraits=on?UIAccessibilityTraitSelected:UIAccessibilityTraitNone;
 [cell refreshContent];return cell;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];
 NSString *mode=self.menuSections[p.section][@"rows"][p.row][@"mode"];if([mode isEqual:[self selected]])return;
 // Read-modify-write the Shield preferences so every other saved value (rules, switches, exceptions) is kept as it is.
 NSMutableDictionary *saved=[[NSDictionary dictionaryWithContentsOfFile:self.file] mutableCopy]?:[NSMutableDictionary dictionary];saved[@"PopupMode"]=mode;
 if(![saved writeToFile:self.file atomically:YES]){[self showMessage:@"Couldn’t Save" detail:@"Your previous pop-up setting is unchanged."];[self rebuildMenu];return;}
 notify_post("one.myxxdev.mybloxx.safariguard.changed");[self refreshFilesBackup];[self rebuildMenu];
}
@end
