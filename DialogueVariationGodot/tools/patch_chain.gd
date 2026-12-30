extends RefCounted
## PatchLoader-compatible version parsing, micro-version naming, and chain simulation.

const PATCH_PREFIX := "ふしだら幻想郷_patch_"
const PATCH_EXT := ".pck"


static func _err(msg: String) -> Dictionary:
	return {"ok": false, "error": msg}


static func is_version(v: String) -> bool:
	if v.is_empty():
		return false
	for part in v.split("."):
		if part.is_empty() or not part.is_valid_int() or int(part) < 0:
			return false
		for i in part.length():
			var c := part.unicode_at(i)
			if c < 48 or c > 57:
				return false
	return true


static func version_numbers(v: String) -> Array[int]:
	var out: Array[int] = []
	for part in v.split("."):
		out.append(int(part))
	return out


static func parse_patch_filename(file_name: String, prefix: String = PATCH_PREFIX) -> Array:
	var base_name := file_name.get_file()
	if not base_name.begins_with(prefix) or not base_name.ends_with(PATCH_EXT):
		return []
	var body := base_name.substr(prefix.length(), base_name.length() - prefix.length() - PATCH_EXT.length())
	var parts := body.split("-")
	if parts.size() != 2 or not is_version(parts[0]) or not is_version(parts[1]):
		return []
	return [parts[0], parts[1]]


static func pick_patch(files: PackedStringArray, base_version: String, prefix: String = PATCH_PREFIX) -> String:
	var best := ""
	var best_to: Array[int] = []
	var base_nums := version_numbers(base_version)
	for f in files:
		var parsed := parse_patch_filename(f, prefix)
		if parsed.is_empty() or parsed[0] != base_version:
			continue
		var to := version_numbers(parsed[1])
		if to > base_nums and (best.is_empty() or to > best_to):
			best = f.get_file()
			best_to = to
	return best


static func resolve_patch_chain(files: PackedStringArray, exe_base_version: String, prefix: String = PATCH_PREFIX) -> Array[String]:
	var out: Array[String] = []
	var cur := exe_base_version
	while true:
		var chosen := pick_patch(files, cur, prefix)
		if chosen.is_empty():
			break
		out.append(chosen)
		cur = parse_patch_filename(chosen, prefix)[1]
	return out


static func micro_version_for(base_version: String) -> Dictionary:
	if not is_version(base_version):
		return _err("Unsupported base version for micro-versioning: '%s'" % base_version)
	var parts := base_version.split(".")
	var target := ""
	if parts.size() <= 2:
		target = "%s.1" % base_version
	else:
		parts[parts.size() - 1] = str(int(parts[parts.size() - 1]) + 1)
		target = ".".join(parts)
	if not (version_numbers(target) > version_numbers(base_version)):
		return _err("Micro-version %s does not sort after %s" % [target, base_version])
	return {"ok": true, "target": target}


static func validate_patch_target(base_version: String, target_version: String) -> Dictionary:
	var mv := micro_version_for(base_version)
	if not mv["ok"]:
		return mv
	var expected: String = mv["target"]
	if target_version != expected:
		return _err("Patch-chain target '%s' is forbidden; must be fail-safe micro-version '%s' (never <base>-<next>)." % [target_version, expected])
	return {"ok": true}


static func patch_chain_filename(base_version: String, target_version: String = "", prefix: String = PATCH_PREFIX) -> Dictionary:
	var mv := micro_version_for(base_version)
	if not mv["ok"]:
		return mv
	var resolved_target := str(mv["target"]) if target_version.is_empty() else target_version
	var chk := validate_patch_target(base_version, resolved_target)
	if not chk["ok"]:
		return chk
	return {"ok": true, "filename": "%s%s-%s%s" % [prefix, base_version, resolved_target, PATCH_EXT], "target": resolved_target}


static func read_project_version(base_dir: String) -> Dictionary:
	var project_godot := base_dir.path_join("project.godot")
	if not FileAccess.file_exists(project_godot):
		return _err("project.godot not found in %s" % base_dir)
	var text := FileAccess.get_file_as_string(project_godot)
	var re := RegEx.create_from_string("(?m)^config/version=\"([^\"]+)\"\\s*$")
	var m := re.search(text)
	if m == null:
		return _err("application/config/version not found in %s" % project_godot)
	var ver := m.get_string(1).strip_edges()
	if not is_version(ver):
		return _err("Non-numeric project version '%s' in %s" % [ver, project_godot])
	return {"ok": true, "version": ver}
