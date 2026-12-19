#pragma once
#import <Foundation/Foundation.h>
static const double MBXAccelerationMultiplier=100.0;
// Persist only app choices. Legacy master switches and tuning keys no longer
// control the engine. The internal removal gate is not a user preference.
static inline BOOL MBXAppControlServiceEnabled(NSDictionary *prefs){return ![prefs[@"Uninstalling"] boolValue];}
// "pause-<bundle id>": MYbloXX is off while that app is in front, without SuperSpeed Ads. "enabled-<bundle id>" is SuperSpeed Ads, which also steps blocking aside.
static inline BOOL MBXAppControlPaused(NSDictionary *prefs,NSString *app){
 return app.length&&([prefs[[@"enabled-" stringByAppendingString:app]] boolValue]||[prefs[[@"pause-" stringByAppendingString:app]] boolValue]);
}
static inline NSDictionary *MBXAppControlChoices(NSDictionary *prefs){
 NSMutableDictionary *choices=[NSMutableDictionary dictionary];
 for(NSString *key in prefs)if([key isKindOfClass:NSString.class]&&([key hasPrefix:@"enabled-"]||[key hasPrefix:@"pause-"])&&[key length]>6&&[prefs[key] respondsToSelector:@selector(boolValue)])choices[key]=@([prefs[key] boolValue]);
 return choices;
}
