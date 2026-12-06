extends SceneTree
## Headless unit tests for DevParts module.

const DevPartsScript = preload("res://Mods/DevParts/src/dev_parts.gd")


func _init() -> void:
	var passed := 0
	var failed := 0

	# 1. blank() initializes all 5 parts to 0
	var b: Dictionary = DevPartsScript.blank()
	for p in ["breast", "mouth", "ass", "clit", "vagina"]:
		if int(b.get(p, -1)) != 0:
			printerr("FAIL blank() missing or non-zero: ", p)
			failed += 1
			quit(1)
			return
	passed += 1

	# 2. ensure() migrates missing dev_parts and clamps out-of-range
	var old_side := {"dev": 42}
	DevPartsScript.ensure(old_side)
	if typeof(old_side.get("dev_parts")) != TYPE_DICTIONARY or int(old_side["dev_parts"]["breast"]) != 0:
		printerr("FAIL ensure() migration")
		quit(1)
		return
	old_side["dev_parts"]["clit"] = 150
	old_side["dev_parts"]["mouth"] = -5
	DevPartsScript.ensure(old_side)
	if int(old_side["dev_parts"]["clit"]) != 100 or int(old_side["dev_parts"]["mouth"]) != 0:
		printerr("FAIL ensure() clamping")
		quit(1)
		return
	passed += 1

	# 3. apply_act() randomized 1..5, paizuri -> breast (not mouth), doggy -> vagina + ass
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var side := {"dev": 0}
	DevPartsScript.apply_act(side, "paizuri", rng)
	var br := DevPartsScript.value(side, "breast")
	var mo := DevPartsScript.value(side, "mouth")
	if br < 1 or br > 5 or mo != 0:
		printerr("FAIL paizuri mapping: breast=", br, " mouth=", mo)
		quit(1)
		return

	DevPartsScript.apply_act(side, "doggy", rng)
	var va := DevPartsScript.value(side, "vagina")
	var ass := DevPartsScript.value(side, "ass")
	if va < 1 or va > 5 or ass < 1 or ass > 5:
		printerr("FAIL doggy mapping: vagina=", va, " ass=", ass)
		quit(1)
		return
	passed += 1

	# 4. unknown act is safe & cap at 100 holds
	DevPartsScript.apply_act(side, "unknown_act_xyz", rng)
	for _i in range(120):
		DevPartsScript.apply_act(side, "oral", rng)
	if DevPartsScript.value(side, "mouth") != 100:
		printerr("FAIL mouth cap at 100: ", DevPartsScript.value(side, "mouth"))
		quit(1)
		return
	passed += 1

	# 5. state priority resolution (pc_lover_by_rival & rival_lover_by_pc)
	var st_pc := DevPartsScript.resolve_states_from_flags("rival", "lover", "stranger", 0, [])
	if st_pc.size() < 3 or st_pc[0] != "pc_lover_by_rival" or not st_pc.has("with_rival") or st_pc[st_pc.size() - 1] != "default":
		printerr("FAIL resolve_states_from_flags pc_lover_by_rival: ", st_pc)
		quit(1)
		return
	var st_rv := DevPartsScript.resolve_states_from_flags("pc", "stranger", "lover", 2, [])
	if st_rv.size() < 3 or st_rv[0] != "rival_lover_by_pc" or not st_rv.has("drunk") or st_rv[st_rv.size() - 1] != "default":
		printerr("FAIL resolve_states_from_flags rival_lover_by_pc: ", st_rv)
		quit(1)
		return
	passed += 1

	print("DevParts tests passed: ", passed, " / failed: ", failed)
	quit(0)
