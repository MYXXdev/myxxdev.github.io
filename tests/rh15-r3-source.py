from pathlib import Path
# RH-15-112526 (third pass): defaults, supervision first install, subpage titles, Photos tip, support rows, copy.
import re,sys,pathlib
R=lambda p:pathlib.Path(p).read_text()
bad=[]
def need(c,m):
    if not c:bad.append(m);print('FAIL:',m)
d=R('Shared/MYBDefaults.h');inc=R('Helper/MYBDefaults.inc');sup=R('Shared/MYBSupervision.h');keys=R('Shared/MYBSupervisionKeys.h')
# fresh-install defaults
need('enabled-' not in d and '@"speedyAds"' in inc and 'd[@"speedyAds"]=@{}' in inc,'every App Switch Control app starts unselected')
need('@"mode":@"Default"' in d and 'Hide' not in d and 'PrivateAlbum' not in d and 'Proxy' not in d,'defaults apply no optional mode, no Photos hiding and no proxy')
need('d[@"preferences"]=@{}' in inc,'no saved preference (private photos, proxy override) is set by a default')
# supervision on a fresh install: only management keys block it; bookkeeping keys do not
elig=sup[sup.index('MYBSupervisionEligibleForDefault'):sup.index('static inline int MYBChangeSupervision')]
need('HasManagementKeys' not in elig and 'already supervised' not in elig and 'details.count>' not in elig,'supervision is on from the first install; an already-supervised or managed device is taken over, not skipped')
need('takeover' in sup and 'originalDetails' in sup and 'Hand it back' in sup,'taking over records the original state and removal hands it back')
need('"Organization"' in keys.replace('@"','"') and 'MDM' in keys and 'ConfigurationURL' in keys,'organisation, MDM and enrolment keys mark a managed device')
need('MYBSupervisionEligibleForDefault' in inc and inc.index('MYBSupervisionEligibleForDefault')<inc.index('int rc=MYBApplyDefaultsSetup(setup,exceptions);',inc.index('MYBSupervisionEligibleForDefault')),'first install asks for eligibility before applying')
msg=R('Shared/MYBSupervisionMessage.h')
need('Supervised & protected by MYbloXX® One.' in msg and 'IsSupervised' in msg,'the branded footer is gated on supervision')
tw=R('Companions/MYBSupervisionSign/Tweak.xm')
need('systemBlueColor' in tw and 'UITapGestureRecognizer' in tw and 'openMYbloXXSettings' in tw,'the MYbloXX® One. word is tappable and opens the pane')
# subpage title reveal
mb=R('Preferences/MYBMenuBase.m')
need('mybRevealsTitle' in mb and 'scrollViewDidScroll' in mb and 'subTitleLabel' in mb and 'CGRectGetMidY(h)' in mb,'subpages reveal the small title from the middle of the hero title, like the main screen')
need('mybRevealsTitle' in R('Preferences/MYBDesign.m'),'the bar draws no title at rest on subpages')
# Phone uses the same first-use sheet and default seeding path as the other private features.
root=Path(__file__).resolve().parents[1]
phone=(root/'Companions/MYBPrivateCalls/PCPhone.m').read_text()
tip=phone.split("void PCPhoneInstall(void)",1)[1]
need('if (!PCSwitchOn()) return' in tip and 'MYXXInstallFirstUseTip' in tip and 'UIAlertController' not in tip,'Phone shows only the themed tip when Private Calls is on')
defaults=(root/'Helper/MYBDefaults.inc').read_text()
need('MYBSeedFlags(@"privacy.plist",@[MYB_PC_KEY_SWITCH' in defaults and 'if(have>=MYB_DEFAULTS_VERSION)return MYBSeedPrivateDefaults()' in defaults,'Private Calls is seeded on fresh installs and existing installations')
# Photos tip: both gestures, one sheet
pt=R('Companions/MYBPrivatePhotos/Tweak.x')
need('if (DeletedSwitchOn()) [facts addObject:' in pt and 'if (AlbumSwitchOn()) [facts addObject:' in pt and pt.count('MYXXInstallFirstUseTip')==1,'the Photos tip uses one sheet and includes only enabled gestures')
ui=R('Companions/MYBPrivatePhotos/PrivateUI.m')
need('UISceneDidActivateNotification' in ui and 'UIWindowDidBecomeKeyNotification' in ui and 'attempt(expected, remaining - 1)' in ui,'first-use presentation retries until an eligible foreground window is ready')
need('if ([defaults boolForKey:TipKey(key)]) return' in ui and 'if (host && facts.count && !Showing && !Pending.count)' in ui,'acknowledged and disabled tips are suppressed and only one sheet presents')
# support rows: only destinations the project names
hr=R('Preferences/MYBTroubleshootingController.m')
need('https://t.me/MYXXdevSupport"' in hr and 'https://myxxfm.com/donate' in hr and 'https://discord.gg/s33Xn4sX5f' in hr,'Help & Repair ships Discord, Telegram and the donation page')
# tour: brand-new carousel architecture (rewritten from scratch), a one-shot entrance per page, nothing that loops
wc=R('Companions/MYBShieldRedirects/Welcome.h')
need('played' in wc and 'containsIndex' in wc and 'addIndex' in wc,'each page plays its entrance once and never replays it')
need('HUGE_VALF' not in wc,'nothing loops forever')
# settings: no second rebuild during a push, title view exists before the push, dashboard does not rebuild unchanged
need('viewWillAppear' not in R('Preferences/MYBTileBase.m'),'tile pages are not rebuilt a second time while they are pushed')
need('- (UINavigationItem *)navigationItem' in mb and '- (void)setTitle:' in mb and 'heroNameLabel' in mb,'subpage title view is ready before the push and the hero label is found once')
md=R('Preferences/MYBModernController.m')
need('[self.menuSections isEqual:next]' in md and 'Return to Native Protection' not in md,'the dashboard is not rebuilt when nothing changed and has one Supervision & Legacy Mode row')
# banner: falls back on the helper status when Settings cannot read the system file
need('statusOwned' in tw and 'one.myxxdev.mybloxx.supervision.plist' in tw and '@"managed"' in R('Shared/MYBSupervision.h'),'the banner falls back on the helper status when Settings cannot read iOS files')
need('MYBSupervisionSign' in R('Makefile'),'the banner component is part of the package build')
# copy
shipped=''.join(R(f) for f in __import__('glob').glob('Preferences/*.m'))+R('Shared/MYBHelp.h')+R('Companions/MYBShieldRedirects/Welcome.h')
need('…' not in shipped and '—' not in shipped,'literal three dots and no em dashes in app text')
need("MYB_RELEASE_LABEL \"RH-15-20261201\"" in R('Shared/MYBVersion.h'),'exact release label')
sys.exit(1 if bad else print('RH-15-112526 pass-three source checks passed.') or 0)
