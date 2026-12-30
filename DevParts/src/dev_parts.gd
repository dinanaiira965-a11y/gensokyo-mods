class_name DevParts
extends RefCounted
## Per-body-part development tracking, randomized growth, gates, and state/CSV-driven reactions.

const DevLog = preload("res://Mods/DevParts/src/dev_log.gd")

const PARTS := ["breast", "mouth", "ass", "clit", "vagina"]
const PARAM_MAX := 100
const GAIN_MIN := 1
const GAIN_MAX := 5
const COMPARE_THRESHOLD := 5
const DIALOGUE_JSON_PATH := "res://data/dev_parts_dialogue.json"

const ACT_PARTS := {
	"breast": {"breast": 1},
	"paizuri": {"breast": 1},
	"oral": {"mouth": 1},
	"cunni": {"clit": 1},
	"finger": {"clit": 1, "vagina": 1},
	"missionary": {"vagina": 1},
	"doggy": {"vagina": 1, "ass": 1},
	"cowgirl": {"vagina": 1},
}

const LABELS_EN := {
	"breast": "Breast",
	"mouth": "Mouth",
	"ass": "Rear",
	"clit": "Clit",
	"vagina": "Vagina",
}

const LABELS_JA := {
	"breast": "胸",
	"mouth": "口",
	"ass": "尻",
	"clit": "クリ",
	"vagina": "膣",
}

const PLACEHOLDER_ACT := {
	"breast": "breast",
	"mouth": "kiss",
	"ass": "breast",
	"clit": "cunni",
	"vagina": "finger",
}

static var _dialogue_cache: Dictionary = {}
static var _dialogue_loaded := false

const EXTRA_TURNS_OFF := -1
const EXTRA_TURNS_MAX := 2


static func blank() -> Dictionary:
	var out := {}
	for p in PARTS:
		out[p] = 0
	return out


static func blank_counts() -> Dictionary:
	var out := {}
	for p in PARTS:
		out[p] = {"pc": 0, "rival": 0}
	return out


static func blank_heroine() -> Dictionary:
	return {"parts": blank(), "overall": 0, "counts": blank_counts()}


static func ensure(side: Dictionary) -> void:
	if typeof(side.get("dev_parts")) != TYPE_DICTIONARY:
		side["dev_parts"] = blank()
		return
	var dp: Dictionary = side["dev_parts"]
	for p in PARTS:
		if not dp.has(p):
			dp[p] = 0
		else:
			dp[p] = clampi(int(dp[p]), 0, PARAM_MAX)


static func ensure_heroine(h: Dictionary) -> void:
	var bd: Variant = h.get("body_dev")
	if typeof(bd) != TYPE_DICTIONARY:
		bd = blank_heroine()
		var pc: Dictionary = {}
		if typeof(h.get("pc")) == TYPE_DICTIONARY:
			pc = h["pc"]
		var rv: Dictionary = {}
		if typeof(h.get("rival")) == TYPE_DICTIONARY:
			rv = h["rival"]
		var pc_dp: Dictionary = {}
		if typeof(pc.get("dev_parts")) == TYPE_DICTIONARY:
			pc_dp = pc["dev_parts"]
		var rv_dp: Dictionary = {}
		if typeof(rv.get("dev_parts")) == TYPE_DICTIONARY:
			rv_dp = rv["dev_parts"]
		for p in PARTS:
			(bd["parts"] as Dictionary)[p] = maxi(int(pc_dp.get(p, 0)), int(rv_dp.get(p, 0)))
		bd["overall"] = maxi(int(pc.get("dev", 0)), int(rv.get("dev", 0)))
		h["body_dev"] = bd
		DevLog.debug("BodyDev", "migrated old save: parts=%s overall=%d" % [str((bd as Dictionary)["parts"]), int((bd as Dictionary)["overall"])])
	var body: Dictionary = h["body_dev"]
	if typeof(body.get("parts")) != TYPE_DICTIONARY:
		body["parts"] = blank()
	if typeof(body.get("counts")) != TYPE_DICTIONARY:
		body["counts"] = blank_counts()
	for p in PARTS:
		(body["parts"] as Dictionary)[p] = clampi(int((body["parts"] as Dictionary).get(p, 0)), 0, PARAM_MAX)
		var c: Variant = (body["counts"] as Dictionary).get(p)
		if typeof(c) != TYPE_DICTIONARY:
			(body["counts"] as Dictionary)[p] = {"pc": 0, "rival": 0}
		else:
			(c as Dictionary)["pc"] = maxi(0, int(c.get("pc", 0)))
			(c as Dictionary)["rival"] = maxi(0, int(c.get("rival", 0)))
	body["overall"] = clampi(int(body.get("overall", 0)), 0, PARAM_MAX)
	for p in PARTS:
		body["overall"] = maxi(int(body["overall"]), int((body["parts"] as Dictionary)[p]))


static func value(side: Dictionary, part: String) -> int:
	if not PARTS.has(part):
		return 0
	var dp: Variant = side.get("dev_parts")
	if typeof(dp) != TYPE_DICTIONARY:
		return 0
	return clampi(int((dp as Dictionary).get(part, 0)), 0, PARAM_MAX)


static func part_value(h: Dictionary, part: String) -> int:
	if not PARTS.has(part):
		return 0
	ensure_heroine(h)
	return int((h["body_dev"]["parts"] as Dictionary).get(part, 0))


static func overall(h: Dictionary) -> int:
	ensure_heroine(h)
	return int(h["body_dev"].get("overall", 0))


static func count_of(h: Dictionary, part: String, actor: String) -> int:
	if not PARTS.has(part):
		return 0
	ensure_heroine(h)
	var c: Dictionary = (h["body_dev"]["counts"] as Dictionary)[part]
	return maxi(0, int(c.get(actor, 0)))


static func total_count(h: Dictionary, part: String) -> int:
	return count_of(h, part, "pc") + count_of(h, part, "rival")


static func count_tier_value(total: int) -> int:
	if total >= 70:
		return 70
	if total >= 30:
		return 30
	return 0


static func effective_part(h: Dictionary, part: String) -> int:
	return maxi(part_value(h, part), count_tier_value(total_count(h, part)))


