class_name GoldHookRules
extends GameSession

const VERSION := 3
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
	var mode := str(context.get("modeId", MODE))
	if mode not in [MODE, "adventure"]:
		mode = MODE
	var mines := _sanitize_mines(content_data.get("mines", []))
	var mine_index := clampi(int(context.get("levelId", 1)) - 1, 0, maxi(0, mines.size() - 1))
	var adventure := mode == "adventure" and not mines.is_empty()
	if adventure:
		_apply_mine_config(mines[mine_index], difficulty)
	state.merge({
		"goldHookVersion": VERSION,
		"gameId": "gold_hook",
		"modeId": mode,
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
		"mines": mines,
		"mineIndex": mine_index,
		"mineId": "",
		"mineTitle": "",
		"mineSubtitle": "",
		"tools": {"dynamite":0, "strength":0, "lucky_bag":0, "clock":0},
		"offers": [],
		"strengthRounds": 0,
		"luckyBonus": 0,
		"blastsUsed": 0,
		"toolsChosen": 0,
		"finishedMines": 0,
		"completed": false,
		"chains": 0,
		"timeGems": 0,
		"obstaclesHit": 0,
		"reported": false,
		"difficulty": difficulty,
		"config": config,
		"events": [],
	}, true)
	state.erase("content")
	if adventure:
		_load_mine(mine_index)
	else:
		_spawn_round()
	_sync_rng_state()
	return state


func handle_input(action: Dictionary) -> Dictionary:
	match str(action.get("type", "")):
		"fire":
			return fire()
		"tool":
			return choose_tool(str(action.get("id", "")))
		"next_mine":
			return next_mine()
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


func choose_tool(identifier: String) -> Dictionary:
	if str(state.get("phase", "")) == "shop":
		return _apply_supply(identifier)
	if identifier != "dynamite":
		return {"ok":false, "changed":false, "message":"这个道具要等矿区补给时选择"}
	if str(state.get("phase", "")) != "playing" or str(state.get("hookState", "")) != "retract":
		return {"ok":false, "changed":false, "message":"抓住重物回拉时才能用炸药"}
	var grabbed := _object_by_id(str(state.get("grabbedId", "")))
	if grabbed.is_empty() or float(grabbed.get("retractWeight", grabbed.get("weight", 1.0))) < 1.4:
		return {"ok":false, "changed":false, "message":"轻东西直接带回来，把炸药留给重物"}
	var tools: Dictionary = state.get("tools", {})
	if int(tools.get("dynamite", 0)) <= 0:
		return {"ok":false, "changed":false, "message":"补给时可以选一包炸药"}
	tools.dynamite = int(tools.dynamite) - 1
	state.tools = tools
	state.blastsUsed = int(state.get("blastsUsed", 0)) + 1
	var position := _grabbed_position(grabbed)
	_remove_object(str(grabbed.id))
	state.grabbedId = ""
	state.hookLength = 0.0
	state.hookState = "swing"
	state.combo = 0
	_add_event({"type":"blast", "x":position.x, "y":position.y, "kind":str(grabbed.get("kind", "rock"))})
	return {"ok":true, "changed":true, "tool":identifier}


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
	elif _clock_expired():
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
		"blastsUsed": int(state.get("blastsUsed", 0)),
		"toolsChosen": int(state.get("toolsChosen", 0)),
		"completed": bool(state.get("completed", false)),
		"mineIndex": int(state.get("mineIndex", 0)),
		"elapsed": float(state.get("elapsed", 0.0)),
		"reason": str(state.get("reason", "这一局结束")),
	}


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value.events = []
	value.goldHookVersion = VERSION
	value.config = config.duplicate(true)
	value.objectDefinitions = content_data.get("objects", []).duplicate(true)
	return value


