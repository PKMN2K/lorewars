# SPDX-License-Identifier: GPL-3.0-or-later
"""Opt-in native smoke check. Only aggregate results go to stdout."""
import argparse
import json
from pathlib import Path
import sys

from run_native import run

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
import cartridge


def main(binary, image):
    _, rom = cartridge.load_source(image)

    def fetch(key):
        return cartridge.rom_entry(rom, key)[0]

    maps = []
    artwork = {}
    for item in cartridge.inventory(rom)["maps"]:
        data = fetch(item["id"])
        era = item["tileset"]
        if era not in artwork:
            artwork[era] = cartridge.graphics.render(fetch, era)
        maps.append([item["id"], era, cartridge.graphics.encoded(data)])
    packet = json.dumps(dict(maps=maps, assets=artwork), separators=(",", ":"))
    # Keep each line under the engine's default stdin read size.
    chunks = [packet[i:i+960] for i in range(0, len(packet), 960)]
    run(binary, "check_cartridge.gd", [image.resolve()], stdin=("\n".join([str(len(chunks)), *chunks]) + "\n").encode())


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("binary", type=Path)
    parser.add_argument("rom", type=Path)
    opts = parser.parse_args()
    main(opts.binary, opts.rom)