static func compare_for(h: Dictionary, part: String, actor: String) -> String:
	var pc_ct := count_of(h, part, "pc")
	var rv_ct := count_of(h, part, "rival")
	var delta := pc_ct - rv_ct if actor == "pc" else rv_ct - pc_ct
	var result := "even"
	if delta <= -COMPARE_THRESHOLD:
		result = "behind"
	elif delta >= COMPARE_THRESHOLD:
		result = "ahead"
	DevLog.trace("Compare", "part=%s actor=%s pc=%d rival=%d delta=%d -> %s" % [part, actor, pc_ct, rv_ct, delta, result])
	return result


static func record_interaction(h: Dictionary, actor: String, part: String, gain: int) -> void:
	if not PARTS.has(part):
		return
	ensure_heroine(h)
	var body: Dictionary = h["body_dev"]
	(body["parts"] as Dictionary)[part] = clampi(int((body["parts"] as Dictionary).get(part, 0)) + gain, 0, PARAM_MAX)
	var c: Dictionary = (body["counts"] as Dictionary)[part]
	c[actor] = int(c.get(actor, 0)) + 1
	body["overall"] = maxi(int(body.get("overall", 0)), int((body["parts"] as Dictionary)[part]))
	DevLog.trace("BodyDev", "actor=%s part=%s gain=%d value=%d pc=%d rival=%d overall=%d" % [
		actor, part, gain, int((body["parts"] as Dictionary)[part]),
		int(c.get("pc", 0)), int(c.get("rival", 0)), int(body["overall"])
	])


static func apply_act(h: Dictionary, actor: String, act: String, rng: RandomNumberGenerator = null) -> void:
	if not ACT_PARTS.has(act):
		return
	ensure_heroine(h)
	if h.has("self"):
		h["self"]["afterglow"] = 2
	var mapping: Dictionary = ACT_PARTS[act]
	for part in mapping.keys():
		var gain := rng.randi_range(GAIN_MIN, GAIN_MAX) if rng != null else randi_range(GAIN_MIN, GAIN_MAX)
		record_interaction(h, actor, str(part), gain)


static func add_part(side: Dictionary, part: String, amount: int) -> void:
	if not PARTS.has(part) or amount <= 0:
		return
	ensure(side)
	var dp: Dictionary = side["dev_parts"]
	dp[part] = clampi(int(dp.get(part, 0)) + amount, 0, PARAM_MAX)


static func stage_dev(state: State, id: String, actor: String, stage: String) -> int:
	var h: Dictionary = state.heroines[id]
	match stage:
		"touch":
			return effective_part(h, "breast")
		"caress":
			return maxi(
				effective_part(h, "mouth"),
				maxi(effective_part(h, "vagina"), effective_part(h, "clit"))
			)
		"lick":
			return effective_part(h, "clit")
	return 0


static func label_for(part: String) -> String:
	if _is_en():
		return str(LABELS_EN.get(part, part))
	return str(LABELS_JA.get(part, part))


static func _is_en() -> bool:
	return TranslationServer.get_locale().begins_with("en")


static func _locale_key() -> String:
	var loc := TranslationServer.get_locale()
	if loc.begins_with("en"):
		return "en"
	if loc.begins_with("ko"):
		return "ko"
	if loc.begins_with("zh"):
		return "zh_CN"
	return "ja"


static func _tier(v: int) -> String:
	if v >= 70:
		return "high"
	if v >= 30:
		return "mid"
	return "low"


static func _is_loverish_rel(rel: String) -> bool:
	return ["lover", "wavering", "quarrel"].has(rel)


static func resolve_states_from_flags(actor: String, pc_rel: String, rival_rel: String, drunk_lvl: int = 0, tags: Array = []) -> Array[String]:
	var out: Array[String] = []
	var pc_lov := _is_loverish_rel(pc_rel)
	var rv_lov := _is_loverish_rel(rival_rel)
	if actor == "rival" and pc_lov:
		out.append("pc_lover_by_rival")
	if actor == "pc" and rv_lov:
		out.append("rival_lover_by_pc")
	var actor_rel := pc_rel if actor == "pc" else rival_rel
	if tags.has("coerced") or tags.has("forced") or actor_rel == "coerced":
		out.append("coerced")
	if drunk_lvl >= 2 or tags.has("drunk"):
		out.append("drunk")
	if (actor == "pc" and pc_lov) or (actor == "rival" and rv_lov) or tags.has("lover"):
		out.append("lover")
	if actor == "rival":
		out.append("with_rival")
	out.append("default")
	return out


static func resolve_states(state: State, id: String, actor: String, tags: Array = []) -> Array[String]:
	if not state.heroines.has(id):
		return ["default"]
	var h: Dictionary = state.heroines[id]
	var pc_rel := str(h["pc"].get("relation", "stranger"))
	var rv_rel := str(h["rival"].get("relation", "stranger"))
	var drunk_lvl := int(h["self"].get("drunk", 0))
	return resolve_states_from_flags(actor, pc_rel, rv_rel, drunk_lvl, tags)


static func part_react(state: State, id: String, act_id: String, actor: String, tags: Array) -> Array:
	var lookup := act_id
	if lookup == "kiss":
		lookup = "oral"
	if not ACT_PARTS.has(lookup):
		return []
	var sc: Dictionary = state.scene
	var seen: Dictionary = sc.get("_dev_part_react_seen", {})
	var parts: Array = ACT_PARTS[lookup].keys()
	var picked_part := str(parts[0])
	if parts.size() > 1 and state.rng.randf() < 0.35:
		picked_part = str(parts[1])
	var tag_key := "%s:%s" % [actor, picked_part]
	if seen.has(tag_key):
		return []
	seen[tag_key] = true
	sc["_dev_part_react_seen"] = seen

	var v: int = effective_part(state.heroines[id], picked_part)
	var states := resolve_states(state, id, actor, tags)
	var compare := compare_for(state.heroines[id], picked_part, actor)
	var line := _pick_line(id, "scene", states, picked_part, _tier(v), compare, state.short_name(id), state.name_of(actor), state.name_of("rival"), state.rng, state.name_of("pc"))
	return [] if line.is_empty() else [line]


