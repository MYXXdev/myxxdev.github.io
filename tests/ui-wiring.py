"""Static wiring checks for the RC5.3 screens: structure and wording that the rendered previews cannot assert on their own."""
import re,sys
from pathlib import Path
root=Path(__file__).resolve().parent.parent
R=lambda p:(root/p).read_text()
bad=[]
def need(ok,msg):
    if not ok:bad.append(msg)
modern=R('Preferences/MYBModernController.m');body=modern[modern.index('- (NSArray *)buildSections{'):modern.index('- (void)rebuildMenu{')]
more=R('Preferences/MYBMoreSettingsController.m')
order=[body.index(x) for x in ('@"PROTECTION"','@"PRIVACY TOOLS"','@"SETTINGS & SUPPORT"','@"BATTERY"')]
need(order==sorted(order),'main screen groups are Protection, Privacy Tools, Settings & Support, Battery')
need('@"title":@"PROTECTION",@"rows":protectionRows' in body,'the merged AdTrax bar and the rest of Protection are one section')
need(body.index('[self adBlockRows]')<body.index('@"title":@"App Pause"'),'protectionRows opens with the AdTrax bar (ad and tracker blocking, merged with the old Protection switch), ahead of App Pause')
for name in ['AdTrax','App Pause','MYXX Shield','Browser Controls','App Lock & Previews','Notification Privacy','Backup, Restore & Updates','Network Settings','Advanced Settings','Help & Repair','SleepTrax']:
    need(('@"title":@"%s"'%name) in body,'main menu row: '+name)
for gone in ['Protection Center','More Settings','Backup & Updates','Extra Privacy Protection','PROTECTION CENTER','Pop-Up Control','Ad & Tracker Blocking','Supervision','MYXX Block']:
    need(('@"title":@"%s"'%gone) not in body and gone not in body,'not on the main screen any more: '+gone)
need('MYBAdTrackerController' not in modern,'the old Ad & Tracker Blocking destination page is gone; its content is inline in the AdTrax bar')
ad=modern[modern.index('- (NSArray *)adBlockExpandedRows{'):]
for name in ['Blocking Mode','Custom Rules','In-App Ad Blocking','Protection Activity']:
    need(('@"title":@"%s"'%name) in ad,'the AdTrax bar holds '+name)
need(ad.index('@"title":@"Blocking Mode"')<ad.index('@"title":@"Custom Rules"'),'Blocking Mode expands inline and Custom Rules follows it directly')
for name in ['Per-App Network Access','Keep Personal Hotspot Active','DNS Profiles','Proxy Override']:
    need(('@"title":@"%s"'%name) in more.split('@interface MYBAdvancedSettingsController')[0],'Network Settings row: '+name)
for name in ['noXXX PIN','Supervision & Legacy Mode']:
    need(('@"title":@"%s"'%name) in more.split('@interface MYBAdvancedSettingsController')[1],'Advanced Settings row: '+name)
need('"Profiles"' not in body and '@"title":@"DNS Profiles"' in more,'"Profiles" is only used for real iOS configuration profiles')
# a row that names a page must be opened by the base class, so no screen can silently ignore it again
base=R('Preferences/MYBMenuBase.m');did=base[base.index('didSelectRowAtIndexPath:(NSIndexPath *)p {'):]
need('entry[@"page"]' in did[:700] and 'pushViewController' in did[:900],'base class opens page rows (root cause of the dead Legacy PAC Profiles button: rows asked for an "openPage" selector nobody implemented)')
for f in sorted((root/'Preferences').glob('*.m')):
    t=f.read_text()
    for m in re.finditer(r'@"action":@"openPage"',t):
        need('@"page"' in t[max(0,m.start()-200):m.end()+40] ,f.name+': an openPage row without a page')
