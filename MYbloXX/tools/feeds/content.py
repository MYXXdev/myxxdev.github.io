import hashlib, json, re, time
from pathlib import Path
from urllib.parse import urlsplit
import core as F

HERE = Path(__file__).resolve().parent / "data"
UPSTREAM_A = "https://raw.githubusercontent.com/openphish/public_feed/main/feed.txt"
UPSTREAM_B = "https://raw.githubusercontent.com/ooqua/simply-filter-rules/main/simply.sfsfilters"
STEP_LIMIT = 250
MAX_ENTRY_MS = 2.0
MAX_TOTAL_MS = 40.0
MAX_PATTERN_LEN = 4000
KINDS = {"junk", "promotion", "transaction"}

def _engine():
    import icu
    return icu

def compile_pattern(pattern):
    engine = _engine(); return engine.RegexPattern.compile(pattern, 0)

class PatternTimeout(Exception): pass

def matches(compiled, text):
    m = compiled.matcher(text); m.setTimeLimit(STEP_LIMIT)
    try: return bool(m.find())
    except Exception as error: raise PatternTimeout(str(error)[:40])

def fixtures():
    read = lambda name: [l.partition("|")[2] for l in (HERE / "fixtures" / name).read_text(encoding="utf-8").splitlines() if "|" in l]
    return read("scam.txt"), read("legit.txt")

def evaluate(entry, baseline, samples, scam=None):
    reasons = []
    try: compiled = compile_pattern(entry["pattern"])
    except Exception as error: return False, [f"does not compile ({str(error)[:60]})"]
    if entry.get("category") not in KINDS: reasons.append("unknown category")
    if len(entry["pattern"]) > MAX_PATTERN_LEN: reasons.append(f"pattern too long for the device ({len(entry['pattern'])} chars, limit {MAX_PATTERN_LEN})")
    pos, neg = entry.get("positives", []), entry.get("negatives", [])
    if len(pos) < 3 or len(neg) < 3: reasons.append("needs at least 3 positive and 3 negative examples")
    try:
        for text in pos:
            if not matches(compiled, text): reasons.append("misses an example: " + text[:40])
        for text in neg + baseline:
            if matches(compiled, text): reasons.append("matches a held-out example: " + text[:40])
        start = time.perf_counter()
        for text in samples: matches(compiled, text)
        per = (time.perf_counter() - start) * 1000 / max(1, len(samples))
        if per > MAX_ENTRY_MS: reasons.append(f"too slow ({per:.2f} ms per sample)")
        if scam is not None:
            hits = [t for t in scam if matches(compiled, t) and t not in pos]
            if not hits: reasons.append("does not catch any independent scam fixture")
    except PatternTimeout: reasons.append("too slow: hit the step limit")
    return not reasons, reasons

def timing_samples(baseline):
    base = " ".join(baseline) or "hello"
    return [(base * 3)[i:i + 500] for i in range(0, 3000, 250)][:12]

def load_entries():
    base = json.loads((HERE / "base.json").read_text(encoding="utf-8"))["rules"]
    extra = [json.loads(p.read_text(encoding="utf-8")) for p in sorted((HERE / "entries").glob("*.json"))]
    return base, extra

