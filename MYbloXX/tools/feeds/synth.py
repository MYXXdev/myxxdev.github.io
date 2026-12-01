import difflib, hashlib, json, os, re, sys, urllib.request
from pathlib import Path
import content as C

HERE = Path(__file__).resolve().parent
ENTRIES = HERE / "data" / "entries"
MODEL = "openai/gpt-4o-mini"
ADVISORIES = ["https://www.ic3.gov/PSA/RSS", "https://www.malwarebytes.com/blog/feed/index.xml", "https://www.bleepingcomputer.com/feed/", "https://krebsonsecurity.com/feed/", "https://www.ncsc.gov.uk/api/1/services/v1/all-rss-feed.xml"]
SCAM_WORDS = re.compile(r"smish|sms|text message|texting|phish|scam|fraud|impersonat|fake", re.I)
INBOX = HERE / "data" / "pending"
MAX_LEADS, MAX_NEW = 8, 6
PROMPT = """You maintain a text-message content-pattern filter. Below are change signals: descriptions from public
advisories and the text of recently changed upstream patterns, used only to learn which behaviours are being caught.
Write ORIGINAL entries for behaviours our existing entries do not cover. Do not reuse any signal's wording or regex
structure. Return only JSON:
{"rules":[{"id":"auto-<short-slug>","category":"junk","languages":["en"],
"pattern":"<ICU regex, case-insensitive, built from lookaheads for the behaviour>","positives":[3+ invented examples],
"negatives":[3+ invented look-alike examples]}]}
Existing ids: %s
Signals:
%s"""

def get(url, headers=None, data=None):
    req = urllib.request.Request(url, data=data, headers={"User-Agent": "MYbloXX-feeds", **(headers or {})})
    with urllib.request.urlopen(req, timeout=120) as r: return r.read(8 * 1024 * 1024).decode("utf-8", "replace")

def collect_signals(fetch, state_dir, log=print):
    leads, upstream = [], []
    seen_path = Path(state_dir) / "signal-seen.json"
    seen = set(json.loads(seen_path.read_text())) if seen_path.exists() else set()
    simulate = int(os.environ.get("FEED_SIMULATE_NEW_UPSTREAM", "0") or 0)
    try:
        data = json.loads(fetch(C.UPSTREAM_B))
        rules = [r["text"] for r in data["filters"] if r.get("type") == "deny" and r.get("folder") == "junk" and isinstance(r.get("text"), str)]
        upstream.extend(rules)
        for i, text in enumerate(rules):
            key = hashlib.sha256(text.encode()).hexdigest()
            if (key not in seen and not (simulate and not seen_path.exists())) or i >= len(rules) - simulate: leads.append(("pattern", text[:600], key))
    except Exception as error: log(f"upstream signal unavailable: {error}")
    for url in ADVISORIES:
        try:
            for item in re.findall(r"<item>(.*?)</item>", fetch(url), re.S)[:10]:
                title = re.sub(r"<[^>]+>|<!\[CDATA\[|\]\]>", "", (re.search(r"<title>(.*?)</title>", item, re.S) or [0, ""])[1]).strip()
                desc = re.sub(r"<[^>]+>|<!\[CDATA\[|\]\]>", " ", (re.search(r"<description>(.*?)</description>", item, re.S) or [0, ""])[1])
                key = hashlib.sha256((url + title).encode()).hexdigest()
                if title and key not in seen and SCAM_WORDS.search(title + " " + desc): leads.append(("advisory", (title + ": " + " ".join(desc.split()))[:600], key))
        except Exception as error: log(f"advisory feed unavailable: {error}")
    return leads, upstream

def too_close(entry, upstream):
    for text in upstream:
        if entry["pattern"].strip() == text.strip(): return "identical to an upstream pattern"
        if len(text) > 20 and difflib.SequenceMatcher(None, entry["pattern"], text).quick_ratio() > 0.8 \
                and difflib.SequenceMatcher(None, entry["pattern"], text).ratio() > 0.6: return "too close to an upstream pattern"
    up = set(t.strip().lower() for t in upstream)
    for ex in entry.get("positives", []) + entry.get("negatives", []):
        if ex.strip().lower() in up: return "reuses an upstream text"
    return None

