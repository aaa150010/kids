class_name BrawlBoxRules
extends GameSession

const VERSION := 1
const MODE := "classic"
const MAX_EVENTS := 64
const MAX_FRAME_STEPS := 14
const GRAVITY := 1.85

var _accumulator := 0.0
var _waves: Array = []
var _platforms: Array = []


static func validate_catalog(value: Variant) -> Dictionary:
	var issues: Array[String] = []
	if not value is Dictionary:
		return {"ok": false, "issues": ["brawl_box.json 必须是对象"], "waves": [], "platforms": []}
	if int(value.get("version", 0)) != VERSION:
		issues.append("内容版本必须为 %s" % VERSION)
	var raw_platforms: Variant = value.get("platforms", [])
	var platforms: Array = []
	if not raw_platforms is Array or raw_platforms.is_empty():
		issues.append("platforms 不能为空")
	else:
		for raw in raw_platforms:
			if not raw is Dictionary:
				issues.append("platform 必须是对象")
				continue
			platforms.append({
				"x": clampf(float(raw.get("x", 0.1)), 0.0, 0.95),
				"y": clampf(float(raw.get("y", 0.8)), 0.1, 0.96),
				"w": clampf(float(raw.get("w", 0.25)), 0.08, 0.9),
				"h": clampf(float(raw.get("h", 0.035)), 0.02, 0.08),
			})
	var raw_waves: Variant = value.get("waves", [])
	var waves: Array = []
	if not raw_waves is Array or raw_waves.is_empty():
		issues.append("waves 不能为空")
	else:
		var seen := {}
		for raw in raw_waves:
			if not raw is Dictionary:
				issues.append("wave 必须是对象")
				continue
			var identifier := str(raw.get("id", "")).strip_edges()
			if identifier.is_empty() or seen.has(identifier):
				issues.append("wave.id 必须非空且唯一")
				continue
			seen[identifier] = true
			var raw_enemies: Variant = raw.get("enemies", [])
			if not raw_enemies is Array or raw_enemies.is_empty():
				issues.append("%s 至少需要一个纸箱怪" % identifier)
				continue
			var enemies: Array = []
			for raw_enemy in raw_enemies:
				if not raw_enemy is Dictionary:
					issues.append("%s 的 enemy 必须是对象" % identifier)
					continue
				var enemy: Dictionary = raw_enemy
				enemies.append({
					"x": clampf(float(enemy.get("x", 0.5)), 0.08, 0.92),
					"y": clampf(float(enemy.get("y", 0.78)), 0.14, 0.90),
					"minX": clampf(float(enemy.get("minX", 0.16)), 0.03, 0.94),
					"maxX": clampf(float(enemy.get("maxX", 0.84)), 0.06, 0.97),
					"direction": 1.0 if float(enemy.get("direction", 1.0)) >= 0.0 else -1.0,
					"speed": clampf(float(enemy.get("speed", 0.12)), 0.04, 0.32),
					"hp": clampi(int(enemy.get("hp", 2)), 1, 5),
				})
			waves.append({
				"id": identifier,
				"title": str(raw.get("title", "纸箱擂台")),
				"band": str(raw.get("band", "normal")),
				"enemies": enemies,
			})
	return {"ok": issues.is_empty(), "issues": issues, "waves": waves, "platforms": platforms}


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var validation := validate_catalog(context.get("content", {}))
	_waves = validation.get("waves", []) if validation.get("waves") is Array else []
	_platforms = validation.get("platforms", []) if validation.get("platforms") is Array else []
	var players_value: Variant = state.get("players", [])
	var player_count: int = players_value.size() if players_value is Array else 0
	var selected_waves := _select_waves(str(context.get("difficulty", "normal")))
	_accumulator = 0.0
	if player_count < 1 or player_count > 2 or selected_waves.is_empty() or _platforms.is_empty():
		state.merge({
			"brawlVersion": VERSION,
			"gameId": "brawl_box",
			"modeId": MODE,
			"phase": "empty",
			"reason": "纸箱擂台内容没有准备好",
			"events": [],
			"reported": false,
		}, true)
		return state
	var fighters: Array = []
	for seat in player_count:
		fighters.append({
			"seat": seat,
			"x": 0.34 if seat == 0 else 0.66,
			"y": 0.82,
			"vx": 0.0,
			"vy": 0.0,
			"axis": 0.0,
			"grounded": true,
			"hearts": 3,
			"invulnerable": 0.0,
			"attackCooldown": 0.0,
			"attackFlash": 0.0,
			"hits": 0,
		})
	state.merge({
		"brawlVersion": VERSION,
		"gameId": "brawl_box",
		"modeId": MODE,
		"phase": "playing",
		"platforms": _platforms.duplicate(true),
		"waveList": selected_waves.duplicate(true),
		"waveIndex": 0,
		"wave": {},
		"waveIntermission": 0.0,
		"fighters": fighters,
		"enemies": [],
		"score": 0,
		"enemiesDefeated": 0,
		"combo": 0,
		"maxCombo": 0,
		"elapsed": 0.0,
		"winner": -1,
		"success": false,
		"reason": "",
		"events": [],
		"reported": false,
		"difficulty": str(context.get("difficulty", "normal")),
		"physicsAccumulator": 0.0,
	}, true)
	_load_wave(0)
	return state