dns=R('Preferences/MYBDNSController.m');need('Legacy PAC Profiles' not in dns and 'DNS Profiles' in dns,'DNS Profiles holds DNS only; PAC profiles live in Legacy Mode')
leg=R('Preferences/MYBLegacyController.m')
need(leg.index('@"title":@"Spoof Supervision"')<leg.index('@"title":@"Hide Supervision Message"')<leg.index('STEP 2'),'Hide Supervision Message sits directly under Spoof Supervision')
need(re.search(r'Spoof Supervision.{0,400}Hide Supervision Message',leg,re.S) is not None and 'Install a local profile' not in leg,'profile rows use the Blocking Mode descriptions, not "Install a local profile"')
need('stringByAppendingString:@" Profile"' in leg and 'MYBModeTable()' in leg,'profiles are named "<mode> Profile" from the shared catalogue')
need('MYBModeWarning(mode,YES)' in leg and 'MYBModeWarning(added,NO)' in R('Preferences/MYBModernController.m'),'blockAdSense warning before applying (mode) and installing (profile)')
need('supervised"] boolValue]' in leg and 'Supervision Needed First' in leg and 'Enable Supervision & Continue' in leg and 'Supervision Not Confirmed' in leg,'a profile is not offered before supervision is on')
cat=R('Shared/MYBModeCatalog.h');need('blockAdSense may prevent Facebook and Messenger sign-in' in cat and 'switch to Default if you have trouble signing in' in cat,'warning carries the required sentences')
need(re.findall(r'Spoof|spoof',leg) and 'confirm:' in leg and 'iOS asks you to review and install it' in leg and 'installing it is your confirmation' in leg,'iOS confirmation preserved; opening a download is not described as installing')
apps=R('Preferences/MYBAppControlController.m')
need('One switch' not in apps and 'Temporarily pauses MYbloXX' in apps and 'whole phone' in apps and '_applicationIconImageForBundleIdentifier' in apps and 'NSCache' in apps,'App Control: concise explanation, cached real icons')
need(apps.count('dispatch_async(MYBIconQueue()')==1 and 'MYBIconPending' in apps,'icons load once per app off the main thread')
rules=R('Preferences/MYBPopupControlController.m')
need('MYBChoose(self,@"Popup Strictness"' not in rules and '@"pick"' in rules,'popup strictness is a selection screen, not an action sheet')
st=R('Preferences/MYBPopupStrictnessController.m')
need('Blocks every new window until you allow the site' in st and 'blocks windows that open on their own' in st.lower().replace('Blocks','blocks') and 'UITableViewCellAccessoryCheckmark' in st,'strictness wording mirrors the policy and the selection is obvious')
tr=R('Preferences/MYBTroubleshootingController.m')
need('https://superadblocktest.com' in tr and 'turtlecute' not in tr and '/mybloxx-window-test' in tr and 'MYBPushWeb' in tr and 'Open in Browser' not in R('Preferences/MYBWebController.m').split('- (void)viewDidLoad')[1].split('- (void)openInBrowser')[0],'protection test shortcuts open only when tapped')
need('MYBRevealRows(self.tableView)' not in base,'no entrance animation after arrival (the menu-entry jump)')
need(base.count('[self rebuildMenu]')<=5 and 'if(self.revealed)' in base,'viewWillAppear no longer rebuilds the menu a second time during the push')
d=R('Preferences/MYBDesign.m')
need('configureWithTransparentBackground' in d and 'configureWithOpaqueBackground' not in d,'navigation bar is transparent at rest so the screen background runs behind it')
need('borderWidth=.75' in d,'logo container has a subtle frame')
dfl=R('Helper/MYBDefaults.inc');need('MYBFillAbsentDefaults' in dfl and 'if(!have)' in dfl,'a leftover install without a baseline record is completed, not mistaken for a configured one')
rules=R('Preferences/MYBPopupControlController.m');redir=R('Preferences/MYBRedirectController.m');allsrc=''.join(f.read_text() for f in (root/'Preferences').glob('*.m'))
need('Redirect' not in rules.replace('redirects','') or 'MYBRedirectSetAsk' not in rules,'Pop-Up Control has no redirect switch')
need('MYBRedirectSetAskAppStore' in redir and 'MYBRedirectSetAskOtherApps' in redir and 'RedirectEnabled' not in redir and 'RedirectOtherApps' not in redir,'App Redirect Protection has two independent switches that go through the policy helper (older keys are never written here)')
need('@"title":@"Other App Redirects"' not in allsrc,'the two older switch names are not rows any more')
need('MYBPopupListController' in rules and 'Allowed Popup Sites' in rules and 'Always Blocked Popup Sites' in rules and 'Recent Popups' in rules,'popup lists live in Pop-Up Control')
need('MYBTileListBase' in redir and 'listIndex' in redir and 'Blocked Attempts' in redir and 'RECENT' in redir and 'ALLOWED' in redir,'redirect lists live in App Redirect Protection')
need('MYBShieldClearActivityTypes' in rules and 'MYBShieldClearActivityTypes' in redir and 'MYBShieldClearActivity(' not in rules+redir,'clearing history is scoped to its own type and never clears permissions')
if bad:print('\n'.join('FAIL: '+b for b in bad));sys.exit(1)
print('UI wiring checks passed.')
# Shield routing: the subclass must override the selector the base class actually reads (the old override of a stale name made Shield show Custom Rules).
_sh=R('Preferences/MYBPopupControlController.m');_base=R('Preferences/MYBRulesController.m')
need('- (BOOL)isShieldRules{return YES;}' in _sh,'Shield overrides isShieldRules')
for _m in re.findall(r'- \(BOOL\)(is\w+Rules)\{',_sh):
    need(('- (BOOL)%s{return NO;}'%_m) in _base,'Shield override %s exists in the base class'%_m)
need('heroTitle{return self.isShieldRules?@"MYbloXX® One. Shield":@"Custom Rules"' in _base,'Shield and Custom Rules have different titles')
