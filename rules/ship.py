#!/usr/bin/env python3
"""Produces the file that actually ships: the package's bundled copy, and the one future Automatic Updates publishes.
Run this after any edit to rules/MYbloXX.json, before building or publishing.

The dev copy (rules/MYbloXX.json) keeps `hybrid`: a record of which outside PAC and test site a past merge drew on, used only
to regenerate rules/HYBRID.md and rules/SCREENSHOTS.md for your own records. Nothing on the phone ever reads `hybrid` -- the
rule generator (rules/generate.py, rules/generate.js) never looks at it -- so the shipped copy drops it. What ships names
nothing but MYbloXX: no other product, site or person.
"""
import json
import sys
from pathlib import Path

SRC = Path(__file__).resolve().parent / "MYbloXX.json"
OUT = Path(__file__).resolve().parent.parent / "layout/usr/share/mybloxx-one/generator/MYbloXX.json"


def ship(data):
    data = dict(data)
    data.pop("hybrid", None)
    return data


def main():
    data = json.loads(SRC.read_text())
    shipped = ship(data)
    OUT.write_text(json.dumps(shipped, sort_keys=True, separators=(",", ":")))
    print(f"wrote {OUT} ({OUT.stat().st_size} bytes, was {SRC.stat().st_size})")


if __name__ == "__main__":
    sys.exit(main())
