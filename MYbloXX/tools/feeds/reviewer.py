import atexit, hashlib, json, os, re, subprocess, time, urllib.request
from pathlib import Path

DAILY_LIMIT = int(os.environ.get("MYB_REVIEW_DAILY", "12"))
RUN_LIMIT = int(os.environ.get("MYB_REVIEW_RUN", "4"))
MAX_EVIDENCE = 24
MAX_ITEM = 600
MAX_REPLY = 16 * 1024
QUEUE_MAX = 200
ROLES = ("sms", "pac", "callers")

_PHONE = re.compile(r"(?<![\w.])\+?\d[\d\s().-]{7,}\d")
_EMAIL = re.compile(r"[\w.+-]+@[\w-]+\.[\w.-]+")
_TOKEN = re.compile(r"\b[A-Za-z0-9+/_-]{32,}={0,2}\b")

def config_id():
    parts = [os.environ.get(k, "") for k in ("MYB_REVIEW_MODEL", "MYB_REVIEW_MODEL_SHA256", "MYB_REVIEW_CONFIG")]
    lock = os.environ.get("MYB_REVIEW_LOCK")
    if lock and os.path.exists(lock):
        try: parts.append(json.dumps(json.load(open(lock)), sort_keys=True))
        except Exception: pass
    return hashlib.sha256("\x1f".join(parts).encode()).hexdigest()[:16]

def secrets_in_env():
    return [v for k, v in os.environ.items() if re.search(r"KEY|TOKEN|SECRET|PASSWORD", k, re.I) and len(v) >= 8]

def public_only(text):
    if not isinstance(text, str) or not text.strip(): return "empty"
    if len(text) > MAX_ITEM: return "too long"
    if _PHONE.search(text): return "looks like a phone number"
    if _EMAIL.search(text): return "looks like an e-mail address"
    if _TOKEN.search(text): return "looks like a token or key"
    for secret in secrets_in_env():
        if secret in text: return "contains a configured secret"
    return None

def digest(role, evidence):
    return hashlib.sha256((role + "\x1e" + "\x1e".join(sorted(evidence))).encode()).hexdigest()

_STARTED = {}

