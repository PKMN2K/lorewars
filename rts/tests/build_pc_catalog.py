# SPDX-License-Identifier: GPL-3.0-or-later
"""Local integration build. Never commit the resulting game or staging files."""
import argparse
from collections import defaultdict
from contextlib import ExitStack
import getpass
import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'backend'))
import cartridge
import pcdisc
import pcmovies
import pcmusic


def collect(folder, sc, bw, password):
    """One shared atlas per disc and tileset. Keep raw archives out of the game."""
    maps = []
    for key, source in (("SC", sc), ("BW", bw)):
        if pcdisc.identify(source) != key:
            raise ValueError("Supply the StarCraft ISO first, then Brood War.")
        with tempfile.TemporaryDirectory(dir=folder) as scratch, ExitStack() as stack:
            scratch = Path(scratch)
            disc = stack.enter_context(pcdisc.Archive(source))
            fetch = pcdisc.layers(stack, scratch, disc, key, sc)
            units = pcdisc.tables(fetch)[0]
            by_terrain = defaultdict(list)
            entries = disc.entries()
            music = folder / "music"
            music.mkdir(exist_ok=True)
            for name in pcmusic.tracks(key):
                if key == "SC" and name in pcmusic.RECOVER:
                    continue  # Shared with the expansion, included below.
                samples = pcmusic.recording(key, name, disc.read)
                if samples is None:
                    raise ValueError("Incomplete soundtrack " + key + "-" + name)
                (music / (key + "-" + name + ".pcm")).write_bytes(samples)
            films = folder / "movies"
            films.mkdir(exist_ok=True)
            for uid, route in pcmovies.INDEX["routes"].items():
                if not uid.startswith(key) or (films / (route["clips"][-1] + ".smk")).is_file():
                    continue
                clips = pcmovies.collect(uid, disc.read)
                if not clips:
                    raise ValueError("Incomplete campaign movie for " + uid)
                for name, raw in clips.items():
                    (films / (name + ".smk")).write_bytes(raw)
            for uid, item in pcdisc.candidates(entries, key):
                chk, info = pcdisc.scenario(disc, item, scratch, uid, cartridge.describe,
                                            source, None, password, False)
                if '-C' in uid:
                    media = pcdisc.campaign_media(chk, item, entries, disc.read)
                    if "first_intro" in media:
                        (folder / (uid + '.intro')).write_text(media["first_intro"], encoding="ascii")
                    portraits = pcdisc.campaign_portraits(chk, units, fetch, media)
                    if portraits:
                        (folder / (uid + '.portraits')).write_text(json.dumps(portraits, separators=(',', ':')), encoding="ascii")
                    clips = media["mission_sounds"]
                    if clips:
                        (folder / (uid + '.audio')).write_text(json.dumps(clips, separators=(',', ':')), encoding="ascii")
                era = info['tileset']
                (folder / (uid + ".chk")).write_bytes(chk)
                title = " ".join(info["title"].split()) or uid
                if info.get("layout_source"):
                    title = "First Strike (N64 layout)"
                by_terrain[era].append(dict(entry=uid, name=title[:40], era=era))
            for era, group in sorted(by_terrain.items()):
                art = pcdisc.render(fetch, era)
                (folder / (key + str(era) + ".json")).write_text(
                    json.dumps(art, separators=(',', ':')), encoding="utf8")
                maps.extend(group)
                print(key, pcdisc.TILES[era], len(group), flush=True)
    maps.sort(key=lambda m: (m["entry"][0] == "B", m["entry"][3],
                             m["name"].casefold() if m["entry"][3] == 'M' else m["entry"]))
    (folder / 'maps.json').write_text(json.dumps(maps), encoding='utf8')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('starcraft', type=Path)
    parser.add_argument('broodwar', type=Path)
    parser.add_argument('template', type=Path, help='Installed StarCraft64X or StarCraft64X.exe')
    parser.add_argument('output', type=Path, help='New private game file')
    parser.add_argument('--fallback', action='store_true', help='Prompt for the Maps.zip password for First Strike')
    args = parser.parse_args()
    password = getpass.getpass("Map bank password ").encode() if args.fallback else None
    output = args.output.resolve()
    if output.exists():
        parser.error('Choose an unused output path.')
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        collect(Path(tmp), args.starcraft.resolve(), args.broodwar.resolve(), password)
        subprocess.run(['godot', '--headless', '--path', ROOT / 'studio', '--script',
                        ROOT / 'tests/build_pc_catalog.gd', '--', tmp, args.template.resolve(), output], check=True)


if __name__ == "__main__":
    main()