func players_count() -> int:
	var value: Variant = state.get("players", [])
	return value.size() if value is Array else 0


func cancel_inputs() -> void:
	var fighters_value: Variant = state.get("fighters", [])
	if not fighters_value is Array:
		return
	var fighters: Array = fighters_value
	for index in fighters.size():
		if not fighters[index] is Dictionary:
			continue
		var fighter: Dictionary = fighters[index]
		fighter.axis = 0.0
		fighter.vx = 0.0
		fighters[index] = fighter
	state.fighters = fighters


func handle_input(action: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "message": "这一局已经结束了"}
	var seat := clampi(int(action.get("seat", 0)), 0, maxi(0, players_count() - 1))
	var fighters_value: Variant = state.get("fighters", [])
	if not fighters_value is Array or seat >= fighters_value.size():
		return {"ok": false, "message": "找不到这名纸箱小人"}
	match str(action.get("type", "")):
		"move":
			var fighters: Array = fighters_value
			var fighter: Dictionary = fighters[seat]
			fighter.axis = clampf(float(action.get("axis", 0.0)), -1.0, 1.0)
			fighters[seat] = fighter
			state.fighters = fighters
			return {"ok": true, "seat": seat}
		"jump":
			var fighters: Array = fighters_value
			var fighter: Dictionary = fighters[seat]
			if not bool(fighter.grounded):
				return {"ok": false, "message": "还在空中"}
			fighter.vy = -1.05
			fighter.grounded = false
			fighters[seat] = fighter
			state.fighters = fighters
			_add_event({"type": "jump", "seat": seat, "x": fighter.x, "y": fighter.y})
			return {"ok": true, "seat": seat}
		"attack":
			return _attack(seat)
	return {"ok": false, "message": "使用左右、跳跃和拍击按钮"}


func _attack(seat: int) -> Dictionary:
	var fighters: Array = state.fighters
	var fighter: Dictionary = fighters[seat]
	if float(fighter.attackCooldown) > 0.0:
		return {"ok": false, "message": "拍击正在回气"}
	fighter.attackCooldown = 0.34
	fighter.attackFlash = 0.22
	fighters[seat] = fighter
	state.fighters = fighters
	var origin := Vector2(float(fighter.x), float(fighter.y))
	var enemies: Array = state.enemies
	var hit_count := 0
	for index in enemies.size():
		var enemy: Dictionary = enemies[index]
		if int(enemy.hp) <= 0:
			continue
		var point := Vector2(float(enemy.x), float(enemy.y))
		if absf(point.x - origin.x) <= 0.135 and absf(point.y - origin.y) <= 0.16:
			enemy.hp = maxi(0, int(enemy.hp) - 1)
			enemy.hitFlash = 0.24
			enemy.x = clampf(float(enemy.x) + (1.0 if float(enemy.x) >= origin.x else -1.0) * 0.045, 0.05, 0.95)
			enemies[index] = enemy
			hit_count += 1
			_add_event({"type": "hit", "seat": seat, "x": point.x, "y": point.y, "remaining": int(enemy.hp)})
			if int(enemy.hp) <= 0:
				state.enemiesDefeated = int(state.enemiesDefeated) + 1
				_add_event({"type": "break", "x": point.x, "y": point.y})
	state.enemies = enemies
	if hit_count > 0:
		state.combo = int(state.combo) + hit_count
		state.maxCombo = maxi(int(state.maxCombo), int(state.combo))
		state.score = int(state.score) + hit_count * 100 + maxi(0, int(state.combo) - 1) * 20
		fighter.hits = int(fighter.hits) + hit_count
		fighters[seat] = fighter
	else:
		state.combo = 0
	return {"ok": true, "seat": seat, "hits": hit_count}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing":
		return false
	var frame := clampf(delta, 0.0, 0.2)
	_accumulator += frame
	var steps := mini(MAX_FRAME_STEPS, int(floor(_accumulator * 120.0 + 0.00001)))
	_accumulator = maxf(0.0, _accumulator - float(steps) / 120.0)
	for _step in steps:
		_simulate(1.0 / 120.0)
		if str(state.get("phase", "")) != "playing":
			break
	return steps > 0


