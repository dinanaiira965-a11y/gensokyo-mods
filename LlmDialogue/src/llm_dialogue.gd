extends RefCounted
class_name LlmDialogue

const CONFIG_PATH := "user://llm_config.json"
const GEN_DV_DIR := "user://llm_generated/DialogueVariationGodot/"
const GEN_DP_DIR := "user://llm_generated/DevParts/"

const DEFAULT_SYSTEM_PROMPT := "You write in-character 1-2 line dialogue/reactions for a Touhou-inspired game.\nReturn ONLY valid JSON: {\"line\": \"...\", \"face\": \"neutral|happy|blush|angry|sad\"}.\nUse {name} for the heroine, {pc} for the player, {rival_call} for the rival. No markdown."

const HIGH_SIGNAL_TAGS := [
	"creampied", "cum_many", "cum_mouth", "cum_body", "cum_breast",
	"just_came", "orgasm_again", "afterglow", "after_sex", "after_sex_rival",
	"knows_cheating", "knows_cheating_recent", "jealous_now",
	"arousal_ready", "arousal_close", "aphro", "bad_mood", "good_mood",
]

static var _cache: Dictionary = {}


static func default_config() -> Dictionary:
	return {
		"enabled": false,
		"api_url": "http://localhost:11434/v1/chat/completions",
		"api_key": "",
		"model": "qwen2.5:7b",
		"timeout_sec": 12.0,
		"temperature": 0.8,
		"cache_first": true,
		"system_prompt": DEFAULT_SYSTEM_PROMPT,
		"dev_dv_dir": "",
		"dev_dp_dir": "",
	}


static func load_config() -> Dictionary:
	var cfg := default_config()
	if not FileAccess.file_exists(CONFIG_PATH):
		return cfg
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if typeof(parsed) == TYPE_DICTIONARY:
		for k in (parsed as Dictionary).keys():
			cfg[k] = (parsed as Dictionary)[k]
	return cfg


static func save_config(cfg: Dictionary) -> void:
	var f := FileAccess.open(CONFIG_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(cfg, "\t"))


static func filter_high_signal_tags(tags: Array) -> Array[String]:
	var out: Array[String] = []
	for t in tags:
		var ts := str(t).strip_edges()
		if HIGH_SIGNAL_TAGS.has(ts) and not out.has(ts):
			out.append(ts)
			if out.size() >= 2:
				break
	return out


static func build_payload(cfg: Dictionary, heroine: String, key: String, state_name: String, tags: Array, recent_lines: Array = []) -> Dictionary:
	var sys_prompt := str(cfg.get("system_prompt", DEFAULT_SYSTEM_PROMPT))
	if sys_prompt.strip_edges().is_empty():
		sys_prompt = DEFAULT_SYSTEM_PROMPT
	var tag_str := ", ".join(filter_high_signal_tags(tags))
	var recent_str := "\n".join(recent_lines.slice(maxi(0, recent_lines.size() - 5), recent_lines.size()))
	var user_msg := "Heroine: %s\nKey: %s\nState: %s\nActive Tags: %s\nRecent Scene Log:\n%s\nGenerate 1 fresh in-character line." % [heroine, key, state_name, tag_str, recent_str]
	return {
		"model": str(cfg.get("model", "qwen2.5:7b")),
		"temperature": float(cfg.get("temperature", 0.8)),
		"max_tokens": 180,
		"messages": [
			{"role": "system", "content": sys_prompt},
			{"role": "user", "content": user_msg},
		],
	}


static func parse_llm_response(raw_body: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(raw_body)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false}
	var choices: Variant = (parsed as Dictionary).get("choices", [])
	if typeof(choices) != TYPE_ARRAY or (choices as Array).is_empty():
		return {"ok": false}
	var msg: Variant = (choices as Array)[0].get("message", {})
	if typeof(msg) != TYPE_DICTIONARY:
		return {"ok": false}
	var content := str((msg as Dictionary).get("content", "")).strip_edges()
	content = content.trim_prefix("```json").trim_prefix("```").trim_suffix("```").strip_edges()
	var inner: Variant = JSON.parse_string(content)
	var line := content
	var face := "neutral"
	if typeof(inner) == TYPE_DICTIONARY:
		line = str((inner as Dictionary).get("line", "")).strip_edges()
		face = str((inner as Dictionary).get("face", "neutral")).strip_edges()
	if line.is_empty():
		return {"ok": false}
	return {"ok": true, "line": line, "face": face}


static func save_generated_dv(heroine: String, key: String, state_name: String, tags: Array[String], line: String, face: String, model: String) -> void:
	DirAccess.make_dir_recursive_absolute(GEN_DV_DIR)
	var path := GEN_DV_DIR + heroine + ".csv"
	var need_header := not FileAccess.file_exists(path)
	var f := FileAccess.open(path, FileAccess.READ_WRITE if not need_header else FileAccess.WRITE)
	if f == null:
		return
	if need_header:
		f.store_csv_line(["key", "state", "tags", "unless", "text_ja", "text_en", "text_ko", "text_zh_CN", "face", "note", "once", "top", "mods", "night_invite", "section"])
	else:
		f.seek_end()
	f.store_csv_line([key, state_name, ";".join(tags), "", line, line, line, line, face, "llm:" + model, "false", "false", "true", "false", ""])
