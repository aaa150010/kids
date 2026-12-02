class_name GoldHookRules
extends GameSession

const VERSION := 2
const MODE := "arcade"
const LOGIC_STEP := 1.0 / 120.0
const MAX_OBJECTS := 24
const EVENT_LIMIT := 96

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
		"goldHookVersion": VERSION,
		"gameId": "gold_hook",
		"modeId": MODE,
		"phase": "playing",
		"score": 0,
		"elapsed": 0.0,
		"round": 1,
		"roundElapsed": 0.0,
		"roundSeconds": float(config.get("roundSeconds", 42.0)),
		"angle": -0.52,
		"angleDirection": 1.0,
		"hookState": "swing",
		"hookLength": 0.0,
		"grabbedId": "",
		"objects": [],
		"nextObjectId": 1,
		"shots": 0,
		"objectsCollected": 0,
		"combo": 0,
		"maxCombo": 0,
		"lastCollectAt": -99.0,
		"hookLevel": 1,
		"hookExperience": 0,
		"targetScore": int(config.get("roundTarget", 260)),
		"roundScore": 0,
		"chains": 0,
		"timeGems": 0,
		"obstaclesHit": 0,
		"reported": false,
		"difficulty": difficulty,
		"config": config,
		"events": [],
	}, true)
	state.erase("content")
	_spawn_round()
	_sync_rng_state()
	return state


func handle_input(action: Dictionary) -> Dictionary:
	if str(action.get("type", "")) == "fire":
		return fire()
	return {"ok": false, "changed": false, "message": "这个操作现在不能用"}


func fire() -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一局已经结束啦"}
	if str(state.get("hookState", "")) != "swing":
		return {"ok": false, "changed": false, "message": "钩子还在回来，等它回到矿车旁"}
	state.hookState = "extend"
	state.hookLength = 0.0
	state.grabbedId = ""
	state.shots = int(state.get("shots", 0)) + 1
	_add_event({"type": "fire", "angle": float(state.get("angle", 0.0))})
	return {"ok": true, "changed": true, "shots": int(state.shots)}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing":
		return false
	var step := clampf(delta, 0.0, 0.12)
	if step <= 0.0:
		return false
	state.elapsed = float(state.get("elapsed", 0.0)) + step
	state.roundElapsed = float(state.get("roundElapsed", 0.0)) + step
	_swing(step)
	_update_hook(step)
	_expire_timed_objects()
	if int(state.get("roundScore", 0)) >= int(state.get("targetScore", 260)):
		_clear_round()
	elif float(state.get("roundElapsed", 0.0)) >= float(state.get("roundSeconds", 42.0)):
		_finish("矿车没有装满，这一轮停下来了")
	_sync_rng_state()
	return true


func result() -> Dictionary:
	if str(state.get("phase", "")) != "result":
		return {}
	return {
		"score": int(state.get("score", 0)),
		"objectsCollected": int(state.get("objectsCollected", 0)),
		"shots": int(state.get("shots", 0)),
		"round": int(state.get("round", 1)),
		"hookLevel": int(state.get("hookLevel", 1)),
		"chains": int(state.get("chains", 0)),
		"timeGems": int(state.get("timeGems", 0)),
		"obstaclesHit": int(state.get("obstaclesHit", 0)),
		"elapsed": float(state.get("elapsed", 0.0)),
		"reason": str(state.get("reason", "这一局结束")),
	}


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value.events = []
	value.goldHookVersion = VERSION
	value.config = config.duplicate(true)
	return value


