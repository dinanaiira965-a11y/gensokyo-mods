# DialogueVariationGodot Mod

Standalone **Godot-only** static dialogue variation mod for `ふしだら幻想郷ルームシェア` (`1.07.5`).

All validation, CSV parsing, JSON merging, PCK packing (using Godot's built-in `PCKPacker`), and tests run strictly inside Godot (`--headless --script ...`) with zero Python or external runtime dependencies.

## Dialogue Layers

The mod organizes each character CSV by the layer of dialogue it varies:

| `layer` | Meaning | Examples |
|---|---|---|
| `speech` | Heroine speaks normally | `talk`, `g_talk`, `gather_chat`, `praise` |
| `reaction` | Heroine reacts to an event or action | `kiss`, `act_breast`, `orgasm`, `sex_rating` |
| `initiative` | Heroine starts the action | `she_talks`, `she_kisses`, `she_invites` |
| `thought` | Internal monologue | `thoughts`, `thoughts_body` |
| `event` | Scene/system/narration line | `scene_start`, `wake_ok`, `confess_failed` |

`layer` is optional authoring metadata. It defaults to `auto`, does not affect runtime dialogue selection, and is not part of the grouping fingerprint. The build records per-character layer counts in `dialogue_variation/manifest.json`.

“Heroine acts” is not a separate dialogue type: the behavior layer decides what the heroine does, then requests a dialogue key such as `she_touches` or `she_kisses`.

## Build Commands

Run with Godot 4.7.2 (`Godot_v4.7.2-stable_linux.x86_64` on Linux, or `Godot_v4.7.2-stable_win64_console.exe` on Windows):

```bash
# Full build (all 4 heroines -> canonical per-heroine PCKs + combined v1 patch-chain PCK)
godot --headless --path /path/to/recovered-project \
  --script Mods/DialogueVariationGodot/tools/build.gd \
  -- --base /path/to/recovered-project --src src --out dist --patch-base 1.07.5

# Marisa prototype only
godot --headless --path /path/to/recovered-project \
  --script Mods/DialogueVariationGodot/tools/build.gd \
  -- --base /path/to/recovered-project --src src --out dist --character marisa --patch-base 1.07.5

# Validation only (no PCK output)
godot --headless --path /path/to/recovered-project \
  --script Mods/DialogueVariationGodot/tools/build.gd \
  -- --base /path/to/recovered-project --src src --out dist --validate-only

# Canonical per-heroine PCKs only
godot --headless --path /path/to/recovered-project \
  --script Mods/DialogueVariationGodot/tools/build.gd \
  -- --base /path/to/recovered-project --src src --out dist --no-patch-chain
```

Run tests:

```bash
godot --headless --path /path/to/recovered-project \
  --script Mods/DialogueVariationGodot/tests/run_all.gd
```

## Installation (V1 via Existing `PatchLoader`)

1. Ensure the official patch chain reaches `1.07.5` next to the game executable.
2. Remove any older `ふしだら幻想郷_patch_<base>-<base>.1.pck` bundle from the game directory.
3. Copy `dist/ふしだら幻想郷_patch_1.07.5-1.07.5.1.pck` next to the game executable.
4. Launch the game normally.

Optional auto-renamer (`install_rename.gd`):

```bash
godot --headless --path /path/to/recovered-project \
  --script Mods/DialogueVariationGodot/tools/install_rename.gd \
  -- --bundle Mods/DialogueVariationGodot/dist/ふしだら幻想郷_patch_1.07.5-1.07.5.1.pck \
  --game-dir /path/to/game --exe-version 1.05
```

## Versioning, Updates, and Uninstalling

- **Micro-version display:** The game displays `1.07.5.1` while the v1 bundle is active.
- **Fail-safe updates:** A future official patch (such as `1.07.5-1.07.6`) wins automatically and skips the old `.1` mod bundle. Rebuild against the updated base data and replace the old bundle.
- **Uninstall:** Delete `ふしだら幻想郷_patch_1.07.5-1.07.5.1.pck` from the game directory. Original executable, official patch `.pck`, and save data are untouched.
- **Canonical per-heroine PCKs:** `heroine_states_<id>.pck` files are reserved for a future generic overlay loader (last mounted PCK wins if two mods override the same character file).
