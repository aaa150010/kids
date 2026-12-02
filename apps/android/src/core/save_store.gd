extends Node

signal changed
signal save_failed(message: String)

const SAVE_PATH := "user://save-v1.json"
const BACKUP_PATH := "user://save-v1.backup.json"
const TEMP_SUFFIX := ".tmp"
const STORE_SCHEMA_VERSION := 3
const EXTERNAL_BACKUP_INTERVAL := 8.0
const EXTERNAL_BACKUP_FORMAT := 1

var data: Dictionary = {}
var contexts: Dictionary = {}
var last_save_ok := true
var last_save_error := ""
var last_external_backup_ok := true
var last_external_backup_error := ""
var _primary_was_valid := false
var _save_path := SAVE_PATH
var _backup_path := BACKUP_PATH
var _flush_pending := false
var _external_backup_pending := false
var _external_backup_elapsed := 0.0
var _external_backup_writing := false
var _needs_schema_migration := false
var _session_learning: Dictionary = {}
var _session_records: Dictionary = {}
var _session_record_ids: Dictionary = {}
var _session_generation := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	randomize()
	var override_path := OS.get_environment("KIDS_PLAYGROUND_SAVE_PATH").strip_edges()
	if not override_path.is_empty() and override_path.begins_with("user://"):
		_save_path = override_path
		_backup_path = override_path + ".backup"
	data = _default_data() if OS.get_environment("KIDS_PLAYGROUND_AUDIT") == "1" else _load()
	set_process(false)
	if _needs_schema_migration:
		_flush_pending = true
		call_deferred("_flush_deferred")


func _notification(what: int) -> void:
	if what in [
		NOTIFICATION_APPLICATION_FOCUS_OUT,
		NOTIFICATION_APPLICATION_PAUSED,
		NOTIFICATION_WM_CLOSE_REQUEST,
	]:
		flush()
		_write_external_backup()


func _default_data() -> Dictionary:
	return {
		"schemaVersion": STORE_SCHEMA_VERSION,
		"settings": {
			"soundOn": true,
			"musicOn": true,
			"speechOn": true,
			"hapticsOn": true,
			"sfxVolume": 1.0,
			"musicVolume": 1.0,
			"speechVolume": 0.72,
		},
		"lobbyOrder": [],
		"difficulty": {},
	}


func _load() -> Dictionary:
	var primary: Variant = _read_json(_save_path)
	if _valid_envelope(primary):
		if primary is Dictionary and _sections_are_typed(primary):
			_needs_schema_migration = int(primary.get("schemaVersion", 0)) < STORE_SCHEMA_VERSION
			_primary_was_valid = true
			return _normalize(primary)
		push_warning("设置主文件部分字段损坏，尝试读取备份。")
	_primary_was_valid = false
	for path in [_save_path + TEMP_SUFFIX, _backup_path]:
		var recovered: Variant = _read_json(path)
		if _valid_envelope(recovered):
			push_warning("设置主文件不可用，已从 %s 恢复。" % path)
			_needs_schema_migration = true
			return _normalize(recovered)
	return _default_data()


func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var text := file.get_as_text()
	file.close()
	var parser := JSON.new()
	if parser.parse(text) != OK:
		return null
	return parser.data


