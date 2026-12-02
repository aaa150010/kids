class_name OneDoorRules
extends GameSession

# 4399《只有一道门》https://www.4399.com/flash/252002.htm 仅用于研究
# “唯一出口、可观察陷阱、到达即过关”的行为结构。
# 本项目使用原创房间、明示计时陷阱、检查点与儿童安全规则，不复制关卡或画面。
const VERSION := 1
const DIRS := {
	"up": Vector2i(0, -1),
	"down": Vector2i(0, 1),
	"left": Vector2i(-1, 0),
	"right": Vector2i(1, 0),
}

var levels: Array = []
var config: Dictionary = {}


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var content_value: Variant = context.get("content", {})
	var content: Dictionary = content_value if content_value is Dictionary else {}
	var content_version := int(content.get("version", 0))
	levels = content.get("levels", []).duplicate(true) if content.get("levels") is Array else []
	config = content.get("config", {}).duplicate(true) if content.get("config") is Dictionary else {}
	var players_value: Variant = state.get("players", [])
	var player_count := 1
	if players_value is Array:
		player_count = clampi(players_value.size(), 1, 2)
	if content_version < 1 or levels.is_empty():
		state = {
			"oneDoorVersion": VERSION,
			"gameId": "one_door",
			"modeId": str(context.get("modeId", "classic")),
			"players": context.get("players", []),
			"phase": "finished",
			"reason": "机关房门还没有准备好",
			"loadError": "机关房门还没有准备好",
			"events": [],
		}
		return state
	state.merge({
		"oneDoorVersion": VERSION,
		"gameId": "one_door",
		"modeId": str(context.get("modeId", "classic")),
		"phase": "playing",
		"difficulty": str(context.get("difficulty", "normal")),
		"playerCount": player_count,
		"levelIndex": 0,
		"roomsCleared": 0,
		"drops": 0,
		"totalDrops": 0,
		"elapsed": 0.0,
		"hazardActive": true,
		"winner": -1,
		"reason": "",
		"reported": false,
		"events": [],
		"levels": levels,
		"config": config,
	}, true)
	_start_level(0)
	return state


func handle_input(action: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false}
	if str(action.get("type", "")) != "move":
		return {"ok": false, "changed": false}
	var direction := str(action.get("direction", ""))
	if not DIRS.has(direction):
		return {"ok": false, "changed": false, "message": "请选择上、下、左、右"}
	var active_count := int(state.get("playerCount", 1))
	var player_index := clampi(int(action.get("player", 0)), 0, maxi(0, active_count - 1))
	var actors: Array = _actors()
	if player_index >= actors.size():
		return {"ok": false, "changed": false}
	var actor: Dictionary = actors[player_index]
	var current := Vector2i(int(actor.get("x", 1)), int(actor.get("y", 1)))
	var delta: Vector2i = DIRS[direction]
	var target := current + delta
	if _is_wall(target):
		_add_event({"type": "bump", "player": player_index, "x": target.x, "y": target.y})
		return {"ok": true, "changed": false, "blocked": true}
	actor.x = target.x
	actor.y = target.y
	actors[player_index] = actor
	state.actors = actors
	if _is_hazard(target) and bool(state.get("hazardActive", true)):
		_drop_to_checkpoint(player_index)
		return {"ok": true, "changed": true, "hit": true}
	if _tile(target.x, target.y) == "C":
		actor.checkpoint = {"x": target.x, "y": target.y}
		actors[player_index] = actor
		state.actors = actors
		_add_event({"type": "checkpoint", "player": player_index, "x": target.x, "y": target.y})
	_check_goal()
	return {"ok": true, "changed": true, "hit": false}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing" or delta <= 0.0:
		return false
	var period := maxf(0.4, float(state.get("hazardPeriod", config.get("hazardPeriod", 2.0))))
	var on_seconds := clampf(float(state.get("hazardOn", config.get("hazardOnSeconds", 1.1))), 0.2, period - 0.15)
	var old_active := bool(state.get("hazardActive", true))
	var elapsed := float(state.get("elapsed", 0.0)) + delta
	state.elapsed = elapsed
	state.hazardActive = fmod(elapsed, period) < on_seconds
	var phase_changed := old_active != bool(state.hazardActive)
	if phase_changed:
		_add_event({"type": "hazard_phase", "active": bool(state.hazardActive), "x": 0.5, "y": 0.16})
	return phase_changed


func _start_level(index: int) -> void:
	var safe_index := clampi(index, 0, levels.size() - 1)
	var level: Dictionary = levels[safe_index].duplicate(true)
	var rows: Array = level.get("layout", [])
	if rows.is_empty():
		_finish("机关房内容不完整")
		return
	rows = _apply_level_checkpoints(rows, level)
	state.levelIndex = safe_index
	state.level = level
	state.rows = rows
	state.drops = 0
	state.hazardPeriod = maxf(0.9, float(level.get("hazardPeriod", config.get("hazardPeriod", 2.0))))
	state.hazardOn = clampf(float(level.get("hazardOn", config.get("hazardOnSeconds", 1.1))), 0.25, float(state.hazardPeriod) - 0.12)
	state.hazardActive = true
	var actors: Array = []
	for raw in _find_all_chars(["A", "B"]):
		actors.append({
			"x": int(raw.x),
			"y": int(raw.y),
			"checkpoint": {"x": int(raw.x), "y": int(raw.y)},
		})
	while actors.size() < int(state.get("playerCount", 1)):
		if actors.is_empty():
			actors.append({"x":1,"y":1,"checkpoint":{"x":1,"y":1}})
		else:
			var last_actor: Dictionary = actors[actors.size() - 1]
			actors.append(last_actor.duplicate(true))
	state.actors = actors.slice(0, int(state.get("playerCount", 1)))
	_add_event({"type": "room_start", "room": safe_index + 1})


