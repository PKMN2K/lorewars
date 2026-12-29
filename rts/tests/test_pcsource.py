# SPDX-License-Identifier: GPL-3.0-or-later
import hashlib
import io
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'backend'))
import pcsource
import get_sources


class DownloadTests(unittest.TestCase):
    def test_verify_before_saving_and_resume_without_overwriting(self):
        data = [b"abc", b"de"]
        spec = {"archive": "source-01.zip", "bytes": 5,
                "parts": [hashlib.sha256(p).hexdigest() for p in data]}
        index = {"volume_size": 3, "discs": {"SC": spec}}
        with tempfile.TemporaryDirectory() as folder, patch.object(get_sources, "urlopen") as get:
            dest = Path(folder) / "Game Assets" / "Source Files"
            first, second = (dest / f"source-01.zip.{i:03d}" for i in (1, 2))
            get.side_effect = [io.BytesIO(data[0]), io.BytesIO(b"wrong"), io.BytesIO(data[1])]
            with self.assertRaisesRegex(ValueError, "Verification failed"):
                get_sources.fetch(dest, index)
            self.assertEqual(first.read_bytes(), data[0])
            self.assertFalse(second.exists())
            get_sources.fetch(dest, index)
            self.assertEqual(second.read_bytes(), data[1])
            get_sources.fetch(dest, index)
            self.assertEqual(get.call_count, 3)
            first.write_bytes(b"old")
            with self.assertRaisesRegex(ValueError, "Different file"):
                get_sources.fetch(dest, index)
            self.assertEqual(first.read_bytes(), b"old")


class SoundtrackSourceTests(unittest.TestCase):
    def test_music_companion_is_optional_and_loaded_on_demand(self):
        def unpack(path, key, destination, password):
            destination.write_bytes(key.encode())
            if key == "BW" and damaged:
                raise ValueError("Incomplete expansion")

        def request(command, iso, member, describe, **options):
            self.assertTrue(options["music"])
            other = iso.with_name("BW.iso")
            self.assertFalse(other.exists())
            if member == "SC-C0431":
                options["load_expansion"]()
            return {"companion": other.exists()}

        with tempfile.TemporaryDirectory() as folder, \
                patch.object(pcsource, "unpack", side_effect=unpack) as read, \
                patch.object(pcsource.pcdisc, "request", side_effect=request):
            path = Path(folder) / "source-01.zip.001"
            path.with_name("source-02.zip.001").touch()
            damaged = False
            menu = pcsource.request("assets", path, None, b"test", None, music=True)
            self.assertFalse(menu["companion"])
            self.assertEqual(read.call_count, 1)
            for damaged in (False, True):
                result = pcsource.request("scenario", path, "SC-C0431", b"test", None, music=True)
                self.assertEqual(result["companion"], not damaged)
                self.assertEqual(result["revision"], "pc-source-v1-SC")


class VolumeTests(unittest.TestCase):
    @patch.object(pcsource, "STEP", 5)
    def test_current_and_previous_archives_cannot_mix_parts(self):
        def spec(first, last):
            return {"bytes": 10, "parts": [hashlib.sha256(p).hexdigest() for p in (first, last)]}

        current = spec(b"new01", b"new02")
        previous = spec(b"old01", b"old02")
        with tempfile.TemporaryDirectory() as folder, \
                patch.dict(pcsource.DISCS, {"SC": current}), \
                patch.dict(pcsource.INDEX, {"previous": {"SC": [previous]}}):
            joined = Path(folder) / "source-01.zip"
            joined.write_bytes(b"old01old02")
            self.assertIs(pcsource.archive_spec(joined, "SC"), previous)
            first = Path(str(joined) + ".001")
            first.write_bytes(b"new01")
            first.with_suffix(".002").write_bytes(b"old02")
            chosen = pcsource.archive_spec(first, "SC")
            self.assertIs(chosen, current)
            with pcsource.Volumes(first, chosen) as stream:
                with self.assertRaisesRegex(ValueError, "Corrupt"):
                    stream.read()
            first.write_bytes(b"other")
            with self.assertRaisesRegex(ValueError, "unsupported"):
                pcsource.archive_spec(first, "SC")

    @patch.object(pcsource, "STEP", 5)
    def test_split_and_joined_seek_integrity(self):
        data = b"0123456789abc"
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "source-01.zip"
            path.write_bytes(data)
            spec = {"bytes": len(data), "parts": []}
            for i in range(3):
                part = data[i*5:i*5+5]
                Path(f"{path}.{i+1:03d}").write_bytes(part)
                spec["parts"].append(hashlib.sha256(part).hexdigest())
            first = Path(str(path) + ".001")
            for source in (path, first):
                with pcsource.Volumes(source, spec) as s:
                    self.assertEqual(s.read(8), data[:8])
                    s.seek(-4, 2)
                    self.assertEqual(s.read(), data[-4:])
                    s.seek(0)
                    self.assertEqual(s.read(), data)
            bad = first.with_suffix(".002")
            bad.write_bytes(b"xxxxx")
            with pcsource.Volumes(first, spec) as s:
                with self.assertRaisesRegex(ValueError, "Corrupt"):
                    s.read()
            bad.unlink()
            with pcsource.Volumes(first, spec) as s:
                with self.assertRaisesRegex(ValueError, "Missing"):
                    s.read()
