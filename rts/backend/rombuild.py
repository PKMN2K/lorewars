# SPDX-License-Identifier: GPL-3.0-or-later
"""Build a private cartridge copy from a verified US source and an editor delta."""
import hashlib
import os
from pathlib import Path
import re
import struct

import bolt_encode
import cartridge


def sections(data):
    """Use only on a CHK already validated by cartridge.describe."""
    pos = 0
    result = {}
    while pos < len(data):
        tag, length = struct.unpack_from("<4sI", data, pos)
        if tag in (b"MTXM", b"TILE", b"UNIT", b"OWNR", b"SIDE", b"UNIx", b"UNIS", b"MRGN", b"MASK", b"STR "):
            if tag in result:
                raise ValueError("Duplicate scenario layer")
            result[tag] = (pos + 8, length)
        pos += 8 + length
    return result


def rows(changes, width, count):
    if not isinstance(changes, list) or len(changes) > count:
        raise ValueError("Invalid number of edits")
    seen = set()
    for row in changes:
        if (not isinstance(row, list) or len(row) != width or
                any(type(v) is not int for v in row) or not 0 <= row[0] < count or row[0] in seen):
            raise ValueError("Invalid or repeated edit")
        seen.add(row[0])
        yield row


def spare_strings(data, start, size):
    """Keep existing text and IDs, including empty references in other layers."""
    table = data[start:start+size]
    count = int.from_bytes(table[:2], "little")
    header = 2 + count * 2
    if not count or not header <= size <= 65535:
        raise ValueError("Invalid map string table.")
    # Deliberately overestimate: even unaligned, unknown trigger fields count.
    used = set()
    for region in (data[:start], data[start+size:]):
        used.update(lo | hi << 8 for lo, hi in zip(region, region[1:]))
    for sid in range(count, 0, -1):
        p = struct.unpack_from("<H", table, 2*sid)[0]
        if sid not in used and header <= p < size and table[p] == 0:
            yield sid


def apply_retail(data, out, layers, edits):
    """Make synchronized scenario-local stat edits. Leave weapons and DAT intact."""
    stats = {key: layers[key] for key in (b"UNIS", b"UNIx") if key in layers}
    if (not isinstance(edits, list) or not 1 <= len(edits) <= 228 or not stats or
            any(n != (4048 if key == b"UNIS" else 4168) for key, (_, n) in stats.items())):
        raise ValueError("Expected native unit settings and 1–228 edits.")
    indexed = {}
    for row in edits:
        if (not isinstance(row, list) or len(row) != 8 or any(type(v) is not int for v in row[:7])
                or any(not minimum <= v <= maximum for v, minimum, maximum in
                       zip(row, (0, 1, 0, 0, 1, 0, 0), (227, 65535, 65535, 255, 65535, 65535, 65535)))
                or row[0] in indexed or type(row[7]) is not str or len(row[7]) > 22
                or row[7].strip() != row[7] or not row[7].isascii() or not row[7].isprintable()):
            raise ValueError("Invalid or repeated retail unit edit.")
        indexed[row[0]] = row
    start, size = layers.get(b"STR ", (0, 0))
    available = spare_strings(data, start, size)
    extra = bytearray()
    for kind, hp, shield, armor, time, minerals, gas, name in sorted(indexed.values()):
        if name:
            sid = next(available, None)
            pos = size + len(extra)
            if not sid or pos + len(name) + 1 > 65535:
                raise ValueError("No safe space for another map name. Clear the custom name.")
            struct.pack_into("<H", out, start + 2*sid, pos)
            extra.extend(name.encode("ascii") + b"\0")
        for base, _ in stats.values():
            out[base+kind] = 0
            struct.pack_into("<I", out, base+228+4*kind, hp*256)
            out[base+1596+kind] = armor
            for column, value in ((1140, shield), (1824, time), (2280, minerals), (2736, gas)):
                struct.pack_into("<H", out, base+column+2*kind, value)
            if name:
                struct.pack_into("<H", out, base+3192+2*kind, sid)
    if extra:
        struct.pack_into("<I", out, start-4, size+len(extra))
        out[start+size:start+size] = extra


