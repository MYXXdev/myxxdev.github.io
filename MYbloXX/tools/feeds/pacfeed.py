import hashlib, json, os, shutil, subprocess, sys, tempfile
from datetime import datetime, timezone
from pathlib import Path

TOOLS = Path(__file__).resolve().parent.parent / "pac"
STAMP_RE = r"^\d{4}/\d{2}/\d{2} - \d{2}:\d{2} UTC$"

def _run(cmd, env=None, timeout=900):
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env={**os.environ, **(env or {})})
    if r.returncode: raise RuntimeError((r.stderr or r.stdout).strip()[-400:] or f"{cmd[1]} failed")
    return r.stdout

def _sha(data): return hashlib.sha256(data).hexdigest()

def validate_canonical(data, previous_ts=None):
    import re
    doc = json.loads(data)
    if not isinstance(doc, dict) or not re.match(STAMP_RE, str(doc.get("ts", ""))): raise ValueError("canonical has no valid UTC stamp")
    m1 = doc.get("m1")
    if not isinstance(m1, dict) or int(m1.get("format", 0)) < 2 or not m1.get("host_labels") or not m1.get("host_patterns"): raise ValueError("canonical is not RAGGR")
    if previous_ts and doc["ts"] <= previous_ts: raise ValueError("canonical stamp did not advance")
    return doc

def build(state_dir, base_canonical, now, log=print, feeds_dir=None, tools=TOOLS):
    state_dir = Path(state_dir); pdir = state_dir / "pac"
    base_canonical = Path(base_canonical)
    base_sha = _sha(base_canonical.read_bytes())
    meta = json.loads((pdir / "state.json").read_text()) if (pdir / "state.json").exists() else {}
    resume = meta.get("base_sha") == base_sha and (pdir / "canonical.json").exists() and (pdir / "plan.json").exists()
    canonical = pdir / "canonical.json" if resume else base_canonical
    prior_plan = pdir / "plan.json" if resume else None
    prior_snapshot = pdir / "snapshot.json" if resume and (pdir / "snapshot.json").exists() else None
    generator, runtime = tools / "generate.js", tools / "runtime.txt"
    iso = datetime.fromtimestamp(now, timezone.utc).strftime("%Y-%m-%dT%H:%M:00Z")
    with tempfile.TemporaryDirectory() as work:
        work = Path(work)
        try:
            if feeds_dir is None:
                _run([sys.executable, str(tools / "fetch.py"), str(work / "feeds")]); feeds = work / "feeds"
            else: feeds = Path(feeds_dir)
            _run(["node", str(tools / "canonical-preview.mjs"), str(canonical), str(generator), str(runtime), str(work / "baseline")])
            args = ["node", str(tools / "update.mjs"), str(work / "baseline"), str(feeds), str(work / "selection")]
            if prior_snapshot: args.append(str(prior_snapshot))
            ai_review = pdir / "ai-review.json"
            env = {"PAC_UPDATE_TIME": iso, **({"PAC_AI_REVIEW": str(ai_review)} if ai_review.exists() else {})}
            _run(args, env=env)
            try: review = json.loads((work / "selection" / "review.json").read_text())
            except Exception: review = {}
            selection = {k: review.get(k) for k in ("planComparison", "rejectedScopes", "fallback")}
            try: queue = json.loads((work / "selection" / "review-queue.json").read_text())
            except Exception: queue = {"hosts": [], "families": []}
            additions = work / "selection" / "MYbloXX" / "daily-pac-rules.json"
            snapshot = work / "selection" / "snapshot.json"
            snap = snapshot.read_bytes() if snapshot.exists() else None
            if not additions.exists():
                return {"unchanged": True, "queue": queue, "selection": selection, "commit": lambda: _commit(pdir, files={"snapshot.json": snap} if snap and resume else {})}
            finals = sorted((work / "selection" / "finalists").glob("*/daily-pac-rules.json")) if (work / "selection" / "finalists").exists() else []
            finals = finals or [additions]
            results = []
            for plan_file in finals:
                name = plan_file.parent.name if plan_file.parent.name != "MYbloXX" else "selected"
                out_dir = work / ("cand-" + name)
                adapter = ["node", str(tools / "canonical-preview.mjs"), str(canonical), str(generator), str(runtime), str(out_dir), str(plan_file), str(snapshot)]
                if prior_plan: adapter.append(str(prior_plan))
                try:
                    _run(adapter, env=env)
                    if not (out_dir / "MYbloXX.json").exists(): continue
                    rep = json.loads((out_dir / "verification.json").read_text())
                    meta = json.loads((plan_file.parent / "meta.json").read_text()) if (plan_file.parent / "meta.json").exists() else {"grouped": []}
                    results.append({"name": name, "dir": out_dir, "report": rep, "grouped": meta.get("grouped", [])})
                except Exception as error:
                    results.append({"name": name, "error": str(error)[:200]})
            good = [r for r in results if "dir" in r]
            good.sort(key=lambda r: (-r["report"]["verifiedHosts"], r["report"]["maxGrowth"], r["report"]["totalGrowth"], len(r["grouped"]), r["name"]))
            if not good:
                if any("error" in r for r in results): raise ValueError("no finalist passed verification: " + "; ".join(r["name"] + ": " + r["error"] for r in results if "error" in r)[:300])
                return {"unchanged": True, "queue": queue, "commit": lambda: None}
            win = good[0]
            selection["finalists"] = [{"plan": r["name"], "chosen": r is win, "grouped": r["grouped"], "verifiedHosts": r["report"]["verifiedHosts"],
                                       "maxGrowthBytes": r["report"]["maxGrowth"], "totalGrowthBytes": r["report"]["totalGrowth"], "variants": r["report"]["variants"]} if "dir" in r
                                      else {"plan": r["name"], "chosen": False, "failed": r["error"]} for r in results]
            selection["planComparison"] = selection["finalists"]
            candidate = win["dir"] / "MYbloXX.json"
            data = candidate.read_bytes()
            doc = validate_canonical(data, json.loads(canonical.read_text())["ts"])
            report = win["report"]
            if report.get("stamp") != doc["ts"] or report.get("variants") != 40: raise ValueError("verification does not match the canonical document")
            files = {"canonical.json": data, "plan.json": (win["dir"] / "daily-pac-rules.json").read_bytes(),
                     "state.json": json.dumps({"base_sha": base_sha, "stamp": doc["ts"]}, sort_keys=True).encode()}
            if snap: files["snapshot.json"] = snap
            return {"queue": queue, "canonical": data, "stamp": doc["ts"], "report": {**report, "selection": selection}, "sha256": _sha(data), "commit": lambda: _commit(pdir, files=files)}
        except Exception as error:
            log(f"pac: update skipped, the previous version stays published ({str(error)[:300]})")
            return {"error": str(error)[:300]}

def _commit(pdir, files):
    pdir.mkdir(parents=True, exist_ok=True)
    for name, data in files.items():
        tmp = pdir / (name + ".tmp"); tmp.write_bytes(data); os.replace(tmp, pdir / name)
