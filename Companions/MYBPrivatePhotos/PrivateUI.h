#pragma once
// The Private Album and Photos tips use MYbloXX® One.'s own Shield sheet, colours and logo (Shared/MYBShieldSheet.h), so a confirmation in Photos looks and
// behaves like one in Settings or on the Home Screen. This file is the only place that includes that header: it defines a class, so every other file
// reaches it through these functions.
#import <UIKit/UIKit.h>
UIColor *MYXXBackground(void);
UIColor *MYXXPanel(void);
UIColor *MYXXAccent(void);
UIColor *MYXXMuted(void);
UIImage *MYXXMarkImage(void);
void MYXXStyleNavigation(UINavigationController *navigation);
// One message with a single OK. ok: the positive look (a copy that was saved), otherwise the cautionary one.
void MYXXShowMessage(UIViewController *host, NSString *title, NSString *message, BOOL ok);
// The centered confirmation: exact text, closes by itself, or on any tap.
void MYXXShowConfirmation(UIViewController *host, NSString *text, NSString *symbol);
// Choices: each @{@"title",@"detail"(optional),@"style":@"primary"|@"secondary"|@"destructive"|@"cancel",@"handler":block(optional)}.
void MYXXShowChoice(UIViewController *host, NSString *title, NSString *message, NSString *symbol, NSArray<NSDictionary *> *choices);
// A short branded tip, shown once per key. Dismissal is remembered across upgrades; "Replay Tips" in MYbloXX® One. Settings shows them again.
void MYXXInstallFirstUseTip(NSString *key, NSString *heading, NSString *message, NSString *symbol,
                            NSArray<NSArray<NSString *> *> *(^enabledFacts)(void));
// Shared Face ID / device passcode check for the private views. proceed runs only after iOS reports success; a cancel or failure changes nothing.
void MYXXAuthenticate(UIViewController *host, NSString *reason, void (^proceed)(void));

// Face ID for Private Calls (kind 'c') and Private Conversations (kind 'm'). Phone and Messages cannot show Face ID themselves, so this hands the check to the
// One. Unlock app and unlocks only on a proof that app could make for THIS request (Shared/MYBUnlockProof.h). passcodeAllowed is the feature's own
// "Allow Device Passcode" setting; with it Off, anything but a successful Face ID leaves the view locked. proceed runs once, on the main queue.
void MYXXAuthenticateViaUnlock(UIViewController *host, int kind, BOOL passcodeAllowed, void (^proceed)(void));

// Lets Face ID run in a process whose own Info.plist does not name it (SpringBoard, Apple's apps). App Vault asks for Face ID itself, in SpringBoard.
void MYXXPrepareFaceID(void);
