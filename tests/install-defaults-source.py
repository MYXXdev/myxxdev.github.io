import re,sys
R=lambda p:open(p).read()
inc=R('Helper/MBXDefaults.inc');conn=R('Shared/MBXConnectivity.h');ok=True
def need(c,m):
    global ok
    print(('ok   ' if c else 'FAIL ')+m)
    ok=ok and c
seed=inc[inc.index('static int MBXSeedPrivateDefaults'):inc.index('static int restoreDefaults')]
for key in ['MBX_FW_KEY_SWITCH','MBX_FW_KEY_JUNKCALLERS_ON','MBX_MF_KEY_SWITCH','MBX_PRIV_KEY_MESSAGES','MBX_PRIV_KEY_MESSAGES_LOCK','MBX_PRIV_KEY_ALBUM','MBX_PRIV_KEY_ALBUM_LOCK','MBX_PRIV_KEY_DELETED','MBX_PRIV_KEY_DELETED_LOCK','MBX_CONN_KEY_NETWORK_MENU','MBX_CONN_KEY_HOTSPOT']:
    need(key in seed,'first install turns on '+key.strip(','))
need('isKindOfClass:NSNumber.class' in inc and 'cur[key]=@YES' in inc,'only keys never chosen are written; a saved On or Off is kept')
fresh=inc[inc.index('static int initDefaults'):]
need('MBXSeedFeatureDefaults()' in fresh,'the fresh-install path seeds the feature defaults')
need(inc.count('MBXSeedFeatureDefaults()')>=3,'Restore Default Settings and completing an unrecorded install seed them too')
need('MBX_MF_NOTIFY' in R('Companions/MBXConnectivity/Tweak.xm') and 'startMessageListMirror' in R('Companions/MBXConnectivity/Tweak.xm'),'SpringBoard publishes the Message Filter list at start-up and on change')
need('MBX_MF_NOTIFY' in R('Preferences/MBXFirewallController.m'),'Settings announces Message Filter changes')
need('Built-in list in use' in R('Preferences/MBXBackupController.m'),'Backup, Restore & Updates says a built-in list is in use until one is downloaded')
# the first-install regression: a supervision section inside the settings transaction is validated as a full backup and refused, so protection never came on
fresh2=inc[inc.index('static int initDefaults'):]
need('setup[@"legacySupervision"]=@{@"enabled":@NO};' in fresh2 and 'enabled":@(supervisionOn)' not in fresh2,'the first-install transaction never carries supervision')
need('MBXApplyDefaultSupervision(exceptions)' in fresh2 and fresh2.index('MBXApplyDefaultSupervision(exceptions)')>fresh2.index('MBXDefaultsAgree(setup)'),'supervision is applied after the baseline is verified')
need('MBXApplyDefaultsPasses' in inc and 'protection still comes on' in inc,'a failed supervision change can never leave protection off')
need('MBXDefaultSupervisionOn()' in inc and 'MBXDefaultSupervisionOn(void){return YES;}' in R('Shared/MBXDefaults.h'),'Restore Default Settings also leaves supervision on')
need('"takeover":@(ours' in R('Shared/MBXSupervision.h').replace(' ','').replace('@"takeover":@(ours','"takeover":@(ours') or '@"takeover":@(ours' in R('Shared/MBXSupervision.h'),'the status file carries the takeover flag')
need('@"takeover":@([status[@"takeover"] boolValue])' in R('Companions/MBXSupervisionSign/Tweak.xm'),'the Settings message keeps the takeover flag when it falls back to the status file')
sys.exit(0 if ok else 1)
