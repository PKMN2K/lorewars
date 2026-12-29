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


RECOMP_FILES = ("LICENSE", "tools/private_paths.py", "tools/sc64_probe.py",
                "tools/rom_info.py", "tools/research/bolt_audit.py")


def recomp_sources(rts=RTS):
    """Use the pinned PKMN2K checkout when present. Keep offline builds identical."""
    vendor = rts / "backend/recomp"
    checkout = rts / "upstream/StarCraft64-recomp"
    initialized = (checkout / ".git").exists()
    if initialized:
        def rev(root, name):
            return subprocess.check_output(["git", "-C", root, "rev-parse", "--verify", name],
                                           text=True).strip()

        commit = rev(rts.parent, "HEAD:rts/upstream/StarCraft64-recomp")
        if rev(checkout, "HEAD") != commit:
            raise ValueError("Run git submodule update --init -- rts/upstream/StarCraft64-recomp")
    checksums = {}
    for line in (vendor / "SHA256SUMS").read_text().splitlines():
        digest, name = line.split()
        checksums[name] = digest
    result = {}
    for name in RECOMP_FILES:
        data = (vendor / name).read_bytes()
        if hashlib.sha256(data).hexdigest() != checksums["rts/backend/recomp/" + name]:
            raise ValueError(f"Unexpected local recomp file {name}")
        if initialized:
            # Read the committed blob only. Ignore working files and build outputs.
            blob = subprocess.check_output(["git", "-C", checkout, "show", f"{commit}:{name}"])
            if blob != data:
                raise ValueError(f"Offline copy differs from PKMN2K/StarCraft64-recomp at {name}")
            data = blob
        result[name] = data
    return result


def unpack(archive, dest, digest):
    if hashlib.sha256(archive.read_bytes()).hexdigest() != digest:
        raise ValueError(f"Unexpected dependency hash for {archive.name}")
    with zipfile.ZipFile(archive) as z:
        z.extractall(dest)


def pack(args):
    sources = recomp_sources()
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
    player = target / ("StarCraft64X.exe" if windows else "StarCraft64X")
    shutil.copy2(binary, player)
    subprocess.run([args.godot, "--headless", "--path", RTS / "studio", "--script",
                    RTS / "pack.gd", "--", target / "StarCraft64X.pck", "--player"], check=True)
    for name in ["LICENSE.txt", "COPYRIGHT.txt", "AUTHORS.md"]:
        shutil.copyfile(REPO / name, target / name)
    shutil.copyfile(RTS / "chkforge/MappingCoreLib-LICENSE.txt", target / "MappingCoreLib-LICENSE.txt")
    shutil.copyfile(RTS / "README.md", target / "README.md")
    for name in ("Crosswind.lorewars", "Afterglow.lorewars", "Stormwatch.lorewars", "Highwater.lorewars", "Last-Crossing.lorewars", "Vesper.lorewars", "Amber-Ford.lorewars", "Vesper-Signal.lwcampaign", "Scout-Flight.lwpatch", "Rover.png", "Kestrel.png", "Flight-Deck.png", "Signals.png"):
        shutil.copyfile(RTS / "examples" / name, target / name)
    shutil.copyfile(RTS / "examples/Vanguard.lwpatch", target / "Vanguard.lwpatch")
    shutil.copyfile(RTS / "examples/Boot-Camp.lwpatch", target / "Boot-Camp.lwpatch")
    backend = target / "backend"
    backend.mkdir()
    for name in ("assets.py", "archives.json", "cartridge.py", "graphics.py",
                 "pcsource.py", "pcsource.json", "pcfirst.py", "get_sources.py", "mpq_reader.py", "pcdisc.py", "pcanim.py", "pcportraits.py", "pcmusic.py", "pcmusic.json", "pcmovies.py", "pcmovies.json", "pcassets.py", "disc_lib/Listfile.txt", "disc_lib/NOTICE.md",
                 "disc_lib/StormLib-license.txt", "disc_lib/StormLib64.dll" if windows else "disc_lib/StormLibLinux.so", "COPYING", "requirements.txt",
                 "cart_units.py", "cart_runtime.py", "cart_sprites.py",
                 "homebrew.py", "bolt_encode.py", "rombuild.py", "runtime.rdk", "RealityDevKit-LICENSE.md",
                 "recomp/README.md", "recomp/SHA256SUMS"):
        (backend / name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(RTS / "backend" / name, backend / name)
    for name, data in sources.items():
        destination = backend / "recomp" / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(data)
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
