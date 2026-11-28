class_name SokobanRules
extends GameSession

const VERSION := 2
const BANDS := ["easy", "normal", "challenge"]
const DIRECTIONS := ["up", "down", "left", "right"]
const DIRECTION_NAMES := {
	"up": "上",
	"down": "下",
	"left": "左",
	"right": "右",
}
const DIRECTION_VECTORS := {
	"up": Vector2i(0, -1),
	"down": Vector2i(0, 1),
	"left": Vector2i(-1, 0),
	"right": Vector2i(1, 0),
}
const MAX_HISTORY := 160
const MAX_WORKERS := 2
const INVALID_INT := -2147483648
const DEADLOCK_MESSAGE := "木箱已经推不动了，先撤回一步。"

var level_definition: Dictionary = {}


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var requested_level := maxi(1, _integer(context.get("levelId", 1)))
	var raw_level: Variant = context.get("level", {})
	var level: Dictionary = raw_level.duplicate(true) if raw_level is Dictionary else {}
	level.levelNumber = requested_level if raw_level is Dictionary else 0
	var validation := validate_level(level)
	var mode_id := str(context.get("modeId", "classic"))
	if mode_id not in ["classic", "adventure"]:
		var mode_players: Variant = context.get("players", [])
		mode_id = "adventure" if mode_players is Array and mode_players.size() <= 1 else "classic"
	if bool(level.get("coop", false)) != (mode_id == "classic"):
		validation = {"ok": false, "message": "这一关的仓库类型和当前游戏模式不一致"}
	var players_value: Variant = context.get("players", [])
	if mode_id == "classic" and (not players_value is Array or players_value.size() < 2):
		validation = {"ok": false, "message": "双人仓库需要两位小朋友"}
	if mode_id == "adventure" and players_value is Array and players_value.size() > 1:
		validation = {"ok": false, "message": "单人仓库只能选择一位小朋友"}
	level_definition = level.duplicate(true)
	if not bool(validation.get("ok", false)):
		state.merge({
			"sokobanVersion": VERSION,
			"modeId": mode_id,
			"levelId": requested_level,
			"level": level,
			"view": "map",
			"player": {},
			"boxes": [],
			"phase": "empty",
			"loadError": str(validation.get("message", "这一关的仓库还没有准备好")),
			"reason": str(validation.get("message", "这一关的仓库还没有准备好")),
			"reported": false,
		}, true)
		return state
	var initial_workers := _workers_from_level(level, mode_id == "classic" and bool(level.get("coop", false)))
	var initial_player := Vector2i(initial_workers[0]) if not initial_workers.is_empty() else Vector2i(-9999, -9999)
	var initial_boxes := _boxes_from(level.get("boxes", []))
	var initial_box_maps := _box_dicts(initial_boxes)
	var is_coop_session: bool = (
		mode_id == "classic"
		and bool(level.get("coop", false))
		and players_value is Array
		and players_value.size() >= 2
	)
	var turn_order: Array = level.get("turnOrder", [0])
	var first_turn := int(turn_order[0]) if is_coop_session and not turn_order.is_empty() else 0
	state.merge({
		"sokobanVersion": VERSION,
		"modeId": mode_id,
		"levelId": requested_level,
		"levelNumber": requested_level,
		"level": level.duplicate(true),
		"levelKey": str(level.get("id", "")),
		"levelTitle": str(level.get("title", "仓库推推乐")),
		"view": "board",
		"player": _cell_dictionary(initial_player),
		"workerPositions": _cell_dicts(initial_workers),
		"boxes": initial_box_maps,
		"initialPlayer": _cell_dictionary(initial_player),
		"initialWorkers": _cell_dicts(initial_workers),
		"initialBoxes": initial_box_maps.duplicate(true),
		"moves": 0,
		"pushes": 0,
		"undos": 0,
		"hints": 0,
		"restarts": 0,
		"turn": first_turn,
		"history": [],
		"lastMove": "",
		"lastPushed": false,
		"hintDirection": "",
		"hintText": "",
		"deadlockBox": {},
		"deadlockMessage": "",
		"stuckBoxes": _stuck_cell_keys(initial_boxes, initial_workers),
		"phase": "playing",
		"winner": -1,
		"reason": "",
		"stars": 0,
		"reported": false,
	}, true)
	return state


func handle_input(action: Dictionary) -> Dictionary:
	match str(action.get("type", "")):
		"move":
			return move(str(action.get("direction", "")), _integer(action.get("seat", -1)))
		"undo":
			return undo()
		"hint":
			return hint()
		"restart":
			return restart()
	return {"ok": false, "message": "这个操作现在不能用"}


