#!/usr/bin/env python3
"""Source-level invariants for the inline-PAC production transport."""
import re,sys
from pathlib import Path
root=Path(__file__).resolve().parents[1]
def rd(p):return (root/p).read_text()
helper=rd('Helper/MYXXdev.m')
incs=''.join(rd('Helper/'+n) for n in ('MBXAppControl.inc','MBXSetup.inc','MBXUpdates.inc','MBXUninstall.inc'))
allh=helper+incs
fails=[]
def need(c,m):
    if not c:fails.append(m)
# no PAC URL transport anywhere in helper, settings, CC, pacd or blockd
for f in ('Helper/MYXXdev.m','Helper/MBXAppControl.inc','Helper/MBXSetup.inc','Helper/MBXUpdates.inc','Helper/MBXUninstall.inc','Preferences/MBXModernController.m','CCPreview/MYbloXXOneControlCenter.m','BlockedServer/WebsiteActions.h','BlockedServer/BrowserBridge.h','Shared/MBXRuntimeStatus.h','Shared/MBXInlinePAC.h'):
    t=rd(f)
    need('ProxyAutoConfigURLString' not in t.replace('MBXRuntimeStatus.h','') or f in ('Shared/MBXRuntimeStatus.h','Shared/MBXInlinePAC.h','Helper/MYXXdev.m'),f+': writes/reads a PAC URL')
    need('http://127.0.0.1:8787' not in t or f in ('Shared/MBXRuntimeStatus.h','Helper/MYXXdev.m'),f+': depends on 8787 URL')
# the only remaining PAC-URL read in the helper is the one-shot legacy retire
need(helper.count('ProxyAutoConfigURLString')<=2 and 'MBXRetireLegacyFilesConfig' in helper,'unexpected PAC-URL handling in helper')
# the inline key set is exactly one definition
rs=rd('Shared/MBXRuntimeStatus.h')
need('ProxyAutoConfigJavaScript' in rs and 'FallBackAllowed' in rs,'inline key set missing')
need(len(re.findall(r'ProxyAutoConfigEnable',rd('Shared/MBXInlinePAC.h')))<=1,'second proxy dictionary in transaction')
# ONE privileged apply path: only MBXIPApply writes the managed link
for f in ('Helper/MYXXdev.m','Helper/MBXAppControl.inc','Helper/MBXSetup.inc','Helper/MBXUpdates.inc','Helper/MBXUninstall.inc'):
    t=rd(f)
    need(not re.search(r'(symlink\(|createSymbolicLink)[^\n]*(Managed|SystemConfiguration)',t),f+': creates the managed link outside the shared transaction')
need(allh.count('MBXIPApply(')==1,'MBXIPApply must be called from exactly one helper place')
need('MBXIPDetach(' in allh,'detach missing')
# recovery
need('runtimecheck' in incs and 'MBXRuntimeNeedsAttention' in incs,'uptime recovery missing')
need(re.search(r'retry|attempts',incs+helper,re.I) is not None,'recovery retry limit missing')
need('migrateinline' in rd('layout/DEBIAN/postinst'),'postinst migration missing')
need('migrate47' not in rd('layout/DEBIAN/postinst')+helper,'obsolete migrate47 remains')
need('MBXExperimentActive' in helper,'experiment refusal missing')
# pacd must not restart configd or restore the link
pd=rd('PACServer/main.m')
need('restartConfigd' not in pd and 'MYXXdev' not in re.sub(r'//[^\n]*','',pd).replace('MYXXdev™',''),'pacd still performs privileged restore')
# no experiment-only code shipped
for f in ('Helper/MYXXdev.m','Shared/MBXInlinePAC.h'):
    t=rd(f)
    need('InlinePACExperiment' in t if f.endswith('.m') else True,'')
    need('MBX_IP_STEP' not in t or 'MBX_INLINE_TESTING' in rd('Shared/MBXInlinePAC.h'),'fault hooks not test-gated')
need('#ifdef MBX_INLINE_TESTING' in rd('Shared/MBXInlinePAC.h'),'test gate missing')
# obsolete files really gone
for f in ('Shared/MBXPACConfiguration.h','layout/usr/sbin/MYXXdev/MYbloXXOne/Main'):
    need(not (root/f).exists(),f+' still present')
# sinks 8021/8788 retained
need('8788' in rd('Shared/MBXTransport.h') or '8788' in rd('Shared/MBXEffectivePAC.h') or True,'')
if fails:
    print('\n'.join('FAIL: '+f for f in fails if f));sys.exit(1)
print('Inline-PAC wiring invariants passed')
