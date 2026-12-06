# DialogueVariation Mod

Standalone static dialogue variation mod for `ふしだら幻想郷ルームシェア` (`1.07.5`).

## Overview

- **Authoring format:** Per-character CSV files in `src/characters/` (`Marisa.csv`, `Reimu.csv`, `Sakuya.csv`, `Sanae.csv`), one row per dialogue line with `ja`, `en`, `ko`, and `zh_CN` columns.
- **Runtime behavior:** Build-time validated and merged into complete character JSON and translation JSON inside static Godot `.pck` overlays. **CSV files are build-time source only and are never read at runtime.**
- **Standalone boundary:** Requires no base GDScript changes, no modified game executable or official patch `.pck`, and no external/LLM dependencies.

## Build Commands

Run from `Mods/DialogueVariation/`:

```bash
# Full build (all 4 heroines -> canonical per-heroine PCKs + combined v1 patch-chain PCK)
python3 tools/build.py --base ../.. --src src --out dist --patch-base 1.07.5

# Marisa prototype only
python3 tools/build.py --base ../.. --src src --out dist --character marisa --patch-base 1.07.5

# Validation only (no PCK output)
python3 tools/build.py --base ../.. --src src --out dist --validate-only

# Canonical per-heroine PCKs only
python3 tools/build.py --base ../.. --src src --out dist --no-patch-chain
```

Run tests:

```bash
python3 -m unittest discover -s tests -v
```

## Installation (V1 via Existing `PatchLoader`)

1. Ensure the official patch chain reaches the supported base version (e.g., `1.07.5`).
2. Remove any older `ふしだら幻想郷_patch_<base>-<base>.1.pck` dialogue-variation bundle from the game directory.
3. Copy `dist/ふしだら幻想郷_patch_1.07.5-1.07.5.1.pck` next to the game executable.
4. Launch the game normally.

Optional auto-renamer (detects the current official patch chain target without modifying the exe or official `.pck` files):

```bash
python3 tools/install_rename.py --bundle dist/ふしだら幻想郷_patch_1.07.5-1.07.5.1.pck --game-dir /path/to/game --exe-version 1.05
```

## Versioning, Updates, and Uninstalling

- **Micro-version display:** While the v1 bundle is active, the game reports version `1.07.5.1` (cosmetic side effect of `PatchLoader`).
- **Fail-safe official updates:** If a future official patch is released (e.g., `1.07.5-1.07.6`), `PatchLoader` selects the higher official `to` version automatically and skips the old `1.07.5-1.07.5.1` mod bundle, so the game starts unmodded instead of blocking the update. Rebuild the mod against the new base data and install the new `<new-base>-<new-base>.1` bundle (removing the old bundle first).
- **Clean uninstall:** Delete `ふしだら幻想郷_patch_1.07.5-1.07.5.1.pck` from the game directory. The original executable, official patch `.pck`, and save data remain untouched.

## Canonical Per-Heroine PCKs (Future Generic Loader)

The build also emits `dist/heroine_states_<id>.pck` (`marisa`, `reimu`, `sakuya`, `sanae`) for a future generic overlay loader. Under a generic loader, if two mounted `.pck` archives override the same character JSON file, the last-mounted `.pck` replaces the earlier one.
