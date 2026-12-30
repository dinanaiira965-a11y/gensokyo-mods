extends SceneTree
## Headless Godot build tool for DevParts mod (.pck with state/CSV-driven dialogue + anchor-verified script hooks).

const PckWriter = preload("res://Mods/DialogueVariationGodot/tools/pck_writer.gd")
const GdcCompiler = preload("res://Mods/DialogueVariationGodot/tools/gdc_compiler.gd")

const MOD_ROOT := "res://Mods/DevParts"
const MOD_META := MOD_ROOT + "/mod.json"
const SRC_DEV_PARTS := MOD_ROOT + "/src/dev_parts.gd"
const SRC_DEV_LOG := MOD_ROOT + "/src/dev_log.gd"
const CHAR_DIR := MOD_ROOT + "/src/characters"
const DIALOGUE_RES_PATH := "res://data/dev_parts_dialogue.json"

const CHAR_CSVS := {
	"marisa": "Marisa.csv",
	"reimu": "Reimu.csv",
	"sakuya": "Sakuya.csv",
	"sanae": "Sanae.csv",
}

const VALID_CONTEXTS := ["scene", "nonsex", "gather", "oblivious_mc", "oblivious_rival", "little_act", "bystander"]
const VALID_STATES := ["default", "lover", "pc_lover_by_rival", "rival_lover_by_pc", "coerced", "drunk", "with_rival"]
const VALID_PARTS := ["breast", "mouth", "ass", "clit", "vagina", "*"]
const VALID_TIERS := ["low", "mid", "high", "forced", "*"]
const VALID_COMPARES := ["ahead", "behind", "even", "*"]


static func collect_files() -> Dictionary:
	var meta_text := FileAccess.get_file_as_string(MOD_META)
	var meta: Variant = JSON.parse_string(meta_text)
	if typeof(meta) != TYPE_DICTIONARY:
		return {"ok": false, "error": "invalid mod.json"}
	var dp_bytes := FileAccess.get_file_as_bytes(SRC_DEV_PARTS)
	if dp_bytes.is_empty():
		return {"ok": false, "error": "missing " + SRC_DEV_PARTS}
	var log_bytes := FileAccess.get_file_as_bytes(SRC_DEV_LOG)
	if log_bytes.is_empty():
		return {"ok": false, "error": "missing " + SRC_DEV_LOG}
	var compiled := _compile_csvs()
	if not bool(compiled.get("ok", false)):
		return compiled
	var files := {
		"res://scripts/dev_parts.gd": dp_bytes,
		SRC_DEV_LOG: log_bytes,
		DIALOGUE_RES_PATH: JSON.stringify(compiled["data"], "\t").to_utf8_buffer(),
	}
	var patch_paths := [
		"res://scripts/state.gd",
		"res://scripts/scene_sex.gd",
		"res://scripts/scene_sex_options.gd",
		"res://scripts/ui/overlays/heroine_page.gd",
		"res://scripts/commands.gd",
		"res://scripts/rival.gd",
		"res://scripts/events_rumor.gd",
		"res://scripts/ui/main.gd",
		"res://scripts/behavior.gd",
		"res://scripts/clock.gd",
		"res://scripts/new_game.gd",
		"res://scripts/ui/overlays/title.gd",
		"res://scripts/ui/overlays/setting_tabs.gd",
	]
	for res_path in patch_paths:
		var src := _read_base_script(res_path)
		if src.is_empty():
			return {"ok": false, "error": "missing base script " + res_path}
		var res := {}
		match res_path:
			"res://scripts/state.gd":
				res = _patch_state(src)
			"res://scripts/scene_sex.gd":
				res = _patch_scene_sex(src)
			"res://scripts/scene_sex_options.gd":
				res = _patch_scene_sex_options(src)
			"res://scripts/ui/overlays/heroine_page.gd":
				res = _patch_heroine_page(src)
			"res://scripts/commands.gd":
				res = _patch_commands(src)
			"res://scripts/rival.gd":
				res = _patch_rival(src)
			"res://scripts/events_rumor.gd":
				res = _patch_events_rumor(src)
			"res://scripts/ui/main.gd":
				res = _patch_main(src)
			"res://scripts/behavior.gd":
				res = _patch_behavior(src)
			"res://scripts/clock.gd":
				res = _patch_clock(src)
			"res://scripts/new_game.gd":
				res = _patch_new_game(src)
			"res://scripts/ui/overlays/title.gd":
				res = _patch_title(src)
			"res://scripts/ui/overlays/setting_tabs.gd":
				res = _patch_setting_tabs(src)
		if not bool(res.get("ok", false)):
			return {"ok": false, "error": "%s: %s" % [res_path, res.get("error", "patch failed")]}
		var with_preload := _inject_preload(str(res["text"]))
		if not bool(with_preload.get("ok", false)):
			return {"ok": false, "error": "%s: %s" % [res_path, with_preload.get("error", "preload inject failed")]}
		files[res_path] = str(with_preload["text"]).to_utf8_buffer()
	return {"ok": true, "meta": meta, "rows": compiled["rows"], "files": files}


