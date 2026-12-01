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

def parse_us2(text):
    for entry in json.loads(text)["numbers"]:
        roles = {e.get("complaint_role") for e in entry.get("evidence", [])}
        reviewed = any(e.get("source_id") == "maintainer_review" for e in entry.get("evidence", []))
        if "caller_id" in roles or (entry["type"] != "sms_spam" and (reviewed or "callback_business" not in roles)):
            yield entry["number"]

def parse_fr1(text):
    for line in text.splitlines():
        row = json.loads(line); score = SCORE.fullmatch(row["name"])
        if score and int(score[1]) > 50 and int(score[2]) >= 3: yield normalize(row["pattern"], "+33", r"[1-9]\d{8}")

def parse_de1(text):
    for row in csv.reader(io.StringIO(text)):
        if len(row) >= 2 and row[1].startswith(("spam", "scam")) and row[0].startswith("+"): yield re.sub(r"[(). -]", "", row[0])

def fcc_url(today=None):
    cutoff = (today or date.today()) - timedelta(days=45)
    query = {"$select": "caller_id_number", "$group": "caller_id_number", "$order": "caller_id_number",
             "$where": f"issue_date >= '{cutoff}T00:00:00.000' AND caller_id_number IS NOT NULL", "$limit": 100000}
    return "https://opendata.fcc.gov/resource/vakf-fz8e.csv?" + urlencode(query)

def fcc_history_url(today=None):
    query = {"$select": "caller_id_number", "$group": "caller_id_number", "$order": "caller_id_number",
             "$where": "caller_id_number IS NOT NULL", "$limit": 5000000}
    return "https://opendata.fcc.gov/resource/vakf-fz8e.csv?" + urlencode(query)

SOURCES = {
    "FTC": (1, "ftc:", None, "allowed"),
    "FCC": (1, fcc_url, lambda t: (nanp(r["caller_id_number"]) for r in table(t, "caller_id_number")), "allowed"),
    "FCC-History": (30, fcc_history_url, lambda t: (nanp(r["caller_id_number"]) for r in table(t, "caller_id_number")), "allowed"),
    "DE1": (7, GITHUB + "Oros42/phone-blacklist/master/blacklist.csv", parse_de1, "allowed"),
    "Colombia": (7, GITHUB + "jhonsu01/OpenCallShield/main/spam_numbers.json",
        lambda t: (normalize(r["number"], "+57", r"(?:3\d{9}|60[1-8]\d{7})") for r in json.loads(t)["numbers"] if r.get("tag") != "example"), "pending"),
    "US2": (7, GITHUB + "SysAdminDoc/CallShield/master/data/spam_numbers.json", parse_us2, "pending"),
    "US3": (1, "https://linelayerapp.com/data/reported-numbers/reported-numbers-merged.csv",
        lambda t: (nanp(r["number"]) for r in table(t, "number", "ftc_reports") if int(r["ftc_reports"] or 0) > 0), "pending"),
    "FR1": (1, "https://app.saracroche.org/storage/fr-collaborative.jsonl", parse_fr1, "pending"),
    "ES1": (1, "https://nocall.io/datos/numeros-spam-es.csv",
        lambda t: (normalize(r["phone_number"], "+34", r"[5-9]\d{8}") for r in table(t, "phone_number")), "pending"),
    "Chile": (7, GITHUB + "racuna/SpamChile/main/ChileSpam.csv",
        lambda t: (normalize(r["PhoneNumber"], "+56", r"[2-9]\d{8}") for r in table(t, "PhoneNumber", "name") if "sms" not in r["name"].lower()), "pending"),
    "Turkey": (7, GITHUB + "symbuzzer/Turkish-Spam-Numbers/main/SpamBlocker.csv",
        lambda t: (normalize(r["number"], "+90", r"[2-9]\d{9}") for r in table(t, "number")), "pending"),
    "Paraguay": (7, "https://listahu.org/descargar/csv",
        lambda t: (normalize(r["Numero"], "+595", r"[2-9]\d{7,8}") for r in table(t, "Numero", "Tipo") if r["Tipo"] in {"Estafa", "Extorsión"}), "pending"),
}

OPTIONS = {
    "FCC": {"cumulative": True},
    "FCC-History": {"cumulative": True, "tier": "reported", "seed_only": True},
    "FTC": {"cumulative": True, "tier": "reported"},
    "US3": {"cumulative": True, "tier": "reported"},
}
FTC_URL = "https://api.ftc.gov/v0/dnc-complaints"
FTC_MAX_REQUESTS = 900
FTC_SLICE = 6 * 3600

FTC_STAMP = re.compile(r"\d{4}-\d\d-\d\d \d\d:\d\d:\d\d")
FTC_LAST = {}

def _ts(t): return time.strftime("%Y-%m-%d %H:%M:%S", time.gmtime(t))

def ftc_pages(fetch, key, since, until, max_requests=FTC_MAX_REQUESTS):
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
                if not requests: raise
                complete = False; break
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

LOOKUP_URL = "https://phoneblock.net/phoneblock/api/blocklist"

def parse_feed(spec, text):
    if spec[2] is None: return {n for n in text if n and E164.fullmatch(n)}
    entries = {n for n in spec[2](text) if n and E164.fullmatch(n)}
    if not entries: raise ValueError("Feed was empty or unrecognized")
    return entries

def apply_lookup(old, payload):
    version = payload["version"]
    if type(version) is not int or (old and version < old["version"]): raise ValueError("Unexpected lookup version")
    changes = payload["numbers"]
    if not isinstance(changes, list): raise ValueError("Unexpected lookup records")
    entries = set(old["numbers"]) if old else set(); legit = set(old.get("legit", [])) if old else set()
    for row in changes:
        phone, votes = row["phone"], row["votes"]
        if type(votes) is not int or not isinstance(phone, str): raise ValueError("Unexpected lookup number record")
        if E164.fullmatch(phone):
            if votes > 0 and row.get("rating") != "A_LEGITIMATE": entries.add(phone); legit.discard(phone)
            else: entries.discard(phone); legit.add(phone)
    if not old and not entries: raise ValueError("Unexpected empty initial lookup snapshot")
    key = lambda n: int(n[1:])
    return {"version": version, "numbers": sorted(entries, key=key), "legit": sorted(legit, key=key)}


def ftc_read(fetch, key, watermark, first_days=3):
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
