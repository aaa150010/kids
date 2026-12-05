class_name RunnerRules
extends GameSession

const VERSION := 3
const LOGIC_HZ := 120
const LOGIC_STEP := 1.0 / float(LOGIC_HZ)
const PLAYER_X := 0.20
const GROUND_Y := 0.0
const GRAVITY := 2.55
const JUMP_SPEED := -1.02
const SLIDE_SECONDS := 0.62
const INPUT_BUFFER := 0.17
const COYOTE_SECONDS := 0.12
const JUMP_HOLD_SECONDS := 0.24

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
			"grounded": true,
			"coyote": COYOTE_SECONDS,
			"jumpHeld": false,
			"jumpAge": 0.0,
			"fastFall": false,
			"slideHeld": false,
		},
		"objects": [],
		"distance": 0.0,
		"coins": 0,
		"score": 0,
		"stageBonus": 0,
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
		"courseDistance": 52.0,
		"completedStages": 0,
		"courseComplete": false,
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
		"jump_release":
			state.player.jumpHeld = false
			if float(state.player.get("vy", 0.0)) < -0.28:
				state.player.vy = float(state.player.vy) * 0.48
			return {"ok":true, "changed":true}
		"slide":
			return slide()
		"slide_release":
			state.player.slideHeld = false
			state.player.slideTimer = minf(float(state.player.get("slideTimer", 0.0)), 0.18)
			return {"ok":true, "changed":true}
	return {"ok": false, "changed": false, "message": "这个操作现在不能用"}


func jump() -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false}
	var player: Dictionary = state.get("player", {})
	if bool(player.get("jumping", false)) or float(player.get("y", 0.0)) < -0.01:
		player.jumpBuffer = INPUT_BUFFER
		player.slideBuffer = 0.0
		state.player = player
		return {"ok": true, "changed": false, "buffered": true, "message": "落地前会接上这次跳跃"}
	if not bool(player.get("grounded", true)) and float(player.get("coyote", 0.0)) <= 0.0:
		player.jumpBuffer = INPUT_BUFFER
		state.player = player
		return {"ok":true, "changed":false, "buffered":true}
	player.jumping = true
	player.sliding = false
	player.vy = JUMP_SPEED
	player.jumpBuffer = 0.0
	player.slideBuffer = 0.0
	player.grounded = false
	player.coyote = 0.0
	player.jumpHeld = true
	player.jumpAge = 0.0
	player.fastFall = false
	state.player = player
	return {"ok": true, "changed": true, "event": "jump"}


func slide() -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false}
	var player: Dictionary = state.get("player", {})
	if bool(player.get("jumping", false)):
		player.slideBuffer = INPUT_BUFFER
		player.jumpBuffer = 0.0
		player.fastFall = true
		player.vy = maxf(float(player.get("vy", 0.0)), 0.40)
		state.player = player
		return {"ok": true, "changed": true, "buffered": true, "message": "松开跳跃，快速落地接滑铲"}
	player.sliding = true
	player.slideHeld = true
	player.slideTimer = SLIDE_SECONDS
	player.slideBuffer = 0.0
	player.jumpBuffer = 0.0
	state.player = player
	return {"ok": true, "changed": true, "event": "slide"}