func restore(value: Dictionary) -> bool:
	if not value is Dictionary or int(value.get("goldHookVersion", 0)) != VERSION:
		return false
	if not super.restore(value):
		return false
	var objects_value: Variant = state.get("objects", [])
	var config_value: Variant = state.get("config", {})
	if not objects_value is Array or not config_value is Dictionary or (objects_value as Array).is_empty():
		return _reject_restore()
	config = config_value.duplicate(true)
	var objects: Array = []
	var ids := {}
	var slots := {}
	for raw in objects_value:
		if not raw is Dictionary:
			return _reject_restore()
		var object: Dictionary = raw
		var identifier := str(object.get("id", ""))
		var slot := int(object.get("slot", -1))
		if identifier.is_empty() or ids.has(identifier) or slot < 0 or slots.has(slot):
			return _reject_restore()
		for key in ["x", "y", "radius"]:
			if not _is_number(object.get(key)):
				return _reject_restore()
		ids[identifier] = true
		slots[slot] = true
		objects.append(object.duplicate(true))
	state.objects = objects
	state.config = config
	state.events = []
	state.goldHookVersion = VERSION
	return true


func _swing(delta: float) -> void:
	if str(state.get("hookState", "")) != "swing":
		return
	var speed := float(config.get("swingSpeed", 0.92))
	speed *= 1.0 + float(maxi(0, int(state.get("round", 1)) - 1)) * 0.06
	speed *= 1.0 + (int(state.get("hookLevel", 1)) - 1) * 0.04
	var direction := float(state.get("angleDirection", 1.0))
	var angle := float(state.get("angle", 0.0)) + direction * speed * delta
	var limit := float(config.get("swingLimit", 1.02))
	if angle > limit:
		angle = limit
		direction = -1.0
	elif angle < -limit:
		angle = -limit
		direction = 1.0
	state.angle = angle
	state.angleDirection = direction


func _update_hook(delta: float) -> void:
	var mode := str(state.get("hookState", ""))
	if mode == "extend":
		var speed := float(config.get("extendSpeed", 1.15)) * (1.0 + (int(state.get("hookLevel", 1)) - 1) * 0.08)
		var length := float(state.get("hookLength", 0.0)) + speed * delta
		var max_length := float(config.get("maxLength", 1.02))
		state.hookLength = minf(max_length, length)
		var hit := _grab_at_tip()
		if not hit.is_empty():
			state.hookState = "retract"
			state.grabbedId = str(hit.get("id", ""))
			_add_event({
				"type": "grab",
				"id": str(hit.get("id", "")),
				"kind": str(hit.get("kind", "gem")),
				"x": float(hit.get("x", 0.5)),
				"y": float(hit.get("y", 0.5)),
			})
		elif float(state.hookLength) >= max_length:
			state.hookState = "retract"
	elif mode == "retract":
		var grabbed := _object_by_id(str(state.get("grabbedId", "")))
		var weight := float(grabbed.get("weight", 1.0)) if not grabbed.is_empty() else 1.0
		var speed := float(config.get("retractSpeed", 1.2)) / clampf(weight, 0.45, 3.0)
		speed *= 1.0 + (int(state.get("hookLevel", 1)) - 1) * 0.10
		var length := float(state.get("hookLength", 0.0)) - speed * delta
		if length <= 0.0:
			state.hookLength = 0.0
			_collect_grabbed()
			state.hookState = "swing"
		else:
			state.hookLength = length


func _grab_at_tip() -> Dictionary:
	var tip := _tip_position()
	var best: Dictionary = {}
	var best_distance := INF
	for raw in state.get("objects", []):
		if not raw is Dictionary or not bool(raw.get("alive", true)):
			continue
		var object: Dictionary = raw
		var center := Vector2(float(object.get("x", 0.5)), float(object.get("y", 0.5)))
		var distance := tip.distance_to(center)
		if distance <= float(object.get("radius", 0.04)) + float(config.get("grabPadding", 0.025)) and distance < best_distance:
			best = object
			best_distance = distance
	return best


func _object_by_id(identifier: String) -> Dictionary:
	for raw in state.get("objects", []):
		if raw is Dictionary and str(raw.get("id", "")) == identifier:
			return raw
	return {}


