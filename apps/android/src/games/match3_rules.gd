class_name Match3Rules
extends GameSession

const VERSION := 2
const SIZE := 8
const MAX_EVENTS := 24
const MAX_CASCADES := 24
const KIND_ROW := 1
const KIND_COLUMN := 2
const KIND_COLOR := 3
const KIND_WRAPPED := 4
const FALLBACK_PALETTE := ["#e46a7e", "#f0b84f", "#78b96b", "#6aa7d8", "#a67ad1", "#e78a55"]

var config: Dictionary = {}
var palette: Array = []
var levels: Array = []


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var content_value: Variant = context.get("content", {})
	var content: Dictionary = content_value if content_value is Dictionary else {}
	config = _config_for(content, str(context.get("difficulty", "normal")))
	palette = _palette_from(content, int(config.get("colors", 5)))
	var mode := str(context.get("modeId", "arcade"))
	var level_values: Variant = content.get("levels", [])
	levels = level_values.duplicate(true) if level_values is Array else []
	var level_id := clampi(int(context.get("levelId", 1)), 1, maxi(1, levels.size()))
	var level_colors := int(config.get("colors", 5))
	if level_id <= levels.size() and level_id > 0 and levels[level_id - 1] is Dictionary:
		level_colors = int(levels[level_id - 1].get("colors", config.get("colors", 5)))
	var board := _generate_board(int(config.get("colors", 5)))
	var level := _level(level_id)
	var obstacles := _obstacles(level)
	if not level.is_empty():
		board = _generate_board(int(level.get("colors", config.get("colors", 5))), obstacles.crates)
	var goals: Dictionary = level.get("goal", {}) if level.get("goal", {}) is Dictionary else {}
	if _goals_complete_for(goals, obstacles):
		goals = {"score": 500, "count": 12, "color": 1}
	state.merge({
		"match3Version": VERSION,
		"gameId": "match3",
		"modeId": mode,
		"levelId": level_id,
		"levelTitle": str(level.get("title", "")),
		"levelColors": level_colors,
		"goal": goals,
		"movesLeft": int(level.get("moves", 0)),
		"jelly": obstacles.jelly,
		"crates": obstacles.crates,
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
		"collected": {},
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
	if _blocked(first) or _blocked(second):
		return {"ok": false, "changed": false, "message": "先消除礼盒旁边的糖果"}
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
	if _campaign():
		state.hintCells = []
		state.events.append({"type": "shuffle_unavailable"})
		return {"ok": true, "changed": false, "message": "没有路时花园会自动重新排好"}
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
	if _campaign():
		state.elapsed = float(state.get("elapsed", 0.0)) + clampf(delta, 0.0, 0.20)
		return true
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
	if _campaign():
		state.movesLeft = maxi(0, int(state.get("movesLeft", 0)) - 1)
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
		state.matches = int(state.get("matches", 0)) + matches.size()
		var gained := _match_score(matches.size(), chain)
		if triggered > 0 or not placements.is_empty():
			gained += int(config.get("specialBonus", 80)) * triggered
			state.specials = int(state.get("specials", 0)) + placements.size()
			cascade_events.append({"type": "special", "triggered": triggered, "created": placements.size()})
		state.score = int(state.get("score", 0)) + gained
		state.waveScore = int(state.get("waveScore", 0)) + gained
		var matched_board := board.duplicate()
		var before_jelly: Array = state.get("jelly", []).duplicate()
		var before_crates: Array = state.get("crates", []).duplicate()
		_damage_obstacles(matches)
		var collected: Dictionary = state.get("collected", {})
		for matched in matches:
			var color := candy_color(int(board[matched]))
			if color > 0:
				collected[str(color)] = int(collected.get(str(color), 0)) + 1
		state.collected = collected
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
			"jelly": state.get("jelly", []).duplicate(),
			"crates": state.get("crates", []).duplicate(),
			"beforeJelly": before_jelly,
			"beforeCrates": before_crates,
		})
		activations = {}
		runs = _runs(board)
	if chain >= 2:
		state.cascades = int(state.get("cascades", 0)) + 1
		cascade_events.append({"type": "cascade", "chain": chain})
	state.board = board
	if not runs.is_empty() or not _has_possible_move(board):
		var crates: Array = state.get("crates", [])
		state.board = _reshuffle_preserved(state.get("board", []), crates)
		state.shuffles = int(state.get("shuffles", 0)) + 1
		state.hintCells = []
		state.events.append({"type": "auto_shuffle"})
	for event in cascade_events:
		state.events.append(event)
	if int(state.get("waveScore", 0)) >= int(state.get("waveTarget", 300)):
		if not _campaign():
			_clear_wave()
	if _campaign():
		if _goals_complete():
			_finish("花园目标全部完成", true)
		elif int(state.get("movesLeft", 0)) <= 0:
			_finish("步数用完了，再试一次吧")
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
			"finalJelly": state.get("jelly", []).duplicate(),
			"finalCrates": state.get("crates", []).duplicate(),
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
	colors = int(state.get("levelColors", colors))
	var falls: Array = []
	var crates: Array = state.get("crates", [])
	for column in SIZE:
		var bottom := SIZE - 1
		for row in range(SIZE - 1, -2, -1):
			if row >= 0 and int(crates[row * SIZE + column]) <= 0:
				continue
			var top := row + 1
			_compact_segment(board, column, top, bottom, falls)
			if row < 0:
				_refill_segment(board, column, top, bottom, falls, colors)
			bottom = row - 1
	return falls


