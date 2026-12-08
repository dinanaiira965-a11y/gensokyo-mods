extends RefCounted
class_name LlmDialogue

const CONFIG_PATH := "user://llm_config.json"
const GEN_DV_DIR := "user://llm_generated/DialogueVariationGodot/"
const GEN_DP_DIR := "user://llm_generated/DevParts/"

const DEFAULT_SYSTEM_PROMPT := "You write in-character 1-2 line dialogue/reactions for a Touhou-inspired game.\nMatch the heroine's Voice, Language, State, Active Tags, and Scene Context.\nVary between 1-line reactions and 2-line action+dialogue beats; never repeat Recent Scene Log.\nReturn ONLY valid JSON: {\"line\": \"...\", \"face\": \"neutral|happy|blush|angry|sad\"}.\nUse {name} for the heroine, {pc} for the player, {rival_call} for the rival. No markdown."

const HIGH_SIGNAL_TAGS := [
	"creampied", "cum_many", "cum_mouth", "cum_body", "cum_breast",
	"just_came", "orgasm_again", "afterglow", "after_sex", "after_sex_rival",
	"knows_cheating", "knows_cheating_recent", "jealous_now",
	"arousal_ready", "arousal_close", "aphro", "bad_mood", "good_mood",
]

static var _cache: Dictionary = {}
static var _cache_loaded: bool = false
static var _in_flight: bool = false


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


const HEROINE_VOICE := {
	"marisa": "Casual, energetic, playful, a bit cocky or teasing when comfortable.",
	"reimu": "Laid-back, blunt, slightly deadpan, secretly caring beneath a relaxed tone.",
	"sakuya": "Polite, composed, formal, subtle and precise even when flustered.",
	"sanae": "Cheerful, earnest, polite, easily flustered by sudden intimacy."
}


static func build_payload(cfg: Dictionary, heroine: String, key: String, state_name: String, tags: Array, recent_lines: Array = [], context: Dictionary = {}) -> Dictionary:
	var sys_prompt := str(cfg.get("system_prompt", DEFAULT_SYSTEM_PROMPT))
	if sys_prompt.strip_edges().is_empty():
		sys_prompt = DEFAULT_SYSTEM_PROMPT
	var tag_str := ", ".join(filter_high_signal_tags(tags))
	var recent_str := "\n".join(recent_lines.slice(maxi(0, recent_lines.size() - 5), recent_lines.size()))
	var voice := str(HEROINE_VOICE.get(heroine.to_lower(), "Stay strictly in character."))
	var lang := TranslationServer.get_locale()
	var ctx_parts := []
	if context.has("location"):
		ctx_parts.append("Location: %s" % str(context["location"]))
	if context.has("slot"):
		ctx_parts.append("Time: %s" % str(context["slot"]))
	if context.has("others_present"):
		ctx_parts.append("Others Present: %s" % str(context["others_present"]))
	if context.has("affection"):
		ctx_parts.append("Affection: %s, Mood: %s, Arousal: %s" % [str(context.get("affection", "")), str(context.get("mood", "")), str(context.get("arousal", ""))])
	var ctx_str := ("\n" + "\n".join(ctx_parts)) if not ctx_parts.is_empty() else ""
	var user_msg := "Heroine: %s\nVoice: %s\nLanguage: %s\nKey: %s\nState: %s\nActive Tags: %s%s\nRecent Scene Log:\n%s\nRules: Do not repeat openings or phrases from Recent Scene Log. Vary between 1-line reactions and 2-line action+dialogue beats. Preserve {name}, {pc}, {rival_call} placeholders. Reply ONLY with JSON: {\"line\": \"...\", \"face\": \"neutral|happy|blush|angry|sad\"}." % [heroine, voice, lang, key, state_name, tag_str, ctx_str, recent_str]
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


static func _cache_key(heroine: String, key: String, state_name: String, hs_tags: Array[String]) -> String:
	return "%s|%s|%s|%s" % [heroine.to_lower(), key, state_name, ";".join(hs_tags)]


