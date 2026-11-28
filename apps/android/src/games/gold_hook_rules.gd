class_name GoldHookRules
extends GameSession

const VERSION := 1
const MODE := "arcade"
const LOGIC_STEP := 1.0 / 120.0
const MAX_OBJECTS := 18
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
		"goldHookVersion": VERSION,
		"gameId": "gold_hook",
		"modeId": MODE,
		"phase": "playing",
		"score": 0,
		"elapsed": 0.0,
		"remaining": float(config.get("roundSeconds", 60.0)),
		"stage": 1,
		"stageElapsed": 0.0,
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
		"reported": false,
		"difficulty": difficulty,
		"config": config,
		"events": [],
	}, true)
	state.erase("content")
	_spawn_stage()
	_sync_rng_state()
	return state


func handle_input(action: Dictionary) -> Dictionary:
	match str(action.get("type", "")):
		"fire":
			return fire()
		"start":
			return {"ok": true, "changed": false}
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
	state.remaining = maxf(0.0, float(state.get("remaining", 0.0)) - step)
	state.stageElapsed = float(state.get("stageElapsed", 0.0)) + step
	_swing(step)
	_update_hook(step)
	if float(state.stageElapsed) >= float(config.get("stageSeconds", 12.0)):
		state.stage = int(state.get("stage", 1)) + 1
		state.stageElapsed = 0.0
		_spawn_stage()
		_add_event({"type": "stage", "stage": int(state.stage)})
	if float(state.remaining) <= 0.0:
		_finish()
	_sync_rng_state()
	return true


func _swing(delta: float) -> void:
	if str(state.get("hookState", "")) != "swing":
		return
	var speed := float(config.get("swingSpeed", 0.92))
	speed *= 1.0 + float(maxi(0, int(state.get("stage", 1)) - 1)) * 0.08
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
		var length := float(state.get("hookLength", 0.0)) + float(config.get("extendSpeed", 1.15)) * delta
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
		var length := float(state.get("hookLength", 0.0)) - float(config.get("retractSpeed", 1.2)) * delta
		if length <= 0.0:
			length = 0.0
			state.hookLength = 0.0
			_collect_grabbed()
			state.hookState = "swing"
		else:
			state.hookLength = length


func _grab_at_tip() -> Dictionary:
	var tip := _tip_position()
	var objects_value: Variant = state.get("objects", [])
	var objects: Array = objects_value if objects_value is Array else []
	var best: Dictionary = {}
	var best_distance := INF
	for raw in objects:
		if not raw is Dictionary:
			continue
		var object: Dictionary = raw
		if not bool(object.get("alive", true)):
			continue
		var center := Vector2(float(object.get("x", 0.5)), float(object.get("y", 0.5)))
		var radius := float(object.get("radius", 0.04))
		var distance := tip.distance_to(center)
		if distance <= radius + float(config.get("grabPadding", 0.025)) and distance < best_distance:
			best = object
			best_distance = distance
	return best


func _collect_grabbed() -> void:
	var grabbed_id := str(state.get("grabbedId", ""))
	state.grabbedId = ""
	if grabbed_id.is_empty():
		return
	var objects_value: Variant = state.get("objects", [])
	var objects: Array = objects_value if objects_value is Array else []
	var kept: Array = []
	var collected: Dictionary = {}
	for raw in objects:
		if not raw is Dictionary:
			continue
		var object: Dictionary = raw
		if str(object.get("id", "")) == grabbed_id:
			collected = object.duplicate(true)
			continue
		kept.append(object)
	state.objects = kept
	if collected.is_empty():
		return
	var now := float(state.get("elapsed", 0.0))
	var last := float(state.get("lastCollectAt", -99.0))
	if last >= 0.0 and now - last <= float(config.get("comboWindow", 2.4)):
		state.combo = int(state.get("combo", 0)) + 1
	else:
		state.combo = 1
	state.maxCombo = maxi(int(state.get("maxCombo", 0)), int(state.combo))
	var points := int(collected.get("value", 10))
	var multiplier := 1.0 + minf(1.5, float(int(state.combo) - 1) * 0.20)
	var gained := int(round(float(points) * multiplier))
	state.score = int(state.get("score", 0)) + gained
	state.objectsCollected = int(state.get("objectsCollected", 0)) + 1
	state.lastCollectAt = now
	_add_event({
		"type": "collect",
		"id": grabbed_id,
		"kind": str(collected.get("kind", "gem")),
		"value": gained,
		"combo": int(state.combo),
	})
	if state.objects.is_empty():
		_spawn_stage()