func _compact_segment(board: Array, column: int, top: int, bottom: int, falls: Array) -> void:
	if top > bottom:
		return
	var write_row := bottom
	for row in range(bottom, top - 1, -1):
		var index := row * SIZE + column
		var value := int(board[index])
		if value > 0:
			var target := write_row * SIZE + column
			board[target] = value
			if target != index:
				board[index] = 0
				falls.append({"index": target, "rows": write_row - row})
			write_row -= 1


func _refill_segment(board: Array, column: int, top: int, bottom: int, falls: Array, colors: int) -> void:
	var empty: Array = []
	for row in range(top, bottom + 1):
		if int(board[row * SIZE + column]) == 0:
			empty.append(row * SIZE + column)
	for index in empty:
		board[index] = random.next_int(1, colors)
		falls.append({"index": index, "rows": bottom + 1})


func _generate_board(colors: int, blocked: Array = []) -> Array:
	var board: Array = []
	for attempt in 9:
		board = []
		var first_color := random.next_int(1, colors)
		var second_color := 1 + first_color % colors
		for index in SIZE * SIZE:
			if index < blocked.size() and int(blocked[index]) > 0:
				board.append(0)
				continue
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
			while end < SIZE and int(board[row * SIZE + end]) > 0 and candy_color(int(board[row * SIZE + end])) == color:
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
			while end < SIZE and int(board[end * SIZE + column]) > 0 and candy_color(int(board[end * SIZE + column])) == color:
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
	var intersections := {}
	for run in runs:
		for other in runs:
			if run == other or int(run.kind) == int(other.kind):
				continue
			for cell in run.cells:
				if cell in other.cells:
					intersections[cell] = true
	for cell in intersections:
		var row := int(cell / SIZE)
		var column: int = cell % SIZE
		if row * SIZE + column < board.size() and candy_kind(int(board[cell])) == 0:
			placements[cell] = KIND_WRAPPED * 10 + candy_color(int(board[cell]))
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
		return {first: {"kind": "color_all"}, second: {"kind": "color_all"}}
	if first_color and candy_kind(second_value) in [KIND_ROW, KIND_COLUMN, KIND_WRAPPED]:
		var special := candy_kind(second_value)
		var color := candy_color(second_value)
		for index in board.size():
			if candy_color(int(board[index])) == color:
				board[index] = special * 10 + color
		return {first: {"kind": "color_special", "color": color}}
	if second_color and candy_kind(first_value) in [KIND_ROW, KIND_COLUMN, KIND_WRAPPED]:
		var special := candy_kind(first_value)
		var color := candy_color(first_value)
		for index in board.size():
			if candy_color(int(board[index])) == color:
				board[index] = special * 10 + color
		return {second: {"kind": "color_special", "color": color}}
	if first_value >= 10 and second_value >= 10:
		var kind := "cross"
		if candy_kind(first_value) == KIND_WRAPPED and candy_kind(second_value) == KIND_WRAPPED:
			kind = "large_blast"
		elif candy_kind(first_value) == KIND_WRAPPED or candy_kind(second_value) == KIND_WRAPPED:
			kind = "wide_cross"
		return {first: {"kind": kind}, second: {"kind": kind}}
	if first_color:
		return {first: {"kind": "single", "color": candy_color(second_value)}}
	if second_color:
		return {second: {"kind": "single", "color": candy_color(first_value)}}
	return {}


