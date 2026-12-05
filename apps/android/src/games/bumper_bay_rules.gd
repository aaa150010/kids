class_name BumperBayRules
extends GameSession

const VERSION := 2
const MODE := "classic"
const MAX_EVENTS := 48
const STEP := 1.0 / 120.0
const ARENA_CENTER := Vector2(0.5, 0.5)
const ARENA_RADIUS := 0.43
const CAR_RADIUS := 0.058
const ROUND_SECONDS := 1.6

var _accumulator := 0.0
var _arenas: Array = []


static func validate_catalog(value: Variant) -> Dictionary:
	var issues: Array[String] = []
	if not value is Dictionary:
		return {"ok": false, "issues": ["bumper_bay.json 必须是对象"], "arenas": []}
	var raw_arenas: Variant = value.get("arenas", [])
	if not raw_arenas is Array or raw_arenas.is_empty():
		issues.append("arenas 不能为空")
		return {"ok": false, "issues": issues, "arenas": []}
	var arenas: Array = []
	var seen := {}
	for raw in raw_arenas:
		if not raw is Dictionary:
			issues.append("arena 必须是对象")
			continue
		var arena: Dictionary = raw
		var identifier := str(arena.get("id", "")).strip_edges()
		if identifier.is_empty() or seen.has(identifier):
			issues.append("arena.id 必须非空且唯一")
			continue
		seen[identifier] = true
		var targets: Array = []
		for raw_target in arena.get("targets", []):
			if raw_target is Dictionary:
				targets.append({
					"x": clampf(float(raw_target.get("x", 0.5)), 0.12, 0.88),
					"y": clampf(float(raw_target.get("y", 0.5)), 0.12, 0.88),
					"orbit": clampf(float(raw_target.get("orbit", 0.02)), 0.0, 0.08),
					"phase": clampf(float(raw_target.get("phase", 0.0)), 0.0, TAU),
				})
		if targets.size() < 3:
			issues.append("%s 至少需要 3 个固定目标" % identifier)
		var hazards: Array = []
		for raw_hazard in arena.get("hazards", []):
			if raw_hazard is Dictionary:
				hazards.append({
					"x": float(raw_hazard.get("x", 0.5)),
					"y": float(raw_hazard.get("y", 0.5)),
					"radius": clampf(float(raw_hazard.get("radius", 0.09)), 0.05, 0.16),
					"force": clampf(float(raw_hazard.get("force", 0.3)), 0.0, 1.0),
					"phase": float(raw_hazard.get("phase", 0.0)),
				})
		arenas.append({
			"id": identifier,
			"title": str(arena.get("title", "海湾碰碰场")),
			"band": str(arena.get("band", "normal")),
			"timeSeconds": clampf(float(arena.get("timeSeconds", 55.0)), 20.0, 120.0),
			"targetSpeed": clampf(float(arena.get("targetSpeed", 1.0)), 0.2, 3.0),
			"targets": targets,
			"hazards": hazards,
			"acceleration": clampf(float(arena.get("acceleration", 1.05)), 0.5, 2.0),
			"maxSpeed": clampf(float(arena.get("maxSpeed", 0.37)), 0.20, 0.60),
			"steerSpeed": clampf(float(arena.get("steerSpeed", 3.5)), 1.8, 6.0),
			"dashCooldown": clampf(float(arena.get("dashCooldown", 1.2)), 0.5, 3.0),
			"dashImpulse": clampf(float(arena.get("dashImpulse", 0.64)), 0.35, 0.95),
			"safeRadius": clampf(float(arena.get("safeRadius", 0.36)), 0.28, 0.40),
			"edgeSpeed": clampf(float(arena.get("edgeSpeed", 1.5)), 0.6, 2.4),
			"cpuSkill": clampf(float(arena.get("cpuSkill", 0.72)), 0.35, 1.0),
		})
	return {"ok": issues.is_empty(), "issues": issues, "arenas": arenas}


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var validation := validate_catalog(context.get("content", {}))
	_arenas = validation.get("arenas", []) if validation.get("arenas") is Array else []
	var difficulty := str(context.get("difficulty", "normal"))
	var arena := _select_arena(difficulty)
	_accumulator = 0.0
	if arena.is_empty() or players_count() < 1 or players_count() > 2:
		state.merge({"bumperVersion": VERSION, "gameId": "bumper_bay", "modeId": MODE, "phase": "empty", "reason": "碰碰海湾内容没有准备好", "events": [], "reported": false}, true)
		return state
	state.merge({
		"bumperVersion": VERSION,
		"gameId": "bumper_bay",
		"modeId": MODE,
		"phase": "playing",
		"arena": arena,
		"arenaIndex": maxi(0, _arenas.find(arena)),
		"cars": [],
		"targets": [],
		"targetTotal": 0,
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
		"difficulty": difficulty,
	}, true)
	_reset_round(false)
	_add_event({"type": "start", "x": 0.5, "y": 0.5})
	return state