func move(direction: String, seat: int = -1) -> Dictionary:
	if str(state.get("phase", "")) == "empty":
		return {"ok": false, "message": str(state.get("loadError", "这一关的仓库还没有准备好"))}
	if str(state.get("phase", "")) == "finished":
		return {"ok": false, "message": "所有木箱都已经归位啦"}
	if not DIRECTIONS.has(direction):
		return {"ok": false, "message": "请选择一个方向"}
	var actor := current_player_index()
	if seat >= 0 and seat != actor:
		return {
			"ok": false,
			"message": "现在轮到%s，等这一位走完再接手。" % _player_name(actor),
			"turn": actor,
		}
	var workers := _workers_from_state()
	if workers.size() <= actor:
		return {"ok": false, "message": "这一位整理员还没有站在仓库里"}
	var player := Vector2i(workers[actor])
	var boxes: Array = _boxes_from(state.get("boxes", []))
	var vector := _direction(direction)
	var target := player + vector
	if _is_wall(target):
		return {"ok": false, "blocked": true, "message": "前面是仓库墙，换个方向试试"}
	if workers.size() > 1 and target == Vector2i(workers[1 - actor]):
		return {"ok": false, "blocked": true, "message": "另一位整理员正站在这里，等这一位先让开。"}
	var box_index := _box_index_at(boxes, target)
	var pushed := box_index >= 0
	if pushed:
		var beyond := target + vector
		if _is_wall(beyond) or _box_index_at(boxes, beyond) >= 0:
			return {"ok": false, "blocked": true, "message": "木箱后面没有空位，先换一条路"}
		for other_seat in workers.size():
			if other_seat != actor and beyond == Vector2i(workers[other_seat]):
				return {"ok": false, "blocked": true, "message": "木箱会撞到另一位整理员，先让他让开。"}
		_push_history()
		boxes[box_index] = beyond
		state.moves = int(state.get("moves", 0)) + 1
		state.pushes = int(state.get("pushes", 0)) + 1
	else:
		_push_history()
		state.moves = int(state.get("moves", 0)) + 1
	workers[actor] = target
	state.workerPositions = _cell_dicts(workers)
	state.boxes = _box_dicts(boxes)
	state.lastMove = direction
	state.lastPushed = pushed
	state.hintDirection = ""
	state.deadlockMessage = ""
	_advance_turn()
	state.player = _cell_dictionary(_active_worker_cell(workers))
	var stuck := _stuck_cell_keys(boxes, workers)
	var newly_stuck: Array = stuck.filter(func(value): return not (value in state.get("stuckBoxes", [])))
	state.stuckBoxes = stuck
	state.deadlockBox = {}
	if not newly_stuck.is_empty():
		var stuck_cell := _cell_from_key(str(newly_stuck[0]))
		state.deadlockBox = _cell_dictionary(stuck_cell)
		state.deadlockMessage = DEADLOCK_MESSAGE
	if boxes_complete(boxes):
		state.phase = "finished"
		state.winner = -1 if str(state.get("modeId", "classic")) == "classic" else 0
		state.reason = "所有木箱都送到小圆点啦。"
		state.stars = stars()
		state.deadlockBox = {}
		state.deadlockMessage = ""
		return {
			"ok": true,
			"event": "finished",
			"direction": direction,
			"pushed": pushed,
			"actor": actor,
			"player": state.player,
			"workerPositions": state.workerPositions,
			"boxes": state.boxes,
			"moves": int(state.moves),
			"pushes": int(state.pushes),
			"stars": int(state.stars),
			"turn": int(state.get("turn", 0)),
		}
	var result := {
		"ok": true,
		"event": "pushed" if pushed else "moved",
		"direction": direction,
		"pushed": pushed,
		"actor": actor,
		"player": state.player,
		"workerPositions": state.workerPositions,
		"boxes": state.boxes,
		"moves": int(state.moves),
		"pushes": int(state.pushes),
		"turn": int(state.get("turn", 0)),
		"deadlocked": not bool(state.deadlockBox.is_empty()),
	}
	if not state.deadlockBox.is_empty():
		result.deadlockBox = state.deadlockBox
		result.deadlockMessage = str(state.deadlockMessage)
	return result


func undo() -> Dictionary:
	if str(state.get("phase", "")) == "finished":
		return {"ok": false, "message": "这一关已经完成啦"}
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "message": "现在没有可以撤回的一步"}
	var history: Array = state.get("history", [])
	if history.is_empty():
		return {"ok": false, "message": "已经回到仓库开头啦"}
	var previous_value: Variant = history.pop_back()
	if not previous_value is Dictionary:
		return {"ok": false, "message": "这步记录不完整，先重新开始这一关"}
	var previous: Dictionary = previous_value
	state.history = history
	var previous_workers: Variant = previous.get("workerPositions", [])
	if previous_workers is Array and not previous_workers.is_empty():
		state.workerPositions = previous_workers.duplicate(true)
	else:
		state.workerPositions = [previous.get("player", {}).duplicate(true)]
	state.player = _cell_dictionary(_active_worker_cell(_workers_from_state()))
	state.boxes = previous.get("boxes", []).duplicate(true)
	state.turn = int(previous.get("turn", 0))
	state.moves = int(previous.get("moves", 0))
	state.pushes = int(previous.get("pushes", 0))
	state.undos = int(state.get("undos", 0)) + 1
	state.lastMove = ""
	state.lastPushed = false
	state.hintDirection = ""
	state.hintText = ""
	state.deadlockBox = {}
	state.deadlockMessage = ""
	state.stuckBoxes = _stuck_cell_keys(state.get("boxes", []), _workers_from_state())
	state.phase = "playing"
	state.reason = ""
	state.winner = -1
	state.stars = 0
	return {
		"ok": true,
		"event": "undone",
		"player": state.player,
		"workerPositions": state.workerPositions,
		"boxes": state.boxes,
		"moves": int(state.moves),
		"pushes": int(state.pushes),
		"undos": int(state.undos),
		"turn": int(state.turn),
	}


func undo_preview() -> Dictionary:
	var history: Array = state.get("history", [])
	if history.is_empty() or str(state.get("phase", "")) != "playing":
		return {"available": false}
	var previous_value: Variant = history.back()
	if not previous_value is Dictionary:
		return {"available": false}
	var previous: Dictionary = previous_value
	return {
		"available": true,
		"player": previous.get("player", {}).duplicate(true),
		"workerPositions": previous.get("workerPositions", []).duplicate(true),
		"boxes": previous.get("boxes", []).duplicate(true),
		"turn": int(previous.get("turn", 0)),
	}


func can_undo() -> bool:
	return str(state.get("phase", "")) == "playing" and not (state.get("history", []) as Array).is_empty()


func hint() -> Dictionary:
	if str(state.get("phase", "")) == "finished":
		return {"ok": false, "message": "所有木箱都归位啦，不用提示"}
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "message": "这一关还没有准备好"}
	state.hints = int(state.get("hints", 0)) + 1
	var next_step := _next_solution_direction()
	var next_direction := str(next_step.get("direction", ""))
	var level_hint := str(level_definition.get("hint", "先走到箱子背后，再看箱子前面有没有空位。"))
	var message := ""
	if next_direction.is_empty():
		state.hintDirection = ""
		state.hintText = level_hint
		message = "这一步离开了作者路线。先点撤销回到上一格，再照着提示试；箱子卡住时也一样。"
	else:
		state.hintDirection = next_direction
		state.hintText = "轮到%s，向%s走一格。%s" % [
			_player_name(int(next_step.get("seat", current_player_index()))),
			str(DIRECTION_NAMES.get(next_direction, "")),
			level_hint,
		]
		message = str(state.hintText)
	return {
		"ok": true,
		"event": "hint",
		"direction": str(state.hintDirection),
		"directionName": str(DIRECTION_NAMES.get(str(state.hintDirection), "")),
		"seat": int(next_step.get("seat", -1)),
		"message": message,
		"levelHint": level_hint,
		"hints": int(state.hints),
	}


