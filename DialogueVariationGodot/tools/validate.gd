extends RefCounted
## Standalone validator for DialogueVariationGodot CSVs, merged JSONs, PCKs, and boundaries.

const CsvSource = preload("res://Mods/DialogueVariationGodot/tools/csv_source.gd")
const PatchChain = preload("res://Mods/DialogueVariationGodot/tools/patch_chain.gd")
const PckWriter = preload("res://Mods/DialogueVariationGodot/tools/pck_writer.gd")

const RELEASE_LOCALES: Array[String] = ["en", "ko", "zh_CN"]
const PLACEHOLDER_PATTERN := "%[-+ 0#]*[0-9]*(\\.[0-9]+)?[dsfx%]|\\{[a-z_]+\\}"
const LAYER_VALUES: Array[String] = ["auto", "speech", "reaction", "initiative", "thought", "event"]


static func layer_for_key(key: String) -> String:
	if key.begins_with("thought"):
		return "thought"
	if key.begins_with("she_"):
		return "initiative"
	if key.begins_with("act_") or key.begins_with("orgasm") or key.begins_with("sex_") or key.begins_with("condom_") or key.begins_with("cum_") or key.begins_with("creampie") or key.begins_with("size_react"):
		return "reaction"
	if key in ["kiss", "touch", "thrust", "refused", "push_down", "sleep_sex", "scene_start", "pregnancy_reveal_pc", "pregnancy_accept", "body_lean", "plied_drink", "badmouth_backlash", "faint_wake", "orgasm_faint", "came_to_see"]:
		return "reaction"
	if key in ["talk", "talk_all", "g_talk", "gather_chat", "praise", "help", "listen", "night_knock", "night_welcome", "invite_ok", "invite_refused", "visit_refused", "lover_good_morning", "morning_stayed", "wake_ok"]:
		return "speech"
	if key.begins_with("remark_") or key.begins_with("friend_") or key.begins_with("confess") or key.begins_with("advance") or key.begins_with("farewell") or key.begins_with("harem_") or key.begins_with("showdown_") or key.begins_with("escort") or key.begins_with("call_to_rival") or key.begins_with("send_to_rival") or key.begins_with("jealous") or key.begins_with("drama") or key.begins_with("pregnancy") or key.begins_with("hypno") or key.begins_with("rival_") or key.begins_with("badmouth") or key.begins_with("boost_rival"):
		return "speech"
	return "event"


static func _err(msg: String) -> Dictionary:
	return {"ok": false, "error": msg}


static func _forbidden_patterns() -> Array[String]:
	return [
		"llm" + "_" + "debug",
		"NTR" + "_Gensokyo_" + "LLMMOD",
		"." + "llm" + "_" + "mod",
		"user" + "data",
		"https" + "://",
		"http" + "://",
		"api" + "_" + "key",
		"OPENAI" + "_API_" + "KEY",
	]


static func extract_placeholders(text: String) -> Array[String]:
	var re := RegEx.create_from_string(PLACEHOLDER_PATTERN)
	var out: Array[String] = []
	for m in re.search_all(text):
		out.append(m.get_string())
	out.sort()
	return out


static func _unique_sorted(arr: Array[String]) -> Array[String]:
	var seen := {}
	var out: Array[String] = []
	for s in arr:
		if not seen.has(s):
			seen[s] = true
			out.append(s)
	out.sort()
	return out


static func placeholders_compatible(src_ja: String, translated: String) -> bool:
	var a := extract_placeholders(src_ja)
	var b := extract_placeholders(translated)
	if _unique_sorted(a) != _unique_sorted(b):
		return false
	var na := a.count("{name}")
	var nb := b.count("{name}")
	if nb > na or (na > 0 and nb == 0):
		return false
	var a_other := a.filter(func(p): return p != "{name}")
	var b_other := b.filter(func(p): return p != "{name}")
	return a_other == b_other


static func _sha256_file_list(base_dir: String, rel_paths: Array[String]) -> String:
	var sorted_rels := rel_paths.duplicate()
	sorted_rels.sort()
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	for rel in sorted_rels:
		var full := base_dir.path_join(rel)
		if not FileAccess.file_exists(full):
			continue
		hc.update(rel.to_utf8_buffer())
		hc.update(PackedByteArray([0]))
		hc.update(FileAccess.get_file_as_bytes(full))
		hc.update(PackedByteArray([0]))
	return hc.finish().hex_encode()


