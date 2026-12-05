extends Node

signal changed
signal save_failed(message: String)

const SAVE_PATH := "user://save-v1.json"
const BACKUP_PATH := "user://save-v1.backup.json"
const TEMP_SUFFIX := ".tmp"
const STORE_SCHEMA_VERSION := 4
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
		"gameProgress": {},
		"reading": {"favorites": [], "bookmarks": {}},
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
			_needs_schema_migration = int(recovered.get("schemaVersion", 0)) < STORE_SCHEMA_VERSION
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
	return schema in [1, 2, 3, STORE_SCHEMA_VERSION]


func _sections_are_typed(source: Dictionary) -> bool:
	var expected := {
		"settings": TYPE_DICTIONARY,
		"lobbyOrder": TYPE_ARRAY,
		"difficulty": TYPE_DICTIONARY,
		"gameProgress": TYPE_DICTIONARY,
		"reading": TYPE_DICTIONARY,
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
	if int(source.get("schemaVersion", 0)) < 4:
		return result
	var source_progress: Variant = source.get("gameProgress", {})
	if source_progress is Dictionary:
		for game_id in source_progress:
			var key := str(game_id).strip_edges()
			if not _valid_content_id(key):
				continue
			result.gameProgress[key] = _normalize_game_progress(source_progress[game_id])
	var reading: Variant = source.get("reading", {})
	if reading is Dictionary:
		var favorites: Variant = reading.get("favorites", [])
		if favorites is Array:
			for story_id in favorites:
				var key := str(story_id).strip_edges()
				if _valid_content_id(key) and not (key in result.reading.favorites):
					result.reading.favorites.append(key)
		var bookmarks: Variant = reading.get("bookmarks", {})
		if bookmarks is Dictionary:
			for story_id in bookmarks:
				var key := str(story_id).strip_edges()
				if _valid_content_id(key) and bookmarks[story_id] is Dictionary:
					result.reading.bookmarks[key] = _normalize_bookmark(bookmarks[story_id])
	return result


func _valid_content_id(value: String) -> bool:
	return not value.is_empty() and value.length() <= 96 and not value.contains(":")


func _normalize_game_progress(value: Variant) -> Dictionary:
	var result := _empty_game_progress()
	if not value is Dictionary:
		return result
	result.bestScore = maxi(0, int(value.get("bestScore", 0)))
	var mode_best: Variant = value.get("modeBest", {})
	if mode_best is Dictionary:
		for mode_id in mode_best:
			var key := str(mode_id).strip_edges().left(48)
			var score: Variant = mode_best[mode_id]
			if not key.is_empty() and (score is int or score is float) and is_finite(float(score)):
				result.modeBest[key] = maxi(0, int(score))
	var completed: Variant = value.get("completed", {})
	if completed is Dictionary:
		for mode_id in completed:
			if not completed[mode_id] is Dictionary:
				continue
			var clean_levels := {}
			for level_id in completed[mode_id]:
				var number := int(level_id)
				if str(number) != str(level_id) or number <= 0 or number > 999:
					continue
				var record: Variant = completed[mode_id][level_id]
				if not record is Dictionary:
					continue
				clean_levels[str(number)] = {
					"rating": clampi(int(record.get("rating", 0)), 0, 3),
					"bestScore": maxi(0, int(record.get("bestScore", 0))),
				}
			result.completed[str(mode_id).left(48)] = clean_levels
	var favorites: Variant = value.get("favorites", [])
	if favorites is Array:
		for cosmetic_id in favorites:
			var key := str(cosmetic_id).strip_edges()
			if _valid_content_id(key) and not (key in result.favorites):
				result.favorites.append(key)
	var selected: Variant = value.get("selectedCosmetic", "")
	result.selectedCosmetic = str(selected).strip_edges() if _valid_content_id(str(selected).strip_edges()) else ""
	if not (result.selectedCosmetic in result.favorites):
		result.selectedCosmetic = ""
	return result


func _normalize_bookmark(value: Dictionary) -> Dictionary:
	var result := {"contentRevision": 1, "reading": {}, "listening": {}, "followReading": false}
	result.contentRevision = maxi(1, int(value.get("contentRevision", 1)))
	var follow: Variant = value.get("followReading", false)
	result.followReading = follow is bool and bool(follow)
	for key in ["reading", "listening"]:
		var anchor: Variant = value.get(key, {})
		if not anchor is Dictionary:
			continue
		result[key] = {
			"paragraphId": str(anchor.get("paragraphId", "")).left(96),
			"characterIndex": maxi(0, int(anchor.get("characterIndex", 0))),
			"lineOffset": clampf(float(anchor.get("lineOffset", 0.0)), 0.0, 1.0),
		}
	return result


func _empty_game_progress() -> Dictionary:
	return {"bestScore": 0, "modeBest": {}, "completed": {}, "favorites": [], "selectedCosmetic": ""}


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
	return "已完成的关卡会保存在这台设备；当前残局退出后结束"


func storage_paths() -> Dictionary:
	return {"save": _save_path, "backup": _backup_path}


func external_backup_location() -> String:
	return "系统下载目录"


func external_backup_info() -> Dictionary:
	var payload := _read_external_backup_payload()
	if payload.is_empty():
		return {}
	var save: Variant = payload.get("data", null)
	if not save is Dictionary or not _valid_envelope(save) or not _sections_are_typed(save):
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
	if not save is Dictionary or not _valid_envelope(save) or not _sections_are_typed(save):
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
	if not _valid_content_id(_game_id):
		return _empty_game_progress()
	var stored: Variant = data.get("gameProgress", {}).get(_game_id, {})
	return _normalize_game_progress(stored)


func all_progress() -> Dictionary:
	var result := {}
	for game_id in data.get("gameProgress", {}):
		result[str(game_id)] = progress(str(game_id))
	return result


func _game_progress(game_id: String) -> Dictionary:
	if not data.has("gameProgress") or not data.gameProgress is Dictionary:
		data.gameProgress = {}
	if not data.gameProgress.has(game_id):
		data.gameProgress[game_id] = _empty_game_progress()
	return data.gameProgress[game_id]


func _persist_progress() -> bool:
	var saved := flush()
	changed.emit()
	return saved


func best_score(game_id: String, mode_id: String = "") -> int:
	var stored := progress(game_id)
	if mode_id.is_empty():
		return int(stored.get("bestScore", 0))
	return maxi(0, int(stored.get("modeBest", {}).get(mode_id, 0)))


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
	if _valid_content_id(game_id) and outcome in ["played", "win", "loss", "draw"] and score >= 0:
		var persistent := _game_progress(game_id)
		var before := persistent.duplicate(true)
		var mode_id := str(contexts.get(game_id, {}).get("modeId", "classic"))
		var mode_best: Dictionary = persistent.get("modeBest", {})
		mode_best[mode_id] = maxi(int(mode_best.get(mode_id, 0)), score)
		persistent.modeBest = mode_best
		if mode_id in ["arcade", "endless", "challenge"]:
			persistent.bestScore = maxi(int(persistent.get("bestScore", 0)), score)
		if not flush():
			data.gameProgress[game_id] = before
			return false
		if not session_id.is_empty():
			_session_record_ids[session_id] = true
		changed.emit()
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
	mode_id: String = "classic",
	score: int = 0
) -> bool:
	var progress_data := learning(player_id, game_id, mode_id)
	progress_data.stars[str(level_id)] = maxi(
		int(progress_data.stars.get(str(level_id), 0)),
		clampi(stars, 0, 3)
	)
	if not _valid_content_id(game_id) or level_id <= 0 or level_id > 999:
		return false
	var persistent := _game_progress(game_id)
	var mode_key := mode_id.left(48)
	var completed: Dictionary = persistent.completed.get(mode_key, {})
	var previous: Dictionary = completed.get(str(level_id), {"rating": 0, "bestScore": 0})
	previous.rating = maxi(int(previous.get("rating", 0)), clampi(stars, 0, 3))
	previous.bestScore = maxi(int(previous.get("bestScore", 0)), maxi(0, score))
	completed[str(level_id)] = previous
	persistent.completed[mode_key] = completed
	return _persist_progress()


