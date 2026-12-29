# SPDX-License-Identifier: GPL-3.0-or-later
"""Collect only the portrait tracks addressed by one local PC mission."""
import base64
import re
import struct


def speakers(chk):
    result = set()
    i = 0
    while i + 8 <= len(chk):
        section, size = struct.unpack_from("<4sI", chk, i)
        i += 8
        if size > len(chk) - i:
            return set()
        if section in (b"MBRF", b"TRIG") and size % 2400 == 0:
            # Show Portrait establishes the slot used by later briefing lines.
            # A game transmission instead identifies its unit directly.
            wanted = 5 if section == b"MBRF" else 7
            for start in range(i, i + size, 2400):
                if chk[start + 2368] & 8:
                    continue
                for action in range(start + 320, start + 2368, 32):
                    op = chk[action + 26]
                    if not op:
                        break
                    if op == wanted and not chk[action + 28] & 2:
                        unit, = struct.unpack_from("<H", chk, action + 24)
                        if unit < 228:
                            result.add(unit)
        i += size
    return result


def stem(strings, index):
    if not index or index * 2 + 2 > len(strings):
        return ""
    count, = struct.unpack_from("<H", strings)
    start, = struct.unpack_from("<H", strings, index * 2)
    if index > count or start < 2 + count * 2:
        return ""
    path, end, _ = strings[start:start+128].partition(b"\0")
    path = path.replace(b"\\", b"/").lower()
    if not end or not re.fullmatch(rb"[a-z0-9_-]+/[a-z0-9_-]+", path):
        return ""
    return "portrait/" + path.decode("ascii")


def collect(chk, units, fetch, extra_units=()):
    """Use normalized units.dat offsets and the selected edition's portdata."""
    ids = speakers(chk).union(extra_units)
    if not ids or len(ids) > 32 or len(units) != 19876:
        return {}
    try:
        data, strings = fetch("arr/portdata.dat"), fetch("arr/portdata.tbl")
    except KeyError:
        return {}
    if len(data) not in (90*12, 110*12):
        return {}
    count = len(data) // 12
    faces, indexes, mapping = [], {}, {}
    budget = 2 * 1024 * 1024
    for unit in sorted(ids):
        portrait, = struct.unpack_from("<H", units, 14404 + unit * 2)
        if portrait >= count:
            continue
        paths = tuple(stem(strings, struct.unpack_from("<I", data, row*4)[0])
                      for row in (portrait, portrait + count))
        weights = tuple(data[field*count + portrait] for field in range(8, 12))
        key = paths, weights
        if key not in indexes:
            tracks = []
            for prefix in paths:
                track = [""] * 4
                for variant in range(4):
                    if not prefix:
                        break
                    try:
                        clip = fetch(prefix + str(variant) + ".smk")
                    except KeyError:
                        continue
                    if not 104 <= len(clip) <= 65536 or clip[:4] != b"SMK2":
                        continue
                    w, h, n, rate, flags = struct.unpack_from("<IIIiI", clip, 4)
                    if (w, h, rate, flags) != (60, 56, -10000, 0) or not 1 <= n <= 32:
                        continue
                    budget -= len(clip)
                    if budget < 0:
                        return {}
                    track[variant] = base64.b64encode(clip).decode("ascii")
                tracks.append(track)
            if not any(tracks[0]) and not any(tracks[1]):
                continue
            indexes[key] = len(faces)
            faces.append(dict(idle=tracks[0], talk=tracks[1], weights=list(weights)))
        mapping[str(unit)] = indexes[key]
    return dict(units=mapping, faces=faces) if faces else {}
