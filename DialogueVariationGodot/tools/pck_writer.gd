extends RefCounted
## Godot-native PCKPacker wrapper and GDPC binary reader/verifier (Godot-only).

const FORBIDDEN_BASENAMES := ["project.binary", "project.godot"]
const FORBIDDEN_SUFFIXES := [".gd", ".gdc", ".cs", ".gdextension", ".dll", ".so", ".dylib", ".exe", ".py", ".sh"]


static func _err(msg: String) -> Dictionary:
	return {"ok": false, "error": msg}


static func normalize_res_path(path: String) -> Dictionary:
	var cleaned := path.strip_edges().replace("\\", "/")
	if cleaned.begins_with("res://"):
		cleaned = cleaned.substr(6)
	while cleaned.begins_with("/"):
		cleaned = cleaned.substr(1)
	if cleaned.is_empty():
		return _err("Empty resource path is not allowed.")
	if cleaned.split("/").has(".."):
		return _err("Path traversal is not allowed in PCK entry: %s" % path)
	return {"ok": true, "path": "res://" + cleaned}


static func _validate_overlay_entries(sorted_paths: Array[String]) -> Dictionary:
	var seen := {}
	for res_path in sorted_paths:
		if seen.has(res_path):
			return _err("Duplicate PCK entry path: %s" % res_path)
		seen[res_path] = true
		var rel := res_path.substr(6)
		var base_name := rel.get_file().to_lower()
		if FORBIDDEN_BASENAMES.has(base_name):
			return _err("Forbidden main-pack file in overlay PCK: %s" % res_path)
		for suf in FORBIDDEN_SUFFIXES:
			if base_name.ends_with(suf):
				return _err("Forbidden executable/script file in overlay PCK: %s" % res_path)
	return {"ok": true}


static func _cleanup_dir(dir_path: String) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	for sub in da.get_directories():
		_cleanup_dir(dir_path.path_join(sub))
	for f in da.get_files():
		da.remove(f)
	DirAccess.remove_absolute(dir_path)


static func write_pck(out_path: String, files: Dictionary, overlay_only: bool = true) -> Dictionary:
	var normalized_map := {}
	var sorted_paths: Array[String] = []
	for raw_path in files.keys():
		var norm := normalize_res_path(str(raw_path))
		if not norm["ok"]:
			return norm
		var res_path: String = norm["path"]
		if normalized_map.has(res_path):
			return _err("Duplicate normalized PCK entry path: %s" % res_path)
		var payload = files[raw_path]
		if payload is String:
			payload = (payload as String).to_utf8_buffer()
		elif not (payload is PackedByteArray):
			return _err("Unsupported payload type for %s" % res_path)
		normalized_map[res_path] = payload
		sorted_paths.append(res_path)

	sorted_paths.sort()
	if overlay_only:
		var chk := _validate_overlay_entries(sorted_paths)
		if not chk["ok"]:
			return chk

	var out_dir := out_path.get_base_dir()
	var mk_err := DirAccess.make_dir_recursive_absolute(out_dir)
	if mk_err != OK:
		return _err("Failed to create output directory %s (err=%d)" % [out_dir, mk_err])

	var stage_dir := out_dir.path_join(".pck_stage_%d" % Time.get_ticks_usec())
	var st_err := DirAccess.make_dir_recursive_absolute(stage_dir)
	if st_err != OK:
		return _err("Failed to create staging directory %s (err=%d)" % [stage_dir, st_err])

	var packer := PCKPacker.new()
	var start_err := packer.pck_start(out_path)
	if start_err != OK:
		_cleanup_dir(stage_dir)
		return _err("PCKPacker.pck_start failed for %s (err=%d)" % [out_path, start_err])

	for i in sorted_paths.size():
		var res_path := sorted_paths[i]
		var staged_file := stage_dir.path_join("item_%04d.bin" % i)
		var fa := FileAccess.open(staged_file, FileAccess.WRITE)
		if fa == null:
			_cleanup_dir(stage_dir)
			return _err("Failed to write staged file %s" % staged_file)
		fa.store_buffer(normalized_map[res_path])
		fa.close()
		var add_err := packer.add_file(res_path, staged_file)
		if add_err != OK:
			_cleanup_dir(stage_dir)
			return _err("PCKPacker.add_file failed for %s (err=%d)" % [res_path, add_err])

	var flush_err := packer.flush(true)
	_cleanup_dir(stage_dir)
	if flush_err != OK:
		return _err("PCKPacker.flush failed for %s (err=%d)" % [out_path, flush_err])

	return {"ok": true, "path": out_path, "paths": sorted_paths}


static func _md5_bytes(data: PackedByteArray) -> PackedByteArray:
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_MD5)
	hc.update(data)
	return hc.finish()


static func read_pck(pck_path: String) -> Dictionary:
	if not FileAccess.file_exists(pck_path):
		return _err("PCK file not found: %s" % pck_path)
	var fa := FileAccess.open(pck_path, FileAccess.READ)
	if fa == null:
		return _err("Failed to open PCK file: %s" % pck_path)
	var total_len := fa.get_length()
	if total_len < 100:
		return _err("PCK file is truncated.")

	var magic := fa.get_buffer(4).get_string_from_ascii()
	if magic != "GDPC":
		return _err("Invalid PCK magic: '%s'" % magic)

	var pack_version := fa.get_32()
	var _major := fa.get_32()
	var _minor := fa.get_32()
	var _patch := fa.get_32()
	var flags := fa.get_32()
	var file_base := fa.get_64()
	var dir_pos := 96
	if pack_version >= 3:
		dir_pos = fa.get_64()
	elif pack_version != 2:
		return _err("Unsupported PCK version: %d" % pack_version)

	fa.seek(dir_pos)
	var file_count := fa.get_32()
	var entries := {}

	for _i in file_count:
		var path_len := fa.get_32()
		var raw_path := fa.get_buffer(path_len)
		var trim_len := raw_path.size()
		while trim_len > 0 and raw_path[trim_len - 1] == 0:
			trim_len -= 1
		var entry_path := raw_path.slice(0, trim_len).get_string_from_utf8()
		var res_norm := normalize_res_path(entry_path)
		if not res_norm["ok"]:
			return res_norm
		var res_path: String = res_norm["path"]

		var ofs := fa.get_64()
		var size := fa.get_64()
		var expected_md5 := fa.get_buffer(16)
		var entry_flags := fa.get_32()
		if (entry_flags & 1) != 0:
			return _err("Encrypted PCK entries are unsupported: %s" % res_path)

		var abs_ofs := file_base + ofs
		var saved_pos := fa.get_position()
		fa.seek(abs_ofs)
		var payload := fa.get_buffer(size)
		fa.seek(saved_pos)
		if payload.size() != size:
			return _err("Truncated payload for %s" % res_path)
		if _md5_bytes(payload) != expected_md5:
			return _err("MD5 mismatch for %s" % res_path)
		entries[res_path] = payload

	return {"ok": true, "entries": entries, "pack_version": pack_version}
