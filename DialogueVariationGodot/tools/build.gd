extends SceneTree
## Headless Godot build tool: CSV -> validated merged JSON -> deterministic PCK packages.

const CsvSource = preload("res://Mods/DialogueVariationGodot/tools/csv_source.gd")
const PatchChain = preload("res://Mods/DialogueVariationGodot/tools/patch_chain.gd")
const PckWriter = preload("res://Mods/DialogueVariationGodot/tools/pck_writer.gd")
const Validator = preload("res://Mods/DialogueVariationGodot/tools/validate.gd")


static func _err(msg: String) -> Dictionary:
	return {"ok": false, "error": msg}


static func deterministic_json_bytes(obj: Variant) -> PackedByteArray:
	return JSON.stringify(obj, "", false).to_utf8_buffer()


static func base_entry_fingerprint(key: String, entry: Dictionary) -> String:
	var tags: Array = (entry.get("tags", []) as Array).duplicate()
	tags.sort()
	var unless_arr: Array = (entry.get("unless", []) as Array).duplicate()
	unless_arr.sort()
	return JSON.stringify([
		key,
		tags,
		unless_arr,
		str(entry.get("face", "")),
		bool(entry.get("once", false)),
		bool(entry.get("top", false)),
		bool(entry.get("mods", true)),
		bool(entry.get("night_invite", false)),
	])


static func group_csv_rows(rows: Array) -> Dictionary:
	var order: Array[String] = []
	var groups := {}
	for row in rows:
		var fp := CsvSource.fingerprint_of(row)
		if not groups.has(fp):
			groups[fp] = []
			order.append(fp)
		(groups[fp] as Array).append(row)
	return {"order": order, "groups": groups}


static func _join_distinct_notes(group_rows: Array) -> String:
	var notes: Array[String] = []
	var seen := {}
	for r in group_rows:
		var n := str(r.get("note", ""))
		if not n.is_empty() and not seen.has(n):
			seen[n] = true
			notes.append(n)
	return "\n".join(notes)


static func merge_character(
	character_id: String,
	rows: Array,
	base_char: Dictionary,
	base_i18n: Dictionary
) -> Dictionary:
	var merged_char: Dictionary = base_char.duplicate(true)
	var merged_i18n := {}
	for loc in Validator.RELEASE_LOCALES:
		merged_i18n[loc] = (base_i18n.get(loc, {}) as Dictionary).duplicate(true)

	if not merged_char.has("lines"):
		merged_char["lines"] = {}
	var lines: Dictionary = merged_char["lines"]

	var fp_index := {}
	for key in lines.keys():
		var entries: Array = lines[key]
		for entry in entries:
			var fp := base_entry_fingerprint(str(key), entry)
			if not fp_index.has(fp):
				fp_index[fp] = []
			(fp_index[fp] as Array).append(entry)

	var grouped := group_csv_rows(rows)
	for fp in grouped["order"]:
		var group_rows: Array = grouped["groups"][fp]
		var key := str(group_rows[0]["key"])
		var new_ja: Array[String] = []
		var seen_ja := {}
		for r in group_rows:
			var tj := str(r["text_ja"])
			if seen_ja.has(tj):
				return _err("%s.%s: duplicate text_ja inside CSV group for fingerprint %s." % [character_id, key, fp])
			seen_ja[tj] = true
			new_ja.append(tj)

		var matches: Array = fp_index.get(fp, [])
		if matches.size() > 1:
			return _err("%s.%s: ambiguous base entry match (%d matches) for fingerprint %s." % [character_id, key, matches.size(), fp])

		if matches.size() == 1:
			var target: Dictionary = matches[0]
			var existing := {}
			for item in Validator.entry_text_items(target):
				existing[item] = true
			for txt in new_ja:
				if existing.has(txt):
					return _err("%s.%s: duplicate text_ja '%s' already exists in matched base entry." % [character_id, key, txt])

			var cur_text: Variant = target.get("text")
			if cur_text is String:
				var arr: Array = [cur_text]
				arr.append_array(new_ja)
				target["text"] = arr
			elif cur_text is Array:
				var arr: Array = cur_text.duplicate()
				arr.append_array(new_ja)
				target["text"] = arr
			else:
				return _err("%s.%s: unsupported base 'text' type." % [character_id, key])
		else:
			var first: Dictionary = group_rows[0]
			var new_entry := {
				"tags": (first["expanded_tags"] as Array).duplicate(),
			}
			var unless_arr: Array = first["unless"]
			if not unless_arr.is_empty():
				new_entry["unless"] = unless_arr.duplicate()
			if new_ja.size() == 1:
				new_entry["text"] = new_ja[0]
			else:
				new_entry["text"] = new_ja.duplicate()
			var face := str(first["face"])
			if not face.is_empty():
				new_entry["face"] = face
			var joined_note := _join_distinct_notes(group_rows)
			if not joined_note.is_empty():
				new_entry["note"] = joined_note
			if bool(first["once"]):
				new_entry["once"] = true
			if bool(first["top"]):
				new_entry["top"] = true
			if not bool(first["mods"]):
				new_entry["mods"] = false
			if bool(first["night_invite"]):
				new_entry["night_invite"] = true

			if not lines.has(key):
				lines[key] = []
			(lines[key] as Array).append(new_entry)
			fp_index[fp] = [new_entry]

		for r in group_rows:
			var tj := str(r["text_ja"])
			var tr_map := {
				"en": str(r["text_en"]),
				"ko": str(r["text_ko"]),
				"zh_CN": str(r["text_zh_CN"]),
			}
			for loc in Validator.RELEASE_LOCALES:
				var val: String = tr_map[loc]
				if not val.strip_edges().is_empty():
					(merged_i18n[loc] as Dictionary)[tj] = val

	return {"ok": true, "merged_char": merged_char, "merged_i18n": merged_i18n}


