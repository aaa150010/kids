class_name EggEscapeRules
extends GameSession

# 4399《茶叶蛋大冒险》https://www.4399.com/flash/226200.htm 只用于研究
# 轻平台机关、收集和手动下一关的节奏。
# 本项目使用圆蛋角色、原创房间和自绘机关；物理参照 godot-demo-projects（MIT）。
const VERSION := 1
const LOGIC_HZ := 120
const LOGIC_STEP := 1.0 / float(LOGIC_HZ)
const MAX_FRAME_STEPS := 18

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
	}, true)
	_start_level(0)
	return state


func handle_input(action: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false}
	match str(action.get("type", "")):
		"axis":
			state.axis = clampf(float(action.get("axis", 0.0)), -1.0, 1.0)
			return {"ok": true, "changed": not is_zero_approx(float(state.axis))}
		"jump":
			var player: Dictionary = state.get("player", {})
			if bool(player.get("grounded", false)):
				player.vy = -float(config.get("jumpSpeed", 1.06))
				player.grounded = false
				_add_event({"type": "jump", "x": float(player.x), "y": float(player.y)})
			else:
				player.jumpBuffer = 0.12
			state.player = player
			return {"ok": true, "changed": true}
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
	state.springCooldown = maxf(0.0, float(state.get("springCooldown", 0.0)) - delta)
	var player: Dictionary = state.get("player", {})
	player.x = clampf(float(player.get("x", 0.1)) + float(state.get("axis", 0.0)) * float(config.get("moveSpeed", 0.30)) * delta, 0.035, 0.965)
	player.vy = float(player.get("vy", 0.0)) + float(config.get("gravity", 1.9)) * delta
	var previous_y := float(player.get("y", 0.82))
	player.y = previous_y + float(player.vy) * delta
	player.grounded = false
	for raw in _platforms_for_frame():
		if not raw is Dictionary:
			continue
		var platform: Dictionary = raw
		var left := float(platform.get("x", 0.0))
		var right := left + float(platform.get("w", 0.0))
		var top := float(platform.get("y", 0.88))
		if float(player.vy) >= 0.0 and previous_y <= top + 0.004 and float(player.y) >= top and float(player.x) >= left and float(player.x) <= right:
			player.y = top
			player.vy = 0.0
			player.grounded = true
			player.support = str(platform.get("id", "platform"))
			break
	player.jumpBuffer = maxf(0.0, float(player.get("jumpBuffer", 0.0)) - delta)
	if float(player.get("jumpBuffer", 0.0)) > 0.0 and bool(player.get("grounded", false)):
		player.vy = -float(config.get("jumpSpeed", 1.06))
		player.grounded = false
		player.jumpBuffer = 0.0
		_add_event({"type": "jump", "x": float(player.x), "y": float(player.y)})
	state.player = player
	if _spring_hit(player):
		player = state.player
	if _hazard_hit(player) or float(player.get("y", 0.0)) > 1.08:
		_drop_player()
		return
	_collect_coins()
	_check_exit()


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
	var center := Vector2(float(player.get("x", 0.0)), float(player.get("y", 0.0)) - float(config.get("bodyHeight", 0.09)) * 0.45)
	for raw in _level().get("hazards", []):
		if raw is Dictionary:
			var hazard: Dictionary = raw
			if Rect2(float(hazard.get("x", 0.0)), float(hazard.get("y", 0.8)), float(hazard.get("w", 0.1)), float(hazard.get("h", 0.05))).has_point(center):
				return true
	return false


func _platforms_for_frame() -> Array:
	var result: Array = []
	for raw in _level().get("platforms", []):
		if raw is Dictionary:
			result.append(raw)
	var gear_phase := float(state.get("elapsed", 0.0))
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
		gear.id = "gear"
		result.append(gear)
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
	}
	var coins: Array = []
	for raw in level.get("coins", []):
		if raw is Dictionary:
			var coin: Dictionary = raw.duplicate(true)
			coin.taken = false
			coins.append(coin)
	state.coinsRuntime = coins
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
	var saved_accumulator: Variant = value.get("physicsAccumulator", 0.0)
	_accumulator = clampf(
		float(saved_accumulator) if saved_accumulator is int or saved_accumulator is float else 0.0,
		0.0,
		LOGIC_STEP * float(MAX_FRAME_STEPS)
	)
	return not levels.is_empty()
