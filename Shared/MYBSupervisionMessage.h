#pragma once
// Branded supervision message (Settings), decided here so it can be tested without UIKit.
//
// The footer is a Settings presentation choice. Eligibility depends on the actual
// supervision flag, while the wording still reflects MYbloXX protection status.
#import <Foundation/Foundation.h>
#import "MYBSupervisionKeys.h"

#define MYB_SUPERVISION_TEXT_ON @"Supervised & protected by MYbloXX® One."
#define MYB_SUPERVISION_TEXT_OFF @"MYbloXX® One. protection is disabled."
#define MYB_SUPERVISION_TEXT_LEGACY @"Supervised by a MYbloXX® One. Legacy profile."

// Real protection: native blocking switched on, or a MYbloXX® One. Legacy profile that iOS reports as installed.
static inline BOOL MYBSupervisionProtected(NSDictionary *state,NSDictionary *profileRecord){
 if([state isKindOfClass:NSDictionary.class]&&[state[@"enabled"] boolValue])return YES;
 NSDictionary *check=[profileRecord isKindOfClass:NSDictionary.class]?profileRecord[@"checks"][@"net.myxxdev.mybloxx"]:nil;
 return [check isKindOfClass:NSDictionary.class]&&[check[@"state"] isEqual:@"installed"];
}
// The text to show, or nil to leave iOS's own text alone.
static inline NSString *MYBSupervisionMessage(NSDictionary *details,NSDictionary *record,NSDictionary *state,NSDictionary *profileRecord){
 (void)record;
 if(![details isKindOfClass:NSDictionary.class]||![details[@"IsSupervised"] boolValue])return nil; // an unsupervised device never gets a message from here
 if([state isKindOfClass:NSDictionary.class]&&[state[@"enabled"] boolValue])return MYB_SUPERVISION_TEXT_ON;
 return MYBSupervisionProtected(state,profileRecord)?MYB_SUPERVISION_TEXT_LEGACY:MYB_SUPERVISION_TEXT_OFF;
}
