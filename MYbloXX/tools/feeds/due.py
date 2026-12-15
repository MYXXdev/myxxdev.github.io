#!/usr/bin/env python3
import json, sys, time
from pathlib import Path

CONTENT_HOURS = 6
BACKOFF_STEPS = [10, 20, 40, 80, 120]

def path(directory): return Path(directory) / "due.json"

def read(directory):
    try: value = json.loads(path(directory).read_text()); return value if isinstance(value, dict) else {}
    except Exception: return {}

def write(directory, now, source_due, failed=False, ai_waiting=False, ai_budget_resets=None):
    old = read(directory); fails = old.get("failures", 0) + 1 if failed else 0
    nxt = min([now + CONTENT_HOURS * 3600] + [t for t in source_due if t > 0])
    if ai_waiting and ai_budget_resets: nxt = min(nxt, ai_budget_resets)
    retry = now + BACKOFF_STEPS[min(fails, len(BACKOFF_STEPS)) - 1] * 60 if failed else 0
    Path(directory).mkdir(parents=True, exist_ok=True)
    tmp = path(directory).with_suffix(".tmp")
    tmp.write_text(json.dumps({"checked": int(now), "next_due": int(nxt), "retry_after": int(retry), "failures": fails}, sort_keys=True))
    tmp.replace(path(directory))

def decide(directory, event, now=None):
    now = now or time.time(); d = read(directory)
    if event in ("workflow_dispatch", "push"): return True, "manual run"
    if not d: return True, "first run, nothing recorded yet"
    if d.get("retry_after", 0) > now: return False, f"waiting out a retry back-off ({int((d['retry_after'] - now) // 60)} min left)"
    if d.get("next_due", 0) <= now: return True, "something is due"
    return False, f"nothing due for {int((d['next_due'] - now) // 60)} min"

if __name__ == "__main__":
    if len(sys.argv) >= 4 and sys.argv[1] == "check":
        run, why = decide(sys.argv[2], sys.argv[3]); print(f"run={'yes' if run else 'no'}"); print(f"why={why}")

def fail(directory, now=None):
    d = read(directory); now = now or time.time()
    write(directory, now, [d["next_due"]] if d.get("next_due", 0) > now else [], failed=True)

if __name__ == "__main__" and len(sys.argv) >= 3 and sys.argv[1] == "fail": fail(sys.argv[2])
