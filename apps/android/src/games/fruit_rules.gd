class_name FruitRules
extends GameSession

const VERSION := 3
const NORMAL_RADIUS := 0.055
const BOMB_RADIUS := 0.06
const GRAVITY := 1.62
const MAX_ACTIVE := 12
const MAX_SPAWN_QUEUE := 24
const DEFAULT_BOMB_PENALTY := 5
const DEFAULT_BONUS_POINTS := 50
const DEFAULT_FRUIT_RADIUS := 0.058
const DEFAULT_MIN_ACTIVE := 2
const DEFAULT_TARGET_TOP_MIN := 0.12
const DEFAULT_TARGET_TOP_MAX := 0.30
const DEFAULT_SKILL_DURATION := 3.0

const FALLBACK_FRUITS := [
	{"id":"watermelon","name":"西瓜","color":"#58a85c","flesh":"#ee6f65","leaf":"#2f6d42","shape":"watermelon"},
	{"id":"apple","name":"苹果","color":"#d9534f","flesh":"#ffe0b8","leaf":"#4e8c48","shape":"apple"},
	{"id":"orange","name":"橙子","color":"#e99032","flesh":"#ffd18d","leaf":"#3f824d","shape":"orange"},
	{"id":"strawberry","name":"草莓","color":"#d84e62","flesh":"#ffd3d7","leaf":"#4a8a48","shape":"strawberry"},
	{"id":"banana","name":"香蕉","color":"#e5bb3d","flesh":"#fff1b5","leaf":"#8a7c31","shape":"banana"},
	{"id":"grape","name":"葡萄","color":"#82549b","flesh":"#d9b9e8","leaf":"#4c7c46","shape":"grape"},
	{"id":"pear","name":"梨","color":"#a6bf54","flesh":"#f5f2bd","leaf":"#4a8249","shape":"pear"},
	{"id":"peach","name":"桃子","color":"#e99a78","flesh":"#ffd6bd","leaf":"#4f8d4b","shape":"peach"},
	{"id":"pineapple","name":"菠萝","color":"#c99535","flesh":"#ffe092","leaf":"#3c7a43","shape":"pineapple"},
	{"id":"mango","name":"芒果","color":"#e8b83f","flesh":"#ffe7ab","leaf":"#4f8248","shape":"mango"},
	{"id":"kiwi","name":"奇异果","color":"#8c713a","flesh":"#a7d56d","leaf":"#4a7e43","shape":"kiwi"},
	{"id":"lemon","name":"柠檬","color":"#d8c43e","flesh":"#fff4b0","leaf":"#4d8247","shape":"lemon"},
]


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var mode := str(context.get("modeId", "practice"))
	if not mode in ["practice", "challenge"]:
		mode = "practice"
	var difficulty := str(context.get("difficulty", "normal"))
	if not difficulty in ["easy", "normal", "challenge"]:
		var context_players: Variant = context.get("players", [])
		difficulty = GameTuning.resolve("auto", context_players if context_players is Array else [])
	var content: Variant = context.get("fruitData")
	if not content is Dictionary:
		content = ContentDB.get("fruit_data")
	var content_data: Dictionary = content if content is Dictionary else {}
	var specials: Variant = content_data.get("specials", {})
	var config := _sanitize_config(context.get("config"), difficulty, specials if specials is Dictionary else {}, mode)
	var palette_source: Variant = context.get("fruitTypes", content_data.get("fruits", ContentDB.fruit_types()))
	var palette := _sanitize_palette(palette_source)
	var missions := _sanitize_missions(content_data.get("missions", []))
	var stages := _sanitize_stages(content_data.get("stages", []))
	var waves := _sanitize_waves(content_data.get("practiceWaves", []), palette, stages)
	var scripted := mode == "practice" and not waves.is_empty() and not bool(context.get("legacyMode", false))
	var initial_remaining := float(config.challengeSeconds) if mode == "challenge" else 0.0
	state.merge({
		"snapshotVersion": VERSION,
		"gameId": "fruit_slice",
		"modeId": mode,
		"phase": "ready",
		"score": 0,
		"combo": 0,
		"maxCombo": 0,
		"sliced": 0,
		"missed": 0,
		"bombs": 0,
		"remaining": initial_remaining,
		"elapsed": 0.0,
		"nextSpawn": 0.55,
		"spawned": 0,
		"fruits": [],
		"events": [],
		"spawnQueue": [],
		"warnings": [],
		"config": config,
		"palette": palette,
		"difficulty": difficulty,
		"lastSliceAt": -99.0,
		"comboWindow": float(config.comboWindow),
		"startedOnce": false,
		"legacyMode": not scripted and mode == "practice",
		"reported": false,
		"wave": 1,
		"waveSpawned": 0,
		"launchIndex": 0,
		"volleys": 0,
		"missionIndex": 0,
		"missions": missions,
		"stageIndex": 0,
		"stages": stages,
		"waves": waves,
		"scripted": scripted,
		"volleyIndex": 0,
		"waveElapsed": 0.0,
		"waveSliced": 0,
		"waveGold": 0,
		"waveClearTimer": 0.0,
		"goalComplete": false,
		"completedWaves": 0,
		"strokes": {},
		"nextStrokeId": 1,
		"strokeChains": 0,
		"bestStrokePoints": 0,
		"skillCatalog": _sanitize_special_fruits(content_data.get("specialFruits", [])),
		"skill": "",
		"skillUntil": 0.0,
		"goldSliced": 0,
		"closing": false,
		"winner": -1,
	}, true)
	state.erase("fruitTypes")
	state.erase("fruitData")
	_ensure_spawn_queue(10)
	_sync_rng_state()
	return state


