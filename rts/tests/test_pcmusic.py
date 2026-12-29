# SPDX-License-Identifier: GPL-3.0-or-later
"""No game assets required. Exercise the import and binary music protocol."""
import hashlib
import io
import json
from pathlib import Path
import struct
import sys
import unittest
from unittest.mock import patch
import wave

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
import pcmusic as music


class MusicTests(unittest.TestCase):
    def test_inventory(self):
        keys = {key + "-" + name for key in ("SC", "BW") for name in music.tracks(key)
                if key != "SC" or name not in music.RECOVER}
        self.assertEqual(set(music.INDEX), keys)
        self.assertEqual(len(keys), 35)
        for spec in music.INDEX.values():
            self.assertEqual(spec["bytes"] % 4, 0)
            self.assertLess(spec["bytes"], 48 * 1024 * 1024)
            self.assertEqual(len(bytes.fromhex(spec["sha256"])), 32)
        for side in music.RACES:
            self.assertGreater(music.INDEX["BW-" + side + "1"]["bytes"],
                               music.INDEX["SC-" + side + "1"]["bytes"])

    def test_selector(self):
        owner = b"OWNR" + struct.pack("<I", 12) + bytes([5, 6] + [0] * 10)
        sides = b"SIDE" + struct.pack("<I", 12) + bytes([1, 2] + [0] * 10)
        self.assertEqual(music.campaign_race(sides + owner), "protoss")
        self.assertIsNone(music.campaign_race(owner + sides[:-1]))
        self.assertIsNone(music.campaign_race(sides))
        self.assertIsNone(music.campaign_race(owner + sides[:9] + bytes([5]) + sides[10:]))

    def test_pcm_and_framing(self):
        pcm = bytes(range(64))
        spec = {"bytes": len(pcm), "sha256": hashlib.sha256(pcm).hexdigest()}
        out = io.BytesIO()
        with wave.open(out, "wb") as wav:
            wav.setparams((2, 2, 22050, 0, "NONE", ""))
            wav.writeframes(pcm)
        raw = out.getvalue()
        with patch.object(music, "INDEX", {"SC-title": spec}):
            for invalid in (raw[:-1], raw[:22] + b"\1" + raw[23:], raw[:-1] + b"x"):
                self.assertEqual(music.collect("SC", lambda *_: invalid, menu=True), {})
            bank = music.collect("SC", lambda *_: raw + b"LIST", menu=True)
            self.assertEqual(bank, {"SC-title": pcm})
            out = io.BytesIO()
            music.write_bank(out, bank)
            raw = out.getvalue()
            self.assertEqual(raw[:4], b"LWS1")
            end = struct.unpack_from("<I", raw, 4)[0] + 8
            self.assertEqual(json.loads(raw[8:end]), ["SC-title"])
            self.assertEqual(raw[end:], pcm)

    def test_sc_zerg_recovery(self):
        with patch.object(music, "recording", side_effect=lambda k, n, source: source):
            single = music.collect("SC", b"sc", race="zerg")
            self.assertEqual(set(single), {"SC-title", "SC-zerg1", "SC-zdefeat"})
            pair = music.collect("SC", b"sc", b"bw", race="zerg")
            self.assertEqual({k for k, v in pair.items() if v == b"bw"},
                             {"BW-zrdyroom", "BW-zerg2", "BW-zerg3", "BW-zvict"})
            self.assertEqual(len(music.collect("SC", b"sc", b"bw")), 19)
            self.assertEqual(len(music.collect("BW", b"bw")), 20)
            self.assertNotIn("BW-radiofreezerg", music.collect("BW", b"bw", race="terran"))
