#!/usr/bin/env python3
"""One build job: every component's versioned artifacts and one signed manifest.

  build_feeds.py --state-dir DIR --out-dir DIR [--state-blob FILE]

--state-dir  working copy of the private state (seed list, per-source last-good copies, PhoneBlock snapshot, history). With --state-blob the state is
             unpacked from, and repacked into, that encrypted file; the blob is the only form of it that is ever committed anywhere.
--out-dir    the published tree (the `feeds` branch): artifacts, manifest.json, manifest.sig. A component that fails keeps its previous entry.
Secrets come from the environment and are never written anywhere: FEED_SECRET_KEY (signing + state encryption), PHONEBLOCK_API_KEY (optional)."""
import argparse, gzip, io, json, os, re, shutil, sys, tarfile, time, urllib.request
from datetime import datetime, timezone
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import feedlib as F, callers, myc, sms, sources as S

POLICY_PATH = Path(__file__).resolve().parent / "policy.json"
UA = "MYbloXX-Feed-Builder"

def http_get(url, headers=None, limit=128 * 1024 * 1024, timeout=120):
    last = None
    for attempt in range(3):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA, **(headers or {})})
            if not url.startswith("https://"): raise ValueError("https only")
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                data = resp.read(limit + 1)
            if len(data) > limit: raise ValueError("response too large")
            return data.decode("utf-8-sig")
        except Exception as error:
            last = error; time.sleep(2 * (attempt + 1))
    raise RuntimeError(str(last)[:200])

def summary(report):
    lines = ['| Source | Where it went | State | Added | Removed | In artifact |', '|---|---|---|---|---|---|']
    c = report.get('callers', {})
    for n, h in c.get('sources', {}).items(): lines.append(f"| {n} | {h['destination']} | {h['status']} | {h['added']} | {h['removed']} | {h['in_artifact']} |")
    pb = c.get('phoneblock')
    if pb: lines.append(f"| PhoneBlock | {pb['destination']} | {pb['status']} | - | - | {pb['numbers'] if pb['in_release'] else 0} |")
    a, u = report.get('authoring', {}), report.get('sms', {}).get('urls', {})
    lines += ['', f"Callers: {c.get('junk')} junk, {c.get('reported')} Reported Junk, {c.get('corrected_by_source')} corrected by their source.", f"SMS links: {u}", f"SMS rule authoring: {a.get('leads', 0)} leads, written {a.get('written', [])}, rejected {list(a.get('rejected', {}))}"]
    return '\n'.join(lines)

def phoneblock_fetcher():
    token = os.environ.get("PHONEBLOCK_API_KEY", "").strip()
    if not token: return None
    if not re.fullmatch(r"[A-Za-z0-9._~+/=-]+", token): raise SystemExit("PHONEBLOCK_API_KEY has an unexpected format")
    def fetch(query):
        from urllib.parse import urlencode
        return json.loads(http_get(S.PHONEBLOCK_URL + "?" + urlencode(query), {"Authorization": "Bearer " + token}))
    return fetch

def unpack_state(blob_path, master, state_dir):
    state_dir.mkdir(parents=True, exist_ok=True)
    if blob_path and Path(blob_path).exists():
        raw = F.decrypt_state(master, Path(blob_path).read_bytes())
        with tarfile.open(fileobj=io.BytesIO(raw), mode="r:") as tar:
            for member in tar.getmembers():
                if member.name.startswith(("/", "..")) or ".." in Path(member.name).parts or not (member.isfile() or member.isdir()):
                    raise SystemExit("unsafe path in state blob")
            tar.extractall(state_dir)
    meta = state_dir / "meta.json"
    return {"dir": state_dir, "meta": json.loads(meta.read_text()) if meta.exists() else {}}

def pack_state(state, blob_path, master):
    F.atomic_write(state["dir"] / "meta.json", json.dumps(state["meta"], sort_keys=True).encode())
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:") as tar:
        for path in sorted(state["dir"].rglob("*")):
            if path.is_file(): tar.add(path, arcname=str(path.relative_to(state["dir"])))
    F.atomic_write(blob_path, F.encrypt_state(master, buf.getvalue()))

def next_version(meta, key, digest, today):
    """Data versions are YYYYMMDDNN. A component whose content did not change keeps its version, so the phone skips it."""
    versions = meta.setdefault("versions", {})
    prev = versions.get(key)
    if prev and prev["digest"] == digest: return prev["version"], False
    base = int(today.strftime("%Y%m%d")) * 100
    version = base + 1 if not prev or prev["version"] < base else prev["version"] + 1
    versions[key] = {"digest": digest, "version": version}
    return version, True

def artifact(out, name, file, data, kind):
    F.atomic_write(out / file, data)
    return {"name": name, "file": file, "kind": kind, "size": len(data), "sha256": F.sha256_hex(data)}

def gz_artifact(out, name, file, plain, kind):
    """Deterministic gzip of the exact final bytes. The descriptor lists the hash of the gzip file itself plus the size and hash of what it expands to."""
    buf = io.BytesIO()
    with gzip.GzipFile(filename="", mode="wb", fileobj=buf, compresslevel=9, mtime=0) as g: g.write(plain)
    a = artifact(out, name, file, buf.getvalue(), kind)
    a["decodedSize"] = len(plain); a["decodedSha256"] = F.sha256_hex(plain)
    return a