func handle_input(action: Dictionary) -> Dictionary:
	var kind := str(action.get("type", ""))
	if kind == "start" and str(state.get("phase", "")) == "ready":
		state.phase = "playing"
		state.startedOnce = true
		state.score = 0
		state.combo = 0
		state.maxCombo = 0
		state.sliced = 0
		state.missed = 0
		state.bombs = 0
		state.elapsed = 0.0
		state.lastSliceAt = -99.0
		state.nextSpawn = 0.25
		state.fruits = []
		state.warnings = []
		state.wave = 1
		state.waveSpawned = 0
		state.launchIndex = 0
		state.volleys = 0
		state.closing = false
		state.missionIndex = 0
		state.stageIndex = 0
		state.skill = ""
		state.skillUntil = 0.0
		state.goldSliced = 0
		state.volleyIndex = 0
		state.waveElapsed = 0.0
		state.waveSliced = 0
		state.waveGold = 0
		state.waveClearTimer = 0.0
		state.goalComplete = false
		state.completedWaves = 0
		state.strokes = {}
		state.nextStrokeId = 1
		state.strokeChains = 0
		state.bestStrokePoints = 0
		state.reported = false
		state.stageIndex = _stage_index_for_wave(0)
		if str(state.modeId) == "challenge":
			state.remaining = float(state.config.challengeSeconds)
		else:
			state.remaining = 0.0
		state.events = []
		_ensure_spawn_queue(10)
		if bool(state.get("scripted", false)):
			_spawn_initial_wave()
		_sync_rng_state()
		return {"ok": true, "started": true, "changed": true}
	if kind in ["slice", "begin_stroke", "end_stroke"] and str(state.get("phase", "")) == "playing":
		if kind == "begin_stroke":
			return _begin_stroke(int(action.get("stroke", 0)))
		if kind == "end_stroke":
			return _end_stroke(int(action.get("stroke", 0)))
		return _slice_segment(action.get("from"), action.get("to"), bool(action.get("tap", false)), int(action.get("stroke", 0)))
	if kind == "finish":
		return _finish("手动结束")
	return {"ok": false, "changed": false}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing":
		return false
	var step := clampf(delta, 0.0, 0.12)
	if step <= 0.0:
		return false
	state.elapsed = float(state.elapsed) + step
	state.waveElapsed = float(state.get("waveElapsed", 0.0)) + step * motion_scale()
	_update_warnings()
	if str(state.get("modeId", "")) == "challenge":
		state.remaining = maxf(0.0, float(state.get("remaining", 0.0)) - step)
	if not str(state.get("skill", "")).is_empty() and float(state.get("elapsed", 0.0)) >= float(state.get("skillUntil", 0.0)):
		state.skill = ""
		_add_event({"type":"skill_end"})
	var changed := false
	var kept: Array = []
	var fruit_values: Variant = state.get("fruits", [])
	var fruit_array: Array = fruit_values if fruit_values is Array else []
	for raw in fruit_array:
		if not raw is Dictionary:
			continue
		var fruit: Dictionary = raw
		var radius := maxf(0.02, float(fruit.get("radius", NORMAL_RADIUS)))
		var motion := step * motion_scale()
		fruit.y = float(fruit.get("y", 0.0)) + float(fruit.get("vy", 0.0)) * motion
		fruit.x = float(fruit.get("x", 0.0)) + float(fruit.get("vx", 0.0)) * motion
		fruit.rotation = float(fruit.get("rotation", 0.0)) + float(fruit.get("spin", 0.0)) * motion
		fruit.vy = float(fruit.get("vy", 0.0)) + float(fruit.get("gravity", state.get("config", {}).get("gravity", GRAVITY))) * motion
		if str(state.get("skill", "")) == "magnet" and str(fruit.get("special", "")) not in ["bomb", "magnet"]:
			var dx := 0.5 - float(fruit.get("x", 0.5))
			fruit.vx = move_toward(float(fruit.get("vx", 0.0)), signf(dx) * minf(absf(dx) * 1.8, 0.28), step * 0.85)
		if float(fruit.y) - radius > 1.15:
			if str(fruit.get("special", "")) != "bomb":
				state.missed = int(state.get("missed", 0)) + 1
				_add_event({"type":"miss", "x":float(fruit.get("x", 0.5)), "y":minf(1.08, float(fruit.y))})
			changed = true
			continue
		kept.append(fruit)
	state.fruits = kept
	if bool(state.get("scripted", false)):
		_tick_scripted_practice(step)
		_sync_rng_state()
		return true
	var mode := str(state.get("modeId", ""))
	var config: Dictionary = state.get("config", {})
	var max_active := maxi(1, int(config.get("maxFruits", MAX_ACTIVE)))
	var min_active := clampi(int(config.get("minActive", DEFAULT_MIN_ACTIVE)), 1, max_active)
	if mode == "challenge":
		var remaining := float(state.get("remaining", 0.0))
		var closing_seconds := float(config.get("closingSeconds", 5.0))
		var should_close := remaining <= closing_seconds and remaining > 0.0
		if should_close and not bool(state.get("closing", false)):
			state.closing = true
			state.nextSpawn = minf(float(state.nextSpawn), float(state.elapsed) + 0.08)
			_add_event({"type":"closing", "seconds":ceili(remaining)})
			changed = true
		var wave_seconds := maxf(4.0, float(config.get("challengeWaveSeconds", 12.0)))
		var expected_wave := 1 + int(floor(float(state.elapsed) / wave_seconds))
		if expected_wave > int(state.get("wave", 1)):
			state.wave = expected_wave
			state.waveSpawned = 0
			_advance_stage()
			state.nextSpawn = minf(float(state.nextSpawn), float(state.elapsed) + 0.18)
			_add_event({"type":"wave", "wave":expected_wave, "closing":bool(state.get("closing", false)), "stage":int(state.get("stageIndex", 0))})
			changed = true
		if remaining <= 0.0:
			_sync_rng_state()
			_finish("挑战时间到")
			return true
		var active_count := (state.get("fruits", []) as Array).size()
		var should_spawn := float(state.elapsed) >= float(state.nextSpawn)
		if active_count < min_active and active_count < max_active:
			should_spawn = true
		if should_spawn and active_count < max_active:
			var volley_cap := mini(
				max_active - active_count,
				random.generator.randi_range(
					maxi(1, int(config.get("volleyMin", 1))),
					maxi(1, int(config.get("volleyMax", 2)))
				)
			)
			if bool(state.get("closing", false)):
				volley_cap = mini(max_active - active_count, maxi(1, volley_cap))
			_spawn_volley(volley_cap)
			var delay_scale := 0.52 if bool(state.get("closing", false)) else 1.0
			state.nextSpawn = float(state.elapsed) + maxf(0.24, float(config.get("spawnDelay", 1.0)) * delay_scale)
			changed = true
	elif mode == "practice":
		var waves := maxi(1, int(state.config.practiceWaves))
		var total := maxi(1, int(state.config.practiceFruits))
		var per_wave := maxi(1, int(ceil(float(total) / float(waves))))
		if int(state.waveSpawned) >= per_wave and state.fruits.is_empty():
			if int(state.wave) < waves:
				state.wave = int(state.wave) + 1
				state.waveSpawned = 0
				_advance_stage()
				state.nextSpawn = float(state.elapsed) + 0.36
				_add_event({"type":"wave", "wave":int(state.wave), "stage":int(state.get("stageIndex", 0))})
				changed = true
			elif int(state.spawned) >= total:
				_sync_rng_state()
				_finish("三波水果练习完成")
				return true
		var active_count := (state.get("fruits", []) as Array).size()
		if (
			int(state.waveSpawned) < per_wave
			and int(state.spawned) < total
			and (float(state.elapsed) >= float(state.nextSpawn) or (active_count < min_active and active_count < max_active))
			and active_count < max_active
		):
			var remaining_in_wave := per_wave - int(state.waveSpawned)
			var remaining_total := total - int(state.spawned)
			var capacity := max_active - active_count
			var volley_count := mini(
				mini(remaining_in_wave, remaining_total),
				mini(capacity, random.generator.randi_range(
					maxi(1, int(config.get("volleyMin", 1))),
					maxi(1, int(config.get("volleyMax", 2)))
				))
			)
			_spawn_volley(maxi(1, volley_count))
			state.nextSpawn = float(state.elapsed) + maxf(0.28, float(state.config.spawnDelay))
			changed = true
	_sync_rng_state()
	return changed


