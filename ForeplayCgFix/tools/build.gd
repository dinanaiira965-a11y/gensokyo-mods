extends SceneTree
## Headless Godot build tool for ForeplayCgFix standalone .pck mod.

const PckWriter = preload("res://Mods/DialogueVariationGodot/tools/pck_writer.gd")

const MOD_ROOT := "res://Mods/ForeplayCgFix"
const SRC_CFG := MOD_ROOT + "/src/data/foreplay_window.json"
const MOD_META := MOD_ROOT + "/mod.json"

const BASE_FACE_WINDOW := "res://scripts/ui/face_window_view.gd"
const BASE_SEX_SCENE := "res://scripts/ui/overlays/sex_scene.gd"


static func collect_files() -> Dictionary:
	var meta_text := FileAccess.get_file_as_string(MOD_META)
	var meta: Variant = JSON.parse_string(meta_text)
	if typeof(meta) != TYPE_DICTIONARY:
		return {"ok": false, "error": "invalid mod.json"}
	var cfg_bytes := FileAccess.get_file_as_bytes(SRC_CFG)
	if cfg_bytes.is_empty():
		return {"ok": false, "error": "missing " + SRC_CFG}
	var cfg: Variant = JSON.parse_string(cfg_bytes.get_string_from_utf8())
	if typeof(cfg) != TYPE_DICTIONARY or not bool((cfg as Dictionary).get("enabled", false)):
		return {"ok": false, "error": "foreplay_window.json must parse as Dictionary with enabled=true"}
	var patched_face := _patch_face_window(_read_base_script(BASE_FACE_WINDOW))
	if not bool(patched_face["ok"]):
		return patched_face
	var patched_scene := _patch_sex_scene(_read_base_script(BASE_SEX_SCENE))
	if not bool(patched_scene["ok"]):
		return patched_scene
	return {
		"ok": true,
		"meta": meta,
		"acts": (cfg as Dictionary).get("acts", []),
		"files": {
			"res://data/foreplay_window.json": cfg_bytes,
			BASE_FACE_WINDOW: str(patched_face["text"]).to_utf8_buffer(),
			BASE_SEX_SCENE: str(patched_scene["text"]).to_utf8_buffer(),
		},
	}


func _init() -> void:
	var opts := _parse_args(OS.get_cmdline_user_args())
	var validate_only := bool(opts["validate_only"])
	var collected := collect_files()
	if not bool(collected.get("ok", false)):
		printerr("BUILD FAILED: ", collected.get("error", "collect_files failed"))
		quit(1)
		return
	var meta: Dictionary = collected["meta"]
	var acts: Array = collected["acts"]
	var files: Dictionary = collected["files"]
	print("Validated ForeplayCgFix: enabled=true acts=", acts, " + missionary face_window")
	if validate_only:
		quit(0)
		return

	var patch_from: String = str(opts["patch_from"])
	if patch_from.is_empty():
		patch_from = str((meta as Dictionary).get("default_patch_from", "1.07.5"))
	var patch_to: String = str(opts["patch_to"])
	if patch_to.is_empty():
		patch_to = str((meta as Dictionary).get("default_patch_to", "1.07.5.1"))

	var prefix: String = str((meta as Dictionary).get("patch_prefix", "ふしだら幻想郷_patch_"))
	var out_dir: String = str(opts["out"])
	if not out_dir.is_absolute_path() and not out_dir.begins_with("res://"):
		out_dir = MOD_ROOT.path_join(out_dir)

	var abs_out := ProjectSettings.globalize_path(out_dir)
	DirAccess.make_dir_recursive_absolute(abs_out)
	var pck_name := "%s%s-%s.pck" % [prefix, patch_from, patch_to]
	var pck_path := abs_out.path_join(pck_name)

	var wr := PckWriter.write_pck(pck_path, files, false)
	if not bool(wr.get("ok", false)):
		printerr("BUILD FAILED: ", wr.get("error", "write_pck failed"))
		quit(1)
		return

	print("Built ForeplayCgFix PCK: ", pck_path)
	quit(0)


static func _read_base_script(res_path: String) -> String:
	var v1075 := "/tmp/v1075_src/" + res_path.substr(6)
	if FileAccess.file_exists(v1075):
		return FileAccess.get_file_as_string(v1075)
	return FileAccess.get_file_as_string(res_path)


static func _patch_face_window(src: String) -> Dictionary:
	var target := "\treturn p_cg in cfg.get(\"cgs\", []) and cfg.get(\"rects\", {}).has(id) and CgView.has_cg(id, str(cfg.get(\"from\", \"\")))"
	if src.find(target) == -1:
		return {"ok": false, "error": "face_window_view.gd anchor not found"}
	var repl := "\treturn (p_cg == \"foreplay\" or p_cg in cfg.get(\"cgs\", [])) and cfg.get(\"rects\", {}).has(id) and CgView.has_cg(id, str(cfg.get(\"from\", \"\")))"
	return {"ok": true, "text": src.replace(target, repl)}


static func _patch_sex_scene(src: String) -> Dictionary:
	var call_target := "\t_show_foreplay(s, id)"
	var sig_target := "func _show_foreplay(s: State, id: String) -> void :"
	var body_target := "\t_foreplay.show_peek(peek)"
	if src.find(call_target) == -1:
		return {"ok": false, "error": "sex_scene.gd _show_foreplay call anchor not found"}
	if src.find(sig_target) == -1:
		return {"ok": false, "error": "sex_scene.gd _show_foreplay signature anchor not found"}
	if src.find(body_target) == -1:
		return {"ok": false, "error": "sex_scene.gd show_peek anchor not found"}

	var out := src.replace(call_target, "\t_show_foreplay(s, id, face)")
	out = out.replace(sig_target, "func _show_foreplay(s: State, id: String, face: String = \"blush\") -> void :")
	var body_repl := "\t_foreplay.show_peek(peek)\n\tif _foreplay.visible:\n\t\t_face_window.cfg = s.data[\"cross_section\"].get(\"face_window\", {})\n\t\t_face_window.top = _band.position.y + _band.size.y + 6.0\n\t\t_face_window.show_for(id, \"foreplay\", face, true)"
	out = out.replace(body_target, body_repl)
	return {"ok": true, "text": out}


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
