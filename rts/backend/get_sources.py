# SPDX-License-Identifier: GPL-3.0-or-later
"""Fetch the optional encrypted Source Files beside LoreWars. No password needed."""
import argparse
import hashlib
import json
from pathlib import Path
import sys
import tempfile
from urllib.request import urlopen

HERE = Path(__file__).resolve().parent
BASE = "https://raw.githubusercontent.com/PKMN2K/lorewars/main/Game%20Assets/Source%20Files/"


def fetch(folder, index):
    folder.mkdir(parents=True, exist_ok=True)
    step = index["volume_size"]
    for archive in index["discs"].values():
        parts = archive["parts"]
        for i, digest in enumerate(parts):
            name = archive["archive"] + f".{i+1:03d}"
            dest = folder / name
            size = min(step, archive["bytes"] - i * step)
            if dest.is_symlink():
                raise ValueError(f"Move the symbolic link {dest} before retrying.")
            if dest.exists():
                if (dest.stat().st_size == size and
                        hashlib.sha256(dest.read_bytes()).hexdigest() == digest):
                    continue
                raise ValueError(f"Different file at {dest}. Move it before retrying.")
            print("Downloading", name, "of", len(parts), flush=True)
            with urlopen(BASE + name, timeout=90) as response:
                data = response.read(size + 1)
            if len(data) != size or hashlib.sha256(data).hexdigest() != digest:
                raise ValueError(f"Verification failed for {name}. Check your LoreWars version.")
            with tempfile.TemporaryDirectory(dir=folder) as scratch:
                tmp = Path(scratch) / name
                tmp.write_bytes(data)
                tmp.rename(dest)


def fetch_maps(folder):
    """Reuse the existing encrypted map bank. No other cartridge data is required."""
    expected = json.loads((HERE / "archives.json").read_text(encoding="utf-8"))["Maps.zip"]
    folder.mkdir(parents=True, exist_ok=True)
    dest = folder / "Maps.zip"
    if dest.is_symlink():
        raise ValueError(f"Move the symbolic link {dest} before retrying.")
    if dest.exists():
        if dest.stat().st_size == 3866028 and hashlib.sha256(dest.read_bytes()).hexdigest() == expected:
            return
        raise ValueError(f"Different file at {dest}. Move it before retrying.")
    print("Downloading the encrypted map bank for First Strike", flush=True)
    with urlopen(BASE.rsplit("Source%20Files/", 1)[0] + "Maps.zip", timeout=90) as response:
        data = response.read(3866029)
    if hashlib.sha256(data).hexdigest() != expected:
        raise ValueError("Maps.zip verification failed.")
    with tempfile.TemporaryDirectory(dir=folder) as scratch:
        tmp = Path(scratch) / dest.name
        tmp.write_bytes(data)
        tmp.rename(dest)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--maps-only", action="store_true", help="Add First Strike to an existing PC download")
    args = parser.parse_args()
    base = HERE.parent.parent if (HERE.parent / "studio" / "project.godot").is_file() else HERE.parent
    folder = base / "Game Assets" / "Source Files"
    try:
        if not args.maps_only:
            fetch(folder, json.loads((HERE / "pcsource.json").read_text(encoding="utf-8")))
            print("Verified both archives in", folder)
        fetch_maps(folder.parent)
    except (OSError, ValueError) as exc:
        print("Download stopped.", exc, "Run again to resume.", file=sys.stderr)
        sys.exit(1)
    print("Verified the First Strike map bank in", folder.parent)
    print("Choose PC ISO in LoreWars and open the first StarCraft part or the ISO.")
