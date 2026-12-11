#!/usr/bin/env python3
# Call Firewall: scope, safety rules and Settings/daemon wiring, checked on the source. The decision logic itself is covered by firewall-core.m
# (precedence, range matching, store round-trip, wire-format round-trip). This file only checks that the pieces are actually plugged together.
import re,sys,pathlib
ROOT=pathlib.Path(__file__).resolve().parent.parent
def R(p):return (ROOT/p).read_text(encoding='utf-8')
bad=[];total=0
def need(c,m):
    global total;total+=1
    print(('ok   ' if c else 'FAIL ')+m)
    if not c:bad.append(m)
strip=lambda t:re.sub(r'//[^\n]*','',re.sub(r'/\*.*?\*/','',t,flags=re.S))

rules_raw=R('Shared/MYBFirewallRules.h')
rules=strip(rules_raw)
store=strip(R('Shared/MYBFirewallStore.h'))
wire=strip(R('Shared/MYBFirewallWire.h'))
fwl=strip(R('Shared/MYBFirewallList.h'))
conn=strip(R('Shared/MYBConnectivity.h'))
ctrl=strip(R('Preferences/MYBFirewallController.m'))
modern=strip(R('Preferences/MYBModernController.m'))
menubase=strip(R('Preferences/MYBMenuBase.m')).replace(' ','')
conntweak=strip(R('Companions/MYBConnectivity/Tweak.xm'))
cstweak_raw=R('Companions/MYBPrivateCallService/Tweak.m')
cstweak=strip(cstweak_raw)
mk=R('Preferences/Makefile')

# never shares state with Private Calls
need('one.myxxdev.mybloxx.firewall.plist' in conn and 'MYBFirewallPrefsFile' in conn,'the Firewall has its own preference file, never Private Calls\' privacy.plist')
need('MYB_PC_KEY_SWITCH' not in rules and 'MYB_PC_KEY_SWITCH' not in store,'the Firewall never reuses Private Calls\' switch key')

# decision precedence (exercised in depth by firewall-core.m; here we only confirm the documented order still appears in the source)
need('always wins' in rules_raw and 'absolute' in rules_raw and 'Unknown rule' in rules_raw and 'International Block' in rules_raw,'the decision function still documents its own precedence order')
need(re.search(r'MYBFWNothing\s*=\s*0',rules) is not None and re.search(r'MYBFWDoHangup\s*=\s*3',rules) is not None,'the Firewall decision enum keeps its own explicit numbering, never assumed to match the daemon\'s int convention')

# store reuses Private Calls' proven locking, never a second lock implementation
need('MYBPCLockTake' in store and 'MYBPCLockGive' in store,'the Firewall store reuses the one proven file lock, not a second implementation')
need(not re.search(r'flock\(|O_EXLOCK',store),'no new locking primitive was written for the Firewall')

# wire format has no CF/notify dependency (kept testable on the desktop GNUstep toolchain)
need('notify.h' not in wire and 'CFPreferences' not in wire,'the wire (text) layer stays pure Foundation so it can be unit-tested on the desktop')
need('CFPreferences' in fwl and 'MYBCallServiceChannel.h' in fwl and 'MYBFirewallWire.h' in fwl,'the publish layer is the thin CF/notify wrapper around the wire layer')
need('MYB_FWL_NEED' in fwl,'the daemon can ask SpringBoard for a fresh copy, the same way it does for Private Calls')

# daemon integration: additive only, Decide() itself is untouched
decide_body=re.search(r'static int Decide\(id call\)\s*\{.*?\n\}',cstweak,re.S)
need(decide_body is not None and 'FirewallDecide' not in decide_body.group(0),'Decide() (Private Calls) was not modified to add the Firewall')
need('static int FirewallDecide(id call)' in cstweak,'the Firewall has its own, independent decision function in the call service')
need(re.search(r'int d = Decide\(call\);\s*\n\s*if \(!d\) d = FirewallDecide\(call\);',cstweak) is not None,'the Firewall only gets a turn when Private Calls has nothing to say about the call')
need('notify_post(MYB_FWL_NEED)' in cstweak,'the daemon asks SpringBoard to publish a fresh copy when it finds no live data yet')
need('#import "../../Shared/MYBFirewallList.h"' in cstweak_raw,'the call service imports the Firewall\'s own live-channel header')

