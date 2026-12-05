class_name SnakeRules
extends GameSession

const VERSION := 2
const MODE := "arcade"
const DIRECTIONS := ["up", "down", "left", "right"]
const VECTORS := {
	"up": Vector2i(0, -1),
	"down": Vector2i(0, 1),
	"left": Vector2i(-1, 0),
	"right": Vector2i(1, 0),
}

var config: Dictionary = {}


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var content_value: Variant = context.get("content", {})
	var content: Dictionary = content_value if content_value is Dictionary else {}
	config = _make_config(content, str(context.get("difficulty", "normal")))
	var width := int(config.get("width", 22))
	var height := int(config.get("height", 14))
	var center := Vector2i(width / 2, height / 2)
	state.merge({
		"snakeVersion": VERSION,
		"gameId": "snake",
		"modeId": MODE,
		"phase": "ready",
		"width": width,
		"height": height,
		"body": [
			{"x": center.x, "y": center.y},
			{"x": center.x - 1, "y": center.y},
			{"x": center.x - 2, "y": center.y},
		],
		"direction": "right",
		"pendingDirection": "right",
		"turnQueue": [],
		"obstacles": [],
		"food": {},
		"score": 0,
		"elapsed": 0.0,
		"foodEaten": 0,
		"stepSeconds": float(config.get("stepSeconds", 0.14)),
		"moveClock": 0.0,
		"difficulty": str(context.get("difficulty", "normal")),
		"config": config,
		"reason": "",
		"reported": false,
		"winner": -1,
		"wave": 1,
		"stage": 1,
		"waveFood": 0,
		"waveTarget": 6,
		"specialFood": {},
		"shields": 2,
		"rescues": 0,
	}, true)
	_spawn_food()
	_sync_rng_state()
	return state


func handle_input(action: Dictionary) -> Dictionary:
	match str(action.get("type", "")):
		"start":
			return start_run()
		"turn":
			return turn(str(action.get("direction", "")))
	return {"ok": false, "changed": false, "message": "请选择一个方向"}


func start_run() -> Dictionary:
	if str(state.get("phase", "")) != "ready":
		return {"ok": false, "changed": false, "message": "这一局已经开始啦"}
	state.phase = "playing"
	state.elapsed = 0.0
	state.moveClock = 0.0
	return {"ok": true, "changed": true, "started": true}


func turn(direction: String) -> Dictionary:
	if not direction in DIRECTIONS:
		return {"ok": false, "changed": false, "message": "请选择一个方向"}
	if str(state.get("phase", "")) == "ready":
		start_run()
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一局已经结束啦"}
	var queue: Array = state.get("turnQueue", [])
	if queue.size() >= 2:
		return {"ok": true, "changed": false, "message": "已经记住接下来的两次转向啦"}
	var current := str(queue.back()) if not queue.is_empty() else str(state.get("direction", "right"))
	if _opposite(current, direction):
		return {"ok": true, "changed": false, "message": "小蛇不能直接掉头"}
	queue.append(direction)
	state.turnQueue = queue
	state.pendingDirection = direction
	return {"ok": true, "changed": true, "direction": direction}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing":
		return false
	var step := clampf(delta, 0.0, 0.12)
	if step <= 0.0:
		return false
	state.elapsed = float(state.get("elapsed", 0.0)) + step
	state.moveClock = float(state.get("moveClock", 0.0)) + step
	var step_seconds := maxf(0.055, float(state.get("stepSeconds", 0.14)))
	var steps := 0
	while float(state.moveClock) >= step_seconds and steps < 6:
		state.moveClock = float(state.moveClock) - step_seconds
		_step()
		steps += 1
		if str(state.get("phase", "")) != "playing":
			break
	return true


func width() -> int:
	return int(state.get("width", 22))


func height() -> int:
	return int(state.get("height", 14))


func body_cells() -> Array:
	var result: Array = []
	for raw in state.get("body", []):
		if raw is Dictionary:
			result.append(Vector2i(int(raw.get("x", 0)), int(raw.get("y", 0))))
	return result


func restore(value: Dictionary) -> bool:
	if not super.restore(value):
		return false
	var saved_config: Variant = state.get("config", {})
	config = saved_config if saved_config is Dictionary else {}
	var phase := str(state.get("phase", ""))
	if not phase in ["ready", "playing", "result"]:
		return _reject_restore()
	var body_value: Variant = state.get("body", null)
	if not body_value is Array or (body_value as Array).size() < 3:
		return _reject_restore()
	var seen := {}
	for raw in body_value:
		if not raw is Dictionary:
			return _reject_restore()
		var cell: Dictionary = raw
		var point := Vector2i(int(cell.get("x", -1)), int(cell.get("y", -1)))
		if point.x < 0 or point.y < 0 or point.x >= width() or point.y >= height():
			return _reject_restore()
		var key := "%s:%s" % [point.x, point.y]
		if seen.has(key):
			return _reject_restore()
		seen[key] = true
	var food_value: Variant = state.get("food", null)
	if not food_value is Dictionary or (food_value as Dictionary).is_empty():
		return _reject_restore()
	var direction := str(state.get("direction", "right"))
	var pending := str(state.get("pendingDirection", direction))
	if not direction in DIRECTIONS or not pending in DIRECTIONS:
		return _reject_restore()
	if str(state.get("phase", "")) == "result" and str(state.get("reason", "")).is_empty():
		state.reason = "小蛇这一局结束啦"
	return true


