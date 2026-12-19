#!/usr/bin/env python3
"""The Shield tokens must equal the Settings implementation (MBXDesign.m), not an invented palette."""
import json,re,sys
from pathlib import Path
root=Path(__file__).resolve().parents[1]
t=json.loads((root/'Brand/design-tokens.json').read_text())['dark']
src=(root/'Preferences/MBXDesign.m').read_text()
def fn(name):
    m=re.search(r'UIColor \*%s\(void\)\{return \[UIColor colorWithRed:([\d.]+) green:([\d.]+) blue:([\d.]+) alpha:1\];\}'%name,src);assert m,name
    return [float(x) for x in m.groups()]
pairs={'background':'MBXBackground','panel':'MBXPanel','panelHighlight':'MBXPanelHighlight','accent':'MBXAccent','muted':'MBXMuted','positive':'MBXPositive','warning':'MBXWarning','danger':'MBXDanger'}
fails=[]
for k,f in pairs.items():
    if fn(f)!=t[k]:fails.append(f'{k}: tokens {t[k]} != Settings {fn(f)}')
rose=re.search(r'case MBXToneRose:return \[UIColor colorWithRed:([\d.]+) green:([\d.]+) blue:([\d.]+)',src);
if [float(x) for x in rose.groups()]!=t['rose']:fails.append('rose tone differs')
if 'colorWithWhite:1 alpha:.07' not in src or t['hairlineAlpha']!=0.07:fails.append('hairline differs')
hdr_src=(root/'Preferences/MBXDesign.h').read_text()
glass=(root/'Preferences/MBXGlass.m').read_text()
if 'self.radius=40' not in glass or not re.search(r'MBXCardRadius\s+26\.0',hdr_src):fails.append('radii changed in Settings')
css=(root/'BlockedServer/tokens.generated.css').read_text();hdr=(root/'Shared/MBXShieldTheme.h').read_text()
for name in ('#08050F','#B386ED'):
    if name not in css:fails.append('css lacks '+name)
if 'MBXShieldAccent' not in hdr:fails.append('UIKit header missing')
if fails:print('\n'.join('FAIL: '+f for f in fails));sys.exit(1)
print('Design tokens match the Settings implementation')
