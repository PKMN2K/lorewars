# SPDX-License-Identifier: GPL-3.0-or-later
"""Verified, seekable view of a multipart AES ZIP on the source checkout."""
import hashlib
import io
import json
from pathlib import Path
import tempfile
import zlib

import assets
import pcdisc

INDEX = json.loads(Path(__file__).with_suffix(".json").read_text(encoding="utf8"))
DISCS = INDEX["discs"]
STEP = INDEX["volume_size"]


def which(path):
    return next((k for k, d in DISCS.items()
                 if path.name.lower() in (d["archive"], d["archive"] + ".001")), None)


def archive_spec(path, key):
    """Pick one complete manifest. Re-encrypting the same ISO changes every part."""
    previous = INDEX.get("previous", {}).get(key, [])
    if not previous:
        return DISCS[key]
    try:
        with path.open("rb") as first:
            digest = hashlib.sha256(first.read(STEP)).hexdigest()
    except OSError as exc:
        raise ValueError("Missing source file " + path.name) from exc
    for spec in (DISCS[key], *previous):
        if spec["parts"][0] == digest:
            return spec
    raise ValueError("Corrupt or unsupported source file " + path.name)


class Volumes(io.RawIOBase):
    """Bound memory to a single part. Verify each part before parsing it."""
    def __init__(self, path, spec):
        self.path, self.spec = path, spec
        self.pos, self.index, self.buf = 0, -1, b""
        self.split = path.suffix == ".001"
        if not self.split and path.stat().st_size != spec["bytes"]:
            raise ValueError("Wrong source ZIP length.")

    def readable(self):
        return True

    def seekable(self):
        return True

    def tell(self):
        return self.pos

    def seek(self, offset, whence=0):
        new = (0, self.pos, self.spec["bytes"])[whence] + offset
        if new < 0:
            raise OSError("Invalid source offset.")
        self.pos = new
        return new

    def readinto(self, target):
        view = memoryview(target)
        used = 0
        while used < len(view) and self.pos < self.spec["bytes"]:
            i, start = divmod(self.pos, STEP)
            if i != self.index:
                size = min(STEP, self.spec["bytes"] - i * STEP)
                file = self.path.with_suffix(f".{i+1:03d}") if self.split else self.path
                try:
                    with file.open("rb") as f:
                        if not self.split:
                            f.seek(i * STEP)
                        data = f.read(size + int(self.split))
                except OSError as exc:
                    raise ValueError("Missing source file " + file.name) from exc
                if len(data) != size or hashlib.sha256(data).hexdigest() != self.spec["parts"][i]:
                    raise ValueError("Corrupt source file " + file.name)
                self.index, self.buf = i, data
            count = min(len(view) - used, len(self.buf) - start)
            view[used:used+count] = self.buf[start:start+count]
            self.pos += count
            used += count
        return used


def unpack(path, key, destination, password):
    lib = assets.library()
    spec = archive_spec(path, key)
    try:
        with Volumes(path, spec) as stream, lib.AESZipFile(stream) as z:
            name = Path(spec["archive"]).with_suffix(".iso").name
            info = z.getinfo(name)
            if (z.namelist() != [name] or info.file_size != pcdisc.DISCS[key][2]
                    or not info.flag_bits & 1 or getattr(info, "wz_aes_strength", 0) != 3):
                raise ValueError("Unexpected source ZIP contents.")
            with z.open(info, pwd=password) as src, destination.open("xb") as out:
                while chunk := src.read(1024 * 1024):
                    out.write(chunk)
    except (RuntimeError, lib.BadZipFile, EOFError, zlib.error, KeyError) as exc:
        raise ValueError("Could not unlock the source ZIP. Check the password and parts.") from exc


def request(command, path, member, password, describe, cache=None, *, cinema=False, music=False):
    key = which(path)
    if not key or not password:
        raise ValueError("Select source-01.zip.001 or source-02.zip.001 and enter the password.")
    with tempfile.TemporaryDirectory(prefix="lw-source-") as tmp:
        folder = Path(tmp)
        iso = folder / (key + ".iso")
        unpack(path, key, iso, password)

        def unpack_companion(companion):
            for suffix in (".001", ""):
                other = path.with_name(DISCS[companion]["archive"] + suffix)
                if other.is_file() and not other.is_symlink():
                    unpack(other, companion, folder / (companion + ".iso"), password)
                    break

        def recover_music():
            # An unavailable expansion must not block an otherwise playable
            # StarCraft map. Only Zerg and open slot maps need this archive.
            try:
                unpack_companion("BW")
            except (ValueError, OSError):
                (folder / "BW.iso").unlink(missing_ok=True)

        if key == "BW" and command == "scenario":
            unpack_companion("SC")
        result = pcdisc.request("read" if command == "scenario" else "catalog", iso, member, describe,
                                source=path, cache=cache, password=password, cinema=cinema, music=music,
                                load_expansion=recover_music)
        result["revision"] = "pc-source-v1-" + key
        if "note" in result and key == "BW":
            result["note"] = "Keep both source ZIP sets together for shared artwork."
        return result
