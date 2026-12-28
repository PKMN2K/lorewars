# lorewars 0.1.0

lorewars is a desktop RTS editor built from Godot 4.8. It has a StarCraft 64 scenario editor and a separate sandbox for designing and playing original RTS maps.

## Open a map

1. Extract the entire [desktop release](https://github.com/PKMN2K/lorewars/releases/tag/v0.1.0). Keep the executable, `lorewars.pck` and `backend` together. On Windows x64, launch `lorewars.exe`. On Linux x64, install Python 3.10 or later and run `./lorewars`. Use an OpenGL 3.3 capable desktop.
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

Use **New** for a blank sector or **Sample map** for Twin Reaches. Paint a 32 × 22 map, place an outpost for each team, set the unit names and stats, and save a `.lorewars` project. Press **F5** to start or stop the test. Drag to select, right-click to move or attack, use **F** to select the team, and train units with **Q**, **W** or **E**. Space pauses the match. Playtesting uses the original sandbox rules.

## ChkForge

The built-in tools use the [ChkForge](https://github.com/heinermann/ChkForge/tree/03fa0c64a074206859f310fb704d13d7f1a6a04d) dependency MappingCoreLib for the CHK record layout. The built-in editor works with the cartridge resources alone.

For an optional external editing session, choose **Edit in ChkForge** and select a trusted ChkForge executable. Its desktop app needs its own PC game data. With the stock app, choose **Show copy** and drag the working CHK into ChkForge. Save there and choose **Reload edits** in lorewars. Changes merge only when lorewars can reproduce every returned byte. Open the working file separately to keep edits outside the supported fields.

See [developer instructions](https://github.com/PKMN2K/lorewars/blob/main/rts/DEVELOPMENT.md) for builds, component licenses and the optional direct-open adapter.