func restart() -> Dictionary:
	if str(state.get("phase", "")) == "empty":
		return {"ok": false, "message": "这一关还没有准备好"}
	var restarts := int(state.get("restarts", 0)) + 1
	state.player = state.get("initialPlayer", {}).duplicate(true)
	state.workerPositions = state.get("initialWorkers", [state.get("initialPlayer", {})]).duplicate(true)
	state.boxes = state.get("initialBoxes", []).duplicate(true)
	state.moves = 0
	state.pushes = 0
	state.undos = 0
	state.hints = 0
	state.restarts = restarts
	state.turn = int(_turn_order()[0]) if is_cooperative() else 0
	state.history = []
	state.lastMove = ""
	state.lastPushed = false
	state.hintDirection = ""
	state.hintText = ""
	state.deadlockBox = {}
	state.deadlockMessage = ""
	state.stuckBoxes = _stuck_cell_keys(state.get("boxes", []), _workers_from_state())
	state.phase = "playing"
	state.winner = -1
	state.reason = ""
	state.stars = 0
	state.reported = false
	return {"ok": true, "event": "restarted", "moves": 0, "restarts": restarts}


func stars() -> int:
	if str(state.get("phase", "")) != "finished":
		return 0
	var moves := int(state.get("moves", 0))
	var par := int(level_definition.get("parMoves", moves))
	var hints := int(state.get("hints", 0))
	var undos := int(state.get("undos", 0))
	if moves <= par and hints == 0 and undos == 0:
		return 3
	if moves <= par + 4 and hints <= 1 and undos <= 3:
		return 2
	return 1


func result() -> Dictionary:
	if str(state.get("phase", "")) != "finished":
		return {}
	return {
		"winner": int(state.get("winner", -1)),
		"reason": str(state.get("reason", "所有木箱都归位啦")),
		"phase": "finished",
		"outcome": "played" if str(state.get("modeId", "classic")) == "classic" else "win",
		"stars": int(state.get("stars", stars())),
		"moves": int(state.get("moves", 0)),
		"parMoves": int(level_definition.get("parMoves", 0)),
		"pushes": int(state.get("pushes", 0)),
		"hints": int(state.get("hints", 0)),
		"undos": int(state.get("undos", 0)),
		"goals": goal_count(),
		"boxes": boxes_on_goals(),
		"levelId": int(state.get("levelId", 1)),
		"levelKey": str(level_definition.get("id", "")),
	}


func tick(_delta: float) -> bool:
	return false


func snapshot() -> Dictionary:
	state.sokobanVersion = VERSION
	if str(state.get("phase", "")) == "finished":
		state.stars = stars()
	return super.snapshot()


