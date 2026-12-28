# SPDX-License-Identifier: GPL-3.0-or-later
"""Check fallback selection and integrity without requiring any game assets."""
from pathlib import Path
import hashlib
import io
import json
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
import cartridge
import get_sources
from mpq_reader import Item
import pcdisc
import pcfirst


class FirstStrikeTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.iso = self.root / "StarCraft.iso"

    def scenario(self, disc, uid=pcfirst.MEMBER, item=pcfirst.ORIGINAL):
        return pcdisc.scenario(disc, item, self.root, uid, lambda _: {"title": "PC"},
                               self.iso, None, None, True)

    @patch.object(pcfirst, "recover")
    def test_intact_scenario_beats_fallback(self, recover):
        disc = Mock()
        disc.read.return_value = bytes(pcfirst.ORIGINAL.size)
        payload, info = self.scenario(disc)
        self.assertEqual(payload, disc.read.return_value)
        self.assertEqual(info["id"], pcfirst.MEMBER)
        self.assertNotIn("layout_source", info)
        recover.assert_not_called()

    @patch.object(pcfirst, "recover")
    def test_only_the_exact_damaged_member_is_eligible(self, recover):
        disc = Mock()
        disc.read.side_effect = ValueError("Incomplete read")
        for uid, item in [("BW-C0049", pcfirst.ORIGINAL),
                          ("SC-C0059", pcfirst.ORIGINAL),
                          (pcfirst.MEMBER, Item("another.chk", 146838, 49)),
                          (pcfirst.MEMBER, Item(pcfirst.ORIGINAL.path, 145000, 49))]:
            with self.assertRaisesRegex(ValueError, "Incomplete"):
                self.scenario(disc, uid, item)
        recover.assert_not_called()
        self.assertIs(self.scenario(disc), recover.return_value)
        recover.assert_called_once()

    def test_raw_iso_prompts_only_for_this_entry(self):
        with patch.object(pcfirst, "map_bank", return_value=b"verified"):
            data, row = pcfirst.recover(self.iso, None, None, True, None)
            self.assertIsNone(data)
            self.assertTrue(row["needs_password"])
            self.assertEqual(row["id"], "SC-C0049")
            with self.assertRaisesRegex(ValueError, "password"):
                pcfirst.recover(self.iso, None, None, False, None)
        with self.assertRaisesRegex(ValueError, "Unexpected ISO"):
            cartridge.request("scenario", self.iso, "SC-C0059", b"example")

    def test_reject_other_maps_and_invalid_banks(self):
        with self.assertRaisesRegex(ValueError, "Wrong"):
            pcfirst.classic_layout(bytes(153240))
        (self.root / "Maps.zip").write_bytes(bytes(3866028))
        (self.root / "archives.json").write_text(json.dumps({"Maps.zip": "bad"}))
        with patch.object(pcfirst, "BACKEND", self.root):
            with self.assertRaisesRegex(ValueError, "Maps.zip"):
                pcfirst.map_bank(self.iso, None)

    def test_download_verifies_reuses_and_preserves_other_files(self):
        data = bytes(3866028)
        lock = {"Maps.zip": hashlib.sha256(data).hexdigest()}
        (self.root / "archives.json").write_text(json.dumps(lock))
        dest = self.root / "Game Assets"
        bank = dest / "Maps.zip"
        with patch.object(get_sources, "HERE", self.root), patch.object(get_sources, "urlopen") as fetch:
            fetch.side_effect = [io.BytesIO(b"bad"), io.BytesIO(data)]
            with self.assertRaisesRegex(ValueError, "verification"):
                get_sources.fetch_maps(dest)
            self.assertFalse(bank.exists())
            get_sources.fetch_maps(dest)
            get_sources.fetch_maps(dest)
            self.assertEqual(fetch.call_count, 2)
            self.assertEqual(bank.read_bytes(), data)
            bank.write_bytes(b"keep")
            with self.assertRaisesRegex(ValueError, "Different"):
                get_sources.fetch_maps(dest)
            self.assertEqual(bank.read_bytes(), b"keep")