func _init() -> void:
	var opts := _parse_args(OS.get_cmdline_user_args())
	var validate_only := bool(opts["validate_only"])
	var collected := collect_files()
	if not bool(collected.get("ok", false)):
		printerr("BUILD FAILED: ", collected.get("error", "collect_files failed"))
		quit(1)
		return
	var meta: Dictionary = collected["meta"]
	var files: Dictionary = collected["files"]
	print("Validated DevParts: ", collected["rows"], " dialogue rows + ", files.size() - 1, " scripts ready")
	if validate_only:
		quit(0)
		return

	var patch_from: String = str(opts["patch_from"])
	if patch_from.is_empty():
		patch_from = str((meta as Dictionary).get("default_patch_from", "1.07.8"))
	var patch_to: String = str(opts["patch_to"])
	if patch_to.is_empty():
		patch_to = str((meta as Dictionary).get("default_patch_to", "1.07.9"))

	var prefix: String = str((meta as Dictionary).get("patch_prefix", "ふしだら幻想郷_patch_"))
	var out_dir: String = str(opts["out"])
	if not out_dir.is_absolute_path() and not out_dir.begins_with("res://"):
		out_dir = MOD_ROOT.path_join(out_dir)

	var abs_out := ProjectSettings.globalize_path(out_dir)
	DirAccess.make_dir_recursive_absolute(abs_out)
	var gdc_res := GdcCompiler.compile_scripts(files, abs_out)
	if not bool(gdc_res.get("ok", false)):
		printerr("BUILD FAILED (GDC): ", gdc_res.get("error", "compile failed"))
		quit(1)
		return
	print("Compiled ", gdc_res["count"], " scripts to .gdc (bytecode ", GdcCompiler.BYTECODE_REV, ")")
	var pck_name := "%s%s-%s.pck" % [prefix, patch_from, patch_to]
	var pck_path := abs_out.path_join(pck_name)

	var wr := PckWriter.write_pck(pck_path, files, false)
	if not bool(wr.get("ok", false)):
		printerr("BUILD FAILED: ", wr.get("error", "write_pck failed"))
		quit(1)
		return

	print("Built DevParts PCK: ", pck_path)
	quit(0)


static func _read_base_script(res_path: String) -> String:
	return FileAccess.get_file_as_string(res_path)


