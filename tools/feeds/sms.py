"""Builds the SMS Junk component: the shipped MYbloXX rules plus original rules that pass the publication gates, and the phishing-URL feed.

Rules that may be published automatically must (1) compile in ICU, the regex engine NSRegularExpression is built on, (2) catch every example of
their tactic, (3) match none of the similar legitimate texts, in any language, from their own file or the shared corpus, and (4) stay inside the
runtime budget. A rule that fails any gate is left out and reported; the others still publish. Simply Filter is read only for leads: it is never
fetched into, copied from, or shipped inside the artifact."""
import hashlib, json, re, time
from pathlib import Path
from urllib.parse import urlsplit
import feedlib as F

HERE = Path(__file__).resolve().parent / "sms"
OPENPHISH = "https://raw.githubusercontent.com/openphish/public_feed/main/feed.txt"
SIMPLY = "https://raw.githubusercontent.com/ooqua/simply-filter-rules/main/simply.sfsfilters"
STEP_LIMIT = 250          # ICU time limit units (about milliseconds of matching); real texts finish far below this
MAX_RULE_MS = 2.0          # one rule over one 500-character text, ICU, generous: the real budget is the total below
MAX_TOTAL_MS = 40.0        # all rules over one 500-character text
CATEGORIES = {"junk", "promotion", "transaction"}

def _icu():
    import icu
    return icu

def compile_rule(pattern):
    icu = _icu(); return icu.RegexPattern.compile(pattern, 0)

class TooSlow(Exception): pass
def finds(compiled, text):
    """ICU, like NSRegularExpression on the phone, has no timeout of its own, so every match here has a step limit: a rule that backtracks
    catastrophically fails the gate instead of hanging the build."""
    matcher = compiled.matcher(text); matcher.setTimeLimit(STEP_LIMIT)
    try: return bool(matcher.find())
    except Exception as error: raise TooSlow(str(error)[:40])

def gate_rule(rule, common_negatives, benign_timing_texts):
    """Returns (ok, reasons). A rule needs examples: no positives and negatives means no automatic publication."""
    reasons = []
    try: compiled = compile_rule(rule["pattern"])
    except Exception as error: return False, [f"does not compile in ICU ({str(error)[:60]})"]
    if rule.get("category") not in CATEGORIES: reasons.append("unknown category")
    pos, neg = rule.get("positives", []), rule.get("negatives", [])
    if len(pos) < 3 or len(neg) < 3: reasons.append("needs at least 3 scam examples and 3 legitimate look-alikes")
    try:
        for text in pos:
            if not finds(compiled, text): reasons.append("misses a scam example: " + text[:40])
        for text in neg + common_negatives:
            if finds(compiled, text): reasons.append("matches a legitimate text: " + text[:40])
        start = time.perf_counter()
        for text in benign_timing_texts: finds(compiled, text)
        per = (time.perf_counter() - start) * 1000 / max(1, len(benign_timing_texts))
        if per > MAX_RULE_MS: reasons.append(f"too slow ({per:.2f} ms per text)")
    except TooSlow: reasons.append("too slow: the match hit the step limit")
    return not reasons, reasons

def timing_texts(common_negatives):
    base = " ".join(common_negatives) or "hello"
    return [(base * 3)[i:i + 500] for i in range(0, 3000, 250)][:12]

def load_rules():
    base = json.loads((HERE / "base-rules.json").read_text(encoding="utf-8"))["rules"]
    originals = [json.loads(p.read_text(encoding="utf-8")) for p in sorted((HERE / "rules").glob("*.json"))]
    return base, originals