def apply(data, patch, member, tile_count, *, extra=()):
    info = cartridge.describe(data)
    if (not isinstance(patch, dict) or patch.get("entry") != member or
            patch.get("source_sha256") != info["sha256"] or type(patch.get("version")) is not int or
            patch["version"] not in (1, 2, 3, 4, 5)):
        raise ValueError("The patch does not match this cartridge map.")
    objects = patch.get("objects", {})
    if (patch.get("fog", []) != [] or patch.get("locations", []) != [] or
            not isinstance(objects, dict) or any(v != [] for k, v in objects.items() if k != "next_id")):
        raise ValueError("Save a patch for fog, locations or custom objects. ROM builds support terrain and native units.")
    layers = sections(data)
    out = bytearray(data)
    w, h = info["width"], info["height"]
    for index, tile in rows(patch.get("terrain"), 2, w * h):
        if not 0 <= tile < tile_count:
            raise ValueError("Choose tiles from this map's terrain palette.")
        for tag in (b"MTXM", b"TILE"):
            if tag in layers and layers[tag][1] == w * h * 2:
                struct.pack_into("<H", out, layers[tag][0] + 2 * index, tile)
    for index, x, y, kind, owner in rows(patch.get("units"), 5, info["units"]):
        if not (0 <= x < w * 32 and 0 <= y < h * 32 and 0 <= kind < 228 and 0 <= owner < 12):
            raise ValueError("Check unit coordinates, type (0–227) and owner (0–11).")
        offset = layers[b"UNIT"][0] + 36 * index
        struct.pack_into("<HHH", out, offset + 4, x, y, kind)
        out[offset + 16] = owner
    if patch["version"] == 5:
        apply_retail(data, out, layers, patch.get("retail"))
        layers = sections(out)  # STR may precede UNIT.
    elif "retail" in patch:
        raise ValueError("Retail unit settings require patch version 5.")
    # Only append fresh records. Existing class IDs, links and trigger
    # references remain stable. Match Scenario.encode() for raw CHK export.
    added = patch.get("added", [])
    if (not isinstance(added, list) or len(added) > 700-info["units"] or
            (patch["version"] == 4 or "added" in patch) != bool(added) or
            (patch["version"] < 4 and added) or (added and b"UNIT" not in layers)):
        raise ValueError("Unexpected new placements or more than 700 units.")
    if extra and (b"UNIT" not in layers or len(added)+len(extra)+info["units"] > 700):
        raise ValueError("Missing UNIT section or too many placements.")
    if added or extra:
        start, size = layers[b"UNIT"]
        used = {struct.unpack_from("<I", out, p)[0] for p in range(start, start+size, 36)}
        fresh = bytearray()
        uid = 1
        for index, row in enumerate([*added, *extra]):
            if not isinstance(row, list) or len(row) != 4 or any(type(v) is not int for v in row):
                raise ValueError("Invalid new placement.")
            x, y, kind, owner = row
            valid_id = 0 <= kind < 228 if index < len(added) else 256 <= kind < 320
            if not (0 <= x < w*32 and 0 <= y < h*32 and valid_id and 0 <= owner < 12):
                raise ValueError("New unit outside map or native type range.")
            while uid in used:
                uid += 1
            stock = 5000 if kind == 188 else 1500 if 176 <= kind <= 178 else 0
            fresh.extend(struct.pack("<I6H4BI12x", uid, x, y, kind, 0, 0, 23 if stock else 7,
                                     owner, 100, 100, 100, stock))
            uid += 1
        struct.pack_into("<I", out, start-4, size+len(fresh))
        out[start+size:start+size] = fresh
    return bytes(out)


RETAIL_SIZE = 32 * 1024 * 1024
EXPANDED_SIZE = 2 * RETAIL_SIZE


def repack(rom, member, original, edited, *, expand=False, report=None):
    """Replace one BOLT leaf in place, or move it to the appended 32 MiB."""
    slot = {}
    if len(rom) != RETAIL_SIZE or cartridge.rom_entry(rom, member, layout=slot)[0] != original:
        raise ValueError("Map source mismatch")
    entry, old, budget = slot["entry"], slot["offset"], slot["stored_bytes"]
    if min(entry, old) < 0x101000 or not 0 < len(edited) <= cartridge.MAX_CHK:
        raise ValueError("Unsupported map storage")
    # Map repacking leaves the header and CRC input unchanged. Never allocate
    # from apparent gaps in the original data or from its trailing zeros.
    if original == edited:
        encoded = rom[old:old+budget]
    elif slot["raw"]:
        encoded = edited
    else:
        encoded = bolt_encode.encode(edited)
        if not expand and len(encoded) > budget:
            encoded = bolt_encode.encode(edited, depth=256)
    if not expand and len(encoded) > budget:
        raise ValueError(f"Map exceeds its slot by {len(encoded)-budget} bytes. Choose Expanded retail (64 MiB) or reduce edits.")
    if not slot["raw"] and cartridge.bolt_audit.decode(encoded, 0, len(encoded), len(edited)) != (edited, len(encoded)):
        raise ValueError("Compression verification failed")
    start = RETAIL_SIZE if expand else old
    size = EXPANDED_SIZE if expand else RETAIL_SIZE
    if start + len(encoded) > size:
        raise ValueError("Map exceeds expanded cartridge space.")
    if report is not None:
        report.update(source_offset=old, output_offset=start, slot_bytes=budget,
                      stored_bytes=len(encoded), relocated=expand)
    if not expand and original == edited:
        return rom
    output = bytearray(size)
    output[:len(rom)] = rom
    output[start:start+len(encoded)] = encoded
    # Decoded size and BOLT-relative offset are the only mutable directory
    # words. Preserve the key, flags, other maps and original compressed slot.
    struct.pack_into(">II", output, entry+4, len(edited), start-cartridge.BOLT_BASE)
    layout = {}
    check, _ = cartridge.rom_entry(output, member, layout=layout)
    if (len(output) != size or check != edited or layout["offset"] != start
            or layout["stored_bytes"] != len(encoded)):
        raise ValueError("Built cartridge failed read-back verification")
    return bytes(output)


