extends SceneTree
## Godot unit tests for pck_writer.gd using Godot's built-in PCKPacker.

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
	var tmp := OS.get_temp_dir().path_join("dv_godot_pck_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(tmp)

	var files_a := {
		"res://data/characters/marisa.json": "{\"id\":\"marisa\"}".to_utf8_buffer(),
		"res://dialogue_variation/manifest.json": "{\"mod_id\":\"dialogue_variation\"}".to_utf8_buffer(),
		"data/i18n/en/characters/marisa.json": "{\"a\":\"b\"}".to_utf8_buffer(),
	}
	var files_b := {
		"data/i18n/en/characters/marisa.json": "{\"a\":\"b\"}".to_utf8_buffer(),
		"res://dialogue_variation/manifest.json": "{\"mod_id\":\"dialogue_variation\"}".to_utf8_buffer(),
		"res://data/characters/marisa.json": "{\"id\":\"marisa\"}".to_utf8_buffer(),
	}

	var pck_a := tmp.path_join("a.pck")
	var pck_b := tmp.path_join("b.pck")
	var wa := PckWriter.write_pck(pck_a, files_a)
	var wb := PckWriter.write_pck(pck_b, files_b)
	_check(wa["ok"] and wb["ok"], "write_pck should succeed", errs)
	if wa["ok"] and wb["ok"]:
		var ba := FileAccess.get_file_as_bytes(pck_a)
		var bb := FileAccess.get_file_as_bytes(pck_b)
		_check(ba == bb, "PCKPacker output must be byte-identical regardless of input key order", errs)

		var rd := PckWriter.read_pck(pck_a)
		_check(rd["ok"], "read_pck failed: %s" % str(rd.get("error", "")), errs)
		if rd["ok"]:
			var entries: Dictionary = rd["entries"]
			_check(entries.size() == 3, "expected 3 entries in PCK", errs)
			_check((entries["res://data/characters/marisa.json"] as PackedByteArray).get_string_from_utf8() == "{\"id\":\"marisa\"}", "marisa.json payload mismatch", errs)
			_check((entries["res://data/i18n/en/characters/marisa.json"] as PackedByteArray).get_string_from_utf8() == "{\"a\":\"b\"}", "i18n payload mismatch", errs)

	# Reject project.binary, scripts, and path traversal
	_check(not PckWriter.write_pck(tmp.path_join("bad1.pck"), {"res://project.binary": "x"})["ok"], "must reject project.binary", errs)
	_check(not PckWriter.write_pck(tmp.path_join("bad2.pck"), {"res://scripts/hook.gd": "x"})["ok"], "must reject .gd scripts", errs)
	_check(not PckWriter.write_pck(tmp.path_join("bad3.pck"), {"res://../escape.json": "{}"})["ok"], "must reject path traversal", errs)

	_cleanup_dir(tmp)
	return {"ok": errs.is_empty(), "errors": errs, "tests": 2}


func _init() -> void:
	var res := run_tests()
	if not res["ok"]:
		for e in res["errors"]:
			printerr("FAIL [test_pck_writer]: %s" % str(e))
		quit(1)
		return
	print("PASS [test_pck_writer] (%d groups)" % int(res["tests"]))
	quit(0)
