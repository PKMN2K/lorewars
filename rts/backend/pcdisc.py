# SPDX-License-Identifier: GPL-3.0-or-later
"""Read the two supported PC discs locally, without running their installers."""
from contextlib import ExitStack
import hashlib
from pathlib import Path
import struct
import tempfile

import graphics as gfx
import pcfirst
import pcanim
import pcportraits
from mpq_reader import Archive

DISCS = {
    "SC": ("StarCraft", b"STARCRAFT", 668573696, "ac1902f768215b34d24ce17a7052c5c0ea9e62e4839670a31b7559c9b1f3ce40"),
    "BW": ("Brood War", b"BROODWAR", 650532864, "d34df5ccd8f87b1b721e42ffa8e6293ab81f48001e644188c5a661585dbaa5e8"),
}
TILES = ("badlands", "platform", "install", "ashworld", "jungle", "desert", "ice", "twilight")
WEAPON_FIELDS = (2, 4, 1, 2, 4, 4, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 2, 2)
MOTION_FIELDS = (2, 4, 2, 4, 1, 1, 1)


def identify(path):
    size = path.stat().st_size
    if not path.is_file() or size not in {v[2] for v in DISCS.values()}:
        raise ValueError("Choose an unpacked StarCraft or Brood War PC ISO of a supported revision.")
    with path.open("rb") as stream:
        stream.seek(16 * 2048)
        sector = stream.read(72)
        for key, (_, label, length, digest) in DISCS.items():
            if size != length or sector[:7] != b"\x01CD001\x01" or sector[40:].rstrip(b" ") != label:
                continue
            stream.seek(0)
            h = hashlib.sha256()
            while block := stream.read(1024 * 1024):
                h.update(block)
            if h.hexdigest() == digest:
                return key
            # Accept a matching re-dump with just the seven damaged SC members
            # replaced. Every other byte, including the archive directory, must match.
            if key == "SC":
                stream.seek(0)
                h = hashlib.sha256()
                while stream.tell() < 445479090:
                    buf = stream.read(min(1024 * 1024, 445479090 - stream.tell()))
                    if not buf:
                        raise ValueError("Incomplete disc image.")
                    h.update(buf)
                stream.seek(467858142)
                while block := stream.read(1024 * 1024):
                    h.update(block)
                if h.hexdigest() == "7f6388fe725da177950179965d5ba0451f7fab2f3d0666209d54c6aed9009e32":
                    return key
    raise ValueError("Unsupported PC disc revision. Select one of the original supported ISO images.")


def companion(image, key="SC"):
    for path in image.parent.iterdir():
        if path.suffix.lower() != ".iso" or path == image or path.is_symlink():
            continue
        try:
            if path.stat().st_size == DISCS[key][2] and identify(path) == key:
                return path
        except (OSError, ValueError):
            continue
    return None


def widen(data, old, new, fields):
    if len(data) != old * sum(fields) or new < old:
        raise ValueError("Unexpected PC data layout.")
    result = bytearray()
    start = 0
    for width in fields:
        end = start + old * width
        result.extend(data[start:end])
        result.extend(bytes((new - old) * width))
        start = end
    return bytes(result)


def tables(fetch):
    u, f, w = (fetch("arr/" + n + ".dat") for n in ("units", "flingy", "weapons"))
    if len(u) == 19192:
        # 1.00 has no per-weapon hit counts or expansion-only byte.
        # Normalize just the preview tables. Original DATs are never patched.
        def attack(start):
            ids = u[start:start+228]
            return ids.replace(b"\x64", b"\x82") + bytes(int(x != 100) for x in ids)
        u = u[:5892] + attack(5892) + attack(6120) + u[6348:-456] + bytes(228) + u[-456:]
        f = widen(f, 184, 209, MOTION_FIELDS)
        w = widen(w, 100, 130, WEAPON_FIELDS)
    if (len(u), len(f), len(w)) != (19876, 3135, 5460):
        raise ValueError("Unsupported PC unit, weapon or movement layout.")
    return u, f, w


def ai_banks(fetch):
    """Opaque data for the bounded native interpreter. A bank may be absent on older discs."""
    result = []
    for path in ("scripts/aiscript.bin", "scripts/bwscript.bin"):
        try:
            data = fetch(path)
        except KeyError:
            data = b""
        if len(data) > 65536:
            raise ValueError("Unsupported campaign AI bank size.")
        result.append(gfx.encoded(data))
    return result


