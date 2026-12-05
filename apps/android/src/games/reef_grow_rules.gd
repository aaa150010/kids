class_name ReefGrowRules
extends GameSession

## 4399 行为研究：https://www.4399.com/flash/121925_1.htm
## 只参考“吃小鱼成长、躲避大鱼、双人同场”的通用循环。
## 物理运动和鱼群节拍由本项目独立实现，参考 godot-demo-projects（MIT）。

const VERSION := 1
const MODE := "classic"
const MAX_PLAYERS := 2
const FISH_LIMIT := 36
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
			if float(raw.get("targetScore", 0.0)) <= 0.0:
				issues.append("第 %s 关目标分数无效" % (index + 1))
			var waves_value: Variant = raw.get("waves", [])
			if not waves_value is Array or waves_value.is_empty():
				issues.append("第 %s 关缺少鱼群波次" % (index + 1))
	return {"ok": issues.is_empty(), "issues": issues}


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var content_value: Variant = context.get("content", {})
	var content: Dictionary = content_value if content_value is Dictionary else {}
	var player_values: Array = context.get("players", [])
	var player_states: Array = []
	for index in mini(MAX_PLAYERS, player_values.size()):
		player_states.append({
			"seat": index,
			"x": 0.32 + float(index) * 0.36,
			"y": 0.56,
			"size": 1,
			"score": 0,
			"eaten": 0,
			"lives": 3,
			"invulnerable": 1.0,
			"trail": [],
			"targetX": 0.32 + float(index) * 0.36,
			"targetY": 0.56,
			"vx": 0.0,
			"vy": 0.0,
			"facing": 1.0,
		})
	state.merge({
		"reefGrowVersion": VERSION,
		"gameId": "reef_grow",
		"modeId": MODE,
		"phase": "playing",
		"players": player_values.duplicate(true),
		"playerStates": player_states,
		"levelIndex": 0,
		"stages": content.get("stages", []),
		"fishTypes": content.get("fishTypes", []),
		"elapsed": 0.0,
		"stageElapsed": 0.0,
		"spawnClock": 0.0,
		"fish": [],
		"events": [],
		"winner": -1,
		"reason": "",
		"difficulty": str(context.get("difficulty", "normal")),
		"reported": false,
	}, true)
	_add_event({"type": "stage", "level": 1, "x": 0.5, "y": 0.4})
	return state


func handle_input(action: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false}
	var kind := str(action.get("type", ""))
	if kind != "move":
		return {"ok": false, "changed": false}
	var players_value: Array = state.get("playerStates", [])
	if players_value.is_empty():
		return {"ok": false, "changed": false}
	var seat := clampi(int(action.get("seat", 0)), 0, players_value.size() - 1)
	if seat < 0 or seat >= players_value.size():
		return {"ok": false, "changed": false}
	var player: Dictionary = players_value[seat]
	var target := Vector2(
		clampf(float(action.get("x", player.get("x", 0.5))), 0.05, 0.95),
		clampf(float(action.get("y", player.get("y", 0.5))), 0.18, 0.90)
	)
	var previous := Vector2(float(player.get("x", 0.5)), float(player.get("y", 0.5)))
	player.targetX = target.x
	player.targetY = target.y
	var trail: Array = player.get("trail", [])
	trail.push_front({"x": previous.x, "y": previous.y, "age": 0.0})
	player.trail = trail.slice(0, 6)
	players_value[seat] = player
	state.playerStates = players_value
	return {"ok": true, "changed": previous.distance_to(target) > 0.001}


func tick(delta: float) -> bool:
	var phase := str(state.get("phase", ""))
	if phase == "stage_clear":
		var wait := maxf(0.0, float(state.get("stageClearTimer", 0.0)) - clampf(delta, 0.0, 0.1))
		state.stageClearTimer = wait
		if wait <= 0.0:
			_advance_stage()
		return true
	if phase != "playing":
		return false
	var step := clampf(delta, 0.0, 0.1)
	if step <= 0.0:
		return false
	state.elapsed = float(state.get("elapsed", 0.0)) + step
	state.stageElapsed = float(state.get("stageElapsed", 0.0)) + step
	_update_players(step)
	_spawn_fish(step)
	_move_fish(step)
	_check_collect(step)
	_check_stage()
	return true