static func _sha256_bytes(data: PackedByteArray) -> String:
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(data)
	return hc.finish().hex_encode()


static func _build_manifest(
	mod_meta: Dictionary,
	base_fp: String,
	base_version: String,
	artifact_type: String,
	characters: Array[String],
	csv_map: Dictionary,
	mod_root: String,
	patch_filename: String = "",
	layer_counts: Dictionary = {}
) -> Dictionary:
	var sorted_chars := characters.duplicate()
	sorted_chars.sort()
	var csv_hashes := {}
	var csv_paths: Array[String] = []
	var norm_root := mod_root.rstrip("/") + "/"
	for cid in sorted_chars:
		var p: String = csv_map[cid]
		var rel := p.trim_prefix(norm_root) if p.begins_with(norm_root) else p.get_file()
		csv_paths.append(rel)
		csv_hashes[rel] = _sha256_bytes(FileAccess.get_file_as_bytes(p))

	var manifest := {
		"mod_id": mod_meta["mod_id"],
		"mod_version": mod_meta["mod_version"],
		"schema_version": mod_meta["schema_version"],
		"base_game_version": base_version,
		"base_data_fingerprint": base_fp,
		"artifact_type": artifact_type,
		"characters": sorted_chars,
		"locales": mod_meta["locales"],
		"source_csv_paths": csv_paths,
		"source_csv_sha256": csv_hashes,
		"layer_counts": layer_counts,
	}
	if not patch_filename.is_empty():
		manifest["patch_chain_filename"] = patch_filename
	return manifest


