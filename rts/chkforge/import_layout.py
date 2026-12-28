# SPDX-License-Identifier: MIT
"""Generate the editor's packed field layout from ChkForge's pinned MappingCoreLib."""
import argparse
from pathlib import Path
import re
import subprocess

FORGE = "03fa0c64a074206859f310fb704d13d7f1a6a04d"
CORE = "fc6c77856c528d959cabdc9b2aa27732128f6d8b"
ROOT = Path(__file__).resolve().parents[1]


def git(where, *args):
    return subprocess.check_output(["git", "-C", str(where), *args], text=True).strip()


def fields(header, name, size):
    block = header.split("__declspec(align(1)) struct " + name, 1)[1].split("REFLECT(" + name, 1)[0]
    sizes = {"u8": 1, "u16": 2, "u32": 4, "Sc::Unit::Type": 2}
    items = re.findall(r"^        (u8|u16|u32|Sc::Unit::Type) (\w+);", block, re.M)
    offset = 0
    lines = []
    for kind, attr in items:
        key = re.sub(r"(?<!^)(?=[A-Z])", "_", attr).upper()
        lines.append(f"const {name.upper()}_{key} := {offset}")
        offset += sizes[kind]
    if offset != size:
        raise ValueError(f"{name} layout changed")
    return [f"const {name.upper()}_SIZE := {size}"] + lines


def generate(forge, core):
    if git(forge, "rev-parse", "HEAD") != FORGE or git(forge, "rev-parse", "HEAD:Chkdraft/Chkdraft") != CORE:
        raise ValueError("Unexpected ChkForge revision or dependency")
    if git(core, "rev-parse", "HEAD") != CORE:
        raise ValueError("Unexpected MappingCoreLib revision")
    hdr = git(core, "show", "HEAD:MappingCoreLib/Chk.h")
    result = ["# Generated from ChkForge's MappingCoreLib. MIT, copyright 2015 Justin Forsberg.",
              "# See ../chkforge/MappingCoreLib-LICENSE.txt and import_layout.py.",
              "extends RefCounted", ""]
    result.extend(fields(hdr, "Unit", 36))
    result.extend(fields(hdr, "Location", 20))
    return "\n".join(result) + "\n"


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("forge", type=Path)
    ap.add_argument("--core", type=Path)
    ap.add_argument("--check", action="store_true")
    args = ap.parse_args()
    layout = generate(args.forge, args.core or args.forge / "Chkdraft/Chkdraft")
    target = ROOT / "studio/chk_layout.gd"
    if args.check:
        if layout != target.read_text(encoding="utf-8"):
            raise SystemExit("Layout mismatch")
    else:
        target.write_text(layout, encoding="utf-8")