def byte_order(image, order):
    if order == "z64":
        return image
    width = {"v64": 2, "n64": 4}[order]
    result = bytearray(len(image))
    for i in range(width):
        result[i::width] = image[width - i - 1::width]
    result = bytes(result)
    if cartridge.rom_info.normalize_rom(result)[1] != image:
        raise ValueError("Cartridge byte order check failed")
    return result


def write_new(path, image):
    # Never truncate an existing file, including the input or a link to it.
    try:
        file = path.open("xb")
    except FileExistsError:
        raise ValueError("Choose a new filename. Existing files are protected.") from None
    try:
        with file:
            if file.write(image) != len(image):
                raise OSError("Short write")
            file.flush()
            os.fsync(file.fileno())
        if path.read_bytes() != image:
            raise OSError("Read-back failed")
    except OSError:
        path.unlink(missing_ok=True)
        raise


def build(source, member, patch, destination, target="retail"):
    path = Path(destination)
    order = path.suffix.lower()[1:]
    if order not in ("z64", "n64", "v64") or target not in ("retail", "expanded", "homebrew"):
        raise ValueError("Choose a .n64, .z64 or .v64 output file.")
    if not re.fullmatch(r"008/0[0-6][0-9A-F]", member or "") or not 8 <= int(member[4:], 16) <= 0x67:
        raise ValueError("Open a map from a US ROM first.")
    if path.exists() or path.is_symlink():
        raise ValueError("Choose a new filename. Existing files are protected.")
    _, rom = cartridge.load_source(Path(source))
    original, _ = cartridge.rom_entry(rom, member)
    info = cartridge.describe(original)
    groups = cartridge.rom_entry(rom, f"00B/{info['tileset'] * 15 + 3:03X}")[0]
    storage = {}
    extra = ()
    if isinstance(patch, dict) and patch.get("version") == 6:
        if target != "expanded":
            raise ValueError("Custom units require Expanded retail (64 MiB).")
        import cart_runtime
        import cart_units
        if patch.get("entry") != member or patch.get("source_sha256") != info["sha256"]:
            raise ValueError("The patch does not match this cartridge map.")
        palette = cartridge.rom_entry(rom, f"00B/{info['tileset'] * 15 + 4:03X}")[0]
        ids, extra, bank = cart_units.prepare(patch, info, palette)
        # Only compiler-generated placements may carry extension IDs.
        version = 5 if "retail" in patch else 4 if "added" in patch else 3
        patch = dict(patch, version=version, objects={})
        storage.update(custom_ids=ids, custom_placements=len(extra),
                       sprite_bytes=len(bank)-(cart_runtime.ART-cart_runtime.BASE))
    edited = apply(original, patch, member, len(groups) // 52 * 16, extra=extra)
    if target == "homebrew":
        import homebrew
        image = homebrew.pack(rom, edited, member)
    else:
        image = repack(rom, member, original, edited, expand=target == "expanded", report=storage)
    if extra:
        image = cart_runtime.install(image, bank, len(ids))
    result = byte_order(image, order)
    write_new(path, result)
    return dict(built=target, order=order, storage=storage, size=len(result), sha256=hashlib.sha256(result).hexdigest(),
                revision=cartridge.rom_info.NTSC_U_SHA1, retail=len(patch.get("retail", [])),
                tiles=len(patch["terrain"]), units=len(patch["units"])+len(patch.get("added", []))+len(extra))