static func run_build(opts: Dictionary) -> Dictionary:
	var base_dir: String = opts["base_dir"]
	var src_dir: String = opts["src_dir"]
	var out_dir: String = opts["out_dir"]
	var mod_root: String = opts.get("mod_root", ProjectSettings.globalize_path("res://Mods/DialogueVariationGodot"))
	var patch_base: String = opts.get("patch_base", "")
	var characters: Array[String] = []
	for ch_item in opts.get("characters", []):
		characters.append(str(ch_item))
	var validate_only: bool = bool(opts.get("validate_only", false))
	var no_patch_chain: bool = bool(opts.get("no_patch_chain", false))
	var dev_mode: bool = bool(opts.get("dev_mode", false))

	var val_res := Validator.validate_workspace(base_dir, mod_root, src_dir, characters, dev_mode)
	if not val_res["ok"]:
		return val_res

	var ctx: Dictionary = val_res["ctx"]
	var mod_meta: Dictionary = val_res["mod_meta"]
	var parsed_by_char: Dictionary = val_res["parsed_by_char"]
	var warnings: Array = val_res["warnings"]

	var char_ids: Array[String] = []
	for cid in parsed_by_char.keys():
		char_ids.append(str(cid))
	char_ids.sort()

	var merged_outputs := {}
	var csv_map := {}
	var layer_counts := {}
	for cid in char_ids:
		var entry: Dictionary = parsed_by_char[cid]
		csv_map[cid] = entry["path"]
		var counts := {}
		for row in entry["rows"]:
			var layer := str(row.get("layer", "auto"))
			if layer == "auto":
				layer = Validator.layer_for_key(str(row["key"]))
			counts[layer] = int(counts.get(layer, 0)) + 1
		layer_counts[cid] = counts
		var base_char: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(base_dir.path_join("data/characters/%s.json" % cid)))
		var base_i18n := {}
		for loc in Validator.RELEASE_LOCALES:
			var lp := base_dir.path_join("data/i18n/%s/characters/%s.json" % [loc, cid])
			base_i18n[loc] = JSON.parse_string(FileAccess.get_file_as_string(lp)) if FileAccess.file_exists(lp) else {}

		var m_res := merge_character(cid, entry["rows"], base_char, base_i18n)
		if not m_res["ok"]:
			return m_res
		var vm_res := Validator.validate_merged_character(cid, base_char, m_res["merged_char"], base_i18n, m_res["merged_i18n"], ctx)
		if not vm_res["ok"]:
			return vm_res
		merged_outputs[cid] = {"char": m_res["merged_char"], "i18n": m_res["merged_i18n"]}

	var resolved_base := patch_base
	if resolved_base.is_empty():
		var pv := PatchChain.read_project_version(base_dir)
		if not pv["ok"]:
			return pv
		resolved_base = pv["version"]

	var fn_res := PatchChain.patch_chain_filename(
		resolved_base,
		"",
		str(mod_meta.get("patch_prefix", PatchChain.PATCH_PREFIX))
	)
	if not fn_res["ok"]:
		return fn_res
	var bundle_name: String = fn_res["filename"]
	var target_version: String = fn_res["target"]

	var result := {
		"ok": true,
		"warnings": warnings,
		"characters": char_ids,
		"base_version": resolved_base,
		"target_version": target_version,
		"canonical_pcks": [],
		"patch_chain_pck": "",
	}
	if validate_only:
		return result

	DirAccess.make_dir_recursive_absolute(out_dir)
	var combined_files := {}

	for cid in char_ids:
		var mo: Dictionary = merged_outputs[cid]
		var char_files := {
			"res://data/characters/%s.json" % cid: deterministic_json_bytes(mo["char"]),
		}
		for loc in Validator.RELEASE_LOCALES:
			char_files["res://data/i18n/%s/characters/%s.json" % [loc, cid]] = deterministic_json_bytes(mo["i18n"][loc])
		for k in char_files.keys():
			combined_files[k] = char_files[k]

		var canon_manifest := _build_manifest(mod_meta, str(ctx["fingerprint"]), resolved_base, "canonical_heroine", [cid], csv_map, mod_root, "", {cid: layer_counts[cid]})
		var canon_files := char_files.duplicate()
		canon_files["res://dialogue_variation/manifest.json"] = deterministic_json_bytes(canon_manifest)

		var canon_path := out_dir.path_join("heroine_states_%s.pck" % cid)
		var wr := PckWriter.write_pck(canon_path, canon_files)
		if not wr["ok"]:
			return wr
		var exp_paths: Array[String] = []
		for p in canon_files.keys():
			exp_paths.append(str(p))
		var vr := Validator.verify_pck_archive(canon_path, exp_paths, "canonical_heroine")
		if not vr["ok"]:
			return vr
		(result["canonical_pcks"] as Array).append(canon_path)

	if not no_patch_chain:
		var bundle_manifest := _build_manifest(mod_meta, str(ctx["fingerprint"]), resolved_base, "patch_chain", char_ids, csv_map, mod_root, bundle_name, layer_counts)
		var bundle_files := combined_files.duplicate()
		bundle_files["res://dialogue_variation/manifest.json"] = deterministic_json_bytes(bundle_manifest)

		var bundle_path := out_dir.path_join(bundle_name)
		var wr_b := PckWriter.write_pck(bundle_path, bundle_files)
		if not wr_b["ok"]:
			return wr_b
		var exp_b: Array[String] = []
		for p in bundle_files.keys():
			exp_b.append(str(p))
		var vr_b := Validator.verify_pck_archive(bundle_path, exp_b, "patch_chain", resolved_base)
		if not vr_b["ok"]:
			return vr_b
		result["patch_chain_pck"] = bundle_path

	return result


