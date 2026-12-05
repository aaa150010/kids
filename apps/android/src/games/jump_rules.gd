class_name JumpRules
extends GameSession

const VERSION := 2
const MODE := "arcade"
const GRAVITY := 1.75
const CANNON_MIN := 0.18
const CANNON_MAX := 0.90
const PLATFORM_Y := 0.74

var config: Dictionary = {}


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var content_value: Variant = context.get("content", {})
	var content: Dictionary = content_value if content_value is Dictionary else {}
	config = _make_config(content, str(context.get("difficulty", "normal")))
	var platforms := _initial_platforms()
	var player := {
		"x": float(platforms[0].get("x", 0.12)) + float(platforms[0].get("width", 0.18)) * 0.5,
		"y": float(platforms[0].get("y", PLATFORM_Y)),
		"vx": 0.0,
		"vy": 0.0,
		"charge": 0.0,
		"charging": false,
		"onGround": true,
		"platform": 0,
	}
	state.merge({
		"jumpVersion": VERSION,
		"gameId": "jump",
		"modeId": MODE,
		"phase": "ready",
		"player": player,
		"platforms": platforms,
		"nextPlatform": 1,
		"camera": 0.0,
		"score": 0,
		"combo": 0,
		"maxCombo": 0,
		"elapsed": 0.0,
		"jumps": 0,
		"perfects": 0,
		"chargeSeconds": float(config.get("chargeSeconds", 0.72)),
		"gravity": float(config.get("gravity", GRAVITY)),
		"difficulty": str(context.get("difficulty", "normal")),
		"config": config,
		"reason": "",
		"reported": false,
		"winner": -1,
		"milestones": [],
		"boostTimer": 0.0,
		"rescueCharges": int(config.get("rescueCharges", 1)),
		"stage": 1,
		"events": [],
	}, true)
	_sync_rng_state()
	return state


func handle_input(action: Dictionary) -> Dictionary:
	match str(action.get("type", "")):
		"start":
			return start_run()
		"press":
			return press()
		"release":
			return release()
		"cancel":
			return cancel_charge()
	return {"ok": false, "changed": false, "message": "按住蓄力，松手起跳"}


func start_run() -> Dictionary:
	if str(state.get("phase", "")) != "ready":
		return {"ok": false, "changed": false, "message": "这一局已经开始啦"}
	state.phase = "playing"
	state.elapsed = 0.0
	return {"ok": true, "changed": true, "started": true}


func press() -> Dictionary:
	if str(state.get("phase", "")) == "ready":
		start_run()
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一局已经结束啦"}
	var player: Dictionary = state.get("player", {}).duplicate(true)
	if not bool(player.get("onGround", false)):
		return {"ok": true, "changed": false, "message": "小方块还在空中"}
	player.charging = true
	player.charge = 0.0
	state.player = player
	return {"ok": true, "changed": true, "charging": true}


func release() -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一局已经结束啦"}
	var player: Dictionary = state.get("player", {}).duplicate(true)
	if not bool(player.get("onGround", false)):
		return {"ok": true, "changed": false, "message": "已经跳起来了"}
	var charge := clampf(float(player.get("charge", 0.0)), 0.0, 1.0)
	var power := CANNON_MIN + (CANNON_MAX - CANNON_MIN) * charge
	if float(state.get("boostTimer", 0.0)) > 0.0:
		power *= 1.12
	player.charging = false
	player.onGround = false
	player.vx = power
	player.vy = -1.12 - charge * 0.25
	player.charge = 0.0
	state.player = player
	state.jumps = int(state.get("jumps", 0)) + 1
	state.events = (state.get("events", []) as Array) + [{
		"type": "jump",
		"charge": charge,
		"power": power,
		"x": float(player.get("x", 0.0)),
		"y": float(player.get("y", PLATFORM_Y)),
	}]
	return {"ok": true, "changed": true, "charge": charge, "power": power}