func _slice_segment(from_value: Variant, to_value: Variant, tap: bool = false, stroke_id: int = 0) -> Dictionary:
	if not (from_value is Dictionary and to_value is Dictionary):
		return {"ok": false, "changed": false}
	if not (_finite_number(from_value.get("x")) and _finite_number(from_value.get("y"))):
		return {"ok": false, "changed": false}
	if not (_finite_number(to_value.get("x")) and _finite_number(to_value.get("y"))):
		return {"ok": false, "changed": false}
	var start := Vector2(float(from_value.get("x", 0.0)), float(from_value.get("y", 0.0)))
	var finish := Vector2(float(to_value.get("x", 0.0)), float(to_value.get("y", 0.0)))
	var tap_action := tap or start.distance_squared_to(finish) < 0.000004
	var slice_angle := atan2(finish.y - start.y, finish.x - start.x) if not tap_action else PI * 0.5
	var fruit_values: Variant = state.get("fruits", [])
	var fruit_array: Array = fruit_values if fruit_values is Array else []
	var candidates: Array = []
	for index in fruit_array.size():
		var raw: Variant = fruit_array[index]
		if not raw is Dictionary:
			continue
		var fruit: Dictionary = raw
		if not (_finite_number(fruit.get("x")) and _finite_number(fruit.get("y"))):
			continue
		var center := Vector2(float(fruit.x), float(fruit.y))
		var radius := maxf(0.02, float(fruit.get("radius", NORMAL_RADIUS))) * (1.42 if str(state.get("skill", "")) == "blade" else 1.10)
		var distance := _distance_to_segment(center, start, finish)
		if distance <= radius:
			candidates.append({"index":index, "distance":distance})
	if tap_action and candidates.size() > 1:
		candidates.sort_custom(func(a: Dictionary, b: Dictionary): return float(a.distance) < float(b.distance))
		candidates = [candidates[0]]
	var hit_indices := {}
	for candidate in candidates:
		hit_indices[int(candidate.index)] = true
	var events: Array = []
	var kept: Array = []
	var changed := false
	for index in fruit_array.size():
		var raw: Variant = fruit_array[index]
		if not raw is Dictionary:
			continue
		var fruit: Dictionary = raw
		if not hit_indices.has(index):
			kept.append(fruit)
			continue
		changed = true
		var stroke := _stroke(stroke_id)
		var special := str(fruit.get("special", ""))
		if special in ["frost", "magnet", "blade"]:
			_apply_skill(special)
			events.append({
				"type":"skill",
				"special":special,
				"x":float(fruit.get("x", 0.5)),
				"y":float(fruit.get("y", 0.5)),
			})
			continue
		if special == "bomb":
			var penalty := maxi(0, int(state.config.bombPenalty))
			var applied := mini(int(state.score), penalty)
			state.bombs = int(state.bombs) + 1
			state.combo = 0
			state.lastSliceAt = -99.0
			if not stroke.is_empty():
				stroke.combo = 0
				stroke.points = 0
				stroke.bomb = true
				state.strokes[str(stroke_id)] = stroke
			state.score = maxi(0, int(state.score) - penalty)
			var time_penalty := 0.0
			if str(state.get("modeId", "")) == "challenge":
				time_penalty = minf(
					float(state.get("remaining", 0.0)),
					float(state.config.get("bombTimePenalty", 2.0))
				)
				state.remaining = maxf(0.0, float(state.get("remaining", 0.0)) - time_penalty)
			events.append({
				"type":"bomb",
				"x":float(fruit.get("x", 0.5)),
				"y":float(fruit.get("y", 0.5)),
				"radius":float(fruit.get("radius", BOMB_RADIUS)),
				"delta":-applied,
				"penalty":penalty,
				"timePenalty":time_penalty,
			})
			continue
		var now := float(state.elapsed)
		state.combo = int(stroke.get("combo", 0)) + 1 if not stroke.is_empty() else 1
		state.lastSliceAt = now
		state.maxCombo = maxi(int(state.maxCombo), int(state.combo))
		var points := 10
		if special == "bonus":
			points += maxi(0, int(state.config.bonusPoints))
			state.goldSliced = int(state.get("goldSliced", 0)) + 1
		state.score = int(state.score) + points
		state.sliced = int(state.sliced) + 1
		state.waveSliced = int(state.get("waveSliced", 0)) + 1
		if special == "bonus":
			state.waveGold = int(state.get("waveGold", 0)) + 1
		if not stroke.is_empty():
			stroke.combo = int(state.combo)
			stroke.points = int(stroke.get("points", 0)) + points
			stroke.fruits = int(stroke.get("fruits", 0)) + 1
			state.strokes[str(stroke_id)] = stroke
		_evaluate_goal()
		var event_slice_angle := (float(fruit.get("rotation", 0.0)) + PI * 0.5) if tap_action else slice_angle
		events.append({
			"type":"slice",
			"x":float(fruit.get("x", 0.5)),
			"y":float(fruit.get("y", 0.5)),
			"vx":float(fruit.get("vx", 0.0)),
			"vy":float(fruit.get("vy", 0.0)),
			"kind":str(fruit.get("kind", "fruit")),
			"special":special,
			"color":str(fruit.get("color", "#d9534f")),
			"flesh":str(fruit.get("flesh", "#ffe0b8")),
			"leaf":str(fruit.get("leaf", "#4f8248")),
			"shape":str(fruit.get("shape", "apple")),
			"points":points,
			"combo":int(state.combo),
			"stroke":stroke_id,
			"radius":float(fruit.get("radius", NORMAL_RADIUS)),
			"sliceAngle":event_slice_angle,
			"rotation":float(fruit.get("rotation", 0.0)),
			"spin":float(fruit.get("spin", 0.0)),
		})
		if int(state.combo) >= 2:
			events.append({
				"type":"combo",
				"combo":int(state.combo),
				"x":float(fruit.get("x", 0.5)),
				"y":float(fruit.get("y", 0.5)),
			})
	state.fruits = kept
	_check_mission(events)
	_add_events(events)
	return {
		"ok": true,
		"changed": changed,
		"events": events,
		"finished": str(state.get("phase", "")) == "result",
	}


func drain_events() -> Array:
	var values: Array = state.get("events", []).duplicate(true)
	state.events = []
	return values


func motion_scale() -> float:
	return 0.56 if str(state.get("skill", "")) == "frost" else 1.0


func _stroke(stroke_id: int) -> Dictionary:
	if stroke_id <= 0:
		return {}
	var strokes: Dictionary = state.get("strokes", {})
	return strokes.get(str(stroke_id), {})


func _begin_stroke(stroke_id: int) -> Dictionary:
	if stroke_id <= 0:
		return {"ok": false, "changed": false}
	var strokes: Dictionary = state.get("strokes", {})
	if strokes.has(str(stroke_id)):
		return {"ok": true, "changed": false, "stroke": stroke_id}
	strokes[str(stroke_id)] = {"combo": 0, "points": 0, "fruits": 0, "bomb": false}
	state.strokes = strokes
	state.nextStrokeId = maxi(int(state.get("nextStrokeId", 1)), stroke_id + 1)
	return {"ok": true, "changed": true, "stroke": stroke_id}


func _end_stroke(stroke_id: int) -> Dictionary:
	var stroke := _stroke(stroke_id)
	if stroke.is_empty():
		return {"ok": false, "changed": false}
	var count := int(stroke.get("fruits", 0))
	var points := int(stroke.get("points", 0))
	var combo := int(stroke.get("combo", 0))
	var hit_bomb := bool(stroke.get("bomb", false))
	var bonus := 0
	if not hit_bomb and count >= 2:
		combo = count
		bonus = count * (count - 1) * 3
		state.score = int(state.get("score", 0)) + bonus
		points += bonus
		state.strokeChains = int(state.get("strokeChains", 0)) + 1
	state.bestStrokePoints = maxi(int(state.get("bestStrokePoints", 0)), points)
	state.maxCombo = maxi(int(state.get("maxCombo", 0)), combo)
	var strokes: Dictionary = state.get("strokes", {})
	strokes.erase(str(stroke_id))
	state.strokes = strokes
	var active_combo := 0
	for value in strokes.values():
		if value is Dictionary:
			active_combo = maxi(active_combo, int(value.get("combo", 0)))
	state.combo = active_combo
	state.lastSliceAt = float(state.get("elapsed", 0.0))
	if not hit_bomb and count >= 2:
		_evaluate_goal()
	_evaluate_goal()
	var event := {
		"type": "stroke_end", "stroke": stroke_id, "combo": combo,
		"count": count, "points": points, "bonus": bonus, "bomb": hit_bomb,
	}
	_add_event(event)
	_check_mission([event])
	return {"ok": true, "changed": true, "event": event}


func cancel_strokes() -> void:
	state.strokes = {}
	state.combo = 0


func _evaluate_goal() -> void:
	var wave := current_wave()
	if wave.is_empty() or bool(state.get("goalComplete", false)):
		return
	var complete := false
	if wave.has("targetSlices"):
		complete = int(state.get("waveSliced", 0)) >= int(wave.targetSlices)
	elif wave.has("targetStroke"):
		complete = int(state.get("maxCombo", 0)) >= int(wave.targetStroke)
	elif wave.has("targetGold"):
		complete = int(state.get("waveGold", 0)) >= int(wave.targetGold)
	elif wave.has("targetStrokeChains"):
		complete = int(state.get("strokeChains", 0)) >= int(wave.targetStrokeChains)
	if complete:
		state.goalComplete = true
		state.waveClearTimer = 0.9
		_add_event({"type":"wave_clear", "wave":int(state.get("wave", 1)), "name":str(wave.get("name", ""))})


func _tick_scripted_practice(delta: float) -> void:
	if bool(state.get("goalComplete", false)):
		state.waveClearTimer = maxf(0.0, float(state.get("waveClearTimer", 0.0)) - delta)
		if float(state.get("waveClearTimer", 0.0)) > 0.0:
			return
		var waves: Array = state.get("waves", [])
		state.completedWaves = int(state.get("completedWaves", 0)) + 1
		if int(state.get("wave", 1)) >= waves.size():
			_finish("果园初次丰收完成")
			return
		_start_scripted_wave(int(state.get("wave", 1)))
		return
	var wave := current_wave()
	var volleys: Array = wave.get("volleys", [])
	var index := int(state.get("volleyIndex", 0))
	var capacity := int(state.get("config", {}).get("maxFruits", MAX_ACTIVE))
	if index < volleys.size() and float(state.get("waveElapsed", 0.0)) >= float(volleys[index].get("at", 0.0)) and (state.get("fruits", []) as Array).size() + (volleys[index].get("items", []) as Array).size() <= capacity:
		_spawn_scripted_volley(volleys[index])
		index += 1
		state.volleyIndex = index
	if not bool(state.get("scripted", false)):
		return
	if index >= volleys.size() and (state.get("fruits", []) as Array).is_empty() and (state.get("warnings", []) as Array).is_empty():
		_add_event({"type":"retry_wave", "message":"没关系，再跟着果香试一次。"})
		_start_scripted_wave(int(state.get("wave", 1)) - 1)


