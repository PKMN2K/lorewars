# SPDX-License-Identifier: GPL-3.0-or-later
"""Lower a cartridge map's F6 units + F8 artwork to a private expanded build."""
import struct

import cart_runtime as rt
import cart_sprites as art

PROFILES = ((0, 239), (8, 243))  # behavior type and primary image
FIELDS = {"types", "units", "sprites", "next_id", "weapons", "upgrades"}


def prepare(patch, info, palette):
    doc = patch.get("objects")
    if (not art.integer(patch.get("version"), 6, 6) or not isinstance(doc, dict) or doc.keys()-FIELDS
            or doc.get("weapons", []) != [] or doc.get("upgrades", []) != []
            or not isinstance(doc.get("types"), list) or not 1 <= len(doc["types"]) <= rt.MAX_TYPES
            or not art.integer(doc.get("next_id"), 65537, 2147483647)):
        raise ValueError("Expanded units require a version 6 F6/F8 patch with 1–64 custom units only.")
    types = {}
    for t in doc["types"]:
        if (not isinstance(t, dict) or not art.integer(t.get("id"), 65536, doc["next_id"]-1)
                or t["id"] in types or not art.integer(t.get("role"), 0, 1)
                or t.get("weapon", -1) != -1 or t.get("air_weapon", -1) != -1):
            raise ValueError("Use unique F6 ground or air units without linked weapons.")
        name = t.get("name")
        if (not isinstance(name, str) or not name or name != name.strip() or not name.isascii()
                or not name.isprintable() or len(name) > 16):
            raise ValueError("Use 1–16 printable ASCII characters per N64 unit name.")
        types[t["id"]] = t
    # Stable across array reordering. The full 32-bit editor identity is
    # retained alongside each compact 16-bit cartridge ID in ROM and RAM.
    ids = {obj: rt.FIRST+i for i, obj in enumerate(sorted(types))}
    added = patch.get("added", [])
    rows = doc.get("units")
    if (not isinstance(added, list) or not isinstance(rows, list) or not rows
            or len(added)+len(rows)+info["units"] > 700):
        raise ValueError("Place a custom unit and keep the total at or below 700 placements.")
    occupied = set()
    placements = []
    for row in rows:
        if (not isinstance(row, list) or len(row) != 4 or any(type(n) is not int for n in row)
                or row[0] not in ids or not 0 <= row[1] < 8 or not 0 <= row[2] < info["width"]
                or not 0 <= row[3] < info["height"] or tuple(row[2:]) in occupied):
            raise ValueError("Invalid custom unit ID, owner, or placement.")
        obj, team, x, y = row
        occupied.add((x, y))
        placements.append([32*x+16, 32*y+16, ids[obj], team])
    clips = art.clips(doc.get("sprites"), ids)
    nearest = art.palette_lookup(palette)
    bank = bytearray(rt.ART-rt.BASE)
    for obj, kind in ids.items():
        t = types[obj]
        profile, image = PROFILES[t["role"]]
        ptr = rt.BASE + len(bank)
        grp = art.grp(clips[obj], bool(t["role"]), ptr, nearest)
        bank.extend(grp)
        bank.extend(bytes(-len(bank) % 16))
        if rt.BASE + len(bank) > rt.LIMIT:
            raise ValueError("Custom GRPs exceed 192 KiB. Reduce scale, frames or directions.")
        at = rt.DEFS-rt.BASE + rt.STRIDE*(kind-rt.FIRST)
        struct.pack_into(">HHIIHx17s", bank, at, kind, profile, obj, ptr, image, t["name"].encode("ascii"))
    return ids, placements, bank
