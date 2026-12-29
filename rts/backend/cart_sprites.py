# SPDX-License-Identifier: GPL-3.0-or-later
"""Compile F8 sheets into resident, palette-indexed N64 GRPs."""
import base64
from functools import lru_cache
import struct
import zlib

import graphics


def read_png(data, remaining):
    """F8 repacks imports to non-interlaced RGBA8 PNGs, including PNG sequences."""
    if (len(data) < 45 or data[:16] != b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR" or
            data[24:29] != bytes((8, 6, 0, 0, 0))):
        raise ValueError("Reimport the sheet in F8 to save a standard RGBA sprite sheet.")
    w, h = struct.unpack_from(">II", data, 16)
    if not (1 <= w <= 2048 and 1 <= h <= 2048 and w*h <= remaining):
        raise ValueError("N64 sprite sheet dimensions exceed the F8 budget.")
    compressed = bytearray()
    pos = 8
    while pos + 12 <= len(data):
        size, tag = struct.unpack_from(">I4s", data, pos)
        end = pos + 8 + size
        if end + 4 > len(data) or zlib.crc32(data[pos+4:end]) != struct.unpack_from(">I", data, end)[0]:
            raise ValueError("Damaged sprite sheet.")
        if tag == b"IDAT":
            compressed.extend(data[pos+8:end])
        pos = end+4
        if tag == b"IEND":
            break
    if pos != len(data) or tag != b"IEND" or size:
        raise ValueError("Invalid sprite sheet terminator.")
    stride = w * 4
    expected = (stride+1)*h
    decoder = zlib.decompressobj()
    try:
        raw = decoder.decompress(compressed, expected+1)
    except zlib.error as exc:
        raise ValueError("Invalid PNG compression.") from exc
    if not decoder.eof or decoder.unused_data or len(raw) != expected:
        raise ValueError("Incorrect PNG pixel count.")
    pixels = bytearray(w * h * 4)
    for y in range(h):
        start = y * stride
        mode = raw[start+y]
        if mode > 4:
            raise ValueError("Unsupported PNG filter.")
        pixels[start:start+stride] = raw[start+y+1:start+y+1+stride]
        if mode == 0:
            continue
        for p in range(start, start+stride):
            a = pixels[p-4] if p >= start+4 else 0
            b = pixels[p-stride] if y else 0
            if mode == 4:
                c = pixels[p-stride-4] if y and p >= start+4 else 0
                da, db, dc = abs(b-c), abs(a-c), abs(a+b-2*c)
                v = a if da <= db and da <= dc else b if db <= dc else c
            else:
                v = a if mode == 1 else b if mode == 2 else (a+b)//2
            pixels[p] = (pixels[p] + v) & 255
    return w, h, pixels


def integer(x, low, high):
    return type(x) is int and low <= x <= high


def clips(book, ids):
    if (not isinstance(book, dict) or not isinstance(book.get("sheets"), list)
            or not isinstance(book.get("clips"), list) or not 1 <= len(book["sheets"]) <= 128
            or len(book["clips"]) > 4*len(ids)):
        raise ValueError("Assign an Idle PNG clip to every custom unit in F8.")
    sheets = {}
    room, pixels = 4*1024**2, 8*1024**2
    for s in book["sheets"]:
        if (not isinstance(s, dict) or not integer(s.get("id"), 1, 2147483646)
                or s["id"] in sheets or not isinstance(s.get("png"), str)):
            raise ValueError("Invalid or repeated F8 sheet.")
        data = base64.b64decode(s["png"], validate=True)
        room -= len(data)
        if room < 0:
            raise ValueError("F8 sheets exceed 4 MiB.")
        w, h, rgba = read_png(data, pixels)
        pixels -= w*h
        sheets[s["id"]] = (w, h, rgba)
    result = {kind: {} for kind in ids}
    for c in book["clips"]:
        if (not isinstance(c, dict) or not integer(c.get("object"), 65536, 2147483646)
                or c["object"] not in ids or c.get("state") not in ("idle", "attack", "move", "death")
                or c["state"] in result[c["object"]]
                or not integer(c.get("sheet"), 1, 2147483646) or c["sheet"] not in sheets):
            raise ValueError("N64 sprite clips must reference a unique state on a custom unit.")
        w, h, rgba = sheets[c["sheet"]]
        for key, lo, hi in (("cols", 1, 1024), ("rows", 1, 1024), ("count", 1, 1024),
                            ("first", 0, 1023), ("directions", 1, 8), ("scale", 10, 400),
                            ("x", -64, 64), ("y", -64, 64), ("fps", 1, 24)):
            if not integer(c.get(key), lo, hi):
                raise ValueError("Invalid F8 clip setting: " + key)
        cols, rows = c["cols"], c["rows"]
        if (c["directions"] not in (1, 4, 8) or w % cols or h % rows or cols*rows > 1024
                or c["first"] + c["count"]*c["directions"] > cols*rows):
            raise ValueError("F8 clip falls outside the sheet.")
        result[c["object"]][c["state"]] = (c, w, h, rgba)
    if any("idle" not in states for states in result.values()):
        raise ValueError("Assign an Idle PNG clip to every custom unit in F8.")
    return result


