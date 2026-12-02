class_name LinkRules
extends GameSession

const VERSION := 2
const SIZE := 8
const MAX_PATH_TURNS := 2
const FALLBACK_ICONS := [
	{"id":"leaf","label":"叶","color":"#6b9e69"},
	{"id":"star","label":"星","color":"#e0ad43"},
	{"id":"drop","label":"滴","color":"#669dc5"},
	{"id":"flower","label":"花","color":"#d47792"},
	{"id":"moon","label":"月","color":"#8171ad"},
	{"id":"sun","label":"日","color":"#e19a4b"},
]

var config: Dictionary = {}
var icons: Array = []


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var content_value: Variant = context.get("content", {})
	var content: Dictionary = content_value if content_value is Dictionary else {}
	config = _config_for(content, str(context.get("difficulty", "normal")))
	icons = _icons_from(content, int(config.get("iconCount", 8)))
	var board := _generate_board(int(config.get("iconTypes", 8)))
	state.merge({
		"linkVersion": VERSION,
		"gameId": "link",
		"modeId": "arcade",
		"phase": "ready",
		"board": board,
		"selected": -1,
		"lastPath": [],
		"hintPair": [],
		"score": 0,
		"bestScore": int(context.get("bestScore", 0)),
		"elapsed": 0.0,
		"remaining": float(config.get("runSeconds", 75.0)),
		"pairs": 0,
		"rounds": 0,
		"combo": 0,
		"maxCombo": 0,
		"specialPairs": 0,
		"wave": 1,
		"wavePairs": 0,
		"waveTarget": 10,
		"hints": 0,
		"shuffles": 0,
		"events": [],
		"icons": icons,
		"config": config,
		"difficulty": str(context.get("difficulty", "normal")),
		"reported": false,
		"winner": -1,
		"reason": "",
	}, true)
	_sync_rng_state()
	return state


func handle_input(action: Dictionary) -> Dictionary:
	match str(action.get("type", "")):
		"start":
			return start_run()
		"tap":
			return tap_cell(int(action.get("index", -1)))
		"hint":
			return hint()
		"shuffle":
			return shuffle_board()
		"finish":
			return _finish("手动结束")
	return {"ok": false, "changed": false, "message": "这个操作现在不能用"}


func start_run() -> Dictionary:
	if str(state.get("phase", "")) != "ready":
		return {"ok": false, "changed": false, "message": "这一局已经开始啦"}
	state.phase = "playing"
	state.elapsed = 0.0
	state.remaining = float(config.get("runSeconds", 75.0))
	state.selected = -1
	state.lastPath = []
	state.hintPair = []
	state.events = []
	_sync_rng_state()
	return {"ok": true, "changed": true, "started": true}


