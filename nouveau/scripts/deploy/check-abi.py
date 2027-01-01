#!/usr/bin/env python3
"""Check imported module CRCs against the captured reference symbol table."""
from pathlib import Path
import sys


def load(path, table=False):
    symbols = {}
    for lineno, line in enumerate(Path(path).read_text().splitlines(), 1):
        if not line.strip():
            continue
        parts = line.split()
        if len(parts) < 2 or (not table and len(parts) != 2):
            raise ValueError(f"{path}:{lineno}: invalid symbol record")
        crc, name = parts[:2]
        value = int(crc, 16)
        if not 0 <= value <= 0xffffffff:
            raise ValueError(f"Invalid CRC: {name}")
        # A conflicting reference symbol is not safe to use.
        if name in symbols and (not table or symbols[name] != value):
            raise ValueError(f"Duplicate or conflicting symbol: {name}")
        symbols[name] = value
    if not symbols:
        raise ValueError(f"Missing symbol records: {path}")
    return symbols


def main():
    if len(sys.argv) != 5:
        raise ValueError("Usage: check-abi.py Module.symvers original.modversions candidate.modversions expected_count")
    table, original, candidate = [load(p, table=(i == 0)) for i, p in enumerate(sys.argv[1:4])]
    expected = int(sys.argv[4])
    if len(original) != 670 or len(candidate) != expected:
        raise ValueError(f"Import count mismatch: original={len(original)}, candidate={len(candidate)}, expected={expected}")
    for source in (original, candidate):
        bad = [name for name, crc in source.items() if table.get(name) != crc]
        if bad:
            raise ValueError("Unknown or mismatched CRC: " + ", ".join(sorted(bad)))
    if expected == 670 and original != candidate:
        raise ValueError("Candidate with 670 imports differs from the original import set")
    print(f"Verified {expected} imported symbol CRCs against Build004.")
    print("New imports:", ", ".join(sorted(candidate.keys() - original.keys())) or "none")
    print("Removed imports:", ", ".join(sorted(original.keys() - candidate.keys())) or "none")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError) as err:
        sys.exit(f"ABI verification failed: {err}")
