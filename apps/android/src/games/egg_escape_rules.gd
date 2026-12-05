class_name EggEscapeRules
extends GameSession

# 4399《茶叶蛋大冒险》https://www.4399.com/flash/226200.htm 只用于研究
# 轻平台机关、收集和手动下一关的节奏。
# 本项目使用圆蛋角色、原创房间和自绘机关；物理参照 godot-demo-projects（MIT）。
const VERSION := 2
const LOGIC_HZ := 120
const LOGIC_STEP := 1.0 / float(LOGIC_HZ)
const MAX_FRAME_STEPS := 18
const COYOTE_SECONDS := 0.11
const JUMP_BUFFER_SECONDS := 0.14
const COLLISION_EPSILON := 0.0005

var config: Dictionary = {}
var levels: Array = []
var _accumulator := 0.0


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var players_value: Variant = state.get("players", [])
	var player_count := 0
	if players_value is Array:
		player_count = players_value.size()
	var content_value: Variant = context.get("content", {})
	var content: Dictionary = content_value if content_value is Dictionary else {}
	var content_version := int(content.get("version", 0))
	config = content.get("config", {}).duplicate(true) if content.get("config") is Dictionary else {}
	levels = content.get("levels", []).duplicate(true) if content.get("levels") is Array else []
	if player_count != 1 or content_version < 1 or levels.is_empty():
		state = {
			"eggEscapeVersion": VERSION,
			"gameId": "egg_escape",
			"modeId": str(context.get("modeId", "arcade")),
			"players": context.get("players", []),
			"phase": "finished",
			"reason": "圆圆蛋机关屋是单人玩法" if player_count != 1 else "机关屋房间还没有准备好",
			"loadError": "圆圆蛋机关屋是单人玩法" if player_count != 1 else "机关屋房间还没有准备好",
			"events": [],
		}
		return state
	var difficulty := str(context.get("difficulty", "normal"))
	if difficulty not in ["easy", "normal", "challenge"]:
		difficulty = "normal"
	state.merge({
		"eggEscapeVersion": VERSION,
		"gameId": "egg_escape",
		"modeId": str(context.get("modeId", "arcade")),
		"phase": "playing",
		"difficulty": difficulty,
		"levelIndex": 0,
		"roomsCleared": 0,
		"drops": 0,
		"totalDrops": 0,
		"coins": 0,
		"elapsed": 0.0,
		"winner": -1,
		"reason": "",
		"reported": false,
		"events": [],
		"levels": levels,
		"config": config,
		"switches": {},
		"gatesOpen": {},
		"roomTime": 0.0,
	}, true)
	_start_level(0)
	return state