func tap_cell(index: int) -> Dictionary:
	if str(state.get("phase", "")) == "ready":
		start_run()
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一局已经结束啦"}
	var board: Array = state.get("board", [])
	if index < 0 or index >= board.size() or int(board[index]) <= 0:
		return {"ok": false, "changed": false, "message": "这里没有图案"}
	var selected := int(state.get("selected", -1))
	if selected < 0:
		state.selected = index
		state.hintPair = []
		state.events.append({"type": "select", "index": index})
		return {"ok": true, "changed": true, "selected": index}
	if selected == index:
		state.selected = -1
		state.events.append({"type": "deselect", "index": index})
		return {"ok": true, "changed": true, "selected": -1}
	if int(board[selected]) != int(board[index]):
		state.selected = index
		state.hintPair = []
		state.events.append({"type": "mismatch", "first": selected, "second": index})
		return {"ok": true, "changed": true, "selected": index, "message": "两个图案要相同哦"}
	var path := _connect_path(board, selected, index)
	if path.is_empty():
		state.selected = index
		state.hintPair = []
		state.events.append({"type": "invalid_path", "first": selected, "second": index})
		return {"ok": true, "changed": true, "selected": index, "message": "这条路超过两个拐角啦"}
	board[selected] = 0
	board[index] = 0
	state.board = board
	state.selected = -1
	state.lastPath = _path_dicts(path)
	state.hintPair = []
	state.pairs = int(state.get("pairs", 0)) + 1
	state.combo = int(state.get("combo", 0)) + 1
	state.maxCombo = maxi(int(state.get("maxCombo", 0)), int(state.combo))
	var points := int(config.get("pairScore", 10))
	var path_turns := maxi(0, path.size() - 2)
	points += path_turns * int(config.get("turnBonus", 4))
	if path_turns == 2:
		points += int(config.get("specialPairBonus", 15))
		state.specialPairs = int(state.get("specialPairs", 0)) + 1
	points = int(round(float(points) * (1.0 + minf(1.0, float(int(state.combo) - 1) * 0.08))))
	state.score = int(state.get("score", 0)) + points
	state.wavePairs = int(state.get("wavePairs", 0)) + 1
	state.events.append({
		"type": "match",
		"first": selected,
		"second": index,
		"path": _path_dicts(path),
		"points": points,
		"combo": int(state.combo),
		"special": path_turns == 2,
	})
	_sync_rng_state()
	if _remaining_tiles(board) <= 0:
		state.score = int(state.get("score", 0)) + int(config.get("roundBonus", 30))
		state.rounds = int(state.get("rounds", 0)) + 1
		state.board = _generate_board(int(config.get("iconTypes", 8)))
		state.lastPath = []
		state.events.append({"type": "new_round"})
	if int(state.get("wavePairs", 0)) >= int(state.get("waveTarget", 10)):
		var bonus := int(config.get("waveBonus", 80)) + int(state.get("wave", 1)) * 20
		state.score = int(state.get("score", 0)) + bonus
		state.wave = int(state.get("wave", 1)) + 1
		state.wavePairs = 0
		state.waveTarget = int(state.get("waveTarget", 10)) + int(config.get("waveTargetGrowth", 3))
		state.remaining = minf(float(config.get("runSeconds", 75.0)), float(state.get("remaining", 0.0)) + float(config.get("waveTimeBonus", 5.0)))
		state.events.append({"type": "wave_clear", "wave": int(state.wave), "bonus": bonus})
		return {"ok": true, "changed": true, "round": int(state.rounds), "score": int(state.score)}
	if not _has_any_pair(board):
		state.board = _shuffle_remaining(board)
		state.events.append({"type": "auto_shuffle"})
	return {"ok": true, "changed": true, "score": int(state.score), "path": _path_dicts(path)}


func hint() -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "现在不用提示啦"}
	var pair := _find_pair(state.get("board", []))
	if pair.is_empty():
		return {"ok": false, "changed": false, "message": "现在没有可连的图案，点洗牌吧"}
	state.hints = int(state.get("hints", 0)) + 1
	state.score = maxi(0, int(state.get("score", 0)) - int(config.get("hintCost", 8)))
	state.hintPair = pair
	state.events.append({"type": "hint", "cells": pair})
	return {"ok": true, "changed": true, "cells": pair, "message": "这两个图案可以连起来"}


func shuffle_board() -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一局已经结束啦"}
	state.board = _shuffle_remaining(state.get("board", []))
	state.selected = -1
	state.hintPair = []
	state.shuffles = int(state.get("shuffles", 0)) + 1
	state.score = maxi(0, int(state.get("score", 0)) - int(config.get("shuffleCost", 20)))
	state.events.append({"type": "shuffle"})
	_sync_rng_state()
	return {"ok": true, "changed": true, "message": "图案重新排好了"}


func drain_events() -> Array:
	var result: Array = state.get("events", []).duplicate(true)
	state.events = []
	return result


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing":
		return false
	var step := clampf(delta, 0.0, 0.20)
	if step <= 0.0:
		return false
	state.elapsed = float(state.get("elapsed", 0.0)) + step
	state.remaining = maxf(0.0, float(state.get("remaining", 0.0)) - step)
	if float(state.remaining) <= 0.0:
		_finish("时间到，图案连连看收工啦")
	return true


func _generate_board(icon_types: int) -> Array:
	var types := clampi(icon_types, 3, icons.size())
	var pairs := (SIZE * SIZE) / 2
	var values: Array = []
	for pair_index in pairs:
		var icon := (pair_index % types) + 1
		values.append(icon)
		values.append(icon)
	values = random.shuffled(values)
	var board: Array = []
	for value in values:
		board.append(int(value))
	if not _has_any_pair(board):
		board[1] = board[0]
	return board


