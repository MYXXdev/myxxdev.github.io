#pragma once
#import <Foundation/Foundation.h>
#import "MBXModeCatalog.h"
// Bundled, offline help for the current MYbloXX® One. Each topic has a group (the heading it is listed under), a title, an icon and an array of
// {heading, text} blocks. The wording is plain on purpose: it uses the names people see on screen and nothing internal.
static inline NSArray<NSDictionary *> *MBXHelpTopics(void){
 NSMutableString *modes=[NSMutableString string];
 for(NSDictionary *m in MBXModeTable())[modes appendFormat:@"%@: %@.\n",MBXModeName(m[@"mode"]),m[@"short"]];
 return @[
  // ---- THE BASICS ----
  @{@"group":@"THE BASICS",@"title":@"How MYbloXX® One. Works",@"detail":@"Blocking, restarts and re-jailbreaking.",@"icon":@"lightbulb.fill",@"blocks":@[
    @{@"h":@"What it does",@"t":@"MYbloXX® One. gives iOS a small script that lists the web addresses to refuse. iOS follows it for Safari and for apps that use the system network. Blocking happens on this iPhone and needs no internet connection."},
    @{@"h":@"If the script can’t be used",@"t":@"While you are jailbroken, traffic is not allowed to quietly skip the script. A broken or missing script is reported instead of being treated as protection."},
    @{@"h":@"After a restart without the jailbreak",@"t":@"The script lives in a temporary file that the jailbreak provides. After a restart into normal iOS that file is gone, so your internet works as usual and nothing is blocked. After you jailbreak again, MYbloXX® One. applies your saved choice by itself: if protection was on, it comes back on."},
    @{@"h":@"If protection doesn’t return",@"t":@"Open Settings > MYbloXX® One. (RootHide) > Help and tap Repair MYbloXX® One."}]},
  @{@"group":@"THE BASICS",@"title":@"Blocking Modes",@"detail":@"What each mode adds, and the noXXX PIN.",@"icon":@"slider.horizontal.3",@"blocks":@[
    @{@"h":@"The modes",@"t":[modes stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet]},
    @{@"h":@"Switching",@"t":@"Choose modes in Blocking Mode on the main page. Default is always on and the others are added to it. Some modes show a notice first because they can stop sign-in or services from working. Return to Default at any time."},
    @{@"h":@"noXXX PIN",@"t":@"When you turn noXXX on you are offered a four-digit PIN. With a PIN, anything that would weaken protection asks for it first: turning noXXX off, allowing a blocked site, using a Proxy Override, restoring a backup or the defaults. The small gear on the noXXX button changes the PIN or removes it, and removing it needs the current PIN. A forgotten PIN cannot be recovered. Removing MYbloXX® One. clears it."}]},
  @{@"group":@"THE BASICS",@"title":@"Your Own Rules",@"detail":@"Block or allow websites yourself.",@"icon":@"list.bullet.rectangle",@"blocks":@[
    @{@"h":@"Custom Rules",@"t":@"Under Ad Blocking, Custom Rules lets you add domains to block and domains to allow. Enter a domain such as example.com, without https:// or a path. A domain can be in only one list, and the rules apply to the whole phone."},
    @{@"h":@"Allowing a blocked site",@"t":@"When MYbloXX® One. blocks a page you can allow that site once, for 2 minutes, or until you remove the rule in Custom Rules."},
    @{@"h":@"Checking a site",@"t":@"Help > Check a Website shows how your current rules treat a domain."},
    @{@"h":@"Export Domains",@"t":@"In Custom Rules, Export Domains makes a plain-text list of your saved rules, one per line. Choose Blocked, Allowed or Both, then Share, Save to Files or Copy. Nothing else is included and nothing is changed."}]},
  // ---- BLOCKING ----
  @{@"group":@"BLOCKING",@"title":@"Ad Blocking",@"detail":@"Websites, apps and what was stopped.",@"icon":@"nosign",@"blocks":@[
    @{@"h":@"One place for ads",@"t":@"The Ad Blocking switch on the main page turns blocking on or off. Open it to pick a blocking mode, see how many lookups were blocked or allowed, and open Custom Rules and In-App Ad Blocking."},
    @{@"h":@"Blocked, Allowed and Apps",@"t":@"The three tiles at the top show the last 24 hours. Tap Blocked or Allowed for the full list, or Apps to see which app asked for what. Tap a domain to allow or block it for the whole phone. The list clears itself every 24 hours, and Clear List Now empties it at once."},
    @{@"h":@"In-App Ad Blocking",@"t":@"One switch for each supported app you have installed. Close and reopen the app after changing its switch. Only ads are removed; playback, content and accounts are left alone. What Each App Reported shows what was filtered the last time each app was opened."}]},
  @{@"group":@"BLOCKING",@"title":@"Pop-Ups and Redirects",@"detail":@"New windows, and apps opening other apps.",@"icon":@"macwindow.on.rectangle",@"blocks":@[
    @{@"h":@"Pop-Up Control",@"t":@"Manages new windows and tabs that websites open in supported browsers. Strict blocks every new window until you allow the website. Standard lets through a window you opened with a tap, and blocks windows that open on their own or go to a blocked website."},
    @{@"h":@"Your choices",@"t":@"Allow Once, Allow for 2 minutes and Always Allow let that one website open windows. Always Block saves a rule that stops it without asking. Block This Time blocks once and saves nothing. Allowed Pop-Up Sites, Always Blocked Pop-Up Sites and Recent Pop-Ups show what you saved and what happened."},
    @{@"h":@"Redirect Protection",@"t":@"Asks before an app opens the App Store or another app, when it can tell which app did it. Ask Before Apps Open the App Store is on for a fresh install. Ask Before Links Open Other Apps is off until you turn it on. Calls, Settings, system screens and the Lock Screen are never interrupted. If a link doesn’t continue after you allow it, tap it again."}]},
  @{@"group":@"BLOCKING",@"title":@"Call Blocking",@"detail":@"Junk, unknown and scam callers.",@"icon":@"phone.down.fill",@"blocks":@[
    @{@"h":@"Protection level",@"t":@"The card at the top shows how strong your call protection is: Off, Basic, Strong or Maximum. Tap a level to change it. Basic blocks the numbers in the built-in list, Strong adds your own rules, and Maximum adds numbers other people reported."},
    @{@"h":@"Blacklist or Whitelist",@"t":@"Blacklist, the default, blocks the callers you choose and lets everyone else through. Whitelist rings only for the numbers on your Allowed Numbers list and blocks everyone else. Emergency calls and FaceTime are never touched."},
    @{@"h":@"Known Scammers",@"t":@"A built-in list of scam numbers. Turn on Also block community reports there to include numbers other people reported. It catches more, but can block a real number by mistake."},
    @{@"h":@"Your own numbers",@"t":@"Blocked Numbers, Number Ranges and Block VoIP Calls are your own list and always win. Check a Number tells you whether a number is a known scammer."}]},
  @{@"group":@"BLOCKING",@"title":@"Text Blocking",@"detail":@"Scam and junk texts",@"icon":@"message.badge.filled.fill",@"blocks":@[
    @{@"h":@"What it does",@"t":@"Sweeps scam and junk texts away before they arrive, with no notification and no badge."},
    @{@"h":@"Scam Message Detector",@"t":@"Choose what it looks for: Scams, Orders or Promos. Tap the i for what each one means. Blocked Words and Blocked Senders are your own lists, and Always Allowed Senders always get through."}]},
  // ---- YOUR PHONE ----
  @{@"group":@"YOUR PHONE",@"title":@"Apps and Network",@"detail":@"Per-app control, encrypted DNS and hotspot.",@"icon":@"square.grid.2x2",@"blocks":@[
    @{@"h":@"App Controls",@"t":@"For each app: its internet choice (No Internet, Wi-Fi Only or Wi-Fi & Data), Bypass Blocking, and SuperSpeed Ads. Bypass Blocking pauses website blocking for the whole phone while that app is in front. SuperSpeed Ads lets ads load inside that one app, where blocking can interfere with it working. Your protection comes back when you leave the app or lock the phone."},
    @{@"h":@"Network",@"t":@"Shows how fast data is moving now and a graph of Wi-Fi and cellular use over the last hour, day or week. Protection Activity shows which apps used how much data. Both start empty after installing."},
    @{@"h":@"Encrypted DNS",@"t":@"Extras > Encrypted DNS sets encrypted DNS (Cloudflare, Google, Quad9 or your own) for every network with one tap and no profile. Your Networks’ DNS puts each network’s own DNS back. If iOS still needs a yes, the screen says so. Removing MYbloXX® One. puts your networks’ own DNS back by itself."},
    @{@"h":@"Blocked Servers and This Network",@"t":@"Blocked Servers adds a website name, an address or a range that no app can reach. Scan Network lists the devices on the Wi-Fi you are joined to."},
    @{@"h":@"Hotspot Stay-Awake",@"t":@"While Personal Hotspot is on and a device is connected, this keeps the hotspot awake with the iPhone locked. It never turns Personal Hotspot on or off."},
    @{@"h":@"Proxy Override",@"t":@"Sends your web traffic through a server you choose instead of the MYbloXX® One. rules, for example a work proxy. Only plain HTTP proxies without a username or password are supported. If the server is unreachable, websites and apps will not load until you turn the override off."}]},
  @{@"group":@"YOUR PHONE",@"title":@"Privacy Tools",@"detail":@"Private items, One. Vault, App Lock, notifications.",@"icon":@"hand.raised.fill",@"blocks":@[
    @{@"h":@"Private Album, Calls and Messages",@"t":@"Each opens from its own five-tap spot and always asks for Face ID or Touch ID first. In Photos, tap the Albums title five times for Private Album. In Phone, tap the Recents title five times for Private Calls. In Messages, tap the Messages title five times for Private Messages, then go back and swipe a conversation to the right to move it in. Move removes the original only after the copy is checked. Turning anything off, updating or removing MYbloXX® One. never deletes your private items."},
    @{@"h":@"Recently Deleted",@"t":@"In Recently Deleted in Photos, tap its title five times to hide or show what is inside."},
    @{@"h":@"One. Vault",@"t":@"Tap the clock at the top of the Home Screen five times to open One. Vault. Apps you add stay installed and signed in but disappear from the Home Screen, App Library, search and Settings until you open them here. Tap an app to open it. Press and hold to make the apps wiggle, then tap the X to remove one from the vault."},
    @{@"h":@"App Lock & Previews",@"t":@"Choose apps to lock behind Face ID or Touch ID, and apps whose picture is hidden in the app switcher."},
    @{@"h":@"Notification Privacy",@"t":@"Hide Preview hides what a message says. Silence Alerts only turns the sound off. Switch a button off to put the app back as it was."}]},
  @{@"group":@"YOUR PHONE",@"title":@"One. Browser",@"detail":@"A private browser that leaves nothing behind.",@"icon":@"safari",@"blocks":@[
    @{@"h":@"What it is",@"t":@"One. Browser is a private browser that comes with MYbloXX® One. It keeps no history after you close it and has the blocking built in."},
    @{@"h":@"Turning it off",@"t":@"Extras > One. Browser removes the app from your Home Screen. Turn it back on there and it returns."}]},
  // ---- MORE ----
  @{@"group":@"MORE",@"title":@"Recent Activity",@"detail":@"Everything MYbloXX® One. has done for you.",@"icon":@"chart.bar.xaxis",@"blocks":@[
    @{@"h":@"What it shows",@"t":@"Tiles for the last 24 hours (blocked and allowed lookups, calls, texts, data and apps), the apps that were blocked most, your data use, and charts of calls and texts stopped over the last 7 days. Tap a tile to open its list."},
    @{@"h":@"Privacy",@"t":@"Only domain names, numbers and app names are kept. They are removed by themselves after a short time."}]},
  @{@"group":@"MORE",@"title":@"Supervision and Legacy Mode.",@"detail":@"Profiles installed through iOS.",@"icon":@"clock.arrow.circlepath",@"blocks":@[
    @{@"h":@"Supervision",@"t":@"Supervision is an iOS device state. MYbloXX® One. can take it over so other tools cannot undo your protection. If you did not have it on before, removing MYbloXX® One. turns it back off."},
    @{@"h":@"Legacy Mode",@"t":@"Blocks with a configuration profile instead of the normal on-device method. iOS always asks you to review and install the profile. Installing a profile pauses normal blocking."},
    @{@"h":@"Removing a profile",@"t":@"Open Settings > General > VPN & Device Management, choose the MYbloXX® One. profile and tap Remove Profile. Then turn protection back on."}]},
  @{@"group":@"MORE",@"title":@"Updates, Backup & Restore",@"detail":@"Keep rules current and your setup safe.",@"icon":@"arrow.triangle.2.circlepath",@"blocks":@[
    @{@"h":@"Updates",@"t":@"MYbloXX® One. includes a full set of rules. With Automatic Updates on, it checks once a day and keeps the previous rules so an update can be rolled back."},
    @{@"h":@"Backup and restore",@"t":@"Back Up Now saves your setup to the MYbloXX® One. folder in the Files app. Restore Backup brings it back, and Export Backup lets you keep a copy elsewhere."},
    @{@"h":@"Restore Default Settings",@"t":@"Puts MYbloXX® One. back to how it was when first installed. Your rules and exceptions are cleared. Your backups are kept."}]},
  @{@"group":@"MORE",@"title":@"If Something Isn’t Working.",@"detail":@"Step-by-step fixes",@"icon":@"wrench.and.screwdriver",@"blocks":@[
    @{@"h":@"A site or app is broken",@"t":@"Allow the site from the blocked page, or add it to Allowed in Custom Rules. If a mode such as blockAdSense or noSocials stops a sign-in, switch back to Default."},
    @{@"h":@"No internet",@"t":@"Turn protection off for a moment. If the internet comes back, open Help and tap Refresh Connections, then turn protection on again."},
    @{@"h":@"Protection looks off",@"t":@"Tap Check Protection in Help to see what MYbloXX® One. found. Repair MYbloXX® One. rebuilds the protection from your saved settings and keeps your rules."},
    @{@"h":@"Testing",@"t":@"Help links to two test pages. They are run by other people, open only when you tap, and do not prove complete protection."}]},
  @{@"group":@"MORE",@"title":@"Privacy",@"detail":@"What leaves your iPhone",@"icon":@"hand.raised",@"blocks":@[
    @{@"h":@"What MYbloXX® One. contacts",@"t":@"The only address MYbloXX® One. itself contacts is GitHub, to download rule updates. Everything else runs on this iPhone. Test pages, DNS providers and any other link are outside services you choose to open or install."},
    @{@"h":@"Your rules",@"t":@"Your Custom Rules and exceptions stay on this iPhone."}]}];
}
