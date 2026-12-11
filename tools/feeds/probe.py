"""Connectivity probe for a rehearsal: what the FTC API and the advisory feeds actually return from this network. Prints no secrets."""
import json, os, re, sys, time, urllib.request, urllib.error
from urllib.parse import urlencode

def get(url, ua="MYbloXX-feeds"):
    req = urllib.request.Request(url, headers={"User-Agent": ua})
    try:
        with urllib.request.urlopen(req, timeout=60) as r: return r.status, dict(r.headers), r.read(2_000_000).decode("utf-8", "replace")
    except urllib.error.HTTPError as e: return e.code, dict(e.headers), e.read(2000).decode("utf-8", "replace")
    except Exception as e: return 0, {}, str(e)[:100]

key = os.environ.get("FTC_API_KEY", "").strip() or "DEMO_KEY"
print("FTC key:", "configured" if key != "DEMO_KEY" else "DEMO_KEY (shared, heavily rate limited)")
base = "https://api.ftc.gov/v0/dnc-complaints?"
for label, q in (("latest 3", {"items_per_page": 3}),
                 ("one hour, 3 days ago", {"items_per_page": 3, "created_date_from": '"%s"' % time.strftime("%Y-%m-%d 12:00:00", time.gmtime(time.time() - 3 * 86400)),
                                           "created_date_to": '"%s"' % time.strftime("%Y-%m-%d 13:00:00", time.gmtime(time.time() - 3 * 86400))})):
    status, headers, body = get(base + urlencode({"api_key": key, **q}))
    remaining = {k: v for k, v in headers.items() if "ratelimit" in k.lower()}
    try:
        data = json.loads(body); rows = data.get("data") or []
        info = f"{len(rows)} rows; fields {sorted((rows[0].get('attributes') or {}))[:10] if rows else '-'}; created/violation {[((r.get('attributes') or {}).get('created-date'), (r.get('attributes') or {}).get('violation-date')) for r in rows[:3]]}; meta {str(data.get('meta'))[:120]}; keys {list(data)[:5]}"
    except Exception: info = "not JSON: " + body[:120].replace(key, "***")
    print(f"FTC [{label}]: HTTP {status} {remaining} {info}")
BROWSER = "Mozilla/5.0 (compatible; MYbloXX-feeds; +https://github.com/MYXXdev)"
for url in ("https://www.consumer.ftc.gov/blog/gd-rss.xml", "https://www.ftc.gov/feeds/press-release-consumer-protection.xml", "https://www.ic3.gov/PSA/RSS",
            "https://www.scamwatch.gov.au/rss", "https://krebsonsecurity.com/feed/", "https://www.bleepingcomputer.com/feed/", "https://www.malwarebytes.com/blog/feed/index.xml",
            "https://www.cisa.gov/news.xml", "https://www.ncsc.gov.uk/api/1/services/v1/all-rss-feed.xml", "https://www.fbi.gov/feeds/fbi-in-the-news/rss.xml",
            "https://www.bbb.org/api/rss/scamtracker", "https://consumer.ftc.gov/blog/gd-rss.xml"):
    for ua in ("MYbloXX-feeds", BROWSER):
        status, headers, body = get(url, ua)
        print(f"advisory {url} [{'browser-like agent' if ua == BROWSER else 'plain agent'}]: HTTP {status} {headers.get('Content-Type', '')[:28]} items={len(re.findall(r'<item[ >]|<entry[ >]', body))}")
        if status == 200: break
