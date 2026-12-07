extends SceneTree
## Unified single-PCK builder combining DialogueVariationGodot, DevParts, and ForeplayCgFix.

const PckWriter = preload("res://Mods/DialogueVariationGodot/tools/pck_writer.gd")
const CsvSource = preload("res://Mods/DialogueVariationGodot/tools/csv_source.gd")
const Validator = preload("res://Mods/DialogueVariationGodot/tools/validate.gd")
const DialogueBuild = preload("res://Mods/DialogueVariationGodot/tools/build.gd")
const DevPartsBuild = preload("res://Mods/DevParts/tools/build.gd")
const ForeplayBuild = preload("res://Mods/ForeplayCgFix/tools/build.gd")

const BUNDLE_ROOT := "res://Mods/Bundle"
const DV_ROOT := "res://Mods/DialogueVariationGodot"
const GDRE_BIN := "/mnt/ntfs/GensokyoMod/tools/gdre_tools.x86_64"
const BYTECODE_REV := "ebc36a7"


func _init() -> void:
	var opts := _parse_args(OS.get_cmdline_user_args())
	var validate_only := bool(opts["validate_only"])
	var patch_from: String = str(opts["patch_from"])
	var patch_to: String = str(opts["patch_to"])
	var base_dir := ProjectSettings.globalize_path("res://")

	var all_files := {}

	# 1. DialogueVariationGodot
	var dv_res := _collect_dialogue_variation(base_dir, patch_from)
	if not bool(dv_res.get("ok", false)):
		printerr("BUILD FAILED (DialogueVariationGodot): ", dv_res.get("error", "unknown error"))
		quit(1)
		return
	var dv_files: Dictionary = dv_res["files"]
	for k in dv_files.keys():
		all_files[k] = dv_files[k]

	# 2. DevParts
	var dp_res := DevPartsBuild.collect_files()
	if not bool(dp_res.get("ok", false)):
		printerr("BUILD FAILED (DevParts): ", dp_res.get("error", "unknown error"))
		quit(1)
		return
	var dp_files: Dictionary = dp_res["files"]
	for k in dp_files.keys():
		if all_files.has(k):
			printerr("BUILD FAILED: file collision on ", k)
			quit(1)
			return
		all_files[k] = dp_files[k]

	# 3. ForeplayCgFix
	var fc_res := ForeplayBuild.collect_files()
	if not bool(fc_res.get("ok", false)):
		printerr("BUILD FAILED (ForeplayCgFix): ", fc_res.get("error", "unknown error"))
		quit(1)
		return
	var fc_files: Dictionary = fc_res["files"]
	for k in fc_files.keys():
		if all_files.has(k):
			printerr("BUILD FAILED: file collision on ", k)
			quit(1)
			return
		all_files[k] = fc_files[k]

	print("Validated unified bundle: DialogueVariation(%d) + DevParts(%d) + ForeplayCgFix(%d) = %d files" % [
		dv_files.size(), dp_files.size(), fc_files.size(), all_files.size()
	])
	if validate_only:
		quit(0)
		return

	var out_dir: String = str(opts["out"])
	if not out_dir.is_absolute_path() and not out_dir.begins_with("res://"):
		out_dir = BUNDLE_ROOT.path_join(out_dir)
	var abs_out := ProjectSettings.globalize_path(out_dir)
	DirAccess.make_dir_recursive_absolute(abs_out)

	var gdc_res := _compile_scripts_to_gdc(all_files, abs_out)
	if not bool(gdc_res.get("ok", false)):
		printerr("BUILD FAILED (GDC): ", gdc_res.get("error", "compile failed"))
		quit(1)
		return
	var compiled_count: int = int(gdc_res["count"])
	print("Compiled ", compiled_count, " scripts to .gdc (bytecode ", BYTECODE_REV, ")")

	var pck_name := "ふしだら幻想郷_patch_%s-%s.pck" % [patch_from, patch_to]
	var pck_path := abs_out.path_join(pck_name)
	var wr := PckWriter.write_pck(pck_path, all_files, false)
	if not bool(wr.get("ok", false)):
		printerr("BUILD FAILED: ", wr.get("error", "write_pck failed"))
		quit(1)
		return

	print("Built unified PCK: ", pck_path)
	quit(0)


