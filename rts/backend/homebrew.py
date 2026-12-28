# SPDX-License-Identifier: GPL-3.0-or-later
"""Compile one verified scenario into the native RealityDevKit runtime's data bank."""
from functools import lru_cache
import hashlib
from pathlib import Path
import struct

import cartridge
import graphics
import rombuild

DATA_OFFSET = 0x101000
MAX_BANK = 2 * 1024 * 1024
TEMPLATE = Path(__file__).with_name("runtime.rdk")
# Same movement overrides as studio/runtime/rules.gd.
SPEED = {0: 4, 1: 4, 2: 7, 3: 5, 5: 4, 7: 5, 30: 0, 32: 4, 34: 4, 35: 0,
         36: 0, 37: 5, 38: 4, 39: 5, 41: 5, 64: 5, 65: 4, 66: 5}
HEADER = struct.Struct(">4sI4H4B3I32s8H")
SPAWN = struct.Struct(">HHBBHBBBB")
TYPE_SIZE = 64


def u16(buf, offset):
    return struct.unpack_from("<H", buf, offset)[0]


def u32(buf, offset):
    return struct.unpack_from("<I", buf, offset)[0]


def cut(atlas, x, y, w, h):
    return b"".join(atlas[i:i+w] for i in range(y*1024+x, (y+h)*1024+x, 1024))