static func _compile_csvs() -> Dictionary:
	var out := {}
	var total_rows := 0
	for cid in CHAR_CSVS.keys():
		var fn: String = CHAR_CSVS[cid]
		var csv_path := CHAR_DIR.path_join(fn)
		var parsed := _parse_csv(csv_path)
		if not bool(parsed.get("ok", false)):
			return {"ok": false, "error": "%s: %s" % [fn, parsed.get("error", "parse error")]}
		var rows: Array = parsed["rows"]
		var char_map := {}
		for idx in range(rows.size()):
			var row: Dictionary = rows[idx]
			var line_no := idx + 2
			var ctx := str(row.get("context", "")).strip_edges()
			var st := str(row.get("state", "")).strip_edges()
			var part := str(row.get("part", "")).strip_edges()
			var tier := str(row.get("tier", "")).strip_edges()
			var compare := str(row.get("compare", "")).strip_edges()
			if compare.is_empty():
				compare = "*"
			var ja := str(row.get("text_ja", ""))
			var en := str(row.get("text_en", ""))
			var ko := str(row.get("text_ko", ""))
			var zh := str(row.get("text_zh_CN", ""))
			if not VALID_CONTEXTS.has(ctx):
				return {"ok": false, "error": "%s line %d: invalid context '%s'" % [fn, line_no, ctx]}
			if not VALID_STATES.has(st):
				return {"ok": false, "error": "%s line %d: invalid state '%s'" % [fn, line_no, st]}
			if not VALID_PARTS.has(part):
				return {"ok": false, "error": "%s line %d: invalid part '%s'" % [fn, line_no, part]}
			if not VALID_TIERS.has(tier):
				return {"ok": false, "error": "%s line %d: invalid tier '%s'" % [fn, line_no, tier]}
			if not VALID_COMPARES.has(compare):
				return {"ok": false, "error": "%s line %d: invalid compare '%s'" % [fn, line_no, compare]}
			if ja.strip_edges().is_empty() or en.strip_edges().is_empty():
				return {"ok": false, "error": "%s line %d: text_ja and text_en must be non-empty" % [fn, line_no]}
			if not char_map.has(ctx):
				char_map[ctx] = {}
			var k := "%s|%s|%s|%s" % [st, part, tier, compare]
			if not (char_map[ctx] as Dictionary).has(k):
				char_map[ctx][k] = []
			(char_map[ctx][k] as Array).append({
				"ja": ja,
				"en": en,
				"ko": ko if not ko.is_empty() else en,
				"zh_CN": zh if not zh.is_empty() else en,
			})
			total_rows += 1
		out[cid] = char_map
	return {"ok": true, "data": out, "rows": total_rows}


static func _parse_csv(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "cannot open " + path}
	var headers := f.get_csv_line()
	if headers.is_empty():
		return {"ok": false, "error": "empty CSV header"}
	var rows: Array = []
	while not f.eof_reached():
		var cols := f.get_csv_line()
		if cols.size() == 1 and str(cols[0]).is_empty():
			continue
		if cols.size() != headers.size():
			return {"ok": false, "error": "column count mismatch (%d vs %d)" % [cols.size(), headers.size()]}
		var row := {}
		for i in range(headers.size()):
			row[str(headers[i]).strip_edges()] = str(cols[i])
		rows.append(row)
	return {"ok": true, "rows": rows}


static func _patch_main(src: String) -> Dictionary:
	var anchor := "func _refresh_now() -> void:\n\tvar s: State = GameState.state"
	var inject := anchor + "\n\tDevParts.install_touch_scroll(self)\n\tDevParts.update_open_room_cg(self, s)"
	return _replace_once(src, anchor, inject, "main._refresh_now open_room_cg")


static func _patch_behavior(src: String) -> Dictionary:
	var r := _replace_once(
		src,
		"\tmsgs.append_array(Rival.step(state, passive)[\"messages\"])",
		"\tmsgs.append_array(DevParts.run_rival_steps(state, passive))",
		"behavior.run_rival_steps"
	)
	if not bool(r["ok"]):
		return r
	return _replace_once(
		r["text"],
		"\tfor id in state.heroine_ids():\n\t\tmsgs.append_array(heroine_step(state, id, passive))",
		"\tfor id in state.heroine_ids():\n\t\tmsgs.append_array(heroine_step(state, id, passive))\n\t\tmsgs.append_array(DevParts.maybe_little_act(state, id, passive))",
		"behavior.maybe_little_act"
	)


static func _patch_clock(src: String) -> Dictionary:
	return _replace_once(
		src,
		"\t\tmsgs.append_array(Behavior.npc_turn(state, passive))\n\tstate.pc.erase(\"walked\")",
		"\t\tmsgs.append_array(Behavior.npc_turn(state, passive))\n\tmsgs.append_array(DevParts.extra_rival_turn(state, passive))\n\tstate.pc.erase(\"walked\")",
		"clock.extra_rival_turn"
	)


