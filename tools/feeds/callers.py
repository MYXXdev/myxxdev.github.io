"""Builds the caller component: every source on its own cadence, merged and deduplicated, with each number's contributors tracked so that a source's
removals and corrections reach the master list, and with a per-source account of what changed and where it went.

How a number gets its label:
  * master-only   in the starting master list and in no tracked source: stays junk (nothing can speak for or against it, except a PhoneBlock or
                  policy correction).
  * attributed    in the starting master list AND in a tracked source when that source was first read: that source (or sources) now speaks for it.
                  It stays junk while any of them still lists it; when none does, it becomes Reported Junk (a correction, not a deletion).
  * new           first listed by an allowed source after the master: junk (or Reported Junk for sources whose tier is "reported").
A source marked pending is read, health-checked and diffed in the private state so its connector stays ready and its removals still count, but its
new numbers never enter a published artifact. Corrections (PhoneBlock legitimate ratings, policy) always win."""
import json, os, time
from pathlib import Path
import feedlib as F, sources as S

def _load_state_set(path):
    return F.read_numbers(path) if Path(path).exists() else set()

def _ftc_text(state, fetch, now):
    """FTC complaints, read up to the newest record the FTC has published (it publishes with a lag), resumed from a watermark. The key is only used
    here and never stored or logged."""
    key = os.environ.get("FTC_API_KEY", "").strip() or "DEMO_KEY"
    try:
        numbers, newest = S.ftc_read(fetch, key, state["meta"].get("ftc_watermark"))
    except Exception as error: raise RuntimeError(str(error).replace(key, "***")[:160])
    if newest: state["meta"]["ftc_watermark"] = newest
    return numbers

def refresh_sources(state, fetch, now, log):
    """Fetch each source whose interval has elapsed; on any failure keep its last good copy. Returns {name: health dict} with added/removed counts."""
    meta = state["meta"]; fetched = meta.setdefault("fetched", {}); health = {}
    for name, spec in S.SOURCES.items():
        path = state["dir"] / "sources" / (name + ".txt"); days, url = spec[0], spec[1]; opts = S.OPTIONS.get(name, {})
        before = _load_state_set(path); had_file = path.exists()
        entry = {"distribution": spec[3], "license": spec[4], "tier": opts.get("tier", "junk"), "added": 0, "removed": 0}
        if had_file and now - fetched.get(name, 0) < days * 86400 - 3600:
            entry.update(status="fresh", count=len(before)); health[name] = entry; continue
        try:
            raw = _ftc_text(state, fetch, now) if url == "ftc:" else fetch(url() if callable(url) else url)
            got = S.parse_feed(spec, raw)
            if opts.get("seed_only"): got &= _load_state_set(state["dir"] / "seed.txt")
            if url == "ftc:" and not got and had_file: got = set()          # an empty window is normal for a watermark feed
            if opts.get("cumulative"): new = before | got
            else:
                new = got
                if had_file and len(new) * 2 < len(before): raise ValueError("feed shrank by more than half; rejected")
            F.write_numbers(path, new); fetched[name] = now
            if url == "ftc:": entry["note"] = f"{S.FTC_LAST.get('requests')} requests, {S.FTC_LAST.get('rows')} complaints read; fields: {S.FTC_LAST.get('keys') or 'none'}"
            entry.update(status="updated", count=len(new), added=len(new - before), removed=len(before - new))
            if not had_file:       # first read: the starting master's numbers that this source also lists are now attributed to it
                F.write_numbers(state["dir"] / "seedattr" / (name + ".txt"), (_load_state_set(state["dir"] / "seed.txt")) & new)
        except Exception as error:  # a failing source never blocks the others
            entry.update(status="failed-kept-last", error=str(error)[:120], count=len(before))
            log(f"{name}: refresh failed; retained last good data ({error})")
        health[name] = entry
    return health