class Backend:
    def __init__(self, state_dir, now=None, transport=None, log=print):
        self.dir = Path(state_dir) / "ai"; self.dir.mkdir(parents=True, exist_ok=True)
        self.now = now or time.time(); self.log = log; self.calls = 0
        self.endpoint = os.environ.get("MYB_REVIEW_ENDPOINT", "").strip(); self.transport = transport or self._http

    def _read(self, name, default):
        try: return json.loads((self.dir / name).read_text())
        except Exception: return default
    def _write(self, name, value):
        tmp = self.dir / (name + ".tmp"); tmp.write_text(json.dumps(value, sort_keys=True)); os.replace(tmp, self.dir / name)

    @property
    def cfg(self): return config_id()

    @property
    def available(self): return bool(self.endpoint) or bool(os.environ.get("MYB_REVIEW_LAUNCH")) or self.transport != self._http

    def _launch(self):
        port = os.environ.get("MYB_REVIEW_PORT", "8080")
        if _STARTED.get(port): self.endpoint = _STARTED[port]; return
        self.endpoint = f"http://127.0.0.1:{port}/v1/chat/completions"
        proc = subprocess.Popen(os.environ["MYB_REVIEW_LAUNCH"].replace("{port}", port), shell=True, stdout=open(self.dir / "server.log", "ab"), stderr=subprocess.STDOUT)
        atexit.register(lambda: proc.poll() is None and proc.terminate())
        deadline = time.time() + 900
        while time.time() < deadline:
            if proc.poll() is not None: raise RuntimeError("the local model did not start")
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{port}/v1/models", timeout=3).read(); _STARTED[port] = self.endpoint; return
            except Exception: time.sleep(3)
        proc.terminate(); raise RuntimeError("the local model took too long to start")

    def _today(self): return time.strftime("%Y-%m-%d", time.gmtime(self.now))
    def budget_left(self):
        used = self._read("budget.json", {})
        daily = used.get("used", 0) if used.get("day") == self._today() else 0
        return max(0, min(DAILY_LIMIT - daily, RUN_LIMIT - self.calls))
    def _spend(self):
        used = self._read("budget.json", {}); day = self._today()
        self._write("budget.json", {"day": day, "used": (used.get("used", 0) if used.get("day") == day else 0) + 1}); self.calls += 1

    def queue(self, role, evidence):
        assert role in ROLES
        queue = self._read("queue.json", []); have = {q["digest"] for q in queue}; refused = []; fresh = []
        for item in evidence:
            why = public_only(item)
            if why: refused.append(why); continue
            fresh.append(item.strip())
        if fresh:
            d = digest(role, fresh)
            if d not in have and f"{d}:{self.cfg}" not in self._read("cache.json", {}): queue.append({"digest": d, "role": role, "evidence": fresh[:MAX_EVIDENCE]})
        self._write("queue.json", queue[-QUEUE_MAX:])
        return len(fresh), refused

    def pending(self): return len(self._read("queue.json", []))

    def _http(self, prompt):
        if not self.endpoint and os.environ.get("MYB_REVIEW_LAUNCH"): self._launch()
        body = json.dumps({"model": os.environ.get("MYB_REVIEW_MODEL", "local"), "temperature": 0, "max_tokens": 3000,
                           "messages": [{"role": "user", "content": prompt}]}).encode()
        req = urllib.request.Request(self.endpoint, data=body, headers={"Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=1200) as r: out = json.loads(r.read(4 * 1024 * 1024))
        return out["choices"][0]["message"]["content"]

    def ask(self, role, evidence, make_prompt, validate):
        refusals = [public_only(e) for e in evidence]
        if any(refusals): return "refused", [r for r in refusals if r]
        evidence = [e.strip() for e in evidence][:MAX_EVIDENCE]; d = digest(role, evidence); slot = f"{d}:{self.cfg}"
        cache = self._read("cache.json", {})
        if slot in cache: return "cached", cache[slot]
        if not self.available: self.queue(role, evidence); return "no-backend", None
        if self.budget_left() <= 0: self.queue(role, evidence); return "budget", None
        self._spend()
        try: raw = self.transport(make_prompt(evidence))
        except Exception as error: self.queue(role, evidence); self.log(f"ai: backend unavailable ({str(error)[:100]}); queued"); return "unavailable", None
        value = parse_bounded(raw, validate)
        if value is None:
            self.log(f"ai: {role} reply was not usable; first 300 characters: {str(raw)[:300]!r}")
            return "bad-output", None
        cache[slot] = value
        for old in list(cache)[:-400]: cache.pop(old, None)
        self._write("cache.json", cache)
        self._write("queue.json", [q for q in self._read("queue.json", []) if q["digest"] != d])
        return "ok", value

    def drain(self, handlers):
        done = 0
        for item in list(self._read("queue.json", [])):
            if self.budget_left() <= 0 or not self.available: break
            h = handlers.get(item["role"])
            if not h: continue
            status, value = self.ask(item["role"], item["evidence"], h["prompt"], h["validate"])
            if status == "ok": h["apply"](value, item["evidence"]); done += 1
            elif status == "bad-output": self._write("queue.json", [q for q in self._read("queue.json", []) if q["digest"] != item["digest"]])
        return done

def parse_bounded(raw, validate):
    if not isinstance(raw, str) or len(raw.encode("utf-8", "replace")) > MAX_REPLY: return None
    try: value = json.loads(raw[raw.index("{"):raw.rindex("}") + 1])
    except Exception: return None
    try: return value if validate(value) else None
    except Exception: return None

def valid_sms(v):
    rules = v.get("rules") if isinstance(v, dict) else None
    return isinstance(rules, list) and len(rules) <= 6 and all(isinstance(r, dict) and isinstance(r.get("id"), str) and isinstance(r.get("pattern"), str)
        and len(r["pattern"]) <= 4000 and isinstance(r.get("positives"), list) and isinstance(r.get("negatives"), list) for r in rules)

_FAMILY = re.compile(r"[a-z0-9][a-z0-9.-]{2,60}\.[a-z]{2,24}")
def valid_pac(v):
    fam = v.get("families") if isinstance(v, dict) else None
    return isinstance(fam, list) and len(fam) <= 10 and all(isinstance(f, dict) and isinstance(f.get("namespace"), str) and _FAMILY.fullmatch(f["namespace"])
        and isinstance(f.get("reason"), str) and len(f["reason"]) <= 200 for f in fam)

def valid_pac_review(v, hosts, families):
    items = v.get("decisions") if isinstance(v, dict) else None
    if not isinstance(items, list): return False
    kept, seen = [], set()
    for d in items[:80]:
        if not isinstance(d, dict) or d.get("verdict") not in ("block", "hold") or d.get("kind") not in ("host", "family"): continue
        name = d.get("name")
        if not isinstance(name, str) or name not in (hosts if d["kind"] == "host" else families) or (d["kind"], name) in seen: continue
        seen.add((d["kind"], name))
        kept.append({"kind": d["kind"], "name": name, "verdict": d["verdict"], "reason": str(d.get("reason", ""))[:200]})
    v["decisions"] = kept
    return bool(kept)

def valid_callers(v):
    flags = v.get("conflicts") if isinstance(v, dict) else None
    return isinstance(flags, list) and len(flags) <= 10 and all(isinstance(f, dict) and isinstance(f.get("source"), str) and len(f["source"]) <= 60
        and isinstance(f.get("note"), str) and len(f["note"]) <= 200 for f in flags)

PAC_PROMPT = """You decide which newly listed hostnames an ad blocker may block outright. Each line is a hostname (or a vendor family) that public
blocklists list. Answer "block" ONLY when the name is clearly used for advertising, ad mediation, ad exchange, tracking or analytics beacons and nothing
else. Answer "hold" for anything that could also serve content, an API, a login, payments, a CDN, software updates or a shared service, and
whenever you are not sure. A wrong "block" breaks a site; a "hold" costs nothing. Return only JSON, one decision per line, using the name exactly as given:
{"decisions":[{"kind":"host"|"family","name":"<name>","verdict":"block"|"hold","reason":"<one short sentence>"}]}
Example of the exact format:
{"decisions":[{"kind":"host","name":"ads.example.net","verdict":"block","reason":"ad server"},{"kind":"host","name":"api.example.org","verdict":"hold","reason":"could serve an app"}]}
Lines:
%s"""
CALLERS_PROMPT = """Below are aggregate figures for public spam-caller sources: names and totals only, never numbers. Name a source only if its change looks
unusual compared with its own size and with the other sources (a sudden large drop, a sudden surge, a feed that failed). The source will then be fetched
again and checked by fixed rules; you cannot add, block or change anything yourself. Return only JSON:
{"conflicts":[{"source":"<source name>","note":"<one short sentence>"}]}
Evidence:
%s"""