func _shuffle_remaining(board: Array) -> Array:
	var values: Array = []
	for value in board:
		if int(value) > 0:
			values.append(int(value))
	for attempt in 100:
		values = random.shuffled(values)
		var cursor := 0
		var next := board.duplicate()
		for index in next.size():
			if int(next[index]) > 0:
				next[index] = values[cursor]
				cursor += 1
		if _has_any_pair(next):
			return next
	var nonempty: Array = []
	for index in board.size():
		if int(board[index]) > 0:
			nonempty.append(index)
	if nonempty.size() >= 2:
		board[int(nonempty[1])] = board[int(nonempty[0])]
	return board


func _remaining_tiles(board: Array) -> int:
	var count := 0
	for value in board:
		if int(value) > 0:
			count += 1
	return count


func _find_pair(board: Array) -> Array:
	for first in board.size():
		if int(board[first]) <= 0:
			continue
		for second in range(first + 1, board.size()):
			if int(board[second]) != int(board[first]):
				continue
			if not _connect_path(board, first, second).is_empty():
				return [first, second]
	return []


func _has_any_pair(board: Array) -> bool:
	return not _find_pair(board).is_empty()


func _connect_path(board: Array, first: int, second: int) -> Array:
	var a := Vector2i(first % SIZE, int(first / SIZE))
	var b := Vector2i(second % SIZE, int(second / SIZE))
	var direct := _straight_path(a, b, board)
	if not direct.is_empty():
		return direct
	var corners := [Vector2i(a.x, b.y), Vector2i(b.x, a.y)]
	for corner in corners:
		if not _inside(corner) or not _is_empty(corner, board):
			continue
		var one := _straight_path(a, corner, board)
		var two := _straight_path(corner, b, board)
		if not one.is_empty() and not two.is_empty():
			return [a, corner, b]
	for c in board.size():
		var corner := Vector2i(c % SIZE, int(c / SIZE))
		if corner == a or corner == b or not _is_empty(corner, board):
			continue
		if corner.x != a.x and corner.y != a.y:
			continue
		var first_part := _straight_path(a, corner, board)
		if first_part.is_empty():
			continue
		var one_corner := _one_corner_path(corner, b, board)
		if not one_corner.is_empty():
			var result: Array = [a]
			result.append_array(one_corner)
			return result
	return []


func _one_corner_path(a: Vector2i, b: Vector2i, board: Array) -> Array:
	var direct := _straight_path(a, b, board)
	if not direct.is_empty():
		return direct
	var corners := [Vector2i(a.x, b.y), Vector2i(b.x, a.y)]
	for corner in corners:
		if not _inside(corner) or not _is_empty(corner, board):
			continue
		if not _straight_path(a, corner, board).is_empty() and not _straight_path(corner, b, board).is_empty():
			return [a, corner, b]
	return []


func _straight_path(a: Vector2i, b: Vector2i, board: Array) -> Array:
	if a == b:
		return []
	if a.x != b.x and a.y != b.y:
		return []
	var step := Vector2i(0, 1) if a.x == b.x else Vector2i(1, 0)
	var cursor := a
	var points: Array = [a]
	while cursor != b:
		cursor += step
		if not _inside(cursor):
			return []
		points.append(cursor)
		if cursor != b and not _is_empty(cursor, board):
			return []
	return points


