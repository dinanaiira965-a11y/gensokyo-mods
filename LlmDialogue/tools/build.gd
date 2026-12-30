extends SceneTree

const PckWriter = preload("res://Mods/DialogueVariationGodot/tools/pck_writer.gd")
const BYTECODE_VER := "ebc36a7"
const OUT_PCK := "res://Mods/LlmDialogue/dist/ふしだら幻想郷_patch_1.07.9-1.07.10.pck"


static func _read_dotenv_var(key: String) -> String:
	for env_path in ["res://Mods/.env", "res://.env"]:
		if not FileAccess.file_exists(env_path):
			continue
		var txt := FileAccess.get_file_as_string(env_path)
		for raw_line in txt.split("\n"):
			var line := raw_line.strip_edges()
			if line.is_empty() or line.begins_with("#"):
				continue
			var eq := line.find("=")
			if eq == -1:
				continue
			if line.substr(0, eq).strip_edges() == key:
				var val := line.substr(eq + 1).strip_edges()
				if (val.begins_with("\"") and val.ends_with("\"")) or (val.begins_with("'") and val.ends_with("'")):
					val = val.substr(1, val.length() - 2)
				return val
	return ""


static func _get_gdre_bin() -> String:
	var env_bin := OS.get_environment("GDRE_BIN").strip_edges()
	if not env_bin.is_empty():
		return env_bin
	var dotenv_bin := _read_dotenv_var("GDRE_BIN")
	if not dotenv_bin.is_empty():
		return dotenv_bin
	var is_win := OS.get_name() == "Windows"
	var exe_names := ["gdre_tools.exe"] if is_win else ["gdre_tools.x86_64", "gdre_tools"]
	var parent_dir := ProjectSettings.globalize_path("res://").simplify_path().path_join("..").simplify_path()
	var tools_dir := parent_dir.path_join("tools")
	for exe in exe_names:
		var direct := tools_dir.path_join(exe)
		if FileAccess.file_exists(direct):
			return direct
	var da := DirAccess.open(tools_dir)
	if da != null:
		da.list_dir_begin()
		var entry := da.get_next()
		while not entry.is_empty():
			if da.current_is_dir() and not entry.begins_with("."):
				for exe in exe_names:
					var sub := tools_dir.path_join(entry).path_join(exe)
					if FileAccess.file_exists(sub):
						da.list_dir_end()
						return sub
			entry = da.get_next()
		da.list_dir_end()
	return exe_names[0]


