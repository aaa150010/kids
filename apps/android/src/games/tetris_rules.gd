class_name TetrisRules
extends GameSession

const VERSION := 2
const WIDTH := 10
const HEIGHT := 20
const KINDS := ["I", "O", "T", "S", "Z", "J", "L"]
const COLORS := {
	"I": "#56b7c9",
	"O": "#e2b84d",
	"T": "#9a70c4",
	"S": "#79ae59",
	"Z": "#d26e5d",
	"J": "#547fbf",
	"L": "#d28a4b",
}
const SHAPES := {
	"I": [
		[Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1)],
		[Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 2), Vector2i(2, 3)],
	],
	"O": [
		[Vector2i(1, 0), Vector2i(2, 0), Vector2i(1, 1), Vector2i(2, 1)],
	],
	"T": [
		[Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1), Vector2i(1, 0)],
		[Vector2i(1, 0), Vector2i(1, 1), Vector2i(2, 1), Vector2i(1, 2)],
		[Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1)],
		[Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, 2)],
	],
	"S": [
		[Vector2i(1, 0), Vector2i(2, 0), Vector2i(0, 1), Vector2i(1, 1)],
		[Vector2i(1, 0), Vector2i(1, 1), Vector2i(2, 1), Vector2i(2, 2)],
	],
	"Z": [
		[Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(2, 1)],
		[Vector2i(2, 0), Vector2i(1, 1), Vector2i(2, 1), Vector2i(1, 2)],
	],
	"J": [
		[Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1)],
		[Vector2i(1, 0), Vector2i(2, 0), Vector2i(1, 1), Vector2i(1, 2)],
		[Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1), Vector2i(2, 2)],
		[Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 2), Vector2i(1, 2)],
	],
	"L": [
		[Vector2i(2, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1)],
		[Vector2i(1, 0), Vector2i(1, 1), Vector2i(1, 2), Vector2i(2, 2)],
		[Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1), Vector2i(0, 2)],
		[Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(1, 2)],
	],
}
const LINE_SCORES := [0, 100, 300, 500, 800]
const MAX_ACTIVE := 1
const SRS_KICKS := {
	"JLSTZ": {
		"0>1": [Vector2i(0, 0), Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, -2), Vector2i(-1, -2)],
		"1>0": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, 2), Vector2i(1, 2)],
		"1>2": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, 2), Vector2i(1, 2)],
		"2>1": [Vector2i(0, 0), Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, -2), Vector2i(-1, -2)],
		"2>3": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, -2), Vector2i(1, -2)],
		"3>2": [Vector2i(0, 0), Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, 2), Vector2i(-1, 2)],
		"3>0": [Vector2i(0, 0), Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, 2), Vector2i(-1, 2)],
		"0>3": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, -2), Vector2i(1, -2)],
	},
	"I": {
		"0>1": [Vector2i(0, 0), Vector2i(-2, 0), Vector2i(1, 0), Vector2i(-2, -1), Vector2i(1, 2)],
		"1>0": [Vector2i(0, 0), Vector2i(2, 0), Vector2i(-1, 0), Vector2i(2, 1), Vector2i(-1, -2)],
		"1>2": [Vector2i(0, 0), Vector2i(-1, 0), Vector2i(2, 0), Vector2i(-1, -2), Vector2i(2, 1)],
		"2>1": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(-2, 0), Vector2i(1, 2), Vector2i(-2, -1)],
		"2>3": [Vector2i(0, 0), Vector2i(2, 0), Vector2i(-1, 0), Vector2i(2, 1), Vector2i(-1, -2)],
		"3>2": [Vector2i(0, 0), Vector2i(-2, 0), Vector2i(1, 0), Vector2i(-2, -1), Vector2i(1, 2)],
		"3>0": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(-2, 0), Vector2i(1, 2), Vector2i(-2, -1)],
		"0>3": [Vector2i(0, 0), Vector2i(-1, 0), Vector2i(2, 0), Vector2i(-1, -2), Vector2i(2, 1)],
	},
}