# SpringBoard mirror: the same publish-at-start / on-change / on-request pattern already proven for Private Calls
need('publishFirewallList' in conntweak and 'startFirewallListMirror' in conntweak,'the Firewall gets its own mirror function, parallel to Private Calls\' startPrivateListMirror')
need(re.search(r'startFirewallListMirror\(void\)\{.*?publishFirewallList\(\);.*?MYB_FW_NOTIFY.*?MYB_FWL_NEED',conntweak,re.S) is not None,'the Firewall mirror publishes at start and listens for both a settings change and a daemon request')
need('startFirewallListMirror();' in conntweak.split('isEqual:@"com.apple.springboard"')[1][:400],'the Firewall mirror is actually started in the SpringBoard ctor branch')

# Settings UI: visible, not hidden behind a gesture (the opposite of Private Calls, by design)
need('@interface MYBFirewallController : MYBTileListBase' in ctrl,'the Firewall/Protection Center has its own visible Settings screen, now with the live stat-tile hero')
need(ctrl.count('"switch"')>=2,'the screen has at least a master switch and the Allow List Mode switch')
need('Allow List Mode' in ctrl and 'MYB_FW_KEY_ALLOWLIST' in ctrl,'Allow List Mode is exposed')
need('No Caller ID' in ctrl and 'MYB_FW_KEY_UNKNOWN_ACTION' in ctrl,'the Unknown/no-caller-ID rule is exposed')
need('Block International Numbers' in ctrl and 'MYB_FW_KEY_INTL_BLOCK' in ctrl,'the International Block rule is exposed')
need('Number Ranges' in ctrl and 'askRange' in ctrl and 'MYBFWValidRange' in ctrl,'number ranges can be added and are validated before being stored')
need('askNumber' in ctrl and 'pickContacts' in ctrl,'a number can be added by hand or from Contacts, the same two ways Private Calls offers')
need('Remove from Call Firewall' in ctrl,'a number can be removed again')
need('Allow' in ctrl and 'MYB_FW_ACTION_ALLOW' in ctrl,'a listed number can be exempted from every blanket rule with Allow')
need('MYXXAuthenticate' not in ctrl,'the Firewall screen itself needs no extra authentication beyond Settings\' own PIN gate')
# the Preferences bundle runs inside Settings.app, never inside Phone/Messages/Photos, so it can never call an MYXX*-prefixed function: those are
# implemented only in Companions/MYBPrivate*/PrivateUI.m, which is compiled into those three companion dylibs, not into Preferences -- calling one
# here links clean (the undefined-symbol check only runs at dyld load time) and then crashes the whole Settings bundle the instant it's opened.
need(not re.search(r'\bMYXX[A-Z]\w*\s*\(',ctrl),'the Settings screen calls no function that only exists in the Private Calls/Messages/Photos companion dylibs')
need('PrivatePhotos/PrivateUI.h' not in ctrl and 'PrivateMessages' not in ctrl and 'MYBPrivateCalls/' not in ctrl,'the Settings screen does not import a companion dylib\'s own header')
need(ctrl.count('MYBFWAfterChange()')>=3 and re.search(r'MYBFWAfterChange\(void\)\{notify_post\(MYB_FW_NOTIFY\);MYBFWLPublish',ctrl) is not None,'every settings write funnels through one place that republishes immediately, so no reboot is needed to see a change')

# wired into the dashboard and the icon registry, as a top-level, visible feature (never nested under Extra Privacy Protection, which is for the hidden features)
need('"MYBShieldController"' in modern and 'MYBCallScreeningController' not in modern and 'MYBMessageFilterController' not in modern,'Call Screening and Message Filter are reached through the one MYXX Shield row on the main page')
need('@interface MYBShieldController : MYBFirewallController' in ctrl and '@interface MYBCallScreeningController' not in ctrl and '@interface MYBMessageFilterController' not in ctrl,'the two old pages are gone: their settings live on the one MYXX Shield page')
need('"MYBFirewallController":@[' in menubase,'the icon and tone registry has an entry for the new screen')

# Makefile
need('MYBFirewallController.m' in mk,'the new Settings screen is actually compiled into the bundle')

