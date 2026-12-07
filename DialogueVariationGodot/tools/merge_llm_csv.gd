extends SceneTree

## Merges contributor-generated DialogueVariationGodot CSVs into Mods/DialogueVariationGodot/src/characters/*.csv.
## Usage: godot --headless --quit --script Mods/DialogueVariationGodot/tools/merge_llm_csv.gd -- --in <dir1> [--in <dir2> ...]

const TARGET_DIR := "res://Mods/DialogueVariationGodot/src/characters/"
const HEROINES := ["Marisa", "Reimu", "Sakuya", "Sanae"]


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var in_dirs: Array[String] = []
	var i := 0
	while i < args.size():
		if args[i] == "--in" and i + 1 < args.size():
			in_dirs.append(args[i + 1])
			i += 2
		else:
			i += 1
	if in_dirs.is_empty():
		print("Usage: -- --in <contributor_dir> [--in <dir2> ...]")
		quit(0)
		return
	var total_added := 0
	for h in HEROINES:
		var target_path := TARGET_DIR + h + ".csv"
		var seen := _load_seen_keys(target_path)
		var added := 0
		for d in in_dirs:
			var src_path := d.path_join(h + ".csv")
			if not FileAccess.file_exists(src_path):
				continue
			var f_in := FileAccess.open(src_path, FileAccess.READ)
			var f_out := FileAccess.open(target_path, FileAccess.READ_WRITE)
			if f_in == null or f_out == null:
				continue
			f_out.seek_end()
			var header := true
			while not f_in.eof_reached():
				var row := f_in.get_csv_line()
				if header:
					header = false
					continue
				if row.size() != 15 or str(row[0]).strip_edges().is_empty():
					continue
				var sig := "%s|%s|%s|%s" % [row[0], row[1], row[2], row[3]]
				if seen.has(sig):
					continue
				seen[sig] = true
				f_out.store_csv_line(row)
				added += 1
		total_added += added
		print("Merged %s: +%d new rows" % [h, added])
	print("Total merged rows: %d" % total_added)
	quit(0)


static func _load_seen_keys(path: String) -> Dictionary:
	var seen := {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return seen
	var header := true
	while not f.eof_reached():
		var row := f.get_csv_line()
		if header:
			header = false
			continue
		if row.size() >= 4:
			seen["%s|%s|%s|%s" % [row[0], row[1], row[2], row[3]]] = true
	return seen