func _collect_dialogue_variation(base_dir: String, patch_from: String) -> Dictionary:
	var mod_root := ProjectSettings.globalize_path(DV_ROOT)
	var src_dir := mod_root.path_join("src")
	var empty_chars: Array[String] = []
	var val_res := Validator.validate_workspace(base_dir, mod_root, src_dir, empty_chars, false)
	if not bool(val_res.get("ok", false)):
		return val_res
	var ctx: Dictionary = val_res["ctx"]
	var mod_meta: Dictionary = val_res["mod_meta"]
	var parsed_by_char: Dictionary = val_res["parsed_by_char"]
	var char_ids: Array[String] = []
	for k in parsed_by_char.keys():
		char_ids.append(str(k))
	char_ids.sort()

	var files := {}
	var csv_map := {}
	for cid in char_ids:
		var entry: Dictionary = parsed_by_char[cid]
		csv_map[cid] = entry["path"]
		var base_char: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(base_dir.path_join("data/characters/%s.json" % cid)))
		var base_i18n := {}
		for loc in Validator.RELEASE_LOCALES:
			var lp := base_dir.path_join("data/i18n/%s/characters/%s.json" % [loc, cid])
			base_i18n[loc] = JSON.parse_string(FileAccess.get_file_as_string(lp)) if FileAccess.file_exists(lp) else {}
		var m_res := DialogueBuild.merge_character(cid, entry["rows"], base_char, base_i18n)
		if not m_res["ok"]:
			return m_res
		var vm_res := Validator.validate_merged_character(cid, base_char, m_res["merged_char"], base_i18n, m_res["merged_i18n"], ctx)
		if not vm_res["ok"]:
			return vm_res
		files["res://data/characters/%s.json" % cid] = DialogueBuild.deterministic_json_bytes(m_res["merged_char"])
		for loc in Validator.RELEASE_LOCALES:
			files["res://data/i18n/%s/characters/%s.json" % [loc, cid]] = DialogueBuild.deterministic_json_bytes(m_res["merged_i18n"][loc])

	var bundle_manifest := DialogueBuild._build_manifest(mod_meta, str(ctx["fingerprint"]), patch_from, "patch_chain", char_ids, csv_map, mod_root, "")
	files["res://dialogue_variation/manifest.json"] = DialogueBuild.deterministic_json_bytes(bundle_manifest)
	return {"ok": true, "files": files}


func _compile_scripts_to_gdc(all_files: Dictionary, abs_out: String) -> Dictionary:
	var stage_dir := abs_out.path_join(".gdc_stage_" + str(OS.get_process_id()))
	DirAccess.make_dir_recursive_absolute(stage_dir)
	var script_paths: Array[String] = []
	for k in all_files.keys():
		var res_path := str(k)
		if res_path.begins_with("res://scripts/") and res_path.ends_with(".gd"):
			script_paths.append(res_path)
	var count := 0
	for res_path in script_paths:
		var rel := res_path.substr(6)
		var gd_abs := stage_dir.path_join(rel)
		DirAccess.make_dir_recursive_absolute(gd_abs.get_base_dir())
		var f := FileAccess.open(gd_abs, FileAccess.WRITE)
		if f == null:
			return {"ok": false, "error": "cannot write " + gd_abs}
		f.store_buffer(all_files[res_path])
		f.close()
		var out_lines := []
		var code := OS.execute(GDRE_BIN, ["--headless", "--compile=" + gd_abs, "--bytecode=" + BYTECODE_REV, "--output=" + gd_abs.get_base_dir()], out_lines, true)
		var gdc_abs := gd_abs.substr(0, gd_abs.length() - 3) + ".gdc"
		if code != 0 or not FileAccess.file_exists(gdc_abs):
			return {"ok": false, "error": "gdre_tools failed for %s (exit %d): %s" % [res_path, code, "\n".join(out_lines)]}
		var gdc_res_path := res_path.substr(0, res_path.length() - 3) + ".gdc"
		all_files[gdc_res_path] = FileAccess.get_file_as_bytes(gdc_abs)
		count += 1
	return {"ok": true, "count": count}


func _parse_args(args: PackedStringArray) -> Dictionary:
	var out := {
		"validate_only": false,
		"patch_from": "1.07.5",
		"patch_to": "1.07.5.1",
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
