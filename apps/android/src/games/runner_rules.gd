class_name RunnerRules
extends GameSession

const VERSION := 2
const LOGIC_HZ := 120
const LOGIC_STEP := 1.0 / float(LOGIC_HZ)
const PLAYER_X := 0.20
const GROUND_Y := 0.0
const GRAVITY := 2.55
const JUMP_SPEED := -1.02
const SLIDE_SECONDS := 0.62

var config: Dictionary = {}
var _accumulator := 0.0


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var players_value: Variant = context.get("players", [])
	if not players_value is Array or players_value.size() != 1:
		return _empty("森林小飞跑是单人街机，只能选一位小朋友")
	var difficulty := str(context.get("difficulty", "normal"))
	if difficulty not in ["easy", "normal", "challenge"]:
		difficulty = GameTuning.resolve("auto", players_value)
	config = _sanitize_config(context.get("config", {}), difficulty)
	state.merge({
		"runnerVersion": VERSION,
		"gameId": "runner",
		"modeId": "arcade",
		"phase": "playing",
		"difficulty": difficulty,
		"player": {
			"x": PLAYER_X,
			"y": GROUND_Y,
			"vy": 0.0,
			"jumping": false,
			"sliding": false,
			"slideTimer": 0.0,
			"invuln": 1.0,
			"hearts": int(config.get("maxHearts", 3)),
			"maxHearts": int(config.get("maxHearts", 3)),
			"jumpBuffer": 0.0,
			"slideBuffer": 0.0,
			"coyote": 0.0,
		},
		"objects": [],
		"distance": 0.0,
		"coins": 0,
		"score": 0,
		"combo": 0,
		"elapsed": 0.0,
		"nextSpawn": 0.65,
		"templateIndex": 0,
		"events": [],
		"config": config,
		"winner": -1,
		"reason": "",
		"reported": false,
		"magnetTimer": 0.0,
		"shieldTimer": 0.0,
		"stage": 1,
		"stageDistance": 0.0,
		"stageTarget": 12.0,
	}, true)
	_accumulator = 0.0
	return state


func _empty(message: String) -> Dictionary:
	state = {
		"runnerVersion": VERSION,
		"gameId": "runner",
		"modeId": "arcade",
		"phase": "result",
		"player": {},
		"objects": [],
		"distance": 0.0,
		"coins": 0,
		"score": 0,
		"elapsed": 0.0,
		"reason": message,
		"loadError": message,
		"reported": false,
	}
	return state


func handle_input(action: Dictionary) -> Dictionary:
	match str(action.get("type", "")):
		"jump":
			return jump()
		"slide":
			return slide()
	return {"ok": false, "changed": false, "message": "这个操作现在不能用"}


func jump() -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false}
	var player: Dictionary = state.get("player", {})
	if bool(player.get("jumping", false)) or float(player.get("y", 0.0)) < -0.01:
		player.jumpBuffer = 0.13
		state.player = player
		return {"ok": true, "changed": false, "buffered": true, "message": "落地前会接上这次跳跃"}
	player.jumping = true
	player.sliding = false
	player.vy = JUMP_SPEED
	player.jumpBuffer = 0.0
	player.coyote = 0.0
	state.player = player
	return {"ok": true, "changed": true, "event": "jump"}


