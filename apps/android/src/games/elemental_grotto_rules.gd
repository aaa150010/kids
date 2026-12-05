class_name ElementalGrottoRules
extends GameSession

# 4399《冰娃与火娃解谜日记》https://www.4399.com/flash/267213.htm 只作为
# 双角色相克、机关和共同抵达终点的行为研究。
# 平台碰撞与固定步进参照 godot-demo-projects（MIT）；角色、房间、文案和绘制均原创。
const VERSION := 1
const LOGIC_HZ := 120
const LOGIC_STEP := 1.0 / float(LOGIC_HZ)
const MAX_FRAME_STEPS := 18
const JUMP_BUFFER := 0.12
const COYOTE_TIME := 0.09

var config: Dictionary = {}
var levels: Array = []
var _accumulator := 0.0
var _move_speed := 0.36


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var content_value: Variant = context.get("content", {})
	var content: Dictionary = content_value if content_value is Dictionary else {}
	var content_version := int(content.get("version", 0))
	config = content.get("config", {}).duplicate(true) if content.get("config") is Dictionary else {}
	var difficulty := str(context.get("difficulty", "normal"))
	_move_speed = float(config.get("moveSpeed", 0.36)) * float(GameTuning.value("elemental_grotto", difficulty, "speedScale", 1.0))
	var level_values: Variant = content.get("levels", [])
	levels = level_values.duplicate(true) if level_values is Array else []
	var player_values: Variant = state.get("players", [])
	var player_count := 1
	if player_values is Array:
		player_count = clampi(player_values.size(), 1, 2)
	if content_version < 1 or levels.is_empty():
		state = {
			"elementalVersion": VERSION,
			"gameId": "elemental_grotto",
			"modeId": str(context.get("modeId", "classic")),
			"players": context.get("players", []),
			"phase": "finished",
			"levelIndex": 0,
			"reason": "晶洞关卡还没有准备好",
			"loadError": "晶洞关卡还没有准备好",
			"events": [],
		}
		return state
	state.merge({
		"elementalVersion": VERSION,
		"gameId": "elemental_grotto",
		"modeId": str(context.get("modeId", "classic")),
		"phase": "playing",
		"difficulty": difficulty,
		"playerCount": player_count,
		"levelIndex": 0,
		"roomsCleared": 0,
		"gemsCollected": 0,
		"drops": 0,
		"totalDrops": 0,
		"active": 0,
		"reported": false,
		"winner": -1,
		"reason": "",
		"events": [],
		"elapsed": 0.0,
		"config": config,
		"levels": levels,
	}, true)
	_start_level(0)
	return state


func handle_input(action: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false}
	match str(action.get("type", "")):
		"axis":
			var axis_target := _control_target(int(action.get("player", -1)))
			var axis := clampf(float(action.get("axis", 0.0)), -1.0, 1.0)
			var controls: Array = state.get("controls", [])
			var old_axis := float(controls[axis_target].axis)
			controls[axis_target].axis = axis
			return {"ok": true, "changed": not is_equal_approx(old_axis, axis), "target": axis_target}
		"jump":
			var jump_target := _control_target(int(action.get("player", -1)))
			_actors()[jump_target].jumpBuffer = JUMP_BUFFER
			return {"ok": true, "changed": true, "target": jump_target}
		"switch":
			if int(state.get("playerCount", 1)) != 1:
				return {"ok": false, "changed": false, "message": "两个人一起玩时可以直接控制各自的角色"}
			cancel_inputs()
			state.active = 1 - int(state.get("active", 0))
			_add_event({"type": "switch", "active": int(state.active)})
			return {"ok": true, "changed": true, "active": int(state.active)}
		"restart_room":
			_start_level(int(state.get("levelIndex", 0)))
			return {"ok": true, "changed": true}
	return {"ok": false, "changed": false}


func cancel_inputs() -> void:
	if state.is_empty():
		return
	state.controls = [{"axis": 0.0}, {"axis": 0.0}]
	for actor in _actors():
		actor.vx = 0.0
		actor.jumpBuffer = 0.0


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing" or delta <= 0.0:
		return false
	_accumulator = minf(_accumulator + delta, LOGIC_STEP * float(MAX_FRAME_STEPS))
	var changed := false
	while _accumulator >= LOGIC_STEP:
		_step(LOGIC_STEP)
		_accumulator -= LOGIC_STEP
		changed = true
		if str(state.get("phase", "")) != "playing":
			break
	return changed