func _start_scripted_wave(index: int) -> void:
	var waves: Array = state.get("waves", [])
	if waves.is_empty():
		return
	var safe_index := clampi(index, 0, waves.size() - 1)
	var wave: Dictionary = waves[safe_index]
	state.wave = safe_index + 1
	state.waveElapsed = 0.0
	state.waveSliced = 0
	state.waveGold = 0
	state.volleyIndex = 0
	state.waveSpawned = 0
	state.waveClearTimer = 0.0
	state.goalComplete = false
	state.fruits = []
	state.warnings = []
	cancel_strokes()
	state.stageIndex = _stage_index_for_wave(safe_index)
	_add_event({"type":"wave", "wave":state.wave, "stage":state.stageIndex, "name":str(wave.get("name", "")), "goal":str(wave.get("goal", "")), "announcement":str(wave.get("announcement", ""))})


func _spawn_initial_wave() -> void:
	var wave := current_wave()
	var volleys: Array = wave.get("volleys", [])
	if volleys.is_empty():
		return
	_spawn_scripted_volley(volleys[0])
	state.volleyIndex = 1


func current_wave() -> Dictionary:
	var waves: Array = state.get("waves", [])
	var index := clampi(int(state.get("wave", 1)) - 1, 0, maxi(0, waves.size() - 1))
	return waves[index] if not waves.is_empty() and waves[index] is Dictionary else {}


func _stage_index_for_wave(index: int) -> int:
	var waves: Array = state.get("waves", [])
	var stages: Array = state.get("stages", [])
	if index < 0 or index >= waves.size():
		return 0
	for stage_index in stages.size():
		if str(stages[stage_index].get("id", "")) == str(waves[index].get("stage", "")):
			return stage_index
	return index % maxi(1, stages.size())


func _spawn_scripted_volley(volley: Dictionary) -> void:
	for raw in volley.get("items", []):
		if raw is Dictionary:
			_spawn_scripted_item(raw)
	state.volleys = int(state.get("volleys", 0)) + 1


func _spawn_scripted_item(item: Dictionary) -> void:
	var warning_seconds := float(item.get("warning", 0.0))
	var entry := item.duplicate(true)
	entry.spawnAt = float(state.get("waveElapsed", 0.0)) + warning_seconds
	if warning_seconds > 0.0:
		entry.id = "warning-%s-%s" % [int(state.get("wave", 1)), int(state.get("launchIndex", 0))]
		state.warnings.append(entry)
		state.launchIndex = int(state.get("launchIndex", 0)) + 1
		_add_event({"type":"warning", "special":str(entry.get("special", "")), "x":float(entry.get("startX", 0.5)), "y":0.92, "seconds":warning_seconds})
	else:
		_launch_scripted_item(entry)


func _update_warnings() -> void:
	var remaining: Array = []
	for warning in state.get("warnings", []):
		if float(state.get("waveElapsed", 0.0)) >= float(warning.get("spawnAt", INF)):
			_launch_scripted_item(warning)
		else:
			remaining.append(warning)
	state.warnings = remaining


func _launch_scripted_item(item: Dictionary) -> void:
	var palette: Array = state.get("palette", [])
	var kind := str(item.get("fruit", "apple"))
	var special := str(item.get("special", ""))
	if kind == "bomb":
		kind = "orange"
		special = "bomb"
	var fruit := _fruit_for_kind(palette, kind)
	if fruit.is_empty():
		return
	if special in ["frost", "magnet", "blade"]:
		var catalog: Dictionary = state.get("skillCatalog", {})
		fruit.merge(catalog.get(special, {}), true)
	var start := Vector2(clampf(float(item.get("startX", 0.5)), -0.04, 1.04), clampf(float(item.get("startY", 1.04)), 0.94, 1.10))
	var target_x := clampf(float(item.get("targetX", 0.5)), 0.06, 0.94)
	var apex_y := clampf(float(item.get("apexY", 0.25)), 0.08, 0.46)
	var gravity := clampf(float(item.get("gravity", state.get("config", {}).get("gravity", GRAVITY))), 1.0, 3.2)
	var apex_time := sqrt(2.0 * maxf(0.30, start.y - apex_y) / gravity)
	var radius := float(state.get("config", {}).get("fruitRadius", DEFAULT_FRUIT_RADIUS)) * _fruit_size_factor(kind)
	if special == "bomb":
		radius = float(state.get("config", {}).get("bombRadius", BOMB_RADIUS))
	elif special == "bonus":
		radius = float(state.get("config", {}).get("bonusRadius", radius))
	state.fruits.append({
		"id":"fruit-%s-%s" % [int(state.get("spawned", 0)), int(state.get("wave", 1))],
		"kind":kind, "name":str(fruit.get("name", "水果")),
		"color":str(fruit.get("color", "#d9534f")), "flesh":str(fruit.get("flesh", "#ffe0b8")),
		"leaf":str(fruit.get("leaf", "#4f8248")), "shape":str(fruit.get("shape", "apple")),
		"special":special, "x":start.x, "y":start.y,
		"vx":(target_x - start.x) / maxf(0.28, apex_time), "vy":-gravity * apex_time,
		"gravity":gravity, "radius":radius, "rotation":float(item.get("rotation", 0.0)),
		"spin":float(item.get("spin", 0.32)), "spawnPoint":"scripted", "targetX":target_x, "apexY":apex_y,
	})
	state.spawned = int(state.get("spawned", 0)) + 1
	state.waveSpawned = int(state.get("waveSpawned", 0)) + 1
	_add_event({"type":"launch", "special":special, "x":start.x, "y":start.y})


func _add_event(event: Dictionary) -> void:
	_add_events([event])


func _add_events(events: Array) -> void:
	if events.is_empty():
		return
	var target: Array = state.get("events", [])
	for event in events:
		if event is Dictionary:
			target.append(event)
	state.events = target.slice(maxi(0, target.size() - 48))


func _spawn_volley(limit: int) -> void:
	var max_active := maxi(1, int(state.get("config", {}).get("maxFruits", MAX_ACTIVE)))
	var remaining := maxi(0, mini(limit, max_active - (state.get("fruits", []) as Array).size()))
	if remaining <= 0:
		return
	for _index in range(remaining):
		_spawn_one()
	state.volleys = int(state.get("volleys", 0)) + 1