static func nonsex_pc(state: State, target: String, cmd_id: String) -> Array:
	DevLog.debug("DevParts", "nonsex_pc target=%s cmd=%s" % [target, cmd_id])
	if not state.heroines.has(target):
		return []
	var h: Dictionary = state.heroines[target]
	ensure_heroine(h)
	var states := resolve_states(state, target, "pc")
	if cmd_id == "g_talk" or cmd_id == "talk":
		var msgs := []
		if state.room_of("rival") == state.pc.get("room", ""):
			var rival_rel := str(h["rival"].get("relation", "stranger"))
			var rival_aff := int(h["rival"].get("affection", 0))
			var pc_aff := int(h["pc"].get("affection", 0))
			var rv_coerced := rival_rel == "coerced" or int(h["rival"].get("weakness", 0)) > 0 or Tags.derive(state, target).has("coerced")
			if rv_coerced:
				msgs.append_array(_maybe_blackmail_harass(state, target, h, "rival", "pc"))
			elif rival_rel == "lover" or rival_aff > pc_aff + 15:
				var tri_states: Array[String] = ["with_rival", "rival_lover_by_pc", "default"]
				var tri_line := _pick_line(target, "bystander", tri_states, "*", "*", "*", state.short_name(target), state.name_of("rival"), state.name_of("rival"), state.rng, state.name_of("pc"))
				if tri_line.is_empty():
					tri_line = "%s glanced past %s and focused on %s instead." % [state.short_name(target), state.name_of("pc"), state.name_of("rival")] if _is_en() else "%sは%sを軽く流し、%sの方へ視線を向けた。" % [state.short_name(target), state.name_of("pc"), state.name_of("rival")]
				var tri_tags := Tags.derive(state, target)
				tri_tags.append("with_rival")
				Dialogue.note_reaction(state, target, {"text": [tri_line], "tags": tri_tags}, "triangular_rival_focus")
				msgs.append(tri_line)
				return msgs
		var best_part := _best_developed_part(h, 30)
		if not best_part.is_empty() and state.rng.randf() < 0.45:
			var v: int = effective_part(h, best_part)
			var compare := compare_for(h, best_part, "pc")
			var line := _pick_line(target, "gather", states, best_part, _tier(v), compare, state.short_name(target), state.name_of("pc"), state.name_of("rival"), state.rng, state.name_of("pc"))
			if not line.is_empty():
				_set_peek(state, target, best_part)
				msgs.append(line)
				_maybe_append_oblivious(msgs, state, target, "pc", states, best_part, _tier(v), compare)
		msgs.append_array(maybe_little_act(state, target, false))
		return msgs
	if state.room_of(target) == state.pc.get("room", ""):
		return maybe_little_act(state, target, false)
	return []


static func _maybe_blackmail_harass(state: State, id: String, h: Dictionary, harasser: String, oblivious: String) -> Array:
	var succeeded := state.rng.randf() < 0.45
	var sname := state.short_name(id)
	var hname := state.name_of(harasser)
	var oname := state.name_of(oblivious)
	var tags := Tags.derive(state, id)
	tags.append("coerced")
	if succeeded:
		h["self"]["mood"] = clampi(int(h["self"].get("mood", 0)) - 2, -50, 50)
		var states: Array[String] = ["coerced", "default"]
		var ctx := "oblivious_mc" if oblivious == "pc" else "oblivious_rival"
		var line := _pick_line(id, ctx, states, "*", "*", "*", sname, hname, state.name_of("rival"), state.rng, state.name_of("pc"))
		if line.is_empty():
			line = "%s stiffened as %s quietly pressured her behind %s's back, though %s didn't notice." % [sname, hname, oname, oname] if _is_en() else "%sは%sに気づかれないよう%sから密かに圧をかけられ、思わず身を強張らせた。" % [sname, oname, hname]
		Dialogue.note_reaction(state, id, {"text": [line], "tags": tags}, "blackmail_harass_%s_oblivious" % oblivious)
		return [line]
	var res_line := "%s quietly brushed off %s's pressure while %s remained unaware." % [sname, hname, oname] if _is_en() else "%sは%sに気づかれないまま、%sの圧を静かに受け流した。" % [sname, oname, hname]
	Dialogue.note_reaction(state, id, {"text": [res_line], "tags": tags}, "blackmail_harass_resisted")
	return [res_line]


static func nonsex_rival(state: State, id: String, step: String, visible: bool) -> Array:
	if not state.heroines.has(id):
		return []
	var h: Dictionary = state.heroines[id]
	ensure_heroine(h)
	var msgs := []
	if visible and (step == "talk" or step == "touch" or step == "kiss"):
		var pc_rel := str(h["pc"].get("relation", "stranger"))
		var pc_aff := int(h["pc"].get("affection", 0))
		var rival_aff := int(h["rival"].get("affection", 0))
		var pc_coerced := pc_rel == "coerced" or int(h["pc"].get("weakness", 0)) > 0 or Tags.derive(state, id).has("coerced")
		if pc_coerced:
			msgs.append_array(_maybe_blackmail_harass(state, id, h, "pc", "rival"))
		elif pc_rel == "lover" or pc_aff > rival_aff + 15:
			var tri_states: Array[String] = ["pc_lover_by_rival", "lover", "default"]
			var tri_line := _pick_line(id, "bystander", tri_states, "*", "*", "*", state.short_name(id), state.name_of("pc"), state.name_of("rival"), state.rng, state.name_of("pc"))
			if tri_line.is_empty():
				tri_line = "%s brushed off %s and looked toward %s instead." % [state.short_name(id), state.name_of("rival"), state.name_of("pc")] if _is_en() else "%sは%sを軽くかわし、%sの方へ視線を向けた。" % [state.short_name(id), state.name_of("rival"), state.name_of("pc")]
			var tri_tags := Tags.derive(state, id)
			tri_tags.append("lover")
			Dialogue.note_reaction(state, id, {"text": [tri_line], "tags": tri_tags}, "triangular_pc_focus")
			msgs.append(tri_line)
	var part := ""
	if step == "kiss":
		part = "mouth"
	elif step == "touch":
		part = "breast" if state.rng.randf() < 0.7 else "ass"
	if part.is_empty():
		return msgs
	DevLog.debug("Rival", "nonsex step=%s part=%s visible=%s" % [step, part, str(visible)])
	if visible:
		var v: int = effective_part(h, part)
		var compare := compare_for(h, part, "rival")
		var states := resolve_states(state, id, "rival")
		var line := _pick_line(id, "nonsex", states, part, _tier(v), compare, state.short_name(id), state.name_of("rival"), state.name_of("rival"), state.rng, state.name_of("pc"))
		if not line.is_empty():
			_set_peek(state, id, part)
			msgs.append(line)
			_maybe_append_oblivious(msgs, state, id, "rival", states, part, _tier(v), compare)
	record_interaction(h, "rival", part, 1)
	return msgs


