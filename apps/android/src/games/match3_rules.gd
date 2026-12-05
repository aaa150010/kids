class_name Match3Rules
extends GameSession

const VERSION := 2
const SIZE := 8
const MAX_EVENTS := 24
const MAX_CASCADES := 24
const KIND_ROW := 1
const KIND_COLUMN := 2
const KIND_COLOR := 3
const FALLBACK_PALETTE := ["#e46a7e", "#f0b84f", "#78b96b", "#6aa7d8", "#a67ad1", "#e78a55"]

var config: Dictionary = {}
var palette: Array = []


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var content_value: Variant = context.get("content", {})
	var content: Dictionary = content_value if content_value is Dictionary else {}
	config = _config_for(content, str(context.get("difficulty", "normal")))
	palette = _palette_from(content, int(config.get("colors", 5)))
	var board := _generate_board(int(config.get("colors", 5)))
	state.merge({
		"match3Version": VERSION,
		"gameId": "match3",
		"modeId": "arcade",
		"phase": "ready",
		"board": board,
		"selected": -1,
		"hintCells": [],
		"score": 0,
		"bestScore": int(context.get("bestScore", 0)),
		"elapsed": 0.0,
		"remaining": float(config.get("runSeconds", 60.0)),
		"moves": 0,
		"matches": 0,
		"maxCombo": 0,
		"combo": 0,
		"shuffles": 0,
		"hints": 0,
		"wave": 1,
		"waveScore": 0,
		"waveTarget": int(config.get("waveTarget", 300)),
		"specials": 0,
		"cascades": 0,
		"events": [],
		"palette": palette,
		"config": config,
		"difficulty": str(context.get("difficulty", "normal")),
		"reported": false,
		"winner": -1,
		"reason": "",
	}, true)
	_sync_rng_state()
	return state


func handle_input(action: Dictionary) -> Dictionary:
	var kind := str(action.get("type", ""))
	match kind:
		"start":
			return start_run()
		"tap":
			return tap_cell(int(action.get("index", -1)))
		"swap":
			return swap_cells(int(action.get("first", -1)), int(action.get("second", -1)))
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
	state.remaining = float(config.get("runSeconds", 60.0))
	state.selected = -1
	state.events = []
	_sync_rng_state()
	return {"ok": true, "changed": true, "started": true}


func tap_cell(index: int) -> Dictionary:
	var board: Array = state.get("board", [])
	if index < 0 or index >= board.size() or int(board[index]) <= 0:
		return {"ok": false, "changed": false, "message": "请选择一颗糖果"}
	if str(state.get("phase", "")) == "ready":
		start_run()
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一局已经结束"}
	var selected := int(state.get("selected", -1))
	if selected < 0:
		state.selected = index
		return {"ok": true, "changed": true, "selected": index}
	if selected == index:
		state.selected = -1
		return {"ok": true, "changed": true, "selected": -1}
	if not _adjacent(selected, index):
		state.selected = index
		return {"ok": true, "changed": true, "selected": index, "message": "要交换相邻的两颗糖果"}
	return swap_cells(selected, index)


func swap_cells(first: int, second: int) -> Dictionary:
	var board: Array = state.get("board", [])
	if first < 0 or second < 0 or first >= board.size() or second >= board.size() or not _adjacent(first, second):
		return {"ok": false, "changed": false}
	if int(board[first]) <= 0 or int(board[second]) <= 0:
		return {"ok": false, "changed": false}
	if str(state.get("phase", "")) == "ready":
		start_run()
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false}
	return _try_swap(first, second)


func hint() -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "现在不用提示啦"}
	var board: Array = state.get("board", [])
	for index in board.size():
		for other in _neighbors(index):
			if _would_match_after_swap(board, index, other):
				state.hints = int(state.get("hints", 0)) + 1
				state.score = maxi(0, int(state.get("score", 0)) - int(config.get("hintCost", 8)))
				state.waveScore = maxi(0, int(state.get("waveScore", 0)) - int(config.get("hintCost", 8)))
				state.hintCells = [index, other]
				return {"ok": true, "changed": true, "cells": [index, other], "message": "这两颗糖果可以交换"}
	state.hintCells = []
	return {"ok": true, "changed": false, "message": "现在没有明显可交换的组合，可以用洗牌"}


