# SPDX-License-Identifier: MIT
"""Run the same GDScript tests inside a release template with a temporary PCK."""
import argparse
import getpass
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def run(binary, test="check_studio.gd", args=(), stdin=None, discs=()):
    with tempfile.TemporaryDirectory() as temp:
        path = Path(temp)
        studio = path / "studio"
        shutil.copytree(ROOT / "studio", studio, ignore=shutil.ignore_patterns(".godot", "*.uid"))
        runner = (ROOT / "tests" / test).read_text()
        runner = runner.replace("extends SceneTree", "extends Node").replace("func _initialize()", "func _ready()")
        runner = runner.replace("root.add_child(", "get_tree().root.add_child(")
        runner = runner.replace("await process_frame", "await get_tree().process_frame").replace("quit(", "get_tree().quit(")
        (studio / "runner.gd").write_text(runner)
        (studio / "runner.tscn").write_text('[gd_scene format=3]\n[ext_resource type="Script" path="res://runner.gd" id="1"]\n[node name="Tests" type="Node"]\nscript = ExtResource("1")\n')
        project = studio / "project.godot"
        project.write_text(project.read_text().replace("studio.tscn", "runner.tscn"))
        dest = path / binary.name
        shutil.copy2(binary, dest)
        shutil.copytree(binary.parent / "backend", path / "backend")
        if discs:
            sources = path / "Game Assets" / "Source Files"
            sources.mkdir(parents=True)
            for i, disc in enumerate(discs):
                dest_iso = sources / f"Disc {i + 1}.ISO"
                try:
                    dest_iso.hardlink_to(disc.resolve())
                except OSError:
                    shutil.copyfile(disc, dest_iso)
        subprocess.run(["godot", "--headless", "--path", studio, "--script", ROOT / "pack.gd",
                        "--", dest.with_suffix(".pck"), "--test"], check=True)
        # Full projects write both soundtracks repeatedly across map, game,
        # campaign and standalone formats. Keep the short limit for unit runs.
        timeout = 180
        if test == "check_pc_projects.gd":
            timeout = 1200
        elif discs or test in ("check_pc_campaign.gd", "check_pc_portraits.gd", "check_pc_cinema.gd", "check_pc_music.gd"):
            timeout = 420
        result = subprocess.run([dest, "--headless", "--", *args], input=stdin, timeout=timeout,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        print(result.stdout.decode(errors="replace"))
        if result.returncode or b"ERROR:" in result.stdout or b"Native RTSScenario = true" not in result.stdout:
            raise SystemExit(f"Release template test {test} failed (exit {result.returncode})")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("binary", type=Path)
    parser.add_argument("--assets", type=Path)
    parser.add_argument("--rom", type=Path)
    parser.add_argument("--pc-iso", nargs=2, type=Path, metavar=("STARCRAFT", "BROODWAR"),
                        help="Test two local PC ISO images")
    parser.add_argument("--pc-archives", nargs=2, type=Path, metavar=("STARCRAFT", "BROODWAR"),
                        help="Test two local PC Data ZIPs or source archives")
    parser.add_argument("--first-strike", type=Path,
                        help="Test the damaged StarCraft ISO, Data ZIP or first encrypted part with Maps.zip")
    parser.add_argument("--pc-music", nargs=2, type=Path, metavar=("STARCRAFT", "BROODWAR"),
                        help="Exercise music import, playback and portable projects on both templates")
    parser.add_argument("--pc-cinema", nargs=2, type=Path, metavar=("STARCRAFT", "BROODWAR"),
                        help="Play original opening and victory cinematics from the two PC discs")
    parser.add_argument("--pc-catalog", type=Path, help="Private build_pc_catalog input directory")
    parser.add_argument("--pc-defaults", nargs=2, type=Path, metavar=("STARCRAFT", "BROODWAR"),
                        help="Test no-argument startup and standalone mission defaults against both local discs")
    args = parser.parse_args()
    run(args.binary)
    run(args.binary, "check_runtime.gd")
    run(args.binary, "check_music.gd")
    run(args.binary, "check_objects.gd")
    run(args.binary, "check_editor.gd")
    run(args.binary, "check_retail.gd")
    run(args.binary, "check_sprites.gd")
    run(args.binary, "check_animations.gd", [ROOT / "examples/Afterglow.lorewars"])
    run(args.binary, "check_abilities.gd", [ROOT / "examples/Stormwatch.lorewars"])
    run(args.binary, "check_factions.gd", [ROOT / "examples/Highwater.lorewars"])
    run(args.binary, "check_vesper.gd", [ROOT / "examples/Vesper.lorewars"])
    run(args.binary, "check_harvesting.gd", [ROOT / "examples/Amber-Ford.lorewars"])
    run(args.binary, "check_export.gd", [ROOT / "examples/Highwater.lorewars", ROOT / "examples/Stormwatch.lorewars"])
    run(args.binary, "check_triggers.gd", [ROOT / "examples/Last-Crossing.lorewars"])
    run(args.binary, "check_campaign.gd", [ROOT / "examples/Vesper-Signal.lwcampaign"])
    if args.rom:
        with tempfile.TemporaryDirectory() as folder:
            run(args.binary, "check_expanded_units.gd",
                [args.rom.resolve(), folder, ROOT / "examples/Scout-Flight.lwpatch"])
    if args.assets:
        phrase = getpass.getpass("Game Assets password ")
        paths = [args.assets.resolve()]
        if args.rom:
            paths.append(args.rom.resolve())
        run(args.binary, "check_assets.gd", paths, (phrase + "\n").encode())
    if args.pc_defaults:
        player = args.binary.with_name("StarCraft64X" + args.binary.suffix)
        run(player, "check_pc_defaults.gd", discs=args.pc_defaults)
    if args.pc_music:
        player = args.binary.with_name("StarCraft64X" + args.binary.suffix)
        for role, template in (("editor", args.binary), ("player", player)):
            for edition, image in zip(("SC", "BW"), args.pc_music):
                run(template, "check_pc_music.gd", [image.resolve(), edition, role])
    if args.pc_cinema:
        player = args.binary.with_name("StarCraft64X" + args.binary.suffix)
        for role, template in (("editor", args.binary), ("player", player)):
            run(template, "check_pc_cinema.gd", [*(path.resolve() for path in args.pc_cinema), role])
    if args.pc_catalog:
        if any(args.pc_catalog.glob("*.portraits")):
            run(args.binary, "check_pc_portraits.gd", [args.pc_catalog.resolve()])
        player = args.binary.with_name("StarCraft64X" + args.binary.suffix)
        for role, template in (("editor", args.binary), ("player", player)):
            for disc in ("SC", "BW"):
                run(template, "check_pc_powers.gd", [args.pc_catalog.resolve(), role, disc])
                run(template, "check_pc_movement.gd", [args.pc_catalog.resolve(), role, disc])
            run(template, "check_pc_campaign.gd", [args.pc_catalog.resolve(), role])
    if args.pc_iso:
        images = [path.resolve() for path in args.pc_iso]
        run(args.binary, "check_pc.gd", images)
        run(args.binary, "check_pc_projects.gd", [*images, ROOT / "examples/Rover.png"])
    if args.pc_archives:
        phrase = getpass.getpass("PC archive password ")
        run(args.binary, "check_pc.gd", [path.resolve() for path in args.pc_archives],
            (phrase + "\n").encode())
    if args.first_strike:
        phrase = (getpass.getpass("Game Assets password ") + "\n").encode()
        for role in ("editor", "player"):
            run(args.binary, "check_first_strike.gd", [args.first_strike.resolve(), role], phrase)
