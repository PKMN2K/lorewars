# SPDX-License-Identifier: GPL-3.0-or-later
import base64
import hashlib
from pathlib import Path
import struct
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
import cartridge


def section(name, data):
    return struct.pack("<4sI", name, len(data)) + data


def scenario():
    unit = bytearray(36)
    struct.pack_into("<HHH", unit, 4, 48, 80, 13)
    unit[16] = 1
    return (section(b"VER ", struct.pack("<H", 205)) +
            section(b"DIM ", struct.pack("<HH", 4, 3)) +
            section(b"ERA ", b"\x03\0") +
            section(b"MTXM", struct.pack("<12H", *range(12))) +
            section(b"UNIT", unit) + section(b"STR ", b"\x01\0\x04\0Test valley\0") +
            section(b"ZEXT", b"opaque test payload"))


def archive(compressed):
    payload = scenario()
    header = bytearray(16)
    header[:4] = b"BOLT"
    header[11] = 1
    entry = struct.pack(">4B3I", 0 if compressed else 8, 0, 0, 1, len(payload), 32, 1234)
    if compressed:
        payload = b"".join(bytes([0x80 + len(run) - 1]) + run
                           for run in (payload[i:i+16] for i in range(0, len(payload), 16)))
    return bytes(header) + entry + payload


class CartridgeTests(unittest.TestCase):
    def test_recomp_scan_and_load(self):
        for compressed in (False, True):
            with self.subTest(compressed=compressed):
                rom = archive(compressed)
                catalog = cartridge.inventory(rom, base=0)
                self.assertEqual(len(catalog["maps"]), 1)
                item = catalog["maps"][0]
                self.assertEqual((item["title"], item["units"], item["width"], item["height"]),
                                 ("Test valley", 1, 4, 3))
                read = cartridge.inventory(rom, item["id"], base=0)
                self.assertEqual(base64.b64decode(read["payload"]), scenario())
                self.assertEqual(item["sha256"], hashlib.sha256(scenario()).hexdigest())

    def test_bad_resource(self):
        with self.assertRaises(ValueError):
            cartridge.inventory(archive(True)[:-1], base=0)
        with self.assertRaises(ValueError):
            cartridge.inventory(archive(False), "003", base=0)

    def test_bad_map(self):
        for data in (b"", scenario()[:-1], scenario()+section(b"DIM ", b"1234"),
                     scenario()+section(b"UNIT", b"x")):
            with self.assertRaises(ValueError):
                cartridge.describe(data)

    def test_revision_gate(self):
        raw = bytes.fromhex("80371240") + bytes(60)
        with tempfile.TemporaryDirectory() as folder:
            for order, lane in (("z64", 1), ("v64", 2), ("n64", 4)):
                payload = b"".join(raw[i:i+lane][::-1] for i in range(0, len(raw), lane))
                path = Path(folder) / ("dummy." + order)
                path.write_bytes(payload)
                self.assertEqual(cartridge.rom_info.normalize_rom(payload), (order, raw))
                with self.assertRaises(cartridge.rom_info.RomError):
                    cartridge.request("catalog", path)
                self.assertEqual(path.read_bytes(), payload)


if __name__ == "__main__":
    unittest.main()
