class_name DevParts
extends RefCounted
## Per-body-part development tracking, randomized growth, gates, and state/CSV-driven reactions.

const PARTS := ["breast", "mouth", "ass", "clit", "vagina"]
const PARAM_MAX := 100
const GAIN_MIN := 1
const GAIN_MAX := 5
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
static var pending_rival_steps_min := 1
static var pending_rival_steps_max := 1


static func blank() -> Dictionary:
	var out := {}
	for p in PARTS:
		out[p] = 0
	return out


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


static func value(side: Dictionary, part: String) -> int:
	if not PARTS.has(part):
		return 0
	var dp: Variant = side.get("dev_parts")
	if typeof(dp) != TYPE_DICTIONARY:
		return 0
	return clampi(int((dp as Dictionary).get(part, 0)), 0, PARAM_MAX)


static func apply_act(side: Dictionary, act: String, rng: RandomNumberGenerator = null) -> void:
	if not ACT_PARTS.has(act):
		return
	ensure(side)
	var dp: Dictionary = side["dev_parts"]
	var mapping: Dictionary = ACT_PARTS[act]
	for part in mapping.keys():
		if not PARTS.has(part):
			continue
		var gain := rng.randi_range(GAIN_MIN, GAIN_MAX) if rng != null else randi_range(GAIN_MIN, GAIN_MAX)
		dp[part] = clampi(int(dp.get(part, 0)) + gain, 0, PARAM_MAX)


static func add_part(side: Dictionary, part: String, amount: int) -> void:
	if not PARTS.has(part) or amount <= 0:
		return
	ensure(side)
	var dp: Dictionary = side["dev_parts"]
	dp[part] = clampi(int(dp.get(part, 0)) + amount, 0, PARAM_MAX)


static func stage_dev(state: State, id: String, actor: String, stage: String) -> int:
	var side: Dictionary = state.heroines[id][actor]
	match stage:
		"touch":
			return value(side, "breast")
		"caress":
			return maxi(
				value(side, "mouth"),
				maxi(value(side, "vagina"), value(side, "clit"))
			)
		"lick":
			return value(side, "clit")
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

	var v: int = value(state.heroines[id][actor], picked_part)
	var states := resolve_states(state, id, actor, tags)
	var line := _pick_line(id, "scene", states, picked_part, _tier(v), state.short_name(id), state.name_of(actor), state.name_of("rival"), state.rng)
	return [] if line.is_empty() else [line]


static func nonsex_pc(state: State, target: String, cmd_id: String) -> Array:
	print("[DevParts] nonsex_pc target=", target, " cmd=", cmd_id)
	if not state.heroines.has(target):
		return []
	var side: Dictionary = state.heroines[target]["pc"]
	ensure(side)
	var states := resolve_states(state, target, "pc")
	if cmd_id == "g_talk" or cmd_id == "talk":
		var best_part := _best_developed_part(side, 30)
		if best_part.is_empty() or state.rng.randf() >= 0.45:
			return []
		var v: int = value(side, best_part)
		var msgs := []
		var line := _pick_line(target, "gather", states, best_part, _tier(v), state.short_name(target), state.name_of("pc"), state.name_of("rival"), state.rng)
		if not line.is_empty():
			_set_peek(state, target, best_part)
			msgs.append(line)
			_maybe_append_oblivious(msgs, state, target, "pc", states, best_part, _tier(v))
		return msgs
	return []


static func nonsex_rival(state: State, id: String, step: String, visible: bool) -> Array:
	if not state.heroines.has(id):
		return []
	var side: Dictionary = state.heroines[id]["rival"]
	ensure(side)
	var part := ""
	if step == "kiss":
		part = "mouth"
		add_part(side, part, 1)
	elif step == "touch":
		part = "breast" if state.rng.randf() < 0.7 else "ass"
		add_part(side, part, 1)
	if not visible or part.is_empty():
		return []
	var v: int = value(side, part)
	var states := resolve_states(state, id, "rival")
	var msgs := []
	var line := _pick_line(id, "nonsex", states, part, _tier(v), state.short_name(id), state.name_of("rival"), state.name_of("rival"), state.rng)
	if not line.is_empty():
		_set_peek(state, id, part)
		msgs.append(line)
		_maybe_append_oblivious(msgs, state, id, "rival", states, part, _tier(v))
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
			var side: Dictionary = state.heroines[id][actor]
			var best_part := _best_developed_part(side, 30)
			if not best_part.is_empty() and state.rng.randf() < 0.30:
				var v: int = value(side, best_part)
				var states := resolve_states(state, id, actor)
				var line := _pick_line(id, "gather", states, best_part, _tier(v), state.short_name(id), state.name_of(actor), state.name_of("rival"), state.rng)
				if not line.is_empty():
					_set_peek(state, id, best_part)
					msgs.append(line)
					_maybe_append_oblivious(msgs, state, id, actor, states, best_part, _tier(v))
				return msgs
	return msgs


