#!/usr/bin/env python3
import argparse, gzip, io, json, os, re, shutil, sys, tarfile, time, urllib.request
from datetime import datetime, timezone
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import core as F, ledger, pack, content, endpoints as S

SETTINGS_PATH = Path(__file__).resolve().parent / "settings.json"
ENTRIES_DIR = Path(__file__).resolve().parent / "data" / "entries"
PENDING_DIR = Path(__file__).resolve().parent / "data" / "pending"
UA = "MYbloXX-Feed-Builder"

def _load_working_set(state_dir):
    src_entries, src_pending = Path(state_dir) / "entries", Path(state_dir) / "pending"
    PENDING_DIR.mkdir(parents=True, exist_ok=True)
    if src_entries.is_dir():
        for p in src_entries.glob("auto-*.json"): shutil.copy2(p, ENTRIES_DIR / p.name)
    if src_pending.is_dir():
        for p in src_pending.glob("*.json"): shutil.copy2(p, PENDING_DIR / p.name)

def _save_working_set(state_dir):
    dst_entries, dst_pending = Path(state_dir) / "entries", Path(state_dir) / "pending"
    dst_entries.mkdir(parents=True, exist_ok=True); dst_pending.mkdir(parents=True, exist_ok=True)
    for p in ENTRIES_DIR.glob("auto-*.json"): shutil.copy2(p, dst_entries / p.name)
    for p in PENDING_DIR.glob("*.json"): shutil.copy2(p, dst_pending / p.name)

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
    pb = c.get('lookup')
    if pb: lines.append(f"| Lookup | {pb['destination']} | {pb['status']} | - | - | {pb['numbers'] if pb['in_release'] else 0} |")
    a, u = report.get('authoring', {}), report.get('sms', {}).get('urls', {})
    lines += ['', f"Numbers: {c.get('junk')} junk, {c.get('reported')} Reported Junk, {c.get('corrected_by_source')} corrected by their source.", f"Links: {u}", f"Entry authoring: {a.get('leads', 0)} leads, written {a.get('written', [])}, rejected {list(a.get('rejected', {}))}"]
    return '\n'.join(lines)

def lookup_fetcher():
    token = os.environ.get("LOOKUP_KEY", "").strip()
    if not token: return None
    if not re.fullmatch(r"[A-Za-z0-9._~+/=-]+", token): raise SystemExit("LOOKUP_KEY has an unexpected format")
    def fetch(query):
        from urllib.parse import urlencode
        return json.loads(http_get(S.LOOKUP_URL + "?" + urlencode(query), {"Authorization": "Bearer " + token}))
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
    buf = io.BytesIO()
    with gzip.GzipFile(filename="", mode="wb", fileobj=buf, compresslevel=9, mtime=0) as g: g.write(plain)
    a = artifact(out, name, file, buf.getvalue(), kind)
    a["decodedSize"] = len(plain); a["decodedSha256"] = F.sha256_hex(plain)
    return a

def _failed(report):
    return any(isinstance(report.get(k), dict) and report[k].get("error") for k in ("callers", "sms", "pac"))

def _source_due(state, now):
    fetched = state["meta"].get("fetched", {})
    return [fetched[n] + spec[0] * 86400 - 3600 for n, spec in S.SOURCES.items() if n in fetched]