def terrain(fetch, era, layer, mask, player):
    def tile(i):
        return fetch(f"00B/{era*15+i:03X}")

    groups, flags = tile(3), tile(2)
    lookup, atlas = graphics.terrain(tile(0), tile(1), groups)
    palette = b"".join(struct.pack(">H", value | 1) for value, in struct.iter_unpack(">H", tile(4)))
    if len(palette) != 512:
        raise ValueError("Unsupported palette")
    cells, images, offsets = bytearray(), bytearray(), {}
    for tile_id, in struct.iter_unpack("<H", layer):
        index = u16(lookup, tile_id * 2)
        if index not in offsets:
            if len(offsets) >= 16384:
                raise ValueError("Too many distinct terrain tiles")
            offsets[index] = len(offsets)
            images.extend(cut(atlas, index % 64 * 16, index // 64 * 16, 16, 16))
        count = sum(v & 1 for v in flags[index*32:index*32+32:2])
        walk = count >= 8
        seen = len(mask)*2 == len(layer) and not mask[len(cells)//2] & (1 << player)
        cells.extend(struct.pack(">H", offsets[index] | (walk << 15) | (seen << 14)))
    return palette, cells, images


def roster(fetch, override, frame_base, strings=b""):
    u, f, w = (fetch(f"00C/{i:03X}") for i in (1, 2, 7))
    names = graphics.unit_labels(fetch("00A/004"))
    sources = {}
    rects, atlas = graphics.sprite_sheet(fetch, sources=sources)
    types, images, offsets = bytearray(), bytearray(), {}

    def weapon(i, repeat, custom):
        if i >= 130:
            return bytes(8)
        damage = u16(w, 3640+2*i)
        if custom and i < (len(override)-3648)//4:
            damage = u16(override, 3648+2*i)
        return struct.pack(">HHHBB", damage, min(65535, u32(w, 1170+4*i)),
                           min(65535, u32(w, 1690+4*i)), max(1, w[4160+i]),
                           min(255, max(1, w[4290+i])*max(1, repeat)))

    for i, name in enumerate(names):
        rect = tuple(rects.get(str(i), (0, 0, 0, 0)))
        # Nine headings plus horizontal mirroring cover a full turn for
        # the tutorial cast, all three workers and basic infantry.
        rotate = i in (0, 5, 6, 7, 11, 37, 41, 64, 65) and i in sources
        key = (rect, rotate)
        if key not in offsets:
            offsets[key] = frame_base + len(images)
            images.extend(cut(atlas, *rect))
            if rotate:
                for angle in range(2, 17, 2):
                    w0, h0, pixels = graphics.first_frame(fetch(sources[i]), angle)
                    if (w0, h0) != rect[2:]:
                        raise ValueError("Inconsistent sprite headings")
                    images.extend(pixels)
        flags, turret = u32(u, 7032+4*i), u16(u, 228+2*i)
        body = turret if turret < 228 else i
        bits = sum(bool(flags & value) << j for j, value in
                   enumerate((1, 4, 8, 4096, 128, 0x20000000)))
        speed = u32(f, 418+4*u[i]) if u[i] < 209 else 0
        speed = 0 if flags & 1 or i in (25, 30) else SPEED.get(
            i, min(12, max(1, (speed+128)//256)) if speed > 1 else 4)
        custom = len(override) in (4048, 4168) and override[i] == 0
        if custom:
            sid = u16(override, 3192+2*i)
            if sid and len(strings) >= 2+2*sid and sid <= u16(strings, 0):
                label = strings[u16(strings, sid*2):].split(b"\0", 1)[0]
                if label and all(32 <= b <= 126 for b in label):
                    name = label.decode("ascii")
            hp, shields, armor = u32(override, 228+4*i)//256, u16(override, 1140+2*i), override[1596+i]
            time, cost, gas = (u16(override, col+2*i) for col in (1824, 2280, 2736))
        else:
            hp, shields, armor = u32(u, 3156+4*i)//256, u16(u, 2700+2*i), u[8856+i]
            cost, gas, time = (u16(u, col+2*i) for col in (14860, 15316, 15772))
        types.extend(struct.pack(">24sI5H6B", name.encode("ascii", "replace")[:23], offsets[key],
                                 min(65535, max(1, hp)), shields if u[2472+i] else 0, cost, gas,
                                 max(1, time), rect[2], rect[3], bits | (rotate << 6), armor, min(16, max(1, u[8172+i])), speed))
        for col in (5892, 6348):
            types.extend(weapon(u[col+body], u[col+228+body], custom))
        types.extend(bytes([u[17140+i], u[16912+i], min(228, turret), u[7944+i]]))
    if len(types) != 228 * TYPE_SIZE:
        raise ValueError("Unexpected unit data layout")
    return types, images


def opening(data, regions, width, height):
    """Recognize the tutorial's transport, two orders and first landing from TRIG."""
    pos, actions = 0, []
    while pos < len(data):
        tag, n = struct.unpack_from("<4sI", data, pos)
        pos += 8
        if tag == b"TRIG" and n % 2400 == 0:
            for t in range(pos, pos+n, 2400):
                for j in range(t+320, t+2368, 32):
                    if data[j+26] and not data[j+28] & 2:
                        actions.append(struct.unpack_from("<I12xIIHBB", data, j))
        pos += n
    for start, team, _, unit, op, count in actions:
        if (op, unit, count) != (11, 11, 1) or team >= 12:
            continue
        orders = [dest for _, owner, dest, kind, action, _ in actions
                  if owner == team and action == 46 and kind == unit]
        if len(orders) < 2 or not any(region == orders[0] and kind == 0 and action == 44
                                     for region, _, _, kind, action, _ in actions):
            continue
        points = []
        for region in [start, *orders[:2]]:
            if not 1 <= region <= len(regions)//20:
                break
            x, y, r, b = struct.unpack_from("<4I", regions, 20*(region-1))
            points.extend((min(width*32-1, (x+r)//2), min(height*32-1, (y+b)//2)))
        if len(points) == 6:
            return team, (*points, unit, 0)
    return 255, (0,)*8


def bank(fetch, data, member):
    info = cartridge.describe(data)
    layers = {t: data[p:p+n] for t, (p, n) in rombuild.sections(data).items()}
    width, height, era = info["width"], info["height"], info["tileset"]
    owner = layers.get(b"OWNR", b"")[:8]
    player = owner.index(6) if 6 in owner else 0
    sides = layers.get(b"SIDE", b"")
    race = sides[player] if len(sides) > player and sides[player] < 3 else 1
    team, intro = 255, (0,)*8
    if member == "008/008":
        team, intro = opening(data, layers.get(b"MRGN", b""), width, height)
    palette, cells, tiles = terrain(fetch, era, layers[b"MTXM"], layers.get(b"MASK", b""), player)
    raw = layers.get(b"UNIT", b"")
    records = bytearray()
    if info["units"] > 700:
        raise ValueError("Homebrew supports up to 700 placed units.")
    for j in range(0, len(raw), 36):
        x, y, kind = struct.unpack_from("<3H", raw, j+4)
        who, valid = raw[j+16], u16(raw, j+14)
        if kind >= 228 or who >= 12 or x >= width*32 or y >= height*32:
            raise ValueError("Homebrew requires native units inside the map.")
        stock = u32(raw, j+20) if valid & 16 else (5000 if kind == 188 else 1500)
        hp, shield = (min(raw[j+offset], 100) if valid & flag else 100 for flag, offset in ((2, 17), (4, 18)))
        side = sides[who] if len(sides) > who and sides[who] < 3 else 1
        records.extend(SPAWN.pack(x, y, kind, who, min(65535, stock), hp, shield, side, 0))
    grid = HEADER.size + len(palette) + 228 * TYPE_SIZE + len(records)
    art = grid + len(cells)
    sprites = art + len(tiles)
    types, frames = roster(fetch, layers.get(b"UNIx", layers.get(b"UNIS", b"")), sprites, layers.get(b"STR ", b""))
    size = (sprites + len(frames) + 15) & ~15
    if size > MAX_BANK:
        raise ValueError("This map's graphics exceed the 2 MiB homebrew data budget.")
    header = HEADER.pack(b"LW01", size, width, height, info["units"], len(tiles)//256,
                         player, era, race, team, grid, art, sprites,
                         info["title"].encode("ascii", "replace")[:31], *intro)
    return b"".join([header, palette, types, records, cells, tiles, frames]).ljust(size, b"\0")


def pack(rom, data, member):
    @lru_cache(maxsize=None)
    def fetch(key):
        return cartridge.rom_entry(rom, key)[0]

    # runtime.rdk contains only our executable and its build-time digest.
    blob = TEMPLATE.read_bytes()
    template, digest = blob[:-32], blob[-32:]
    if (not template.startswith(b"\x80\x37\x12\x40") or len(template) > DATA_OFFSET
            or hashlib.sha256(template).digest() != digest):
        raise ValueError("Invalid homebrew runtime. Reinstall the LoreWars backend.")
    payload = bank(fetch, data, member)
    return (template.ljust(DATA_OFFSET, b"\0") + payload).ljust(4 * 1024 * 1024, b"\0")
