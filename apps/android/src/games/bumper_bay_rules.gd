class_name BumperBayRules
extends GameSession

const VERSION := 1
const MODE := "classic"
const MAX_EVENTS := 48
const MAX_FRAME_STEPS := 12
const ARENA_CENTER := Vector2(0.5, 0.5)
const ARENA_RADIUS := 0.43
const CAR_RADIUS := 0.058

var _accumulator := 0.0
var _arenas: Array = []


static func validate_catalog(value: Variant) -> Dictionary:
	var issues: Array[String] = []
	if not value is Dictionary:
		return {"ok": false, "issues": ["bumper_bay.json 必须是对象"], "arenas": []}
	if int(value.get("version", 0)) != VERSION:
		issues.append("内容版本必须为 %s" % VERSION)
	var arenas_value: Variant = value.get("arenas", [])
	if not arenas_value is Array or arenas_value.is_empty():
		issues.append("arenas 不能为空")
		return {"ok": false, "issues": issues, "arenas": []}
	var arenas: Array = []
	var seen := {}
	for raw in arenas_value:
		if not raw is Dictionary:
			issues.append("arena 必须是对象")
			continue
		var arena: Dictionary = raw
		var identifier := str(arena.get("id", "")).strip_edges()
		if identifier.is_empty() or seen.has(identifier):
			issues.append("arena.id 必须非空且唯一")
			continue
		seen[identifier] = true
		var targets_value: Variant = arena.get("targets", [])
		if not targets_value is Array or targets_value.size() < 3:
			issues.append("%s 至少需要 3 个固定目标" % identifier)
			continue
		var targets: Array = []
		for target_value in targets_value:
			if not target_value is Dictionary:
				issues.append("%s 的 target 必须是对象" % identifier)
				continue
			var target: Dictionary = target_value
			var x := float(target.get("x", 0.5))
			var y := float(target.get("y", 0.5))
			if x < 0.12 or x > 0.88 or y < 0.12 or y > 0.88:
				issues.append("%s 的目标坐标越界" % identifier)
				continue
			targets.append({
				"x": x,
				"y": y,
				"orbit": clampf(float(target.get("orbit", 0.02)), 0.0, 0.08),
				"phase": clampf(float(target.get("phase", 0.0)), 0.0, TAU),
			})
		arenas.append({
			"id": identifier,
			"title": str(arena.get("title", "海湾碰碰场")),
			"band": str(arena.get("band", "normal")),
			"timeSeconds": clampf(float(arena.get("timeSeconds", 45.0)), 20.0, 120.0),
			"targetSpeed": clampf(float(arena.get("targetSpeed", 1.2)), 0.2, 3.0),
			"targets": targets,
			"acceleration": clampf(float(arena.get("acceleration", 1.65)), 0.8, 3.0),
			"maxSpeed": clampf(float(arena.get("maxSpeed", 0.52)), 0.25, 0.9),
			"dashCost": clampf(float(arena.get("dashCooldown", 1.25)), 0.5, 3.0),
		})
	return {"ok": issues.is_empty(), "issues": issues, "arenas": arenas}


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var validation := validate_catalog(context.get("content", {}))
	_arenas = validation.get("arenas", []) if validation.get("arenas") is Array else []
	var arena := _select_arena(str(context.get("difficulty", "normal")))
	_accumulator = 0.0
	if arena.is_empty() or players_count() < 1 or players_count() > 2:
		state.merge({
			"bumperVersion": VERSION,
			"gameId": "bumper_bay",
			"modeId": MODE,
			"phase": "empty",
			"reason": "碰碰海湾内容没有准备好",
			"events": [],
			"reported": false,
		}, true)
		return state
	var player_count := players_count()
	var cars: Array = []
	for seat in player_count:
		cars.append({
			"seat": seat,
			"x": 0.30 if seat == 0 else 0.70,
			"y": 0.72 if seat == 0 else 0.28,
			"vx": 0.0,
			"vy": 0.0,
			"targetX": 0.30 if seat == 0 else 0.70,
			"targetY": 0.72 if seat == 0 else 0.28,
			"dashReady": 0.0,
			"radius": CAR_RADIUS,
			"bumps": 0,
		})
	var targets: Array = []
	if player_count == 1:
		for index in arena.targets.size():
			var target: Dictionary = arena.targets[index].duplicate(true)
			target.id = index
			target.taken = false
			targets.append(target)
	state.merge({
		"bumperVersion": VERSION,
		"gameId": "bumper_bay",
		"modeId": MODE,
		"phase": "playing",
		"arena": arena,
		"arenaIndex": maxi(0, _arenas.find(arena)),
		"cars": cars,
		"targets": targets,
		"targetTotal": targets.size(),
		"targetsHit": 0,
		"score": 0,
		"combo": 0,
		"bestCombo": 0,
		"wins": [0, 0],
		"round": 1,
		"bumps": 0,
		"roundOver": false,
		"roundTimer": 0.0,
		"elapsed": 0.0,
		"timeLeft": float(arena.timeSeconds),
		"physicsAccumulator": 0.0,
		"events": [],
		"reported": false,
		"success": false,
		"winner": -1,
		"reason": "",
		"difficulty": str(context.get("difficulty", "normal")),
	}, true)
	if player_count == 1:
		_add_event({"type": "start", "x": 0.5, "y": 0.5})
	else:
		_add_event({"type": "round_start", "round": 1})
	return state


