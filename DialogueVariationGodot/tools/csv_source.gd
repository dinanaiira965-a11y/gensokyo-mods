extends RefCounted
## CSV and state-alias source parser for the DialogueVariation mod (Godot-only).

const REQUIRED_COLUMNS: Array[String] = [
	"key",
	"state",
	"tags",
	"unless",
	"text_ja",
	"text_en",
	"text_ko",
	"text_zh_CN",
	"face",
	"note",
	"once",
	"top",
	"mods",
	"night_invite",
]

const OPTIONAL_COLUMNS: Array[String] = ["layer"]
const LAYER_VALUES: Array[String] = ["auto", "speech", "reaction", "initiative", "thought", "event"]
const LAYER_DEFAULT := "auto"

const BOOLEAN_DEFAULTS := {
	"once": false,
	"top": false,
	"mods": true,
	"night_invite": false,
}


static func _err(msg: String) -> Dictionary:
	return {"ok": false, "error": msg}


static func _strip_bom(text: String) -> String:
	if text.begins_with("\ufeff"):
		return text.substr(1)
	return text


static func _normalize_newlines(text: String) -> String:
	return text.replace("\r\n", "\n").replace("\r", "\n")


static func _parse_csv_line(line: String, line_no: int, context_name: String) -> Dictionary:
	var cells: Array[String] = []
	var cur := ""
	var in_quotes := false
	var at_field_start := true
	var just_closed_quote := false
	var i := 0
	var n := line.length()

	while i < n:
		var ch := line.unicode_at(i)
		if in_quotes:
			if ch == 34: # '"'
				if i + 1 < n and line.unicode_at(i + 1) == 34:
					cur += "\""
					i += 2
					continue
				in_quotes = false
				just_closed_quote = true
				i += 1
				continue
			cur += String.chr(ch)
			i += 1
			continue

		if ch == 44: # ','
			cells.append(cur)
			cur = ""
			at_field_start = true
			just_closed_quote = false
			i += 1
			continue

		if ch == 34: # '"'
			if not at_field_start:
				return _err("%s line %d: unexpected quote inside unquoted CSV field." % [context_name, line_no])
			in_quotes = true
			at_field_start = false
			just_closed_quote = false
			i += 1
			continue

		if just_closed_quote:
			return _err("%s line %d: unexpected character after closing quote." % [context_name, line_no])

		at_field_start = false
		cur += String.chr(ch)
		i += 1

	if in_quotes:
		return _err("%s line %d: embedded newlines or unclosed quote in CSV cell are forbidden in v1." % [context_name, line_no])

	cells.append(cur)
	return {"ok": true, "cells": cells}


static func parse_csv_records(raw_text: String, context_name: String) -> Dictionary:
	var normalized := _normalize_newlines(_strip_bom(raw_text))
	var physical_lines := normalized.split("\n", true)
	var records: Array[Dictionary] = []

	for idx in physical_lines.size():
		var line := physical_lines[idx]
		var line_no := idx + 1
		if line.strip_edges().is_empty():
			continue
		var parsed := _parse_csv_line(line, line_no, context_name)
		if not parsed["ok"]:
			return parsed
		var cells: Array[String] = parsed["cells"]
		var all_blank := true
		for c in cells:
			if not c.strip_edges().is_empty():
				all_blank = false
				break
		if all_blank:
			continue
		records.append({"line": line_no, "cells": cells})

	return {"ok": true, "records": records}


static func load_columns_schema(schema_path: String) -> Dictionary:
	if not FileAccess.file_exists(schema_path):
		return _err("columns.json not found: %s" % schema_path)
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(schema_path))
	if not (parsed is Dictionary):
		return _err("columns.json is not a JSON object.")
	var req: Array = parsed.get("required_columns", [])
	var req_strs: Array[String] = []
	for item in req:
		req_strs.append(str(item))
	if req_strs != REQUIRED_COLUMNS:
		return _err("schema/columns.json required_columns mismatch.")
	return {"ok": true, "schema": parsed}


static func parse_tag_list(raw: String, context: String) -> Dictionary:
	var trimmed := raw.strip_edges()
	if trimmed.is_empty():
		var empty_tags: Array[String] = []
		return {"ok": true, "tags": empty_tags}

	var out: Array[String] = []
	var seen := {}
	for part in trimmed.split(";"):
		var tag := part.strip_edges()
		if tag.is_empty():
			return _err("%s: empty tag segment in '%s'" % [context, raw])
		if not seen.has(tag):
			seen[tag] = true
			out.append(tag)
	return {"ok": true, "tags": out}


