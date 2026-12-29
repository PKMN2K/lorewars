# SPDX-License-Identifier: GPL-3.0-or-later
"""Recover only the missing Protoss 01 layout from the pinned encrypted map bank."""
import hashlib
import io
import json
from pathlib import Path
import struct
import zlib

import assets
from mpq_reader import Item

MEMBER = "SC-C0049"
ORIGINAL = Item("campaign/protoss/protoss01/staredit/scenario.chk", 146838, 49)
CART_SHA = "612f61f194e4a45a24b483940c7ff47a9af8399511ca1ec63449ae7e8ef4100a"
PC_SHA = "b6497872b4d912c3bcd9a6aae199f4b1d61f4e6f4660aad46836e91beb0fca6f"
TUTORIAL_SHA = "32ef9e86a07566c39d5434bd738c7decb328588763b128725ffbc522c16a6a41"
TITLE = "Protoss01  /  First Strike  [N64 layout, PC rules]"
NOTE = "First Strike uses the StarCraft 64 layout with PC artwork and rules."
MISSING = "First Strike needs Game Assets/Maps.zip. Run get_sources.py --maps-only."
BACKEND = Path(__file__).resolve().parent


def tutorial_intro(entries, read):
    """The PC Protoss tutorial carries a second copy of First Strike's briefing."""
    item = next((e for e in entries if e.path == "campaign/protoss/tutorial/staredit/scenario.chk"), None)
    if item is None or item.size != 126697:
        return None
    try:
        raw = read(item)
    except (KeyError, ValueError, EOFError):
        return None
    if hashlib.sha256(raw).hexdigest() != TUTORIAL_SHA:
        return None
    sections = {}
    pos = 0
    while pos < len(raw):
        tag, size = struct.unpack_from("<4sI", raw, pos)
        pos += 8
        if tag in (b"MBRF", b"STR "):
            sections[tag] = raw[pos:pos + size]
        pos += size
    return item, raw, sections[b"MBRF"] + sections[b"STR "]


def map_bank(source, cache):
    """The PC download and an existing Game Assets installation share Maps.zip."""
    root = BACKEND.parent
    if (root / "studio" / "project.godot").is_file():
        root = root.parent
    folders = [source.parent, root / "Game Assets"]
    if source.parent.name == "Source Files":
        folders.insert(0, source.parent.parent)
    if cache is not None:
        folders.append(cache)
    expected = json.loads((BACKEND / "archives.json").read_text(encoding="utf8"))["Maps.zip"]
    for folder in folders:
        path = folder / "Maps.zip"
        try:
            if not path.is_file() or path.is_symlink() or path.stat().st_size != 3866028:
                continue
            with path.open("rb") as stream:
                data = stream.read(3866029)
            if hashlib.sha256(data).hexdigest() == expected:
                return data
        except OSError:
            continue
    raise ValueError(MISSING)


def classic_layout(source):
    if hashlib.sha256(source).hexdigest() != CART_SHA:
        raise ValueError("Wrong StarCraft 64 mission.")
    # The verified 1.00-compatible sections include UNIS with all units set to
    # defaults. Remove the expansion tables that would take priority over them.
    result = bytearray()
    pos = 0
    while pos < len(source):
        tag, size = struct.unpack_from("<4sI", source, pos)
        end = pos + 8 + size
        if tag not in (b"IVE2", b"SWNM", b"PUPx", b"PTEx", b"UNIx", b"UPGx", b"TECx"):
            result.extend(source[pos:end])
        pos = end
    if hashlib.sha256(result).hexdigest() != PC_SHA:
        raise ValueError("Failed to verify the First Strike layout.")
    return bytes(result)


def recover(source, cache, password, catalog, describe):
    data = map_bank(source, cache)
    info = dict(id=MEMBER, key=ORIGINAL.block, path=ORIGINAL.path, title=TITLE,
                width=96, height=96, units=121, tileset=4, sha256=PC_SHA,
                layout_source="StarCraft 64 / 008/01E")
    if not password:
        if catalog:
            # A raw ISO needs no password. Ask only if this row is opened.
            return None, dict(info, needs_password=True)
        raise ValueError("Enter the Game Assets password for First Strike.")
    lib = assets.library()
    try:
        with lib.AESZipFile(io.BytesIO(data)) as bank:
            record = bank.getinfo("008/01E.bin")
            if record.file_size != 153240 or getattr(record, "wz_aes_strength", 0) != 3:
                raise ValueError("Invalid First Strike archive entry.")
            layout = classic_layout(bank.read(record, pwd=password))
    except (KeyError, RuntimeError, lib.BadZipFile, EOFError, zlib.error) as exc:
        raise ValueError("Could not unlock First Strike. Check the Game Assets password.") from exc
    meta = describe(layout)
    if any(info[k] != meta[k] for k in ("width", "height", "units", "tileset", "sha256")):
        raise ValueError("Unexpected First Strike scenario.")
    return layout, info