static func _patch_new_game(src: String) -> Dictionary:
	var r := _replace_once(
		src,
		"const DROPPED_RIVAL_KEYS:= [\"favorite_start\", \"master_key\"]",
		"const DROPPED_RIVAL_KEYS:= [\"favorite_start\", \"master_key\", \"rival_activity\"]",
		"new_game.dropped_rival_keys"
	)
	if not bool(r["ok"]):
		return r
	r = _replace_once(
		r["text"],
		"\t\t\t\"cum_speed\": cs_def,\n\t\t},",
		"\t\t\t\"cum_speed\": cs_def,\n\t\t\t\"extra_turns\": \"2\",\n\t\t\t\"extra_turns_enabled\": false,\n\t\t},",
		"new_game.defaults extra_turns"
	)
	if not bool(r["ok"]):
		return r
	r = _replace_once(
		r["text"],
		"\"rival\": [\"name\", \"power\", \"size\", \"cum_speed\", \"personality\", \"intelligence\", \"favorite\", \"natural_ntr\", \"night_raid\", \"ply_drink\", \"blackmail\", \"womanizer\", \"lend_demand\", \"lend_demand_rate\", \"ntr_hobby\", \"assault\"]",
		"\"rival\": [\"name\", \"power\", \"size\", \"cum_speed\", \"personality\", \"intelligence\", \"favorite\", \"natural_ntr\", \"night_raid\", \"ply_drink\", \"blackmail\", \"womanizer\", \"lend_demand\", \"lend_demand_rate\", \"ntr_hobby\", \"assault\", \"extra_turns\", \"extra_turns_enabled\"]",
		"new_game.in_game_keys"
	)
	if not bool(r["ok"]):
		return r
	r = _replace_once(
		r["text"],
		"\tif rv_s.has(\"natural_ntr\"):\n\t\trv[\"natural_ntr\"] = bool(rv_s[\"natural_ntr\"])",
		"\tif rv_s.has(\"natural_ntr\"):\n\t\trv[\"natural_ntr\"] = bool(rv_s[\"natural_ntr\"])\n\tif rv_s.has(\"extra_turns\"):\n\t\trv[\"extra_turns\"] = clampi(int(rv_s[\"extra_turns\"]), 2, 5)\n\tif rv_s.has(\"extra_turns_enabled\"):\n\t\trv[\"extra_turns_enabled\"] = bool(rv_s[\"extra_turns_enabled\"])",
		"new_game.apply_in_game extra_turns"
	)
	if not bool(r["ok"]):
		return r
	r = _replace_once(
		r["text"],
		"\tvar d:= { \"pc\": { }, \"rival\": { }, \"space\": { \"judge\": state.judge_mode() }, \"heroines\": { } }",
		"\tDevParts.ensure_extra_turns(state)\n\tvar d:= { \"pc\": { }, \"rival\": { }, \"space\": { \"judge\": state.judge_mode() }, \"heroines\": { } }",
		"new_game.settings_from_state extra_turns"
	)
	if not bool(r["ok"]):
		return r
	r = _replace_once(
		r["text"],
		"\"personality\": \"性格\", \"intelligence\": \"知性\", \"favorite\": \"本命\", \"natural_ntr\": \"自然発生NTR\"",
		"\"personality\": \"性格\", \"intelligence\": \"知性\", \"favorite\": \"本命\", \"extra_turns\": \"追加行動\", \"extra_turns_enabled\": \"追加行動を使う\", \"natural_ntr\": \"自然発生NTR\"",
		"new_game.changes label"
	)
	if not bool(r["ok"]):
		return r
	r = _replace_once(
		r["text"],
		"\t\t\t\telif FLAG_KEYS.has(k):\n\t\t\t\t\tbefore = I18n.t(\"オン\") if bool(before) else I18n.t(\"オフ\")\n\t\t\t\t\tafter = I18n.t(\"オン\") if bool(after) else I18n.t(\"オフ\")\n\t\t\t\tout.append(",
		"\t\t\t\telif FLAG_KEYS.has(k):\n\t\t\t\t\tbefore = I18n.t(\"オン\") if bool(before) else I18n.t(\"オフ\")\n\t\t\t\t\tafter = I18n.t(\"オン\") if bool(after) else I18n.t(\"オフ\")\n\t\t\t\telif k == \"extra_turns\":\n\t\t\t\t\tvar et: = {\"2\": I18n.t(\"標準（2回）\"), \"3\": I18n.t(\"3回\"), \"4\": I18n.t(\"4回\"), \"5\": I18n.t(\"5回\")}\n\t\t\t\t\tbefore = et.get(str(before), str(before))\n\t\t\t\t\tafter = et.get(str(after), str(after))\n\t\t\t\tout.append(",
		"new_game.changes extra_turns"
	)
	if not bool(r["ok"]):
		return r
	return _replace_once(
		r["text"],
		"\tif not bool(rv.get(ASSAULT_KEY, d[\"rival\"][ASSAULT_KEY])):\n\t\tout.append(I18n.t(\"ライバルは無理やり襲わない\"))",
		"\tif not bool(rv.get(ASSAULT_KEY, d[\"rival\"][ASSAULT_KEY])):\n\t\tout.append(I18n.t(\"ライバルは無理やり襲わない\"))\n\tvar extra_turns: = str(rv.get(\"extra_turns\", d[\"rival\"].get(\"extra_turns\", \"0\")))\n\tif extra_turns != \"2\":\n\t\tout.append(I18n.t(\"ライバルの行動回数：%s回\") % extra_turns)",
		"new_game.summary extra_turns"
	)