def palette_lookup(palette):
    # Preserve RGB appearance. Avoid transparent and team-remapped indices.
    rgb = graphics.rgb_palette(palette)
    colors = [(i, *rgb[i*3:i*3+3]) for i in range(16, 256)]

    @lru_cache(maxsize=32768)
    def nearest(r, g, b):
        return min(colors, key=lambda c: 2*(r-c[1])**2 + 4*(g-c[2])**2 + (b-c[3])**2)[0]

    return nearest


def frame(clip, index, nearest):
    c, width, height, rgba = clip
    w, h = width//c["cols"], height//c["rows"]
    sx, sy = index % c["cols"]*w, index // c["cols"]*h
    factor = 16*c["scale"]/(100*max(w, h))
    sw, sh = max(1, round(w*factor)), max(1, round(h*factor))
    x0, y0 = (32-sw)//2 + round(c["x"]/2), (32-sh)//2 + round(c["y"]/2)
    if x0 < 0 or y0 < 0 or x0+sw > 32 or y0+sh > 32:
        raise ValueError("Reduce the F8 scale or offset to fit a 32 × 32 N64 sprite.")
    # GRP row offsets are little endian even though the resident header and
    # frame pointers are big endian. Every row decodes to exactly sw pixels.
    body = bytearray(2*sh)
    visible = False
    for y in range(sh):
        struct.pack_into("<H", body, 2*y, len(body))
        row = (sy + (2*y+1)*h//(2*sh))*width + sx
        line = bytearray()
        for x in range(sw):
            p = (row + (2*x+1)*w//(2*sw))*4
            line.append(nearest(*rgba[p:p+3]) if rgba[p+3] >= 128 else 0)
        start = 0
        while start < sw:
            end = start+1
            while end < sw and bool(line[end]) == bool(line[start]):
                end += 1
            if line[start]:
                visible = True
                body.append(end-start)
                body.extend(line[start:end])
            else:
                body.append(128+end-start)
            start = end
    return (x0, y0, sw, sh), bytes(body), visible


def slot(i, air):
    # Native IScript uses 17 directions, north through east to south. The
    # renderer mirrors west. Infantry has four firing poses, standing, eight
    # walking poses and eight non-directional death frames.
    group, facing = divmod(i, 17)
    if air or group == 4:
        return "idle", 0, 1, facing
    if group < 4:
        return "attack", group, 4, facing
    if group < 13:
        return "move", group-5, 8, facing
    return "death", i-221, 8, 8


def grp(states, air, address, nearest):
    count = 17 if air else 229
    header = bytearray(struct.pack(">HHH", count, 32, 32))
    pixels = bytearray()
    unique, cache = {}, {}
    start = address + 6 + count*8
    for i in range(count):
        action, step, slots, facing = slot(i, air)
        if action not in states:
            action, step = "idle", 0
        clip = states[action]
        c = clip[0]
        directions = c["directions"]
        heading = ((facing-8)*directions + 16)//32 % directions
        index = c["first"] + heading*c["count"] + step*c["count"]//slots
        key = (action, index)
        if key not in cache:
            box, body, visible = frame(clip, index, nearest)
            if action == "idle" and not visible:
                raise ValueError("An Idle frame is invisible at N64 scale.")
            if body not in unique:
                unique[body] = start + len(pixels)
                pixels.extend(body)
                pixels.extend(bytes(len(pixels) % 2))
            cache[key] = struct.pack(">4BI", *box, unique[body])
        header.extend(cache[key])
    return header + pixels
