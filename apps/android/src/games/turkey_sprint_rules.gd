class_name TurkeySprintRules
extends GameSession

## 4399 榜单“逃命的火鸡”给出的行为参考：持续奔跑、跳过障碍、收集奖励。
## 具体关卡、角色、构图与节奏由本项目原创。
## 三车道输入和节拍生成参考 godot-demo-projects（MIT）的输入/2D 示例。

const VERSION := 2
const MODE := "arcade"
const LANES := 3
const EVENT_LIMIT := 48


static func validate_catalog(value: Dictionary) -> Dictionary:
	var issues: Array[String] = []
	var stages_value: Variant = value.get("stages", [])
	if not stages_value is Array or stages_value.is_empty():
		issues.append("缺少 stages")
	else:
		for index in stages_value.size():
			var raw: Variant = stages_value[index]
			if not raw is Dictionary:
				issues.append("第 %s 关不是对象" % (index + 1))
				continue
			if int(raw.get("distance", 0)) <= 0:
				issues.append("第 %s 关距离无效" % (index + 1))
			var patterns_value: Variant = raw.get("patterns", [])
			if not patterns_value is Array or patterns_value.is_empty():
				issues.append("第 %s 关缺少障碍序列" % (index + 1))
	return {"ok": issues.is_empty(), "issues": issues}


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var content_value: Variant = context.get("content", {})
	var content: Dictionary = content_value if content_value is Dictionary else {}
	var player_values: Array = context.get("players", [])
	var primary_player: Dictionary = {}
	if not player_values.is_empty() and player_values[0] is Dictionary:
		var primary_value := player_values[0] as Dictionary
		primary_player = primary_value.duplicate(true)
	state.merge({
		"turkeySprintVersion": VERSION,
		"gameId": "turkey_sprint",
		"modeId": MODE,
		"phase": "playing",
		"players": player_values.duplicate(true),
		"player": primary_player,
		"stages": content.get("stages", []),
		"stageIndex": 0,
		"stageClearTimer": 0.0,
		"lane": 1,
		"lanePosition": 1.0,
		"targetLane": 1,
		"jumpHeight": 0.0,
		"jumpVelocity": 0.0,
		"jumpHeld": false,
		"jumpAge": 0.0,
		"sliding": false,
		"boostCharge": 1.0,
		"chaseGap": 1.0,
		"safeChoices": 0,
		"bonusChoices": 0,
		"jumpTime": 0.0,
		"slideTime": 0.0,
		"boostTime": 0.0,
		"invulnerable": 0.0,
		"speed": 2.25,
		"distance": 0.0,
		"totalDistance": 0.0,
		"score": 0,
		"coins": 0,
		"hearts": maxi(1, int(GameTuning.value("turkey_sprint", str(context.get("difficulty", "normal")), "shields", 3))),
		"spawnClock": 0.0,
		"patternIndex": 0,
		"obstacles": [],
		"events": [],
		"elapsed": 0.0,
		"difficulty": str(context.get("difficulty", "normal")),
		"reason": "",
		"winner": -1,
		"reported": false,
	}, true)
	return state


func handle_input(action: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false}
	match str(action.get("type", "")):
		"left":
			return _change_lane(-1)
		"right":
			return _change_lane(1)
		"jump":
			if float(state.get("jumpHeight", 0.0)) > 0.005 or bool(state.get("sliding", false)):
				return {"ok": false, "changed": false}
			state.jumpHeight = 0.001
			state.jumpVelocity = 0.92
			state.jumpAge = 0.0
			state.jumpHeld = true
			state.slideTime = 0.0
			state.sliding = false
			_add_event({"type": "jump", "lane": int(state.get("lane", 1)), "x": 0.5, "y": 0.78})
			return {"ok": true, "changed": true}
		"slide":
			if float(state.get("slideTime", 0.0)) > 0.0:
				return {"ok": false, "changed": false}
			state.slideTime = 0.68
			state.jumpTime = 0.0
			state.jumpHeight = 0.0
			state.jumpVelocity = 0.0
			state.jumpHeld = false
			state.sliding = true
			_add_event({"type": "slide", "lane": int(state.get("lane", 1)), "x": 0.5, "y": 0.78})
			return {"ok": true, "changed": true}
		"boost":
			if float(state.get("boostTime", 0.0)) > 0.0 or float(state.get("boostCharge", 1.0)) < 0.34:
				return {"ok": false, "changed": false}
			state.boostTime = 1.0
			state.boostCharge = float(state.get("boostCharge", 1.0)) - 0.34
			_add_event({"type": "boost", "lane": int(state.get("lane", 1)), "x": 0.5, "y": 0.78})
			return {"ok": true, "changed": true}
	return {"ok": false, "changed": false}