static func _ensure_cache_loaded() -> void:
	if _cache_loaded:
		return
	_cache_loaded = true
	var da := DirAccess.open(GEN_DV_DIR)
	if da == null:
		return
	da.list_dir_begin()
	var fname := da.get_next()
	while not fname.is_empty():
		if not da.current_is_dir() and fname.ends_with(".csv"):
			var heroine := fname.get_basename().to_lower()
			var f := FileAccess.open(GEN_DV_DIR + fname, FileAccess.READ)
			if f != null:
				var first := true
				while not f.eof_reached():
					var row := f.get_csv_line()
					if first:
						first = false
						continue
					if row.size() >= 9 and not row[0].is_empty() and not row[5].is_empty():
						var tags_arr: Array[String] = []
						for t in row[2].split(";"):
							var ts := t.strip_edges()
							if not ts.is_empty():
								tags_arr.append(ts)
						_cache[_cache_key(heroine, row[0], row[1], tags_arr)] = {"line": row[5], "face": row[8]}
				f.close()
		fname = da.get_next()
	da.list_dir_end()


static func _state_name_for(state, id: String, tags: Array) -> String:
	if tags.has("with_rival"):
		return "with_rival"
	if tags.has("drunk"):
		return "drunk"
	if tags.has("coerced"):
		return "coerced"
	if state != null and state.heroines.has(id):
		var rel := str(state.heroines[id].get("pc", {}).get("relation", "default"))
		return rel if not rel.is_empty() else "default"
	return "default"


static func _game_state() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("GameState")
	return null


static func _build_context(state, id: String) -> Dictionary:
	if state == null:
		return {}
	var ctx := {
		"location": str(state.pc.get("room", "")),
		"slot": str(state.slot),
	}
	if state.heroines.has(id):
		var h: Dictionary = state.heroines[id]
		ctx["affection"] = int(h.get("pc", {}).get("affection", 0))
		ctx["mood"] = int(h.get("pc", {}).get("mood", 50))
		ctx["arousal"] = int(h.get("self", {}).get("arousal", 0))
	var others: Array[String] = []
	var room := str(state.pc.get("room", ""))
	for hid in state.heroines.keys():
		if hid != id and str(state.heroines[hid].get("self", {}).get("room", "")) == room:
			others.append(str(hid))
	if not others.is_empty():
		ctx["others_present"] = ", ".join(others)
	return ctx


static func get_cached_entry(state, id: String, key: String, tags: Array, cfg_override: Dictionary = {}) -> Dictionary:
	if not id.to_lower() in ["marisa", "reimu", "sakuya", "sanae"]:
		return {}
	var cfg := cfg_override if not cfg_override.is_empty() else load_config()
	if not bool(cfg.get("enabled", false)) or not bool(cfg.get("cache_first", true)):
		return {}
	_ensure_cache_loaded()
	var hs_tags := filter_high_signal_tags(tags)
	var st := _state_name_for(state, id, tags)
	var ck := _cache_key(id, key, st, hs_tags)
	if not _cache.has(ck):
		return {}
	var cached: Dictionary = _cache[ck]
	return {"text": [str(cached.get("line", ""))], "face": str(cached.get("face", "neutral")), "mods": false}


static func format_line(state, id: String, raw_line: String) -> String:
	if state == null:
		return raw_line
	var out: String = raw_line.replace("{name}", str(state.short_name(id))).replace("{pc}", str(state.name_of("pc")))
	var rival_call: String = str(state.name_of("rival"))
	if state.heroines.has(id) and state.def(id) != null:
		rival_call = str(state.def(id).get("rival_call", rival_call))
	return out.replace("{rival}", str(state.name_of("rival"))).replace("{rival_call}", rival_call)