static func load_states_csv(states_path: String) -> Dictionary:
	if not FileAccess.file_exists(states_path):
		return _err("states.csv not found: %s" % states_path)
	var raw := FileAccess.get_file_as_string(states_path)
	var res := parse_csv_records(raw, "states.csv")
	if not res["ok"]:
		return res
	var records: Array[Dictionary] = res["records"]
	if records.is_empty():
		return _err("states.csv is empty.")

	var header: Array[String] = records[0]["cells"]
	var header_line: int = records[0]["line"]
	if header != ["name", "tags"]:
		return _err("states.csv line %d: header must be exactly 'name,tags', got %s" % [header_line, str(header)])

	var name_re := RegEx.create_from_string("^[a-z0-9_]+$")
	var states := {}
	for i in range(1, records.size()):
		var rec := records[i]
		var line_no: int = rec["line"]
		var cells: Array[String] = rec["cells"]
		if cells.size() != 2:
			return _err("states.csv line %d: expected 2 cells, got %d" % [line_no, cells.size()])
		var state_name := cells[0].strip_edges()
		if state_name.is_empty() or name_re.search(state_name) == null:
			return _err("states.csv line %d: invalid state name '%s'" % [line_no, state_name])
		if states.has(state_name):
			return _err("states.csv line %d: duplicate state name '%s'" % [line_no, state_name])
		var tag_res := parse_tag_list(cells[1], "states.csv line %d tags" % line_no)
		if not tag_res["ok"]:
			return tag_res
		states[state_name] = tag_res["tags"]

	if not states.has("default") or not (states["default"] as Array).is_empty():
		return _err("states.csv must define 'default' with an empty tag list.")

	return {"ok": true, "states": states}


static func parse_bool_cell(raw: String, col: String, line_no: int, context_name: String) -> Dictionary:
	var val := raw.strip_edges()
	if val.is_empty():
		return {"ok": true, "value": bool(BOOLEAN_DEFAULTS[col])}
	if val == "true":
		return {"ok": true, "value": true}
	if val == "false":
		return {"ok": true, "value": false}
	return _err("%s line %d column '%s': expected 'true', 'false', or blank, got '%s'" % [context_name, line_no, col, raw])


static func _dedupe_preserve(items: Array) -> Array[String]:
	var out: Array[String] = []
	var seen := {}
	for item in items:
		var s := str(item)
		if not seen.has(s):
			seen[s] = true
			out.append(s)
	return out


static func fingerprint_of(row: Dictionary) -> String:
	var tags: Array = (row.get("expanded_tags", []) as Array).duplicate()
	tags.sort()
	var unless_arr: Array = (row.get("unless", []) as Array).duplicate()
	unless_arr.sort()
	return JSON.stringify([
		str(row.get("key", "")),
		tags,
		unless_arr,
		str(row.get("face", "")),
		bool(row.get("once", false)),
		bool(row.get("top", false)),
		bool(row.get("mods", true)),
		bool(row.get("night_invite", false)),
	])


