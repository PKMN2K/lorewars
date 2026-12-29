# SPDX-License-Identifier: GPL-3.0-or-later
"""Check routing, integrity and binary transfer without retail media."""
import hashlib
import io
import json
from pathlib import Path
import struct
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
import pcmovies as movies


class MovieTests(unittest.TestCase):
    def test_routes(self):
        links = movies.INDEX["routes"]
        self.assertEqual({k for k, v in links.items() if v["when"] == "opening"},
                         {"SC-C0409", "SC-C0194", "BW-C0030"})
        self.assertEqual(links["SC-C0194"], links["SC-C0409"])
        self.assertEqual({k: v["clips"][-1] for k, v in links.items() if v["when"] == "victory"}, {
            "SC-C0203": "terran1", "SC-C0260": "terran2", "SC-C0340": "terran3", "SC-C0394": "terran4",
            "SC-C0458": "zerg1", "SC-C0487": "zerg2", "SC-C0533": "zerg3", "SC-C0554": "zerg4",
            "SC-C0074": "protoss1", "SC-C0103": "protoss2", "SC-C0136": "protoss3", "SC-C0176": "protoss4",
            "BW-C0176": "xprotoss", "BW-C0439": "xterran", "BW-C0769": "xzerg"})
        bank = movies.INDEX["clips"]
        self.assertEqual(set(bank), {k for item in links.values() for k in item["clips"]})
        self.assertEqual(len(bank), 27)
        for item in links.values():
            self.assertEqual([bank[k]["width"] for k in item["clips"]], [640, 320] if len(item["clips"]) > 1 else [320])
            self.assertLess(sum(bank[k]["bytes"] for k in item["clips"]), 80 * 1024 * 1024)
        self.assertEqual(sum(c["frames"] for c in bank.values()), 30040)

    def test_packet(self):
        clips = {"card": b"SMK2\n", "film": b"SMK2\x00\xff"}
        meta = {k: dict(bytes=len(v), sha256=hashlib.sha256(v).hexdigest()) for k, v in clips.items()}
        def read(name, limit):
            data = clips[Path(name).stem]
            self.assertEqual(len(data), limit)
            return data
        with patch.object(movies, 'INDEX', dict(routes={"a": {"clips": list(clips)}}, clips=meta)):
            self.assertEqual(movies.collect("a", read), clips)
            self.assertEqual(movies.collect("missing", read), {})
            self.assertEqual(movies.collect("a", lambda name, n: read(name, n) if name.endswith('card.smk') else b''), {})
            self.assertEqual(movies.collect("a", lambda name, n: b'x' * n), {})
            self.assertEqual(movies.collect("a", lambda name, n: {}[name]), {})
        buf = io.BytesIO()
        movies.write_response(buf, {"map": {"id": "a"}, "films": clips})
        raw = buf.getvalue()
        self.assertEqual(raw[:4], b"LWM1")
        end = 8 + struct.unpack_from("<I", raw, 4)[0]
        self.assertEqual(json.loads(raw[8:end])["films"], list(clips))
        self.assertEqual(raw[end:], b''.join(clips.values()))
        buf = io.BytesIO()
        movies.write_response(buf, {"error": "no disc"})
        self.assertEqual(json.loads(buf.getvalue()), {"error": "no disc"})


if __name__ == "__main__":
    unittest.main()
