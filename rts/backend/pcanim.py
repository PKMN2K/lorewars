# SPDX-License-Identifier: GPL-3.0-or-later
"""Compile local PC IScript visuals to bounded, data-only playback tracks."""
import struct

import graphics as gfx

# Little-endian operand sizes. Sound lists include a variable number of words.
WIDTHS = (
    2, 2, 1, 1, 2, 1, 2, 2, 4, 4, 2, 2, 0, 4, 4, 4,
    4, 4, 2, 4, 4, 3, 0, 1, 2, -1, 4, 0, -1, 0, 3, 1,
    1, 0, 1, 1, 1, 1, 0, 0, 1, 1, 0, 1, 1, 0, 0, 0,
    0, 1, 0, 0, 1, 2, 0, 2, 1, 2, 4, 6, 6, 2, 0, 2,
    2, 1, 4, 0, 0,
)
HEADERS = {0: 2, 1: 2, 2: 4, 12: 14, 13: 14, 14: 16, 15: 16,
           20: 22, 21: 22, 23: 24, 24: 26, 26: 28, 27: 28}
ACTIONS = {0: "idle", 1: "death", 2: "attack", 3: "air", 5: "repeat", 6: "air_repeat",
           7: "cast", 8: "recover", 9: "air_recover", 11: "move", 12: "stop",
           13: "special", 14: "special2", 15: "construct", 16: "built", 19: "active",
           25: "burrow", 26: "unburrow"}


def word(data, offset=0):
    return struct.unpack_from("<H", data, offset)[0]


def dword(data, offset):
    return struct.unpack_from("<I", data, offset)[0]


def signed(value):
    return value - 256 if value >= 128 else value


def headers(code):
    # The original disc starts with the ID directory. The expansion relocates it.
    pos = word(code) if not dword(code, 2) else 0
    result = {}
    for _ in range(1024):
        sid, addr = struct.unpack_from("<HH", code, pos)
        if sid == 65535:
            return result
        if code[addr:addr+4] != b"SCPE" or code[addr+4] not in HEADERS:
            raise ValueError("Invalid PC animation header.")
        count = HEADERS[code[addr+4]]
        result[sid] = struct.unpack_from(f"<{count}H", code, addr+8)
        pos += 4
    raise ValueError("Missing PC animation directory terminator.")


