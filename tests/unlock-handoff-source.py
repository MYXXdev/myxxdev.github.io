import re,plistlib,sys
def rd(p):return open(p,encoding='utf-8').read()
f=[];
def need(c,m):
    if not c:f.append(m)
ui=rd('Companions/MYBPrivatePhotos/PrivateUI.m');app=rd('UnlockApp/OUAppDelegate.m');calls=rd('Companions/MYBPrivateCalls/PCPhone.m');msgs=rd('Companions/MYBPrivateMessages/PMUI.m')
adv=rd('Preferences/MYBAdvancedController.m');hdr=rd('Shared/MYBConnectivity.h');proof=rd('Shared/MYBUnlockProof.h')
# hosts
need('MYXXAuthenticateViaUnlock(host, \'c\', passcodeAllowed' in calls and 'MYBPrivPasscodeAllowedInFile' in calls,'Private Calls starts the Unlock handoff with the shared passcode switch')
need('MYXXAuthenticateViaUnlock(host, \'m\', passcodeAllowed' in msgs and 'MYBPrivPasscodeAllowedInFile' in msgs,'Private Conversations starts the Unlock handoff with the shared passcode switch')
need('MYXXAuthenticate(host' not in calls.replace('MYXXAuthenticateViaUnlock','') and 'MYXXAuthenticate(host' not in msgs.replace('MYXXAuthenticateViaUnlock',''),'Phone and Messages no longer call the passcode-only check directly')
tw=rd('Companions/MYBPrivatePhotos/Tweak.x')
need("MYXXAuthenticateViaUnlock(self, 'a', AlbumPasscodeOn()" in tw and "MYXXAuthenticateViaUnlock(top, 'd', DeletedPasscodeOn()" in tw and 'MYXXAuthenticate(' not in tw,'Private Album and Recently Deleted use the same Unlock handoff, with their own passcode switches')
need('MYBPrivPasscodeAllowed(privacyPrefs)' in tw,'Album and Recently Deleted read the shared Allow Device Passcode switch')
need("com.apple.mobileslideshow" in proof and "MYBU_KIND_ALBUM" in proof,'the proof accepts Photos as a host')
need('0.71 green:0.62 blue:1' in app and '0.82 green:0.69' not in app,'Unlock uses the MYbloXX violet palette, not gold')
# default Off, separate keys
need('AllowDevicePasscode' in hdr and 'MYB_PRIV_KEY_PASSCODE' in adv and adv.count('Allow Device Passcode')==1,'exactly one Allow Device Passcode switch exists in Settings')
need('MYB_PRIV_KEY_CALLS_PASSCODE' not in rd('tests/install-defaults-source.py') and not re.search(r'PASSCODE\s*[:=,].*YES|PasscodeAllowed\s*=\s*YES',adv),'the passcode switch is not defaulted On anywhere')
# the host only unlocks on a verified answer
need('mybu_verify(rq.r, kind, state)' in ui and 'if (code == MYBU_OK) { if (proceed) proceed(); }' in ui,'the host unlocks only when the answer verifies')
need('if (code == 0)' in ui,'an answer that does not verify is ignored and logged as H3')
need('arc4random_buf' in ui,'each request gets fresh random bytes')
need('MYBU_CANCELLED) { /* stays locked' in ui,'a cancelled answer opens nothing')
# fallback in host only when the companion could not be opened
need('mybu_host_fallback_allowed(0, passcodeAllowed)' in ui,'in-host passcode only when the companion did not open and the setting is On')
# companion
need('LAPolicyDeviceOwnerAuthenticationWithBiometrics' in app and 'mybu_after_biometrics' in app,'Unlock tries Face ID first, biometrics-only')
need(app.index('LAPolicyDeviceOwnerAuthenticationWithBiometrics')<app.index('LAPolicyDeviceOwnerAuthentication localizedReason') ,'the passcode policy only comes after the Face ID attempt')
need('request.fallback' in app and 'passcode:request' in app,'the passcode step runs only through the fallback decision')
need('mybu_seen_contains' in app and 'mybu_fresh' in app and 'mybu_parse' in app,'Unlock rejects malformed, expired and replayed requests')
need('jbroot' not in app and 'libroothide' not in app and 'MYBConnectivity' not in app and 'MYBWebsiteRules' not in app,'Unlock uses no jailbreak-root code')
need('bind(' not in app and 'bind(' not in ui,'no Unix socket is used')
need('UIPasteboard' not in app and 'UIPasteboard' not in ui,'no pasteboard channel')
plist=plistlib.loads(open('UnlockApp/Resources/Info.plist','rb').read())
need(plist['NSFaceIDUsageDescription'] and plist['CFBundleExecutable']=='OneUnlock' and plist['CFBundleIdentifier']=='one.myxxdev.mybloxx.unlock','Unlock Info.plist has the Face ID description and its own identity')
need(plist['CFBundleURLTypes'][0]['CFBundleURLSchemes']==['mybloxx-one-unlock'] and plist['SBAppTags']==['hidden'],'Unlock registers its scheme and is hidden')
mk=rd('UnlockApp/Makefile');need('APPLICATION_NAME = OneUnlock' in mk and 'LocalAuthentication' in mk and 'libroothide' not in mk,'Unlock Makefile')
need('UnlockApp' in rd('Makefile'),'Unlock is in the top-level build')
need('OneUnlock.app' in rd('layout/DEBIAN/postinst'),'postinst registers Unlock')
# diagnostics carry stages only
need(not re.search(r'NSLog\([^;]*(number|handle|address|body|text|conversation)',ui+app,re.I),'diagnostics name stages only')
# browser untouched by the handoff
need('OneBrowser' not in app and 'OneBrowser' not in ui,'authentication never touches the browser')
print('\n'.join('FAIL: '+x for x in f) or 'unlock handoff source checks passed');sys.exit(1 if f else 0)
