class_name MoleRules
extends GameSession

const VERSION := 3
const MODE := "arcade"
const EVENT_LIMIT := 96
const KINDS := ["normal", "golden", "time", "bomb", "chain", "helmet", "burrower", "chick"]
const PHASES := ["warning", "emerging", "active", "hit", "retreating"]

var config: Dictionary = {}
var content_data: Dictionary = {}


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var difficulty := str(context.get("difficulty", "normal"))
	if not difficulty in ["easy", "normal", "challenge"]:
		difficulty = "normal"
	var content_value: Variant = context.get("content", {})
	content_data = content_value.duplicate(true) if content_value is Dictionary else {}
	config = _build_config(content_data, difficulty)
	state.merge({
		"moleVersion": VERSION, "gameId": "mole", "modeId": str(context.get("modeId", MODE)), "phase": "playing",
		"score": 0, "elapsed": 0.0, "wave": 1, "waveElapsed": 0.0,
		"waveSeconds": float(config.waveSeconds), "waveTarget": int(config.waveTarget),
		"waveHits": 0, "waveGoal": "hits", "waveTitle": "草地见面礼",
		"waveObjective": "敲到普通地鼠", "stageIndex": 0, "stagesCompleted": 0,
		"nextSpawn": 0.55, "active": [], "holes": _make_holes(), "nextId": 1,
		"hits": 0, "misses": 0, "bombs": 0, "chainHits": 0, "timeBonuses": 0,
		"rescues": 0, "savedChicks": 0, "combo": 0, "maxCombo": 0,
		"shields": int(config.shields), "hammerCooldown": 0.0,
		"reported": false, "difficulty": difficulty, "config": config, "events": [],
	}, true)
	state.erase("content")
	_apply_wave()
	_sync_rng_state()
	return state


func handle_input(action: Dictionary) -> Dictionary:
	if str(action.get("type", "")) == "hit":
		return hit_hole(int(_number(action.get("hole", -1.0), -1.0)))
	return {"ok": false, "changed": false, "message": "这个操作现在不能用"}


func hole_count() -> int:
	return int(config.get("columns", 4)) * int(config.get("rows", 4))


func active_for_hole(hole: int) -> Dictionary:
	for raw in state.get("active", []):
		if raw is Dictionary and int(raw.get("hole", -1)) == hole:
			return raw
	return {}


func hole_state(hole: int) -> String:
	var holes: Array = state.get("holes", [])
	if hole < 0 or hole >= holes.size() or not holes[hole] is Dictionary:
		return "locked"
	return str(holes[hole].get("state", "open"))


func hit_hole(hole: int) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一局已经结束啦"}
	if hole < 0 or hole >= hole_count():
		return {"ok": false, "changed": false, "message": "请点一个地鼠洞"}
	# 只播放本洞的锤子动画，不用全局冷却拦截孩子快速连续点击。
	state.hammerCooldown = float(config.get("hammerCooldown", 0.16))
	if hole_state(hole) == "locked":
		_add_event({"type": "locked", "hole": hole})
		return {"ok": true, "changed": true, "locked": true, "message": "这个洞被木板挡住了"}
	var active: Array = state.get("active", [])
	for raw in active:
		if not raw is Dictionary or int(raw.get("hole", -1)) != hole:
			continue
		var mole: Dictionary = raw
		var kind := str(mole.get("kind", "normal"))
		if str(mole.get("phase", "active")) in ["warning", "emerging", "retreating", "hit"]:
			_add_event({"type": "empty", "hole": hole})
			return {"ok": true, "changed": true, "empty": true, "message": "等它把头探出来再敲"}
		if kind == "bomb":
			return _hit_bomb(mole)
		if kind == "chick":
			return _hit_chick(mole)
		return _hit_reward(mole)
	_add_event({"type": "empty", "hole": hole})
	return {"ok": true, "changed": true, "empty": true, "message": "这个洞现在是空的"}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing":
		return false
	var step := clampf(delta, 0.0, 0.12)
	if step <= 0.0:
		return false
	state.elapsed = float(state.get("elapsed", 0.0)) + step
	state.waveElapsed = float(state.get("waveElapsed", 0.0)) + step
	state.hammerCooldown = maxf(0.0, float(state.get("hammerCooldown", 0.0)) - step)
	_advance_moles()
	_spawn_due()
	_check_wave()
	if int(state.get("shields", 0)) <= 0:
		_finish("小鸡们需要休息一下，再试一次吧")
	_sync_rng_state()
	return true


