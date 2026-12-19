#pragma once
#import <Foundation/Foundation.h>
#import "MBXOptions.h"
static inline NSString *MBXModeName(NSString *mode){if(![mode isKindOfClass:NSString.class]||!mode.length)return @"Default";if([mode containsString:@"+"])return MBXModeSummary(mode)?:mode;return @{@"Default":@"Default",@"allowY":@"allowY!",@"blockAdSense":@"blockAdSense",@"blockApple":@"noApple",@"blockSocials":@"noSocials",@"blockXXX":@"noXXX",@"MYbloXX":@"Default",@"MYbloXXnoXXX":@"noXXX",@"MYbloXXnoApple":@"noApple",@"MYbloXXnoSocials":@"noSocials",@"MYbloXXnoFB":@"noSocials",@"MYbloXXallowY":@"allowY!",@"Custom":@"Custom",@"Proxy":@"Proxy Override",@"Legacy":@"Legacy"}[mode]?:mode?:@"Default";}
// Dashboard / diagnostics text for the current selection: "Default", "Default + noXXX", "Default + blockAdSense + noXXX".
// Values that are not option selections (Proxy Override, Custom, unknown) fall back to MBXModeName.
static inline NSString *MBXModeDisplay(NSString *mode){return MBXModeSummary(MBXMigrateModeID(mode))?:MBXModeName(mode);}