static func _patch_title(src: String) -> Dictionary:
	return _replace_once(
		src,
		"\t_button(\"設定\", func (): options_pressed.emit())",
		"\tDevParts.install_touch_scroll(self)\n\t_button(\"設定\", func (): options_pressed.emit())\n\t_button(\"Exit\" if DevParts._is_en() else \"終了\", func (): get_tree().quit())",
		"title.exit_button"
	)


static func _patch_setting_tabs(src: String) -> Dictionary:
	var r1 := _replace_once(
		src,
		"\treturn { \"root\": sc, \"grid\": grid }",
		"\tDevParts.enable_drag_scroll(sc)\n\treturn { \"root\": sc, \"grid\": grid }",
		"setting_tabs.drag_scroll"
	)
	if not bool(r1.get("ok", false)):
		return r1
	return _replace_once(
		str(r1["text"]),
		"\t\t_mod_rows(grid, \"ライバルの手段\", [\"mod_rival_variety\", \"mod_rival_hypno\", \"mod_rival_combo\", \"mod_rival_sleep\", \"mod_rival_aphro\", \"mod_rival_ovul\", \"mod_rival_stamina\"])",
		"\t\t_mod_rows(grid, \"ライバルの手段\", [\"mod_rival_variety\", \"mod_rival_hypno\", \"mod_rival_combo\", \"mod_rival_sleep\", \"mod_rival_aphro\", \"mod_rival_ovul\", \"mod_rival_stamina\"])\n\t\t_ng._rows.section(grid, \"Rival Movement (DevParts)\" if DevParts._is_en() else \"ライバルの追加行動（DevParts）\", \"Choose how many actions the rival takes per session (2-5).\" if DevParts._is_en() else \"毎時間帯にライバルが行動する回数を設定（2〜5回）。\")\n\t\tvar et_en_row: Dictionary = _ng._rows.bool_row(grid, \"Enable Extra Rival Movement\" if DevParts._is_en() else \"追加行動を使う\", a, \"extra_turns_enabled\", bool(d.get(\"extra_turns_enabled\", false)), \"Lets the rival act more than the default 2 times per session.\" if DevParts._is_en() else \"標準の2回より多くライバルが行動できるようにする。\", [\"オン\", \"オフ\"])\n\t\ta[\"extra_turns\"] = str(clampi(int(a.get(\"extra_turns\", d.get(\"extra_turns\", \"2\"))), 2, 5))\n\t\tvar et_step_row: Dictionary = _ng._rows.step_row(grid, \"Actions per Session\" if DevParts._is_en() else \"行動回数\", a, \"extra_turns\", \"2\", {\"2\": \"Default (2)\" if DevParts._is_en() else \"標準（2回）\", \"3\": \"3 / session\" if DevParts._is_en() else \"3回\", \"4\": \"4 / session\" if DevParts._is_en() else \"4回\", \"5\": \"5 / session\" if DevParts._is_en() else \"5回\"}, Callable(), \"2 = default (ticks 2,4) | 3 = ticks 1,2,4 | 4 = ticks 1,2,3,4 | 5 = ticks 1,2,3,4,5.\" if DevParts._is_en() else \"標準=2・4 / 3回=1・2・4 / 4回=1・2・3・4 / 5回=1〜5すべて。\")\n\t\tet_step_row[\"set_enabled\"].call(bool(a.get(\"extra_turns_enabled\", d.get(\"extra_turns_enabled\", false))))\n\t\tet_en_row[\"row\"].toggled.connect(func (on: bool): et_step_row[\"set_enabled\"].call(on))",
		"setting_tabs.extra_rival_turn"
	)