func _reshuffle_preserved(board: Array, crates: Array) -> Array:
	var entries: Array = []
	var slots: Array = []
	for index in board.size():
		if index < crates.size() and int(crates[index]) > 0:
			continue
		entries.append(int(board[index]))
		slots.append(index)
	for attempt in 24:
		var shuffled := random.shuffled(entries)
		var result := board.duplicate()
		for slot in slots.size():
			result[slots[slot]] = shuffled[slot]
		if _runs(result).is_empty() and _has_possible_move(result):
			return result
	var result := board.duplicate()
	for slot in slots.size():
		result[slots[slot]] = entries[slot]
	return result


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
		var activation: Dictionary = activations.get(index, {}) if activations.get(index, {}) is Dictionary else {}
		var color := int(activation.get("color", candy_color(value)))
		if activation.get("kind", "") == "color_all":
			for target in board.size():
				matches[target] = true
				queue.append(target)
			continue
		for target in board.size():
			if matches.has(target):
				continue
			var same_row := int(target / SIZE) == int(index / SIZE)
			var same_column := target % SIZE == index % SIZE
			var same_color := color == 0 or candy_color(int(board[target])) == color
			var wrapped_near := kind == KIND_WRAPPED and absi(int(target / SIZE) - int(index / SIZE)) <= 1 and absi(target % SIZE - index % SIZE) <= 1
			var cross: bool = activation.get("kind", "") == "cross" and (same_row or same_column)
			var wide_cross: bool = activation.get("kind", "") == "wide_cross" and (absi(int(target / SIZE) - int(index / SIZE)) <= 1 or absi(target % SIZE - index % SIZE) <= 1)
			var large_blast: bool = activation.get("kind", "") == "large_blast" and absi(int(target / SIZE) - int(index / SIZE)) <= 2 and absi(target % SIZE - index % SIZE) <= 2
			if (kind == KIND_ROW and same_row) or (kind == KIND_COLUMN and same_column) or (kind == KIND_COLOR and same_color) or wrapped_near or cross or wide_cross or large_blast:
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
	if _campaign() and (_blocked(first) or _blocked(second)):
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


func _finish(reason: String, won: bool = false) -> Dictionary:
	if str(state.get("phase", "")) == "finished":
		return {"ok": false, "changed": false, "message": "这一局已经结束啦"}
	state.phase = "finished"
	state.reason = reason
	state.outcome = "played"
	state.won = won
	state.reported = false
	state.remaining = maxf(0.0, float(state.get("remaining", 0.0)))
	_sync_rng_state()
	return {"ok": true, "changed": true, "finished": true, "score": int(state.score)}


func _campaign() -> bool:
	return str(state.get("modeId", "arcade")) == "adventure"


