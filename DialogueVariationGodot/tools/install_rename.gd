extends SceneTree
## Optional installer/renamer that detects official patch target and emits <base>-<base>.1.pck.

const PatchChain = preload("res://Mods/DialogueVariationGodot/tools/patch_chain.gd")


static func _err(msg: String) -> Dictionary:
	return {"ok": false, "error": msg}


static func detect_effective_base_version(
	game_dir: String,
	exe_base_version: String,
	prefix: String = PatchChain.PATCH_PREFIX
) -> Dictionary:
	var da := DirAccess.open(game_dir)
	if da == null:
		return _err("Game directory not found: %s" % game_dir)

	var official: PackedStringArray = PackedStringArray()
	var files := Array(da.get_files())
	files.sort()
	for f in files:
		var fname := str(f)
		var parsed := PatchChain.parse_patch_filename(fname, prefix)
		if parsed.is_empty():
			continue
		var from_v := str(parsed[0])
		var to_v := str(parsed[1])
		# Ignore existing fail-safe mod bundles (<base>-<base>.1).
		if to_v == "%s.1" % from_v:
			continue
		official.append(fname)

	var chain := PatchChain.resolve_patch_chain(official, exe_base_version, prefix)
	if chain.is_empty():
		return {"ok": true, "version": exe_base_version}
	var last_parsed := PatchChain.parse_patch_filename(chain[chain.size() - 1], prefix)
	return {"ok": true, "version": str(last_parsed[1])}


static func install_bundle(
	source_pck: String,
	game_dir: String,
	exe_base_version: String,
	prefix: String = PatchChain.PATCH_PREFIX
) -> Dictionary:
	if not FileAccess.file_exists(source_pck):
		return _err("Bundle PCK not found: %s" % source_pck)
	var base_res := detect_effective_base_version(game_dir, exe_base_version, prefix)
	if not base_res["ok"]:
		return base_res
	var fn_res := PatchChain.patch_chain_filename(str(base_res["version"]), "", prefix)
	if not fn_res["ok"]:
		return fn_res
	var dest := game_dir.path_join(str(fn_res["filename"]))
	var copy_err := DirAccess.copy_absolute(source_pck, dest)
	if copy_err != OK:
		return _err("Failed to copy bundle to %s (err=%d)" % [dest, copy_err])
	return {"ok": true, "dest": dest, "effective_base": str(base_res["version"])}


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var bundle := ""
	var game_dir := ""
	var exe_ver := "1.05"
	var i := 0
	while i < args.size():
		if args[i] == "--bundle" and i + 1 < args.size():
			bundle = args[i + 1]
			i += 2
		elif args[i] == "--game-dir" and i + 1 < args.size():
			game_dir = args[i + 1]
			i += 2
		elif args[i] == "--exe-version" and i + 1 < args.size():
			exe_ver = args[i + 1]
			i += 2
		else:
			printerr("Unknown argument: %s" % args[i])
			quit(2)
			return

	if bundle.is_empty() or game_dir.is_empty():
		printerr("Usage: --bundle <pck> --game-dir <dir> [--exe-version 1.05]")
		quit(2)
		return

	var res := install_bundle(bundle, game_dir, exe_ver)
	if not res["ok"]:
		printerr("INSTALL FAILED: %s" % str(res["error"]))
		quit(1)
		return
	print("Installed bundle as %s" % str(res["dest"]))
	quit(0)
