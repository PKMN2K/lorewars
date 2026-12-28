# SPDX-License-Identifier: GPL-3.0-or-later
"""Optional full comparison. Takes a local ROM path and a Game Assets folder."""
import argparse
import getpass
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
import assets
import cartridge
import graphics


def compare(source, directory, password):
    _, rom = cartridge.load_source(source)
    tree = cartridge.bolt_audit.audit(rom, cartridge.BOLT_BASE)
    with assets.Project(directory, password, cartridge.rom_info.NTSC_U_SHA1) as project:
        assert len(project.index["records"]) == len(tree["leaves"]) + 1
        for row in tree["leaves"]:
            key = row["path"]
            raw = cartridge.raw_leaf(rom, row)
            assert raw == project(key) == cartridge.rom_entry(rom, key)[0]
        end = max(r["rom_offset"] + r["stored_bytes_consumed"] for r in tree["leaves"])
        assert rom[end:].rstrip(b"\0") == project("supplement")
        for item in project.index["maps"]:
            assert cartridge.describe(project(item["id"])).items() <= item.items()
        for era in range(8):
            art = graphics.render(project, era)
            assert art == graphics.render(lambda k: cartridge.rom_entry(rom, k)[0], era)
            assert len(art["frames"]) == 228
        print(f'Checked {tree["leaf_count"]} BOLT entries, one extra bank, {len(project.index["maps"])} maps, '
              '8 terrain sets and 228 unit type references.')


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("directory", type=Path)
    args = parser.parse_args()
    compare(args.source, args.directory, getpass.getpass("Game Assets password ").encode("utf8"))