func restore(value: Dictionary) -> bool:
	if not _strict_int_is(value.get("sokobanVersion", null), VERSION):
		return false
	if not super.restore(value):
		return false
	var raw_level: Variant = state.get("level", {})
	if not raw_level is Dictionary:
		return false
	var level_id_value := _strict_int(state.get("levelId", null))
	if level_id_value < 1:
		return false
	var level_number_value := _strict_int(raw_level.get("levelNumber", null))
	if level_number_value != level_id_value:
		return false
	if str(raw_level.get("id", "")) != str(state.get("levelKey", "")):
		return false
	var validation := validate_level(raw_level)
	if not bool(validation.get("ok", false)):
		return false
	level_definition = raw_level.duplicate(true)
	var mode_id := str(state.get("modeId", "classic"))
	if mode_id not in ["classic", "adventure"]:
		return false
	if bool(raw_level.get("coop", false)) != (mode_id == "classic"):
		return false
	var players_value: Variant = state.get("players", [])
	if mode_id == "classic" and (not players_value is Array or players_value.size() < 2):
		return false
	var phase := str(state.get("phase", ""))
	if phase not in ["playing", "finished", "empty"]:
		return false
	if phase == "empty":
		return true
	var player_value: Variant = state.get("player", {})
	var workers_value: Variant = state.get("workerPositions", [])
	var boxes_value: Variant = state.get("boxes", [])
	var initial_player_value: Variant = state.get("initialPlayer", {})
	var initial_workers_value: Variant = state.get("initialWorkers", [])
	var initial_boxes_value: Variant = state.get("initialBoxes", [])
	if not player_value is Dictionary or not workers_value is Array or not boxes_value is Array:
		return false
	if not initial_player_value is Dictionary or not initial_workers_value is Array or not initial_boxes_value is Array:
		return false
	if boxes_value.size() != goal_count() or initial_boxes_value.size() != goal_count():
		return false
	var player := _cell(player_value)
	var workers := _cell_list_from_dicts(workers_value)
	var initial_workers := _cell_list_from_dicts(initial_workers_value)
	if initial_workers.is_empty():
		initial_workers = [_cell(initial_player_value)]
	var initial_boxes := _boxes_from(initial_boxes_value)
	if not _valid_state_geometry(initial_workers, initial_boxes):
		return false
	if initial_boxes != _normalized_boxes(initial_boxes_value):
		return false
	var boxes := _boxes_from(boxes_value)
	if not _valid_state_geometry(workers, boxes):
		return false
	if boxes.size() != initial_boxes.size():
		return false
	for key in ["moves", "pushes", "undos", "hints", "restarts"]:
		var value_int := _strict_int(state.get(key, null))
		if value_int < 0:
			return false
		state[key] = value_int
	if int(state.pushes) > int(state.moves):
		return false
	var turn := _strict_int(state.get("turn", null))
	var expected_turn_max := 1 if is_cooperative() else 0
	if turn < 0 or turn > expected_turn_max:
		return false
	if is_cooperative() and not (turn in _turn_order()):
		return false
	state.turn = turn
	if workers.size() != (2 if is_cooperative() else 1):
		return false
	var active_index := turn if is_cooperative() else 0
	if player != Vector2i(workers[active_index]):
		return false
	state.workerPositions = _cell_dicts(workers)
	state.player = _cell_dictionary(player)
	var history_value: Variant = state.get("history", [])
	if not history_value is Array:
		return false
	var history: Array = history_value
	if history.size() > MAX_HISTORY or history.size() > int(state.moves):
		return false
	for raw_entry in history:
		if not raw_entry is Dictionary:
			return false
		var entry: Dictionary = raw_entry
		var entry_boxes_value: Variant = entry.get("boxes", [])
		var entry_player_value: Variant = entry.get("player", {})
		var entry_workers_value: Variant = entry.get("workerPositions", [])
		if not entry_boxes_value is Array or not entry_player_value is Dictionary or not entry_workers_value is Array:
			return false
		if entry_boxes_value.size() != goal_count():
			return false
		var entry_boxes := _boxes_from(entry_boxes_value)
		var entry_workers := _cell_list_from_dicts(entry_workers_value)
		if entry_workers.is_empty():
			entry_workers = [_cell(entry_player_value)]
		if not _valid_state_geometry(entry_workers, entry_boxes):
			return false
		if entry_boxes.size() != boxes.size():
			return false
		var entry_turn := _strict_int(entry.get("turn", null))
		var entry_moves := _strict_int(entry.get("moves", null))
		var entry_pushes := _strict_int(entry.get("pushes", null))
		if entry_turn < 0 or entry_turn > expected_turn_max:
			return false
		if entry_moves < 0 or entry_moves > int(state.moves):
			return false
		if entry_pushes < 0 or entry_pushes > entry_moves:
			return false
		entry.turn = entry_turn
		entry.moves = entry_moves
		entry.pushes = entry_pushes
		entry.workerPositions = _cell_dicts(entry_workers)
		entry.player = _cell_dictionary(Vector2i(entry_workers[entry_turn if is_cooperative() else 0]))
		entry.boxes = _box_dicts(entry_boxes)
		if not entry.get("lastMove", "") is String:
			return false
	state.history = history
	state.boxes = _box_dicts(boxes)
	state.player = _cell_dictionary(Vector2i(workers[turn if is_cooperative() else 0]))
	state.workerPositions = _cell_dicts(workers)
	state.initialPlayer = _cell_dictionary(Vector2i(initial_workers[0]))
	state.initialWorkers = _cell_dicts(initial_workers)
	state.initialBoxes = _box_dicts(initial_boxes)
	var last_move := str(state.get("lastMove", ""))
	if not last_move.is_empty() and not DIRECTIONS.has(last_move):
		return false
	var hint_direction := str(state.get("hintDirection", ""))
	if not hint_direction.is_empty() and not DIRECTIONS.has(hint_direction):
		return false
	if not state.get("hintText", "") is String:
		return false
	if not state.get("lastPushed", false) is bool:
		return false
	var deadlock_value: Variant = state.get("deadlockBox", {})
	if not deadlock_value is Dictionary:
		return false
	if not deadlock_value.is_empty() and not _inside(_cell(deadlock_value), width(), height()):
		return false
	state.deadlockBox = _cell_dictionary(_cell(deadlock_value)) if not deadlock_value.is_empty() else {}
	state.deadlockMessage = DEADLOCK_MESSAGE if not deadlock_value.is_empty() else ""
	var stuck_value := _stuck_cell_keys(boxes, workers)
	for stuck_key in stuck_value:
		if not stuck_key is String:
			return false
		var stuck_cell := _cell_from_key(str(stuck_key))
		if not _inside(stuck_cell, width(), height()):
			return false
	state.stuckBoxes = stuck_value.duplicate()
	var complete := boxes_complete(boxes)
	if phase == "finished":
		if not complete:
			return false
		state.stars = stars()
		state.winner = -1 if str(state.get("modeId", "classic")) == "classic" else 0
		state.reason = "所有木箱都送到小圆点啦。"
	else:
		if complete:
			return false
		state.stars = 0
		state.winner = -1
		state.reason = ""
	if not state.get("reported", false) is bool:
		return false
	return true


func width() -> int:
	return int(level_definition.get("width", 0))


func height() -> int:
	return int(level_definition.get("height", 0))


func level_title() -> String:
	return str(level_definition.get("title", "仓库推推乐"))


func level_band() -> String:
	return str(level_definition.get("band", "easy"))


func goal_count() -> int:
	var goals_value: Variant = level_definition.get("goals", [])
	return goals_value.size() if goals_value is Array else 0


func boxes_on_goals() -> int:
	var goals := _goals_set(level_definition.get("goals", []))
	var count := 0
	for box in _boxes_from(state.get("boxes", [])):
		if goals.has(_cell_key(box)):
			count += 1
	return count


func current_player_index() -> int:
	var players_value: Variant = state.get("players", [])
	var player_count: int = players_value.size() if players_value is Array else 1
	if not is_cooperative() or player_count <= 0:
		return 0
	return clampi(int(state.get("turn", 0)), 0, player_count - 1)


func _player_name(seat: int) -> String:
	var players_value: Variant = state.get("players", [])
	if players_value is Array and seat >= 0 and seat < players_value.size() and players_value[seat] is Dictionary:
		return str(players_value[seat].get("name", "小朋友"))
	return "小朋友"


func is_cooperative() -> bool:
	var players_value: Variant = state.get("players", [])
	return (
		str(state.get("modeId", "classic")) == "classic"
		and bool(level_definition.get("coop", false))
		and players_value is Array
		and players_value.size() >= 2
	)


