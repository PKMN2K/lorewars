# Developing lorewars

This repository starts from [Godot 4.8 stable](https://github.com/godotengine/godot/tree/6b1d9928daae3867beddb1110a99468b4b09cf34). The upstream workflows are parked in `.github/upstream-workflows`. The native `RTSScenario` class in [modules/lorewars](../modules/lorewars) validates and reads CHK dimensions, terrain and placements. It also supplies deterministic grid routing. The [studio](studio) includes a GDScript fallback for stock Godot.

## Mission triggers

The [F12 dialog](studio/trigger_dialog.gd) edits a working copy of the map's mission. The [point picker](studio/trigger_map.gd) uses zero-based tile coordinates. New projects with missions use schema 7. Desktop patches with missions use version 9 under `objects`. When missions are removed, [feature selection](studio/project_features.gd) restores the schema for the remaining data. No rule is written to CHK sections.

The [operation definitions](studio/trigger_defs.gd) specify the event names, fields and bounds. Validation rebuilds each row and checks its type, owner, research ID and map coordinates. Unit filters use stable F6 IDs or a group from −1 through −4. Scenario patches also support the basic desktop roster and owner −1 for the active player. The Object Editor protects linked definitions.

Each [mission](studio/runtime/mission.gd) owns its objectives, switch values, notices, prior condition states and firing counts. It runs once after deployment and once after actor updates per 24 Hz tick, before standard victory evaluation. A terminal action stops processing immediately. No code from the project executes. The release pack and the F11 game both include this interpreter.

```sh
godot --headless --path rts/studio --script "$PWD/rts/tests/check_triggers.gd" -- "$PWD/rts/examples/Last-Crossing.lorewars"
```

To check a deployed game beyond the default 96 ticks, pass `--headless -- --verify-game --ticks=1440` to the exported executable. The limit is 14,400 simulation ticks per map. The report includes the winning team, firing counts, objectives, reinforcements, skipped spawns and the last trigger fired. An unattended Last Crossing ends in defeat. The editor and player test also orders the starting group to the bridge and asserts the timed victory.

## PC project and executable checks

The reader handles source-bound asset requests `SC-T0` through `SC-T4` and `BW-T0` through `BW-T7`. These requests render a tileset, unit artwork, animation tracks and gameplay tables. The [map builder](studio/pc_builder.gd) creates a new CHK with base weapon damage, fog, locations and removable starts. The [PC project reader](studio/standalone/pc_map.gd) checks the scenario and reapplies the normal, source-bound patch. PC project version 1 stores only the map, default race, validated catalog and local assets.

[PC animation import](backend/pcanim.py) resolves the primary sprite image through the local DATs. It follows each supported IScript entry with bounded jumps, calls and waits. It stores only declarative timing, frame indices, offsets and one level of visual overlays. A track uses cumulative end ticks and an optional loop tick. GRP blocks sharing pixels retain their own pivots. Each 12-byte frame record is a little-endian rectangle (four unsigned words) and a signed x/y offset from the GRP center. Mobile turrets use the subunit link in units.dat and the per-frame LOL mount. Frame 0 faces north. Each directional set has 17 stored headings and uses mirroring for the other 15.

The [shared player](studio/pc_animation.gd) validates frame bounds, track keys, layer references, PNG dimensions and aggregate budgets. The optional `animations` entry in a PC atlas keeps older projects readable. The generated game has no IScript interpreter. Its `--verify-game` command samples actors and both endpoints of every available idle, walk, ground attack, air attack and death track. Counts include aliases of the same image.

Run the synthetic reader tests with `python3 -B -m unittest discover -s rts/tests -p 'test_pcanim.py'`. With the local discs, the PC project tests also check signed pivots, directional mirroring, movement across cells, firing, death, expansion actions, custom clip priority, F8 playback, legacy map upgrades and malformed frames.

Run `python3 -B rts/tests/run_native.py "$LINUX_EDITOR" --pc-defaults "$SC_ISO" "$BW_ISO"` to test automatic launch, the tutorial jump, renamed maps, campaign overrides and an earlier PC project in an isolated release folder. The harness uses read-only input images and removes the temporary installation after the run.

New format 3 and 4 PC records include the original disc entry. The reader compares it with the hashed map record. The mission runtime resolves Set Next Scenario using that entry and the edition. Old full catalogs can still use their group and display name. Duplicate destinations, paths, multiplayer rows and self references never advance a mission.

The standalone format 3 manifest indexes shared PC atlases separately. A campaign may use the same format. Each numbered map and atlas has a length and digest. The runtime checks both before opening a PC scenario in the shared battlefield. Menu formats 1 and 2 remain available for projects without PC assets. The export does not require a backend process at runtime.

Run the PC checks with two local images in one folder. The tests use a custom unit, a native sprite override, an F12 objective, two tilesets and a custom faction. They exercise saving, reopening, editing a game project, campaign preview and the embedded menu. The native test runner includes these checks with `--pc-iso`.

```sh
godot --headless --path rts/studio --script "$PWD/rts/tests/check_pc_projects.gd" -- "$SC_ISO" "$BW_ISO" "$PWD/rts/examples/Rover.png"
```

From an installed editor, export a saved game project or build directly from maps. Supply absolute paths to input files and an existing output directory. A Windows installation can use `auto` for the Windows template.

```sh
./lorewars --headless -- --export-game windows "$WIN_TEMPLATE" "$OUT" "$GAME.lwgame"
./lorewars --headless -- --export-game windows "$WIN_TEMPLATE" "$OUT" Outpost "$MAP.lwpc" "$SECOND.lorewars"
```

Copy the resulting Windows executable into an empty folder on the test system. Run `Outpost.exe --headless -- --verify-game --ticks=144` to exercise map loading, simulation, restart and menu return. The report includes PC dimensions, tileset, frame count and a digest of the scenario with edits applied.

## Standalone game export

The [F11 dialog](studio/standalone/export_dialog.gd) and the editor’s headless command call the same [exporter](studio/standalone/exporter.gd). Each map passes through the normal project validator. The exporter checks both Outposts and the default deployment, clears legacy source metadata, then writes a versioned JSON manifest with per-map lengths and SHA-256 digests. The [game menu](studio/standalone/game.gd) checks each selected record before creating a fresh battlefield.

The data pack contains a fixed list of runtime scripts, numbered project records and notices. It excludes editor tools, the Python backend, source paths and external archives. The unmodified player binary is followed by alignment padding, the Godot pack, its 64-bit size and the Godot pack magic. Use the pinned v0.1.0 binaries or the native build’s own executable on its host platform. Each build stages its files in the destination directory and refuses an existing output.

From an installed Linux editor directory, run the following to create and check a game using menu defaults. The output directory must exist and be an absolute path. For a Windows build, replace `linux auto` with `windows /path/to/StarCraft64X.exe`.

```sh
mkdir -p games
./lorewars --headless -- --export-game linux auto "$PWD/games" Highwater "$PWD/Highwater.lorewars" "$PWD/Stormwatch.lorewars"
./games/Highwater --headless -- --verify-game
```

The command prints the path, map count and file hash on success. The verification command opens every map in order, simulates 96 ticks and exercises restart and return to menu. Run the editor tests from the source root with the following command.

```sh
godot --headless --path rts/studio --script "$PWD/rts/tests/check_export.gd" -- "$PWD/rts/examples/Highwater.lorewars" "$PWD/rts/examples/Stormwatch.lorewars"
```

## Desktop races

[Highwater](examples/Highwater.lorewars) combines two races, custom artwork, abilities and research. The [editor](studio/faction_dialog.gd) and [lineup picker](studio/faction_picker.gd) operate on separate drafts. [Starter kits](studio/faction_kit.gd) allocate seven ordinary project IDs in one undoable operation.

Projects with races use schema 6. Scenario patches use version 8 with the catalog under `objects`. Both support optional abilities and sprites. Patch version 8 can also carry `added` and `retail`. Every race has a stable ID, unique name, headquarters and worker IDs, starting worker and resource counts, an ordered `members` array and a `research` list. Member rows are `[type, starting_count, unlock_upgrade]`. An unlock of −1 permits ordinary production. The `assignments` array holds two project teams or eight scenario owners. A value of −1 retains map defaults.

[Validation](studio/faction_defs.gd) checks up to 32 races, 256 members and 256 upgrades per race. Resolving dependencies across producers, required structures, research labs, prerequisite upgrades and unlocks catches cross-category cycles. The catalog protects references in F6. Removing the final race restores the format required by the remaining features.

[Deployment](studio/runtime/factions.gd) compiles per-team menus, production locks, worker and headquarters roles. The shared type table stays unchanged. Custom teams reuse the worker construction model. `races` holds the profile ID for custom teams and the original race number for ordinary teams. Only the latter index built-in race arrays. Both entry points use the same per-match picks on restart.

```sh
godot --headless --path rts/studio --script "$PWD/rts/tests/check_factions.gd" -- "$PWD/rts/examples/Highwater.lorewars"
```

## Desktop abilities

[Stormwatch](examples/Stormwatch.lorewars) exercises all four presets. [Ability definitions](studio/ability_defs.gd) provide field ranges, templates and link checks. The [Object Editor](studio/object_dialog.gd) stages up to eight [effects](studio/effect_list.gd) per spell. Without races, projects use schema 5 and scenario patches use version 7 when the catalog contains abilities. Both allow optional sprites. A patch can still include native placements and retail edits. Removing the last ability drops the caster fields and restores the earlier format.

The catalog allows up to 1,024 abilities in the shared ID space. Each type stores three slot IDs with −1 for empty, plus maximum energy, initial energy and whole points regenerated per second. Only equipped types instantiate an energy pool. Invalid references, duplicate slots, missing steps, impossible costs and incompatible point targets fail validation before the live document changes.

[Ability execution](studio/runtime/abilities.gd) validates both caster and target before payment. It stores cooldown deadlines and timed modifiers on the actor. Traveling and delayed jobs use stable actor IDs, integer tick deadlines and a shared limit of 512 pending casts. The arrival tick uses the ceiling of initial distance in pixels divided by speed. Later steps are relative to the previous step. Buff keys combine spell ID and step index. Derived stats leave the research and base tables intact.

```sh
godot --headless --path rts/studio --script "$PWD/rts/tests/check_abilities.gd" -- "$PWD/rts/examples/Stormwatch.lorewars"
```

## Desktop sprites

[Sprites](studio/sprites.gd) validates the optional sprite library on the project or patch object catalog. Standalone schema 4 and scenario patch version 6 require this library. Version 6 keeps the version 3 object graph plus optional `added` and `retail` rows. Without sheets, abilities or races the original schema is retained. [Afterglow](examples/Afterglow.lorewars) covers units, buildings, weapons and upgrades.

Each sheet carries a numeric ID, display name and a base64 PNG. The loader bounds bytes, header dimensions and total pixels before decoding. Paths never enter the project. Each clip is unique by object ID and state. Its zero-based source cell is `first + direction * count + frame`. The editor displays first frames starting at one. The frame clock uses 24 simulation ticks per second. Construction maps the remaining build time to a single traversal. Attack, death, weapon and research effects use the existing simulation events. The view bounds transient effects to 512 and clears them on restart.

Run the editor and playback checks with stock Godot or use the native runner described below.

```sh
godot --headless --path rts/studio --script "$PWD/rts/tests/check_sprites.gd"
godot --headless --path rts/studio --script "$PWD/rts/tests/check_animations.gd" -- "$PWD/rts/examples/Afterglow.lorewars"
```

## Shared skirmish runtime

Both programs use the same desktop template, the same gameplay scripts and the same Python reader. The packager builds two PCKs. In the player pack the main scene points to the game lobby. The player reuses the local source selector from the editor and hides editing controls. Launch the lobby from a source checkout with `godot --path rts/studio res://player.tscn`. Pass `-- --training --zerg`, `-- --training --terran`, `-- --training --protoss` or `-- /absolute/path/to/project.lorewars` to the player for direct launch.

| File | Responsibility |
| --- | --- |
| [match.gd](studio/match.gd) | Assemble a session from an editor project, CHK or training field. Process orders, targeting, combat, AI and victory at 24 fixed steps per simulated second. |
| [field.gd](studio/runtime/field.gd) | Occupancy, fog, groups and pathing. The legacy native grid search and script fallback use the same neighbor order. |
| [PC motion](studio/runtime/pc_motion.gd) and [routes](studio/runtime/pc_path.gd) | Fixed-point travel, turning, timed strides and body clearance on the PC walk grid. |
| [economy.gd](studio/runtime/economy.gd) | Worker trips, resource accounting, construction, morphs and queues. |
| [rules.gd](studio/runtime/rules.gd) | Decode local data tables, apply map overrides and supply a small fallback roster. |
| [research.gd](studio/runtime/research.gd) | Team-specific research, costs, cancellation, derived stats and inherited bonuses. |
| [object_dialog.gd](studio/object_dialog.gd) | Five-tab definition editor and draft lifecycle. [Object templates](studio/object_templates.gd) supply read-only stat presets for scenario maps. |
| [battlefield.gd](studio/runtime/battlefield.gd) | Shared desktop input, clock, minimap, viewport, placement preview and command panel. |

The session owns actor state. Commands reference stable actor IDs. Time advances only through `step()`. Rendering interpolates the most recent move and does not alter the simulation. CHK coordinates use 32 pixels per tile. PC maps with animation banks preserve the 16 VF4 walk flags for every tile. The ground planner expands blocked 8-pixel squares by the unit’s inclusive collision dimensions. It caches grids by clearance, invalidates them when buildings or reserved sites change and forbids diagonal corner cuts. [PC crowd movement](studio/runtime/pc_crowd.gd) indexes mobile centers in separate ground and air buckets. Each bucket can contain many IDs. The old ground and sky arrays expose one stable representative for cell lookups. Use `occupants` for picking or unit targeting. Collision queries include neighboring centers whose body can extend into the search area. The swept center is tested against other bodies expanded by the mover’s asymmetric extents. Edges may touch. On contention the planner temporarily blocks only the 8-pixel anchors that would overlap a nearby unit and restores the borrowed nodes after the search. Cartridge maps retain the eight-of-sixteen walkability threshold. Building requires all sixteen and a clear CV5 unbuildable flag. Synthetic training terrain and the editor project use their own passability masks. Bare CHKs lack tile flag tables.

Group orders record each destination in fixed-point coordinates, including queued orders and both ends of a patrol. The formation planner sorts by position and breaks ties by actor ID. It checks destination bodies against already assigned slots and stationary obstacles. When the shared ground route has room for only one unit across, the planner spaces departures by estimated arrival time. The simulation still checks every stride. A blocked unit can wait, slide or reroute. Two units that block each other can yield in ID order.

[Passage traffic](studio/runtime/pc_traffic.gd) coordinates allied ground movement, attack-move and patrol orders. After temporary obstacles are removed, the planner measures the width across each straight section of the walk path. The first approaching unit in simulation order claims its direction through a single-file section. Allies going the other way can back out or wait beside the exit. These temporary routes still use the normal turn, movement and collision checks. Waiting units keep their exact goals and queued orders, then stagger their return to the entrance. Each claim belongs to a live route and expires when the order or terrain changes. Enemy units still block movement but do not share these reservations.

PC movement stores positions and velocities in units of 1/256 pixel. The reader records one numeric stride per pose interval for animation-driven walkers. Only move tracks can carry these values. A zero is a real pause in the stride. Other units use the normalized motion columns from the selected disc. Position drives the renderer, projectile origin and weapon range. For PC actors the four inclusive units.dat extents are measured from the moving center. The gap on each axis is zero where the bodies overlap. Otherwise it is the distance between the two facing edges. Target acquisition and firing use the length of this vector without rounding it to a whole pixel. A final step within a tile reuses the usual turn and stride budget and checks the swept body against the walk flags. If that side cannot be reached, the attacker can try another adjacent tile. Service orders and actors without PC dimensions keep their tile rules. Transport, recall and scripted relocation discard the old trajectory. A matching local ISO can fill missing strides on a private playback copy when the pose keys match.

The [US instruction booklet](https://nintendo64.pl/wp-content/uploads/StarCraft-64-USA.pdf) documents the 18-unit selection, grouped orders, automatic harvesting, five-place queues, rally points and Master Build routing. The [MappingCoreLib layouts](https://github.com/TheNitesWhoSay/Chkdraft/tree/fc6c77856c528d959cabdc9b2aa27732128f6d8b) informed the CHK, DAT, CV5 and VF4 readers. [Mining](https://liquipedia.net/starcraft/Mining) and [larva production](https://liquipedia.net/starcraft/Larva_%28Unit%29) provide provisional Brood War frame timings. These are gameplay references. No frame-for-frame N64 equivalence is claimed. The [play guide](README.md#play-a-skirmish) lists current limits.

## N64 export and validation

The desktop reader accepts a single JSON line on its existing pipe, or a saved patch through `--patch`. It loads an exact normalized NTSC-U revision for all targets and checks the scenario key and SHA-256. Use a new local path for every output.

```sh
python3 -IB rts/backend/cartridge.py build "$ROM" 008/008 --patch "$PATCH" --output "$OUT/edited.n64"
python3 -IB rts/backend/cartridge.py build "$ROM" 008/008 --patch "$PATCH" --target expanded --output "$OUT/expanded.n64"
python3 -IB rts/backend/cartridge.py build "$ROM" 008/008 --patch "$PATCH" --target homebrew --output "$OUT/preview.z64"
LOREWARS_TEST_ROM="$ROM" python3 -B -m unittest discover -s rts/tests -p 'test_*.py'
godot --headless --path rts/studio --script "$PWD/rts/tests/check_rom_build.gd" -- "$ROM" "$OUT"
python3 -B rts/tests/audit_rom_build.py "$ROM"
```

The Godot check needs an existing empty output directory and creates private test files there. It verifies a 5 by 3 change on Tutorial 1, a type and owner change, a new worker, undo, patch reload, a desktop skirmish, the F7 hero filter and Vanguard sample, all three export targets and overwrite protection. The optional audit recompresses all 96 scenarios and builds their homebrew data banks in memory. It tests data conversion only.

The editor writes the original scenario patch schema for ordinary changes. Version 4 keeps the version 3 object catalog and adds a nonempty `added` array of `[x, y, type, owner]` records. Coordinates use CHK pixels. Each added unit receives a fresh positive class ID, default health, energy and shields, and no attachment. Existing records retain all other bytes. Both CHK exporters update the UNIT length. A matching TILE section follows MTXM edits.

Version 5 adds a nonempty `retail` array. Each unique row is `[type, hp, shields, armor, ticks, minerals, gas, name]`. The `added` array is optional. Both [the editor](studio/retail.gd) and [the builder](backend/rombuild.py) write the map's UNIS and UNIx settings when present. Weapon columns stay intact. A blank name preserves the original name reference. Names are appended to STR in type order, assigning empty string IDs from high to low. The allocator excludes any ID occurring as a little-endian byte pair anywhere outside that table. It refuses the edit if a name cannot be stored safely. Rebuilds always start with the original map.

The retail encoder searches a bounded history for BOLT references. Shared length and distance extensions must come first for the console decoder. Encoding the same data with those extensions last can pass the offline decoder and produce a red screen in the game. Keep the ordering regression test. The rebuilt entry is decoded again before output. Longer uncompressed scenarios change the decoded size in their own directory row. Original-size builds keep directory pointers fixed. Expanded builds copy the 32 MiB input into a 64 MiB image and relocate the selected map to the second half. The entry retains its flags and key. For maps without custom units, only the decoded size and BOLT-relative offset can change in the first half of an expanded image. These writes are beyond the boot CRC input at 0x101000. An original-size no-op export in the same byte order is byte-identical.

### Expanded cartridge unit checks

Version 6 uses F6 definitions and tile placements plus F8 PNGs. [cart_units.py](backend/cart_units.py) assigns compact type IDs in editor ID order, adds CHK placements at tile centers and builds 32-byte descriptors. Only the compiler may append these types. The 32 MiB and homebrew targets reject this patch. [cart_sprites.py](backend/cart_sprites.py) quantizes each sampled frame against the selected terrain palette and writes resident GRPs with big-endian pointers and little-endian scanline offsets.

[cart_runtime.py](backend/cart_runtime.py) checks US instruction signatures before patching, advances the game heap past the bank, then updates the 6102 header checksums. At startup the loader copies the bank at ROM 0x03000000 to RAM 0x80169000. Descriptors begin at 0x8016A000, live bindings at 0x80170000 and sprite data at 0x80180000. During placement the parser temporarily sees a native behavior profile for safe lookups in the 228-entry tables. The hook restores the CHK ID and records the sprite pointer, actor pointer, cartridge ID and editor ID together. The primary image and HUD hooks resolve the extended identity from that row. Recycling a sprite invalidates the binding. Stock AI and triggers continue to see the native actor type.

```sh
python3 -IB rts/backend/cartridge.py build "$ROM" 008/008 --patch rts/examples/Scout-Flight.lwpatch --target expanded --output "$OUT/Scout-Flight.n64"
godot --headless --path rts/studio --script "$PWD/rts/tests/check_expanded_units.gd" -- "$ROM" "$EMPTY_DIR"
python3 -B rts/tests/run_native.py "$EDITOR" --rom "$ROM"
```

The Boot Camp test used Mupen64Plus-Next 3.0-Vulkan 8623e49, Angrylion, cxd4 and 8 MiB RAM. From fresh starts, select Rover (256) or Kestrel (257) and order it to move. Check that its HUD name and artwork follow the selection while the Marine keeps its original sprite. Save the raw libretro system RAM buffer after moving. Run `python3 rts/tests/audit_expanded_ram.py "$RAM" --moved 256` or use 257 for the second run. This verifies both live bindings, actor and image pointers, profile IDs, frame headers and the selected unit's displacement. Keep cartridge and memory dumps private.

See the [native runtime build and emulator notes](homebrew/README.md) for the separate RealityDevKit target.

## Object definitions

[Catalog](studio/catalog.gd) validates the editable data. [Crosswind](examples/Crosswind.lorewars) is a complete schema 3 fixture. A project stores `types`, `weapons`, `upgrades`, `next_id` and `units` alongside the sector name and tiles. A version 3 patch stores those five keys under `objects` alongside the original source fingerprint and layer deltas. The patch's top-level `units` array still contains changes to native records. Object placements are arrays of type ID, owner, tile X and tile Y. Editor overlays keep absolute custom IDs outside raw CHK data. The expanded cartridge compiler maps them to 16-bit types as described above.

- Starter IDs 0 through 3 preserve legacy sandbox identities. ID 0 is the required headquarters. Custom IDs start at 65536 and are allocated monotonically up to 2147483646. The order of rows only controls presentation and menu order. Never renumber surviving rows after deletion.
- Roles 0 through 3 mean ground, flying, building and headquarters. Target bits 1 and 2 enable attacks against ground and air. Damage types 0 through 2 mean explosive, concussive and normal. Body sizes 0 through 2 mean small, medium and large. The editor uses whole supply points. The runtime converts to half-points.
- `producer` is a worker ID for structures or a building ID for troops. The value −1 means placement only. `requires` is a separate structure ID or −1. The validator resolves forward references, rejects cycles and disallows native IDs outside the supported lists. Changes are staged before replacing live state. A schema 1 sector inherits defaults for its four types. A version 1 patch clears any active custom overlay.
- Schema 2 and earlier load with empty weapon and upgrade arrays. Combat stays local until a type assigns a shared `weapon`. A nonnegative `air_weapon` reference replaces just the air attack and must target aircraft. A value of −1 uses the default for each field. All categories share an ID namespace. Template IDs are temporary negative values and never enter saved files.
- Upgrade `target` refers to a project object or weapon. `researcher` identifies a project building or supported native factory. `after` names a prerequisite upgrade, or −1. Research chains must be acyclic. Effect indices follow `Catalog.EFFECTS`. Values 0, 2 and 5 affect weapons. Level quotes use the base value plus the step multiplied by the number of completed levels. Runtime and preview share `Catalog.quote`.
- The match keeps base types untouched. On completion, the researching team's affected types receive private copies. Actor references and subsequent spawns resolve those copies. A shared weapon bonus is applied only to the slots using its ID. Completed research is transient.
- The runtime compiles the catalog and production menus once per match. Live actor indices grow with the session. They remain separate from definition IDs. The CHK reader retains its 16,384-record input guard, and simulation supply, map dimensions and queue lengths still constrain play. Large catalogs and long matches use more memory.

## Source repositories

The engine comes directly from [godotengine/godot](https://github.com/godotengine/godot). Lorewars has its own development branch, releases and update schedule. To compare it with its baseline, run the following commands in a full checkout.

```sh
git fetch https://github.com/godotengine/godot.git refs/tags/4.8-stable
git diff --stat FETCH_HEAD HEAD -- modules/lorewars rts
```

The cartridge reader comes from [PKMN2K/StarCraft64-recomp](https://github.com/PKMN2K/StarCraft64-recomp). Initialize the pinned source checkout for desktop builds with the following command.

```sh
git submodule update --init -- rts/upstream/StarCraft64-recomp
```

The packager checks the submodule revision and copies only four committed Python tools and their license. Source archives and offline builds use the verified copies in `rts/backend/recomp`. Updating the fork on GitHub alone leaves the editor on its tested revision. To adopt a new revision, review the five files, update the Git submodule reference, the offline copies and their checksums together, then run the tests below.

## Run from source

Use Godot 4.8, Python 3.10+ and a desktop OpenGL driver. Run these commands from the repository root. On Windows use `py -3` in place of `python3`.

```sh
python3 -m pip install --target rts/backend/vendor -r rts/backend/requirements.txt
godot --path rts/studio
```

**Game Assets** opens the six ZIPs in the checkout. The bridge also works directly with an original ROM without third-party Python packages. Use **Try CHK layers** to edit a synthetic map without any game data.

## Data path

The reader uses [StarCraft64-recomp](https://github.com/PKMN2K/StarCraft64-recomp/tree/596b2384163055b750d07887add2d05fac00c662) for ROM verification, BOLT auditing and decompression, and map metadata. See [source provenance](backend/recomp/README.md). The reader runs as a separate Python process. No cartridge code runs inside Godot.

- `backend/cartridge.py` accepts a verified ROM, a single-ROM ZIP or the encrypted project. A catalog lists 96 maps. A map request returns a CHK, two in-memory PNG sheets and bounded local gameplay tables. The tables stay in memory and are excluded from the package.
- `backend/assets.py` provides a callable `Project` object for future tools. Inside `with assets.Project(folder, password_bytes, rom_info.NTSC_U_SHA1) as project`, use `project.index["records"]` to enumerate IDs and `project(resource_id)` to obtain verified bytes for any entry. Prompt for the password locally. Avoid logging returned data.
- `backend/graphics.py` resolves CV5 group IDs to VX4 tiles and 4 × 4 VR4 images, applies horizontal flips and expands RGBA5551 colors. The unit view follows the units, flingy, sprites and images tables to a GRP frame. It reads labels from the local string table.
- `studio/scenario.gd` edits by offset in an immutable source copy. The original hash and member ID bind a patch to its map. Unsupported sections survive byte for byte.
- `build_assets.py` can build a new local set using `python3 rts/build_assets.py /path/to/input.z64 "rts/local/Game Assets" rts/local/archives.json`. It prompts twice, checks each member, and requires a new output directory and hash list. New encryption salts change ZIP fingerprints. Use the matching local hash list in a private build and keep its download target in sync.

The editor never publishes changes. Keep decrypted working files private. Generated ZIPs, ROMs, screenshots, test captures and credentials do not belong in source changes. The six existing encrypted assets have their own distribution scope and are excluded from the binaries.

## ChkForge integration

[ChkForge at 03fa0c6](https://github.com/heinermann/ChkForge/tree/03fa0c64a074206859f310fb704d13d7f1a6a04d) pins [Chkdraft at fc6c778](https://github.com/TheNitesWhoSay/Chkdraft/tree/fc6c77856c528d959cabdc9b2aa27732128f6d8b). With the corresponding submodule initialized, verify the generated layout with `python3 rts/chkforge/import_layout.py /path/to/ChkForge --check`. Omit `--check` to regenerate. If Chkdraft is a separate checkout, supply `--core /path/to/Chkdraft`.

For automatic opening, apply `python3 rts/chkforge/enable_launch.py /path/to/ChkForge` to a clean checkout of that revision, then build ChkForge with its own dependencies. This adds `--lorewars-edit` to the external Qt app. The standard drag-and-drop workflow remains available. The reader accepts an edited copy only if its full contents can be reproduced through the supported patch fields.

## Test

```sh
sha256sum -c rts/backend/recomp/SHA256SUMS
PYTHONPATH=rts/backend/vendor python3 -B -m unittest discover -s rts/tests
godot --headless --path rts/studio --script "$PWD/rts/tests/check_studio.gd"
godot --headless --path rts/studio --script "$PWD/rts/tests/check_runtime.gd"
godot --headless --path rts/studio --script "$PWD/rts/tests/check_objects.gd"
godot --headless --path rts/studio --script "$PWD/rts/tests/check_editor.gd"
python3 -B rts/tests/run_native.py /path/to/lorewars
```

The native runner executes editor, runtime, Retail Units, sprite, ability, custom race, object, mission and standalone export checks in the release template. The optional `python3 -B rts/tests/probe_cartridge.py /path/to/lorewars /path/to/input.zip` reads a verified local cartridge, tests the 96-map inventory and decodes all eight terrain sets. It advances 48 simulation steps per scenario and 480 on Three Kingdoms, checks selected statistics and mining, compares draft bytes, then adds a custom aircraft, weapon and upgrade. It loads the saved patch in the player, starts the same research in both programs and compares them after 96 steps. It also loads a native unit variant into both programs. It tests initialization and early simulation only. No gameplay assets are written by the probe.

To compare the entire asset project against a local ROM, use `python3 -B rts/tests/verify_assets.py /path/to/input.zip "Game Assets"`. To exercise the packaged reader and UI together, add `--assets "Game Assets" --rom /path/to/input.zip` to the native test. Both prompt locally. Never pass the password as a command argument.

## PC input tests

The PC reader uses the [pinned StormLib builds and path list](backend/disc_lib/NOTICE.md). It runs in the Python backend. The native editor and player share the source picker, the bridge and the 32-pixel PC tile renderer. The N64 renderer uses 16-pixel tiles. The PC archives, disc images and passwords stay on the local machine.

The Python suite includes synthetic PC format and split archive tests. For optional integration tests, pass the two supported local discs in StarCraft, Brood War order. Keep them in one folder for the shared artwork.

```sh
python3 -B rts/tests/run_native.py /path/to/lorewars --pc-iso "$SC" "$BW"
```

Use `--pc-archives` with the two Data ZIPs or first multipart files to exercise the local password prompt. The runner asks for the password on the terminal. The tests open campaign and multiplayer scenarios, check terrain and unit tables, save and reload edits, verify undo, start skirmishes and check the cartridge export guard.

Pass `--first-strike "$SC"` to the native runner with the damaged PC ISO, Data ZIP or first source part. Place the verified `Maps.zip` beside the input or in the parent of `Source Files`. The test checks the editor and standalone player, including PC table hashes, rescue, power, victory and defeat. Recovery is restricted to the unreadable StarCraft campaign block 49. The reader verifies the map bank, cartridge entry 008/01E and classic CHK digest before combining the layout with PC assets. A custom trigger set takes precedence over the built-in mission.

The verified fallback CHK has an empty MBRF section and five Fenix actions pointing at blank.wav. The importer reads their PC filenames from the retained string table. It checks the Protoss tutorial digest before borrowing its duplicate First Strike briefing and any missing briefing recordings. Only the briefing record and strings travel with the map as first_intro. Its digest is checked again on load. The dedicated First Strike rules trigger the five lines. No tutorial gameplay triggers run in this mission.

For a separate pass over a private folder of flat CHK files, run the following command. Each scenario is checked for an exact round trip and an editable terrain patch.

```sh
godot --headless --path rts/studio --script "$PWD/rts/tests/check_all.gd" -- "$CHK_DIR"
```

## Desktop packaging

Use SCons and the platform toolchain documented by Godot. Build a release template from this tree, including the native module. For example, use the following Linux x64 build.

```sh
scons platform=linuxbsd target=template_release arch=x86_64 modules_enabled_by_default=no module_lorewars_enabled=yes module_gdscript_enabled=yes module_text_server_fb_enabled=yes module_freetype_enabled=yes module_svg_enabled=yes module_godot_physics_2d_enabled=yes disable_3d=yes vulkan=no opengl3=yes wayland=no x11=yes
python3 -m pip download --only-binary :all: -d wheels/linux -r rts/backend/requirements.txt
python3 rts/package.py linux bin/godot.linuxbsd.template_release.x86_64 dist/lorewars-Linux-x64 --wheels wheels --strip strip
```

For a Windows x64 cross-build, use LLVM-MinGW with `platform=windows use_mingw=yes use_llvm=yes d3d12=no`, retaining the same modules and omitting the Linux display flags. Download the [CPython 3.13.12 embedded x64 ZIP](https://www.python.org/ftp/python/3.13.12/python-3.13.12-embed-amd64.zip) and keep it intact.

```sh
python3 -m pip download --only-binary :all: --platform win_amd64 --python-version 313 -d wheels/windows -r rts/backend/requirements.txt
python3 rts/package.py windows bin/godot.windows.template_release.x86_64.llvm.exe dist/lorewars-Windows-x64 --wheels wheels --embed python-3.13.12-embed-amd64.zip --strip llvm-strip
```

Each package contains both LoreWars and StarCraft64X. The packager uses an explicit file list and verifies dependencies against SHA-256 hashes. It requires a new output folder. The launch builds use the compatibility renderer, the fallback text server and the desktop template. The source project can also run inside the full Godot editor.

### Build the desktop installer

The [installer](preview/LoreWars-PC.zip) carries the updated program packs, examples and backend files for both platforms. For each platform it reuses the verified native runtime from [v0.1.0](https://github.com/PKMN2K/lorewars/releases/tag/v0.1.0) and checks every file in the assembled installation.

To refresh it, use the original release executables as the templates for `rts/package.py` without stripping them again. Put the two unmodified v0.1.0 ZIPs in `releases` and use fresh output folders named `dist/LoreWars-PC-Windows-x64` and `dist/LoreWars-PC-Linux-x64`. Run the generator before launching either build so no caches enter the package.

```sh
python3 -B rts/preview/make_installer.py dist releases
```

## Licenses

Godot and the lorewars native module and Godot scripts use the [MIT license](../LICENSE.txt). See [Godot notices](../COPYRIGHT.txt) and the [MappingCoreLib license](chkforge/MappingCoreLib-LICENSE.txt). The separate Python reader, archive builder and BOLT audit use [GPL-3.0-or-later](backend/COPYING). The other pinned recomp tools retain their [original license](backend/recomp/LICENSE). Desktop builds include the license files for pyzipper, PyCryptodome and the Windows embedded Python distribution where used. The external Qt application is separate. Game content retains its own rights.

## Integrated faction rules and campaigns

Enhanced F10 definitions add a per-team rules record to a faction. Schema 8 and patch 10 preserve this record alongside optional trigger, sprite and ability data. The separate schema 4 review variant is recognized by the presence of races and slots. The importer normalizes worker aliases, producer links and research gates before running the existing dependency checks. Standard projects still save with the oldest applicable version.

A version 1 .lwcampaign file contains settings, including ordered campaign routes, and standalone project snapshots. The exporter validates paths through the route graph, checks F12 switch writers and hero placements, strips unrelated fields and emits a format 2 manifest with numbered maps. Chapter 0 is the start. The route value -1 means finish on victory or retry on defeat. Switch 0 disables the alternate. Graph checks cover structural reachability. Authors should also playtest the trigger conditions.

The player keys its checkpoint file by a digest of the manifest including map hashes. Before writing it verifies temporary file contents and uses a rename. On read it checks counts, indices, levels and hero stats. Unreadable saves stay intact until a new campaign is confirmed.

Run the focused tests from the rts directory with Godot 4.8. The release runner also executes both suites.

```sh
godot --headless --path studio --script "$PWD/tests/check_vesper.gd" -- "$PWD/examples/Vesper.lorewars"
godot --headless --path studio --script "$PWD/tests/check_campaign.gd" -- "$PWD/examples/Vesper-Signal.lwcampaign"
```

For a packaged Linux editor, use an existing empty output directory. The Windows target takes the corresponding player template.

```sh
./lorewars --headless -- --export-campaign linux auto "$PWD/output" "$PWD/Vesper-Signal.lwcampaign"
./output/Vesper-Signal --headless -- --verify-game --ticks=1440
```

## Harvesting

Project schema 9 and patch version 11 store shared deposit quantities and custom resource definitions in `economy`. The optional `economy.standard` entry controls unassigned teams. Each custom race owns its own `harvest` overrides. An omitted rule uses the defaults in `studio/harvest_defs.gd`. The new F12 operations `balance` and `grant` also require these versions when targeting minerals or gas.

Minerals and gas use IDs 0 and 1 in resource fields. Custom resources use the same ID allocator as F6 objects. Deposits use tile coordinates. The simulation charges additional costs when an order is accepted and applies its cancellation refund percentage to each resource. Only deliveries at a depot increase team balances from harvesting.

Run the editor, simulation, validation and campaign packaging checks from the rts directory with Godot 4.8. The native runner includes the same suite.

```sh
godot --headless --path studio --script "$PWD/tests/check_harvesting.gd" -- "$PWD/examples/Amber-Ford.lorewars"
```


## C++ PC combat

The editor and standalone player carry the same two x64 libraries in their PCKs. [combat.h](combat/combat.h) handles launch, acceleration, tracking, impact delay, splash bands and fixed-point health.

[campaign.h](combat/campaign.h) maintains per-owner CHK action cursors and a per-match clock. A fresh condition pass runs every 30 simulation ticks. Waits resume on their scheduled frame. The runtime processes up to 512 records, 255 locations, 32,768 actors and 1,024 emitted actions per pass. An unsupported condition cannot satisfy a trigger. Unit operations update a temporary snapshot in script order. The [bridge](studio/runtime/campaign_runtime.gd) applies emitted commands to the battlefield and refreshes the snapshot on later passes.

[briefing.h](combat/briefing.h) compiles each applicable MBRF record into a timeline of waits, objectives, speaker changes, sounds and transmissions. The panel uses a separate clock until mission start. In combat, simulation ticks trigger each line and real time controls speech playback. The ISO reader resolves enabled MBRF and TRIG sound references inside the selected mission. The editor converts bounded mono PCM into IMA ADPCM. Map records hold at most 128 clips and 7 MiB of encoded audio per scenario. Maps without an audio bank retain their text and timing. Only the local catalog test raises the overall data budget. Editable project limits are unchanged.

[pcportraits.py](backend/pcportraits.py) collects enabled MBRF Show Portrait and TRIG Transmission unit IDs. The importer resolves the normalized unit table against the selected edition's portdata.dat and portdata.tbl. Each map can carry up to 32 speaker IDs and 2 MiB of compressed clips. Units sharing a portrait use one set of takes. The optional packet belongs to the map so projects and exported games can use different speakers on the same terrain.

[pcmusic.py](backend/pcmusic.py) reads the original 22,050 Hz stereo PCM at 16 bits per sample. The title is enough for catalog scans. Campaign imports use the human OWNR slot and SIDE value. Maps with open slots and tileset imports get all three rotations. The longer Brood War first tracks stay intact. The four unreadable StarCraft Zerg resources use the verified same-name Brood War recordings when both sources are present. [pcmusic.json](backend/pcmusic.json) binds each of the 35 distinct recordings to its exact PCM length and SHA-256. This index contains no audio.

With music, the reader and portable projects prepend LWS1, a little-endian 32-bit directory length, a JSON array of track IDs and the listed PCM blocks to an ordinary JSON or LWM1 response. [music_bank.gd](studio/runtime/music_bank.gd) reads blocks independently, rejects unknown, duplicate, damaged and unreferenced tracks, and keeps the existing map and film budgets separate. Project rows reference subsets of the directory. Exports store each recording under a fixed internal name and load it on demand. The public installer carries the index and playback code only.

The standard native suite uses small generated samples to check menu continuity, keyboard mute, missing tracks and the portable music format. For full playback tests, install both templates and put the two disc images in the same folder. Run `python3 rts/tests/run_native.py /path/to/lorewars --pc-music /path/to/SC.iso /path/to/BW.iso`. Each editor and player run opens one disc in a fresh process. These tests check stereo mixer output, track rollover, speech levels, pause and resume, outcomes and cinematic transitions. The editor test also saves and reloads projects and rejects modified music.

[pcmovies.json](backend/pcmovies.json) binds the two disc openings and 15 [campaign transitions](https://n-gry.pl/dzienniki/2829) to verified disc entries. The Terran disc has two unused scenarios, so the third film follows The Big Push at SC-C0340. Never derive movie order from a sorted file list. [pcmovies.py](backend/pcmovies.py) checks the expected length and SHA-256 of every film and location card before returning a complete sequence. The compact map-only archive path still works without videos.

Only projects with movies use the LWM1 envelope. Its four-byte magic and little-endian unsigned 32-bit JSON size precede the usual JSON payload. Each map's films array lists clip keys in playback order. The remaining bytes contain the original SMK files in first-use order, with duplicates stored once. [movie_bank.gd](studio/runtime/movie_bank.gd) verifies names, sizes, hashes and exact EOF. The bridge uses the same format for a mission response. Exports store individual clips under fixed internal paths. The game loads a clip when playback starts. The 608 MiB movie allowance is independent of the original map and atlas budgets.

[cinema.h](combat/cinema.h) extends the portrait decoder for 320 × 308 video and 640 × 308 cards. [cinematic.gd](studio/runtime/cinematic.gd) presents both at the original 640 × 308 aspect ratio. Each call advances the indexed plane and palette and unpacks the associated 22,050 Hz stereo DPCM. The full first audio packet is ready before the mixer starts. Playback follows the mixer clock and runs separately from the match. Run `python3 rts/tests/run_native.py /path/to/lorewars --pc-cinema /path/to/SC.iso /path/to/BW.iso` with sibling editor and player binaries to exercise both entry points. These tests use isolated Always triggers to check victory and defeat without a full mission playthrough.

[portrait.h](combat/portrait.h) decodes the silent 60 × 56 SMK2 portrait profile into RGB frames in a caller-owned buffer. It handles per-frame palette changes, Huffman tables and delta blocks, with limits on input size, frames, tree depth and scratch space. [pc_portraits.gd](studio/runtime/pc_portraits.gd) decodes on demand, caches up to 24 sheets and selects frames at 10 fps. The briefing uses the script clock and four speaker slots. In combat the speech channel can outlast the trigger wait. A new transmission takes over the panel. Use the synthetic portrait tests in check_campaign.cpp and test_pcportraits.py for changes to the decoder and importer. The private campaign tests exercise playback in both scenes. The standalone catalog check also decodes the portrait takes and reports portrait_maps and portrait_speakers.

[ai.h](combat/ai.h) resolves four-byte tags against the original directory-first and later directory-offset layouts. It supports two bounded 64 KiB banks, 96 concurrent threads and up to 256 instructions per thread per update. Unknown opcodes and invalid branches halt the affected thread. Recognized commands with unimplemented effects increment the skipped counter. The interpreter groups some town requests and uses the existing economy for affordability, queues, placement and prerequisites. Each team has a production cap per unit type, four defense lists and up to 32 guard posts. A post remembers its assigned actor until loss or conversion. Town coverage uses the nearest available defenders. Silo stock and Ghost designation are separate events. Interrupting the order cancels the pending strike. The approximation uses the target tile to distinguish blocked and open ground, and the unit destroy score for strength. An attack order uses the project’s pathfinder. The local scanner obtains AI data from the selected disc archives. Never commit the imported banks or projects.

[research.h](combat/research.h) reads the base and expansion DAT column layouts plus CHK restrictions and price overrides. Slots 0–60 represent upgrades. Slots 61–104 represent technologies. The [adapter](studio/runtime/pc_research.gd) offsets these slots by 32768, below the project ID range. Tables are optional so old PC projects still load. Imported levels reset per map and remain separate from custom campaign research carryover. Research requests retain the desired level and priority while the bridge reports completed and active work. The AI waits for the requested upgrade level to start and retries interrupted jobs.

[PC commands](studio/runtime/pc_powers.gd) use the original technology indices and the player's completed levels. The match creates the controller when the PC research tables are present. The command panel, context orders and computer tactics share validation and execution. Only the simulation advances timers. An approach stores its target and pays on arrival after validation. The field retains vision, detection and terrain occupancy. Combat applies temporary defenses to incoming damage. [Ammunition and travel](studio/runtime/pc_ordnance.gd) handles production limits, launched units, nuclear strikes, flight and canal links. Placed units and trigger-created units share the same property decoder. Both runtime files must be in the desktop and export pack lists.

[transport.h](combat/transport.h) checks eligibility and slot transitions. The campaign snapshot includes available capacity or passenger size. The AI reserves seats in unit order and selects by squared distance. [transport.gd](studio/runtime/transport.gd) owns actor links and updates occupancy on the live pathing grid. A passenger keeps its ID and supply usage. Its location follows the carrier for trigger checks. The verifier counts accepted boarding orders separately from completed embarkations and bunker entries.

[opening.h](combat/opening.h) retains the one-pass API and integer comparison helpers for compatibility.

[extension.cpp](combat/extension.cpp) binds those operations using the Godot 4.8 C ABI. The adapter accepts bounded integer arrays, detaches them before mutation and keeps no pointers into the simulation. [combat.gd](studio/runtime/combat.gd) schedules actions on the simulation clock, owns references to actors and submits native operations. The renderer consumes the resulting positions, effects and audio cues. Code comes only from the editor pack. No project may supply a library path. A writable user data folder that permits native code is required.

The tracked binaries can be rebuilt on Linux x64 with Godot 4.8, g++ and Zig 0.13.0. The script generates the ABI header in a temporary directory and writes fresh library hashes. Set GODOT, CXX or ZIG to use explicit executable paths.

```sh
python3 rts/combat/build.py
g++ -std=c++17 -Wall -Wextra -Werror -fsanitize=undefined rts/tests/check_combat.cpp -o /tmp/lw-check
/tmp/lw-check
g++ -std=c++17 -Wall -Wextra -Werror -fsanitize=undefined rts/tests/check_campaign.cpp -o /tmp/lw-campaign
/tmp/lw-campaign
```

Use the normal pack and preview build steps after changing these files. The ISO tests also cover real release markers, delayed damage, a projectile surviving the shooter, invalid events, original sounds and project round trips.

### Private catalog integration test

The following local command takes the two supported PC images, one installed x64 template and a new output path. Use the reader dependencies from the desktop package. Pass `--fallback` when the original StarCraft mission is unreadable and the verified Maps.zip bank is available. Only that option prompts for its password. Keep the output private.

```sh
python3 rts/tests/build_pc_catalog.py "$SC_ISO" "$BW_ISO" "$PLAYER_TEMPLATE" "$OUTPUT" --fallback
"$OUTPUT" --headless -- --verify-game --sample-groups --ticks=240
"$OUTPUT" --headless -- --verify-game --tutorials --ticks=96
"$OUTPUT" --headless -- --verify-game --by-terrain --ticks=96
"$OUTPUT" --headless -- --verify-game --by-terrain --campaign-only --ticks=240
```

The read-only format 4 catalog groups layouts by game and by campaign or multiplayer origin. It shares one bank per game and tileset, with limits of 320 records, 13 banks and 480 MiB. Each record retains its own size and digest checks. The editor project and branching campaign limits stay unchanged. The group sample exercises menu selection and restart. The terrain sweep loads each bank once, opens every record and steps its match. The sweep checks playback startup. Mission completion and original AI behavior require separate tests. Multiplayer maps run locally against the simulation.


For the release-template integration suite, pass a private directory prepared by
`build_pc_catalog.collect` to `python3 rts/tests/run_native.py /path/to/lorewars --pc-catalog /path/to/catalog`.
When portrait files are present, the suite first checks the briefing timeline of
each mission and runs each enabled transmission action on a separate test trigger.
The suite opens nine maps in each scene, plus First Strike when the recovered briefing is present. When the private staging folder
includes the matching audio, both scenes check project round trips, speaker
changes, playback, pause, replay and starting combat at tick zero.
The tutorial test covers all six transmissions and the optional branch to the first Terran mission.
It creates a rescue and barracks victory
on Wasteland, advances the Desperate Alliance countdown to the final attack and
removes the five installations on Braxis. It also checks both loss paths and
restarts. Check the enemy lab retry and actual bunker occupancy on those maps.
[PC ability checks](tests/check_pc_powers.gd) also run with `--pc-catalog` in each corresponding release executable. Give the runner sibling editor and player templates and a private catalog directory containing both terrain-zero atlases. The tests exercise all 24 base and 33 expansion technology entries, a live statistic for each researchable upgrade, targeted and automatic commands, ability interactions, movement and ammunition. They use controlled units and advance long timers explicitly.

[Movement checks](tests/check_pc_movement.gd) run with the same option. Regenerate both private terrain-zero atlases with the current reader so their movement clips contain stride data. The suite checks animation waits, diagonal travel, stopping, range, speed modifiers, edition-specific Dropship acceleration, transport, multi-unit occupancy, picking, swept collisions, queued formations, single-file traffic in both directions, orders interrupted while yielding and temporary reservations. The separate `--pc-defaults` suite checks upgrades to existing PC projects and the F11 defaults.

A separate field for each disc exercises map prices, cancellations, team-specific
effects, ability commands, carrier capacity, blocked drops and bunker fire.
These tests manipulate match state to reach the conditions quickly.
They do not play a complete campaign.
