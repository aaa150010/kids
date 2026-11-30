class_name MoleRules
extends GameSession

const VERSION := 2
const MODE := "arcade"
const EVENT_LIMIT := 96
const KINDS := ["normal", "golden", "time", "bomb", "chain"]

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
		"moleVersion": VERSION,
		"gameId": "mole",
		"modeId": MODE,
		"phase": "playing",
		"score": 0,
		"elapsed": 0.0,
		"wave": 1,
		"waveElapsed": 0.0,
		"waveSeconds": float(config.get("waveSeconds", 20.0)),
		"waveTarget": int(config.get("waveTarget", 8)),
		"waveHits": 0,
		"nextSpawn": 0.35,
		"active": [],
		"holes": _make_holes(),
		"nextId": 1,
		"hits": 0,
		"misses": 0,
		"bombs": 0,
		"chainHits": 0,
		"timeBonuses": 0,
		"combo": 0,
		"maxCombo": 0,
		"shields": int(config.get("shields", 3)),
		"hammerCooldown": 0.0,
		"reported": false,
		"difficulty": difficulty,
		"config": config,
		"events": [],
	}, true)
	state.erase("content")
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
	if float(state.get("hammerCooldown", 0.0)) > 0.0:
		return {"ok": false, "changed": false, "message": "小锤子还在回位"}
	if hole < 0 or hole >= hole_count():
		return {"ok": false, "changed": false, "message": "请点一个地鼠洞"}
	if hole_state(hole) == "locked":
		_add_event({"type": "locked", "hole": hole})
		return {"ok": true, "changed": true, "locked": true, "message": "这个洞被木板挡住了"}
	var active: Array = state.get("active", [])
	for index in active.size():
		var raw: Variant = active[index]
		if not raw is Dictionary or int(raw.get("hole", -1)) != hole:
			continue
		var mole: Dictionary = raw
		active.remove_at(index)
		state.active = active
		state.hammerCooldown = float(config.get("hammerCooldown", 0.16))
		if str(mole.get("kind", "")) == "bomb":
			return _hit_bomb(mole)
		return _hit_reward(mole)
	_add_event({"type": "empty", "hole": hole})
	state.hammerCooldown = float(config.get("hammerCooldown", 0.16)) * 0.5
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
	_expire_moles()
	_spawn_due()
	if int(state.get("waveHits", 0)) >= int(state.get("waveTarget", 8)):
		_clear_wave()
	elif float(state.get("waveElapsed", 0.0)) >= float(state.get("waveSeconds", 20.0)):
		_timeout_wave()
	if int(state.get("shields", 0)) <= 0:
		_finish("护盾用完了，地鼠们先回家休息")
	_sync_rng_state()
	return true