func _valid_envelope(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	var schema := int(value.get("schemaVersion", -1))
	return schema in [1, 2, STORE_SCHEMA_VERSION]


func _sections_are_typed(source: Dictionary) -> bool:
	var expected := {
		"settings": TYPE_DICTIONARY,
		"lobbyOrder": TYPE_ARRAY,
		"difficulty": TYPE_DICTIONARY,
	}
	for key in expected:
		if source.has(key) and typeof(source[key]) != int(expected[key]):
			return false
	return true


func _normalize(source: Dictionary) -> Dictionary:
	var result := _default_data()
	var source_settings: Variant = source.get("settings", {})
	if source_settings is Dictionary:
		for key in ["soundOn", "musicOn", "speechOn", "hapticsOn"]:
			if source_settings.get(key) is bool:
				result.settings[key] = bool(source_settings[key])
		for key in ["sfxVolume", "musicVolume", "speechVolume"]:
			var value: Variant = source_settings.get(key, result.settings[key])
			var fallback := 0.72 if key == "speechVolume" else 1.0
			result.settings[key] = (
				clampf(float(value), 0.0, 1.0)
				if (value is float or value is int) and is_finite(float(value))
				else fallback
			)
		for key in source_settings:
			var key_name := str(key)
			if key_name in ["soundOn", "musicOn", "speechOn", "hapticsOn", "sfxVolume", "musicVolume", "speechVolume"]:
				continue
			var value: Variant = source_settings[key]
			if value is bool or value is int or value is float or value is String:
				result.settings[key_name] = value
	var source_order: Variant = source.get("lobbyOrder", [])
	if source_order is Array:
		result.lobbyOrder = source_order.filter(func(id): return id is String)
	var source_difficulty: Variant = source.get("difficulty", {})
	if source_difficulty is Dictionary:
		for game_id in source_difficulty:
			var value: Variant = source_difficulty[game_id]
			if value is String:
				var normalized := GameTuning.normalize(value)
				if normalized != "auto":
					result.difficulty[str(game_id)] = normalized
	return result


func flush() -> bool:
	_flush_pending = false
	if OS.get_environment("KIDS_PLAYGROUND_AUDIT") == "1":
		last_save_ok = true
		last_save_error = ""
		return true
	if data.is_empty():
		last_save_ok = false
		last_save_error = "设置尚未初始化"
		save_failed.emit(last_save_error)
		return false
	data.schemaVersion = STORE_SCHEMA_VERSION
	if not _sections_are_typed(data):
		last_save_ok = false
		last_save_error = "设置内容格式异常"
		push_error(last_save_error)
		save_failed.emit(last_save_error)
		return false
	var text := JSON.stringify(data, "\t")
	var temporary := _save_path + TEMP_SUFFIX
	var migrating := _needs_schema_migration
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		last_save_ok = false
		last_save_error = "无法打开设置临时文件"
		save_failed.emit(last_save_error)
		return false
	file.store_string(text)
	file.flush()
	file.close()
	if _primary_was_valid and not migrating and FileAccess.file_exists(_save_path):
		var backup_tmp := _backup_path + TEMP_SUFFIX
		if FileAccess.file_exists(backup_tmp):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(backup_tmp))
		var copy_error := DirAccess.copy_absolute(
			ProjectSettings.globalize_path(_save_path),
			ProjectSettings.globalize_path(backup_tmp)
		)
		if copy_error == OK:
			if FileAccess.file_exists(_backup_path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(_backup_path))
			DirAccess.rename_absolute(
				ProjectSettings.globalize_path(backup_tmp),
				ProjectSettings.globalize_path(_backup_path)
			)
	var error := DirAccess.rename_absolute(
		ProjectSettings.globalize_path(temporary),
		ProjectSettings.globalize_path(_save_path)
	)
	if error != OK:
		last_save_ok = false
		last_save_error = "设置替换失败，已保留临时文件供下次恢复"
		save_failed.emit(last_save_error)
		return false
	if migrating:
		var backup_tmp := _backup_path + TEMP_SUFFIX
		if FileAccess.file_exists(backup_tmp):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(backup_tmp))
		var backup_file := FileAccess.open(backup_tmp, FileAccess.WRITE)
		if backup_file != null:
			backup_file.store_string(text)
			backup_file.flush()
			backup_file.close()
			if FileAccess.file_exists(_backup_path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(_backup_path))
			DirAccess.rename_absolute(
				ProjectSettings.globalize_path(backup_tmp),
				ProjectSettings.globalize_path(_backup_path)
			)
		elif FileAccess.file_exists(_backup_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(_backup_path))
			push_warning("旧版设置备份无法换成新版，已移除旧备份。")
		_needs_schema_migration = false
	_primary_was_valid = true
	last_save_ok = true
	last_save_error = ""
	_mark_external_backup_pending()
	return true


func _request_flush() -> void:
	if _flush_pending:
		return
	_flush_pending = true
	call_deferred("_flush_deferred")


func _flush_deferred() -> void:
	if not _flush_pending:
		return
	flush()


func save_status_text() -> String:
	return "本局只在本次运行中保留"


func storage_paths() -> Dictionary:
	return {"save": _save_path, "backup": _backup_path}


func external_backup_location() -> String:
	return "系统下载目录"


func external_backup_info() -> Dictionary:
	var payload := _read_external_backup_payload()
	if payload.is_empty():
		return {}
	var save: Variant = payload.get("data", null)
	if not save is Dictionary or not _valid_envelope(save):
		return {}
	return {
		"createdAt": int(payload.get("createdAt", 0)),
		"version": str(payload.get("appVersion", "")),
		"settingsAvailable": true,
	}


