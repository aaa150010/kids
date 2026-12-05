class_name CloudSlalomRules
extends GameSession

## 4399 行为研究：https://www.4399.com/flash/246509_1.htm
## 只参考“持续操控飞机穿越障碍”的通用循环。
## 关卡与视觉由本项目原创，物理更新参考 godot-demo-projects（MIT）。

const VERSION := 2
const MODE := "arcade"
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
			if not raw.get("patterns", []) is Array:
				issues.append("第 %s 关 patterns 无效" % (index + 1))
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
		"cloudSlalomVersion": VERSION,
		"gameId": "cloud_slalom",
		"modeId": MODE,
		"phase": "playing",
		"players": player_values.duplicate(true),
		"player": primary_player,
		"stages": content.get("stages", []),
		"stageIndex": 0,
		"stageClearTimer": 0.0,
		"x": 0.5,
		"y": 0.76,
		"vx": 0.0,
		"vy": 0.0,
		"speed": 0.62,
		"distance": 0.0,
		"totalDistance": 0.0,
		"score": 0,
		"stars": 0,
		"lives": maxi(1, int(GameTuning.value("cloud_slalom", str(context.get("difficulty", "normal")), "shields", 3))),
		"shield": 1.0,
		"shieldCharge": false,
		"windX": 0.0,
		"windY": 0.0,
		"streak": 0,
		"lastGate": 0,
		"targetX": 0.5,
		"targetY": 0.76,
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
	if str(state.get("phase", "")) != "playing" or str(action.get("type", "")) != "move":
		return {"ok": false, "changed": false}
	var previous := Vector2(float(state.get("x", 0.5)), float(state.get("y", 0.76)))
	var target := Vector2(
		clampf(float(action.get("x", previous.x)), 0.08, 0.92),
		clampf(float(action.get("y", previous.y)), 0.22, 0.88)
	)
	state.targetX = target.x
	state.targetY = target.y
	return {"ok": true, "changed": previous.distance_to(target) > 0.001}


func cancel_input() -> void:
	state.targetX = float(state.get("x", 0.5))
	state.targetY = float(state.get("y", 0.76))
	state.vx = 0.0
	state.vy = 0.0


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
	var stage := _stage()
	var speed_scale := clampf(float(GameTuning.value("cloud_slalom", str(state.get("difficulty", "normal")), "gateSpeed", 1.0)), 0.65, 1.45)
	state.speed = float(stage.get("gateRate", 0.62)) * speed_scale
	state.shield = maxf(0.0, float(state.get("shield", 0.0)) - step)
	var previous := Vector2(float(state.x), float(state.y))
	var target := Vector2(float(state.get("targetX", previous.x)), float(state.get("targetY", previous.y)))
	var desired := ((target - previous) * 8.0).limit_length(float(stage.get("steerSpeed", 0.95)))
	var wind := _weather_force(previous)
	var velocity := Vector2(float(state.vx), float(state.vy)).move_toward(desired + wind, 4.5 * step)
	var next_position := previous + velocity * step
	if previous.distance_to(target) < 0.01 and wind.is_zero_approx():
		velocity = velocity.move_toward(Vector2.ZERO, 6.0 * step)
		next_position = previous + velocity * step
	state.x = clampf(next_position.x, 0.08, 0.92)
	state.y = clampf(next_position.y, 0.22, 0.88)
	state.vx = velocity.x
	state.vy = velocity.y
	state.windX = wind.x
	state.windY = wind.y
	_spawn_obstacles(step)
	_move_obstacles(previous, step)
	var patterns: Array = stage.get("patterns", [])
	if int(state.get("lives", 0)) <= 0:
		_finish("云层太拥挤，下一次再稳稳穿过")
	elif not patterns.is_empty() and int(state.get("lastGate", 0)) >= patterns.size():
		state.phase = "stage_clear"
		state.stageClearTimer = 1.0
		_add_event({"type": "stage_clear", "level": int(state.get("stageIndex", 0)) + 1, "x": float(state.get("x", 0.5)), "y": float(state.get("y", 0.76))})
	return true


func result() -> Dictionary:
	if str(state.get("phase", "")) != "finished":
		return {}
	return {
		"score": int(state.get("score", 0)),
		"stars": int(state.get("stars", 0)),
		"distance": int(state.get("totalDistance", 0.0)),
		"level": int(state.get("stageIndex", 0)) + 1,
		"lives": int(state.get("lives", 0)),
		"winner": int(state.get("winner", -1)),
		"reason": str(state.get("reason", "云层穿越结束")),
	}


func drain_events() -> Array:
	var events_value: Variant = state.get("events", [])
	var events: Array = events_value.duplicate(true) if events_value is Array else []
	state.events = []
	return events


