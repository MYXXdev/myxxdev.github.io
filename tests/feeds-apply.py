#!/usr/bin/env python3
"""Phone-side update test: builds signed feeds with the real build code, then runs tests/feeds-apply-core.m (the real Shared/MBXFeedApply.h) against
them: first install, unchanged skip, corrupt download, bad signature, older manifest, one component failing next to one succeeding, and the
personal files left alone. Needs clang with a Foundation (GNUstep on Linux, the SDK on macOS) and `cryptography`."""
import json, os, subprocess, sys, tempfile
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]; sys.path.insert(0, str(ROOT / "tools/feeds"))
import feedlib as F, sms, build_feeds, myc

master = os.urandom(32)
def publish(out, version, seq, junk, reported, rules, urls, gz=False, compact=False, pac=None):
    out.mkdir(parents=True); comps = {}
    t = F.build_transport(junk, reported, version); (out / f"callers-{version}.bin").write_bytes(t)
    comps["callers"] = {"version": version, "artifacts": [{"name": "callers", "file": f"callers-{version}.bin", "kind": "callers-transport", "size": len(t), "sha256": F.sha256_hex(t)}]}
    if compact:
        comps["callers"]["artifacts"].append(build_feeds.artifact(out, "callers-myc", f"callers-{version}.myc", myc.encode(sorted(junk)), "callers-myc"))
        if reported - junk: comps["callers"]["artifacts"].append(build_feeds.artifact(out, "community", f"community-{version}.myc", myc.encode(sorted(reported - junk)), "community-myc"))
        comps["callers"]["counts"] = {"junk": len(junk), "reported": len(reported - junk)}
    doc = {"format": "mybloxx-sms-rules", "version": 1, "dataVersion": version, "rules": rules, "probes": ["Your parcel is waiting, pay a small fee now", "Lunch at noon?"]}
    r = json.dumps(doc, sort_keys=True).encode(); u = sms.url_artifact(urls, version)
    (out / f"sms-rules-{version}.json").write_bytes(r); (out / f"sms-urls-{version}.txt").write_bytes(u)
    comps["sms"] = {"version": version, "artifacts": [
        {"name": "rules", "file": f"sms-rules-{version}.json", "kind": "sms-rules", "size": len(r), "sha256": F.sha256_hex(r)},
        {"name": "urls", "file": f"sms-urls-{version}.txt", "kind": "sms-urls", "size": len(u), "sha256": F.sha256_hex(u)}]}
    if gz:
        g = build_feeds.gz_artifact(out, "rules-gz", f"sms-rules-{version}.json.gz", r, "sms-rules-gz"); comps["sms"]["artifacts"].append(g)
    if pac:   # the PAC rules component: one gzip of the canonical rules document, as tools/feeds/build.py publishes it
        comps["pac"] = {"version": version, "counts": {"stamp": "2026/11/29 - 00:00 UTC"}, "artifacts": [build_feeds.gz_artifact(out, "rules-gz", f"pac-rules-{version}.json.gz", pac, "pac-rules-gz")]}
    body = json.dumps({"format": 1, "components": comps, "sequence": seq, "generated": "2026-11-29T00:00:00Z"}, sort_keys=True, separators=(",", ":")).encode()
    (out / "manifest.json").write_bytes(body); (out / "manifest.sig").write_bytes(F.sign(master, body).hex().encode() + b"\n")

