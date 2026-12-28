# SPDX-License-Identifier: GPL-3.0-or-later
"""Create a new local Game Assets project from a verified cartridge."""
import argparse
import contextlib
import getpass
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent / "backend"))
import assets
import cartridge


def write(folder, image, password):
    if not password:
        raise ValueError("Empty password")
    aes = assets.library()
    tree = cartridge.bolt_audit.audit(image, cartridge.BOLT_BASE)
    result = dict(version=1, revision=cartridge.rom_info.NTSC_U_SHA1, records={}, maps=[],
                  resources=tree["leaf_count"], skipped=0, order="assets")
    folder.mkdir(parents=True, exist_ok=False)
    with contextlib.ExitStack() as stack:
        bundles = {}
        for name in (*assets.BUNDLES, assets.CATALOG):
            archive = stack.enter_context(aes.AESZipFile(folder / name, "x", compression=aes.ZIP_DEFLATED,
                                                        encryption=aes.WZ_AES))
            archive.setpassword(password)
            archive.setencryption(aes.WZ_AES, nbits=256)
            bundles[name] = archive

        def append(key, data, **meta):
            bundles[assets.bundle_for(key)].writestr(key + ".bin", data)
            result["records"][key] = dict(size=len(data), sha256=assets.checksum(data), **meta)

        for row in tree["leaves"]:
            key = row["path"]
            data = cartridge.raw_leaf(image, row)
            append(key, data, resource_key=row["key"], kind=row["type_byte"])
            if data[:4] in cartridge.TAGS:
                try:
                    meta = cartridge.describe(data)
                    result["maps"].append(dict(meta, id=key, key=row["key"]))
                except ValueError:
                    result["skipped"] += 1
        # Preserve the additional data bank after the archive. Do not include
        # the cartridge header, boot code or program preceding the BOLT table.
        end = max(r["rom_offset"] + r["stored_bytes_consumed"] for r in tree["leaves"])
        append("supplement", image[end:].rstrip(b"\x00"), offset=end)
        bundles[assets.CATALOG].writestr("index.bin", json.dumps(result, separators=(",", ":")).encode())

    lock = {name: assets.checksum((folder / name).read_bytes()) for name in (*assets.BUNDLES, assets.CATALOG)}
    with assets.Project(folder, password, result["revision"], lock) as project:
        if project.index != result:
            raise ValueError("Metadata mismatch")
        for key in result["records"]:
            project(key)
    print(f'Checked {result["resources"]} BOLT entries, one additional bank and {len(result["maps"])} maps.')
    return lock


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("rom", type=Path)
    parser.add_argument("target", type=Path)
    parser.add_argument("lock", type=Path, help="New hash list for the reader, outside the archive folder")
    args = parser.parse_args()
    _, rom = cartridge.load_source(args.rom)
    phrase = getpass.getpass("Archive password ")
    if phrase != getpass.getpass("Confirm password "):
        raise SystemExit("Passwords do not match")
    fingerprints = write(args.target, rom, phrase.encode("utf8"))
    with args.lock.open("x", encoding="utf8") as out:
        print(json.dumps(fingerprints, indent=2), file=out)