func result() -> Dictionary:
	if str(state.get("phase", "")) != "result":
		return {}
	return {
		"score": int(state.get("score", 0)), "hits": int(state.get("hits", 0)),
		"misses": int(state.get("misses", 0)), "bombs": int(state.get("bombs", 0)),
		"chainHits": int(state.get("chainHits", 0)), "timeBonuses": int(state.get("timeBonuses", 0)),
		"rescues": int(state.get("rescues", 0)), "savedChicks": int(state.get("savedChicks", 0)),
		"wave": int(state.get("wave", 1)), "maxCombo": int(state.get("maxCombo", 0)),
		"stagesCompleted": int(state.get("stagesCompleted", 0)), "shields": int(state.get("shields", 0)),
		"elapsed": float(state.get("elapsed", 0.0)), "reason": str(state.get("reason", "这一局结束")),
	}


func drain_events() -> Array:
	var value: Array = state.get("events", []).duplicate(true)
	state.events = []
	return value


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value.events = []
	value.moleVersion = VERSION
	value.config = config.duplicate(true)
	return value


func restore(value: Dictionary) -> bool:
	if not value is Dictionary or int(value.get("moleVersion", 0)) not in [2, VERSION]:
		return false
	var saved_version := int(value.get("moleVersion", 0))
	if not super.restore(value):
		return false
	var config_value: Variant = state.get("config", {})
	var active_value: Variant = state.get("active", [])
	var holes_value: Variant = state.get("holes", [])
	if not config_value is Dictionary or not active_value is Array or not holes_value is Array:
		return _reject_restore()
	config = config_value.duplicate(true)
	if int(config.get("columns", 4)) * int(config.get("rows", 4)) != holes_value.size():
		return _reject_restore()
	var active: Array = []
	var ids := {}
	for raw in active_value:
		if not raw is Dictionary:
			return _reject_restore()
		var mole: Dictionary = raw.duplicate(true)
		var identifier := str(mole.get("id", ""))
		var hole := int(mole.get("hole", -1))
		if identifier.is_empty() or ids.has(identifier) or hole < 0 or hole >= hole_count() or not str(mole.get("kind", "")) in KINDS:
			return _reject_restore()
		ids[identifier] = true
		if saved_version == 2:
			mole.phase = "active"
			mole.warningAt = float(mole.get("bornAt", 0.0))
			mole.emergeAt = float(mole.get("bornAt", 0.0))
			mole.activeAt = float(mole.get("bornAt", 0.0))
			mole.retreatAt = float(mole.get("expiresAt", 0.0))
			mole.expiresAt = float(mole.get("expiresAt", 0.0))
		mole.hp = maxi(1, int(mole.get("hp", 1)))
		if not str(mole.get("phase", "active")) in PHASES:
			return _reject_restore()
		active.append(mole)
	var holes: Array = []
	var bonus_count := 0
	var locked_count := 0
	for raw in holes_value:
		if not raw is Dictionary:
			return _reject_restore()
		var entry: Dictionary = raw.duplicate(true)
		var hole_state_value := str(entry.get("state", "open"))
		if not hole_state_value in ["open", "locked", "bonus"]:
			return _reject_restore()
		if hole_state_value == "bonus":
			bonus_count += 1
		if hole_state_value == "locked":
			locked_count += 1
		holes.append(entry)
	if bonus_count > 2 or locked_count > 4:
		return _reject_restore()
	state.active = active
	state.holes = holes
	state.config = config
	state.events = []
	state.moleVersion = VERSION
	if saved_version == 2:
		_apply_wave()
	return true


func _make_holes() -> Array:
	var holes: Array = []
	for index in hole_count():
		holes.append({"index": index, "state": "open"})
	var locked := int(config.get("lockedHoles", 2))
	var bonus := int(config.get("bonusHoles", 1))
	var candidates := range(hole_count())
	for index in range(candidates.size() - 1, 0, -1):
		var swap := random.generator.randi_range(0, index)
		var temporary: int = candidates[index]
		candidates[index] = candidates[swap]
		candidates[swap] = temporary
	for index in locked:
		if index < candidates.size():
			holes[candidates[index]].state = "locked"
	for index in bonus:
		var offset := locked + index
		if offset < candidates.size():
			holes[candidates[offset]].state = "bonus"
	return holes