static func gather_react(state: State, picked: Array) -> Array:
	var msgs := []
	for raw_id in picked:
		var id := str(raw_id)
		if not state.heroines.has(id):
			continue
		for actor in ["pc", "rival"]:
			if actor == "rival" and state.room_of(id) != state.room_of("rival"):
				continue
			var h: Dictionary = state.heroines[id]
			ensure_heroine(h)
			var best_part := _best_developed_part(h, 30)
			if not best_part.is_empty() and state.rng.randf() < 0.30:
				var v: int = effective_part(h, best_part)
				var states := resolve_states(state, id, actor)
				var compare := compare_for(h, best_part, actor)
				var line := _pick_line(id, "gather", states, best_part, _tier(v), compare, state.short_name(id), state.name_of(actor), state.name_of("rival"), state.rng, state.name_of("pc"))
				if not line.is_empty():
					_set_peek(state, id, best_part)
					msgs.append(line)
					_maybe_append_oblivious(msgs, state, id, actor, states, best_part, _tier(v), compare)
				return msgs
	return msgs


static func _maybe_append_oblivious(msgs: Array, state: State, id: String, actor: String, states: Array[String], part: String, tier: String, compare: String) -> void:
	if actor == "rival" and states.has("pc_lover_by_rival") and state.room_of(id) == state.pc.get("room", ""):
		var ob_mc := _pick_line(id, "oblivious_mc", states, part, tier, compare, state.short_name(id), state.name_of(actor), state.name_of("rival"), state.rng, state.name_of("pc"))
		if not ob_mc.is_empty():
			msgs.append(ob_mc)
	elif actor == "pc" and states.has("rival_lover_by_pc") and state.room_of(id) == state.room_of("rival"):
		var ob_rv := _pick_line(id, "oblivious_rival", states, part, tier, compare, state.short_name(id), state.name_of(actor), state.name_of("rival"), state.rng, state.name_of("pc"))
		if not ob_rv.is_empty():
			msgs.append(ob_rv)


static func _best_developed_part(h: Dictionary, min_val: int) -> String:
	ensure_heroine(h)
	var best_p := ""
	var best_v := min_val - 1
	for p in ["breast", "ass", "mouth", "clit", "vagina"]:
		var v: int = effective_part(h, p)
		if v > best_v:
			best_v = v
			best_p = p
	return best_p


static func _ensure_dialogue_loaded() -> void:
	if _dialogue_loaded:
		return
	_dialogue_loaded = true
	if not FileAccess.file_exists(DIALOGUE_JSON_PATH):
		DevLog.warn("Dialogue", "missing " + DIALOGUE_JSON_PATH)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIALOGUE_JSON_PATH))
	if typeof(parsed) == TYPE_DICTIONARY:
		_dialogue_cache = parsed
		DevLog.info("Dialogue", "loaded %d character pools from %s" % [(_dialogue_cache as Dictionary).size(), DIALOGUE_JSON_PATH])
	else:
		DevLog.warn("Dialogue", "invalid JSON in " + DIALOGUE_JSON_PATH)


static func _pick_line(id: String, context: String, states: Array[String], part: String, tier: String, compare: String, name: String, actor_name: String, rival_name: String, rng: RandomNumberGenerator = null, pc_name: String = "") -> String:
	_ensure_dialogue_loaded()
	var char_map: Variant = _dialogue_cache.get(id)
	if typeof(char_map) != TYPE_DICTIONARY:
		DevLog.debug("Dialogue", "no character pool id=%s context=%s" % [id, context])
		return ""
	var ctx_map: Variant = (char_map as Dictionary).get(context)
	if typeof(ctx_map) != TYPE_DICTIONARY:
		DevLog.debug("Dialogue", "no context id=%s context=%s" % [id, context])
		return ""
	var cm: Dictionary = ctx_map
	var pool: Array = []
	var matched := ""
	var cmp := compare if not compare.is_empty() else "*"
	for st in states:
		var keys := [
			"%s|%s|%s|%s" % [st, part, tier, cmp],
			"%s|%s|*|%s" % [st, part, cmp],
			"%s|%s|%s|*" % [st, part, tier],
			"%s|*|%s|%s" % [st, tier, cmp],
			"%s|*|*|%s" % [st, cmp],
			"%s|%s|%s" % [st, part, tier],
			"%s|%s|*" % [st, part],
			"%s|*|%s" % [st, tier],
			"%s|*|*" % st,
		]
		for k in keys:
			if cm.has(k) and typeof(cm[k]) == TYPE_ARRAY and not (cm[k] as Array).is_empty():
				pool = cm[k]
				matched = k
				break
		if not pool.is_empty():
			break
	if pool.is_empty():
		DevLog.debug("Dialogue", "no line id=%s context=%s state=%s part=%s tier=%s compare=%s" % [id, context, str(states), part, tier, cmp])
		return ""
	var idx := rng.randi_range(0, pool.size() - 1) if rng != null else randi_range(0, pool.size() - 1)
	var entry: Dictionary = pool[idx]
	var loc := _locale_key()
	var tmpl := str(entry.get(loc, entry.get("en", entry.get("ja", ""))))
	var part_label := label_for(part).to_lower() if _is_en() else label_for(part)
	DevLog.trace("Dialogue", "id=%s context=%s key=%s pool=%d idx=%d" % [id, context, matched, pool.size(), idx])
	return tmpl.format({
		"name": name,
		"actor": actor_name,
		"rival": rival_name,
		"pc": pc_name if not pc_name.is_empty() else actor_name,
		"part": part_label,
	})


