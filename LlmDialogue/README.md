# LlmDialogue (Experimental / Untested)

> [!WARNING]
> **Status: Untested in live gameplay. Do It At Your Own Risk:** This add-on mod has been implemented and unit-tested offline, but has **not yet been tested in-game** against a live local or cloud LLM endpoint. You are responsible for your own API keys, usage costs, and backups—the author is not responsible for any issues.

An optional, standalone add-on `.pck` (`ふしだら幻想郷_patch_1.07.9-1.07.10.pck`) for **ふしだら幻想郷** that calls any **OpenAI-compatible `/v1/chat/completions`** API (local **Ollama / LM Studio** or cloud **OpenAI / OpenRouter / Gemini**) at runtime to generate missing `state × tag` dialogue, display it in-game, and save it to CSVs for community sharing.

---

## Features
- **Separate Optional `.pck`**: Keeps all network code and API keys isolated from the offline split chain (`1.07 → 1.07.2 → … → 1.07.7 → 1.07.8 → 1.07.9 → 1.07.10`).
- **In-Game Options UI**: Toggle **LLM Dialogue (`On` / `Off`, default `Off`)**, enter **API URL**, masked **API Key**, **Model**, edit the **System Prompt**, and click **Test Connection**.
- **Cache-First + Live Wait**: Reuses `user://llm_generated/` lines when already generated; on unseen combinations, waits up to `timeout_sec` (default `12s`) and falls back to base/mod lines on error.
- **Dual CSV Export**: Saves generated lines to `user://llm_generated/DialogueVariationGodot/<Heroine>.csv` (15-col) and `user://llm_generated/DevParts/<Heroine>.csv` (9-col) with `llm:<model>` provenance.
- **Community Merge Tool**: `Mods/DialogueVariationGodot/tools/merge_llm_csv.gd` validates, deduplicates, and merges shared contributor CSVs into mod sources.

---

## Installation
1. Install **Erosoft Expanded Edition** patches through **v1.07.7**, then the offline split chain: `1.07.7-1.07.8` (`DialogueVariationGodot`), `1.07.8-1.07.9` (`DevParts`).
2. Place `ふしだら幻想郷_patch_1.07.9-1.07.10.pck` in the same folder.
3. Open **Options (`設定`)** in-game to enable **LLM Dialogue** and configure your endpoint.