good_rules = [{"id": "t1", "category": "package", "pattern": "(?i)parcel.{0,40}(fee|pay)"}]
tmp = Path(tempfile.mkdtemp())
junk1 = {"+14155550101", "+34600111222"}; rep1 = {"+14155550199"}
publish(tmp / "v1", 2026112901, 1, junk1, rep1, good_rules, {"evil.example/login?id=1", "phish.example/a"}, gz=True, compact=True)
publish(tmp / "v2", 2026112902, 2, junk1 | {"+442071838750"}, rep1, good_rules + [{"id": "t2", "category": "bank", "pattern": "(?i)account.{0,20}suspended"}], {"evil.example/login?id=1", "new.example/x"}, gz=True, compact=True)
PAC_DOC = json.dumps({"ts": "2026/11/29 - 00:00 UTC", "m1": {"format": 2, "host_labels": ["a"], "host_patterns": ["^x\\.test$"]}}).encode()
publish(tmp / "v3", 2026112904, 4, junk1 | {"+442071838750"}, rep1, good_rules, {"evil.example/login?id=1"}, gz=True, compact=True, pac=PAC_DOC)
(tmp / "pacdoc.json").write_bytes(PAC_DOC)
publish(tmp / "badsms", 2026112903, 3, junk1 | {"+442071838750", "+33123456789"}, rep1, [{"id": "bad", "category": "x", "pattern": "([unclosed"}], {"a.example/b"})
cases = ["https://Example.com/a/B?x=1#f", "http://example.com:80/", "http://example.com:8080/x", "https://example.com:443", "https://example.com?q=1", "https://sub.example.co.uk/p/q/?a=b&c=d", "https://user:pw@example.com/x", "ftp://example.com/x", "https://localhost/x", "https://exa_mple.com/x", "https://example.com/pa th", "https://example.com/\\x", "https://example.com:0/x", "https://example.com:99999/x", "https://EXAMPLE.com/UPPER/Path", "http://a.b/", "https://xn--e1afmkfd.example/x"]
(tmp / "urlcases.tsv").write_text("\n".join(c + "\t" + (sms.normalize_url(c) or "NONE") for c in cases) + "\n")
(tmp / "pub.hex").write_text(F.public_key_bytes(master).hex())
exe = tmp / "t"; src = ROOT / "tests/feeds-apply-core.m"
if sys.platform != "darwin":      # clang's GNUstep runtime has no object subscripting: compile a desugared copy of the same sources
    sys.path.insert(0, str(ROOT / "tests")); import objc_desugar
    work = tmp / "src"; (work / "Shared").mkdir(parents=True); (work / "tests").mkdir()
    for f in ["MBXFeedApply.h", "MBXFeedLive.h"]: (work / "Shared" / f).write_text(objc_desugar.rewrite((ROOT / "Shared" / f).read_text()))
    for f in ["MBXJCIndex.h", "MBXEd25519.h"]: (work / "Shared" / f).write_text((ROOT / "Shared" / f).read_text())   # plain C, no object subscripts
    (work / "tests/feeds-apply-core.m").write_text(objc_desugar.rewrite(src.read_text())); src = work / "tests/feeds-apply-core.m"
if sys.platform == "darwin": cmd = ["clang", "-fobjc-arc", "-framework", "Foundation", "-lz", "-Wall", "-Wextra", str(src), "-o", str(exe)]
else:
    flags = subprocess.run(["gnustep-config", "--objc-flags"], capture_output=True, text=True).stdout.split()
    libs = subprocess.run(["gnustep-config", "--base-libs"], capture_output=True, text=True).stdout.split()
    inc = sorted(Path("/usr/lib/gcc/x86_64-linux-gnu").glob("*/include"))[-1]
    (tmp / "stub/objc").mkdir(parents=True); (tmp / "stub/objc/blocks_runtime.h").write_text("#include <Block.h>\n")   # GNUstep wants this header when blocks are on
    cmd = ["clang", "-fobjc-runtime=gcc", "-fblocks", f"-I{tmp / 'stub'}", *flags, f"-I{inc}", str(src), *libs, "-lBlocksRuntime", "-ldispatch", "-lz", "-o", str(exe)]
subprocess.run(cmd, check=True)
r = subprocess.run([str(exe), str(tmp)], capture_output=True, text=True); print(r.stdout.strip()); print(r.stderr.strip()[-600:] if r.returncode else "")
sys.exit(r.returncode)
