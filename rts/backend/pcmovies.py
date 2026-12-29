# SPDX-License-Identifier: GPL-3.0-or-later
"""Optional, mission-scoped SMK2 media, read from an already verified PC disc."""
import hashlib
import json
from pathlib import Path
import struct

INDEX = json.loads(Path(__file__).with_suffix(".json").read_text(encoding="utf8"))


def collect(member, read):
    """Never guess a movie from the map title or the order of uncut CHKs."""
    result = {}
    for clip in INDEX["routes"].get(member, {}).get("clips", ()):
        spec = INDEX["clips"][clip]
        try:
            raw = read("smk/" + clip + ".smk", spec["bytes"])
        except (KeyError, ValueError):
            return {}
        if len(raw) != spec["bytes"] or hashlib.sha256(raw).hexdigest() != spec["sha256"]:
            return {}
        result[clip] = raw
    return result


def write_response(out, packet):
    """Optional binary tail. Keep stdout JSON-compatible for ordinary readers."""
    clips = packet.get("films", {})
    if clips:
        packet = dict(packet, films=list(clips))
    data = json.dumps(packet, ensure_ascii=True, separators=(",", ":")).encode("ascii")
    if clips:
        out.write(b"LWM1" + struct.pack("<I", len(data)))
    out.write(data)
    if not clips:
        out.write(b"\n")
    for raw in clips.values():
        out.write(raw)