static func _set_peek(state: State, id: String, part: String) -> void:
	state.flags["_dev_parts_peek"] = {
		"id": id,
		"part": part,
		"act": str(PLACEHOLDER_ACT.get(part, "breast")),
	}


static func update_open_room_cg(host: Control, s: State) -> void:
	if host == null or s == null:
		return
	var win: ForeplayWindowView = host.get_meta("_dev_parts_cg_win") if host.has_meta("_dev_parts_cg_win") else null
	if win == null or not is_instance_valid(win):
		if host.has_meta("_dev_parts_cg_win"):
			DevLog.warn("CG", "cached foreplay window was freed; recreating")
		win = ForeplayWindowView.new()
		host.add_child(win)
		win.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_KEEP_SIZE, 12)
		win.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		win.grow_vertical = Control.GROW_DIRECTION_END
		host.set_meta("_dev_parts_cg_win", win)
	var peek_var: Variant = s.flags.get("_dev_parts_peek", null)
	s.flags.erase("_dev_parts_peek")
	if SceneSex.active(s) or typeof(peek_var) != TYPE_DICTIONARY:
		win.hide_window()
		return
	var peek: Dictionary = peek_var
	var id := str(peek.get("id", ""))
	var part := str(peek.get("part", ""))
	var act := str(peek.get("act", "breast"))
	var cfg: Dictionary = s.data.get("foreplay_window", {}).duplicate(true)
	cfg["enabled"] = true
	if ResourceLoader.exists("res://art/mods/dev_parts/%s/%s_1.png" % [id, part]):
		cfg["path"] = "res://art/mods/dev_parts/%s/{act}_{n}.png" % id
		cfg["acts"] = [part]
		act = part
	elif ResourceLoader.exists("res://art/mods/dev_parts/common/%s_1.png" % part):
		cfg["path"] = "res://art/mods/dev_parts/common/{act}_{n}.png"
		cfg["acts"] = [part]
		act = part
	win.cfg = cfg
	win.effects_enabled = Options.light_effects()
	win.show_peek({"act": act})
	var seq := int(win.get_meta("_dev_parts_seq", 0)) + 1
	win.set_meta("_dev_parts_seq", seq)
	var tree := host.get_tree()
	if tree != null:
		tree.create_timer(3.0).timeout.connect(func() -> void:
			if is_instance_valid(win) and int(win.get_meta("_dev_parts_seq", 0)) == seq:
				win.hide_window()
		)


static func extra_commands(state: State, target: String) -> Array:
	if not state.heroines.has(target) or state.room_of(target) != state.pc.get("room", ""):
		return []
	var defs := [
		["dev_part_breast", "Grope Chest", "胸に触れる"],
		["dev_part_ass", "Pat Rear", "尻に触れる"],
	]
	var out := []
	for d in defs:
		var cmd := {
			"id": d[0],
			"name": d[1] if _is_en() else d[2],
			"category": "heroine",
			"group": "intimate",
			"target": "heroine",
			"ap": 1,
			"slots": ["morning", "noon", "evening", "night"],
			"always_listed": true,
		}
		out.append({"cmd": cmd, "ok": state.ap >= 1, "reason": "" if state.ap >= 1 else I18n.t("APが足りない")})
	return out


static func _accepts_part_interaction(state: State, id: String, h: Dictionary, part: String) -> bool:
	if int(h["self"].get("refusal_cooldown", 0)) > 0:
		return false
	var pc_rel := str(h["pc"].get("relation", "stranger"))
	var tags := Tags.derive(state, id)
	if pc_rel == "lover" or tags.has("hypno") or int(h["self"].get("drunk", 0)) > 0 or effective_part(h, part) >= 40:
		return true
	var aff := int(h["pc"].get("affection", 0))
	var mood := int(h["pc"].get("mood", 50))
	var arousal := int(h["self"].get("arousal", 0))
	var part_val := effective_part(h, part)
	var rel_bonus := 0.20 if (pc_rel == "close" or pc_rel == "crush") else (0.10 if pc_rel == "friend" else 0.0)
	var room := str(state.pc.get("room", ""))
	var privacy_mod := 0.10 if room in ["bedroom", "bath", "marisa_room", "reimu_room", "sakuya_room", "sanae_room"] else (-0.10 if room in ["engawa", "living_room", "yard", "hallway"] else 0.0)
	var chance := clampf(0.05 + float(aff) * 0.006 + float(mood - 50) * 0.003 + float(arousal) * 0.003 + float(part_val) * 0.005 + rel_bonus + privacy_mod, 0.05, 0.90)
	return state.rng.randf() < chance


static func execute_nonsex_command(state: State, target: String, cmd_id: String) -> Array:
	if not state.heroines.has(target):
		return []
	var part := cmd_id.trim_prefix("dev_part_")
	if not PARTS.has(part):
		return []
	var h: Dictionary = state.heroines[target]
	ensure_heroine(h)
	var v: int = effective_part(h, part)
	var compare := compare_for(h, part, "pc")
	var states := resolve_states(state, target, "pc")
	var msgs := []
	if not _accepts_part_interaction(state, target, h, part):
		var on_cd := int(h["self"].get("refusal_cooldown", 0)) > 0
		h["self"]["refusal_cooldown"] = 2
		h["pc"]["mood"] = clampi(int(h["pc"].get("mood", 50)) - state.rng.randi_range(4, 8), 0, 100)
		h["pc"]["affection"] = clampi(int(h["pc"].get("affection", 0)) - state.rng.randi_range(1, 2), 0, 100)
		var ref_line := ""
		if on_cd:
			ref_line = "%s glared at %s and stepped back. \"I already said no.\"" % [state.short_name(target), state.name_of("pc")] if _is_en() else "%sは%sをじっと睨み、一歩距離を取った。「さっきも嫌って言ったでしょ」" % [state.short_name(target), state.name_of("pc")]
		else:
			ref_line = "%s pulled back, looking uncomfortable with %s's sudden touch." % [state.short_name(target), state.name_of("pc")] if _is_en() else "%sは%sの手をそっと払いのけ、気まずそうに距離を取った。" % [state.short_name(target), state.name_of("pc")]
		var ref_tags := Tags.derive(state, target)
		ref_tags.append("refused")
		Dialogue.note_reaction(state, target, {"text": [ref_line], "tags": ref_tags, "face": "angry"}, cmd_id + "_refused")
		msgs.append(ref_line)
		state.mark_met(target, "pc")
		return msgs
	var gain := state.rng.randi_range(GAIN_MIN, GAIN_MAX)
	var mood_delta := state.rng.randi_range(3, 6) if str(h["pc"].get("relation", "")) == "lover" else state.rng.randi_range(1, 3)
	h["pc"]["mood"] = clampi(int(h["pc"].get("mood", 50)) + mood_delta, 0, 100)
	h["self"]["arousal"] = clampi(int(h["self"].get("arousal", 0)) + state.rng.randi_range(3, 5), 0, 100)
	h["pc"]["affection"] = clampi(int(h["pc"].get("affection", 0)) + state.rng.randi_range(1, 2), 0, 100)
	var line := _pick_line(target, "nonsex", states, part, _tier(v), compare, state.short_name(target), state.name_of("pc"), state.name_of("rival"), state.rng, state.name_of("pc"))
	record_interaction(h, "pc", part, gain)
	if not line.is_empty():
		var render_tags := Tags.derive(state, target)
		render_tags.append("act:" + ("kiss" if part == "mouth" else part))
		Dialogue.note_reaction(state, target, {"text": [line], "tags": render_tags, "face": "blush"}, cmd_id)
		msgs.append(line)
		_maybe_append_oblivious(msgs, state, target, "pc", states, part, _tier(v), compare)
	_set_peek(state, target, part)
	state.mark_met(target, "pc")
	return msgs


