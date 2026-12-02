class_name Merge2048Rules
extends GameSession

const VERSION := 2
const SIZE := 4
const DIRECTIONS := ["up", "down", "left", "right"]
const DIRECTION_VECTORS := {
	"up": Vector2i(0, -1),
	"down": Vector2i(0, 1),
	"left": Vector2i(-1, 0),
	"right": Vector2i(1, 0),
}
const MAX_UNDO := 1

var config: Dictionary = {}


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var players_value: Variant = context.get("players", [])
	if not players_value is Array or players_value.is_empty():
		return _empty("需要一位小朋友才能开始数字合并岛")
	if players_value.size() != 1:
		return _empty("数字合并岛是单人街机，只能选一位小朋友")
	config = _sanitize_config(context.get("config", {}), str(context.get("difficulty", "normal")))
	var board: Array = []
	for _index in SIZE * SIZE:
		board.append(0)
	state.merge({
		"mergeVersion": VERSION,
		"gameId": "merge2048",
		"modeId": "arcade",
		"phase": "playing",
		"board": board,
		"score": 0,
		"bestTile": 0,
		"moves": 0,
		"elapsed": 0.0,
		"undoAvailable": false,
		"undoSnapshot": {},
		"combo": 0,
		"maxCombo": 0,
		"milestones": [],
		"events": [],
		"undoCost": 0,
		"config": config,
		"winner": -1,
		"reason": "",
		"reported": false,
	}, true)
	_spawn_tile()
	_spawn_tile()
	_update_best_tile()
	return state


func _empty(message: String) -> Dictionary:
	state = {
		"mergeVersion": VERSION,
		"gameId": "merge2048",
		"modeId": "arcade",
		"phase": "result",
		"board": [],
		"score": 0,
		"bestTile": 0,
		"moves": 0,
		"elapsed": 0.0,
		"undoAvailable": false,
		"undoSnapshot": {},
		"reason": message,
		"loadError": message,
		"reported": false,
	}
	return state


func handle_input(action: Dictionary) -> Dictionary:
	match str(action.get("type", "")):
		"move":
			return move(str(action.get("dir", "")))
		"undo":
			return undo()
		"restart":
			return restart()
		"start":
			return {"ok": true, "changed": false}
	return {"ok": false, "changed": false, "message": "这个操作现在不能用"}


func move(direction: String) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一局已经结束了"}
	if not direction in DIRECTIONS:
		return {"ok": false, "changed": false, "message": "请选择一个方向"}
	var before := _snapshot_core()
	var board: Array = state.get("board", []).duplicate()
	var slide_board: Array = []
	for _index in SIZE * SIZE:
		slide_board.append(0)
	var moved := false
	var gained := 0
	var merge_events: Array = []
	var lines := _lines_for(direction)
	for line in lines:
		var values: Array = []
		for index in line:
			var value := int(board[index])
			if value != 0:
				values.append(value)
		for value_index in values.size():
			slide_board[int(line[value_index])] = int(values[value_index])
		var merged: Array = []
		var cursor := 0
		while cursor < values.size():
			var value := int(values[cursor])
			if cursor + 1 < values.size() and value == int(values[cursor + 1]):
				value *= 2
				gained += value
				merge_events.append({
					"index": int(line[merged.size()]),
					"value": value,
				})
				cursor += 2
			else:
				cursor += 1
			merged.append(value)
		for target_index in line.size():
			var target: int = line[target_index]
			var new_value := int(merged[target_index]) if target_index < merged.size() else 0
			if int(board[target]) != new_value:
				moved = true
			board[target] = new_value
	if not moved:
		return {"ok": true, "changed": false, "message": "往这边推不动，换一个方向"}
	state.undoSnapshot = before
	state.undoAvailable = true
	state.board = board
	var merged_board := board.duplicate()
	state.score = int(state.score) + gained
	state.moves = int(state.get("moves", 0)) + 1
	if gained > 0:
		state.combo = int(state.get("combo", 0)) + 1
		state.maxCombo = maxi(int(state.get("maxCombo", 0)), int(state.combo))
		state.score = int(state.score) + mini(int(config.get("comboBonus", 5)), int(state.combo) * 2)
	else:
		state.combo = 0
	var spawn_event := _spawn_tile()
	_update_best_tile()
	_add_milestone()
	if not _has_moves():
		state.phase = "result"
		state.reason = "没有空格，也没有相邻数字可以合并啦"
		state.winner = -1
	return {
		"ok": true,
		"changed": true,
		"event": "move",
		"dir": direction,
		"gained": gained,
		"score": int(state.score),
		"bestTile": int(state.bestTile),
		"finished": str(state.phase) == "result",
		"events": [{
			"type": "resolution",
			"direction": direction,
			"beforeBoard": before.get("board", []).duplicate(),
			"slideBoard": slide_board,
			"mergedBoard": merged_board,
			"finalBoard": state.get("board", []).duplicate(),
			"merges": merge_events,
			"spawn": spawn_event,
			"gained": gained,
		}],
	}


