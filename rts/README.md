# LoreWars and StarCraft 64X

LoreWars is a desktop RTS editor built from Godot 4.8. The editor and the StarCraft 64X player share a skirmish simulation. This preview supports Windows and Linux x64.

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
| Control combat | A then click for attack-move, M then click to move without fighting, H to hold, S to stop. |
| Train or build | Select a producer or worker and choose a command. Click a green footprint to place it. Select a finished production structure and right-click to set its rally point. |
| Master Build | B lists available producers and builders. Select an item to use a nearby producer with room or click a site to send a worker. C cancels the selected order or last queued item. |
| Move the camera | Arrow keys, middle-drag or click the minimap. Use the wheel to zoom and Home to return to the start. |
| Control time | Space pauses. The speed button cycles through 1×, 2× and 4×. |

**First build orders.** Workers start mining automatically. Terran players can send an SCV to build a Barracks, then queue Marines. For Protoss, place a Pylon and choose a powered site for a Gateway. For Zerg, morph a Drone into a Spawning Pool on creep, then select a Hatchery or a Larva to produce Zerglings. Build the appropriate gas structure directly on a geyser.

### What this preview simulates

The programs share a fixed-step simulation with terrain-aware ground movement, flight, fog, targeting, armor and shield damage, resource trips, construction, training and a basic computer opponent. The local reader supplies the cartridge's terrain flags, unit and weapon columns and static sprite frames. Neither program executes cartridge code. Skirmishes on open-start maps end when the opposing buildings are destroyed. Scenario skirmishes use elimination where there are opposing forces.

**Campaign limits.** The runtime reads placed units, owner slots and map overrides. It does not run original mission scripts, narrative events, victory triggers or scripted reinforcements. A scenario with an empty scripted human start may receive a labeled stand-in squad for skirmish testing. Some layouts have no normal opponent or viable economy. Use an open-start map for a complete melee match.

**Accuracy limits.** Tile-level movement, instant weapon hits, construction fields, regeneration, mining rates and computer tactics are approximations. The full ability, upgrade, transport and special-unit systems, animated cartridge graphics, multiplayer and in-match saves remain unfinished. Reading all 228 unit definitions does not imply that each special behavior is implemented.

## Open a map

1. Use a current dual-executable package. Keep the executable, `lorewars.pck` and `backend` together. On Windows x64, launch `lorewars.exe`. On Linux x64, install Python 3.10 or later and run `./lorewars`. Use an OpenGL 3.3 capable desktop.
2. Click **Game Assets** and enter the archive password. The first launch downloads about 27 MB from the [pinned project](https://github.com/PKMN2K/lorewars/tree/ae39b607e247764f305a0e3ed9dd844c3c114aa1/Game%20Assets) if the files are missing. Pick a map and click **Open map**. To work offline from the start, place the complete `Game Assets` folder beside the executable. Leave the six ZIPs closed.
3. To work from your cartridge instead, click **ROM** or drop a US `.z64`, `.n64`, `.v64` or single-image ZIP onto the window. The reader verifies the normalized revision before opening the map list.
4. Use the mouse wheel to zoom, the middle mouse button to pan and **Fit** to see the full map. Press **G** for the grid. The **Game Assets** or **Maps** button reopens the list.

| Layer | Controls |
| --- | --- |
| Terrain | Choose a tile from the map palette or right-click to sample it. Drag to paint. You can also enter a tile ID. |
| Units | Select a placement or use Previous and Next. Right-click to move it. Choose a unit type by name and sprite, or edit the numeric fields. |
| Locations | Select a location number and drag an area. Location 64 remains reserved for Anywhere. |
| Fog | Pick a player. Drag to cover tiles or right-click to clear them. |

**Save patch** writes a new `.lwpatch` file containing just the changes and the original map identity. Reopen that map and choose **Load patch**. **Save CHK copy** writes a separate, unencrypted raw scenario. Use a new name for every copy. Ctrl+Z and Ctrl+Y undo and redo edits. The editor leaves the ROM and ZIPs unchanged.

The map view uses the cartridge's static terrain and primary unit frames. Owner rings appear on the Units layer. Some multi-part units need additional overlays. The editor preserves existing triggers, strings and other unsupported data. It does not run the cartridge campaign, author triggers, add or remove CHK records, open SCM/SCX archives or rebuild a ROM.

## Game Assets

The public project contains six AES-256 ZIPs. Catalog holds the encrypted manifest, Maps includes the scenarios and labels, Terrain contains eight tile sets, Units holds data tables and sprite banks, and Media and Extras preserve other resources. All 2,111 BOLT entries are indexed. A separate entry preserves the additional bank after the archive, excluding trailing zero padding. The cartridge header, boot code and program before BOLT are excluded. The data files are separate from the open-source software licenses.

The editor checks the ZIP hashes, requests the password locally and passes it to the reader through an anonymous pipe. Only the encrypted files are cached for offline use. **Lock** closes the map and clears the active asset session. Raw CHK exports and ChkForge working copies remain on disk until you remove them. The public ZIPs expose file sizes and numeric entry IDs. Anyone can download the archives and try passwords offline.

## Original RTS sandbox

Use **New** for a blank sector or **Sample map** for Twin Reaches. Paint a 32 × 22 map, place an outpost for each team, set the unit names and stats, and save a `.lorewars` project. Press **F5** to start or stop the test. Drag to select, right-click to move or attack, use **F** to select the team, and train units with **Q**, **W** or **E**. Space pauses the match. Each outpost team also starts with a worker. Workers carry finite ore back to an outpost. The four editable types retain the existing file format and use the shared simulation.

## ChkForge

The built-in tools use the [ChkForge](https://github.com/heinermann/ChkForge/tree/03fa0c64a074206859f310fb704d13d7f1a6a04d) dependency MappingCoreLib for the CHK record layout. The built-in editor works with the cartridge resources alone.

For an optional external editing session, choose **Edit in ChkForge** and select a trusted ChkForge executable. Its desktop app needs its own PC game data. With the stock app, choose **Show copy** and drag the working CHK into ChkForge. Save there and choose **Reload edits** in lorewars. Changes merge only when lorewars can reproduce every returned byte. Open the working file separately to keep edits outside the supported fields.

See [developer instructions](https://github.com/PKMN2K/lorewars/blob/main/rts/DEVELOPMENT.md) for builds, component licenses and the optional direct-open adapter.