var config: Dictionary = {}
var _drop_accum := 0.0


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var players_value: Variant = context.get("players", [])
	if not players_value is Array or players_value.is_empty():
		return _empty("需要一位小朋友才能开始积木落落乐")
	if players_value.size() != 1:
		return _empty("积木落落乐是单人街机，只能选一位小朋友")
	config = _sanitize_config(context.get("config", {}), str(context.get("difficulty", "normal")))
	var board: Array = []
	for _index in WIDTH * HEIGHT:
		board.append(0)
	state.merge({
		"tetrisVersion": VERSION,
		"gameId": "tetris",
		"modeId": "arcade",
		"phase": "playing",
		"board": board,
		"active": {},
		"bag": [],
		"next": "",
		"nextQueue": [],
		"hold": "",
		"holdUsed": false,
		"score": 0,
		"lines": 0,
		"level": 1,
		"combo": 0,
		"bestCombo": 0,
		"milestones": [],
		"perfectClears": 0,
		"elapsed": 0.0,
		"dropTimer": 0.0,
		"lockTimer": 0.0,
		"lockResets": 0,
		"softDropping": false,
		"config": config,
		"winner": -1,
		"reason": "",
		"reported": false,
	}, true)
	_refill_bag()
	_ensure_next_queue()
	_spawn_piece()
	_drop_accum = 0.0
	return state


func _empty(message: String) -> Dictionary:
	state = {
		"tetrisVersion": VERSION,
		"gameId": "tetris",
		"modeId": "arcade",
		"phase": "result",
		"board": [],
		"active": {},
		"score": 0,
		"lines": 0,
		"level": 1,
		"elapsed": 0.0,
		"reason": message,
		"loadError": message,
		"reported": false,
	}
	return state


func handle_input(action: Dictionary) -> Dictionary:
	match str(action.get("type", "")):
		"move":
			return move_piece(str(action.get("dir", "")))
		"rotate":
			return rotate_piece(int(action.get("steps", 1)))
		"hold":
			return hold_piece()
		"soft_drop":
			return soft_drop()
		"hard_drop":
			return hard_drop()
		"start":
			return {"ok": true, "changed": false}
	return {"ok": false, "changed": false, "message": "这个操作现在不能用"}


func move_piece(direction: String) -> Dictionary:
	if not _playing():
		return {"ok": false, "changed": false, "message": "这一局已经结束了"}
	var active: Dictionary = state.get("active", {})
	if active.is_empty():
		return {"ok": false, "changed": false, "message": "下一块积木还在准备"}
	var delta := 0
	if direction == "left":
		delta = -1
	elif direction == "right":
		delta = 1
	else:
		return {"ok": false, "changed": false, "message": "只能向左或向右移动"}
	var kind := str(active.get("kind", ""))
	var rotation := int(active.get("rotation", 0))
	var x := int(active.get("x", 0)) + delta
	var y := int(active.get("y", 0))
	if _collides(kind, rotation, x, y):
		return {"ok": true, "changed": false, "message": "这边是墙，换一边"}
	active.x = x
	state.active = active
	_reset_lock_delay()
	return {"ok": true, "changed": true, "event": "move", "dir": direction}


func rotate_piece(steps: int = 1) -> Dictionary:
	if not _playing():
		return {"ok": false, "changed": false, "message": "这一局已经结束了"}
	var active: Dictionary = state.get("active", {})
	if active.is_empty():
		return {"ok": false, "changed": false}
	var kind := str(active.get("kind", ""))
	var rotation_count := _rotation_count(kind)
	var rotation := posmod(int(active.get("rotation", 0)) + steps, rotation_count)
	var kick_key := "%s>%s" % [int(active.get("rotation", 0)), rotation]
	var kick_family := "I" if kind == "I" else "JLSTZ"
	var kicks: Array = SRS_KICKS[kick_family].get(kick_key, [Vector2i.ZERO])
	for kick in kicks:
		var target_x := int(active.get("x", 0)) + int(kick.x)
		var target_y := int(active.get("y", 0)) - int(kick.y)
		if not _collides(kind, rotation, target_x, target_y):
			active.rotation = rotation
			active.x = target_x
			active.y = target_y
			state.active = active
			_reset_lock_delay()
			return {"ok": true, "changed": true, "event": "rotate", "rotation": rotation}
	return {"ok": true, "changed": false, "message": "这里转不开，先往旁边移一格"}