def build(state_dir, out_dir, blob, master, fetch=http_get, pb_fetch="env", now=None, log=print):
    now = now or time.time(); today = datetime.fromtimestamp(now, timezone.utc)
    policy = json.loads(POLICY_PATH.read_text())
    state = unpack_state(blob, master, Path(state_dir)); out = Path(out_dir); out.mkdir(parents=True, exist_ok=True)
    prev_manifest = json.loads((out / "manifest.json").read_text()) if (out / "manifest.json").exists() else {"sequence": 0, "components": {}}
    components = dict(prev_manifest["components"]); report = {}
    # ---- callers
    try:
        junk, reported, info = callers.build(state, fetch, phoneblock_fetcher() if pb_fetch == "env" else pb_fetch, policy, now, log)
        digest = F.sha256_hex(F.build_index(junk, reported, 0))
        version, changed = next_version(state["meta"], "callers", digest, today)
        community = sorted(reported - junk)
        have_comm = "callers" in components and any(a.get("kind") == "community-myc" for a in components["callers"]["artifacts"])
        if changed or "callers" not in components or not any(a.get("kind") == "callers-myc" for a in components["callers"]["artifacts"]) or have_comm != bool(community):
            data = F.build_transport(junk, reported, version)
            # Compact lists (every number on one is blocked when its switch is on): the known scammers, and the community reports as their own list. The older
            # transport carries both tiers and is still published for phones without MYC1.
            arts = [artifact(out, "callers", f"callers-{version}.bin", data, "callers-transport"),
                    artifact(out, "callers-myc", f"callers-{version}.myc", myc.encode(sorted(junk)), "callers-myc")]
            if community: arts.append(artifact(out, "community", f"community-{version}.myc", myc.encode(community), "community-myc"))
            components["callers"] = {"version": version, "artifacts": arts,
                                     "counts": {"junk": len(junk), "reported": len(reported - junk)}}
        report["callers"] = info
    except Exception as error:
        log(f"callers: build failed; the previous version stays published ({error})"); report["callers"] = {"error": str(error)[:160]}
    # ---- sms: new scam tactics become original rules (gated) before the profile is built
    try:
        import author_rules
        report["authoring"] = author_rules.author(state["dir"], fetch=fetch, key=os.environ.get("ANTHROPIC_API_KEY", "").strip() or None, log=log)
    except Exception as error:
        log(f"rule authoring skipped ({error})"); report["authoring"] = {"error": str(error)[:160]}
    try:
        urls, url_sources = sms.build_urls(state, fetch, now, log)
        document, rule_report = sms.build_rules(0, log)
        digest = F.sha256_hex(json.dumps(document["rules"], sort_keys=True).encode() + sms.url_artifact(urls, 0))
        version, changed = next_version(state["meta"], "sms", digest, today)
        if changed or "sms" not in components or not any(a.get("kind") == "sms-rules-gz" for a in components["sms"]["artifacts"]):
            document["dataVersion"] = version
            rules = json.dumps(document, ensure_ascii=False, sort_keys=True).encode("utf-8")
            components["sms"] = {"version": version, "counts": {"rules": len(document["rules"]), "urls": len(urls)},
                                 "artifacts": [artifact(out, "rules", f"sms-rules-{version}.json", rules, "sms-rules"),
                                               gz_artifact(out, "rules-gz", f"sms-rules-{version}.json.gz", rules, "sms-rules-gz"),
                                               artifact(out, "urls", f"sms-urls-{version}.txt", sms.url_artifact(urls, version), "sms-urls")]}
        report["sms"] = {"rules": rule_report, "urls": url_sources, "simply": sms.simply_leads(state, fetch, log)}
    except Exception as error:
        log(f"sms: build failed; the previous version stays published ({error})"); report["sms"] = {"error": str(error)[:160]}
    # ---- manifest
    body = {"format": 1, "components": components}
    if body["components"] == prev_manifest.get("components") and prev_manifest.get("format") == 1:
        pack_state(state, blob, master) if blob else None
        return {"changed": False, "report": report}
    manifest = {**body, "sequence": prev_manifest["sequence"] + 1, "generated": today.strftime("%Y-%m-%dT%H:%M:%SZ")}
    data = json.dumps(manifest, sort_keys=True, separators=(",", ":")).encode()
    F.atomic_write(out / "manifest.json", data)
    F.atomic_write(out / "manifest.sig", F.sign(master, data).hex().encode() + b"\n")
    keep = {"manifest.json", "manifest.sig", "NOTICE.md"} | {a["file"] for c in components.values() for a in c["artifacts"]}
    for path in out.iterdir():
        if path.is_file() and path.name not in keep and not path.name.startswith("."): path.unlink()
    F.atomic_write(out / "NOTICE.md", notice(policy).encode())
    if blob: pack_state(state, blob, master)
    return {"changed": True, "report": report, "manifest": manifest}

def notice(policy):
    lines = ["# MYbloXX feed data\n", "Built by tools/feeds. Source terms are applied separately; `pending` sources are never included.\n"]
    for name, spec in S.SOURCES.items(): lines.append(f"- {name}: {spec[3]} ({spec[4]})")
    lines += ["- OpenPhish: included with the owner's permission, converted to MYbloXX's own list",
              f"- PhoneBlock: {'included' if policy.get('phoneblock_in_release') else 'held back until distribution permission is confirmed'}"]
    return "\n".join(lines) + "\n"

def main():
    p = argparse.ArgumentParser(); p.add_argument("--state-dir", required=True); p.add_argument("--out-dir", required=True); p.add_argument("--state-blob")
    a = p.parse_args(); master = F.master_key_from_env()
    result = build(a.state_dir, a.out_dir, a.state_blob, master)
    print(json.dumps({"changed": result["changed"], "report": result["report"]}, indent=1, default=str))
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as f: f.write("### Per-source account\n" + summary(result["report"]) + "\n")
    print("PUBLISH=" + ("yes" if result["changed"] else "no"))

if __name__ == "__main__": main()