func _inside(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < SIZE and cell.y < SIZE


func _is_empty(cell: Vector2i, board: Array) -> bool:
	return _inside(cell) and int(board[cell.y * SIZE + cell.x]) <= 0


func _path_dicts(path: Array) -> Array:
	var result: Array = []
	for point_value in path:
		var point: Vector2i = point_value
		result.append({"x": point.x, "y": point.y})
	return result


func _finish(reason: String) -> Dictionary:
	if str(state.get("phase", "")) == "finished":
		return {"ok": false, "changed": false, "message": "这一局已经结束啦"}
	state.phase = "finished"
	state.reason = reason
	state.outcome = "played"
	state.reported = false
	state.remaining = maxf(0.0, float(state.get("remaining", 0.0)))
	state.events.append({"type": "finished", "reason": reason})
	_sync_rng_state()
	return {"ok": true, "changed": true, "finished": true, "score": int(state.score)}


func result() -> Dictionary:
	if str(state.get("phase", "")) != "finished":
		return {}
	return {
		"score": int(state.get("score", 0)),
		"pairs": int(state.get("pairs", 0)),
		"rounds": int(state.get("rounds", 0)),
		"wave": int(state.get("wave", 1)),
		"maxCombo": int(state.get("maxCombo", 0)),
		"specialPairs": int(state.get("specialPairs", 0)),
		"hints": int(state.get("hints", 0)),
		"shuffles": int(state.get("shuffles", 0)),
		"elapsed": float(state.get("elapsed", 0.0)),
		"reason": str(state.get("reason", "")),
	}


func snapshot() -> Dictionary:
	_sync_rng_state()
	state.icons = icons.duplicate(true)
	state.config = config.duplicate(true)
	return super.snapshot()


func restore(value: Dictionary) -> bool:
	if not super.restore(value):
		return false
	if not (value.get("board") is Array) or (value.board as Array).size() != SIZE * SIZE:
		return _reject()
	if not (value.get("icons") is Array) or not (value.get("config") is Dictionary):
		return _reject()
	icons = (value.icons as Array).duplicate(true)
	config = (value.config as Dictionary).duplicate(true)
	var types := clampi(int(config.get("iconTypes", 8)), 3, icons.size())
	for raw in value.board:
		if int(raw) < 0 or int(raw) > types:
			return _reject()
	if str(value.get("phase", "")) not in ["ready", "playing", "finished"]:
		return _reject()
	state.selected = -1
	state.lastPath = []
	state.hintPair = []
	state.gameId = "link"
	state.modeId = "arcade"
	return true


func _reject() -> bool:
	state = {}
	return false


func _sync_rng_state() -> void:
	if state.is_empty():
		return
	state.rngState = str(random.generator.state)


func _config_for(content: Dictionary, difficulty: String) -> Dictionary:
	var source_value: Variant = content.get("config", {})
	var source: Dictionary = source_value if source_value is Dictionary else {}
	return {
		"runSeconds": clampf(float(_value(source, "runSeconds", 75.0, difficulty)), 20.0, 180.0),
		"iconTypes": clampi(int(_value(source, "iconTypes", 8, difficulty)), 4, 12),
		"pairScore": maxi(1, int(_value(source, "pairScore", 10, difficulty))),
		"roundBonus": maxi(0, int(_value(source, "roundBonus", 30, difficulty))),
		"hintCost": maxi(0, int(_value(source, "hintCost", 8, difficulty))),
		"shuffleCost": maxi(0, int(_value(source, "shuffleCost", 20, difficulty))),
		"turnBonus": maxi(0, int(_value(source, "turnBonus", 4, difficulty))),
		"specialPairBonus": maxi(0, int(_value(source, "specialPairBonus", 15, difficulty))),
		"waveBonus": maxi(0, int(_value(source, "waveBonus", 80, difficulty))),
		"waveTarget": maxi(3, int(_value(source, "waveTarget", 10, difficulty))),
		"waveTargetGrowth": maxi(1, int(_value(source, "waveTargetGrowth", 3, difficulty))),
		"waveTimeBonus": clampf(float(_value(source, "waveTimeBonus", 5.0, difficulty)), 0.0, 20.0),
	}


func _value(source: Dictionary, key: String, fallback: Variant, difficulty: String) -> Variant:
	var value: Variant = source.get(key, fallback)
	if value is Dictionary:
		return value.get(difficulty, value.get("normal", fallback))
	return value


func _icons_from(content: Dictionary, count: int) -> Array:
	var source: Variant = content.get("icons", FALLBACK_ICONS)
	var result: Array = []
	if source is Array:
		for icon in source:
			if icon is Dictionary:
				result.append(icon.duplicate(true))
	if result.is_empty():
		result = FALLBACK_ICONS.duplicate(true)
	return result.slice(0, clampi(count, 3, result.size()))