func _collect_grabbed() -> void:
	var grabbed_id := str(state.get("grabbedId", ""))
	state.grabbedId = ""
	if grabbed_id.is_empty():
		return
	var collected := _object_by_id(grabbed_id)
	if collected.is_empty():
		return
	var kept: Array = []
	for raw in state.get("objects", []):
		if raw is Dictionary and str(raw.get("id", "")) != grabbed_id:
			kept.append(raw)
	state.objects = kept
	var kind := str(collected.get("kind", "gem_small"))
	if kind == "obstacle":
		state.obstaclesHit = int(state.get("obstaclesHit", 0)) + 1
		state.combo = 0
		state.roundElapsed = minf(float(state.get("roundSeconds", 42.0)), float(state.get("roundElapsed", 0.0)) + float(config.get("obstaclePenaltySeconds", 2.0)))
		_add_event({"type": "obstacle", "id": grabbed_id, "x": float(collected.x), "y": float(collected.y)})
		return
	var now := float(state.get("elapsed", 0.0))
	var last := float(state.get("lastCollectAt", -99.0))
	if last >= 0.0 and now - last <= float(config.get("comboWindow", 2.2)):
		state.combo = int(state.get("combo", 0)) + 1
	else:
		state.combo = 1
	state.maxCombo = maxi(int(state.get("maxCombo", 0)), int(state.combo))
	var points := int(collected.get("value", 10))
	var multiplier := 1.0 + minf(2.0, float(int(state.combo) - 1) * 0.18)
	var gained := int(round(float(points) * multiplier))
	state.score = int(state.get("score", 0)) + gained
	state.roundScore = int(state.get("roundScore", 0)) + gained
	state.objectsCollected = int(state.get("objectsCollected", 0)) + 1
	state.lastCollectAt = now
	state.hookExperience = int(state.get("hookExperience", 0)) + gained
	if kind == "time_gem":
		state.timeGems = int(state.get("timeGems", 0)) + 1
		state.roundElapsed = maxf(0.0, float(state.get("roundElapsed", 0.0)) - float(config.get("timeGemSeconds", 3.0)))
	if kind == "chest":
		var chained := _collect_chest_neighbors(collected)
		state.chains = int(state.get("chains", 0)) + chained
		var chain_bonus := chained * int(config.get("chainBonus", 18))
		state.score = int(state.get("score", 0)) + chain_bonus
		state.roundScore = int(state.get("roundScore", 0)) + chain_bonus
		state.hookExperience = int(state.get("hookExperience", 0)) + chain_bonus
		gained += chain_bonus
	while state.hookExperience >= int(config.get("hookUpgradeCost", 240)):
		state.hookExperience = int(state.hookExperience) - int(config.get("hookUpgradeCost", 240))
		state.hookLevel = int(state.get("hookLevel", 1)) + 1
		_add_event({"type": "upgrade", "level": int(state.hookLevel)})
	_add_event({
		"type": "collect",
		"id": grabbed_id,
		"kind": kind,
		"value": gained,
		"combo": int(state.combo),
		"x": float(collected.get("x", 0.5)),
		"y": float(collected.get("y", 0.5)),
	})


func _collect_chest_neighbors(chest: Dictionary) -> int:
	var center := Vector2(float(chest.get("x", 0.5)), float(chest.get("y", 0.5)))
	var kept: Array = []
	var removed := 0
	for raw in state.get("objects", []):
		if not raw is Dictionary:
			continue
		var object: Dictionary = raw
		if str(object.get("kind", "")) in ["gem_small", "gem_large", "star"] and Vector2(float(object.x), float(object.y)).distance_to(center) <= float(config.get("chainRadius", 0.16)):
			removed += 1
			_add_event({"type": "chain", "id": str(object.get("id", "")), "x": float(object.x), "y": float(object.y)})
			continue
		kept.append(object)
	state.objects = kept
	return removed


func _expire_timed_objects() -> void:
	var kept: Array = []
	for raw in state.get("objects", []):
		if not raw is Dictionary:
			continue
		var object: Dictionary = raw
		if str(object.get("kind", "")) == "time_gem" and float(state.get("elapsed", 0.0)) >= float(object.get("expiresAt", INF)):
			_add_event({"type": "expire", "id": str(object.get("id", "")), "x": float(object.x), "y": float(object.y)})
			continue
		kept.append(object)
	state.objects = kept


