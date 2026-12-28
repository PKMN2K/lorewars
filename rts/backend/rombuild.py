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
        if tag in (b"MTXM", b"TILE", b"UNIT", b"OWNR", b"SIDE", b"UNIx", b"UNIS", b"MRGN", b"MASK"):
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


def apply(data, patch, member, tile_count):
    info = cartridge.describe(data)
    if (not isinstance(patch, dict) or patch.get("entry") != member or
            patch.get("source_sha256") != info["sha256"] or type(patch.get("version")) is not int or
            patch["version"] not in (1, 2, 3, 4)):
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
    # Only append fresh records. Existing class IDs, links and trigger
    # references remain stable. Match Scenario.encode() for raw CHK export.
    added = patch.get("added", [])
    if (not isinstance(added, list) or len(added) > 700-info["units"] or
            (patch["version"] == 4) != bool(added)):
        raise ValueError("Unexpected new placements or more than 700 units.")
    if added:
        start, size = layers[b"UNIT"]
        used = {struct.unpack_from("<I", out, p)[0] for p in range(start, start+size, 36)}
        fresh = bytearray()
        uid = 1
        for row in added:
            if not isinstance(row, list) or len(row) != 4 or any(type(v) is not int for v in row):
                raise ValueError("Invalid new placement.")
            x, y, kind, owner = row
            if not (0 <= x < w*32 and 0 <= y < h*32 and 0 <= kind < 228 and 0 <= owner < 12):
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


def repack(rom, member, original, edited):
    """Keep all BOLT pointers and other payloads in place."""
    if original == edited:
        return rom
    bank, slot = (int(part, 16) for part in member.split("/"))
    base = cartridge.BOLT_BASE
    table = base + struct.unpack_from(">I", rom, base + 16 + bank * 16 + 8)[0]
    flags, length, relative = struct.unpack_from(">B3xII", rom, table + slot * 16)
    start = base + relative
    # The US map bank lies entirely after IPL3 and the header CRC input.
    if start < 0x101000 or length != len(original):
        raise ValueError("Unsupported map storage")
    if flags & 8:
        if len(edited) != length:
            raise ValueError("Cannot grow a raw archive entry.")
        encoded = edited
    else:
        decoded, stop = cartridge.bolt_audit.decode(rom, start, len(rom), length)
        if decoded != original:
            raise ValueError("Map source mismatch")
        encoded = bolt_encode.encode(edited)
        if len(encoded) > stop - start:
            encoded = bolt_encode.encode(edited, depth=256)
        if len(encoded) > stop - start:
            raise ValueError(f"Map exceeds its slot by {len(encoded) - (stop - start)} compressed bytes. Reduce edits.")
        if cartridge.bolt_audit.decode(encoded, 0, len(encoded), len(edited)) != (edited, len(encoded)):
            raise ValueError("Compression verification failed")
    # Trailing bytes from a longer original stream are outside the decoded
    # length. Leaving them alone avoids touching any neighbours or padding.
    output = rom[:start] + encoded + rom[start + len(encoded):]
    if len(edited) != length:
        pos = table + slot*16 + 4
        output = output[:pos] + struct.pack(">I", len(edited)) + output[pos+4:]
    if len(output) != len(rom) or cartridge.rom_entry(output, member)[0] != edited:
        raise ValueError("Built cartridge failed read-back verification")
    return output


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
    if order not in ("z64", "n64", "v64") or target not in ("retail", "homebrew"):
        raise ValueError("Choose a .n64, .z64 or .v64 output file.")
    if not re.fullmatch(r"008/0[0-6][0-9A-F]", member or "") or not 8 <= int(member[4:], 16) <= 0x67:
        raise ValueError("Open a map from a US ROM first.")
    if path.exists() or path.is_symlink():
        raise ValueError("Choose a new filename. Existing files are protected.")
    _, rom = cartridge.load_source(Path(source))
    original, _ = cartridge.rom_entry(rom, member)
    info = cartridge.describe(original)
    groups = cartridge.rom_entry(rom, f"00B/{info['tileset'] * 15 + 3:03X}")[0]
    edited = apply(original, patch, member, len(groups) // 52 * 16)
    if target == "homebrew":
        import homebrew
        image = homebrew.pack(rom, edited, member)
    else:
        image = repack(rom, member, original, edited)
    result = byte_order(image, order)
    write_new(path, result)
    return dict(built=target, order=order, size=len(result), sha256=hashlib.sha256(result).hexdigest(),
                revision=cartridge.rom_info.NTSC_U_SHA1, tiles=len(patch["terrain"]), units=len(patch["units"])+len(patch.get("added", [])))
