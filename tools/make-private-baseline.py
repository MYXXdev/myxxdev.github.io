#!/usr/bin/env python3
"""Builds the person's PRIVATE caller baseline file from their own list (one "+digits" E.164 number per line).
  python3 tools/make-private-baseline.py MyMaster.txt MYbloXX_PrivateBaseline.idx
The result is a memory-mappable "MYJ2" index (Shared/MYBJCIndex.h). It is never committed, never published and never put in a shared package: copy it to the
phone (see docs/PRIVATE-BASELINE.md) and the installer places it where the call hook reads it. Every number is junk, as it was in earlier releases; lines that are
not valid numbers are skipped and counted."""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent / "feeds"))
import feedlib as F
src, out = Path(sys.argv[1]), Path(sys.argv[2])
numbers, invalid = set(), 0
for line in src.read_text(encoding="utf-8-sig").splitlines():
    line = line.strip()
    if not line: continue
    if F.E164.fullmatch(line): numbers.add(line)
    else: invalid += 1
data = F.build_index(numbers, set(), 0)
F.atomic_write(out, data); out.chmod(0o644)
print(f"{len(numbers)} numbers ({invalid} invalid lines skipped) -> {out} ({len(data)} bytes)")
