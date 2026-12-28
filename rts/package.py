# SPDX-License-Identifier: MIT
"""Assemble desktop builds from a lorewars template and pinned dependency wheels."""
import argparse
import hashlib
from pathlib import Path
import shutil
import subprocess
import zipfile

RTS = Path(__file__).resolve().parent
REPO = RTS.parent
EMBED = "76f238f606250c87c6beac75dccd35ee99070a13490555936abb6cb64ecce3d0"


def unpack(archive, dest, digest):
    if hashlib.sha256(archive.read_bytes()).hexdigest() != digest:
        raise ValueError(f"Unexpected dependency hash for {archive.name}")
    with zipfile.ZipFile(archive) as z:
        z.extractall(dest)


def pack(args):
    windows = args.platform == "windows"
    target = args.output.resolve()
    target.mkdir(parents=True, exist_ok=False)
    binary = target / ("lorewars.exe" if windows else "lorewars")
    if args.strip:
        subprocess.run([args.strip, "-o", binary, args.template], check=True)
    else:
        shutil.copy2(args.template, binary)
    binary.chmod(0o755)
    subprocess.run([args.godot, "--headless", "--path", RTS / "studio", "--script",
                    RTS / "pack.gd", "--", target / "lorewars.pck"], check=True)
    for name in ["LICENSE.txt", "COPYRIGHT.txt", "AUTHORS.md"]:
        shutil.copyfile(REPO / name, target / name)
    shutil.copyfile(RTS / "chkforge/MappingCoreLib-LICENSE.txt", target / "MappingCoreLib-LICENSE.txt")
    shutil.copyfile(RTS / "README.md", target / "README.md")
    backend = target / "backend"
    backend.mkdir()
    for name in ("assets.py", "archives.json", "cartridge.py", "graphics.py", "COPYING", "requirements.txt",
                 "recomp/README.md", "recomp/LICENSE", "recomp/SHA256SUMS", "recomp/tools/private_paths.py",
                 "recomp/tools/sc64_probe.py", "recomp/tools/rom_info.py", "recomp/tools/research/bolt_audit.py"):
        (backend / name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(RTS / "backend" / name, backend / name)
    for line in (RTS / "wheels.sha256").read_text().splitlines():
        digest, path = line.split()
        if path.startswith(args.platform + "/"):
            unpack(args.wheels / path, backend / "vendor", digest)
    if windows:
        unpack(args.embed, backend / "python", EMBED)
    if not args.unpacked:
        with zipfile.ZipFile(target.with_suffix(".zip"), "x", compression=zipfile.ZIP_DEFLATED) as z:
            for path in sorted(target.rglob("*")):
                if path.is_file():
                    z.write(path, path.relative_to(target.parent))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("platform", choices=["windows", "linux"])
    parser.add_argument("template", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--wheels", required=True, type=Path)
    parser.add_argument("--embed", type=Path)
    parser.add_argument("--strip")
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--unpacked", action="store_true")
    pack(parser.parse_args())