func _step(delta: float) -> void:
	state.elapsed = float(state.get("elapsed", 0.0)) + delta
	var actors: Array = _actors()
	var controls: Array = state.get("controls", [])
	var active := clampi(int(state.get("active", 0)), 0, maxi(0, actors.size() - 1))
	var dual := int(state.get("playerCount", 1)) == 2
	for index in actors.size():
		var actor: Dictionary = actors[index]
		var enabled := dual or index == active
		var axis := float(controls[index].axis) if enabled else 0.0
		var acceleration := 4.5 if is_zero_approx(axis) else 3.6
		actor.vx = move_toward(float(actor.vx), axis * _move_speed, acceleration * delta) if enabled else 0.0
		if not is_zero_approx(axis):
			actor.facing = signf(axis)
		var was_grounded := bool(actor.grounded)
		actor.coyote = COYOTE_TIME if was_grounded else maxf(0.0, float(actor.get("coyote", 0.0)) - delta)
		if enabled and float(actor.get("jumpBuffer", 0.0)) > 0.0 and float(actor.coyote) > 0.0:
			actor.vy = -float(config.get("jumpSpeed", 0.92))
			actor.grounded = false
			actor.coyote = 0.0
			actor.jumpBuffer = 0.0
			_add_event({"type": "jump", "x": float(actor.x), "y": float(actor.y)})
		actor.jumpBuffer = maxf(0.0, float(actor.get("jumpBuffer", 0.0)) - delta)
		_move_horizontally(actor, delta)
		actor.vy = float(actor.get("vy", 0.0)) + float(config.get("gravity", 1.8)) * delta
		var previous_y := float(actor.get("y", 0.82))
		actor.y = previous_y + float(actor.vy) * delta
		actor.grounded = false
		var landing_y := INF
		var half_width := float(config.get("playerWidth", 0.052)) * 0.35
		for raw_platform in _level().get("platforms", []):
			if not raw_platform is Dictionary:
				continue
			var platform: Dictionary = raw_platform
			var left := float(platform.get("x", 0.0))
			var right := left + float(platform.get("w", 0.0))
			var top := float(platform.get("y", 0.88))
			if actor.vy >= 0.0 and previous_y <= top + 0.004 and float(actor.y) >= top and float(actor.x) + half_width >= left and float(actor.x) - half_width <= right:
				landing_y = minf(landing_y, top)
		if landing_y < INF:
			actor.y = landing_y
			actor.vy = 0.0
			actor.grounded = true
			if not was_grounded:
				_add_event({"type": "land", "x": float(actor.x), "y": float(actor.y)})
		if float(actor.y) > 1.08 or _hazard_hits(actor):
			_actor_drop(index)
			return
	_check_plates()
	_collect_gems()
	_check_exits()


func _move_horizontally(actor: Dictionary, delta: float) -> void:
	var old_x := float(actor.x)
	var next_x := clampf(old_x + float(actor.vx) * delta, 0.035, 0.965)
	var half_width := float(config.get("playerWidth", 0.052)) * 0.5
	var height := float(config.get("playerHeight", 0.095))
	for gate in _level().get("gates", []):
		if bool(state.gatesOpen.get(str(gate.id), false)):
			continue
		if float(actor.y) <= float(gate.y) or float(actor.y) - height >= float(gate.y) + float(gate.h):
			continue
		var left := float(gate.x) - half_width
		var right := float(gate.x) + float(gate.w) + half_width
		if old_x <= left and next_x > left:
			next_x = left
			actor.vx = 0.0
		elif old_x >= right and next_x < right:
			next_x = right
			actor.vx = 0.0
	actor.x = next_x