func _change_lane(direction: int) -> Dictionary:
	var previous := int(state.get("targetLane", state.get("lane", 1)))
	var target := clampi(previous + direction, 0, LANES - 1)
	state.targetLane = target
	_add_event({"type":"lane_change", "lane":target})
	return {"ok": target != previous, "changed": target != previous}


func _update_runner(step: float) -> void:
	state.lanePosition = move_toward(float(state.get("lanePosition", 1.0)), float(state.get("targetLane", 1)), step * 7.5)
	state.lane = clampi(roundi(float(state.lanePosition)), 0, LANES - 1)
	state.jumpTime = maxf(0.0, float(state.get("jumpTime", 0.0)) - step)
	if float(state.get("jumpHeight", 0.0)) > 0.0 or float(state.get("jumpVelocity", 0.0)) > 0.0:
		state.jumpAge = float(state.get("jumpAge", 0.0)) + step
		var gravity := 3.35 if not bool(state.get("jumpHeld", false)) or float(state.get("jumpVelocity", 0.0)) < 0.15 else 2.20
		state.jumpVelocity = float(state.get("jumpVelocity", 0.0)) - gravity * step
		state.jumpHeight = float(state.get("jumpHeight", 0.0)) + float(state.get("jumpVelocity", 0.0)) * step
		if float(state.get("jumpHeight", 0.0)) <= 0.0:
			state.jumpHeight = 0.0
			state.jumpVelocity = 0.0
			state.jumpTime = 0.0
			state.jumpHeld = false
			_add_event({"type":"land", "lane":int(state.get("lane", 1)), "x":0.5, "y":0.78})
	state.sliding = float(state.get("slideTime", 0.0)) > 0.0


func tick(delta: float) -> bool:
	var step := clampf(delta, 0.0, 0.1)
	if step <= 0.0:
		return false
	var phase := str(state.get("phase", ""))
	if phase == "stage_clear":
		state.stageClearTimer = maxf(0.0, float(state.get("stageClearTimer", 0.0)) - step)
		if float(state.stageClearTimer) <= 0.0:
			_advance_stage()
		return true
	if phase != "playing":
		return false
	state.elapsed = float(state.get("elapsed", 0.0)) + step
	state.jumpTime = maxf(0.0, float(state.get("jumpTime", 0.0)) - step)
	state.slideTime = maxf(0.0, float(state.get("slideTime", 0.0)) - step)
	state.boostTime = maxf(0.0, float(state.get("boostTime", 0.0)) - step)
	state.invulnerable = maxf(0.0, float(state.get("invulnerable", 0.0)) - step)
	state.boostCharge = minf(1.0, float(state.get("boostCharge", 1.0)) + step * 0.045)
	_update_runner(step)
	var stage := _stage()
	var base_speed := maxf(1.0, float(stage.get("baseSpeed", 1.8)))
	var speed_scale := clampf(float(GameTuning.value("turkey_sprint", str(state.get("difficulty", "normal")), "startSpeed", 1.0)), 0.68, 1.40)
	var speed := (base_speed + minf(0.38, float(state.get("distance", 0.0)) / 800.0)) * speed_scale
	if float(state.get("boostTime", 0.0)) > 0.0:
		speed *= 1.55
	state.speed = speed
	var moved := speed * step
	state.distance = float(state.get("distance", 0.0)) + moved
	state.totalDistance = float(state.get("totalDistance", 0.0)) + moved
	var chase_seconds := float(stage.get("chaseSeconds", 6.0))
	state.chaseGap = maxf(0.18, float(state.get("chaseGap", 1.0)) - step / maxf(2.0, chase_seconds))
	if float(state.get("boostTime", 0.0)) > 0.0:
		state.chaseGap = minf(1.0, float(state.get("chaseGap", 1.0)) + step * 0.18)
	if float(state.get("chaseGap", 1.0)) <= 0.19 and float(state.get("invulnerable", 0.0)) <= 0.0:
		state.hearts = maxi(0, int(state.get("hearts", 3)) - 1)
		state.chaseGap = 0.62
		state.invulnerable = 2.5
		_add_event({"type":"chase_hit", "lane":int(state.get("lane", 1)), "x":0.5, "y":0.77})
	_spawn_pattern(step)
	_move_objects(moved)
	_check_objects()
	if int(state.get("hearts", 0)) <= 0:
		_finish("火鸡累坏了，下一次再跑远一点")
	elif float(state.get("distance", 0.0)) >= float(stage.get("distance", 300.0)):
		state.phase = "stage_clear"
		state.stageClearTimer = 1.0
		_add_event({"type": "stage_clear", "level": int(state.get("stageIndex", 0)) + 1, "x": 0.5, "y": 0.72})
	return true