func result() -> Dictionary:
	if str(state.get("phase", "")) != "result":
		return {}
	return {
		"score": int(state.get("score", 0)),
		"elapsed": float(state.get("elapsed", 0.0)),
		"foodEaten": int(state.get("foodEaten", 0)),
		"length": (state.get("body", []) as Array).size(),
		"reason": str(state.get("reason", "小蛇撞到了")),
	}


func _step() -> void:
	var queue: Array = state.get("turnQueue", [])
	if not queue.is_empty():
		state.direction = str(queue.pop_front())
	state.turnQueue = queue
	var body: Array = state.get("body", []).duplicate(true)
	if body.is_empty():
		_finish("小蛇迷路了")
		return
	var head: Dictionary = body[0]
	var vector: Vector2i = VECTORS.get(str(state.get("direction", "right")), Vector2i.RIGHT)
	var next := Vector2i(int(head.x), int(head.y)) + vector
	if next.x < 0 or next.y < 0 or next.x >= width() or next.y >= height():
		if _rescue_snake(next):
			return
		_finish("小蛇撞到了花园边缘")
		return
	if _obstacle_at(next):
		if _rescue_snake(next):
			return
		_finish("小蛇碰到了花园里的树桩")
		return
	var food_value: Variant = state.get("food", {})
	var food: Dictionary = food_value if food_value is Dictionary else {}
	var food_cell := Vector2i(int(food.get("x", -1)), int(food.get("y", -1)))
	var eating := next == food_cell
	var special := str(food.get("kind", "normal")) != "normal"
	var occupied := {}
	for index in body.size():
		var cell: Dictionary = body[index]
		if index == body.size() - 1 and not eating:
			continue
		occupied["%s:%s" % [int(cell.x), int(cell.y)]] = true
	if occupied.has("%s:%s" % [next.x, next.y]):
		if _rescue_snake(next):
			return
		_finish("小蛇碰到了自己")
		return
	body.push_front({"x": next.x, "y": next.y})
	if eating:
		state.foodEaten = int(state.get("foodEaten", 0)) + 1
		state.waveFood = int(state.get("waveFood", 0)) + 1
		var points := _food_score()
		if special:
			match str(food.get("kind", "")):
				"golden":
					points *= 2
				"time":
					state.stepSeconds = minf(0.20, float(state.stepSeconds) + 0.03)
				"long":
					body.append({"x": next.x, "y": next.y})
		state.score = int(state.get("score", 0)) + points
		state.events = (state.get("events", []) as Array) + [{
			"type": "eat",
			"x": next.x,
			"y": next.y,
			"kind": str(food.get("kind", "normal")),
			"points": points,
			"combo": int(state.get("foodEaten", 0)),
		}]
		state.specialFood = {}
		if int(state.get("waveFood", 0)) >= int(state.get("waveTarget", 6)):
			state.wave = int(state.get("wave", 1)) + 1
			state.stage = 1 + int((int(state.wave) - 1) / 3)
			state.waveFood = 0
			state.waveTarget = int(state.get("waveTarget", 6)) + 2
			state.score = int(state.get("score", 0)) + 80 + int(state.wave) * 20
			state.stepSeconds = maxf(float(config.get("minStepSeconds", 0.06)), float(state.stepSeconds) - 0.01)
			if int(state.wave) % 4 == 0 and int(state.shields) < int(config.get("maxShields", 3)):
				state.shields = int(state.shields) + 1
			state.events = (state.get("events", []) as Array) + [{"type": "wave", "wave": int(state.wave), "stage": int(state.stage), "shields": int(state.shields)}]
			_apply_obstacles()
		_spawn_food()
	else:
		body.pop_back()
	state.body = body
	state.stepSeconds = maxf(
		float(config.get("minStepSeconds", 0.060)),
		float(config.get("stepSeconds", 0.14)) - float(state.get("foodEaten", 0)) * 0.0028
	)
	state.moveClock = 0.0
	_sync_rng_state()


func _food_score() -> int:
	return int(config.get("foodScore", 10)) + (int(state.get("foodEaten", 0)) / 5) * 2