func handle_input(action: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false}
	match str(action.get("type", "")):
		"axis":
			state.axis = clampf(float(action.get("axis", 0.0)), -1.0, 1.0)
			state.facing = signf(float(state.axis)) if not is_zero_approx(float(state.axis)) else float(state.get("facing", 1.0))
			return {"ok": true, "changed": not is_zero_approx(float(state.axis))}
		"jump":
			_jump()
			return {"ok": true, "changed": true}
		"jump_release":
			state.player.jumpHeld = false
			if float(state.player.get("vy", 0.0)) < -0.38:
				state.player.vy = float(state.player.vy) * 0.44
			return {"ok":true, "changed":true}
		"interact":
			return _interact()
		"restart_room":
			_start_level(int(state.get("levelIndex", 0)))
			return {"ok": true, "changed": true}
	return {"ok": false, "changed": false}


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
	state.roomTime = float(state.get("roomTime", 0.0)) + delta
	state.springCooldown = maxf(0.0, float(state.get("springCooldown", 0.0)) - delta)
	_update_switches()
	_carry_player(state.player, _platforms_for_frame())
	var player: Dictionary = state.get("player", {})
	var axis := float(state.get("axis", 0.0))
	var acceleration := float(config.get("groundAcceleration", 3.8)) if bool(player.get("grounded", false)) else float(config.get("airAcceleration", 2.1))
	var friction := float(config.get("rollingFriction", 2.8))
	player.vx = move_toward(float(player.get("vx", 0.0)), axis * float(config.get("moveSpeed", 0.30)), (acceleration if not is_zero_approx(axis) else friction) * delta)
	player.roll = float(player.get("roll", 0.0)) + float(player.get("vx", 0.0)) * delta / maxf(0.02, float(config.get("bodyWidth", 0.05)) * 0.5)
	player.coyote = COYOTE_SECONDS if bool(player.get("grounded", false)) else maxf(0.0, float(player.get("coyote", 0.0)) - delta)
	player.jumpBuffer = maxf(0.0, float(player.get("jumpBuffer", 0.0)) - delta)
	if float(player.get("jumpBuffer", 0.0)) > 0.0 and (bool(player.get("grounded", false)) or float(player.get("coyote", 0.0)) > 0.0):
		_jump()
		player = state.player
	_move_horizontally(player, delta)
	var was_grounded := bool(player.get("grounded", false))
	var gravity := float(config.get("gravity", 1.9))
	if bool(player.get("jumpHeld", false)) and float(player.get("vy", 0.0)) < 0.0:
		gravity *= 0.60
	elif float(player.get("vy", 0.0)) > 0.0:
		gravity *= 1.42
	player.vy = minf(2.1, float(player.get("vy", 0.0)) + gravity * delta)
	_move_vertically(player, delta, was_grounded)
	state.player = player
	if _spring_hit(player):
		player = state.player
	if _hazard_hit(player) or float(player.get("y", 0.0)) > 1.08:
		_drop_player()
		return
	_collect_coins()
	_check_exit()
	return


func _jump() -> void:
	var player: Dictionary = state.get("player", {})
	if bool(player.get("grounded", false)) or float(player.get("coyote", 0.0)) > 0.0:
		player.vy = -float(config.get("jumpSpeed", 1.06))
		player.grounded = false
		player.support = ""
		player.coyote = 0.0
		player.jumpHeld = true
		player.jumpBuffer = 0.0
		_add_event({"type":"jump", "x":float(player.x), "y":float(player.y)})
	else:
		player.jumpBuffer = JUMP_BUFFER_SECONDS
	state.player = player


func _body_rect(player: Dictionary) -> Rect2:
	var width := float(config.get("bodyWidth", 0.05))
	var height := float(config.get("bodyHeight", 0.09))
	return Rect2(float(player.get("x", 0.1)) - width * 0.5, float(player.get("y", 0.82)) - height, width, height)


func _platform_rect(platform: Dictionary) -> Rect2:
	return Rect2(float(platform.get("x", 0.0)), float(platform.get("y", 0.88)), float(platform.get("w", 0.1)), float(platform.get("h", 0.035)))


func _move_horizontally(player: Dictionary, delta: float) -> void:
	var body := _body_rect(player)
	var previous_x := float(player.get("x", 0.1))
	var next_x := clampf(previous_x + float(player.get("vx", 0.0)) * delta, float(config.get("bodyWidth", 0.05)) * 0.5, 1.0 - float(config.get("bodyWidth", 0.05)) * 0.5)
	for raw in _platforms_for_frame():
		if not raw is Dictionary or bool(raw.get("oneWay", false)):
			continue
		var rect := _platform_rect(raw)
		if body.position.y >= rect.end.y - COLLISION_EPSILON or body.end.y <= rect.position.y + COLLISION_EPSILON:
			continue
		var left := rect.position.x - body.size.x * 0.5
		var right := rect.end.x + body.size.x * 0.5
		if previous_x <= left + COLLISION_EPSILON and next_x > left:
			next_x = left
			player.vx = 0.0
			_add_event({"type":"bump", "x":next_x, "y":float(player.y)})
		elif previous_x >= right - COLLISION_EPSILON and next_x < right:
			next_x = right
			player.vx = 0.0
	player.x = next_x


