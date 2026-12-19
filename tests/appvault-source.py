#!/usr/bin/env python3
"""One. Vault source wiring. No iOS available here, so this checks the pieces are present and joined up; CI compiles them."""
import re,sys,pathlib
r=pathlib.Path(__file__).resolve().parent.parent
bad=[]
def need(c,m):
  if not c:bad.append(m)
def rd(p):return (r/p).read_text()
t=rd('Companions/MBXAppVault/Tweak.m');u=rd('Companions/MBXAppVault/VaultUI.m');h=rd('Shared/MBXAppVault.h');mk=rd('Companions/MBXAppVault/Makefile')
need('Companions/MBXAppVault' in rd('Makefile'),'root Makefile builds One. Vault')
need('PrivateUI.m' in mk and 'VaultUI.m' in mk and 'LocalAuthentication' in mk,'vault Makefile reuses the private UI and links LocalAuthentication')
need('com.apple.springboard' in rd('Companions/MBXAppVault/MBXAppVault.plist') and 'com.apple.Preferences' in rd('Companions/MBXAppVault/MBXAppVault.plist'),'filter limited to SpringBoard and Settings')
for sel in ('isIconVisible:','hasHiddenTag','_canExecuteTransitionRequest:forExecution:','publishBulletinRequest:destinations:','_publishBulletinRequest:forSectionID:forDestinations:alwaysToLockScreen:','sendEvent:','setSpecifiers:','allApplications'):
  need(sel in t,'hook present: '+sel)
need('declineWithReason:' in t and 'Authorized(bundle)' in t,'launch gate declines unless the vault authorized this one launch')
need('tapCount != 5' in t,'five taps on the clock')
need('com.apple.springboard.lockstate' in t and 'MBXVaultCloseNow' in t,'vault closes when the phone locks')
need('SigIs(' in t and 'class_replaceMethod' in t,'every hook checks the method shape first and only touches its own class')
for w in ('Add Apps','Restore App','Open','Done','MBXAuthenticate'.replace('MBXAuthenticate','LAContext')):need(w in u,'vault UI has '+w)
need('MBXPrepareFaceID' in u and 'MBXStyleNavigation' in u and 'MBXMarkImage' in u,'vault reuses the private look and Face ID setup')
need('Window = nil' in u and 'LAPolicyDeviceOwnerAuthenticationWithBiometrics' in u,'vault keeps no unlocked state after it is dismissed')
need('MBXLockEligible' in u,'ineligible system apps are never offered')
need('writeToFile' in h and 'notify_post' in h,'state is one plist plus a change notice')
need('MBXVaultSet' in rd('Companions/MBXPrivateSpotlight/Tweak.m'),'Spotlight filter hides vaulted apps')
need('One. Vault' in rd('Preferences/MBXAdvancedController.m'),'Private Items help mentions One. Vault')
need(not re.search(r'apphide|cypwn',t+u+h,re.I),'no AppHide code or names copied')
print('\n'.join('FAIL: '+b for b in bad) or 'appvault-source ok');sys.exit(1 if bad else 0)