func cancel_buffered_input() -> void:
	var player: Dictionary = state.get("player", {})
	if not player.is_empty():
		player.jumpBuffer = 0.0
		player.slideBuffer = 0.0
		player.jumpHeld = false
		player.slideHeld = false
		state.player = player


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
	player.coyote = COYOTE_SECONDS if bool(player.get("grounded", true)) else maxf(0.0, float(player.get("coyote", 0.0)) - delta)
	if float(player.get("slideTimer", 0.0)) > 0.0:
		player.slideTimer = maxf(0.0, float(player.get("slideTimer", 0.0)) - delta)
		if float(player.slideTimer) <= 0.0:
			player.sliding = false
	if bool(player.get("jumping", false)):
		player.jumpAge = float(player.get("jumpAge", 0.0)) + delta
		var gravity := GRAVITY
		if bool(player.get("jumpHeld", false)) and float(player.get("vy", 0.0)) < 0.0 and float(player.get("jumpAge", 0.0)) < JUMP_HOLD_SECONDS:
			gravity *= 0.44
		elif float(player.get("vy", 0.0)) > 0.0 or bool(player.get("fastFall", false)):
			gravity *= 1.65
		player.vy = float(player.get("vy", 0.0)) + gravity * delta
		player.y = float(player.get("y", 0.0)) + float(player.get("vy", 0.0)) * delta
		if float(player.get("y", 0.0)) >= GROUND_Y:
			player.y = GROUND_Y
			player.vy = 0.0
			player.jumping = false
			player.grounded = true
			player.fastFall = false
			_add_event({"type": "land", "x": PLAYER_X, "y": 0.80})
			if float(player.get("jumpBuffer", 0.0)) > 0.0:
				player.jumping = true
				player.grounded = false
				player.vy = JUMP_SPEED
				player.jumpBuffer = 0.0
				_add_event({"type": "buffered_jump"})
			elif float(player.get("slideBuffer", 0.0)) > 0.0:
				player.sliding = true
				player.slideTimer = SLIDE_SECONDS
				player.slideBuffer = 0.0
				_add_event({"type": "buffered_slide"})
	state.player = player
	var speed := minf(0.64, float(config.get("speed", 0.38)) + float(state.get("distance", 0.0)) * float(config.get("speedRamp", 0.010)))
	state.distance = float(state.get("distance", 0.0)) + speed * delta
	_spawn_if_needed(delta * speed)
	_tick_objects(delta, speed)
	_check_collisions()
	state.magnetTimer = maxf(0.0, float(state.get("magnetTimer", 0.0)) - delta)
	state.shieldTimer = maxf(0.0, float(state.get("shieldTimer", 0.0)) - delta)
	state.stageDistance = float(state.get("stageDistance", 0.0)) + speed * delta
	if float(state.stageDistance) >= float(state.get("stageTarget", 12.0)):
		state.stage = int(state.get("stage", 1)) + 1
		state.stageDistance = 0.0
		state.stageTarget = float(state.get("stageTarget", 12.0)) + 4.0
		state.stageBonus = int(state.get("stageBonus", 0)) + 100
		_add_event({"type": "stage", "stage": int(state.stage), "bonus": 100})
	state.score = int(state.distance * 10.0) + int(state.coins) * 20 + int(state.get("stageBonus", 0))
	if float(state.distance) >= float(state.get("courseDistance", 52.0)) and int(state.get("stage", 1)) >= 3:
		state.courseComplete = true
		_finish("森林练习路线完成")
		return true
	if int(player.get("hearts", 0)) <= 0:
		_finish("小飞跑撞到了太多障碍")
	return true


