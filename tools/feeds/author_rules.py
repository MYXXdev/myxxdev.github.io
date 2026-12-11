"""Turns new scam tactics into original MYbloXX SMS rules and publishes the ones that pass every gate. No person is in the loop.

Leads: Simply Filter's GitHub changes (read only as research: what scam behaviour is being caught) and public scam advisories. A model is asked to
describe the behaviour and write a NEW rule with scam examples and legitimate look-alikes it invented itself. The result is kept only if it
  * is not a copy of anything upstream (exact pattern, or any example text, or a close lookalike of an upstream pattern), and
  * passes the same detection, legitimate-message and runtime gates the shipped rules pass (sms.gate_rule), and
  * does not collide with an existing rule id.
Passing rules are written to sms/rules/auto-*.json; the build then ships them. Failures are reported with reasons and nothing is written."""
import difflib, hashlib, json, os, re, sys, urllib.request
from pathlib import Path
import sms as SMS

HERE = Path(__file__).resolve().parent
RULES = HERE / "sms" / "rules"
MODEL = "claude-sonnet-5-5"
ADVISORIES = ["https://www.ic3.gov/PSA/RSS", "https://www.malwarebytes.com/blog/feed/index.xml", "https://www.bleepingcomputer.com/feed/", "https://krebsonsecurity.com/feed/", "https://www.ncsc.gov.uk/api/1/services/v1/all-rss-feed.xml"]
# The FTC's own feeds answer 404/403 to GitHub's network (verified in a rehearsal), so these public feeds are used instead. Only items about text-message
# or phishing scams become leads.
SCAM_WORDS = re.compile(r"smish|sms|text message|texting|phish|scam|fraud|impersonat|fake", re.I)
INBOX = HERE / "sms" / "inbox"      # rules written by an authoring agent without an API key (e.g. a scheduled Claude task); same gates as the model path
MAX_LEADS, MAX_NEW_RULES = 8, 6
PROMPT = """You maintain an SMS junk-message filter. Below are research leads about scam tactics: descriptions from public advisories and the
text of recently added rules from another filter, used only to learn which behaviours are being caught.
Write ORIGINAL rules for tactics our existing rules do not cover. Do not reuse any lead's wording or regex structure. Return only JSON:
{"rules":[{"id":"auto-<short-slug>","category":"junk","tactic":"<one sentence on the scam behaviour>","languages":["en"],
"pattern":"<ICU regex, case-insensitive, built from lookaheads for the behaviour>","positives":[3+ invented scam texts],
"negatives":[3+ invented legitimate texts that look similar]}]}
Existing rule ids: %s
Leads:
%s"""

def get(url, headers=None, data=None):
    req = urllib.request.Request(url, data=data, headers={"User-Agent": "MYbloXX-feeds", **(headers or {})})
    with urllib.request.urlopen(req, timeout=120) as r: return r.read(8 * 1024 * 1024).decode("utf-8", "replace")

def collect_leads(fetch, state_dir, log=print):
    """New upstream rules (not seen before) and advisory titles/summaries. Returns (leads, upstream_texts)."""
    leads, upstream = [], []
    seen_path = Path(state_dir) / "author-seen.json"
    seen = set(json.loads(seen_path.read_text())) if seen_path.exists() else set()
    simulate = int(os.environ.get("FEED_SIMULATE_NEW_UPSTREAM", "0") or 0)       # rehearsal only: treat the newest N upstream rules as just published
    try:
        data = json.loads(fetch(SMS.SIMPLY))
        for r in data["filters"]:
            if r.get("type") == "deny" and r.get("folder") == "junk" and isinstance(r.get("text"), str):
                upstream.append(r["text"]); key = hashlib.sha256(r["text"].encode()).hexdigest()
        rules = [r["text"] for r in data["filters"] if r.get("type") == "deny" and r.get("folder") == "junk" and isinstance(r.get("text"), str)]
        for i, text in enumerate(rules):
            key = hashlib.sha256(text.encode()).hexdigest()
            if (key not in seen and not (simulate and not seen_path.exists())) or i >= len(rules) - simulate: leads.append(("rule", text[:600], key))
    except Exception as error: log(f"Simply Filter leads unavailable: {error}")
    for url in ADVISORIES:
        try:
            for item in re.findall(r"<item>(.*?)</item>", fetch(url), re.S)[:10]:
                title = re.sub(r"<[^>]+>|<!\[CDATA\[|\]\]>", "", (re.search(r"<title>(.*?)</title>", item, re.S) or [0, ""])[1]).strip()
                desc = re.sub(r"<[^>]+>|<!\[CDATA\[|\]\]>", " ", (re.search(r"<description>(.*?)</description>", item, re.S) or [0, ""])[1])
                key = hashlib.sha256((url + title).encode()).hexdigest()
                if title and key not in seen and SCAM_WORDS.search(title + " " + desc): leads.append(("advisory", (title + ": " + " ".join(desc.split()))[:600], key))
        except Exception as error: log(f"advisory feed unavailable: {error}")
    return leads, upstream