func _spawn_round() -> void:
	var objects: Array = []
	var target := int(config.get("objectsPerRound", 16)) + mini(8, int(state.get("round", 1)) - 1)
	target = mini(MAX_OBJECTS, target)
	var slots := _object_slots()
	var free_slots := range(slots.size())
	for index in range(free_slots.size() - 1, 0, -1):
		var swap := random.generator.randi_range(0, index)
		var temporary: int = free_slots[index]
		free_slots[index] = free_slots[swap]
		free_slots[swap] = temporary
	var palette: Array = content_data.get("objects", []) if content_data.get("objects") is Array else []
	if palette.is_empty():
		palette = _fallback_objects()
	var ids := int(state.get("nextObjectId", 1))
	while objects.size() < target and not free_slots.is_empty():
		var slot := int(free_slots.pop_front())
		var point: Vector2 = slots[slot]
		var base: Dictionary = _pick_object_kind(palette)
		var object := {
			"id": "item-%s" % ids,
			"kind": str(base.get("kind", "gem_small")),
			"name": str(base.get("name", "宝石")),
			"color": str(base.get("color", "#e2b84e")),
			"value": int(base.get("value", 10)),
			"weight": float(base.get("weight", 1.0)),
			"radius": float(base.get("radius", 0.040)),
			"x": point.x,
			"y": point.y,
			"slot": slot,
			"alive": true,
		}
		if str(object.kind) == "time_gem":
			object.expiresAt = float(state.get("elapsed", 0.0)) + float(config.get("timeGemLife", 7.0))
		ids += 1
		objects.append(object)
	state.objects = objects
	state.nextObjectId = ids


func _object_slots() -> Array:
	var columns := clampi(int(config.get("columns", 5)), 4, 6)
	var rows: Array = config.get("rows", [0.20, 0.37, 0.55, 0.74])
	var result: Array = []
	var left := 0.10
	var usable := 0.80
	var gap := usable / float(maxi(1, columns - 1))
	for row_index in rows.size():
		var row_y := float(rows[row_index])
		for column in columns:
			var stagger := gap * 0.08 if row_index % 2 == 1 else 0.0
			result.append(Vector2(clampf(left + float(column) * gap + stagger, 0.08, 0.92), row_y))
	return result


func _pick_object_kind(palette: Array) -> Dictionary:
	var total := 0
	for raw in palette:
		if raw is Dictionary:
			total += maxi(1, int(raw.get("weight", 1)))
	var roll := random.generator.randi_range(1, maxi(1, total))
	for raw in palette:
		if not raw is Dictionary:
			continue
		var weight := maxi(1, int(raw.get("weight", 1)))
		if roll <= weight:
			return raw
		roll -= weight
	return palette[0] if not palette.is_empty() and palette[0] is Dictionary else _fallback_objects()[0]


func _tip_position() -> Vector2:
	var angle := float(state.get("angle", 0.0))
	var length := float(state.get("hookLength", 0.0))
	return Vector2(0.5, 0.94) + Vector2(sin(angle), -cos(angle)) * length


func _clear_round() -> void:
	var bonus := int(config.get("roundClearBonus", 120)) + int(state.get("round", 1)) * 30
	state.score = int(state.get("score", 0)) + bonus
	state.round = int(state.get("round", 1)) + 1
	state.roundElapsed = 0.0
	state.roundScore = 0
	state.targetScore = int(state.get("targetScore", 260)) + int(config.get("targetGrowth", 70))
	state.roundSeconds = maxf(24.0, float(state.get("roundSeconds", 42.0)) - float(config.get("roundTimeGrowth", 2.0)))
	state.hookState = "swing"
	state.hookLength = 0.0
	state.grabbedId = ""
	_spawn_round()
	_add_event({"type": "round_clear", "round": int(state.round), "bonus": bonus})


func _finish(reason: String) -> void:
	if str(state.get("phase", "")) != "playing":
		return
	state.phase = "result"
	state.reason = reason
	_add_event({"type": "finished", "score": int(state.get("score", 0))})


func _reject_restore() -> bool:
	state = {}
	return false