static func _inject_preload(src: String) -> Dictionary:
	var lines := src.split("\n")
	for i in range(mini(lines.size(), 25)):
		if lines[i].begins_with("extends "):
			lines.insert(i + 1, "const DevParts = preload(\"res://scripts/dev_parts.gd\")")
			return {"ok": true, "text": "\n".join(lines)}
	return {"ok": false, "error": "extends line not found for DevParts preload"}


static func _replace_once(src: String, target: String, repl: String, label: String) -> Dictionary:
	var idx := src.find(target)
	if idx == -1:
		return {"ok": false, "error": "anchor not found: " + label}
	if src.find(target, idx + target.length()) != -1:
		return {"ok": false, "error": "ambiguous anchor: " + label}
	return {"ok": true, "text": src.substr(0, idx) + repl + src.substr(idx + target.length())}


static func _patch_state(src: String) -> Dictionary:
	var r := _replace_once(
		src,
		"\t\t\"dev\": 0,",
		"\t\t\"dev\": 0,\n\t\t\"dev_parts\": DevParts.blank(),",
		"state._new_side dev"
	)
	if not bool(r["ok"]):
		return r
	r = _replace_once(
		r["text"],
		"\tfor side in SIDES:\n\t\tvar s: Dictionary = h[side]",
		"\tDevParts.ensure_heroine(h)\n\tfor side in SIDES:\n\t\tvar s: Dictionary = h[side]\n\t\tDevParts.ensure(s)",
		"state._migrate_heroine loop"
	)
	if not bool(r["ok"]):
		return r
	r = _replace_once(
		r["text"],
		"func dev(id: String, side: String) -> int:\n\n\tassert(SIDES.has(side), \"開発度は pc / rival のどちらかで読む: \" + side)\n\treturn int(heroines[id][side].get(\"dev\", 0))",
		"func dev(id: String, side: String) -> int:\n\n\tassert(SIDES.has(side), \"開発度は pc / rival のどちらかで読む: \" + side)\n\treturn maxi(int(heroines[id][side].get(\"dev\", 0)), DevParts.overall(heroines[id]))\n\n\nfunc dev_part(id: String, side: String, part: String) -> int:\n\treturn DevParts.effective_part(heroines[id], part)",
		"state.dev getter"
	)
	if not bool(r["ok"]):
		return r
	return _replace_once(
		r["text"],
		"\t\t\"steps\": 0,\n\t\t\"gave_up\": false,",
		"\t\t\"steps\": 0,\n\t\t\"extra_turns\": clampi(int(rv_s.get(\"extra_turns\", 2)), 2, 5),\n\t\t\"extra_turns_enabled\": bool(rv_s.get(\"extra_turns_enabled\", false)),\n\t\t\"gave_up\": false,",
		"state.new_game rival extra_turns"
	)


