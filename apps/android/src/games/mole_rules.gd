class_name MoleRules
extends GameSession

const VERSION := 1
const MODE := "arcade"
const EVENT_LIMIT := 48

var config: Dictionary = {}
var content_data: Dictionary = {}


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var players_value: Variant = context.get("players", [])
	var players_array: Array = players_value if players_value is Array else []
	var difficulty := str(context.get("difficulty", "normal"))
	if not difficulty in ["easy", "normal", "challenge"]:
		difficulty = GameTuning.resolve("auto", players_array)
	var content_value: Variant = context.get("content", {})
	content_data = content_value.duplicate(true) if content_value is Dictionary else {}
	config = _build_config(content_data, difficulty)
	state.merge({
		"moleVersion": VERSION,
		"gameId": "mole",
		"modeId": MODE,
		"phase": "playing",
		"score": 0,
		"elapsed": 0.0,
		"remaining": float(config.get("roundSeconds", 60.0)),
		"stage": 1,
		"stageElapsed": 0.0,
		"nextSpawn": 0.35,
		"active": [],
		"nextId": 1,
		"hits": 0,
		"misses": 0,
		"bombs": 0,
		"combo": 0,
		"maxCombo": 0,
		"reported": false,
		"difficulty": difficulty,
		"config": config,
		"events": [],
	}, true)
	state.erase("content")
	_sync_rng_state()
	return state


func handle_input(action: Dictionary) -> Dictionary:
	match str(action.get("type", "")):
		"hit":
			return hit_hole(int(_number(action.get("hole", -1.0), -1.0)))
		"start":
			return {"ok": true, "changed": false}
	return {"ok": false, "changed": false, "message": "这个操作现在不能用"}


func hole_count() -> int:
	return int(config.get("columns", 3)) * int(config.get("rows", 3))


func active_for_hole(hole: int) -> Dictionary:
	var active_value: Variant = state.get("active", [])
	var active: Array = active_value if active_value is Array else []
	for raw in active:
		if raw is Dictionary and int(raw.get("hole", -1)) == hole:
			return raw
	return {}


func hit_hole(hole: int) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一局已经结束啦"}
	if hole < 0 or hole >= hole_count():
		return {"ok": false, "changed": false, "message": "请点一个地鼠洞"}
	var active_value: Variant = state.get("active", [])
	var active: Array = active_value if active_value is Array else []
	for index in active.size():
		var raw: Variant = active[index]
		if not raw is Dictionary or int(raw.get("hole", -1)) != hole:
			continue
		var mole: Dictionary = raw
		active.remove_at(index)
		state.active = active
		if str(mole.get("kind", "")) == "bomb":
			var penalty := int(config.get("bombPenalty", 10))
			state.bombs = int(state.get("bombs", 0)) + 1
			state.score = maxi(0, int(state.get("score", 0)) - penalty)
			state.combo = 0
			_add_event({"type": "bomb", "hole": hole, "penalty": penalty})
			return {"ok": true, "changed": true, "bomb": true}
		var points := int(mole.get("value", 10))
		state.combo = int(state.get("combo", 0)) + 1
		state.maxCombo = maxi(int(state.get("maxCombo", 0)), int(state.combo))
		var multiplier := 1.0 + minf(1.5, float(int(state.combo) - 1) * 0.18)
		var gained := int(round(float(points) * multiplier))
		state.score = int(state.get("score", 0)) + gained
		state.hits = int(state.get("hits", 0)) + 1
		_add_event({"type": "hit", "hole": hole, "value": gained, "combo": int(state.combo), "kind": str(mole.get("kind", "mole"))})
		return {"ok": true, "changed": true, "points": gained, "combo": int(state.combo)}
	return {"ok": false, "changed": false, "message": "这个洞现在是空的"}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing":
		return false
	var step := clampf(delta, 0.0, 0.12)
	if step <= 0.0:
		return false
	state.elapsed = float(state.get("elapsed", 0.0)) + step
	state.remaining = maxf(0.0, float(state.get("remaining", 0.0)) - step)
	state.stageElapsed = float(state.get("stageElapsed", 0.0)) + step
	_expire_moles()
	_spawn_due()
	if float(state.stageElapsed) >= float(config.get("stageSeconds", 12.0)):
		state.stage = int(state.get("stage", 1)) + 1
		state.stageElapsed = 0.0
		_add_event({"type": "stage", "stage": int(state.stage)})
	if float(state.remaining) <= 0.0:
		_finish()
	_sync_rng_state()
	return true