func _spawn_stage() -> void:
	var objects_value: Variant = state.get("objects", [])
	var objects: Array = objects_value if objects_value is Array else []
	var target := int(config.get("objectsPerStage", 9)) + mini(4, int(state.get("stage", 1)) - 1)
	target = mini(MAX_OBJECTS, target)
	var ids := int(state.get("nextObjectId", 1))
	var slots := _object_slots()
	var occupied := {}
	for raw in objects:
		if raw is Dictionary:
			occupied[int(raw.get("slot", -1))] = true
	var free_slots: Array = []
	for index in slots.size():
		if not occupied.has(index):
			free_slots.append(index)
	free_slots = random.shuffled(free_slots)
	var palette: Array = content_data.get("objects", []) if content_data.get("objects") is Array else []
	if palette.is_empty():
		palette = _fallback_objects()
	while objects.size() < target and not free_slots.is_empty():
		var slot := int(free_slots.pop_front())
		var point: Vector2 = slots[slot]
		var kind := _pick_object_kind(palette)
		var base: Dictionary = kind.duplicate(true)
		var radius := float(base.get("radius", 0.040))
		var object := {
			"id": "item-%s" % ids,
			"kind": str(base.get("kind", "gem")),
			"name": str(base.get("name", "宝石")),
			"color": str(base.get("color", "#e2b84e")),
			"value": int(base.get("value", 10)),
			"radius": radius,
			"x": point.x,
			"y": point.y,
			"slot": slot,
			"alive": true,
		}
		ids += 1
		objects.append(object)
	state.objects = objects
	state.nextObjectId = ids


func _object_slots() -> Array:
	var columns := clampi(int(config.get("columns", 4)), 3, 5)
	var rows: Array = config.get("rows", [0.20, 0.37, 0.55, 0.74])
	var result: Array = []
	var left := 0.14
	var usable := 0.72
	var gap := usable / float(maxi(1, columns - 1))
	for row_index in rows.size():
		var row_y := float(rows[row_index])
		for column in columns:
			var stagger := 0.0
			if row_index % 2 == 1 and columns >= 4:
				stagger = gap * 0.08
			result.append(Vector2(clampf(left + float(column) * gap + stagger, 0.12, 0.88), row_y))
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
	var direction := Vector2(sin(angle), -cos(angle))
	return Vector2(0.5, 0.94) + direction * length


func _finish() -> void:
	if str(state.get("phase", "")) != "playing":
		return
	state.phase = "result"
	state.reason = "矿车装满了，这一局结束"
	state.score = int(state.get("score", 0))
	_add_event({"type": "finished", "score": int(state.score)})


func result() -> Dictionary:
	if str(state.get("phase", "")) != "result":
		return {}
	return {
		"score": int(state.get("score", 0)),
		"objectsCollected": int(state.get("objectsCollected", 0)),
		"shots": int(state.get("shots", 0)),
		"stage": int(state.get("stage", 1)),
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
	if not objects_value is Array or not config_value is Dictionary:
		state = {}
		return false
	var objects: Array = []
	for raw in objects_value:
		if not raw is Dictionary:
			continue
		var object: Dictionary = raw
		if not (_is_number(object.get("x")) and _is_number(object.get("y")) and _is_number(object.get("radius"))):
			continue
		if not str(object.get("id", "")).is_empty():
			objects.append(object.duplicate(true))
	state.objects = objects
	config = (config_value as Dictionary).duplicate(true)
	state.config = config
	state.phase = "playing" if str(state.get("phase", "")) == "playing" else str(state.get("phase", "result"))
	if not _is_number(state.get("angle")):
		state.angle = 0.0
	if not _is_number(state.get("hookLength")):
		state.hookLength = 0.0
	state.events = []
	state.goldHookVersion = VERSION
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
		"swingSpeed": clampf(_number(source.get("swingSpeed"), _tuning_float(difficulty, "swingSpeed", 0.92)), 0.35, 2.4),
		"swingLimit": clampf(_number(source.get("swingLimit"), 1.02), 0.55, 1.25),
		"extendSpeed": clampf(_number(source.get("extendSpeed"), 1.15), 0.4, 3.0),
		"retractSpeed": clampf(_number(source.get("retractSpeed"), 1.2), 0.4, 3.0),
		"maxLength": clampf(_number(source.get("maxLength"), 1.02), 0.6, 1.3),
		"grabPadding": clampf(_number(source.get("grabPadding"), 0.025), 0.0, 0.10),
		"objectsPerStage": clampi(int(_number(source.get("objectsPerStage"), _tuning_float(difficulty, "objectsPerStage", 9.0))), 4, MAX_OBJECTS),
		"comboWindow": clampf(_number(source.get("comboWindow"), 2.4), 0.4, 5.0),
		"columns": clampi(int(_number(source.get("columns"), 4.0)), 3, 5),
		"rows": source.get("rows", [0.20, 0.37, 0.55, 0.74]).duplicate(true) if source.get("rows") is Array else [0.20, 0.37, 0.55, 0.74],
	}


func _tuning_float(difficulty: String, key: String, fallback: float) -> float:
	return float(GameTuning.value("gold_hook", difficulty, key, fallback))


static func _fallback_objects() -> Array:
	return [
		{"kind":"gem_small","name":"小宝石","color":"#64c3a0","value":20,"radius":0.032,"weight":28},
		{"kind":"gem_large","name":"大宝石","color":"#e1b741","value":60,"radius":0.047,"weight":13},
		{"kind":"rock","name":"石头","color":"#8f949b","value":4,"radius":0.052,"weight":24},
		{"kind":"chest","name":"宝箱","color":"#b36c3e","value":120,"radius":0.044,"weight":4},
		{"kind":"star","name":"星星","color":"#efcf5b","value":40,"radius":0.034,"weight":8},
	]


static func _is_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


static func _number(value: Variant, fallback: float) -> float:
	return float(value) if _is_number(value) else fallback
