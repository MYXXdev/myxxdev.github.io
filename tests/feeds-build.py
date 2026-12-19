#!/usr/bin/env python3
"""Offline tests of the cloud feed build: sources, tiers, PhoneBlock sync and gate, failure isolation, signing, state encryption, SMS gates."""
import json, os, sys, tempfile, time
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools" / "feeds"))
import feedlib as F, callers, sms, sources as S, build_feeds as B

FAILS = []
def need(cond, msg):
    print(("ok   " if cond else "FAIL ") + msg)
    if not cond: FAILS.append(msg)

master = os.urandom(32); pub = F.public_key_bytes(master)
today = 1_800_000_000  # a fixed day
FCC_URL = S.fcc_url(__import__("datetime").datetime.fromtimestamp(today).date())
class Net:
    def __init__(self): self.docs = {}; self.fail = set()
    def __call__(self, url):
        if url.startswith("https://opendata.fcc.gov") and "issue_date" in url: url = FCC_URL   # the query's date window moves every day; the fixture does not
        if url in self.fail or url not in self.docs: raise RuntimeError("unreachable")
        return self.docs[url]
def fcc_csv(*nums): return "caller_id_number\n" + "\n".join(nums) + "\n"
def oros_csv(*nums): return "\n".join(f"{n},spam,x" for n in nums) + "\n"
def openphish(n): return "\n".join(f"https://bad{i}.example.com/login?x={i}" for i in range(n)) + "\n"

def fresh(seed):
    d = Path(tempfile.mkdtemp()); (d / "state").mkdir(); (d / "out").mkdir()
    F.write_numbers(d / "state" / "seed.txt", seed); return d

def run(d, net, pb=None, when=today, policy=None):
    if policy is not None: B.POLICY_PATH.write_text(json.dumps(policy))
    return B.build(d / "state", d / "out", None, master, fetch=net, pb_fetch=pb, now=when, log=lambda *_: None)

def load_artifact(d, component, kind):
    m = json.loads((d / "out" / "manifest.json").read_text())
    a = next(x for x in m["components"][component]["artifacts"] if x["kind"] == kind)
    return a, (d / "out" / a["file"]).read_bytes(), m

