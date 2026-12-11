import re,sys
R=lambda p:open(p).read()
inc=R('Helper/MYBDefaults.inc');conn=R('Shared/MYBConnectivity.h');ok=True
def need(c,m):
    global ok
    print(('ok   ' if c else 'FAIL ')+m)
    ok=ok and c
seed=inc[inc.index('static int MYBSeedPrivateDefaults'):inc.index('static int restoreDefaults')]
for key in ['MYB_FW_KEY_SWITCH','MYB_FW_KEY_JUNKCALLERS_ON','MYB_MF_KEY_SWITCH','MYB_PRIV_KEY_MESSAGES','MYB_PRIV_KEY_MESSAGES_LOCK','MYB_PRIV_KEY_ALBUM','MYB_PRIV_KEY_ALBUM_LOCK','MYB_PRIV_KEY_DELETED','MYB_PRIV_KEY_DELETED_LOCK','MYB_CONN_KEY_NETWORK_MENU','MYB_CONN_KEY_HOTSPOT']:
    need(key in seed,'first install turns on '+key.strip(','))
need('isKindOfClass:NSNumber.class' in inc and 'cur[key]=@YES' in inc,'only keys never chosen are written; a saved On or Off is kept')
fresh=inc[inc.index('static int initDefaults'):]
need('MYBSeedFeatureDefaults()' in fresh,'the fresh-install path seeds the feature defaults')
need(inc.count('MYBSeedFeatureDefaults()')>=3,'Restore Default Settings and completing an unrecorded install seed them too')
need('MYB_MF_NOTIFY' in R('Companions/MYBConnectivity/Tweak.xm') and 'startMessageListMirror' in R('Companions/MYBConnectivity/Tweak.xm'),'SpringBoard publishes the Message Filter list at start-up and on change')
need('MYB_MF_NOTIFY' in R('Preferences/MYBFirewallController.m'),'Settings announces Message Filter changes')
need('Built-in list in use' in R('Preferences/MYBBackupController.m'),'Backup, Restore & Updates says a built-in list is in use until one is downloaded')
# the first-install regression: a supervision section inside the settings transaction is validated as a full backup and refused, so protection never came on
fresh2=inc[inc.index('static int initDefaults'):]
need('setup[@"legacySupervision"]=@{@"enabled":@NO};' in fresh2 and 'enabled":@(supervisionOn)' not in fresh2,'the first-install transaction never carries supervision')
need('MYBApplyDefaultSupervision(exceptions)' in fresh2 and fresh2.index('MYBApplyDefaultSupervision(exceptions)')>fresh2.index('MYBDefaultsAgree(setup)'),'supervision is applied after the baseline is verified')
need('MYBApplyDefaultsPasses' in inc and 'protection still comes on' in inc,'a failed supervision change can never leave protection off')
need('MYBDefaultSupervisionOn()' in inc and 'MYBDefaultSupervisionOn(void){return YES;}' in R('Shared/MYBDefaults.h'),'Restore Default Settings also leaves supervision on')
need('"takeover":@(ours' in R('Shared/MYBSupervision.h').replace(' ','').replace('@"takeover":@(ours','"takeover":@(ours') or '@"takeover":@(ours' in R('Shared/MYBSupervision.h'),'the status file carries the takeover flag')
need('@"takeover":@([status[@"takeover"] boolValue])' in R('Companions/MYBSupervisionSign/Tweak.xm'),'the Settings message keeps the takeover flag when it falls back to the status file')
sys.exit(0 if ok else 1)
