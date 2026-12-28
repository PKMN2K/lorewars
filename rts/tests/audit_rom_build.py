# SPDX-License-Identifier: GPL-3.0-or-later
"""Private full-map conversion audit. Does not write cartridge data."""
import argparse
from functools import lru_cache
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
import bolt_encode
import cartridge
import homebrew


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("rom", type=Path)
    _, rom = cartridge.load_source(parser.parse_args().rom)
    tree = cartridge.bolt_audit.audit(rom, cartridge.BOLT_BASE)

    @lru_cache(maxsize=None)
    def fetch(key):
        return cartridge.rom_entry(rom, key)[0]

    stats = []
    for row in tree["leaves"]:
        key = row["path"]
        if not "008/008" <= key <= "008/067":
            continue
        data = cartridge.raw_leaf(rom, row)
        encoded = bolt_encode.encode(data)
        spare = row["stored_bytes_consumed"]-len(encoded)
        if spare < 0 or cartridge.bolt_audit.decode(encoded, 0, len(encoded), len(data)) != (data, len(encoded)):
            raise ValueError(f"Compression failed for {key}")
        bank = homebrew.bank(fetch, data, key)
        if homebrew.HEADER.unpack_from(bank)[1] != len(bank):
            raise ValueError(f"Bank length mismatch for {key}")
        stats.append((spare, len(bank)))
        print(f"{key} passed ({len(stats)}/96)", flush=True)
    if len(stats) != 96:
        raise ValueError("Incomplete map coverage")
    print(f"Smallest space remaining {min(s for s, _ in stats)} bytes")
    print(f"Largest homebrew bank {max(n for _, n in stats)} bytes")


if __name__ == "__main__":
    main()
