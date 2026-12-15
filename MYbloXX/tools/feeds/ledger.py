import json, os, time
from pathlib import Path
import core as F, endpoints as S

def _load_state_set(path):
    return F.read_numbers(path) if Path(path).exists() else set()

def _ftc_text(state, fetch, now):
    key = os.environ.get("DNC_KEY", "").strip() or "DEMO_KEY"
    try:
        found, newest = S.ftc_read(fetch, key, state["meta"].get("ftc_watermark"))
    except Exception as error: raise RuntimeError(str(error).replace(key, "***")[:160])
    if newest: state["meta"]["ftc_watermark"] = newest
    return found

def refresh_endpoints(state, fetch, now, log):
    meta = state["meta"]; fetched = meta.setdefault("fetched", {}); health = {}
    for name, spec in S.SOURCES.items():
        path = state["dir"] / "sources" / (name + ".txt"); days, url = spec[0], spec[1]; opts = S.OPTIONS.get(name, {})
        before = _load_state_set(path); had_file = path.exists()
        state.setdefault("_prev", {})[name] = (before, fetched.get(name), had_file)
        entry = {"distribution": spec[3], "tier": opts.get("tier", "junk"), "added": 0, "removed": 0}
        if had_file and now - fetched.get(name, 0) < days * 86400 - 3600:
            entry.update(status="fresh", count=len(before)); health[name] = entry; continue
        try:
            raw = _ftc_text(state, fetch, now) if url == "ftc:" else fetch(url() if callable(url) else url)
            got = S.parse_feed(spec, raw)
            if opts.get("seed_only"): got &= _load_state_set(state["dir"] / "seed.txt")
            if url == "ftc:" and not got and had_file: got = set()
            if opts.get("cumulative"): new = before | got
            else:
                new = got
                if had_file and len(new) * 2 < len(before): raise ValueError("feed shrank by more than half; rejected")
            F.write_numbers(path, new); fetched[name] = now
            if url == "ftc:": entry["note"] = f"{S.FTC_LAST.get('requests')} requests, {S.FTC_LAST.get('rows')} complaints read; fields: {S.FTC_LAST.get('keys') or 'none'}"
            entry.update(status="updated", count=len(new), added=len(new - before), removed=len(before - new))
            if not had_file:
                F.write_numbers(state["dir"] / "seedattr" / (name + ".txt"), (_load_state_set(state["dir"] / "seed.txt")) & new)
        except Exception as error:
            entry.update(status="failed-kept-last", error=str(error)[:120], count=len(before))
            log(f"{name}: refresh failed; retained last good data ({error})")
        health[name] = entry
    return health

def revalidate(state, name, fetch, now, log):
    spec = S.SOURCES[name]; path = state["dir"] / "sources" / (name + ".txt")
    before, when, had_file = state["_prev"][name]; first = _load_state_set(path); reasons = []
    try:
        url = spec[1]
        if url == "ftc:": return True, ["cumulative source: no re-fetch needed"]
        second = S.parse_feed(spec, fetch(url() if callable(url) else url))
        if not second: reasons.append("re-fetch parsed to nothing")
        if not all(S.E164.fullmatch(n) for n in second): reasons.append("re-fetch has numbers that do not normalise")
        if had_file and before and not S.OPTIONS.get(name, {}).get("cumulative"):
            if len(second) < 0.7 * len(before): reasons.append("fewer than 70% of the last good entries")
            if len(before) >= 100 and len(second) > 3 * len(before): reasons.append("more than three times the last good size")
        if first and second and len(first & second) / len(first | second) < 0.95: reasons.append("the two fetches disagree with each other")
        if not reasons: F.write_numbers(path, second)
    except Exception as error: reasons.append(f"re-fetch failed ({str(error)[:80]})")
    if reasons:
        if had_file: F.write_numbers(path, before)
        elif path.exists(): path.unlink()
        if when is None: state["meta"].get("fetched", {}).pop(name, None)
        else: state["meta"].setdefault("fetched", {})[name] = when
        log(f"{name}: flagged as unusual and failed the re-check; kept the last good snapshot ({'; '.join(reasons)})")
    return not reasons, reasons

def sync_lookup(state, fetch_lookup, now, log):
    path = state["dir"] / "lookup.json"
    old = json.loads(path.read_text()) if path.exists() else None
    if fetch_lookup is None: return old, "no-key"
    try:
        payload = fetch_lookup({"format": "json", **({"since": old["version"]} if old else {})})
        snapshot = S.apply_lookup(old, payload)
        F.atomic_write(path, json.dumps(snapshot).encode("ascii"))
        return snapshot, "updated" if not old or snapshot["version"] != old["version"] else "unchanged"
    except Exception as error:
        log(f"lookup: unavailable; kept last good snapshot ({error})")
        return old, "unavailable-kept-last"