func completed_level(game_id: String, level_id: int, mode_id: String = "classic") -> bool:
	var completed: Variant = progress(game_id).completed.get(mode_id, {})
	return completed is Dictionary and completed.has(str(level_id))


func level_available(game_id: String, level_id: int, mode_id: String = "classic") -> bool:
	if level_id <= 1:
		return level_id == 1
	return completed_level(game_id, level_id - 1, mode_id)


func level_rating(game_id: String, level_id: int, mode_id: String = "classic") -> int:
	var completed: Variant = progress(game_id).completed.get(mode_id, {})
	if not completed is Dictionary:
		return 0
	return int(completed.get(str(level_id), {}).get("rating", 0))


func set_favorite(game_id: String, cosmetic_id: String, favorite: bool) -> bool:
	if not _valid_content_id(game_id) or not _valid_content_id(cosmetic_id):
		return false
	var persistent := _game_progress(game_id)
	if favorite and not (cosmetic_id in persistent.favorites):
		persistent.favorites.append(cosmetic_id)
	elif not favorite:
		persistent.favorites.erase(cosmetic_id)
		if str(persistent.get("selectedCosmetic", "")) == cosmetic_id:
			persistent.selectedCosmetic = ""
	else:
		return true
	_persist_progress()
	return true


func set_cosmetic(game_id: String, cosmetic_id: String) -> bool:
	if not _valid_content_id(game_id):
		return false
	if not cosmetic_id.is_empty() and not _valid_content_id(cosmetic_id):
		return false
	var persistent := _game_progress(game_id)
	if not cosmetic_id.is_empty() and not (cosmetic_id in persistent.favorites):
		return false
	persistent.selectedCosmetic = cosmetic_id
	_persist_progress()
	return true


