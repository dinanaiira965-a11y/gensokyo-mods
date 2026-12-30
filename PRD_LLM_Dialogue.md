# PRD: Runtime LLM Dialogue Generation (`OpenAI-Compatible`)

## 1. Overview & Problem Statement
Generating all **~140,000+ dialogue combinations** (`6 states × 400+ tags × keys × 4 heroines`) manually is impractical.

The **Runtime LLM Dialogue Generator** solves this organically: as players play, any uncached `(heroine, key, state, tags)` combination is generated live via an **OpenAI-compatible Chat Completions API** (local **Ollama / LM Studio** or cloud **OpenAI / OpenRouter / Gemini**), displayed immediately in-game, and saved to CSV. Multiple players can then share their generated CSVs and merge them into the main mod sources.

---

## 2. Goals & Non-Goals
### Goals
- Support **Live Wait** mode: show a brief waiting state, receive the generated line, render it in-game immediately.
- Support any **OpenAI-compatible `/v1/chat/completions`** endpoint (local & cloud) via `user://llm_config.json`.
- Ground every prompt in:
  - Heroine identity & voice (`Marisa`, `Reimu`, `Sakuya`, `Sanae`)
  - Current `state` (`default`, `lover`, `lover_high`, `coerced`, `drunk`, `with_rival`)
  - Active `tags` (e.g., `creampied`, `cum_many`, `knows_cheating`, `jealous_now`, `arousal_ready`, `after_sex`, `morning`, etc.)
  - Dialogue `key` (`talk`, `touch`, `kiss`, `thoughts`, `sex_after`, `orgasm`, `nonsex`, `little_act`, `bystander`)
  - Required placeholders (`{name}`, `{pc}`, `{rival_call}`)
- Display in-game immediately across **main log**, **heroine thoughts (`thoughts` / `thoughts_body`)**, **little acts (`little_act`)**, **body-part interactions (`nonsex`)**, and **scene/dialogue keys**.
- Persist generated lines into **both** mod CSV formats:
  - `user://llm_generated/DialogueVariationGodot/<Heroine>.csv` (15-column format, plus optional `dev_dv_dir`)
  - `user://llm_generated/DevParts/<Heroine>.csv` (9-column format, plus optional `dev_dp_dir`)

### Non-Goals
- Replacing base-game or existing mod CSV lines when `enabled: false` or when the API is unreachable (must gracefully fall back to existing lines).

### 2.1 Packaging & Security Isolation
- **Separate Optional `.pck`**: Package `Mods/LlmDialogue/` as a standalone add-on patch (`ふしだら幻想郷_patch_1.07.9-1.07.10.pck`) chained after the creator chain (`1.07 → … → 1.07.7`) and the offline split chain (`1.07.7 → 1.07.8 → 1.07.9`), rather than bundling network code into the offline `.pck`s.
- **API Key & Network Isolation**: Offline players have zero `HTTPRequest` code or `user://llm_config.json` access unless they explicitly install the `LlmDialogue` add-on.

---

## 3. Configuration (`user://llm_config.json`)
```json
{
  "enabled": false,
  "api_url": "http://localhost:11434/v1/chat/completions",
  "api_key": "",
  "model": "qwen2.5:7b",
  "timeout_sec": 12.0,
  "temperature": 0.8,
  "cache_first": true,
  "dev_csv_dir": ""
}
```
- **Local example**: `http://localhost:11434/v1/chat/completions` (Ollama, empty `api_key`).
- **Cloud example**: `https://api.openai.com/v1/chat/completions` or `https://openrouter.ai/api/v1/chat/completions` with `api_key`.

---

## 4. Runtime Flow (Live Wait)
1. Player triggers an interaction (`talk`, `touch`, `kiss`, `nonsex`, `sex_after`, etc.).
2. If `llm_config.json` has `enabled == true`:
   - Check `user://llm_generated/<Heroine>.csv` cache first (optional/configurable) or call `LlmDialogue.request_line_sync_or_live(...)`.
   - Send `POST api_url` with `Authorization: Bearer <api_key>` (if non-empty) and JSON payload (`model`, `messages`, `temperature`, `max_tokens: 180`).
   - Wait up to `timeout_sec` for response; on timeout/error, fall back to existing `Dialogue` / `DevParts` line.
   - Validate response (non-empty, strip markdown quotes, preserve `{name}` / `{pc}` / `{rival_call}`).
   - Display in-game immediately AND append row to `user://llm_generated/<Heroine>.csv` (plus `dev_csv_dir/<Heroine>.csv` if configured).