static func _maybe_append_oblivious(msgs: Array, state: State, id: String, actor: String, states: Array[String], part: String, tier: String) -> void:
	if actor == "rival" and states.has("pc_lover_by_rival") and state.room_of(id) == state.pc.get("room", ""):
		var ob_mc := _pick_line(id, "oblivious_mc", states, part, tier, state.short_name(id), state.name_of(actor), state.name_of("rival"), state.rng)
		if not ob_mc.is_empty():
			msgs.append(ob_mc)
	elif actor == "pc" and states.has("rival_lover_by_pc") and state.room_of(id) == state.room_of("rival"):
		var ob_rv := _pick_line(id, "oblivious_rival", states, part, tier, state.short_name(id), state.name_of(actor), state.name_of("rival"), state.rng)
		if not ob_rv.is_empty():
			msgs.append(ob_rv)


static func _best_developed_part(side: Dictionary, min_val: int) -> String:
	ensure(side)
	var best_p := ""
	var best_v := min_val - 1
	for p in ["breast", "ass", "mouth", "clit", "vagina"]:
		var v: int = value(side, p)
		if v > best_v:
			best_v = v
			best_p = p
	return best_p


static func _ensure_dialogue_loaded() -> void:
	if _dialogue_loaded:
		return
	_dialogue_loaded = true
	if not FileAccess.file_exists(DIALOGUE_JSON_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIALOGUE_JSON_PATH))
	if typeof(parsed) == TYPE_DICTIONARY:
		_dialogue_cache = parsed


static func _pick_line(id: String, context: String, states: Array[String], part: String, tier: String, name: String, actor_name: String, rival_name: String, rng: RandomNumberGenerator = null) -> String:
	_ensure_dialogue_loaded()
	var char_map: Variant = _dialogue_cache.get(id)
	if typeof(char_map) != TYPE_DICTIONARY:
		return ""
	var ctx_map: Variant = (char_map as Dictionary).get(context)
	if typeof(ctx_map) != TYPE_DICTIONARY:
		return ""
	var cm: Dictionary = ctx_map
	var pool: Array = []
	for st in states:
		var keys := [
			"%s|%s|%s" % [st, part, tier],
			"%s|%s|*" % [st, part],
			"%s|*|%s" % [st, tier],
			"%s|*|*" % st,
		]
		for k in keys:
			if cm.has(k) and typeof(cm[k]) == TYPE_ARRAY and not (cm[k] as Array).is_empty():
				pool = cm[k]
				break
		if not pool.is_empty():
			break
	if pool.is_empty():
		return ""
	var idx := rng.randi_range(0, pool.size() - 1) if rng != null else randi_range(0, pool.size() - 1)
	var entry: Dictionary = pool[idx]
	var loc := _locale_key()
	var tmpl := str(entry.get(loc, entry.get("en", entry.get("ja", ""))))
	var part_label := label_for(part).to_lower() if _is_en() else label_for(part)
	return tmpl.format({"name": name, "actor": actor_name, "rival": rival_name, "part": part_label})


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
		win = ForeplayWindowView.new()
		host.add_child(win)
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
		["dev_part_mouth", "Tease Lips", "唇に触れる"],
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


