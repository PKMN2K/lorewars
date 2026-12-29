# SPDX-License-Identifier: MIT
"""Build the desktop installer from two clean rts/package.py outputs."""
import argparse
import json
from pathlib import Path
import zipfile

from install import HERE, RELEASES, checksum, tree_hash


def build(dist, releases, output):
    payload = {}
    manifest = {}
    for platform, sha in RELEASES.items():
        base = "lorewars-" + platform + "-x64"
        source = releases / (base + ".zip")
        if checksum(source) != sha:
            raise ValueError("Unexpected runtime archive " + str(source))
        folder = dist / ("LoreWars-PC-" + platform + "-x64")
        ext = ".exe" if platform == "Windows" else ""
        with zipfile.ZipFile(source) as z:
            original = {p.filename[len(base) + 1:]: p for p in z.infolist() if not p.is_dir()}
            files = {p.relative_to(folder).as_posix(): p for p in folder.rglob("*") if p.is_file()}
            if not original.keys() <= files.keys():
                raise ValueError("Desktop build is missing runtime files")
            changed = []
            for name, p in sorted(files.items()):
                if p.is_symlink() or name.lower().endswith((".iso", ".zip.001", ".chk", ".n64", ".scx", ".scm",
                                                          ".smk", ".portraits", ".intro", ".audio", ".audio.ima", ".wav", ".pcm")):
                    raise ValueError("Unexpected desktop file " + name)
                if name in ("StarCraft64X" + ext, "lorewars" + ext):
                    if p.read_bytes() != z.read(original["lorewars" + ext]):
                        raise ValueError("Expected the pinned native template for " + platform)
                    continue
                if name in original and p.read_bytes() == z.read(original[name]):
                    continue
                if name in payload and p.read_bytes() != payload[name].read_bytes():
                    raise ValueError("Conflicting platform file " + name)
                payload[name] = p
                changed.append(name)
            manifest[platform] = {"files": changed, "sha256": tree_hash(folder)}

    with zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED) as z:
        def add(name, data):
            item = zipfile.ZipInfo("LoreWars-PC/" + name)
            item.external_attr = 0o100644 << 16
            z.writestr(item, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
        for name in ["install.py", "Install-Windows.cmd", "README.txt"]:
            data = (HERE / name).read_bytes().replace(b"\r\n", b"\n")
            add(name, data.replace(b"\n", b"\r\n") if name.endswith(".cmd") else data)
        add("manifest.json", json.dumps(manifest, indent=2).encode("utf-8"))
        for name, path in sorted(payload.items()):
            add("payload/" + name, path.read_bytes())
    print(output, checksum(output))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dist", type=Path, help="Folder containing both LoreWars-PC-*-x64 directories")
    parser.add_argument("releases", type=Path, help="Folder containing the original v0.1.0 runtime ZIPs")
    parser.add_argument("--output", type=Path, default=HERE / "LoreWars-PC.zip")
    args = parser.parse_args()
    build(args.dist, args.releases, args.output)
