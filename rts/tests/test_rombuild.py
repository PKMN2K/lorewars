# SPDX-License-Identifier: GPL-3.0-or-later
import hashlib
import os
from pathlib import Path
import random
import struct
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
import bolt_encode
import cartridge
import homebrew
import rombuild


def section(key, value):
    return struct.pack("<4sI", key, len(value)) + value


def scenario():
    grid = struct.pack("<12H", *range(12))
    unit = struct.pack("<I6H4BI12s", 1, 48, 80, 13, 0, 8, 3, 1, 87, 0, 0, 0, b"preserve me!")
    return (section(b"VER ", struct.pack("<H", 205)) + section(b"DIM ", struct.pack("<HH", 4, 3))
            + section(b"ERA ", bytes(2)) + section(b"MTXM", grid) + section(b"UNIT", unit)
            + section(b"TILE", grid) + section(b"TEST", b"opaque bytes"))


def changes(data):
    return dict(version=3, entry="008/008", source_sha256=hashlib.sha256(data).hexdigest(),
                terrain=[[1, 15]], units=[[0, 8, 40, 7, 6]])


class TestCodec(unittest.TestCase):
    def test_round_trip(self):
        rng = random.Random(64)
        for n in [1, 2, 3, 15, 16, 17, 31, 127, 128, 255, 256, 511, 512, 513, 8192]:
            raw = rng.randbytes(n)
            for buf in (raw, raw * 2, bytes(n), bytes(x & 3 for x in raw)):
                enc = bolt_encode.encode(buf)
                self.assertEqual(cartridge.bolt_audit.decode(enc, 0, len(enc), len(buf)), (buf, len(enc)))

    def test_cartridge_prefix_order(self):
        # The software decoder misses this ordering constraint. On the US
        # cartridge a 1084-byte history reference must start with the shared byte.
        self.assertEqual(bolt_encode._reference(1084, 15), bytes.fromhex("95 c3 3b"))
        for d in [1, 16, 17, 64, 65, 1024, 1084, 4096, 65537, 262144]:
            for n in [8, 9, 10, 15, 33, 34, 35, 259, 260, 1029, 8198]:
                code = bolt_encode._reference(d, n)
                for i, c in enumerate(code):
                    if 0x90 <= c < 0xa0:
                        self.assertEqual(i, 0)
                prefix = bytes(range(251)) * ((d+250)//251)
                raw = prefix[:d]
                encoded = bolt_encode._literal(raw) + code
                result, end = cartridge.bolt_audit.decode(encoded, 0, len(encoded), d+n)
                self.assertEqual(end, len(encoded))
                self.assertEqual(result, (raw * (2+n//d))[:d+n])

    def test_order_and_template(self):
        raw = bytes.fromhex("80371240") + bytes(60)
        for order, magic in (("n64", "40123780"), ("z64", "80371240"), ("v64", "37804012")):
            self.assertEqual(rombuild.byte_order(raw, order)[:4].hex(), magic)
        template = homebrew.TEMPLATE.read_bytes()
        self.assertEqual(hashlib.sha256(template[:-32]).digest(), template[-32:])
        self.assertLess(len(template), homebrew.DATA_OFFSET)
        self.assertEqual(template[32:43], b"LoreWars 64")
        self.assertEqual(homebrew.HEADER.size, 80)
        self.assertEqual(homebrew.SPAWN.size, 12)


class TestBuild(unittest.TestCase):
    def test_append_preserves_opaque_fields_and_both_terrain_layers(self):
        data = scenario()
        doc = dict(changes(data), version=4, added=[[10, 10, 176, 11]])
        out = rombuild.apply(data, doc, "008/008", 16)
        self.assertEqual(cartridge.describe(out)["units"], 2)
        pos, size = rombuild.sections(out)[b"UNIT"]
        self.assertEqual(size, 72)
        self.assertEqual(out[pos+17:pos+36], data[pos+17:pos+36])
        self.assertEqual(struct.unpack_from("<3H", out, pos+4), (8, 40, 7))
        self.assertEqual(out[pos+16], 6)
        self.assertEqual(struct.unpack_from("<I3H", out, pos+36), (2, 10, 10, 176))
        self.assertEqual(struct.unpack_from("<I", out, pos+56)[0], 1500)
        for tag in (b"TILE", b"MTXM"):
            start = rombuild.sections(out)[tag][0]
            self.assertEqual(struct.unpack_from("<H", out, start+2)[0], 15)
        self.assertTrue(out.endswith(section(b"TEST", b"opaque bytes")))

    def test_reject(self):
        data = scenario()
        for bad in (dict(entry="008/009"), dict(source_sha256="bad"), dict(fog=[[2, 1]]),
                    dict(objects={"units": [[0, 1, 2, 3]]}), dict(locations=[[0, 1, 2, 3, 4]]),
                    dict(version=4), dict(added=[[1, 2, 3, 4]]), dict(terrain=[[0, 99]]),
                    dict(terrain=[[1, 10], [1, 11]]), dict(units=[[1, 0, 0, 0, 0]]),
                    dict(units=[[0, 128, 0, 0, 0]]), dict(units=[[0, 0, 0, True, 0]]),
                    dict(version=4, added=[[0, 0, 228, 0]])):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                rombuild.apply(data, {**changes(data), **bad}, "008/008", 16)

    def test_no_clobber(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "draft.z64"
            rombuild.write_new(path, b"saved")
            with self.assertRaises(ValueError):
                rombuild.write_new(path, b"again")
            self.assertEqual(path.read_bytes(), b"saved")

    @unittest.skipUnless(os.environ.get("LOREWARS_TEST_ROM"), "optional private cartridge check")
    def test_real_image(self):
        source = Path(os.environ["LOREWARS_TEST_ROM"])
        _, rom = cartridge.load_source(source)
        member = "008/008"
        original = cartridge.rom_entry(rom, member)[0]
        doc = dict(changes(original), version=4, added=[[1968, 1936, 7, 1]],
                   terrain=[[y*64+x, 98+(x+y)%4] for y in range(52, 55) for x in range(50, 55)],
                   units=[[8, 1888, 1856, 5, 1]])
        new = rombuild.apply(original, doc, member, 26640)
        self.assertIs(rombuild.repack(rom, member, original, original), rom)
        with patch.object(bolt_encode, "encode", return_value=bytes(len(original))):
            with self.assertRaisesRegex(ValueError, "exceeds its slot"):
                rombuild.repack(rom, member, original, new)
        with tempfile.TemporaryDirectory() as folder:
            edited = Path(folder) / "edited.n64"
            rombuild.build(source, member, doc, edited)
            image = cartridge.rom_info.normalize_rom(edited.read_bytes())[1]
            self.assertEqual(cartridge.rom_entry(image, member)[0], new)
            self.assertEqual(rom[:0x101000], image[:0x101000])
            for index in range(8, 104):
                key = f"008/{index:03X}"
                if key != member:
                    self.assertEqual(cartridge.rom_entry(image, key), cartridge.rom_entry(rom, key))
            private = Path(folder) / "preview.z64"
            rombuild.build(source, member, doc, private, "homebrew")
            output = private.read_bytes()
            self.assertEqual(len(output), 4*1024*1024)
            bank = output[homebrew.DATA_OFFSET:]
            header = homebrew.HEADER.unpack_from(bank)
            self.assertEqual(header[0], b"LW01")
            self.assertEqual(header[2:5], (64, 64, 19))
            self.assertEqual(header[6], 1)
            self.assertEqual(header[14:20], (1424, 1936, 1728, 1824, 2000, 2000))
            self.assertEqual(homebrew.SPAWN.unpack_from(bank, header[10]-12)[:4], (1968, 1936, 7, 1))
            self.assertEqual(struct.unpack_from(">H", bank, 80+512+5*64+28)[0], 150)
            self.assertEqual(struct.unpack_from(">H", bank, 80+512+5*64+44)[0], 30)
            self.assertEqual(struct.unpack_from(">H", bank, 80+512+7*64+28)[0], 60)


if __name__ == "__main__":
    unittest.main()