static func _patch_scene_sex(src: String) -> Dictionary:
	var r := _replace_once(
		src,
		"\tif act_id == \"thrust\":\n\t\tmsgs.append_array(_size_react(state, id, tags))",
		"\tif act_id == \"thrust\":\n\t\tmsgs.append_array(_size_react(state, id, tags))\n\tmsgs.append_array(DevParts.part_react(state, id, str(sc[\"position\"]) if act_id == \"thrust\" else act_id, str(sc[\"actor\"]), tags))",
		"scene_sex._do_act part_react"
	)
	if not bool(r["ok"]):
		return r
	return _replace_once(
		r["text"],
		"\t\tif counted.has(act):\n\t\t\tside[\"acts\"][act] = int(side[\"acts\"].get(act, 0)) + 1",
		"\t\tif counted.has(act):\n\t\t\tside[\"acts\"][act] = int(side[\"acts\"].get(act, 0)) + 1\n\t\t\tDevParts.apply_act(state.heroines[id], str(sc[\"actor\"]), act, state.rng)",
		"scene_sex._count_acts"
	)


static func _patch_scene_sex_options(src: String) -> Dictionary:
	var r := _replace_once(
		src,
		"\t\t\"doggy\":\n\t\t\tif int(h[actor][\"sex_count\"]) >= int(d[\"unlock_doggy_count\"]) or state.param(id, actor, \"pleasure\") >= int(d[\"unlock_doggy_dev\"]):",
		"\t\t\"doggy\":\n\t\t\tif int(h[actor][\"sex_count\"]) >= int(d[\"unlock_doggy_count\"]) or maxi(state.param(id, actor, \"pleasure\"), state.dev_part(id, actor, \"vagina\")) >= int(d[\"unlock_doggy_dev\"]):",
		"scene_sex_options.unlocked doggy"
	)
	if not bool(r["ok"]):
		return r
	r = _replace_once(
		r["text"],
		"\t\t\"cowgirl\":\n\t\t\tif state.param(id, actor, \"pleasure\") >= int(d[\"unlock_cowgirl_dev\"]):",
		"\t\t\"cowgirl\":\n\t\t\tif maxi(state.param(id, actor, \"pleasure\"), state.dev_part(id, actor, \"vagina\")) >= int(d[\"unlock_cowgirl_dev\"]):",
		"scene_sex_options.unlocked cowgirl"
	)
	if not bool(r["ok"]):
		return r
	r = _replace_once(
		r["text"],
		"\t\t\"oral\":\n\t\t\tif Relations.is_loverish(state, id, actor) or state.dev(id, actor) >= int(d[\"unlock_oral_dev\"]):",
		"\t\t\"oral\":\n\t\t\tif Relations.is_loverish(state, id, actor) or maxi(state.dev(id, actor), state.dev_part(id, actor, \"mouth\")) >= int(d[\"unlock_oral_dev\"]):",
		"scene_sex_options.unlocked oral"
	)
	if not bool(r["ok"]):
		return r
	r = _replace_once(
		r["text"],
		"or state.param(id, actor, \"pleasure\") >= int(d[\"accept_%s_dev\" % stage])",
		"or maxi(state.param(id, actor, \"pleasure\"), DevParts.stage_dev(state, id, actor, stage)) >= int(d[\"accept_%s_dev\" % stage])",
		"scene_sex_options.stage_ok"
	)
	return r


static func _patch_heroine_page(src: String) -> Dictionary:
	var r := _replace_once(
		src,
		"\trows = _kit.rows(_kit.fixed_card(right, \"開発度\", _so.H_DEV))",
		"\trows = _kit.rows(_kit.fixed_card(right, \"開発度\", _so.H_DEV + 200))",
		"heroine_page.H_DEV"
	)
	if not bool(r["ok"]):
		return r
	var target := "\t\tif dsd != side:\n\t\t\tdr.modulate = Color(1, 1, 1, 0.4)"
	var repl := target + "\n\tfor part in DevParts.PARTS:\n\t\tvar pv: int = s.dev_part(id, \"pc\", part)\n\t\tvar pc_ct: int = DevParts.count_of(s.heroines[id], part, \"pc\")\n\t\tvar rv_ct: int = DevParts.count_of(s.heroines[id], part, \"rival\")\n\t\t_kit.kv(rows, \"  %s (PC:%d / R:%d)\" % [DevParts.label_for(part), pc_ct, rv_ct], _stat_c(\"pleasure\", pv, s.status_level(\"pleasure\", pv)), CardKit.side_color(\"pc\"))"
	return _replace_once(r["text"], target, repl, "heroine_page.dev_parts rows")