func restore(value: Dictionary) -> bool:
	if not value is Dictionary or not int(value.get("goldHookVersion", 0)) in [2, VERSION]:
		return false
	if not super.restore(value):
		return false
	var objects_value: Variant = state.get("objects", [])
	var config_value: Variant = state.get("config", {})
	if not objects_value is Array or not config_value is Dictionary:
		return _reject_restore()
	if str(state.get("phase", "")) == "playing" and (objects_value as Array).is_empty():
		return _reject_restore()
	config = config_value.duplicate(true)
	var definitions: Variant = value.get("objectDefinitions", [])
	content_data = {"objects": definitions.duplicate(true) if definitions is Array else []}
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
		var weight := float(grabbed.get("retractWeight", grabbed.get("weight", 1.0))) if not grabbed.is_empty() else 1.0
		var speed := float(config.get("retractSpeed", 1.2)) / clampf(weight, 0.45, 3.0)
		if int(state.get("strengthRounds", 0)) > 0:
			speed *= 1.55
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
	if kind in ["rock", "boulder", "obstacle"]:
		state.obstaclesHit = int(state.get("obstaclesHit", 0)) + 1
		state.combo = 0
		state.roundElapsed = minf(float(state.get("roundSeconds", 42.0)), float(state.get("roundElapsed", 0.0)) + float(config.get("obstaclePenaltySeconds", 2.0)))
		_add_event({"type": "obstacle", "id": grabbed_id, "x": float(collected.x), "y": float(collected.y)})
		return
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
	if kind == "chest":
		gained += int(state.get("luckyBonus", 0))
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


func _remove_object(identifier: String) -> void:
	state.objects = (state.get("objects", []) as Array).filter(func(object): return object is Dictionary and str(object.get("id", "")) != identifier)


func _grabbed_position(grabbed: Dictionary) -> Vector2:
	var direction := Vector2(sin(float(state.get("angle", 0.0))), -cos(float(state.get("angle", 0.0))))
	return Vector2(0.5, 0.94) + direction * float(state.get("hookLength", 0.0))


func _clock_expired() -> bool:
	if float(state.get("roundElapsed", 0.0)) < float(state.get("roundSeconds", 42.0)):
		return false
	return str(state.get("hookState", "swing")) == "swing" and str(state.get("grabbedId", "")).is_empty()


func _apply_mine_config(mine: Dictionary, difficulty: String) -> void:
	config.roundTarget = int(mine.get("targetScore", 260))
	config.roundSeconds = float(mine.get("seconds", 52.0))
	config.swingSpeed = float(mine.get("swingSpeed", 0.72))
	if difficulty == "easy":
		config.roundSeconds += 12.0
		config.swingSpeed *= 0.86
	elif difficulty == "challenge":
		config.roundSeconds = maxf(30.0, float(config.roundSeconds) - 6.0)
		config.swingSpeed *= 1.12
	config.comboWindow = 3.2
	config.hookUpgradeCost = 10000


func _load_mine(index: int) -> void:
	var mines: Array = state.get("mines", [])
	if mines.is_empty():
		return
	var safe_index := clampi(index, 0, mines.size() - 1)
	var mine: Dictionary = mines[safe_index]
	_apply_mine_config(mine, str(state.get("difficulty", "normal")))
	state.mineIndex = safe_index
	state.mineId = str(mine.get("id", ""))
	state.mineTitle = str(mine.get("title", ""))
	state.mineSubtitle = str(mine.get("subtitle", ""))
	state.round = safe_index + 1
	state.targetScore = int(mine.get("targetScore", 260))
	state.roundSeconds = float(config.get("roundSeconds", 52.0))
	state.roundElapsed = 0.0
	state.roundScore = 0
	state.hookState = "swing"
	state.hookLength = 0.0
	state.grabbedId = ""
	state.objects = []
	var definitions := _object_definitions()
	var next_id := int(state.get("nextObjectId", 1))
	for index_in_mine in (mine.get("objects", []) as Array).size():
		var source: Dictionary = mine.objects[index_in_mine]
		var object: Dictionary = definitions.get(str(source.get("kind", "")), {}).duplicate(true)
		if object.is_empty():
			continue
		object.merge({
			"id":"mine-%s-item-%s" % [safe_index + 1, index_in_mine + 1],
			"x":float(source.get("x", 0.5)), "y":float(source.get("y", 0.5)),
			"slot":index_in_mine, "alive":true,
		}, true)
		if str(object.kind) == "time_gem":
			object.expiresAt = float(state.get("elapsed", 0.0)) + float(config.get("timeGemLife", 7.0))
		state.objects.append(object)
		next_id += 1
	state.nextObjectId = next_id
	if int(state.get("toolsChosen", 0)) > 0:
		if int(state.get("tools", {}).get("clock", 0)) > 0:
			state.tools.clock = int(state.tools.clock) - 1
			state.roundSeconds = float(state.roundSeconds) + 10.0
		if int(state.get("tools", {}).get("strength", 0)) > 0:
			state.tools.strength = int(state.tools.strength) - 1
			state.strengthRounds = 1
		else:
			state.strengthRounds = 0
		if int(state.get("tools", {}).get("lucky_bag", 0)) > 0:
			state.tools.lucky_bag = int(state.tools.lucky_bag) - 1
			state.luckyBonus = 60
		else:
			state.luckyBonus = 0
	for tool in mine.get("initialTools", {}):
		state.tools[tool] = maxi(int(state.tools.get(tool, 0)), int(mine.initialTools[tool]))
	_add_event({"type":"mine_start", "title":str(state.mineTitle), "subtitle":str(state.mineSubtitle), "mineIndex":safe_index})


