# LoreWars 64 homebrew

This single-map player targets the N64 directly. The checked-in template contains only a compiled player and a SHA-256 trailer. No commercial boot code, sprites, maps or game executable go into it. The local builder fills a private data bank using the same edited CHK as the retail target. The resulting image runs by itself.

## Rebuild the template

The tested SDK is [n64brew/realitydevkit at 9f39522](https://github.com/n64brew/realitydevkit/tree/9f395229289d958aa879eb2206f86d0891c6b18e) with mips64-elf GCC 16.2.0. Use the SDK build instructions for your platform and install the library and tools. Set N64_INST to that installation. The SDK license is included in [the backend](../backend/RealityDevKit-LICENSE.md).

```sh
export PATH="$N64_INST/bin:$PATH"
make -C rts/homebrew clean
make -C rts/homebrew
cp rts/homebrew/runtime.rdk rts/backend/runtime.rdk
```

Use **Build N64 ROM → Homebrew** in LoreWars. The intermediate player is missing a map until the local builder runs. A fresh desktop package includes the template, so an end user needs no cross compiler.

## What is shared with the cartridge

- The compiler in [homebrew.py](../backend/homebrew.py) reads dimensions, starting slots, placements and resource amounts. The simulation uses the original 32-pixel coordinate system. The renderer uses 16-pixel tiles and a 320 × 240 framebuffer.
- Tile images come from the local CV5, VX4 and VR4 tables. The selected terrain palette supplies RGBA16 colors. VF4 determines walkability. MASK supplies the initial exploration state. The compiler resolves the primary sprite for each unit type and includes directional frames for nine common unit and turret types.
- Stats come from the cartridge unit, weapon and motion columns with supported UNIx or UNIS overrides. Common speed overrides follow the desktop rules. The C simulation advances at 24 ticks per second, with simple steering and direct damage. Controlled units can move, attack and mine. Basic production covers workers and some infantry. A start without a preplaced force can receive a base and workers.
- The Tutorial 1 opening uses transport and landing coordinates from TRIG and MRGN. The player implements that sequence only. The rest of the campaign trigger interpreter, exact timing, advisor prompts, original interface, animation scripts, audio, construction, full production and AI are outstanding. The controller mapping is a preview. No retail gameplay parity claim is implied.

The bank starts at ROM offset 0x101000. The 80-byte big-endian LW01 header precedes a 512-byte palette, 228 type records, 12-byte placements, a tile grid, deduplicated tile images and sprite frames. Both sides validate bounds. The data budget is 2 MiB. The output is padded to 4 MiB. Native runtime sources use the MIT license. The Python compiler retains the backend license.

## Emulator checks

| Image | Tested core and result |
| --- | --- |
| Original and edited US cartridge | Mupen64Plus-Next 3.0, revision 8623e49, Angrylion with cxd4. Boot Camp reached its landing and the Marine selection prompt. The edited image showed the painted area, reassigned tank and added SCV. |
| Boot Camp homebrew | ParaLLEl N64 1.0, revision b3ab09e, Angrylion with cxd4. Checked opening transport, landing, cursor control, unit selection, tank movement and pause/resume. |
| Three Kingdoms homebrew | Same ParaLLEl configuration. Checked the starting base, four workers and selection cycling. |

The tested Mupen64Plus-Next dynamic recompiler stopped in the SDK boot path on both this player and the SDK controller example. Use ParaLLEl N64 for this preview. Physical hardware and complete missions have not been tested.

To reproduce the comparison, run the [editor integration check](../DEVELOPMENT.md#n64-export-and-validation). Open the retail output in a new save directory and start Boot Camp. The painted block covers zero-based tile columns 50–54 and rows 52–54. The blue Siege Tank is at (1888, 1856) and the additional SCV at (1968, 1936). Open the homebrew output directly, press R to select the tank, move the cursor to open ground and press A. Keep captures and both ROMs outside the repository.
