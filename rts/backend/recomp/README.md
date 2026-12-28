# StarCraft64-recomp source

These four Python files are unmodified copies from [PKMN2K/StarCraft64-recomp at 596b238](https://github.com/PKMN2K/StarCraft64-recomp/tree/596b2384163055b750d07887add2d05fac00c662). Its upstream is [n0madic/StarCraft64-recomp](https://github.com/n0madic/StarCraft64-recomp). The files are included so a source ZIP works offline.

The original MIT license is included here. The bounded BOLT decoder in `tools/research/bolt_audit.py` carries its own GPL-3.0-or-later notice and credits [Heinermann's BOLTextract](https://github.com/heinermann/BOLTextract). The separate Python bridge is GPL-3.0-or-later. See [COPYING](../COPYING). Verify the source files from the repository root with `sha256sum -c rts/backend/recomp/SHA256SUMS`.

The bridge calls the original ROM loader, bounded archive audit, leaf decoder and CHK metadata reader. No game image, assets, generated game code or saves are included.
