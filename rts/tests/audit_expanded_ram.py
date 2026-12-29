# SPDX-License-Identifier: GPL-3.0-or-later
"""Verify live Scout-Flight bindings in a raw Mupen64Plus-Next memory dump."""
import argparse
from pathlib import Path
import struct
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
import cart_runtime as rt

KSEG0 = 0x80000000
EXPECTED = {
    256: (65536, 0, 239, b"Rover", (1776, 1840)),
    257: (65537, 8, 243, b"Kestrel", (1936, 1840)),
}


def audit(raw, moved=None):
    if len(raw) != 8*1024*1024:
        raise ValueError("Supply raw 8 MiB RDRAM during Boot Camp with Scout-Flight.")
    code, _ = rt.runtime(len(EXPECTED))
    offset = rt.BASE-KSEG0
    if raw[offset:offset+len(code)] != code:
        ram = bytearray(len(raw))
        for i in range(4):
            ram[i::4] = raw[3-i::4]
        raw = ram
        if raw[offset:offset+len(code)] != code:
            raise ValueError("Expanded-unit code missing from RDRAM.")

    def read(fmt, address):
        if not KSEG0 <= address <= KSEG0+len(raw)-struct.calcsize(">"+fmt):
            raise ValueError("Invalid guest pointer")
        return struct.unpack_from(">"+fmt, raw, address-KSEG0)

    seen = set()
    for row in range(rt.LIVE, rt.ART, 16):
        sprite, actor, kind, editor = read("4I", row)
        if not sprite:
            continue
        if kind not in EXPECTED or kind in seen or row != rt.LIVE + ((sprite & 0x3ffc) << 2):
            raise ValueError("Unexpected live binding")
        seen.add(kind)
        obj, profile, image, name, origin = EXPECTED[kind]
        desc = rt.DEFS+(kind-rt.FIRST)*rt.STRIDE
        unit, native, key, art, primary, label = read("HHIIHx17s", desc)
        if (unit, native, key, primary, label.rstrip(b"\0")) != (kind, profile, obj, image, name):
            raise ValueError("Wrong descriptor")
        if editor != obj or not rt.ART <= art < rt.LIMIT or read("3H", art) != (17 if profile else 229, 32, 32):
            raise ValueError("Wrong sprite library")
        if read("I", actor+12)[0] != sprite or read("H", actor+100)[0] != native:
            raise ValueError("Actor does not reference the expected sprite and profile")
        main = read("I", sprite+24)[0]
        if read("H", main+8)[0] != primary or read("I", main+56)[0] != sprite:
            raise ValueError("Primary image does not belong to the registered sprite")
        point = read("HH", actor+40)
        if moved == kind and point == origin:
            raise ValueError("Unit still at spawn position")
        print(name.decode(), kind, "editor", editor, "position", point)
    if seen != EXPECTED.keys():
        raise ValueError("Missing live unit")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ram", type=Path)
    parser.add_argument("--moved", type=int, choices=list(EXPECTED))
    args = parser.parse_args()
    audit(args.ram.read_bytes(), args.moved)
