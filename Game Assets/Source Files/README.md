# Source Files

This folder contains two password-protected ISO images split into 203 ZIP parts. Keep the numbered files together and leave them closed. LoreWars and StarCraft 64X read the parts in order.

| Game | File to open | Last part | Readable scenarios |
| --- | --- | --- | ---: |
| StarCraft | `source-01.zip.001` | `.101` | 97 with Maps.zip |
| Brood War | `source-02.zip.001` | `.102` | 180 |

## Open a map

1. Use [the desktop installer](https://raw.githubusercontent.com/PKMN2K/lorewars/main/rts/preview/LoreWars-PC.zip). If you have this checkout, keep `Game Assets/Maps.zip` beside the `Source Files` folder. You can browse here directly.
2. Choose **PC ISO** in LoreWars or **Open PC ISO** in StarCraft 64X. Select the first part for the game you want.
3. Enter the archive password locally and select a scenario. **Lock** clears the session.

Brood War uses the StarCraft set for shared artwork.

## First Strike

Open **SC-C0049** in the StarCraft map list. The original PC entry takes priority. When it is unreadable, both programs use the StarCraft 64 layout in [Maps.zip](../Maps.zip) with the PC game's terrain, sprites, movement and combat tables. The encrypted disc parts stay unchanged. The list labels the fallback. Without Maps.zip, the other 96 StarCraft scenarios still work.

The full download below includes Maps.zip. If you already have the PC archives, install the updated programs and run just the command for your platform from the new installation folder. You can keep the archives where they are.

| Platform | Add the 3.7 MiB map bank only |
| --- | --- |
| Windows | `backend\python\python.exe backend\get_sources.py --maps-only` |
| Linux | `python3 backend/get_sources.py --maps-only` |

## Download both sets together

If you have only the desktop installer, run the command for your system from the installed folder containing LoreWars.

| Platform | Command |
| --- | --- |
| Windows | `backend\python\python.exe backend\get_sources.py` |
| Linux | `python3 backend/get_sources.py` |

Allow 1.19 GiB for the download and 1.5 GiB of temporary space to open maps. The optional download checks each part against the [SHA-256 manifest](../../rts/backend/pcsource.json). Run the same command after an interruption to skip verified files. If a different file already has the same name, move it aside before resuming.

The password stays local. The desktop installer includes the reader and manifest only. The encrypted game data is separate from the engine and editor licenses.
