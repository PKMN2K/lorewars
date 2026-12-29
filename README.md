# lorewars

Lorewars is an independent fork of [Godot 4.8 stable](https://github.com/godotengine/godot/tree/6b1d9928daae3867beddb1110a99468b4b09cf34) for desktop RTS editing and playtesting. Its cartridge tools come from [PKMN2K/StarCraft64-recomp](https://github.com/PKMN2K/StarCraft64-recomp). Windows and Linux x64 builds include both the LoreWars editor and the StarCraft 64X skirmish player. The [original editor release](https://github.com/PKMN2K/lorewars/releases/tag/v0.1.0) predates the shared runtime.

**[Get started](rts/README.md)** · **[Game Assets](Game%20Assets)** · **[Build and test](rts/DEVELOPMENT.md)** · **[StarCraft64-recomp](https://github.com/PKMN2K/StarCraft64-recomp)**

**[Download the Windows and Linux x64 installer](https://raw.githubusercontent.com/PKMN2K/lorewars/main/rts/preview/LoreWars-PC.zip)**. Extract the whole folder. Run `Install-Windows.cmd` on Windows or `python3 install.py` on Linux. The installer downloads the original v0.1.0 runtime, checks its hash and installs the editor and player in a new folder. [Offline setup](rts/preview/README.txt) is also supported.

The encrypted StarCraft and Brood War archives are in [Game Assets / Source Files](Game%20Assets/Source%20Files). Follow the folder instructions to download both sets together. Select **PC ISO** in LoreWars or **Open PC ISO** in StarCraft 64X, open the matching `.001` file and enter the password locally. Both programs also [read local ISO images](rts/README.md#open-a-starcraft-or-brood-war-pc-disc). The installer excludes game data.

**[Create a standalone PC game](rts/README.md#build-a-pc-game)**. Choose **PC ISO → New PC map** to start a battlefield using your StarCraft or Brood War assets. Save an editable `.lwpc` map, add PNG animations with **F8** and use **F11** to save a multi-map `.lwgame` project or build a single Windows executable. Players can run the game without installing LoreWars, StarCraft or Brood War.

**[Original PC unit animations](rts/README.md#original-pc-unit-animations)** play in LoreWars, StarCraft 64X and exported desktop games. Open **F8** to preview a unit and turn it. To upgrade a map you saved earlier, choose **PC project → Import animations and sounds…** and save the project again.

**[PC combat](rts/README.md#pc-weapon-timing)** now uses a shared C++ extension for shot timing, flight and damage. Reimport native animations on older maps for release cues, projectile graphics and weapon sounds.

**[PC campaign missions](rts/README.md#pc-campaign-missions)** now run original map triggers and a subset of enemy AI commands in C++. Use **F5** to test a mission. Briefings and in-game transmissions play original animated talking portraits alongside the imported dialogue. Original StarCraft and Brood War movies play before the opening briefing and after the corresponding victories. Use **PC project → Preview cinematic** in the editor or **Cinematics** in the full standalone catalog. Press **Enter** to start from the briefing and **O** to read objectives during play. Refresh older maps through **PC project → Import animations and sounds…** to include portraits, mission audio, AI scripts and research tables. Use a lab to research upgrades, right-click a friendly transport or bunker with troops selected to board, and press **U** on the carrier to unload. Some scripted sequences and mission endings remain incomplete.

**First Strike** is back in the StarCraft catalog as **SC-C0049**. If the PC entry is unreadable, LoreWars opens the verified StarCraft 64 layout with PC artwork, unit statistics and desktop mission rules. [Add the encrypted map bank](Game%20Assets/Source%20Files#first-strike) to an existing PC download.

Open [Amber Ford](rts/examples/Amber-Ford.lorewars) and press **F10** to edit [harvesting rules and custom resources](rts/README.md#harvesting-and-custom-resources). Press **Ctrl+F11** to open the [Campaign Editor](rts/README.md#campaign-editor) and try [Vesper Signal](rts/examples/Vesper-Signal.lwcampaign).

Open [Last-Crossing.lorewars](rts/examples/Last-Crossing.lorewars) and press **F12** for the [Trigger Editor](rts/README.md#trigger-editor). Set objectives, order reinforcements and design victory or defeat conditions. Press **F5** to defend the Outpost for one minute. Reach the southern bridge for air support. The mission works without a cartridge.

Press **F11** for [Export Game](rts/README.md#export-game). Turn a standalone project into a single Windows or Linux x64 executable. Try opening Highwater, adding Stormwatch and giving the game a title. Players can choose a map and launch a match without installing LoreWars or supplying game data.

Open [Highwater.lorewars](rts/examples/Highwater.lorewars) and press **F10** for the [Custom Race Editor](rts/README.md#custom-race-editor). Edit Skyguard and Ironbound or add a race with its own starting force, workers, production and research. **F5** lets you swap sides before the match. The same project runs in StarCraft 64X without a cartridge.

Open [Stormwatch.lorewars](rts/examples/Stormwatch.lorewars) and press **F9** for the [Ability Editor](rts/README.md#ability-editor). Adjust a spell, equip it on a unit or building and press **Apply changes**. Use **F5** to play. Select a blue Rover, press **Z** and click a red Target Beacon. **X** heals nearby allies and **V** boosts speed and damage. This example runs without a cartridge.

Open [Afterglow.lorewars](rts/examples/Afterglow.lorewars) in the editor and press **F8** for the [Sprite and Animation Manager](rts/README.md#sprite-and-animation-manager). Import a transparent PNG sheet or a numbered frame sequence, preview directions, and assign artwork to units, buildings, weapons, upgrades and abilities. Press **F5** to see the result. The project includes its artwork and runs without a cartridge.

Open **Game Assets** with the archive password or choose **ROM** to read a local US StarCraft 64 image or ZIP. Edit terrain, unit placements, locations and fog in 96 scenarios. Save a patch or a separate CHK. The editor reads its artwork locally and supports an optional [ChkForge](https://github.com/heinermann/ChkForge) workflow.

Press **F7** on a map to open [Retail Units](rts/README.md#retail-units). Find an unplaced hero, customize its name and stats, and place it alongside existing troops. Try [Vanguard](rts/examples/Vanguard.lwpatch) on Tutorial 1. Use **[Build N64 ROM](rts/README.md#build-n64-rom)** for a private 32 MiB or expanded 64 MiB cartridge copy, or boot the map directly in the [RealityDevKit homebrew preview](rts/homebrew). All three targets use your verified US image locally.

**[New units in expanded ROMs](rts/README.md#custom-units-in-expanded-roms)** get their own cartridge IDs, names and PNG sprites. Load [Scout-Flight.lwpatch](rts/examples/Scout-Flight.lwpatch) on Tutorial 1 to try Rover and Kestrel next to a Marine. Use **F6** to place ground or air units, **F8** to import artwork and **Build N64 ROM → Expanded retail** to play. Units inherit Marine or Wraith gameplay rules.

Press **F6** in LoreWars to open the [Object Editor](rts/README.md#object-editor). Edit units and buildings, share weapons and design research upgrades for projects and scenario patches. Try [Crosswind](rts/examples/Crosswind.lorewars) to research a weapon upgrade and train a custom aircraft without a cartridge.

Press **F5** in LoreWars to play the current draft, including unsaved CHK edits. Open **StarCraft64X** to play a training skirmish, a saved project or a scenario from your local game data. The two programs share movement, combat, harvesting, building and production rules. See [skirmish controls and limits](rts/README.md#play-a-skirmish). Original cartridge mission scripts remain outside this preview. The encrypted game data is separate from the open-source engine and editor licenses.

---

# Godot Engine

<p align="center">
  <a href="https://godotengine.org">
    <img src="misc/logo/logo_outlined.svg" width="400" alt="Godot Engine logo">
  </a>
</p>

## 2D and 3D cross-platform game engine

**[Godot Engine](https://godotengine.org) is a feature-packed, cross-platform
game engine to create 2D and 3D games from a unified interface.** It provides a
comprehensive set of [common tools](https://godotengine.org/features), so that
users can focus on making games without having to reinvent the wheel. Games can
be exported with one click to a number of platforms, including the major desktop
platforms (Linux, macOS, Windows), mobile platforms (Android, iOS), as well as
Web-based platforms and [consoles](https://godotengine.org/consoles).

## Free, open source and community-driven

Godot is completely free and open source under the very permissive [MIT license](https://godotengine.org/license).
No strings attached, no royalties, nothing. The users' games are theirs, down
to the last line of engine code. Godot's development is fully independent and
community-driven, empowering users to help shape their engine to match their
expectations. It is supported by the [Godot Foundation](https://godot.foundation/)
not-for-profit.

Before being open sourced in [February 2014](https://github.com/godotengine/godot/commit/0b806ee0fc9097fa7bda7ac0109191c9c5e0a1ac),
Godot had been developed by [Juan Linietsky](https://github.com/reduz) and
[Ariel Manzur](https://github.com/punto-) for several years as an in-house
engine, used to publish several work-for-hire titles.

![Screenshot of a 3D scene in the Godot Engine editor](https://raw.githubusercontent.com/godotengine/godot-design/master/screenshots/editor_tps_demo_1920x1080.jpg)

## Getting the engine

### Binary downloads

Official binaries for the Godot editor and the export templates can be found
[on the Godot website](https://godotengine.org/download).

### Compiling from source

[See the official docs](https://docs.godotengine.org/en/latest/engine_details/development/compiling)
for compilation instructions for every supported platform.

## Community and contributing

Godot is not only an engine but an ever-growing community of users and engine
developers. The main community channels are listed [on the homepage](https://godotengine.org/community).

The best way to get in touch with the core engine developers is to join the
[Godot Contributors Chat](https://chat.godotengine.org).

To get started contributing to the project, see the [contributing guide](CONTRIBUTING.md).
This document also includes guidelines for reporting bugs.

## Documentation and demos

The official documentation is hosted on [Read the Docs](https://docs.godotengine.org).
It is maintained by the Godot community in its own [GitHub repository](https://github.com/godotengine/godot-docs).

The [class reference](https://docs.godotengine.org/en/latest/classes/)
is also accessible from the Godot editor.

We also maintain official demos in their own [GitHub repository](https://github.com/godotengine/godot-demo-projects)
as well as the [Asset Store](https://store.godotengine.org/).

There are also a number of other
[learning resources](https://docs.godotengine.org/en/latest/community/tutorials.html)
provided by the community, such as text and video tutorials, demos, etc.
Consult the [community channels](https://godotengine.org/community)
for more information.

[![Code Triagers Badge](https://www.codetriage.com/godotengine/godot/badges/users.svg)](https://www.codetriage.com/godotengine/godot)
[![Translate on Weblate](https://hosted.weblate.org/widgets/godot-engine/-/godot/svg-badge.svg)](https://hosted.weblate.org/engage/godot-engine/?utm_source=widget)