func restore_external_backup() -> bool:
	var payload := _read_external_backup_payload()
	if payload.is_empty():
		return false
	var save: Variant = payload.get("data", null)
	if not save is Dictionary or not _valid_envelope(save):
		return false
	data = _normalize(save)
	if not flush():
		return false
	changed.emit()
	return true


func _process(delta: float) -> void:
	if not _external_backup_pending or _external_backup_writing:
		return
	_external_backup_elapsed += delta
	if _external_backup_elapsed < EXTERNAL_BACKUP_INTERVAL:
		return
	_write_external_backup()


func _mark_external_backup_pending() -> void:
	if OS.get_environment("KIDS_PLAYGROUND_AUDIT") == "1":
		return
	_external_backup_pending = true
	_external_backup_elapsed = 0.0
	set_process(true)


func _write_external_backup() -> bool:
	if _external_backup_writing:
		return false
	if OS.get_environment("KIDS_PLAYGROUND_AUDIT") == "1":
		last_external_backup_ok = true
		last_external_backup_error = ""
		return true
	if data.is_empty():
		return false
	_external_backup_writing = true
	_external_backup_pending = false
	var payload := {
		"backupFormat": EXTERNAL_BACKUP_FORMAT,
		"createdAt": int(Time.get_unix_time_from_system()),
		"appVersion": str(ProjectSettings.get_setting("application/config/version", "")),
		"data": data,
	}
	var plugin := _backup_plugin()
	var ok := false
	if plugin != null:
		ok = bool(plugin.call("writeExternalBackup", JSON.stringify(payload, "\t")))
	last_external_backup_ok = ok
	last_external_backup_error = "" if ok else "无法写入系统下载目录备份"
	_external_backup_writing = false
	if not ok:
		push_warning(last_external_backup_error)
	return ok


func _read_external_backup_payload() -> Dictionary:
	var plugin := _backup_plugin()
	if plugin == null:
		return {}
	var text := str(plugin.call("readExternalBackup"))
	if text.strip_edges().is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		return {}
	var payload: Dictionary = parsed
	if int(payload.get("backupFormat", 0)) != EXTERNAL_BACKUP_FORMAT:
		return {}
	return payload


func _backup_plugin() -> Object:
	if not Engine.has_singleton("UpdateInstaller"):
		return null
	return Engine.get_singleton("UpdateInstaller")


func settings() -> Dictionary:
	return data.settings


func set_setting(key: String, value: Variant, persist: bool = true) -> void:
	data.settings[key] = value
	changed.emit()
	if persist:
		flush()


func difficulty(game_id: String, _seat_id: String = "") -> String:
	var value := str(data.get("difficulty", {}).get(game_id, "normal"))
	var normalized := GameTuning.normalize(value)
	return "normal" if normalized == "auto" else normalized


func set_difficulty(game_id: String, _seat_id: String, value: String) -> void:
	if not data.has("difficulty"):
		data.difficulty = {}
	var normalized := GameTuning.normalize(value)
	data.difficulty[game_id] = "normal" if normalized == "auto" else normalized
	flush()
	changed.emit()


func lobby_order(defaults: Array) -> Array[String]:
	var saved: Array = data.get("lobbyOrder", [])
	var result: Array[String] = []
	for id in saved:
		if id in defaults and not (id in result):
			result.append(str(id))
	var content := get_tree().root.get_node_or_null("/root/ContentDB")
	for id in defaults:
		if id in result:
			continue
		var group := "games"
		if content != null:
			group = str(content.game(str(id)).get("group", "games"))
		var insertion := result.size()
		var found_group := false
		for index in range(result.size() - 1, -1, -1):
			var prior_group := "games"
			if content != null:
				prior_group = str(content.game(str(result[index])).get("group", "games"))
			if prior_group == group:
				insertion = index + 1
				found_group = true
				break
		if not found_group and group == "games":
			for index in result.size():
				var prior_group := "games"
				if content != null:
					prior_group = str(content.game(str(result[index])).get("group", "games"))
				if prior_group != "games":
					insertion = index
					break
		result.insert(insertion, str(id))
	return result


func set_lobby_order(order: Array) -> void:
	data.lobbyOrder = order.duplicate()
	flush()
	changed.emit()


