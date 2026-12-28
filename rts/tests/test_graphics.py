# SPDX-License-Identifier: GPL-3.0-or-later
import json
from pathlib import Path
import struct
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
import assets
import graphics


class GraphicsTests(unittest.TestCase):
    def test_terrain_flip_and_lookup(self):
        tile = bytes(range(16))
        refs = struct.pack("<16H", 0, 1, *([0] * 14))
        mapping, atlas = graphics.terrain(tile, refs, bytes(52))
        self.assertEqual(mapping, bytes(32))
        self.assertEqual(atlas[:8], bytes([0, 1, 2, 3, 3, 2, 1, 0]))
        self.assertEqual(atlas[1024:1032], bytes([4, 5, 6, 7, 7, 6, 5, 4]))
        with self.assertRaises(ValueError):
            graphics.terrain(tile, bytes([2, 0]) + refs[2:], bytes(52))
        with self.assertRaises(ValueError):
            graphics.terrain(tile, refs, bytes(50) + b"\x01\0")

    def test_skip_repeat_literal_and_bounds(self):
        header = struct.pack("<3H4BIH", 1, 8, 3, 1, 1, 6, 1, 14, 2)
        w, h, pixels = graphics.first_frame(header + bytes([129, 67, 25, 2, 50, 12]))
        self.assertEqual((w, h), (8, 3))
        self.assertEqual(pixels[8:16], bytes([0, 0, 25, 25, 25, 50, 12, 0]))
        for stream in (b"\x00", b"\xff", b"\x06\x12"):
            with self.assertRaises(ValueError):
                graphics.first_frame(header + stream)

    def test_palette(self):
        rgb = graphics.rgb_palette(struct.pack(">H", 0xf801) + bytes(510))
        self.assertEqual(rgb[:3], bytes([255, 0, 0]))
        png = graphics.indexed_png(2, bytes([0, 1]), rgb, alpha=True)
        self.assertIn(b"tRNS", png)

    def test_invalid_asset_keys(self):
        for key in ("", "012/../", "000/000/000", "012/0?F", "path"):
            with self.assertRaises(ValueError):
                assets.bundle_for(key)

    @unittest.skipUnless(assets.pyzipper, "install rts/backend/requirements.txt")
    def test_encrypted_project(self):
        aes = assets.pyzipper
        password = b"synthetic test key"
        content = b"example"
        index = dict(version=1, revision="test", records={
            "008/000": dict(size=len(content), sha256=assets.checksum(content))})
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            lock = {}
            for name in (*assets.BUNDLES, assets.CATALOG):
                with aes.AESZipFile(folder / name, "x", encryption=aes.WZ_AES) as archive:
                    archive.setpassword(password)
                    archive.setencryption(aes.WZ_AES, nbits=256)
                    if name == assets.CATALOG:
                        archive.writestr("index.bin", json.dumps(index).encode())
                    else:
                        archive.writestr("008/000.bin", content)
                lock[name] = assets.checksum((folder / name).read_bytes())
            with assets.Project(folder, password, "test", lock) as project:
                self.assertEqual(project("008/000"), content)
            for wrong in (b"", b"incorrect"):
                with self.assertRaises(ValueError):
                    assets.Project(folder, wrong, "test", lock)
            (folder / "Maps.zip").write_bytes(b"truncated")
            with self.assertRaises(ValueError):
                assets.Project(folder, password, "test", lock)