static func _resolve_path(arg: String, anchor: String) -> String:
	if arg.is_absolute_path():
		return arg.simplify_path()
	return anchor.path_join(arg).simplify_path()


func _init() -> void:
	var mod_root := ProjectSettings.globalize_path("res://Mods/DialogueVariationGodot").simplify_path()
	var args := OS.get_cmdline_user_args()
	var base_arg := ""
	var src_arg := "src"
	var out_arg := "dist"
	var patch_base := ""
	var chars: Array[String] = []
	var validate_only := false
	var no_patch_chain := false
	var dev_mode := false

	var i := 0
	while i < args.size():
		var a := args[i]
		if a == "--base" and i + 1 < args.size():
			base_arg = args[i + 1]
			i += 2
		elif a == "--src" and i + 1 < args.size():
			src_arg = args[i + 1]
			i += 2
		elif a == "--out" and i + 1 < args.size():
			out_arg = args[i + 1]
			i += 2
		elif a == "--patch-base" and i + 1 < args.size():
			patch_base = args[i + 1]
			i += 2
		elif a == "--character" and i + 1 < args.size():
			for part in args[i + 1].split(","):
				var cleaned := part.strip_edges()
				if not cleaned.is_empty():
					chars.append(cleaned)
			i += 2
		elif a == "--validate-only":
			validate_only = true
			i += 1
		elif a == "--no-patch-chain":
			no_patch_chain = true
			i += 1
		elif a == "--dev":
			dev_mode = true
			i += 1
		else:
			printerr("Unknown or incomplete argument: %s" % a)
			quit(2)
			return

	var base_dir := ProjectSettings.globalize_path("res://").simplify_path() if base_arg.is_empty() else _resolve_path(base_arg, mod_root)
	var src_dir := _resolve_path(src_arg, mod_root)
	var out_dir := _resolve_path(out_arg, mod_root)

	var res := run_build({
		"base_dir": base_dir,
		"src_dir": src_dir,
		"out_dir": out_dir,
		"mod_root": mod_root,
		"patch_base": patch_base,
		"characters": chars,
		"validate_only": validate_only,
		"no_patch_chain": no_patch_chain,
		"dev_mode": dev_mode,
	})

	if not res["ok"]:
		printerr("BUILD FAILED: %s" % str(res["error"]))
		quit(1)
		return

	for w in res["warnings"]:
		print("WARNING: %s" % str(w))
	print("Validated characters: %s" % ", ".join(res["characters"]))
	if not validate_only:
		for pck in res["canonical_pcks"]:
			print("Built canonical PCK: %s" % str(pck))
		if not str(res["patch_chain_pck"]).is_empty():
			print("Built patch-chain PCK: %s" % str(res["patch_chain_pck"]))
	quit(0)