def build(state_dir, out_dir, blob, master, fetch=http_get, pb_fetch="env", now=None, log=print):
    now = now or time.time(); today = datetime.fromtimestamp(now, timezone.utc)
    settings = json.loads(SETTINGS_PATH.read_text())
    state = unpack_state(blob, master, Path(state_dir)); out = Path(out_dir); out.mkdir(parents=True, exist_ok=True)
    _load_working_set(state["dir"])
    prev_manifest = json.loads((out / "manifest.json").read_text()) if (out / "manifest.json").exists() else {"sequence": int(now), "components": {}}
    sequence_corrected = prev_manifest.get("sequence", 0) < 1_000_000
    if sequence_corrected: prev_manifest["sequence"] = int(now)
    components = dict(prev_manifest["components"]); report = {}; caller_ai = {}
    try:
        junk, reported, info = ledger.build(state, fetch, lookup_fetcher() if pb_fetch == "env" else pb_fetch, settings, now, log, review=_caller_review(state["dir"], now, log, caller_ai))
        digest = F.sha256_hex(F.build_index(junk, reported, 0))
        version, changed = next_version(state["meta"], "callers", digest, today)
        community = sorted(reported - junk)
        have_comm = "callers" in components and any(a.get("kind") == "community-myc" for a in components["callers"]["artifacts"])
        if changed or "callers" not in components or not any(a.get("kind") == "callers-myc" for a in components["callers"]["artifacts"]) or have_comm != bool(community):
            data = F.build_transport(junk, reported, version)
            arts = [artifact(out, "callers", f"callers-{version}.bin", data, "callers-transport"),
                    artifact(out, "callers-myc", f"callers-{version}.myc", pack.encode(sorted(junk)), "callers-myc")]
            if community: arts.append(artifact(out, "community", f"community-{version}.myc", pack.encode(community), "community-myc"))
            components["callers"] = {"version": version, "artifacts": arts,
                                     "counts": {"junk": len(junk), "reported": len(reported - junk)}}
        report["callers"] = info
    except Exception as error:
        log(f"callers: build failed; the previous version stays published ({error})"); report["callers"] = {"error": str(error)[:160]}
    try:
        import synth
        os.environ["MYB_STATE_DIR"] = str(state["dir"])
        report["authoring"] = synth.author(state["dir"], fetch=fetch, log=log)
    except Exception as error:
        log(f"entry synthesis skipped ({error})"); report["authoring"] = {"error": str(error)[:160]}
    try:
        urls, url_sources = content.build_links(state, fetch, now, log)
        document, entry_report = content.build_entries(0, log)
        digest = F.sha256_hex(json.dumps(document["rules"], sort_keys=True).encode() + content.link_artifact(urls, 0))
        version, changed = next_version(state["meta"], "sms", digest, today)
        if changed or "sms" not in components or not any(a.get("kind") == "sms-rules-gz" for a in components["sms"]["artifacts"]):
            document["dataVersion"] = version
            rules = json.dumps(document, ensure_ascii=False, sort_keys=True).encode("utf-8")
            components["sms"] = {"version": version, "counts": {"rules": len(document["rules"]), "urls": len(urls)},
                                 "artifacts": [artifact(out, "rules", f"sms-rules-{version}.json", rules, "sms-rules"),
                                               gz_artifact(out, "rules-gz", f"sms-rules-{version}.json.gz", rules, "sms-rules-gz"),
                                               artifact(out, "urls", f"sms-urls-{version}.txt", content.link_artifact(urls, version), "sms-urls")]}
        report["sms"] = {"rules": entry_report, "urls": url_sources, "simply": content.upstream_delta(state, fetch, log)}
    except Exception as error:
        log(f"sms: build failed; the previous version stays published ({error})"); report["sms"] = {"error": str(error)[:160]}
    pac_commit = None; pac_queue = None
    if os.environ.get("MYB_PAC_COMPONENT") == "1":
        try:
            import pacfeed
            result = pacfeed.build(state["dir"], os.environ.get("MYB_PAC_BASE") or Path(__file__).resolve().parent.parent.parent / "MYbloXX.json", now, log,
                                   feeds_dir=os.environ.get("MYB_PAC_FEEDS_DIR") or None)
            if result.get("error"): report["pac"] = {"error": result["error"]}
            else:
                pac_commit = result["commit"]; pac_queue = result.get("queue")
                if result.get("unchanged"): report["pac"] = {"status": "unchanged"}
                else:
                    version, changed = next_version(state["meta"], "pac", result["sha256"], today)
                    if changed or "pac" not in components:
                        components["pac"] = {"version": version, "counts": {"stamp": result["stamp"], "changes": result["report"]["changes"]},
                                             "artifacts": [gz_artifact(out, "rules-gz", f"pac-rules-{version}.json.gz", result["canonical"], "pac-rules-gz")]}
                    report["pac"] = {"status": "new rules", "version": version, "stamp": result["stamp"], "report": result["report"]}
        except Exception as error:
            log(f"pac: build failed; the previous version stays published ({error})"); report["pac"] = {"error": str(error)[:160]}
    body = {"format": 1, "components": components}
    if body["components"] == prev_manifest.get("components") and prev_manifest.get("format") == 1 and not sequence_corrected:
        if pac_commit: pac_commit()
        try: report["ai"] = ai_roles(state["dir"], report, now, log, pac_queue, caller_ai)
        except Exception as error: log(f"ai: skipped ({error})"); report["ai"] = {"error": str(error)[:160]}
        _save_working_set(state["dir"])
        pack_state(state, blob, master) if blob else None
        return {"changed": False, "report": report, "source_due": _source_due(state, now), "failed": _failed(report)}
    manifest = {**body, "sequence": prev_manifest["sequence"] + 1, "generated": today.strftime("%Y-%m-%dT%H:%M:%SZ")}
    data = json.dumps(manifest, sort_keys=True, separators=(",", ":")).encode()
    F.atomic_write(out / "manifest.json", data)
    F.atomic_write(out / "manifest.sig", F.sign(master, data).hex().encode() + b"\n")
    keep = {"manifest.json", "manifest.sig", "NOTICE.md"} | {a["file"] for c in components.values() for a in c["artifacts"]}
    for path in out.iterdir():
        if path.is_file() and path.name not in keep and not path.name.startswith("."): path.unlink()
    F.atomic_write(out / "NOTICE.md", notice(settings).encode())
    if pac_commit: pac_commit()
    try: report["ai"] = ai_roles(state["dir"], report, now, log, pac_queue, caller_ai)
    except Exception as error: log(f"ai: skipped ({error})"); report["ai"] = {"error": str(error)[:160]}
    _save_working_set(state["dir"])
    if blob: pack_state(state, blob, master)
    return {"changed": True, "report": report, "manifest": manifest, "source_due": _source_due(state, now), "failed": _failed(report)}