func slide() -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false}
	var player: Dictionary = state.get("player", {})
	if bool(player.get("jumping", false)):
		player.slideBuffer = 0.13
		state.player = player
		return {"ok": true, "changed": false, "buffered": true, "message": "落地时会接上滑铲"}
	player.sliding = true
	player.slideTimer = SLIDE_SECONDS
	player.slideBuffer = 0.0
	state.player = player
	return {"ok": true, "changed": true, "event": "slide"}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing" or delta <= 0.0:
		return false
	_accumulator = minf(_accumulator + delta, 0.25)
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
	var player: Dictionary = state.get("player", {})
	player.invuln = maxf(0.0, float(player.get("invuln", 0.0)) - delta)
	player.jumpBuffer = maxf(0.0, float(player.get("jumpBuffer", 0.0)) - delta)
	player.slideBuffer = maxf(0.0, float(player.get("slideBuffer", 0.0)) - delta)
	player.coyote = maxf(0.0, float(player.get("coyote", 0.0)) - delta)
	if float(player.get("slideTimer", 0.0)) > 0.0:
		player.slideTimer = maxf(0.0, float(player.get("slideTimer", 0.0)) - delta)
		if float(player.slideTimer) <= 0.0:
			player.sliding = false
	if bool(player.get("jumping", false)):
		player.vy = float(player.get("vy", 0.0)) + GRAVITY * delta
		player.y = float(player.get("y", 0.0)) + float(player.get("vy", 0.0)) * delta
		if float(player.get("y", 0.0)) >= GROUND_Y:
			player.y = GROUND_Y
			player.vy = 0.0
			player.jumping = false
			player.coyote = 0.08
			if float(player.get("jumpBuffer", 0.0)) > 0.0:
				player.jumping = true
				player.vy = JUMP_SPEED
				player.jumpBuffer = 0.0
				player.coyote = 0.0
			elif float(player.get("slideBuffer", 0.0)) > 0.0:
				player.sliding = true
				player.slideTimer = SLIDE_SECONDS
				player.slideBuffer = 0.0
	state.player = player
	var speed := float(config.get("speed", 0.38)) + minf(0.22, float(state.get("distance", 0.0)) * float(config.get("speedRamp", 0.010)))
	state.distance = float(state.get("distance", 0.0)) + speed * delta
	_spawn_if_needed(delta)
	_tick_objects(delta, speed)
	_check_collisions()
	state.score = int(state.get("distance", 0.0) * 10.0) + int(state.get("coins", 0)) * 20
	state.magnetTimer = maxf(0.0, float(state.get("magnetTimer", 0.0)) - delta)
	state.shieldTimer = maxf(0.0, float(state.get("shieldTimer", 0.0)) - delta)
	state.stageDistance = float(state.get("stageDistance", 0.0)) + speed * delta
	if float(state.stageDistance) >= float(state.get("stageTarget", 12.0)):
		state.stage = int(state.get("stage", 1)) + 1
		state.stageDistance = 0.0
		state.stageTarget = float(state.get("stageTarget", 12.0)) + 4.0
		state.score = int(state.get("score", 0)) + 100
		_add_event({"type": "stage", "stage": int(state.stage), "bonus": 100})
	if int(player.get("hearts", 0)) <= 0:
		_finish("小飞跑撞到了太多障碍")


func _spawn_if_needed(delta: float) -> void:
	var next_spawn := float(state.get("nextSpawn", 0.0)) - delta
	state.nextSpawn = next_spawn
	if next_spawn > 0.0:
		return
	var templates: Array = config.get("templates", [])
	if templates.is_empty():
		state.nextSpawn = 1.0
		return
	var template_index := int(random.generator.randi_range(0, templates.size() - 1))
	var template: Dictionary = templates[template_index] if templates[template_index] is Dictionary else {}
	var template_id := str(template.get("id", "chunk"))
	var objects: Array = state.get("objects", [])
	for raw in template.get("obstacles", []):
		if raw is Dictionary:
			objects.append({
				"id": "%s-obstacle-%s" % [template_id, int(state.get("templateIndex", 0))],
				"type": "obstacle",
				"kind": str(raw.get("kind", "low")),
				"x": float(raw.get("x", 0.6)),
				"y": 0.0,
				"radius": 0.055,
			})
	for raw in template.get("coins", []):
		if raw is Dictionary:
			objects.append({
				"id": "%s-coin-%s" % [template_id, int(state.get("templateIndex", 0))],
				"type": "coin",
				"x": float(raw.get("x", 0.6)),
				"y": float(raw.get("y", 0.7)),
				"radius": 0.025,
			})
	state.objects = objects
	state.templateIndex = int(state.get("templateIndex", 0)) + 1
	state.nextSpawn = maxf(0.22, float(config.get("obstacleGap", 0.78)) / maxf(0.25, float(config.get("speed", 0.38))))
	_add_event({"type": "chunk", "id": template_id})


func _tick_objects(delta: float, speed: float) -> void:
	var objects: Array = state.get("objects", [])
	var kept: Array = []
	for raw in objects:
		if not raw is Dictionary:
			continue
		var object: Dictionary = raw
		object.x = float(object.get("x", 0.0)) - speed * delta
		if float(object.get("x", 0.0)) > -0.18:
			kept.append(object)
	state.objects = kept