func _hit_bomb(mole: Dictionary) -> Dictionary:
	_retire(mole, "hit", 0.24)
	var penalty := int(config.get("bombPenalty", 18))
	state.bombs = int(state.get("bombs", 0)) + 1
	state.score = maxi(0, int(state.get("score", 0)) - penalty)
	state.combo = 0
	_lose_shield(int(mole.get("hole", -1)), false)
	_add_event({"type": "bomb", "hole": int(mole.get("hole", -1)), "penalty": penalty})
	return {"ok": true, "changed": true, "bomb": true, "penalty": penalty, "kind": "bomb"}


func _hit_chick(mole: Dictionary) -> Dictionary:
	_retire(mole, "retreating", 0.40)
	state.combo = 0
	_lose_shield(int(mole.get("hole", -1)))
	_add_event({"type": "protected_hit", "hole": int(mole.get("hole", -1))})
	return {"ok": true, "changed": true, "protected": true, "kind": "chick"}


func _hit_reward(mole: Dictionary) -> Dictionary:
	var kind := str(mole.get("kind", "normal"))
	var hole := int(mole.get("hole", -1))
	if kind == "helmet" and int(mole.get("hp", 2)) > 1:
		mole.hp = int(mole.get("hp", 2)) - 1
		mole.phase = "hit"
		mole.expiresAt = float(state.elapsed) + 0.16
		mole.helmetBroken = true
		_add_event({"type": "armor_break", "hole": hole, "kind": kind})
		return {"ok": true, "changed": true, "armor": true, "kind": kind}
	var points := int(mole.get("value", 10))
	if hole_state(hole) == "bonus":
		points *= 2
	state.combo = int(state.get("combo", 0)) + 1
	state.maxCombo = maxi(int(state.get("maxCombo", 0)), int(state.combo))
	var multiplier := 1.0 + minf(2.0, float(int(state.combo) - 1) * 0.12)
	var gained := int(round(float(points) * multiplier))
	state.score = int(state.get("score", 0)) + gained
	state.hits = int(state.get("hits", 0)) + 1
	if kind == "golden":
		state.waveHits = int(state.get("waveHits", 0)) + 2
	elif kind != "helmet" or str(state.get("waveGoal", "hits")) != "golden":
		state.waveHits = int(state.get("waveHits", 0)) + 1
	if kind == "time":
		state.timeBonuses = int(state.get("timeBonuses", 0)) + 1
		state.waveElapsed = maxf(0.0, float(state.get("waveElapsed", 0.0)) - float(config.get("timeBonusSeconds", 2.5)))
	if kind == "chain":
		state.chainHits = int(state.get("chainHits", 0)) + 1
		var chained := _pop_chain_group(str(mole.get("chainGroup", "")))
		gained += chained * int(config.get("chainBonus", 15))
		state.score = int(state.get("score", 0)) + chained * int(config.get("chainBonus", 15))
	_retire(mole, "hit", 0.28)
	_add_event({"type": "hit", "hole": hole, "kind": kind, "value": gained, "combo": int(state.combo), "bonusHole": hole_state(hole) == "bonus"})
	_check_wave()
	return {"ok": true, "changed": true, "points": gained, "combo": int(state.combo), "kind": kind}


func _pop_chain_group(group: String) -> int:
	if group.is_empty():
		return 0
	var removed := 0
	for raw in state.get("active", []):
		if not raw is Dictionary:
			continue
		var mole: Dictionary = raw
		if str(mole.get("kind", "")) == "chain" and str(mole.get("chainGroup", "")) == group and str(mole.get("phase", "")) == "active":
			removed += 1
			_retire(mole, "hit", 0.26)
			_add_event({"type": "chain", "hole": int(mole.get("hole", -1)), "targetHole": int(mole.get("hole", -1))})
	return removed


func _retire(mole: Dictionary, phase: String, duration: float) -> void:
	mole.phase = phase
	mole.retreatAt = float(state.get("elapsed", 0.0))
	mole.expiresAt = float(state.get("elapsed", 0.0)) + duration


