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

	print("LlmDialogue tests passed: %d / failed: %d" % [passed, failed])
	quit(1 if failed > 0 else 0)
