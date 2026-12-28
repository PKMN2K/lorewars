# SPDX-License-Identifier: GPL-3.0-or-later
"""Render the local N64 and PC tile and unit graphics to in-memory, indexed PNGs."""
from base64 import b64encode
import struct
import zlib

WIDTH = 1024


def encoded(data):
    return b64encode(data).decode("ascii")


def indexed_png(width, pixels, palette, *, alpha=False):
    if not width or len(pixels) % width or not pixels or len(palette) != 768:
        raise ValueError("Invalid atlas dimensions or palette")

    def chunk(tag, payload):
        crc = zlib.crc32(tag + payload)
        return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", crc)

    rows = b"".join(b"\0" + pixels[i:i + width] for i in range(0, len(pixels), width))
    header = struct.pack(">IIBBBBB", width, len(pixels) // width, 8, 3, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"PLTE", palette)
            + (chunk(b"tRNS", b"\0") if alpha else b"")
            + chunk(b"IDAT", zlib.compress(rows, level=2)) + chunk(b"IEND", b""))


def rgb_palette(data):
    if len(data) != 512:
        raise ValueError("Expected 256 N64 palette words")
    return bytes(((value >> shift) & 31) * 255 // 31
                 for (value,) in struct.iter_unpack(">H", data) for shift in (11, 6, 1))


def terrain(vr4, vx4, cv5, *, mini=4):
    # Minitiles are 4x4 on N64 and 8x8 on PC. A group holds 16 little-endian megatile IDs
    # after 20 bytes of terrain metadata. Each VX4 reference has a flip bit.
    if (mini not in (4, 8) or not vr4 or len(vr4) % (mini * mini) or not vx4 or len(vx4) % 32 or not cv5
            or len(cv5) % 52 or len(vx4) > 65536 * 32 or len(cv5) > 4096 * 52):
        raise ValueError("Invalid terrain tables")
    table = b"".join(cv5[i+20:i+52] for i in range(0, len(cv5), 52))
    count = len(vx4) // 32
    if any(tile >= count for (tile,) in struct.iter_unpack("<H", table)):
        raise ValueError("Invalid terrain group index")
    size = mini * 4
    cols = WIDTH // size
    pixels = bytearray(WIDTH * size * ((count + cols - 1) // cols))
    for index, refs in enumerate(struct.iter_unpack("<16H", vx4)):
        origin = (index // cols * WIDTH + index % cols) * size
        for slot, ref in enumerate(refs):
            source = (ref >> 1) * mini * mini
            if source + mini * mini > len(vr4):
                raise ValueError("Invalid minitile")
            dest = origin + ((slot // 4) * WIDTH + slot % 4) * mini
            for _ in range(mini):
                line = vr4[source:source + mini]
                pixels[dest:dest + mini] = line[::-1] if ref & 1 else line
                dest += WIDTH
                source += mini
    return table, pixels


def first_frame(data, index=0):
    # GRP header, frame box and offsets relative to the start of this frame.
    count, width, height = struct.unpack_from("<3H", data)
    if not 0 <= index < count:
        raise ValueError("Invalid frame index")
    x0, y0, w, h, base = struct.unpack_from("<4BI", data, 6 + index*8)
    if not (0 < count <= 4096 and 0 < w <= x0 + w <= width <= 256 and
            0 < h <= y0 + h <= height <= 256 and 6 + count * 8 <= base <= len(data)-2*h):
        raise ValueError("Invalid frame dimensions")
    pixels = bytearray(width * height)
    for y in range(h):
        offset = struct.unpack_from("<H", data, base + y*2)[0]
        if offset < 2*h:
            raise ValueError("Invalid row pointer")
        pos = base + offset
        x = 0
        dest = (y0 + y) * width + x0
        while x < w:
            cmd = data[pos]
            pos += 1
            run = cmd & (127 if cmd & 128 else 63)
            if not run or run + x > w:
                raise ValueError("Invalid row span")
            if not cmd & 128:
                if cmd & 64:
                    pixels[dest+x:dest+x+run] = bytes([data[pos]]) * run
                    pos += 1
                else:
                    if pos + run > len(data):
                        raise ValueError("Truncated pixel span")
                    pixels[dest+x:dest+x+run] = data[pos:pos+run]
                    pos += run
            x += run
    return width, height, pixels


def sprite_sheet(fetch, *, sources=None):
    # Resolve the first image through units -> flingy -> sprites -> images.
    images, units, flingy, sprites = [fetch(f"00C/{i:03X}") for i in range(4)]
    def resolve(kind):
        sprite = struct.unpack_from("<H", flingy, units[kind] * 2)[0]
        image = struct.unpack_from("<H", sprites, sprite * 2)[0]
        grp = struct.unpack_from("<I", images, image * 4)[0] - 1
        return f"{13 + grp // 256:03X}/{grp % 256:03X}" if 0 <= grp < 929 else None
    return pack_sprites(resolve, fetch, sources)


def pack_sprites(resolve, fetch, sources=None):
    lookup = {}
    rects = {}
    pixels = bytearray()
    x = y = bottom = 0
    for kind in range(228):
        grp = resolve(kind)
        if not grp:
            continue
        if grp not in rects:
            try:
                data = fetch(grp)
                w, h, frame = first_frame(data)
            except (struct.error, ValueError, IndexError, KeyError):
                continue  # A non-GRP or overlay-only object keeps its marker.
            if x + w > WIDTH:
                y, x = bottom, 0
            bottom = max(bottom, y + h)
            pixels.extend(bytes(bottom * WIDTH - len(pixels)))
            for i in range(h):
                start = (i + y) * WIDTH + x
                pixels[start:start+w] = frame[i*w:i*w+w]
            rects[grp] = [x, y, w, h]
            x += w
        if sources is not None:
            sources[kind] = grp
        lookup[str(kind)] = rects[grp]
    return lookup, pixels


def unit_labels(table):
    if len(table) < 458 or struct.unpack_from("<H", table)[0] < 228:
        raise ValueError("Incomplete unit names")
    names = []
    for kind in range(228):
        start = struct.unpack_from("<H", table, 2 + kind*2)[0]
        end = table.find(b"\0", start)
        if end < start:
            raise ValueError("Invalid unit label")
        label = table[start:end].decode("cp1252", errors="replace")
        names.append("".join(ch for ch in label if ch.isprintable()).strip()[:60])
    return names


def render(fetch, era):
    if era not in range(8):
        raise ValueError("Unsupported terrain set")

    def tile(n):
        return fetch(f"00B/{era*15+n:03X}")

    palette = rgb_palette(tile(4))
    table, floor = terrain(tile(0), tile(1), tile(3))
    rects, shapes = sprite_sheet(fetch)
    # Keep gameplay tables in the same ephemeral response as the artwork.
    # VF4 uses the VX4 megatile index. The CV5 build flag belongs to the group.
    groups = tile(3)
    play = dict(units=encoded(fetch("00C/001")), motion=encoded(fetch("00C/002")),
                weapons=encoded(fetch("00C/007")), flags=encoded(tile(2)),
                groups=encoded(groups[2::52]))
    return dict(play=play, table=encoded(table), terrain=encoded(indexed_png(WIDTH, floor, palette)),
                frames=rects, names=unit_labels(fetch("00A/004")), units=encoded(indexed_png(WIDTH, shapes, palette, alpha=True)))
