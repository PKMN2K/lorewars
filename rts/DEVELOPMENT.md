# Developing lorewars

This repository starts from [Godot 4.8 stable](https://github.com/godotengine/godot/tree/6b1d9928daae3867beddb1110a99468b4b09cf34). The upstream workflows are parked in `.github/upstream-workflows`. The native `RTSScenario` class in [modules/lorewars](../modules/lorewars) validates and reads CHK dimensions, terrain and placements. It also supplies deterministic grid routing. The [studio](studio) includes a GDScript fallback for stock Godot.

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

- `backend/cartridge.py` accepts a verified ROM, a single-ROM ZIP or the encrypted project. A catalog lists 96 maps. A map request returns a CHK and two in-memory PNG sheets.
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
python3 -B rts/tests/run_native.py /path/to/lorewars
```

To compare the entire asset project against a local ROM, use `python3 -B rts/tests/verify_assets.py /path/to/input.zip "Game Assets"`. To exercise the packaged reader and UI together, add `--assets "Game Assets" --rom /path/to/input.zip` to the native test. Both prompt locally. Never pass the password as a command argument.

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

The packager uses an explicit file list and verifies dependencies against SHA-256 hashes. It requires a new output folder. The launch builds use the compatibility renderer, the fallback text server and the desktop template. The source project can also run inside the full Godot editor.

## Licenses

Godot and the lorewars native module and Godot scripts use the [MIT license](../LICENSE.txt). See [Godot notices](../COPYRIGHT.txt) and the [MappingCoreLib license](chkforge/MappingCoreLib-LICENSE.txt). The separate Python reader, archive builder and BOLT audit use [GPL-3.0-or-later](backend/COPYING). The other pinned recomp tools retain their [original license](backend/recomp/LICENSE). Desktop builds include the license files for pyzipper, PyCryptodome and the Windows embedded Python distribution where used. The external Qt application is separate. Game content retains its own rights.
