extends RefCounted
## Lightweight runtime logger for Gensokyo mods.
##
## Levels: ERROR < WARN < INFO < DEBUG < TRACE.
## Configure with --mod-log-level=debug, --mod-log-file=user://logs/devparts.log,
## --mod-log-console=0, or GENSO_MOD_LOG_LEVEL / GENSO_MOD_LOG_FILE.

enum Level { ERROR, WARN, INFO, DEBUG, TRACE }

const LEVEL_NAMES: Array[String] = ["ERROR", "WARN", "INFO", "DEBUG", "TRACE"]
const MAX_BYTES := 1024 * 1024
const DEFAULT_FILE := "user://logs/devparts.log"

static var level: int = Level.INFO
static var file_path: String = DEFAULT_FILE
static var mirror_console: bool = true
static var _configured := false


static func _parse_level(raw: String) -> int:
	match raw.strip_edges().to_lower():
		"error", "0":
			return Level.ERROR
		"warn", "warning", "1":
			return Level.WARN
		"info", "2":
			return Level.INFO
		"debug", "3":
			return Level.DEBUG
		"trace", "4":
			return Level.TRACE
	return Level.INFO


static func configure(args: PackedStringArray = PackedStringArray()) -> void:
	if _configured:
		return
	_configured = true
	var env_level := OS.get_environment("GENSO_MOD_LOG_LEVEL")
	if not env_level.is_empty():
		level = _parse_level(env_level)
	var env_file := OS.get_environment("GENSO_MOD_LOG_FILE")
	if not env_file.is_empty():
		file_path = env_file
	for a in args:
		var arg := str(a)
		if arg.begins_with("--mod-log-level="):
			level = _parse_level(arg.substr("--mod-log-level=".length()))
		elif arg.begins_with("--mod-log-file="):
			file_path = arg.substr("--mod-log-file=".length())
		elif arg.begins_with("--mod-log-console="):
			var raw := arg.substr("--mod-log-console=".length()).strip_edges().to_lower()
			mirror_console = raw not in ["0", "false", "no", "off"]


static func configure_for_tests(p_level: int, p_file: String, p_console: bool) -> void:
	_configured = true
	level = p_level
	file_path = p_file
	mirror_console = p_console


static func _ensure_configured() -> void:
	if not _configured:
		configure(OS.get_cmdline_user_args())


static func enabled(l: int) -> bool:
	_ensure_configured()
	return l <= level


static func _rotate_if_needed() -> void:
	if file_path.is_empty() or not FileAccess.file_exists(file_path):
		return
	var f := FileAccess.open(file_path, FileAccess.READ)
	if f == null:
		return
	var size := f.get_length()
	f.close()
	if size < MAX_BYTES:
		return
	var da := DirAccess.open(file_path.get_base_dir())
	if da == null:
		return
	var base := file_path.get_file()
	var bak := base + ".1"
	if FileAccess.file_exists(file_path.get_base_dir().path_join(bak)):
		da.remove(bak)
	da.rename(base, bak)


static func _write_line(text: String) -> void:
	if file_path.is_empty():
		return
	var dir_path := file_path.get_base_dir()
	if not dir_path.is_empty():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
	_rotate_if_needed()
	var f: FileAccess
	if FileAccess.file_exists(file_path):
		f = FileAccess.open(file_path, FileAccess.READ_WRITE)
		if f != null:
			f.seek_end()
	else:
		f = FileAccess.open(file_path, FileAccess.WRITE)
	if f == null:
		printerr("[DevLog] cannot write log file: ", file_path)
		return
	f.store_line(text)
	f.close()


static func emit(l: int, tag: String, msg: String) -> void:
	if not enabled(l):
		return
	var text := "[%s] [%s] [%s] frame=%d %s" % [
		Time.get_datetime_string_from_system(),
		LEVEL_NAMES[clampi(l, 0, LEVEL_NAMES.size() - 1)],
		tag,
		Engine.get_process_frames(),
		msg,
	]
	if mirror_console or l <= Level.WARN:
		if l <= Level.WARN:
			printerr(text)
		else:
			print(text)
	_write_line(text)


static func error(tag: String, msg: String) -> void:
	emit(Level.ERROR, tag, msg)


static func warn(tag: String, msg: String) -> void:
	emit(Level.WARN, tag, msg)


static func info(tag: String, msg: String) -> void:
	emit(Level.INFO, tag, msg)


static func debug(tag: String, msg: String) -> void:
	emit(Level.DEBUG, tag, msg)


static func trace(tag: String, msg: String) -> void:
	emit(Level.TRACE, tag, msg)


static func dump(tag: String, label: String, value: Variant, max_chars: int = 500) -> void:
	var text := JSON.stringify(value, "", false)
	if text.length() > max_chars:
		text = text.substr(0, max_chars) + "..."
	debug(tag, "%s=%s" % [label, text])