import author_rules as AR0
AR0.INBOX = Path(tempfile.mkdtemp()); AR0.RULES = Path(tempfile.mkdtemp())      # builds in this test must not touch the real inbox or rules
orig_policy = B.POLICY_PATH.read_text()
try:
    # ---- first build: allowed sources in, pending sources out, baseline kept, everything signed
    net = Net(); net.docs[FCC_URL] = fcc_csv("2025557701", "2025557702")
    net.docs[S.SOURCES["Oros42"][1]] = oros_csv("+4915112345678", "+4915100000002", "+4915100000009", "+4915100000011")
    net.docs[S.SOURCES["Saracroche"][1]] = '{"name":"Spam à 90% sur 9 signalements","pattern":"+33612345678"}\n'   # pending: must stay out
    net.docs[sms.OPENPHISH] = openphish(30)
    seed = {"+14155550101", "+34600111222", "+441234567890", "+4915100000009"}
    d = fresh(seed); policy = {"phoneblock_in_release": False, "corrections_remove": [], "sources": {}}
    r = run(d, net, policy=policy)
    need(r["changed"], "first build publishes")
    a, data, m = load_artifact(d, "callers", "callers-transport")
    need(F.sha256_hex(data) == a["sha256"] and len(data) == a["size"], "caller artifact matches the manifest hash and size")
    idx = F.expand_transport(data)
    look = lambda n: F.index_lookup(idx, n)
    need(look("+14155550101") == 0 and look("+34600111222") == 0, "starting-master numbers that no eligible source vouches for are not emitted")
    need(F.read_numbers(d / "state" / "seed.txt") >= {"+14155550101", "+34600111222"}, "they stay in private state")
    need(look("+12025557701") == 1 and look("+4915112345678") == 1, "numbers from allowed sources are added")
    need(look("+33612345678") == 0, "a pending source's numbers are never included")
    mj = (d / "out" / "manifest.json").read_bytes(); sig = bytes.fromhex((d / "out" / "manifest.sig").read_text().strip())
    need(F.verify(pub, mj, sig) and not F.verify(pub, mj + b" ", sig), "manifest signature verifies and breaks on any change")
    need(m["sequence"] == 1 and m["components"]["sms"]["counts"]["urls"] == 30, "sms component carries the OpenPhish links")
    need(r["report"]["callers"]["phoneblock"]["status"] == "no-key", "no PhoneBlock key: connector idle, nothing else affected")
    # ---- unchanged data: nothing republished, versions kept
    seq, ver = m["sequence"], m["components"]["callers"]["version"]
    r2 = run(d, net, when=today + 3600)
    need(not r2["changed"], "an unchanged rebuild publishes nothing")
    # ---- a failing source keeps its last good copy while the others update
    net.fail.add(S.SOURCES["Oros42"][1]); net.docs[FCC_URL] = fcc_csv("2025557701", "2025557703")
    r3 = run(d, net, when=today + 3 * 86400)
    a3, data3, m3 = load_artifact(d, "callers", "callers-transport"); idx3 = F.expand_transport(data3)
    need(F.index_lookup(idx3, "+4915112345678") == 1, "a failed source keeps its last good numbers")
    need(F.index_lookup(idx3, "+12025557703") == 1, "the other sources still update")
    need(m3["components"]["callers"]["version"] > ver and m3["sequence"] == seq + 1, "a changed component gets a new version and sequence")
    need(F.index_lookup(idx3, "+12025557702") == 1, "FCC history is cumulative: a number that aged out of its window stays junk")
    # a source that corrects itself: what it dropped is no longer junk, and a master number it alone vouched for follows
    net.fail.discard(S.SOURCES["Oros42"][1]); net.docs[S.SOURCES["Oros42"][1]] = oros_csv("+4915112345678", "+4915100000011")
    r4 = run(d, net, when=today + 12 * 86400)
    a4, data4, m4 = load_artifact(d, "callers", "callers-transport"); idx4 = F.expand_transport(data4)
    need(F.index_lookup(idx4, "+4915100000002") == 2, "a number a source dropped becomes Reported Junk, not lost")
    need(F.index_lookup(idx4, "+4915100000009") == 2 and r4["report"]["callers"]["corrected_by_source"] == 1, "a master number that only its source vouched for follows the source's correction")
    need(F.index_lookup(idx4, "+441234567890") == 0 and r4["report"]["callers"]["withheld_private"] >= 3, "unattributed master numbers stay private and are counted as withheld")
    h = r4["report"]["callers"]["sources"]
    need(h["Oros42"]["removed"] == 2 and h["Saracroche"]["destination"].startswith("private state only") and h["Oros42"]["destination"] == "shared artifact", "the report says what changed and where each source went")
    # ---- PhoneBlock: held back by policy, then included with incremental additions and removals
    calls = []
    def pb_factory(batches):
        def fetch(query):
            calls.append(dict(query)); return batches.pop(0)
        return fetch
    batches = [{"version": 10, "numbers": [{"phone": "+4930111111", "votes": 5, "rating": "B_MISSED"}, {"phone": "+14155550101", "votes": 3, "rating": "A_LEGITIMATE"}]}]
    r4 = run(d, net, pb=pb_factory(batches), when=today + 4 * 86400)
    a4, data4, _ = load_artifact(d, "callers", "callers-transport"); i4 = F.expand_transport(data4)
    need(F.index_lookup(i4, "+4930111111") == 0, "PhoneBlock data stays out of the release while permission is pending")
    need((d / "state" / "phoneblock.json").exists() and json.loads((d / "state" / "phoneblock.json").read_text())["version"] == 10, "the PhoneBlock snapshot is still synced and stored")
    need("phoneblock" in S.PHONEBLOCK_URL and calls[-1] == {"format": "json"}, "the first PhoneBlock sync downloads the full list")
    batches = [{"version": 12, "numbers": [{"phone": "+4930222222", "votes": 2, "rating": "B_MISSED"}, {"phone": "+4930111111", "votes": 0, "rating": "A_LEGITIMATE"}]}]
    r5 = run(d, net, pb=pb_factory(batches), when=today + 5 * 86400, policy={**policy, "phoneblock_in_release": True})
    need(calls[-1] == {"format": "json", "since": 10}, "later syncs ask only for changes since the stored version")
    a5, data5, _ = load_artifact(d, "callers", "callers-transport"); i5 = F.expand_transport(data5)
    need(F.index_lookup(i5, "+4930222222") == 1, "an incremental addition is included once permission is given")
    need(F.index_lookup(i5, "+4930111111") == 2, "an incremental removal or legitimate rating is published as Reported, never junk")
    need(F.index_lookup(i5, "+14155550101") == 2, "a legitimate rating overrides an older baseline entry (published as Reported)")
    def down(query): raise RuntimeError("503")
    r6 = run(d, net, pb=down, when=today + 6 * 86400, policy={**policy, "phoneblock_in_release": True})
    a6, data6, _ = load_artifact(d, "callers", "callers-transport"); i6 = F.expand_transport(data6)
    need(F.index_lookup(i6, "+4930222222") == 1 and r6["report"]["callers"]["phoneblock"]["status"] == "unavailable-kept-last", "PhoneBlock outage keeps the last good snapshot")
    # ---- regression: a private PhoneBlock number cannot leak through the starting master list while the release switch is off
    pbnum, pendnum, histnum = "+4930333333", "+33699999999", "+12025551234"
    dl = fresh({pbnum, pendnum, histnum, "+4915100000001"}); netl = Net(); netl.docs[FCC_URL] = fcc_csv("2025557701")
    netl.docs[S.SOURCES["Oros42"][1]] = oros_csv("+4915100000001", "+4915100000020", "+4915100000021")
    netl.docs[S.SOURCES["Saracroche"][1]] = '{"name":"Spam à 90% sur 9 signalements","pattern":"+33699999999"}\n'      # pending source lists a master number
    netl.docs[S.fcc_history_url()] = fcc_csv("2025551234", "2025550777")                                               # FCC history lists a master number
    for off in (False, True):
        rl = run(dl, netl, pb=pb_factory([{"version": 3, "numbers": [{"phone": pbnum, "votes": 9, "rating": "B_MISSED"}]}] * 2),
                 when=today + (20 + off) * 86400, policy={**policy, "phoneblock_in_release": False})
        _, dl_data, _ = load_artifact(dl, "callers", "callers-transport"); il = F.expand_transport(dl_data)
        need(F.index_lookup(il, pbnum) == 0, "a PhoneBlock number that is only in the starting master stays out while the release switch is off")
    need(F.index_lookup(il, pendnum) == 0, "a master number vouched for only by a pending source is not emitted")
    need(F.index_lookup(il, "+4915100000001") == 1, "a master number an eligible source lists is emitted as junk")
    need(F.index_lookup(il, histnum) == 2, "a master number the FCC history lists stays in Reported Junk")
    need(F.index_lookup(il, "+12025550777") == 0, "FCC history is only used to recognise the starting master's numbers")
    need(rl["report"]["callers"]["withheld_private"] == 2 and rl["report"]["callers"]["phoneblock"]["destination"].startswith("private"), "withheld numbers are counted and PhoneBlock is reported as private")
    # every emitted number has an eligible source
    elig = set().union(*(F.read_numbers(dl / "state" / "sources" / f"{n}.txt") for n, sp in S.SOURCES.items() if sp[3] == "allowed" and (dl / "state" / "sources" / f"{n}.txt").exists()))
    emitted = {n for n in F.read_numbers(dl / "state" / "live_prev.txt")}
    need(emitted <= elig, "every emitted junk number is listed by at least one eligible source")
    # ---- FTC direct: reads up to the newest valid published time, ignores malformed records, resumes from a watermark
    from urllib.parse import urlparse, parse_qs
    ftc_calls = []
    def ftc_fetch(url):
        q = parse_qs(urlparse(url).query); ftc_calls.append(q)
        if "created_date_from" not in q:
            return json.dumps({"data": [{"attributes": {"company-phone-number": "junk", "created-date": "20261235"}},
                                        {"attributes": {"company-phone-number": "2025551111", "created-date": "2026-11-23 15:26:41"}}]})
        lo = q["created_date_from"][0].strip('"')
        return json.dumps({"data": [{"attributes": {"company-phone-number": "2025552222", "created-date": lo}}] if lo.startswith("2026-11-20") else []})
    got, mark = S.ftc_read(ftc_fetch, "KEY", None)
    need("+12025551111" in got and mark == "2026-11-23 15:26:42", "FTC direct reads up to the newest valid published time and ignores malformed records")
    need("+12025552222" in got, "FTC direct returns the numbers of the windows it read")
    n0 = len(ftc_calls); got2, mark2 = S.ftc_read(ftc_fetch, "KEY", mark)
    need(mark2 is None and len(ftc_calls) == n0 + 1, "with nothing newer published, FTC direct reads nothing more")
    # ---- failure isolation across components
    net2 = Net(); net2.docs[FCC_URL] = fcc_csv("2025557701")
    d2 = fresh(seed)
    r7 = run(d2, net2, policy=policy)   # OpenPhish unreachable and nothing cached: the sms component still builds from the rules
    need(r7["changed"] and "callers" in json.loads((d2 / "out" / "manifest.json").read_text())["components"], "one failing feed never blocks the build")
    # ---- SMS gates
    common = [l for l in (ROOT / "tools/feeds/sms/common-negatives.txt").read_text().splitlines() if l.strip()]
    good = json.loads((ROOT / "tools/feeds/sms/rules/orig-hardware-wallet-support.json").read_text())
    need(sms.gate_rule(good, common, sms.timing_texts(common))[0], "an original rule that meets every gate is accepted")
    bad_compile = dict(good, pattern="(?i)(unclosed")
    need(not sms.gate_rule(bad_compile, common, [])[0], "a rule that does not compile is rejected")
    misses = dict(good, pattern="(?i)zzzzzz")
    need("misses a scam example" in " ".join(sms.gate_rule(misses, common, [])[1]), "a rule that misses its scam examples is rejected")
    greedy = dict(good, pattern="(?i)\\b\\w+\\b")
    need("matches a legitimate text" in " ".join(sms.gate_rule(greedy, common, [])[1]), "a rule that matches legitimate texts is rejected")
    slow = dict(good, pattern="(?i)(?:[a-z ]+)+q")
    need(not sms.gate_rule(dict(slow, positives=good["positives"]), common, ["a" * 400 + " " + "b " * 50] * 4)[0], "a rule that fails the runtime budget or its examples is rejected")
    need(not sms.gate_rule(dict(good, positives=[], negatives=[]), common, [])[0], "a rule without examples is never published automatically")
    # ---- SMS artifact and URL handling
    _, rules_bytes, mm = load_artifact(d, "sms", "sms-rules"); doc = json.loads(rules_bytes)
    need(len(doc["rules"]) == 60 and doc["format"] == "mybloxx-sms-rules" and doc["probes"], "the SMS profile is the shipped rules plus the gated original rules")
    need(sms.normalize_url("HTTPS://Bad.Example.com/Login?x=1#frag") == "bad.example.com/Login?x=1" and sms.normalize_url("http://u:p@a.com/x") is None, "phishing links keep their exact path and query and drop fragments and credentials")
    need(sms.parse_url_feed("https://a.example.com/x\nhttp://A.example.com/x\n") == {"a.example.com/x"}, "the same link from two sources is stored once")
    # ---- encrypted state
    blob = d / "state.enc"; st = B.unpack_state(None, master, d / "state2"); st["dir"] = d / "state"; B.pack_state(st, blob, master)
    st2 = B.unpack_state(blob, master, d / "state3")
    need((d / "state3" / "seed.txt").exists() and blob.read_bytes()[:5] == b"MYST1" and b"+14155550101" not in blob.read_bytes(), "state is stored encrypted and unpacks intact")
    try: F.decrypt_state(os.urandom(32), blob.read_bytes()); wrong = False
    except Exception: wrong = True
    need(wrong, "state cannot be read without the key")
    import re as _re
    need(not any(_re.search(r"PHONEBLOCK_API_KEY\s*=\s*[\"'][^\"']", p.read_text(errors="ignore")) for p in (ROOT / "tools/feeds").rglob("*.py")), "no PhoneBlock key value appears in any source file")
    # ---- automatic SMS rule authoring: leads -> original rule -> gates -> published without a person
    import author_rules as AR
    ad = Path(tempfile.mkdtemp()); AR.RULES = Path(tempfile.mkdtemp())
    simply = {"filters": [{"type": "deny", "folder": "junk", "text": "(?i)old upstream pattern about parcels"}]}
    docs = {sms.SIMPLY: json.dumps(simply)}
    fetch_a = lambda u: docs[u] if u in docs else (_ for _ in ()).throw(RuntimeError("down"))
    r0 = AR.author(ad, fetch=fetch_a, key="k", model=lambda *_: "{}")
    need(r0.get("first_run") and not list(AR.RULES.iterdir()), "the first look only records what already exists")
    simply["filters"].append({"type": "deny", "folder": "junk", "text": "(?i)UPSTREAM-NEW-TACTIC toll road unpaid"}); docs[sms.SIMPLY] = json.dumps(simply)
    good = {"id": "auto-unpaid-toll", "category": "junk", "tactic": "Fake unpaid toll text with a pay link", "languages": ["en"],
            "pattern": r"(?i)\A(?=[\s\S]*?\btoll\b)(?=[\s\S]*?\b(?:unpaid|overdue|outstanding)\b)(?=[\s\S]*?https?://)[\s\S]",
            "positives": ["Your toll balance is overdue. Pay now to avoid a fine: http://tollpay.example.top/x", "Outstanding toll fee of $6.99, settle today https://e-toll.example.xyz/p",
                          "Unpaid toll notice: final reminder http://tolls-now.example.cc/a"],
            "negatives": ["Your toll tag was topped up. Thanks!", "Reminder: bring change for the toll road tomorrow.", "Ahorra tiempo en el peaje con tu tarjeta."]}
    bad_copy = dict(good, id="auto-copy", pattern="(?i)UPSTREAM-NEW-TACTIC toll road unpaid")
    bad_loose = dict(good, id="auto-loose", pattern=r"(?i)toll|the|you|a")
    r1 = AR.author(ad, fetch=fetch_a, key="k", model=lambda *_: json.dumps({"rules": [good, bad_copy, bad_loose]}))
    need(r1["written"] == ["auto-unpaid-toll"] and (AR.RULES / "auto-unpaid-toll.json").exists(), "an original rule that passes every gate is written")
    need("auto-copy" in r1["rejected"] and "auto-loose" in r1["rejected"], "a copy of an upstream pattern and an over-broad rule are both rejected")
    r2 = AR.author(ad, fetch=fetch_a, key="k", model=lambda *_: (_ for _ in ()).throw(AssertionError("no new leads, no model call")))
    need(r2["leads"] == 0 and not r2["written"], "handled leads are not authored twice")
    # ---- inbox: rules written by an authoring agent without an API key go through the same originality check and gates
    AR.INBOX = Path(tempfile.mkdtemp()); AR.RULES = Path(tempfile.mkdtemp())
    shipped = next(json.loads(p.read_text()) for p in [ROOT / "tools/feeds/sms/inbox/auto-crypto-doubling.json", ROOT / "tools/feeds/sms/rules/auto-crypto-doubling.json"] if p.exists())
    (AR.INBOX / "a.json").write_text(json.dumps(shipped)); (AR.INBOX / "b.json").write_text(json.dumps(dict(shipped, id="auto-too-broad", pattern=r"(?i)\w")))
    (AR.INBOX / "c.json").write_text(json.dumps(dict(shipped, id="auto-copycat", pattern="(?i)old upstream pattern about parcels")))
    ri = AR.take_inbox({"x"}, ["(?i)old upstream pattern about parcels"], common, sms.timing_texts(common))
    need(ri["written"] == ["auto-crypto-doubling"] and not (AR.INBOX / "a.json").exists(), "an inbox rule that passes every gate is published and leaves the inbox")
    need({"auto-too-broad", "auto-copycat"} <= set(ri["rejected"]), "inbox rules that are too broad or copy upstream are rejected")
finally:
    B.POLICY_PATH.write_text(orig_policy)

print(f"\n{len(FAILS)} failed" if FAILS else "\nAll feed build checks passed.")
sys.exit(1 if FAILS else 0)
