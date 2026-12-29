# SPDX-License-Identifier: GPL-3.0-or-later
"""Original stereo samples from verified PC discs. No transcoder or disk cache."""
import hashlib
import json
from pathlib import Path
import struct

INDEX = json.loads(Path(__file__).with_suffix(".json").read_text(encoding="ascii"))
RACES = ("zerg", "terran", "protoss")
# Four unreadable members on the supported StarCraft image. Only the
# corresponding Brood War recordings have the same name and frame count.
RECOVER = ("zrdyroom", "zerg2", "zerg3", "zvict")


def campaign_race(chk):
    """Use the first human SIDE, including the Protoss bonus mission."""
    fields = {}
    pos = 0
    while pos + 8 <= len(chk):
        tag, size = struct.unpack_from("<4sI", chk, pos)
        pos += 8
        if tag in (b"OWNR", b"SIDE") and size == 12 and pos + size <= len(chk):
            fields[tag] = chk[pos:pos + size]
        pos += size
    if len(fields) == 2:
        for i, owner in enumerate(fields[b"OWNR"][:8]):
            if owner in (2, 6):
                side = fields[b"SIDE"][i]
                return RACES[side] if side < 3 else None
    return None


def tracks(key, race=None):
    yield "title"
    for side in RACES:
        if race and race != side:
            continue
        yield side[0] + "rdyroom"
        for n in range(1, 4):
            yield side + str(n)
        yield side[0] + "vict"
        yield side[0] + "defeat"
    if key == "BW" and race in (None, "zerg"):
        yield "radiofreezerg"


def recording(key, name, read):
    spec = INDEX[key + "-" + name]
    size = spec["bytes"]
    try:
        raw = read("music/" + name + ".wav", size + 1024)
    except (KeyError, ValueError, OSError):
        return None
    # The disc WAVs have canonical PCM headers. Exclude trailing LIST and
    # smpl chunks, which would otherwise become an audible click at the end.
    header = struct.pack("<4s4sIHHIIHH4sI", b"WAVE", b"fmt ", 16, 1, 2,
                         22050, 88200, 4, 16, b"data", size)
    if raw[:4] != b"RIFF" or raw[8:44] != header or len(raw) < size + 44:
        return None
    pcm = memoryview(raw)[44:44 + size]
    if hashlib.sha256(pcm).hexdigest() != spec["sha256"]:
        return None
    return pcm


def collect(key, read, other=None, *, race=None, menu=False):
    """The picker needs only the title. Open slots need all three playlists."""
    result = {}
    for name in (("title",) if menu else tracks(key, race)):
        source = key
        fetch = read
        if key == "SC" and name in RECOVER:
            if other is None:
                continue
            source, fetch = "BW", other
        pcm = recording(source, name, fetch)
        if pcm is not None:
            result[source + "-" + name] = pcm
    return result


def write_bank(out, bank):
    """Small bounded directory followed by independently readable PCM blocks."""
    if bank:
        directory = json.dumps(list(bank), separators=(",", ":")).encode("ascii")
        out.write(b"LWS1" + struct.pack("<I", len(directory)) + directory)
        for pcm in bank.values():
            out.write(pcm)