func cancel_charge() -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false}
	var player: Dictionary = state.get("player", {}).duplicate(true)
	if not bool(player.get("charging", false)):
		return {"ok": true, "changed": false}
	player.charging = false
	player.charge = 0.0
	state.player = player
	state.events = (state.get("events", []) as Array) + [{"type": "cancel"}]
	return {"ok": true, "changed": true, "cancelled": true}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing":
		return false
	var step := clampf(delta, 0.0, 0.12)
	if step <= 0.0:
		return false
	state.elapsed = float(state.get("elapsed", 0.0)) + step
	state.boostTimer = maxf(0.0, float(state.get("boostTimer", 0.0)) - step)
	_move_platforms()
	var player: Dictionary = state.get("player", {}).duplicate(true)
	if bool(player.get("charging", false)):
		player.charge = minf(1.0, float(player.get("charge", 0.0)) + step / maxf(0.15, float(state.get("chargeSeconds", 0.72))))
		state.player = player
		return true
	if bool(player.get("onGround", false)):
		return true
	var old_y := float(player.get("y", PLATFORM_Y))
	player.x = float(player.get("x", 0.0)) + float(player.get("vx", 0.0)) * step
	player.vy = float(player.get("vy", 0.0)) + float(state.get("gravity", GRAVITY)) * step
	player.y = old_y + float(player.get("vy", 0.0)) * step
	var landing := _landing_for(player, old_y)
	if not landing.is_empty():
		player.x = float(landing.get("x", player.x))
		player.y = float(landing.get("y", PLATFORM_Y))
		player.vx = 0.0
		player.vy = 0.0
		player.onGround = true
		player.platform = int(landing.get("index", player.get("platform", 0)))
		_land(landing)
	elif float(player.get("y", 0.0)) > 1.12:
		if _rescue_player(player):
			state.player = player
			state.camera = maxf(float(state.get("camera", 0.0)), float(player.get("x", 0.0)) - 0.34)
			_sync_rng_state()
			return true
		_finish("小方块掉到花园外面了")
		return true
	state.player = player
	state.camera = maxf(float(state.get("camera", 0.0)), float(player.get("x", 0.0)) - 0.34)
	_ensure_platforms()
	_sync_rng_state()
	return true


func score() -> int:
	return int(state.get("score", 0))


func restore(value: Dictionary) -> bool:
	if not super.restore(value):
		return false
	var saved_config: Variant = state.get("config", {})
	config = saved_config if saved_config is Dictionary else {}
	var player_value: Variant = state.get("player", null)
	var platforms_value: Variant = state.get("platforms", null)
	if not player_value is Dictionary or not platforms_value is Array or (platforms_value as Array).size() < 2:
		return _reject_restore()
	var player: Dictionary = player_value
	if not _finite(player.get("x")) or not _finite(player.get("y")):
		return _reject_restore()
	if int(value.get("rescueCharges", 0)) < 0 or int(value.get("stage", 1)) < 1:
		return _reject_restore()
	for raw in platforms_value:
		if not raw is Dictionary:
			return _reject_restore()
		var platform: Dictionary = raw
		if not _finite(platform.get("x")) or not _finite(platform.get("y")) or not _finite(platform.get("width")):
			return _reject_restore()
	return true


func result() -> Dictionary:
	if str(state.get("phase", "")) != "result":
		return {}
	return {
		"score": int(state.get("score", 0)),
		"elapsed": float(state.get("elapsed", 0.0)),
		"jumps": int(state.get("jumps", 0)),
		"perfects": int(state.get("perfects", 0)),
		"maxCombo": int(state.get("maxCombo", 0)),
		"reason": str(state.get("reason", "跳到哪里算哪里")),
	}