static func legacy_extra_turns(min_s: int, max_s: int) -> int:
	if max_s <= 0:
		return EXTRA_TURNS_OFF
	if max_s <= 2:
		return 0
	if max_s <= 4:
		return 1
	return EXTRA_TURNS_MAX


static func budget_with_extra(base: int, extra: int) -> int:
	if extra < 0:
		return 0
	return base + clampi(extra, 0, EXTRA_TURNS_MAX)


static func extra_turn_index(tick: int, every: int, ap_max: int) -> int:
	if every <= 0 or tick <= 0 or tick > ap_max or tick % every == 0:
		return 0
	var after := tick - 1
	if after <= 0 or after % every != 0:
		return 0
	return int(after / every)


static func elapsed_extra_turns(tick: int, every: int, ap_max: int, limit: int) -> int:
	var used := 0
	for t in range(1, tick + 1):
		if extra_turn_index(t, every, ap_max) > 0:
			used += 1
	return mini(used, maxi(0, limit))


static func reserved_budget(base: int, extra: int, tick: int, every: int, ap_max: int) -> int:
	if extra < 0:
		return 0
	if extra == 0:
		return base
	return base + elapsed_extra_turns(tick, every, ap_max, extra)


static func ensure_extra_turns(state: State) -> void:
	if state.rival.has("extra_turns"):
		return
	var min_s := maxi(0, int(state.flags.get("rival_steps_min", 1)))
	var max_s := maxi(min_s, int(state.flags.get("rival_steps_max", 1)))
	var extra := legacy_extra_turns(min_s, max_s)
	state.rival["extra_turns"] = extra
	DevLog.info("Rival", "migrated legacy activity %d-%d -> extra=%d" % [min_s, max_s, extra])


static func extra_turns_enabled(state: State) -> bool:
	return bool(state.rival.get("extra_turns_enabled", false))


static func rival_target_turns(state: State) -> int:
	return clampi(int(state.rival.get("extra_turns", 2)), 2, 5)


static func rival_budget(state: State, base: int) -> int:
	ensure_extra_turns(state)
	if extra_turns_enabled(state):
		var target := rival_target_turns(state)
		if target > 2:
			return maxi(base, mini(target, Clock.ap_max(state)))
	return base


static func run_rival_steps(state: State, passive: bool) -> Array:
	ensure_extra_turns(state)
	var full_on := extra_turns_enabled(state)
	var target := rival_target_turns(state) if full_on else 0
	if state.rival.get("gave_up", false):
		DevLog.info("Rival", "skipped: gave_up (day=%d slot=%s tick=%d)" % [state.day, str(state.slot), state.tick])
		return []
	if not state.ongoing_sex.is_empty():
		DevLog.info("Rival", "skipped: ongoing_sex (day=%d slot=%s tick=%d)" % [state.day, str(state.slot), state.tick])
		return []
	if (SceneSex.active(state) and not SceneSexTime.time_flows(state)) or Events.has_pending(state):
		DevLog.info("Rival", "skipped: scene_or_event (day=%d slot=%s tick=%d)" % [state.day, str(state.slot), state.tick])
		return []
	var room_before := str(state.rival.get("room", ""))
	var steps_before := int(state.rival.get("steps", 0))
	var res := Rival.step(state, passive)
	var room_after := str(state.rival.get("room", ""))
	var msgs: Array = res["messages"]
	DevLog.info("Rival", "step day=%d slot=%s tick=%d room=%s->%s steps=%d->%d/%d target=%d passive=%s msgs=%d" % [
		state.day, str(state.slot), state.tick, room_before, room_after,
		steps_before, int(state.rival.get("steps", 0)), Rival.actions_per_slot(state),
		target, str(passive), msgs.size()
	])
	return msgs