func _spawn_one() -> void:
	var mode := str(state.get("modeId", ""))
	var config: Dictionary = state.get("config", {})
	var max_active := maxi(1, int(config.get("maxFruits", MAX_ACTIVE)))
	if (state.get("fruits", []) as Array).size() >= max_active:
		return
	var palette: Array = state.get("palette", [])
	if palette.is_empty():
		palette = FALLBACK_FRUITS.duplicate(true)
	_ensure_spawn_queue(10)
	var queue: Array = state.get("spawnQueue", [])
	var kind := str(queue.pop_front()) if not queue.is_empty() else str(palette[0].get("id", "apple"))
	state.spawnQueue = queue
	var fruit := _fruit_for_kind(palette, kind)
	if fruit.is_empty():
		var fallback_fruit: Variant = palette[random.generator.randi_range(0, palette.size() - 1)]
		fruit = fallback_fruit if fallback_fruit is Dictionary else {}
	var special := ""
		var special := ""
	var closing := mode == "challenge" and bool(state.get("closing", false))
	if mode == "challenge":
		var bomb_chance := 0.0 if closing else clampf(float(config.get("bombChance", 0.0)), 0.0, 1.0)
		var bonus_chance := clampf(float(config.get("bonusChance", 0.0)), 0.0, 1.0)
		if closing:
			bonus_chance = maxf(0.38, bonus_chance)
		if random.generator.randf() < bomb_chance:
			special = "bomb"
		elif random.generator.randf() < bonus_chance:
			special = "bonus"
		elif random.generator.randf() < float(config.get("specialFruitChance", 0.07)):
			special = str(["frost", "magnet", "blade"][random.generator.randi_range(0, 2)])
	var launch := _launch_descriptor(mode, config, int(state.get("launchIndex", 0)))
	var start := Vector2(float(launch.startX), float(launch.startY))
	var target_x := float(launch.targetX)
	var apex_y := random.generator.randf_range(
		float(config.get("targetTopMin", DEFAULT_TARGET_TOP_MIN)),
		float(config.get("targetTopMax", DEFAULT_TARGET_TOP_MAX))
	)
	var gravity := maxf(0.8, float(config.get("gravity", 1.9)))
	var rise := maxf(0.30, start.y - apex_y)
	var apex_time := sqrt(2.0 * rise / gravity)
	var vx := (target_x - start.x) / maxf(0.28, apex_time)
	var vy := -gravity * apex_time
	var base_radius := float(config.get("fruitRadius", DEFAULT_FRUIT_RADIUS))
	var radius := base_radius * _fruit_size_factor(str(fruit.get("id", "apple"))) * random.generator.randf_range(0.94, 1.06)
	if special == "bomb":
		radius = float(config.get("bombRadius", BOMB_RADIUS))
	elif special == "bonus":
		radius = float(config.get("bonusRadius", base_radius))
	var fruit_state := {
		"id": "fruit-%s-%s" % [str(state.get("spawned", 0)), str(state.get("wave", 1))],
		"kind": str(fruit.get("id", "apple")),
		"name": str(fruit.get("name", "水果")),
		"color": str(fruit.get("color", "#d9534f")),
		"flesh": str(fruit.get("flesh", "#ffe0b8")),
		"leaf": str(fruit.get("leaf", "#4f8248")),
		"shape": str(fruit.get("shape", "apple")),
		"special": special,
		"x": start.x,
		"y": start.y,
		"vx": vx * random.generator.randf_range(0.94, 1.06),
		"vy": vy,
		"gravity": gravity,
		"radius": radius,
		"rotation": random.generator.randf_range(-0.25, 0.25),
		"spin": random.generator.randf_range(-0.8, 0.8),
		"spawnPoint": str(launch.name),
		"targetX": target_x,
		"apexY": apex_y,
	}
	if special == "bomb" and not bool(state.get("scripted", false)):
		state.warnings.append({
			"special":"bomb", "startX":start.x, "startY":start.y,
			"targetX":target_x, "apexY":apex_y, "gravity":gravity,
			"fruit":kind, "spawnAt":float(state.get("waveElapsed", 0.0)) + 1.0,
		})
		_add_event({"type":"warning", "special":"bomb", "x":start.x, "y":0.92, "seconds":1.0})
		state.launchIndex = int(state.get("launchIndex", 0)) + 1
		_sync_rng_state()
		return
	state.fruits.append(fruit_state)
	state.launchIndex = int(state.get("launchIndex", 0)) + 1
	state.spawned = int(state.get("spawned", 0)) + 1
	state.waveSpawned = int(state.get("waveSpawned", 0)) + 1
	state.stageIndex = clampi(int(state.get("stageIndex", 0)), 0, maxi(0, (state.get("stages", []) as Array).size() - 1))
	_sync_rng_state()


func _apply_skill(kind: String) -> void:
	state.skill = kind
	var catalog: Dictionary = state.get("skillCatalog", {})
	var definition: Dictionary = catalog.get(kind, {})
	var duration := float(definition.get("duration", DEFAULT_SKILL_DURATION)) if not definition.is_empty() else DEFAULT_SKILL_DURATION
	state.skillUntil = float(state.get("elapsed", 0.0)) + duration
	_add_event({"type":"skill_start", "skill":kind})


func _advance_stage() -> void:
	var stages: Array = state.get("stages", [])
	if stages.is_empty():
		return
	state.stageIndex = (int(state.get("stageIndex", 0)) + 1) % stages.size()


func _check_mission(events: Array) -> void:
	var missions: Array = state.get("missions", [])
	var index := int(state.get("missionIndex", 0))
	if index >= missions.size():
		return
	var mission: Dictionary = missions[index]
	var current := 0
	var target := maxi(1, int(mission.get("target", 1)))
	match str(mission.get("type", "")):
		"combo":
			current = int(state.get("maxCombo", 0))
		"sliced":
			current = int(state.get("sliced", 0))
		"gold":
			current = int(state.get("goldSliced", 0))
	if current < target:
		return
	var reward := maxi(0, int(mission.get("reward", 0)))
	state.score = int(state.get("score", 0)) + reward
	state.missionIndex = index + 1
	events.append({
		"type":"mission",
		"id":str(mission.get("id", "")),
		"name":str(mission.get("name", "")),
		"reward":reward,
	})


func _launch_descriptor(mode: String, config: Dictionary, index: int) -> Dictionary:
	var pattern := [0, 2, 4, 1, 3]
	var slot := int(pattern[posmod(index, pattern.size())])
	var corner_share := clampf(float(config.get("cornerShare", 0.34)), 0.0, 1.0)
	if slot in [2, 3] and random.generator.randf() < corner_share:
		slot = 0 if random.generator.randf() < 0.5 else 4
	if mode == "practice" and random.generator.randf() < 0.18:
		slot = 1 if slot in [0, 2] else 3
	var descriptor := {}
	match slot:
		0:
			descriptor = {
				"name":"left_corner",
				"startX":-0.035,
				"startY":random.generator.randf_range(0.94, 1.00),
				"targetX":random.generator.randf_range(0.64, 0.90),
			}
		1:
			descriptor = {
				"name":"bottom_left",
				"startX":random.generator.randf_range(0.10, 0.27),
				"startY":random.generator.randf_range(1.01, 1.06),
				"targetX":random.generator.randf_range(0.42, 0.78),
			}
		3:
			descriptor = {
				"name":"bottom_right",
				"startX":random.generator.randf_range(0.73, 0.90),
				"startY":random.generator.randf_range(1.01, 1.06),
				"targetX":random.generator.randf_range(0.22, 0.58),
			}
		4:
			descriptor = {
				"name":"right_corner",
				"startX":1.035,
				"startY":random.generator.randf_range(0.94, 1.00),
				"targetX":random.generator.randf_range(0.10, 0.36),
			}
		_:
			descriptor = {
				"name":"bottom_center",
				"startX":random.generator.randf_range(0.40, 0.60),
				"startY":random.generator.randf_range(1.02, 1.08),
				"targetX":random.generator.randf_range(0.18, 0.82),
			}
	return descriptor


func _fruit_size_factor(kind: String) -> float:
	match kind:
		"watermelon":
			return 1.24
		"pineapple":
			return 1.16
		"banana":
			return 1.10
		"pear", "peach", "mango":
			return 1.04
		"grape", "strawberry", "kiwi":
			return 0.92
		_:
			return 1.0


func _ensure_spawn_queue(minimum: int = 10) -> void:
	if state.is_empty():
		return
	var palette: Array = state.get("palette", [])
	if palette.is_empty():
		return
	var queue: Array = state.get("spawnQueue", [])
	var target := clampi(minimum, 1, MAX_SPAWN_QUEUE)
	while queue.size() < target and queue.size() < MAX_SPAWN_QUEUE:
		var entry: Variant = palette[random.generator.randi_range(0, palette.size() - 1)]
		if entry is Dictionary:
			var fruit_id := str(entry.get("id", ""))
			if not fruit_id.is_empty():
				queue.append(fruit_id)
	state.spawnQueue = queue
	_sync_rng_state()


func _fruit_for_kind(palette: Array, kind: String) -> Dictionary:
	for raw in palette:
		if raw is Dictionary and str(raw.get("id", "")) == kind:
			return raw.duplicate(true)
	return {}


