"""RH-15-112526 source checks: the label, the retired Browser Rules switch, inline browser rules, redirect history allows, page memory,
Export Domains, the Photos look and gestures, and the Move safeguards. Source-level only: nothing here claims on-device behaviour."""
import re,sys
from pathlib import Path
root=Path(__file__).resolve().parent.parent
R=lambda p:(root/p).read_text()
bad=[]
def need(ok,msg):
    if not ok:bad.append(msg)
LABEL='RH-15-20261217'
# ---- label: one visible label everywhere, no suffix or prefix
need(f'#define MBX_RELEASE_LABEL "{LABEL}"' in R('Shared/MBXVersion.h'),'release label')
need(f'RELEASE_LABEL="{LABEL}"' in R('layout/DEBIAN/postinst') or f'RELEASE_LABEL={LABEL}' in R('layout/DEBIAN/postinst'),'installer label')
for f in ('Depiction/one.myxxdev.mybloxx.json','.github/workflows/build-deb-only.yml'):
    need(LABEL in R(f),'label in '+f)
visible=''.join(R(f) for f in ('Preferences/MBXHelpController.m','Preferences/MBXModernController.m','Shared/MBXHelp.h','Depiction/one.myxxdev.mybloxx.json'))
need('RH-15-111926' not in visible and 'RH-15-111626' not in visible,'no older visible label')
need(not re.search(r'RH-15-112526[-_ ][A-Za-z0-9]',R('Shared/MBXVersion.h')),'label has no suffix')
need(re.search(r'^Version: 6\.1201[0-9]{4}',R('control'),re.M) is not None,'Debian version sorts above the installed build')
# ---- Browser Rules switch retired, readers de-gated, migration and restore normalize
shield=R('Shared/MBXShield.h')
need('MBXShieldNormalizedRules' in shield,'normalizer exists')
verdict=shield[shield.index('MBXShieldPopupVerdict(NSDictionary'):][:600]
need('Enabled' not in verdict.split('}')[0] and 'BlockPopups' in verdict,'popup verdict needs only BlockPopups')
need('MBXMigrateBrowserRules' in R('Helper/MBXDefaults.inc') and R('Helper/MBXDefaults.inc').index('MBXMigrateBrowserRules();')<R('Helper/MBXDefaults.inc').index('MBXFillAbsentDefaults(&') ,'migration runs first in initDefaults')
setup=R('Helper/MBXSetup.inc')
need('MBXShieldNormalizedRules' in setup and 'MBXNoteBrowserRulesWereOff' in setup,'restoring a backup normalizes and notes it')
tweak=R('Companions/MBXShieldBrowser/Tweak.xm')
need('shouldBlock' in tweak and not re.search(r'\[\s*\w+\s*objectForKey:@"Enabled"\]|\[@"Enabled"\]',tweak),'browser tweak does not read Enabled')
allm=''.join(f.read_text() for f in (root/'Preferences').glob('*.m'))
need('Use My Browser Rules' not in allm.replace('Use My Browser Rules, ','') and '"Blocked Page Notices"' not in allm and 'MBXBrowserRulesController' not in allm,'retired rows and submenu are gone')
pc=R('Preferences/MBXPopupControlController.m')
order=[pc.index(x) for x in ('@"title":@"POP-UPS"','ruleSections.firstObject','@"title":@"POP-UP PERMISSIONS"')]
need(order==sorted(order),'page order: Block Browser Pop-Ups, Website Rules, Pop-Up Permissions')
need('MBXPopupControlController' in pc and 'UISegmentedControl' not in pc and '@"action":@"add"' in R('Preferences/MBXRulesController.m') and 'editKind' in R('Preferences/MBXRulesController.m'),'website rules page with Add, same editor')
# ---- App Redirect Protection: history allow is scoped and shares the live store
rd=R('Preferences/MBXRedirectController.m')
need('MBXShieldAddGrantFor' in rd and 'offerAllowForEntry' in rd and 'Allow Once' in rd and 'Always Allow' in rd,'history allow uses the shared permission store')
need(re.search(r'scheme\s*\?|hasScheme|@"scheme"\]',rd) is not None,'Allow Once depends on a recorded scheme')
need('tap the original link again' in rd,'history allow says tap the link again')
need('MBXShieldDismissActivity' in rd and 'MBXShieldClearActivityTypes' in rd,'dismiss one entry; clear history events only')
need('Opened' not in re.sub(r'//.*','',rd),'never claims Opened without evidence')
# ---- page memory
mb=R('Preferences/MBXMenuBase.m')
need('MBXNavRestore' in mb and 'MBXNavSave' in mb and 'WillEnterForeground' in mb and 'mybRefreshInPlace' in mb,'page memory and in-place refresh')
wl=mb[mb.index('setWithArray:@[@"MBXRulesController"'):][:900]
need('MBXPinController' not in wl and 'MBXLegacyController' not in wl and 'MBXPACViewController' not in wl,'PIN, Legacy and PAC screens are never restored')
need('12*3600' in mb.replace(' ','') or '43200' in mb,'saved route expires')
need('MBXNavClear' in R('Preferences/MBXModernController.m'),'root appearance clears stale state')
# ---- Export Domains
rc=R('Preferences/MBXRulesController.m')
need('Export Domains' in rc and 'exportTextForBlocked' in rc and 'UIActivityViewController' in rc and '[pattern]' in rc,'Export Domains: text, share, patterns')
need('writeToFile' in rc and 'removeItemAtURL' in rc or 'removeItemAtPath' in rc,'temporary export file is removed')
need('Nothing to Export' in rc,'empty export is explained')
# ---- Photos: shared look, top-title gesture with fallback, Move safeguards, scoping
pa=R('Companions/MBXPrivatePhotos/PrivateAlbum.m');tw=R('Companions/MBXPrivatePhotos/Tweak.x');ui=R('Companions/MBXPrivatePhotos/PrivateUI.m')
need('UIAlertController' not in pa and 'UIAlertController' not in tw,'Photos uses MYbloXX® One. sheets, not stock alerts')
need('MBXShieldSheet.h' in ui and 'MBXShield' in ui,'Photos shares the Shield sheet code')
need('Recently Deleted: Visible' in tw and 'Recently Deleted: Hidden' in tw and 'myxx_tapRecentlyDeleted' in tw and "taps.numberOfTapsRequired = 5" in tw[tw.index('MBXDeletedTapDelegate'):],'exact Recently Deleted text and the five-tap gesture')
need('myxx_titleTaps' in tw and 'numberOfTapsRequired = 5' in tw and 'AlbumsTitleLabel' in tw and 'TouchOnAlbumsTitle' in tw,'five taps on the Albums title')
need('AlbumsTitleAvailable' in tw,'tab gesture only remains as a fallback when the title cannot be found')
need('UIApplicationDidEnterBackgroundNotification' in tw,'backgrounding resets the count and locks the album')
need('Copied to Private Album' in pa and 'The original is still in Photos.' in pa and 'Moved to Private Album' in pa,'Move failure and success wording')
need('fileSize' in pa and pa.count('fetchAssetsWithLocalIdentifiers')>=2,'Move verifies size and confirms removal')
need('com.apple.mobileslideshow' in tw and 'com.apple.mobileslideshow' in R('Companions/MBXPrivatePhotos/MBXPrivatePhotos.plist'),'hooks are scoped to Photos')
need('Move' in pa and 'permanently removed from Photos' in pa,'Move asks first and says what happens')
# ---- tips and tour
need('MBXTipShowOnce' in pc and 'MBXTipShowOnce' in rd and 'MBXTipsReplay' in R('Preferences/MBXTroubleshootingController.m'),'tips with replay')
need('Dismissed' in R('Preferences/MBXTips.m') and 'ReplayCount' in R('Preferences/MBXTips.m') and 'ReplayCount' in R('Companions/MBXPrivatePhotos/PrivateUI.m'),'dismissal is remembered; Photos honours Replay Tips')
wc=R('Companions/MBXShieldRedirects/Welcome.h')
need('MYXXdev™ suggests blockAdSense' in wc and 'graph.facebook.com' in wc and 'Facebook and Messenger sign-in' in wc and 'Your choice' in wc,'tour recommends blockAdSense, says what it changes, warns about sign-in and leaves the choice')
need('MBXTourPageCount' in wc and wc.count('@"h":@"')==8 and 'UIAccessibilityIsReduceMotionEnabled' in wc and 'accessibilityViewIsModal' in wc and 'UIAccessibilityTraitHeader' in wc and 'UIFontMetrics' in wc,'tour is eight short pages and works with Reduce Motion, VoiceOver and larger text')
need('UIScrollViewDelegate' in wc and 'scrollToPage:' in wc and 'nextTapped' in wc and 'skipTapped' in wc and 'pagingEnabled' in wc,'swiping, Next and Skip all move between pages the same way')
need(all(k in wc for k in ('MBXTourWelcome','MBXTourRecommended','MBXTourDone','popBadge','playEntryForPage','celebrate')),'each page has one badge with its own one-shot entrance, and the last page gets a small celebration')
need('one.myxxdev.mybloxx.welcome.replay' in wc and 'one.myxxdev.mybloxx.welcome.replay' in R('Preferences/MBXTroubleshootingController.m') and 'welcomeObserveReplay()' in R('Companions/MBXShieldRedirects/Tweak.xm'),'the tour can be replayed from Help & Repair')
need('*Recommended' in R('Preferences/MBXModernController.m') and 'blockAdSenseRecommended' in R('Preferences/MBXModernController.m') and 'TourSawRecommendation' in R('Preferences/MBXModernController.m') and 'TourSawRecommendation' in wc,'*Recommended label plus a one-time tip that is skipped when the tour already said it')
need('MBXAdvancedSettingsController' not in R('Preferences/MBXModernController.m') and 'Advanced Diagnostics' not in R('Preferences/MBXModernController.m'),'Advanced and Advanced Diagnostics are gone from the main page')
if bad:print('\n'.join('FAIL: '+b for b in bad));sys.exit(1)
print('RH-15-112526 source checks passed.')
