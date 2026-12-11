"""rules/HYBRID.md is generated from MYbloXX.json and must be current; its headline counts are the shipped ones."""
import subprocess,sys,tempfile,json
from pathlib import Path
root=Path(__file__).resolve().parents[1];tmp=Path(tempfile.mkdtemp())/'H.md'
subprocess.run([sys.executable,str(root/'tools/generate-hybrid-report.py'),str(tmp.parent)],check=True,stdout=subprocess.DEVNULL)
c=json.loads((root/'rules/MYbloXX.json').read_text())
ok=(tmp.parent/'HYBRID.md').read_text()==(root/'rules/HYBRID.md').read_text()
print(('PASS' if ok else 'FAIL')+' HYBRID.md is current')
n=(len(c['hybrid']['default_add']),len(c['hybrid']['noXXX_add']),len(c['xa']))
good=n==(326,23,27);print(('PASS' if good else 'FAIL')+' counts are 326 / 23 / 27 (got %s)'%(n,))
import shutil
d=tmp.parent;ok2=(d/'SCREENSHOTS.md').read_text()==(root/'rules/SCREENSHOTS.md').read_text()
print(('PASS' if ok2 else 'FAIL')+' SCREENSHOTS.md is current')
rows=json.loads((root/'rules/reference/screenshot-rows.json').read_text())['rows']
r109=len(rows)==109 and len({r['image'] for r in rows})==27 and not any('awint' in (r['host'] or '') for r in rows)
print(('PASS' if r109 else 'FAIL')+' 109 rows read across 27 screenshots (got %d)'%len(rows))

# The shipped copy (what the package bundles and what Automatic Updates will publish) names nothing but MYbloXX: the attribution
# record of which outside PAC or test site a past merge drew on lives only in the dev copy, for rules/HYBRID.md, and never ships.
_shipped = json.loads((root/'layout/usr/share/mybloxx-one/generator/MYbloXX.json').read_text())
ok3 = 'hybrid' not in _shipped
print(('PASS' if ok3 else 'FAIL')+' the shipped rules file carries no merge attribution (hybrid) section')
_s = json.dumps(_shipped).lower()
ok4 = all(_name not in _s for _name in ('customv55', 'v55 token', 'friend pac', 'hagezi'))
print(('PASS' if ok4 else 'FAIL')+' the shipped rules file names no outside PAC, site, or source')
# and the shipped file's top-level structure keys are the short internal codes, not the self-documenting dev names
ok5 = not ({'base', 'compact', 'exact_allow', 'exact_allow_unless', 'options', 'order', 'aliases', 'transport', 'stamp'} & set(_shipped.keys()))
print(('PASS' if ok5 else 'FAIL')+' the shipped rules file uses short internal key codes, not self-documenting names')
ok6 = (root/'rules/ship.py').exists() and 'hybrid' in (root/'rules/MYbloXX.json').read_text()
print(('PASS' if ok6 else 'FAIL')+' the dev copy still keeps hybrid for HYBRID.md; rules/ship.py is what strips it for shipping')
sys.exit(0 if ok and good and ok2 and r109 and ok3 and ok4 and ok5 and ok6 else 1)
