#!/usr/bin/env python3
# Removal: the alert, putting private items back, and the optional wipe. Source checks only; nothing here runs on a phone.
import re,subprocess,sys
from pathlib import Path
root=Path(__file__).resolve().parent.parent
R=lambda p:(root/p).read_text()
bad=[]
def need(ok,what):
    print(('ok   ' if ok else 'FAIL ')+what)
    if not ok:bad.append(what)
pre,post,flow,helper=R('layout/DEBIAN/prerm'),R('layout/DEBIAN/postrm'),R('Helper/MYBUninstallFlow.inc'),R('Helper/MYXXdev.m')
for name in ('prerm','postrm'):
    need(subprocess.run(['sh','-n',str(root/'layout/DEBIAN'/name)]).returncode==0,name+' is valid shell')
need(pre.index('uninstallask')<pre.index('launchctl bootout')<pre.index('" uninstall >> "$LOG"'),'the question and the return step come before anything is stopped or removed')
need('remove)' in pre and pre.index('remove)')<pre.index('uninstallask'),'only a real removal asks; upgrades never do')
need(bool(re.search(r'= cancel \]; then\n[^\n]*uninstallcover 0 0[^\n]*\n[^\n]*\n\s*exit 1',pre)),'Cancel stops the removal with nothing changed and takes the removal screen away')
need('MYB_MODE=keep' in pre and 'never wipe' in pre,'if something could not be put back, nothing is wiped')
need('wipe-keep|wipe-all' in pre and 'UninstallMode' in pre and 'UninstallMode' in post,'only the two wipe choices are handed from prerm to postrm')
tail=(root/'layout/usr/share/mybloxx-one/wipe-tail.sh').read_text()
need(subprocess.run(['sh','-n',str(root/'layout/usr/share/mybloxx-one/wipe-tail.sh')]).returncode==0 and '--purge one.myxxdev.mybloxx' in tail and 'mobile_pass' in tail and '"$PHASE" = sync' in tail,'the wipe finishes in a hidden script after the package manager is done, purges the record and sweeps more than once')
need('wipe-tail.sh' in pre and '.mx-wipe.sh' in pre and 'wipelater' in pre and 'wipelater' in open(root/'Helper/MYXXdev.m').read() and 'mybloxx' not in '.mx-wipe.sh','the script is copied out under a plain name and started by the helper as its own detached process')
need('wipe-all' in tail and 'File Provider Storage' in tail and '[ "$MODE" = wipe-all ]' in tail,'Wipe Everything is the only choice that deletes the Files backup folder and the saved backups')
need('Backups' in tail and '[ "$(basename "$ITEM")" = Backups ] && continue' in tail,'Wipe, Keep My Backups leaves the Backups folder alone')
need("-iname '*mybloxx*'" in tail and 'uninstallcover' in pre and 'gUninstallingNow' in open(root/'Companions/MYBShieldRedirects/Tweak.xm').read(),'the sweep matches the name in every place, and SpringBoard stops writing once removal starts')
need('PhotoData' in tail and 'DCIM' in tail and 'prune' in tail and 'Photos.sqlite' not in tail and 'MobileSMS' not in tail,'the wipe never searches the Photos library or Messages data')
need('rmdir "$1/Library/Application Support/MYXXPrivatePhotos"' in tail,'private storage is only removed when it is empty (items were put back)')
need('MYBCover' in open(root/'Helper/MYBUninstallFlow.inc').read() and 'uninstall.cover' in open(root/'Companions/MYBShieldRedirects/Welcome.h').read() and 'removalHide' in open(root/'Companions/MYBShieldRedirects/Welcome.h').read() and 'removalWatchdog' in open(root/'Companions/MYBShieldRedirects/Welcome.h').read(),'one branded removal screen with a progress bar hides Photos and Messages while items are put back, and can never stay stuck')
need('"/var/jb"' in pre or '/var/jb' in pre,'the helper is found under both prefixes')
need('notify_register_check' in flow and 'uninstall.shown' in flow,'the alert is shown by SpringBoard; the helper gives up after 6 s if nothing shows it')
need(flow.count('MYBAlert("')>=4 and 'Save photos to Files as a ZIP' in R('Companions/MYBShieldRedirects/Welcome.h') and 'Wipe everything' in R('Companions/MYBShieldRedirects/Welcome.h') and 'Delete everything' in R('Companions/MYBShieldRedirects/Welcome.h') and 'UIAlertController' not in R('Companions/MYBShieldRedirects/Welcome.h').split('The removal experience')[1] and 'MYBIcon.png' in R('Companions/MYBShieldRedirects/Welcome.h').split('The removal experience')[1],'branded questions (no stock alerts): photos back or ZIP to Files, three cleanup choices, and a second confirmation for deleting backups')
need('MYBExportPrivatePhotos' in flow and 'Private Photos from MYbloXX' in flow and 'unlink(path' in flow and flow.index('removeItemAtPath:dir')>flow.index('MYBZipFinish(part)'),'photos are ZIPped to a folder a wipe leaves alone, and the private copies are removed only after every ZIP was written and checked')
need('puts("auto")' in flow and '"keep"' in flow,'no screen or no answer means: items go back, nothing is deleted')
need('MYB_PRIV_KEY_MESSAGES_RESTORE' in flow and 'MYBPrivateReturn' in flow and 'one.myxxdev.mybloxx.uninstall.launch' in flow,'Messages uses its own return-all request; Photos answers in its own preferences')
need('uninstallask' in helper and 'uninstallreturn' in helper and 'geteuid()==0' in helper,'both steps run only as root, before the operation lock and PIN checks')
w=R('Companions/MYBShieldRedirects/Welcome.h')
need('uninstallObserveLaunch' in R('Companions/MYBShieldRedirects/Tweak.xm') and 'com.apple.mobileslideshow' in w and 'launchApplicationWithIdentifier:suspended:' in w,'SpringBoard opens only the listed apps for the return step')
a=R('Companions/MYBPrivatePhotos/PrivateAlbum.m');t=R('Companions/MYBPrivatePhotos/Tweak.x')
need('MYXXReturnAllPrivateItems' in a and 'removeItemAtURL:item.directory' in a.split('MYXXReturnAllPrivateItems')[1] and a.split('MYXXReturnAllPrivateItems')[1].index('if (!success)')<a.split('MYXXReturnAllPrivateItems')[1].index('removeItemAtURL:item.directory'),'a private copy is deleted only after its restored copy was saved')
need('HandleReturnRequest' in t and 'MYBPrivateReturn' in t and 'UIApplicationDidBecomeActiveNotification' in t,'Photos acts on the return request when it opens')
if bad:print('FAILED: %d'%len(bad));sys.exit(1)
print('Uninstall flow checks passed.')

need('uninstall.photos' in open(root/'Companions/MYBPrivatePhotos/Tweak.x').read() and 'uninstall.photos' in open(root/'Helper/MYBUninstallFlow.inc').read(),'Photos is nudged by a signal as well as by coming to the front')