func players_count() -> int:
	var value: Variant = state.get("players", [])
	return value.size() if value is Array else 0


func is_cpu(seat: int) -> bool:
	var cars: Array = state.get("cars", [])
	return seat >= 0 and seat < cars.size() and bool(cars[seat].get("cpu", false))


func cancel_inputs() -> void:
	var cars: Array = state.get("cars", [])
	for index in cars.size():
		var car: Dictionary = cars[index]
		car.throttle = 0.0
		car.charging = false
		car.charge = 0.0
		cars[index] = car
	state.cars = cars


func handle_input(action: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "message": "这一局已经结束了"}
	if bool(state.get("roundOver", false)):
		return {"ok": false, "message": "下一回合马上开始"}
	var seat := clampi(int(action.get("seat", 0)), 0, maxi(0, players_count() - 1))
	var cars: Array = state.get("cars", [])
	if seat >= cars.size() or is_cpu(seat):
		return {"ok": false, "message": "这辆车由电脑驾驶"}
	var car: Dictionary = cars[seat]
	match str(action.get("type", "")):
		"steer":
			var x := clampf(float(action.get("x", 0.5)), 0.05, 0.95)
			var y := clampf(float(action.get("y", 0.5)), 0.05, 0.95)
			var desired := Vector2(x, y) - Vector2(float(car.x), float(car.y))
			if desired.length_squared() > 0.0004:
				car.targetHeading = desired.angle()
			car.throttle = clampf(desired.length() * 9.0, 0.0, 1.0)
			car.targetX = x
			car.targetY = y
			cars[seat] = car
			state.cars = cars
			return {"ok": true, "seat": seat}
		"steer_release":
			car.throttle = 0.0
			cars[seat] = car
			state.cars = cars
			return {"ok": true, "seat": seat}
		"charge", "dash_start":
			if float(car.get("dashReady", 0.0)) > 0.0 or bool(car.get("charging", false)):
				return {"ok": false, "message": "冲撞还在回气"}
			car.charging = true
			car.charge = 0.0
			cars[seat] = car
			state.cars = cars
			return {"ok": true, "seat": seat}
		"dash", "dash_release":
			return _dash(seat, str(action.get("type", "")) == "dash_release")
		"cancel":
			car.charging = false
			car.charge = 0.0
			cars[seat] = car
			state.cars = cars
			return {"ok": true, "seat": seat}
	return {"ok": false, "message": "拖动驾驶，按住冲撞蓄力，松手冲出去"}


func _dash(seat: int, require_charge: bool = false) -> Dictionary:
	var cars: Array = state.cars
	var car: Dictionary = cars[seat]
	if float(car.get("dashReady", 0.0)) > 0.0:
		return {"ok": false, "message": "冲撞正在回气"}
	if require_charge and not bool(car.get("charging", false)):
		return {"ok": false, "changed": false}
	var charge := clampf(float(car.get("charge", 0.25)), 0.15, 1.0)
	var direction := Vector2.from_angle(float(car.get("heading", -PI * 0.5)))
	var impulse := float(state.arena.get("dashImpulse", 0.64)) * (0.55 + charge * 0.65)
	car.vx = float(car.vx) + direction.x * impulse
	car.vy = float(car.vy) + direction.y * impulse
	car.dashReady = float(state.arena.get("dashCooldown", 1.25))
	car.dashTime = 0.18 + charge * 0.18
	car.charge = 0.0
	car.charging = false
	cars[seat] = car
	state.cars = cars
	_add_event({"type": "dash", "seat": seat, "x": car.x, "y": car.y, "charge": charge})
	return {"ok": true, "seat": seat, "charge": charge}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing":
		return false
	_accumulator = minf(0.20, _accumulator + maxf(0.0, delta))
	var changed := false
	while _accumulator + 0.000001 >= STEP:
		_accumulator = maxf(0.0, _accumulator - STEP)
		_simulate(STEP)
		changed = true
		if str(state.get("phase", "")) != "playing":
			break
	return changed


