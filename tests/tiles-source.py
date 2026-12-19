"""One tile pattern: the same component and selection behaviour wherever a screen switches between views of one list."""
import sys
from pathlib import Path
root=Path(__file__).resolve().parent.parent
R=lambda p:(root/p).read_text()
bad=[]
def need(ok,msg):
    if not ok:bad.append(msg)
d=R('Preferences/MBXDesign.m');h=R('Preferences/MBXDesign.h')
need('MBXTileStrip' in h and 'MBXTileApplySelection' in h,'shared tile strip is declared')
sel=d[d.index('void MBXTileApplySelection'):][:700]
need('.55' in sel and 'UIAccessibilityTraitSelected' in sel,'selected tile is bright, others dim, and VoiceOver hears Selected')
need('MBXTileStrip(tileSpecs' in d[d.index('UIView *MBXStatHero'):],'the stat header is built from the same strip')
pc=R('Preferences/MBXPopupControlController.m');rd=R('Preferences/MBXRedirectController.m');rc=R('Preferences/MBXRulesController.m');ac=R('Preferences/MBXActivityController.m')
need('MBXTileApplySelection' in rd and 'UISegmentedControl' not in rd,'App Redirect Protection uses the shared selection')
need('selectedList' in rc and 'segmentTitles{return @[]' in rc,'Custom Rules picks its list with tiles, no segmented control')
need('MBXTileApplySelection' in rc and 'MBXTileApplySelection' in ac,'Custom Rules and Activity apply the shared selection')
need('filter' in ac and 'tileSelection' in ac,'Activity app pages pick their view with tiles')
need('mybNavExtras' in rc and 'mybNavExtras' in rd and 'filter' in ac,'the selected tile survives leaving and returning')
need('accessibilityValue=count' in pc or 'accessibilityValue=texts' in R('Preferences/MBXTileBase.m')+ac,'each tile speaks its count')
labels=['Sites Allowed to Open Windows','Sites Always Blocked from Windows','Recent Pop-Up Attempts','history only, not rules','separate from Website Rules']
if bad:print('\n'.join('FAIL: '+b for b in bad));sys.exit(1)
print('Tile pattern checks passed.')
