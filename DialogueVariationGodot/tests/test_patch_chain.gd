extends SceneTree
## Godot unit tests for patch_chain.gd and install_rename.gd.

const PatchChain = preload("res://Mods/DialogueVariationGodot/tools/patch_chain.gd")
const InstallRename = preload("res://Mods/DialogueVariationGodot/tools/install_rename.gd")


static func _check(cond: bool, msg: String, errs: Array[String]) -> void:
	if not cond:
		errs.append(msg)


static func _cleanup_dir(dir_path: String) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	for s in da.get_directories():
		_cleanup_dir(dir_path.path_join(s))
	for f in da.get_files():
		da.remove(f)
	DirAccess.remove_absolute(dir_path)


static func _touch(path: String, text: String) -> void:
	var fa := FileAccess.open(path, FileAccess.WRITE)
	fa.store_string(text)
	fa.close()


static func run_tests() -> Dictionary:
	var errs: Array[String] = []
	var mv := PatchChain.micro_version_for("1.07")
	_check(mv["ok"] and mv["target"] == "1.07.1", "micro_version_for failed", errs)
	var mv_chain := PatchChain.micro_version_for("1.07.7")
	_check(mv_chain["ok"] and mv_chain["target"] == "1.07.8", "chained micro_version_for failed", errs)
	_check(PatchChain.version_numbers("1.07.1") > PatchChain.version_numbers("1.07"), "1.07.1 must sort after 1.07", errs)
	_check(PatchChain.version_numbers("1.08") > PatchChain.version_numbers("1.07.1"), "1.08 must sort after 1.07.1", errs)
	_check(PatchChain.version_numbers("1.07.10") > PatchChain.version_numbers("1.07.9"), "1.07.10 must sort after 1.07.9", errs)

	var fn := PatchChain.patch_chain_filename("1.07")
	_check(fn["ok"] and fn["filename"] == "%s1.07-1.07.1.pck" % PatchChain.PATCH_PREFIX, "filename mismatch", errs)
	_check(not PatchChain.validate_patch_target("1.07", "1.08")["ok"], "must reject <base>-<next>", errs)
	_check(not PatchChain.patch_chain_filename("1.07", "1.08")["ok"], "must reject explicit 1.08 target", errs)

	var official := "%s1.05-1.07.pck" % PatchChain.PATCH_PREFIX
	var mod_107 := "%s1.07-1.07.1.pck" % PatchChain.PATCH_PREFIX
	var future_official := "%s1.07-1.08.pck" % PatchChain.PATCH_PREFIX
	var mod_108 := "%s1.08-1.08.1.pck" % PatchChain.PATCH_PREFIX

	_check(PatchChain.resolve_patch_chain(PackedStringArray([official, mod_107]), "1.05") == [official, mod_107], "current chain failed", errs)
	_check(PatchChain.resolve_patch_chain(PackedStringArray([official, mod_107, future_official]), "1.05") == [official, future_official], "future official must win", errs)
	_check(PatchChain.resolve_patch_chain(PackedStringArray([official, mod_107, future_official, mod_108]), "1.05") == [official, future_official, mod_108], "rebuilt chain failed", errs)

	# Creator chain (1.07 -> 1.07.7) followed by our split chain (+ optional LlmDialogue).
	var creator_chain := PackedStringArray([
		official,
		"%s1.07-1.07.2.pck" % PatchChain.PATCH_PREFIX,
		"%s1.07.2-1.07.3.pck" % PatchChain.PATCH_PREFIX,
		"%s1.07.3-1.07.4.pck" % PatchChain.PATCH_PREFIX,
		"%s1.07.4-1.07.5.pck" % PatchChain.PATCH_PREFIX,
		"%s1.07.5-1.07.6.pck" % PatchChain.PATCH_PREFIX,
		"%s1.07.6-1.07.7.pck" % PatchChain.PATCH_PREFIX,
	])
	var split_files := creator_chain.duplicate()
	split_files.append("%s1.07.7-1.07.8.pck" % PatchChain.PATCH_PREFIX)
	split_files.append("%s1.07.8-1.07.9.pck" % PatchChain.PATCH_PREFIX)
	split_files.append("%s1.07.9-1.07.10.pck" % PatchChain.PATCH_PREFIX)
	var split_expected := Array(creator_chain)
	split_expected.append_array([
		"%s1.07.7-1.07.8.pck" % PatchChain.PATCH_PREFIX,
		"%s1.07.8-1.07.9.pck" % PatchChain.PATCH_PREFIX,
		"%s1.07.9-1.07.10.pck" % PatchChain.PATCH_PREFIX,
	])
	_check(PatchChain.resolve_patch_chain(split_files, "1.05") == split_expected, "split chain resolution failed", errs)
	_check(PatchChain.resolve_patch_chain(PackedStringArray([official, mod_107,
		"%s1.07.1-1.07.2.pck" % PatchChain.PATCH_PREFIX,
		future_official,
	]), "1.05") == [official, future_official], "future official must win over split start", errs)

	var tmp := OS.get_temp_dir().path_join("dv_godot_install_%d" % Time.get_ticks_usec())
	var game_dir := tmp.path_join("game")
	DirAccess.make_dir_recursive_absolute(game_dir)
	_touch(game_dir.path_join(official), "official")
	_touch(game_dir.path_join(mod_107), "old-mod")
	var det1 := InstallRename.detect_effective_base_version(game_dir, "1.05")
	_check(det1["ok"] and det1["version"] == "1.07", "expected effective base 1.07", errs)

	_touch(game_dir.path_join(future_official), "official2")
	var det2 := InstallRename.detect_effective_base_version(game_dir, "1.05")
	_check(det2["ok"] and det2["version"] == "1.08", "expected effective base 1.08", errs)

	var src_bundle := tmp.path_join("bundle.pck")
	_touch(src_bundle, "new-mod")
	var inst := InstallRename.install_bundle(src_bundle, game_dir, "1.05")
	_check(inst["ok"] and str(inst["dest"]).get_file() == mod_108, "installed bundle filename mismatch", errs)

	_cleanup_dir(tmp)
	return {"ok": errs.is_empty(), "errors": errs, "tests": 5}


func _init() -> void:
	var res := run_tests()
	if not res["ok"]:
		for e in res["errors"]:
			printerr("FAIL [test_patch_chain]: %s" % str(e))
		quit(1)
		return
	print("PASS [test_patch_chain] (%d groups)" % int(res["tests"]))
	quit(0)
