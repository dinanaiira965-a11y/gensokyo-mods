# GensokyoMod Split Mods (`DialogueVariationGodot` + `DevParts`)

> [!CAUTION]
> **Do It At Your Own Risk:** These unofficial mods are provided "as is" without any warranty. Back up your saves before installing, and **read each mod's individual `README.md`** (especially [LlmDialogue/README.md](LlmDialogue/README.md)) before using it—the author is not responsible for any game issues, save corruption, API costs, or unexpected behavior.

> [!IMPORTANT]
> **Requires Erosoft Expanded Edition:** This mod suite **requires** the creator mod patches from **Erosoft Expanded Edition** through **v1.07.7** (`1.07 → 1.07.2 → 1.07.3 → 1.07.4 → 1.07.5 → 1.07.6 → 1.07.7`) to be installed first. It will **not** work on a plain unmodded v1.07 installation.

A collection of non-destructive, CSV-driven mods for **ふしだら幻想郷 (v1.07.7 base)**, packaged as chain-installable `.pck` archives via `PatchLoader`.

---

## What the Mods Do

### 1. `DialogueVariationGodot` (`1.07.7 → 1.07.8`)
- Expands character-specific dialogue variations for **Marisa**, **Reimu**, **Sakuya**, and **Sanae** (`378` data rows per heroine in `DialogueVariationGodot/src/characters/*.csv`), plus English **"Her Thoughts"** (`thoughts` / `thoughts_body`) variations across `default`, `lover`, and `with_rival` states.
- Includes `kiss` reactions migrated from the former `Tease Lips` command (mapped across `default`, `lover`, and `lover_high` states), and unescapes `\n` in CSV cells into real multi-beat newlines at build time.
- Preserves all base-game dialogue and merges cleanly via deterministic JSON overrides.

### 2. `DevParts` (`1.07.8 → 1.07.9`, Per-Attribute Progression)
- Tracks **5 additional character progression stats (`0..100`)** per heroine, shared across the PC and rival, with separate **PC/rival interaction counters** per part that raise tier gates and drive comparison reactions.
- **Randomized Growth:** Counted interactions add `1..5` points randomly to mapped stats.
- **Additive Unlock Gates & UI:** Uses `max(overall_stat, part_stat)` for progression gates without breaking old saves, and displays all 5 stat rows on the Heroine Status page (**`エロステータス`** tab; creator patch `1.07.2-1.07.3` opens on `Profile` by default).
- **2 Dedicated Room Actions:** Adds `Grope Chest` and `Pat Rear` buttons in the **Intimate** tab in open rooms (leaving default commands untouched). The former `Tease Lips` action was removed and its dialogue was moved into `DialogueVariationGodot`'s `kiss` lines (while `mouth` remains tracked for oral scenes and rival kiss reactions).
- **State- & Tier-Aware CSV Reactions:** Editable per-heroine CSVs (`DevParts/src/characters/*.csv`) supporting relationship/situational states (`default`, `lover`, `pc_lover_by_rival`, `rival_lover_by_pc`, `coerced`, `drunk`, `with_rival`) and bystander reactions.
- **16 New Character-Initiated Interactions:** Extends `Behavior` with 16 additional character-initiated moments, integrated with `Tags.derive()` and `Dialogue.note_reaction()` for runtime dialogue/LLM mod compatibility.
- **Rival Movement (Start Settings → Rival → `Rival Movement (DevParts)`):** Adds an **`Enable Extra Rival Movement`** toggle and an **`Actions per Session`** stepper (`Default (2)`, `3 / session`, `4 / session`, `5 / session`), integrated into the Erosoft Expanded Edition Start Settings browser card.
  - `Default (2)` = normal ticks `2, 4`
  - `3 / session` = ticks `1, 2, 4`
  - `4 / session` = ticks `1, 2, 3, 4`
  - `5 / session` = ticks `1, 2, 3, 4, 5` (matches player AP)
  - Automatically raises the rival's per-slot action budget to match the selected target.
- **UI Quality-of-Life:** Adds an **Exit** button on the Title screen and a global **`Touchscreen Drag Scroll`** toggle in **Settings → General** (saved in `user://devparts_settings.cfg`, default **On**). Uses a 6 px drag threshold and attaches automatically to every `ScrollContainer` across all windows/lists (Start Settings sidebar & pages, Status Overview, Options, Gallery, Recall, Command bar, Sex Scene) with zero file conflict with `LlmDialogue`.

### 3. `Bundle` (optional all-in-one, `1.07.7 → 1.07.8`)
- Combines `DialogueVariationGodot` and `DevParts` into **one single `.pck`** (`Mods/Bundle/dist/ふしだら幻想郷_patch_1.07.7-1.07.8.pck`) with zero file collisions. Use **either** this bundle **or** the split chain below—not both.

---

## Installation (Players)

> [!IMPORTANT]
> - **Required Base Mod:** Your game **must** have **Erosoft Expanded Edition** patches through **v1.07.7** installed (`1.07 → 1.07.2 → 1.07.3 → 1.07.4 → 1.07.5 → 1.07.6 → 1.07.7`; e.g. `v1.05` + `1.05-1.06.pck` + `1.06-1.07.pck` + those Erosoft Expanded Edition layers).
> - **Filename Convention:** Keep the exact filenames. `PatchLoader` relies on `<title>_patch_<from>-<to>.pck` and only loads a pck whose `<from>` matches the current running version, so the split chain must be installed together in the same folder as the game executable.
> - **GitHub Releases Note:** GitHub strips non-ASCII characters from uploaded asset names (turning `ふしだら幻想郷_patch_...` into `_patch_...`). After downloading from Releases, rename each file back to include the `ふしだら幻想郷` prefix so `PatchLoader` loads it.