func _sanitize_palette(value: Variant) -> Array:
	var result: Array = []
	if value is Array:
		for raw in value:
			if result.size() >= 24:
				break
			if not raw is Dictionary:
				continue
			var fruit_id := str(raw.get("id", "")).strip_edges()
			if fruit_id.is_empty():
				continue
			var duplicate := false
			for existing in result:
				if str(existing.get("id", "")) == fruit_id:
					duplicate = true
					break
			if duplicate:
				continue
			result.append({
				"id":fruit_id,
				"name":str(raw.get("name", "水果")),
				"color":str(raw.get("color", "#d9534f")),
				"flesh":str(raw.get("flesh", "#ffe0b8")),
				"leaf":str(raw.get("leaf", "#4f8248")),
				"shape":str(raw.get("shape", "apple")),
			})
	if result.is_empty():
		result = FALLBACK_FRUITS.duplicate(true)
	return result


func _sanitize_missions(value: Variant) -> Array:
	var result: Array = []
	if value is Array:
		for raw in value:
			if not raw is Dictionary:
				continue
			var identifier := str(raw.get("id", "")).strip_edges()
			var kind := str(raw.get("type", "")).strip_edges()
			if identifier.is_empty() or not kind in ["combo", "sliced", "gold"]:
				continue
			result.append({
				"id": identifier,
				"name": str(raw.get("name", identifier)),
				"type": kind,
				"target": maxi(1, int(raw.get("target", 1))),
				"reward": maxi(0, int(raw.get("reward", 0))),
			})
	return result


func _sanitize_stages(value: Variant) -> Array:
	var result: Array = []
	if value is Array:
		for raw in value:
			if not raw is Dictionary:
				continue
			var identifier := str(raw.get("id", "")).strip_edges()
			if identifier.is_empty():
				continue
			var sky: Array = []
			var sky_value: Variant = raw.get("sky", [])
			if sky_value is Array:
				for color in sky_value:
					sky.append(str(color))
			result.append({
				"id": identifier,
				"name": str(raw.get("name", identifier)),
				"sky": sky,
				"ground": str(raw.get("ground", "#d8f0c8")),
				"accent": str(raw.get("accent", "#8bbf86")),
			})
	return result


func _sanitize_special_fruits(value: Variant) -> Dictionary:
	var result := {}
	if not value is Array:
		return result
	for raw in value:
		if not raw is Dictionary or not str(raw.get("id", "")) in ["frost", "magnet", "blade"]:
			continue
		result[str(raw.id)] = {
			"color": str(raw.get("color", "#8fd7e8")),
			"flesh": str(raw.get("flesh", "#e8fbff")),
			"leaf": str(raw.get("leaf", "#4d8fa3")),
			"shape": str(raw.get("shape", "kiwi")),
			"duration": clampf(float(raw.get("duration", DEFAULT_SKILL_DURATION)), 1.0, 8.0),
		}
	return result


func _sanitize_waves(value: Variant, palette: Array, stages: Array) -> Array:
	var result: Array = []
	if not value is Array:
		return result
	var fruit_ids := {}
	var stage_ids := {}
	for fruit in palette:
		fruit_ids[str(fruit.get("id", ""))] = true
	for stage in stages:
		stage_ids[str(stage.get("id", ""))] = true
	for raw in value:
		if not raw is Dictionary or result.size() >= 12:
			continue
		var identifier := str(raw.get("id", "")).strip_edges()
		var volleys_value: Variant = raw.get("volleys", [])
		if identifier.is_empty() or not volleys_value is Array or volleys_value.is_empty():
			continue
		var goals := 0
		var wave := {
			"id":identifier, "name":str(raw.get("name", identifier)),
			"goal":str(raw.get("goal", "切开水果")), "stage":str(raw.get("stage", "orchard")),
			"announcement":str(raw.get("announcement", "")), "volleys":[],
		}
		for goal in ["targetSlices", "targetStroke", "targetGold", "targetStrokeChains"]:
			if raw.has(goal) and int(raw.get(goal, 0)) > 0:
				wave[goal] = clampi(int(raw.get(goal, 1)), 1, 60)
				goals += 1
		if goals != 1 or not stage_ids.has(str(wave.stage)):
			continue
		var valid := true
		for entry in volleys_value:
			if not entry is Dictionary or not entry.get("items", []) is Array or (entry.items as Array).is_empty():
				valid = false
				break
			var volley := {"at":clampf(float(entry.get("at", 0.0)), 0.0, 90.0), "items":[]}
			for item in entry.items:
				if not item is Dictionary or not (fruit_ids.has(str(item.get("fruit", ""))) or str(item.get("fruit", "")) == "bomb"):
					valid = false
					break
				var special := str(item.get("special", ""))
				if special not in ["", "bomb", "bonus", "frost", "magnet", "blade"] or str(item.get("fruit", "")) == "bomb" and special != "bomb":
					valid = false
					break
				volley.items.append({
					"fruit":str(item.get("fruit", "apple")), "special":special,
					"startX":clampf(float(item.get("startX", 0.5)), -0.04, 1.04),
					"startY":clampf(float(item.get("startY", 1.04)), 0.94, 1.10),
					"targetX":clampf(float(item.get("targetX", 0.5)), 0.06, 0.94),
					"apexY":clampf(float(item.get("apexY", 0.25)), 0.08, 0.46),
					"gravity":clampf(float(item.get("gravity", 1.56)), 1.0, 3.2),
					"warning":clampf(float(item.get("warning", 0.0)), 0.0, 2.0),
				})
			if not valid:
				break
			wave.volleys.append(volley)
		if valid:
			result.append(wave)
	return result


func _sanitize_config(value: Variant, difficulty: String, specials: Dictionary = {}, mode: String = "practice") -> Dictionary:
	var source: Dictionary = value if value is Dictionary else {}
	var bomb_special: Variant = specials.get("bomb", {})
	var bonus_special: Variant = specials.get("bonus", {})
	var bomb_data: Dictionary = bomb_special if bomb_special is Dictionary else {}
	var bonus_data: Dictionary = bonus_special if bonus_special is Dictionary else {}
	var bomb_penalty_default := int(bomb_data.get("scorePenalty", DEFAULT_BOMB_PENALTY))
	var bonus_points_default := int(bonus_data.get("points", DEFAULT_BONUS_POINTS))
	var bomb_radius_default := float(bomb_data.get("radius", BOMB_RADIUS))
	var bonus_radius_default := float(bonus_data.get("radius", NORMAL_RADIUS))
	var practice_mode := mode == "practice"
	var practice_max_default := _tuning_int(difficulty, "practiceMaxFruits", _tuning_int(difficulty, "maxFruits", 7))
	var challenge_max_default := _tuning_int(difficulty, "challengeMaxFruits", _tuning_int(difficulty, "maxFruits", 9))
	var max_default := practice_max_default if practice_mode else challenge_max_default
	var min_default := _tuning_int(
		difficulty,
		"practiceMinActive" if practice_mode else "challengeMinActive",
		_tuning_int(difficulty, "minActive", 2)
	)
	var volley_min_default := _tuning_int(
		difficulty,
		"practiceVolleyMin" if practice_mode else "challengeVolleyMin",
		1 if practice_mode else 2
	)
	var volley_max_default := _tuning_int(
		difficulty,
		"practiceVolleyMax" if practice_mode else "challengeVolleyMax",
		2 if practice_mode else 3
	)
	var bomb_default := 0.0 if practice_mode else _tuning_float(difficulty, "bombChance", 0.12)
	var result := {
		"practiceWaves": clampi(_int_or(source.get("practiceWaves"), _tuning_int(difficulty, "practiceWaves", 3)), 1, 4),
		"practiceFruits": clampi(_int_or(source.get("practiceFruits"), _tuning_int(difficulty, "practiceFruits", 24)), 1, 60),
		"challengeSeconds": clampf(_float_or(source.get("challengeSeconds"), _tuning_float(difficulty, "challengeSeconds", 60.0)), 0.5, 180.0),
		"spawnDelay": clampf(_float_or(source.get("spawnDelay"), _tuning_float(difficulty, "spawnDelay", 1.15)), 0.05, 3.0),
		"maxFruits": clampi(_int_or(source.get("maxFruits"), max_default), 1, MAX_ACTIVE),
		"minActive": clampi(_int_or(source.get("minActive"), min_default), 1, MAX_ACTIVE),
		"volleyMin": clampi(_int_or(source.get("volleyMin"), volley_min_default), 1, 4),
		"volleyMax": clampi(_int_or(source.get("volleyMax"), volley_max_default), 1, 5),
		"bombChance": clampf(_float_or(source.get("bombChance"), bomb_default), 0.0, 1.0),
		"bonusChance": clampf(_float_or(source.get("bonusChance"), _tuning_float(difficulty, "bonusChance", 0.10)), 0.0, 1.0),
		"specialFruitChance": clampf(_float_or(source.get("specialFruitChance"), _tuning_float(difficulty, "specialFruitChance", 0.07)), 0.0, 0.35),
		"comboWindow": clampf(_float_or(source.get("comboWindow"), _tuning_float(difficulty, "comboWindow", 0.46)), 0.05, 2.0),
		"fruitRadius": clampf(_float_or(source.get("fruitRadius"), _tuning_float(difficulty, "fruitRadius", DEFAULT_FRUIT_RADIUS)), 0.032, 0.10),
		"gravity": clampf(_float_or(source.get("gravity"), _tuning_float(difficulty, "gravity", 1.9)), 1.0, 3.2),
		"targetTopMin": clampf(_float_or(source.get("targetTopMin"), _tuning_float(difficulty, "targetTopMin", DEFAULT_TARGET_TOP_MIN)), 0.04, 0.44),
		"targetTopMax": clampf(_float_or(source.get("targetTopMax"), _tuning_float(difficulty, "targetTopMax", DEFAULT_TARGET_TOP_MAX)), 0.10, 0.50),
		"cornerShare": clampf(_float_or(source.get("cornerShare"), _tuning_float(difficulty, "cornerShare", 0.34)), 0.0, 0.8),
		"challengeWaveSeconds": clampf(_float_or(source.get("challengeWaveSeconds"), _tuning_float(difficulty, "challengeWaveSeconds", 12.0)), 4.0, 30.0),
		"closingSeconds": clampf(_float_or(source.get("closingSeconds"), _tuning_float(difficulty, "closingSeconds", 5.0)), 2.0, 12.0),
		"bombPenalty": clampi(_int_or(source.get("bombPenalty"), bomb_penalty_default), 0, 50),
		"bombTimePenalty": clampf(_float_or(source.get("bombTimePenalty"), 2.0), 0.0, 8.0),
		"bonusPoints": clampi(_int_or(source.get("bonusPoints"), bonus_points_default), 0, 500),
		"bombRadius": clampf(_float_or(source.get("bombRadius"), bomb_radius_default), 0.025, 0.10),
		"bonusRadius": clampf(_float_or(source.get("bonusRadius"), bonus_radius_default), 0.025, 0.10),
	}
	result.minActive = mini(int(result.maxFruits), int(result.minActive))
	result.volleyMin = mini(int(result.maxFruits), int(result.volleyMin))
	result.volleyMax = clampi(int(result.volleyMax), int(result.volleyMin), 5)
	if float(result.targetTopMax) < float(result.targetTopMin):
		var top_min := float(result.targetTopMax)
		result.targetTopMax = result.targetTopMin
		result.targetTopMin = top_min
	return result


