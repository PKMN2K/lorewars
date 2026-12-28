# SPDX-License-Identifier: MIT
"""Recreate the tested desktop package with the pinned LoreWars release binaries."""
from pathlib import Path
import hashlib
import json
import os
import shutil
import sys
import tempfile
import urllib.request
import zipfile

HERE = Path(__file__).resolve().parent
BASE = "https://github.com/PKMN2K/lorewars/releases/download/v0.1.0/"
RELEASES = {
    "Linux": "0a31b874007f6f05c859dcf9d9078eb89f9a460ef772a76995cfe641a9f65eb2",
    "Windows": "33f1bdb8a3b99d31e41d57bc94e66544f6c33dfc4931560bf7f03343e21738ef",
}


def checksum(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def tree_hash(folder):
    h = hashlib.sha256()
    for file in sorted(p.relative_to(folder).as_posix() for p in folder.rglob("*") if p.is_file()):
        h.update((checksum(folder / file) + "  " + file + "\n").encode("utf-8"))
    return h.hexdigest()


def install(platform, supplied=None):
    manifest = json.loads((HERE / "manifest.json").read_text(encoding="utf-8"))[platform]
    target = HERE / ("LoreWars-PC-" + platform + "-x64")
    if target.exists():
        raise FileExistsError("Choose a fresh folder. Your existing installation is at " + str(target))
    ext = ".exe" if platform == "Windows" else ""
    release = "lorewars-" + platform + "-x64"
    name = release + ".zip"
    with tempfile.TemporaryDirectory(dir=HERE) as scratch:
        work = Path(scratch)
        archive = supplied if supplied is not None else HERE / name
        if supplied is None and not archive.exists():
            print("Downloading the LoreWars desktop runtime from GitHub ...")
            archive = work / name
            with urllib.request.urlopen(BASE + name, timeout=120) as src, archive.open("xb") as dest:
                shutil.copyfileobj(src, dest)
        if checksum(archive) != RELEASES[platform]:
            raise ValueError("Expected the original v0.1.0 runtime ZIP from PKMN2K/lorewars.")
        with zipfile.ZipFile(archive) as original:
            original.extractall(work)
        root = work / release
        binary = root / ("lorewars" + ext)
        binary.chmod(0o755)
        shutil.copy2(binary, root / ("StarCraft64X" + ext))
        for name in manifest["files"]:
            output = (root / name).resolve()
            if not output.is_relative_to(root.resolve()):
                raise ValueError("Unexpected installation path.")
            output.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(HERE / "payload" / name, output)
        if tree_hash(root) != manifest["sha256"]:
            raise ValueError("Installed files differ from the tested desktop build.")
        root.rename(target)
    print("Ready. Open " + str(target / ("lorewars" + ext)))


if __name__ == "__main__":
    try:
        install("Windows" if os.name == "nt" else "Linux", Path(sys.argv[1]) if len(sys.argv) > 1 else None)
    except (OSError, ValueError, zipfile.BadZipFile) as exc:
        print("Installation stopped.", exc)
        sys.exit(1)
