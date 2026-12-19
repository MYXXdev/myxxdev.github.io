// One structured status model for every surface that reports protection (Settings dashboard, diagnostics,
// Control Centre). It maps explicit machine-readable fields - never English message prefixes - to a kind, a short
// title, an explanation, a tone and two flags: `active` (the system is verifiably using MYbloXX’s rules) and
// `refresh` (a fresh helper verification would resolve the state). No kind is a bare "checking": every state
// either is a result or names the condition that prevents one.
//
// Input: the dictionary from MBXRuntimeStatusMirrored() - state, verification, mirrored, mirrorAge, verifiedAge.
//   intended     the user’s saved intent (State.plist enabled)
//   refreshError nil, or the exit status of the last attempt to ask the helper to publish a verification
#import <Foundation/Foundation.h>
#define MBX_STATUS_AWAIT_MAX_AGE 45.0   // seconds a published record may be and still count as "just applied, awaiting"
static inline NSDictionary *MBXStatusModel(NSDictionary *runtime,BOOL intended,NSNumber *refreshError){
 NSString *state=[runtime[@"state"] isKindOfClass:NSString.class]?runtime[@"state"]:@"error";
 NSString *verification=[runtime[@"verification"] isKindOfClass:NSString.class]?runtime[@"verification"]:nil;
 NSNumber *mirrorAge=[runtime[@"mirrorAge"] isKindOfClass:NSNumber.class]?runtime[@"mirrorAge"]:nil;
 #define MODEL(k,t,d,tone,act,ref) return @{@"kind":k,@"title":t,@"detail":d,@"tone":tone,@"active":@(act),@"refresh":@(ref)}
 if([state isEqual:@"configured"]){
  if([verification isEqual:@"applied"])MODEL(@"applied-verified",@"Ad Blocking is Enabled",@"MYbloXX® One. is working and using your latest rules.",@"positive",YES,NO);
  if([verification isEqual:@"identity-unavailable"])MODEL(@"applied-unidentified",@"Protection applied",@"MYbloXX® One. is on, but iOS will not confirm which rules it is using. This is not a verified result.",@"neutral",YES,NO);
  if([verification isEqual:@"stale"])MODEL(@"stale",@"Needs attention",@"Your phone is using older rules. Tap Repair to use the latest ones.",@"warning",NO,YES);
  if([verification isEqual:@"not-applied"])MODEL(@"not-applied",@"Needs attention",@"MYbloXX® One. is set up, but iOS is not using it yet. Tap Repair to fix it.",@"warning",NO,YES);
  if(refreshError&&refreshError.intValue!=0)MODEL(@"verification-unavailable",@"Can’t confirm protection",([NSString stringWithFormat:@"MYbloXX® One. is set up, but it could not be checked (error %d).",refreshError.intValue]),@"warning",NO,NO);
  if(mirrorAge&&mirrorAge.doubleValue>=0&&mirrorAge.doubleValue<=MBX_STATUS_AWAIT_MAX_AGE)MODEL(@"configured-awaiting",@"Confirming protection",@"Checking that it is working...",@"neutral",NO,YES);
  MODEL(@"verification-unavailable",@"Can’t confirm protection",@"MYbloXX® One. is set up, but it has not checked in recently.",@"warning",NO,YES);
 }
 if([state isEqual:@"disabled"]){
  if(intended)MODEL(@"not-applied",@"Needs attention",@"Protection is on, but it is not set up on this iPhone. Tap Repair to fix it.",@"warning",NO,YES);
  MODEL(@"disabled",@"Ad Blocking is Disabled",@"",@"neutral",NO,NO);
 }
 if([state isEqual:@"target-missing"])MODEL(@"config-missing",@"Needs attention",@"Protection is not set up right now. This is normal after a restart. Tap Repair if it stays like this.",@"warning",NO,YES);
 if([state isEqual:@"target-invalid"])MODEL(@"config-invalid",@"Needs attention",@"Protection needs to be rebuilt. Tap Repair to fix it.",@"warning",NO,YES);
 if([state isEqual:@"legacy-url"])MODEL(@"legacy",@"Needs attention",@"An older setup is still installed. Tap Repair to update it.",@"warning",NO,NO);
 if([state isEqual:@"experiment"])MODEL(@"experiment",@"Experiment active",@"A test setup is running. Turn it off before using MYbloXX® One.",@"warning",NO,NO);
 if([state isEqual:@"foreign"])MODEL(@"foreign",@"Another configuration",@"Another app is managing your connection. MYbloXX® One. leaves it alone.",@"warning",NO,NO);
 if([state isEqual:@"unverified"]){
  if(refreshError&&refreshError.intValue!=0)MODEL(@"verification-unavailable",@"Can’t confirm protection",([NSString stringWithFormat:@"MYbloXX® One. could not check protection (error %d).",refreshError.intValue]),@"warning",NO,NO);
  MODEL(@"verification-unavailable",@"Can’t confirm protection",@"MYbloXX® One. could not check protection right now.",@"warning",NO,YES);
 }
 MODEL(@"error",@"Status unreadable",@"Protection could not be checked. Tap Repair or reopen Settings.",@"warning",NO,YES);
 #undef MODEL
}
