# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the actual exporter on a local, synthetic BOLT container."""
import random
import struct
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
import bolt_encode
import cartridge
import rombuild
from test_rombuild import scenario, changes, section


def fixture(raw=False):
    rom = bytearray(rombuild.RETAIL_SIZE)
    rom[:4] = bytes.fromhex("80371240")
    base = cartridge.BOLT_BASE
    rom[base:base+4] = b"BOLT"
    rom[base+11] = 12
    def row(pos, count, size, offset, key=0, flags=0):
        struct.pack_into(">B2xB3I", rom, base+pos, flags, count, size, offset, key)

    data = scenario()
    compressed = data if raw else bolt_encode.encode(data)
    row(16+8*16, 10, 999, 256)
    row(256+8*16, 10, len(data), 2048, 1122, 8 if raw else 0)
    row(256+9*16, 10, 4, 2048+len(compressed), 1123, 8)
    rom[base+2048:base+2048+len(compressed)+4] = compressed+b"NEXT"
    # Terrain group table for era 0.
    row(16+11*16, 49, 52, 1024)
    row(1024+3*16, 0, 52, 4096, 1124, 8)
    rom[-4112:-4096] = b"supplementalbank"
    return bytes(rom)


class TestExpansion(unittest.TestCase):
    def test_growth_and_boundaries(self):
        data = scenario()
        edited = data+section(b"TEST", random.Random(16).randbytes(777))
        for raw in (False, True):
            with self.subTest(raw=raw):
                src = fixture(raw)
                self.assertEqual(cartridge.image_space(src)["trailing_zeros"], 4096)
                with self.assertRaisesRegex(ValueError, "exceeds its slot"):
                    rombuild.repack(src, "008/008", data, edited)
                report = {}
                out = rombuild.repack(src, "008/008", data, edited, expand=True, report=report)
                self.assertEqual(len(out), 67108864)
                self.assertGreater(report["stored_bytes"], report["slot_bytes"])
                pos = cartridge.BOLT_BASE+256+8*16+4
                self.assertEqual(out[:pos], src[:pos])
                self.assertEqual(out[pos+8:len(src)], src[pos+8:])
                self.assertEqual(struct.unpack_from(">II", out, pos), (len(edited), len(src)-cartridge.BOLT_BASE))
                self.assertEqual(cartridge.rom_entry(out, "008/008"), (edited, "00000462"))
                self.assertEqual(cartridge.rom_entry(out, "008/009")[0], b"NEXT")
                self.assertEqual(cartridge.rom_entry(src, "008/008")[0], data)
                self.assertFalse(any(memoryview(out)[len(src)+report["stored_bytes"]:]))

    def test_expanded_output_and_no_op(self):
        src = fixture()
        data = scenario()
        unchanged = rombuild.repack(src, "008/008", data, data, expand=True)
        self.assertEqual(len(unchanged), 67108864)
        self.assertEqual(cartridge.rom_entry(unchanged, "008/008")[0], data)
        del unchanged
        doc = dict(changes(data), version=4, added=[[10, 10, 176, 11]])
        with tempfile.TemporaryDirectory() as folder, patch.object(cartridge, "load_source", return_value=("z64", src)):
            dest = Path(folder) / "map.n64"
            result = rombuild.build("input", "008/008", doc, dest, "expanded")
            self.assertEqual(result["size"], 67108864)
            self.assertTrue(result["storage"]["relocated"])
            order, image = cartridge.rom_info.normalize_rom(dest.read_bytes())
            self.assertEqual(order, "n64")
            self.assertEqual(cartridge.rom_entry(image, "008/008")[0],
                             rombuild.apply(data, doc, "008/008", 16))
            with self.assertRaisesRegex(ValueError, "protected"):
                rombuild.build("input", "008/008", doc, dest, "expanded")

    def test_invalid_source(self):
        with self.assertRaisesRegex(ValueError, "source mismatch"):
            rombuild.repack(fixture(), "008/008", b"wrong", scenario(), expand=True)
        with self.assertRaises(ValueError):
            rombuild.repack(bytes(64), "008/008", scenario(), scenario(), expand=True)