func result() -> Dictionary:
	if str(state.get("phase", "")) != "finished":
		return {}
	var players_value: Array = state.get("playerStates", [])
	var scores: Array = []
	for raw in players_value:
		scores.append(int(raw.get("score", 0)) if raw is Dictionary else 0)
	return {
		"score": scores[0] if not scores.is_empty() else 0,
		"scores": scores,
		"winner": int(state.get("winner", -1)),
		"level": int(state.get("levelIndex", 0)) + 1,
		"eaten": players_value.map(func(player): return int(player.get("eaten", 0))),
		"reason": str(state.get("reason", "珊瑚湾探险结束")),
	}


func drain_events() -> Array:
	var events_value: Variant = state.get("events", [])
	var events: Array = events_value.duplicate(true) if events_value is Array else []
	state.events = []
	if events.size() > EVENT_LIMIT:
		return events.slice(events.size() - EVENT_LIMIT)
	return events


func snapshot() -> Dictionary:
	return super.snapshot()


func restore(value: Dictionary) -> bool:
	if not super.restore(value):
		return false
	if str(state.get("gameId", "")) != "reef_grow":
		return false
	if not state.get("playerStates") is Array or state.playerStates.is_empty():
		return false
	if not state.get("fish") is Array:
		return false
	for player in state.playerStates:
		if not player is Dictionary:
			return false
		for key in ["x", "y", "size", "score", "eaten", "lives"]:
			if not _is_number(player.get(key)):
				return false
	state.events = []
	return true


func _update_players(delta: float) -> void:
	var players_value: Array = state.get("playerStates", []).duplicate(true)
	for player in players_value:
		player.invulnerable = maxf(0.0, float(player.get("invulnerable", 0.0)) - delta)
		var trail: Array = player.get("trail", [])
		for item in trail:
			item.age = float(item.get("age", 0.0)) + delta
		player.trail = trail.filter(func(item): return float(item.get("age", 0.0)) < 0.32)
		var position := Vector2(float(player.get("x", 0.5)), float(player.get("y", 0.5)))
		var target := Vector2(float(player.get("targetX", position.x)), float(player.get("targetY", position.y)))
		var desired := (target - position).limit_length(0.60) * 1.7
		var velocity := Vector2(float(player.get("vx", 0.0)), float(player.get("vy", 0.0))).move_toward(desired, delta * 1.9)
		position += velocity * delta
		player.x = clampf(position.x, 0.05, 0.95)
		player.y = clampf(position.y, 0.18, 0.90)
		player.vx = velocity.x
		player.vy = velocity.y
		if absf(velocity.x) > 0.015:
			player.facing = signf(velocity.x)
	state.playerStates = players_value


func _spawn_fish(delta: float) -> void:
	var stage := _stage()
	if stage.is_empty():
		return
	var clock := float(state.get("spawnClock", 0.0)) - delta
	var hazard_speed := clampf(float(GameTuning.value("reef_grow", str(state.get("difficulty", "normal")), "hazardSpeed", 1.0)), 0.70, 1.40)
	var spawn_scale := 1.0 / hazard_speed
	var interval := maxf(0.16, float(stage.get("spawnInterval", 0.64)) * spawn_scale)
	var wave_value: Variant = stage.get("waves", [])
	var waves: Array = wave_value if wave_value is Array and not wave_value.is_empty() else [1]
	while clock <= 0.0:
		clock += interval
		var wave_index := posmod(int(state.get("spawned", 0)), waves.size())
		var wave := int(waves[wave_index])
		var fish: Array = state.get("fish", [])
		if fish.size() >= FISH_LIMIT:
			fish.pop_front()
		fish.append(_make_fish(wave))
		state.fish = fish
		state.spawned = int(state.get("spawned", 0)) + 1
	state.spawnClock = clock