static func compute_base_fingerprint(base_dir: String, character_ids: Array[String] = []) -> String:
	var cids := character_ids.duplicate()
	if cids.is_empty():
		var ch_da := DirAccess.open(base_dir.path_join("data/characters"))
		if ch_da != null:
			for f in ch_da.get_files():
				if f.ends_with(".json"):
					cids.append(f.get_basename())
	var rels: Array[String] = [
		"data/expressions.json",
		"data/dialogue/basic.json",
	]
	for cid in cids:
		rels.append("data/characters/%s.json" % cid)
		for loc in RELEASE_LOCALES:
			rels.append("data/i18n/%s/characters/%s.json" % [loc, cid])
	return _sha256_file_list(base_dir, rels)


static func _read_json_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _err("JSON file not found: %s" % path)
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		return _err("Invalid JSON object: %s" % path)
	return {"ok": true, "data": parsed}


static func load_base_context(base_dir: String, mod_root: String) -> Dictionary:
	var tags_res := _read_json_dict(mod_root.path_join("schema/tags.json"))
	if not tags_res["ok"]:
		return tags_res
	var tags_schema: Dictionary = tags_res["data"]

	var known_tags := {}
	for t in tags_schema.get("known", []):
		known_tags[str(t)] = true
	var tag_prefixes: Array[String] = []
	for p in tags_schema.get("prefixes", []):
		tag_prefixes.append(str(p))
	var exclusive := {}
	for e in tags_schema.get("exclusive_relation_tags", []):
		exclusive[str(e)] = true
	var act_ids := {}
	for a in tags_schema.get("act_ids", []):
		act_ids[str(a)] = true
	var pos_ids := {}
	for pos in tags_schema.get("position_ids", []):
		pos_ids[str(pos)] = true

	var expr_res := _read_json_dict(base_dir.path_join("data/expressions.json"))
	if not expr_res["ok"]:
		return expr_res
	var expressions := {}
	for f in (expr_res["data"] as Dictionary).get("faces", []):
		if f is Dictionary and f.has("id"):
			expressions[str(f["id"])] = true

	var basic_res := _read_json_dict(base_dir.path_join("data/dialogue/basic.json"))
	if not basic_res["ok"]:
		return basic_res
	var common_keys := {}
	for k in (basic_res["data"] as Dictionary).get("lines", {}).keys():
		common_keys[str(k)] = true

	var char_ids := {}
	var ch_da := DirAccess.open(base_dir.path_join("data/characters"))
	if ch_da != null:
		for f in ch_da.get_files():
			if f.ends_with(".json"):
				char_ids[f.get_basename()] = true

	var traits_path := base_dir.path_join("data/traits.json")
	if FileAccess.file_exists(traits_path):
		var tr_res := _read_json_dict(traits_path)
		if tr_res["ok"]:
			for axis in (tr_res["data"] as Dictionary).get("axes", {}).values():
				if axis is Dictionary:
					for val in axis.get("values", {}).values():
						if val is Dictionary and not str(val.get("tag", "")).is_empty():
							known_tags[str(val["tag"])] = true

	var dl_path := base_dir.path_join("data/day_loop.json")
	if FileAccess.file_exists(dl_path):
		var dl_res := _read_json_dict(dl_path)
		if dl_res["ok"]:
			for slot in (dl_res["data"] as Dictionary).get("slots", []):
				if slot is Dictionary and not str(slot.get("id", "")).is_empty():
					known_tags[str(slot["id"])] = true

	var bal_path := base_dir.path_join("data/balance.json")
	if FileAccess.file_exists(bal_path):
		var bal_res := _read_json_dict(bal_path)
		if bal_res["ok"]:
			for k in (bal_res["data"] as Dictionary).get("tags", {}).keys():
				if not str(k).begins_with("_"):
					known_tags[str(k)] = true

	var sex_path := base_dir.path_join("data/sex_acts.json")
	if FileAccess.file_exists(sex_path):
		var sex_res := _read_json_dict(sex_path)
		if sex_res["ok"]:
			for act in (sex_res["data"] as Dictionary).get("acts", []):
				if act is Dictionary and not str(act.get("id", "")).is_empty():
					var aid := str(act["id"])
					act_ids[aid] = true
					if bool(act.get("position", false)):
						pos_ids[aid] = true

	return {
		"ok": true,
		"ctx": {
			"base_dir": base_dir,
			"expressions": expressions,
			"common_keys": common_keys,
			"known_tags": known_tags,
			"tag_prefixes": tag_prefixes,
			"exclusive_relation_tags": exclusive,
			"act_ids": act_ids,
			"position_ids": pos_ids,
			"character_ids": char_ids,
			"fingerprint": compute_base_fingerprint(base_dir),
		},
	}