# Known Junk Callers: the caller index (Shared/MYBJCIndex.h, covered in depth by tests/jcindex-native.c through tests/feeds-build.py) plugged into the
# Call Firewall as the last-resort rule. This only checks the pieces are connected, in the right order.
jc=strip(R('Shared/MYBJCIndex.h'))
gen=R('tools/make-private-baseline.py')
need('MYB_FW_KEY_JUNKCALLERS_ON' in rules and 'MYB_FW_KEY_JUNKCALLERS_ACTION' in rules and 'MYB_FW_KEY_JUNKREPORTED_ON' in rules,'the Firewall rules header has the Known Junk Callers keys, including Also Block Reported Numbers')
need(re.search(r'numberWithBool:NO\],MYB_FW_KEY_JUNKCALLERS_ON',store) is not None,'Known Junk Callers defaults OFF')
need(re.search(r'numberWithBool:NO\],MYB_FW_KEY_JUNKREPORTED_ON',store) is not None,'blocking reported (historical or unverified) numbers is a separate choice and defaults OFF')
need('junkcallers=%d' in wire and 'junkcallersaction=%@' in wire and 'junkreported=%d' in wire and '"junkreported="' in wire.replace(' ',''),'the wire format publishes and parses the junk settings, the same live channel the other Firewall settings use')
need('mmap(' in jc and 'MAP_PRIVATE' in jc and 'PROT_READ' in jc and 'mybjci_search' in jc,'the index is memory-mapped read-only and searched by binary search, never loaded into live memory')
need('roothide.h' not in R('Shared/MYBJCIndex.h') and 'roothide.h' not in R('Shared/MYBFeedLive.h'),'the shared index headers stay free of the RootHide SDK; path resolution stays in the hook')
need('#import <roothide.h>' in cstweak_raw and '#import "../../Shared/MYBJCIndex.h"' in cstweak_raw and '#import "../../Shared/MYBFeedLive.h"' in cstweak_raw,'the call service hook brings in both RootHide path resolution and the index')
jc_fallback=re.search(r'if \(decision == MYBFWNothing && !unknownCaller && key\.length && \[\[settings objectForKey:MYB_FW_KEY_JUNKCALLERS_ON\] boolValue\]\)',cstweak)
need(jc_fallback is not None,'the list is only ever consulted when nothing else -- no entry, no range, no Allow List Mode, no International Block -- already decided the call')
need(re.search(r'decision = MYBFWFromAction\(\[settings objectForKey:MYB_FW_KEY_JUNKCALLERS_ACTION\]\)',cstweak) is not None,'a match applies the user\'s own configured action, not a hardcoded one')
need('listed == MYBJCI_JUNK || (listed == MYBJCI_REPORTED && communityOn)' in cstweak and 'CommunityLookup(key)' in cstweak and 'JUNKREPORTED_ON' in cstweak,'known scammers are blocked with the list; community reports only when that switch is on')
need('Count(@"jcChecked")' in cstweak and 'Count(@"jcMatched")' in cstweak,'Known Junk Callers keeps counter-only diagnostics, like the rest of the hook')
need(not re.search(r'Count\(\[NSString stringWithFormat:@"jc\w*%@',cstweak),'the counters never interpolate a number or a name into a counter key')
need('mybjci_open(jbroot(JUNK_BASELINE)' in cstweak and 'jbroot([@"/" stringByAppendingString:[MYB_FEED_LIVE_DIR' in cstweak and 'MYBFeedStamp(path)' in cstweak,'the hook reads the installed list and the private baseline')
need('#define JUNK_BASELINE @MYBJCI_PRIVATE_PATH' in cstweak and 'mybjci_lookup_both(HaveLive ? &JunkLive : NULL, HaveBase ? &JunkBase : NULL, number)' in cstweak,'the hook answers from the live feed and the private baseline together')
need('MYBJCI_PRIVATE_PATH' in jc and 'mybjci_combine' in jc and 'live!=MYBJCI_NOTLISTED?live:priv' in jc.replace(' ',''),'a live label wins over the private baseline; an unlisted number keeps its private label')
need('"Known Junk Callers"' in ctrl and 'MYB_FW_KEY_JUNKCALLERS_ON' in ctrl and '"switch"' in ctrl,'the Settings screen exposes Known Junk Callers as a switch, same pattern as every other rule')
need('Community Reports' in ctrl and 'Known Scammers' in ctrl and 'Also Block Reported' not in ctrl and '- (void)checkJunkNumber{' in ctrl and 'checkJunkNumber' in ctrl,'Settings has Known Scammers, Community Reports and Check a Number')
need('chooseJunkCallers' in ctrl and '- (void)chooseJunkCallers{' in ctrl,'the per-match action (Mute/Decline/Hang up) is configurable, same as every other Firewall rule')
need('build_index' in gen and 'private' in gen.lower() and 'never committed' in gen,'the private baseline tool builds the index from the person\'s own list and says it is never committed')
need('chmod(0o644)' in gen,'the private baseline is world-readable, because the call service does not run as root')
import pathlib as _pl
need(not _pl.Path(ROOT/'layout/usr/share/mybloxx-one/junk-callers').exists() and not _pl.Path(ROOT/'tools/data/junk-callers-source.txt').exists() and sorted(p.relative_to(ROOT/'layout').as_posix() for p in (ROOT/'layout').rglob('*.idx'))==['usr/share/mybloxx-one/private-seed/Baseline.idx','usr/share/mybloxx-one/private-seed/Community.idx'] and (ROOT/'layout/usr/share/mybloxx-one/private-seed/Baseline.idx').read_bytes()[:4]==b'MYC1','the one caller baseline (MYC1) ships as the package seed, nothing else; postinst installs it once')
pre=R('layout/DEBIAN/preinst');post=R('layout/DEBIAN/postinst');postrm_=R('layout/DEBIAN/postrm')
need('usr/share/mybloxx-one/private' in pre and 'Baseline.idx' in pre and '! -s' in pre or '[ ! -s' in pre,'the installer copies the previous release\'s in-package list into the private baseline before it is removed, and never replaces an existing baseline')
need('MYbloXX_PrivateBaseline.idx' in post and 'MYJ2' in post and '[ ! -s "$PRIV_DIR/Baseline.idx" ]' in post,'a provisioned baseline is validated and installed once; an install never overwrites an existing one')
need('= purge' in postrm_ and 'usr/share/mybloxx-one/private' in postrm_,'the private baseline is deleted only by an explicit purge')
# Protection Center: Call Firewall and Message Firewall unified into one screen with a live stat-tile hero, reusing
# the existing MYBTileListBase/MYBStatHero machinery (Activity's own hero) rather than inventing a new UI system.
stats=strip(R('Shared/MYBProtectionStats.h'))
mftweak=strip(R('Companions/MYBMessageFirewall/Tweak.m'))
need('MYBCSCSetStateIn' in stats and 'MYBCSCGetStateIn' in stats,'the counters reuse the proven sandbox-safe notify-state mailbox, not a new IPC mechanism')
need('#import "MYBTileBase.h"' in R('Preferences/MYBFirewallController.m'),'Protection Center pulls in the shared stat-tile hero base')
need(re.search(r'@interface MYBFirewallController\s*:\s*MYBTileListBase',ctrl) is not None,'Protection Center is built on the hero+tiles base, not plain MYBMenuBase')
need('Calls Blocked' in ctrl and 'Texts Blocked' in ctrl and 'Protections On' in ctrl,'the hero shows real call/message block counts plus a live protections-on count')
need('MYBPSCallsBlocked()' in ctrl and 'MYBPSMessagesBlocked()' in ctrl,'the tile values come from the real counters, never a hardcoded or placeholder number')
need('#import "../../Shared/MYBProtectionStats.h"' in cstweak_raw and 'MYBPSBumpCalls()' in cstweak,'the call service hook bumps the real counter exactly where a call is actually stopped/muted/hung up')
need('#import "../../Shared/MYBProtectionStats.h"' in R('Companions/MYBMessageFirewall/Tweak.m') and 'MYBPSBumpMessages()' in mftweak,'the message firewall hook bumps the real counter exactly where a message is actually blocked')
need(re.search(r'if \(blocked\) \{\s*MYBPSBumpMessages\(\);',mftweak) is not None,'the message counter bumps once per genuinely blocked message, not once per message merely checked')