func _object_definitions() -> Dictionary:
	var result := {}
	var palette: Array = content_data.get("objects", []) if content_data.get("objects") is Array else _fallback_objects()
	for raw in palette:
		if raw is Dictionary:
			result[str(raw.get("kind", ""))] = raw.duplicate(true)
	return result


func _apply_supply(identifier: String) -> Dictionary:
	if not identifier in ["dynamite", "strength", "lucky_bag", "clock"] or not (state.get("offers", []) as Array).has(identifier):
		return {"ok":false, "changed":false, "message":"请选择一种补给"}
	var tools: Dictionary = state.get("tools", {})
	tools[identifier] = int(tools.get(identifier, 0)) + 1
	state.tools = tools
	state.toolsChosen = int(state.get("toolsChosen", 0)) + 1
	state.offers = []
	state.phase = "playing"
	_load_mine(int(state.get("mineIndex", 0)) + 1)
	_add_event({"type":"supply", "id":identifier})
	return {"ok":true, "changed":true, "tool":identifier}


func next_mine() -> Dictionary:
	if str(state.get("phase", "")) != "shop":
		return {"ok":false, "changed":false}
	return _apply_supply("dynamite")


func _sanitize_mines(value: Variant) -> Array:
	var result: Array = []
	if not value is Array:
		return result
	for raw in value:
		if not raw is Dictionary or not raw.get("objects", []) is Array:
			continue
		var objects: Array = []
		for source in raw.objects:
			if source is Dictionary and _is_number(source.get("x")) and _is_number(source.get("y")):
				objects.append({"kind":str(source.get("kind", "gem_small")), "x":clampf(float(source.x), 0.05, 0.95), "y":clampf(float(source.y), 0.22, 0.84)})
		if objects.is_empty():
			continue
		result.append({
			"id":str(raw.get("id", "mine")), "title":str(raw.get("title", "矿区")),
			"subtitle":str(raw.get("subtitle", "")), "goal":str(raw.get("goal", "")),
			"targetScore":clampi(int(raw.get("targetScore", 150)), 50, 2000),
			"seconds":clampf(float(raw.get("seconds", 52)), 30, 100),
			"swingSpeed":clampf(float(raw.get("swingSpeed", 0.72)), 0.35, 1.4),
			"initialTools":raw.get("initialTools", {}).duplicate(true) if raw.get("initialTools") is Dictionary else {},
			"objects":objects,
		})
	return result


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
			"retractWeight": float(base.get("retractWeight", base.get("weight", 1.0))),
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
			total += maxi(1, int(raw.get("spawnWeight", raw.get("weight", 1))))
	var roll := random.generator.randi_range(1, maxi(1, total))
	for raw in palette:
		if not raw is Dictionary:
			continue
		var weight := maxi(1, int(raw.get("spawnWeight", raw.get("weight", 1))))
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
	if str(state.get("modeId", MODE)) == "adventure":
		state.score = int(state.get("score", 0)) + bonus
		state.finishedMines = int(state.get("finishedMines", 0)) + 1
		if int(state.get("mineIndex", 0)) >= (state.get("mines", []) as Array).size() - 1:
			state.completed = true
			_finish("三片矿区都装满矿车了")
			return
		state.phase = "shop"
		state.hookState = "swing"
		state.hookLength = 0.0
		state.grabbedId = ""
		state.offers = ["dynamite", "strength", "lucky_bag", "clock"]
		_add_event({"type":"mine_clear", "mineIndex":int(state.get("mineIndex", 0)), "bonus":bonus})
		return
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