func _make_fish(wave: int) -> Dictionary:
	var direction := -1.0 if random.generator.randf() < 0.5 else 1.0
	var size := random.generator.randi_range(1, 3)
	var roll := random.generator.randf()
	var level_index := int(state.get("levelIndex", 0))
	if level_index >= 2 and roll > 0.74:
		size = 4
	if level_index >= 4 and roll > 0.90:
		size = 5
	if wave >= 3 and size < 4 and random.generator.randf() > 0.72:
		size += 1
	var types_value: Variant = state.get("fishTypes", [])
	var types: Array = types_value if types_value is Array and not types_value.is_empty() else [{"id": "coral"}]
	var fish_type: Dictionary = types[posmod(size + int(state.get("spawned", 0)), types.size())]
	return {
		"id": "fish-%s-%s" % [int(state.get("levelIndex", 0)), int(state.get("spawned", 0))],
		"x": -0.08 if direction > 0.0 else 1.08,
		"y": random.generator.randf_range(0.20, 0.86),
		"size": size,
		"direction": direction,
		"speed": (random.generator.randf_range(0.10, 0.18) + float(size) * 0.015) * clampf(float(GameTuning.value("reef_grow", str(state.get("difficulty", "normal")), "hazardSpeed", 1.0)), 0.70, 1.40),
		"color": str(fish_type.get("color", "coral")),
		"shape": str(fish_type.get("shape", "round")),
		"points": size * 8,
	}


func _move_fish(delta: float) -> void:
	var fish: Array = state.get("fish", []).duplicate(true)
	var alive: Array = []
	for raw in fish:
		if not raw is Dictionary:
			continue
		var item: Dictionary = raw
		var position := Vector2(float(item.get("x", 0.0)), float(item.get("y", 0.5)))
		var swim := Vector2(float(item.get("direction", 1.0)) * float(item.get("speed", 0.1)), 0.0)
		var nearest := INF
		var response := Vector2.ZERO
		for player in state.get("playerStates", []):
			if not player is Dictionary:
				continue
			var difference := position - Vector2(float(player.get("x", 0.5)), float(player.get("y", 0.5)))
			if difference.length() < nearest:
				nearest = difference.length()
				if nearest < 0.23:
					var size_difference := int(item.get("size", 1)) - int(player.get("size", 1))
					if size_difference > 0:
						response = -difference.normalized() * float(item.get("speed", 0.1)) * 0.55
					elif size_difference < 0:
						response = difference.normalized() * float(item.get("speed", 0.1)) * 0.48
		item.x = position.x + (swim + response).x * delta
		item.y = clampf(position.y + response.y * delta, 0.18, 0.90)
		item.wobble = float(item.get("wobble", 0.0)) + delta * 3.2
		if float(item.x) >= -0.15 and float(item.x) <= 1.15:
			alive.append(item)
	state.fish = alive


func _check_collect(delta: float) -> void:
	var fish: Array = state.get("fish", []).duplicate(true)
	var players_value: Array = state.get("playerStates", []).duplicate(true)
	var consumed := {}
	for player_index in players_value.size():
		var player: Dictionary = players_value[player_index]
		if int(player.get("lives", 0)) <= 0:
			continue
		var player_pos := Vector2(float(player.get("x", 0.5)), float(player.get("y", 0.5)))
		for fish_index in fish.size():
			if consumed.has(fish_index):
				continue
			var item: Dictionary = fish[fish_index]
			var fish_pos := Vector2(float(item.get("x", 0.5)), float(item.get("y", 0.5)))
			var mouth := player_pos + Vector2(float(player.get("facing", 1.0)) * (0.019 + float(player.get("size", 1)) * 0.004), 0.0)
			var edible := player_size >= fish_size
			var bite_point := mouth if edible else player_pos
			if bite_point.distance_to(fish_pos) > 0.044 + float(player.get("size", 1)) * 0.007:
				continue
			consumed[fish_index] = true
			var player_size := int(player.get("size", 1))
			var fish_size := int(item.get("size", 1))
			if player_size >= fish_size:
				player.score = int(player.get("score", 0)) + int(item.get("points", 8))
				player.eaten = int(player.get("eaten", 0)) + 1
				var threshold := int(GameTuning.value("reef_grow", str(state.get("difficulty", "normal")), "growthGoal", 7)) + player_size * 3
				if int(player.eaten) >= threshold and player_size < 5:
					player.size = player_size + 1
					player.eaten = 0
					_add_event({"type": "grow", "seat": player_index, "size": int(player.size), "x": player_pos.x, "y": player_pos.y})
				_add_event({"type": "eat", "seat": player_index, "size": fish_size, "x": fish_pos.x, "y": fish_pos.y, "points": int(item.get("points", 8))})
			elif float(player.get("invulnerable", 0.0)) <= 0.0:
				player.lives = maxi(0, int(player.get("lives", 3)) - 1)
				player.invulnerable = 1.15
				player.size = maxi(1, int(player.get("size", 1)) - 1)
				player.x = 0.30 if player_index == 0 else 0.70
				player.y = 0.55
				_add_event({"type": "hurt", "seat": player_index, "x": fish_pos.x, "y": fish_pos.y, "lives": int(player.lives)})
			players_value[player_index] = player
			break
	var survivors: Array = []
	for index in fish.size():
		if not consumed.has(index):
			survivors.append(fish[index])
	state.fish = survivors
	state.playerStates = players_value
	if players_value.all(func(player): return int(player.get("lives", 0)) <= 0):
		_finish("小鱼需要休息一下，再回来长大吧")