func reading_state() -> Dictionary:
	return {"favorites": story_favorites(), "bookmarks": _normalized_reading().bookmarks.duplicate(true)}


func _normalized_reading() -> Dictionary:
	var result := {"favorites": [], "bookmarks": {}}
	var reading: Variant = data.get("reading", {})
	if not reading is Dictionary:
		return result
	var favorites: Variant = reading.get("favorites", [])
	if favorites is Array:
		for story_id in favorites:
			var key := str(story_id)
			if _valid_content_id(key) and not (key in result.favorites):
				result.favorites.append(key)
	var bookmarks: Variant = reading.get("bookmarks", {})
	if bookmarks is Dictionary:
		for story_id in bookmarks:
			if _valid_content_id(str(story_id)) and bookmarks[story_id] is Dictionary:
				result.bookmarks[str(story_id)] = _normalize_bookmark(bookmarks[story_id])
	return result


func story_favorites() -> Array:
	return _normalized_reading().favorites


func set_story_favorite(story_id: String, favorite: bool) -> bool:
	if not _valid_content_id(story_id):
		return false
	var favorites: Array = story_favorites()
	var had := story_id in favorites
	if favorite and not had:
		favorites.append(story_id)
	elif not favorite:
		favorites.erase(story_id)
	elif favorite:
		return true
	data.reading = _normalized_reading()
	data.reading.favorites = favorites
	_persist_progress()
	return true


func story_bookmark(story_id: String) -> Dictionary:
	var bookmarks: Dictionary = _normalized_reading().bookmarks
	return bookmarks.get(story_id, {}).duplicate(true) if _valid_content_id(story_id) else {}


func set_story_bookmark(story_id: String, bookmark: Dictionary) -> bool:
	if not _valid_content_id(story_id):
		return false
	data.reading = _normalized_reading()
	data.reading.bookmarks[story_id] = _normalize_bookmark(bookmark)
	_persist_progress()
	return true


func clear_story_bookmark(story_id: String) -> void:
	if not _valid_content_id(story_id):
		return
	data.reading = _normalized_reading()
	data.reading.bookmarks.erase(story_id)
	_persist_progress()


func clear_progress() -> void:
	data.gameProgress = {}
	data.reading = {"favorites": [], "bookmarks": {}}
	_persist_progress()


func level_unlocked(
	_player_id: String,
	_game_id: String,
	level_id: int,
	_mode_id: String = "classic"
) -> bool:
	return level_id > 0