static func validate_catalog(content: Variant) -> Dictionary:
	var issues: Array[String] = []
	var valid_levels: Array = []
	if not content is Dictionary:
		return {"ok": false, "issues": ["sokoban.json 顶层必须是对象"], "levels": []}
	var data: Dictionary = content
	if _strict_int(data.get("version", null)) != VERSION:
		issues.append("sokoban.json 的 version 必须是 %s" % VERSION)
	var levels_value: Variant = data.get("levels", null)
	if not levels_value is Array:
		return {"ok": false, "issues": issues + ["sokoban.json 缺少 levels 数组"], "levels": []}
	var solo_count := 0
	var coop_count := 0
	var band_solo := {"easy": 0, "normal": 0, "challenge": 0}
	var ids := {}
	for raw in levels_value:
		var validation := validate_level(raw)
		if not bool(validation.get("ok", false)):
			issues.append(str(validation.get("message", "有一关内容不完整")))
			continue
		var level: Dictionary = raw
		var level_id := str(level.get("id", ""))
		if ids.has(level_id):
			issues.append("关卡 ID 重复：%s" % level_id)
			continue
		ids[level_id] = true
		valid_levels.append(level.duplicate(true))
		var band := str(level.get("band", ""))
		if bool(level.get("coop", false)):
			coop_count += 1
		else:
			solo_count += 1
			if band_solo.has(band):
				band_solo[band] = int(band_solo[band]) + 1
	if int(levels_value.size()) != 48:
		issues.append("关卡总数应为 48，现在是 %s" % int(levels_value.size()))
	if solo_count != 36:
		issues.append("单人关卡应为 36，经过校验的是 %s" % solo_count)
	if coop_count != 12:
		issues.append("协作关卡应为 12，经过校验的是 %s" % coop_count)
	for band in BANDS:
		if int(band_solo.get(band, 0)) != 12:
			issues.append("%s 单人关卡应为 12，经过校验的是 %s" % [band, int(band_solo.get(band, 0))])
	return {"ok": issues.is_empty(), "issues": issues, "levels": valid_levels}