func restore(value: Dictionary) -> bool:
	if not super.restore(value):
		return false
	if str(state.get("gameId", "")) != "cloud_slalom" or str(state.get("modeId", "")) != MODE:
		state = {}
		return false
	if str(state.get("phase", "")) not in ["playing", "stage_clear", "finished"]:
		state = {}
		return false
	for key in ["x", "y", "speed", "distance", "totalDistance", "score", "stars", "lives"]:
		if not _is_number(state.get(key)):
			state = {}
			return false
	if not state.get("obstacles") is Array:
		state = {}
		return false
	state.events = []
	state.cloudSlalomVersion = VERSION
	return true


func _spawn_obstacles(delta: float) -> void:
	var stage := _stage()
	if stage.is_empty():
		return
	var interval := maxf(0.42, float(stage.get("interval", 1.2)))
	var clock := float(state.get("spawnClock", 0.0)) - delta
	var patterns_value: Variant = stage.get("patterns", [])
	var patterns: Array = patterns_value if patterns_value is Array else []
	while clock <= 0.0 and int(state.patternIndex) < patterns.size():
		clock += interval
		var pattern_index := int(state.get("patternIndex", 0))
		var value: Variant = patterns[pattern_index]
		var gate: Dictionary = value if value is Dictionary else {"gap": value}
		var gap := clampf(float(gate.get("gap", 0.5)), 0.20, 0.80)
		var gate_speed := clampf(float(GameTuning.value("cloud_slalom", str(state.get("difficulty", "normal")), "gateSpeed", 1.0)), 0.65, 1.45)
		var gap_scale := clampf(1.08 - (gate_speed - 1.0) * 0.45, 0.72, 1.35)
		var obstacles: Array = state.get("obstacles", [])
		obstacles.append({
			"id": "%s-%s" % [int(state.stageIndex), pattern_index],
			"y": -0.08,
			"gap": gap,
			"center": gap,
			"drift": float(gate.get("drift", 0.0)),
			"age": 0.0,
			"gapWidth": float(stage.get("gapWidth", 0.28)) * gap_scale,
			"scored": false,
			"star": bool(gate.get("star", pattern_index % 3 == 1)),
			"kind": str(gate.get("kind", "gate")),
			"wind": float(gate.get("wind", 0.0)),
			"warning": float(gate.get("warning", 0.85)),
			"risk": bool(gate.get("risk", false)),
		})
		state.obstacles = obstacles
		state.patternIndex = pattern_index + 1
	state.spawnClock = clock


func _move_obstacles(previous: Vector2, delta: float) -> void:
	var obstacles: Array = state.get("obstacles", [])
	var survivors: Array = []
	var position := Vector2(float(state.x), float(state.y))
	for raw in obstacles:
		if not raw is Dictionary:
			continue
		var obstacle: Dictionary = raw
		var old_y := float(obstacle.get("y", -0.08))
		var old_gap := float(obstacle.get("gap", 0.5))
		obstacle.y = old_y + float(state.speed) * delta
		obstacle.age = float(obstacle.get("age", 0.0)) + delta
		obstacle.gap = float(obstacle.get("center", old_gap)) + sin(float(obstacle.age) * 2.0) * float(obstacle.get("drift", 0.0))
		var relative_before := previous.y - old_y
		var relative_after := position.y - float(obstacle.y)
		if str(obstacle.get("kind", "gate")) == "storm" and not bool(obstacle.get("scored", false)) and relative_after <= 0.18 and relative_after >= -0.03:
			_resolve_storm(obstacle, position)
		if not bool(obstacle.scored) and relative_before >= 0.0 and relative_after <= 0.0:
			var crossing := clampf(relative_before / maxf(0.000001, relative_before - relative_after), 0.0, 1.0)
			_resolve_gate(obstacle, previous.lerp(position, crossing), lerpf(old_gap, float(obstacle.gap), crossing))
		if float(obstacle.y) <= 1.12:
			survivors.append(obstacle)
	state.obstacles = survivors


