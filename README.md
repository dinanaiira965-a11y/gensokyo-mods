# GensokyoMod Bundle (`DialogueVariationGodot` + `DevParts` + `ForeplayCgFix`)

> [!CAUTION]
> **Do It At Your Own Risk:** These unofficial mods are provided "as is" without any warranty. Back up your saves before installing, and **read each mod's individual `README.md`** (especially [LlmDialogue/README.md](LlmDialogue/README.md)) before using it—the author is not responsible for any game issues, save corruption, API costs, or unexpected behavior.

A collection of non-destructive, CSV-driven mods for **ふしだら幻想郷 (v1.07.5)**, packaged into a single drop-in `.pck` archive via `PatchLoader`.

---

## What the Mods Do

### 1. `DialogueVariationGodot` / `DialogueVariation`
- Expands character-specific dialogue variations for **Marisa**, **Reimu**, **Sakuya**, and **Sanae** (`316` data rows per heroine in `DialogueVariationGodot/src/characters/*.csv`), plus English **"Her Thoughts"** (`thoughts` / `thoughts_body`) variations across `default`, `lover`, and `with_rival` states.
- Preserves all base-game dialogue and merges cleanly via deterministic JSON overrides.

### 2. `DevParts` (Per-Attribute Progression)
- Tracks **5 additional character progression stats (`0..100`)** per heroine, shared across the PC and rival, with separate **PC/rival interaction counters** per part that raise tier gates and drive comparison reactions.
- **Randomized Growth:** Counted interactions add `1..5` points randomly to mapped stats.
- **Additive Unlock Gates & UI:** Uses `max(overall_stat, part_stat)` for progression gates without breaking old saves, and displays all 5 stat rows on the Heroine Status page.
- **3 Dedicated Room Actions:** Adds 3 custom interaction buttons in the **Intimate** tab in open rooms (leaving default commands untouched).
- **State- & Tier-Aware CSV Reactions:** Editable per-heroine CSVs (`DevParts/src/characters/*.csv`) supporting relationship/situational states (`default`, `lover`, `pc_lover_by_rival`, `rival_lover_by_pc`, `coerced`, `drunk`, `with_rival`) and bystander reactions.
- **16 New Character-Initiated Interactions:** Extends `Behavior` with 16 additional character-initiated moments, integrated with `Tags.derive()` and `Dialogue.note_reaction()` for runtime dialogue/LLM mod compatibility.
- **Extra Rival Turn (Start Settings → Rival Tab):** Adds rival-only turns after the normal NPC turns (`Off`, `Base`, `+1 turn`, `+2 turns`). The same amount is added to the rival's per-slot action budget, so the extra turns can actually be used. `+1` acts on the 3rd action point; `+2` also acts on the 5th. Existing saves migrate their old rival-activity range automatically.
- **UI Quality-of-Life:** Adds an **Exit** button on the Title screen and **drag-to-scroll** (left-click drag & touchscreen) on Start Settings tabs.

### 3. `ForeplayCgFix`
- Re-enables the 2-frame CG preview window in `data/foreplay_window.json`.
- Adds the matching `FaceWindowView` expression overlay and a **3-second auto-hide** corner preview in open rooms (with automatic override support for custom PNGs at `res://art/mods/dev_parts/`).

### 4. `Bundle`
- Combines all three mods into **one single `.pck`** (`Mods/Bundle/dist/ふしだら幻想郷_patch_1.07.5-1.07.5.1.pck`) with zero file collisions.

---

## Installation (Players)

> [!IMPORTANT]
> - **Required Base Patch:** Your game **must** be on **v1.07** (either standalone `v1.07`, or `v1.05` + `1.05-1.06.pck` + `1.06-1.07.pck`).
> - **Filename Convention:** Keep the exact filename `ふしだら幻想郷_patch_1.07-1.07.1.pck` (do **not** rename it). `PatchLoader` relies on the `<title>_patch_<from>-<to>.pck` naming convention to chain `1.07 → 1.07.1`.

1. Keep your official `v1.07` game/patches in the game executable folder.
2. Download from the [Releases](https://github.com/dinanaiira965-a11y/gensokyo-mods/releases) page and place in the same folder:
   - `ふしだら幻想郷_patch_1.07-1.07.1.pck` — **Main offline bundle** (`DialogueVariationGodot` + `DevParts` + `ForeplayCgFix`)
   - `ふしだら幻想郷_patch_1.07.1-1.07.2.pck` — **Optional `LlmDialogue` add-on** (*experimental / untested*; read [LlmDialogue/README.md](LlmDialogue/README.md) first)
3. Launch the game normally (`PatchLoader` chains `1.07 → 1.07.1 → 1.07.2` automatically).

---

## Development Requirements

- **Godot Engine `4.7.2-stable`** (headless CLI for validation, testing, and `.pck` packing).
- **`gdre_tools`** (supporting GDScript **bytecode `ebc36a7` / v101**) to compile `.gd` → `.gdc` for exported game compatibility (and to extract v1.07.5 base scripts if building on top of `ふしだら幻想郷_patch_1.05-1.07.5.pck`).
- *Note:* No Python or external runtime is required by the build tools themselves (pure GDScript + Godot CLI).

### Build & Test Commands

Copy `Mods/.env.example` to `Mods/.env` and set `GODOT_BIN` and `GDRE_BIN` for your OS (or rely on `../tools/` auto-discovery / `PATH`).

Run from the `recovered-project` root:

```bash
# 1. Run DevParts unit tests
<GODOT_BIN> --headless --quit --path . --script Mods/DevParts/tests/test_dev_parts.gd

# 2. Validate DialogueVariationGodot CSVs
<GODOT_BIN> --headless --quit --path . --script Mods/DialogueVariationGodot/tools/build.gd -- --base . --src src --out dist --patch-base 1.07 --validate-only

# 3. Build the unified single .pck (compiles .gdc via gdre_tools)
<GODOT_BIN> --headless --quit --path . --script Mods/Bundle/tools/build.gd -- --patch-from 1.07 --patch-to 1.07.1 --out dist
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

The log covers save migration, body-part interaction counts, PC/rival comparison results, dialogue key selection and fallbacks, rival action budget scheduling, extra rival turns, and CG preview errors. The logger is self-contained in `Mods/DevParts/src/dev_log.gd` and adds no network, LLM, or external dependencies.

---

## Credits & License

- **Base Game Developer:** Huge thanks to the creator of **ふしだら幻想郷** for building such a detailed game and including `PatchLoader` support that makes community mods possible. All original game assets, scripts, and data belong to the game developer.
- **Touhou Project:** Characters and setting belong to **Team Shanghai Alice (ZUN)**.
- **Mod License:** Released under the **MIT License** — see [LICENSE](LICENSE) for full terms.