func _init() -> void:
	var opt_path := "res://scripts/ui/overlays/options_menu.gd"
	if not FileAccess.file_exists(opt_path):
		printerr("BUILD FAILED: missing ", opt_path)
		quit(1)
		return
	var src := FileAccess.get_file_as_string(opt_path)
	var anchor := "\t_op_skip = _switch(p, \"OP をスキップ\", \"op_skip\", \"ニューゲームの最初の OP（と遊び方）を出さずに始める。ニューゲームで OP を最後まで読むと自動でオンになる\")"
	var idx := src.find(anchor)
	if idx == -1:
		printerr("BUILD FAILED: anchor not found in options_menu.gd")
		quit(1)
		return
	var with_call := src.substr(0, idx + anchor.length()) + "\n\tLlmDialogue.build_options_panel(p)" + src.substr(idx + anchor.length())
	var ext_end := with_call.find("\n")
	var patched_opt := with_call.substr(0, ext_end + 1) + "const LlmDialogue = preload(\"res://scripts/llm_dialogue.gd\")\n" + with_call.substr(ext_end + 1)

	var dlg_path := "res://scripts/dialogue.gd"
	if not FileAccess.file_exists(dlg_path):
		printerr("BUILD FAILED: missing ", dlg_path)
		quit(1)
		return
	var dlg_src := FileAccess.get_file_as_string(dlg_path)
	var pick_anchor := "static func pick(state: State, id: String, key: String, tags: Array, extra_vars: Dictionary = {}) -> String:\n\tvar entry: = pick_entry(state, id, key, tags)"
	var pick_repl := "static func pick(state: State, id: String, key: String, tags: Array, extra_vars: Dictionary = {}) -> String:\n\tvar llm_entry: = LlmDialogue.get_cached_entry(state, id, key, tags)\n\tvar entry: = llm_entry if not llm_entry.is_empty() else pick_entry(state, id, key, tags)\n\tif llm_entry.is_empty():\n\t\tLlmDialogue.maybe_request_to_log(state, id, key, tags)"
	if dlg_src.find(pick_anchor) == -1:
		printerr("BUILD FAILED: pick anchor not found in dialogue.gd")
		quit(1)
		return
	dlg_src = dlg_src.replace(pick_anchor, pick_repl)
	var thought_anchor := "return render(state, id, key, pick_entry(state, id, key, tags, false), tags, {}, false, false)"
	var thought_repl := "var llm_entry: = LlmDialogue.maybe_override_thought(state, id, key, tags)\n\tvar entry: = llm_entry if not llm_entry.is_empty() else pick_entry(state, id, key, tags, false)\n\treturn render(state, id, key, entry, tags, {}, false, false)"
	if dlg_src.find(thought_anchor) == -1:
		printerr("BUILD FAILED: thought anchor not found in dialogue.gd")
		quit(1)
		return
	dlg_src = dlg_src.replace(thought_anchor, thought_repl)
	var dlg_ext := dlg_src.find("extends RefCounted")
	if dlg_ext == -1:
		printerr("BUILD FAILED: extends not found in dialogue.gd")
		quit(1)
		return
	var dlg_ext_end := dlg_src.find("\n", dlg_ext)
	var patched_dlg := dlg_src.substr(0, dlg_ext_end + 1) + "const LlmDialogue = preload(\"res://scripts/llm_dialogue.gd\")\n" + dlg_src.substr(dlg_ext_end + 1)

	var stage := ProjectSettings.globalize_path("res://Mods/LlmDialogue/dist/.gdc_stage")
	DirAccess.make_dir_recursive_absolute(stage + "/scripts/ui/overlays")
	var f1 := FileAccess.open(stage + "/scripts/llm_dialogue.gd", FileAccess.WRITE)
	f1.store_string(FileAccess.get_file_as_string("res://Mods/LlmDialogue/src/llm_dialogue.gd"))
	f1.close()
	var f2 := FileAccess.open(stage + "/scripts/ui/overlays/options_menu.gd", FileAccess.WRITE)
	f2.store_string(patched_opt)
	f2.close()
	var f3 := FileAccess.open(stage + "/scripts/dialogue.gd", FileAccess.WRITE)
	f3.store_string(patched_dlg)
	f3.close()

	var gdre_bin := _get_gdre_bin()
	for gd_rel: String in ["scripts/llm_dialogue.gd", "scripts/ui/overlays/options_menu.gd", "scripts/dialogue.gd"]:
		var gd_abs: String = stage + "/" + gd_rel
		var gdc_abs: String = gd_abs.substr(0, gd_abs.length() - 3) + ".gdc"
		if FileAccess.file_exists(gdc_abs):
			DirAccess.remove_absolute(gdc_abs)
		var out := []
		var code := OS.execute(gdre_bin, ["--headless", "--compile=" + gd_abs, "--bytecode=" + BYTECODE_VER, "--output=" + gd_abs.get_base_dir()], out, true)
		if code != 0 or not FileAccess.file_exists(gdc_abs):
			printerr("BUILD FAILED (gdre_tools) for ", gd_rel, ": ", "\n".join(out))
			quit(1)
			return

	var files := {
		"res://scripts/llm_dialogue.gd": FileAccess.get_file_as_bytes(stage + "/scripts/llm_dialogue.gd"),
		"res://scripts/llm_dialogue.gdc": FileAccess.get_file_as_bytes(stage + "/scripts/llm_dialogue.gdc"),
		"res://scripts/ui/overlays/options_menu.gd": FileAccess.get_file_as_bytes(stage + "/scripts/ui/overlays/options_menu.gd"),
		"res://scripts/ui/overlays/options_menu.gdc": FileAccess.get_file_as_bytes(stage + "/scripts/ui/overlays/options_menu.gdc"),
		"res://scripts/dialogue.gd": FileAccess.get_file_as_bytes(stage + "/scripts/dialogue.gd"),
		"res://scripts/dialogue.gdc": FileAccess.get_file_as_bytes(stage + "/scripts/dialogue.gdc"),
	}
	var res := PckWriter.write_pck(ProjectSettings.globalize_path(OUT_PCK), files, false)
	if not bool(res.get("ok", false)):
		printerr("BUILD FAILED (PckWriter): ", res.get("error", ""))
		quit(1)
		return
	print("Built LlmDialogue PCK: ", ProjectSettings.globalize_path(OUT_PCK))
	quit(0)