static func _living_world_lines() -> Dictionary:
	return {
		"marisa": {
			"one": [
				"{name} adjusted her hat brim and glanced toward {pc}, humming a quiet tune.",
				"{name} tapped her fingers on her broomstick, looking restless.",
				"{name} let out a small yawn and stretched her arms above her head."
			],
			"multi": [
				"{name} leaned against the wall and gave {pc} a sideways grin.\n\"Hey, got anything interesting planned, or are we just hanging around?\"",
				"{name} fidgeted with her ribbon, her cheeks faintly warm.\n\"...What? Stop staring like that, it's distracting!\"",
				"{name} glanced toward the doorway, then lowered her voice.\n\"Feels like everyone's got something on their mind today, huh?\""
			]
		},
		"reimu": {
			"one": [
				"{name} sipped her tea slowly, keeping a quiet eye on {pc}.",
				"{name} smoothed down her skirt and sighed softly.",
				"{name} blinked drowsily, resting her chin in one hand."
			],
			"multi": [
				"{name} set her teacup down and looked over at {pc}.\n\"You're unusually quiet. Did something happen earlier?\"",
				"{name} tucked a loose strand of hair behind her ear, looking away.\n\"...If you're going to stand that close, at least say something.\"",
				"{name} glanced outside toward the shrine grounds, then back.\n\"It's peaceful right now... though it never stays that way for long.\""
			]
		},
		"sakuya": {
			"one": [
				"{name} checked her pocket watch with a practiced, unreadable expression.",
				"{name} straightened her apron and offered {pc} a polite, measured nod.",
				"{name} paused mid-step, her gaze lingering on {pc} for a fraction of a second."
			],
			"multi": [
				"{name} folded her hands neatly in front of her.\n\"Everything is in order. Do let me know if you require anything, {pc}.\"",
				"{name} paused while tidying the table, her composure slipping just a little.\n\"...You have a habit of watching people very closely, don't you?\"",
				"{name} glanced toward the corridor before speaking softly.\n\"We have a moment to ourselves. Try not to waste it.\""
			]
		},
		"sanae": {
			"one": [
				"{name} smiled brightly and clasped her hands together.",
				"{name} adjusted her hair ornament, glancing at {pc} with curiosity.",
				"{name} hummed softly, looking around the room with a cheerful air."
			],
			"multi": [
				"{name} tilted her head with a warm smile.\n\"You look like you've got something on your mind, {pc}. Want to talk?\"",
				"{name} pressed her hands to her cheeks, looking a little flustered.\n\"Ah—sorry, I was just thinking about something!\"",
				"{name} looked around the room and lowered her voice conspiratorially.\n\"It's nice when we get a quiet moment like this, isn't it?\""
			]
		}
	}


static func tick_living_world(state: State, passive: bool = false) -> Array:
	var out := []
	var pc_room := str(state.pc.get("room", ""))
	var slot := str(state.slot)
	var baseline := 55 if slot == "morning" else (45 if slot == "night" else 50)
	var in_room := []
	for id in state.heroines.keys():
		var h: Dictionary = state.heroines[id]
		var cd := int(h["self"].get("refusal_cooldown", 0))
		if cd > 0:
			h["self"]["refusal_cooldown"] = cd - 1
		var ag := int(h["self"].get("afterglow", 0))
		if ag > 0:
			h["self"]["afterglow"] = ag - 1
		var m := int(h["pc"].get("mood", 50))
		if m < baseline:
			h["pc"]["mood"] = mini(baseline, m + 1)
		elif m > baseline:
			h["pc"]["mood"] = maxi(baseline, m - 1)
		if str(h["self"].get("room", "")) == pc_room:
			in_room.append(id)
	var prev_in_room: Array = state.pc.get("_lw_room_ids", [])
	state.pc["_lw_room_ids"] = in_room.duplicate()
	if passive and not prev_in_room.is_empty():
		for id in in_room:
			if not prev_in_room.has(id):
				out.append("%s stepped into the room." % state.short_name(id))
		for id in prev_in_room:
			if not in_room.has(id) and state.heroines.has(id):
				out.append("%s left the room." % state.short_name(id))
	if in_room.is_empty():
		if passive and state.rng.randf() < 0.25:
			var distant := [
				"Soft footsteps echo briefly down the hallway outside.",
				"A faint voice drifts from another room, then fades into quiet.",
				"A door clicks shut somewhere else in the mansion."
			]
			out.append(distant[state.rng.randi_range(0, distant.size() - 1)])
		return out
	var picked: String = in_room[state.rng.randi_range(0, in_room.size() - 1)]
	var ph: Dictionary = state.heroines[picked]
	var arousal := int(ph["self"].get("arousal", 0))
	var ag_val := int(ph["self"].get("afterglow", 0))
	var aff := int(ph["pc"].get("affection", 0))
	var chance := 0.45 if passive else (0.25 if (ag_val > 0 or arousal >= 70) else 0.15)
	if state.rng.randf() >= chance:
		return out
	if passive and (aff >= 40 or arousal >= 60):
		ph["pc"]["mood"] = clampi(int(ph["pc"].get("mood", 50)) + 1, 0, 100)
	var bank := _living_world_lines()
	if not bank.has(picked):
		return out
	var rel := str(ph["pc"].get("relation", "stranger"))
	var ref_cd := int(ph["self"].get("refusal_cooldown", 0))
	var drunk := int(ph["self"].get("drunk", 0))
	var allow_playful := ref_cd == 0 and (aff >= 30 or rel != "stranger" or drunk > 0 or ag_val > 0)
	var pool: Array = bank[picked]["multi"] if (allow_playful and state.rng.randf() < 0.5) else bank[picked]["one"]
	var raw: String = pool[state.rng.randi_range(0, pool.size() - 1)]
	var line := raw.replace("{name}", state.short_name(picked)).replace("{pc}", state.name_of("pc"))
	Dialogue.note_reaction(state, picked, {"text": [line], "tags": Tags.derive(state, picked), "face": "blush" if (ag_val > 0 or arousal >= 70) else "neutral"}, "living_world")
	out.append(line)
	return out


static func extra_rival_turn(state: State, passive: bool) -> Array:
	var lw := tick_living_world(state, passive)
	ensure_extra_turns(state)
	if not extra_turns_enabled(state):
		return lw
	var every := int(state.balance("tick")["npc_every"])
	var ap_max := Clock.ap_max(state)
	if every <= 0 or state.tick <= 0 or state.tick > ap_max or state.tick % every == 0:
		return lw
	var target := mini(rival_target_turns(state), ap_max)
	var normal_turns := int(ap_max / every)
	var needed_extra := maxi(0, target - normal_turns)
	var odd_idx := int((state.tick + every - 1) / every)
	if odd_idx < 1 or odd_idx > needed_extra:
		return lw
	DevLog.info("Rival", "extra turn day=%d slot=%s tick=%d/%d (target=%d/session)" % [state.day, str(state.slot), state.tick, ap_max, target])
	var rv := run_rival_steps(state, passive)
	lw.append_array(rv)
	return lw


const SETTINGS_PATH := "user://devparts_settings.cfg"
static var _touch_scroll_loaded := false
static var _touch_scroll_on := true