static func is_known_tag(tag: String, ctx: Dictionary) -> bool:
	if tag.begins_with("face:"):
		return (ctx["expressions"] as Dictionary).has(tag.substr(5))
	if (ctx["known_tags"] as Dictionary).has(tag):
		return true
	for pre in (ctx["tag_prefixes"] as Array):
		var pre_s := str(pre)
		if tag.begins_with(pre_s) and tag.length() > pre_s.length():
			var suffix := tag.substr(pre_s.length())
			if pre_s in ["act:", "prev:", "last:"]:
				return (ctx["act_ids"] as Dictionary).has(suffix)
			if pre_s in ["position:", "from:"]:
				return (ctx["position_ids"] as Dictionary).has(suffix)
			if pre_s in ["heroine_present:", "seen_by:"]:
				return suffix == "pc" or suffix == "rival" or (ctx["character_ids"] as Dictionary).has(suffix)
			return true
	return false


static func validate_character_rows(
	character_id: String,
	rows: Array,
	base_char_data: Dictionary,
	base_i18n: Dictionary,
	ctx: Dictionary,
	allow_missing_translations: bool = false
) -> Dictionary:
	if not (ctx["character_ids"] as Dictionary).has(character_id):
		return _err("Unknown character id '%s' (not in base data/characters)." % character_id)

	var char_keys := (ctx["common_keys"] as Dictionary).duplicate()
	for k in base_char_data.get("lines", {}).keys():
		char_keys[str(k)] = true

	var csv_translations := {"en": {}, "ko": {}, "zh_CN": {}}

	for row in rows:
		var where := "%s.csv line %d" % [character_id, int(row["line_number"])]
		var key := str(row["key"])
		if not char_keys.has(key):
			return _err("%s: unknown dialogue key '%s' (must exist in base character or common lines)." % [where, key])

		var layer := str(row.get("layer", "auto"))
		if not LAYER_VALUES.has(layer):
			return _err("%s: unknown layer '%s'." % [where, layer])

		var expanded_tags: Array = row["expanded_tags"]
		for tag in expanded_tags:
			if not is_known_tag(str(tag), ctx):
				return _err("%s: unknown tag '%s'." % [where, str(tag)])

		for utag in row["unless"]:
			if not is_known_tag(str(utag), ctx):
				return _err("%s: unknown unless tag '%s'." % [where, str(utag)])

		var rels: Array[String] = []
		for tag in expanded_tags:
			var ts := str(tag)
			if (ctx["exclusive_relation_tags"] as Dictionary).has(ts):
				rels.append(ts)
		if rels.size() >= 2 and not (rels.size() == 2 and rels.has("lover") and rels.has("wavering")):
			return _err("%s: mutually exclusive relation tags %s." % [where, str(rels)])

		if bool(row["top"]) and expanded_tags.is_empty():
			return _err("%s: 'top=true' is only valid when expanded tags are non-empty." % where)

		var face := str(row["face"])
		if not face.is_empty() and not (ctx["expressions"] as Dictionary).has(face):
			return _err("%s: unknown face '%s' (not in expressions.json)." % [where, face])

		var text_ja := str(row["text_ja"])
		var loc_map := {
			"en": str(row["text_en"]),
			"ko": str(row["text_ko"]),
			"zh_CN": str(row["text_zh_CN"]),
		}
		for loc in RELEASE_LOCALES:
			var tr: String = loc_map[loc]
			if tr.strip_edges().is_empty():
				if allow_missing_translations:
					continue
				return _err("%s: missing '%s' translation." % [where, loc])
			if not placeholders_compatible(text_ja, tr):
				return _err("%s: placeholder mismatch for '%s': ja=%s vs %s=%s" % [
					where, loc, str(extract_placeholders(text_ja)), loc, str(extract_placeholders(tr))
				])
			var base_table: Dictionary = base_i18n.get(loc, {})
			if base_table.has(text_ja) and str(base_table[text_ja]) != tr:
				return _err("%s: translation conflict for %s against base i18n table for '%s'." % [where, loc, text_ja])
			var loc_seen: Dictionary = csv_translations[loc]
			if loc_seen.has(text_ja) and str(loc_seen[text_ja]) != tr:
				return _err("%s: conflicting %s translations for identical Japanese text '%s'." % [where, loc, text_ja])
			loc_seen[text_ja] = tr

	return {"ok": true}


