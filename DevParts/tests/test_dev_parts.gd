extends SceneTree
## Headless unit tests for DevParts module.

const DevPartsScript = preload("res://Mods/DevParts/src/dev_parts.gd")
const DevLogScript = preload("res://Mods/DevParts/src/dev_log.gd")


func _fail(msg: String) -> void:
	printerr("FAIL ", msg)
	quit(1)


func _init() -> void:
	var passed := 0

	# 1. blank() initializes all 5 parts to 0
	var b: Dictionary = DevPartsScript.blank()
	for p in ["breast", "mouth", "ass", "clit", "vagina"]:
		if int(b.get(p, -1)) != 0:
			_fail("blank() missing or non-zero: " + p)
			return
	passed += 1

	# 2. ensure() still migrates/clamps legacy side data
	var old_side := {"dev": 42}
	DevPartsScript.ensure(old_side)
	if typeof(old_side.get("dev_parts")) != TYPE_DICTIONARY or int(old_side["dev_parts"]["breast"]) != 0:
		_fail("ensure() migration")
		return
	old_side["dev_parts"]["clit"] = 150
	old_side["dev_parts"]["mouth"] = -5
	DevPartsScript.ensure(old_side)
	if int(old_side["dev_parts"]["clit"]) != 100 or int(old_side["dev_parts"]["mouth"]) != 0:
		_fail("ensure() clamping")
		return
	passed += 1

	# 3. ensure_heroine() migrates per-side data with max and zero counts
	var h := {
		"pc": {"dev": 40, "dev_parts": {"breast": 12, "mouth": 3}},
		"rival": {"dev": 70, "dev_parts": {"breast": 8, "mouth": 9}},
	}
	DevPartsScript.ensure_heroine(h)
	if DevPartsScript.part_value(h, "breast") != 12 or DevPartsScript.part_value(h, "mouth") != 9:
		_fail("ensure_heroine() max migration")
		return
	if DevPartsScript.overall(h) != 70:
		_fail("ensure_heroine() overall migration")
		return
	if DevPartsScript.count_of(h, "breast", "pc") != 0 or DevPartsScript.count_of(h, "breast", "rival") != 0:
		_fail("ensure_heroine() counts should start at zero")
		return
	passed += 1

	# 4. apply_act() is shared and records actor-specific counts
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var hero := {}
	DevPartsScript.apply_act(hero, "pc", "paizuri", rng)
	var br := DevPartsScript.part_value(hero, "breast")
	if br < 1 or br > 5 or DevPartsScript.part_value(hero, "mouth") != 0:
		_fail("paizuri mapping: breast=%d" % br)
		return
	if DevPartsScript.count_of(hero, "breast", "pc") != 1 or DevPartsScript.count_of(hero, "breast", "rival") != 0:
		_fail("paizuri pc count")
		return
	DevPartsScript.apply_act(hero, "rival", "doggy", rng)
	if DevPartsScript.part_value(hero, "vagina") < 1 or DevPartsScript.part_value(hero, "ass") < 1:
		_fail("doggy mapping")
		return
	if DevPartsScript.count_of(hero, "vagina", "rival") != 1 or DevPartsScript.count_of(hero, "ass", "rival") != 1:
		_fail("doggy rival counts")
		return
	passed += 1

	# 5. comparison uses absolute difference of 5
	var cmp := {}
	DevPartsScript.ensure_heroine(cmp)
	for _i in range(5):
		DevPartsScript.record_interaction(cmp, "rival", "breast", 1)
	if DevPartsScript.compare_for(cmp, "breast", "pc") != "behind":
		_fail("compare behind at delta -5")
		return
	if DevPartsScript.compare_for(cmp, "breast", "rival") != "ahead":
		_fail("compare ahead at delta +5")
		return
	DevPartsScript.record_interaction(cmp, "pc", "breast", 1)
	if DevPartsScript.compare_for(cmp, "breast", "pc") != "even":
		_fail("compare even at delta -4")
		return
	for _i in range(4):
		DevPartsScript.record_interaction(cmp, "pc", "breast", 1)
	if DevPartsScript.compare_for(cmp, "breast", "pc") != "even":
		_fail("compare even at delta 0")
		return
	for _i in range(4):
		DevPartsScript.record_interaction(cmp, "pc", "breast", 1)
	if DevPartsScript.compare_for(cmp, "breast", "pc") != "even":
		_fail("compare even at delta +4")
		return
	DevPartsScript.record_interaction(cmp, "pc", "breast", 1)
	if DevPartsScript.compare_for(cmp, "breast", "pc") != "ahead":
		_fail("compare ahead at delta +5")
		return
	passed += 1

	# 6. total counts feed effective tier
	var eff := {}
	DevPartsScript.ensure_heroine(eff)
	for _i in range(30):
		DevPartsScript.record_interaction(eff, "pc", "clit", 0)
	if DevPartsScript.effective_part(eff, "clit") != 30:
		_fail("count tier mid: %d" % DevPartsScript.effective_part(eff, "clit"))
		return
	for _i in range(40):
		DevPartsScript.record_interaction(eff, "rival", "clit", 0)
	if DevPartsScript.effective_part(eff, "clit") != 70:
		_fail("count tier high: %d" % DevPartsScript.effective_part(eff, "clit"))
		return
	passed += 1

	# 7. cap at 100 holds
	for _i in range(120):
		DevPartsScript.apply_act(hero, "pc", "oral", rng)
	if DevPartsScript.part_value(hero, "mouth") != 100:
		_fail("mouth cap at 100: %d" % DevPartsScript.part_value(hero, "mouth"))
		return
	passed += 1

	# 8. state priority resolution (pc_lover_by_rival & rival_lover_by_pc)
	var st_pc := DevPartsScript.resolve_states_from_flags("rival", "lover", "stranger", 0, [])
	if st_pc.size() < 3 or st_pc[0] != "pc_lover_by_rival" or not st_pc.has("with_rival") or st_pc[st_pc.size() - 1] != "default":
		_fail("resolve_states_from_flags pc_lover_by_rival: " + str(st_pc))
		return
	var st_rv := DevPartsScript.resolve_states_from_flags("pc", "stranger", "lover", 2, [])
	if st_rv.size() < 3 or st_rv[0] != "rival_lover_by_pc" or not st_rv.has("drunk") or st_rv[st_rv.size() - 1] != "default":
		_fail("resolve_states_from_flags rival_lover_by_pc: " + str(st_rv))
		return
	passed += 1

	# 9. logger filters by level
	var log_dir := OS.get_temp_dir().path_join("devparts_log_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(log_dir)
	var log_path := log_dir.path_join("devparts.log")
	DevLogScript.configure_for_tests(DevLogScript.Level.WARN, log_path, false)
	DevLogScript.info("Test", "hidden-info")
	DevLogScript.error("Test", "shown-error")
	var log_text := FileAccess.get_file_as_string(log_path)
	if log_text.contains("hidden-info"):
		_fail("logger wrote below configured level")
		return
	if not log_text.contains("shown-error") or not log_text.contains("[ERROR]"):
		_fail("logger missing error line: " + log_text)
		return
	passed += 1

	# 10. logger format + dump truncation
	DevLogScript.configure_for_tests(DevLogScript.Level.DEBUG, log_path, false)
	DevLogScript.warn("Tag", "hello")
	DevLogScript.dump("Dump", "blob", "x".repeat(200), 50)
	log_text = FileAccess.get_file_as_string(log_path)
	if not log_text.contains("[WARN] [Tag]"):
		_fail("logger format missing level/tag")
		return
	if not log_text.contains("blob=") or not log_text.contains("..."):
		_fail("logger dump did not truncate")
		return
	passed += 1

	# 11. logger rotates at size threshold
	var rotate_path := log_dir.path_join("rotate.log")
	var big := FileAccess.open(rotate_path, FileAccess.WRITE)
	var filler := PackedByteArray()
	filler.resize(DevLogScript.MAX_BYTES + 1)
	big.store_buffer(filler)
	big.close()
	DevLogScript.configure_for_tests(DevLogScript.Level.ERROR, rotate_path, false)
	DevLogScript.error("Rotate", "after-rotate")
	if not FileAccess.file_exists(rotate_path + ".1"):
		_fail("logger did not rotate oversized file")
		return
	passed += 1

	# 12. legacy rival ranges migrate to extra-turn settings
	if DevPartsScript.legacy_extra_turns(0, 0) != -1:
		_fail("legacy 0-0 should mean off")
		return
	if DevPartsScript.legacy_extra_turns(1, 1) != 0:
		_fail("legacy 1-1 should mean base")
		return
	if DevPartsScript.legacy_extra_turns(1, 3) != 1 or DevPartsScript.legacy_extra_turns(2, 4) != 1:
		_fail("legacy 1-3 / 2-4 should mean +1")
		return
	if DevPartsScript.legacy_extra_turns(3, 6) != 2:
		_fail("legacy 3-6 should mean +2")
		return
	passed += 1

	# 13. extra-turn budget and tick schedule
	if DevPartsScript.budget_with_extra(1, -1) != 0:
		_fail("off should disable the rival budget")
		return
	if DevPartsScript.budget_with_extra(1, 0) != 1 or DevPartsScript.budget_with_extra(1, 2) != 3:
		_fail("extra turns should add to the budget")
		return
	if DevPartsScript.extra_turn_index(3, 2, 5) != 1 or DevPartsScript.extra_turn_index(5, 2, 5) != 2:
		_fail("extra turns should fire after the regular NPC turns")
		return
	if DevPartsScript.extra_turn_index(2, 2, 5) != 0 or DevPartsScript.extra_turn_index(4, 2, 5) != 0:
		_fail("regular NPC ticks must not double as extra turns")
		return
	if DevPartsScript.extra_turn_index(1, 2, 5) != 0 or DevPartsScript.extra_turn_index(7, 2, 5) != 0:
		_fail("extra turns must stay inside the slot")
		return
	passed += 1

	# 14. regular turns reserve the budget for later extra turns
	if DevPartsScript.reserved_budget(1, 2, 2, 2, 5) != 1:
		_fail("first regular turn should not spend extra budget")
		return
	if DevPartsScript.reserved_budget(1, 2, 3, 2, 5) != 2:
		_fail("first extra turn should unlock one extra action")
		return
	if DevPartsScript.reserved_budget(1, 2, 4, 2, 5) != 2:
		_fail("regular turn must reserve budget for the final extra turn")
		return
	if DevPartsScript.reserved_budget(1, 2, 5, 2, 5) != 3:
		_fail("final extra turn should unlock the full budget")
		return
	if DevPartsScript.reserved_budget(2, 2, 4, 2, 5) != 3:
		_fail("higher base budget should still reserve extra turns")
		return
	if DevPartsScript.reserved_budget(1, 0, 4, 2, 5) != 1:
		_fail("base setting should keep the base budget all slot")
		return
	if DevPartsScript.reserved_budget(1, -1, 3, 2, 5) != 0:
		_fail("off setting should disable the budget")
		return
	passed += 1

	print("DevParts tests passed: ", passed)
	quit(0)
