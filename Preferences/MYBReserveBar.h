// MYXX Reserve on the main screen: one bar with the on/off switch that opens the 5% / 10% / 15% choice in place, like Blocking Mode.
// The tweak lives in Companions/MYXXReserve; this reads and writes the preference domain it reads (com.myxxdev.reserve):
// "enabled" (default On) and "threshold" (5, 10 or 15; anything else means 10). Everything else is fixed in the tweak.
// It never touches CommCenter, carrier bundles, SIM or eSIM, and never uses Airplane Mode.
#import <notify.h>
#import "../Companions/MYXXReserve/Shared/RSVShared.h"
static NSString *const kRSVDomain=@RSV_DOMAIN;
static id RSVPref(NSString *key){CFPreferencesAppSynchronize((__bridge CFStringRef)kRSVDomain);return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key,(__bridge CFStringRef)kRSVDomain));}
static BOOL RSVFlag(NSString *key,BOOL fallback){id v=RSVPref(key);return [v isKindOfClass:NSNumber.class]?[v boolValue]:fallback;}
static void RSVSet(NSString *key,id value){CFPreferencesSetAppValue((__bridge CFStringRef)key,(__bridge CFPropertyListRef)value,(__bridge CFStringRef)kRSVDomain);CFPreferencesAppSynchronize((__bridge CFStringRef)kRSVDomain);notify_post(RSV_N_PREFS);}
static int RSVSavedLevel(void){id v=RSVPref(@"threshold");return RSVReserveLevel([v isKindOfClass:NSNumber.class]?[v doubleValue]:0);}
// The level rows that open under the bar.
static NSArray *MYBReserveLevelRows(void){
 NSArray *specs=@[
  @{@"level":@5,@"icon":@"5.circle.fill",@"detail":@"Runs the phone lower before it sleeps. Less safety margin."},
  @{@"level":@10,@"icon":@"10.circle.fill",@"detail":@"Recommended. Sleeps with a comfortable margin."},
  @{@"level":@15,@"icon":@"15.circle.fill",@"detail":@"Sleeps earlier. The biggest safety margin."}];
 NSMutableArray *rows=[NSMutableArray array];
 for(NSDictionary *s in specs)[rows addObject:@{@"title":[NSString stringWithFormat:@"%@%%",s[@"level"]],@"detail":s[@"detail"],@"icon":s[@"icon"],@"tone":@(MYBToneViolet),@"pick":s[@"level"],@"inline":@YES}];
 return rows;
}
