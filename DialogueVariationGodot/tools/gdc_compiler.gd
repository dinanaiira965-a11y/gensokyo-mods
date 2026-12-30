extends RefCounted
## Shared helper: compile res://scripts/**/*.gd entries of a file map to .gdc via gdre_tools.
## Adds the .gdc keys in place to `all_files` and returns {"ok": true, "count": n}.

const BYTECODE_REV := "ebc36a7"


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


static func get_gdre_bin() -> String:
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


static func compile_scripts(all_files: Dictionary, abs_out: String, stage_prefix: String = ".gdc_stage_") -> Dictionary:
	var stage_dir := abs_out.path_join(stage_prefix + str(OS.get_process_id()))
	DirAccess.make_dir_recursive_absolute(stage_dir)
	var script_paths: Array[String] = []
	for k in all_files.keys():
		var res_path := str(k)
		if res_path.begins_with("res://scripts/") and res_path.ends_with(".gd"):
			script_paths.append(res_path)
	script_paths.sort()
	var gdre_bin := get_gdre_bin()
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
		var code := OS.execute(gdre_bin, ["--headless", "--compile=" + gd_abs, "--bytecode=" + BYTECODE_REV, "--output=" + gd_abs.get_base_dir()], out_lines, true)
		var gdc_abs := gd_abs.substr(0, gd_abs.length() - 3) + ".gdc"
		if code != 0 or not FileAccess.file_exists(gdc_abs):
			return {"ok": false, "error": "gdre_tools failed for %s (exit %d): %s" % [res_path, code, "\n".join(out_lines)]}
		var gdc_res_path := res_path.substr(0, res_path.length() - 3) + ".gdc"
		all_files[gdc_res_path] = FileAccess.get_file_as_bytes(gdc_abs)
		count += 1
	_remove_dir(stage_dir)
	return {"ok": true, "count": count}


static func _remove_dir(dir_path: String) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	for s in da.get_directories():
		_remove_dir(dir_path.path_join(s))
	for f in da.get_files():
		da.remove(f)
	da.list_dir_end()
	DirAccess.remove_absolute(dir_path)
