extends SceneTree

const LlmDialogue = preload("res://Mods/LlmDialogue/src/llm_dialogue.gd")


func _init() -> void:
	var passed := 0
	var failed := 0

	# 1. Default config
	var cfg := LlmDialogue.default_config()
	if cfg["enabled"] == false and str(cfg["api_url"]).ends_with("/chat/completions"):
		passed += 1
	else:
		printerr("FAIL: default_config")
		failed += 1

	# 2. High-signal tag filtering (caps at 2)
	var filtered := LlmDialogue.filter_high_signal_tags(["morning", "alone", "creampied", "cum_many", "jealous_now"])
	if filtered == ["creampied", "cum_many"]:
		passed += 1
	else:
		printerr("FAIL: filter_high_signal_tags got ", filtered)
		failed += 1

	# 3. Payload builder
	var payload := LlmDialogue.build_payload(cfg, "Marisa", "talk", "lover", ["creampied"], ["Line 1", "Line 2"])
	if payload["messages"].size() == 2 and str(payload["messages"][1]["content"]).contains("creampied"):
		passed += 1
	else:
		printerr("FAIL: build_payload")
		failed += 1

	# 4. Parse OpenAI-compatible JSON response
	var raw := JSON.stringify({"choices": [{"message": {"content": "```json\n{\"line\": \"{name}「Hey {pc}!」\", \"face\": \"happy\"}\n```"}}]})
	var parsed := LlmDialogue.parse_llm_response(raw)
	if bool(parsed.get("ok", false)) and parsed["line"] == "{name}「Hey {pc}!」" and parsed["face"] == "happy":
		passed += 1
	else:
		printerr("FAIL: parse_llm_response got ", parsed)
		failed += 1

	# 5. Cache priority (cache_first: true vs false) & saved cache hit
	LlmDialogue.save_generated_dv("marisa", "talk", "default", ["creampied"], "{name}「Cached test」", "blush", "test-model")
	var cfg_on := LlmDialogue.default_config()
	cfg_on["enabled"] = true
	cfg_on["cache_first"] = true
	var hit := LlmDialogue.get_cached_entry(null, "marisa", "talk", ["creampied"], cfg_on)
	cfg_on["cache_first"] = false
	var miss := LlmDialogue.get_cached_entry(null, "marisa", "talk", ["creampied"], cfg_on)
	if hit.get("text", []) == ["{name}「Cached test」"] and hit.get("face", "") == "blush" and miss.is_empty():
		passed += 1
	else:
		printerr("FAIL: cache priority got hit=", hit, " miss=", miss)
		failed += 1

	# 6. Context & Voice in payload
	var ctx_payload := LlmDialogue.build_payload(cfg, "marisa", "thoughts", "lover", [], [], {"location": "bedroom", "slot": "night", "affection": 80, "mood": 65, "arousal": 40})
	var ctx_msg := str(ctx_payload["messages"][1]["content"])
	if ctx_msg.contains("Location: bedroom") and ctx_msg.contains("Casual, energetic"):
		passed += 1
	else:
		printerr("FAIL: context payload missing expected fields")
		failed += 1

	print("LlmDialogue tests passed: %d / failed: %d" % [passed, failed])
	quit(1 if failed > 0 else 0)
