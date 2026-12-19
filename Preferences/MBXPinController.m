#import "MBXMenuBase.h"
#import "MBXDesign.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import "MBXTips.h"
#import "../Shared/MBXPinClient.h"
// noXXX PIN: set, change and remove a four-digit PIN. The PIN itself is checked and stored only by the privileged helper
// (Helper/MBXPin.inc). This screen reads the one public status file, which holds no secret.
@interface MBXPinController : MBXMenuBase @property(nonatomic,weak) UIViewController *popupHost; @end
@implementation MBXPinController
// When the PIN is managed from a popup, messages and prompts are shown on the screen that opened it.
- (UIViewController *)shownOn{return self.popupHost?:self;}
- (void)popupDone{}
- (NSDictionary *)pinState{return [NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/PinState.plist")]?:@{};}
- (BOOL)pinEnabled{return [self.pinState[@"enabled"] boolValue];}
- (NSString *)heroEyebrow{return @"Keep noXXX on";}
- (NSString *)heroTitle{return @"noXXX PIN";}
- (NSString *)heroDetail{return self.pinEnabled?@"A four-digit PIN is required to weaken noXXX.":@"Ask for a four-digit PIN before noXXX can be weakened.";}
- (void)rebuildMenu{
 self.title=@"noXXX PIN";BOOL on=self.pinEnabled;
 NSMutableArray *rows=[NSMutableArray array];
 [rows addObject:@{@"title":on?@"Change PIN":@"Set PIN",@"detail":on?@"PIN protection is on":@"PIN protection is off",@"icon":@"lock.fill",@"tone":@(MBXToneTeal),@"action":on?@"changePIN":@"setPIN"}];
 if(on)[rows addObject:@{@"title":@"Remove PIN",@"detail":@"Needs the current PIN",@"icon":@"lock.open",@"tone":@(MBXToneBlue),@"action":@"removePIN"}];
 self.menuSections=@[
  @{@"title":@"",@"rows":rows,@"footer":@"With a PIN, anything that would weaken your protection asks for it first."},
  @{@"title":@"GOOD TO KNOW",@"rows":@[@{@"title":@"A forgotten PIN cannot be recovered.",@"detail":@"There is no reset code. Removing MYbloXX® One. clears it.",@"icon":@"exclamationmark.circle",@"tone":@(MBXToneBlue)}],@"footer":@"Wrong PINs are slowed down. This stops accidental and casual changes. The PIN is never saved in a backup."}];
 [self.tableView reloadData];
}
- (void)finish:(int)rc output:(NSString *)out success:(NSString *)ok{
 if(rc==0){MBXComplete([self shownOn],YES,ok,nil);[self popupDone];if(!self.popupHost)[self rebuildMenu];return;}
 MBXComplete([self shownOn],NO,@"PIN Not Saved",MBXPinOutcomeText(rc,out));if(!self.popupHost)[self rebuildMenu];
}
- (void)runPIN:(NSString *)action input:(NSString *)input success:(NSString *)ok{
 NSString *helper=MBXPath(@"/usr/sbin/MYXXdev/MYbloXXOne/MYXXdev");MBXProgress([self shownOn],@"Saving");__weak typeof(self) weak=self;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{NSString *out=nil;int rc=MBXPinHelperRun(helper,@[action],input,&out);dispatch_async(dispatch_get_main_queue(),^{[weak finish:rc output:out success:ok];});});
}
- (NSDictionary *)pinField:(NSString *)placeholder{return @{@"placeholder":placeholder,@"keyboard":@(UIKeyboardTypeNumberPad),@"secure":@YES};}
- (void)setPIN{
 MBXInput([self shownOn],@"Set a PIN",@"Choose four digits you will remember. There is no way to recover them.",@[[self pinField:@"New PIN"],[self pinField:@"Confirm PIN"]],@"Save PIN",^(NSArray *v){
  NSString *a=v.count>0?v[0]:@"",*b=v.count>1?v[1]:@"";
  if(!MBXPinFormatValid(a)){MBXComplete([self shownOn],NO,@"PIN Not Saved",@"A PIN is exactly four digits.");return;}
  if(![a isEqual:b]){MBXComplete([self shownOn],NO,@"PIN Not Saved",@"The two PINs are different.");return;}
  [self runPIN:@"pinset" input:a success:@"PIN Saved"];
 });
}
- (void)changePIN{
 MBXInput([self shownOn],@"Change PIN",@"Enter the current PIN, then the new one.",@[[self pinField:@"Current PIN"],[self pinField:@"New PIN"],[self pinField:@"Confirm new PIN"]],@"Save PIN",^(NSArray *v){
  NSString *old=v.count>0?v[0]:@"",*a=v.count>1?v[1]:@"",*b=v.count>2?v[2]:@"";
  if(!MBXPinFormatValid(old)||!MBXPinFormatValid(a)){MBXComplete([self shownOn],NO,@"PIN Not Saved",@"A PIN is exactly four digits.");return;}
  if(![a isEqual:b]){MBXComplete([self shownOn],NO,@"PIN Not Saved",@"The two new PINs are different.");return;}
  [self runPIN:@"pinset" input:[NSString stringWithFormat:@"%@\n%@",old,a] success:@"PIN Changed"];
 });
}
- (void)removePIN{
 MBXInput([self shownOn],@"Remove PIN",@"Enter the current PIN. noXXX will no longer ask for it.",@[[self pinField:@"Current PIN"]],@"Remove PIN",^(NSArray *v){
  NSString *old=v.count>0?v[0]:@"";if(!MBXPinFormatValid(old)){MBXComplete([self shownOn],NO,@"PIN Not Removed",@"A PIN is exactly four digits.");return;}
  [self runPIN:@"pinremove" input:old success:@"PIN Removed"];
 });
}
@end

// The small gear on the noXXX button opens this popup. Set, change and remove all happen right here, on the screen that opened it.
void MBXPinPopup(UIViewController *host){
 UIViewController *pin=[NSClassFromString(@"MBXPinController") new];if(!pin||!host)return;
 [pin setValue:host forKey:@"popupHost"];objc_setAssociatedObject(host,"mbxPinHelper",pin,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 BOOL on=[[NSDictionary dictionaryWithContentsOfFile:MBXMobileFile(@"/var/mobile/Library/MYbloXXOne/PinState.plist")][@"enabled"] boolValue];
 NSMutableArray *actions=[NSMutableArray array];
 [actions addObject:@{@"title":on?@"Change PIN":@"Set PIN",@"style":@"primary",@"handler":^{((void(*)(id,SEL))objc_msgSend)(pin,NSSelectorFromString(on?@"changePIN":@"setPIN"));}}];
 if(on)[actions addObject:@{@"title":@"Remove PIN",@"style":@"destructive",@"handler":^{((void(*)(id,SEL))objc_msgSend)(pin,NSSelectorFromString(@"removePIN"));}}];
 [actions addObject:@{@"title":@"Close",@"style":@"cancel",@"handler":^{}}];
 MBXShieldChoice(host,@"noXXX PIN",on?@"A four-digit PIN is needed to weaken noXXX. A forgotten PIN cannot be recovered.":@"Ask for a four-digit PIN before noXXX can be weakened. A forgotten PIN cannot be recovered.",@[],@"lock.fill",0,actions);
}
