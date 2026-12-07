extends SceneTree

func _init() -> void:
	var pck_path := ProjectSettings.globalize_path("res://Mods/Bundle/dist/ふしだら幻想郷_patch_1.07.5-1.07.5.1.pck")
	var ok := ProjectSettings.load_resource_pack(pck_path)
	print("load_resource_pack=", ok)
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
		var res := ResourceLoader.load(p, "", ResourceLoader.CACHE_MODE_IGNORE)
		print("load ", p, " -> ", res != null)
	quit(0)