func _apply_level_checkpoints(rows: Array, level: Dictionary) -> Array:
	var copy := rows.duplicate()
	var checkpoints: Variant = level.get("checkpoints", [])
	if not checkpoints is Array:
		return copy
	for raw in checkpoints:
		var parts := str(raw).split(",", false)
		if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
			continue
		var x := int(parts[0])
		var y := int(parts[1])
		if y < 0 or y >= copy.size():
			continue
		var row := str(copy[y])
		if x < 0 or x >= row.length():
			continue
		var tile := row.substr(x, 1)
		if tile not in [".", "^", " "]:
			continue
		copy[y] = row.substr(0, x) + "C" + row.substr(x + 1)
	return copy


func _drop_to_checkpoint(index: int) -> void:
	var actors: Array = _actors()
	if index < 0 or index >= actors.size():
		return
	var actor: Dictionary = actors[index]
	var checkpoint: Dictionary = actor.get("checkpoint", {})
	actor.x = int(checkpoint.get("x", 1))
	actor.y = int(checkpoint.get("y", 1))
	actors[index] = actor
	state.actors = actors
	state.drops = int(state.get("drops", 0)) + 1
	state.totalDrops = int(state.get("totalDrops", 0)) + 1
	_add_event({"type": "drop", "player": index, "x": actor.x, "y": actor.y})
	if int(state.drops) >= 5:
		_start_level(int(state.get("levelIndex", 0)))
		_add_event({"type": "room_retry", "room": int(state.get("levelIndex", 0)) + 1})


func _check_goal() -> void:
	var door := _tile_position("D")
	if door.x < 0:
		return
	for actor in _actors():
		if Vector2i(int(actor.get("x", -1)), int(actor.get("y", -1))) != door:
			return
	state.roomsCleared = int(state.get("roomsCleared", 0)) + 1
	_add_event({"type": "door", "room": int(state.get("levelIndex", 0)) + 1, "x": door.x, "y": door.y})
	var next := int(state.get("levelIndex", 0)) + 1
	if next >= levels.size():
		_finish("大家穿过最后一道门")
	else:
		_start_level(next)


func _finish(reason: String) -> void:
	state.phase = "finished"
	state.winner = 0
	state.reason = reason


func _actors() -> Array:
	var value: Variant = state.get("actors", [])
	return value if value is Array else []


func _rows() -> Array:
	var value: Variant = state.get("rows", [])
	return value if value is Array else []


func _tile(x: int, y: int) -> String:
	var rows := _rows()
	if y < 0 or y >= rows.size():
		return "#"
	var row := str(rows[y])
	if x < 0 or x >= row.length():
		return "#"
	return row.substr(x, 1)


func _is_wall(position: Vector2i) -> bool:
	return _tile(position.x, position.y) == "#"


func _is_hazard(position: Vector2i) -> bool:
	return _tile(position.x, position.y) == "^"


func _tile_position(character: String) -> Vector2i:
	for y in _rows().size():
		var row := str(_rows()[y])
		var x := row.find(character)
		if x >= 0:
			return Vector2i(x, y)
	return Vector2i(-1, -1)


func _find_all_chars(characters: Array) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for y in _rows().size():
		var row := str(_rows()[y])
		for x in row.length():
			if row.substr(x, 1) in characters:
				result.append(Vector2i(x, y))
	return result


func _add_event(event: Dictionary) -> void:
	var values: Array = state.get("events", [])
	values.append(event.duplicate(true))
	if values.size() > 32:
		values = values.slice(values.size() - 32)
	state.events = values


func drain_events() -> Array:
	var values: Array = state.get("events", [])
	state.events = []
	return values


func result() -> Dictionary:
	return {
		"winner": int(state.get("winner", -1)),
		"reason": str(state.get("reason", "")),
		"roomsCleared": int(state.get("roomsCleared", 0)),
		"drops": int(state.get("totalDrops", 0)),
		"elapsed": float(state.get("elapsed", 0.0)),
	}


func restore(value: Dictionary) -> bool:
	if not super.restore(value):
		return false
	if str(value.get("gameId", "")) != "one_door":
		return false
	if not value.get("rows") is Array or not value.get("actors") is Array or not value.get("level") is Dictionary:
		return false
	if str(value.get("phase", "")) not in ["playing", "finished"] or value.actors.is_empty():
		return false
	levels = value.get("levels", []) if value.get("levels") is Array else levels
	config = value.get("config", {}) if value.get("config") is Dictionary else config
	return not levels.is_empty()
