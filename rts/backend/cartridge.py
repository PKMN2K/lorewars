# SPDX-License-Identifier: GPL-3.0-or-later
"""Private bridge to the pinned StarCraft64-recomp tools.

Stdout contains one JSON message for the local editor. Do not capture output
in build logs, especially the in-memory map returned by the 'read' command.
"""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import struct
import sys
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
import assets
import graphics

TOOLS = Path(__file__).resolve().parent / "recomp" / "tools"
sys.path.insert(0, str(TOOLS))
import rom_info
import sc64_probe
from research import bolt_audit

BOLT_BASE = 0x12CA10
MAX_CHK = 8 * 1024 * 1024
TAGS = (b"TYPE", b"VER ", b"IVER", b"IVE2", b"VCOD", b"DIM ", b"OWNR")


def raw_leaf(image, row):
    start = row["rom_offset"]
    end = start + row["stored_bytes_consumed"]
    if not (0 <= start < end <= len(image)) or row["decoded_size"] > MAX_CHK:
        raise ValueError("Map exceeds supported bounds")
    if row["flags"] & 8:
        chunk = image[start:end]
    else:
        chunk, used = bolt_audit.decode(image, start, end, row["decoded_size"])
        if used != end:
            raise ValueError("Incorrect resource length")
    if len(chunk) != row["decoded_size"] or hashlib.sha256(chunk).hexdigest() != row["sha256"]:
        raise ValueError("Read disagrees with archive audit")
    return chunk


def describe(data):
    # The upstream probe is deliberately exploratory. First enforce exact
    # bounds, record widths and non-overlapping linear sections ourselves.
    if not 0 < len(data) <= MAX_CHK:
        raise ValueError("Invalid map length")
    pos, count = 0, 0
    ranges = {}
    while pos < len(data):
        count += 1
        if count > 65536 or pos + 8 > len(data):
            raise ValueError("Truncated or excessive map headers")
        tag, length = struct.unpack_from("<4sI", data, pos)
        pos += 8
        if length > len(data) - pos:
            raise ValueError("Invalid section length")
        if tag in (b"DIM ", b"MTXM", b"UNIT", b"ERA ", b"VER ", b"STR "):
            if tag in ranges:
                raise ValueError("Duplicate primary section")
            ranges[tag] = (pos, length)
        pos += length
    if ranges.get(b"DIM ", (0, 0))[1] != 4 or b"MTXM" not in ranges:
        raise ValueError("Map requires complete dimensions and terrain")
    for tag in (b"ERA ", b"VER "):
        if tag in ranges and ranges[tag][1] != 2:
            raise ValueError("Invalid version or tileset")
    w, h = struct.unpack_from("<HH", data, ranges[b"DIM "][0])
    if not (1 <= w <= 256 and 1 <= h <= 256) or ranges[b"MTXM"][1] != w * h * 2:
        raise ValueError("Terrain dimensions mismatch")
    unit_size = ranges.get(b"UNIT", (0, 0))[1]
    if unit_size % 36 or unit_size > 36 * 16384:
        raise ValueError("Invalid unit records")
    # Only pass validated string tables to the original title probe.
    if b"STR " in ranges:
        start, length = ranges[b"STR "]
        if length < 4:
            raise ValueError("Short string table")
        n, offset = struct.unpack_from("<HH", data, start)
        if n and (offset >= length or data.find(b"\0", start + offset, start + length) < 0):
            raise ValueError("Unterminated map title")
    meta = sc64_probe.chk_info(data)
    name = "".join(c for c in (meta.get("title") or "") if c.isprintable()).strip()[:60]
    return dict(title=name, width=w, height=h, units=unit_size // 36,
                tileset=meta.get("tileset", 0) & 7, sha256=hashlib.sha256(data).hexdigest())


def image_space(image):
    # A supplemental bank follows BOLT. Even zero bytes may be referenced.
    # Report the suffix as a measurement, never as permission to overwrite it.
    return dict(image_bytes=len(image), trailing_zeros=len(image)-len(image.rstrip(b"\0")))


