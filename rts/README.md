# LoreWars and StarCraft 64X

LoreWars is a desktop RTS editor built from Godot 4.8. The editor and the StarCraft 64X player share a skirmish simulation. This preview supports Windows and Linux x64.

## Build a PC game

1. Launch **lorewars.exe** and choose **PC ISO**. Open a [local image or the first part of an encrypted set](#open-a-starcraft-or-brood-war-pc-disc). Use Brood War with both games together for the expansion units and all eight tilesets. StarCraft has five tilesets.
2. Select **New PC map…** below the map list. Name the map, pick a tileset and set each dimension from 32 to 256 tiles. Keep the two starting positions for a playable match against the computer. Uncheck that option to build a mission from scratch. Alternatively, open an existing PC map and apply any matching patch before saving.
3. Choose **Terrain → Tile palette** to paint. In **Units**, open **F7** to place a PC unit or change its statistics. **F6** creates independent custom objects. Select a worker or building as the producer for a type you want to build. Pick the owner, click **Apply changes** and click on the map to place the unit.
4. Press **F8** to import a PNG sheet or numbered frame sequence. Pick a custom object or a PC slot, choose a state such as Idle or Move, set the grid, frame range, directions and speed, then apply the artwork. Changing a PC slot affects its instances on this map. Choose **Original PC artwork** to remove a replacement. See [original PC unit animations](#original-pc-unit-animations) for playback and older projects.
5. Use **F9** for abilities, **F10** for races and resources and **F12** for objectives and events. Press **F5** to play your current edits. Use the race button to set the default race for an open start.
6. **Save project** writes a portable `.lwpc` with the original scenario, edits, PC artwork, movement and combat tables, and your custom definitions. Reopen it with **Open** or drag it into LoreWars. **Ctrl+Shift+S** saves a map copy. **PC project → New map with these assets…** creates another map with the same tileset and optional custom catalog. Placements, resource nodes, team assignments and objectives start fresh.
7. Press **F11**. Set a title and add more maps if needed. Choose **Save game project…** to keep the game menu, map order and editable copies of the maps in a `.lwgame` file. Open it later with **Open**. Choose **Edit selected map**, make changes, then use **Ctrl+S** to save to that game project. **F11** returns to the list. The original map files stay separate.
8. In **F11**, select **Windows x64**, choose an output folder and click **Export game**. Copy just the resulting `.exe` to a compatible Windows PC. Players need no game installation, editor, archive password, Python, internet connection or companion files. For linked missions, use [Campaign Editor](#campaign-editor) instead.

| File | Contents | What you need to reopen it |
| --- | --- | --- |
| `.lwpc` | One editable PC map and its assets | LoreWars |
| `.lwgame` | Title screen, options and editable map copies | LoreWars |
| `.lwcampaign` | Chapters, briefings, campaign routes and map copies | Campaign Editor |
| `.lwpatch` | Only the changes to a scenario | The matching original scenario |
| `.exe` | Playable game with the LoreWars desktop simulation | Compatible Windows x64 computer |

**Asset privacy.** PC projects and exports contain readable artwork and game data. They do not copy the disc, game executables or source password. Keep private projects local. Use only content you have permission to share in any game you distribute.

**Runtime scope.** F5 and exported games share the [desktop simulation](#what-this-preview-simulates). See [standalone defaults](#standalone-defaults) and [PC mission triggers and AI](#pc-campaign-missions). F12 missions take precedence.

## Original PC unit animations

Opening a PC map or creating one from a supported local source imports the original graphics and animation tracks. Keep the StarCraft source alongside Brood War so the expansion can load its shared artwork. New saves and exported games include the tracks. They take up additional space in the project budget, separate from the PNG replacement budget.

- **Inspect a unit** by selecting it on the Units layer and pressing **F8**. Select the PC entry and an action. The preview runs at 24 ticks per second. Pause, drag the timeline, step through ticks or choose a facing. Directional artwork has 32 headings. A held pose can occupy several ticks.
- **Preview orders** with **F5**. Try moving a Marine, firing on a target and moving again. The shared desktop renderer selects walk, stop, ground or air attack, recovery and death tracks. Some units have separate turret mounts, moving shadows or engine overlays. Buildings can have separate construction and production tracks.
- **Use custom PNGs** for a supported state as before. A matching custom clip takes priority, followed by the custom idle fallback for live units. To restore native artwork for every state, clear all the unit's custom clips, including Idle. The extra native actions in F8 are preview-only.
- **Upgrade a saved map** by opening the earlier `.lwpc`, choosing **PC project → Import animations and sounds…**, and selecting the matching PC ISO, Data ZIP or first source part. Save after checking F8. In an older `.lwgame`, use **Edit selected map** and **Ctrl+S** for each map, then rebuild with F11. The import preserves placements, triggers, custom artwork and statistics. An older project without animation data still loads with its original still images.

The animation player follows a deterministic selection of the original visual instructions. Random waits and branching idles can differ from retail. Some glow, palette, weapon and layered effects are approximate. A previewable cast, morph or burrow sequence does not add the corresponding gameplay ability. The simulation reads bounded attack and damage markers from the imported clips. This update applies to PC projects and leaves cartridge rendering unchanged.

## Standalone defaults

Put the two original PC images together in `Game Assets/Source Files` beside StarCraft 64X. Launching the player opens the scenario picker with title music and selects Boot Camp for StarCraft or Escape from Aiur for Brood War. A local ISO takes priority over a locked archive. With both ISOs available, StarCraft opens first. Use **Open PC ISO** to switch games. Encrypted sources still ask for the password locally. The editor continues to wait for your selection.

You can launch a particular project or image directly, or use `--training` to go straight to practice. With no local source the player offers its normal lobby. Startup never downloads a game.

PC maps use their included movement, combat, research, transports, mission scripts, AI, sound, animated portraits and movies automatically where supported. Opening an older `.lwpc` in the player, previewing a campaign or building an executable can fill missing data from matching local ISOs in **Source Files**. The reader checks the tileset and gameplay tables, and checks the original scenario before adding mission media. The project on disk stays unchanged. To keep the upgrade in the editable project or use an encrypted source, use **Import animations and sounds…** and save. Without matching data older maps retain their available features. Keep builds that include your disc assets private.

F11 keeps your map order, race assignments and quick start setting. In the player and in a multi-map export, a victory can select the next mission when its original scenario is present exactly once in the same edition. A renamed map keeps its identity. Leaving early or losing keeps the current map selected. A Campaign Editor project follows its own routes, locks and checkpoints. A chapter with an original briefing goes straight to it unless the author added text or the player is replaying a chapter.

## PC campaign missions

Open **PC ISO** and select a campaign map. Press **F5** to test, **O** to show objectives and **F11** to export. For older projects in F5, use **PC project → Import animations and sounds…** with the matching source and save again. This also refreshes the AI scripts, research tables, names, animated portraits and available mission sounds. Campaign audio requires a matching original scenario. Existing edits stay in your project. Each new match starts with fresh timers, switches, alliances and script positions.

Briefings play before the match clock starts. Press **Space** to pause or resume, **Right Arrow** to jump to the next line and **R** to replay. Click **Start mission** or press **Enter** or **Esc** to start immediately. **Back** returns to the map or menu. When both missions are available, **Skip tutorial** takes you from Boot Camp to Wasteland without repeating the opening movie.

**PC music** starts in the scenario picker after opening an original ISO or a full **Source Files** archive. The standalone catalog plays the selected game's title track. Each mission uses the player's briefing theme, cycles the three race tracks during combat, and plays the victory or defeat cue once. In skirmishes, an open slot follows your chosen race. The score gets quieter during speech and stops during movies.

- Press **Ctrl+M** to mute or restore music for this session. Speech, sound effects and cinematic audio stay on. **Ctrl+J** plays or skips *Radio Free Zerg* in a Brood War menu or match when that recording is available.
- Keep both full sources together. The supported StarCraft disc has four damaged Zerg files. LoreWars uses the Brood War copies for the ready room, the second and third battle tracks, and victory. Without the companion disc, the other music and gameplay remain available.
- To add music to an older PC project, use **PC project → Import animations and sounds…** with the matching ISO or full source archive and save again. Compact Data ZIPs lack these recordings. Music adds about 90–130 MiB to a campaign map and up to 341 MiB to a skirmish. A game or campaign stores shared tracks once. Keep exports containing disc assets private.

**Campaign cinematics** play directly from the original PC files with stereo sound. Choose **PC ISO** or open the matching **Source Files** archive. Boot Camp and Wasteland share the StarCraft opening. Escape from Aiur starts with the Brood War opening. The 15 campaign scenes play after the corresponding victories, including the ten location cards where present. Restart goes straight to the briefing. A defeat never plays the victory scene.

- In the editor, choose **PC project → Preview cinematic** on a mission with a movie. **F5** tests its in-game timing.
- In the full standalone catalog, open **Cinematics** to replay any of the 17 sequences. The selected map stays unchanged. In a single-map export, choose **Watch cinematic** on the mission menu.
- During a movie, **Space** pauses or resumes, **R** replays the sequence and **Right Arrow** skips the current card or clip. **Esc**, **Enter** or a left click skips the whole sequence.
- To add movies to older projects, choose **PC project → Import animations and sounds…**, select the matching full disc source, save and export again. The editor keeps the original clip bytes inside the project. Missing media leaves normal mission play available.

The four briefing slots play the original PC portrait clips. Listeners idle while the speaker talks. During a mission, the current speaker appears beside the transmission text, including voice cues with no subtitles. Combat speed does not speed up the voice or the talking animation. The game cycles through the supplied takes for each line. It does not generate mouth shapes from the audio. If portrait footage is missing, the panel uses the unit sprite when available.

The editor imports the movies, portraits, voice lines and sound effects referenced by the selected mission. Save as an **.lwpc** project to keep these clips with the map. Patches retain edits only. Keep the project or reimport the media when applying a patch. Projects without clips still show the subtitles and follow the script timing. The recovered First Strike layout uses its separate mission logic.

The C++ runtime checks the original map conditions during play. It handles location checks, resources, switches, unit counts, kills, deaths, score counters, timers, waits, voiced transmissions, scoreboards, map pings, camera movement, reinforcements, ownership transfers, scripted orders and mission outcomes. Edited locations and placements feed those same checks. A custom F12 mission or custom race assignment overrides the imported campaign logic. Multiplayer maps retain the local skirmish rules.

Computer towns can request production, research technologies, upgrade their forces, wait for research to start, assign guards to towns and resource sites, replace lost guards, respond to allied calls for help, garrison bunkers, load and unload transports and attack. Scripted nuclear strikes require a loaded silo and a Ghost. Interrupt the Ghost during designation to prevent impact. LoreWars chooses building sites and attack targets using its own terrain and movement rules. Some commands are approximate or skipped. Coordinated air drops, computer spell choices and attack targeting can differ from the original games. These gaps can prevent a mission from finishing. The PC catalog lets you select missions individually. On victory, a Set Next Scenario action can preselect a matching mission in the same game when you return to the menu. Use the Campaign Editor for a custom sequence.

### PC research, abilities and transport controls

Select the research building to see available work. Hover over a button for the full name, price and duration. Press **C** to cancel an active job and refund the cost. A building can run one job at a time. The starting levels, maximums, prices and availability come from the map and the matching PC tables. Research applies to existing units and new production for that player. A restart restores the authored starting levels.

PC maps with the matching disc tables use the same abilities by default in F5, StarCraft 64X and exported games. Research unlocks the commands on eligible units. **Z**, **X** and **V** select the first three targeted commands when those slots are free. Click the command panel for the full set. Aim on the field or use the minimap for a location. **Esc** or right-click cancels targeting. A mobile caster can approach an out-of-range target. **Stop** cancels the approach before energy is spent. **P** orders mobile units to patrol between their current position and a destination.

| Race | Commands and effects |
|---|---|
| Terran | Stim Packs, Lockdown, EMP Shockwave, Spider Mines, Scanner Sweep, Tank Siege Mode, Defensive Matrix, Irradiate, Yamato Gun and both cloaking technologies. Brood War adds Healing, Restoration and Optical Flare. |
| Zerg | Burrowing, Infestation, Spawn Broodling, Dark Swarm, Plague, Consume, Ensnare and Parasite. Brood War adds Lurker Aspect and the Devourer's acid spores. |
| Protoss | Psionic Storm, Hallucination, Recall, Stasis Field, Archon Warp and the Arbiter's cloaking field. Brood War adds Disruption Web, Mind Control, Dark Archon Meld, Feedback and Maelstrom. |

- Train a missile in a Nuclear Silo and use a Ghost to designate the target. Interrupting designation cancels the strike. Lift a completed Terran production building to detach its add-on. Land at the same socket to reconnect it.
- Choose **Build Exit** on a completed Nydus Canal and place the other end on creep. Right-click a completed entrance with Zerg ground troops. A Queen can infest an enemy Command Center below half health.
- Select two matching Templars to merge them, or select one and target the other. Train Interceptors on a Carrier and Scarabs on a Reaver. Upgrading capacity increases storage. Right-click a powered Shield Battery with a damaged shielded unit to recharge it.

The command panel shows energy, ammunition and timed effects. Medics heal nearby allies automatically. Tile distances, effect timing, target selection and computer use of abilities are approximations. The colored field markers show affected areas. Older projects that lack research tables need a matching local disc or a fresh import. Re-export older executables to include this runtime.

Select ground units and right-click a friendly Dropship, Shuttle or upgraded Overlord. Overlords require Ventral Sacs. A bunker accepts infantry and gives firing occupants additional range. Select the carrier and press **U** or click **Unload** to drop passengers onto nearby free ground. If space runs out, move the transport and try again. Passengers die with an aircraft. A destroyed bunker releases as many occupants as the surrounding terrain allows.

## PC weapon timing

Choose **PC project → Import animations and sounds…** on an existing PC project. Save and rebuild with **F11**. A new import includes the firing and impact cues, missiles, hit effects and associated sounds. Older animated projects keep their existing tracks and use table-based defaults for missing cues. Maps with only still frames retain the earlier simulation until upgraded.

In **F5** or an exported game, test a Marine against a nearby enemy, then try a Dragoon at range. The rifle uses separate release and damage ticks. The plasma projectile accelerates and tracks the target. A launched projectile can still hit after its shooter dies. Repeated attacks, melee swings and flame bursts can have different release schedules. Weapon sounds are limited to visible, on-screen events. Authored weapons retain their existing damage and custom effects.

The x64 game carries the C++ extension inside the executable. It writes a versioned, digest-checked library into its writable user data directory on first use. No disc or editor is needed on the target computer. Systems that block native libraries in user data can prevent a PC match from starting.

## Open a StarCraft or Brood War PC disc

1. Extract this desktop package. Keep its executable, PCK and backend folder together. On Linux, install Python 3.10 or later. Windows includes Python.
2. If the disc arrived in two pieces, keep both halves together and use 7-Zip to extract the file ending in .7z.001. Repeat for the second disc. Put both unpacked ISO files in one folder. The names can change.
3. Run **lorewars.exe** on Windows or **./lorewars** on Linux. Click **PC ISO**, select either image and choose a campaign (C) or multiplayer (M) map. You can also drop one ISO on the editor. StarCraft 64X offers the same picker under **Open PC ISO**.
4. Use **Save project** for a portable PC map or **Save patch** to keep just your changes. To reopen it, select the same disc and map, then **Load patch**. **Save CHK copy** writes a separate scenario for edits that fit the original format. A standalone CHK needs its source disc for original artwork. **Maps** returns to the current disc list.
5. **F5** tests the selected mission or skirmish. The palette uses thumbnails. The map, F8 preview and battlefield play the original unit animations. **Build N64 ROM** requires an N64 source.

Only the two supported English disc editions and a matching repair of the damaged region of the base disc are recognized. The reader checks the disc signature and bytes before opening its archives read-only. It never launches an installer or writes to a disc. A temporary directory holds the nested archives during a read and is removed at the end of the operation. Original ISO scenarios work offline without a password. The optional First Strike recovery uses the Game Assets password.

Brood War checks its own folder for a verified StarCraft ISO. It uses its own update and expansion resources first, then the base game for shared artwork. With only the expansion available, base-terrain maps open with colored tiles and missing sprites use markers. The map list reports unreadable entries and leaves those entries out. The supplied copies yield 97 StarCraft maps with recovery and 180 Brood War maps.

### First Strike

Choose **SC-C0049** from StarCraft in either program. If that entry is unreadable, the picker labels the StarCraft 64 layout. The original disc stays unchanged. Both programs use StarCraft's PC terrain, sprites, movement, weapons and unit statistics. The PC simulation starts you with 400 minerals and 100 gas. Meet Fenix, secure Antioch and destroy all Zerg buildings. Losing Fenix or your entire force ends the mission. Build a Pylon to power the Gateway. Press **O** to view objectives. The recovered layout uses the matching Aldaris briefing from the PC Protoss tutorial. The five Fenix transmissions use the original mission recordings and PC portraits. LoreWars controls the timing of those events. The original Blizzard AI scripts remain unavailable for this layout.

Keep the verified `Maps.zip` in `Game Assets` beside the programs or beside the ISO or Data ZIP. The download command below includes it. Existing users can run `backend\python\python.exe backend\get_sources.py --maps-only` on Windows or `python3 backend/get_sources.py --maps-only` on Linux. Opening the recovered row from a raw ISO prompts once per selection. Encrypted sets use their existing password. Without this map bank, the other 96 maps remain available. A readable PC entry always wins.

### Source Files

Both encrypted archives are in [Game Assets / Source Files](https://github.com/PKMN2K/lorewars/tree/main/Game%20Assets/Source%20Files). To download both sets from the installed folder, run `backend\python\python.exe backend\get_sources.py` on Windows or `python3 backend/get_sources.py` on Linux. This optional 1.19 GiB download resumes from the last verified part.

Open **PC ISO** in LoreWars or **Open PC ISO** in StarCraft 64X. The picker finds `Game Assets/Source Files` beside the executables or in a source checkout when running from Godot. Select **source-01.zip.001** for StarCraft or **source-02.zip.001** for Brood War. Enter the archive password locally. You can also drag the first part onto either desktop program. Keep all 101 parts of the first set and all 102 parts of the second together for shared artwork. A byte-for-byte joined source-01.zip or source-02.zip works too.

The desktop downloads exclude PC game data. The reader verifies each part against the bundled manifest and checks the extracted image before parsing. A newly compressed ZIP will have different fingerprints. Allow 1.5 GiB of temporary disk space. The temporary images are removed when each read finishes. Lock clears the session password. The original images remain unchanged, including the damaged region on the first disc.

### Smaller option for local storage

Place **StarCraft-Data.zip** and **BroodWar-Data.zip** together, keeping their original names. Leave both ZIPs closed. Choose **PC ISO** and select either Data ZIP, or drag the ZIP onto the editor. Enter the existing LoreWars Game Assets password. **Game Assets** reopens the unlocked map list. **Lock** clears the session. The editor checks each package before reading its contents in memory.

The two Data ZIPs are sufficient for PC map editing. Matching disc and ZIP scenarios share patch IDs. The compact Data ZIPs omit movies. Import the matching ISO or Source Files archive to add them. When no package is unlocked, **Game Assets** still opens the StarCraft 64 archives.

## Play a skirmish

1. Extract the whole package. Keep both executables, their two matching PCK files and the backend together. Linux needs Python 3.10+ for the cartridge reader. Windows includes its own Python runtime.
2. Start **StarCraft64X.exe** on Windows or **./StarCraft64X** on Linux. Choose a race and **Start training match** to play Frontier Basin against the computer. Training uses simple icons and a small roster. It works without a cartridge.
3. For cartridge artwork and unit tables choose **Open Game Assets** or **Choose ROM or ZIP**, then select a map. Try Three Kingdoms for an open-start melee game. The race selector applies to your open slot. A scenario with fixed owners keeps those assignments.
4. To play a saved **.lwpatch**, open its original map first. Return to **Main menu**, then choose **Play patch** or drop the patch on the window. A patch must match the map ID and original bytes. **Open project or CHK** also accepts a saved **.lorewars** project or a raw **.chk**. A bare CHK has no cartridge art, movement flags or full unit database.
5. In **LoreWars**, press **F5** to play the active map, including unsaved edits. Press **F5** again to return to the same draft. **Restart** resets the simulation. The game never writes changes back to the scenario.

| Action | Desktop control |
| --- | --- |
| Select units | Click or drag over up to 18 units. Double-click for one visible type. Shift adds to selection. |
| Store or recall a group | Ctrl + 1 through 4 saves. Press the number alone to recall. |
| Give an order | Right-click ground, an enemy, a resource, an unfinished structure or a damaged mechanical unit. Shift queues waypoints. |
| Cast an ability | Z, X or V uses the first selected unit’s slot. Click a target or press Escape to cancel. [Try Stormwatch](#ability-editor). |
| Control combat | A then click for attack-move, M then click to move without fighting, H to hold, S to stop. |
| Train or build | Select a producer or worker and choose a command. Click a green footprint to place it. Select a finished production structure and right-click to set its rally point. |
| Master Build | B lists available producers and builders. Select an item to use a nearby producer with room or click a site to send a worker. C cancels the selected order or last queued item. |
| Move the camera | Arrow keys, middle-drag or click the minimap. Use the wheel to zoom and Home to return to the start. |
| Control time | Space pauses. The speed button cycles through 1×, 2× and 4×. |

**First build orders.** Workers start mining automatically. Terran players can send an SCV to build a Barracks, then queue Marines. For Protoss, place a Pylon and choose a powered site for a Gateway. For Zerg, morph a Drone into a Spawning Pool on creep, then select a Hatchery or a Larva to produce Zerglings. Build the appropriate gas structure directly on a geyser.

### What this preview simulates

The programs share a fixed-step simulation with terrain-aware ground movement, flight, fog, targeting, armor and shield damage, resource trips, construction, training and a basic computer opponent. The local reader supplies the cartridge's terrain flags, unit and weapon columns and static sprite frames. Neither program executes cartridge code. Skirmishes on open-start maps end when the opposing buildings are destroyed. Scenario skirmishes use elimination where there are opposing forces.

**PC movement.** F5, StarCraft 64X and new exports use the same movement rules automatically. Ground units plan routes on 8-pixel terrain squares using their body dimensions. A narrow opening can admit a Zergling and stop an Ultralisk. Aircraft cross ground obstacles. Walking units follow the distances in their animation tracks. Vehicles and aircraft use the selected edition’s speed, acceleration, turning and stopping data. Movement keeps fractions of a pixel between ticks.

**Crowds and formations.** Multiple PC units can share a 32-pixel tile when their bodies fit. Ground and air use separate collision checks. Click a unit or drag a small box to select it in a crowd. Move, attack-move and patrol orders assign separate positions around the cursor. Units can wait, step aside or take another route. When allied groups meet at a single-file passage, one group can step aside or back out, wait for the other to pass and resume its original orders. Stopping or redirecting units cancels their place in line. Rebuild previously exported games with F11 to pick up these changes.

**PC combat range.** Attacks use the facing edges of each unit’s collision box, including the separate dimensions on each side of a sprite. A building’s combat box can be smaller than its placement footprint. A melee unit may take another step after it enters the neighboring tile. Hold Position keeps the unit still. Siege weapons check their minimum range against the same edges. Splash damage uses the distance from the impact to the nearest point on each body. Mining, repair and boarding keep their existing approach rules.

For older PC maps, the player and exporter can fill missing walking distances from a matching local ISO when the original poses still match. Without that data, walkers keep the older speed estimates. Use **PC project → Import animations and sounds…** in the editor and save to update a project permanently. Rebuild previously exported games with **F11**.

**Campaign limits.** PC missions use the [campaign runtime](#pc-campaign-missions). On maps that start without a controllable force, LoreWars may supply a temporary squad. Its members are excluded from the campaign unit counts and leave when the player receives the scripted force. The [First Strike](#open-a-starcraft-or-brood-war-pc-disc) recovery uses its dedicated mission rules. Some scenarios have no viable economy or opponent. Choose an open-start map for a melee game.

**Accuracy limits.** Crowd traffic and formation spacing are approximate. Congestion can still occur at bends, crowded destinations and passages with no room to step aside. A unit may stop short if its route stays blocked. Buildings retain their placement footprints. Cartridge maps and custom units without PC body dimensions use tile occupancy. Route choices, braking, projectile turning, bounce target choices, line and area hits, construction fields, regeneration, mining rates and computer tactics are approximations. The player supports project-defined research and abilities. The original cartridge upgrade trees, abilities, transports, special units, animated cartridge graphics, multiplayer and in-match saves remain unfinished. Reading all 228 unit definitions does not imply that each special behavior is implemented.

## Open a map

1. Use a current dual-executable package. Keep the executable, `lorewars.pck` and `backend` together. On Windows x64, launch `lorewars.exe`. On Linux x64, install Python 3.10 or later and run `./lorewars`. Use an OpenGL 3.3 capable desktop.
2. Click **Game Assets** and enter the archive password. The first launch downloads about 27 MB from the [pinned project](https://github.com/PKMN2K/lorewars/tree/ae39b607e247764f305a0e3ed9dd844c3c114aa1/Game%20Assets) if the files are missing. Pick a map and click **Open map**. To work offline from the start, place the complete `Game Assets` folder beside the executable. Leave the six ZIPs closed.
3. To work from your cartridge instead, click **ROM** or drop a US `.z64`, `.n64`, `.v64` or single-image ZIP onto the window. The reader verifies the normalized revision before opening the map list.
4. Use the mouse wheel to zoom, the middle mouse button to pan and **Fit** to see the full map. Press **G** for the grid. The **Game Assets** or **Maps** button reopens the list.

| Layer | Controls |
| --- | --- |
| Terrain | Choose a tile from the map palette or right-click to sample it. Drag to paint. You can also enter a tile ID. |
| Units | Select a placement or use Previous and Next. Right-click to move it. Shift-click to place another unit of that type and owner. Delete removes a newly placed unit. Choose a unit type by name and sprite, or edit the numeric fields. |
| Locations | Select a location number and drag an area. Location 64 remains reserved for Anywhere. |
| Fog | Pick a player. Drag to cover tiles or right-click to clear them. |

**Save patch** writes a new `.lwpatch` file containing just the changes and the original map identity. Reopen that map and choose **Load patch**. **Save CHK copy** writes a separate, unencrypted raw scenario. Use a new name for every copy. Ctrl+Z and Ctrl+Y undo and redo edits. The editor leaves the ROM and ZIPs unchanged.

The map view uses the cartridge's static terrain and primary unit frames. Owner rings appear on the Units layer. Some multi-part units need additional overlays. The editor preserves existing triggers, strings and other unsupported data. Desktop playtesting uses the separate F12 rules. The editor cannot rewrite original campaign triggers, remove original unit records or open SCM/SCX archives.

## Retail Units

Open **Tutorial 1** and load [Vanguard.lwpatch](examples/Vanguard.lwpatch) to try the example. The blue infantry unit just southwest of the tank uses slot 20 with 275 HP and 4 armor. It leaves the standard Marine slot alone. Select the new unit in Boot Camp to see the name and health.

1. On a cartridge map choose **Units → Retail Units** or press **F7**. Search by slot ID or name. Select **Unplaced heroes** to find candidates for a variant. The count is the number of current placements. Triggers and production can still use a slot with zero placements.
2. Select a slot. Enter an optional map name of up to 22 printable ASCII characters. Adjust hit points, shields on supported units, armor, build time in ticks, mineral cost and gas cost. **Copy stats from…** copies numbers and keeps the target slot's art, weapons, abilities and production rules. **Restore original** removes that slot's pending changes and existing patch overrides.
3. **Apply changes** commits all edited slots as one undoable step. **Cancel** discards the draft. A change affects every instance of the type on this scenario. To place more units, choose the owner and **Apply & place**. Left-click to place repeatedly. A red tile marks an occupied center. Check terrain and multi-tile footprints yourself. Right-click or press Esc to stop placing.
4. Press **F5** to test. Save a patch to reopen in LoreWars or StarCraft 64X. You can also save a CHK copy. For an offline introduction, try **Try CHK layers** with the smaller reference roster. Bare files without unit settings support placement only.

F7 edits one of the 228 original types. To give a unit its own ID, name and sprite, use [F6 and F8 with Expanded retail](#custom-units-in-expanded-roms).

## Build N64 ROM

**Try the emulator test map.** Open Tutorial 1 from the verified US ROM. Choose **Load patch** and select `Boot-Camp.lwpatch` from the installed folder. The patch paints 15 tiles, replaces a unit with a blue Siege Tank and adds an SCV. Choose **Build N64 ROM** to export a private image.

1. Open **ROM** and select an original US image or a ZIP containing one image. Choose a scenario. For a first test, use **Tutorial 1** (008/008), the Boot Camp mission.
2. Paint in **Terrain**. Under **Units**, choose a unit and right-click to move it. Shift-click an empty tile to add one with fresh placement data. Use **Choose unit type** or edit the owner and pixel coordinates. Avoid obstructing scripted landing sites and spawning units on impassable ground.
3. Choose **Build N64 ROM** above the map. Select a target below. If the scenario came from **Game Assets**, choose the matching original US image when prompted. A project or bare CHK has no cartridge identity.
4. Choose a **new** filename. The extension sets the byte order. Use `.n64` for little-endian words, `.z64` for big-endian or `.v64` for swapped bytes. The builder checks the source and the written file and refuses to overwrite anything. Save the editable patch separately.
5. Open the output in an N64 emulator. Use a separate save directory for edited cartridges because they share the retail header. Keep generated images private. All three outputs contain content from your own cartridge.

| Target | What boots | Limits |
| --- | --- | --- |
| Retail cartridge | The 32 MiB game. Start the edited scenario through the normal menus. | Only the selected map changes. Its recompressed data must fit its existing archive slot. If it exceeds the limit, choose Expanded retail. Existing triggers can still change or remove units. |
| Expanded retail | A 64 MiB copy of the game with the selected map stored at 0x02000000. Open the same mission through its normal menu. | Supports [custom units](#custom-units-in-expanded-roms). Preserves the old compressed map and original trailing zeros. Tested on Boot Camp in Mupen64Plus-Next, unverified on hardware. |
| Homebrew | A 4 MiB native RealityDevKit image that starts directly on the selected map. | Preview of movement, selection, sight, basic combat, mining and limited training. Boot Camp has an initial transport landing. General campaign scripting, complete AI, menus, full animation, audio and saves are missing. |

All three targets support terrain, native placements and Retail Units settings. Native types run from 0 through 227 and owner IDs from 0 through 11. Some types are special markers or subunits. The current export limit is 700 total placement records, including resources and starts. The runtime can have tighter gameplay limits. Save and undo fog and location edits before building. Choose Expanded retail for F6 ground or air units with F8 artwork. Patches with appended units use version 4. Retail Units edits require version 5. Use this build or newer to read them.

**Homebrew controller** — Move the cursor with the stick or D-pad. Pan with the C buttons or at the edges. A selects a friendly unit or issues a move, attack or mine order. B deselects, R cycles through your units, L centers the view, Z stops a unit or trains a basic unit at a supported building and Start pauses or resumes. Use ParaLLEl N64 with Angrylion and cxd4 for the tested setup. The tested Mupen64Plus-Next build ran the edited retail ROM but failed during RealityDevKit startup.

## Custom units in expanded ROMs

For a quick test load **Tutorial 1** from the US cartridge and choose **Load patch → [Scout-Flight.lwpatch](examples/Scout-Flight.lwpatch)**. Build an expanded ROM and start Boot Camp with 8 MiB of emulator RAM. Look for the Marine on the left, Rover in the middle and Kestrel on the right. Select each custom unit to see its name and issue a move order.

1. Open a cartridge map. In **F6 → Units**, create a ground or air unit. Give it a name of 1–16 printable ASCII characters. Choose an active owner (0–7), select **Apply changes** and left-click a free tile to place it. Right-click erases a placement.
2. In **F8**, select the unit, choose **Idle** and **Import PNGs…**. Set the [frame grid and directions](#add-artwork), then choose **Apply artwork**. Every custom definition needs visible Idle art. Ground units also support Move, Attack and Death.
3. **Save patch** keeps the editable F6 IDs and embedded PNGs in a version 6 patch. Click **Build N64 ROM**. The editor selects **Expanded retail** and previews the first four cartridge IDs. Choose a fresh `.n64` filename.
4. Start a new mission. Use a separate save folder. Loading a saved mission and running on physical hardware are unverified.

| Feature | Cartridge behavior |
| --- | --- |
| Identity | Up to 64 new types. The builder sorts the editor IDs and allocates cartridge IDs 256–319 for that build. Reordering rows keeps the mapping. Removing a definition may shift later cartridge IDs. Multiple instances can share a type. The original roster retains its artwork. |
| Rules | Ground units use Marine behavior and air units use Wraith behavior. Stats, weapons, portraits, shadows, AI, upgrades and retail trigger checks follow that profile. F7 changes to the profile apply to those units too. Custom IDs are available for placement only. Production, F6 combat settings, buildings, linked weapons, custom upgrades, abilities, races, resources and new triggers stay on desktop. |
| Art | At 100% the longest side is 16 pixels. Adjust scale and offset to fit a 32 × 32 canvas. Alpha below 128 becomes transparent. Colors use the map palette without player recoloring. Compiled sprites share a 192 KiB budget. Reduce scale, frames or directions if the build exceeds it. |
| Animation | Retail timing applies. Aircraft use the first Idle frame per heading. Ground units use one standing, four attack, eight walk and eight death poses, sampling the assigned clips and falling back to Idle. Westward headings mirror eastward art. |

## Game Assets

The public project contains six AES-256 ZIPs. Catalog holds the encrypted manifest, Maps includes the scenarios and labels, Terrain contains eight tile sets, Units holds data tables and sprite banks, and Media and Extras preserve other resources. All 2,111 BOLT entries are indexed. A separate entry preserves the additional bank after the archive, excluding trailing zero padding. The cartridge header, boot code and program before BOLT are excluded. The data files are separate from the open-source software licenses.

The editor checks the ZIP hashes, requests the password locally and passes it to the reader through an anonymous pipe. Only the encrypted files are cached for offline use. **Lock** closes the map and clears the active asset session. Raw CHK exports and ChkForge working copies remain on disk until you remove them. The public ZIPs expose file sizes and numeric entry IDs. Anyone can download the archives and try passwords offline.

## Trigger Editor

Open **Last-Crossing.lorewars** and press **F12**. Choose **Briefing** to read the two opening objectives. Select **Secure the southern bridge**, then its area condition to see the yellow marker. Choose an attack and select its reinforcement action to inspect the arrival point and attack destination. Press **Apply triggers** and **F5** to test your edits.

**Try the mission.** Hold the Outpost for one minute. Select the blue group, press **A** and click the southern crossing near tile (14, 15). Reaching it brings six Kestrels and unlocks supply drops every ten seconds. Three enemy waves arrive at 8, 24 and 41 seconds. Press **O** to collapse or reopen the objective list. **Restart** resets the mission. StarCraft 64X can open the saved project directly.

### Build a mission

1. Choose a template and click **+ Add trigger**. Give it a name and choose its event. You can disable, copy, delete or reorder whole triggers.
2. Choose **+ Add** under **Conditions** or **Actions**, then choose the operation in **Step settings**. Select a step to edit or move it. **All pass** requires every condition. **Any pass** requires at least one. An empty condition list always passes for time and start events.
3. Use **Set objective** to fill one of four slots. **Complete objective** marks an existing slot done. Setting that slot again replaces the text and resets completion. Use **Show message** for a temporary notice. Completing objectives alone does not end the match.
4. For **Reinforcements**, choose a team, unit type and count. Click the map to place the arrival point. Choose **Attack-move** and right-click the destination, or set the coordinates directly. The scenario grid shows placements. Standalone maps also display terrain.
5. Choose **Skirmish or trigger** to keep normal elimination, or **Triggers only** to control the ending. For a survival mission, put **Lose headquarters** before **Survive for 60s** so a simultaneous loss takes priority. Keep **Victory** or **Defeat** last in its action list.
6. **Apply triggers** records one undoable edit. Use **Save** for a project or **Save patch** for a desktop scenario. **F11** includes mission rules in standalone project exports.

| Event | When it runs |
| --- | --- |
| Map starts | Once before the first simulation tick |
| At elapsed time | Once at the chosen second, if the conditions pass then |
| Every interval | After each full interval, starting after the first one |
| First time conditions pass | Once, including at the start if already true |
| Each time conditions become true | At the first true check and again after a false check |

Conditions can check living units, losses, a circular area, minerals, gas, elapsed time, a research level or one of 32 switches. Switches begin off. Set a switch in a trigger to unlock a later one. Triggers run in list order and can see earlier actions in the same tick. Pause stops timers. Faster speeds advance the simulation clock faster.

Each map allows 32 triggers with up to eight conditions and eight actions each. Waves can add up to 24 mobile units at a time and 512 per match. They bypass training costs and supply limits but occupy space and count toward supply. Units use free tiles within six tiles of the marker. A notice reports a blocked or capped wave.

Desktop triggers are separate from the original campaign scripts. They stay in LoreWars project and patch data. Raw CHK and N64 outputs cannot carry them.

## Campaign Editor

Open **Campaign Editor** on the right or press **Ctrl+F11**. **Open campaign…** loads **Vesper-Signal.lwcampaign**. Pick **Play campaign**, choose **Start mission**, read the briefing and press **Deploy**. Select Scout Mara at (7, 14) and send her to the southern crossing at (14, 15) for a shortcut. If she stays home, defend for 45 seconds to reach The Long Watch. Keep Mara and the Beacon alive. In Signal Hill, escort her to (21, 6).

### Build a campaign

1. Open a PC or standalone map in LoreWars. The first visit copies that map, including pending changes. **New** replaces the campaign draft with the open studio map. Save your work before opening a different campaign or closing LoreWars.
2. Choose **+ Add maps** to include up to 16 PC or standalone projects. Pick unique names. The first map starts the campaign. New maps connect in sequence when the previous victory route has no destination. **Up** and **Down** keep links attached to the same missions. Removing a destination resets affected links to finish or retry.
3. Double-click a map. Enter a briefing of up to 360 characters and dialogue of up to 400 characters. Choose the victory and defeat destinations. To make a shortcut, set an F12 switch during play and select that switch and its alternate destination. An active switch takes precedence on victory. **Apply chapter** updates the draft.
4. Pick up to eight heroes per chapter. Place exactly one of each on Blue. For PC projects, use custom heroes on maps where the human controls owner 0. Reuse that unit ID and name and select it in both chapters. A survivor brings health, shields and energy, capped by the destination stats. A lost hero has no saved stats. Add an F12 defeat condition on hero loss for a mandatory escort. Keep **Carry completed research** checked to transfer matching upgrades and their unlocks. The upgrade ID, name, target ID and effect must match. Research applies before opening triggers.
5. **Save campaign…** stores copies of the maps and chapter rules in a single .lwcampaign file. **Save selected map as…** extracts a chapter for F6, F10 or F12 editing. Open that map in LoreWars, edit it, reopen the Campaign Editor, select its chapter and choose **Update from studio**. Check the links and save again.
6. **Play campaign** tests the full sequence with temporary progress. Use **Editor** to return to the draft. **Export campaign** creates a separate executable with fixed map matchups. Choose a template and output folder as in Export Game. F11 remains available for independent maps.

### Checkpoints and replay

Choose **Return to campaign** after a result to record a checkpoint in the exported game. Defeat retries or follows the chosen fallback with the previous starting state. Leaving early keeps the checkpoint. An unlocked earlier mission can be replayed without changing the active route. **New campaign** asks before clearing progress. Saves are local to the exported game and its content. Progress resumes at mission boundaries. The editor preview never writes a player save.

## Export Game

Press **F11** or choose **Export Game** while editing a PC or standalone project. The export starts with a copy of the current map, including unsaved changes. To try a two-map game, open **Highwater.lorewars** first.

1. Give the game a title. Optionally add your name, a short tagline and a title screen colour.
2. Choose **+ Add maps** and select **Stormwatch.lorewars**, a saved PC map or other projects. Use **Up**, **Down** and **Remove** to arrange the menu. Rename any duplicate maps here. These changes leave the original files and the editor’s undo history alone.
3. Leave **Allow race selection** on to let players choose both sides on maps with custom races. Disable it to lock in each map’s defaults. **Start the first map immediately** launches with defaults and skips the opening menu. Use **Main menu** during play to return to the list.
4. Select Windows or Linux x64. LoreWars finds the installed player automatically for your platform. To build for the other platform, use **Player template…** and select its unmodified **StarCraft64X.exe** or **StarCraft64X** from the corresponding desktop installation.
5. Choose **Output folder…**, check the proposed filename, then choose **Export game**. An existing file stays intact. Choose another folder or game title to publish another build.

The result is one executable. Copy just that file to play on a compatible desktop. If a transfer drops Linux execute permissions, use `chmod +x Highwater` with your filename. Players can select a map, inspect the terrain and starting positions, choose races where available and press **Start match**. [Skirmish controls](#play-a-skirmish) apply. **Credits** contains the engine notices.

Each map keeps its own terrain, placements, objects, artwork, races, spells, research and mission triggers. Use unique names. Ordinary `.lorewars` maps need two Outposts. A PC skirmish needs a player force and an opponent. Use **F12** for scenarios with special starts or victory conditions.

Games support up to 16 maps and 64 MiB of serialized gameplay data. Identical PC artwork and tables are stored once per executable. Individual `.lorewars` maps allow 8 MiB, portable `.lwpc` maps 32 MiB and editable game or campaign projects 65 MiB. Verified movies use a separate allowance of 80 MiB per mission and 608 MiB per game. The [sprite library](#sprite-and-animation-manager) has its own limits. The game project stores menu options and map copies. Choose a local output folder and player template when building.

Open a patch against the correct source in LoreWars before adding that PC map. Bare CHKs and cartridge maps cannot supply the PC artwork and unit tables required for this workflow.

## Custom Race Editor

Open **Highwater.lorewars** and press **F10**. Select a race and inspect **Starting force**, **Roster**, **Technology** and **Team defaults**. Choose **Apply races**, then **F5**. Pick the Blue player and Red computer races. **Start match** uses those choices for the current game. **Restart** replays the same lineup. Starting another match restores the saved defaults. StarCraft 64X shows the same picker when opening this project.

| Race | Try this opening |
| --- | --- |
| Skyguard | Select a worker, build a Flight Deck and research Lance Coils there. Its first level unlocks the Kestrel. Train one and press Z to cast Static Storm. |
| Ironbound | Select a Tinker, build a Foundry and research Tempering. Each level adds 3 damage to Pikemen. The first level also unlocks Wardens at the Foundry. |

### Create a playable race

1. **+ Starter kit** creates an independent Citadel, Tinker, Pikeman, Foundry, Warden and Tempering upgrade. Customize those definitions in **F6** after applying. **+ New from objects** reuses your current definitions instead. **Duplicate** copies a race’s settings while retaining links to shared F6 objects.
2. Give the race a unique name. In **Starting force**, choose a building for headquarters, a ground worker or the standard worker, 1–12 starting workers and initial minerals and gas. Workers harvest, construct, repair and train at headquarters. Custom races start with standard depots and refineries.
3. In **Roster**, check the allowed objects and set troop counts. A race can deploy up to 24 workers and troops together. The editor compares the starting force with available supply. Existing map placements are additional and can put the team over capacity. Set supply capacity in **F6**.
4. **Unlock with** requires the first level of an upgrade before a unit can be trained or a structure built. This also adds the upgrade to **Technology**. Include its lab, target and prerequisites. The same definition can have a different unlock on the other team. F6 production links and building requirements still apply. The Outpost and Command Center producer links point to the chosen headquarters. A placement-only troop can join the starting squad.
5. **Team defaults** sets the saved matchup. Standalone projects use Blue and Red. On scenarios, choose the matching owner ID for each custom start. **Map default** preserves ordinary map behavior. Save the project or patch after applying. Undo and redo cover the whole edit, including starter kit definitions. Removing a race keeps its F6 objects.

**Standalone projects** use each Outpost as a base marker. The chosen headquarters replaces that marker during play. The starting squad deploys at the first headquarters. Manually placed units stay on the map even when their type is outside the production roster. **Q**, **W** and **E** use the first three headquarters production slots. **B** shows available production and research across the team.

**Scenario patches** use a custom headquarters placed for that owner or a start location. A passive owner, a missing start or insufficient room for the starting squad keeps the lineup open and reports the problem. Save a **.lwpatch** and reopen it against its original scenario. These settings apply to desktop play. Raw CHK and cartridge exports cannot store custom races.

The custom computer player builds structures, researches and trains from its own roster. It waits at least 45 seconds before sending an attack group. Standard worker construction and supply rules apply. Custom race definitions belong to the current project or patch. The training lobby also offers Vesper.

### Construction and Vesper

In **F10** choose **+ Vesper** or open **Vesper.lorewars**. Place a 40-mineral Lantern with a Tinker, then build a Foundry in its field and train Wardens. Build a Siphon on gas, send a worker to harvest, then research Refraction at the Foundry to unlock Moths. Losing power pauses training and research. StarCraft 64X also offers Vesper in training with **--training --vesper**.

**Construction** sets builder behavior, power or creep, the supply limit, gas and supply roles, the first CPU attacker and final-level research gates. Choose roles from the roster. **Link roster producers** edits shared F6 records in this draft. **Duplicate** keeps shared definitions. **Copy with F6 objects** creates separate custom definitions, weapons, upgrades, equipped spells and clip assignments. Built-in objects and sheet images stay shared.

Enhanced races without harvesting changes use project schema 8 and patch version 10. Opening an earlier Vesper review file converts its version 4 race data in memory. Save a new copy to keep it.

### Harvesting and custom resources

Open **F10** and select a race, then **Harvesting**. Choose **Map default workers** to edit teams that use the original worker rules, even if the map has no custom races.

- **Per deposit** sets the supply shared by all teams. Minerals default to 1,500 and gas to 5,000. Explicit quantities on imported CHK deposits take priority.
- **Starting stock**, **Units per trip**, **Ticks per trip** and **Auto workers** apply to the selected race or the map default. Set units to zero to disable gathering, or auto workers to zero to require manual orders. The automatic limit applies per deposit.
- Workers collect eight minerals in 80 ticks or eight gas in 37 ticks by default. There are 24 ticks per second at normal speed, plus travel time. Gas needs a finished refinery. **Depleted gas** defaults to two per trip. Set it to zero to make geysers finite.

To add a resource, choose **+ Add resource**, name it, pick a color and set its supply. Choose **Place deposits**, left-click open ground to add deposits and right-click to erase. Select **Keep placements**. A map supports four custom resources and up to 512 custom deposits in total.

Under **Additional costs**, choose a unit, building or research item and set **Cost per order**. This charge is added to its F6 mineral and gas costs. Set it to zero to remove it. Choose **Apply races** and save. Use **F12 → Resource balance** to check a balance or **Grant resource** to award stock. Remove any F12 references before deleting a resource.

Open **Amber-Ford.lorewars** and press **F5** to try it. Banking 20 Amber earns a one-time bonus of 10. A Warden costs three Amber and Refraction costs six, in addition to their normal prices.

Harvesting changes and the new resource triggers use project schema 9 or patch version 11. Save imported map edits as a desktop `.lwpatch`. Custom resources stay in the patch and are also supported in standalone desktop campaigns. They do not change the original CHK or the N64 game.

## Ability Editor

Open **Stormwatch.lorewars** from the installed folder. Press **F5** to play and **Space** to pause while choosing a target. Select a blue Rover near the Outpost. The two red Target Beacons to its right are unarmed. Use **Restart** to reset the skirmish.

| Caster | Key | Try this |
| --- | --- | --- |
| Rover | Z | Click a red beacon to fire Arc Bolt. It deals 24 damage on arrival and slows mobile targets for three seconds. |
| Rover or Flight Deck | X | Click an ally. Mending Field heals nearby allies for 20, grants 3 armor for four seconds and heals another 10 one second later. |
| Rover or Kestrel | V | Overdrive immediately adds 3 movement speed and 8 damage per weapon hit for four seconds. |
| Kestrel | Z | Click between the beacons. Static Storm hits nearby enemies for 15, drains 20 energy and hits again one second later. |

### Make a spell

1. Press **F9** or choose **F6 → Abilities**. Use **+ New from preset** to start with any of the four spells above. On a unit or building, **+ Create and equip** puts a new Arc Bolt in its first free slot.
2. Set the target to Self, Ally, Enemy or Point. Choose ground, air or both for unit targets and area effects. Set the range in tiles, energy cost and cooldown. **Research first** requires the first level of the chosen upgrade. **Shot px/tick** at zero gives instant delivery. Positive speeds use 32 pixels per tile.
3. Sequence up to eight effects with **+ Add effect**, the arrows and **Remove**. The first delay starts at impact. Later delays start at the previous effect. At normal speed, 24 ticks equal one second. Each effect can change health, shields, energy, armor, speed or attack damage. Spell damage spends shields first and ignores armor.
4. Choose Target, Caster, Nearby allies or Nearby enemies for each step. A point has no unit target, so use an area or the caster. A projectile follows a unit to impact. If it dies first, the shot dissipates. Area pulses stay at the impact point. Reapplying a timed step refreshes its duration. Distinct steps stack.
5. Choose **Equip on a unit or building**. In **Units** or **Buildings**, assign up to three different spells, set starting and maximum energy and set regeneration per second. A shared spell can serve many objects. Each caster tracks its own energy and cooldowns.
6. **Artwork** sets optional icons and animations. Choose **Apply changes** and **F5**. The first selected unit casts. The outer ring shows range, and the cursor shows valid targets in green and invalid ones in red. **Esc** or right-click cancels targeting. Rejected casts cost nothing.
7. Return with **F5**, then **Save as** or **Save patch**. Open the result in StarCraft 64X to play the same abilities.

The effect list runs predefined actions. Projects cannot execute arbitrary scripts. Casting is player-controlled. Computer opponents use ordinary weapons. Abilities belong to desktop projects and custom scenario objects. Raw CHK and N64 exports cannot carry them.

## Sprite and Animation Manager

Try **Afterglow.lorewars** from the installed folder. Press **F8**, select **Unit / Kestrel** and choose **Move**. Change the facing, pause and click a frame in the filmstrip. Use the backdrop switch to inspect transparent edges. The square outlines a single map tile. **F5** starts a skirmish after you close the manager. Order a Rover to move, then select the Flight Deck above the Outpost and research Lance Coils.

### Add artwork

1. Select **Sprites F8** above the map, or choose **Artwork** on a definition in **F6**. On a cartridge or CHK scenario, first use F6 to create a custom definition or duplicate a template.
2. Pick the object and animation. Choose an existing sheet or **Import PNGs…**. A single PNG can be a still or a grid. For a numbered sequence, select equal-size PNGs together. The importer sorts filenames naturally, so frame2 comes before frame10. Transparent margins remain intact.
3. For a grid, enter **Columns** and **Rows**. Enter a one-based **First frame**, the number of **Frames / facing**, and 1–24 frames per second. **Use all frames** starts at frame 1 and divides the cells among facings. Leave any padding cells outside the selected range. Set size as a percentage of a tile and offsets in 32-pixel tile coordinates. Positive offsets move right or down.
4. Use one, four or eight directions. Read frames left to right, then down, in consecutive groups per direction. Four groups run east, south, west, north. Eight run E, SE, S, SW, W, NW, N, NE.
5. **Apply artwork** commits all assignments together. When working inside F6, also choose **Apply changes** in the Object Editor. Undo and redo work on the whole edit. **Save** or **Save patch** writes the portable file. The original PNGs can move afterward.

The example's **Kestrel.png** is a 4-column, 24-row sheet of 32-pixel frames. Each animation has 4 frames per facing and 8 directions. Idle starts at 1, Move at 33 and Attack at 65. Try 5, 14 and 16 fps respectively.

| Object | Animation slots | In play |
| --- | --- | --- |
| Unit | Idle, Move, Attack, Death | Movement and firing set facing. Attack plays per shot. Death plays once. |
| Building | Idle, Construct, Active, Attack, Death | Construction follows build progress. Active covers training and research. |
| Weapon | Muzzle, Impact | Both effects follow a shot. Damage timing is unchanged. |
| Upgrade | Icon, Complete | The research button shows the icon. Completion plays at the lab. |
| Ability | Icon, Cast, Projectile, Impact, Buff | The button, caster, moving shot, arrival and temporary modifiers each have a slot. |

Missing activity clips fall back to Idle, then to the built-in drawing. Owner markers remain visible. F5 and StarCraft 64X share the same renderer. The map editor previews idle art.

### Manage sheets

**Replace…** updates every clip using the selected sheet, keeping each grid and frame range. An incompatible replacement leaves the draft intact. **Save PNG…** exports the entire sheet to a new file. To detach a clip select **No artwork** or **Original PC artwork**. Choose **Sheet library** at the bottom of the object menu to inspect or delete unused sheets. Duplicating an object shares the source sheet but gives the copy independent animation settings.

Each sheet can be up to 2048 × 2048 pixels and 1,024 cells. A project can hold 128 sheets, 4,096 clips, 4 MiB of encoded PNG data and 8,388,608 decoded pixels. The custom project or patch inside a PC map still has an 8 MiB budget. Artwork is embedded in plain project data, so share only art you intend to distribute. Artwork works on desktop projects, custom scenario objects and PC unit slots. Raw CHK files omit the library. [Expanded retail](#custom-units-in-expanded-roms) compiles supported unit clips into cartridge sprites.

## Object Editor

Open **Crosswind.lorewars** in LoreWars and press **F6**. In **Weapons**, select **Sky Lance**. Its references include the Flight Deck, Kestrel and Bulwark. Press **Apply changes** and then **F5**. Select the blue Flight Deck marked **F** above the Outpost and research **Lance Coils**. The first level costs 30 minerals and takes four seconds at normal speed. All three types gain three damage per air hit on your team. The Bulwark keeps its original ground attack. Train a Kestrel to see a new unit inherit the upgrade.

### Editing a project

Choose **Object Editor** below the team buttons or use **Units → Object Editor** for a cartridge or CHK map. **F6** opens it directly. Choose a tab, then search by name or ID with **Ctrl+F**. Click **Duplicate** or press **Ctrl+D** for an independent copy of a definition. References to shared weapons and producers are preserved.

| Tab | What you can change |
| --- | --- |
| Units | Ground or air movement, stats, body size, supply, producer, prerequisite, attack and optional air weapon. |
| Buildings | Worker, prerequisite, defenses, supply provided, construction time and attacks. Set a unit's producer to the building to add it to the training menu. |
| Weapons | Targets, damage type, damage, hit count, minimum and maximum range, delay and splash radius. The preview shows damage per volley and per second before armor. |
| Upgrades | Affected object, research building, prerequisites, attribute, increase, maximum level, mineral and gas cost, research time and per-level increases. Preview any level before applying. |
| Abilities | Target, movement layer, range, energy cost, cooldown, projectile speed, research requirement and ordered effects. |

Gold field labels show changes from when the editor opened. **Revert** restores the gameplay fields of an existing record. Edit its clips separately in Artwork. **Remove** protects the Outpost, deployed objects and definitions referenced elsewhere. **Cancel** discards the pending edits. **Apply changes** commits all tabs as a single undoable change. Choose the unit or building and its owner before applying to select its placement brush. Left-click to place, right-click to erase. Use **Select map units** to return to normal scenario selection. Save the project or patch separately.

Map templates are read-only starting points. **Duplicate** copies basic stats into a custom definition. Values are rounded to the supported fields and ranges. Templates do not carry over the original artwork, special behaviors or a complete production tree. Pick the appropriate producer after copying.

### Weapons and research

- Choose **Extract weapon** on an armed unit or building to give its local attack a name and share it. Pick that **Primary** on other objects. **Open weapon** jumps to its definition. **Local attack** restores the object's own values. An **Air override** supplies a separate attack against flyers.
- Range and splash use tiles. Attack delay uses tenths of a second rounded to simulation ticks. Splash affects enemies on the target's movement layer, with full damage to the primary target, half damage inside half the radius and a quarter in the outer ring.
- **Create upgrade** targets the selected unit, building or weapon. A weapon upgrade affects everyone wielding that weapon on the researching team. An upgrade targeting an object affects just that type. **Requires** checks for a completed, powered building. **Finish first** requires every level of another upgrade.
- In a match select the research building or press **B** for Master Build. Research occupies one idle building and each team can run a given upgrade once at a time. **C** on the researching building cancels for a full refund. Destroying the building loses the payment. Completed levels affect existing and future units for that match. Restart clears them.
- Simulation time runs at 24 ticks per second. Faster attacks subtract ticks down to one. Speed caps at 32 pixels per tick, range and sight at 16 tiles, and armor at 255. Attack bonuses apply per hit. The computer opponent does not plan custom research.

### Saving maps

**Standalone sectors** use 32 × 22 tiles. Each team needs an Outpost and starts with a worker. Paint ore for mining and gas for a refinery. Q, W and E train the first three entries in the Outpost menu. Save the map and definitions together as a `.lorewars` project.

**Scenario maps** keep original records and custom placements separate. Select an owner from 0 through 7 matching the intended player's slot. Save a `.lwpatch` and load it against the same original scenario in either program. Raw CHK export and ChkForge launch are unavailable while custom definitions are present. CHK files cannot represent these definitions. A custom building occupies one tile. Occupied or impassable building placements are skipped at match start and reported in the skipped record count. A mobile unit can move to a nearby free tile.

Both applications read earlier project and patch versions. Missions without enhanced race or resource features use project schema 7 or patch version 9. Without missions, custom races use project schema 6 or patch version 8, with optional abilities and artwork. Without races, abilities use project schema 5 or patch version 7. Artwork alone uses schema 4 or patch version 6. Without either feature, saves use version 3, version 4 for appended native units or version 5 for Retail Units edits. Use **Save as** for a separate copy if you need to keep an older file. Projects and patches each have an 8 MiB file budget. The four starter types are editable. The Outpost is required. Delete placements and production or prerequisite links before removing a definition. Use F10 for race references and F12 for trigger references before deleting a linked definition.

## ChkForge

The built-in tools use the [ChkForge](https://github.com/heinermann/ChkForge/tree/03fa0c64a074206859f310fb704d13d7f1a6a04d) dependency MappingCoreLib for the CHK record layout. The built-in editor works with the cartridge resources alone.

For an optional external editing session, choose **Edit in ChkForge** (under **PC project** for PC maps) and select a trusted ChkForge executable. Its desktop app needs its own PC game data. With the stock app, choose **Show copy** and drag the working CHK into ChkForge. Save there and choose **Reload edits** in lorewars. Changes merge only when lorewars can reproduce every returned byte. Open the working file separately to keep edits outside the supported fields.

See [developer instructions](https://github.com/PKMN2K/lorewars/blob/main/rts/DEVELOPMENT.md) for builds, component licenses and the optional direct-open adapter.