static func validate_level(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return _invalid("关卡必须是对象")
	var level: Dictionary = raw
	var level_id := str(level.get("id", "")).strip_edges()
	if level_id.is_empty():
		return _invalid("关卡缺少 id")
	if not str(level.get("band", "")) in BANDS:
		return _invalid("%s 的 band 不正确" % level_id)
	var min_age := _strict_int(level.get("minAge", null))
	if min_age < 4 or min_age > 12:
		return _invalid("%s 的 minAge 应为 4–12" % level_id)
	var width_value := _strict_int(level.get("width", null))
	var height_value := _strict_int(level.get("height", null))
	if width_value < 4 or width_value > 14 or height_value < 4 or height_value > 12:
		return _invalid("%s 的棋盘尺寸不正确" % level_id)
	if not level.get("coop", null) is bool:
		return _invalid("%s 的 coop 必须是布尔值" % level_id)
	var walls_value: Variant = level.get("walls", null)
	var goals_value: Variant = level.get("goals", null)
	var boxes_value: Variant = level.get("boxes", null)
	var player_value: Variant = level.get("player", null)
	if not walls_value is Array or not goals_value is Array or not boxes_value is Array or not player_value is Dictionary:
		return _invalid("%s 缺少墙、目标、木箱或玩家位置" % level_id)
	var walls_seen := {}
	for raw_wall in walls_value:
		if not raw_wall is Dictionary:
			return _invalid("%s 的墙坐标格式不正确" % level_id)
		var wall := _cell(raw_wall)
		if not _inside(wall, width_value, height_value):
			return _invalid("%s 的墙坐标超出棋盘" % level_id)
		var wall_key := _cell_key(wall)
		if walls_seen.has(wall_key):
			return _invalid("%s 有重复的墙" % level_id)
		walls_seen[wall_key] = true
	var goals_seen := {}
	for raw_goal in goals_value:
		if not raw_goal is Dictionary:
			return _invalid("%s 的目标坐标格式不正确" % level_id)
		var goal := _cell(raw_goal)
		if not _inside(goal, width_value, height_value):
			return _invalid("%s 的目标超出棋盘" % level_id)
		var goal_key := _cell_key(goal)
		if walls_seen.has(goal_key):
			return _invalid("%s 的目标压住了墙" % level_id)
		if goals_seen.has(goal_key):
			return _invalid("%s 有重复的目标" % level_id)
		goals_seen[goal_key] = true
	if goals_seen.is_empty():
		return _invalid("%s 至少需要一个目标" % level_id)
	if goals_seen.size() != boxes_value.size():
		return _invalid("%s 的木箱数量必须和目标数量相同" % level_id)
	var boxes_seen := {}
	for raw_box in boxes_value:
		if not raw_box is Dictionary:
			return _invalid("%s 的木箱坐标格式不正确" % level_id)
		var box := _cell(raw_box)
		if not _inside(box, width_value, height_value) or walls_seen.has(_cell_key(box)):
			return _invalid("%s 的木箱位置不合法" % level_id)
		var box_key := _cell_key(box)
		if boxes_seen.has(box_key):
			return _invalid("%s 有重叠的木箱" % level_id)
		boxes_seen[box_key] = true
	var player := _cell(player_value)
	if not _inside(player, width_value, height_value) or walls_seen.has(_cell_key(player)) or boxes_seen.has(_cell_key(player)):
		return _invalid("%s 的玩家位置不合法" % level_id)
	var workers_value: Variant = level.get("workers", [])
	if bool(level.get("coop", false)):
		if not workers_value is Array or workers_value.size() != 2:
			return _invalid("%s 的协作关卡需要两个工人起点" % level_id)
	elif workers_value is Array and not workers_value.is_empty() and workers_value.size() != 1:
		return _invalid("%s 的单人关卡只能有一个工人起点" % level_id)
	if workers_value is Array and not workers_value.is_empty():
		var seen_workers := {}
		for raw_worker in workers_value:
			if not raw_worker is Dictionary:
				return _invalid("%s 的工人起点格式不正确" % level_id)
			var worker := _cell(raw_worker)
			if not _inside(worker, width_value, height_value) or walls_seen.has(_cell_key(worker)) or boxes_seen.has(_cell_key(worker)):
				return _invalid("%s 的工人起点不合法" % level_id)
			if seen_workers.has(_cell_key(worker)):
				return _invalid("%s 的两位工人不能站在同一格" % level_id)
			seen_workers[_cell_key(worker)] = true
	var solution_value: Variant = level.get("solution", null)
	if not solution_value is Array or solution_value.is_empty():
		return _invalid("%s 缺少作者解法" % level_id)
	var order_value: Variant = level.get("turnOrder", [0])
	var simulated_turn := int(order_value[0]) if order_value is Array and not order_value.is_empty() else 0
	for raw_step in solution_value:
		var step := _normalize_solution_step(raw_step, simulated_turn)
		if step.is_empty():
			return _invalid("%s 的作者解法含有未知座位或方向" % level_id)
		simulated_turn = 1 - int(step.seat) if bool(level.get("coop", false)) else 0
	var par_moves := _strict_int(level.get("parMoves", null))
	if par_moves != solution_value.size():
		return _invalid("%s 的 parMoves 必须等于作者解法步数" % level_id)
	var turn_order_value: Variant = level.get("turnOrder", null)
	if not turn_order_value is Array or turn_order_value.is_empty():
		return _invalid("%s 缺少 turnOrder" % level_id)
	var turn_seen := {}
	for turn_value in turn_order_value:
		var turn := _strict_int(turn_value)
		if turn < 0 or turn > 1 or turn_seen.has(turn):
			return _invalid("%s 的 turnOrder 不合法" % level_id)
		turn_seen[turn] = true
	if not turn_seen.has(0):
		return _invalid("%s 的 turnOrder 必须从玩家 0 开始" % level_id)
	if bool(level.get("coop", false)) and turn_seen.size() != 2:
		return _invalid("%s 的协作关卡需要两位玩家轮流" % level_id)
	if not bool(level.get("coop", false)) and turn_seen.size() != 1:
		return _invalid("%s 的单人关卡只需要一位玩家" % level_id)
	for key in ["title", "hint", "narration", "explanation"]:
		if str(level.get(key, "")).strip_edges().is_empty():
			return _invalid("%s 缺少 %s" % [level_id, key])
	var simulation := simulate_solution(level)
	if not bool(simulation.get("ok", false)):
		return _invalid("%s 的作者解法无法完成：%s" % [level_id, str(simulation.get("message", "校验失败"))])
	var completed_at_start := true
	for box in boxes_seen:
		if not goals_seen.has(box):
			completed_at_start = false
			break
	if completed_at_start:
		return _invalid("%s 一开始就已经完成，没有可玩的步骤" % level_id)
	return {"ok": true, "message": "", "simulation": simulation}


static func simulate_solution(level: Dictionary) -> Dictionary:
	var width_value := _strict_int(level.get("width", null))
	var height_value := _strict_int(level.get("height", null))
	var walls := _walls_set(level.get("walls", []))
	var goals := _goals_set(level.get("goals", []))
	var boxes: Array = _boxes_from(level.get("boxes", []))
	var workers := _workers_from_level(level, bool(level.get("coop", false)))
	if workers.is_empty():
		return {"ok": false, "message": "工人位置不正确"}
	var coop := bool(level.get("coop", false))
	var order_value: Variant = level.get("turnOrder", [0])
	var turn := int(order_value[0]) if order_value is Array and not order_value.is_empty() else 0
	var solution_value: Variant = level.get("solution", [])
	if not solution_value is Array:
		return {"ok": false, "message": "作者解法不是数组"}
	for index in solution_value.size():
		var step := _normalize_solution_step(solution_value[index], turn)
		if step.is_empty():
			return {"ok": false, "message": "第 %s 步座位或方向不正确" % (index + 1)}
		var seat := int(step.seat)
		if seat < 0 or seat >= workers.size():
			return {"ok": false, "message": "第 %s 步座位不存在" % (index + 1)}
		if coop and seat != turn:
			return {"ok": false, "message": "第 %s 步没有按顺序换手" % (index + 1)}
		var direction := str(step.direction)
		if not DIRECTIONS.has(direction):
			return {"ok": false, "message": "第 %s 步方向不正确" % (index + 1)}
		var player := Vector2i(workers[seat])
		var target := player + _direction(direction)
		if not _inside(target, width_value, height_value) or walls.has(_cell_key(target)):
			return {"ok": false, "message": "第 %s 步撞墙" % (index + 1)}
		for other_seat in workers.size():
			if other_seat != seat and target == Vector2i(workers[other_seat]):
				return {"ok": false, "message": "第 %s 步和另一位工人重叠" % (index + 1)}
		var box_index := _box_index_at(boxes, target)
		if box_index >= 0:
			var beyond := target + _direction(direction)
			if not _inside(beyond, width_value, height_value) or walls.has(_cell_key(beyond)) or _box_index_at(boxes, beyond) >= 0:
				return {"ok": false, "message": "第 %s 步木箱无法推动" % (index + 1)}
			for other_seat in workers.size():
				if other_seat != seat and beyond == Vector2i(workers[other_seat]):
					return {"ok": false, "message": "第 %s 步木箱会撞到另一位工人" % (index + 1)}
			boxes[box_index] = beyond
		workers[seat] = target
		turn = 1 - seat if coop else 0
	if boxes.size() != goals.size():
		return {"ok": false, "message": "木箱与目标数量不一致"}
	for box in boxes:
		if not goals.has(_cell_key(box)):
			return {"ok": false, "message": "作者解法结束后仍有木箱没有归位"}
	return {
		"ok": true,
		"moves": solution_value.size(),
		"workers": _cell_dicts(workers),
		"turn": turn,
		"boxes": boxes,
	}


static func _invalid(message: String) -> Dictionary:
	return {"ok": false, "message": message}


static func _strict_int(value: Variant) -> int:
	if not (value is int or value is float):
		return INVALID_INT
	if not is_finite(float(value)) or not is_equal_approx(float(value), float(int(value))):
		return INVALID_INT
	return int(value)


static func _strict_int_is(value: Variant, expected: int) -> bool:
	var parsed := _strict_int(value)
	return parsed != INVALID_INT and parsed == expected


static func _integer(value: Variant) -> int:
	if value is int:
		return int(value)
	if value is float and is_finite(float(value)):
		return int(value)
	return 0


static func _cell(value: Variant) -> Vector2i:
	if not value is Dictionary:
		return Vector2i(-9999, -9999)
	return Vector2i(_integer(value.get("x", -9999)), _integer(value.get("y", -9999)))


static func _cell_dictionary(cell: Vector2i) -> Dictionary:
	return {"x": cell.x, "y": cell.y}


static func _cell_dicts(cells: Array) -> Array:
	var result: Array = []
	for value in cells:
		result.append(_cell_dictionary(Vector2i(value)))
	return result


static func _cell_list_from_dicts(value: Variant) -> Array:
	var result: Array = []
	if not value is Array:
		return result
	for raw in value:
		if raw is Vector2i:
			result.append(raw)
		elif raw is Dictionary:
			var cell := _cell(raw)
			if cell.x > -9000 and cell.y > -9000:
				result.append(cell)
	return result


static func _workers_from_level(level: Dictionary, coop: bool) -> Array:
	var workers: Array = []
	var workers_value: Variant = level.get("workers", [])
	if workers_value is Array and not workers_value.is_empty():
		workers = _cell_list_from_dicts(workers_value)
	if workers.is_empty():
		var player_value: Variant = level.get("player", {})
		if player_value is Dictionary:
			workers = [_cell(player_value)]
	if coop and workers.size() >= 2:
		return workers.slice(0, MAX_WORKERS)
	if not coop and not workers.is_empty():
		return workers.slice(0, 1)
	return workers


static func _normalize_solution_step(value: Variant, current_turn: int) -> Dictionary:
	if value is String:
		var direction := str(value)
		if not DIRECTIONS.has(direction):
			return {}
		return {"seat": current_turn, "direction": direction}
	if not value is Dictionary:
		return {}
	var source: Dictionary = value
	var seat := _strict_int(source.get("seat", current_turn))
	var direction := str(source.get("direction", ""))
	if seat < 0 or seat >= MAX_WORKERS or not DIRECTIONS.has(direction):
		return {}
	return {"seat": seat, "direction": direction}


static func _cell_key(cell: Vector2i) -> String:
	return "%s:%s" % [cell.x, cell.y]


static func _cell_from_key(value: String) -> Vector2i:
	var pieces := value.split(":")
	if pieces.size() != 2:
		return Vector2i(-9999, -9999)
	return Vector2i(int(pieces[0]), int(pieces[1]))


static func _inside(cell: Vector2i, width_value: int, height_value: int) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < width_value and cell.y < height_value


static func _direction(direction: String) -> Vector2i:
	return DIRECTION_VECTORS.get(direction, Vector2i.ZERO)


static func _walls_set(value: Variant) -> Dictionary:
	var walls := {}
	if not value is Array:
		return walls
	for raw in value:
		if raw is Dictionary:
			walls[_cell_key(_cell(raw))] = true
	return walls


static func _goals_set(value: Variant) -> Dictionary:
	var goals := {}
	if not value is Array:
		return goals
	for raw in value:
		if raw is Dictionary:
			goals[_cell_key(_cell(raw))] = true
	return goals


static func _boxes_from(value: Variant) -> Array:
	if not value is Array:
		return []
	var boxes: Array = value
	return _normalized_boxes(boxes)


static func _box_dicts(boxes: Array) -> Array:
	var result: Array = []
	for box in _normalized_boxes(boxes):
		result.append(_cell_dictionary(Vector2i(box)))
	return result


static func _normalized_boxes(value: Array) -> Array:
	var boxes: Array = []
	for raw in value:
		if raw is Vector2i:
			boxes.append(raw)
		elif raw is Dictionary:
			boxes.append(_cell(raw))
	boxes.sort_custom(func(first: Vector2i, second: Vector2i):
		return first.y < second.y or (first.y == second.y and first.x < second.x)
	)
	return boxes


static func _box_index_at(boxes: Array, cell: Vector2i) -> int:
	for index in boxes.size():
		if Vector2i(boxes[index]) == cell:
			return index
	return -1


func _is_wall(cell: Vector2i) -> bool:
	if not _inside(cell, width(), height()):
		return true
	return _walls_set(level_definition.get("walls", [])).has(_cell_key(cell))


func _workers_from_state() -> Array:
	var workers := _cell_list_from_dicts(state.get("workerPositions", []))
	if workers.is_empty():
		var player_value: Variant = state.get("player", {})
		if player_value is Dictionary:
			workers = [_cell(player_value)]
	return workers


func _active_worker_cell(workers: Array = []) -> Vector2i:
	var values: Array = workers if not workers.is_empty() else _workers_from_state()
	if values.is_empty():
		return Vector2i(-9999, -9999)
	var index := current_player_index()
	return Vector2i(values[clampi(index, 0, values.size() - 1)])


func _valid_state_geometry(workers: Array, boxes: Array) -> bool:
	if boxes.size() != goal_count():
		return false
	if workers.is_empty() or workers.size() > MAX_WORKERS:
		return false
	var walls := _walls_set(level_definition.get("walls", []))
	var seen_workers := {}
	for worker_value in workers:
		var worker := Vector2i(worker_value)
		if not _inside(worker, width(), height()) or walls.has(_cell_key(worker)):
			return false
		if seen_workers.has(_cell_key(worker)):
			return false
		seen_workers[_cell_key(worker)] = true
	var seen := {}
	for box in boxes:
		if not box is Vector2i or not _inside(box, width(), height()):
			return false
		var key := _cell_key(box)
		if walls.has(key) or seen.has(key) or seen_workers.has(key):
			return false
		seen[key] = true
	if seen.size() != goal_count():
		return false
	return true


func _push_history() -> void:
	var history: Array = state.get("history", [])
	history.append({
		"player": state.get("player", {}).duplicate(true),
		"workerPositions": state.get("workerPositions", []).duplicate(true),
		"boxes": state.get("boxes", []).duplicate(true),
		"turn": int(state.get("turn", 0)),
		"moves": int(state.get("moves", 0)),
		"pushes": int(state.get("pushes", 0)),
		"lastMove": str(state.get("lastMove", "")),
	})
	while history.size() > MAX_HISTORY:
		history.pop_front()
	state.history = history


func _advance_turn() -> void:
	var players_value: Variant = state.get("players", [])
	var player_count: int = players_value.size() if players_value is Array else 1
	if is_cooperative() and player_count >= 2:
		var order := _turn_order()
		var current_index := order.find(int(state.get("turn", 0)))
		if current_index < 0:
			current_index = -1
		state.turn = int(order[(current_index + 1) % order.size()])
	else:
		state.turn = 0


func _turn_order() -> Array:
	var value: Variant = level_definition.get("turnOrder", [0])
	var result: Array = []
	if value is Array:
		for raw in value:
			var turn := _strict_int(raw)
			if turn in [0, 1] and not (turn in result):
				result.append(turn)
	if result.is_empty():
		result.append(0)
	return result


func _stuck_cell_keys(boxes: Array, workers: Array = []) -> Array:
	var goals := _goals_set(level_definition.get("goals", []))
	var walls := _walls_set(level_definition.get("walls", []))
	var result: Array = []
	var normalized_boxes := _boxes_from(boxes)
	for box in normalized_boxes:
		var cell := Vector2i(box)
		if goals.has(_cell_key(cell)):
			continue
		var up := not _inside(cell + Vector2i(0, -1), width(), height()) or walls.has(_cell_key(cell + Vector2i(0, -1)))
		var down := not _inside(cell + Vector2i(0, 1), width(), height()) or walls.has(_cell_key(cell + Vector2i(0, 1)))
		var left := not _inside(cell + Vector2i(-1, 0), width(), height()) or walls.has(_cell_key(cell + Vector2i(-1, 0)))
		var right := not _inside(cell + Vector2i(1, 0), width(), height()) or walls.has(_cell_key(cell + Vector2i(1, 0)))
		if (up and left) or (up and right) or (down and left) or (down and right):
			result.append(_cell_key(cell))
	if result.is_empty() and not _any_box_pushable(normalized_boxes, workers):
		for box in normalized_boxes:
			if not goals.has(_cell_key(Vector2i(box))):
				result.append(_cell_key(Vector2i(box)))
	result.sort()
	return result


func _any_box_pushable(boxes: Array, workers: Array) -> bool:
	if boxes.is_empty():
		return false
	var worker_values: Array = workers if not workers.is_empty() else _workers_from_state()
	if worker_values.is_empty():
		return true
	var walls := _walls_set(level_definition.get("walls", []))
	var box_keys := {}
	for box in boxes:
		box_keys[_cell_key(Vector2i(box))] = true
	var reachable := {}
	for worker_value in worker_values:
		var queue: Array[Vector2i] = [Vector2i(worker_value)]
		var cursor := 0
		while cursor < queue.size():
			var cell := queue[cursor]
			cursor += 1
			var cell_key := _cell_key(cell)
			if reachable.has(cell_key):
				continue
			reachable[cell_key] = true
			for direction in DIRECTIONS:
				var next := cell + _direction(str(direction))
				if not _inside(next, width(), height()):
					continue
				var next_key := _cell_key(next)
				if walls.has(next_key) or box_keys.has(next_key) or reachable.has(next_key):
					continue
				queue.append(next)
	for box in boxes:
		var cell := Vector2i(box)
		for direction in DIRECTIONS:
			var vector := _direction(str(direction))
			var stand := cell - vector
			var beyond := cell + vector
			if not _inside(stand, width(), height()) or not _inside(beyond, width(), height()):
				continue
			if walls.has(_cell_key(stand)) or box_keys.has(_cell_key(stand)):
				continue
			if walls.has(_cell_key(beyond)) or box_keys.has(_cell_key(beyond)):
				continue
			if reachable.has(_cell_key(stand)):
				return true
	return false


func boxes_complete(boxes: Array) -> bool:
	var goals := _goals_set(level_definition.get("goals", []))
	if boxes.size() != goals.size() or boxes.is_empty():
		return false
	for box in boxes:
		if not goals.has(_cell_key(Vector2i(box))):
			return false
	return true


func _next_solution_direction() -> Dictionary:
	var solution_value: Variant = level_definition.get("solution", [])
	if not solution_value is Array:
		return {}
	var coop := is_cooperative()
	var workers := _workers_from_level(level_definition, coop)
	var boxes: Array = _boxes_from(level_definition.get("boxes", []))
	var current_boxes: Array = _boxes_from(state.get("boxes", []))
	var current_workers := _workers_from_state()
	var current_turn := current_player_index()
	var current_key := _state_key(current_workers, current_boxes, current_turn)
	var turn_value: Variant = level_definition.get("turnOrder", [0])
	var turn := int(turn_value[0]) if turn_value is Array and not turn_value.is_empty() else 0
	for index in solution_value.size():
		var step := _normalize_solution_step(solution_value[index], turn)
		if step.is_empty():
			return {}
		var seat := int(step.seat)
		if _state_key(workers, boxes, turn) == current_key and (not coop or seat == current_turn):
			return step
		var direction := str(step.direction)
		var player := Vector2i(workers[seat])
		var target := player + _direction(direction)
		if not _inside(target, width(), height()) or _is_wall(target):
			return {}
		for other_seat in workers.size():
			if other_seat != seat and target == Vector2i(workers[other_seat]):
				return {}
		var box_index := _box_index_at(boxes, target)
		if box_index >= 0:
			var beyond := target + _direction(direction)
			if not _inside(beyond, width(), height()) or _is_wall(beyond) or _box_index_at(boxes, beyond) >= 0:
				return {}
			for other_seat in workers.size():
				if other_seat != seat and beyond == Vector2i(workers[other_seat]):
					return {}
			boxes[box_index] = beyond
		workers[seat] = target
		turn = 1 - seat if coop else 0
	return {}


static func _state_key(workers: Array, boxes: Array, turn: int) -> String:
	var keys: Array = []
	for box in boxes:
		keys.append(_cell_key(Vector2i(box)))
	keys.sort()
	var worker_keys: Array = []
	for worker in workers:
		worker_keys.append(_cell_key(Vector2i(worker)))
	return "%s|%s|%s" % [";".join(PackedStringArray(worker_keys)), turn, "|".join(PackedStringArray(keys))]