func _spawn_due() -> void:
	var active: Array = state.get("active", [])
	var limit := int(config.get("maxActive", 4))
	var occupied := active.filter(func(raw): return str(raw.get("phase", "active")) in ["warning", "emerging", "active"])
	if occupied.size() >= limit or float(state.get("elapsed", 0.0)) < float(state.get("nextSpawn", 0.0)):
		return
	var free: Array = []
	for hole in hole_count():
		if hole_state(hole) != "locked" and active_for_hole(hole).is_empty():
			free.append(hole)
	if free.is_empty():
		return
	var hole := int(free[random.generator.randi_range(0, free.size() - 1)])
	var kind := _choose_kind()
	var chain_group := "chain-%s-%s" % [int(state.get("wave", 1)), int(state.get("nextId", 1))] if kind == "chain" else ""
	var warning := _seconds("warningSeconds", 0.42)
	var emerging := _seconds("emergeSeconds", 0.16)
	var life := _life_for_kind(kind)
	var now := float(state.get("elapsed", 0.0))
	active.append({
		"id": "mole-%s" % int(state.get("nextId", 1)), "hole": hole, "kind": kind,
		"value": _value_for_kind(kind), "chainGroup": chain_group,
		"bornAt": now, "warningAt": now, "emergeAt": now + warning,
		"activeAt": now + warning + emerging, "retreatAt": now + warning + emerging + life,
		"expiresAt": now + warning + emerging + life + _seconds("retreatSeconds", 0.24),
		"phase": "warning", "hp": 2 if kind == "helmet" else 1,
	})
	state.nextId = int(state.get("nextId", 1)) + 1
	state.active = active
	var interval := _seconds("spawnDelay", 0.58)
	interval = maxf(0.24, interval - float(maxi(0, int(state.get("wave", 1)) - 1)) * 0.018)
	state.nextSpawn = now + interval
	_add_event({"type": "warning", "hole": hole, "kind": kind})


func _choose_kind() -> String:
	var roll := random.generator.randf()
	var weights: Variant = _wave_config().get("weights", {})
	if weights is Dictionary and not weights.is_empty():
		var total := 0.0
		for kind in KINDS:
			total += maxf(0.0, _number(weights.get(kind), 0.0))
		var remaining := roll * total
		for kind in KINDS:
			var weight := _number(weights.get(kind), 0.0)
			if weight <= 0.0:
				continue
			remaining -= weight
			if remaining <= 0.0:
				return kind
		return "normal"
	var cursor := 0.0
	for kind in ["bomb", "chick", "helmet", "burrower", "golden", "time", "chain"]:
		cursor += float(config.get(kind + "Chance", 0.0))
		if roll < cursor:
			return kind
	return "normal"


func _value_for_kind(kind: String) -> int:
	match kind:
		"golden": return int(config.get("goldenValue", 40))
		"time": return int(config.get("timeValue", 20))
		"chain": return int(config.get("chainValue", 25))
		"helmet": return int(config.get("helmetValue", 30))
		"burrower": return int(config.get("burrowerValue", 25))
		_: return int(config.get("normalValue", 10))


func _life_for_kind(kind: String) -> float:
	var base := _seconds("lifeSeconds", 1.15)
	match kind:
		"golden": return base * 0.78
		"time": return base * 0.90
		"chain": return base * 1.05
		"bomb": return base * 1.15
		"chick": return base * 1.3
		"helmet": return base * 1.3
		"burrower": return base * 0.88
	return base


func _advance_moles() -> void:
	var kept: Array = []
	var now := float(state.get("elapsed", 0.0))
	for raw in state.get("active", []):
		if not raw is Dictionary:
			continue
		var mole: Dictionary = raw
		var phase := str(mole.get("phase", "active"))
		if phase == "hit" and bool(mole.get("helmetBroken", false)):
			if now >= float(mole.get("expiresAt", now)):
				mole.phase = "active"
				mole.activeAt = now
				mole.retreatAt = now + _life_for_kind("helmet")
				mole.expiresAt = float(mole.retreatAt) + _seconds("retreatSeconds", 0.24)
			kept.append(mole)
			continue
		if now >= float(mole.get("expiresAt", now)):
			if phase == "active":
				if str(mole.get("kind", "")) in ["normal", "golden", "time", "chain", "helmet", "burrower"]:
					_lose_shield(int(mole.get("hole", -1)))
				elif str(mole.get("kind", "")) == "chick":
					state.savedChicks = int(state.get("savedChicks", 0)) + 1
					if str(state.get("waveGoal", "")) == "rescue":
						state.waveHits = int(state.get("waveHits", 0)) + 1
					_add_event({"type": "protected_safe", "hole": int(mole.get("hole", -1))})
				else:
					_add_event({"type": "defused", "hole": int(mole.get("hole", -1))})
			continue
		if phase == "warning" and now >= float(mole.get("emergeAt", now)):
			mole.phase = "emerging"
			_add_event({"type": "emerge", "hole": int(mole.get("hole", -1)), "kind": str(mole.get("kind", "normal"))})
		elif phase == "emerging" and now >= float(mole.get("activeAt", now)):
			mole.phase = "active"
			_add_event({"type": "spawn", "hole": int(mole.get("hole", -1)), "kind": str(mole.get("kind", "normal"))})
		elif phase == "active":
			if str(mole.get("kind", "")) == "burrower" and now >= float(mole.get("activeAt", now)) + _seconds("burrowerHoldSeconds", 0.40):
				_move_burrower(mole)
			elif now >= float(mole.get("retreatAt", now)):
				mole.phase = "retreating"
				mole.expiresAt = now + _seconds("retreatSeconds", 0.24)
		kept.append(mole)
	state.active = kept


