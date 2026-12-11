#pragma once
// App Vault screens (SpringBoard only): Face ID, then a full-screen vault styled exactly like Private Album, with its own app grid. Tweak.m supplies the
// parts that need SpringBoard's internals; this file never reaches into them.
#import <UIKit/UIKit.h>

// Starts the check (Face ID, or the passcode if Allow Device Passcode is on) and opens the vault only on success. Ignored while one is already open or asking.
void MYXXVaultPresent(void);
// Closes it at once and forgets that it was unlocked (the phone locked, or a launch is under way).
void MYXXVaultCloseNow(BOOL animated);
BOOL MYXXVaultIsOpen(void);

// Supplied by Tweak.m.
extern void MYXXVaultOpenApp(NSString *bundle);                              // allows exactly this one launch, then launches it
extern void MYXXVaultChanged(NSArray<NSString *> *added, NSArray<NSString *> *removed);   // hide/show on the Home Screen, close what is running
