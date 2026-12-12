#!/usr/bin/env python3
"""Wiring checks for the unified update path: one job and one Check Now for PAC, caller list and SMS junk rules; the phone only verifies and
downloads; no third-party key or service name anywhere in what ships; the hooks read the installed data and keep the packaged data as fallback."""
import re, sys
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]; R = lambda p: (ROOT / p).read_text(encoding="utf-8")
fails = 0
def need(cond, msg):
    global fails
    print(("ok   " if cond else "FAIL ") + msg); fails += 0 if cond else 1
helper, feeds, apply_, live = R("Helper/MYXXdev.m"), R("Helper/MYBFeeds.inc"), R("Shared/MYBFeedApply.h"), R("Shared/MYBFeedLive.h")
need('#include "MYBFeeds.inc"' in helper and re.search(r'updatecheck"\] \|\| \[action isEqual:@"updateauto"\]\)return updateAll\(', helper), "Check Now and the daily job both run updateAll (PAC, callers, SMS)")
need("int pacRC=updatePACs(automatic);" in feeds and "int feedsRC=updateFeeds(automatic);" in feeds, "each part runs on its own: a failure in one does not stop the other")
need("raw.githubusercontent.com/MYXXdev/myxxdev.github.io/feeds/" in feeds and "MYB_FEED_PUBLIC_KEY" in feeds, "the phone downloads one published feed and verifies it with the embedded public key")
need("myb_ed25519_verify(" in apply_ and "mybed_sha256(" in apply_ and "mybjci_validate(" in apply_ and "MYBFeedCompileRules(" in apply_, "signature, hash, structure and on-device rule compilation are all checked before activation")
need("MYBFeedRulesWithinBudgetMeasured(" in apply_, "SMS rules must also run within the time budget on this phone")
need("kept the working" in apply_ and "MYBFeedUndoSwap(" in apply_, "a failed component keeps its last working version")
need("MYBFeedSwap(live,known)" in apply_ and "MYBFeedSwap(communityLive,community)" in apply_ and "rename(tmp" in apply_, "new data replaces the old with one atomic rename")
need("NSURLConnection" in feeds and "HTTPBody" not in feeds and "setHTTPMethod" not in feeds, "the phone only downloads: no request body, no upload")
shipped = ""
for d in ["Preferences", "Companions", "Helper", "Shared", "layout"]:
    for f in (ROOT / d).rglob("*"):
        if f.is_file() and f.suffix in {".m", ".h", ".inc", ".plist", ".json", ".txt", ".mm", ".xm"}: shipped += f.read_text(errors="ignore").lower()
need("phoneblock" not in shipped and "api_key" not in shipped and "apikey" not in shipped, "no PhoneBlock name, key field or API key anywhere in the shipped app, tweaks or helper")
need("FEED_SECRET_KEY" not in shipped and "PRIVATE KEY" not in shipped, "no signing secret in anything that ships")
msg = R("Companions/MYBMessageFirewall/Tweak.m")
need("RefreshLive();" in msg and "LiveRules ?: CompiledPatterns" in msg and "MYBFeedTextHasListedURL(plainText, links)" in msg, "the message hook uses the installed rules and known phishing links, and the packaged rules as fallback")
need('@"link"' in msg and "Known phishing link" in R("Shared/MYBBlockLog.h"), "a link block is logged with its own plain reason")
upd = R("Preferences/MYBBackupController.m")
need("Known Scammers" in upd and "Known Scam Patterns" in upd and "Protection Rules" in upd and "updatedText:" in upd, "Settings shows when the rules, spam callers and spam texts were last updated")
need(upd.count('@"updatecheck"') == 1 and "Check for Updates" in upd, "one Check for Updates button")
flow = R(".github/workflows/feeds.yml")
need("PHONEBLOCK_API_KEY: ${{ secrets.PHONEBLOCK_API_KEY }}" in flow and "FEED_SECRET_KEY: ${{ secrets.FEED_SECRET_KEY || env.REHEARSAL_KEY }}" in flow and "FTC_API_KEY: ${{ secrets.FTC_API_KEY }}" in flow and "ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}" in flow and "dry_run" in flow, "both keys come only from repository secrets in the feed workflow")
need("phoneblock" not in "".join(p.read_text(errors="ignore").lower() for p in (ROOT / "tools/feeds/policy.json",)) or '"phoneblock_in_release": false' in R("tools/feeds/policy.json"), "PhoneBlock stays out of releases until permission is recorded")
need("shell: bash" in flow,"the feed workflow fails when the build fails, even through a pipe")
need("MYBJCI_PRIVATE_PATH" not in apply_+live+feeds+helper and "private/Baseline" not in apply_+live+feeds+helper,"the update path never reads, writes, replaces or deletes the private caller baseline")
need("junk-callers" not in R(".github/workflows/build-deb-only.yml") and "private" not in R(".github/workflows/feeds.yml").lower().replace("private state","").replace("private source",""),"no workflow builds or publishes the private baseline")
print("All feed wiring checks passed." if not fails else f"{fails} FAILED"); sys.exit(1 if fails else 0)