def research_tables(fetch):
    """Keep the exact disc version. The native rules interpret it with each map."""
    upgrades, tech = (fetch("arr/" + name + ".dat") for name in ("upgrades", "techdata"))
    counts = {(920, 432): (46, 24), (1281, 836): (61, 44)}.get((len(upgrades), len(tech)))
    if not counts:
        raise ValueError("Unsupported PC research tables.")
    strings = fetch("rez/stat_txt.tbl")
    names = []
    for data, count, column in ((upgrades, counts[0], 8), (tech, counts[1], 7)):
        for index in range(count):
            label, = struct.unpack_from("<H", data, 2 * (column * count + index))
            name = ""
            if label and label * 2 + 2 <= len(strings):
                offset, = struct.unpack_from("<H", strings, label * 2)
                name = strings[offset:offset+80].split(b"\0")[0].decode("cp1252", "replace").strip()
            names.append(name)
    return dict(upgrades=gfx.encoded(upgrades), tech=gfx.encoded(tech), names=names)


def render(fetch, era):
    stem = "tileset/" + TILES[era] + "."
    cv5, vf4, vr4, vx4, wpe = (fetch(stem + ext) for ext in ("cv5", "vf4", "vr4", "vx4", "wpe"))
    if len(wpe) != 1024 or len(vf4) != len(vx4):
        raise ValueError("Unexpected PC terrain layout.")
    palette = b"".join(wpe[i:i+3] for i in range(0, 1024, 4))
    table, floor = gfx.terrain(vr4, vx4, cv5, mini=8)
    u, f, w = tables(fetch)
    images = pcanim.Images(fetch, f, u, w)
    frames, shapes = gfx.pack_sprites(lambda k: images.path(images.pictures[k]), fetch)
    animations = {}
    if len(frames) == 228:
        animations["animations"] = images.compile(era, palette)
        animations["animations"]["campaign_ai"] = ai_banks(fetch)
        animations["animations"]["research"] = research_tables(fetch)
    play = dict(units=gfx.encoded(u), motion=gfx.encoded(f), weapons=gfx.encoded(w),
                flags=gfx.encoded(vf4), groups=gfx.encoded(cv5[2::52]))
    return dict(play=play, tile_pixels=32, table=gfx.encoded(table), **animations,
                terrain=gfx.encoded(gfx.indexed_png(gfx.WIDTH, floor, palette)),
                frames=frames, names=gfx.unit_labels(fetch("rez/stat_txt.tbl")),
                units=gfx.encoded(gfx.indexed_png(gfx.WIDTH, shapes, palette, alpha=True)))


def layers(stack, folder, disc, key, base_path):
    def add(arc, name):
        target = folder / (name + ".mpq")
        target.write_bytes(arc.read(("v105/" if name == "patch_rt" else "files/") + target.name))
        return stack.enter_context(Archive(target, False))

    archives = []
    if key == "BW":
        archives.extend((add(disc, "patch_rt"), add(disc, "broodat")))
        if base_path:
            archives.append(add(stack.enter_context(Archive(base_path, False)), "stardat"))
    else:
        archives.append(add(disc, "stardat"))

    def fetch(name):
        for source in archives:
            try:
                return source.read(name)
            except KeyError:
                pass
        raise KeyError(name)

    return fetch


def tileset_id(key, member):
    """T entries request an asset set for an original map, without a disc CHK."""
    for era in range(5 if key == "SC" else len(TILES)):
        if member == f"{key}-T{era}":
            return era
    return None


def attach_art(result, key, era, fetch, has_base, source, chk=None):
    if key == "BW" and not has_base:
        if "tileset" in result:
            raise ValueError(f"Keep both {source} together to create a Brood War map.")
        result["note"] = f"Keep both {source} together for shared terrain and units."
        if era < 5:
            result["basic"] = True
            return result
    result["art"] = render(fetch, era)
    if chk is not None and "mission_sounds" in result:
        result["portraits"] = campaign_portraits(chk, tables(fetch)[0], fetch, result)
    return result


def candidates(entries, key):
    for item in entries:
        name = item.path.lower()
        if name.startswith("campaign/") and name.endswith("/staredit/scenario.chk"):
            cat = "C"
        elif name.startswith("multimaps/") and name.endswith((".scm", ".scx")):
            cat = "M"
        else:
            continue
        yield f"{key}-{cat}{item.block:04d}", item


def campaign_portraits(chk, units, fetch, media):
    # The verified duplicate briefing shows the Protoss Advisor via the Nexus.
    return pcportraits.collect(chk, units, fetch, (154,) if "first_intro" in media else ())