static func entry_text_items(entry: Dictionary) -> Array[String]:
	var raw: Variant = entry.get("text", "")
	var out: Array[String] = []
	if raw is String:
		out.append(raw)
	elif raw is Array:
		for item in raw:
			if item is String:
				out.append(item)
			elif item is Dictionary and item.get("text") is String:
				out.append(str(item["text"]))
	return out


static func _signature_of_entry(entry: Dictionary) -> String:
	var tags: Array = (entry.get("tags", []) as Array).duplicate()
	tags.sort()
	var unless_arr: Array = (entry.get("unless", []) as Array).duplicate()
	unless_arr.sort()
	return JSON.stringify([tags, unless_arr, bool(entry.get("once", false)), bool(entry.get("top", false))])


static func _is_default_entry(entry: Dictionary) -> bool:
	return (entry.get("tags", []) as Array).is_empty() and not entry.has("unless") and not bool(entry.get("once", false))


static func validate_merged_character(
	character_id: String,
	base_char: Dictionary,
	merged_char: Dictionary,
	base_i18n: Dictionary,
	merged_i18n: Dictionary,
	ctx: Dictionary
) -> Dictionary:
	var base_lines: Dictionary = base_char.get("lines", {})
	var merged_lines: Dictionary = merged_char.get("lines", {})
	var base_keys := base_lines.keys()
	var merged_keys := merged_lines.keys()

	if merged_keys.size() < base_keys.size() or merged_keys.slice(0, base_keys.size()) != base_keys:
		return _err("%s: base dialogue key order was modified." % character_id)

	for key in base_keys:
		if not merged_lines.has(key):
			return _err("%s.%s: missing base key after merge." % [character_id, str(key)])
		var base_entries: Array = base_lines[key]
		var merged_entries: Array = merged_lines[key]
		if merged_entries.size() < base_entries.size():
			return _err("%s.%s: base entries were removed." % [character_id, str(key)])

		for idx in base_entries.size():
			var be: Dictionary = base_entries[idx]
			var me: Dictionary = merged_entries[idx]
			for field in be.keys():
				if str(field) == "text":
					continue
				if not me.has(field) or me[field] != be[field]:
					return _err("%s.%s[%d]: base field '%s' was modified." % [character_id, str(key), idx, str(field)])
			var b_texts: Array = be["text"] if be["text"] is Array else [be["text"]]
			var m_texts: Array = me["text"] if me["text"] is Array else [me["text"]]
			if m_texts.size() < b_texts.size() or m_texts.slice(0, b_texts.size()) != b_texts:
				return _err("%s.%s[%d]: base text variants were modified or reordered." % [character_id, str(key), idx])

	for key in merged_keys:
		var entries: Array = merged_lines[key]
		var base_had_default := false
		if base_lines.has(key):
			for be in (base_lines[key] as Array):
				if _is_default_entry(be):
					base_had_default = true
					break
		if base_had_default:
			var has_default := false
			for me in entries:
				if _is_default_entry(me):
					has_default = true
					break
			if not has_default:
				return _err("%s.%s: default tags:[] entry missing after merge." % [character_id, str(key)])

		var seen_sigs := {}
		for idx in entries.size():
			var e: Dictionary = entries[idx]
			if bool(e.get("top", false)) and (e.get("tags", []) as Array).is_empty():
				return _err("%s.%s[%d]: top=true with empty tags." % [character_id, str(key), idx])
			if e.has("unless") and (not (e["unless"] is Array) or (e["unless"] as Array).is_empty()):
				return _err("%s.%s[%d]: unless must be a non-empty array when present." % [character_id, str(key), idx])
			if e.has("face") and not str(e["face"]).is_empty() and not (ctx["expressions"] as Dictionary).has(str(e["face"])):
				return _err("%s.%s[%d]: unknown face '%s'." % [character_id, str(key), idx, str(e["face"])])

			var sig := _signature_of_entry(e)
			if seen_sigs.has(sig):
				return _err("%s.%s[%d]: shadowed entry shares (tags, unless, once, top)=%s." % [character_id, str(key), idx, sig])
			seen_sigs[sig] = true

			var items := entry_text_items(e)
			var seen_txt := {}
			for item in items:
				if seen_txt.has(item):
					return _err("%s.%s[%d]: duplicate Japanese text inside entry." % [character_id, str(key), idx])
				seen_txt[item] = true

	for loc in RELEASE_LOCALES:
		var b_tbl: Dictionary = base_i18n.get(loc, {})
		var m_tbl: Dictionary = merged_i18n.get(loc, {})
		for k in b_tbl.keys():
			if not m_tbl.has(k) or m_tbl[k] != b_tbl[k]:
				return _err("%s i18n.%s: existing base translation modified for '%s'." % [character_id, loc, str(k)])
		for k in m_tbl.keys():
			if not (m_tbl[k] is String):
				return _err("%s i18n.%s: non-string translation for '%s'." % [character_id, loc, str(k)])

	return {"ok": true}


