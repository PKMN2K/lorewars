# SPDX-License-Identifier: GPL-3.0-or-later
"""Load the matching compact private exports. Reads only in memory."""
from contextlib import ExitStack
import hashlib
import json
import zlib

import assets
import graphics
import pcdisc
import pcfirst
from mpq_reader import Item

PACKS = {
    "SC": ("StarCraft-Data.zip", 284549078, "b05eb9f146d17de166dc1ed15d671b78e1cb530fe0c47566c8449c9be28a9e89"),
    "BW": ("BroodWar-Data.zip", 314604988, "dbe5ccce98734448b2c558482f9c2d7102735bde1d29f7c8b659fe6b6c383500"),
}


class Data:
    def __init__(self, stack, path, password):
        if not password:
            raise ValueError("Enter the Game Assets password.")
        lib = assets.library()
        stream = stack.enter_context(path.open("rb"))
        h = hashlib.sha256()
        if not path.is_file() or path.stat().st_size not in [p[1] for p in PACKS.values()]:
            raise ValueError("Choose the matching StarCraft or Brood War Data ZIP.")
        while buf := stream.read(1024 * 1024):
            h.update(buf)
        self.key = next((k for k, p in PACKS.items() if p[2] == h.hexdigest()), None)
        if not self.key:
            raise ValueError("The PC Data ZIP is changed or incomplete.")
        stream.seek(0)
        self.archive = stack.enter_context(lib.AESZipFile(stream, "r"))
        self.archive.setpassword(password)
        index = json.loads(self.read("Catalog/index.json"))
        if index["game"] != self.key:
            raise ValueError("Mismatched PC data.")
        self.errors = index["unreadable"]
        self.records = {v["path"]: v for v in index["files"]}
        self.lookup = {}
        self.disc = []
        for row in self.records.values():
            if row["locale"]:
                continue
            source, name = row["source"], row["original_path"]
            if source == "disc":
                self.disc.append(Item(name, row["bytes"], row["block"]))
            elif source in ("stardat", "broodat", "patch_rt"):
                self.lookup[(source, name.lower())] = row["path"]
        self.disc.sort(key=lambda x: x.block)

    def read(self, path):
        try:
            z = self.archive
            info = z.getinfo(path)
            if (not info.flag_bits & 1 or getattr(info, "wz_aes_strength", 0) != 3
                    or not 0 < info.file_size <= 8 * 1024 * 1024):
                raise ValueError("Invalid PC asset entry.")
            data = z.read(info)
        except (RuntimeError, assets.pyzipper.BadZipFile, EOFError, KeyError, zlib.error) as exc:
            raise ValueError("Could not unlock PC data. Check the password and archive.") from exc
        if path != "Catalog/index.json" and self.records[path]["sha256"] != assets.checksum(data):
            raise ValueError("PC asset failed verification.")
        return data

    def fetch(self, name):
        for layer in ("patch_rt", "broodat", "stardat"):
            path = self.lookup.get((layer, name.lower()))
            if path:
                return self.read(path)
        raise KeyError(name)


def attach_art(stack, result, pack, path, password, era):
    key = pack.key
    base = None
    if key == "BW":
        other = path.with_name(PACKS["SC"][0])
        if other.is_file() and not other.is_symlink():
            base = Data(stack, other, password)
            if base.key != "SC":
                raise ValueError("Check the StarCraft Data ZIP.")

    def fetch(name):
        try:
            return pack.fetch(name)
        except KeyError:
            if not base:
                raise
            return base.fetch(name)

    return pcdisc.attach_art(result, key, era, fetch, bool(base), "Data ZIPs")


def request(command, path, member, password, describe, cache=None):
    with ExitStack() as stack:
        pack = Data(stack, path, password)
        key = pack.key
        result = dict(order="pc", revision="pc-data-v1-" + key, game=pcdisc.DISCS[key][0] + "  /  Data")
        era = pcdisc.tileset_id(key, member)
        if command == "scenario" and era is not None:
            result.update(tileset=era, entry=member)
            return attach_art(stack, result, pack, path, password, era)
        maps = []
        recovery = None
        if (key == "SC" and pcfirst.ORIGINAL.path in pack.errors
                and not any(item.block == pcfirst.ORIGINAL.block for item in pack.disc)
                and (command == "assets" or member == pcfirst.MEMBER)):
            try:
                recovery = pcfirst.recover(path, cache, password, command == "assets", describe)
            except ValueError:
                if command == "scenario":
                    raise
            else:
                pack.disc.append(pcfirst.ORIGINAL)
                pack.disc.sort(key=lambda x: x.block)
                pack.errors.remove(pcfirst.ORIGINAL.path)
        for uid, item in pcdisc.candidates(pack.disc, key):
            if command == "scenario" and uid != member:
                continue
            src = ("Maps/disc/" + item.path if item.path.endswith(".chk")
                   else "Maps/expanded/" + item.path + "/staredit/scenario.chk")
            if recovery and uid == pcfirst.MEMBER:
                chk, info = recovery
                if command == "scenario":
                    result["note"] = pcfirst.NOTE
            else:
                chk = pack.read(src)
                info = pcdisc.map_info(chk, item, uid, describe)
            if command == "assets":
                maps.append(info)
                continue
            result.update(map=info, payload=graphics.encoded(chk))
            if "-C" in uid and not info.get("layout_source"):
                paths = {r["original_path"]: r["path"] for r in pack.records.values() if r["source"] == "disc"}
                result["mission_sounds"] = pcdisc.mission_sounds(chk, item, pack.disc,
                                                                lambda e: pack.read(paths[e.path]))
            return attach_art(stack, result, pack, path, password, info["tileset"])
        if command == "scenario":
            raise ValueError("This map ID does not belong to the selected archive.")
        result.update(maps=maps, resources=len(pack.records), skipped=len(pack.errors), unreadable=pack.errors)
        if pack.errors:
            result["note"] = pcfirst.MISSING
        elif key == "BW":
            result["note"] = "Keep both Data ZIPs together for shared art."
        return result