func _check_plates() -> void:
	var level := _level()
	var pressed: Dictionary = state.platesPressed
	for plate in level.get("plates", []):
		var id := str(plate.id)
		if bool(pressed.get(id, false)):
			continue
		for actor in _actors():
			var kind := str(plate.get("kind", "neutral"))
			if kind != "neutral" and kind != str(actor.kind):
				continue
			if not bool(actor.grounded) or absf(float(actor.x) - float(plate.x)) > 0.036 or absf(float(actor.y) - float(plate.y)) > 0.015:
				continue
			pressed[id] = true
			actor.checkpoint = Vector2(float(actor.x), float(actor.y))
			_add_event({"type": "plate", "x": float(plate.x), "y": float(plate.y), "kind": kind})
			break
	var open: Dictionary = state.gatesOpen
	for gate in level.get("gates", []):
		var id := str(gate.id)
		if bool(open.get(id, false)):
			continue
		var requirements: Array = gate.get("plates", [])
		if requirements.is_empty() or not requirements.all(func(plate_id): return bool(pressed.get(str(plate_id), false))):
			continue
		open[id] = true
		_add_event({"type": "gate", "x": float(gate.x) + float(gate.w) * 0.5, "y": float(gate.y) + float(gate.h) * 0.5})


func _hazard_hits(actor: Dictionary) -> bool:
	var kind := str(actor.get("kind", "fire"))
	var half_width := float(config.get("playerWidth", 0.052)) * 0.30
	var height := float(config.get("playerHeight", 0.095)) * 0.66
	var actor_rect := Rect2(float(actor.x) - half_width, float(actor.y) - height - 0.006, half_width * 2.0, height)
	for raw in _level().get("hazards", []):
		if not raw is Dictionary:
			continue
		var hazard: Dictionary = raw
		var hazard_kind := str(hazard.get("kind", "neutral"))
		if hazard_kind == kind:
			continue
		var rect := Rect2(
			float(hazard.get("x", 0.0)),
			float(hazard.get("y", 0.8)),
			float(hazard.get("w", 0.1)),
			float(hazard.get("h", 0.05))
		)
		if rect.intersects(actor_rect):
			return true
	return false


func _actor_drop(index: int) -> void:
	state.drops = int(state.get("drops", 0)) + 1
	state.totalDrops = int(state.get("totalDrops", 0)) + 1
	var actor: Dictionary = _actors()[index]
	_add_event({"type": "drop", "actor": index, "drops": int(state.drops), "x": float(actor.x), "y": float(actor.y)})
	cancel_inputs()
	if int(state.drops) >= int(config.get("maxDrops", 3)):
		_start_level(int(state.get("levelIndex", 0)))
		_add_event({"type": "room_retry", "level": int(state.get("levelIndex", 0)) + 1})
		return
	var checkpoint: Vector2 = actor.get("checkpoint", Vector2(0.12, 0.82))
	actor.x = checkpoint.x
	actor.y = checkpoint.y
	actor.vx = 0.0
	actor.vy = 0.0
	actor.grounded = true
	actor.coyote = 0.0


func _collect_gems() -> void:
	var actors: Array = _actors()
	var gems: Array = state.get("gems", [])
	for actor in actors:
		for index in gems.size():
			var gem: Dictionary = gems[index]
			if bool(gem.get("taken", false)):
				continue
			var kind := str(gem.get("kind", "neutral"))
			if kind != "neutral" and kind != str(actor.kind):
				continue
			var center := Vector2(float(actor.get("x", 0.0)), float(actor.get("y", 0.0)) - float(config.get("playerHeight", 0.09)) * 0.5)
			if center.distance_to(Vector2(float(gem.get("x", 0.0)), float(gem.get("y", 0.0)))) <= 0.055:
				gem.taken = true
				gems[index] = gem
				_add_event({"type": "gem", "x": float(gem.x), "y": float(gem.y), "kind": kind})
	state.gems = gems


func _check_exits() -> void:
	var gems: Array = state.get("gems", [])
	if gems.any(func(gem): return not bool(gem.get("taken", false))):
		return
	for gate in _level().get("gates", []):
		if not bool(state.gatesOpen.get(str(gate.id), false)):
			return
	var exits: Dictionary = _level().get("exits", {})
	var actors: Array = _actors()
	if actors.size() < 2:
		return
	for index in 2:
		var actor: Dictionary = actors[index]
		var exit_value: Variant = exits.get(str(actor.get("kind", "fire")), [0.9, 0.82])
		var exit_point: Array = exit_value if exit_value is Array else [0.9, 0.82]
		if not bool(actor.grounded) or Vector2(float(actor.x), float(actor.y)).distance_to(Vector2(float(exit_point[0]), float(exit_point[1]))) > 0.075:
			return
	_clear_room()