static func _collect_files(dir_path: String, out: Array[String]) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	var files := Array(da.get_files())
	files.sort()
	for f in files:
		out.append(dir_path.path_join(str(f)))
	var subs := Array(da.get_directories())
	subs.sort()
	for s in subs:
		if str(s) == "__pycache__":
			continue
		_collect_files(dir_path.path_join(str(s)), out)


static func scan_no_llm_references(mod_root: String) -> Array[String]:
	var violations: Array[String] = []
	var scan_files: Array[String] = []
	var mj := mod_root.path_join("mod.json")
	if FileAccess.file_exists(mj):
		scan_files.append(mj)
	for sub in ["tools", "schema", "src"]:
		_collect_files(mod_root.path_join(sub), scan_files)

	var patterns := _forbidden_patterns()
	for fp in scan_files:
		if fp.ends_with(".uid"):
			continue
		if fp.ends_with(".py") or fp.ends_with(".pyc"):
			var py_rel := fp.trim_prefix(mod_root).trim_prefix("/")
			violations.append("%s: non-Godot script file is forbidden" % py_rel)
			continue
		var text := FileAccess.get_file_as_string(fp)
		for tok in patterns:
			if text.contains(tok):
				var rel := fp.trim_prefix(mod_root).trim_prefix("/")
				violations.append("%s: forbidden reference '%s'" % [rel, tok])
	return violations


static func verify_pck_archive(
	pck_path: String,
	expected_paths: Array[String],
	expected_artifact_type: String = "",
	base_version: String = ""
) -> Dictionary:
	var read_res := PckWriter.read_pck(pck_path)
	if not read_res["ok"]:
		return read_res
	var entries: Dictionary = read_res["entries"]

	var actual: Array[String] = []
	for k in entries.keys():
		actual.append(str(k))
	actual.sort()
	var expected := expected_paths.duplicate()
	expected.sort()
	if actual != expected:
		return _err("%s: PCK contents mismatch.\n  expected=%s\n  actual=%s" % [pck_path.get_file(), str(expected), str(actual)])

	for res_path in actual:
		var blob: PackedByteArray = entries[res_path]
		if res_path.ends_with(".json"):
			var parsed: Variant = JSON.parse_string(blob.get_string_from_utf8())
			if not (parsed is Dictionary):
				return _err("%s: invalid JSON at %s" % [pck_path.get_file(), res_path])

	var m_path := "res://dialogue_variation/manifest.json"
	if not entries.has(m_path):
		return _err("%s: missing manifest.json" % pck_path.get_file())
	var manifest: Variant = JSON.parse_string((entries[m_path] as PackedByteArray).get_string_from_utf8())
	if not (manifest is Dictionary):
		return _err("%s: manifest.json is not a Dictionary" % pck_path.get_file())
	if not expected_artifact_type.is_empty() and str(manifest.get("artifact_type", "")) != expected_artifact_type:
		return _err("%s: unexpected manifest artifact_type='%s'" % [pck_path.get_file(), str(manifest.get("artifact_type", ""))])

	if expected_artifact_type == "patch_chain" and not base_version.is_empty():
		var parsed_fn := PatchChain.parse_patch_filename(pck_path.get_file())
		if parsed_fn.is_empty():
			return _err("%s: invalid patch-chain filename." % pck_path.get_file())
		if str(parsed_fn[0]) != base_version:
			return _err("%s: from-version '%s' != base '%s'" % [pck_path.get_file(), str(parsed_fn[0]), base_version])
		var chk := PatchChain.validate_patch_target(str(parsed_fn[0]), str(parsed_fn[1]))
		if not chk["ok"]:
			return chk

	var patterns := _forbidden_patterns().slice(0, 5)
	for res_path in actual:
		var text := (entries[res_path] as PackedByteArray).get_string_from_utf8()
		for tok in patterns:
			if text.contains(tok):
				return _err("%s: forbidden reference '%s' inside PCK." % [pck_path.get_file(), tok])

	return {"ok": true, "manifest": manifest}