func _resolve_gate(obstacle: Dictionary, player: Vector2, gap: float) -> void:
	obstacle.scored = true
	state.lastGate = int(state.get("lastGate", 0)) + 1
	var stage := _stage()
	var patterns: Array = stage.get("patterns", [])
	var distance := float(stage.get("distance", 1.0)) / float(maxi(1, patterns.size()))
	state.distance = float(state.distance) + distance
	state.totalDistance = float(state.totalDistance) + distance
	if str(obstacle.get("kind", "gate")) in ["updraft", "turbulence"]:
		state.streak = int(state.get("streak", 0)) + 1
		state.score = int(state.get("score", 0)) + 8
		_add_event({"type": "weather", "kind": str(obstacle.get("kind", "")), "x": player.x, "y": player.y})
		return
	if str(obstacle.get("kind", "gate")) == "storm":
		_resolve_storm(obstacle, player)
		return
	var distance_from_center := absf(player.x - gap)
	if distance_from_center + 0.013 <= float(obstacle.gapWidth) * 0.5:
		state.streak = int(state.get("streak", 0)) + 1
		var points := 20 + mini(5, int(state.streak) - 1) * 4
		var star_x := gap + (float(obstacle.gapWidth) * 0.38 if bool(obstacle.get("risk", false)) else 0.0)
		var star := bool(obstacle.star) and absf(player.x - star_x) <= 0.043
		if star:
			state.stars = int(state.stars) + 1
			state.shieldCharge = true
			points += 15
		state.score = int(state.score) + points
		_add_event({"type": "gate", "x": player.x, "y": player.y, "points": points, "star": star})
		return
	state.streak = 0
	if bool(state.get("shieldCharge", false)):
		state.shieldCharge = false
		_add_event({"type": "shield", "x": player.x, "y": player.y})
	elif float(state.shield) <= 0.0:
		state.lives = maxi(0, int(state.lives) - 1)
		state.shield = 0.45
		_add_event({"type": "hurt", "x": player.x, "y": player.y})


func _advance_stage() -> void:
	var stages_value: Variant = state.get("stages", [])
	var stages: Array = stages_value if stages_value is Array else []
	var next_index := int(state.get("stageIndex", 0)) + 1
	if next_index >= stages.size():
		_finish("云层穿越完成")
		return
	state.stageIndex = next_index
	state.phase = "playing"
	state.stageClearTimer = 0.0
	state.distance = 0.0
	state.spawnClock = 0.0
	state.patternIndex = 0
	state.lastGate = 0
	state.obstacles = []
	_add_event({"type": "stage", "level": next_index + 1, "x": float(state.get("x", 0.5)), "y": float(state.get("y", 0.76))})


func _finish(reason: String) -> void:
	if str(state.get("phase", "")) == "finished":
		return
	state.phase = "finished"
	state.reason = reason
	state.winner = 0 if int(state.get("lives", 0)) > 0 else -1
	_add_event({"type": "finish", "x": float(state.get("x", 0.5)), "y": float(state.get("y", 0.76))})


func _stage() -> Dictionary:
	var stages_value: Variant = state.get("stages", [])
	var stages: Array = stages_value if stages_value is Array else []
	if stages.is_empty():
		return {}
	var index := clampi(int(state.get("stageIndex", 0)), 0, stages.size() - 1)
	return stages[index] if stages[index] is Dictionary else {}


func _weather_force(position: Vector2) -> Vector2:
	var force := Vector2.ZERO
	for raw in state.get("obstacles", []):
		if not raw is Dictionary or absf(position.y - float(raw.get("y", -1.0))) > 0.12:
			continue
		var kind := str(raw.get("kind", "gate"))
		if kind == "updraft" and absf(position.x - float(raw.get("gap", 0.5))) < float(raw.get("gapWidth", 0.28)) * 0.7:
			force += Vector2(float(raw.get("wind", 0.0)), -0.26)
		elif kind == "turbulence":
			force += Vector2(sin(float(state.get("elapsed", 0.0)) * 7.0) * 0.32, cos(float(state.get("elapsed", 0.0)) * 6.0) * 0.18)
	return force


func _resolve_storm(obstacle: Dictionary, player: Vector2) -> void:
	if bool(obstacle.get("scored", false)) or float(obstacle.get("age", 0.0)) < float(obstacle.get("warning", 0.85)) + 0.25:
		return
	obstacle.scored = true
	var hit := absf(player.x - float(obstacle.get("gap", 0.5))) < float(obstacle.get("gapWidth", 0.08)) * 0.5 + 0.015
	if hit:
		state.streak = 0
		if bool(state.get("shieldCharge", false)):
			state.shieldCharge = false
			_add_event({"type": "shield", "x": player.x, "y": player.y})
		elif float(state.get("shield", 0.0)) <= 0.0:
			state.lives = maxi(0, int(state.get("lives", 0)) - 1)
			state.shield = 0.8
			_add_event({"type": "hurt", "x": player.x, "y": player.y})
	else:
		state.score = int(state.get("score", 0)) + 12
		_add_event({"type": "near_miss", "x": player.x, "y": player.y, "points": 12})


func _add_event(event: Dictionary) -> void:
	var events: Array = state.get("events", [])
	events.append(event)
	if events.size() > EVENT_LIMIT:
		events = events.slice(events.size() - EVENT_LIMIT)
	state.events = events


func _is_number(value: Variant) -> bool:
	return value is int or value is float