static func maybe_request_to_log(state, id: String, key: String, tags: Array, on_log: Callable = Callable()) -> void:
	if not id.to_lower() in ["marisa", "reimu", "sakuya", "sanae"]:
		return
	var cfg := load_config()
	if not bool(cfg.get("enabled", false)) or _in_flight:
		return
	var gs := _game_state()
	if on_log.is_null() and gs == null:
		return
	var host := gs if gs != null else null
	if host == null:
		return
	_in_flight = true
	var recent: Array = gs.log.slice(maxi(0, gs.log.size() - 5), gs.log.size()) if gs != null else []
	var st := _state_name_for(state, id, tags)
	var ctx := _build_context(state, id)
	request_line_live(host, id, key, st, tags, recent, func(res: Dictionary) -> void:
		_in_flight = false
		if not bool(res.get("ok", false)):
			return
		var raw_line := str(res.get("line", ""))
		var face := str(res.get("face", "neutral"))
		var rendered := format_line(state, id, raw_line)
		if state != null and state.heroines.has(id):
			state.reaction[id] = face
		if not on_log.is_null():
			on_log.call(rendered)
		elif gs != null:
			gs.message(rendered)
	, ctx)


static func maybe_override_thought(state, id: String, key: String, tags: Array) -> Dictionary:
	var cached := get_cached_entry(state, id, key, tags)
	if not cached.is_empty():
		return cached
	maybe_request_to_log(state, id, key, tags, func(_rendered: String) -> void: pass)
	return {}


static func save_generated_dv(heroine: String, key: String, state_name: String, tags: Array[String], line: String, face: String, model: String) -> void:
	_ensure_cache_loaded()
	_cache[_cache_key(heroine, key, state_name, tags)] = {"line": line, "face": face}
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


static func request_line_live(host: Node, heroine: String, key: String, state_name: String, tags: Array, recent_lines: Array, on_done: Callable, context: Dictionary = {}) -> void:
	var cfg := load_config()
	if not bool(cfg.get("enabled", false)) or host == null:
		on_done.call({"ok": false})
		return
	var http := HTTPRequest.new()
	http.timeout = float(cfg.get("timeout_sec", 12.0))
	host.add_child(http)
	var headers := ["Content-Type: application/json"]
	var api_key := str(cfg.get("api_key", "")).strip_edges()
	if not api_key.is_empty():
		headers.append("Authorization: Bearer " + api_key)
	var payload := build_payload(cfg, heroine, key, state_name, tags, recent_lines, context)
	http.request_completed.connect(func(_res: int, code: int, _hdrs: PackedStringArray, body: PackedByteArray) -> void:
		if is_instance_valid(http):
			http.queue_free()
		if code != 200:
			on_done.call({"ok": false, "code": code})
			return
		var parsed := parse_llm_response(body.get_string_from_utf8())
		if bool(parsed.get("ok", false)):
			var hs_tags := filter_high_signal_tags(tags)
			save_generated_dv(heroine, key, state_name, hs_tags, str(parsed["line"]), str(parsed["face"]), str(cfg.get("model", "")))
		on_done.call(parsed)
	)
	var err := http.request(str(cfg.get("api_url", "")), headers, HTTPClient.METHOD_POST, JSON.stringify(payload))
	if err != OK:
		http.queue_free()
		on_done.call({"ok": false, "err": err})