static func _patch_commands(src: String) -> Dictionary:
	var r := _replace_once(
		src,
		"\t\tout.append({ \"cmd\": cmd, \"ok\": r[\"ok\"], \"reason\": r[\"reason\"] })\n\treturn out",
		"\t\tout.append({ \"cmd\": cmd, \"ok\": r[\"ok\"], \"reason\": r[\"reason\"] })\n\tif tk == \"heroine\":\n\t\tout.append_array(DevParts.extra_commands(state, target))\n\treturn out",
		"commands.list_for extra_commands"
	)
	if not bool(r["ok"]):
		return r
	r = _replace_once(
		r["text"],
		"\tvar out:= { \"messages\": [], \"ended_slot\": false }\n\ttarget = effective_target(cmd, target)",
		"\tvar out:= { \"messages\": [], \"ended_slot\": false }\n\tif str(cmd.get(\"id\", \"\")).begins_with(\"dev_part_\"):\n\t\tif state.ap < 1:\n\t\t\tout[\"messages\"].append(I18n.t(\"APが足りない\"))\n\t\t\treturn out\n\t\tout[\"messages\"].append_array(DevParts.execute_nonsex_command(state, target, str(cmd[\"id\"])))\n\t\t_pay(state, 1, out[\"messages\"])\n\t\treturn out\n\ttarget = effective_target(cmd, target)",
		"commands.execute dev_part_"
	)
	if not bool(r["ok"]):
		return r
	var anchor := "\tif cmd.get(\"jealousy_trigger\", false):\n\t\tmsgs.append_array(EventsLove.on_intimacy(state, \"pc\", target, cmd))"
	var inject := anchor + "\n\tif not cmd.get(\"enters_intimate\", false):\n\t\tmsgs.append_array(DevParts.nonsex_pc(state, target, str(cmd[\"id\"])))"
	return _replace_once(r["text"], anchor, inject, "commands.nonsex_pc")


static func _patch_rival(src: String) -> Dictionary:
	var anchor := "\t\t\tif visible:\n\t\t\t\tmsgs.append(Dialogue.line(state, id, \"rival_\" + step, { \"target\": \"rival\" }))"
	var inject := anchor + "\n\t\t\tmsgs.append_array(DevParts.nonsex_rival(state, id, step, visible))"
	var r := _replace_once(src, anchor, inject, "rival.do_step nonsex_rival")
	if not bool(r["ok"]):
		return r
	return _replace_once(
		r["text"],
		"\treturn int(c[\"actions_per_slot\"]) + int(floor(int(state.rival[\"initiative\"]) * float(c[\"actions_per_initiative\"]))) + int(personality(state).get(\"actions_per_slot_add\", 0))",
		"\tvar base:= int(c[\"actions_per_slot\"]) + int(floor(int(state.rival[\"initiative\"]) * float(c[\"actions_per_initiative\"]))) + int(personality(state).get(\"actions_per_slot_add\", 0))\n\treturn DevParts.rival_budget(state, base)",
		"rival.actions_per_slot budget"
	)


static func _patch_events_rumor(src: String) -> Dictionary:
	var anchor := "\t\tif not line.is_empty():\n\t\t\tmsgs.append(line)\n\treturn msgs"
	var inject := "\t\tif not line.is_empty():\n\t\t\tmsgs.append(line)\n\tmsgs.append_array(DevParts.gather_react(state, picked))\n\treturn msgs"
	return _replace_once(src, anchor, inject, "events_rumor.gather_chat")


func _parse_args(args: PackedStringArray) -> Dictionary:
	var out := {
		"validate_only": false,
		"patch_from": "",
		"patch_to": "",
		"out": "dist",
	}
	var i := 0
	while i < args.size():
		var a := args[i]
		if a == "--validate-only":
			out["validate_only"] = true
		elif a == "--patch-from" and i + 1 < args.size():
			i += 1
			out["patch_from"] = args[i]
		elif a == "--patch-to" and i + 1 < args.size():
			i += 1
			out["patch_to"] = args[i]
		elif a == "--out" and i + 1 < args.size():
			i += 1
			out["out"] = args[i]
		i += 1
	return out