func _add_event(event: Dictionary) -> void:
	var events: Array = state.get("events", [])
	events.append(event)
	if events.size() > EVENT_LIMIT:
		events = events.slice(events.size() - EVENT_LIMIT)
	state.events = events


func drain_events() -> Array:
	var value: Array = state.get("events", []).duplicate(true)
	state.events = []
	return value


func _sync_rng_state() -> void:
	state.rngState = str(random.generator.state)


func _build_config(content: Dictionary, difficulty: String) -> Dictionary:
	var source: Dictionary = content.get("config", {}) if content.get("config") is Dictionary else content
	var difficulty_table: Variant = source.get("difficulty", {})
	var level: Dictionary = difficulty_table.get(difficulty, {}) if difficulty_table is Dictionary else {}
	var number := func(key: String, fallback: float) -> float:
		return float(level.get(key, source.get(key, fallback)))
	return {
		"roundSeconds": clampf(number.call("roundSeconds", 42.0), 20.0, 90.0),
		"roundTarget": clampi(int(number.call("roundTarget", 260.0)), 80, 2000),
		"targetGrowth": clampi(int(number.call("targetGrowth", 70.0)), 10, 500),
		"roundTimeGrowth": clampf(number.call("roundTimeGrowth", 2.0), 0.0, 10.0),
		"swingSpeed": clampf(number.call("swingSpeed", 0.92), 0.35, 2.4),
		"swingLimit": clampf(number.call("swingLimit", 1.02), 0.55, 1.25),
		"extendSpeed": clampf(number.call("extendSpeed", 1.15), 0.4, 3.0),
		"retractSpeed": clampf(number.call("retractSpeed", 1.2), 0.4, 3.0),
		"maxLength": clampf(number.call("maxLength", 1.02), 0.6, 1.3),
		"grabPadding": clampf(number.call("grabPadding", 0.025), 0.0, 0.10),
		"objectsPerRound": clampi(int(number.call("objectsPerRound", 16.0)), 8, MAX_OBJECTS),
		"comboWindow": clampf(number.call("comboWindow", 2.2), 0.4, 5.0),
		"columns": clampi(int(number.call("columns", 5.0)), 4, 6),
		"rows": source.get("rows", [0.20, 0.37, 0.55, 0.74]).duplicate(true) if source.get("rows") is Array else [0.20, 0.37, 0.55, 0.74],
		"hookUpgradeCost": clampi(int(number.call("hookUpgradeCost", 240.0)), 80, 1000),
		"chainRadius": clampf(number.call("chainRadius", 0.16), 0.08, 0.30),
		"chainBonus": clampi(int(number.call("chainBonus", 18.0)), 1, 100),
		"timeGemSeconds": clampf(number.call("timeGemSeconds", 3.0), 0.5, 8.0),
		"timeGemLife": clampf(number.call("timeGemLife", 7.0), 2.0, 20.0),
		"obstaclePenaltySeconds": clampf(number.call("obstaclePenaltySeconds", 2.0), 0.0, 8.0),
		"roundClearBonus": clampi(int(number.call("roundClearBonus", 120.0)), 0, 500),
	}


static func _fallback_objects() -> Array:
	return [
		{"kind":"gem_small","name":"小宝石","color":"#64c3a0","value":20,"radius":0.032,"weight":24},
		{"kind":"gem_large","name":"大宝石","color":"#e1b741","value":60,"radius":0.047,"weight":12},
		{"kind":"rock","name":"石头","color":"#8f949b","value":4,"radius":0.052,"weight":18},
		{"kind":"chest","name":"宝箱","color":"#b36c3e","value":120,"radius":0.044,"weight":4},
		{"kind":"star","name":"星星","color":"#efcf5b","value":40,"radius":0.034,"weight":8},
		{"kind":"time_gem","name":"时间宝石","color":"#79b7d4","value":35,"radius":0.034,"weight":6},
		{"kind":"obstacle","name":"木箱障碍","color":"#8a5f3d","value":0,"radius":0.056,"weight":8},
	]


static func _is_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))