def track(code, pc, era, action, initial=0, count=1024):
    """Resolve one visual path, including calls, intro frames and looping tails.

    No script or command reaches the player. Visual variation is deterministic.
    Weapons, AI, speed and other game state stay under simulation control.
    """
    frames, layers, stack = [], [], []
    seen, choices = {}, set()
    x = y = time = 0
    frame, fixed, loop = initial, False, -1
    one_shot = action not in ("idle", "move", "active", "special", "special2")
    for _ in range(1024):
        if not 0 < pc < len(code) or len(frames) >= 128 or len(layers) >= 32:
            break
        at = pc
        op = code[pc]
        pc += 1
        if op >= len(WIDTHS):
            raise ValueError("Invalid PC animation instruction.")
        size = WIDTHS[op]
        if size < 0:
            size = 1 + 2 * code[pc]
        if pc + size > len(code):
            raise ValueError("Truncated PC animation.")
        data = code[pc:pc+size]
        pc += size
        if op in (0, 1):
            # Some expansion shadows still have only the base terrain variants.
            index = word(data) + (era if op else 0)
            if op == 0 or index < count:
                frame = index
        elif op in (2, 4):
            x = signed(data[0])
            if op == 4:
                y = signed(data[1])
        elif op == 3:
            y = signed(data[0])
        elif op in (5, 6):
            delay = max(1, data[0] if op == 5 else (data[0] + data[1]) // 2)
            # Idle wait loops are frequently shared by the end of an attack.
            if one_shot and delay >= 60 and (time or action != "death"):
                break
            key = (at, frame, x, y, fixed, tuple(stack))
            if key in seen:
                loop = seen[key]
                break
            seen[key] = time
            time += delay
            frames.append([time, frame, x, y, int(fixed)])
        elif op == 7:
            pc = word(data)
        elif op in (8, 9, 10, 13, 14):
            dx, dy = (signed(data[2]), signed(data[3])) if op in (8, 9) else (0, 0)
            layers.append([time, word(data), dx, dy, int(op in (9, 14))])
        elif op == 0x3d:
            layers.append([time, -1, signed(data[0]), signed(data[1]), 1])
        elif op == 0x1e:
            # Include a representative fidget instead of stalling on an idle wait.
            if at not in choices and data[0] and action == "idle":
                choices.add(at)
                pc = word(data, 1)
        elif op in (0x16, 0x30):
            break
        elif op == 0x34:
            fixed = data[0] == 0
        elif op == 0x35:
            if len(stack) >= 8:
                break
            stack.append(pc)
            pc = word(data)
        elif op == 0x36:
            if not stack:
                break
            pc = stack.pop()
        elif op == 0x2b:
            frame = data[0]
    if not frames or (layers and layers[-1][0] >= time):
        frames.append([time+1, frame, x, y, int(fixed)])
    return dict(keys=frames, loop=loop, layers=layers)


def sheet(data, palette):
    """Keep original pivots and share pixel blocks reused by multiple directions."""
    count, width, height = struct.unpack_from("<3H", data)
    if not 1 <= count <= 1024 or not (0 < width <= 256 and 0 < height <= 256):
        raise ValueError("Bad PC animation dimensions.")
    boxes = [struct.unpack_from("<4BI", data, 6 + i*8) for i in range(count)]
    positions = {}
    pixels = bytearray()
    x = y = bottom = 0
    # Packing cropped rectangles by height avoids allocating full 128x128 cells.
    for i in sorted(range(count), key=lambda j: -boxes[j][3]):
        left, top, w, h, offset = boxes[i]
        key = (offset, w, h)
        if left+w > width or top+h > height or not w or not h:
            raise ValueError("Bad PC animation frame.")
        if key in positions:
            continue
        if x + w > gfx.WIDTH:
            y, x = bottom, 0
        bottom = max(bottom, y+h)
        if bottom > 4096:
            raise ValueError("PC animation atlas is too large.")
        _, _, canvas = gfx.first_frame(data, i)
        pixels.extend(bytes(bottom*gfx.WIDTH - len(pixels)))
        for j in range(h):
            start = (top+j)*width+left
            dest = (y+j)*gfx.WIDTH+x
            pixels[dest:dest+w] = canvas[start:start+w]
        positions[key] = (x, y)
        x += w
    rects = bytearray()
    for left, top, w, h, offset in boxes:
        x, y = positions[offset, w, h]
        rects.extend(struct.pack("<4H2h", x, y, w, h, left-width//2, top-height//2))
    return dict(png=gfx.encoded(gfx.indexed_png(gfx.WIDTH, pixels, palette, alpha=True)),
                rects=gfx.encoded(rects))


class Images:
    def __init__(self, fetch, motion, units):
        self.fetch = fetch
        self.images, sprites, self.names = (fetch("arr/" + n) for n in ("images.dat", "sprites.dat", "images.tbl"))
        self.count = len(self.images) // 38
        if self.count not in (755, 999):
            raise ValueError("Unknown PC image table.")
        self.pictures = [word(sprites, 2*word(motion, 2*units[k])) for k in range(228)]
        self.turrets = [word(units, 228+2*k) for k in range(228)]

    def path(self, pic, column=0):
        if not 0 <= pic < self.count:
            return None
        entry = dword(self.images, column*self.count + 4*pic)
        if not 0 < entry <= word(self.names):
            return None
        start = word(self.names, entry*2)
        end = self.names.find(b"\0", start)
        if end <= start:
            return None
        return "unit/" + self.names[start:end].decode("latin1").replace("\\", "/").lower()

    def mount(self, pic):
        path = self.path(pic, 26)
        if not path or not path.endswith(".lol"):
            return ""
        lo = self.fetch(path)
        count = dword(lo, 0)
        if not 0 < count <= 1024 or not dword(lo, 4):
            raise ValueError("Invalid PC turret positions.")
        return gfx.encoded(b"".join(struct.pack("bb", *struct.unpack_from("bb", lo, dword(lo, 8+4*i)))
                                    for i in range(count)))

    def compile(self, era, palette):
        code = self.fetch("scripts/iscript.bin")
        directory = headers(code)
        records, assets, ids, counts = {}, [], {}, {}
        mains = set(self.pictures)
        mounted = {pic for pic, sub in zip(self.pictures, self.turrets) if sub < 228}
        extra = set()
        for level in (0, 1):
            for pic in sorted(mains if not level else extra - mains):
                path = self.path(pic)
                if not path or not path.endswith(".grp"):
                    continue
                sid = dword(self.images, 10*self.count+pic*4)
                entries = directory.get(sid, ())
                if path not in ids:
                    try:
                        raw = self.fetch(path)
                        asset = sheet(raw, palette)
                        counts[path] = word(raw)
                    except (KeyError, ValueError, IndexError, struct.error):
                        if level:
                            continue
                        raise
                    ids[path] = len(assets)
                    assets.append(asset)
                clips = {}
                for index, action in ACTIONS.items():
                    if index >= len(entries) or not entries[index] or (level and index):
                        continue
                    initial = clips["idle"]["keys"][0][1] if clips else 0
                    if index in (5, 6):
                        attack = clips.get("attack" if index == 5 else "air")
                        if attack:
                            initial = attack["keys"][-1][1]
                    clip = track(code, entries[index], era, action, initial, counts[path])
                    if level:
                        clip["layers"] = []
                    for layer in clip["layers"]:
                        if layer[1] == -1:
                            layer[1] = pic + 1
                        extra.add(layer[1])
                    clips[action] = clip
                if "idle" not in clips:
                    clips["idle"] = dict(keys=[[1, 0, 0, 0, 0]], loop=0, layers=[])
                records[str(pic)] = dict(sheet=ids[path], turn=bool(self.images[self.count*4+pic]),
                                         shadow=self.images[self.count*8+pic] == 10,
                                         mount=self.mount(pic) if pic in mounted else "", clips=clips)
        for rec in records.values():
            for clip in rec["clips"].values():
                clip["layers"] = [row for row in clip["layers"] if str(row[1]) in records]
        return dict(version=1, pictures=self.pictures, images=records, sheets=assets)