func _land(landing: Dictionary) -> void:
	var target_index := int(landing.get("index", -1))
	if target_index <= int(state.get("nextPlatform", 1)) - 1:
		return
	var center := float(landing.get("x", 0.0))
	var ideal := float(landing.get("center", center))
	var perfect := absf(center - ideal) <= float(state.get("config", {}).get("perfectWindow", 0.045))
	state.combo = int(state.get("combo", 0)) + 1 if perfect else 1
	state.maxCombo = maxi(int(state.get("maxCombo", 0)), int(state.get("combo", 0)))
	state.perfects = int(state.get("perfects", 0)) + (1 if perfect else 0)
	var points := 10 + int(state.get("combo", 0)) * 2 + (15 if perfect else 0)
	state.score = int(state.get("score", 0)) + points
	state.nextPlatform = target_index + 1
	var milestones: Array = state.get("milestones", [])
	for threshold in [5, 10, 20, 40, 80]:
		if int(state.get("jumps", 0)) >= threshold and not milestones.has(threshold):
			milestones.append(threshold)
			state.score = int(state.get("score", 0)) + 100
			if threshold % 10 == 0:
				state.boostTimer = 10.0
	state.milestones = milestones
	state.player.platform = target_index
	if str(landing.get("kind", "normal")) == "spring":
		state.boostTimer = 8.0
	state.stage = 1 + int(int(state.get("jumps", 0)) / 12)
	state.events = (state.get("events", []) as Array) + [{"type": "land", "index": target_index, "perfect": perfect, "combo": int(state.combo), "stage": int(state.stage), "kind": str(landing.get("kind", "normal"))}]
	_ensure_platforms()


func _rescue_player(player: Dictionary) -> bool:
	if int(state.get("rescueCharges", 0)) <= 0:
		return false
	var platforms: Array = state.get("platforms", [])
	if platforms.is_empty():
		return false
	var target_index := clampi(int(player.get("platform", 0)) + 1, 0, platforms.size() - 1)
	var platform: Dictionary = platforms[target_index]
	player.x = float(platform.get("x", 0.0)) + float(platform.get("width", 0.16)) * 0.5
	player.y = float(platform.get("y", PLATFORM_Y))
	player.vx = 0.0
	player.vy = 0.0
	player.onGround = true
	player.platform = target_index
	state.rescueCharges = int(state.rescueCharges) - 1
	state.combo = 0
	state.jumps = int(state.get("jumps", 0)) + 1
	state.nextPlatform = maxi(int(state.get("nextPlatform", 1)), target_index + 1)
	state.stage = 1 + int(int(state.jumps) / 12)
	state.events = (state.get("events", []) as Array) + [{"type": "rescue", "platform": target_index, "stage": int(state.stage)}]
	_ensure_platforms()
	return true


func _landing_for(player: Dictionary, old_y: float) -> Dictionary:
	var platforms: Array = state.get("platforms", [])
	var x := float(player.get("x", 0.0))
	var y := float(player.get("y", 0.0))
	var current := int(player.get("platform", 0))
	for index in range(current + 1, platforms.size()):
		var platform_value: Variant = platforms[index]
		if not platform_value is Dictionary:
			continue
		var platform: Dictionary = platform_value
		var left := float(platform.get("x", 0.0))
		var right := left + float(platform.get("width", 0.16))
		var top := float(platform.get("y", PLATFORM_Y))
		if x >= left and x <= right and old_y <= top + 0.02 and y >= top - 0.01:
			return {
				"index": index,
				"x": x,
				"y": top,
				"center": left + float(platform.get("width", 0.16)) * 0.5,
				"kind": str(platform.get("kind", "normal")),
			}
	return {}


func _initial_platforms() -> Array:
	var result: Array = [
		{"x": 0.10, "y": PLATFORM_Y, "width": 0.18},
		{"x": 0.33, "y": PLATFORM_Y, "width": 0.16},
	]
	return result