def build_rules(data_version, log=print):
    base, originals = load_rules()
    common = [l for l in (HERE / "common-negatives.txt").read_text(encoding="utf-8").splitlines() if l.strip()]
    texts = timing_texts(common)
    published, report = [], {"base": len(base), "accepted": [], "rejected": {}}
    for rule in base:
        try: compile_rule(rule["pattern"])
        except Exception as error: raise SystemExit(f"shipped base rule {rule['id']} does not compile: {error}")
        published.append({"id": rule["id"], "category": rule["category"], "pattern": rule["pattern"]})
    for rule in originals:
        ok, why = gate_rule(rule, common, texts)
        if ok: published.append({"id": rule["id"], "category": rule["category"], "pattern": rule["pattern"]}); report["accepted"].append(rule["id"])
        else: report["rejected"][rule["id"]] = why; log(f"SMS rule {rule['id']} not published: {'; '.join(why)}")
    # total runtime budget over every published rule
    compiled = [compile_rule(r["pattern"]) for r in published]
    start = time.perf_counter()
    for text in texts:
        for c in compiled: finds(c, text)
    total = (time.perf_counter() - start) * 1000 / max(1, len(texts))
    report["ms_per_text"] = round(total, 2)
    if total > MAX_TOTAL_MS: raise SystemExit(f"published SMS rules exceed the runtime budget ({total:.1f} ms per text)")
    document = {"format": "mybloxx-sms-rules", "version": 1, "dataVersion": data_version, "rules": published, "probes": texts[:10]}
    return document, report

# ---- phishing URLs ---------------------------------------------------------------------------------------------------------------------------
def normalize_url(raw):
    """The one canonical form both the build and the phone use: no scheme, lowercase host, no fragment, no credentials."""
    raw = raw.strip()
    if not raw.isascii() or not re.fullmatch(r"[!-~]{10,1500}", raw) or any(c in raw for c in '\\<>"'): return None
    try:
        parsed = urlsplit(raw); host = parsed.hostname; port = parsed.port
    except ValueError: return None
    if parsed.scheme not in {"http", "https"} or not host or "." not in host or parsed.username is not None or parsed.password is not None or port == 0: return None
    if not re.fullmatch(r"[A-Za-z0-9.-]+(?::\d{1,5})?", parsed.netloc): return None
    path = parsed.path or "/"
    return host.lower() + (f":{port}" if port and port not in (80, 443) else "") + path + (("?" + parsed.query) if parsed.query else "")

def parse_url_feed(text): return {u for u in (normalize_url(l) for l in text.splitlines()) if u}

def build_urls(state, fetch, now, log=print):
    """OpenPhish (used with the owner's permission, converted to MYbloXX's own list) plus the maintainer's extra list, deduplicated across sources."""
    path = state["dir"] / "urls" / "openphish.txt"; sources = {}
    try:
        urls = parse_url_feed(fetch(OPENPHISH))
        if len(urls) < 10: raise ValueError("fewer than ten usable links")
        if path.exists() and len(urls) * 3 < len(path.read_text().splitlines()): raise ValueError("feed shrank by more than two thirds; rejected")
        F.atomic_write(path, ("\n".join(sorted(urls)) + "\n").encode()); sources["OpenPhish"] = {"status": "updated", "count": len(urls)}
    except Exception as error:
        log(f"OpenPhish: refresh failed; retained last good data ({error})")
        sources["OpenPhish"] = {"status": "failed-kept-last", "error": str(error)[:120]}
    merged = set()
    if path.exists(): merged |= {l for l in path.read_text().splitlines() if l}
    extra = HERE / "urls-extra.txt"
    if extra.exists(): merged |= parse_url_feed(extra.read_text(encoding="utf-8"))
    return merged, sources

def url_artifact(urls, data_version):
    lines = sorted(urls)
    return (f"MYSU1 {data_version} {len(lines)}\n" + "\n".join(lines) + "\n").encode()

# ---- Simply Filter, as research leads only -------------------------------------------------------------------------------------------------
def simply_leads(state, fetch, log=print):
    """Compares Simply Filter's current junk rules with the ones seen before. Nothing is copied: only the count and fingerprints of new rules
    are kept, so a person (or a later authoring pass) can read the upstream change and write an original rule."""
    seen_path = state["dir"] / "simply-seen.json"
    seen = set(json.loads(seen_path.read_text())) if seen_path.exists() else None
    try:
        data = json.loads(fetch(SIMPLY))
        current = {hashlib.sha256(r["text"].encode()).hexdigest() for r in data["filters"]
                   if r.get("type") == "deny" and r.get("folder") == "junk" and isinstance(r.get("text"), str)}
    except Exception as error:
        log(f"Simply Filter lead check failed: {error}"); return {"status": "failed", "new": 0}
    new = 0 if seen is None else len(current - seen)
    F.atomic_write(seen_path, json.dumps(sorted(current | (seen or set()))).encode())
    return {"status": "checked", "new": new, "total": len(current), "first_run": seen is None}
