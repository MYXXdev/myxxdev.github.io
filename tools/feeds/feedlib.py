"""MYbloXX feed build: shared helpers. Pure Python 3, standard library plus `cryptography` (signing and encrypted state only).

Formats (all little-endian):
  Caller index (what the phone memory-maps, "MYJ2"):  32-byte header {magic "MYJ2", u32 format=1, u64 dataVersion, u32 junkCount, u32 reportedCount, u32 0}
      then junkCount x u64 sorted ascending, then reportedCount x u64 sorted ascending. A number is its digits read as an integer (E.164 never starts with 0).
  Caller transport ("MYJD", what the phone downloads): {magic "MYJD", u32 format=1, u64 dataVersion, u32 junkCount, u32 reportedCount, u32 0}, then both lists
      as varint deltas (first value from 0). The phone expands it into the index above; both carry the same numbers.
"""
import base64, hashlib, hmac, json, os, re, struct, sys, tempfile, zlib
from pathlib import Path

E164 = re.compile(r"\+[1-9][0-9]{7,14}")
HEADER = struct.Struct("<4sIQIII4x")        # 32 bytes (4 bytes of padding keep the number lists 8-byte aligned)
INDEX_MAGIC, DELTA_MAGIC = b"MYJ2", b"MYJD"

def atomic_write(path, data):
    path = Path(path); path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as f: f.write(data)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp): os.unlink(tmp)

def to_int(e164): return int(e164[1:])
def from_int(n): return "+" + str(n)

def read_numbers(path):
    """A list of E.164 lines; refuses a file with any malformed line so a bad download never enters the data."""
    text = Path(path).read_text(encoding="utf-8-sig")
    out = set()
    for line in text.splitlines():
        line = line.strip()
        if not line: continue
        if not E164.fullmatch(line): raise ValueError(f"invalid E.164 line in {Path(path).name}")
        out.add(line)
    return out

def write_numbers(path, numbers):
    atomic_write(path, ("\n".join(sorted(numbers, key=to_int)) + "\n").encode("ascii") if numbers else b"")

# ---- caller index / transport -----------------------------------------------------------------------------------------------------------------
def build_index(junk, reported, version):
    j = sorted(to_int(n) for n in junk); r = sorted(to_int(n) for n in reported if n not in junk)
    return HEADER.pack(INDEX_MAGIC, 1, version, len(j), len(r), 0) + struct.pack(f"<{len(j)}Q", *j) + struct.pack(f"<{len(r)}Q", *r)

def _varints(values):
    out = bytearray(); prev = 0
    for v in values:
        d = v - prev; prev = v
        while d >= 0x80: out.append((d & 0x7F) | 0x80); d >>= 7
        out.append(d)
    return bytes(out)

def build_transport(junk, reported, version):
    j = sorted(to_int(n) for n in junk); r = sorted(to_int(n) for n in reported if n not in junk)
    return HEADER.pack(DELTA_MAGIC, 1, version, len(j), len(r), 0) + _varints(j) + _varints(r)

def _read_varints(buf, pos, count):
    out = []; prev = 0
    for _ in range(count):
        shift = 0; d = 0
        while True:
            b = buf[pos]; pos += 1; d |= (b & 0x7F) << shift
            if not b & 0x80: break
            shift += 7
            if shift > 63: raise ValueError("varint too long")
        prev += d; out.append(prev)
    return out, pos

def expand_transport(data):
    """Reference decoder (the phone has the same in C, Shared/MYBJCIndex.h). Returns the flat index bytes."""
    magic, fmt, version, nj, nr, _ = HEADER.unpack_from(data, 0)
    if magic != DELTA_MAGIC or fmt != 1: raise ValueError("not a caller transport file")
    j, pos = _read_varints(data, HEADER.size, nj); r, pos = _read_varints(data, pos, nr)
    if pos != len(data): raise ValueError("trailing bytes")
    return HEADER.pack(INDEX_MAGIC, 1, version, nj, nr, 0) + struct.pack(f"<{nj}Q", *j) + struct.pack(f"<{nr}Q", *r)

def index_lookup(index, e164):
    """Reference lookup: 0 not listed, 1 junk, 2 reported. Mirrors Shared/MYBJCIndex.h."""
    import bisect
    magic, fmt, version, nj, nr, _ = HEADER.unpack_from(index, 0)
    if magic != INDEX_MAGIC or len(index) != HEADER.size + 8 * (nj + nr): raise ValueError("bad index")
    n = to_int(e164)
    for tier, start, count in ((1, HEADER.size, nj), (2, HEADER.size + 8 * nj, nr)):
        lo, hi = 0, count
        while lo < hi:
            mid = (lo + hi) // 2; v = struct.unpack_from("<Q", index, start + 8 * mid)[0]
            if v < n: lo = mid + 1
            else: hi = mid
        if lo < count and struct.unpack_from("<Q", index, start + 8 * lo)[0] == n: return tier
    return 0

# ---- hashing, signing, state encryption --------------------------------------------------------------------------------------------------------
def sha256_hex(data): return hashlib.sha256(data).hexdigest()

def _hkdf(master, info, length=32):
    prk = hmac.new(b"MYbloXX-feeds-v1", master, hashlib.sha256).digest()
    out, block, i = b"", b"", 1
    while len(out) < length:
        block = hmac.new(prk, block + info + bytes([i]), hashlib.sha256).digest(); out += block; i += 1
    return out[:length]

def master_key_from_env(var="FEED_SECRET_KEY"):
    raw = os.environ.get(var, "").strip()
    if not raw: raise SystemExit(f"{var} is not set; refusing to publish unsigned data")
    key = base64.b64decode(raw, validate=True)
    if len(key) != 32: raise SystemExit(f"{var} must be 32 bytes, base64 encoded")
    return key

def signing_key(master):
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
    return Ed25519PrivateKey.from_private_bytes(_hkdf(master, b"ed25519-signing"))

def public_key_bytes(master):
    from cryptography.hazmat.primitives import serialization
    return signing_key(master).public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)

def sign(master, data): return signing_key(master).sign(data)

def verify(public, data, signature):
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey
    from cryptography.exceptions import InvalidSignature
    try: Ed25519PublicKey.from_public_bytes(public).verify(signature, data); return True
    except InvalidSignature: return False

def encrypt_state(master, plaintext):
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    nonce = os.urandom(12)
    return b"MYST1" + nonce + AESGCM(_hkdf(master, b"state-aes256")).encrypt(nonce, zlib.compress(plaintext, 9), b"MYST1")

def decrypt_state(master, blob):
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    if blob[:5] != b"MYST1": raise ValueError("not a state blob")
    return zlib.decompress(AESGCM(_hkdf(master, b"state-aes256")).decrypt(blob[5:17], blob[17:], b"MYST1"))
