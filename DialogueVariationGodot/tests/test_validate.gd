extends SceneTree
## Godot unit tests for validate.gd.

const Validator = preload("res://Mods/DialogueVariationGodot/tools/validate.gd")


static func _check(cond: bool, msg: String, errs: Array[String]) -> void:
	if not cond:
		errs.append(msg)


static func _row(overrides: Dictionary = {}) -> Dictionary:
	var base := {
		"line_number": 2,
		"key": "talk",
		"state": "lover",
		"tags": [],
		"expanded_tags": ["lover"],
		"unless": [],
		"text_ja": "新しいセリフ{pc}",
		"text_en": "New line {pc}",
		"text_ko": "새 대사 {pc}",
		"text_zh_CN": "新台词 {pc}",
		"face": "",
		"note": "note",
		"once": false,
		"top": false,
		"mods": true,
		"night_invite": false,
	}
	for k in overrides.keys():
		base[k] = overrides[k]
	return base


static func _cleanup_dir(dir_path: String) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	for s in da.get_directories():
		_cleanup_dir(dir_path.path_join(s))
	for f in da.get_files():
		da.remove(f)
	DirAccess.remove_absolute(dir_path)


static func run_tests() -> Dictionary:
	var errs: Array[String] = []
	var mod_root := ProjectSettings.globalize_path("res://Mods/DialogueVariationGodot")
	var fix_base := mod_root.path_join("tests/fixtures/base")

	var ctx_res := Validator.load_base_context(fix_base, mod_root)
	_check(ctx_res["ok"], "load_base_context failed: %s" % str(ctx_res.get("error", "")), errs)
	var ctx: Dictionary = ctx_res["ctx"]
	var base_char: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(fix_base.path_join("data/characters/marisa.json")))
	var base_i18n := {}
	for loc in Validator.RELEASE_LOCALES:
		base_i18n[loc] = JSON.parse_string(FileAccess.get_file_as_string(fix_base.path_join("data/i18n/%s/characters/marisa.json" % loc)))

	_check(Validator.validate_character_rows("marisa", [_row()], base_char, base_i18n, ctx)["ok"], "valid row should pass", errs)
	_check(not Validator.validate_character_rows("marisa", [_row({"key": "bad_key"})], base_char, base_i18n, ctx)["ok"], "unknown key must fail", errs)
	_check(not Validator.validate_character_rows("marisa", [_row({"expanded_tags": ["bad_tag"]})], base_char, base_i18n, ctx)["ok"], "unknown tag must fail", errs)
	_check(not Validator.validate_character_rows("marisa", [_row({"unless": ["bad_unless"]})], base_char, base_i18n, ctx)["ok"], "unknown unless must fail", errs)
	_check(not Validator.validate_character_rows("marisa", [_row({"expanded_tags": ["lover", "hate"]})], base_char, base_i18n, ctx)["ok"], "exclusive relation tags must fail", errs)
	_check(not Validator.validate_character_rows("marisa", [_row({"expanded_tags": [], "top": true})], base_char, base_i18n, ctx)["ok"], "top=true with empty tags must fail", errs)
	_check(not Validator.validate_character_rows("marisa", [_row({"face": "bad_face"})], base_char, base_i18n, ctx)["ok"], "unknown face must fail", errs)
	_check(not Validator.validate_character_rows("marisa", [_row({"text_en": "No placeholder"})], base_char, base_i18n, ctx)["ok"], "placeholder mismatch must fail", errs)
	_check(not Validator.validate_character_rows("marisa", [_row({"text_ja": "{name}「よっ」", "text_en": "{name}「Diff」", "text_ko": "{name}「여어」", "text_zh_CN": "{name}「哟」"})], base_char, base_i18n, ctx)["ok"], "base i18n conflict must fail", errs)

	var merged_shadow := base_char.duplicate(true)
	(merged_shadow["lines"]["talk"] as Array).append({"tags": ["lover"], "text": "shadow"})
	_check(not Validator.validate_merged_character("marisa", base_char, merged_shadow, base_i18n, base_i18n, ctx)["ok"], "shadowed entry must fail", errs)

	var merged_drop := base_char.duplicate(true)
	(merged_drop["lines"]["talk"] as Array).pop_front()
	_check(not Validator.validate_merged_character("marisa", base_char, merged_drop, base_i18n, base_i18n, ctx)["ok"], "removed base entry must fail", errs)

	var violations := Validator.scan_no_llm_references(mod_root)
	_check(violations.is_empty(), "no-LLM/Godot-only scan on mod root should have 0 violations, got: %s" % str(violations), errs)

	var tmp := OS.get_temp_dir().path_join("dv_godot_scan_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(tmp.path_join("tools"))
	var fa := FileAccess.open(tmp.path_join("tools/bad.gd"), FileAccess.WRITE)
	fa.store_string("# " + "import " + "llm" + "_" + "debug\n")
	fa.close()
	_check(not Validator.scan_no_llm_references(tmp).is_empty(), "scanner must catch forbidden reference", errs)
	_cleanup_dir(tmp)

	return {"ok": errs.is_empty(), "errors": errs, "tests": 4}


func _init() -> void:
	var res := run_tests()
	if not res["ok"]:
		for e in res["errors"]:
			printerr("FAIL [test_validate]: %s" % str(e))
		quit(1)
		return
	print("PASS [test_validate] (%d groups)" % int(res["tests"]))
	quit(0)