func soft_drop() -> Dictionary:
	if not _playing():
		return {"ok": false, "changed": false}
	if _try_down(false):
		state.softDropping = true
		return {"ok": true, "changed": true, "event": "soft_drop"}
	state.softDropping = false
	_lock_piece()
	return {"ok": true, "changed": true, "event": "lock"}


func hold_piece() -> Dictionary:
	if not _playing():
		return {"ok": false, "changed": false, "message": "这一局已经结束了"}
	if bool(state.get("holdUsed", false)):
		return {"ok": false, "changed": false, "message": "这一块落地后，才能再用暂存块"}
	var active: Dictionary = state.get("active", {})
	if active.is_empty():
		return {"ok": false, "changed": false, "message": "下一块积木还在准备"}
	var current := str(active.get("kind", ""))
	var held := str(state.get("hold", ""))
	state.hold = current
	state.active = {}
	if held.is_empty():
		_spawn_piece()
	else:
		_activate_kind(held)
	state.holdUsed = true
	return {"ok": true, "changed": true, "event": "hold", "kind": current}


func hard_drop() -> Dictionary:
	if not _playing():
		return {"ok": false, "changed": false}
	var rows := 0
	while _try_down(false):
		rows += 1
	state.score = int(state.score) + rows * 2
	_lock_piece()
	return {"ok": true, "changed": true, "event": "hard_drop", "rows": rows}


func tick(delta: float) -> bool:
	if not _playing() or float(delta) <= 0.0:
		return false
	state.elapsed = float(state.elapsed) + clampf(delta, 0.0, 0.25)
	_drop_accum += delta
	var interval := fall_interval()
	if not bool(state.get("softDropping", false)):
		_drop_accum = minf(_drop_accum, interval * 2.0)
	while _drop_accum >= interval:
		_drop_accum -= interval
		if not _try_down(false):
			break
		if not _playing():
			break
	if _playing() and _grounded():
		state.lockTimer = float(state.get("lockTimer", 0.0)) + clampf(delta, 0.0, 0.25)
		if float(state.lockTimer) >= float(config.get("lockDelay", 0.46)):
			_lock_piece()
	else:
		state.lockTimer = 0.0
		state.lockResets = 0
	state.softDropping = false
	return true


func fall_interval() -> float:
	var base := float(config.get("baseFallSeconds", 0.82))
	var per_level := float(config.get("fallStepSeconds", 0.065))
	return maxf(float(config.get("minimumFallSeconds", 0.11)), base - float(int(state.get("level", 1)) - 1) * per_level)


func ghost_y() -> int:
	var active: Dictionary = state.get("active", {})
	if active.is_empty():
		return 0
	var y := int(active.get("y", 0))
	while not _collides(str(active.get("kind", "")), int(active.get("rotation", 0)), int(active.get("x", 0)), y + 1):
		y += 1
	return y


func current_cells(cell_y_override: int = -2147483648) -> Array:
	var active: Dictionary = state.get("active", {})
	if active.is_empty():
		return []
	var y := int(active.get("y", 0)) if cell_y_override == -2147483648 else int(cell_y_override)
	var result: Array = []
	for cell in _shape(str(active.get("kind", "")), int(active.get("rotation", 0))):
		result.append(Vector2i(int(active.get("x", 0)) + int(cell.x), y + int(cell.y)))
	return result


func board_cell(x: int, y: int) -> int:
	var board: Array = state.get("board", [])
	if x < 0 or y < 0 or x >= WIDTH or y >= HEIGHT or y * WIDTH + x >= board.size():
		return -1
	return int(board[y * WIDTH + x])


