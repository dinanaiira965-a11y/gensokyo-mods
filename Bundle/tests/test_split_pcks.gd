extends SceneTree
## Smoke test: load the split-chain pcks in PatchLoader order and verify key scripts.

const PatchChain = preload("res://Mods/DialogueVariationGodot/tools/patch_chain.gd")

const SPLIT_PCKS := [
	"res://Mods/DialogueVariationGodot/dist/ふしだら幻想郷_patch_1.07.7-1.07.8.pck",
	"res://Mods/DevParts/dist/ふしだら幻想郷_patch_1.07.8-1.07.9.pck",
	"res://Mods/LlmDialogue/dist/ふしだら幻想郷_patch_1.07.9-1.07.10.pck",
]

const CREATOR_CHAIN := [
	"ふしだら幻想郷_patch_1.07-1.07.2.pck",
	"ふしだら幻想郷_patch_1.07.2-1.07.3.pck",
	"ふしだら幻想郷_patch_1.07.3-1.07.4.pck",
	"ふしだら幻想郷_patch_1.07.4-1.07.5.pck",
	"ふしだら幻想郷_patch_1.07.5-1.07.6.pck",
	"ふしだら幻想郷_patch_1.07.6-1.07.7.pck",
]

const KEY_SCRIPTS := [
	"res://scripts/dev_parts.gd",
	"res://Mods/DevParts/src/dev_log.gd",
	"res://scripts/state.gd",
	"res://scripts/clock.gd",
	"res://scripts/new_game.gd",
	"res://scripts/scene_sex.gd",
	"res://scripts/scene_sex_options.gd",
	"res://scripts/ui/overlays/heroine_page.gd",
	"res://scripts/ui/overlays/setting_tabs.gd",
	"res://scripts/ui/main.gd",
	"res://scripts/commands.gd",
	"res://scripts/rival.gd",
	"res://scripts/events_rumor.gd",
	"res://scripts/dialogue.gd",
	"res://scripts/llm_dialogue.gd",
	"res://scripts/ui/overlays/options_menu.gd",
]


func _init() -> void:
	var names := PackedStringArray(CREATOR_CHAIN)
	for rp in SPLIT_PCKS:
		names.append(rp.get_file())
	var chain := PatchChain.resolve_patch_chain(names, "1.07")
	var expected: Array[String] = []
	for name in CREATOR_CHAIN:
		expected.append(str(name))
	for rp in SPLIT_PCKS:
		expected.append(str(rp.get_file()))
	print("chain=", chain)
	if chain != expected:
		printerr("FAIL: split chain order mismatch")
		quit(1)
		return

	for rp in SPLIT_PCKS:
		var abs_path := ProjectSettings.globalize_path(rp)
		var ok := ProjectSettings.load_resource_pack(abs_path)
		print("load_resource_pack ", rp.get_file(), " -> ", ok)
		if not ok:
			printerr("FAIL: could not load ", rp)
			quit(1)
			return

	var failed := false
	for p in KEY_SCRIPTS:
		if not FileAccess.file_exists(p):
			printerr("FAIL: missing ", p)
			failed = true
	if failed:
		quit(1)
		return
	print("PASS [test_split_pcks] (%d pcks, %d scripts)" % [SPLIT_PCKS.size(), KEY_SCRIPTS.size()])
	quit(0)