def inventory(image, wanted=None, *, base=BOLT_BASE):
    tree = bolt_audit.audit(image, base)
    maps = []
    skipped = 0
    for row in tree["leaves"]:
        if wanted is not None and row["path"] != wanted:
            continue
        if bytes.fromhex(row["first_16_hex"])[:4] not in TAGS:
            continue
        try:
            data = raw_leaf(image, row)
            meta = describe(data)
        except (ValueError, struct.error):
            skipped += 1
            continue
        meta.update(id=row["path"], key=row["key"], offset=row["rom_offset"],
                    stored_bytes=row["stored_bytes_consumed"])
        if wanted is not None:
            return dict(map=meta, payload=base64.b64encode(data).decode("ascii"))
        maps.append(meta)
    if wanted is not None:
        raise ValueError("Missing or unsupported map entry")
    return dict(maps=maps, skipped=skipped, resources=tree["leaf_count"], storage=image_space(image))


def load_source(path):
    if not path.is_file() or not 64 <= path.stat().st_size <= 64 * 1024 * 1024:
        raise ValueError("Choose an N64 image or a single-ROM ZIP of up to 64 MiB")
    if path.suffix.lower() != ".zip":
        return rom_info.load_ntsc_u(path)
    try:
        with zipfile.ZipFile(path) as archive:
            candidates = [entry for entry in archive.infolist()
                          if Path(entry.filename).suffix.lower() in {".z64", ".v64", ".n64"}]
            if len(candidates) != 1 or candidates[0].file_size != 32 * 1024 * 1024:
                raise ValueError("Expected one 32 MiB N64 image in the ZIP")
            order, data = rom_info.normalize_rom(archive.read(candidates[0]))
    except (RuntimeError, zipfile.BadZipFile, EOFError) as exc:
        raise ValueError("Cannot read the ROM ZIP") from exc
    if hashlib.sha1(data).hexdigest() != rom_info.NTSC_U_SHA1:
        raise rom_info.RomError("Unrecognized ZIP contents")
    return order, data


def rom_entry(rom, member, *, layout=None):
    # After the exact revision check, resolve only the requested two-level
    # path. The full archive audit is performed when building the catalog.
    assets.bundle_for(member)
    table, count = BOLT_BASE + 16, rom[BOLT_BASE+11] or 256
    for depth, part in enumerate(member.split("/")):
        idx = int(part, 16)
        if not 0 <= idx < count:
            raise ValueError("Invalid resource number")
        entry = table + idx*16
        flags, _, _, kind, length, relative, key = struct.unpack_from(">4B3I", rom, entry)
        table = BOLT_BASE + relative
        if not BOLT_BASE <= table < len(rom) or bool(key) != (depth == 1):
            raise ValueError("Invalid resource table")
        count = kind or 256
    if not 0 < length <= MAX_CHK:
        raise ValueError("Invalid resource length")
    if flags & 8:
        end = table + length
        data = rom[table:end]
        if len(data) != length:
            raise ValueError("Truncated resource")
    else:
        data, end = bolt_audit.decode(rom, table, len(rom), length)
    if layout is not None:
        layout.update(entry=entry, offset=table, stored_bytes=end-table, raw=bool(flags & 8))
    return data, f"{key:08X}"


def read_map(fetch, member, key):
    if not member or not member.startswith("008/"):
        raise ValueError("Choose a scenario")
    data = fetch(member)
    info = describe(data)
    info.update(id=member, key=key)
    return dict(map=info, payload=graphics.encoded(data), art=graphics.render(fetch, info["tileset"]))