func result() -> Dictionary:
	if str(state.get("phase", "")) != "result":
		return {}
	return {
		"outcome": "played",
		"score": int(state.get("score", 0)),
		"lines": int(state.get("lines", 0)),
		"level": int(state.get("level", 1)),
		"elapsed": float(state.get("elapsed", 0.0)),
		"reason": str(state.get("reason", "积木堆到顶端，本局结束")),
	}


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value.events = []
	value.tetrisVersion = VERSION
	return value


func restore(value: Dictionary) -> bool:
	if _strict_int(value.get("tetrisVersion", null)) != VERSION:
		return false
	if not super.restore(value):
		return false
	var board_value: Variant = state.get("board", null)
	if not board_value is Array or (board_value as Array).size() != WIDTH * HEIGHT:
		return _reject()
	var board: Array = []
	for raw in board_value:
		var cell := _strict_int(raw)
		if cell < 0 or cell > 8:
			return _reject()
		board.append(cell)
	state.board = board
	var active_value: Variant = state.get("active", {})
	if not active_value is Dictionary:
		return _reject()
	if not active_value.is_empty():
		var active: Dictionary = active_value
		var kind := str(active.get("kind", ""))
		var rotation := _strict_int(active.get("rotation", null))
		var x := _strict_int(active.get("x", null))
		var y := _strict_int(active.get("y", null))
		if not kind in KINDS or rotation < 0 or rotation >= _rotation_count(kind) or x < -2 or x > WIDTH + 2 or y < -2 or y > HEIGHT:
			return _reject()
	state.config = _sanitize_config(state.get("config", {}), str(state.get("difficulty", "normal")))
	state.phase = str(state.get("phase", "playing"))
	if state.phase not in ["playing", "result"]:
		return _reject()
	state.score = maxi(0, _strict_int(state.get("score", 0)))
	state.lines = maxi(0, _strict_int(state.get("lines", 0)))
	state.level = maxi(1, _strict_int(state.get("level", 1)))
	state.elapsed = maxf(0.0, float(state.get("elapsed", 0.0)))
	state.dropTimer = 0.0
	state.lockTimer = maxf(0.0, float(state.get("lockTimer", 0.0)))
	state.lockResets = clampi(int(state.get("lockResets", 0)), 0, int(config.get("maxLockResets", 15)))
	state.hold = str(state.get("hold", ""))
	state.holdUsed = bool(state.get("holdUsed", false))
	state.nextQueue = state.get("nextQueue", []) if state.get("nextQueue", []) is Array else []
	if not state.hold.is_empty() and not str(state.hold) in KINDS:
		return _reject()
	for queued in state.nextQueue:
		if not str(queued) in KINDS:
			return _reject()
	state.reported = bool(state.get("reported", false))
	state.gameId = "tetris"
	state.modeId = "arcade"
	if state.phase == "playing" and state.get("active", {}).is_empty():
		_spawn_piece()
		if str(state.get("phase", "")) == "result":
			return true
	state.events = []
	return true


func _try_down(count_score: bool = true) -> bool:
	var active: Dictionary = state.get("active", {})
	if active.is_empty():
		return false
	var target_y := int(active.get("y", 0)) + 1
	if _collides(str(active.get("kind", "")), int(active.get("rotation", 0)), int(active.get("x", 0)), target_y):
		return false
	active.y = target_y
	state.active = active
	if count_score:
		state.score = int(state.score) + 1
	return true