func _move_vertically(player: Dictionary, delta: float, was_grounded: bool) -> void:
	var body := _body_rect(player)
	var old_foot := float(player.get("y", 0.82))
	var old_top := old_foot - body.size.y
	var next_foot := old_foot + float(player.get("vy", 0.0)) * delta
	var landing := INF
	var ceiling := -INF
	var support := ""
	for raw in _platforms_for_frame():
		if not raw is Dictionary:
			continue
		var rect := _platform_rect(raw)
		if float(player.x) + body.size.x * 0.5 <= rect.position.x + COLLISION_EPSILON or float(player.x) - body.size.x * 0.5 >= rect.end.x - COLLISION_EPSILON:
			continue
		if float(player.vy) >= 0.0 and old_foot <= rect.position.y + COLLISION_EPSILON and next_foot >= rect.position.y:
			if rect.position.y < landing:
				landing = rect.position.y
				support = str(raw.get("id", "platform"))
		elif not bool(raw.get("oneWay", false)) and float(player.vy) < 0.0 and old_top >= rect.end.y - COLLISION_EPSILON and next_foot - body.size.y <= rect.end.y:
			ceiling = maxf(ceiling, rect.end.y + body.size.y)
	if landing < INF:
		player.y = landing
		player.vy = 0.0
		player.grounded = true
		player.support = support
		if not was_grounded:
			_add_event({"type":"land", "x":float(player.x), "y":float(player.y)})
	elif ceiling > -INF:
		player.y = ceiling
		player.vy = 0.0
		player.grounded = false
		player.jumpHeld = false
		_add_event({"type":"bump", "x":float(player.x), "y":old_top})
	else:
		player.y = next_foot
		player.grounded = false
		player.support = ""


func _carry_player(player: Dictionary, platforms: Array) -> void:
	var support := str(player.get("support", ""))
	if support.is_empty() or not bool(player.get("grounded", false)):
		return
	for platform in platforms:
		if str(platform.get("id", "")) == support and (platform.has("previousX") or platform.has("previousY")):
			player.x = float(player.get("x", 0.1)) + float(platform.get("x", 0.0)) - float(platform.get("previousX", platform.get("x", 0.0)))
			player.y = float(player.get("y", 0.8)) + float(platform.get("y", 0.0)) - float(platform.get("previousY", platform.get("y", 0.0)))
			return


func _update_switches() -> void:
	var switches: Dictionary = state.get("switches", {})
	var gates: Dictionary = state.get("gatesOpen", {})
	for raw in _level().get("switches", []):
		if not raw is Dictionary:
			continue
		var id := str(raw.get("id", ""))
		var previous := bool(switches.get(id, false))
		var active := previous
		if str(raw.get("kind", "plate")) == "plate":
			active = _body_rect(state.get("player", {})).intersects(_platform_rect(raw))
		switches[id] = active
		if active != previous:
			_add_event({"type":"switch", "id":id, "active":active, "x":float(raw.get("x", 0.0)), "y":float(raw.get("y", 0.8))})
		for gate_id in raw.get("gates", []):
			gates[str(gate_id)] = active
	state.switches = switches
	state.gatesOpen = gates


func _interact() -> Dictionary:
	var player: Dictionary = state.get("player", {})
	for raw in _level().get("switches", []):
		if not raw is Dictionary or str(raw.get("kind", "plate")) != "lever":
			continue
		if absf(float(player.get("x", 0.0)) - float(raw.get("x", 0.0))) <= 0.085 and absf(float(player.get("y", 0.0)) - float(raw.get("y", 0.8))) <= 0.15:
			var switches: Dictionary = state.get("switches", {})
			switches[str(raw.id)] = not bool(switches.get(str(raw.id), false))
			state.switches = switches
			for gate_id in raw.get("gates", []):
				state.gatesOpen[str(gate_id)] = bool(switches[str(raw.id)])
			_add_event({"type":"switch", "id":str(raw.id), "active":bool(switches[str(raw.id)]), "x":float(raw.x), "y":float(raw.y)})
			return {"ok":true, "changed":true}
	return {"ok":false, "changed":false, "message":"靠近拉杆再互动"}