func _spawn_if_needed(travel: float) -> void:
	var next_spawn := float(state.get("nextSpawn", 0.0)) - travel
	state.nextSpawn = next_spawn
	if next_spawn > 0.0:
		return
	var templates: Array = config.get("templates", [])
	if templates.is_empty():
		state.nextSpawn = 1.0
		return
	var available: Array = []
	for entry in templates:
		if entry is Dictionary and int(entry.get("stage", 1)) <= int(state.stage):
			available.append(entry)
	if available.is_empty():
		state.nextSpawn = 0.5
		return
	var sequence_index := int(state.templateIndex)
	var template: Dictionary = available[sequence_index % available.size()]
	var template_id := str(template.get("id", "chunk"))
	var objects: Array = state.get("objects", [])
	var offset := 0.0 if sequence_index == 0 else 0.65
	var latest := 0.0
	for raw in template.get("obstacles", []):
		if raw is Dictionary:
			var x := float(raw.get("x", 0.6))
			latest = maxf(latest, x)
			objects.append({
				"id": "%s-obstacle-%s" % [template_id, objects.size()],
				"type": "obstacle",
				"kind": str(raw.get("kind", "low")),
				"x": x + offset,
				"y": 0.0,
				"radius": 0.055,
			})
	for raw in template.get("coins", []):
		if raw is Dictionary:
			var x := float(raw.get("x", 0.6))
			latest = maxf(latest, x)
			objects.append({
				"id": "%s-coin-%s" % [template_id, objects.size()],
				"type": "coin",
				"x": x + offset,
				"y": float(raw.get("y", 0.7)),
				"radius": 0.025,
			})
	state.objects = objects
	state.templateIndex = sequence_index + 1
	state.nextSpawn = maxf(0.55, latest - 0.55 + float(config.get("obstacleGap", 0.78)) + offset - 0.65)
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
		var is_coin := str(object.get("type", "")) == "coin"
		var magnet := float(state.get("magnetTimer", 0.0)) > 0.0
		var reach := (0.16 if magnet else 0.060) if is_coin else 0.036
		if absf(x - PLAYER_X) > reach:
			kept.append(object)
			continue
		if is_coin:
			if magnet or _coin_reached(player, object):
				state.coins = int(state.get("coins", 0)) + 1
				state.combo = int(state.get("combo", 0)) + 1
				_add_event({"type": "coin", "x": x, "y": float(object.get("y", 0.7))})
				if int(state.combo) in [10, 25, 50]:
					state.magnetTimer = 4.0
					_add_event({"type": "magnet", "seconds": 4, "x": PLAYER_X, "y": 0.72})
				if int(state.coins) in [15, 35, 60]:
					state.shieldTimer = 5.0
					_add_event({"type": "shield", "seconds": 5, "x": PLAYER_X, "y": 0.72})
			else:
				kept.append(object)
			continue
		if float(player.get("invuln", 0.0)) <= 0.0 and _obstacle_hits(player, object):
			if float(state.get("shieldTimer", 0.0)) > 0.0:
				state.shieldTimer = 0.0
				_add_event({"type": "shield_hit", "x": x, "y": 0.72})
				continue
			player.hearts = maxi(0, int(player.get("hearts", 0)) - 1)
			player.invuln = 1.15
			player.sliding = false
			state.player = player
			state.combo = 0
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
	return not bool(player.get("sliding", false)) and float(player.get("y", 0.0)) > -0.055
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
		"completedStages": mini(3, int(state.get("stage", 1))) if bool(state.get("courseComplete", false)) else maxi(0, int(state.get("stage", 1)) - 1),
		"hearts": int(state.get("player", {}).get("hearts", 0)),
	}


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value.events = []
	value.runnerVersion = VERSION
	return value


func restore(value: Dictionary) -> bool:
	if not _int(value.get("runnerVersion", null)) in [2, VERSION]:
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
	config = _sanitize_config(state.get("config", {}), str(state.get("difficulty", "normal")))
	for key in ["grounded", "jumpHeld", "fastFall", "slideHeld"]:
		if not state.player.has(key):
			state.player[key] = key == "grounded"
	for key in ["coyote", "jumpAge"]:
		if not state.player.has(key):
			state.player[key] = 0.0
	state.config = config
	_accumulator = 0.0
	return true


func _sanitize_config(value: Variant, difficulty: String) -> Dictionary:
	var source: Dictionary = value if value is Dictionary else {}
	var level: Dictionary = source.get("difficulty", {}).get(difficulty, {}) if source.get("difficulty") is Dictionary else source
	var templates: Variant = source.get("templates", [])
	var stages: Variant = source.get("stages", [])
	return {
		"speed": clampf(float(level.get("speed", 0.38)), 0.22, 0.70),
		"speedRamp": clampf(float(level.get("speedRamp", 0.010)), 0.002, 0.030),
		"obstacleGap": clampf(float(level.get("obstacleGap", 0.78)), 0.48, 1.30),
		"maxHearts": clampi(int(level.get("maxHearts", 3)), 2, 5),
		"templates": templates if templates is Array else [],
		"stages": stages if stages is Array else [],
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