func _simulate(delta: float) -> void:
	state.elapsed = float(state.elapsed) + delta
	var fighters: Array = state.fighters
	for index in fighters.size():
		var fighter: Dictionary = fighters[index]
		if int(fighter.hearts) <= 0:
			fighter.axis = 0.0
			fighter.vx = 0.0
			fighter.vy = 0.0
			fighters[index] = fighter
			continue
		var previous_y := float(fighter.y)
		var axis := float(fighter.axis)
		var target_speed := axis * 0.34
		fighter.vx = lerpf(float(fighter.vx), target_speed, minf(1.0, delta * 16.0))
		fighter.vy = float(fighter.vy) + GRAVITY * delta
		fighter.x = clampf(float(fighter.x) + float(fighter.vx) * delta, 0.055, 0.945)
		fighter.y = float(fighter.y) + float(fighter.vy) * delta
		fighter.grounded = false
		_land_on_platforms(fighter, previous_y)
		fighter.invulnerable = maxf(0.0, float(fighter.invulnerable) - delta)
		fighter.attackCooldown = maxf(0.0, float(fighter.attackCooldown) - delta)
		fighter.attackFlash = maxf(0.0, float(fighter.attackFlash) - delta)
		if float(fighter.y) > 1.12:
			fighter.hearts = maxi(0, int(fighter.hearts) - 1)
			_add_event({"type": "fall", "seat": index, "x": fighter.x, "y": 0.93})
			if int(fighter.hearts) > 0:
				fighter.x = 0.34 if index == 0 else 0.66
				fighter.y = 0.80
				fighter.vx = 0.0
				fighter.vy = 0.0
				fighter.invulnerable = 1.2
		fighters[index] = fighter
	state.fighters = fighters
	_tick_enemies(delta)
	_check_enemy_contact()
	if fighters.all(func(fighter): return int(fighter.get("hearts", 0)) <= 0):
		state.phase = "finished"
		state.success = false
		state.reason = "纸箱小人需要休息，下一局再守擂"
		return
	if float(state.waveIntermission) > 0.0:
		state.waveIntermission = maxf(0.0, float(state.waveIntermission) - delta)
		if float(state.waveIntermission) <= 0.0:
			var next_index := int(state.waveIndex) + 1
			if next_index >= state.waveList.size():
				state.phase = "finished"
				state.success = true
				state.winner = 0
				state.reason = "所有固定波次都守住了"
				_add_event({"type": "complete", "x": 0.5, "y": 0.5})
			else:
				_load_wave(next_index)
		return
	var living_enemies := false
	for raw in state.enemies:
		if int(raw.get("hp", 0)) > 0:
			living_enemies = true
			break
	if not living_enemies:
		state.waveIntermission = 1.0
		state.combo = 0
		_add_event({"type": "wave_clear", "wave": int(state.waveIndex) + 1, "x": 0.5, "y": 0.48})


func _land_on_platforms(fighter: Dictionary, previous_y: float) -> void:
	if float(fighter.vy) < 0.0:
		return
	var x := float(fighter.x)
	var y := float(fighter.y)
	for raw in state.platforms:
		if not raw is Dictionary:
			continue
		var platform: Dictionary = raw
		var left := float(platform.x)
		var right := left + float(platform.w)
		var top := float(platform.y)
		if x < left - 0.015 or x > right + 0.015:
			continue
		if previous_y <= top + 0.02 and y >= top:
			fighter.y = top
			fighter.vy = 0.0
			fighter.grounded = true
			return


func _tick_enemies(delta: float) -> void:
	var enemies: Array = state.enemies
	for index in enemies.size():
		var enemy: Dictionary = enemies[index]
		enemy.hitFlash = maxf(0.0, float(enemy.get("hitFlash", 0.0)) - delta)
		if int(enemy.hp) <= 0:
			enemies[index] = enemy
			continue
		enemy.x = float(enemy.x) + float(enemy.direction) * float(enemy.speed) * delta
		if float(enemy.x) <= float(enemy.minX):
			enemy.x = float(enemy.minX)
			enemy.direction = 1.0
		elif float(enemy.x) >= float(enemy.maxX):
			enemy.x = float(enemy.maxX)
			enemy.direction = -1.0
		enemies[index] = enemy
	state.enemies = enemies