func undo() -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一局已经结束了"}
	if not bool(state.get("undoAvailable", false)) or not state.get("undoSnapshot") is Dictionary:
		return {"ok": false, "changed": false, "message": "现在没有可以撤销的一步"}
	var previous: Dictionary = state.undoSnapshot
	state.board = previous.get("board", []).duplicate()
	state.score = int(previous.get("score", 0))
	state.bestTile = int(previous.get("bestTile", 0))
	state.moves = int(previous.get("moves", 0))
	state.combo = int(previous.get("combo", 0))
	state.undoCost = int(state.get("undoCost", 0)) + int(config.get("undoCost", 20))
	state.undoAvailable = false
	state.undoSnapshot = {}
	state.phase = "playing"
	state.reason = ""
	state.winner = -1
	return {
		"ok": true,
		"changed": true,
		"event": "undone",
		"score": int(state.score),
		"moves": int(state.moves),
	}


func restart() -> Dictionary:
	return create_session({
		"gameId": "merge2048",
		"modeId": "arcade",
		"players": state.get("players", []),
		"difficulty": state.get("difficulty", "normal"),
		"config": config,
		"seed": int(Time.get_ticks_usec()),
	})


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing":
		return false
	state.elapsed = float(state.get("elapsed", 0.0)) + clampf(delta, 0.0, 0.25)
	return true


func result() -> Dictionary:
	if str(state.get("phase", "")) != "result":
		return {}
	return {
		"outcome": "played",
		"score": int(state.get("score", 0)),
		"bestTile": int(state.get("bestTile", 0)),
		"moves": int(state.get("moves", 0)),
		"maxCombo": int(state.get("maxCombo", 0)),
		"undoCost": int(state.get("undoCost", 0)),
		"elapsed": float(state.get("elapsed", 0.0)),
		"reason": str(state.get("reason", "本局结束")),
	}


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value.events = []
	value.mergeVersion = VERSION
	return value


func restore(value: Dictionary) -> bool:
	if _strict_int(value.get("mergeVersion", null)) != VERSION:
		return false
	if not super.restore(value):
		return false
	var board_value: Variant = state.get("board", null)
	if not board_value is Array or (board_value as Array).size() != SIZE * SIZE:
		return _reject()
	var board: Array = []
	for raw in board_value:
		var tile := _strict_int(raw)
		if tile < 0 or tile > 131072 or (tile != 0 and (tile & (tile - 1)) != 0):
			return _reject()
		board.append(tile)
	state.board = board
	state.phase = str(state.get("phase", "playing"))
	if state.phase not in ["playing", "result"]:
		return _reject()
	state.score = maxi(0, _strict_int(state.get("score", 0)))
	state.bestTile = maxi(0, _strict_int(state.get("bestTile", 0)))
	state.moves = maxi(0, _strict_int(state.get("moves", 0)))
	state.elapsed = maxf(0.0, float(state.get("elapsed", 0.0)))
	state.undoAvailable = bool(state.get("undoAvailable", false))
	state.undoSnapshot = state.get("undoSnapshot", {}) if state.get("undoSnapshot", {}) is Dictionary else {}
	state.config = _sanitize_config(state.get("config", {}), str(state.get("difficulty", "normal")))
	state.reported = bool(state.get("reported", false))
	state.gameId = "merge2048"
	state.modeId = "arcade"
	state.events = []
	return true