func _config_is_valid(value: Dictionary) -> bool:
	var ranges := {
		"practiceWaves":[1.0, 4.0],
		"practiceFruits":[1.0, 60.0],
		"challengeSeconds":[0.5, 180.0],
		"spawnDelay":[0.05, 3.0],
		"maxFruits":[1.0, float(MAX_ACTIVE)],
		"minActive":[1.0, float(MAX_ACTIVE)],
		"volleyMin":[1.0, 4.0],
		"volleyMax":[1.0, 5.0],
		"bombChance":[0.0, 1.0],
		"bonusChance":[0.0, 1.0],
		"comboWindow":[0.05, 2.0],
		"fruitRadius":[0.032, 0.10],
		"gravity":[1.0, 3.2],
		"targetTopMin":[0.04, 0.44],
		"targetTopMax":[0.10, 0.50],
		"cornerShare":[0.0, 0.8],
		"challengeWaveSeconds":[4.0, 30.0],
		"closingSeconds":[2.0, 12.0],
	}
	for key in ranges:
		if not value.has(key) or not _finite_number(value.get(key)):
			return false
		var number := float(value[key])
		var limits: Array = ranges[key]
		if number < float(limits[0]) or number > float(limits[1]):
			return false
	for key in ["bombPenalty", "bonusPoints", "bombRadius", "bonusRadius"]:
		if value.has(key) and not _finite_number(value.get(key)):
			return false
	if value.has("bombPenalty"):
		var penalty := int(value.bombPenalty)
		if penalty < 0 or penalty > 50:
			return false
	if value.has("bonusPoints"):
		var points := int(value.bonusPoints)
		if points < 0 or points > 500:
			return false
	for key in ["practiceWaves", "practiceFruits", "maxFruits", "minActive", "volleyMin", "volleyMax", "bombPenalty", "bonusPoints"]:
		if value.has(key) and not _whole_number(value.get(key)):
			return false
	if value.has("minActive") and int(value.minActive) > int(value.maxFruits):
		return false
	if value.has("volleyMin") and value.has("volleyMax") and (
		int(value.volleyMin) > int(value.volleyMax) or int(value.volleyMax) > int(value.maxFruits)
	):
		return false
	if value.has("targetTopMin") and value.has("targetTopMax") and float(value.targetTopMin) > float(value.targetTopMax):
		return false
	for key in ["bombRadius", "bonusRadius"]:
		if value.has(key) and not (float(value[key]) >= 0.025 and float(value[key]) <= 0.10):
			return false
	return true


func _palette_is_valid(value: Variant) -> bool:
	if not value is Array or value.is_empty() or value.size() > 24:
		return false
	var seen := {}
	for raw in value:
		if not raw is Dictionary:
			return false
		for key in ["id", "name", "color", "flesh", "leaf", "shape"]:
			if not raw.get(key) is String or str(raw.get(key, "")).strip_edges().is_empty():
				return false
		var fruit_id := str(raw.id)
		if seen.has(fruit_id):
			return false
		seen[fruit_id] = true
	return true


func _spawn_queue_is_valid(value: Variant, palette: Array, mode: String) -> bool:
	if not value is Array or value.size() > MAX_SPAWN_QUEUE:
		return false
	if not mode in ["practice", "challenge"]:
		return false
	var ids := {}
	for raw in palette:
		if raw is Dictionary:
			ids[str(raw.get("id", ""))] = true
	for raw in value:
		if not raw is String or str(raw).is_empty() or not ids.has(str(raw)):
			return false
	return true


func _valid_fruits(value: Variant, palette: Array, mode: String, config: Dictionary) -> bool:
	if not value is Array or value.size() > int(config.maxFruits):
		return false
	var palette_ids := {}
	for raw in palette:
		if raw is Dictionary:
			palette_ids[str(raw.get("id", ""))] = true
	var seen_ids := {}
	for raw in value:
		if not raw is Dictionary:
			return false
		var fruit: Dictionary = raw
		for key in ["x", "y", "vx", "vy", "gravity", "rotation", "spin", "radius"]:
			if not _finite_number(fruit.get(key)):
				return false
		for key in ["id", "kind", "name", "color", "flesh", "leaf", "shape", "special"]:
			if not fruit.get(key) is String:
				return false
		var fruit_id := str(fruit.id)
		if fruit_id.is_empty() or seen_ids.has(fruit_id):
			return false
		seen_ids[fruit_id] = true
		if not palette_ids.has(str(fruit.kind)):
			return false
		var special := str(fruit.special)
		if not special in ["", "bomb", "bonus", "frost", "magnet", "blade"]:
			return false
		if mode == "practice" and not special.is_empty() and bool(state.get("legacyMode", false)):
			return false
		var x := float(fruit.x)
		var y := float(fruit.y)
		var radius := float(fruit.radius)
		if x < -1.0 or x > 2.0 or y < -1.0 or y > 1.5:
			return false
		if absf(float(fruit.vx)) > 5.0 or absf(float(fruit.vy)) > 5.0:
			return false
		if float(fruit.get("gravity", 0.0)) < 0.8 or float(fruit.get("gravity", 0.0)) > 3.4:
			return false
		if radius < 0.02 or radius > 0.10:
			return false
		if special == "bomb" and radius < 0.025:
			return false
	return true