static func parse_character_csv(csv_path: String, states: Dictionary, allow_missing_translations: bool = false) -> Dictionary:
	if not FileAccess.file_exists(csv_path):
		return _err("Character CSV not found: %s" % csv_path)
	var file_name := csv_path.get_file()
	var character_id := csv_path.get_file().get_basename().to_lower()
	var raw := FileAccess.get_file_as_string(csv_path)

	var parsed := parse_csv_records(raw, file_name)
	if not parsed["ok"]:
		return parsed
	var records: Array[Dictionary] = parsed["records"]
	if records.is_empty():
		return _err("%s: missing CSV header." % file_name)

	var raw_header: Array[String] = records[0]["cells"]
	var hdr_line: int = records[0]["line"]
	var header: Array[String] = []
	var header_map := {}
	for idx in raw_header.size():
		var col := raw_header[idx].strip_edges()
		if header_map.has(col):
			return _err("%s line %d: duplicate column name '%s'." % [file_name, hdr_line, col])
		header_map[col] = idx
		header.append(col)

	for req in REQUIRED_COLUMNS:
		if not header_map.has(req):
			return _err("%s line %d: missing required column '%s'." % [file_name, hdr_line, req])
	for col in header:
		if not REQUIRED_COLUMNS.has(col) and not OPTIONAL_COLUMNS.has(col):
			return _err("%s line %d: unknown column '%s'." % [file_name, hdr_line, col])

	var rows: Array[Dictionary] = []
	var warnings: Array[String] = []

	for r_idx in range(1, records.size()):
		var rec := records[r_idx]
		var line_no: int = rec["line"]
		var cells: Array[String] = rec["cells"]
		if cells.size() != header.size():
			return _err("%s line %d: expected %d cells, got %d." % [file_name, line_no, header.size(), cells.size()])

		var key := cells[header_map["key"]].strip_edges()
		if key.is_empty():
			return _err("%s line %d: 'key' is required." % [file_name, line_no])

		var state := cells[header_map["state"]].strip_edges()
		var state_tags: Array = []
		if not state.is_empty():
			if not states.has(state):
				return _err("%s line %d: unknown state alias '%s'." % [file_name, line_no, state])
			state_tags = states[state]

		var tags_res := parse_tag_list(cells[header_map["tags"]].strip_edges(), "%s line %d tags" % [file_name, line_no])
		if not tags_res["ok"]:
			return tags_res
		var unless_res := parse_tag_list(cells[header_map["unless"]].strip_edges(), "%s line %d unless" % [file_name, line_no])
		if not unless_res["ok"]:
			return unless_res

		var combined: Array = []
		combined.append_array(state_tags)
		combined.append_array(tags_res["tags"])
		var expanded_tags := _dedupe_preserve(combined)

		var text_ja := cells[header_map["text_ja"]].replace("\\n", "\n")
		var text_en := cells[header_map["text_en"]].replace("\\n", "\n")
		var text_ko := cells[header_map["text_ko"]].replace("\\n", "\n")
		var text_zh_cn := cells[header_map["text_zh_CN"]].replace("\\n", "\n")

		if text_ja.strip_edges().is_empty():
			return _err("%s line %d: 'text_ja' is required and must be non-empty." % [file_name, line_no])

		for loc_pair in [["text_en", text_en], ["text_ko", text_ko], ["text_zh_CN", text_zh_cn]]:
			var loc_col: String = loc_pair[0]
			var loc_val: String = loc_pair[1]
			if loc_val.strip_edges().is_empty():
				var msg := "%s line %d: '%s' is empty." % [file_name, line_no, loc_col]
				if allow_missing_translations:
					warnings.append(msg)
				else:
					return _err(msg)

		var once_res := parse_bool_cell(cells[header_map["once"]], "once", line_no, file_name)
		if not once_res["ok"]:
			return once_res
		var top_res := parse_bool_cell(cells[header_map["top"]], "top", line_no, file_name)
		if not top_res["ok"]:
			return top_res
		var mods_res := parse_bool_cell(cells[header_map["mods"]], "mods", line_no, file_name)
		if not mods_res["ok"]:
			return mods_res
		var ni_res := parse_bool_cell(cells[header_map["night_invite"]], "night_invite", line_no, file_name)
		if not ni_res["ok"]:
			return ni_res

		var layer := LAYER_DEFAULT
		if header_map.has("layer"):
			layer = cells[header_map["layer"]].strip_edges()
			if layer.is_empty():
				layer = LAYER_DEFAULT
		if not LAYER_VALUES.has(layer):
			return _err("%s line %d column 'layer': expected one of %s, got '%s'" % [file_name, line_no, str(LAYER_VALUES), layer])

		rows.append({
			"line_number": line_no,
			"key": key,
			"state": state,
			"tags": tags_res["tags"],
			"expanded_tags": expanded_tags,
			"unless": unless_res["tags"],
			"text_ja": text_ja,
			"text_en": text_en,
			"text_ko": text_ko,
			"text_zh_CN": text_zh_cn,
			"face": cells[header_map["face"]].strip_edges(),
			"note": cells[header_map["note"]].strip_edges(),
			"once": once_res["value"],
			"top": top_res["value"],
			"mods": mods_res["value"],
			"night_invite": ni_res["value"],
			"layer": layer,
		})

	return {
		"ok": true,
		"character_id": character_id,
		"rows": rows,
		"warnings": warnings,
	}
