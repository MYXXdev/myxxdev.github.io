#!/usr/bin/env python3
import hashlib, json, os, stat, subprocess, sys, tarfile, time, urllib.request, zipfile
from pathlib import Path

MODEL_REPO = os.environ.get("MYB_REVIEW_REPO", "ibm-granite/granite-4.1-3b-GGUF")
MODEL_FILE = os.environ.get("MYB_REVIEW_FILE", "granite-4.1-3b-Q4_K_M.gguf")
ENGINE_REPO = "ggml-org/llama.cpp"
CACHE = Path(os.environ.get("MYB_REVIEW_CACHE", Path.home() / ".cache" / "mybloxx-ai"))

def get_json(url, headers=None):
    extra = {"Authorization": "Bearer " + os.environ["GITHUB_TOKEN"]} if url.startswith("https://api.github.com/") and os.environ.get("GITHUB_TOKEN") else {}
    req = urllib.request.Request(url, headers={"User-Agent": "MYbloXX-feeds", **extra, **(headers or {})})
    with urllib.request.urlopen(req, timeout=60) as r: return json.loads(r.read())

def download(url, dest, sha256=None, headers=None):
    dest = Path(dest)
    if dest.exists() and sha256 and sha_file(dest) == sha256: return dest
    dest.parent.mkdir(parents=True, exist_ok=True); tmp = dest.with_suffix(dest.suffix + ".part"); h = hashlib.sha256()
    req = urllib.request.Request(url, headers={"User-Agent": "MYbloXX-feeds", **(headers or {})})
    with urllib.request.urlopen(req, timeout=120) as r, open(tmp, "wb") as f:
        while True:
            chunk = r.read(1 << 20)
            if not chunk: break
            f.write(chunk); h.update(chunk)
    if sha256 and h.hexdigest() != sha256: tmp.unlink(); raise RuntimeError(f"hash mismatch for {dest.name}")
    tmp.replace(dest); return dest

def sha_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""): h.update(chunk)
    return h.hexdigest()

def resolve_model(get=get_json):
    info = get(f"https://huggingface.co/api/models/{MODEL_REPO}")
    rev = info["sha"]
    tree = get(f"https://huggingface.co/api/models/{MODEL_REPO}/tree/{rev}")
    entry = next(e for e in tree if e.get("path") == MODEL_FILE)
    return {"repo": MODEL_REPO, "file": MODEL_FILE, "revision": rev, "sha256": entry["lfs"]["oid"], "size": entry["lfs"]["size"]}

def pick_engine(releases):
    for rel in releases:
        if rel.get("draft"): continue
        for a in rel.get("assets", []):
            n = a["name"]
            if (("ubuntu-x64" in n or "linux-x64" in n) and n.startswith("llama-") and not any(w in n for w in ("vulkan", "rocm", "openvino", "cuda", "sycl", "hip", "kompute"))
                    and n.endswith((".zip", ".tar.gz"))):
                digest = str(a.get("digest") or "")
                return {"tag": rel["tag_name"], "asset": n, "url": a["browser_download_url"], "sha256": digest.split(":", 1)[1] if digest.startswith("sha256:") else None}
    return None

def resolve_engine(get=get_json):
    releases = get(f"https://api.github.com/repos/{ENGINE_REPO}/releases?per_page=30")
    found = pick_engine(releases)
    if not found:
        names = [a["name"] for r in releases[:2] for a in r.get("assets", [])][:6]
        raise RuntimeError(f"no llama.cpp Linux x64 build in {len(releases)} recent releases (first assets seen: {names})")
    return found

def load_lock(state_dir):
    try: return json.loads((Path(state_dir) / "model.lock.json").read_text())
    except Exception: return None

def save_lock(state_dir, lock):
    p = Path(state_dir) / "model.lock.json"; p.parent.mkdir(parents=True, exist_ok=True)
    tmp = p.with_suffix(".tmp"); tmp.write_text(json.dumps(lock, indent=1, sort_keys=True)); tmp.replace(p)

def prepare(state_dir, resolve_m=resolve_model, resolve_e=resolve_engine, fetch=download):
    lock = load_lock(state_dir) or {}
    if "model" not in lock: lock["model"] = resolve_m()
    if "engine" not in lock: lock["engine"] = resolve_e()
    m, e = lock["model"], lock["engine"]
    model = fetch(f"https://huggingface.co/{m['repo']}/resolve/{m['revision']}/{m['file']}", CACHE / f"{m['revision']}-{m['file']}", m["sha256"])
    archive = fetch(e["url"], CACHE / e["tag"] / e["asset"], e["sha256"])
    if not e.get("sha256"): e["sha256"] = sha_file(archive)
    root = CACHE / e["tag"] / "engine"
    if not root.exists():
        root.mkdir(parents=True)
        if str(archive).endswith(".zip"): zipfile.ZipFile(archive).extractall(root)
        else: tarfile.open(archive).extractall(root)
    binary = next(root.rglob("llama-server"), None)
    if not binary: raise RuntimeError("llama-server not found in the engine download")
    binary.chmod(binary.stat().st_mode | stat.S_IXUSR)
    save_lock(state_dir, lock)
    return binary, model

def serve(state_dir, port):
    binary, model = prepare(state_dir)
    os.execv(str(binary), [str(binary), "-m", str(model), "--host", "127.0.0.1", "--port", str(port), "-c", "4096", "-t", str(os.cpu_count() or 4)])

if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "serve": serve(sys.argv[2], sys.argv[3])
    else: print(__doc__); sys.exit(2)