static func touch_scroll_enabled() -> bool:
	if not _touch_scroll_loaded:
		_touch_scroll_loaded = true
		var cf := ConfigFile.new()
		if cf.load(SETTINGS_PATH) == OK:
			_touch_scroll_on = bool(cf.get_value("ui", "touch_scroll", true))
	return _touch_scroll_on


static func set_touch_scroll_enabled(on: bool) -> void:
	_touch_scroll_loaded = true
	_touch_scroll_on = on
	var cf := ConfigFile.new()
	cf.load(SETTINGS_PATH)
	cf.set_value("ui", "touch_scroll", on)
	cf.save(SETTINGS_PATH)


class _DragScrollHelper extends Node:
	const DRAG_THRESHOLD := 6.0
	var scroll: ScrollContainer
	var pressed: bool = false
	var dragging: bool = false
	var start_pos: Vector2 = Vector2.ZERO

	func _input(event: InputEvent) -> void:
		if not is_instance_valid(scroll) or not scroll.is_visible_in_tree():
			pressed = false
			dragging = false
			return
		var on := true
		var dp = load("res://scripts/dev_parts.gd")
		if dp != null:
			on = bool(dp.touch_scroll_enabled())
		if not on:
			pressed = false
			dragging = false
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and scroll.get_global_rect().has_point(event.position):
				pressed = true
				dragging = false
				start_pos = event.position
			elif not event.pressed:
				pressed = false
				dragging = false
		elif event is InputEventMouseMotion and pressed:
			if not dragging and event.position.distance_to(start_pos) >= DRAG_THRESHOLD:
				dragging = true
			if dragging:
				scroll.scroll_vertical -= int(event.relative.y)
		elif event is InputEventScreenTouch:
			if event.pressed and scroll.get_global_rect().has_point(event.position):
				pressed = true
				dragging = false
				start_pos = event.position
			elif not event.pressed:
				pressed = false
				dragging = false
		elif event is InputEventScreenDrag and scroll.get_global_rect().has_point(event.position):
			if not dragging and event.position.distance_to(start_pos) >= DRAG_THRESHOLD:
				dragging = true
			if dragging:
				scroll.scroll_vertical -= int(event.relative.y)


static func enable_drag_scroll(scroll: ScrollContainer) -> void:
	if scroll == null or scroll.has_meta("_dev_parts_drag_scroll"):
		return
	scroll.set_meta("_dev_parts_drag_scroll", true)
	var helper := _DragScrollHelper.new()
	helper.scroll = scroll
	scroll.add_child(helper)


static func inject_options_toggle(menu: Node) -> void:
	if not is_instance_valid(menu) or menu.has_meta("_dev_parts_touch_opt"):
		return
	var pages: Variant = menu.get("_pages")
	if not (pages is Dictionary) or not (pages as Dictionary).has("general"):
		return
	var gen: Variant = (pages as Dictionary)["general"]
	if not (gen is VBoxContainer):
		return
	menu.set_meta("_dev_parts_touch_opt", true)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var lbl := Label.new()
	lbl.text = "Touchscreen Drag Scroll" if _is_en() else "タッチ操作のドラッグスクロール"
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.tooltip_text = "Enable finger/mouse drag scrolling across all windows and lists (saved globally)." if _is_en() else "全ウィンドウ・一覧で指やドラッグによるスクロールを有効にする。"
	var cb := CheckButton.new()
	cb.button_pressed = touch_scroll_enabled()
	cb.focus_mode = Control.FOCUS_NONE
	cb.toggled.connect(func(on: bool) -> void:
		set_touch_scroll_enabled(on)
	)
	row.add_child(lbl)
	row.add_child(cb)
	(gen as VBoxContainer).add_child(row)


static func _attach_recursive(node: Node) -> void:
	if node is ScrollContainer:
		enable_drag_scroll(node as ScrollContainer)
	var scr: Variant = node.get_script()
	if scr is Script and str((scr as Script).resource_path).ends_with("/options_menu.gd"):
		inject_options_toggle.call_deferred(node)
	for c in node.get_children():
		_attach_recursive(c)


class _TouchScrollManager extends Node:
	func _ready() -> void:
		get_tree().node_added.connect(_on_node_added)

	func _on_node_added(node: Node) -> void:
		if node is ScrollContainer:
			var dp = load("res://scripts/dev_parts.gd")
			if dp != null:
				dp.enable_drag_scroll(node as ScrollContainer)
		var scr: Variant = node.get_script()
		if scr is Script and str((scr as Script).resource_path).ends_with("/options_menu.gd"):
			var dp2 = load("res://scripts/dev_parts.gd")
			if dp2 != null:
				dp2.inject_options_toggle.call_deferred(node)


static func install_touch_scroll(host: Node) -> void:
	if host == null:
		return
	var tree := host.get_tree()
	if tree == null or tree.root == null:
		return
	if tree.root.has_meta("_dev_parts_touch_mgr"):
		return
	tree.root.set_meta("_dev_parts_touch_mgr", true)
	var mgr := _TouchScrollManager.new()
	tree.root.add_child.call_deferred(mgr)
	_attach_recursive(tree.root)


static func maybe_little_act(state: State, id: String, passive: bool) -> Array:
	if passive or not state.heroines.has(id) or SceneSex.active(state):
		return []
	var room := state.room_of(id)
	var actor := ""
	if room == state.pc.get("room", ""):
		actor = "pc"
	elif room == state.room_of("rival"):
		actor = "rival"
	if actor.is_empty() or state.rng.randf() >= 0.35:
		return []
	var states := resolve_states(state, id, actor)
	var line := _pick_line(id, "little_act", states, "*", "*", "*", state.short_name(id), state.name_of(actor), state.name_of("rival"), state.rng, state.name_of("pc"))
	if line.is_empty():
		DevLog.debug("Initiative", "no little_act id=%s actor=%s" % [id, actor])
		return []
	DevLog.debug("Initiative", "little_act id=%s actor=%s" % [id, actor])
	var render_tags := Tags.derive(state, id)
	render_tags.append("little_act")
	Dialogue.note_reaction(state, id, {"text": [line], "tags": render_tags}, "little_act")
	return [line]