func result() -> Dictionary:
	if str(state.get("phase", "")) != "finished":
		return {}
	return {
		"score": int(state.get("score", 0)),
		"coins": int(state.get("coins", 0)),
		"distance": int(state.get("totalDistance", 0.0)),
		"level": int(state.get("stageIndex", 0)) + 1,
		"hearts": int(state.get("hearts", 0)),
		"winner": int(state.get("winner", -1)),
		"reason": str(state.get("reason", "火鸡冲刺结束")),
	}


func drain_events() -> Array:
	var events_value: Variant = state.get("events", [])
	var events: Array = events_value.duplicate(true) if events_value is Array else []
	state.events = []
	return events


func restore(value: Dictionary) -> bool:
	if not super.restore(value):
		return false
	if str(state.get("gameId", "")) != "turkey_sprint":
		return false
	for key in ["lane", "jumpTime", "slideTime", "distance", "score", "coins", "hearts"]:
		if not _is_number(state.get(key)):
			return false
	if not state.get("obstacles") is Array:
		return false
	state.events = []
	return true


func _spawn_pattern(delta: float) -> void:
	var stage := _stage()
	if stage.is_empty():
		return
	var segments_value: Variant = stage.get("segments", [])
	if segments_value is Array and not segments_value.is_empty():
		var distance := float(state.get("distance", 0.0))
		var index := int(state.get("patternIndex", 0))
		while index < segments_value.size() and distance >= float(segments_value[index].get("at", 0.0)):
			var segment: Dictionary = segments_value[index]
			var objects: Array = state.get("obstacles", [])
			for item in segment.get("items", []):
				if item is Dictionary:
					objects.append(_make_route_item(item, index))
			state.obstacles = objects
			index += 1
		state.patternIndex = index
		state.spawnClock = 0.5
		return
	var interval := maxf(0.34, float(stage.get("interval", 0.95)))
	var start_speed := clampf(float(GameTuning.value("turkey_sprint", str(state.get("difficulty", "normal")), "startSpeed", 1.0)), 0.68, 1.40)
	interval *= 1.0 / start_speed
	var clock := float(state.get("spawnClock", 0.0)) - delta
	var patterns_value: Variant = stage.get("patterns", [])
	var patterns: Array = patterns_value if patterns_value is Array and not patterns_value.is_empty() else [{}]
	while clock <= 0.0:
		clock += interval
		var index := int(state.get("patternIndex", 0))
		var raw: Variant = patterns[posmod(index, patterns.size())]
		var pattern: Dictionary = raw if raw is Dictionary else {}
		var lane := clampi(int(pattern.get("lane", 1)), 0, LANES - 1)
		var kind := str(pattern.get("kind", "fence"))
		var objects: Array = state.get("obstacles", [])
		objects.append({"type": "obstacle", "kind": kind, "lane": lane, "z": 1.0})
		if index % 3 == 1:
			objects.append({"type": "corn", "lane": (lane + 1) % LANES, "z": 0.86})
		state.obstacles = objects
		state.patternIndex = index + 1
	state.spawnClock = clock


func _make_route_item(item: Dictionary, segment_index: int) -> Dictionary:
	var kind := str(item.get("kind", "fence"))
	var item_type := str(item.get("type", "obstacle"))
	if kind in ["corn", "boost"]:
		item_type = kind
	return {
		"id":"route-%s-%s" % [segment_index, (state.get("obstacles", []) as Array).size()],
		"type":item_type, "kind":kind, "lane":clampi(int(item.get("lane", 1)), 0, 2),
		"z":1.0, "value":int(item.get("value", 12)), "height":float(item.get("height", 0.0)),
	}


func _move_objects(moved: float) -> void:
	var objects: Array = state.get("obstacles", []).duplicate(true)
	var survivors: Array = []
	for raw in objects:
		if not raw is Dictionary:
			continue
		var item: Dictionary = raw
		item.z = float(item.get("z", 0.0)) - moved
		if float(item.z) >= -0.12:
			survivors.append(item)
	state.obstacles = survivors