func _lock_piece() -> void:
	var active: Dictionary = state.get("active", {})
	if active.is_empty() or not _playing():
		return
	var kind := str(active.get("kind", ""))
	var color_index := KINDS.find(kind) + 1
	var board: Array = state.get("board", [])
	for cell in current_cells():
		if cell.y < 0 or cell.y >= HEIGHT or cell.x < 0 or cell.x >= WIDTH:
			_finish("积木堆到顶端，本局结束")
			return
		board[cell.y * WIDTH + cell.x] = color_index
	var clearing_rows: Array = []
	for row in HEIGHT:
		var full := true
		for column in WIDTH:
			if int(board[row * WIDTH + column]) == 0:
				full = false
				break
		if full:
			clearing_rows.append(row)
	var cleared := _clear_lines(board)
	state.board = board
	if cleared > 0:
		state.lines = int(state.lines) + cleared
		state.level = 1 + int(float(state.lines) / float(maxi(1, int(config.get("linesPerLevel", 10)))))
		var combo := int(state.get("combo", 0)) + 1
		state.combo = combo
		state.bestCombo = maxi(int(state.get("bestCombo", 0)), combo)
		state.score = int(state.score) + LINE_SCORES[clampi(cleared, 0, 4)] * int(state.level) + (combo - 1) * 50
		_add_milestone(cleared)
	else:
		state.combo = 0
	if cleared > 0 and _is_board_empty():
		state.perfectClears = int(state.get("perfectClears", 0)) + 1
		state.score = int(state.score) + int(config.get("perfectClearBonus", 1200))
	state.events = (state.get("events", []) as Array) + [{
		"type": "line_clear" if cleared > 0 else "lock",
		"rows": clearing_rows,
		"count": cleared,
		"combo": int(state.get("combo", 0)),
	}]
	state.active = {}
	_drop_accum = 0.0
	state.lockTimer = 0.0
	state.lockResets = 0
	_spawn_piece()


func _clear_lines(board: Array) -> int:
	var kept: Array = []
	var cleared := 0
	for y in HEIGHT:
		var full := true
		for x in WIDTH:
			if int(board[y * WIDTH + x]) == 0:
				full = false
				break
		if full:
			cleared += 1
		else:
			for x in WIDTH:
				kept.append(board[y * WIDTH + x])
	if cleared <= 0:
		return 0
	var fresh: Array = []
	for _index in cleared * WIDTH:
		fresh.append(0)
	board.assign(fresh + kept)
	return cleared


func _add_milestone(cleared: int) -> void:
	var milestones: Array = state.get("milestones", [])
	var total_lines := int(state.get("lines", 0))
	for threshold in [10, 25, 50, 100, 200]:
		if total_lines >= threshold and not milestones.has(threshold):
			milestones.append(threshold)
			state.score = int(state.get("score", 0)) + int(config.get("milestoneBonus", 200))
	state.milestones = milestones


func _is_board_empty() -> bool:
	for value in state.get("board", []):
		if int(value) != 0:
			return false
	return true


func _spawn_piece() -> void:
	_ensure_next_queue()
	var kind := str(state.get("next", "T"))
	var queue: Array = state.get("nextQueue", [])
	if not queue.is_empty():
		queue.pop_front()
	state.nextQueue = queue
	_ensure_next_queue()
	_activate_kind(kind)


func _activate_kind(kind: String) -> void:
	var rotation_count := _rotation_count(kind)
	var rotation := int(random.generator.randi_range(0, rotation_count - 1))
	var active := {"kind": kind, "rotation": rotation, "x": 3, "y": 0}
	state.active = active
	state.lockTimer = 0.0
	state.lockResets = 0
	state.holdUsed = false
	if _collides(kind, rotation, 3, 0):
		_finish("积木堆到顶端，本局结束")


func _ensure_next_queue() -> void:
	var queue: Array = state.get("nextQueue", []) if state.get("nextQueue", []) is Array else []
	while queue.size() < 3:
		if (state.get("bag", []) as Array).is_empty():
			_refill_bag()
		queue.append(_take_bag())
	state.nextQueue = queue
	state.next = str(queue[0])


func _grounded() -> bool:
	var active: Dictionary = state.get("active", {})
	if active.is_empty():
		return false
	return _collides(
		str(active.get("kind", "")),
		int(active.get("rotation", 0)),
		int(active.get("x", 0)),
		int(active.get("y", 0)) + 1
	)