func players_count() -> int:
	var value: Variant = state.get("players", [])
	return value.size() if value is Array else 0


func cancel_inputs() -> void:
	var cars_value: Variant = state.get("cars", [])
	if not cars_value is Array:
		return
	var cars: Array = cars_value
	for index in cars.size():
		if not cars[index] is Dictionary:
			continue
		var car: Dictionary = cars[index]
		car.targetX = float(car.get("x", 0.5))
		car.targetY = float(car.get("y", 0.5))
		car.vx = 0.0
		car.vy = 0.0
		cars[index] = car
	state.cars = cars


func handle_input(action: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "message": "这一局已经结束了"}
	if bool(state.get("roundOver", false)):
		return {"ok": false, "message": "下一回合马上开始"}
	var seat := clampi(int(action.get("seat", 0)), 0, maxi(0, players_count() - 1))
	var cars_value: Variant = state.get("cars", [])
	if not cars_value is Array or seat >= cars_value.size():
		return {"ok": false, "message": "找不到这辆碰碰车"}
	match str(action.get("type", "")):
		"steer":
			var x := clampf(float(action.get("x", 0.5)), 0.05, 0.95)
			var y := clampf(float(action.get("y", 0.5)), 0.05, 0.95)
			var cars: Array = cars_value
			var car: Dictionary = cars[seat]
			car.targetX = x
			car.targetY = y
			cars[seat] = car
			state.cars = cars
			return {"ok": true, "seat": seat}
		"dash":
			return _dash(seat)
	return {"ok": false, "message": "拖动碰碰车，再按冲撞按钮"}


func _dash(seat: int) -> Dictionary:
	var cars: Array = state.cars
	var car: Dictionary = cars[seat]
	if float(car.get("dashReady", 0.0)) > 0.0:
		return {"ok": false, "message": "冲撞正在回气"}
	var direction := Vector2(
		float(car.get("targetX", car.x)) - float(car.x),
		float(car.get("targetY", car.y)) - float(car.y)
	)
	if direction.length_squared() <= 0.0001:
		direction = Vector2.UP if seat == 0 else Vector2.DOWN
	direction = direction.normalized()
	car.vx = float(car.vx) + direction.x * 0.72
	car.vy = float(car.vy) + direction.y * 0.72
	car.dashReady = float(state.arena.get("dashCooldown", 1.25))
	cars[seat] = car
	state.cars = cars
	_add_event({"type": "dash", "seat": seat, "x": car.x, "y": car.y})
	return {"ok": true, "seat": seat}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing":
		return false
	var frame := clampf(delta, 0.0, 0.2)
	_accumulator += frame
	var steps := mini(MAX_FRAME_STEPS, int(floor(_accumulator * 120.0 + 0.00001)))
	_accumulator = maxf(0.0, _accumulator - float(steps) / 120.0)
	var changed := false
	for _step in steps:
		if str(state.get("phase", "")) != "playing":
			break
		_simulate(1.0 / 120.0)
		changed = true
	return changed


