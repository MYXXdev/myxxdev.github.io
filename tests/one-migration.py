"""The renamed state keeps the active PAC, preferences and private lists."""
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory

migrate = Path(__file__).resolve().parents[1] / "layout/usr/libexec/mybloxx-one-migrate"
with TemporaryDirectory() as temp:
    root = Path(temp)
    mobile = root / "mobile"
    library = mobile / "Library"
    old_state = library / "MYbloXX"
    new_state = library / "MYbloXXOne"
    preferences = library / "Preferences"
    old_share = root / "usr/share/mybloxx"
    new_share = root / "usr/share/mybloxx-one"
    files = [
        (old_state / "State.plist", new_state / "State.plist"),
        (old_state / "PAC-example/Default.pac", new_state / "PAC-example/Default.pac"),
        (preferences / "net.myxxdev.mybloxx.privacy.plist", preferences / "one.myxxdev.mybloxx.privacy.plist"),
        (old_share / "private/Baseline.idx", new_share / "private/Baseline.idx"),
        (old_share / "feeds/live/callers.idx", new_share / "feeds/live/callers.idx"),
    ]
    for old, new in files:
        old.parent.mkdir(parents=True, exist_ok=True)
        old.write_text(new.name)
    (old_state / "PACCurrent").symlink_to(old_state / "PAC-example")
    command = ["sh", str(migrate), str(root), str(mobile)]
    for _ in range(2):
        subprocess.run(command, check=True)
        for old, new in files:
            assert not old.exists()
            assert new.read_text() == new.name
        assert (new_state / "PACCurrent/Default.pac").read_text() == "Default.pac"

    old_state.mkdir()
    (old_state / "State.plist").write_text("conflicting old data")
    assert subprocess.run(command, capture_output=True).returncode != 0
    assert (old_state / "State.plist").read_text() == "conflicting old data"
    assert (new_state / "State.plist").read_text() == "State.plist"
print("MYbloXX One state migration, active PAC, retry and collision checks passed.")