func _clear_room() -> void:
	state.roomsCleared = int(state.get("roomsCleared", 0)) + 1
	state.gemsCollected = int(state.get("gemsCollected", 0)) + state.gems.size()
	_add_event({"type": "room", "room": int(state.get("levelIndex", 0)) + 1})
	var next_index := int(state.get("levelIndex", 0)) + 1
	if next_index >= levels.size():
		state.phase = "finished"
		state.winner = 0
		state.reason = "两颗晶心一起回到了晶洞"
		return
	_start_level(next_index)


func _start_level(index: int) -> void:
	if levels.is_empty():
		return
	var safe_index := clampi(index, 0, levels.size() - 1)
	var level: Dictionary = levels[safe_index].duplicate(true)
	state.levelIndex = safe_index
	state.level = level
	state.drops = 0
	state.active = 0
	state.phase = "playing" if str(state.get("phase", "")) != "finished" else state.phase
	var spawns: Dictionary = level.get("spawns", {})
	var actors: Array = []
	for kind in ["fire", "water"]:
		var spawn_value: Variant = spawns.get(kind, [0.12 if kind == "fire" else 0.22, 0.82])
		var spawn: Array = spawn_value if spawn_value is Array else [0.12, 0.82]
		actors.append({
			"kind": kind,
			"x": float(spawn[0]),
			"y": float(spawn[1]),
			"vx": 0.0,
			"vy": 0.0,
			"grounded": false,
			"jumpBuffer": 0.0,
			"coyote": 0.0,
			"facing": 1.0,
			"checkpoint": Vector2(float(spawn[0]), float(spawn[1])),
		})
	state.actors = actors
	state.controls = [{"axis": 0.0}, {"axis": 0.0}]
	state.platesPressed = {}
	state.gatesOpen = {}
	var gems: Array = []
	for raw in level.get("gems", []):
		if raw is Dictionary:
			var gem: Dictionary = raw.duplicate(true)
			gem.taken = false
			gems.append(gem)
	state.gems = gems
	_add_event({"type": "room_start", "room": safe_index + 1})


func _actors() -> Array:
	var value: Variant = state.get("actors", [])
	return value if value is Array else []


func _control_target(requested: int) -> int:
	if int(state.get("playerCount", 1)) <= 1:
		return clampi(int(state.get("active", 0)), 0, 1)
	return clampi(requested, 0, 1) if requested >= 0 else clampi(int(state.get("active", 0)), 0, 1)


func _level() -> Dictionary:
	var value: Variant = state.get("level", {})
	return value if value is Dictionary else {}


func _add_event(event: Dictionary) -> void:
	var values: Array = state.get("events", [])
	values.append(event.duplicate(true))
	if values.size() > 36:
		values = values.slice(values.size() - 36)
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
		"gemsCollected": int(state.get("gemsCollected", 0)),
		"drops": int(state.get("totalDrops", 0)),
		"elapsed": float(state.get("elapsed", 0.0)),
	}


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value["physicsAccumulator"] = _accumulator
	return value


func restore(value: Dictionary) -> bool:
	if not super.restore(value):
		return false
	if str(value.get("gameId", "")) != "elemental_grotto":
		return false
	if not value.get("level") is Dictionary or not value.get("actors") is Array or not value.get("gems") is Array:
		return false
	if value.actors.size() != 2 or str(value.get("phase", "")) not in ["playing", "finished"]:
		return false
	levels = value.get("levels", []) if value.get("levels") is Array else levels
	config = value.get("config", {}) if value.get("config") is Dictionary else config
	var saved_accumulator: Variant = value.get("physicsAccumulator", 0.0)
	_accumulator = clampf(
		float(saved_accumulator) if saved_accumulator is int or saved_accumulator is float else 0.0,
		0.0,
		LOGIC_STEP * float(MAX_FRAME_STEPS)
	)
	return not levels.is_empty()