def _caller_review(state_dir, now, log, record):
    def review(health):
        import reviewer as A
        lines = [f"{n}: {v.get('count')} entries, {v.get('added', 0)} added, {v.get('removed', 0)} removed, {v.get('status')}" for n, v in health.items()
                 if isinstance(v, dict) and "count" in v][:A.MAX_EVIDENCE]
        if not lines: return set()
        status, value = A.Backend(state_dir, now=now, log=log).ask("callers", lines, lambda ev: A.CALLERS_PROMPT % "\n".join(f"- {n}" for n in ev), A.valid_callers)
        record["status"] = status
        if status not in ("ok", "cached"): return set()
        flagged = {f["source"] for f in value.get("conflicts", []) if f["source"] in S.SOURCES}
        record["flagged"] = sorted(flagged)
        return flagged
    return review

def ai_roles(state_dir, report, now, log, pac_queue=None, caller_ai=None):
    import reviewer as A
    backend = A.Backend(state_dir, now=now, log=log); out = {"backend": backend.available}
    if pac_queue and (pac_queue.get("hosts") or pac_queue.get("families")):
        fams = [f["domain"] for f in pac_queue["families"]][:10]; room = max(0, A.MAX_EVIDENCE - len(fams))
        hosts = [h["host"] for h in pac_queue["hosts"]][:room]
        lines = [f"host {h['host']} (listed by: {', '.join(h['feeds'])})" for h in pac_queue["hosts"][:room]] + [f"family {f['domain']} (hosts: {', '.join(f['hosts'])})" for f in pac_queue["families"][:10]]
        status, value = backend.ask("pac", lines, lambda ev: A.PAC_PROMPT % "\n".join(f"- {n}" for n in ev), lambda v: A.valid_pac_review(v, set(hosts), set(fams)))
        out["pac"] = status
        if status in ("ok", "cached"):
            path = Path(state_dir) / "pac" / "ai-review.json"
            try: cur = json.loads(path.read_text())
            except Exception: cur = {"propose": [], "hold": [], "scoped": {}}
            cur.setdefault("decided", {})
            for d in value["decisions"]:
                cur["decided"][d["name"]] = d["verdict"]
                if d["verdict"] == "block" and d["kind"] == "host": cur["propose"] = sorted(set(cur["propose"]) | {d["name"]})[:600]
                elif d["verdict"] == "block" and d["kind"] == "family":
                    cur["scoped"][d["name"]] = ("Reviewed automatically: " + d["reason"])[:200]
                    offered = next((f["hosts"] for f in pac_queue["families"] if f["domain"] == d["name"]), [])
                    cur["propose"] = sorted(set(cur["propose"]) | set(offered))[:600]
                elif d["verdict"] == "hold": cur["hold"] = sorted(set(cur["hold"]) | {d["name"]})[:600]
            cur["scoped"] = dict(sorted(cur["scoped"].items())[:200]); cur["decided"] = dict(sorted(cur["decided"].items())[-2000:])
            out["pac_review"] = {"block": sum(d["verdict"] == "block" for d in value["decisions"]), "hold": sum(d["verdict"] == "hold" for d in value["decisions"])}
            (Path(state_dir) / "pac").mkdir(exist_ok=True); F.atomic_write(path, json.dumps(cur, indent=1, sort_keys=True).encode())
    if caller_ai: out["callers"] = caller_ai
    out["queued"] = backend.pending()
    return out

def notice(settings):
    return "# MYbloXX feed data\n\nGenerated by MYbloXX. This component is rebuilt and re-signed on each run.\n"

def main():
    p = argparse.ArgumentParser(); p.add_argument("--state-dir", required=True); p.add_argument("--out-dir", required=True); p.add_argument("--state-blob")
    p.add_argument("--due-dir", help="where due.json is written (the feed-state checkout), so the next tick can skip early")
    a = p.parse_args(); master = F.master_key_from_env()
    result = build(a.state_dir, a.out_dir, a.state_blob, master)
    if a.due_dir:
        import due
        ai = result["report"].get("ai") or {}
        due.write(a.due_dir, time.time(), result["source_due"], failed=result["failed"], ai_waiting=bool(ai.get("queued")),
                  ai_budget_resets=(int(time.time() // 86400 + 1) * 86400) if ai.get("backend") else None)
    print(json.dumps({"changed": result["changed"], "report": result["report"]}, indent=1, default=str))
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as f: f.write("### Per-source account\n" + summary(result["report"]) + "\n")
    print("PUBLISH=" + ("yes" if result["changed"] else "no"))

if __name__ == "__main__": main()
