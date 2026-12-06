extends SceneTree
## Godot unit and integration tests for build.gd.

const Builder = preload("res://Mods/DialogueVariationGodot/tools/build.gd")
const PatchChain = preload("res://Mods/DialogueVariationGodot/tools/patch_chain.gd")
const PckWriter = preload("res://Mods/DialogueVariationGodot/tools/pck_writer.gd")


static func _check(cond: bool, msg: String, errs: Array[String]) -> void:
	if not cond:
		errs.append(msg)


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
	var fix_src := mod_root.path_join("tests/fixtures/src")

	# 1. Merge unit test: string -> array conversion + grouping + distinct note join
	var base_char: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(fix_base.path_join("data/characters/marisa.json")))
	var base_i18n := {}
	for loc in ["en", "ko", "zh_CN"]:
		base_i18n[loc] = JSON.parse_string(FileAccess.get_file_as_string(fix_base.path_join("data/i18n/%s/characters/marisa.json" % loc)))

	var rows := [
		{"line_number": 2, "key": "talk", "state": "lover", "tags": [], "expanded_tags": ["lover"], "unless": [], "text_ja": "一", "text_en": "One", "text_ko": "하나", "text_zh_CN": "一", "face": "", "note": "n1", "once": false, "top": false, "mods": true, "night_invite": false},
		{"line_number": 3, "key": "talk", "state": "lover", "tags": [], "expanded_tags": ["lover"], "unless": [], "text_ja": "二", "text_en": "Two", "text_ko": "둘", "text_zh_CN": "二", "face": "", "note": "n2", "once": false, "top": false, "mods": true, "night_invite": false},
		{"line_number": 4, "key": "thrust", "state": "lover_high", "tags": [], "expanded_tags": ["lover", "meter_high"], "unless": [], "text_ja": "三", "text_en": "Three", "text_ko": "셋", "text_zh_CN": "三", "face": "", "note": "note A", "once": false, "top": false, "mods": true, "night_invite": false},
		{"line_number": 5, "key": "thrust", "state": "lover_high", "tags": [], "expanded_tags": ["lover", "meter_high"], "unless": [], "text_ja": "四", "text_en": "Four", "text_ko": "넷", "text_zh_CN": "四", "face": "", "note": "note A", "once": false, "top": false, "mods": true, "night_invite": false},
		{"line_number": 6, "key": "thrust", "state": "lover_high", "tags": [], "expanded_tags": ["lover", "meter_high"], "unless": [], "text_ja": "五", "text_en": "Five", "text_ko": "다섯", "text_zh_CN": "五", "face": "", "note": "note B", "once": false, "top": false, "mods": true, "night_invite": false},
	]
	var m_res := Builder.merge_character("marisa", rows, base_char, base_i18n)
	_check(m_res["ok"], "merge_character failed: %s" % str(m_res.get("error", "")), errs)
	if m_res["ok"]:
		var mc: Dictionary = m_res["merged_char"]
		var talk_lover: Dictionary = mc["lines"]["talk"][1]
		_check(talk_lover["text"] == ["{name}「おう、{pc}」", "一", "二"], "string -> array merge mismatch", errs)
		var new_thrust: Dictionary = mc["lines"]["thrust"][-1]
		_check(new_thrust["tags"] == ["lover", "meter_high"], "new entry tags mismatch", errs)
		_check(new_thrust["text"] == ["三", "四", "五"], "new entry text mismatch", errs)
		_check(new_thrust["note"] == "note A\nnote B", "note join mismatch", errs)
		_check(not new_thrust.has("unless"), "empty unless must be omitted", errs)

	# 2. Ambiguous base match rejected
	var ambig_base := {"id": "marisa", "lines": {"talk": [{"tags": ["lover"], "text": "a"}, {"tags": ["lover"], "text": "b"}]}}
	var ambig_rows := [{"line_number": 2, "key": "talk", "state": "lover", "tags": [], "expanded_tags": ["lover"], "unless": [], "text_ja": "c", "text_en": "c", "text_ko": "c", "text_zh_CN": "c", "face": "", "note": "", "once": false, "top": false, "mods": true, "night_invite": false}]
	_check(not Builder.merge_character("marisa", ambig_rows, ambig_base, {"en": {}, "ko": {}, "zh_CN": {}})["ok"], "ambiguous base entry must fail", errs)

	# 3. Full integration build + Marisa prototype + determinism + --no-patch-chain + Godot load_resource_pack
	var tmp := OS.get_temp_dir().path_join("dv_godot_build_%d" % Time.get_ticks_usec())
	var out_m := tmp.path_join("marisa_only")
	var rm := Builder.run_build({
		"base_dir": fix_base,
		"src_dir": fix_src,
		"out_dir": out_m,
		"mod_root": mod_root,
		"characters": ["marisa"] as Array[String],
	})
	_check(rm["ok"], "Marisa prototype build failed: %s" % str(rm.get("error", "")), errs)
	if rm["ok"]:
		_check(rm["characters"] == ["marisa"], "expected marisa only", errs)
		_check(str(rm["patch_chain_pck"]).get_file() == "%s1.07.5-1.07.5.1.pck" % PatchChain.PATCH_PREFIX, "unexpected patch-chain filename", errs)
		var canon := PckWriter.read_pck(out_m.path_join("heroine_states_marisa.pck"))
		_check(canon["ok"] and (canon["entries"] as Dictionary).size() == 5, "canonical PCK should contain 5 files", errs)

	var out1 := tmp.path_join("full1")
	var out2 := tmp.path_join("full2")
	var r1 := Builder.run_build({"base_dir": fix_base, "src_dir": fix_src, "out_dir": out1, "mod_root": mod_root})
	var r2 := Builder.run_build({"base_dir": fix_base, "src_dir": fix_src, "out_dir": out2, "mod_root": mod_root})
	_check(r1["ok"] and r2["ok"], "full fixture builds failed", errs)
	if r1["ok"] and r2["ok"]:
		var b1 := FileAccess.get_file_as_bytes(out1.path_join("%s1.07.5-1.07.5.1.pck" % PatchChain.PATCH_PREFIX))
		var b2 := FileAccess.get_file_as_bytes(out2.path_join("%s1.07.5-1.07.5.1.pck" % PatchChain.PATCH_PREFIX))
		_check(b1 == b2, "patch-chain PCK must be byte-identical across builds", errs)

	var out_np := tmp.path_join("no_patch")
	var r_np := Builder.run_build({"base_dir": fix_base, "src_dir": fix_src, "out_dir": out_np, "mod_root": mod_root, "no_patch_chain": true})
	_check(r_np["ok"] and str(r_np["patch_chain_pck"]).is_empty(), "--no-patch-chain should suppress patch bundle", errs)
	_check(not FileAccess.file_exists(out_np.path_join("%s1.07.5-1.07.5.1.pck" % PatchChain.PATCH_PREFIX)), "patch bundle file must not exist", errs)

	_cleanup_dir(tmp)
	return {"ok": errs.is_empty(), "errors": errs, "tests": 3}


func _init() -> void:
	var res := run_tests()
	if not res["ok"]:
		for e in res["errors"]:
			printerr("FAIL [test_build]: %s" % str(e))
		quit(1)
		return
	print("PASS [test_build] (%d groups)" % int(res["tests"]))
	quit(0)
