# SPDX-License-Identifier: GPL-3.0-or-later
import hashlib
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'backend'))
import pcsource


class VolumeTests(unittest.TestCase):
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