def campaign_media(chk, item, entries, read):
    if item != pcfirst.ORIGINAL or hashlib.sha256(chk).hexdigest() != pcfirst.PC_SHA:
        return {"mission_sounds": mission_sounds(chk, item, entries, read)}
    # The cartridge points its five transmissions at blank.wav, but retains
    # the PC filenames in STR. Prefer the five actual mission recordings.
    result = {"mission_sounds": mission_sounds(chk, item, entries, read, (42, 40, 37, 39, 41, 58, 64, 67))}
    backup = pcfirst.tutorial_intro(entries, read)
    if backup:
        tutorial, raw, intro = backup
        result["first_intro"] = gfx.encoded(intro)
        # Only missing briefing lines can use the duplicate. The tutorial
        # has a different Fenix conversation, despite using similar names.
        clips = result["mission_sounds"]
        if any(key not in clips for key in ("58", "64", "67")):
            other = mission_sounds(raw, tutorial, entries, read)
            for key in ("58", "64", "67"):
                if key in other:
                    clips.setdefault(key, other[key])
    return result


def mission_sounds(chk, item, entries, read, extra_slots=()):
    """Resolve CHK sound references only inside the selected mission's WAV folder."""
    import io
    import wave

    suffix = 'staredit/scenario.chk'
    if not item.path.lower().endswith(suffix):
        return {}
    root = item.path.lower()[:-len(suffix)]
    files = {e.path.lower(): e for e in entries if e.path.lower().startswith(root + 'staredit/wav/')}
    slots, strings = set(extra_slots), b''
    cursor = 0
    while cursor + 8 <= len(chk):
        tag, size = struct.unpack_from('<4sI', chk, cursor)
        cursor += 8
        if size > len(chk) - cursor:
            return {}
        if tag == b'STR ':
            strings = chk[cursor:cursor+size]
        if tag in (b'TRIG', b'MBRF') and size % 2400 == 0:
            for record in range(cursor, cursor+size, 2400):
                for pos in range(record+320, record+2368, 32):
                    if not chk[pos+26]:
                        break
                    if not chk[pos+28] & 2 and chk[pos+26] in ((7, 8) if tag == b'TRIG' else (2, 8)):
                        slots.add(struct.unpack_from('<I', chk, pos+8)[0])
        cursor += size
    clips = {}
    budget = 24 * 1024 * 1024
    for sid in sorted(slots):
        if not sid or 2*sid+2 > len(strings) or sid > struct.unpack_from('<H', strings)[0]:
            continue
        start, = struct.unpack_from('<H', strings, 2*sid)
        path = strings[start:start+256].split(b'\0', 1)[0].decode('cp1252', 'replace').replace('\\', '/').lower()
        if not path.startswith('staredit/wav/') or not path.endswith('.wav') or '..' in path or ':' in path:
            continue
        e = files.get(root + path)
        if not e or not 44 <= e.size <= min(budget, 4*1024*1024) or len(clips) >= 128:
            continue
        try:
            raw = read(e)
            with wave.open(io.BytesIO(raw), 'rb') as src:
                rate, frames = src.getframerate(), src.getnframes()
                if (src.getnchannels() != 1 or src.getsampwidth() != 2 or
                        not 8000 <= rate <= 48000 or not 1 <= frames <= 90 * rate):
                    continue
                pcm = src.readframes(frames)
                if len(pcm) != frames*2:
                    continue
        except (KeyError, EOFError, ValueError, wave.Error, struct.error):
            continue  # Unavailable optional audio leaves the text and timing intact.
        budget -= len(pcm)
        clips[str(sid)] = [rate, gfx.encoded(pcm)]
    return clips


def read_chk(disc, item, folder):
    data = disc.read(item, 16 * 1024 * 1024)
    if item.path.lower().endswith(".chk"):
        return data
    tmp = folder / "multiplayer.map"
    tmp.write_bytes(data)
    with Archive(tmp, False) as arc:
        return arc.read("staredit/scenario.chk", 8 * 1024 * 1024)


def scenario_title(data, fallback):
    # SPRP is a one-based index into STR. The first string may be a sound
    # path or dialogue on PC campaign maps.
    pos, table, index = 0, b"", 0
    while pos + 8 <= len(data):
        tag, size = struct.unpack_from("<4sI", data, pos)
        pos += 8
        if pos + size > len(data):
            return fallback
        if tag == b"STR ":
            table = data[pos:pos+size]
        elif tag == b"SPRP" and size >= 2:
            index = struct.unpack_from("<H", data, pos)[0]
        pos += size
    if index and len(table) >= 2 + index*2 and index <= struct.unpack_from("<H", table)[0]:
        start = struct.unpack_from("<H", table, index*2)[0]
        end = table.find(b"\0", start)
        if end > start:
            name = table[start:end].decode("cp1252", errors="replace")
            fallback = "".join(c for c in name if c.isprintable()).strip()[:60]
    return "" if "\\" in fallback or fallback.lower().endswith(".wav") else fallback


