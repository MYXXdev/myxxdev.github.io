"""Caller sources. Ported from the MYbloXX Caller Updater (dedupe, per-source intervals, validation) to run in the cloud build.

`distribution` is each source's own permission to ship its numbers inside the public caller artifact:
  "allowed"  - the source's license or the owner's grant lets us redistribute (attribution is listed in NOTICE.md)
  "pending"  - terms are unclear, copyleft or non-commercial; the source is still fetched and health-checked so the connector stays ready,
               but none of its numbers go into a published artifact until someone flips this to "allowed" here
Changing a flag is the only step needed to start (or stop) shipping a source."""
import time, csv, io, json, re
from datetime import date, timedelta
from urllib.parse import urlencode

E164 = re.compile(r"\+[1-9][0-9]{7,14}")
SCORE = re.compile(r"Spam(?: potentiel)? à (\d+)% sur (\d+) signalements")
GITHUB = "https://raw.githubusercontent.com/"

def table(text, *fields):
    rows = csv.DictReader(io.StringIO(text))
    if not set(fields).issubset(rows.fieldnames or ()): raise ValueError("Unexpected CSV columns")
    return rows

def normalize(value, prefix, national):
    if not re.fullmatch(r"\+?[0-9(). -]+", value or ""): return None
    digits = re.sub(r"\D", "", value)
    if value.startswith("+"): formatted = "+" + digits
    elif digits.startswith("00"): formatted = "+" + digits[2:]
    elif re.fullmatch(national, digits): formatted = prefix + digits
    elif digits.startswith(prefix[1:]): formatted = "+" + digits
    else: return None
    return formatted if re.fullmatch(re.escape(prefix) + national, formatted) else None

def nanp(value):
    number = normalize(value, "+1", r"[2-9]\d{2}[2-9]\d{6}")
    if number and (number[3:5] == "11" or number[6:8] == "11" or re.fullmatch(r"\+1\d{3}55501\d{2}", number)): return None
    return number

def callshield(text):
    for entry in json.loads(text)["numbers"]:
        roles = {e.get("complaint_role") for e in entry.get("evidence", [])}
        reviewed = any(e.get("source_id") == "maintainer_review" for e in entry.get("evidence", []))
        if "caller_id" in roles or (entry["type"] != "sms_spam" and (reviewed or "callback_business" not in roles)):
            yield entry["number"]

def saracroche(text):
    for line in text.splitlines():
        row = json.loads(line); score = SCORE.fullmatch(row["name"])
        if score and int(score[1]) > 50 and int(score[2]) >= 3: yield normalize(row["pattern"], "+33", r"[1-9]\d{8}")

def oros(text):
    for row in csv.reader(io.StringIO(text)):
        if len(row) >= 2 and row[1].startswith(("spam", "scam")) and row[0].startswith("+"): yield re.sub(r"[(). -]", "", row[0])

def fcc_url(today=None):
    cutoff = (today or date.today()) - timedelta(days=45)
    query = {"$select": "caller_id_number", "$group": "caller_id_number", "$order": "caller_id_number",
             "$where": f"issue_date >= '{cutoff}T00:00:00.000' AND caller_id_number IS NOT NULL", "$limit": 100000}
    return "https://opendata.fcc.gov/resource/vakf-fz8e.csv?" + urlencode(query)

def fcc_history_url(today=None):
    """Every distinct caller-ID number the FCC dataset has ever listed. Used only to recognise which numbers of the starting master list are FCC
    history (seed_only), so they can stay in Reported Junk with a source that is eligible for the shared artifact."""
    query = {"$select": "caller_id_number", "$group": "caller_id_number", "$order": "caller_id_number",
             "$where": "caller_id_number IS NOT NULL", "$limit": 5000000}
    return "https://opendata.fcc.gov/resource/vakf-fz8e.csv?" + urlencode(query)