def build_entries(data_version, log=print):
    base, extra = load_entries()
    baseline = [l for l in (HERE / "negatives.txt").read_text(encoding="utf-8").splitlines() if l.strip()]
    samples = timing_samples(baseline)
    published, report = [], {"base": len(base), "accepted": [], "rejected": {}}
    for entry in base:
        try: compile_pattern(entry["pattern"])
        except Exception as error: raise SystemExit(f"base entry {entry['id']} does not compile: {error}")
        if len(entry["pattern"]) > MAX_PATTERN_LEN: raise SystemExit(f"base entry {entry['id']} pattern is too long for the device ({len(entry['pattern'])} chars, limit {MAX_PATTERN_LEN})")
        published.append({"id": entry["id"], "category": entry["category"], "pattern": entry["pattern"]})
    for entry in extra:
        ok, why = evaluate(entry, baseline, samples)
        if ok: published.append({"id": entry["id"], "category": entry["category"], "pattern": entry["pattern"]}); report["accepted"].append(entry["id"])
        else: report["rejected"][entry["id"]] = why; log(f"entry {entry['id']} not published: {'; '.join(why)}")
    compiled = [compile_pattern(e["pattern"]) for e in published]
    start = time.perf_counter()
    for text in samples:
        for c in compiled: matches(c, text)
    total = (time.perf_counter() - start) * 1000 / max(1, len(samples))
    report["ms_per_text"] = round(total, 2)
    if total > MAX_TOTAL_MS: raise SystemExit(f"published entries exceed the runtime budget ({total:.1f} ms per text)")
    document = {"format": "mybloxx-sms-rules", "version": 1, "dataVersion": data_version, "rules": published, "probes": samples[:10]}
    return document, report

def normalize_link(raw):
    raw = raw.strip()
    if not raw.isascii() or not re.fullmatch(r"[!-~]{10,1500}", raw) or any(c in raw for c in '\\<>"'): return None
    try:
        parsed = urlsplit(raw); host = parsed.hostname; port = parsed.port
    except ValueError: return None
    if parsed.scheme not in {"http", "https"} or not host or "." not in host or parsed.username is not None or parsed.password is not None or port == 0: return None
    if not re.fullmatch(r"[A-Za-z0-9.-]+(?::\d{1,5})?", parsed.netloc): return None
    path = parsed.path or "/"
    return host.lower() + (f":{port}" if port and port not in (80, 443) else "") + path + (("?" + parsed.query) if parsed.query else "")

def parse_link_list(text): return {u for u in (normalize_link(l) for l in text.splitlines()) if u}

def build_links(state, fetch, now, log=print):
    path = state["dir"] / "urls" / "list-a.txt"; sources = {}
    try:
        urls = parse_link_list(fetch(UPSTREAM_A))
        if len(urls) < 10: raise ValueError("fewer than ten usable links")
        if path.exists() and len(urls) * 3 < len(path.read_text().splitlines()): raise ValueError("feed shrank by more than two thirds; rejected")
        F.atomic_write(path, ("\n".join(sorted(urls)) + "\n").encode()); sources["list-a"] = {"status": "updated", "count": len(urls)}
    except Exception as error:
        log(f"list-a: refresh failed; retained last good data ({error})")
        sources["list-a"] = {"status": "failed-kept-last", "error": str(error)[:120]}
    merged = set()
    if path.exists(): merged |= {l for l in path.read_text().splitlines() if l}
    extra = HERE / "links-extra.txt"
    if extra.exists(): merged |= parse_link_list(extra.read_text(encoding="utf-8"))
    return merged, sources

def link_artifact(urls, data_version):
    lines = sorted(urls)
    return (f"MYSU1 {data_version} {len(lines)}\n" + "\n".join(lines) + "\n").encode()

def upstream_delta(state, fetch, log=print):
    seen_path = state["dir"] / "upstream-seen.json"
    seen = set(json.loads(seen_path.read_text())) if seen_path.exists() else None
    try:
        data = json.loads(fetch(UPSTREAM_B))
        current = {hashlib.sha256(r["text"].encode()).hexdigest() for r in data["filters"]
                   if r.get("type") == "deny" and r.get("folder") == "junk" and isinstance(r.get("text"), str)}
    except Exception as error:
        log(f"upstream check failed: {error}"); return {"status": "failed", "new": 0}
    new = 0 if seen is None else len(current - seen)
    F.atomic_write(seen_path, json.dumps(sorted(current | (seen or set()))).encode())
    return {"status": "checked", "new": new, "total": len(current), "first_run": seen is None}
