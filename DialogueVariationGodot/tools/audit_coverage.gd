extends SceneTree

## Audits dialogue/reaction state coverage across DialogueVariationGodot and DevParts CSVs.
## Usage: godot --headless --quit --script Mods/DialogueVariationGodot/tools/audit_coverage.gd

const HEROINE_FILES := ["Marisa", "Reimu", "Sakuya", "Sanae"]
const DV_DIR := "res://Mods/DialogueVariationGodot/src/characters/"
const DP_DIR := "res://Mods/DevParts/src/characters/"

const TARGET_DV := {
	"talk": ["default", "lover", "lover_high", "coerced", "drunk", "with_rival"],
	"thoughts": ["default", "lover", "with_rival"],
	"thoughts_body": ["default", "lover", "with_rival"],
	"touch": ["default", "lover", "coerced", "drunk", "with_rival"],
	"kiss": ["default", "lover", "coerced", "drunk", "with_rival"],
}

const TARGET_DP := {
	"nonsex": ["default", "lover", "pc_lover_by_rival", "rival_lover_by_pc", "coerced", "drunk", "with_rival"],
	"little_act": ["default", "lover", "drunk", "coerced", "with_rival"],
	"bystander": ["default", "lover", "with_rival"],
}

const TARGET_KNOWLEDGE_TAGS := {
	"talk": ["knows_cheating", "knows_cheating_recent", "jealous_now"],
	"thoughts": ["knows_cheating", "jealous_now"],
	"touch": ["knows_cheating", "jealous_now"],
	"kiss": ["knows_cheating", "jealous_now"],
}


func _init() -> void:
	print("=== DialogueVariationGodot Coverage Audit ===")
	for name in HEROINE_FILES:
		var counts := _scan_csv(DV_DIR + name + ".csv", 0, 1)
		_report(name, counts, TARGET_DV)

	print("\n=== DevParts Coverage Audit ===")
	for name in HEROINE_FILES:
		var counts := _scan_csv(DP_DIR + name + ".csv", 0, 1)
		_report(name, counts, TARGET_DP)
	print("\n=== Knowledge / Witness Tag Audit ===")
	for name in HEROINE_FILES:
		var tag_counts := _scan_csv_tags(DV_DIR + name + ".csv", 0, 2)
		_report(name, tag_counts, TARGET_KNOWLEDGE_TAGS)
	quit(0)


static func _scan_csv(path: String, key_col: int, state_col: int) -> Dictionary:
	var out := {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return out
	var header := true
	while not f.eof_reached():
		var row := f.get_csv_line()
		if header:
			header = false
			continue
		if row.size() <= maxi(key_col, state_col):
			continue
		var k := str(row[key_col]).strip_edges()
		var st := str(row[state_col]).strip_edges()
		if k.is_empty():
			continue
		if not out.has(k):
			out[k] = {}
		out[k][st] = int(out[k].get(st, 0)) + 1
	return out


static func _scan_csv_tags(path: String, key_col: int, tags_col: int) -> Dictionary:
	var out := {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return out
	var header := true
	while not f.eof_reached():
		var row := f.get_csv_line()
		if header:
			header = false
			continue
		if row.size() <= maxi(key_col, tags_col):
			continue
		var k := str(row[key_col]).strip_edges()
		var raw_tags := str(row[tags_col]).strip_edges()
		if k.is_empty() or raw_tags.is_empty():
			continue
		if not out.has(k):
			out[k] = {}
		for t in raw_tags.split(";"):
			var ts := t.strip_edges()
			if not ts.is_empty():
				out[k][ts] = int(out[k].get(ts, 0)) + 1
	return out


static func _report(name: String, counts: Dictionary, targets: Dictionary) -> void:
	var missing: Array[String] = []
	for k in targets.keys():
		var by_state: Dictionary = counts.get(k, {})
		for st in targets[k]:
			var n := int(by_state.get(st, 0))
			if n == 0:
				missing.append("%s:%s" % [k, st])
	if missing.is_empty():
		print("[OK] %s — all target states covered" % name)
	else:
		print("[GAPS] %s — missing %d: %s" % [name, missing.size(), ", ".join(missing)])
