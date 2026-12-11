#!/usr/bin/env python3
# MYXX Reserve (folded into MYbloXX, pass 15): scope, wiring, honest copy, nothing near delivery or carrier code.
import re,sys,pathlib
ROOT=pathlib.Path(__file__).resolve().parent.parent
def R(p):return (ROOT/p).read_text(encoding='utf-8')
bad=[]
def need(c,m):
    print(('ok   ' if c else 'FAIL ')+m)
    if not c:bad.append(m)
D='Companions/MYXXReserve/'
strip=lambda t:re.sub(r'//[^\n]*','',re.sub(r'/\*.*?\*/','',t,flags=re.S))
src=''.join(strip(R(D+f)) for f in ('Core/Tweak.m','Display/Display.m','Thermal/Thermal.m','Power/main.c'))+strip(R('Preferences/MYBReserveBar.h'))+strip(R('Preferences/MYBModernController.m').split('- (NSArray *)reserveRows')[1].split('@end')[0])
need(not re.search(r'CommCenter|CarrierBundle|CTCellularPlan|CoreTelephony|IMDaemon|imagent|sms\.db|sqlite3',src),'Reserve has no CommCenter, carrier, eSIM, telephony or message-delivery code')
for f in ('Core/MYXXReserve.plist','Display/MYXXReserveDisplay.plist'):need('com.apple.springboard' in R(D+f) and 'UIKit' not in R(D+f),f+' loads in SpringBoard only, never every UIKit process')
need('thermalmonitord' in R(D+'Thermal/MYXXReserveThermal.plist') and 'Bundles' not in R(D+'Thermal/MYXXReserveThermal.plist'),'the CPU slowdown hook loads in thermalmonitord only')
need('Companions/MYXXReserve' in R('Makefile') and 'chmod 4755' in R('Makefile') and 'usr/libexec/myxxreserved' in R('Makefile'),'built with the package; the helper is made setuid so it starts as root')
main=R('Preferences/MYBModernController.m')
need('MYBReserveController' not in main and 'MYBReserveController.m' not in R('Preferences/Makefile') and not (ROOT/'Preferences/MYBReserveController.m').exists() and '@"reserveBar":@YES' in main and '[self reserveRows]' in main,'MYXX Reserve is the bar on the main screen itself, with no second MYXX Reserve page behind it')
ctl=R('control');need('com.myxxdev.reserve' in ctl and 'xyz.cypwn.sentinel' in ctl and 'ai.paisseon.reverie' in ctl,'the package replaces standalone Reserve and conflicts with Sentinel and Reverie')
ui=R('Preferences/MYBReserveBar.h')+main
need('"enabled"' in ui and not any(('@"%s"'%k) in ui for k in ('autoEnter','spoofPercent','blockWakes','lowPowerMode','silenceFocus','pauseMedia','radioIsolation','throttleCPU','rearmMinutes')),'Settings has the one MYXX Reserve switch and none of the removed options')
need(ui.count('toggle.key=@"enabled"')==1,'exactly one Reserve switch, inside the bar')
for gone in ('RSVRequestQuickTest','RSVRequestFullTest','RSVRequestPing','RSV_BUILD','RSV_VERSION','Check Connection','Quick Test','Full Reserve Test','Airplane'):need(gone not in ui.replace('never uses Airplane Mode',''),'Settings no longer has '+gone)
core=R(D+'Core/Tweak.m')
sh=R(D+'Shared/RSVShared.h')
need('RSVPrefBool(@"enabled", YES)' in core and 'RSVReserveLevel(' in core,'the one switch defaults On and the level comes from the saved choice')
need(re.search(r'RSVReserveLevel\(double saved\)\s*\{[^}]*saved == 5[^}]*saved == 15[^}]*:\s*10',sh,re.S) is not None,'only 5, 10 or 15 are accepted; anything else means 10')
need('reserveExpanded' in ui and '@"reserveBar":@YES' in ui and ui.count('@"pick"')>=1 and all(('@%d'%n) in ui for n in (5,10,15)),'one bar with the switch expands to the 5%, 10% and 15% choices')
need('MYBReserveInfoController' in ui and 'MYBReserveInfoController.m' in R('Preferences/Makefile') and 'How SleepTrax works' in ui,'the How MYXX Reserve works page is linked and built')
info=R('Preferences/MYBReserveInfoController.m')
need('private' in info and 'Plug in a charger' in info and 'jailbreak' not in info.lower() and 'jailbreak' not in main.split('- (NSArray *)reserveRows')[1].split('- (NSIndexPath')[0].lower(),'the copy talks about keeping private items private, not saving the jailbreak')
need(all(w not in strip(core) for w in ('RSVRadioIsolation','changedAirplane','SBAirplaneModeController','setInAirplaneMode','_handlePhysicalButtonEvent','hook_physicalButton','RSVSetRearmLatch','RSVLatchBlocks','latchSince','RSVQuickTest','gIsFullTest','RSVHandleRequest','RSV_N_REQUEST')),'Core has no Airplane Mode, Volume Up recovery, re-arm wait, tests or request channel')
need('RSVOnPower()) RSVRecover' in core.replace('\n',' ').replace('  ',' ') or 'if (power) RSVRecover(@"power connected", YES);' in core,'plugging in power still wakes it')
need('Plug in power to wake' in core and 'Volume Up' not in core,'the black screen says to plug in power')
need(not (ROOT/(D+'CC')).exists() and 'CC' not in R(D+'Makefile').split('SUBPROJECTS')[1].split('\n')[0].split(),'no Reserve Control Center bundle')
need('RSV_VERSION' not in R(D+'Shared/RSVShared.h') and not (ROOT/(D+'README-upstream-0.2.2.md')).exists(),'no separate Reserve version is shown or kept')
need('reserve[@"enabled"]==nil||[reserve[@"enabled"] boolValue]' in R('Helper/MYBAdsFilter.inc') and 'spoofPercent' not in R('Helper/MYBAdsFilter.inc'),'the in-app percentage filter follows the one switch')
need('inside apps' in ui.lower() and 'MYBReserveDisplayBundles' in R('Helper/MYBAdsFilter.inc') and 'MYXXReserveDisplay.plist' in R('Helper/MYBAdsFilter.inc') and 'com.apple.UIKit' not in R('Shared/MYBAdsFilter.h').split('MYBReserveDisplayBundles')[1].split('MYBFilterDataMatches')[0].replace('![b isEqual:@"com.apple.UIKit"]',''),'the adjusted percentage reaches apps through a helper-written app list, never every UIKit process')
need('syncReserveFilter' in ui and ui.count('adsfilter')>=1,'switching Reserve updates the app list')
need('Sentinel or Reverie binaries' in R(D+'Makefile'),'provenance note: original code, no Sentinel or Reverie binaries')
sys.exit(1 if bad else 0)