def copied(rule, upstream):
    """True when a rule is a copy or near copy of an upstream pattern or reuses an upstream example text."""
    for text in upstream:
        if rule["pattern"].strip() == text.strip(): return "identical to an upstream pattern"
        if len(text) > 20 and difflib.SequenceMatcher(None, rule["pattern"], text).quick_ratio() > 0.8 \
                and difflib.SequenceMatcher(None, rule["pattern"], text).ratio() > 0.6: return "too close to an upstream pattern"
    up = set(t.strip().lower() for t in upstream)
    for ex in rule.get("positives", []) + rule.get("negatives", []):
        if ex.strip().lower() in up: return "reuses an upstream text"
    return None

def model_call(prompt, key):
    body = json.dumps({"model": MODEL, "max_tokens": 6000, "messages": [{"role": "user", "content": prompt}]}).encode()
    out = json.loads(get("https://api.anthropic.com/v1/messages", {"x-api-key": key, "anthropic-version": "2023-06-01", "content-type": "application/json"}, body))
    return "".join(b.get("text", "") for b in out["content"])

def take_inbox(ids, upstream, common, timing):
    """Rules dropped in sms/inbox by an authoring agent: same originality check and gates as the model path. Passing rules move to sms/rules."""
    out = {"written": [], "rejected": {}}
    if not INBOX.exists(): return out
    for path in sorted(INBOX.glob("*.json")):
        try: rule = json.loads(path.read_text(encoding="utf-8")); rid = str(rule.get("id", ""))
        except Exception: out["rejected"][path.name] = ["not valid JSON"]; continue
        why = None if re.fullmatch(r"auto-[a-z0-9-]{3,40}", rid) and rid not in ids else "bad or duplicate id"
        why = why or copied(rule, upstream)
        ok, reasons = (False, [why]) if why else SMS.gate_rule(rule, common, timing)
        if not ok: out["rejected"][rid or path.name] = reasons; continue
        (RULES / f"{rid}.json").write_text(json.dumps(rule, indent=1, ensure_ascii=False) + "\n", encoding="utf-8"); path.unlink(); ids.add(rid); out["written"].append(rid)
    return out

def author(state_dir, fetch=get, model=model_call, key=None, log=print):
    leads, upstream = collect_leads(fetch, state_dir)
    report = {"leads": len(leads), "written": [], "rejected": {},
              "lead_kinds": {"upstream rules": sum(k == "rule" for k, _, _ in leads), "advisories": sum(k == "advisory" for k, _, _ in leads)},
              "advisory_titles": [t.split(":")[0][:90] for k, t, _ in leads if k == "advisory"][:6]}
    seen_path = Path(state_dir) / "author-seen.json"
    first = not seen_path.exists()
    seen = set(json.loads(seen_path.read_text())) if not first else set()
    first = first and not os.environ.get("FEED_SIMULATE_NEW_UPSTREAM")
    base0, originals0 = SMS.load_rules(); ids0 = {r["id"] for r in base0 + originals0}
    common0 = [l for l in (SMS.HERE / "common-negatives.txt").read_text(encoding="utf-8").splitlines() if l.strip()]
    report["inbox"] = take_inbox(ids0, upstream, common0, SMS.timing_texts(common0))
    report["written"] += report["inbox"]["written"]
    if first:        # the very first run learns what already exists; only later changes are leads
        seen_path.write_text(json.dumps(sorted(k for _, _, k in leads))); report["first_run"] = True; return report
    if not leads: return report
    if not key: report["status"] = "no model key: leads kept for the next run"; return report
    base, originals = SMS.load_rules()
    ids = {r["id"] for r in base + originals}
    text = model(PROMPT % (", ".join(sorted(ids)), "\n".join(f"- [{k}] {t}" for k, t, _ in leads[:MAX_LEADS])), key)
    try: proposed = json.loads(text[text.index("{"):text.rindex("}") + 1])["rules"][:MAX_NEW_RULES]
    except Exception: report["status"] = "model reply was not usable; leads kept"; return report
    common = [l for l in (SMS.HERE / "common-negatives.txt").read_text(encoding="utf-8").splitlines() if l.strip()]
    timing = SMS.timing_texts(common)
    for rule in proposed:
        rid = str(rule.get("id", ""))
        if not re.fullmatch(r"auto-[a-z0-9-]{3,40}", rid) or rid in ids: report["rejected"][rid or "?"] = ["bad or duplicate id"]; continue
        why = copied(rule, upstream)
        if why: report["rejected"][rid] = [why]; continue
        ok, reasons = SMS.gate_rule(rule, common, timing)
        if not ok: report["rejected"][rid] = reasons; continue
        keep = {k: rule[k] for k in ("id", "category", "tactic", "languages", "pattern", "positives", "negatives") if k in rule}
        (RULES / f"{rid}.json").write_text(json.dumps(keep, indent=1, ensure_ascii=False) + "\n", encoding="utf-8"); ids.add(rid); report["written"].append(rid)
    seen_path.write_text(json.dumps(sorted(seen | {k for _, _, k in leads[:MAX_LEADS]})))      # leads that were not handled stay for the next run
    return report

if __name__ == "__main__":
    state = sys.argv[1]; Path(state).mkdir(parents=True, exist_ok=True)
    print(json.dumps(author(state, key=os.environ.get("ANTHROPIC_API_KEY", "").strip() or None), indent=1))