func _distance_to_segment(point: Vector2, start: Vector2, finish: Vector2) -> float:
	var segment := finish - start
	var length_squared := segment.length_squared()
	if length_squared <= 0.000001:
		return point.distance_to(start)
	var amount := clampf((point - start).dot(segment) / length_squared, 0.0, 1.0)
	return point.distance_to(start + segment * amount)


func _finish(reason: String) -> Dictionary:
	if str(state.get("phase", "")) == "result":
		return {"ok": true, "finished": true, "changed": false}
	state.phase = "result"
	state.winner = -1
	state.reason = reason
	return {"ok": true, "finished": true, "changed": true}


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value.snapshotVersion = VERSION
	value.events = []
	value.phase = str(state.get("phase", "ready"))
	value.rngState = str(random.generator.state)
	value.spawnQueue = state.get("spawnQueue", []).duplicate(true)
	return value


func restore(value: Dictionary) -> bool:
	if not value is Dictionary or not int(value.get("snapshotVersion", 0)) in [2, VERSION]:
		return false
	if str(value.get("gameId", "")) != "fruit_slice":
		return false
	var players_value: Variant = value.get("players", [])
	if not players_value is Array or players_value.size() != 1:
		return false
	if not value.get("rngState") is String or not str(value.rngState).is_valid_int():
		return false
	if not super.restore(value):
		return false
	var mode := str(state.get("modeId", ""))
	var phase := str(state.get("phase", ""))
	if not mode in ["practice", "challenge"] or not phase in ["ready", "playing", "result"]:
		return _reject_restore()
	if not str(state.get("difficulty", "")) in ["easy", "normal", "challenge"]:
		return _reject_restore()
	if not state.get("reported") is bool or not state.get("startedOnce") is bool:
		return _reject_restore()
	var config_value: Variant = state.get("config", {})
	if not config_value is Dictionary or not _config_is_valid(config_value):
		return _reject_restore()
	var config := _sanitize_config(config_value, str(state.get("difficulty", "normal")), {}, mode)
	var palette_value: Variant = state.get("palette", [])
	if not _palette_is_valid(palette_value):
		return _reject_restore()
	var palette: Array = _sanitize_palette(palette_value)
	var numeric_keys := ["score", "sliced", "missed", "bombs", "combo", "maxCombo", "spawned", "wave", "waveSpawned", "launchIndex", "volleys"]
	for key in numeric_keys:
		if not _whole_number(state.get(key)):
			return _reject_restore()
	var float_keys := ["remaining", "elapsed", "nextSpawn"]
	for key in float_keys:
		if not _finite_number(state.get(key)):
			return _reject_restore()
	var last_slice_value: Variant = state.get("lastSliceAt", -99.0)
	if not _finite_number(last_slice_value):
		return _reject_restore()
	if int(state.score) < 0 or int(state.sliced) < 0 or int(state.missed) < 0 or int(state.bombs) < 0:
		return _reject_restore()
	if int(state.combo) < 0 or int(state.maxCombo) < int(state.combo):
		return _reject_restore()
	if int(state.spawned) < 0 or int(state.waveSpawned) < 0:
		return _reject_restore()
	if int(state.get("launchIndex", 0)) < 0 or int(state.get("volleys", 0)) < 0:
		return _reject_restore()
	if float(state.elapsed) < 0.0 or float(state.nextSpawn) < 0.0:
		return _reject_restore()
	var last_slice := float(last_slice_value)
	if last_slice >= 0.0 and last_slice > float(state.elapsed) + 0.05:
		return _reject_restore()
	if int(state.combo) > 0 and not bool(state.get("scripted", false)) and (
		last_slice < 0.0
		or float(state.elapsed) - last_slice > float(config.comboWindow) + 0.05
	):
		return _reject_restore()
	if mode == "challenge":
		if float(state.remaining) < 0.0 or float(state.remaining) > float(config.challengeSeconds) + 0.05:
			return _reject_restore()
	elif absf(float(state.remaining)) > 0.01:
		return _reject_restore()
	var waves := int(config.practiceWaves)
	var total := int(config.practiceFruits)
	var per_wave := maxi(1, int(ceil(float(total) / float(waves))))
	if bool(state.get("scripted", false)):
		if int(state.wave) < 1 or int(state.wave) > (state.get("waves", []) as Array).size():
			return _reject_restore()
	elif mode == "practice":
		if int(state.wave) < 1 or int(state.wave) > waves or int(state.waveSpawned) > per_wave:
			return _reject_restore()
	else:
		var max_challenge_wave := 1 + int(ceil(float(config.challengeSeconds) / float(config.challengeWaveSeconds))) + 2
		if int(state.wave) < 1 or int(state.wave) > max_challenge_wave:
			return _reject_restore()
	if not state.get("closing", false) is bool:
		return _reject_restore()
	if mode == "practice" and not bool(state.get("scripted", false)) and int(state.spawned) > total:
		return _reject_restore()
	var fruits_value: Variant = state.get("fruits", [])
	if not _valid_fruits(fruits_value, palette, mode, config):
		return _reject_restore()
	if bool(state.get("scripted", false)):
		return _reject_restore()
	var queue_value: Variant = state.get("spawnQueue", [])
	if state.has("spawnQueue") and not _spawn_queue_is_valid(queue_value, palette, mode):
		return _reject_restore()
	state.config = config
	state.palette = palette
	state.comboWindow = float(config.comboWindow)
	state.remaining = maxf(0.0, float(state.remaining))
	state.elapsed = maxf(0.0, float(state.elapsed))
	state.nextSpawn = maxf(0.0, float(state.nextSpawn))
	state.lastSliceAt = float(last_slice_value)
	state.score = maxi(0, int(state.score))
	state.sliced = maxi(0, int(state.sliced))
	state.missed = maxi(0, int(state.missed))
	state.bombs = maxi(0, int(state.bombs))
	state.combo = clampi(int(state.combo), 0, int(state.maxCombo))
	state.spawned = maxi(0, int(state.spawned))
	if mode == "practice":
		state.wave = clampi(int(state.wave), 1, (state.get("waves", []) as Array).size() if bool(state.get("scripted", false)) else waves)
		state.waveSpawned = maxi(0, int(state.waveSpawned)) if bool(state.get("scripted", false)) else clampi(int(state.waveSpawned), 0, per_wave)
	else:
		if not bool(state.get("scripted", false)):
			state.waveSpawned = maxi(0, int(state.waveSpawned))
	state.launchIndex = maxi(0, int(state.get("launchIndex", 0)))
	state.volleys = maxi(0, int(state.get("volleys", 0)))
	state.closing = bool(state.get("closing", false))
	state.reported = bool(state.get("reported", false))
	state.startedOnce = bool(state.get("startedOnce", false))
	state.events = []
	state.gameId = "fruit_slice"
	var queue_array: Array = queue_value if queue_value is Array else []
	state.spawnQueue = queue_array.duplicate()
	var needs_more := (
		(mode == "practice" and int(state.spawned) < total and str(state.phase) != "result")
		or (mode == "challenge" and float(state.remaining) > 0.0 and str(state.phase) != "result")
	)
	if needs_more and queue_array.is_empty():
		_ensure_spawn_queue(10)
	if bool(state.get("scripted", false)):
		state.strokes = {}
		state.combo = 0
	_sync_rng_state()
	return true


func _reject_restore() -> bool:
	state = {}
	random = SessionRng.new(1)
	return false


func _sync_rng_state() -> void:
	if not state.is_empty():
		state.rngState = str(random.generator.state)


func _tuning_int(difficulty: String, key: String, fallback: int) -> int:
	var value: Variant = GameTuning.value("fruit_slice", difficulty, key, fallback)
	return int(value) if _finite_number(value) else fallback


func _tuning_float(difficulty: String, key: String, fallback: float) -> float:
	var value: Variant = GameTuning.value("fruit_slice", difficulty, key, fallback)
	return float(value) if _finite_number(value) else fallback


func _int_or(value: Variant, fallback: int) -> int:
	return int(value) if _finite_number(value) else fallback


func _float_or(value: Variant, fallback: float) -> float:
	return float(value) if _finite_number(value) else fallback


func _finite_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


func _whole_number(value: Variant) -> bool:
	return _finite_number(value) and is_equal_approx(float(value), roundf(float(value)))
