#!/usr/bin/env python3
"""App Vault source wiring. No iOS available here, so this checks the pieces are present and joined up; CI compiles them."""
import re,sys,pathlib
r=pathlib.Path(__file__).resolve().parent.parent
bad=[]
def need(c,m):
  if not c:bad.append(m)
def rd(p):return (r/p).read_text()
t=rd('Companions/MYBAppVault/Tweak.m');u=rd('Companions/MYBAppVault/VaultUI.m');h=rd('Shared/MYBAppVault.h');mk=rd('Companions/MYBAppVault/Makefile')
need('Companions/MYBAppVault' in rd('Makefile'),'root Makefile builds App Vault')
need('PrivateUI.m' in mk and 'VaultUI.m' in mk and 'LocalAuthentication' in mk,'vault Makefile reuses the private UI and links LocalAuthentication')
need('com.apple.springboard' in rd('Companions/MYBAppVault/MYBAppVault.plist') and 'com.apple.Preferences' in rd('Companions/MYBAppVault/MYBAppVault.plist'),'filter limited to SpringBoard and Settings')
for sel in ('isIconVisible:','hasHiddenTag','_canExecuteTransitionRequest:forExecution:','publishBulletinRequest:destinations:','_publishBulletinRequest:forSectionID:forDestinations:alwaysToLockScreen:','sendEvent:','setSpecifiers:','allApplications'):
  need(sel in t,'hook present: '+sel)
need('declineWithReason:' in t and 'Authorized(bundle)' in t,'launch gate declines unless the vault authorized this one launch')
need('tapCount != 5' in t,'five taps on the clock')
need('com.apple.springboard.lockstate' in t and 'MYXXVaultCloseNow' in t,'vault closes when the phone locks')
need('SigIs(' in t and 'class_replaceMethod' in t,'every hook checks the method shape first and only touches its own class')
for w in ('Add Apps','Restore App','Open','Done','MYXXAuthenticate'.replace('MYXXAuthenticate','LAContext')):need(w in u,'vault UI has '+w)
need('MYXXPrepareFaceID' in u and 'MYXXStyleNavigation' in u and 'MYXXMarkImage' in u,'vault reuses the private look and Face ID setup')
need('Window = nil' in u and 'LAPolicyDeviceOwnerAuthenticationWithBiometrics' in u,'vault keeps no unlocked state after it is dismissed')
need('MYBLockEligible' in u,'ineligible system apps are never offered')
need('writeToFile' in h and 'notify_post' in h,'state is one plist plus a change notice')
need('MYBVaultSet' in rd('Companions/MYBPrivateSpotlight/Tweak.m'),'Spotlight filter hides vaulted apps')
need('App Vault' in rd('Preferences/MYBAdvancedController.m'),'Private Items help mentions App Vault')
need(not re.search(r'apphide|cypwn',t+u+h,re.I),'no AppHide code or names copied')
print('\n'.join('FAIL: '+b for b in bad) or 'appvault-source ok');sys.exit(1 if bad else 0)