func _rescue_snake(next: Vector2i) -> bool:
	if int(state.get("shields", 0)) <= 0:
		return false
	state.shields = int(state.shields) - 1
	state.rescues = int(state.get("rescues", 0)) + 1
	var body: Array = state.get("body", [])
	var head: Dictionary = body[0].duplicate(true)
	head.x = clampi(next.x, 1, width() - 2)
	head.y = clampi(next.y, 1, height() - 2)
	body[0] = head
	state.body = body
	state.pendingDirection = str(state.get("direction", "right"))
	state.moveClock = 0.0
	state.events = (state.get("events", []) as Array) + [{"type": "shield", "shields": int(state.shields), "rescues": int(state.rescues), "x": next.x, "y": next.y}]
	return true


func _spawn_food() -> void:
	var occupied := {}
	for raw in state.get("body", []):
		if raw is Dictionary:
			occupied["%s:%s" % [int(raw.get("x", -1)), int(raw.get("y", -1))]] = true
	for raw in state.get("obstacles", []):
		if raw is Dictionary:
			occupied["%s:%s" % [int(raw.get("x", -1)), int(raw.get("y", -1))]] = true
	var candidates: Array = []
	for y in height():
		for x in width():
			if not occupied.has("%s:%s" % [x, y]):
				candidates.append(Vector2i(x, y))
	if candidates.is_empty():
		_finish("花园里没有空位啦")
		return
	var chosen: Vector2i = candidates[random.generator.randi_range(0, candidates.size() - 1)]
	var kind := "normal"
	var roll := random.generator.randf()
	if roll < 0.08:
		kind = "golden"
	elif roll < 0.14:
		kind = "time"
	elif roll < 0.18:
		kind = "long"
	state.food = {"x": chosen.x, "y": chosen.y, "kind": kind}


func _finish(reason: String) -> void:
	if str(state.get("phase", "")) == "result":
		return
	state.phase = "result"
	state.reason = reason
	state.winner = -1
	state.events = (state.get("events", []) as Array) + [{"type": "finished", "reason": reason}]


func _obstacle_at(point: Vector2i) -> bool:
	for raw in state.get("obstacles", []):
		if raw is Dictionary and int(raw.get("x", -1)) == point.x and int(raw.get("y", -1)) == point.y:
			return true
	return false


func _apply_obstacles() -> void:
	var layouts: Array = config.get("obstacleLayouts", [])
	if layouts.is_empty():
		state.obstacles = []
		return
	var layout: Dictionary = layouts[posmod(int(state.get("stage", 1)) - 1, layouts.size())]
	var obstacles: Array = []
	for raw in layout.get("cells", []):
		if not raw is Dictionary:
			continue
		var point := Vector2i(int(raw.get("x", -1)), int(raw.get("y", -1)))
		if point.x <= 1 or point.y <= 1 or point.x >= width() - 2 or point.y >= height() - 2:
			continue
		obstacles.append({"x": point.x, "y": point.y})
	state.obstacles = obstacles


func drain_events() -> Array:
	var value: Array = state.get("events", []).duplicate(true)
	state.events = []
	return value


func _opposite(first: String, second: String) -> bool:
	return (
		(first == "up" and second == "down")
		or (first == "down" and second == "up")
		or (first == "left" and second == "right")
		or (first == "right" and second == "left")
	)


func _make_config(content: Dictionary, difficulty: String) -> Dictionary:
	var source_value: Variant = content.get("config", {})
	var source: Dictionary = source_value if source_value is Dictionary else {}
	var speed := float(source.get("stepSeconds", 0.14))
	match difficulty:
		"easy":
			speed = 0.19
		"challenge":
			speed = 0.105
	speed = float(GameTuning.value("snake", difficulty, "stepSeconds", speed))
	return {
		"width": clampi(int(source.get("width", 22)), 12, 30),
		"height": clampi(int(source.get("height", 14)), 10, 20),
		"stepSeconds": clampf(speed, 0.05, 0.30),
		"minStepSeconds": clampf(float(GameTuning.value("snake", difficulty, "minStepSeconds", source.get("minStepSeconds", 0.060))), 0.04, 0.14),
		"foodScore": maxi(1, int(source.get("foodScore", 10))),
		"obstacleLayouts": source.get("obstacleLayouts", []),
		"maxShields": clampi(int(_difficulty_value(source, difficulty, "maxShields", 3)), 1, 5),
	}


func _difficulty_value(source: Dictionary, difficulty: String, key: String, fallback: Variant) -> Variant:
	var table_value: Variant = source.get("difficulty", {})
	if not table_value is Dictionary:
		return source.get(key, fallback)
	var table: Dictionary = table_value
	var values: Variant = table.get(difficulty, {})
	if values is Dictionary:
		return values.get(key, source.get(key, fallback))
	return source.get(key, fallback)


func _sync_rng_state() -> void:
	state.rngState = str(random.generator.state)


func _reject_restore() -> bool:
	state = {}
	return false