Choose **one** of the following setups:

### Split chain (recommended)
1. Keep the creator patches through `1.07.7` in the game executable folder.
2. Place these files from the [Releases](https://github.com/dinanaiira965-a11y/gensokyo-mods/releases) page in the same folder:
   - `ふしだら幻想郷_patch_1.07.7-1.07.8.pck` — `DialogueVariationGodot` (static dialogue variations)
   - `ふしだら幻想郷_patch_1.07.8-1.07.9.pck` — `DevParts` (progression, reactions, extra rival turn)
   - Optional: `ふしだら幻想郷_patch_1.07.9-1.07.10.pck` — `LlmDialogue` (*experimental / untested*; read [LlmDialogue/README.md](LlmDialogue/README.md) first)
3. Launch the game normally (`PatchLoader` chains `1.07 → 1.07.2 → … → 1.07.7 → 1.07.8 → 1.07.9 [→ 1.07.10]` automatically).

### Single bundle (alternative)
- Place `ふしだら幻想郷_patch_1.07.7-1.07.8.pck` (the all-in-one build from `Mods/Bundle/dist/`) in the game folder instead of the two split pcks. Its filename matches the first split pck, so never copy both.

---

## Development Requirements

- **Godot Engine `4.7.2-stable`** (headless CLI for validation, testing, and `.pck` packing).
- **`gdre_tools`** (supporting GDScript **bytecode `ebc36a7` / v101**) to compile `.gd` → `.gdc` for exported game compatibility (and to extract base scripts from an official patch `.pck` when needed).
- *Note:* No Python or external runtime is required by the build tools themselves (pure GDScript + Godot CLI).

### Build & Test Commands

Copy `Mods/.env.example` to `Mods/.env` and set `GODOT_BIN` and `GDRE_BIN` for your OS (or rely on `../tools/` auto-discovery / `PATH`).

### One-command build (Linux / Windows)

From the `recovered-project` root:

```bash
# Linux / macOS / Git Bash
./build_mods.sh

# Windows Command Prompt
build_mods.bat
```

The script resolves `GODOT_BIN` and `GDRE_BIN` from environment variables → `Mods/.env` → `../tools/` → `PATH`, then runs the unit tests, builds the split chain (`DialogueVariationGodot`, `DevParts`, `LlmDialogue`), and runs the split-pck smoke test.

Options:
- `--skip-tests` — skip unit tests (still runs the smoke test).
- `--with-bundle` — also build the optional all-in-one `Mods/Bundle` pck.
- `-h` / `--help` — show usage.

You can override tool paths per run, for example:

```bash
GODOT_BIN=/path/to/godot GDRE_BIN=/path/to/gdre_tools ./build_mods.sh
```

### Manual commands

Run from the `recovered-project` root:

```bash
# 1. Run DevParts unit tests
<GODOT_BIN> --headless --quit --path . --script Mods/DevParts/tests/test_dev_parts.gd

# 2. Validate DialogueVariationGodot CSVs
<GODOT_BIN> --headless --quit --path . --script Mods/DialogueVariationGodot/tools/build.gd -- --src src --out dist --patch-base 1.07.7 --validate-only

# 3. Build the split chain (each step compiles .gdc via gdre_tools)
<GODOT_BIN> --headless --quit --path . --script Mods/DialogueVariationGodot/tools/build.gd -- --src src --out dist --patch-base 1.07.7
<GODOT_BIN> --headless --quit --path . --script Mods/DevParts/tools/build.gd -- --out dist

# 4. Optional add-ons (experimental)
<GODOT_BIN> --headless --quit --path . --script Mods/LlmDialogue/tools/build.gd
<GODOT_BIN> --headless --quit --path . --script Mods/Bundle/tools/build.gd -- --out dist   # all-in-one alternative
```

*(The build scripts resolve `gdre_tools` automatically via `GDRE_BIN` env var → `Mods/.env` → `.env` → `../tools/` → `PATH` on both Linux and Windows.)*

---

## Runtime Logging (DevParts)

DevParts writes diagnostics to a rotating log file:

```text
user://logs/devparts.log
```

Default level is `INFO`. Enable more detail without rebuilding by passing Godot user args or setting environment variables:

```bash
# Command line
--mod-log-level=debug          # error | warn | info | debug | trace
--mod-log-file=user://logs/devparts.log
--mod-log-console=0            # set 0 to only write the file

# Environment
GENSO_MOD_LOG_LEVEL=debug
GENSO_MOD_LOG_FILE=user://logs/devparts.log
```

Log lines look like:

```text
[2026-12-07T10:55:12] [DEBUG] [Rival] tick=3 steps=2/3 extra=1
```

The log covers rival movement steps/extra turns/skip reasons (logged at `INFO` by default on both terminal and file), save migration, body-part interaction counts, PC/rival comparison results, dialogue key selection and fallbacks, rival action budget scheduling, and CG preview errors. The logger is self-contained in `Mods/DevParts/src/dev_log.gd` and adds no network, LLM, or external dependencies.

---

## Credits & License

- **Base Game Developer:** Huge thanks to the creator of **ふしだら幻想郷** for building such a detailed game and including `PatchLoader` support that makes community mods possible. All original game assets, scripts, and data belong to the game developer.
- **Touhou Project:** Characters and setting belong to **Team Shanghai Alice (ZUN)**.
- **Mod License:** Released under the **MIT License** — see [LICENSE](LICENSE) for full terms.