def request(command, path, member=None, password=None, *, cache=None, cinema=False, music=False):
    if command == "scenario" and Path(path).suffix.lower() == ".iso":
        import pcfirst
        if member != pcfirst.MEMBER:
            raise ValueError("Unexpected ISO password request.")
        command = "read"
    if command in ("catalog", "read") and Path(path).suffix.lower() == ".iso":
        import pcdisc
        return pcdisc.request(command, Path(path), member, describe, password=password, cache=cache, cinema=cinema, music=music)
    if command == "download":
        assets.download(path)
        return dict(revision=rom_info.NTSC_U_SHA1, installed=True)
    if command in ("assets", "scenario") and Path(path).suffix.lower() in (".001", ".zip"):
        import pcsource
        if pcsource.which(Path(path)) or Path(path).suffix == ".001":
            return pcsource.request(command, Path(path), member, password, describe, cache, cinema=cinema, music=music)
        import pcassets
        return pcassets.request(command, Path(path), member, password, describe, cache)
    if command in ("assets", "scenario"):
        with assets.Project(path, password, rom_info.NTSC_U_SHA1) as project:
            if command == "assets":
                return {k: project.index[k] for k in ("maps", "revision", "resources", "skipped", "order")}
            meta = next((item for item in project.index["maps"] if item["id"] == member), None)
            if meta is None:
                raise ValueError("Unknown scenario")
            result = read_map(project, member, meta["key"])
            order = "assets"
    else:
        order, rom = load_source(path)
        if command == "read":
            if not member or not member.startswith("008/"):
                raise ValueError("Choose an archive entry")
            storage = image_space(rom)
            data, key = rom_entry(rom, member, layout=storage)
            result = read_map(lambda k: data if k == member else rom_entry(rom, k)[0], member, key)
            result["storage"] = storage
        else:
            result = inventory(rom)
    result.update(order=order, revision=rom_info.NTSC_U_SHA1)
    return result


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("command", choices=("build", "catalog", "read", "assets", "scenario", "download"))
    ap.add_argument("rom", type=Path)
    ap.add_argument("member", nargs="?")
    ap.add_argument("--cache", type=Path, help="Optional Game Assets folder for PC recovery")
    ap.add_argument("--music", action="store_true", help="Include verified stereo PC music")
    ap.add_argument("--cinema", action="store_true", help="Attach verified campaign movies in a binary response")
    ap.add_argument("--output", type=Path)
    ap.add_argument("--patch", type=Path, help="Saved .lwpatch, otherwise one JSON line on stdin")
    ap.add_argument("--target", choices=("retail", "expanded", "homebrew"), default="retail")
    args = ap.parse_args()
    try:
        password = None
        if args.command in ("assets", "scenario"):
            password = sys.stdin.buffer.readline(1024).rstrip(b"\r\n")
        if args.command == "build":
            import rombuild
            if not args.output:
                raise ValueError("Specify a new output file with --output.")
            if args.patch:
                with args.patch.open("rb") as stream:
                    line = stream.read(MAX_CHK + 1)
            else:
                line = sys.stdin.buffer.readline(MAX_CHK + 1)
            if not line or len(line) > MAX_CHK:
                raise ValueError("Invalid or oversized build request.")
            result = rombuild.build(args.rom, args.member, json.loads(line), args.output, args.target)
        else:
            result = request(args.command, args.rom, args.member, password, cache=args.cache, cinema=args.cinema, music=args.music)
    except rom_info.RomError:
        result = {"error": "Unsupported cartridge. A matching StarCraft 64 USA dump is required."}
    except OSError:
        result = {"error": "Check the ROM, output directory and free space." if args.command == "build"
                  else "Could not read the selected file."}
    except (ValueError, struct.error, IndexError, KeyError, bolt_audit.AuditError) as error:
        result = {"error": str(error)}
    if args.music and "music" in result:
        import pcmusic
        pcmusic.write_bank(sys.stdout.buffer, result.pop("music"))
    if args.cinema:
        import pcmovies
        pcmovies.write_response(sys.stdout.buffer, result)
    else:
        print(json.dumps(result, ensure_ascii=True, separators=(",", ":")))
    return 1 if "error" in result else 0


if __name__ == "__main__":
    sys.exit(main())
