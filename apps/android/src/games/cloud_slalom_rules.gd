class_name CloudSlalomRules
extends GameSession

## 4399 行为研究：https://www.4399.com/flash/246509_1.htm
## 只参考“持续操控飞机穿越障碍”的通用循环。
## 关卡与视觉由本项目原创，物理更新参考 godot-demo-projects（MIT）。

const VERSION := 1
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
		"speed": 2.6,
		"distance": 0.0,
		"totalDistance": 0.0,
		"score": 0,
		"stars": 0,
		"lives": maxi(1, int(GameTuning.value("cloud_slalom", str(context.get("difficulty", "normal")), "shields", 3))),
		"shield": 1.0,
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
	state.vx = (target.x - previous.x) / 0.08
	state.vy = (target.y - previous.y) / 0.08
	state.x = target.x
	state.y = target.y
	return {"ok": true, "changed": previous.distance_to(target) > 0.001}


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
	var speed_scale := clampf(float(GameTuning.value("cloud_slalom", str(state.get("difficulty", "normal")), "gateSpeed", 1.0)), 0.65, 1.45)
	state.speed = minf(3.8 * speed_scale, float(state.get("speed", 2.6)) + step * 0.025 * speed_scale)
	var moved := float(state.speed) * step
	state.distance = float(state.get("distance", 0.0)) + moved
	state.totalDistance = float(state.get("totalDistance", 0.0)) + moved
	state.shield = maxf(0.0, float(state.get("shield", 0.0)) - step)
	state.vx = float(state.get("vx", 0.0)) * 0.80
	state.vy = float(state.get("vy", 0.0)) * 0.80
	_spawn_obstacles(step)
	_move_obstacles(step)
	_check_collisions()
	if int(state.get("lives", 0)) <= 0:
		_finish("云层太拥挤，下一次再稳稳穿过")
	elif float(state.get("distance", 0.0)) >= float(_stage().get("distance", 400.0)):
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
	if str(state.get("gameId", "")) != "cloud_slalom":
		return false
	for key in ["x", "y", "speed", "distance", "totalDistance", "score", "stars", "lives"]:
		if not _is_number(state.get(key)):
			return false
	if not state.get("obstacles") is Array:
		return false
	state.events = []
	return true


func _spawn_obstacles(delta: float) -> void:
	var stage := _stage()
	if stage.is_empty():
		return
	var interval := maxf(0.42, float(stage.get("interval", 1.2)))
	var clock := float(state.get("spawnClock", 0.0)) - delta
	var patterns_value: Variant = stage.get("patterns", [])
	var patterns: Array = patterns_value if patterns_value is Array and not patterns_value.is_empty() else [0.5]
	while clock <= 0.0:
		clock += interval
		var pattern_index := int(state.get("patternIndex", 0))
		var value: Variant = patterns[posmod(pattern_index, patterns.size())]
		var gap := float(value) if _is_number(value) else 0.5
		var gate_speed := clampf(float(GameTuning.value("cloud_slalom", str(state.get("difficulty", "normal")), "gateSpeed", 1.0)), 0.65, 1.45)
		var gap_scale := clampf(1.08 - (gate_speed - 1.0) * 0.45, 0.72, 1.35)
		var obstacles: Array = state.get("obstacles", [])
		obstacles.append({
			"id": "cloud-%s" % str(Time.get_ticks_usec()),
			"y": -0.08,
			"gap": gap,
			"gapWidth": float(stage.get("gapWidth", 0.28)) * gap_scale,
			"scored": false,
			"star": pattern_index % 2 == 0,
		})
		state.obstacles = obstacles
		state.patternIndex = pattern_index + 1
	state.spawnClock = clock


func _move_obstacles(delta: float) -> void:
	var obstacles: Array = state.get("obstacles", []).duplicate(true)
	var survivors: Array = []
	for raw in obstacles:
		if not raw is Dictionary:
			continue
		var obstacle: Dictionary = raw
		obstacle.y = float(obstacle.get("y", -0.08)) + float(state.get("speed", 2.6)) * delta
		if float(obstacle.y) <= 1.12:
			survivors.append(obstacle)
	state.obstacles = survivors


func _check_collisions() -> void:
	var obstacles: Array = state.get("obstacles", [])
	var player := Vector2(float(state.get("x", 0.5)), float(state.get("y", 0.76)))
	for raw in obstacles:
		if not raw is Dictionary:
			continue
		var obstacle: Dictionary = raw
		var row_y := float(obstacle.get("y", 0.0))
		if absf(player.y - row_y) > 0.075:
			continue
		var gap := float(obstacle.get("gap", 0.5))
		var gap_width := float(obstacle.get("gapWidth", 0.28))
		if absf(player.x - gap) <= gap_width * 0.50:
			if not bool(obstacle.get("scored", false)):
				obstacle.scored = true
				state.score = int(state.get("score", 0)) + 20
				if bool(obstacle.get("star", false)):
					state.stars = int(state.get("stars", 0)) + 1
					state.score = int(state.get("score", 0)) + 15
				_add_event({"type": "gate", "x": player.x, "y": row_y})
			continue
		if float(state.get("shield", 0.0)) <= 0.0:
			state.lives = maxi(0, int(state.get("lives", 3)) - 1)
			state.shield = 1.1
			state.score = maxi(0, int(state.get("score", 0)) - 10)
			_add_event({"type": "hurt", "x": player.x, "y": row_y})
			obstacle.scored = true
		elif not bool(obstacle.get("scored", false)):
			_add_event({"type": "shield", "x": player.x, "y": row_y})
			obstacle.scored = true
	state.obstacles = obstacles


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
	state.obstacles = []
	state.shield = 1.0
	_add_event({"type": "stage", "level": next_index + 1, "x": float(state.get("x", 0.5)), "y": float(state.get("y", 0.76))})


func _finish(reason: String) -> void:
	if str(state.get("phase", "")) == "finished":
		return
	state.phase = "finished"
	state.reason = reason
	state.winner = 0
	_add_event({"type": "finish", "x": float(state.get("x", 0.5)), "y": float(state.get("y", 0.76))})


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
