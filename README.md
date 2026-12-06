# GensokyoMod Bundle (`DialogueVariationGodot` + `DevParts` + `ForeplayCgFix`)

A collection of non-destructive, CSV-driven mods for **ふしだら幻想郷 (v1.07.5)**, packaged into a single drop-in `.pck` archive via `PatchLoader`.

---

## What the Mods Do

### 1. `DialogueVariationGodot` / `DialogueVariation`
- Expands character-specific dialogue variations for **Marisa**, **Reimu**, **Sakuya**, and **Sanae** (`316` data rows per heroine in `DialogueVariationGodot/src/characters/*.csv`), plus English **"Her Thoughts"** (`thoughts` / `thoughts_body`) variations across `default`, `lover`, and `with_rival` states.
- Preserves all base-game dialogue and merges cleanly via deterministic JSON overrides.

### 2. `DevParts` (Per-Attribute Progression)
- Tracks **5 additional character progression stats (`0..100`)** per heroine per partner side (`pc` and `rival`).
- **Randomized Growth:** Counted interactions add `1..5` points randomly to mapped stats.
- **Additive Unlock Gates & UI:** Uses `max(overall_stat, part_stat)` for progression gates without breaking old saves, and displays all 5 stat rows on the Heroine Status page.
- **3 Dedicated Room Actions:** Adds 3 custom interaction buttons in the **Intimate** tab in open rooms (leaving default commands untouched).
- **State- & Tier-Aware CSV Reactions:** Editable per-heroine CSVs (`DevParts/src/characters/*.csv`) supporting relationship/situational states (`default`, `lover`, `pc_lover_by_rival`, `rival_lover_by_pc`, `coerced`, `drunk`, `with_rival`) and bystander reactions.
- **16 New Character-Initiated Interactions:** Extends `Behavior` with 16 additional character-initiated moments, integrated with `Tags.derive()` and `Dialogue.note_reaction()` for runtime dialogue/LLM mod compatibility.
- **Rival Activity (Start Settings → Rival Tab):** Configure Rival actions per time slot (`0 (Off)`, `1`, `1-3 (Default)`, `2-4 (Active)`, `3-6 (Chaotic)`) in the New Game **Rival** tab.
- **UI Quality-of-Life:** Adds an **Exit** button on the Title screen and **drag-to-scroll** (left-click drag & touchscreen) on Start Settings tabs.

### 3. `ForeplayCgFix`
- Re-enables the 2-frame CG preview window in `data/foreplay_window.json`.
- Adds the matching `FaceWindowView` expression overlay and a **3-second auto-hide** corner preview in open rooms (with automatic override support for custom PNGs at `res://art/mods/dev_parts/`).

### 4. `Bundle`
- Combines all three mods into **one single `.pck`** (`Mods/Bundle/dist/ふしだら幻想郷_patch_1.07.5-1.07.5.1.pck`) with zero file collisions.

---

## Installation (Players)

1. Keep your official `ふしだら幻想郷_patch_1.05-1.07.5.pck` in the game executable folder.
2. Copy `Mods/Bundle/dist/ふしだら幻想郷_patch_1.07.5-1.07.5.1.pck` into the same folder.
3. Launch the game normally (`PatchLoader` chains `1.07.5 → 1.07.5.1` automatically).

---

## Development Requirements

- **Godot Engine `4.7.2-stable`** (headless CLI for validation, testing, and `.pck` packing).
- **`gdre_tools`** (supporting GDScript **bytecode `ebc36a7` / v101**) to compile `.gd` → `.gdc` for exported game compatibility (and to extract v1.07.5 base scripts if building on top of `ふしだら幻想郷_patch_1.05-1.07.5.pck`).
- *Note:* No Python or external runtime is required by the build tools themselves (pure GDScript + Godot CLI).

### Build & Test Commands

Run from the `recovered-project` root:

```bash
# 1. Run DevParts unit tests
Godot_v4.7.2-stable_linux.x86_64 --headless --quit --path . --script Mods/DevParts/tests/test_dev_parts.gd

# 2. Validate DialogueVariationGodot CSVs
Godot_v4.7.2-stable_linux.x86_64 --headless --quit --path . --script Mods/DialogueVariationGodot/tools/build.gd -- --base . --src src --out dist --patch-base 1.07.5 --validate-only

# 3. Build the unified single .pck (compiles .gdc via gdre_tools)
Godot_v4.7.2-stable_linux.x86_64 --headless --quit --path . --script Mods/Bundle/tools/build.gd -- --patch-from 1.07.5 --patch-to 1.07.5.1 --out dist
```

*(If building on Windows, update `GDRE_BIN` in `Mods/Bundle/tools/build.gd` to point to `gdre_tools.exe`.)*

---

## Credits & License

- **Base Game Developer:** Huge thanks to the creator of **ふしだら幻想郷** for building such a detailed game and including `PatchLoader` support that makes community mods possible. All original game assets, scripts, and data belong to the game developer.
- **Touhou Project:** Characters and setting belong to **Team Shanghai Alice (ZUN)**.
- **Mod License:** Released under the **MIT License** — see [LICENSE](LICENSE) for full terms.