func _check_objects() -> void:
	var objects: Array = state.get("obstacles", []).duplicate(true)
	var survivors: Array = []
	var lane := int(state.get("lane", 1))
	var sliding := bool(state.get("sliding", false))
	var lane_position := float(state.get("lanePosition", 1.0))
	var height := float(state.get("jumpHeight", 0.0))
	for raw in objects:
		if not raw is Dictionary:
			continue
		var item: Dictionary = raw
		var z := float(item.get("z", 0.0))
		if z > 0.10 or z < -0.04:
			survivors.append(item)
			continue
		if absf(float(item.get("lane", -1)) - lane_position) > 0.40:
			survivors.append(item)
			continue
		var item_type := str(item.get("type", ""))
		if item_type == "boost":
			state.boostCharge = minf(1.0, float(state.get("boostCharge", 1.0)) + 0.55)
			state.boostTime = maxf(float(state.get("boostTime", 0.0)), 0.65)
			state.chaseGap = minf(1.0, float(state.get("chaseGap", 1.0)) + 0.2)
			_add_event({"type":"boost", "lane":lane, "x":0.5, "y":0.77})
			continue
		if item_type == "obstacle" and str(item.get("kind", "")) == "fence" and height > 0.22:
			item.resolved = true
			survivors.append(item)
			continue
		if str(item.get("type", "")) == "corn":
			if height + 0.08 < float(item.get("height", 0.0)):
				survivors.append(item)
				continue
			state.coins = int(state.get("coins", 0)) + 1
			var value := int(item.get("value", 12))
			state.score = int(state.get("score", 0)) + value
			state.chaseGap = minf(1.0, float(state.get("chaseGap", 1.0)) + 0.06)
			state.boostCharge = minf(1.0, float(state.get("boostCharge", 1.0)) + 0.025)
			_add_event({"type": "corn", "lane": lane, "x": 0.5, "y": 0.77, "value":value})
			continue
		var kind := str(item.get("kind", "fence"))
		var cleared := (kind == "fence" and height >= 0.15) or (kind == "branch" and sliding and height <= 0.03)
		if cleared or float(state.get("invulnerable", 0.0)) > 0.0:
			state.score = int(state.get("score", 0)) + 8
			_add_event({"type": "clear", "kind": kind, "lane": lane, "x": 0.5, "y": 0.77})
			continue
		state.hearts = maxi(0, int(state.get("hearts", 3)) - 1)
		state.invulnerable = 1.0
		state.boostTime = 0.0
		state.chaseGap = maxf(0.18, float(state.get("chaseGap", 1.0)) - 0.22)
		state.score = maxi(0, int(state.get("score", 0)) - 6)
		_add_event({"type": "hurt", "kind": kind, "lane": lane, "x": 0.5, "y": 0.77})
	state.obstacles = survivors


func _advance_stage() -> void:
	var stages_value: Variant = state.get("stages", [])
	var stages: Array = stages_value if stages_value is Array else []
	var next_index := int(state.get("stageIndex", 0)) + 1
	if next_index >= stages.size():
		_finish("火鸡跑到终点了")
		return
	state.stageIndex = next_index
	state.phase = "playing"
	state.stageClearTimer = 0.0
	state.distance = 0.0
	state.spawnClock = 0.0
	state.patternIndex = 0
	state.obstacles = []
	state.jumpTime = 0.0
	state.slideTime = 0.0
	state.invulnerable = 1.0
	state.lanePosition = 1.0
	state.targetLane = 1
	state.lane = 1
	state.jumpHeight = 0.0
	state.jumpVelocity = 0.0
	state.jumpHeld = false
	state.sliding = false
	state.chaseGap = 1.0
	_add_event({"type": "stage", "level": next_index + 1, "x": 0.5, "y": 0.72})


func _finish(reason: String) -> void:
	if str(state.get("phase", "")) == "finished":
		return
	state.phase = "finished"
	state.reason = reason
	state.winner = 0
	_add_event({"type": "finish", "x": 0.5, "y": 0.72})


func _stage() -> Dictionary:
	var stages_value: Variant = state.get("stages", [])
	var stages: Array = stages_value if stages_value is Array else []
	if stages.is_empty():
		return {}
	var index := clampi(int(state.get("stageIndex", 0)), 0, stages.size() - 1)
	return stages[index] if stages[index] is Dictionary else {}


func _add_event(event: Dictionary) -> void:
	var events: Array = state.get("events", [])
	events.append(event)
	if events.size() > EVENT_LIMIT:
		events = events.slice(events.size() - EVENT_LIMIT)
	state.events = events


func _is_number(value: Variant) -> bool:
	return value is int or value is float