func shuffle_board() -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一局已经结束啦"}
	var board: Array = state.get("board", [])
	var colors := maxi(3, int(config.get("colors", 5)))
	var values := board.duplicate()
	var shuffled_board := board
	for attempt in 20:
		values = random.shuffled(values)
		if _runs(values).is_empty() and _has_possible_move(values):
			shuffled_board = values
			break
	if shuffled_board == board:
		shuffled_board = _generate_board(colors)
	state.board = shuffled_board
	state.selected = -1
	state.hintCells = []
	state.shuffles = int(state.get("shuffles", 0)) + 1
	state.score = maxi(0, int(state.get("score", 0)) - int(config.get("shuffleCost", 20)))
	state.waveScore = maxi(0, int(state.get("waveScore", 0)) - int(config.get("shuffleCost", 20)))
	_sync_rng_state()
	return {"ok": true, "changed": true, "message": "花园重新排好了"}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing":
		return false
	var step := clampf(delta, 0.0, 0.20)
	if step <= 0.0:
		return false
	state.elapsed = float(state.get("elapsed", 0.0)) + step
	state.remaining = maxf(0.0, float(state.get("remaining", 0.0)) - step)
	if float(state.remaining) <= 0.0:
		_finish("时间到，糖果花园收工啦")
	return true


func _try_swap(first: int, second: int) -> Dictionary:
	var board: Array = state.get("board", [])
	var original := board.duplicate()
	var value := int(board[first])
	board[first] = int(board[second])
	board[second] = value
	var swapped_board := board.duplicate()
	var runs := _runs(board)
	var activations := _swap_activations(board, first, second)
	if runs.is_empty() and activations.is_empty():
		state.board = original
		state.selected = -1
		state.hintCells = []
		return {
			"ok": true,
			"changed": true,
			"swapped": false,
			"message": "这样交换没有连成三颗",
			"events": [{
				"type": "invalid_swap",
				"first": first,
				"second": second,
				"beforeBoard": original.duplicate(),
				"swappedBoard": swapped_board,
				"finalBoard": original.duplicate(),
			}],
		}
	state.board = board
	state.moves = int(state.get("moves", 0)) + 1
	state.selected = -1
	state.hintCells = []
	var chain := 0
	var cascade_events: Array = []
	var stages: Array = []
	while (not runs.is_empty() or not activations.is_empty()) and chain < MAX_CASCADES:
		chain += 1
		var matches := _matched_cells(runs)
		var placements := _new_specials(board, runs, [second, first] if chain == 1 else [])
		for index in activations:
			matches[index] = true
		var triggered := _expand_specials(board, matches, activations)
		for index in placements:
			matches.erase(index)
		state.combo = chain
		state.maxCombo = maxi(int(state.get("maxCombo", 0)), chain)
		state.matches = int(state.get("matches", 0)) + matches.size() + placements.size()
		var gained := _match_score(matches.size(), chain)
		if triggered > 0 or not placements.is_empty():
			gained += int(config.get("specialBonus", 80)) * triggered
			state.specials = int(state.get("specials", 0)) + placements.size()
			cascade_events.append({"type": "special", "triggered": triggered, "created": placements.size()})
		state.score = int(state.get("score", 0)) + gained
		state.waveScore = int(state.get("waveScore", 0)) + gained
		var matched_board := board.duplicate()
		for index in matches:
			board[index] = 0
		for index in placements:
			board[index] = placements[index]
		var cleared_board := board.duplicate()
		var falls := _collapse_and_refill(board)
		stages.append({
			"chain": chain,
			"matches": matches.keys(),
			"gained": gained,
			"matchedBoard": matched_board,
			"clearedBoard": cleared_board,
			"refilledBoard": board.duplicate(),
			"falls": falls,
		})
		activations = {}
		runs = _runs(board)
	if chain >= 2:
		state.cascades = int(state.get("cascades", 0)) + 1
		cascade_events.append({"type": "cascade", "chain": chain})
	state.board = board
	if not runs.is_empty() or not _has_possible_move(board):
		state.board = _generate_board(int(config.get("colors", 5)))
		state.shuffles = int(state.get("shuffles", 0)) + 1
		state.hintCells = []
		state.events.append({"type": "auto_shuffle"})
	for event in cascade_events:
		state.events.append(event)
	if int(state.get("waveScore", 0)) >= int(state.get("waveTarget", 300)):
		_clear_wave()
	_sync_rng_state()
	return {
		"ok": true,
		"changed": true,
		"swapped": true,
		"chain": chain,
		"score": int(state.score),
		"combo": int(state.combo),
		"events": [{
			"type": "resolution",
			"first": first,
			"second": second,
			"beforeBoard": original.duplicate(),
			"swappedBoard": swapped_board,
			"stages": stages,
			"finalBoard": state.get("board", []).duplicate(),
		}],
	}


