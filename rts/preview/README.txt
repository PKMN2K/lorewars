LoreWars and StarCraft 64X  |  PC game projects

Extract the entire folder to a location you can write to.

Windows x64
Run Install-Windows.cmd. Open LoreWars-PC-Windows-x64 and start lorewars.exe
for the editor or StarCraft64X.exe for campaigns and skirmishes.

Linux x64
Use Python 3.10 or later. Run python3 install.py, then change to
LoreWars-PC-Linux-x64 and start ./lorewars or ./StarCraft64X.

The installer checks the original v0.1.0 runtime from PKMN2K/lorewars,
applies the two new program packs and verifies the completed installation.
It creates a fresh folder and leaves existing installations alone.
To install offline, put the matching original lorewars-Windows-x64.zip or
lorewars-Linux-x64.zip from that GitHub release beside install.py.

Select PC ISO to use your local StarCraft or Brood War discs or matching
encrypted ZIPs. Keep both games together for shared art. No game discs or
passwords are included. Game Assets opens the N64 archives.

Standalone defaults
Put the original ISOs together in Game Assets/Source Files beside the
programs. StarCraft 64X opens the local picker at Boot Camp for StarCraft
or Escape from Aiur for Brood War. Use Open PC ISO to switch games. Locked
archives still require the password. A direct file launch or --training
takes priority. With no local sources the training lobby remains available.
F11 keeps your first map and race choices. Include Boot Camp and Wasteland
for Skip tutorial. A victory can select the next included mission even if
you rename it. Custom campaign routes and checkpoints take precedence.

Adding units to an expanded N64 ROM
Open your US image and select Tutorial 1. Load Scout-Flight.lwpatch to try
two new unit IDs. Edit ground or air units in F6 and assign Idle PNGs in F8.
Choose Build N64 ROM, Expanded retail and a new .n64 filename. Start Boot
Camp with 8 MiB of RAM. Gameplay uses Marine and Wraith rules. See README.md
in the installed folder for sprite limits and supported settings.

Creating a standalone Windows game
Choose PC ISO, open your source and select New PC map. Save project keeps
an editable .lwpc map with its assets. Use F6 for objects, F8 for PNG
animations, F10 for races, F12 for triggers and F5 for a playtest.
F8 also previews the original PC animations. Turn a unit, pause and step
through its movement or attack. The player and exporter can complete older
PC projects using matching local ISOs in Game Assets/Source Files. To save
the upgrade in the project or to use an encrypted source, open each map,
choose PC project > Import animations and sounds and save it.
The PC combat update adds firing and hit timing, missile graphics and
weapon sounds. The game writes its bundled C++ library to the user data
folder on first use. Briefings and in-game transmissions play
the original animated PC portraits with their voices and subtitles.
Open an ISO or Source Files archive to include the original PC music
and movies. Keep both sources together so the four damaged StarCraft
Zerg tracks can use the corresponding Brood War recordings.
Ctrl+M toggles music in menus, briefings and matches. Ctrl+J plays or
skips Radio Free Zerg when available in Brood War menus and matches.
Use PC project > Preview cinematic or F5 to test your mission.
Save the .lwpc project after import to keep its music, movies and portraits.
During a movie, Space pauses, R replays and Esc skips the sequence.
Data ZIPs and patches omit music and movie files.
Press Space to pause, Right Arrow for the next line, R to replay and
Enter to start the mission. Press O during play to see objectives.
Campaign maps can now run their triggers, unit orders and enemy town
scripts. Refresh older projects with the import step above for mission
portraits, audio, AI and research data. Select labs for research. Select troops and right-click a
friendly transport or bunker to board. Select the carrier and press U to
unload. PC abilities run by default in both programs and new exports.
Select a caster to see its researched commands. Click a target or press
Esc to cancel. Medics heal automatically. Use the production buttons on
Carriers, Reavers and Nuclear Silos to build ammunition. Re-export older
games to pick up the new runtime.

Both programs and new exports use PC movement timing and 8-pixel ground
paths by default. Original walking distances travel with new PC imports.
On older maps, use PC project, Import animations and sounds, then save.
Weapons check range against the moving edges of units and buildings.
Melee units can close the last few pixels within their tile. Hold Position
keeps them still. Rebuild older standalone games to include these rules.
Several units can share a tile when their bodies fit. Click or drag to
select units in a crowd. Ground and air groups form up separately. Move,
attack-move and patrol orders keep individual destinations. At single-file
passages, allies can back out, wait beside the exit and take turns crossing.
They resume their original orders when the way clears. A crowded exit or
a passage with no room to step aside can still block movement.
Braking, ability timing and computer tactics can differ. Some scripted
events and endings remain incomplete.

Press F11 to save an editable .lwgame project or export one executable.
The resulting game runs without StarCraft, Brood War or LoreWars installed.
Project and game files contain readable artwork. Keep private assets local.

Optional Source Files download (1.19 GiB)
From the installed folder containing the executables, run the matching command.
Windows    backend\python\python.exe backend\get_sources.py
Linux      python3 backend/get_sources.py

This verifies and saves both encrypted sets in Game Assets/Source Files
and the First Strike map bank in Game Assets/Maps.zip. If you already
have the PC archives, add --maps-only to the matching command above.
Choose SC-C0049 to open First Strike. For the damaged disc, both programs
use the StarCraft 64 layout with PC graphics and desktop mission rules.
The PC tutorial supplies the matching Aldaris briefing. Fenix uses the
original mission recordings.
Choose PC ISO in the editor or Open PC ISO in the player. Select
source-01.zip.001 for StarCraft or source-02.zip.001 for Brood War.
Enter the password locally. Allow 1.5 GiB of temporary space.

Try Amber-Ford.lorewars and press F10 to edit resources. Open Campaign
Editor with Ctrl+F11 and choose Vesper-Signal.lwcampaign to try the sample
campaign. Read README.md inside the installed folder for all controls.