func result() -> Dictionary:
	if str(state.get("phase", "")) != "result":
		return {}
	return {
		"score": int(state.get("score", 0)),
		"hits": int(state.get("hits", 0)),
		"misses": int(state.get("misses", 0)),
		"bombs": int(state.get("bombs", 0)),
		"chainHits": int(state.get("chainHits", 0)),
		"timeBonuses": int(state.get("timeBonuses", 0)),
		"wave": int(state.get("wave", 1)),
		"maxCombo": int(state.get("maxCombo", 0)),
		"elapsed": float(state.get("elapsed", 0.0)),
		"reason": str(state.get("reason", "这一局结束")),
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
	if not value is Dictionary or int(value.get("moleVersion", 0)) != VERSION:
		return false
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
		var mole: Dictionary = raw
		var identifier := str(mole.get("id", ""))
		var hole := int(mole.get("hole", -1))
		if identifier.is_empty() or ids.has(identifier) or hole < 0 or hole >= hole_count() or not str(mole.get("kind", "")) in KINDS:
			return _reject_restore()
		ids[identifier] = true
		active.append(mole.duplicate(true))
	var holes: Array = []
	var bonus_count := 0
	var locked_count := 0
	for raw in holes_value:
		if not raw is Dictionary:
			return _reject_restore()
		var entry: Dictionary = raw
		var hole_state_value := str(entry.get("state", "open"))
		if not hole_state_value in ["open", "locked", "bonus"]:
			return _reject_restore()
		if hole_state_value == "bonus":
			bonus_count += 1
		if hole_state_value == "locked":
			locked_count += 1
		holes.append(entry.duplicate(true))
	if bonus_count > 2 or locked_count > 4:
		return _reject_restore()
	state.active = active
	state.holes = holes
	state.config = config
	state.events = []
	state.moleVersion = VERSION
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
	var penalty := int(config.get("bombPenalty", 18))
	state.bombs = int(state.get("bombs", 0)) + 1
	state.score = maxi(0, int(state.get("score", 0)) - penalty)
	state.combo = 0
	_add_event({"type": "bomb", "hole": int(mole.get("hole", -1)), "penalty": penalty})
	return {"ok": true, "changed": true, "bomb": true, "penalty": penalty}


func _hit_reward(mole: Dictionary) -> Dictionary:
	var kind := str(mole.get("kind", "normal"))
	var hole := int(mole.get("hole", -1))
	var points := int(mole.get("value", 10))
	if hole_state(hole) == "bonus":
		points *= 2
	state.combo = int(state.get("combo", 0)) + 1
	state.maxCombo = maxi(int(state.get("maxCombo", 0)), int(state.combo))
	var multiplier := 1.0 + minf(2.0, float(int(state.combo) - 1) * 0.16)
	var gained := int(round(float(points) * multiplier))
	state.score = int(state.get("score", 0)) + gained
	state.hits = int(state.get("hits", 0)) + 1
	state.waveHits = int(state.get("waveHits", 0)) + 1
	if kind == "time":
		state.timeBonuses = int(state.get("timeBonuses", 0)) + 1
		state.waveElapsed = maxf(0.0, float(state.get("waveElapsed", 0.0)) - float(config.get("timeBonusSeconds", 2.5)))
	if kind == "chain":
		state.chainHits = int(state.get("chainHits", 0)) + 1
		var chained := _pop_chain_group(str(mole.get("chainGroup", "")))
		gained += chained * int(config.get("chainBonus", 15))
		state.score = int(state.get("score", 0)) + chained * int(config.get("chainBonus", 15))
		state.waveHits = int(state.get("waveHits", 0)) + chained
	_add_event({
		"type": "hit",
		"hole": hole,
		"kind": kind,
		"value": gained,
		"combo": int(state.combo),
		"bonusHole": hole_state(hole) == "bonus",
	})
	return {"ok": true, "changed": true, "points": gained, "combo": int(state.combo), "kind": kind}


func _pop_chain_group(group: String) -> int:
	if group.is_empty():
		return 0
	var kept: Array = []
	var removed := 0
	for raw in state.get("active", []):
		if not raw is Dictionary:
			continue
		var mole: Dictionary = raw
		if str(mole.get("kind", "")) == "chain" and str(mole.get("chainGroup", "")) == group:
			removed += 1
			_add_event({"type": "chain", "hole": int(mole.get("hole", -1))})
			continue
		kept.append(mole)
	state.active = kept
	return removed


func _spawn_due() -> void:
	var active: Array = state.get("active", [])
	var limit := int(config.get("maxActive", 4))
	if active.size() >= limit or float(state.get("elapsed", 0.0)) < float(state.get("nextSpawn", 0.0)):
		return
	var free: Array = []
	for hole in hole_count():
		if hole_state(hole) != "locked" and active_for_hole(hole).is_empty():
			free.append(hole)
	if free.is_empty():
		return
	var hole := int(free[random.generator.randi_range(0, free.size() - 1)])
	var kind := _choose_kind()
	var chain_group := ""
	if kind == "chain":
		chain_group = "chain-%s-%s" % [int(state.get("wave", 1)), int(state.get("nextId", 1))]
	active.append({
		"id": "mole-%s" % int(state.get("nextId", 1)),
		"hole": hole,
		"kind": kind,
		"value": _value_for_kind(kind),
		"chainGroup": chain_group,
		"bornAt": float(state.get("elapsed", 0.0)),
		"expiresAt": float(state.get("elapsed", 0.0)) + _life_for_kind(kind),
	})
	state.nextId = int(state.get("nextId", 1)) + 1
	state.active = active
	var interval := float(config.get("spawnDelay", 0.58))
	interval = maxf(0.22, interval - float(maxi(0, int(state.get("wave", 1)) - 1)) * 0.025)
	state.nextSpawn = float(state.get("elapsed", 0.0)) + interval
	_add_event({"type": "spawn", "hole": hole, "kind": kind})


func _choose_kind() -> String:
	var roll := random.generator.randf()
	var bomb_chance := float(config.get("bombChance", 0.10))
	var golden_chance := float(config.get("goldenChance", 0.12))
	var time_chance := float(config.get("timeChance", 0.08))
	var chain_chance := float(config.get("chainChance", 0.12))
	if roll < bomb_chance:
		return "bomb"
	if roll < bomb_chance + golden_chance:
		return "golden"
	if roll < bomb_chance + golden_chance + time_chance:
		return "time"
	if roll < bomb_chance + golden_chance + time_chance + chain_chance:
		return "chain"
	return "normal"


func _value_for_kind(kind: String) -> int:
	match kind:
		"golden":
			return int(config.get("goldenValue", 40))
		"time":
			return int(config.get("timeValue", 20))
		"chain":
			return int(config.get("chainValue", 25))
		_:
			return int(config.get("normalValue", 10))


func _life_for_kind(kind: String) -> float:
	var base := float(config.get("lifeSeconds", 1.15))
	match kind:
		"golden":
			return base * 0.78
		"time":
			return base * 0.88
		"chain":
			return base * 0.94
		"bomb":
			return base * 1.08
	return base


func _expire_moles() -> void:
	var kept: Array = []
	var now := float(state.get("elapsed", 0.0))
	for raw in state.get("active", []):
		if not raw is Dictionary:
			continue
		var mole: Dictionary = raw
		if now < float(mole.get("expiresAt", 0.0)):
			kept.append(mole)
			continue
		if str(mole.get("kind", "")) != "bomb":
			_lose_shield(int(mole.get("hole", -1)))
		else:
			_add_event({"type": "defused", "hole": int(mole.get("hole", -1))})
	state.active = kept


func _lose_shield(hole: int) -> void:
	state.misses = int(state.get("misses", 0)) + 1
	state.combo = 0
	state.shields = maxi(0, int(state.get("shields", 3)) - 1)
	_add_event({"type": "miss", "hole": hole, "shields": int(state.shields)})


func _clear_wave() -> void:
	var bonus := int(config.get("waveClearBonus", 80)) + int(state.get("wave", 1)) * 20
	state.score = int(state.get("score", 0)) + bonus
	state.wave = int(state.get("wave", 1)) + 1
	state.waveElapsed = 0.0
	state.waveHits = 0
	state.waveTarget = int(state.get("waveTarget", 8)) + int(config.get("targetGrowth", 2))
	state.waveSeconds = maxf(10.0, float(state.get("waveSeconds", 20.0)) - float(config.get("waveTimeGrowth", 1.0)))
	state.active = []
	state.holes = _make_holes()
	state.nextSpawn = float(state.get("elapsed", 0.0)) + 0.45
	if int(state.get("wave", 1)) % 2 == 0 and int(state.get("shields", 0)) < int(config.get("shields", 3)):
		state.shields = int(state.shields) + 1
	_add_event({"type": "wave_clear", "wave": int(state.wave), "bonus": bonus, "shields": int(state.shields)})


func _timeout_wave() -> void:
	state.wave = int(state.get("wave", 1)) + 1
	state.waveElapsed = 0.0
	state.waveHits = 0
	state.waveTarget = int(state.get("waveTarget", 8))
	state.waveSeconds = maxf(10.0, float(state.get("waveSeconds", 20.0)))
	state.active = []
	state.holes = _make_holes()
	state.nextSpawn = float(state.get("elapsed", 0.0)) + 0.35
	_lose_shield(-1)
	_add_event({"type": "wave_timeout", "wave": int(state.wave)})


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


func _sync_rng_state() -> void:
	state.rngState = str(random.generator.state)


func _build_config(content: Dictionary, difficulty: String) -> Dictionary:
	var source: Dictionary = content.get("config", {}) if content.get("config") is Dictionary else content
	var difficulty_table: Variant = source.get("difficulty", {})
	var level: Dictionary = difficulty_table.get(difficulty, {}) if difficulty_table is Dictionary else {}
	var number := func(key: String, fallback: float) -> float:
		return float(level.get(key, source.get(key, fallback)))
	return {
		"columns": 4,
		"rows": 4,
		"waveSeconds": clampf(number.call("waveSeconds", 20.0), 10.0, 40.0),
		"waveTarget": clampi(int(number.call("waveTarget", 8.0)), 4, 30),
		"targetGrowth": clampi(int(number.call("targetGrowth", 2.0)), 0, 8),
		"waveTimeGrowth": clampf(number.call("waveTimeGrowth", 1.0), 0.0, 5.0),
		"spawnDelay": clampf(number.call("spawnDelay", 0.58), 0.20, 2.0),
		"lifeSeconds": clampf(number.call("lifeSeconds", 1.15), 0.40, 3.0),
		"maxActive": clampi(int(number.call("maxActive", 4.0)), 1, 8),
		"hammerCooldown": clampf(number.call("hammerCooldown", 0.16), 0.05, 0.40),
		"shields": clampi(int(number.call("shields", 3.0)), 1, 5),
		"bombChance": clampf(number.call("bombChance", 0.10), 0.0, 0.30),
		"goldenChance": clampf(number.call("goldenChance", 0.12), 0.0, 0.30),
		"timeChance": clampf(number.call("timeChance", 0.08), 0.0, 0.25),
		"chainChance": clampf(number.call("chainChance", 0.12), 0.0, 0.30),
		"lockedHoles": clampi(int(number.call("lockedHoles", 2.0)), 0, 4),
		"bonusHoles": clampi(int(number.call("bonusHoles", 1.0)), 0, 2),
		"bombPenalty": clampi(int(number.call("bombPenalty", 18.0)), 0, 80),
		"normalValue": clampi(int(number.call("normalValue", 10.0)), 1, 100),
		"goldenValue": clampi(int(number.call("goldenValue", 40.0)), 1, 200),
		"timeValue": clampi(int(number.call("timeValue", 20.0)), 1, 100),
		"chainValue": clampi(int(number.call("chainValue", 25.0)), 1, 100),
		"chainBonus": clampi(int(number.call("chainBonus", 15.0)), 1, 100),
		"timeBonusSeconds": clampf(number.call("timeBonusSeconds", 2.5), 0.5, 8.0),
		"waveClearBonus": clampi(int(number.call("waveClearBonus", 80.0)), 0, 500),
	}


static func _is_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


static func _number(value: Variant, fallback: float) -> float:
	return float(value) if _is_number(value) else fallback
