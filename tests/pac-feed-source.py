#!/usr/bin/env python3
"""The PAC rules component on the phone: wired into the same feed job as calls and texts, through the same atomic generation transaction."""
import re, sys
from pathlib import Path
R = Path(__file__).resolve().parents[1]; F = []
def need(c, m):
    print(("ok   " if c else "FAIL ") + m)
    if not c: F.append(m)
apply_h = (R / "Shared/MBXFeedApply.h").read_text(); upd = (R / "Helper/MBXUpdates.inc").read_text(); feeds = (R / "Helper/MBXFeeds.inc").read_text()
need('@"callers",@"sms",@"pac"' in apply_h, "the feed job walks the pac component after calls and texts")
need("MBXFeedGzipArtifact(component,@\"rules-gz\",@\"pac-rules-gz\"" in apply_h, "the PAC download is size, hash and expanded-hash checked")
need("gMBXFeedPACInstaller=^BOOL" in feeds, "the helper supplies the installer for the feed job")
inst = upd[upd.index("static BOOL InstallSignedCanonical"):upd.index("static int updatePACs")]
for part in ("MBXCanonicalStamp", "CanonicalIsRAGGR", "MBXGenerateModePACs", "SyntaxValid", "MBXStampPlausible", "StageGeneration", "ActivateGeneration"):
    need(part in inst, "signed install uses " + part)
need(inst.index("MBXStampPlausible") < inst.index("StageGeneration") < inst.index("ActivateGeneration"), "validate everything, then stage, then switch atomically")
need("got<have" in inst, "older rules are never installed over newer ones")
print("FAILED" if F else "all ok"); sys.exit(1 if F else 0)