static func validate_workspace(
	base_dir: String,
	mod_root: String,
	src_dir: String,
	characters: Array[String] = [],
	allow_missing_translations: bool = false
) -> Dictionary:
	var warnings: Array[String] = []
	var violations := scan_no_llm_references(mod_root)
	if not violations.is_empty():
		return _err("No-LLM/Godot-only boundary check failed:\n  " + "\n  ".join(violations))

	var col_res := CsvSource.load_columns_schema(mod_root.path_join("schema/columns.json"))
	if not col_res["ok"]:
		return col_res
	var st_res := CsvSource.load_states_csv(mod_root.path_join("schema/states.csv"))
	if not st_res["ok"]:
		return st_res
	var states: Dictionary = st_res["states"]

	var ctx_res := load_base_context(base_dir, mod_root)
	if not ctx_res["ok"]:
		return ctx_res
	var ctx: Dictionary = ctx_res["ctx"]

	var mod_meta_res := _read_json_dict(mod_root.path_join("mod.json"))
	if not mod_meta_res["ok"]:
		return mod_meta_res
	var mod_meta: Dictionary = mod_meta_res["data"]
	var recorded_fp := str(mod_meta.get("base_data_fingerprint", ""))
	var actual_fp := str(ctx["fingerprint"])
	if not recorded_fp.is_empty() and recorded_fp != actual_fp:
		warnings.append("Base data fingerprint differs from mod.json (%s != %s)." % [actual_fp.substr(0, 12), recorded_fp.substr(0, 12)])

	var char_dir := src_dir.path_join("characters")
	var da := DirAccess.open(char_dir)
	if da == null:
		return _err("Character source directory not found: %s" % char_dir)
	var csv_files: Array[String] = []
	for f in da.get_files():
		if f.ends_with(".csv"):
			csv_files.append(char_dir.path_join(f))
	csv_files.sort()
	if csv_files.is_empty():
		return _err("No character CSV files found in %s" % char_dir)

	var selected := {}
	if not characters.is_empty():
		for c in characters:
			selected[c.to_lower()] = true

	var parsed_by_char := {}
	for csv_path in csv_files:
		var cid_hint := csv_path.get_file().get_basename().to_lower()
		if not selected.is_empty() and not selected.has(cid_hint):
			continue
		var parse_res := CsvSource.parse_character_csv(csv_path, states, allow_missing_translations)
		if not parse_res["ok"]:
			return parse_res
		for w in parse_res["warnings"]:
			warnings.append(str(w))

		var cid: String = parse_res["character_id"]
		var rows: Array = parse_res["rows"]
		var base_char_res := _read_json_dict(base_dir.path_join("data/characters/%s.json" % cid))
		if not base_char_res["ok"]:
			return base_char_res
		var base_i18n := {}
		for loc in RELEASE_LOCALES:
			var lp := base_dir.path_join("data/i18n/%s/characters/%s.json" % [loc, cid])
			if FileAccess.file_exists(lp):
				var lr := _read_json_dict(lp)
				if not lr["ok"]:
					return lr
				base_i18n[loc] = lr["data"]
			else:
				base_i18n[loc] = {}

		var val_res := validate_character_rows(cid, rows, base_char_res["data"], base_i18n, ctx, allow_missing_translations)
		if not val_res["ok"]:
			return val_res
		parsed_by_char[cid] = {"path": csv_path, "rows": rows}

	if not selected.is_empty():
		var missing: Array[String] = []
		for c in selected.keys():
			if not parsed_by_char.has(c):
				missing.append(str(c))
		missing.sort()
		if not missing.is_empty():
			return _err("Requested characters not found in %s: %s" % [char_dir, str(missing)])

	return {
		"ok": true,
		"ctx": ctx,
		"mod_meta": mod_meta,
		"parsed_by_char": parsed_by_char,
		"warnings": warnings,
	}