func _simulate(delta: float) -> void:
	state.elapsed = float(state.elapsed) + delta
	state.timeLeft = maxf(0.0, float(state.timeLeft) - delta)
	if bool(state.roundOver):
		state.roundTimer = maxf(0.0, float(state.roundTimer) - delta)
		_drive_cars(delta)
		if float(state.roundTimer) <= 0.0 and int(state.winner) < 0:
			_reset_round()
		return
	_drive_cars(delta)
	_resolve_car_collision()
	if players_count() == 2:
		_check_dual_bounds()
	else:
		_move_targets()
		_collect_single_targets()
	if float(state.timeLeft) <= 0.0:
		_finish_by_time()


func _drive_cars(delta: float) -> void:
	var arena: Dictionary = state.arena
	var cars: Array = state.cars
	for index in cars.size():
		var car: Dictionary = cars[index]
		if bool(car.get("cpu", false)):
			_drive_cpu(index, delta)
		car.dashReady = maxf(0.0, float(car.get("dashReady", 0.0)) - delta)
		car.dashTime = maxf(0.0, float(car.get("dashTime", 0.0)) - delta)
		car.collisionCooldown = maxf(0.0, float(car.get("collisionCooldown", 0.0)) - delta)
		if bool(car.get("charging", false)):
			car.charge = minf(1.0, float(car.get("charge", 0.0)) + delta / 0.65)
		var heading := float(car.get("heading", 0.0))
		var target := float(car.get("targetHeading", heading))
		heading = rotate_toward(heading, target, float(arena.get("steerSpeed", 3.5)) * delta)
		car.heading = heading
		var direction := Vector2.from_angle(heading)
		var acceleration := float(arena.get("acceleration", 1.05)) * float(car.get("throttle", 0.0))
		acceleration *= 0.64 if bool(car.get("charging", false)) else 1.0
		var velocity := Vector2(float(car.vx), float(car.vy))
		velocity += direction * acceleration * delta
		velocity = velocity.move_toward(Vector2.ZERO, velocity.length() * 0.9 * delta)
		var max_speed := float(arena.get("maxSpeed", 0.37))
		if float(car.get("dashTime", 0.0)) > 0.0:
			max_speed *= 1.9
		velocity = velocity.limit_length(max_speed)
		var position := Vector2(float(car.x), float(car.y)) + velocity * delta
		for hazard in arena.get("hazards", []):
			if hazard is Dictionary:
				var offset := position - Vector2(float(hazard.x), float(hazard.y))
				if offset.length() < float(hazard.radius) + CAR_RADIUS:
					var force := offset.normalized() * float(hazard.get("force", 0.3)) * delta
					velocity += force + Vector2(-offset.y, offset.x).normalized() * force.length() * 0.6
		car.vx = velocity.x
		car.vy = velocity.y
		car.x = position.x
		car.y = position.y
		var distance := (position - ARENA_CENTER).length()
		car.edgeDanger = clampf((distance - float(arena.safeRadius)) / maxf(0.01, ARENA_RADIUS - float(arena.safeRadius)), 0.0, 1.0)
		if players_count() == 1:
			_keep_inside_arena(index)
		cars[index] = car
	state.cars = cars