# name -> (refresh days, url or callable, parser, distribution, license note)
SOURCES = {
    "FTC": (1, "ftc:", None, "allowed", "US government public domain (FTC Do Not Call reported calls API); unverified consumer reports"),
    "FCC": (1, fcc_url, lambda t: (nanp(r["caller_id_number"]) for r in table(t, "caller_id_number")), "allowed", "US government open data"),
    "FCC-History": (30, fcc_history_url, lambda t: (nanp(r["caller_id_number"]) for r in table(t, "caller_id_number")), "allowed", "US government open data (historical archive)"),
    "Oros42": (7, GITHUB + "Oros42/phone-blacklist/master/blacklist.csv", oros, "allowed", "Unlicense"),
    "Colombia": (7, GITHUB + "jhonsu01/OpenCallShield/main/spam_numbers.json",
        lambda t: (normalize(r["number"], "+57", r"(?:3\d{9}|60[1-8]\d{7})") for r in json.loads(t)["numbers"] if r.get("tag") != "example"), "allowed", "MIT (OpenCallShield)"),
    "CallShield": (7, GITHUB + "SysAdminDoc/CallShield/master/data/spam_numbers.json", callshield, "pending", "MIT repository, but the file mixes sources including CC BY-NC-SA data"),
    "FTC-LineLayer": (1, "https://linelayerapp.com/data/reported-numbers/reported-numbers-merged.csv",
        lambda t: (nanp(r["number"]) for r in table(t, "number", "ftc_reports") if int(r["ftc_reports"] or 0) > 0), "pending", "FTC data is public; the LineLayer compilation has no stated terms"),
    "Saracroche": (1, "https://app.saracroche.org/storage/fr-collaborative.jsonl", saracroche, "pending", "CC BY-NC-SA 4.0 (non-commercial, share-alike)"),
    "NoCall-Spain": (1, "https://nocall.io/datos/numeros-spam-es.csv",
        lambda t: (normalize(r["phone_number"], "+34", r"[5-9]\d{8}") for r in table(t, "phone_number")), "pending", "no stated terms"),
    "Chile": (7, GITHUB + "racuna/SpamChile/main/ChileSpam.csv",
        lambda t: (normalize(r["PhoneNumber"], "+56", r"[2-9]\d{8}") for r in table(t, "PhoneNumber", "name") if "sms" not in r["name"].lower()), "pending", "GPL-2.0 (copyleft)"),
    "Turkey": (7, GITHUB + "symbuzzer/Turkish-Spam-Numbers/main/SpamBlocker.csv",
        lambda t: (normalize(r["number"], "+90", r"[2-9]\d{9}") for r in table(t, "number")), "pending", "GPL-3.0 (copyleft)"),
    "Paraguay": (7, "https://listahu.org/descargar/csv",
        lambda t: (normalize(r["Numero"], "+595", r"[2-9]\d{7,8}") for r in table(t, "Numero", "Tipo") if r["Tipo"] in {"Estafa", "Extorsión"}), "pending", "no stated terms"),
}

# Per-source behavior beyond the table above.
#   cumulative: the source publishes a rolling window (or a capped slice), so what it stops listing has aged out, not been corrected: its
#               snapshot only grows, and the older numbers stay as the history they are.
#   tier:       "reported" sources are unverified or historical reports; their numbers are labelled Reported Junk, never blocked unless the
#               person chose that. Anything else is junk.
OPTIONS = {
    "FCC": {"cumulative": True},
    "FCC-History": {"cumulative": True, "tier": "reported", "seed_only": True},
    "FTC": {"cumulative": True, "tier": "reported"},
    "FTC-LineLayer": {"cumulative": True, "tier": "reported"},
}
FTC_URL = "https://api.ftc.gov/v0/dnc-complaints"
FTC_MAX_REQUESTS = 900        # per run; the watermark only advances over fully read windows, so the next run continues where this one stopped
FTC_SLICE = 6 * 3600

FTC_STAMP = re.compile(r"\d{4}-\d\d-\d\d \d\d:\d\d:\d\d")
FTC_LAST = {}      # what the last FTC read saw, for the build report

def _ts(t): return time.strftime("%Y-%m-%d %H:%M:%S", time.gmtime(t))

