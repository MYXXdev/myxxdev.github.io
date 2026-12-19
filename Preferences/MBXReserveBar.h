// Privacy Protector on the main screen: always on, with three buttons for the 5% / 10% / 15% choice.
// The tweak lives in Companions/MBXReserve; this reads and writes the preference domain it reads (com.myxxdev.reserve):
// "enabled" (default On) and "threshold" (5, 10 or 15; anything else means 10). Everything else is fixed in the tweak.
// It never touches CommCenter, carrier bundles, SIM or eSIM, and never uses Airplane Mode.
#import <notify.h>
#import "../Companions/MBXReserve/Shared/RSVShared.h"
static NSString *const kRSVDomain=@RSV_DOMAIN;
static id RSVPref(NSString *key){CFPreferencesAppSynchronize((__bridge CFStringRef)kRSVDomain);return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key,(__bridge CFStringRef)kRSVDomain));}
static BOOL RSVFlag(NSString *key,BOOL fallback){id v=RSVPref(key);return [v isKindOfClass:NSNumber.class]?[v boolValue]:fallback;}
static void RSVSet(NSString *key,id value){CFPreferencesSetAppValue((__bridge CFStringRef)key,(__bridge CFPropertyListRef)value,(__bridge CFStringRef)kRSVDomain);CFPreferencesAppSynchronize((__bridge CFStringRef)kRSVDomain);notify_post(RSV_N_PREFS);}
static int RSVSavedLevel(void){id v=RSVPref(@"threshold");return RSVReserveLevel([v isKindOfClass:NSNumber.class]?[v doubleValue]:0);}
