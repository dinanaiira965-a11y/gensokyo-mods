extends SceneTree

func _init() -> void:
	var pck_path := ProjectSettings.globalize_path("res://Mods/Bundle/dist/ふしだら幻想郷_patch_1.07.7-1.07.8.pck")
	var ok := ProjectSettings.load_resource_pack(pck_path)
	print("load_resource_pack=", ok)
	if not ok:
		printerr("FAIL: could not load ", pck_path)
		quit(1)
		return
	var failed := false
	for p in [
		"res://scripts/dev_parts.gd",
		"res://Mods/DevParts/src/dev_log.gd",
		"res://scripts/state.gd",
		"res://scripts/clock.gd",
		"res://scripts/new_game.gd",
		"res://scripts/scene_sex.gd",
		"res://scripts/scene_sex_options.gd",
		"res://scripts/ui/overlays/heroine_page.gd",
		"res://scripts/ui/main.gd",
		"res://scripts/commands.gd",
		"res://scripts/rival.gd",
		"res://scripts/events_rumor.gd",
	]:
		var exists := FileAccess.file_exists(p)
		print("exists ", p, " -> ", exists)
		if not exists:
			failed = true
	if failed:
		quit(1)
		return
	quit(0)