### 4.1 In-Game Options UI & Enable/Disable Toggle
- **Enable/Disable Toggle**: Add an **LLM Dialogue** (`On` / `Off`) toggle in the in-game Options menu (default: `Off` / `false`).
- **API Input Fields**: Provide text inputs (`LineEdit`) in Options for **API URL**, **API Key** (masked), and **Model**, plus quick **Local (Ollama)** / **Cloud** preset buttons and a **Test Connection** button.
- **Editable System Prompt**: Provide a multi-line `TextEdit` in Options for the **System Prompt** (with a **Reset to Default** button), saved to `"system_prompt"` in `user://llm_config.json`, while runtime context (`Heroine`, `Key`, `State`, `Tags`, `Recent Scene Log`) is injected automatically.
- **Persistence**: Changes save immediately to `user://llm_config.json`.
- **Zero-Overhead Off State**: When disabled, no HTTP requests are made and the game uses standard `DialogueVariationGodot` / `DevParts` / base-game lines with zero latency.

---

## 5. Community Collaboration & CSV Combine Tool (`merge_llm_csv.gd`)
1. **Sharing**: Players (e.g., 10+ contributors) zip/share their `user://llm_generated/` folders (`DialogueVariationGodot/*.csv` and `DevParts/*.csv`).
2. **Combining (`Mods/DialogueVariationGodot/tools/merge_llm_csv.gd`)**:
   - Reads one or more shared input directories (`--in <dir1> --in <dir2> ...`).
   - Validates column counts (15 cols for `DialogueVariationGodot`, 9 cols for `DevParts`) and placeholders (`{name}`, `{pc}`, `{rival_call}`, `{actor}`).
   - Deduplicates against existing mod CSVs and across contributors (normalizing whitespace/quotes).
   - Appends only new, valid rows into `Mods/DialogueVariationGodot/src/characters/*.csv` and `Mods/DevParts/src/characters/*.csv`.

---

## 6. Technical Safeguards
1. **High-Signal Tag Filtering**: Give the LLM full context in the prompt, but only write **1–2 high-signal tags** (e.g., `creampied`, `knows_cheating`, `jealous_now`, `arousal_ready`, `after_sex`) into the CSV `tags` column so rows remain reusable.
2. **Shadowing Prevention**: `merge_llm_csv.gd` deduplicates by `(key, state, tags, unless)` against existing mod CSVs so `DialogueVariationGodot` `build.gd` never fails on shadowed entries.
3. **Cache-First & Cooldown (`cache_first: true`)**: Reuse `user://llm_generated/` lines when already generated for `(key, state, tags)` so Live Wait only triggers on unseen combinations.
4. **Output Sanitizer**: Strip markdown/extra quotes and validate `{name}`, `{pc}`, `{rival_call}`, `{actor}` placeholders before saving; fall back to the base line if invalid.
5. **Short-Term Scene Memory**: Include the last 3–5 log lines from the current room/scene in the prompt so heroines stay context-aware and avoid repeating themselves.
6. **In-Game Toggle & Reroll**: Provide an on/off toggle in Options (avoiding manual `llm_config.json` edits) and a reroll option if a generated line feels off.
7. **Structured JSON Output (`line` + `face`)**: Request `{"line": "...", "face": "neutral|happy|blush|angry|sad"}` so saved CSV rows also populate matching facial expressions.
8. **Per-Heroine Few-Shot Voice Guide**: Include 2–3 signature example lines per heroine (`Marisa`, `Reimu`, `Sakuya`, `Sanae`) in the system prompt to keep tone consistent.
9. **Model Provenance in `note` Column**: Stamp `llm:<model>` in the CSV `note` column so maintainers can track and filter by model when merging contributor CSVs.

---

## 7. Acceptance Criteria
1. Works with both local (Ollama) and cloud OpenAI-compatible endpoints.
2. Live-waits cleanly with timeout fallback (never soft-locks the game if offline or API fails).
3. Saved CSV rows pass `DialogueVariationGodot` `validate.gd` (15 columns, valid placeholders).
4. Unit tests cover config loading, prompt construction, response parsing, timeout fallback, and CSV persistence.