func _move_burrower(mole: Dictionary) -> void:
	var free: Array = []
	for hole in hole_count():
		if hole != int(mole.get("hole", -1)) and hole_state(hole) != "locked" and active_for_hole(hole).is_empty():
			free.append(hole)
	if free.is_empty():
		mole.activeAt = float(state.elapsed)
		return
	var old_hole := int(mole.get("hole", -1))
	var hole := int(free[random.generator.randi_range(0, free.size() - 1)])
	mole.hole = hole
	mole.activeAt = float(state.elapsed)
	mole.retreatAt = maxf(float(mole.get("retreatAt", 0.0)), float(state.elapsed) + _life_for_kind("burrower"))
	mole.expiresAt = float(mole.retreatAt) + _seconds("retreatSeconds", 0.24)
	_add_event({"type": "relocate", "hole": hole, "fromHole": old_hole})


func _lose_shield(hole: int, count_miss: bool = true) -> void:
	if count_miss:
		state.misses = int(state.get("misses", 0)) + 1
	state.combo = 0
	state.shields = maxi(0, int(state.get("shields", 3)) - 1)
	_add_event({"type": "miss", "hole": hole, "shields": int(state.shields)})


func _wave_config() -> Dictionary:
	if int(state.get("wave", 1)) > 3:
		return {}
	var stages: Array = content_data.get("stages", [])
	var index := clampi(int(state.get("wave", 1)) - 1, 0, maxi(0, stages.size() - 1))
	return stages[index] if index < stages.size() and stages[index] is Dictionary else {}


func _apply_wave() -> void:
	var stage := _wave_config()
	state.waveGoal = str(stage.get("goal", "hits"))
	state.waveTitle = str(stage.get("title", "草帽无尽夜"))
	state.waveObjective = str(stage.get("objective", "敲中更多地鼠，别碰小鸡和危险物"))
	state.stageIndex = clampi(int(state.get("wave", 1)) - 1, 0, 2)
	state.waveSeconds = float(stage.get("seconds", config.get("waveSeconds", 20.0)))
	state.waveTarget = int(stage.get("target", config.get("waveTarget", 8)))
	state.waveHits = 0
	state.waveElapsed = 0.0
	_add_event({"type": "wave_start", "wave": int(state.get("wave", 1)), "title": str(state.waveTitle), "objective": str(state.waveObjective)})


func _check_wave() -> void:
	if str(state.get("phase", "")) != "playing":
		return
	if int(state.get("waveHits", 0)) >= int(state.get("waveTarget", 8)):
		_clear_wave()
	elif float(state.get("waveElapsed", 0.0)) >= float(state.get("waveSeconds", 20.0)):
		_timeout_wave()


func _clear_wave() -> void:
	var completed := int(state.get("wave", 1))
	var bonus := int(config.get("waveClearBonus", 80)) + completed * 20
	state.score = int(state.get("score", 0)) + bonus
	if completed <= 3:
		state.stagesCompleted = maxi(int(state.get("stagesCompleted", 0)), completed)
	state.wave = completed + 1
	state.active = []
	state.holes = _make_holes()
	state.nextSpawn = float(state.get("elapsed", 0.0)) + 1.05
	if int(state.shields) < int(config.shields):
		state.shields = int(state.shields) + 1
	_add_event({"type": "wave_clear", "wave": completed, "nextWave": int(state.wave), "bonus": bonus, "shields": int(state.shields)})
	if str(state.get("modeId", MODE)) == "adventure" and completed >= 3:
		_finish("三个草帽任务都完成啦")
		return
	_apply_wave()


