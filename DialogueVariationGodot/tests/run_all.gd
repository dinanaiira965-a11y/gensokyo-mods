extends SceneTree
## Master Godot headless test runner for DialogueVariationGodot.

const TestCsvSource = preload("res://Mods/DialogueVariationGodot/tests/test_csv_source.gd")
const TestPckWriter = preload("res://Mods/DialogueVariationGodot/tests/test_pck_writer.gd")
const TestPatchChain = preload("res://Mods/DialogueVariationGodot/tests/test_patch_chain.gd")
const TestValidate = preload("res://Mods/DialogueVariationGodot/tests/test_validate.gd")
const TestBuild = preload("res://Mods/DialogueVariationGodot/tests/test_build.gd")


func _init() -> void:
	var suites := [
		["test_csv_source", TestCsvSource],
		["test_pck_writer", TestPckWriter],
		["test_patch_chain", TestPatchChain],
		["test_validate", TestValidate],
		["test_build", TestBuild],
	]
	var total_groups := 0
	var failures: Array[String] = []

	for pair in suites:
		var name: String = pair[0]
		var suite = pair[1]
		var res: Dictionary = suite.run_tests()
		total_groups += int(res.get("tests", 0))
		if res["ok"]:
			print("PASS [%s] (%d groups)" % [name, int(res["tests"])])
		else:
			for e in res["errors"]:
				failures.append("%s: %s" % [name, str(e)])

	if not failures.is_empty():
		for f in failures:
			printerr("FAIL: %s" % f)
		quit(1)
		return

	print("ALL GODOT SUITES PASSED (%d suites, %d test groups)" % [suites.size(), total_groups])
	quit(0)
