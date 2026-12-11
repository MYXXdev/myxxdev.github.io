#!/usr/bin/env python3
"""Builds known-answer cases with Python's `cryptography` and runs tests/ed25519-native.c over them."""
import hashlib, os, subprocess, sys, tempfile
from pathlib import Path
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives import serialization
ROOT = Path(__file__).resolve().parents[1]
raw = lambda k: k.public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
lines = []
for size in [0, 1, 55, 56, 63, 64, 111, 112, 113, 127, 128, 129, 300, 5000, 150000]:
    m = os.urandom(size); h = lambda x: x.hex() if x else "-"
    lines.append(f"H256 {h(m)} {hashlib.sha256(m).hexdigest()}"); lines.append(f"H512 {h(m)} {hashlib.sha512(m).hexdigest()}")
for i in range(40):
    sk = Ed25519PrivateKey.generate(); pk = raw(sk.public_key()); msg = os.urandom([0, 1, 31, 200, 4000, 100000][i % 6]); sig = sk.sign(msg)
    h = lambda x: x.hex() if x else "-"
    lines.append(f"{pk.hex()} {sig.hex()} {h(msg)} 1")
    bad = bytearray(msg); 
    if bad: bad[0] ^= 1; lines.append(f"{pk.hex()} {sig.hex()} {h(bytes(bad))} 0")
    s2 = bytearray(sig); s2[5] ^= 0x10; lines.append(f"{pk.hex()} {bytes(s2).hex()} {h(msg)} 0")
    s3 = bytearray(sig); s3[40] ^= 0x01; lines.append(f"{pk.hex()} {bytes(s3).hex()} {h(msg)} 0")
    other = raw(Ed25519PrivateKey.generate().public_key()); lines.append(f"{other.hex()} {sig.hex()} {h(msg)} 0")
    L = 2**252 + 27742317777372353535851937790883648493
    s_int = int.from_bytes(sig[32:], "little") + L          # same point, non-canonical S: must be refused
    if s_int < 2**256: lines.append(f"{pk.hex()} {(sig[:32] + s_int.to_bytes(32, 'little')).hex()} {h(msg)} 0")
tmp = Path(tempfile.mkdtemp()); (tmp / "cases.txt").write_text("\n".join(lines) + "\n")
subprocess.run(["gcc", "-O2", "-Wall", "-Wextra", "-o", str(tmp / "t"), str(ROOT / "tests/ed25519-native.c")], check=True)
r = subprocess.run([str(tmp / "t"), str(tmp / "cases.txt")], capture_output=True, text=True); print(r.stdout.strip(), r.stderr.strip()[:500]); sys.exit(r.returncode)