def build(state, fetch, fetch_lookup, settings, now, log=print, review=None):
    seed = _load_state_set(state["dir"] / "seed.txt")
    health = refresh_endpoints(state, fetch, now, log)
    for name in (sorted(review(health)) if review else []):
        entry = health.get(name)
        if not entry or entry.get("status") != "updated": continue
        ok, reasons = revalidate(state, name, fetch, now, log)
        entry["revalidation"] = "accepted" if ok else "kept last good snapshot"
        if reasons: entry["revalidation_reasons"] = reasons
        if not ok:
            before = state["_prev"][name][0]
            entry.update(status="anomaly-kept-last", count=len(before), added=0, removed=0)
        elif os.path.exists(state["dir"] / "sources" / (name + ".txt")):
            now_set = _load_state_set(state["dir"] / "sources" / (name + ".txt")); before = state["_prev"][name][0]
            entry.update(count=len(now_set), added=len(now_set - before), removed=len(before - now_set))
    snaps = {n: _load_state_set(state["dir"] / "sources" / (n + ".txt")) for n in S.SOURCES}
    attr = {n: _load_state_set(state["dir"] / "seedattr" / (n + ".txt")) for n in S.SOURCES}
    blocked = {n for n in S.SOURCES if settings.get("sources", {}).get(n, "allowed") == "blocked"}
    eligible = {n for n, spec in S.SOURCES.items() if spec[3] == "allowed" and n not in blocked}
    tier = lambda n: S.OPTIONS.get(n, {}).get("tier", "junk")
    snapshot, pb_status = sync_lookup(state, fetch_lookup, now, log)
    pb_in = bool(settings.get("lookup_in_release")) and snapshot is not None
    corrections = set(settings.get("corrections_remove", []))
    junk = set().union(*(snaps[n] for n in eligible if tier(n) == "junk")) if eligible else set()
    new_reported = set().union(*(snaps[n] for n in eligible if tier(n) == "reported")) if eligible else set()
    vouched = set().union(*(attr[n] for n in eligible)) if eligible else set()
    if pb_in:
        junk |= set(snapshot["numbers"]); corrections |= set(snapshot["legit"])
        vouched |= set(snapshot["numbers"]) & seed
    junk -= corrections
    withheld = seed - junk - vouched - new_reported
    prev_live = _load_state_set(state["dir"] / "live_prev.txt")
    retired_path = state["dir"] / "retired.tsv"; retired = {}
    if retired_path.exists():
        for line in retired_path.read_text().splitlines():
            n, _, day = line.partition("\t")
            if S.E164.fullmatch(n) and day.isdigit(): retired[n] = int(day)
    today = int(now // 86400)
    for n in prev_live - junk:
        if n not in corrections: retired.setdefault(n, today)
    retired = {n: d for n, d in retired.items() if today - d <= 365 and n not in junk and n not in corrections}
    F.write_numbers(state["dir"] / "live_prev.txt", junk)
    F.atomic_write(retired_path, ("\n".join(f"{n}\t{d}" for n, d in sorted(retired.items(), key=lambda kv: F.to_int(kv[0]))) + "\n").encode())
    reported = ((vouched | new_reported | set(retired)) - junk - corrections) | (corrections - junk)
    assert not (reported & junk)
    for n, h in health.items():
        h["destination"] = ("shared artifact" if n in eligible else "private state only (distribution permission pending)" if S.SOURCES[n][3] == "pending" else "blocked by policy")
        h["in_artifact"] = len(snaps[n] & (junk | reported)) if n in eligible else 0
        h["seed_attributed"] = len(attr[n])
    corrected = (vouched - junk - new_reported) - corrections
    return junk, reported, {"sources": health,
                            "lookup": {"status": pb_status, "version": snapshot["version"] if snapshot else None, "in_release": pb_in,
                                           "destination": "shared artifact" if pb_in else "private state only (distribution permission pending)",
                                           "numbers": len(snapshot["numbers"]) if snapshot else 0, "legit": len(snapshot["legit"]) if snapshot else 0},
                            "seed": len(seed), "withheld_private": len(withheld), "corrected_by_source": len(corrected),
                            "junk": len(junk), "reported": len(reported)}