func begin_session(game_id: String, mode_id: String, player_ids: Array) -> void:
	_session_generation += 1
	contexts[game_id] = {
		"modeId": mode_id,
		"ids": player_ids.duplicate(),
		"generation": _session_generation,
	}
	_session_learning.clear()
	_session_records.clear()
	_session_record_ids.clear()
	changed.emit()


func set_context(game_id: String, mode_id: String, player_ids: Array) -> void:
	var current: Dictionary = contexts.get(game_id, {})
	if str(current.get("modeId", "")) != mode_id or current.get("ids", []) != player_ids:
		begin_session(game_id, mode_id, player_ids)


func end_session(game_id: String = "") -> void:
	if game_id.is_empty():
		contexts.clear()
	else:
		contexts.erase(game_id)
	_session_learning.clear()
	_session_records.clear()
	_session_record_ids.clear()
	changed.emit()


func primary_id(game_id: String) -> String:
	var ids_value: Variant = contexts.get(game_id, {}).get("ids", [])
	if ids_value is Array and not ids_value.is_empty():
		return str(ids_value[0])
	return "seat_1"


func save_state(
	_game_id: String,
	_player_id: String,
	_state: Dictionary,
	_note: String = "",
	_resume: bool = true
) -> bool:
	return true


func load_state(_game_id: String, _player_ids: Array) -> Dictionary:
	return {}


func clear_state(_game_id: String, _seat_id: String) -> void:
	_session_learning.clear()
	_session_records.clear()
	_session_record_ids.clear()


func progress(_game_id: String) -> Dictionary:
	return {}


func all_progress() -> Dictionary:
	return {}


func resumable_sessions() -> Array:
	return []


func records_for(player_id: String) -> Dictionary:
	if not _session_records.has(player_id):
		_session_records[player_id] = {"games": {}, "skills": {}, "sessions": []}
	return _session_records[player_id]


func record_outcome(
	player_id: String,
	game_id: String,
	outcome: String,
	score: int,
	correct: int = 0,
	answered: int = 0,
	skills: Dictionary = {},
	session_id: String = ""
) -> bool:
	if not session_id.is_empty():
		if _session_record_ids.has(session_id):
			return true
		_session_record_ids[session_id] = true
	var record := records_for(player_id)
	var game_value: Variant = record.games.get(game_id, {})
	var game: Dictionary = game_value if game_value is Dictionary else {
		"plays": 0,
		"wins": 0,
		"draws": 0,
		"losses": 0,
		"correct": 0,
		"answered": 0,
		"bestScore": 0,
		"lastOutcome": "played",
	}
	game.plays = int(game.get("plays", 0)) + 1
	game.wins = int(game.get("wins", 0)) + (1 if outcome == "win" else 0)
	game.draws = int(game.get("draws", 0)) + (1 if outcome == "draw" else 0)
	game.losses = int(game.get("losses", 0)) + (1 if outcome == "loss" else 0)
	game.correct = int(game.get("correct", 0)) + correct
	game.answered = int(game.get("answered", 0)) + answered
	game.bestScore = maxi(int(game.get("bestScore", 0)), score)
	game.lastOutcome = outcome
	record.games[game_id] = game
	for axis in skills:
		if skills[axis] is Dictionary:
			var current: Dictionary = record.skills.get(axis, {"correct": 0, "answered": 0})
			current.correct = int(current.get("correct", 0)) + int(skills[axis].get("correct", 0))
			current.answered = int(current.get("answered", 0)) + int(skills[axis].get("answered", 0))
			record.skills[axis] = current
	return true


func learning(player_id: String, game_id: String, mode_id: String = "classic") -> Dictionary:
	var key := "%s:%s:%s" % [player_id, game_id, mode_id]
	if not _session_learning.has(key):
		_session_learning[key] = {
			"stars": {},
			"wrongIds": [],
			"recentIds": [],
			"learnedIds": [],
			"tutorialSeen": false,
		}
	return _session_learning[key]


func complete_level(
	player_id: String,
	game_id: String,
	level_id: int,
	stars: int,
	mode_id: String = "classic"
) -> void:
	var progress_data := learning(player_id, game_id, mode_id)
	progress_data.stars[str(level_id)] = maxi(
		int(progress_data.stars.get(str(level_id), 0)),
		clampi(stars, 0, 3)
	)


func level_unlocked(
	_player_id: String,
	_game_id: String,
	level_id: int,
	_mode_id: String = "classic"
) -> bool:
	return level_id > 0
