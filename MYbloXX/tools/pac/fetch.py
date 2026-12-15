import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import urllib.request

sources = json.loads(Path(__file__).with_name("sources.json").read_text())
output = Path(sys.argv[1])
output.mkdir(parents=True, exist_ok=True)
commits = {}
provenance = []

for group, (repo, branch, paths) in sources.items():
    if repo not in commits:
        ref = f"refs/heads/{branch}"
        response = subprocess.check_output(
            ["git", "ls-remote", "--exit-code", f"https://github.com/{repo}.git", ref],
            text=True, timeout=60,
        )
        commit = response.split()[0]
        if not re.fullmatch(r"[a-f0-9]{40}", commit):
            raise ValueError(f"Invalid commit for {repo}")
        commits[repo] = commit
    for path in paths:
        url = f"https://raw.githubusercontent.com/{repo}/{commits[repo]}/{path}"
        with urllib.request.urlopen(url, timeout=60) as response:
            data = response.read(8 * 1024 * 1024 + 1)
        if not 0 < len(data) <= 8 * 1024 * 1024:
            raise ValueError(f"Unexpected feed size for {path}")
        data.decode("utf-8")
        name = f"{group}.txt" if len(paths) == 1 else Path(path).name
        (output / name).write_bytes(data)
        provenance.append({"file": name, "url": url, "sha256": hashlib.sha256(data).hexdigest()})

(output / "provenance.json").write_text(json.dumps(provenance, indent=2) + "\n")
