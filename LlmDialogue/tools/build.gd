extends SceneTree

const PckWriter = preload("res://Mods/DialogueVariationGodot/tools/pck_writer.gd")
const GDRE_TOOLS := "/mnt/ntfs/GensokyoMod/tools/gdre_tools.x86_64"
const BYTECODE_VER := "ebc36a7"
const OUT_PCK := "res://Mods/LlmDialogue/dist/ふしだら幻想郷_patch_1.07.5.1-1.07.5.2.pck"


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
	var patched_opt := "const LlmDialogue = preload(\"res://scripts/llm_dialogue.gd\")\n" + src.substr(0, idx + anchor.length()) + "\n\tLlmDialogue.build_options_panel(p)" + src.substr(idx + anchor.length())

	var stage := ProjectSettings.globalize_path("res://Mods/LlmDialogue/dist/.gdc_stage")
	DirAccess.make_dir_recursive_absolute(stage + "/scripts/ui/overlays")
	var f1 := FileAccess.open(stage + "/scripts/llm_dialogue.gd", FileAccess.WRITE)
	f1.store_string(FileAccess.get_file_as_string("res://Mods/LlmDialogue/src/llm_dialogue.gd"))
	f1.close()
	var f2 := FileAccess.open(stage + "/scripts/ui/overlays/options_menu.gd", FileAccess.WRITE)
	f2.store_string(patched_opt)
	f2.close()

	var out := []
	var code := OS.execute(GDRE_TOOLS, ["--headless", "--compile=" + stage, "--bytecode=" + BYTECODE_VER, "--output=" + stage], out, true)
	if code != 0:
		printerr("BUILD FAILED (gdre_tools): ", "\n".join(out))
		quit(1)
		return

	var files := {
		"res://scripts/llm_dialogue.gdc": FileAccess.get_file_as_bytes(stage + "/scripts/llm_dialogue.gdc"),
		"res://scripts/ui/overlays/options_menu.gdc": FileAccess.get_file_as_bytes(stage + "/scripts/ui/overlays/options_menu.gdc"),
	}
	var res := PckWriter.write_pck(ProjectSettings.globalize_path(OUT_PCK), files, false)
	if not bool(res.get("ok", false)):
		printerr("BUILD FAILED (PckWriter): ", res.get("error", ""))
		quit(1)
		return
	print("Built LlmDialogue PCK: ", ProjectSettings.globalize_path(OUT_PCK))
	quit(0)