func _simulate(delta: float) -> void:
	var arena: Dictionary = state.arena
	state.elapsed = float(state.elapsed) + delta
	state.timeLeft = maxf(0.0, float(state.timeLeft) - delta)
	var cars: Array = state.cars
	for index in cars.size():
		var car: Dictionary = cars[index]
		car.dashReady = maxf(0.0, float(car.dashReady) - delta)
		var target := Vector2(float(car.targetX), float(car.targetY))
		var position := Vector2(float(car.x), float(car.y))
		var desired := target - position
		var acceleration := float(arena.acceleration)
		if desired.length_squared() > 0.00005:
			var direction := desired.normalized()
			car.vx = float(car.vx) + direction.x * acceleration * delta
			car.vy = float(car.vy) + direction.y * acceleration * delta
		var drag := pow(0.08, delta)
		car.vx = float(car.vx) * drag
		car.vy = float(car.vy) * drag
		var velocity := Vector2(float(car.vx), float(car.vy))
		var max_speed := float(arena.maxSpeed)
		if velocity.length() > max_speed:
			velocity = velocity.normalized() * max_speed
		car.vx = velocity.x
		car.vy = velocity.y
		car.x = float(car.x) + velocity.x * delta
		car.y = float(car.y) + velocity.y * delta
		cars[index] = car
	state.cars = cars
	if bool(state.roundOver):
		state.roundTimer = maxf(0.0, float(state.roundTimer) - delta)
		if float(state.roundTimer) <= 0.0 and int(state.winner) < 0:
			_reset_round()
		return
	if players_count() == 2:
		_resolve_car_collision()
		_check_dual_bounds()
	else:
		_move_targets(delta)
		_collect_single_targets()
		_keep_inside_arena(0)
	if float(state.timeLeft) <= 0.0:
		_finish_by_time()


func _resolve_car_collision() -> void:
	var cars: Array = state.cars
	if cars.size() < 2:
		return
	var first: Dictionary = cars[0]
	var second: Dictionary = cars[1]
	var offset := Vector2(float(second.x) - float(first.x), float(second.y) - float(first.y))
	var distance := offset.length()
	var combined := float(first.radius) + float(second.radius)
	if distance >= combined or distance <= 0.00001:
		return
	var normal := offset / distance
	var overlap := combined - distance
	first.x = float(first.x) - normal.x * overlap * 0.5
	first.y = float(first.y) - normal.y * overlap * 0.5
	second.x = float(second.x) + normal.x * overlap * 0.5
	second.y = float(second.y) + normal.y * overlap * 0.5
	var relative := Vector2(float(second.vx) - float(first.vx), float(second.vy) - float(first.vy))
	var closing := relative.dot(normal)
	if closing < 0.0:
		var impulse := -closing * 1.18 + 0.16
		first.vx = float(first.vx) - normal.x * impulse
		first.vy = float(first.vy) - normal.y * impulse
		second.vx = float(second.vx) + normal.x * impulse
		second.vy = float(second.vy) + normal.y * impulse
		first.bumps = int(first.bumps) + 1
		second.bumps = int(second.bumps) + 1
		state.bumps = int(state.bumps) + 1
		var midpoint := (Vector2(float(first.x), float(first.y)) + Vector2(float(second.x), float(second.y))) * 0.5
		_add_event({"type": "bump", "x": midpoint.x, "y": midpoint.y, "power": absf(closing)})
	cars[0] = first
	cars[1] = second
	state.cars = cars