func _timeout_wave() -> void:
	_lose_shield(-1)
	state.waveElapsed = 0.0
	state.active = []
	state.holes = _make_holes()
	state.nextSpawn = float(state.get("elapsed", 0.0)) + 0.8
	_add_event({"type": "wave_timeout", "wave": int(state.get("wave", 1))})


func _finish(reason: String) -> void:
	if str(state.get("phase", "")) != "playing":
		return
	state.phase = "result"
	state.reason = reason
	_add_event({"type": "finished", "score": int(state.get("score", 0))})


func _seconds(key: String, fallback: float) -> float:
	var stage := _wave_config()
	return float(stage.get(key, config.get(key, fallback)))


func _reject_restore() -> bool:
	state = {}
	return false


func _add_event(event: Dictionary) -> void:
	var events: Array = state.get("events", [])
	events.append(event)
	if events.size() > EVENT_LIMIT:
		events = events.slice(events.size() - EVENT_LIMIT)
	state.events = events


func _sync_rng_state() -> void:
	state.rngState = str(random.generator.state)


func _build_config(content: Dictionary, difficulty: String) -> Dictionary:
	var source: Dictionary = content.get("config", {}) if content.get("config") is Dictionary else content
	var difficulty_table: Variant = source.get("difficulty", {})
	var level: Dictionary = difficulty_table.get(difficulty, {}) if difficulty_table is Dictionary else {}
	var number := func(key: String, fallback: float) -> float:
		return float(level.get(key, source.get(key, fallback)))
	return {
		"columns": 4, "rows": 4,
		"waveSeconds": clampf(number.call("waveSeconds", 20.0), 10.0, 60.0),
		"waveTarget": clampi(int(number.call("waveTarget", 8.0)), 3, 30),
		"spawnDelay": clampf(number.call("spawnDelay", 0.58), 0.20, 2.0),
		"lifeSeconds": clampf(number.call("lifeSeconds", 1.15), 0.40, 3.0),
		"warningSeconds": clampf(number.call("warningSeconds", 0.42), 0.18, 1.2),
		"emergeSeconds": clampf(number.call("emergeSeconds", 0.16), 0.08, 0.4),
		"retreatSeconds": clampf(number.call("retreatSeconds", 0.24), 0.12, 0.5),
		"burrowerHoldSeconds": clampf(number.call("burrowerHoldSeconds", 0.40), 0.20, 0.8),
		"maxActive": clampi(int(number.call("maxActive", 4.0)), 1, 8),
		"hammerCooldown": clampf(number.call("hammerCooldown", 0.16), 0.0, 0.40),
		"shields": clampi(int(number.call("shields", 3.0)), 1, 5),
		"bombChance": clampf(number.call("bombChance", 0.10), 0.0, 0.40),
		"chickChance": clampf(number.call("chickChance", 0.08), 0.0, 0.40),
		"helmetChance": clampf(number.call("helmetChance", 0.08), 0.0, 0.40),
		"burrowerChance": clampf(number.call("burrowerChance", 0.08), 0.0, 0.40),
		"goldenChance": clampf(number.call("goldenChance", 0.12), 0.0, 0.40),
		"timeChance": clampf(number.call("timeChance", 0.08), 0.0, 0.30),
		"chainChance": clampf(number.call("chainChance", 0.12), 0.0, 0.30),
		"lockedHoles": clampi(int(number.call("lockedHoles", 2.0)), 0, 4),
		"bonusHoles": clampi(int(number.call("bonusHoles", 1.0)), 0, 2),
		"bombPenalty": clampi(int(number.call("bombPenalty", 18.0)), 0, 80),
		"normalValue": clampi(int(number.call("normalValue", 10.0)), 1, 100),
		"goldenValue": clampi(int(number.call("goldenValue", 40.0)), 1, 200),
		"timeValue": clampi(int(number.call("timeValue", 20.0)), 1, 100),
		"chainValue": clampi(int(number.call("chainValue", 25.0)), 1, 100),
		"helmetValue": clampi(int(number.call("helmetValue", 30.0)), 1, 100),
		"burrowerValue": clampi(int(number.call("burrowerValue", 25.0)), 1, 100),
		"chainBonus": clampi(int(number.call("chainBonus", 15.0)), 1, 100),
		"timeBonusSeconds": clampf(number.call("timeBonusSeconds", 2.5), 0.5, 8.0),
		"waveClearBonus": clampi(int(number.call("waveClearBonus", 80.0)), 0, 500),
	}


static func _is_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


static func _number(value: Variant, fallback: float) -> float:
	return float(value) if _is_number(value) else fallback