func _spring_hit(player: Dictionary) -> bool:
	if float(state.get("springCooldown", 0.0)) > 0.0:
		return false
	for raw in _level().get("springs", []):
		if not raw is Dictionary:
			continue
		var spring: Dictionary = raw
		if absf(float(player.get("x", 0.0)) - float(spring.get("x", 0.0))) > 0.045:
			continue
		if absf(float(player.get("y", 0.0)) - float(spring.get("y", 0.0))) > 0.04:
			continue
		player.vy = -float(config.get("jumpSpeed", 1.06)) * float(spring.get("power", 1.3))
		player.grounded = false
		state.springCooldown = 0.24
		state.player = player
		_add_event({"type": "spring", "x": float(spring.x), "y": float(spring.y)})
		return true
	return false


func _hazard_hit(player: Dictionary) -> bool:
	var body := _body_rect(player).grow(-0.004)
	for raw in _level().get("hazards", []):
		if raw is Dictionary:
			var hazard: Dictionary = raw
			if Rect2(float(hazard.get("x", 0.0)), float(hazard.get("y", 0.8)), float(hazard.get("w", 0.1)), float(hazard.get("h", 0.05))).intersects(body):
				return true
	return false


func _platforms_for_frame() -> Array:
	var result: Array = []
	for raw in _level().get("platforms", []):
		if raw is Dictionary:
			result.append(raw)
	var gear_phase := float(state.get("roomTime", 0.0))
	for raw in _level().get("gears", []):
		if not raw is Dictionary:
			continue
		var gear: Dictionary = raw.duplicate(true)
		var offset := sin(gear_phase * float(gear.get("speed", 1.0))) * float(gear.get("range", 0.1))
		if str(gear.get("axis", "x")) == "x":
			gear.x = float(gear.get("x", 0.4)) + offset
		else:
			gear.y = float(gear.get("y", 0.5)) + offset
		gear.w = float(gear.get("w", 0.12))
		gear.h = 0.035
		gear.id = "gear-%s" % str(raw.get("id", result.size()))
		var phase_speed := float(gear.get("speed", 1.0))
		var previous_offset := sin((gear_phase - LOGIC_STEP) * phase_speed) * float(gear.get("range", 0.1))
		gear.previousX = float(raw.get("x", 0.4)) + (offset if str(gear.get("axis", "x")) == "x" else previous_offset)
		gear.previousY = float(raw.get("y", 0.5)) + (previous_offset if str(gear.get("axis", "x")) == "x" else offset)
		result.append(gear)
	for raw in _level().get("gates", []):
		if raw is Dictionary and not bool(state.get("gatesOpen", {}).get(str(raw.get("id", "")), false)):
			var gate: Dictionary = raw.duplicate(true)
			gate.id = "gate-%s" % str(raw.get("id", ""))
			result.append(gate)
	return result


func _collect_coins() -> void:
	var player: Dictionary = state.get("player", {})
	var center := Vector2(float(player.get("x", 0.0)), float(player.get("y", 0.0)) - float(config.get("bodyHeight", 0.09)) * 0.5)
	var coins: Array = state.get("coinsRuntime", [])
	for index in coins.size():
		var coin: Dictionary = coins[index]
		if bool(coin.get("taken", false)):
			continue
		if center.distance_to(Vector2(float(coin.get("x", 0.0)), float(coin.get("y", 0.0)))) <= 0.05:
			coin.taken = true
			coins[index] = coin
			state.coins = int(state.get("coins", 0)) + 1
			_add_event({"type": "coin", "x": float(coin.x), "y": float(coin.y)})
	state.coinsRuntime = coins


func _check_exit() -> void:
	var exit_value: Variant = _level().get("exit", [0.9, 0.3])
	var exit_point: Array = exit_value if exit_value is Array else [0.9, 0.3]
	var player: Dictionary = state.get("player", {})
	if Vector2(float(player.get("x", 0.0)), float(player.get("y", 0.0))).distance_to(Vector2(float(exit_point[0]), float(exit_point[1]))) > 0.13:
		return
	state.roomsCleared = int(state.get("roomsCleared", 0)) + 1
	_add_event({"type": "room", "room": int(state.get("levelIndex", 0)) + 1})
	var next := int(state.get("levelIndex", 0)) + 1
	if next >= levels.size():
		state.phase = "finished"
		state.winner = 0
		state.reason = "圆圆蛋推开了最后一扇门"
	else:
		_start_level(next)