func _match_score(count: int, chain: int) -> int:
	return count * 10 * chain + maxi(0, count - 3) * 12


func _clear_wave() -> void:
	var bonus := int(config.get("waveBonus", 100)) + int(state.get("wave", 1)) * 25
	state.score = int(state.get("score", 0)) + bonus
	state.wave = int(state.get("wave", 1)) + 1
	state.waveScore = 0
	state.waveTarget = int(state.get("waveTarget", 300)) + int(config.get("waveTargetGrowth", 90))
	state.remaining = minf(float(config.get("runSeconds", 60.0)), float(state.get("remaining", 0.0)) + float(config.get("waveTimeBonus", 6.0)))
	state.events.append({"type": "wave_clear", "wave": int(state.wave), "bonus": bonus})


func _collapse_and_refill(board: Array) -> Array:
	var colors := maxi(3, int(config.get("colors", 5)))
	var falls: Array = []
	for column in SIZE:
		var write_row := SIZE - 1
		for row in range(SIZE - 1, -1, -1):
			var index := row * SIZE + column
			var value := int(board[index])
			if value > 0:
				var target := write_row * SIZE + column
				board[target] = value
				if target != index:
					board[index] = 0
					falls.append({"index": target, "rows": write_row - row})
				write_row -= 1
		var drop_distance := write_row + 1
		while write_row >= 0:
			var target := write_row * SIZE + column
			board[target] = random.next_int(1, colors)
			falls.append({"index": target, "rows": drop_distance})
			write_row -= 1
	return falls


func _generate_board(colors: int) -> Array:
	var board: Array = []
	for attempt in 9:
		board = []
		var first_color := random.next_int(1, colors)
		var second_color := 1 + first_color % colors
		for index in SIZE * SIZE:
			if attempt == 8 and index in [0, 1, 2, SIZE + 1]:
				board.append(second_color if index == 1 else first_color)
				continue
			var candidates: Array = []
			for color in range(1, colors + 1):
				if _would_create_initial_match(board, index, color):
					continue
				candidates.append(color)
			if candidates.is_empty():
				candidates = [random.next_int(1, colors)]
			board.append(int(candidates[random.next_int(0, candidates.size() - 1)]))
		if _has_possible_move(board):
			return board
	return board


func _would_create_initial_match(board: Array, index: int, color: int) -> bool:
	var row := int(index / SIZE)
	var column := index % SIZE
	if column >= 2 and int(board[index - 1]) == color and int(board[index - 2]) == color:
		return true
	if row >= 2 and int(board[index - SIZE]) == color and int(board[index - SIZE * 2]) == color:
		return true
	return false


static func candy_color(value: int) -> int:
	return value % 10


static func candy_kind(value: int) -> int:
	return int(value / 10)