def ftc_pages(fetch, key, since, until, max_requests=FTC_MAX_REQUESTS):
    """The FTC's own Do Not Call reported-calls API (public domain). Reads six-hour windows (the API returns at most 50 complaints per request),
    oldest first, and returns (numbers, watermark): the end of the last window that was read completely. Replaces the LineLayer compilation."""
    from calendar import timegm
    start = timegm(time.strptime(since, "%Y-%m-%d %H:%M:%S")); end = timegm(time.strptime(until, "%Y-%m-%d %H:%M:%S"))
    numbers, requests, mark = set(), 0, start
    FTC_LAST.clear(); FTC_LAST.update(requests=0, rows=0, keys="")
    while mark < end and requests < max_requests:
        hi = min(mark + FTC_SLICE, end); offset = 0; complete = True
        while True:
            if requests >= max_requests: complete = False; break
            query = urlencode({"api_key": key, "items_per_page": 50, "offset": offset, "created_date_from": f'"{_ts(mark)}"', "created_date_to": f'"{_ts(hi)}"'})
            try:
                payload = json.loads(fetch(FTC_URL + "?" + query))
                if not isinstance(payload, dict) or "data" not in payload: raise ValueError("FTC reply without data: " + str(payload)[:140])
                data = payload["data"] or []
            except Exception:
                if not requests: raise            # nothing read at all: a real failure, the last good data stays
                complete = False; break           # rate limit or outage part way: keep what was read, resume from the last full hour next time
            requests += 1; FTC_LAST.update(requests=requests, rows=FTC_LAST["rows"] + len(data))
            if data and not FTC_LAST["keys"]: FTC_LAST["keys"] = ",".join(sorted((data[0].get("attributes") or {}))[:12])
            for row in data:
                n = nanp((row.get("attributes") or {}).get("company-phone-number") or "")
                if n: numbers.add(n)
            if len(data) < 50: break
            offset += 50
        if not complete: break
        mark = hi
    return numbers, _ts(mark)

PHONEBLOCK_URL = "https://phoneblock.net/phoneblock/api/blocklist"
# PhoneBlock is separate from SOURCES on purpose: it needs the key, it is incremental, and it is gated by its own permission switch
# (tools/feeds/policy.json "phoneblock_in_release"), which stays false until PhoneBlock has agreed to distribution.

def parse_feed(spec, text):
    if spec[2] is None: return {n for n in text if n and E164.fullmatch(n)}
    entries = {n for n in spec[2](text) if n and E164.fullmatch(n)}
    if not entries: raise ValueError("Feed was empty or unrecognized")
    return entries

def apply_phoneblock(old, payload):
    """Port of the Caller Updater's incremental PhoneBlock step. `old` is {version, numbers, legit} or None. Returns the new snapshot:
    numbers are the active reports; legit are numbers PhoneBlock now rates legitimate or no longer reports (kept so a correction keeps
    overriding older entries on every later run, not just the run that learned it)."""
    version = payload["version"]
    if type(version) is not int or (old and version < old["version"]): raise ValueError("Unexpected PhoneBlock version")
    changes = payload["numbers"]
    if not isinstance(changes, list): raise ValueError("Unexpected PhoneBlock records")
    entries = set(old["numbers"]) if old else set(); legit = set(old.get("legit", [])) if old else set()
    for row in changes:
        phone, votes = row["phone"], row["votes"]
        if type(votes) is not int or not isinstance(phone, str): raise ValueError("Unexpected PhoneBlock number record")
        if E164.fullmatch(phone):
            if votes > 0 and row.get("rating") != "A_LEGITIMATE": entries.add(phone); legit.discard(phone)
            else: entries.discard(phone); legit.add(phone)
    if not old and not entries: raise ValueError("Unexpected empty initial PhoneBlock snapshot")
    key = lambda n: int(n[1:])
    return {"version": version, "numbers": sorted(entries, key=key), "legit": sorted(legit, key=key)}


def ftc_read(fetch, key, watermark, first_days=3):
    """Finds the newest valid complaint time the FTC has published (some records carry a malformed time and are ignored), then reads from the watermark
    up to that horizon. Returns (numbers, new watermark or None when nothing new)."""
    from calendar import timegm
    payload = json.loads(fetch(FTC_URL + "?" + urlencode({"api_key": key, "items_per_page": 50})))
    if not isinstance(payload, dict) or "data" not in payload: raise ValueError("FTC reply without data: " + str(payload)[:140])
    stamps = [a["created-date"] for a in ((r.get("attributes") or {}) for r in payload["data"]) if FTC_STAMP.fullmatch(a.get("created-date") or "")]
    first = {n for n in (nanp((r.get("attributes") or {}).get("company-phone-number") or "") for r in payload["data"]) if n}
    if not stamps: raise ValueError("the FTC returned no usable complaint times")
    horizon = max(stamps); end = timegm(time.strptime(horizon, "%Y-%m-%d %H:%M:%S")) + 1
    start = timegm(time.strptime(watermark, "%Y-%m-%d %H:%M:%S")) if watermark else end - first_days * 86400
    if start >= end: return first, None
    numbers, mark = ftc_pages(fetch, key, _ts(start), _ts(end))
    FTC_LAST["requests"] = FTC_LAST.get("requests", 0) + 1
    return numbers | first, mark