func _drive_cpu(seat: int, _delta: float) -> void:
	var cars: Array = state.cars
	var car: Dictionary = cars[seat]
	var position := Vector2(float(car.x), float(car.y))
	var skill := float(state.arena.get("cpuSkill", 0.72))
	var destination := ARENA_CENTER
	var wants_dash := false
	if players_count() == 1:
		var closest := INF
		for target in state.get("targets", []):
			if target is Dictionary and not bool(target.get("taken", false)):
				var point := Vector2(float(target.get("currentX", target.x)), float(target.get("currentY", target.y)))
				var distance := position.distance_to(point)
				if distance < closest:
					closest = distance
					destination = point
		wants_dash = closest < 0.18
	else:
		var opponent: Dictionary = cars[1 - seat]
		var target := Vector2(float(opponent.x), float(opponent.y))
		var toward_edge := (target - ARENA_CENTER).normalized()
		destination = target + toward_edge * 0.065
		wants_dash = position.distance_to(target) < 0.22 and absf(angle_difference(float(car.heading), (target - position).angle())) < 0.40
	var edge_offset := position - ARENA_CENTER
	if edge_offset.length() > float(state.arena.safeRadius) * (0.76 + skill * 0.18):
		destination = ARENA_CENTER
	var desired := destination - position
	if desired.length_squared() > 0.0001:
		car.targetHeading = desired.angle()
		car.throttle = clampf(desired.length() * 7.0, 0.18, 0.75 + skill * 0.25)
	if wants_dash and float(car.dashReady) <= 0.0 and not bool(car.charging):
		car.charging = true
		car.charge = 0.0
	if bool(car.charging):
		if float(car.charge) >= 0.20 + (1.0 - skill) * 0.35:
			_dash(seat)
	cars[seat] = car
	state.cars = cars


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
		var impulse := -closing * 0.86 + 0.08
		first.vx = float(first.vx) - normal.x * impulse
		first.vy = float(first.vy) - normal.y * impulse
		second.vx = float(second.vx) + normal.x * impulse
		second.vy = float(second.vy) + normal.y * impulse
		if float(first.collisionCooldown) <= 0.0 and float(second.collisionCooldown) <= 0.0:
			first.collisionCooldown = 0.16
			second.collisionCooldown = 0.16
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
	for index in cars.size():
		var car: Dictionary = cars[index]
		if Vector2(float(car.x), float(car.y)).distance_to(ARENA_CENTER) > ARENA_RADIUS - CAR_RADIUS * 0.25:
			out.append(index)
	if out.is_empty():
		return
	if out.size() > 1:
		for seat in out:
			_add_event({"type": "ring_out", "seat": seat, "x": cars[seat].x, "y": cars[seat].y})
		state.roundOver = true
		state.roundTimer = ROUND_SECONDS
		return
	var loser := out[0]
	var winner := 1 - loser
	var wins: Array = state.wins
	wins[winner] = int(wins[winner]) + 1
	state.wins = wins
	_add_event({"type": "ring_out", "seat": loser, "x": cars[loser].x, "y": cars[loser].y})
	if int(wins[winner]) >= 2:
		state.winner = winner
		state.success = true
		state.reason = "%s 先把碰碰车推出海湾，赢下比赛" % _player_name(winner)
		state.phase = "finished"
		return
	state.roundOver = true
	state.roundTimer = ROUND_SECONDS


func _reset_round(announce: bool = true) -> void:
	var cars: Array = []
	for seat in players_count():
		var heading := -0.6 if seat == 0 else PI - 0.6
		cars.append({
			"seat": seat,
			"x": 0.30 if seat == 0 else 0.70,
			"y": 0.72 if seat == 0 else 0.28,
			"vx": 0.0, "vy": 0.0,
			"heading": heading,
			"targetHeading": heading,
			"throttle": 0.0,
			"targetX": 0.30 if seat == 0 else 0.70,
			"targetY": 0.72 if seat == 0 else 0.28,
			"charge": 0.0, "charging": false,
			"dashReady": 0.0, "dashTime": 0.0,
			"collisionCooldown": 0.0,
			"radius": CAR_RADIUS, "bumps": 0,
			"edgeDanger": 0.0,
			"cpu": players_count() == 1 and seat == 1,
		})
	state.cars = cars
	state.targets = []
	state.roundOver = false
	state.roundTimer = 0.0
	if players_count() == 1:
		var targets: Array = []
		for index in state.arena.targets.size():
			var target: Dictionary = state.arena.targets[index].duplicate(true)
			target.id = index
			target.taken = false
			target.currentX = target.x
			target.currentY = target.y
			targets.append(target)
		state.targets = targets
		state.targetTotal = targets.size()
	if announce:
		_add_event({"type": "round_start", "round": int(state.round)})