func _check_collisions() -> void:
	var player: Dictionary = state.get("player", {})
	var objects: Array = state.get("objects", [])
	var kept: Array = []
	for raw in objects:
		if not raw is Dictionary:
			continue
		var object: Dictionary = raw
		var x := float(object.get("x", 0.5))
		if absf(x - PLAYER_X) > 0.075:
			kept.append(object)
			continue
		if str(object.get("type", "")) == "coin":
			var magnet := float(state.get("magnetTimer", 0.0)) > 0.0
			if magnet or _coin_reached(player, object):
				state.coins = int(state.get("coins", 0)) + 1
				state.combo = int(state.get("combo", 0)) + 1
				_add_event({"type": "coin", "x": x, "y": float(object.get("y", 0.7))})
			else:
				kept.append(object)
			continue
		if float(state.get("shieldTimer", 0.0)) > 0.0:
			kept.append(object)
			continue
		if float(player.get("invuln", 0.0)) <= 0.0 and _obstacle_hits(player, object):
			player.hearts = maxi(0, int(player.get("hearts", 0)) - 1)
			player.invuln = 1.15
			player.sliding = false
			state.player = player
			state.combo = 0
			if int(state.get("combo", 0)) in [10, 25, 50]:
				state.magnetTimer = 4.0
				_add_event({"type": "magnet", "seconds": 4})
			if int(state.get("coins", 0)) in [15, 35, 60]:
				state.shieldTimer = 5.0
				_add_event({"type": "shield", "seconds": 5})
			_add_event({"type": "hit", "x": x, "y": 0.5})
		else:
			kept.append(object)
	state.objects = kept


func _coin_reached(player: Dictionary, coin: Dictionary) -> bool:
	var target_y := float(coin.get("y", 0.7))
	var player_y := 0.80 + float(player.get("y", 0.0))
	return absf(player_y - target_y) < 0.18


func _obstacle_hits(player: Dictionary, obstacle: Dictionary) -> bool:
	var kind := str(obstacle.get("kind", "low"))
	if kind == "high":
		return not bool(player.get("sliding", false))
	return float(player.get("y", 0.0)) > -0.12 or bool(player.get("sliding", false))


func _finish(reason: String) -> void:
	if str(state.get("phase", "")) == "result":
		return
	state.phase = "result"
	state.reason = reason
	state.winner = -1
	_add_event({"type": "finished", "reason": reason})


func result() -> Dictionary:
	if str(state.get("phase", "")) != "result":
		return {}
	return {
		"winner": -1,
		"phase": "result",
		"reason": str(state.get("reason", "森林小飞跑结束")),
		"score": int(state.get("score", 0)),
		"distance": float(state.get("distance", 0.0)),
		"coins": int(state.get("coins", 0)),
		"elapsed": float(state.get("elapsed", 0.0)),
		"hearts": int(state.get("player", {}).get("hearts", 0)),
	}


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value.events = []
	value.runnerVersion = VERSION
	return value


func restore(value: Dictionary) -> bool:
	if _int(value.get("runnerVersion", null)) != VERSION:
		return false
	if not super.restore(value):
		return false
	var players_value: Variant = state.get("players", null)
	if not players_value is Array or (players_value as Array).size() != 1:
		return _reject()
	var player: Variant = state.get("player", null)
	if not player is Dictionary or not state.get("objects") is Array:
		return _reject()
	if not _finite(player.get("x")) or not _finite(player.get("y")) or not _finite(player.get("vy")):
		return _reject()
	if float(player.get("x", -1)) < 0.0 or float(player.get("x", 2)) > 1.0:
		return _reject()
	if float(player.get("y", 1)) > 0.1 or float(player.get("y", -1)) < -0.8:
		return _reject()
	if int(player.get("hearts", -1)) < 0 or int(player.get("maxHearts", 0)) < 1:
		return _reject()
	if str(state.get("gameId", "")) != "runner" or str(state.get("modeId", "")) != "arcade":
		return _reject()
	state.phase = "result" if str(state.get("phase", "")) == "result" else "playing"
	state.config = _sanitize_config(state.get("config", {}), str(state.get("difficulty", "normal")))
	return true


func _sanitize_config(value: Variant, difficulty: String) -> Dictionary:
	var source: Dictionary = value if value is Dictionary else {}
	var level: Dictionary = source.get("difficulty", {}).get(difficulty, {}) if source.get("difficulty") is Dictionary else {}
	var templates: Variant = source.get("templates", [])
	return {
		"speed": clampf(float(level.get("speed", 0.38)), 0.22, 0.70),
		"speedRamp": clampf(float(level.get("speedRamp", 0.010)), 0.002, 0.030),
		"obstacleGap": clampf(float(level.get("obstacleGap", 0.78)), 0.48, 1.30),
		"maxHearts": clampi(int(level.get("maxHearts", 3)), 2, 5),
		"templates": templates if templates is Array else [],
	}


func drain_events() -> Array:
	var value: Array = state.get("events", []).duplicate(true)
	state.events = []
	return value


func _add_event(event: Dictionary) -> void:
	var events: Array = state.get("events", [])
	events.append(event)
	state.events = events


func _reject() -> bool:
	state = {}
	_accumulator = 0.0
	return false


static func _finite(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


static func _int(value: Variant) -> int:
	if value is int:
		return int(value)
	if value is float and is_finite(float(value)):
		return int(value)
	return -2147483648