def model_call(prompt, key):
    body = json.dumps({"model": MODEL, "max_tokens": 6000, "messages": [{"role": "user", "content": prompt}]}).encode()
    out = json.loads(get("https://models.github.ai/inference/chat/completions",
                          {"Authorization": f"Bearer {key}", "Content-Type": "application/json", "X-GitHub-Api-Version": "2022-11-28"}, body))
    return out["choices"][0]["message"]["content"]

def take_pending(ids, upstream, baseline, samples):
    out = {"written": [], "rejected": {}}
    if not INBOX.exists(): return out
    for path in sorted(INBOX.glob("*.json")):
        try: entry = json.loads(path.read_text(encoding="utf-8")); rid = str(entry.get("id", ""))
        except Exception: out["rejected"][path.name] = ["not valid JSON"]; continue
        why = None if re.fullmatch(r"auto-[a-z0-9-]{3,40}", rid) and rid not in ids else "bad or duplicate id"
        why = why or too_close(entry, upstream)
        ok, reasons = (False, [why]) if why else C.evaluate(entry, baseline, samples)
        if not ok: out["rejected"][rid or path.name] = reasons; continue
        (ENTRIES / f"{rid}.json").write_text(json.dumps(entry, indent=1, ensure_ascii=False) + "\n", encoding="utf-8"); path.unlink(); ids.add(rid); out["written"].append(rid)
    return out

def author(state_dir, fetch=get, model=model_call, key=None, log=print):
    leads, upstream = collect_signals(fetch, state_dir)
    report = {"leads": len(leads), "written": [], "rejected": {},
              "lead_kinds": {"upstream patterns": sum(k == "pattern" for k, _, _ in leads), "advisories": sum(k == "advisory" for k, _, _ in leads)},
              "advisory_titles": [t.split(":")[0][:90] for k, t, _ in leads if k == "advisory"][:6]}
    seen_path = Path(state_dir) / "signal-seen.json"
    first = not seen_path.exists()
    seen = set(json.loads(seen_path.read_text())) if not first else set()
    first = first and not os.environ.get("FEED_SIMULATE_NEW_UPSTREAM")
    base0, extra0 = C.load_entries(); ids0 = {e["id"] for e in base0 + extra0}
    baseline0 = [l for l in (C.HERE / "negatives.txt").read_text(encoding="utf-8").splitlines() if l.strip()]
    report["inbox"] = take_pending(ids0, upstream, baseline0, C.timing_samples(baseline0))
    report["written"] += report["inbox"]["written"]
    if first:
        seen_path.write_text(json.dumps(sorted(k for _, _, k in leads))); report["first_run"] = True; return report
    if not leads: return report
    if not key: report["status"] = "no model key: leads kept for the next run"; return report
    base, extra = C.load_entries()
    ids = {e["id"] for e in base + extra}
    text = model(PROMPT % (", ".join(sorted(ids)), "\n".join(f"- [{k}] {t}" for k, t, _ in leads[:MAX_LEADS])), key)
    try: proposed = json.loads(text[text.index("{"):text.rindex("}") + 1])["rules"][:MAX_NEW]
    except Exception: report["status"] = "model reply was not usable; leads kept"; return report
    baseline = [l for l in (C.HERE / "negatives.txt").read_text(encoding="utf-8").splitlines() if l.strip()]
    samples = C.timing_samples(baseline)
    for entry in proposed:
        rid = str(entry.get("id", ""))
        if not re.fullmatch(r"auto-[a-z0-9-]{3,40}", rid) or rid in ids: report["rejected"][rid or "?"] = ["bad or duplicate id"]; continue
        why = too_close(entry, upstream)
        if why: report["rejected"][rid] = [why]; continue
        ok, reasons = C.evaluate(entry, baseline, samples)
        if not ok: report["rejected"][rid] = reasons; continue
        keep = {k: entry[k] for k in ("id", "category", "languages", "pattern", "positives", "negatives") if k in entry}
        (ENTRIES / f"{rid}.json").write_text(json.dumps(keep, indent=1, ensure_ascii=False) + "\n", encoding="utf-8"); ids.add(rid); report["written"].append(rid)
    seen_path.write_text(json.dumps(sorted(seen | {k for _, _, k in leads[:MAX_LEADS]})))
    return report

if __name__ == "__main__":
    state = sys.argv[1]; Path(state).mkdir(parents=True, exist_ok=True)
    print(json.dumps(author(state, key=os.environ.get("GITHUB_TOKEN", "").strip() or None), indent=1))