func _drop_player() -> void:
	state.drops = int(state.get("drops", 0)) + 1
	state.totalDrops = int(state.get("totalDrops", 0)) + 1
	var dropped_player: Dictionary = state.get("player", {})
	_add_event({"type": "drop", "x": float(dropped_player.get("x", 0.5)), "y": 0.95})
	if int(state.drops) >= int(config.get("maxDrops", 3)):
		_start_level(int(state.get("levelIndex", 0)))
		_add_event({"type": "room_retry", "room": int(state.get("levelIndex", 0)) + 1})
		return
	var spawn_value: Variant = _level().get("spawn", [0.1, 0.82])
	var spawn: Array = spawn_value if spawn_value is Array else [0.1, 0.82]
	state.player = {
		"x": float(spawn[0]),
		"y": float(spawn[1]),
		"vy": 0.0,
		"grounded": true,
		"jumpBuffer": 0.0,
		"support": "",
		"vx": 0.0, "roll": 0.0, "coyote": COYOTE_SECONDS, "jumpHeld": false,
	}
	state.axis = 0.0


func _start_level(index: int) -> void:
	var safe_index := clampi(index, 0, levels.size() - 1)
	var level: Dictionary = levels[safe_index].duplicate(true)
	state.levelIndex = safe_index
	state.level = level
	state.drops = 0
	state.axis = 0.0
	var spawn_value: Variant = level.get("spawn", [0.1, 0.82])
	var spawn: Array = spawn_value if spawn_value is Array else [0.1, 0.82]
	state.player = {
		"x": float(spawn[0]),
		"y": float(spawn[1]),
		"vy": 0.0,
		"grounded": true,
		"jumpBuffer": 0.0,
		"support": "",
		"vx": 0.0, "roll": 0.0, "coyote": COYOTE_SECONDS, "jumpHeld": false,
	}
	var coins: Array = []
	for raw in level.get("coins", []):
		if raw is Dictionary:
			var coin: Dictionary = raw.duplicate(true)
			coin.taken = false
			coins.append(coin)
	state.coinsRuntime = coins
	state.switches = {}
	state.gatesOpen = {}
	state.roomTime = 0.0
	for platform_index in (state.level.get("platforms", []) as Array).size():
		state.level.platforms[platform_index].id = "platform-%s" % platform_index
	_add_event({"type": "room_start", "room": safe_index + 1})


func _level() -> Dictionary:
	var value: Variant = state.get("level", {})
	return value if value is Dictionary else {}


func _add_event(event: Dictionary) -> void:
	var values: Array = state.get("events", [])
	values.append(event.duplicate(true))
	if values.size() > 32:
		values = values.slice(values.size() - 32)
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
		"coins": int(state.get("coins", 0)),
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
	if str(value.get("gameId", "")) != "egg_escape":
		return false
	if not value.get("level") is Dictionary or not value.get("player") is Dictionary or not value.get("coinsRuntime") is Array:
		return false
	if str(value.get("phase", "")) not in ["playing", "finished"]:
		return false
	levels = value.get("levels", []) if value.get("levels") is Array else levels
	config = value.get("config", {}) if value.get("config") is Dictionary else config
	for key in ["vx", "roll", "coyote", "jumpHeld"]:
		if not state.player.has(key):
			state.player[key] = false if key == "jumpHeld" else 0.0
	var saved_accumulator: Variant = value.get("physicsAccumulator", 0.0)
	_accumulator = clampf(
		float(saved_accumulator) if saved_accumulator is int or saved_accumulator is float else 0.0,
		0.0,
		LOGIC_STEP * float(MAX_FRAME_STEPS)
	)
	return not levels.is_empty()
