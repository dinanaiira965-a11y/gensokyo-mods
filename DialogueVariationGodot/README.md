# DialogueVariationGodot Mod

Standalone **Godot-only** static dialogue variation mod for `ふしだら幻想郷ルームシェア` (base `1.07.7`, first step in our split patch chain: `1.07.7 → 1.07.8`, chained after the creator patches `1.07 → 1.07.7`).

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

Each heroine CSV currently has `378` data rows (including the `kiss` reactions moved from `DevParts`'s removed `Tease Lips` command across `default`, `lover`, and `lover_high`). Because embedded newlines are forbidden inside CSV cells, write `\n` for multi-beat lines—`csv_source.gd` unescapes `\n` into real newlines at build time.

## Build Commands

Run with Godot 4.7.2 (`Godot_v4.7.2-stable_linux.x86_64` on Linux, or `Godot_v4.7.2-stable_win64_console.exe` on Windows):

```bash
# Full build (all 4 heroines -> canonical per-heroine PCKs + combined patch-chain PCK)
godot --headless --path /path/to/recovered-project \
  --script Mods/DialogueVariationGodot/tools/build.gd \
  -- --base /path/to/recovered-project --src src --out dist --patch-base 1.07.7

# Marisa prototype only
godot --headless --path /path/to/recovered-project \
  --script Mods/DialogueVariationGodot/tools/build.gd \
  -- --base /path/to/recovered-project --src src --out dist --character marisa --patch-base 1.07.7

# Validation only (no PCK output)
godot --headless --path /path/to/recovered-project \
  --script Mods/DialogueVariationGodot/tools/build.gd \
  -- --base /path/to/recovered-project --src src --out dist --patch-base 1.07.7 --validate-only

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

1. Ensure **Erosoft Expanded Edition** patches through `1.07.7` are installed next to the game executable (`1.07 → 1.07.2 → 1.07.3 → 1.07.4 → 1.07.5 → 1.07.6 → 1.07.7`).
2. Remove any older `ふしだら幻想郷_patch_<base>-<base>.1.pck` bundle from the game directory.
3. Copy `dist/ふしだら幻想郷_patch_1.07.7-1.07.8.pck` next to the game executable. To continue the full split chain, also add `DevParts` (`1.07.8-1.07.9`) and optionally `LlmDialogue` (`1.07.9-1.07.10`).
4. Launch the game normally.

Optional auto-renamer (`install_rename.gd`):

```bash
godot --headless --path /path/to/recovered-project \
  --script Mods/DialogueVariationGodot/tools/install_rename.gd \
  -- --bundle Mods/DialogueVariationGodot/dist/ふしだら幻想郷_patch_1.07.7-1.07.8.pck \
  --game-dir /path/to/game --exe-version 1.05
```

## Versioning, Updates, and Uninstalling

- **Micro-version display:** The game displays `1.07.8` while this first split step is active (`1.07.9` / `1.07.10` as later split pcks load).
- **Fail-safe updates:** A future official patch with a higher version (such as `1.08`) wins automatically and skips these mod pcks; a creator patch at `1.07.8` or later also takes precedence over our chained pcks. Rebuild the chain against the updated base data.
- **Uninstall:** Delete the `ふしだら幻想郷_patch_*.pck` mod files from the game directory. Original executable, official patch `.pck`, and save data are untouched.
- **Canonical per-heroine PCKs:** `heroine_states_<id>.pck` files are reserved for a future generic overlay loader (last mounted PCK wins if two mods override the same character file).
