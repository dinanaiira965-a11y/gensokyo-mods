extends SceneTree
## Godot unit tests for csv_source.gd.

const CsvSource = preload("res://Mods/DialogueVariationGodot/tools/csv_source.gd")

const HEADER := "key,state,tags,unless,text_ja,text_en,text_ko,text_zh_CN,face,note,once,top,mods,night_invite"


static func _check(cond: bool, msg: String, errs: Array[String]) -> void:
	if not cond:
		errs.append(msg)


static func _make_tmp_dir(name: String) -> String:
	var p := OS.get_temp_dir().path_join("dv_godot_csv_%s_%d" % [name, Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(p)
	return p


static func _cleanup_dir(dir_path: String) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	for s in da.get_directories():
		_cleanup_dir(dir_path.path_join(s))
	for f in da.get_files():
		da.remove(f)
	DirAccess.remove_absolute(dir_path)


static func _write_file(path: String, content: PackedByteArray) -> void:
	var fa := FileAccess.open(path, FileAccess.WRITE)
	fa.store_buffer(content)
	fa.close()


static func run_tests() -> Dictionary:
	var errs: Array[String] = []
	var tmp := _make_tmp_dir("suite")

	var states_path := tmp.path_join("states.csv")
	_write_file(states_path, "name,tags\ndefault,\nlover,lover\nlover_high,lover;meter_high\n".to_utf8_buffer())
	var st_res := CsvSource.load_states_csv(states_path)
	_check(st_res["ok"], "states.csv should load: %s" % str(st_res.get("error", "")), errs)
	var states: Dictionary = st_res.get("states", {})

	# 1. BOM + CRLF + blank lines + RFC 4180 quoting + boolean defaults
	var csv_path := tmp.path_join("Marisa.csv")
	var bom := PackedByteArray([0xEF, 0xBB, 0xBF])
	var body := (
		"key,state,tags,unless,text_ja,text_en,text_ko,text_zh_CN,face,note,once,top,mods,night_invite\r\n" +
		"\r\n" +
		"talk,lover_high,horny,forced,\"やあ, \"\"{pc}\"\"\",\"Hey, \"\"{pc}\"\"\",\"안녕, \"\"{pc}\"\"\",\"你好, \"\"{pc}\"\"\",smile,note,,,,\r\n" +
		"\r\n"
	).to_utf8_buffer()
	var full_buf := PackedByteArray()
	full_buf.append_array(bom)
	full_buf.append_array(body)
	_write_file(csv_path, full_buf)

	var p1 := CsvSource.parse_character_csv(csv_path, states)
	_check(p1["ok"], "quoted BOM CRLF CSV should pass: %s" % str(p1.get("error", "")), errs)
	if p1["ok"]:
		_check(p1["character_id"] == "marisa", "character_id should be lowercased stem", errs)
		var rows: Array = p1["rows"]
		_check(rows.size() == 1, "expected 1 row", errs)
		var r: Dictionary = rows[0]
		_check(r["expanded_tags"] == ["lover", "meter_high", "horny"], "expanded_tags mismatch: %s" % str(r["expanded_tags"]), errs)
		_check(r["text_ja"] == "やあ, \"{pc}\"", "text_ja quote unescape failed", errs)
		_check(not r["once"] and not r["top"] and r["mods"] and not r["night_invite"], "boolean defaults wrong", errs)

	# 2. Reordered columns
	var cols := Array(HEADER.split(","))
	cols.reverse()
	var row_vals := {
		"key": "talk", "state": "default", "tags": "", "unless": "",
		"text_ja": "あ", "text_en": "a", "text_ko": "아", "text_zh_CN": "啊",
		"face": "", "note": "", "once": "true", "top": "false", "mods": "false", "night_invite": "true",
	}
	var reordered_cells: Array[String] = []
	for c in cols:
		reordered_cells.append(row_vals[c])
	_write_file(csv_path, (",".join(cols) + "\n" + ",".join(reordered_cells) + "\n").to_utf8_buffer())
	var p2 := CsvSource.parse_character_csv(csv_path, states)
	_check(p2["ok"], "reordered columns should pass", errs)
	if p2["ok"]:
		var r2: Dictionary = p2["rows"][0]
		_check(r2["once"] and not r2["top"] and not r2["mods"] and r2["night_invite"], "explicit booleans mismatch", errs)

	# 2b. Optional layer column
	_write_file(csv_path, (HEADER + ",layer\ntalk,default,,,a,b,c,d,neutral,note,false,false,true,false,speech\n").to_utf8_buffer())
	var p_layer := CsvSource.parse_character_csv(csv_path, states)
	_check(p_layer["ok"] and str(p_layer["rows"][0]["layer"]) == "speech", "optional layer column should parse", errs)
	_write_file(csv_path, (HEADER + ",layer\ntalk,default,,,a,b,c,d,neutral,note,false,false,true,false,bogus\n").to_utf8_buffer())
	_check(not CsvSource.parse_character_csv(csv_path, states)["ok"], "invalid layer must fail", errs)

	# 3. Unknown / missing columns, embedded newline, extra cells, invalid boolean, unknown state
	_write_file(csv_path, (HEADER + ",weight\ntalk,default,,,a,b,c,d,,,,,\n").to_utf8_buffer())
	_check(not CsvSource.parse_character_csv(csv_path, states)["ok"], "unknown column must fail", errs)

	_write_file(csv_path, (HEADER.replace(",night_invite", "") + "\ntalk,default,,,a,b,c,d,,,,,\n").to_utf8_buffer())
	_check(not CsvSource.parse_character_csv(csv_path, states)["ok"], "missing column must fail", errs)

	_write_file(csv_path, (HEADER + "\ntalk,default,,,\"line1\nline2\",b,c,d,,,,,,\n").to_utf8_buffer())
	_check(not CsvSource.parse_character_csv(csv_path, states)["ok"], "embedded newline must fail", errs)

	_write_file(csv_path, (HEADER + "\ntalk,default,,,a,b,c,d,,,,,,,extra\n").to_utf8_buffer())
	_check(not CsvSource.parse_character_csv(csv_path, states)["ok"], "extra cell must fail", errs)

	_write_file(csv_path, (HEADER + "\ntalk,default,,,a,b,c,d,,,yes,,,\n").to_utf8_buffer())
	_check(not CsvSource.parse_character_csv(csv_path, states)["ok"], "invalid boolean must fail", errs)

	_write_file(csv_path, (HEADER + "\ntalk,unknown_state,,,a,b,c,d,,,,,,\n").to_utf8_buffer())
	_check(not CsvSource.parse_character_csv(csv_path, states)["ok"], "unknown state must fail", errs)

	# 4. Dev mode allows missing translations with warnings
	_write_file(csv_path, (HEADER + "\ntalk,default,,,あ,,,,,,,,,\n").to_utf8_buffer())
	_check(not CsvSource.parse_character_csv(csv_path, states, false)["ok"], "release mode must reject missing translation", errs)
	var p_dev := CsvSource.parse_character_csv(csv_path, states, true)
	_check(p_dev["ok"] and (p_dev["warnings"] as Array).size() == 3, "dev mode should warn on 3 missing translations", errs)

	# 5. states.csv checks
	var bad_st := tmp.path_join("bad_states.csv")
	_write_file(bad_st, "id,tags\ndefault,\n".to_utf8_buffer())
	_check(not CsvSource.load_states_csv(bad_st)["ok"], "bad states header must fail", errs)
	_write_file(bad_st, "name,tags\nBadCase,lover\ndefault,\n".to_utf8_buffer())
	_check(not CsvSource.load_states_csv(bad_st)["ok"], "uppercase state name must fail", errs)
	_write_file(bad_st, "name,tags\ndefault,lover\n".to_utf8_buffer())
	_check(not CsvSource.load_states_csv(bad_st)["ok"], "non-empty default state must fail", errs)

	_cleanup_dir(tmp)
	return {"ok": errs.is_empty(), "errors": errs, "tests": 5}


func _init() -> void:
	var res := run_tests()
	if not res["ok"]:
		for e in res["errors"]:
			printerr("FAIL [test_csv_source]: %s" % str(e))
		quit(1)
		return
	print("PASS [test_csv_source] (%d groups)" % int(res["tests"]))
	quit(0)