def map_info(data, item, uid, describe):
    info = describe(data)
    info["title"] = scenario_title(data, info["title"])
    path = Path(item.path)
    if path.suffix.lower() == ".chk":
        mission = path.parts[-3]
        if mission == "tutorial":
            mission = path.parts[-4] + " tutorial"
        name = mission.replace("exp", "").capitalize()
        info["title"] = name + ("  /  " + info["title"] if info["title"] not in ("", "Untitled Scenario") else "")
    elif info["title"] in ("", "Untitled Scenario"):
        info["title"] = path.stem
    info.update(id=uid, key=item.block, path=item.path)
    return info


def scenario(disc, item, folder, uid, describe, source, cache, password, catalog):
    try:
        data = read_chk(disc, item, folder)
        return data, map_info(data, item, uid, describe)
    except (ValueError, KeyError, struct.error, IndexError):
        # A readable PC scenario always wins, including on a repaired disc.
        if uid != pcfirst.MEMBER or item != pcfirst.ORIGINAL:
            raise
        return pcfirst.recover(source, cache, password, catalog, describe)


def request(command, path, member, describe, *, source=None, cache=None, password=None, cinema=False, music=False, load_expansion=None):
    key = identify(path)
    result = dict(order="pc", revision="pc-iso-v1-" + key, game=DISCS[key][0])
    if command == "read" and not member:
        raise ValueError("Choose a PC scenario.")
    with tempfile.TemporaryDirectory(prefix="lorewars-") as temp, ExitStack() as stack:
        folder = Path(temp)
        disc = stack.enter_context(Archive(path))

        def attach_music(chk=None):
            if not music:
                return
            import pcmusic
            menu = command == "catalog"
            race = pcmusic.campaign_race(chk) if chk and "-C" in member else None
            other = None
            if key == "SC" and not menu and race in ("zerg", None):
                if load_expansion:
                    load_expansion()
                expansion = companion(path, "BW")
                if expansion:
                    other = stack.enter_context(Archive(expansion, False)).read
                else:
                    result["music_note"] = "Keep both discs together for the four damaged Zerg recordings."
            result["music"] = pcmusic.collect(key, disc.read, other, race=race, menu=menu)

        era = tileset_id(key, member)
        if command == "read" and era is not None:
            base = companion(path) if key == "BW" else None
            result.update(tileset=era, entry=member)
            attach_music()
            return attach_art(result, key, era, layers(stack, folder, disc, key, base), bool(base), "ISO images")
        entries = disc.entries()
        maps, errors = [], []
        for uid, item in candidates(entries, key):
            if command == "read" and member != uid:
                continue
            try:
                data, info = scenario(disc, item, folder, uid, describe, source or path,
                                      cache, password, command == "catalog")
            except (ValueError, KeyError, struct.error, IndexError) as exc:
                if command == "read":
                    if uid == pcfirst.MEMBER and isinstance(exc, ValueError):
                        raise
                    raise ValueError("This PC scenario could not be read.") from exc
                errors.append(item.path)
                continue
            if command == "catalog":
                maps.append(info)
                continue
            result.update(map=info, payload=gfx.encoded(data))
            attach_music(data)
            if "-C" in uid:
                result.update(campaign_media(data, item, entries, disc.read))
                if cinema:
                    import pcmovies
                    films = pcmovies.collect(uid, disc.read)
                    if films:
                        result["films"] = films
            if info.get("layout_source"):
                result["note"] = pcfirst.NOTE
            base = companion(path) if key == "BW" else None
            return attach_art(result, key, info["tileset"], layers(stack, folder, disc, key, base),
                              bool(base), "ISO images", data)
        if command == "read":
            raise ValueError("This map ID does not belong to the selected disc.")
        attach_music()
        result.update(maps=maps, resources=len(entries), skipped=len(errors), unreadable=errors)
        if errors == [pcfirst.ORIGINAL.path]:
            result["note"] = pcfirst.MISSING
        elif errors:
            result["note"] = "Unreadable  /  " + ", ".join(Path(p).parts[-3] if p.endswith(".chk") else Path(p).stem for p in errors[:3])
        elif key == "BW":
            result["note"] = "Keep the StarCraft ISO in this folder for shared art."
        return result