func _spawn_due() -> void:
	var active_value: Variant = state.get("active", [])
	var active: Array = active_value if active_value is Array else []
	var limit := int(config.get("maxActive", 2))
	if active.size() >= limit:
		return
	if float(state.elapsed) < float(state.get("nextSpawn", 0.0)):
		return
	var free: Array = []
	for hole in hole_count():
		if active_for_hole(hole).is_empty():
			free.append(hole)
	if free.is_empty():
		return
	var hole := int(free[random.generator.randi_range(0, free.size() - 1)])
	var kind := "mole"
	var value := 10
	var bomb_chance := float(config.get("bombChance", 0.1))
	if random.generator.randf() < bomb_chance:
		kind = "bomb"
	elif random.generator.randf() < float(config.get("goldenChance", 0.08)):
		kind = "golden"
		value = 40
	active.append({
		"id": "mole-%s" % int(state.get("nextId", 1)),
		"hole": hole,
		"kind": kind,
		"value": value,
		"bornAt": float(state.elapsed),
		"expiresAt": float(state.elapsed) + float(config.get("lifeSeconds", 1.25)),
	})
	state.nextId = int(state.get("nextId", 1)) + 1
	state.active = active
	var interval := float(config.get("spawnDelay", 0.72))
	interval = maxf(0.28, interval - float(maxi(0, int(state.stage) - 1)) * 0.035)
	state.nextSpawn = float(state.elapsed) + interval
	_add_event({"type": "spawn", "hole": hole, "kind": kind})


func _expire_moles() -> void:
	var active_value: Variant = state.get("active", [])
	var active: Array = active_value if active_value is Array else []
	var now := float(state.elapsed)
	var kept: Array = []
	for raw in active:
		if not raw is Dictionary:
			continue
		var mole: Dictionary = raw
		if now >= float(mole.get("expiresAt", 0.0)):
			if str(mole.get("kind", "")) != "bomb":
				state.misses = int(state.get("misses", 0)) + 1
				state.combo = 0
				_add_event({"type": "miss", "hole": int(mole.get("hole", -1))})
			continue
		kept.append(mole)
	state.active = kept


func _finish() -> void:
	if str(state.get("phase", "")) != "playing":
		return
	state.phase = "result"
	state.reason = "时间到，看看今天能打多少分"
	_add_event({"type": "finished", "score": int(state.get("score", 0))})


func result() -> Dictionary:
	if str(state.get("phase", "")) != "result":
		return {}
	return {
		"score": int(state.get("score", 0)),
		"hits": int(state.get("hits", 0)),
		"misses": int(state.get("misses", 0)),
		"bombs": int(state.get("bombs", 0)),
		"stage": int(state.get("stage", 1)),
		"maxCombo": int(state.get("maxCombo", 0)),
		"elapsed": float(state.get("elapsed", 0.0)),
		"reason": str(state.get("reason", "这一局结束")),
	}


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value.events = []
	value.moleVersion = VERSION
	value.config = config.duplicate(true)
	return value


func restore(value: Dictionary) -> bool:
	if not value is Dictionary or int(value.get("moleVersion", 0)) != VERSION:
		return false
	if not super.restore(value):
		return false
	var config_value: Variant = state.get("config", {})
	var active_value: Variant = state.get("active", [])
	if not config_value is Dictionary or not active_value is Array:
		state = {}
		return false
	config = (config_value as Dictionary).duplicate(true)
	var active: Array = []
	for raw in active_value:
		if raw is Dictionary and int(raw.get("hole", -1)) >= 0 and int(raw.get("hole", -1)) < hole_count():
			active.append(raw.duplicate(true))
	state.active = active
	state.config = config
	state.events = []
	state.moleVersion = VERSION
	return true


func _add_event(event: Dictionary) -> void:
	var events_value: Variant = state.get("events", [])
	var events: Array = events_value if events_value is Array else []
	events.append(event)
	if events.size() > EVENT_LIMIT:
		events = events.slice(events.size() - EVENT_LIMIT)
	state.events = events


func _sync_rng_state() -> void:
	state.rngState = str(random.generator.state)


func _build_config(content: Dictionary, difficulty: String) -> Dictionary:
	var source: Dictionary = content.get("config", {}) if content.get("config") is Dictionary else content
	return {
		"roundSeconds": clampf(_number(source.get("roundSeconds"), 60.0), 20.0, 120.0),
		"stageSeconds": clampf(_number(source.get("stageSeconds"), 12.0), 4.0, 30.0),
		"columns": clampi(int(_number(source.get("columns"), 3.0)), 2, 4),
		"rows": clampi(int(_number(source.get("rows"), 3.0)), 2, 4),
		"spawnDelay": clampf(_number(source.get("spawnDelay"), _tuning_float(difficulty, "spawnDelay", 0.72)), 0.25, 2.0),
		"lifeSeconds": clampf(_number(source.get("lifeSeconds"), _tuning_float(difficulty, "lifeSeconds", 1.25)), 0.45, 3.0),
		"maxActive": clampi(int(_number(source.get("maxActive"), _tuning_float(difficulty, "maxActive", 2.0))), 1, 5),
		"bombChance": clampf(_number(source.get("bombChance"), _tuning_float(difficulty, "bombChance", 0.10)), 0.0, 0.45),
		"goldenChance": clampf(_number(source.get("goldenChance"), 0.08), 0.0, 0.30),
		"bombPenalty": clampi(int(_number(source.get("bombPenalty"), 10.0)), 0, 50),
	}


func _tuning_float(difficulty: String, key: String, fallback: float) -> float:
	return float(GameTuning.value("mole", difficulty, key, fallback))


static func _is_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


static func _number(value: Variant, fallback: float) -> float:
	return float(value) if _is_number(value) else fallback