func _check_enemy_contact() -> void:
	var fighters: Array = state.fighters
	var enemies: Array = state.enemies
	for fighter_index in fighters.size():
		var fighter: Dictionary = fighters[fighter_index]
		if float(fighter.invulnerable) > 0.0 or int(fighter.hearts) <= 0:
			continue
		var player_point := Vector2(float(fighter.x), float(fighter.y))
		for enemy_index in enemies.size():
			var enemy: Dictionary = enemies[enemy_index]
			if int(enemy.hp) <= 0:
				continue
			var enemy_point := Vector2(float(enemy.x), float(enemy.y))
			if absf(enemy_point.x - player_point.x) > 0.09 or absf(enemy_point.y - player_point.y) > 0.13:
				continue
			fighter.hearts = maxi(0, int(fighter.hearts) - 1)
			fighter.vx = (1.0 if player_point.x >= enemy_point.x else -1.0) * 0.42
			fighter.vy = -0.35
			fighter.invulnerable = 1.0
			state.combo = 0
			_add_event({"type": "hurt", "seat": fighter_index, "x": player_point.x, "y": player_point.y})
			fighters[fighter_index] = fighter
			break
	state.fighters = fighters


func _load_wave(index: int) -> void:
	var wave_list: Array = state.waveList
	if index < 0 or index >= wave_list.size():
		return
	var wave: Dictionary = wave_list[index].duplicate(true)
	var enemies: Array = []
	var raw_enemies: Array = wave.get("enemies", [])
	for enemy_index in raw_enemies.size():
		var source: Dictionary = raw_enemies[enemy_index]
		var enemy := source.duplicate(true)
		enemy.id = enemy_index
		enemy.hp = int(source.get("hp", 2))
		enemy.maxHp = int(enemy.hp)
		enemy.hitFlash = 0.0
		enemies.append(enemy)
	state.waveIndex = index
	state.wave = wave
	state.enemies = enemies
	state.waveIntermission = 0.0
	_add_event({"type": "wave_start", "wave": index + 1, "x": 0.5, "y": 0.45})


func _select_waves(difficulty: String) -> Array:
	var selected: Array = []
	for raw in _waves:
		if raw is Dictionary and str(raw.get("band", "normal")) == difficulty:
			selected.append(raw.duplicate(true))
	if selected.is_empty():
		for raw in _waves:
			if raw is Dictionary:
				selected.append(raw.duplicate(true))
	return selected


func _add_event(event: Dictionary) -> void:
	var events_value: Variant = state.get("events", [])
	var events: Array = events_value if events_value is Array else []
	events.append(event.duplicate(true))
	while events.size() > MAX_EVENTS:
		events.pop_front()
	state.events = events


func drain_events() -> Array:
	var events_value: Variant = state.get("events", [])
	var events: Array = events_value.duplicate(true) if events_value is Array else []
	state.events = []
	return events


func result() -> Dictionary:
	if str(state.get("phase", "")) != "finished":
		return {}
	return {
		"winner": int(state.get("winner", -1)),
		"success": bool(state.get("success", false)),
		"reason": str(state.get("reason", "")),
		"score": int(state.get("score", 0)),
		"enemiesDefeated": int(state.get("enemiesDefeated", 0)),
		"maxCombo": int(state.get("maxCombo", 0)),
		"wave": int(state.get("waveIndex", 0)) + 1,
		"waveTotal": state.get("waveList", []).size(),
		"fighters": state.get("fighters", []).duplicate(true),
	}


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value.brawlVersion = VERSION
	value.physicsAccumulator = _accumulator
	value.events = []
	return value


func restore(value: Dictionary) -> bool:
	if int(value.get("brawlVersion", 0)) != VERSION or not super.restore(value):
		return false
	if not value.get("fighters") is Array or value.fighters.is_empty() or value.fighters.size() > 2:
		return false
	if not value.get("enemies") is Array or not value.get("waveList") is Array:
		return false
	_accumulator = clampf(float(value.get("physicsAccumulator", 0.0)), 0.0, 0.3)
	state.events = value.get("events", []) if value.get("events") is Array else []
	state.phase = str(state.get("phase", "playing"))
	return state.phase in ["playing", "finished"]