func _runs(board: Array) -> Array:
	var runs: Array = []
	for row in SIZE:
		var start := 0
		while start < SIZE:
			var color := candy_color(int(board[row * SIZE + start]))
			var end := start + 1
			while end < SIZE and candy_color(int(board[row * SIZE + end])) == color:
				end += 1
			if color > 0 and end - start >= 3:
				var cells: Array = []
				for column in range(start, end):
					cells.append(row * SIZE + column)
				runs.append({"cells": cells, "kind": KIND_ROW, "color": color})
			start = end
	for column in SIZE:
		var start := 0
		while start < SIZE:
			var color := candy_color(int(board[start * SIZE + column]))
			var end := start + 1
			while end < SIZE and candy_color(int(board[end * SIZE + column])) == color:
				end += 1
			if color > 0 and end - start >= 3:
				var cells: Array = []
				for row in range(start, end):
					cells.append(row * SIZE + column)
				runs.append({"cells": cells, "kind": KIND_COLUMN, "color": color})
			start = end
	return runs


func _matched_cells(runs: Array) -> Dictionary:
	var cells := {}
	for run in runs:
		for index in run.cells:
			cells[index] = true
	return cells


func _new_specials(board: Array, runs: Array, swapped: Array) -> Dictionary:
	var placements := {}
	for run in runs:
		var cells: Array = run.cells
		if cells.size() < 4:
			continue
		var candidates := swapped + [cells[int(cells.size() / 2)]] + cells
		for index in candidates:
			if index in cells and not placements.has(index) and candy_kind(int(board[index])) == 0:
				var kind := KIND_COLOR if cells.size() >= 5 else int(run.kind)
				placements[index] = kind * 10 + int(run.color)
				break
	return placements


func _swap_activations(board: Array, first: int, second: int) -> Dictionary:
	var first_value := int(board[first])
	var second_value := int(board[second])
	var first_color := candy_kind(first_value) == KIND_COLOR
	var second_color := candy_kind(second_value) == KIND_COLOR
	if first_color and second_color:
		return {first: 0, second: 0}
	if first_color:
		return {first: candy_color(second_value)}
	if second_color:
		return {second: candy_color(first_value)}
	return {}


func _expand_specials(board: Array, matches: Dictionary, activations: Dictionary) -> int:
	var queue := matches.keys()
	var cursor := 0
	var triggered := 0
	while cursor < queue.size():
		var index := int(queue[cursor])
		cursor += 1
		var value := int(board[index])
		var kind := candy_kind(value)
		if kind == 0:
			continue
		triggered += 1
		var color := int(activations.get(index, candy_color(value)))
		for target in board.size():
			if matches.has(target):
				continue
			var same_row := int(target / SIZE) == int(index / SIZE)
			var same_column := target % SIZE == index % SIZE
			var same_color := color == 0 or candy_color(int(board[target])) == color
			if (kind == KIND_ROW and same_row) or (kind == KIND_COLUMN and same_column) or (kind == KIND_COLOR and same_color):
				matches[target] = true
				queue.append(target)
	return triggered


func _has_possible_move(board: Array) -> bool:
	for index in board.size():
		for other in _neighbors(index):
			if _would_match_after_swap(board, index, other):
				return true
	return false


func _would_match_after_swap(board: Array, first: int, second: int) -> bool:
	if first < 0 or second < 0 or first >= board.size() or second >= board.size():
		return false
	var copy := board.duplicate()
	var value := int(copy[first])
	copy[first] = int(copy[second])
	copy[second] = value
	return not _swap_activations(copy, first, second).is_empty() or not _runs(copy).is_empty()


func _neighbors(index: int) -> Array:
	var result: Array = []
	var row := int(index / SIZE)
	var column := index % SIZE
	if column + 1 < SIZE:
		result.append(index + 1)
	if row + 1 < SIZE:
		result.append(index + SIZE)
	return result


func _adjacent(first: int, second: int) -> bool:
	return _neighbors(first).has(second) or _neighbors(second).has(first)


func _finish(reason: String) -> Dictionary:
	if str(state.get("phase", "")) == "finished":
		return {"ok": false, "changed": false, "message": "这一局已经结束啦"}
	state.phase = "finished"
	state.reason = reason
	state.outcome = "played"
	state.reported = false
	state.remaining = maxf(0.0, float(state.get("remaining", 0.0)))
	_sync_rng_state()
	return {"ok": true, "changed": true, "finished": true, "score": int(state.score)}