static func execute_nonsex_command(state: State, target: String, cmd_id: String) -> Array:
	if not state.heroines.has(target):
		return []
	var part := cmd_id.trim_prefix("dev_part_")
	if not PARTS.has(part):
		return []
	var side: Dictionary = state.heroines[target]["pc"]
	ensure(side)
	var gain := state.rng.randi_range(GAIN_MIN, GAIN_MAX)
	add_part(side, part, gain)
	var v: int = value(side, part)
	var states := resolve_states(state, target, "pc")
	var msgs := []
	var line := _pick_line(target, "nonsex", states, part, _tier(v), state.short_name(target), state.name_of("pc"), state.name_of("rival"), state.rng)
	if not line.is_empty():
		var render_tags := Tags.derive(state, target)
		render_tags.append("act:" + ("kiss" if part == "mouth" else part))
		Dialogue.note_reaction(state, target, {"text": [line], "tags": render_tags}, cmd_id)
		msgs.append(line)
		_maybe_append_oblivious(msgs, state, target, "pc", states, part, _tier(v))
	_set_peek(state, target, part)
	state.mark_met(target, "pc")
	return msgs


static func run_rival_steps(state: State, passive: bool) -> Array:
	if not state.flags.has("rival_steps_min"):
		state.flags["rival_steps_min"] = pending_rival_steps_min
		state.flags["rival_steps_max"] = pending_rival_steps_max
	var min_s := maxi(1, int(state.flags.get("rival_steps_min", 1)))
	var max_s := maxi(min_s, int(state.flags.get("rival_steps_max", 1)))
	var count := state.rng.randi_range(min_s, max_s) if max_s > min_s else min_s
	var msgs := []
	for _i in range(count):
		if state.rival.get("gave_up", false) or not state.ongoing_sex.is_empty() or Events.has_pending(state):
			break
		msgs.append_array(Rival.step(state, passive)["messages"])
	return msgs


class _DragScrollHelper extends Node:
	var scroll: ScrollContainer
	var dragging: bool = false

	func _input(event: InputEvent) -> void:
		if not is_instance_valid(scroll) or not scroll.is_visible_in_tree():
			dragging = false
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and scroll.get_global_rect().has_point(event.position):
				dragging = true
			elif not event.pressed:
				dragging = false
		elif event is InputEventMouseMotion and dragging:
			scroll.scroll_vertical -= int(event.relative.y)
		elif event is InputEventScreenDrag and scroll.get_global_rect().has_point(event.position):
			scroll.scroll_vertical -= int(event.relative.y)


static func enable_drag_scroll(scroll: ScrollContainer) -> void:
	if scroll == null or scroll.has_meta("_dev_parts_drag_scroll"):
		return
	scroll.set_meta("_dev_parts_drag_scroll", true)
	var helper := _DragScrollHelper.new()
	helper.scroll = scroll
	scroll.add_child(helper)


static func set_rival_activity_range(key: String) -> void:
	var parts := key.split("-")
	if parts.size() == 2:
		pending_rival_steps_min = int(parts[0])
		pending_rival_steps_max = int(parts[1])


static func prompt_rival_activity(host: Control, on_done: Callable) -> void:
	if host == null:
		on_done.call()
		return
	var overlay := ColorRect.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.color = Color(0, 0, 0, 0.55)
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(360, 0)
	overlay.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	var title := Label.new()
	title.text = "Rival Activity (Per Time Slot)" if _is_en() else "ライバル行動回数（時間帯ごと）"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var choices := [
		[1, 1, "Default (1x)" if _is_en() else "標準（1回）"],
		[1, 3, "Active (1–3x Random)" if _is_en() else "積極的（1〜3回ランダム）"],
		[1, 4, "Aggressive (1–4x Random)" if _is_en() else "過激（1〜4回ランダム）"],
	]
	for c in choices:
		var btn := Button.new()
		btn.text = str(c[2])
		var lo: int = int(c[0])
		var hi: int = int(c[1])
		btn.pressed.connect(func() -> void:
			pending_rival_steps_min = lo
			pending_rival_steps_max = hi
			overlay.queue_free()
			on_done.call()
		)
		box.add_child(btn)
	host.add_child(overlay)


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
	var line := _pick_line(id, "little_act", states, "*", "*", state.short_name(id), state.name_of(actor), state.name_of("rival"), state.rng)
	if line.is_empty():
		return []
	var render_tags := Tags.derive(state, id)
	render_tags.append("little_act")
	Dialogue.note_reaction(state, id, {"text": [line], "tags": render_tags}, "little_act")
	return [line]
