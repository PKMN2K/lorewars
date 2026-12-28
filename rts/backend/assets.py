# SPDX-License-Identifier: GPL-3.0-or-later
"""Local, authenticated access to the Game Assets project. Never unzip to disk."""
import hashlib
import json
from pathlib import Path
import re
import sys
import zlib

ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT / "vendor"))
try:
    import pyzipper
except ImportError:
    pyzipper = None

BUNDLES = ("Maps.zip", "Terrain.zip", "Units.zip", "Media.zip", "Extras.zip")
CATALOG = "Catalog.zip"
MAX_ITEM = 8 * 1024 * 1024


def library():
    if pyzipper is None:
        raise ValueError("Game Assets requires pyzipper. See the setup instructions.")
    return pyzipper


def bundle_for(key):
    if key == "supplement":
        return "Extras.zip"
    if not re.fullmatch(r"0[0-9A-F]{2}/0[0-9A-F]{2}", key):
        raise ValueError("Invalid asset identifier")
    bank = int(key[:3], 16)
    if bank < 8:
        return "Media.zip"
    if bank < 11:
        return "Maps.zip"
    if bank == 11:
        return "Terrain.zip"
    if bank < 18:
        return "Units.zip"
    return "Extras.zip"


def checksum(payload):
    return hashlib.sha256(payload).hexdigest()


def verify_archives(folder, lock):
    for name in (CATALOG, *BUNDLES):
        path = folder / name
        if (not path.is_file() or path.stat().st_size > 64 * 1024 * 1024 or
                checksum(path.read_bytes()) != lock[name]):
            raise ValueError("Missing or changed " + name + ". Restore the matching Game Assets folder.")


class Project:
    def __init__(self, folder, password, revision, lock=None):
        library()
        if not password:
            raise ValueError("Enter the Game Assets password.")
        if lock is None:
            lock = json.loads((ROOT / "archives.json").read_text(encoding="utf8"))
        verify_archives(folder, lock)
        self.folder = folder
        self.password = password
        self.handles = {}
        try:
            self.index = json.loads(self._read(CATALOG, "index.bin"))
            if self.index.get("version") != 1 or self.index.get("revision") != revision:
                raise ValueError("Incompatible Game Assets revision")
        except Exception:
            self.close()
            raise

    def _read(self, name, member):
        try:
            if name not in self.handles:
                self.handles[name] = pyzipper.AESZipFile(self.folder / name, "r")
            archive = self.handles[name]
            info = archive.getinfo(member)
            if (not info.flag_bits & 1 or getattr(info, "wz_aes_strength", 0) != 3
                    or not 0 < info.file_size <= MAX_ITEM):
                raise ValueError("Expected a bounded AES-256 ZIP entry")
            return archive.read(info, pwd=self.password)
        except (RuntimeError, pyzipper.BadZipFile, zlib.error, EOFError, KeyError) as exc:
            raise ValueError("Could not unlock Game Assets. Check the password and files.") from exc

    def __call__(self, key):
        record = self.index["records"].get(key)
        if not record:
            raise ValueError("Missing asset")
        data = self._read(bundle_for(key), key + ".bin")
        if len(data) != record["size"] or checksum(data) != record["sha256"]:
            raise ValueError("Asset failed verification")
        return data

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.close()

    def close(self):
        for archive in self.handles.values():
            archive.close()
        self.handles.clear()
        self.password = None


def download(folder):
    """Optional first-use fetch. Only the six encrypted, pinned files travel."""
    import tempfile
    import urllib.request

    commit = "ae39b607e247764f305a0e3ed9dd844c3c114aa1"
    url = f"https://raw.githubusercontent.com/PKMN2K/lorewars/{commit}/Game%20Assets/"
    lock = json.loads((ROOT / "archives.json").read_text(encoding="utf8"))
    folder.mkdir(parents=True, exist_ok=True)
    for name in (*BUNDLES, CATALOG):
        path = folder / name
        if path.exists():
            if path.is_file() and path.stat().st_size < 64 * 1024 * 1024 and checksum(path.read_bytes()) == lock[name]:
                continue
            raise ValueError("A local ZIP differs from this version. Move it aside and retry.")
        try:
            with urllib.request.urlopen(url + name, timeout=35) as response:
                data = response.read(64 * 1024 * 1024)
        except OSError as exc:
            raise ValueError("Download failed. Place the Game Assets folder beside the editor to use it offline.") from exc
        if checksum(data) != lock[name]:
            raise ValueError("Downloaded ZIP did not match the expected file.")
        with tempfile.NamedTemporaryFile(dir=folder, delete=False) as dst:
            dst.write(data)
        temp = Path(dst.name)
        try:
            temp.replace(path)
        finally:
            temp.unlink(missing_ok=True)
    verify_archives(folder, lock)
