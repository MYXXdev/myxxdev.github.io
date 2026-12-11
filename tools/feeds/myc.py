"""Build the MYbloXX v1 searchable caller snapshot and optional gzip transport."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
import re
from statistics import median_low
import struct
import tempfile
import os

NUMBER = re.compile(r"\+[1-9][0-9]{0,14}")
BLOCK_SIZE = 512
HEADER = struct.Struct("<4sIII")
INDEX = struct.Struct("<QIB")


class BitWriter:
    def __init__(self):
        self.data = bytearray()
        self.pending = self.width = 0

    def put(self, value, width):
        self.pending = (self.pending << width) | value
        self.width += width
        while self.width >= 8:
            self.width -= 8
            self.data.append(self.pending >> self.width)
            self.pending &= (1 << self.width) - 1

    def finish(self):
        if self.width:
            self.data.append(self.pending << (8 - self.width))
        return self.data


def encode(numbers):
    values = []
    for number in numbers:
        if not NUMBER.fullmatch(number):
            raise ValueError("Invalid canonical caller number")
        values.append(int(number[1:]))
    values.sort()
    if not values or any(a == b for a, b in zip(values, values[1:])):
        raise ValueError("Expected a nonempty set of unique caller numbers")
    index = bytearray()
    payload = bytearray()
    for start in range(0, len(values), BLOCK_SIZE):
        block = values[start:start + BLOCK_SIZE]
        gaps = [b - a - 1 for a, b in zip(block, block[1:])]
        base = max(0, median_low(gaps).bit_length() - 1) if gaps else 0
        escape_costs = [7 + 2 * (gap + 1).bit_length() for gap in gaps]
        k = min(range(max(0, base - 4), min(49, base + 5) + 1),
                key=lambda k: sum((gap >> k) + 1 + k if gap >> k < 8 else cost
                                  for gap, cost in zip(gaps, escape_costs)))
        index.extend(INDEX.pack(block[0], len(payload), k))
        writer = BitWriter()
        for gap in gaps:
            quotient = gap >> k
            if quotient < 8:
                writer.put(1, quotient + 1)
                writer.put(gap & ((1 << k) - 1), k)
            else:
                value = gap + 1
                writer.put(value, 7 + 2 * value.bit_length())
        payload.extend(writer.finish())
    return HEADER.pack(b"MYC1", len(values), BLOCK_SIZE, len(payload)) + index + payload


def atomic(path, data):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as handle:
        temp = Path(handle.name)
        try:
            handle.write(data)
            handle.close()
            os.replace(temp, path)
        finally:
            temp.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--gzip", action="store_true", help="Write gzip transport bytes")
    args = parser.parse_args()
    numbers = args.input.read_text(encoding="utf-8-sig").splitlines()
    packed = encode(numbers)
    data = gzip.compress(packed, compresslevel=9, mtime=0) if args.gzip else packed
    atomic(args.output, data)
    print(json.dumps({"format": "MYC1", "encoding": "gzip" if args.gzip else "identity",
                      "count": len(numbers), "bytes": len(data), "decoded_bytes": len(packed),
                      "sha256": hashlib.sha256(data).hexdigest()}))


if __name__ == "__main__":
    main()