func _move_platforms() -> void:
	var platforms: Array = state.get("platforms", [])
	var player: Dictionary = state.get("player", {})
	for index in platforms.size():
		var platform: Dictionary = platforms[index]
		if str(platform.get("kind", "normal")) != "moving":
			continue
		var previous := float(platform.get("x", 0.0))
		platform.x = float(platform.get("baseX", previous)) + sin(float(state.get("elapsed", 0.0)) * float(platform.get("speed", 1.0))) * float(platform.get("amplitude", 0.0))
		if bool(player.get("onGround", false)) and int(player.get("platform", -1)) == index:
			player.x = float(player.get("x", 0.0)) + float(platform.x) - previous
		platforms[index] = platform
	state.platforms = platforms
	state.player = player


func _ensure_platforms() -> void:
	var platforms: Array = state.get("platforms", [])
	var target_count := maxi(6, int(state.get("nextPlatform", 1)) + 6)
	while platforms.size() < target_count:
		var last: Dictionary = platforms[platforms.size() - 1] if not platforms.is_empty() else {"x": 0.1}
		var sequence: Array = config.get("sequence", [])
		var step: Dictionary = sequence[(platforms.size() - 1) % sequence.size()] if not sequence.is_empty() else {}
		var gap := float(step.get("gap", 0.13)) if not step.is_empty() else random.generator.randf_range(float(config.get("gapMin", 0.13)), float(config.get("gapMax", 0.25)))
		platforms.append({
			"x": float(last.get("x", 0.1)) + float(last.get("width", 0.16)) + gap,
			"y": float(step.get("y", PLATFORM_Y)),
			"width": float(step.get("width", 0.18)) if not step.is_empty() else random.generator.randf_range(0.14, 0.22),
			"kind": str(step.get("kind", "normal")),
			"baseX": float(last.get("x", 0.1)) + float(last.get("width", 0.16)) + gap,
			"amplitude": float(step.get("amplitude", 0.0)),
			"speed": float(step.get("speed", 1.0)),
		})
	state.platforms = platforms
	_sync_rng_state()


func _finish(reason: String) -> void:
	if str(state.get("phase", "")) == "result":
		return
	state.phase = "result"
	state.reason = reason
	state.winner = -1
	state.events = (state.get("events", []) as Array) + [{
		"type": "failed",
		"x": float((state.get("player", {}) as Dictionary).get("x", 0.0)),
		"y": float((state.get("player", {}) as Dictionary).get("y", 1.1)),
	}]


func _make_config(content: Dictionary, difficulty: String) -> Dictionary:
	var source_value: Variant = content.get("config", {})
	var source: Dictionary = source_value if source_value is Dictionary else {}
	var gap_min := float(source.get("gapMin", 0.13))
	var gap_max := float(source.get("gapMax", 0.25))
	match difficulty:
		"easy":
			gap_min = 0.10
			gap_max = 0.20
		"challenge":
			gap_min = 0.16
			gap_max = 0.30
	gap_min = float(GameTuning.value("jump", difficulty, "gapMin", gap_min))
	gap_max = float(GameTuning.value("jump", difficulty, "gapMax", gap_max))
	return {
		"gapMin": clampf(gap_min, 0.08, 0.32),
		"gapMax": clampf(maxf(gap_min, gap_max), 0.10, 0.34),
		"chargeSeconds": clampf(float(GameTuning.value("jump", difficulty, "chargeSeconds", source.get("chargeSeconds", 0.72))), 0.35, 1.2),
		"gravity": clampf(float(GameTuning.value("jump", difficulty, "gravity", source.get("gravity", GRAVITY))), 1.2, 2.4),
		"perfectWindow": clampf(float(GameTuning.value("jump", difficulty, "perfectWindow", source.get("perfectWindow", 0.045))), 0.02, 0.10),
		"rescueCharges": clampi(int(_difficulty_value(source, difficulty, "rescueCharges", 1)), 0, 3),
		"sequence": source.get("sequence", []),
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


func _finite(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


func _reject_restore() -> bool:
	state = {}
	return false