func result() -> Dictionary:
	if str(state.get("phase", "")) != "finished":
		return {}
	return {
		"score": int(state.get("score", 0)),
		"moves": int(state.get("moves", 0)),
		"matches": int(state.get("matches", 0)),
		"maxCombo": int(state.get("maxCombo", 0)),
		"shuffles": int(state.get("shuffles", 0)),
		"wave": int(state.get("wave", 1)),
		"specials": int(state.get("specials", 0)),
		"cascades": int(state.get("cascades", 0)),
		"elapsed": float(state.get("elapsed", 0.0)),
		"reason": str(state.get("reason", "")),
	}


func snapshot() -> Dictionary:
	_sync_rng_state()
	state.config = config.duplicate(true)
	state.palette = palette.duplicate(true)
	return super.snapshot()


func restore(value: Dictionary) -> bool:
	if not super.restore(value):
		return false
	if str(value.get("gameId", "")) != "match3" or str(value.get("modeId", "")) != "arcade":
		return _reject()
	if not (value.get("board") is Array) or (value.board as Array).size() != SIZE * SIZE:
		return _reject()
	if not (value.get("config") is Dictionary) or not (value.get("palette") is Array):
		return _reject()
	config = (value.config as Dictionary).duplicate(true)
	palette = (value.palette as Array).duplicate(true)
	var colors := maxi(3, int(config.get("colors", 5)))
	for raw in value.board:
		var cell := int(raw)
		if cell < 0 or candy_kind(cell) > KIND_COLOR or candy_color(cell) > colors or (cell > 0 and candy_color(cell) == 0):
			return _reject()
	var phase := str(value.get("phase", ""))
	if phase not in ["ready", "playing", "finished"]:
		return _reject()
	if phase == "finished":
		state.outcome = "played"
	else:
		state.outcome = ""
	state.selected = -1
	state.hintCells = []
	state.gameId = "match3"
	state.modeId = "arcade"
	return true


func drain_events() -> Array:
	var result: Array = state.get("events", []).duplicate(true)
	state.events = []
	return result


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
	var colors: Variant = _value(source, "colors", 5, difficulty)
	var seconds: Variant = _value(source, "runSeconds", 60.0, difficulty)
	var score_per: Variant = _value(source, "scorePerCandy", 10, difficulty)
	return {
		"colors": clampi(int(colors), 3, 6),
		"runSeconds": clampf(float(seconds), 20.0, 180.0),
		"scorePerCandy": maxi(1, int(score_per)),
		"hintCost": maxi(0, int(_value(source, "hintCost", 8, difficulty))),
		"shuffleCost": maxi(0, int(_value(source, "shuffleCost", 20, difficulty))),
		"specialBonus": maxi(0, int(_value(source, "specialBonus", 80, difficulty))),
		"waveBonus": maxi(0, int(_value(source, "waveBonus", 100, difficulty))),
		"waveTarget": maxi(80, int(_value(source, "waveTarget", 300, difficulty))),
		"waveTargetGrowth": maxi(10, int(_value(source, "waveTargetGrowth", 90, difficulty))),
		"waveTimeBonus": clampf(float(_value(source, "waveTimeBonus", 6.0, difficulty)), 0.0, 20.0),
	}


func _value(source: Dictionary, key: String, fallback: Variant, difficulty: String) -> Variant:
	var value: Variant = source.get(key, fallback)
	if value is Dictionary:
		return value.get(difficulty, value.get("normal", fallback))
	return value


func _palette_from(content: Dictionary, count: int) -> Array:
	var source: Variant = content.get("palette", FALLBACK_PALETTE)
	var result: Array = []
	if source is Array:
		for color in source:
			var text := str(color)
			if Color.html_is_valid(text):
				result.append(text)
	if result.is_empty():
		result = FALLBACK_PALETTE.duplicate()
	return result.slice(0, clampi(count, 3, result.size()))


func best_cell_size() -> int:
	return SIZE