func _reset_lock_delay() -> void:
	if not _grounded():
		return
	var resets := int(state.get("lockResets", 0))
	if resets >= int(config.get("maxLockResets", 15)):
		return
	state.lockTimer = 0.0
	state.lockResets = resets + 1


func _collides(kind: String, rotation: int, x: int, y: int) -> bool:
	var board: Array = state.get("board", [])
	for cell in _shape(kind, rotation):
		var target_x := x + int(cell.x)
		var target_y := y + int(cell.y)
		if target_x < 0 or target_x >= WIDTH or target_y >= HEIGHT:
			return true
		if target_y >= 0 and target_y * WIDTH + target_x < board.size() and int(board[target_y * WIDTH + target_x]) != 0:
			return true
	return false


func _finish(reason: String) -> void:
	state.phase = "result"
	state.reason = reason
	state.winner = -1
	state.active = {}
	state.events = (state.get("events", []) as Array) + [{"type": "finished", "reason": reason}]


func drain_events() -> Array:
	var value: Array = state.get("events", []).duplicate(true)
	state.events = []
	return value


func _playing() -> bool:
	return str(state.get("phase", "")) == "playing"


func _reject() -> bool:
	state = {}
	return false


func _texture_color(kind: String) -> Color:
	return Color(str(COLORS.get(kind, "#7a91a8")))


func _rotation_count(kind: String) -> int:
	var shapes: Array = SHAPES.get(kind, [])
	return maxi(1, shapes.size())


func _shape(kind: String, rotation: int) -> Array:
	var shapes: Array = SHAPES.get(kind, [])
	if shapes.is_empty():
		return []
	return shapes[posmod(rotation, shapes.size())]


func _refill_bag() -> void:
	if not (state.get("bag", []) as Array).is_empty():
		return
	var bag: Array = KINDS.duplicate()
	for index in range(bag.size() - 1, 0, -1):
		var swap_index := int(random.generator.randi_range(0, index))
		var value: Variant = bag[index]
		bag[index] = bag[swap_index]
		bag[swap_index] = value
	state.bag = bag


func _take_bag() -> String:
	var bag: Array = state.get("bag", [])
	if bag.is_empty():
		_refill_bag()
		bag = state.get("bag", [])
	if bag.is_empty():
		return "T"
	var value := str(bag.pop_front())
	state.bag = bag
	return value


func _sanitize_config(value: Variant, difficulty: String) -> Dictionary:
	var source: Dictionary = value if value is Dictionary else {}
	var table: Dictionary = source.get(difficulty, {}) if source.get(difficulty) is Dictionary else {}
	var fallback: float = {"easy": 1.02, "normal": 0.82, "challenge": 0.64}.get(difficulty, 0.82)
	return {
		"baseFallSeconds": clampf(float(table.get("baseFallSeconds", source.get("baseFallSeconds", fallback))), 0.18, 2.0),
		"fallStepSeconds": clampf(float(table.get("fallStepSeconds", source.get("fallStepSeconds", 0.06))), 0.01, 0.20),
		"minimumFallSeconds": clampf(float(table.get("minimumFallSeconds", source.get("minimumFallSeconds", 0.10))), 0.06, 0.8),
		"linesPerLevel": clampi(int(table.get("linesPerLevel", source.get("linesPerLevel", 10))), 4, 30),
		"perfectClearBonus": clampi(int(table.get("perfectClearBonus", source.get("perfectClearBonus", 1200))), 0, 5000),
		"milestoneBonus": clampi(int(table.get("milestoneBonus", source.get("milestoneBonus", 200))), 0, 1000),
		"lockDelay": clampf(float(table.get("lockDelay", source.get("lockDelay", 0.46))), 0.18, 0.80),
		"maxLockResets": clampi(int(table.get("maxLockResets", source.get("maxLockResets", 15))), 0, 30),
	}


static func _strict_int(value: Variant) -> int:
	if value is int:
		return int(value)
	if value is float and is_finite(float(value)) and is_equal_approx(float(value), float(int(value))):
		return int(value)
	return -2147483648