func _check_dual_bounds() -> void:
	var cars: Array = state.cars
	var out: Array[int] = []
	var overflow: Dictionary = {}
	for index in cars.size():
		var car: Dictionary = cars[index]
		var excess := Vector2(car.x, car.y).distance_to(ARENA_CENTER) - (ARENA_RADIUS - float(car.radius) * 0.2)
		if excess > 0.0:
			out.append(index)
			overflow[index] = excess
	if out.is_empty():
		return
	if out.size() > 1 and absf(float(overflow[out[0]]) - float(overflow[out[1]])) <= 0.002:
		for car_index in out:
			_add_event({"type": "ring_out", "seat": car_index, "x": cars[car_index].x, "y": cars[car_index].y})
		state.roundOver = true
		state.roundTimer = 1.0
		return
	var loser := out[0]
	if out.size() > 1 and float(overflow[out[1]]) > float(overflow[loser]):
		loser = out[1]
	var winner := 1 - loser
	var wins: Array = state.wins
	wins[winner] = int(wins[winner]) + 1
	state.wins = wins
	var loser_car: Dictionary = cars[loser]
	_add_event({"type": "ring_out", "seat": loser, "x": loser_car.x, "y": loser_car.y})
	if int(wins[winner]) >= 2:
		state.winner = winner
		state.success = true
		state.reason = "%s 先把碰碰车推出海湾，赢下比赛" % _player_name(winner)
		state.phase = "finished"
		return
	state.roundOver = true
	state.roundTimer = 1.0


func _reset_round() -> void:
	state.round = int(state.round) + 1
	state.roundOver = false
	state.roundTimer = 0.0
	var cars: Array = state.cars
	for index in cars.size():
		var car: Dictionary = cars[index]
		car.x = 0.30 if index == 0 else 0.70
		car.y = 0.72 if index == 0 else 0.28
		car.vx = 0.0
		car.vy = 0.0
		car.targetX = car.x
		car.targetY = car.y
		car.dashReady = 0.0
		cars[index] = car
	state.cars = cars
	_add_event({"type": "round_start", "round": int(state.round)})


func _move_targets(delta: float) -> void:
	var targets: Array = state.targets
	var speed := float(state.arena.targetSpeed)
	for index in targets.size():
		var target: Dictionary = targets[index]
		if bool(target.taken):
			continue
		var angle := float(target.phase) + float(state.elapsed) * speed * (1.0 + float(index) * 0.12)
		var orbit := float(target.orbit)
		target.currentX = clampf(float(target.x) + cos(angle) * orbit, 0.08, 0.92)
		target.currentY = clampf(float(target.y) + sin(angle * 1.17) * orbit, 0.08, 0.92)
		targets[index] = target
	state.targets = targets


func _collect_single_targets() -> void:
	var cars: Array = state.cars
	var car: Dictionary = cars[0]
	var center := Vector2(float(car.x), float(car.y))
	var targets: Array = state.targets
	var collected := 0
	for index in targets.size():
		var target: Dictionary = targets[index]
		if bool(target.taken):
			continue
		var target_position := Vector2(float(target.get("currentX", target.x)), float(target.get("currentY", target.y)))
		if center.distance_to(target_position) <= CAR_RADIUS + 0.040:
			target.taken = true
			targets[index] = target
			collected += 1
			_add_event({"type": "target", "x": target_position.x, "y": target_position.y, "combo": int(state.combo) + collected})
	if collected <= 0:
		return
	state.targets = targets
	state.targetsHit = int(state.targetsHit) + collected
	state.combo = int(state.combo) + collected
	state.bestCombo = maxi(int(state.bestCombo), int(state.combo))
	state.score = int(state.score) + collected * 100 + maxi(0, int(state.combo) - 1) * 20
	if int(state.targetsHit) >= int(state.targetTotal):
		state.success = true
		state.winner = 0
		state.reason = "所有浮标都被撞亮啦"
		state.phase = "finished"
		_add_event({"type": "complete", "x": 0.5, "y": 0.5})