func board_cell(x: int, y: int) -> int:
	var board: Array = state.get("board", [])
	if x < 0 or y < 0 or x >= SIZE or y >= SIZE or y * SIZE + x >= board.size():
		return 0
	return int(board[y * SIZE + x])


func _spawn_tile() -> Dictionary:
	var board: Array = state.get("board", [])
	var empty: Array = []
	for index in board.size():
		if int(board[index]) == 0:
			empty.append(index)
	if empty.is_empty():
		return {}
	var index := int(empty[random.generator.randi_range(0, empty.size() - 1)])
	var four_chance := float(config.get("fourChance", 0.10))
	var value := 4 if random.generator.randf() < four_chance else 2
	board[index] = value
	state.board = board
	return {"type": "spawn", "index": index, "value": value}


func _lines_for(direction: String) -> Array:
	var lines: Array = []
	if direction in ["left", "right"]:
		for y in SIZE:
			var line: Array = []
			for x in SIZE:
				line.append(y * SIZE + x)
			if direction == "right":
				line.reverse()
			lines.append(line)
	else:
		for x in SIZE:
			var line: Array = []
			for y in SIZE:
				line.append(y * SIZE + x)
			if direction == "down":
				line.reverse()
			lines.append(line)
	return lines


func _has_moves() -> bool:
	var board: Array = state.get("board", [])
	for y in SIZE:
		for x in SIZE:
			var value := int(board[y * SIZE + x])
			if value == 0:
				return true
			if x + 1 < SIZE and value == int(board[y * SIZE + x + 1]):
				return true
			if y + 1 < SIZE and value == int(board[(y + 1) * SIZE + x]):
				return true
	return false


func _snapshot_core() -> Dictionary:
	return {
		"board": state.get("board", []).duplicate(),
		"score": int(state.get("score", 0)),
		"bestTile": int(state.get("bestTile", 0)),
		"moves": int(state.get("moves", 0)),
	}


func _update_best_tile() -> void:
	var best := int(state.get("bestTile", 0))
	for value in state.get("board", []):
		best = maxi(best, int(value))
	state.bestTile = best


func _reject() -> bool:
	state = {}
	return false


func _sanitize_config(value: Variant, difficulty: String) -> Dictionary:
	var source: Dictionary = value if value is Dictionary else {}
	var table: Dictionary = source.get(difficulty, {}) if source.get(difficulty) is Dictionary else {}
	var chance: float = {"easy": 0.06, "normal": 0.10, "challenge": 0.16}.get(difficulty, 0.10)
	return {
		"fourChance": clampf(float(table.get("fourChance", source.get("fourChance", chance))), 0.0, 0.30),
		"undoCost": clampi(int(table.get("undoCost", source.get("undoCost", 20))), 0, 200),
		"comboBonus": clampi(int(table.get("comboBonus", source.get("comboBonus", 5))), 0, 100),
		"milestoneBonus": clampi(int(table.get("milestoneBonus", source.get("milestoneBonus", 150))), 0, 1000),
	}


func _add_milestone() -> void:
	var milestones: Array = state.get("milestones", [])
	var best := int(state.get("bestTile", 0))
	for threshold in [128, 256, 512, 1024, 2048]:
		if best >= threshold and not milestones.has(threshold):
			milestones.append(threshold)
			state.score = int(state.get("score", 0)) + int(config.get("milestoneBonus", 150))
	state.milestones = milestones


static func _strict_int(value: Variant) -> int:
	if value is int:
		return int(value)
	if value is float and is_finite(float(value)) and is_equal_approx(float(value), float(int(value))):
		return int(value)
	return -2147483648