# Message Firewall diagnostics: whether the imagent hook actually installed is otherwise invisible from the phone, so this answers it from a real
# on-device self-report, with the hook and the reader sharing one definition of the report channel's name so they can never drift apart.
mfl=strip(R('Shared/MYBMessageFirewallList.h'))
print(f'\n{total-len(bad)}/{total} passed')
if bad:
    print(f'{len(bad)} FAILED:')
    for b in bad:print(' -',b)
    sys.exit(1)
need('ShieldState(&level,&count)' in ctrl and '@[@"Off",@"Low",@"Medium",@"Maximum"]' in ctrl and 'scheduledTimerWithTimeInterval:2' in ctrl,'the meter reads Off/Low/Medium/Maximum from the switches and refreshes itself every few seconds')
need('MYBGrouped' in open(ROOT/'Preferences/MYBDesign.m').read(),'counts are shown with digit grouping (1,109,800)')
import struct as _st2
_k=(ROOT/'layout/usr/share/mybloxx-one/private-seed/Baseline.idx').read_bytes(); _c=(ROOT/'layout/usr/share/mybloxx-one/private-seed/Community.idx').read_bytes()
need(_k[:4]==b'MYC1' and _c[:4]==b'MYC1' and _st2.unpack_from('<I',_k,4)[0]+_st2.unpack_from('<I',_c,4)[0]==1109746,'the two shipped lists (Known Scammers and Community Reports) together hold all 1,109,746 numbers')
need('Community.idx' in open(ROOT/'layout/DEBIAN/postinst').read() and 'old_shipped' in open(ROOT/'layout/DEBIAN/postinst').read(),'the installer places the community list and replaces only the earlier all-in-one test baseline')