func _move_targets() -> void:
	var targets: Array = state.targets
	var speed := float(state.arena.targetSpeed)
	for index in targets.size():
		var target: Dictionary = targets[index]
		if bool(target.taken):
			continue
		var angle := float(target.phase) + float(state.elapsed) * speed * (1.0 + float(index) * 0.12)
		target.currentX = clampf(float(target.x) + cos(angle) * float(target.orbit), 0.08, 0.92)
		target.currentY = clampf(float(target.y) + sin(angle * 1.17) * float(target.orbit), 0.08, 0.92)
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
		var target_position := Vector2(float(target.currentX), float(target.currentY))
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
	var offset := Vector2(float(car.x), float(car.y)) - ARENA_CENTER
	var limit := ARENA_RADIUS - float(car.radius)
	if offset.length() <= limit:
		return
	var normal := offset.normalized()
	var position := ARENA_CENTER + normal * limit
	var velocity := Vector2(float(car.vx), float(car.vy))
	var outward := velocity.dot(normal)
	if outward > 0.0:
		velocity -= normal * outward * 1.35
	car.x = position.x
	car.y = position.y
	car.vx = velocity.x
	car.vy = velocity.y
	cars[seat] = car
	state.cars = cars


func _finish_by_time() -> void:
	if players_count() == 1:
		state.success = false
		state.reason = "时间到，浮标还没有全部撞亮"
		state.phase = "finished"
		return
	var wins: Array = state.wins
	state.winner = -1 if int(wins[0]) == int(wins[1]) else 0 if int(wins[0]) > int(wins[1]) else 1
	state.success = int(state.winner) >= 0
	state.reason = "时间到，双方打成平手" if int(state.winner) < 0 else "%s 在时间结束时领先" % _player_name(int(state.winner))
	state.phase = "finished"


func _player_name(seat: int) -> String:
	var players_value: Variant = state.get("players", [])
	if players_value is Array and seat >= 0 and seat < players_value.size():
		return str(players_value[seat].get("name", "玩家一" if seat == 0 else "玩家二"))
	return "海湾训练车" if is_cpu(seat) else ("玩家一" if seat == 0 else "玩家二")


func _add_event(event: Dictionary) -> void:
	var events: Array = state.get("events", [])
	events.append(event.duplicate(true))
	while events.size() > MAX_EVENTS:
		events.pop_front()
	state.events = events


func drain_events() -> Array:
	var events: Array = state.get("events", []).duplicate(true)
	state.events = []
	return events


func result() -> Dictionary:
	if str(state.get("phase", "")) != "finished":
		return {}
	return {"winner": int(state.get("winner", -1)), "success": bool(state.get("success", false)), "reason": str(state.get("reason", "")), "score": int(state.get("score", 0)), "targetsHit": int(state.get("targetsHit", 0)), "targetTotal": int(state.get("targetTotal", 0)), "wins": state.get("wins", [0, 0]).duplicate(), "bumps": int(state.get("bumps", 0))}


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value.bumperVersion = VERSION
	value.physicsAccumulator = _accumulator
	value.events = []
	return value


func restore(value: Dictionary) -> bool:
	if int(value.get("bumperVersion", 0)) != VERSION or not super.restore(value):
		return false
	if not value.get("cars") is Array or value.cars.is_empty() or value.cars.size() > 2 or not value.get("arena") is Dictionary:
		return false
	_accumulator = clampf(float(value.get("physicsAccumulator", 0.0)), 0.0, 0.25)
	state.events = value.get("events", []) if value.get("events") is Array else []
	state.phase = str(state.get("phase", "playing"))
	state.wins = value.get("wins", [0, 0]).duplicate()
	if state.wins.size() != 2:
		state.wins = [0, 0]
	return state.phase in ["playing", "finished"]


func _select_arena(difficulty: String) -> Dictionary:
	if _arenas.is_empty():
		return {}
	for raw in _arenas:
		if raw is Dictionary and str(raw.get("band", "normal")) == difficulty:
			return raw.duplicate(true)
	return _arenas[0].duplicate(true)