def sync_phoneblock(state, fetch_phoneblock, now, log):
    """One server-side sync. The key is read by fetch_phoneblock from the environment and never stored. Returns (snapshot or None, status)."""
    path = state["dir"] / "phoneblock.json"
    old = json.loads(path.read_text()) if path.exists() else None
    if fetch_phoneblock is None: return old, "no-key"
    try:
        payload = fetch_phoneblock({"format": "json", **({"since": old["version"]} if old else {})})
        snapshot = S.apply_phoneblock(old, payload)
        F.atomic_write(path, json.dumps(snapshot).encode("ascii"))
        return snapshot, "updated" if not old or snapshot["version"] != old["version"] else "unchanged"
    except Exception as error:
        log(f"PhoneBlock: unavailable; kept last good snapshot ({error})")
        return old, "unavailable-kept-last"

def build(state, fetch, fetch_phoneblock, policy, now, log=print):
    seed = _load_state_set(state["dir"] / "seed.txt")
    health = refresh_sources(state, fetch, now, log)
    snaps = {n: _load_state_set(state["dir"] / "sources" / (n + ".txt")) for n in S.SOURCES}
    attr = {n: _load_state_set(state["dir"] / "seedattr" / (n + ".txt")) for n in S.SOURCES}
    blocked = {n for n in S.SOURCES if policy.get("sources", {}).get(n, "allowed") == "blocked"}
    eligible = {n for n, spec in S.SOURCES.items() if spec[3] == "allowed" and n not in blocked}      # may appear in the shared artifact
    tier = lambda n: S.OPTIONS.get(n, {}).get("tier", "junk")
    snapshot, pb_status = sync_phoneblock(state, fetch_phoneblock, now, log)
    pb_in = bool(policy.get("phoneblock_in_release")) and snapshot is not None
    corrections = set(policy.get("corrections_remove", []))
    # Every emitted number has at least one source that is eligible for this artifact. A starting-master number that no eligible source vouches for
    # (unattributed, or attributed only to a pending source, or only to PhoneBlock while it is held back) stays in private state and is never emitted.
    junk = set().union(*(snaps[n] for n in eligible if tier(n) == "junk")) if eligible else set()
    new_reported = set().union(*(snaps[n] for n in eligible if tier(n) == "reported")) if eligible else set()
    vouched = set().union(*(attr[n] for n in eligible)) if eligible else set()       # master numbers an eligible source listed when it was first read
    if pb_in:
        junk |= set(snapshot["numbers"]); corrections |= set(snapshot["legit"])
        vouched |= set(snapshot["numbers"]) & seed
    junk -= corrections
    withheld = seed - junk - vouched - new_reported
    # History: a number an eligible source vouched for (or that was emitted before) and that is not junk now stays in Reported Junk.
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
    # A correction (a source rated the number legitimate, or the policy removes it) is published as Reported: it is no longer junk anywhere, and the
    # phone lets a live label win over the person's private baseline, so the correction also reaches a number only the private baseline lists.
    reported = ((vouched | new_reported | set(retired)) - junk - corrections) | (corrections - junk)
    assert not (reported & junk)
    # accounting per source: what it holds, what changed this run, and whether any of it reached the shared artifact
    for n, h in health.items():
        h["destination"] = ("shared artifact" if n in eligible else "private state only (distribution permission pending)" if S.SOURCES[n][3] == "pending" else "blocked by policy")
        h["in_artifact"] = len(snaps[n] & (junk | reported)) if n in eligible else 0
        h["seed_attributed"] = len(attr[n])
    corrected = (vouched - junk - new_reported) - corrections    # dropped by every eligible source that vouched for it
    return junk, reported, {"sources": health,
                            "phoneblock": {"status": pb_status, "version": snapshot["version"] if snapshot else None, "in_release": pb_in,
                                           "destination": "shared artifact" if pb_in else "private state only (distribution permission pending)",
                                           "numbers": len(snapshot["numbers"]) if snapshot else 0, "legit": len(snapshot["legit"]) if snapshot else 0},
                            "seed": len(seed), "withheld_private": len(withheld), "corrected_by_source": len(corrected),
                            "junk": len(junk), "reported": len(reported)}