func _keep_inside_arena(seat: int) -> void:
	var cars: Array = state.cars
	var car: Dictionary = cars[seat]
	var position := Vector2(float(car.x), float(car.y))
	var offset := position - ARENA_CENTER
	var limit := ARENA_RADIUS - float(car.radius)
	if offset.length() <= limit:
		return
	var normal := offset.normalized() if offset.length_squared() > 0.00001 else Vector2.UP
	position = ARENA_CENTER + normal * limit
	var velocity := Vector2(float(car.vx), float(car.vy))
	var outward := velocity.dot(normal)
	if outward > 0.0:
		velocity -= normal * outward * 1.35
	car.x = position.x
	car.y = position.y
	car.vx = velocity.x
	car.vy = velocity.y
	car.targetX = position.x
	car.targetY = position.y
	cars[seat] = car
	state.cars = cars


func _finish_by_time() -> void:
	if players_count() == 1:
		state.success = false
		state.reason = "时间到，浮标还没有全部撞亮"
		state.phase = "finished"
		return
	var wins: Array = state.wins
	if int(wins[0]) == int(wins[1]):
		state.winner = -1
		state.success = false
		state.reason = "时间到，双方打成平手"
	else:
		state.winner = 0 if int(wins[0]) > int(wins[1]) else 1
		state.success = true
		state.reason = "%s 在时间结束时领先" % _player_name(int(state.winner))
	state.phase = "finished"


func _player_name(seat: int) -> String:
	var players_value: Variant = state.get("players", [])
	if players_value is Array and seat >= 0 and seat < players_value.size():
		return str(players_value[seat].get("name", "玩家一" if seat == 0 else "玩家二"))
	return "玩家一" if seat == 0 else "玩家二"


func _add_event(event: Dictionary) -> void:
	var events_value: Variant = state.get("events", [])
	var events: Array = events_value if events_value is Array else []
	events.append(event.duplicate(true))
	while events.size() > MAX_EVENTS:
		events.pop_front()
	state.events = events


func drain_events() -> Array:
	var events_value: Variant = state.get("events", [])
	var events: Array = events_value.duplicate(true) if events_value is Array else []
	state.events = []
	return events


func result() -> Dictionary:
	if str(state.get("phase", "")) != "finished":
		return {}
	return {
		"winner": int(state.get("winner", -1)),
		"success": bool(state.get("success", false)),
		"reason": str(state.get("reason", "")),
		"score": int(state.get("score", 0)),
		"targetsHit": int(state.get("targetsHit", 0)),
		"targetTotal": int(state.get("targetTotal", 0)),
		"wins": state.get("wins", [0, 0]).duplicate(),
		"bumps": int(state.get("bumps", 0)),
	}


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value.bumperVersion = VERSION
	value.physicsAccumulator = _accumulator
	value.events = []
	return value


func restore(value: Dictionary) -> bool:
	if int(value.get("bumperVersion", 0)) != VERSION or not super.restore(value):
		return false
	if not value.get("cars") is Array or value.cars.is_empty() or value.cars.size() > 2:
		return false
	if not value.get("arena") is Dictionary:
		return false
	_accumulator = clampf(float(value.get("physicsAccumulator", 0.0)), 0.0, 0.25)
	state.events = value.get("events", []) if value.get("events") is Array else []
	state.phase = str(state.get("phase", "playing"))
	state.players = value.players.duplicate(true)
	state.wins = value.get("wins", [0, 0]).duplicate()
	if state.wins.size() != 2:
		state.wins = [0, 0]
	state.roundOver = bool(state.get("roundOver", false))
	state.roundTimer = maxf(0.0, float(state.get("roundTimer", 0.0)))
	return state.phase in ["playing", "finished"]


func _select_arena(difficulty: String) -> Dictionary:
	if _arenas.is_empty():
		return {}
	for raw in _arenas:
		if raw is Dictionary and str(raw.get("band", "normal")) == difficulty:
			return raw.duplicate(true)
	return _arenas[0].duplicate(true)