func _level(number: int = 0) -> Dictionary:
	if levels.is_empty():
		return {}
	var index := clampi(int(state.get("levelId", number)) - 1 if number == 0 else number - 1, 0, levels.size() - 1)
	return levels[index]


func _obstacles(level: Dictionary) -> Dictionary:
	var jelly: Array = []
	var crates: Array = []
	jelly.resize(SIZE * SIZE)
	crates.resize(SIZE * SIZE)
	jelly.fill(0)
	crates.fill(0)
	for raw in level.get("jelly", []):
		var index := int(raw)
		if index >= 0 and index < jelly.size():
			jelly[index] = 1
	for raw in level.get("doubleJelly", []):
		var index := int(raw)
		if index >= 0 and index < jelly.size():
			jelly[index] = 2
	for raw in level.get("crates", []):
		if not raw is Dictionary:
			continue
		var index := int(raw.get("index", -1))
		if index >= 0 and index < crates.size():
			crates[index] = clampi(int(raw.get("hp", 1)), 1, 2)
	return {"jelly": jelly, "crates": crates}


func _blocked(index: int) -> bool:
	var crates: Array = state.get("crates", [])
	return index >= 0 and index < crates.size() and int(crates[index]) > 0


func _damage_obstacles(matches: Dictionary) -> void:
	var jelly: Array = state.get("jelly", [])
	var crates: Array = state.get("crates", [])
	var damaged := {}
	for raw in matches:
		var index := int(raw)
		if index >= 0 and index < jelly.size() and int(jelly[index]) > 0:
			jelly[index] = int(jelly[index]) - 1
			state.events.append({"type": "jelly_clear", "index": index})
		for other in _neighbors(index) + _neighbors_reverse(index):
			if damaged.has(other) or int(crates[other]) <= 0:
				continue
			damaged[other] = true
			crates[other] = int(crates[other]) - 1
			state.events.append({"type": "crate_hit", "index": other, "hp": int(crates[other])})
	state.jelly = jelly
	state.crates = crates


func _neighbors_reverse(index: int) -> Array:
	var result: Array = []
	var row := int(index / SIZE)
	var column := index % SIZE
	if column > 0:
		result.append(index - 1)
	if row > 0:
		result.append(index - SIZE)
	return result


func _goals_complete() -> bool:
	var goal: Dictionary = state.get("goal", {})
	if goal.is_empty():
		return false
	if int(state.get("score", 0)) < int(goal.get("score", 0)):
		return false
	for raw in state.get("jelly", []):
		if int(raw) > 0:
			return false
	for raw in state.get("crates", []):
		if int(raw) > 0:
			return false
	var color := int(goal.get("color", 0))
	if color > 0:
		var counts: Dictionary = state.get("collected", {})
		if int(counts.get(str(color), 0)) < int(goal.get("count", 0)):
			return false
	return true


func _goals_complete_for(goal: Dictionary, obstacles: Dictionary) -> bool:
	return goal.is_empty() or (
		int(goal.get("score", 0)) <= 0
		and int(goal.get("count", 0)) <= 0
		and not obstacles.get("jelly", []).any(func(value): return int(value) > 0)
		and not obstacles.get("crates", []).any(func(value): return int(value) > 0)
	)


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
		"won": bool(state.get("won", false)),
		"levelId": int(state.get("levelId", 1)),
	}


func snapshot() -> Dictionary:
	_sync_rng_state()
	state.config = config.duplicate(true)
	state.palette = palette.duplicate(true)
	return super.snapshot()


func restore(value: Dictionary) -> bool:
	if not super.restore(value):
		return false
	if str(value.get("gameId", "")) != "match3" or str(value.get("modeId", "")) not in ["arcade", "adventure"]:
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
		if cell < 0 or candy_kind(cell) > KIND_WRAPPED or candy_color(cell) > colors or (cell > 0 and candy_color(cell) == 0):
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
	state.modeId = str(value.get("modeId", "arcade"))
	levels = value.get("levels", []) if value.get("levels") is Array else levels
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