static func build_options_panel(p: VBoxContainer) -> void:
	if p == null:
		return
	var cfg := load_config()
	var title := Label.new()
	title.text = "LLM Dialogue (Experimental)"
	p.add_child(title)

	var toggle := CheckButton.new()
	toggle.text = "Enable LLM Dialogue"
	toggle.button_pressed = bool(cfg.get("enabled", false))
	toggle.toggled.connect(func(on: bool) -> void:
		var c := load_config()
		c["enabled"] = on
		save_config(c)
	)
	p.add_child(toggle)

	var cache_toggle := CheckButton.new()
	cache_toggle.text = "Cache First (reuse generated lines)"
	cache_toggle.button_pressed = bool(cfg.get("cache_first", true))
	cache_toggle.toggled.connect(func(on: bool) -> void:
		var c := load_config()
		c["cache_first"] = on
		save_config(c)
	)
	p.add_child(cache_toggle)

	var url_edit := LineEdit.new()
	url_edit.placeholder_text = "API URL (e.g. http://localhost:11434/v1/chat/completions)"
	url_edit.text = str(cfg.get("api_url", ""))
	url_edit.text_changed.connect(func(t: String) -> void:
		var c := load_config()
		c["api_url"] = t.strip_edges()
		save_config(c)
	)
	p.add_child(url_edit)

	var key_edit := LineEdit.new()
	key_edit.secret = true
	key_edit.placeholder_text = "API Key (leave blank for local Ollama)"
	key_edit.text = str(cfg.get("api_key", ""))
	key_edit.text_changed.connect(func(t: String) -> void:
		var c := load_config()
		c["api_key"] = t.strip_edges()
		save_config(c)
	)
	p.add_child(key_edit)

	var model_edit := LineEdit.new()
	model_edit.placeholder_text = "Model (e.g. qwen2.5:7b, gpt-4o-mini)"
	model_edit.text = str(cfg.get("model", ""))
	model_edit.text_changed.connect(func(t: String) -> void:
		var c := load_config()
		c["model"] = t.strip_edges()
		save_config(c)
	)
	p.add_child(model_edit)

	var prompt_edit := TextEdit.new()
	prompt_edit.custom_minimum_size = Vector2(0, 80)
	prompt_edit.text = str(cfg.get("system_prompt", DEFAULT_SYSTEM_PROMPT))
	prompt_edit.text_changed.connect(func() -> void:
		var c := load_config()
		c["system_prompt"] = prompt_edit.text
		save_config(c)
	)
	p.add_child(prompt_edit)

	var reset_btn := Button.new()
	reset_btn.text = "Reset Prompt to Default"
	reset_btn.pressed.connect(func() -> void:
		prompt_edit.text = DEFAULT_SYSTEM_PROMPT
		var c := load_config()
		c["system_prompt"] = DEFAULT_SYSTEM_PROMPT
		save_config(c)
	)
	p.add_child(reset_btn)

	var status := Label.new()
	var test_btn := Button.new()
	test_btn.text = "Test Connection"
	test_btn.pressed.connect(func() -> void:
		status.text = "Testing..."
		var c := load_config()
		c["enabled"] = true
		save_config(c)
		request_line_live(p, "Marisa", "talk", "default", [], [], func(res: Dictionary) -> void:
			if is_instance_valid(status):
				status.text = "OK: " + str(res.get("line", "")) if bool(res.get("ok", false)) else "Failed (check URL/key/model)"
		)
	)
	p.add_child(test_btn)

	var log_test_btn := Button.new()
	log_test_btn.text = "Test Log Injection"
	log_test_btn.pressed.connect(func() -> void:
		var gs := _game_state()
		if gs == null:
			status.text = "GameState not found."
			return
		var c := load_config()
		if bool(c.get("enabled", false)):
			status.text = "Sending live line to log..."
			request_line_live(p, "marisa", "talk", "default", [], gs.log.slice(maxi(0, gs.log.size() - 5), gs.log.size()), func(res: Dictionary) -> void:
				var ok := bool(res.get("ok", false))
				var msg := format_line(gs.state, "marisa", str(res.get("line", ""))) if ok else "[LLM Test] Fallback line injected into game log."
				gs.message(msg)
				if is_instance_valid(status):
					status.text = ("Injected live: " if ok else "API offline, injected test: ") + msg
			)
		else:
			var test_msg := "[LLM Test] Log injection verified."
			gs.message(test_msg)
			status.text = "Injected into log: " + test_msg
	)
	p.add_child(log_test_btn)
	p.add_child(status)