func _check_stage() -> void:
	if str(state.get("phase", "")) != "playing":
		return
	var stage := _stage()
	if stage.is_empty():
		_finish("珊瑚湾探险完成")
		return
	var total := 0
	for player in state.get("playerStates", []):
		total += int(player.get("score", 0))
	if total >= int(stage.get("targetScore", 80)):
		state.phase = "stage_clear"
		state.stageClearTimer = 0.85
		_add_event({"type": "stage_clear", "level": int(state.get("levelIndex", 0)) + 1, "x": 0.5, "y": 0.45})


func _advance_stage() -> void:
	var next_index := int(state.get("levelIndex", 0)) + 1
	var stages_value: Variant = state.get("stages", [])
	var stages: Array = stages_value if stages_value is Array else []
	if next_index >= stages.size():
		_finish("六片珊瑚礁全部探索完成")
		return
	state.levelIndex = next_index
	state.phase = "playing"
	state.stageElapsed = 0.0
	state.spawnClock = 0.0
	state.fish = []
	var players_value: Array = state.get("playerStates", []).duplicate(true)
	for index in players_value.size():
		var player: Dictionary = players_value[index]
		player.x = 0.32 + float(index) * 0.36
		player.y = 0.56
		player.invulnerable = 0.8
		player.lives = mini(3, maxi(1, int(player.get("lives", 0)) + 1))
		player.trail = []
		players_value[index] = player
	state.playerStates = players_value
	_add_event({"type": "stage", "level": next_index + 1, "x": 0.5, "y": 0.4})


func _finish(reason: String) -> void:
	if str(state.get("phase", "")) == "finished":
		return
	state.phase = "finished"
	state.reason = reason
	var players_value: Array = state.get("playerStates", [])
	if players_value.size() >= 2:
		var first := int(players_value[0].get("score", 0))
		var second := int(players_value[1].get("score", 0))
		state.winner = 0 if first > second else 1 if second > first else -1
	else:
		state.winner = 0 if not players_value.is_empty() else -1
	_add_event({"type": "finish", "x": 0.5, "y": 0.45})


func _stage() -> Dictionary:
	var stages_value: Variant = state.get("stages", [])
	var stages: Array = stages_value if stages_value is Array else []
	var index := clampi(int(state.get("levelIndex", 0)), 0, maxi(0, stages.size() - 1))
	if index < 0 or index >= stages.size() or not stages[index] is Dictionary:
		return {}
	return stages[index]


func _add_event(event: Dictionary) -> void:
	var events: Array = state.get("events", [])
	events.append(event)
	if events.size() > EVENT_LIMIT:
		events = events.slice(events.size() - EVENT_LIMIT)
	state.events = events


func _is_number(value: Variant) -> bool:
	return value is int or value is float
