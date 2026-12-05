class_name TankRules
extends GameSession

const VERSION := 3
const LOGIC_HZ := 120
const LOGIC_STEP := 1.0 / float(LOGIC_HZ)
const BANDS := ["easy", "normal", "challenge"]
const MODES := ["adventure", "classic"]
const DIRECTIONS := ["up", "down", "left", "right"]
const DIRECTION_VECTORS := {
	"up": Vector2i(0, -1),
	"down": Vector2i(0, 1),
	"left": Vector2i(-1, 0),
	"right": Vector2i(1, 0),
}
const MAX_SHIELD := 3
const PLAYER_SHOT_SPEED := 14.0
const EMITTER_SHOT_SPEED := 8.0
const FIRE_COOLDOWN := 0.18
const MAX_BULLETS := 24
const MAX_ENEMIES := 32
const MAX_EVENTS := 64
const MAX_FRAME_STEPS := 32
const SOLUTION_MAX_SECONDS := 120.0

var _accumulator := 0.0


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var mode := str(context.get("modeId", "adventure"))
	if not mode in MODES:
		mode = "adventure"
	var level := _normalize_level(context.get("level", {}))
	var level_id := maxi(1, _int_value(context.get("levelId", 1), 1))
	if not level.is_empty() and str(level.get("mode", mode)) != mode:
		level = {}
	if not level.is_empty():
		level.levelNumber = level_id
	if level.is_empty():
		state.merge({
			"tankVersion": VERSION,
			"gameId": "tank",
			"modeId": mode,
			"levelId": level_id,
			"levelNumber": level_id,
			"level": {},
			"view": "map",
			"phase": "empty",
			"reason": "这一张坦克地图还没有准备好",
			"reported": false,
			"stars": 0,
			"winner": -1,
			"events": [],
		}, true)
		_accumulator = 0.0
		return state
	var starts: Array = level.get("starts", [])
	var tanks: Array = []
	for index in starts.size():
		var start: Dictionary = starts[index] if starts[index] is Dictionary else {}
		tanks.append({
			"seat": index,
			"x": _int_value(start.get("x", 0), 0),
			"y": _int_value(start.get("y", 0), 0),
			"dir": _safe_direction(str(start.get("dir", "right"))),
			"shield": MAX_SHIELD,
			"respawnX": _int_value(start.get("x", 0), 0),
			"respawnY": _int_value(start.get("y", 0), 0),
			"respawnCheckpoint": "",
			"fireCooldown": 0.0,
			"rapidUntil": 0.0,
			"invuln": 0.0,
			"hits": 0,
		})
	var goals: Array = level.get("goals", [])
	var goals_lit: Array = []
	for _index in goals.size():
		goals_lit.append(false)
	var emitters: Array = level.get("emitters", [])
	var emitter_timers: Array = []
	for emitter_value in emitters:
		var emitter: Dictionary = emitter_value if emitter_value is Dictionary else {}
		var period := maxf(0.2, _float_value(emitter.get("period", 2.0), 2.0))
		var delay := clampf(_float_value(emitter.get("phase", period * 0.5), period * 0.5), 0.0, period)
		emitter_timers.append(delay)
	var waves_value: Variant = level.get("waves", [])
	var waves: Array = waves_value if waves_value is Array else []
	var base_value: Variant = level.get("base", {})
	state.merge({
		"tankVersion": VERSION,
		"gameId": "tank",
		"modeId": mode,
		"levelId": level_id,
		"levelNumber": level_id,
		"levelKey": str(level.get("id", "")),
		"levelTitle": str(level.get("title", "坦克小卫士")),
		"levelBand": str(level.get("band", "easy")),
		"level": level,
		"view": "board",
		"phase": "playing",
		"reason": "",
		"elapsed": 0.0,
		"tanks": tanks,
		"goalsLit": goals_lit,
		"targetsActive": [],
		"gatesOpen": [],
		"pickupsCollected": [],
		"checkpointsReached": [],
		"bullets": [],
		"nextBulletId": 1,
		"emitterTimers": emitter_timers,
		"base": base_value if base_value is Dictionary else {},
		"baseAlive": true,
		"enemies": [],
		"destroyedBricks": [],
		"waves": waves,
		"waveIndex": 0,
		"waveElapsed": 0.0,
		"nextEnemyIndex": 0,
		"enemiesDestroyed": 0,
		"shotsFired": 0,
		"shieldBreaks": 0,
		"hintsUsed": 0,
		"stars": 0,
		"winner": -1,
		"outcome": "",
		"reported": false,
		"events": [],
		"difficulty": str(context.get("difficulty", "normal")),
	}, true)
	_accumulator = 0.0
	return state


func handle_input(action: Dictionary) -> Dictionary:
	match str(action.get("type", "")):
		"move":
			return move_tank(_int_value(action.get("seat", 0), 0), str(action.get("dir", "")))
		"face":
			return face_tank(_int_value(action.get("seat", 0), 0), str(action.get("dir", "")))
		"fire":
			return fire(_int_value(action.get("seat", 0), 0))
		"hint":
			return hint()
	return {"ok": false, "changed": false, "message": "这个操作现在不能用"}


func move_tank(seat: int, direction: String) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一张地图已经完成啦"}
	var tank := _tank(seat)
	if tank.is_empty():
		return {"ok": false, "changed": false, "message": "找不到这辆坦克"}
	if not direction in DIRECTIONS:
		return {"ok": false, "changed": false, "message": "请选择一个方向"}
	tank.dir = direction
	var delta: Vector2i = DIRECTION_VECTORS[direction]
	var target := Vector2i(_int_value(tank.x, 0) + delta.x, _int_value(tank.y, 0) + delta.y)
	var blocked := _move_block_reason(seat, target)
	if not blocked.is_empty():
		_set_tank(seat, tank)
		_add_event({"type": "blocked", "seat": seat, "x": target.x, "y": target.y, "reason": blocked})
		return {"ok": true, "changed": false, "moved": false, "message": blocked, "seat": seat}
	tank.x = target.x
	tank.y = target.y
	_set_tank(seat, tank)
	var collected := _collect_at(seat, target)
	_add_event({"type": "move", "seat": seat, "x": target.x, "y": target.y, "dir": direction})
	if _all_goals_lit():
		_finish()
	return {
		"ok": true,
		"changed": true,
		"moved": true,
		"seat": seat,
		"x": target.x,
		"y": target.y,
		"collected": collected,
		"finished": str(state.get("phase", "")) == "finished",
	}


func face_tank(seat: int, direction: String) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一张地图已经完成啦"}
	var tank := _tank(seat)
	if tank.is_empty() or not direction in DIRECTIONS:
		return {"ok": false, "changed": false, "message": "这个方向不能转向"}
	if str(tank.get("dir", "")) == direction:
		return {"ok": true, "changed": false, "message": ""}
	tank.dir = direction
	_set_tank(seat, tank)
	return {"ok": true, "changed": true, "message": ""}


func fire(seat: int) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一张地图已经完成啦"}
	var tank := _tank(seat)
	if tank.is_empty():
		return {"ok": false, "changed": false, "message": "找不到这辆坦克"}
	if float(tank.get("fireCooldown", 0.0)) > 0.0:
		return {"ok": false, "changed": false, "message": "炮口还在装泡泡，稍等一下"}
	var direction := _safe_direction(str(tank.get("dir", "right")))
	var delta: Vector2i = DIRECTION_VECTORS[direction]
	var bullets_value: Array = state.get("bullets", [])
	if bullets_value.size() >= MAX_BULLETS:
		return {"ok": false, "changed": false, "message": "泡泡弹太多啦，等它们散开再打"}
	var origin := Vector2(
		float(_int_value(tank.x, 0)) + 0.5 + float(delta.x) * 0.62,
		float(_int_value(tank.y, 0)) + 0.5 + float(delta.y) * 0.62
	)
	var bullet_id := int(state.get("nextBulletId", 1))
	state.nextBulletId = bullet_id + 1
	bullets_value.append({
		"id": bullet_id,
		"x": origin.x,
		"y": origin.y,
		"dir": direction,
		"speed": PLAYER_SHOT_SPEED,
		"kind": "player",
		"owner": seat,
	})
	state.bullets = bullets_value
	state.shotsFired = int(state.get("shotsFired", 0)) + 1
	tank.fireCooldown = FIRE_COOLDOWN
	if float(tank.get("rapidUntil", 0.0)) > float(state.get("elapsed", 0.0)):
		tank.fireCooldown = 0.08
	_set_tank(seat, tank)
	_add_event({
		"type": "fire",
		"seat": seat,
		"x": origin.x - 0.5,
		"y": origin.y - 0.5,
		"dir": direction,
	})
	return {"ok": true, "changed": true, "seat": seat, "shots": int(state.get("shotsFired", 0))}


func hint() -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "message": "这一张地图已经完成啦"}
	state.hintsUsed = int(state.get("hintsUsed", 0)) + 1
	return {
		"ok": true,
		"hint": str(_level().get("hint", "先看清靶子和门，再安排坦克的路线。")),
		"hints": int(state.get("hintsUsed", 0)),
	}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing":
		return false
	var frame := clampf(delta, 0.0, 0.25)
	if frame <= 0.0:
		return false
	_accumulator += frame
	var changed := false
	var steps := 0
	while _accumulator >= LOGIC_STEP and steps < MAX_FRAME_STEPS:
		if str(state.get("phase", "")) != "playing":
			_accumulator = 0.0
			break
		_step(LOGIC_STEP)
		_accumulator -= LOGIC_STEP
		steps += 1
		changed = true
	if steps >= MAX_FRAME_STEPS:
		_accumulator = minf(_accumulator, LOGIC_STEP)
	return changed


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value.events = []
	value.tankVersion = VERSION
	if str(state.get("phase", "")) == "finished":
		state.stars = stars()
		value.stars = int(state.stars)
	return value


func restore(value: Dictionary) -> bool:
	if _strict_int(value.get("tankVersion", null)) not in [2, VERSION]:
		return false
	if not super.restore(value):
		return false
	var level := _normalize_level(state.get("level", {}))
	if level.is_empty():
		return _reject_restore()
	var level_validation := validate_level(level)
	if not bool(level_validation.get("ok", false)):
		return _reject_restore()
	var level_id := _strict_int(state.get("levelId", null))
	var level_number := _strict_int(state.get("levelNumber", null))
	var normalized_level_number := _strict_int(level.get("levelNumber", null))
	if level_id < 1 or level_number != level_id or normalized_level_number != level_id:
		return _reject_restore()
	if str(state.get("levelKey", "")) != str(level.get("id", "")):
		return _reject_restore()
	state.level = level
	var mode := str(state.get("modeId", "adventure"))
	if not mode in MODES:
		return _reject_restore()
	if str(level.get("mode", "adventure")) != mode:
		return _reject_restore()
	var phase := str(state.get("phase", ""))
	if phase not in ["playing", "finished"]:
		return _reject_restore()
	var starts: Array = level.get("starts", [])
	var tanks_value: Variant = state.get("tanks", null)
	if not tanks_value is Array or tanks_value.size() != starts.size():
		return _reject_restore()
	if (mode == "adventure" and tanks_value.size() != 1) or (mode == "classic" and tanks_value.size() != 2):
		return _reject_restore()
	var occupied := {}
	var normalized_tanks: Array = []
	for index in tanks_value.size():
		var raw: Variant = tanks_value[index]
		if not raw is Dictionary:
			return _reject_restore()
		var tank: Dictionary = raw
		var x := _strict_int(tank.get("x", null))
		var y := _strict_int(tank.get("y", null))
		var respawn_x := _strict_int(tank.get("respawnX", null))
		var respawn_y := _strict_int(tank.get("respawnY", null))
		if not _inside(Vector2i(x, y), int(level.width), int(level.height)):
			return _reject_restore()
		if not _inside(Vector2i(respawn_x, respawn_y), int(level.width), int(level.height)):
			return _reject_restore()
		if _is_wall(Vector2i(x, y)) or _is_wall(Vector2i(respawn_x, respawn_y)):
			return _reject_restore()
		if _target_at(Vector2i(x, y)) >= 0 or _target_at(Vector2i(respawn_x, respawn_y)) >= 0:
			return _reject_restore()
		var key := "%s:%s" % [x, y]
		if occupied.has(key):
			return _reject_restore()
		occupied[key] = true
		var direction := str(tank.get("dir", "right"))
		if not direction in DIRECTIONS:
			return _reject_restore()
		var shield := _strict_int(tank.get("shield", null))
		if shield < 1 or shield > MAX_SHIELD:
			return _reject_restore()
		var fire_cooldown := _finite_float(tank.get("fireCooldown", 0.0))
		var invuln := _finite_float(tank.get("invuln", 0.0))
		if fire_cooldown < 0.0 or fire_cooldown > 1.0 or invuln < 0.0 or invuln > 2.0:
			return _reject_restore()
		normalized_tanks.append({
			"seat": index,
			"x": x,
			"y": y,
			"dir": direction,
			"shield": shield,
			"respawnX": respawn_x,
			"respawnY": respawn_y,
			"respawnCheckpoint": str(tank.get("respawnCheckpoint", "")),
			"fireCooldown": fire_cooldown,
			"rapidUntil": maxf(0.0, _finite_float(tank.get("rapidUntil", 0.0))),
			"invuln": invuln,
			"hits": maxi(0, _strict_int(tank.get("hits", 0))),
		})
	state.tanks = normalized_tanks
	var goal_count := (level.get("goals", []) as Array).size()
	var goals_value: Variant = state.get("goalsLit", null)
	if not goals_value is Array or goals_value.size() != goal_count:
		return _reject_restore()
	var goals_lit: Array = []
	for raw in goals_value:
		if not raw is bool:
			return _reject_restore()
		goals_lit.append(raw)
	state.goalsLit = goals_lit
	var target_ids := {}
	for target in level.get("targets", []):
		if target is Dictionary:
			target_ids[str(target.get("id", ""))] = true
	var active_value: Variant = state.get("targetsActive", null)
	if not active_value is Array:
		return _reject_restore()
	var active: Array = []
	for raw in active_value:
		var identifier := str(raw)
		if not target_ids.has(identifier) or identifier in active:
			return _reject_restore()
		active.append(identifier)
	state.targetsActive = active
	state.gatesOpen = []
	state.events = []
	_recalculate_gates()
	var pickup_ids := {}
	for pickup in level.get("pickups", []):
		if pickup is Dictionary:
			pickup_ids[str(pickup.get("id", ""))] = true
	var pickups_value: Variant = state.get("pickupsCollected", null)
	if not pickups_value is Array:
		return _reject_restore()
	var pickups: Array = []
	for raw in pickups_value:
		var identifier := str(raw)
		if not pickup_ids.has(identifier) or identifier in pickups:
			return _reject_restore()
		pickups.append(identifier)
	state.pickupsCollected = pickups
	var checkpoint_ids := {}
	for checkpoint in level.get("checkpoints", []):
		if checkpoint is Dictionary:
			checkpoint_ids[str(checkpoint.get("id", ""))] = true
	var reached_value: Variant = state.get("checkpointsReached", [])
	if not reached_value is Array:
		return _reject_restore()
	var reached: Array = []
	for raw in reached_value:
		var identifier := str(raw)
		if not checkpoint_ids.has(identifier) or identifier in reached:
			return _reject_restore()
		reached.append(identifier)
	state.checkpointsReached = reached
	var emitters: Array = level.get("emitters", [])
	var timers_value: Variant = state.get("emitterTimers", null)
	if not timers_value is Array or timers_value.size() != emitters.size():
		return _reject_restore()
	var timers: Array = []
	for index in timers_value.size():
		var timer := _finite_float(timers_value[index])
		var emitter: Dictionary = emitters[index] if index < emitters.size() and emitters[index] is Dictionary else {}
		var period := maxf(0.2, _float_value(emitter.get("period", 2.0), 2.0))
		if timer < 0.0 or timer > period + LOGIC_STEP:
			return _reject_restore()
		timers.append(timer)
	state.emitterTimers = timers
	var bullets_value: Variant = state.get("bullets", null)
	if not bullets_value is Array or bullets_value.size() > MAX_BULLETS:
		return _reject_restore()
	var bullets: Array = []
	var bullet_ids := {}
	for raw in bullets_value:
		if not raw is Dictionary:
			return _reject_restore()
		var bullet: Dictionary = raw
		var bullet_id := _strict_int(bullet.get("id", null))
		var bx := _finite_float(bullet.get("x", null))
		var by := _finite_float(bullet.get("y", null))
		var direction := str(bullet.get("dir", ""))
		var kind := str(bullet.get("kind", ""))
		var speed := _finite_float(bullet.get("speed", 0.0))
		var owner := _strict_int(bullet.get("owner", -1))
		if bullet_id <= 0 or bullet_ids.has(bullet_id):
			return _reject_restore()
		if not direction in DIRECTIONS or not kind in ["player", "emitter", "enemy"]:
			return _reject_restore()
		if speed <= 0.0 or speed > 40.0:
			return _reject_restore()
		if bx < -1.0 or by < -1.0 or bx > float(level.width) + 1.0 or by > float(level.height) + 1.0:
			return _reject_restore()
		if kind == "player" and (owner < 0 or owner >= normalized_tanks.size()):
			return _reject_restore()
		bullet_ids[bullet_id] = true
		bullets.append({
			"id": bullet_id,
			"x": bx,
			"y": by,
			"dir": direction,
			"speed": speed,
			"kind": kind,
			"owner": owner,
		})
	state.bullets = bullets
	state.nextBulletId = maxi(int(state.get("nextBulletId", 1)), int(bullet_ids.size()) + 1)
	var base_value: Variant = state.get("base", {})
	var base_cell_value := Vector2i(-1, -1)
	if base_value is Dictionary and not base_value.is_empty():
		base_cell_value = _cell(base_value)
	if base_cell_value != Vector2i(-1, -1) and (
		not _inside(base_cell_value, int(level.width), int(level.height))
		or _layout_wall(level.get("layout", []), base_cell_value, int(level.width))
	):
		return _reject_restore()
	state.base = base_value if base_value is Dictionary else {}
	state.baseAlive = bool(state.get("baseAlive", true)) if base_cell_value != Vector2i(-1, -1) else true
	var destroyed_value: Variant = state.get("destroyedBricks", [])
	if not destroyed_value is Array:
		return _reject_restore()
	var destroyed: Array = []
	for raw in destroyed_value:
		var key := str(raw)
		var parts := key.split(":")
		if parts.size() != 2:
			return _reject_restore()
		var brick_cell := Vector2i(int(parts[0]), int(parts[1]))
		if not _inside(brick_cell, int(level.width), int(level.height)) or tile_at(brick_cell) != "B" or key in destroyed:
			return _reject_restore()
		destroyed.append(key)
	state.destroyedBricks = destroyed
	var waves: Array = level.get("waves", []) if level.get("waves") is Array else []
	state.waves = waves
	var enemies_value: Variant = state.get("enemies", [])
	if not enemies_value is Array or (enemies_value as Array).size() > MAX_ENEMIES:
		return _reject_restore()
	var enemies: Array = []
	var enemy_ids := {}
	for raw in enemies_value:
		if not raw is Dictionary:
			return _reject_restore()
		var enemy: Dictionary = raw
		var identifier := str(enemy.get("id", "")).strip_edges()
		if identifier.is_empty() or enemy_ids.has(identifier):
			return _reject_restore()
		var ex := _strict_int(enemy.get("x", null))
		var ey := _strict_int(enemy.get("y", null))
		if not _inside(Vector2i(ex, ey), int(level.width), int(level.height)) or _tank_cell_blocked(Vector2i(ex, ey), -1):
			return _reject_restore()
		var path_value: Variant = enemy.get("path", [])
		if not path_value is Array or (path_value as Array).is_empty():
			return _reject_restore()
		var path: Array = []
		for direction_value in path_value:
			if not str(direction_value) in DIRECTIONS:
				return _reject_restore()
			path.append(str(direction_value))
		var route_value: Variant = enemy.get("route", [])
		if not route_value is Array:
			return _reject_restore()
		var route: Array = []
		for direction_value in route_value:
			if not str(direction_value) in DIRECTIONS:
				return _reject_restore()
			route.append(str(direction_value))
		var direction := str(enemy.get("dir", ""))
		if not direction in DIRECTIONS:
			return _reject_restore()
		enemy_ids[identifier] = true
		enemies.append({
			"id": identifier,
			"wave": maxi(0, _strict_int(enemy.get("wave", 0))),
			"x": ex,
			"y": ey,
			"dir": direction,
			"path": path,
			"pathIndex": posmod(_strict_int(enemy.get("pathIndex", 0)), path.size()),
			"moveEvery": clampf(_finite_float(enemy.get("moveEvery", 0.48)), 0.22, 2.0),
			"moveTimer": clampf(_finite_float(enemy.get("moveTimer", 0.2)), 0.0, 2.0),
			"fireEvery": clampf(_finite_float(enemy.get("fireEvery", 1.8)), 0.55, 8.0),
			"fireTimer": clampf(_finite_float(enemy.get("fireTimer", 1.0)), 0.0, 8.0),
			"hp": clampi(_strict_int(enemy.get("hp", 1)), 1, 3),
			"kind": str(enemy.get("kind", "scout")) if str(enemy.get("kind", "scout")) in ["scout", "guard", "runner", "armored"] else "scout",
			"thinkTimer": maxf(0.0, _finite_float(enemy.get("thinkTimer", 0.0))),
			"route": route,
			"aiming": bool(enemy.get("aiming", false)),
			"aimRemaining": maxf(0.0, _finite_float(enemy.get("aimRemaining", 0.0))),
			"targetSeat": maxi(-1, _strict_int(enemy.get("targetSeat", -1))),
		})
	state.enemies = enemies
	state.waveIndex = maxi(0, _strict_int(state.get("waveIndex", 0)))
	state.waveElapsed = maxf(0.0, _finite_float(state.get("waveElapsed", 0.0)))
	state.nextEnemyIndex = maxi(0, _strict_int(state.get("nextEnemyIndex", 0)))
	state.enemiesDestroyed = maxi(0, _strict_int(state.get("enemiesDestroyed", 0)))
	state.elapsed = maxf(0.0, _finite_float(state.get("elapsed", 0.0)))
	state.shotsFired = maxi(0, _strict_int(state.get("shotsFired", 0)))
	state.shieldBreaks = maxi(0, _strict_int(state.get("shieldBreaks", 0)))
	state.hintsUsed = maxi(0, _strict_int(state.get("hintsUsed", 0)))
	state.view = str(state.get("view", "board")) if str(state.get("view", "board")) in ["map", "board"] else "board"
	state.reported = bool(state.get("reported", false))
	state.levelId = maxi(1, _strict_int(state.get("levelId", 1)))
	state.levelKey = str(level.get("id", ""))
	state.levelTitle = str(level.get("title", "坦克小卫士"))
	state.levelBand = str(level.get("band", "easy"))
	state.winner = -1
	var defense_level := not (state.get("waves", []) as Array).is_empty()
	if phase == "finished":
		if not bool(state.get("baseAlive", true)):
			state.phase = "finished"
			state.reason = str(state.get("reason", "基地被击中了，再试一次吧"))
			state.outcome = "loss"
			state.stars = 0
		elif defense_level:
			if not _all_waves_cleared():
				return _reject_restore()
			state.phase = "finished"
			state.reason = str(state.get("reason", "基地守住了，所有敌车都退场啦"))
			state.outcome = "played" if mode == "classic" else "win"
			state.stars = stars()
		else:
			if not _all_goals_lit():
				return _reject_restore()
			state.phase = "finished"
			state.reason = str(state.get("reason", "所有终点都亮啦"))
			state.outcome = "played" if mode == "classic" else "win"
			state.stars = stars()
	elif not bool(state.get("baseAlive", true)):
		_base_destroyed("restore")
	elif defense_level and _all_waves_cleared():
		_finish()
	elif not defense_level and _all_goals_lit():
		_finish()
	else:
		state.phase = "playing"
		state.reason = ""
		state.outcome = ""
		state.stars = 0
	if _tank_overlaps_mover():
		return _reject_restore()
	state.events = []
	state.tankVersion = VERSION
	_accumulator = 0.0
	return true


func result() -> Dictionary:
	if str(state.get("phase", "")) != "finished":
		return {}
	return {
		"winner": -1,
		"phase": "finished",
		"reason": str(state.get("reason", "任务完成")),
		"outcome": str(state.get("outcome", "played" if str(state.get("modeId", "adventure")) == "classic" else "win")),
		"stars": int(state.get("stars", stars())),
		"shots": int(state.get("shotsFired", 0)),
		"parShots": int(_level().get("parShots", 0)),
		"starsCollected": (state.get("pickupsCollected", []) as Array).size(),
		"starTotal": (_level().get("pickups", []) as Array).size(),
		"enemiesDestroyed": int(state.get("enemiesDestroyed", 0)),
		"enemiesTotal": _enemy_total(),
		"baseAlive": bool(state.get("baseAlive", true)),
		"shieldBreaks": int(state.get("shieldBreaks", 0)),
		"elapsed": float(state.get("elapsed", 0.0)),
		"levelId": int(state.get("levelId", 1)),
	}


func stars() -> int:
	if str(state.get("phase", "")) != "finished" or not bool(state.get("baseAlive", true)):
		return 0
	if not (state.get("waves", []) as Array).is_empty():
		var clean := int(state.get("shieldBreaks", 0)) == 0
		var all_enemies := int(state.get("enemiesDestroyed", 0)) >= _enemy_total()
		if clean and all_enemies:
			return 3
		if int(state.get("shieldBreaks", 0)) <= 1:
			return 2
		return 1
	var level := _level()
	var pickups: Array = level.get("pickups", [])
	var collected := (state.get("pickupsCollected", []) as Array).size()
	var par := maxi(0, int(level.get("parShots", 0)))
	var shots := int(state.get("shotsFired", 0))
	var clean := int(state.get("shieldBreaks", 0)) == 0
	if shots <= par and collected == pickups.size() and clean:
		return 3
	var enough_stars := pickups.is_empty() or collected >= ceili(float(pickups.size()) * 0.5)
	if shots <= par + 3 and enough_stars:
		return 2
	return 1


func _enemy_total() -> int:
	var total := 0
	for raw_wave in state.get("waves", []):
		if raw_wave is Dictionary and raw_wave.get("enemies") is Array:
			total += (raw_wave.enemies as Array).size()
	return total


func drain_events() -> Array:
	var events: Array = state.get("events", []).duplicate(true)
	state.events = []
	return events


func level_title() -> String:
	return str(state.get("levelTitle", _level().get("title", "坦克小卫士")))


func width() -> int:
	return int(_level().get("width", 0))


func height() -> int:
	return int(_level().get("height", 0))


func tank_at(seat: int) -> Dictionary:
	return _tank(seat).duplicate(true)


func tank_count() -> int:
	return (state.get("tanks", []) as Array).size()


func enemy_count() -> int:
	return (state.get("enemies", []) as Array).size()


func wave_number() -> int:
	return mini((state.get("waves", []) as Array).size(), int(state.get("waveIndex", 0)) + 1)


func wave_total() -> int:
	return (state.get("waves", []) as Array).size()


func total_enemy_count() -> int:
	return _enemy_total()


func base_alive() -> bool:
	return bool(state.get("baseAlive", true))


func mover_cell(mover: Dictionary) -> Vector2i:
	var path_value: Variant = mover.get("path", [])
	if not path_value is Array or (path_value as Array).is_empty():
		return Vector2i(-1, -1)
	var path: Array = path_value
	var step_seconds := maxf(0.1, _float_value(mover.get("stepSeconds", 1.0), 1.0))
	var phase := maxf(0.0, _float_value(mover.get("phase", 0.0), 0.0))
	var index := int(floor((float(state.get("elapsed", 0.0)) + phase) / step_seconds)) % path.size()
	return _cell(path[index])


func gate_cell_open(x: int, y: int) -> bool:
	var gate := _gate_at(Vector2i(x, y))
	return gate.is_empty() or str(gate.get("id", "")) in (state.get("gatesOpen", []) as Array)


func target_active(identifier: String) -> bool:
	return identifier in (state.get("targetsActive", []) as Array)


func pickup_collected(identifier: String) -> bool:
	return identifier in (state.get("pickupsCollected", []) as Array)


func checkpoint_reached(identifier: String) -> bool:
	return identifier in (state.get("checkpointsReached", []) as Array)


func goal_lit(index: int) -> bool:
	var goals: Array = state.get("goalsLit", [])
	return index >= 0 and index < goals.size() and bool(goals[index])


func emitter_next_ratio(emitter: Dictionary, index: int) -> float:
	var timers: Array = state.get("emitterTimers", [])
	if index < 0 or index >= timers.size():
		return 1.0
	var period := maxf(0.2, _float_value(emitter.get("period", 2.0), 2.0))
	return clampf(float(timers[index]) / period, 0.0, 1.0)


func _step(delta: float) -> void:
	state.elapsed = float(state.get("elapsed", 0.0)) + delta
	var tanks_value: Array = state.get("tanks", [])
	for index in tanks_value.size():
		var tank: Dictionary = tanks_value[index]
		tank.fireCooldown = maxf(0.0, float(tank.get("fireCooldown", 0.0)) - delta)
		tank.invuln = maxf(0.0, float(tank.get("invuln", 0.0)) - delta)
		tanks_value[index] = tank
	state.tanks = tanks_value
	_tick_emitters(delta)
	_tick_defense(delta)
	_tick_bullets(delta)
	_check_mover_contacts()
	if str(state.get("phase", "")) == "playing":
		if _all_waves_cleared() or _all_goals_lit():
			_finish()


func _tick_defense(delta: float) -> void:
	var waves: Array = state.get("waves", [])
	if waves.is_empty() or not bool(state.get("baseAlive", true)):
		return
	var wave_index := int(state.get("waveIndex", 0))
	if wave_index >= waves.size():
		return
	state.waveElapsed = maxf(0.0, float(state.get("waveElapsed", 0.0)) + delta)
	var wave_value: Variant = waves[wave_index]
	if not wave_value is Dictionary:
		state.waveIndex = wave_index + 1
		state.waveElapsed = 0.0
		state.nextEnemyIndex = 0
		return
	var wave: Dictionary = wave_value
	var spawns_value: Variant = wave.get("enemies", [])
	var spawns: Array = spawns_value if spawns_value is Array else []
	var next_index := int(state.get("nextEnemyIndex", 0))
	while next_index < spawns.size():
		var raw: Variant = spawns[next_index]
		if not raw is Dictionary:
			next_index += 1
			continue
		var enemy: Dictionary = raw
		var spawn_delay := maxf(0.0, _float_value(enemy.get("delay", 0.0), 0.0))
		if float(state.waveElapsed) < spawn_delay:
			break
		_spawn_enemy(wave_index, next_index, enemy)
		next_index += 1
	state.nextEnemyIndex = next_index
	_tick_enemies(delta)


func _spawn_enemy(wave_index: int, enemy_index: int, source: Dictionary) -> void:
	if (state.get("enemies", []) as Array).size() >= MAX_ENEMIES:
		return
	var cell := _cell(source)
	if not _inside(cell, width(), height()):
		return
	var path_value: Variant = source.get("path", [])
	var path: Array = []
	if path_value is Array:
		for direction in path_value:
			if str(direction) in DIRECTIONS:
				path.append(str(direction))
	if path.is_empty():
		path = ["down", "down", "left", "down", "right"]
	var enemies_value: Variant = state.get("enemies", [])
	var enemies: Array = enemies_value if enemies_value is Array else []
	var identifier := "w%s-e%s" % [wave_index + 1, enemy_index + 1]
	var kind := str(source.get("kind", "scout"))
	var move_every := maxf(0.22, _float_value(source.get("moveEvery", 0.48), 0.48))
	var fire_every := maxf(0.55, _float_value(source.get("fireEvery", 1.8), 1.8))
	if kind == "runner":
		move_every = maxf(0.16, move_every * 0.72)
		fire_every = maxf(0.65, fire_every * 1.15)
	elif kind == "armored":
		move_every = move_every * 1.18
		fire_every = maxf(0.50, fire_every * 0.88)
	enemies.append({
		"id": identifier,
		"wave": wave_index,
		"x": cell.x,
		"y": cell.y,
		"dir": _safe_direction(str(source.get("dir", path[0]))),
		"path": path,
		"pathIndex": 0,
		"moveEvery": move_every,
		"moveTimer": maxf(0.05, _float_value(source.get("phase", 0.35), 0.35)),
		"fireEvery": fire_every,
		"fireTimer": maxf(0.2, _float_value(source.get("firePhase", 1.0), 1.0)),
		"hp": clampi(_int_value(source.get("hp", 1), 1), 1, 3),
		"kind": kind,
		"thinkTimer": 0.0,
		"route": [],
		"aiming": false,
		"aimRemaining": 0.0,
		"targetSeat": -1,
	})
	state.enemies = enemies
	_add_event({
		"type": "enemy_spawn",
		"x": cell.x,
		"y": cell.y,
		"spawn": "top",
	})


func _tick_enemies(delta: float) -> void:
	if not bool(state.get("baseAlive", true)):
		return
	var enemies_value: Variant = state.get("enemies", [])
	var enemies: Array = enemies_value if enemies_value is Array else []
	if enemies.is_empty():
		var waves: Array = state.get("waves", [])
		var wave_index := int(state.get("waveIndex", 0))
		var wave_done := wave_index < waves.size()
		if wave_done:
			var wave_value: Variant = waves[wave_index]
			var spawns: Array = []
			if wave_value is Dictionary and wave_value.get("enemies") is Array:
				spawns = wave_value.enemies
			wave_done = int(state.get("nextEnemyIndex", 0)) >= spawns.size()
		if wave_done:
			state.waveIndex = wave_index + 1
			state.waveElapsed = 0.0
			state.nextEnemyIndex = 0
		return
	var kept: Array = []
	for raw in enemies:
		if not raw is Dictionary:
			continue
		var enemy: Dictionary = raw
		var move_timer := float(enemy.get("moveTimer", 0.0)) - delta
		if move_timer <= 0.0:
			move_timer += maxf(0.22, float(enemy.get("moveEvery", 0.48)))
			_move_enemy(enemy)
		enemy.moveTimer = move_timer
		if bool(enemy.get("aiming", false)):
			enemy.aimRemaining = float(enemy.get("aimRemaining", 0.0)) - delta
			if float(enemy.aimRemaining) <= 0.0:
				enemy.aiming = false
				_enemy_fire(enemy)
				enemy.fireTimer = maxf(0.55, float(enemy.get("fireEvery", 1.8)))
			kept.append(enemy)
			continue
		var fire_timer := float(enemy.get("fireTimer", 0.0)) - delta
		if fire_timer <= 0.0:
			var direction := _enemy_target_direction(enemy)
			if not direction.is_empty():
				enemy.dir = direction
				enemy.aiming = true
				enemy.aimRemaining = 0.45 if str(enemy.get("kind", "")) != "runner" else 0.30
				_add_event({"type": "enemy_aim", "x": int(enemy.get("x", 0)), "y": int(enemy.get("y", 0)), "dir": direction, "id": str(enemy.get("id", ""))})
			else:
				fire_timer = 0.35
		enemy.fireTimer = fire_timer
		var contacted := _contact_enemy(enemy)
		if not bool(state.get("baseAlive", true)):
			break
		if contacted:
			continue
		kept.append(enemy)
	state.enemies = kept
	if _enemy_overlaps_base():
		_base_destroyed("enemy")


func _move_enemy(enemy: Dictionary) -> void:
	var start := Vector2i(_int_value(enemy.get("x", 0), 0), _int_value(enemy.get("y", 0), 0))
	var destination := base_cell()
	var target_seat := -1
	if str(enemy.get("kind", "scout")) == "guard":
		var candidate := _visible_tank(enemy)
		if candidate.x >= 0:
			destination = Vector2i(candidate.x, candidate.y)
			target_seat = int(candidate.z)
	if target_seat >= 0 and (start.x == destination.x or start.y == destination.y):
		enemy.targetSeat = target_seat
		return
	var route := _find_enemy_route(start, destination)
	if route.is_empty():
		return
	var direction := str(route[0])
	enemy.dir = direction
	enemy.route = route.slice(0, mini(5, route.size()))
	var delta: Vector2i = DIRECTION_VECTORS[direction]
	var target := Vector2i(_int_value(enemy.get("x", 0), 0) + delta.x, _int_value(enemy.get("y", 0), 0) + delta.y)
	if _tank_cell_blocked(target, -1):
		return
	enemy.x = target.x
	enemy.y = target.y
	enemy.targetSeat = target_seat
	_add_event({
		"type": "enemy_move",
		"id": str(enemy.get("id", "")),
		"x": target.x,
		"y": target.y,
		"dir": direction,
	})


func _enemy_fire(enemy: Dictionary) -> void:
	var bullets_value: Variant = state.get("bullets", [])
	var bullets: Array = bullets_value if bullets_value is Array else []
	if bullets.size() >= MAX_BULLETS:
		return
	var direction := _safe_direction(str(enemy.get("dir", "down")))
	var delta: Vector2i = DIRECTION_VECTORS[direction]
	var origin := Vector2(
		float(_int_value(enemy.get("x", 0), 0)) + 0.5 + float(delta.x) * 0.62,
		float(_int_value(enemy.get("y", 0), 0)) + 0.5 + float(delta.y) * 0.62
	)
	var bullet_id := int(state.get("nextBulletId", 1))
	state.nextBulletId = bullet_id + 1
	bullets.append({
		"id": bullet_id,
		"x": origin.x,
		"y": origin.y,
		"dir": direction,
		"speed": 7.0,
		"kind": "enemy",
		"owner": -1,
	})
	state.bullets = bullets
	_add_event({
		"type": "enemy_fire",
		"x": _int_value(enemy.get("x", 0), 0),
		"y": _int_value(enemy.get("y", 0), 0),
		"dir": direction,
	})


func _visible_tank(enemy: Dictionary) -> Vector3i:
	var origin := Vector2i(_int_value(enemy.get("x", 0), 0), _int_value(enemy.get("y", 0), 0))
	for seat in tank_count():
		var tank := _tank(seat)
		var cell := Vector2i(_int_value(tank.get("x", -1), -1), _int_value(tank.get("y", -1), -1))
		if cell.x != origin.x and cell.y != origin.y:
			continue
		if _line_clear(origin, cell):
			return Vector3i(cell.x, cell.y, seat)
	return Vector3i(-1, -1, -1)


func _enemy_target_direction(enemy: Dictionary) -> String:
	var origin := Vector2i(_int_value(enemy.get("x", 0), 0), _int_value(enemy.get("y", 0), 0))
	var target := base_cell()
	if str(enemy.get("kind", "")) == "guard":
		var tank := _visible_tank(enemy)
		if tank.x >= 0:
			target = Vector2i(tank.x, tank.y)
	if target.x == origin.x and target.y != origin.y:
		return "down" if target.y > origin.y else "up"
	if target.y == origin.y and target.x != origin.x:
		return "right" if target.x > origin.x else "left"
	return ""


func _line_clear(start: Vector2i, end: Vector2i) -> bool:
	var delta := (end - start).sign()
	var cell := start + delta
	while cell != end:
		if _is_wall(cell) or tile_at(cell) == "W":
			return false
		cell += delta
	return true


func _find_enemy_route(start: Vector2i, goal: Vector2i) -> Array:
	if goal.x < 0:
		return []
	var frontier: Array[Vector2i] = [start]
	var visited := {_cell_key(start): {"previous": "", "direction": ""}}
	var cursor := 0
	while cursor < frontier.size() and cursor < width() * height():
		var cell := frontier[cursor]
		cursor += 1
		if cell == goal:
			var reverse: Array = []
			var key := _cell_key(cell)
			while key != _cell_key(start):
				var entry: Dictionary = visited[key]
				reverse.push_front(str(entry.direction))
				key = str(entry.previous)
			return reverse
		for direction in DIRECTIONS:
			var next: Vector2i = cell + DIRECTION_VECTORS[direction]
			if next != goal and _tank_cell_blocked(next, -1):
				continue
			if not _inside(next, width(), height()) or visited.has(_cell_key(next)):
				continue
			visited[_cell_key(next)] = {"previous": _cell_key(cell), "direction": direction}
			frontier.append(next)
	return []


func _contact_enemy(enemy: Dictionary) -> bool:
	var cell := Vector2i(_int_value(enemy.get("x", -1), -1), _int_value(enemy.get("y", -1), -1))
	for index in tank_count():
		var tank := _tank(index)
		if Vector2i(_int_value(tank.get("x", -1), -1), _int_value(tank.get("y", -1), -1)) == cell:
			_damage_tank(index, "enemy_contact")
			_remove_enemy(str(enemy.get("id", "")))
			return true
	return false


func _remove_enemy(identifier: String) -> bool:
	var enemies_value: Variant = state.get("enemies", [])
	var enemies: Array = enemies_value if enemies_value is Array else []
	var kept: Array = []
	var removed := false
	for raw in enemies:
		if raw is Dictionary and str(raw.get("id", "")) == identifier:
			removed = true
			continue
		kept.append(raw)
	state.enemies = kept
	if removed:
		state.enemiesDestroyed = int(state.get("enemiesDestroyed", 0)) + 1
	return removed


func _enemy_overlaps_base() -> bool:
	var base := base_cell()
	if base.x < 0:
		return false
	for raw in state.get("enemies", []):
		if raw is Dictionary and Vector2i(_int_value(raw.get("x", -1), -1), _int_value(raw.get("y", -1), -1)) == base:
			return true
	return false


func _all_waves_cleared() -> bool:
	var waves: Array = state.get("waves", [])
	if waves.is_empty():
		return false
	return int(state.get("waveIndex", 0)) >= waves.size() and (state.get("enemies", []) as Array).is_empty()


func _tick_emitters(delta: float) -> void:
	var emitters: Array = _level().get("emitters", [])
	var timers: Array = state.get("emitterTimers", [])
	for index in emitters.size():
		var emitter: Dictionary = emitters[index] if emitters[index] is Dictionary else {}
		var disabled_by := str(emitter.get("disableByTarget", ""))
		if not disabled_by.is_empty() and target_active(disabled_by):
			continue
		if index >= timers.size():
			continue
		var timer := float(timers[index]) - delta
		var period := maxf(0.2, _float_value(emitter.get("period", 2.0), 2.0))
		if timer <= 0.0:
			timer += period
			_spawn_emitter_bullet(emitter)
		timers[index] = timer
	state.emitterTimers = timers


func _spawn_emitter_bullet(emitter: Dictionary) -> void:
	var cell := _cell(emitter)
	var direction := _safe_direction(str(emitter.get("dir", "down")))
	var delta: Vector2i = DIRECTION_VECTORS[direction]
	var bullets: Array = state.get("bullets", [])
	if bullets.size() >= MAX_BULLETS:
		return
	var bullet_id := int(state.get("nextBulletId", 1))
	state.nextBulletId = bullet_id + 1
	var origin := Vector2(
		float(cell.x) + 0.5 + float(delta.x) * 0.62,
		float(cell.y) + 0.5 + float(delta.y) * 0.62
	)
	bullets.append({
		"id": bullet_id,
		"x": origin.x,
		"y": origin.y,
		"dir": direction,
		"speed": maxf(2.0, _float_value(emitter.get("speed", EMITTER_SHOT_SPEED), EMITTER_SHOT_SPEED)),
		"kind": "emitter",
		"owner": -1,
	})
	state.bullets = bullets
	_add_event({
		"type": "emitter_fire",
		"x": float(cell.x),
		"y": float(cell.y),
		"dir": direction,
	})


func _tick_bullets(delta: float) -> void:
	var bullets: Array = state.get("bullets", [])
	var kept: Array = []
	for raw in bullets:
		if not raw is Dictionary:
			continue
		var bullet: Dictionary = raw
		if not bool(bullet.get("cancelled", false)) and _advance_bullet(bullet, delta):
			kept.append(bullet)
	state.bullets = kept


func _advance_bullet(bullet: Dictionary, delta: float) -> bool:
	var direction := str(bullet.get("dir", ""))
	if not direction in DIRECTIONS:
		return false
	var delta_cell: Vector2i = DIRECTION_VECTORS[direction]
	var old := Vector2(_finite_float(bullet.get("x", 0.0)), _finite_float(bullet.get("y", 0.0)))
	var speed := _finite_float(bullet.get("speed", 0.0))
	var target_position := old + Vector2(delta_cell) * speed * delta
	var start_cell := Vector2i(int(floor(old.x)), int(floor(old.y)))
	var end_cell := Vector2i(int(floor(target_position.x)), int(floor(target_position.y)))
	var cells: Array = []
	if delta_cell.x > 0:
		for x in range(start_cell.x, end_cell.x + 1):
			cells.append(Vector2i(x, start_cell.y))
	elif delta_cell.x < 0:
		for x in range(start_cell.x, end_cell.x - 1, -1):
			cells.append(Vector2i(x, start_cell.y))
	elif delta_cell.y > 0:
		for y in range(start_cell.y, end_cell.y + 1):
			cells.append(Vector2i(start_cell.x, y))
	elif delta_cell.y < 0:
		for y in range(start_cell.y, end_cell.y - 1, -1):
			cells.append(Vector2i(start_cell.x, y))
	for cell in cells:
		if _bullet_hit(cell, bullet):
			return false
	bullet.x = target_position.x
	bullet.y = target_position.y
	return true


func _bullet_hit(cell: Vector2i, bullet: Dictionary) -> bool:
	if not _inside(cell, width(), height()):
		_add_event({"type": "foam", "x": float(cell.x), "y": float(cell.y), "cause": "edge"})
		return true
	if cell == base_cell():
		if str(bullet.get("kind", "")) == "enemy":
			_base_destroyed("bullet")
		_add_event({"type": "foam", "x": float(cell.x), "y": float(cell.y), "cause": "base"})
		return true
	var tile := tile_at(cell)
	if tile == "B" and not destroyed_brick(cell):
		if bullet.get("kind", "") in ["player", "enemy", "emitter"]:
			_destroy_brick(cell)
		return true
	if tile in ["#", "S"]:
		_add_event({"type": "foam", "x": float(cell.x), "y": float(cell.y), "cause": "steel"})
		return true
	var gate := _gate_at(cell)
	if not gate.is_empty() and not (str(gate.get("id", "")) in (state.get("gatesOpen", []) as Array)):
		_add_event({"type": "foam", "x": float(cell.x), "y": float(cell.y), "cause": "gate"})
		return true
	if _mover_at(cell) >= 0:
		_add_event({"type": "foam", "x": float(cell.x), "y": float(cell.y), "cause": "mover"})
		return true
	if str(bullet.get("kind", "")) == "player":
		for other_raw in state.get("bullets", []):
			if not other_raw is Dictionary or int(other_raw.get("id", -1)) == int(bullet.get("id", -2)) or str(other_raw.get("kind", "")) != "enemy":
				continue
			if Vector2i(int(floor(float(other_raw.get("x", -1.0)))), int(floor(float(other_raw.get("y", -1.0))))) == cell:
				other_raw.cancelled = true
				_add_event({"type": "intercept", "x": cell.x, "y": cell.y, "seat": int(bullet.get("owner", 0))})
				return true
		for raw in state.get("enemies", []):
			if not raw is Dictionary:
				continue
			var enemy: Dictionary = raw
			var enemy_cell := Vector2i(_int_value(enemy.get("x", -1), -1), _int_value(enemy.get("y", -1), -1))
			if enemy_cell != cell:
				continue
			enemy.aiming = false
			enemy.aimRemaining = 0.0
			enemy.fireTimer = maxf(float(enemy.get("fireTimer", 0.0)), 0.65)
			var hp := int(enemy.get("hp", 1)) - 1
			if hp > 0:
				enemy.hp = hp
				var enemies_value: Variant = state.get("enemies", [])
				var enemies: Array = enemies_value if enemies_value is Array else []
				for index in enemies.size():
					if enemies[index] is Dictionary and str(enemies[index].get("id", "")) == str(enemy.get("id", "")):
						enemies[index] = enemy
						break
				state.enemies = enemies
			else:
				_remove_enemy(str(enemy.get("id", "")))
			_add_event({
				"type": "enemy_hit",
				"x": cell.x,
				"y": cell.y,
				"destroyed": hp <= 0,
			})
			return true
	var target_index := _target_at(cell)
	if target_index >= 0:
		if str(bullet.get("kind", "")) == "player":
			var targets: Array = _level().get("targets", [])
			var target: Dictionary = targets[target_index] if targets[target_index] is Dictionary else {}
			_activate_target(str(target.get("id", "")), target)
		else:
			_add_event({"type": "foam", "x": float(cell.x), "y": float(cell.y), "cause": "target"})
		return true
	if str(bullet.get("kind", "")) in ["emitter", "enemy"]:
		for index in tank_count():
			var tank := _tank(index)
			if _int_value(tank.get("x", -1), -1) == cell.x and _int_value(tank.get("y", -1), -1) == cell.y:
				_damage_tank(index, "emitter")
				_add_event({"type": "foam", "x": float(cell.x), "y": float(cell.y), "cause": "tank"})
				return true
	return false


func _activate_target(identifier: String, target: Dictionary) -> void:
	if identifier.is_empty():
		return
	var active: Array = state.get("targetsActive", [])
	if identifier in active:
		return
	active.append(identifier)
	state.targetsActive = active
	_recalculate_gates()
	_add_event({
		"type": "target",
		"id": identifier,
		"x": _int_value(target.get("x", 0), 0),
		"y": _int_value(target.get("y", 0), 0),
	})


func _recalculate_gates() -> void:
	var active_value: Variant = state.get("targetsActive", [])
	var active: Array = active_value if active_value is Array else []
	var opened: Array = []
	for gate_value in _level().get("gates", []):
		if not gate_value is Dictionary:
			continue
		var gate: Dictionary = gate_value
		var required_value: Variant = gate.get("targets", [])
		if not required_value is Array:
			continue
		var required: Array = required_value
		var ready := not required.is_empty()
		for target_id in required:
			if not str(target_id) in active:
				ready = false
				break
		if ready:
			opened.append(str(gate.get("id", "")))
	var previous_value: Variant = state.get("gatesOpen", [])
	var previous: Array = previous_value if previous_value is Array else []
	state.gatesOpen = opened
	for gate_id in opened:
		if not gate_id in previous:
			var gate := _gate_by_id(gate_id)
			var cells: Array = gate.get("cells", [])
			var first: Dictionary = cells[0] if not cells.is_empty() and cells[0] is Dictionary else {}
			_add_event({
				"type": "gate",
				"id": gate_id,
				"x": _int_value(first.get("x", 0), 0),
				"y": _int_value(first.get("y", 0), 0),
			})


func _collect_at(seat: int, cell: Vector2i) -> Dictionary:
	var result := {"star": false, "checkpoint": false, "goal": false}
	var pickups: Array = _level().get("pickups", [])
	for pickup_value in pickups:
		if not pickup_value is Dictionary:
			continue
		var pickup: Dictionary = pickup_value
		if _cell(pickup) != cell:
			continue
		var identifier := str(pickup.get("id", ""))
		var collected: Array = state.get("pickupsCollected", [])
		if identifier.is_empty() or identifier in collected:
			continue
		collected.append(identifier)
		state.pickupsCollected = collected
		result.star = true
		var kind := str(pickup.get("kind", "star"))
		var tank := _tank(seat)
		if not tank.is_empty():
			if kind == "shield":
				tank.shield = MAX_SHIELD
			elif kind == "rapid":
				tank.fireCooldown = 0.0
				tank.rapidUntil = float(state.get("elapsed", 0.0)) + 10.0
			elif kind == "life":
				tank.shield = MAX_SHIELD
				tank.invuln = maxf(float(tank.get("invuln", 0.0)), 2.0)
			_set_tank(seat, tank)
		_add_event({"type": "star", "id": identifier, "x": cell.x, "y": cell.y})
	var checkpoints: Array = _level().get("checkpoints", [])
	for checkpoint_value in checkpoints:
		if not checkpoint_value is Dictionary:
			continue
		var checkpoint: Dictionary = checkpoint_value
		if _cell(checkpoint) != cell:
			continue
		var identifier := str(checkpoint.get("id", ""))
		var reached: Array = state.get("checkpointsReached", [])
		if not identifier.is_empty() and not identifier in reached:
			reached.append(identifier)
			state.checkpointsReached = reached
			_add_event({"type": "checkpoint", "id": identifier, "x": cell.x, "y": cell.y})
		var tank := _tank(seat)
		if not tank.is_empty():
			tank.respawnX = cell.x
			tank.respawnY = cell.y
			tank.respawnCheckpoint = identifier
			_set_tank(seat, tank)
		result.checkpoint = true
	var goals: Array = _level().get("goals", [])
	var goals_lit: Array = state.get("goalsLit", [])
	for index in goals.size():
		var goal: Dictionary = goals[index] if goals[index] is Dictionary else {}
		if _cell(goal) != cell:
			continue
		if index < goals_lit.size() and not bool(goals_lit[index]):
			goals_lit[index] = true
			state.goalsLit = goals_lit
			_add_event({"type": "goal", "index": index, "x": cell.x, "y": cell.y})
		result.goal = true
	return result


func _check_mover_contacts() -> void:
	for index in tank_count():
		var tank := _tank(index)
		var cell := Vector2i(_int_value(tank.get("x", -1), -1), _int_value(tank.get("y", -1), -1))
		if _mover_at(cell) >= 0:
			_damage_tank(index, "mover")


func _damage_tank(seat: int, cause: String) -> void:
	if str(state.get("phase", "")) != "playing":
		return
	var tank := _tank(seat)
	if tank.is_empty() or float(tank.get("invuln", 0.0)) > 0.0:
		return
	tank.hits = int(tank.get("hits", 0)) + 1
	tank.shield = maxi(0, int(tank.get("shield", MAX_SHIELD)) - 1)
	if int(tank.shield) > 0:
		tank.invuln = 0.7
		_set_tank(seat, tank)
		_add_event({
			"type": "shield_hit",
			"seat": seat,
			"x": _int_value(tank.get("x", 0), 0),
			"y": _int_value(tank.get("y", 0), 0),
			"shield": int(tank.shield),
			"cause": cause,
		})
		return
	var previous := Vector2i(_int_value(tank.get("x", 0), 0), _int_value(tank.get("y", 0), 0))
	var respawn := _safe_respawn_cell(seat, Vector2i(_int_value(tank.get("respawnX", 0), 0), _int_value(tank.get("respawnY", 0), 0)))
	tank.x = respawn.x
	tank.y = respawn.y
	tank.shield = MAX_SHIELD
	tank.invuln = 1.2
	_set_tank(seat, tank)
	state.shieldBreaks = int(state.get("shieldBreaks", 0)) + 1
	_add_event({
		"type": "shield_break",
		"seat": seat,
		"fromX": previous.x,
		"fromY": previous.y,
		"x": respawn.x,
		"y": respawn.y,
		"cause": cause,
	})


func _safe_respawn_cell(seat: int, preferred: Vector2i) -> Vector2i:
	var other := Vector2i(-1, -1)
	for index in tank_count():
		if index == seat:
			continue
		var tank := _tank(index)
		other = Vector2i(_int_value(tank.get("x", -1), -1), _int_value(tank.get("y", -1), -1))
	if preferred != other and _walkable_respawn(preferred):
		return preferred
	for direction in DIRECTIONS:
		var delta: Vector2i = DIRECTION_VECTORS[direction]
		var candidate := preferred + delta
		if candidate != other and _walkable_respawn(candidate):
			return candidate
	return preferred


func _walkable_respawn(cell: Vector2i) -> bool:
	if _tank_cell_blocked(cell, -1):
		return false
	if not _gate_at(cell).is_empty() or _target_at(cell) >= 0 or _mover_at(cell) >= 0:
		return false
	return true


func _finish() -> void:
	if str(state.get("phase", "")) != "playing":
		return
	state.phase = "finished"
	var defense_level := not (state.get("waves", []) as Array).is_empty()
	state.reason = "基地守住了，所有敌车都退场啦" if defense_level else "所有终点都亮啦"
	state.outcome = "played" if str(state.get("modeId", "adventure")) == "classic" else "win"
	state.stars = stars()
	state.winner = -1
	_add_event({"type": "complete"})


func _all_goals_lit() -> bool:
	var goals: Array = state.get("goalsLit", [])
	if goals.is_empty():
		return false
	for value in goals:
		if not bool(value):
			return false
	return true


func _move_block_reason(seat: int, cell: Vector2i) -> String:
	if not _inside(cell, width(), height()):
		return "前面是地图边界，换个方向试试"
	if cell == base_cell():
		return "基地不能压过去，守住它"
	var tile := tile_at(cell)
	if tile in ["#", "S"]:
		return "前面是钢墙，泡泡弹也打不穿"
	if tile == "B" and not destroyed_brick(cell):
		return "前面是砖墙，可以用泡泡弹打开"
	if tile == "W":
		return "前面是小河，坦克不能下水"
	var gate := _gate_at(cell)
	if not gate.is_empty() and not (str(gate.get("id", "")) in (state.get("gatesOpen", []) as Array)):
		return "信号门还关着，先打亮对应的信号靶"
	if _mover_at(cell) >= 0:
		return "移动纸门正挡在这里，等它挪开"
	if _target_at(cell) >= 0:
		return "前面是信号靶座，绕到旁边再瞄准"
	for index in tank_count():
		if index == seat:
			continue
		var tank := _tank(index)
		if _int_value(tank.get("x", -1), -1) == cell.x and _int_value(tank.get("y", -1), -1) == cell.y:
			return "小伙伴正站在这里，换一边走"
	for raw in state.get("enemies", []):
		if raw is Dictionary and _int_value(raw.get("x", -1), -1) == cell.x and _int_value(raw.get("y", -1), -1) == cell.y:
			return "前面有敌车，先开火"
	return ""


func _tank(index: int) -> Dictionary:
	var tanks: Array = state.get("tanks", [])
	if index < 0 or index >= tanks.size() or not tanks[index] is Dictionary:
		return {}
	return tanks[index]


func _set_tank(index: int, tank: Dictionary) -> void:
	var tanks: Array = state.get("tanks", [])
	if index < 0 or index >= tanks.size():
		return
	tanks[index] = tank
	state.tanks = tanks


func _level() -> Dictionary:
	var value: Variant = state.get("level", {})
	return value if value is Dictionary else {}


func _target_at(cell: Vector2i) -> int:
	var targets: Array = _level().get("targets", [])
	for index in targets.size():
		if targets[index] is Dictionary and _cell(targets[index]) == cell:
			return index
	return -1


func _gate_at(cell: Vector2i) -> Dictionary:
	for gate_value in _level().get("gates", []):
		if not gate_value is Dictionary:
			continue
		var gate: Dictionary = gate_value
		var cells_value: Variant = gate.get("cells", [])
		if not cells_value is Array:
			continue
		for raw_cell in cells_value:
			if raw_cell is Dictionary and _cell(raw_cell) == cell:
				return gate
	return {}


func _gate_by_id(identifier: String) -> Dictionary:
	for gate_value in _level().get("gates", []):
		if gate_value is Dictionary and str(gate_value.get("id", "")) == identifier:
			return gate_value
	return {}


func _mover_at(cell: Vector2i) -> int:
	var movers: Array = _level().get("movers", [])
	for index in movers.size():
		if movers[index] is Dictionary and mover_cell(movers[index]) == cell:
			return index
	return -1


func tile_at(cell: Vector2i) -> String:
	if not _inside(cell, width(), height()):
		return "#"
	var layout: Array = _level().get("layout", [])
	if cell.y < 0 or cell.y >= layout.size():
		return "#"
	var row := str(layout[cell.y])
	if cell.x < 0 or cell.x >= row.length():
		return "#"
	return row.substr(cell.x, 1)


func base_cell() -> Vector2i:
	var base_value: Variant = state.get("base", {})
	if not base_value is Dictionary or base_value.is_empty():
		base_value = _level().get("base", {})
	if not base_value is Dictionary or base_value.is_empty():
		return Vector2i(-1, -1)
	return _cell(base_value)


func destroyed_brick(cell: Vector2i) -> bool:
	var key := _cell_key(cell)
	return key in (state.get("destroyedBricks", []) as Array)


func _destroy_brick(cell: Vector2i) -> void:
	var key := _cell_key(cell)
	var destroyed: Array = state.get("destroyedBricks", [])
	if key in destroyed:
		return
	destroyed.append(key)
	state.destroyedBricks = destroyed
	_add_event({"type": "brick", "x": float(cell.x), "y": float(cell.y)})


func _base_destroyed(cause: String) -> void:
	if not bool(state.get("baseAlive", true)):
		return
	state.baseAlive = false
	state.phase = "finished"
	state.reason = "基地被击中了，再试一次吧"
	state.outcome = "loss"
	state.ratingOutcome = "loss"
	state.stars = 0
	state.winner = -1
	var base := base_cell()
	_add_event({
		"type": "base_destroyed",
		"x": base.x,
		"y": base.y,
		"cause": cause,
	})


func _tank_cell_blocked(cell: Vector2i, seat: int) -> bool:
	if not _inside(cell, width(), height()):
		return true
	if cell == base_cell():
		return true
	var tile := tile_at(cell)
	if tile in ["#", "S", "B", "W"]:
		return true
	for index in tank_count():
		if index == seat:
			continue
		var tank := _tank(index)
		if Vector2i(_int_value(tank.get("x", -1), -1), _int_value(tank.get("y", -1), -1)) == cell:
			return true
	for raw in state.get("enemies", []):
		if raw is Dictionary and Vector2i(_int_value(raw.get("x", -1), -1), _int_value(raw.get("y", -1), -1)) == cell:
			if seat >= 0:
				return true
	return false


func _tank_overlaps_mover() -> bool:
	for index in tank_count():
		var tank := _tank(index)
		var cell := Vector2i(_int_value(tank.get("x", -1), -1), _int_value(tank.get("y", -1), -1))
		if _mover_at(cell) >= 0:
			return true
	return false


func _is_wall(cell: Vector2i) -> bool:
	if not _inside(cell, width(), height()):
		return true
	var tile := tile_at(cell)
	if tile == "B" and destroyed_brick(cell):
		return false
	return tile in ["#", "S", "B"]


func _add_event(event: Dictionary) -> void:
	var events_value: Variant = state.get("events", [])
	var events: Array = events_value if events_value is Array else []
	events.append(event)
	if events.size() > MAX_EVENTS:
		events = events.slice(events.size() - MAX_EVENTS)
	state.events = events


func _reject_restore() -> bool:
	state = {}
	_accumulator = 0.0
	return false


static func validate_catalog(value: Variant) -> Dictionary:
	var issues: Array[String] = []
	if not value is Dictionary:
		return {"ok": false, "issues": ["tank.json 顶层必须是对象"], "validLevels": []}
	var data: Dictionary = value
	var content_schema := _strict_int(data.get("schemaVersion", data.get("version", null)))
	if content_schema not in [1, 2, 3]:
		issues.append("tank.json 的 schemaVersion 必须是 1、2 或 3")
	var levels_value: Variant = data.get("levels", null)
	if not levels_value is Array:
		issues.append("tank.json 缺少 levels 数组")
		return {"ok": false, "issues": issues, "validLevels": []}
	var levels: Array = levels_value
	var mode_counts := {"adventure": 0, "classic": 0}
	var band_counts := {"adventure": {"easy": 0, "normal": 0, "challenge": 0}, "classic": {"easy": 0, "normal": 0, "challenge": 0}}
	var seen_ids := {}
	var valid_levels: Array = []
	for index in levels.size():
		var raw: Variant = levels[index]
		if not raw is Dictionary:
			issues.append("第 %s 关不是对象" % (index + 1))
			continue
		var entry: Dictionary = raw
		var identifier := str(entry.get("id", "")).strip_edges()
		if identifier.is_empty():
			issues.append("第 %s 关缺少 id" % (index + 1))
		elif seen_ids.has(identifier):
			issues.append("关卡 id 重复：%s" % identifier)
		else:
			seen_ids[identifier] = true
		var mode := str(entry.get("mode", ""))
		if not mode in MODES:
			issues.append("%s 的 mode 不合法" % identifier)
			continue
		var validation := validate_level(entry)
		if not bool(validation.get("ok", false)):
			issues.append("%s：%s" % [identifier if not identifier.is_empty() else ("第 %s 关" % (index + 1)), str(validation.get("message", "配置异常"))])
			continue
		mode_counts[mode] = int(mode_counts.get(mode, 0)) + 1
		var band := str(entry.get("band", ""))
		band_counts[mode][band] = int(band_counts[mode].get(band, 0)) + 1
		valid_levels.append(entry)
	if int(mode_counts.get("adventure", 0)) != 24:
		issues.append("单人闯关必须是 24 关，实际 %s 关" % int(mode_counts.get("adventure", 0)))
	if int(mode_counts.get("classic", 0)) != 6:
		issues.append("双人协作必须是 6 张地图，实际 %s 张" % int(mode_counts.get("classic", 0)))
	for band in BANDS:
		if int(band_counts["adventure"].get(band, 0)) != 8:
			issues.append("单人 %s 难度必须有 8 关，实际 %s 关" % [band, int(band_counts["adventure"].get(band, 0))])
		if int(band_counts["classic"].get(band, 0)) != 2:
			issues.append("双人 %s 难度必须有 2 张，实际 %s 张" % [band, int(band_counts["classic"].get(band, 0))])
	return {
		"ok": issues.is_empty(),
		"issues": issues,
		"validLevels": valid_levels,
		"modeCounts": mode_counts,
		"bandCounts": band_counts,
	}


static func validate_level(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {"ok": false, "message": "关卡必须是对象"}
	if value.has("waves") or value.has("base"):
		return _validate_defense_level(value)
	var level: Dictionary = _normalize_level(value)
	if level.is_empty():
		return {"ok": false, "message": "关卡缺少完整的宽高与 layout"}
	var identifier := str(level.get("id", "")).strip_edges()
	if identifier.is_empty():
		return {"ok": false, "message": "缺少关卡 id"}
	var mode := str(level.get("mode", ""))
	if not mode in MODES:
		return {"ok": false, "message": "%s 的 mode 不合法" % identifier}
	var band := str(level.get("band", ""))
	if not band in BANDS:
		return {"ok": false, "message": "%s 的 band 不合法" % identifier}
	var min_age := _strict_int(level.get("minAge", null))
	if min_age < 6 or min_age > 12:
		return {"ok": false, "message": "%s 的 minAge 必须在 6–12" % identifier}
	if str(level.get("title", "")).strip_edges().is_empty():
		return {"ok": false, "message": "%s 缺少标题" % identifier}
	var width := int(level.width)
	var height := int(level.height)
	if width < 5 or height < 4 or width > 14 or height > 10:
		return {"ok": false, "message": "%s 的宽高必须在 5–14 × 4–10" % identifier}
	var layout: Array = level.get("layout", [])
	if layout.size() != height:
		return {"ok": false, "message": "%s 的 layout 行数不对" % identifier}
	for row_value in layout:
		var row := str(row_value)
		if row.length() != width:
			return {"ok": false, "message": "%s 的 layout 行宽不对" % identifier}
		for column in width:
			var tile := row.substr(column, 1)
			if not tile in ["#", "."]:
				return {"ok": false, "message": "%s 的 layout 只能包含 # 和 ." % identifier}
	var starts: Array = level.get("starts", [])
	var expected_starts := 1 if mode == "adventure" else 2
	if starts.size() != expected_starts:
		return {"ok": false, "message": "%s 需要 %s 个起点" % [identifier, expected_starts]}
	var occupied := {}
	for index in starts.size():
		if not starts[index] is Dictionary:
			return {"ok": false, "message": "%s 的 start 不是对象" % identifier}
		var start: Dictionary = starts[index]
		var cell := _cell(start)
		if not _inside(cell, width, height) or _layout_wall(layout, cell, width):
			return {"ok": false, "message": "%s 的起点越界或落在墙上" % identifier}
		var key := _cell_key(cell)
		if occupied.has(key):
			return {"ok": false, "message": "%s 的起点重复" % identifier}
		occupied[key] = true
		if not str(start.get("dir", "right")) in DIRECTIONS:
			return {"ok": false, "message": "%s 的起点方向不合法" % identifier}
	var goals: Array = level.get("goals", [])
	if goals.size() < 1 or goals.size() > 2:
		return {"ok": false, "message": "%s 必须有 1 或 2 个终点" % identifier}
	var goal_cells := {}
	for goal_value in goals:
		if not goal_value is Dictionary:
			return {"ok": false, "message": "%s 的终点不是对象" % identifier}
		var cell := _cell(goal_value)
		if not _inside(cell, width, height) or _layout_wall(layout, cell, width):
			return {"ok": false, "message": "%s 的终点越界或落在墙上" % identifier}
		if occupied.has(_cell_key(cell)):
			return {"ok": false, "message": "%s 的终点不能和起点重合" % identifier}
		if goal_cells.has(_cell_key(cell)):
			return {"ok": false, "message": "%s 的终点重复" % identifier}
		goal_cells[_cell_key(cell)] = true
	var target_ids := {}
	var target_cells := {}
	for target_value in level.get("targets", []):
		if not target_value is Dictionary:
			return {"ok": false, "message": "%s 的信号靶不是对象" % identifier}
		var target: Dictionary = target_value
		var target_id := str(target.get("id", "")).strip_edges()
		var cell := _cell(target)
		if target_id.is_empty() or target_ids.has(target_id):
			return {"ok": false, "message": "%s 的信号靶 id 缺失或重复" % identifier}
		if not _inside(cell, width, height) or _layout_wall(layout, cell, width):
			return {"ok": false, "message": "%s 的信号靶越界或落在墙上" % identifier}
		if occupied.has(_cell_key(cell)) or goal_cells.has(_cell_key(cell)) or target_cells.has(_cell_key(cell)):
			return {"ok": false, "message": "%s 的信号靶位置冲突" % identifier}
		target_ids[target_id] = true
		target_cells[_cell_key(cell)] = target_id
	var gate_cells := {}
	var gate_ids := {}
	for gate_value in level.get("gates", []):
		if not gate_value is Dictionary:
			return {"ok": false, "message": "%s 的信号门不是对象" % identifier}
		var gate: Dictionary = gate_value
		var gate_id := str(gate.get("id", "")).strip_edges()
		if gate_id.is_empty() or gate_ids.has(gate_id):
			return {"ok": false, "message": "%s 的信号门 id 缺失或重复" % identifier}
		var cells_value: Variant = gate.get("cells", null)
		if not cells_value is Array or (cells_value as Array).is_empty():
			return {"ok": false, "message": "%s 的信号门 %s 没有格子" % [identifier, gate_id]}
		var required: Variant = gate.get("targets", null)
		if not required is Array or (required as Array).is_empty():
			return {"ok": false, "message": "%s 的信号门 %s 没有关联靶" % [identifier, gate_id]}
		for target_id in required:
			if not target_ids.has(str(target_id)):
				return {"ok": false, "message": "%s 的信号门 %s 关联了不存在的靶" % [identifier, gate_id]}
		for cell_value in cells_value:
			if not cell_value is Dictionary:
				return {"ok": false, "message": "%s 的信号门格子不是对象" % identifier}
			var cell := _cell(cell_value)
			if not _inside(cell, width, height) or _layout_wall(layout, cell, width):
				return {"ok": false, "message": "%s 的信号门越界或落在墙上" % identifier}
			var key := _cell_key(cell)
			if occupied.has(key) or goal_cells.has(key) or target_cells.has(key) or gate_cells.has(key):
				return {"ok": false, "message": "%s 的信号门位置冲突" % identifier}
			gate_cells[key] = gate_id
		gate_ids[gate_id] = true
	var mover_paths := {}
	var mover_ids := {}
	for mover_value in level.get("movers", []):
		if not mover_value is Dictionary:
			return {"ok": false, "message": "%s 的移动机关不是对象" % identifier}
		var mover: Dictionary = mover_value
		var mover_id := str(mover.get("id", "")).strip_edges()
		if mover_id.is_empty() or mover_ids.has(mover_id):
			return {"ok": false, "message": "%s 的移动机关 id 缺失或重复" % identifier}
		var path_value: Variant = mover.get("path", null)
		if not path_value is Array or (path_value as Array).size() < 2:
			return {"ok": false, "message": "%s 的移动机关 %s 路径太短" % [identifier, mover_id]}
		var path: Array = path_value
		var seen_path := {}
		for cell_value in path:
			if not cell_value is Dictionary:
				return {"ok": false, "message": "%s 的移动机关路径不是对象" % identifier}
			var cell := _cell(cell_value)
			if not _inside(cell, width, height) or _layout_wall(layout, cell, width):
				return {"ok": false, "message": "%s 的移动机关越界或落在墙上" % identifier}
			var key := _cell_key(cell)
			if occupied.has(key) or goal_cells.has(key) or target_cells.has(key) or gate_cells.has(key):
				return {"ok": false, "message": "%s 的移动机关压住重要格子" % identifier}
			if seen_path.has(key):
				return {"ok": false, "message": "%s 的移动机关路径有重复格" % identifier}
			seen_path[key] = true
			mover_paths[key] = mover_id
		var step_seconds := _float_value(mover.get("stepSeconds", -1.0), -1.0)
		if step_seconds < 0.2 or step_seconds > 6.0:
			return {"ok": false, "message": "%s 的移动机关步进时间不合法" % identifier}
		if _float_value(mover.get("phase", 0.0), 0.0) < 0.0:
			return {"ok": false, "message": "%s 的移动机关相位不合法" % identifier}
		mover_ids[mover_id] = true
	var emitter_ids := {}
	for emitter_value in level.get("emitters", []):
		if not emitter_value is Dictionary:
			return {"ok": false, "message": "%s 的泡泡发射器不是对象" % identifier}
		var emitter: Dictionary = emitter_value
		var emitter_id := str(emitter.get("id", "")).strip_edges()
		if emitter_id.is_empty() or emitter_ids.has(emitter_id):
			return {"ok": false, "message": "%s 的泡泡发射器 id 缺失或重复" % identifier}
		var cell := _cell(emitter)
		if not _inside(cell, width, height) or not _layout_wall(layout, cell, width):
			return {"ok": false, "message": "%s 的泡泡发射器必须装在墙上" % identifier}
		var direction := str(emitter.get("dir", ""))
		if not direction in DIRECTIONS:
			return {"ok": false, "message": "%s 的泡泡发射器方向不合法" % identifier}
		var delta: Vector2i = DIRECTION_VECTORS[direction]
		var front := cell + delta
		if not _inside(front, width, height) or _layout_wall(layout, front, width):
			return {"ok": false, "message": "%s 的泡泡发射器前方没有通道" % identifier}
		var period := _float_value(emitter.get("period", -1.0), -1.0)
		if period < 0.5 or period > 12.0:
			return {"ok": false, "message": "%s 的泡泡发射器周期不合法" % identifier}
		var phase := _float_value(emitter.get("phase", 0.0), 0.0)
		if phase < 0.0 or phase > period:
			return {"ok": false, "message": "%s 的泡泡发射器相位不合法" % identifier}
		var disabled_by := str(emitter.get("disableByTarget", ""))
		if not disabled_by.is_empty() and not target_ids.has(disabled_by):
			return {"ok": false, "message": "%s 的泡泡发射器关联了不存在的靶" % identifier}
		emitter_ids[emitter_id] = true
	var pickup_ids := {}
	for pickup_value in level.get("pickups", []):
		if not pickup_value is Dictionary:
			return {"ok": false, "message": "%s 的星徽不是对象" % identifier}
		var pickup: Dictionary = pickup_value
		var pickup_id := str(pickup.get("id", "")).strip_edges()
		var cell := _cell(pickup)
		if pickup_id.is_empty() or pickup_ids.has(pickup_id):
			return {"ok": false, "message": "%s 的星徽 id 缺失或重复" % identifier}
		if str(pickup.get("kind", "star")) != "star":
			return {"ok": false, "message": "%s 的星徽 kind 必须是 star" % identifier}
		if not _inside(cell, width, height) or _layout_wall(layout, cell, width):
			return {"ok": false, "message": "%s 的星徽越界或落在墙上" % identifier}
		var key := _cell_key(cell)
		if occupied.has(key) or goal_cells.has(key) or target_cells.has(key) or gate_cells.has(key) or mover_paths.has(key):
			return {"ok": false, "message": "%s 的星徽位置冲突" % identifier}
		pickup_ids[pickup_id] = true
	var checkpoint_ids := {}
	for checkpoint_value in level.get("checkpoints", []):
		if not checkpoint_value is Dictionary:
			return {"ok": false, "message": "%s 的检查点不是对象" % identifier}
		var checkpoint: Dictionary = checkpoint_value
		var checkpoint_id := str(checkpoint.get("id", "")).strip_edges()
		var cell := _cell(checkpoint)
		if checkpoint_id.is_empty() or checkpoint_ids.has(checkpoint_id):
			return {"ok": false, "message": "%s 的检查点 id 缺失或重复" % identifier}
		if not _inside(cell, width, height) or _layout_wall(layout, cell, width):
			return {"ok": false, "message": "%s 的检查点越界或落在墙上" % identifier}
		var key := _cell_key(cell)
		if occupied.has(key) or goal_cells.has(key) or target_cells.has(key) or gate_cells.has(key) or mover_paths.has(key) or pickup_ids.has("cell:" + key):
			return {"ok": false, "message": "%s 的检查点位置冲突" % identifier}
		for pickup_value in level.get("pickups", []):
			if pickup_value is Dictionary and _cell(pickup_value) == cell:
				return {"ok": false, "message": "%s 的检查点和星徽重合" % identifier}
		checkpoint_ids[checkpoint_id] = true
	var par_shots := _strict_int(level.get("parShots", null))
	if par_shots < 0:
		return {"ok": false, "message": "%s 的 parShots 不合法" % identifier}
	for key in ["hint", "explanation"]:
		if str(level.get(key, "")).strip_edges().is_empty():
			return {"ok": false, "message": "%s 缺少 %s 文案" % [identifier, key]}
	var solution_value: Variant = level.get("solution", null)
	if not solution_value is Array or (solution_value as Array).is_empty():
		return {"ok": false, "message": "%s 缺少固定解" % identifier}
	var replay := _replay_solution(level)
	if not bool(replay.get("ok", false)):
		return {"ok": false, "message": "%s 的固定解验证失败：%s" % [identifier, str(replay.get("message", "未知原因"))]}
	var stats: Dictionary = replay.get("stats", {})
	if int(stats.get("shots", -1)) != par_shots:
		return {"ok": false, "message": "%s 的 parShots 应等于固定解射击数 %s" % [identifier, int(stats.get("shots", 0))]}
	if int(stats.get("stars", 0)) != 3:
		return {"ok": false, "message": "%s 的固定解必须拿到三颗评价星" % identifier}
	return {
		"ok": true,
		"message": identifier,
		"solutionLength": (solution_value as Array).size(),
		"parShots": par_shots,
		"stats": stats,
	}


static func _validate_defense_level(value: Variant) -> Dictionary:
	var level := _normalize_level(value)
	if level.is_empty():
		return {"ok": false, "message": "防御关卡缺少完整的宽高与 layout"}
	var identifier := str(level.get("id", "")).strip_edges()
	if identifier.is_empty():
		return {"ok": false, "message": "防御关卡缺少 id"}
	if not str(level.get("mode", "")) in MODES:
		return {"ok": false, "message": "%s 的 mode 不合法" % identifier}
	if not str(level.get("band", "")) in BANDS:
		return {"ok": false, "message": "%s 的 band 不合法" % identifier}
	var min_age := _strict_int(level.get("minAge", null))
	if min_age < 6 or min_age > 12:
		return {"ok": false, "message": "%s 的 minAge 必须在 6–12" % identifier}
	if str(level.get("title", "")).strip_edges().is_empty():
		return {"ok": false, "message": "%s 缺少标题" % identifier}
	var width := int(level.get("width", 0))
	var height := int(level.get("height", 0))
	if width < 9 or height < 9 or width > 17 or height > 17:
		return {"ok": false, "message": "%s 的防御战场必须在 9–17 格" % identifier}
	var layout: Array = level.get("layout", [])
	if layout.size() != height:
		return {"ok": false, "message": "%s 的 layout 行数不对" % identifier}
	for row_value in layout:
		var row := str(row_value)
		if row.length() != width:
			return {"ok": false, "message": "%s 的 layout 行宽不对" % identifier}
		for column in width:
			if not row.substr(column, 1) in ["#", ".", "B", "S", "W", "G"]:
				return {"ok": false, "message": "%s 的 layout 含有未知地形" % identifier}
	var base_value: Variant = level.get("base", {})
	if not base_value is Dictionary:
		return {"ok": false, "message": "%s 缺少基地" % identifier}
	var base := _cell(base_value)
	if not _inside(base, width, height):
		return {"ok": false, "message": "%s 的基地越界" % identifier}
	var base_tile := str(layout[base.y]).substr(base.x, 1)
	if base_tile in ["#", "S", "B", "W"]:
		return {"ok": false, "message": "%s 的基地不能放在障碍或水里" % identifier}
	var starts: Array = level.get("starts", [])
	var expected_starts := 1 if str(level.get("mode", "")) == "adventure" else 2
	if starts.size() != expected_starts:
		return {"ok": false, "message": "%s 需要 %s 个起点" % [identifier, expected_starts]}
	var occupied := {}
	occupied[_cell_key(base)] = "base"
	for start_value in starts:
		if not start_value is Dictionary:
			return {"ok": false, "message": "%s 的起点不是对象" % identifier}
		var start := _cell(start_value)
		if not _inside(start, width, height):
			return {"ok": false, "message": "%s 的起点越界" % identifier}
		var tile := str(layout[start.y]).substr(start.x, 1)
		if tile in ["#", "S", "B", "W"] or occupied.has(_cell_key(start)):
			return {"ok": false, "message": "%s 的起点落在障碍或重复位置" % identifier}
		if not str(start_value.get("dir", "up")) in DIRECTIONS:
			return {"ok": false, "message": "%s 的起点方向不合法" % identifier}
		occupied[_cell_key(start)] = "start"
	var waves_value: Variant = level.get("waves", [])
	if not waves_value is Array or (waves_value as Array).size() < 3 or (waves_value as Array).size() > 7:
		return {"ok": false, "message": "%s 必须有 3–7 波敌车" % identifier}
	var total_enemies := 0
	for wave_value in waves_value:
		if not wave_value is Dictionary:
			return {"ok": false, "message": "%s 的敌车波次不是对象" % identifier}
		var spawns_value: Variant = wave_value.get("enemies", null)
		if not spawns_value is Array or (spawns_value as Array).is_empty():
			return {"ok": false, "message": "%s 有空的敌车波次" % identifier}
		for spawn_value in spawns_value:
			if not spawn_value is Dictionary:
				return {"ok": false, "message": "%s 的敌车配置不是对象" % identifier}
			var spawn_cell := _cell(spawn_value)
			if not _inside(spawn_cell, width, height):
				return {"ok": false, "message": "%s 的敌车出生点越界" % identifier}
			var spawn_tile := str(layout[spawn_cell.y]).substr(spawn_cell.x, 1)
			if spawn_tile in ["#", "S", "B", "W"]:
				return {"ok": false, "message": "%s 的敌车出生点落在障碍上" % identifier}
			if not str(spawn_value.get("dir", "down")) in DIRECTIONS:
				return {"ok": false, "message": "%s 的敌车方向不合法" % identifier}
			var path_value: Variant = spawn_value.get("path", [])
			if not path_value is Array or (path_value as Array).size() < 4:
				return {"ok": false, "message": "%s 的敌车必须使用固定长路线" % identifier}
			for direction in path_value:
				if not str(direction) in DIRECTIONS:
					return {"ok": false, "message": "%s 的敌车路线方向不合法" % identifier}
			var delay := _float_value(spawn_value.get("delay", 0.0), -1.0)
			if delay < 0.0 or delay > 20.0:
				return {"ok": false, "message": "%s 的敌车出生延迟不合法" % identifier}
			var fire_every := _float_value(spawn_value.get("fireEvery", 1.8), -1.0)
			if fire_every < 0.55 or fire_every > 8.0:
				return {"ok": false, "message": "%s 的敌车开火节拍不合法" % identifier}
			var move_every := _float_value(spawn_value.get("moveEvery", 0.48), -1.0)
			if move_every < 0.22 or move_every > 2.0:
				return {"ok": false, "message": "%s 的敌车移动节拍不合法" % identifier}
			var hp := _strict_int(spawn_value.get("hp", 1))
			if hp < 1 or hp > 3:
				return {"ok": false, "message": "%s 的敌车耐久不合法" % identifier}
			total_enemies += 1
	if total_enemies < (12 if str(level.get("mode", "")) == "adventure" else 16):
		return {"ok": false, "message": "%s 的敌车总量太少，不能形成波次压力" % identifier}
	var bricks := 0
	for row_value in layout:
		var row := str(row_value)
		for column in width:
			if row.substr(column, 1) == "B":
				bricks += 1
	if bricks < 12:
		return {"ok": false, "message": "%s 至少需要 12 块可破坏砖墙" % identifier}
	for pickup_value in level.get("pickups", []):
		if not pickup_value is Dictionary:
			return {"ok": false, "message": "%s 的补给不是对象" % identifier}
		if not str(pickup_value.get("kind", "star")) in ["star", "shield", "rapid", "life"]:
			return {"ok": false, "message": "%s 的补给类型不支持" % identifier}
		var pickup_cell := _cell(pickup_value)
		if not _inside(pickup_cell, width, height) or str(layout[pickup_cell.y]).substr(pickup_cell.x, 1) in ["#", "S", "B", "W"]:
			return {"ok": false, "message": "%s 的补给位置不合法" % identifier}
	for key in ["hint", "explanation"]:
		if str(level.get(key, "")).strip_edges().is_empty():
			return {"ok": false, "message": "%s 缺少 %s 文案" % [identifier, key]}
	return {
		"ok": true,
		"message": identifier,
		"enemyTotal": total_enemies,
		"brickTotal": bricks,
	}


static func _replay_solution(level: Dictionary) -> Dictionary:
	var rules_script: GDScript = load("res://src/games/tank_rules.gd")
	if rules_script == null:
		return {"ok": false, "message": "规则脚本没有加载成功"}
	var sim = rules_script.new()
	var mode := str(level.get("mode", "adventure"))
	var players: Array = [{"id": "p1", "name": "测试一号", "age": 8, "color": "#4e7fa8", "avatar": "🦊"}]
	if mode == "classic":
		players.append({"id": "p2", "name": "测试二号", "age": 8, "color": "#b9793f", "avatar": "🐼"})
	sim.create_session({
		"gameId": "tank",
		"modeId": mode,
		"players": players,
		"levelId": 1,
		"level": level,
		"seed": 1,
	})
	if str(sim.state.get("phase", "")) != "playing":
		return {"ok": false, "message": "会话没有进入可玩状态"}
	var solution: Array = level.get("solution", [])
	var total_wait := 0.0
	for index in solution.size():
		var token := str(solution[index]).strip_edges()
		if token.begins_with("wait:"):
			var seconds_text := token.substr(5)
			if not seconds_text.is_valid_float():
				return {"ok": false, "message": "第 %s 步等待时长不合法" % (index + 1)}
			var seconds := float(seconds_text)
			if seconds < 0.0 or seconds > 20.0:
				return {"ok": false, "message": "第 %s 步等待时长超出范围" % (index + 1)}
			total_wait += seconds
			if total_wait > SOLUTION_MAX_SECONDS:
				return {"ok": false, "message": "固定解等待时间过长"}
			_simulate_seconds(sim, seconds)
			continue
		var parts := token.split(":")
		if parts.size() < 2:
			return {"ok": false, "message": "第 %s 步指令格式不对" % (index + 1)}
		var seat := int(parts[0]) if str(parts[0]).is_valid_int() else -1
		if seat < 0 or seat >= players.size():
			return {"ok": false, "message": "第 %s 步座位号不合法" % (index + 1)}
		var action := str(parts[1])
		var payload := ""
		if parts.size() >= 3:
			payload = str(parts[2])
		var result := {}
		if action == "move":
			result = sim.handle_input({"type": "move", "seat": seat, "dir": payload})
		elif action == "face":
			result = sim.handle_input({"type": "face", "seat": seat, "dir": payload})
		elif action == "fire":
			result = sim.handle_input({"type": "fire", "seat": seat})
		else:
			return {"ok": false, "message": "第 %s 步未知动作 %s" % [index + 1, action]}
		if not bool(result.get("ok", false)):
			return {"ok": false, "message": "第 %s 步被拒绝：%s" % [index + 1, str(result.get("message", "无法执行"))]}
		if str(sim.state.get("phase", "")) == "finished" and index < solution.size() - 1:
			return {"ok": false, "message": "固定解提前完成，后面还有多余步骤"}
	if str(sim.state.get("phase", "")) != "finished":
		return {"ok": false, "message": "固定解没有点亮全部终点"}
	var targets: Array = level.get("targets", [])
	for target_value in targets:
		if not target_value is Dictionary:
			continue
		var target_id := str(target_value.get("id", ""))
		if not target_id in (sim.state.get("targetsActive", []) as Array):
			return {"ok": false, "message": "固定解漏掉了信号靶 %s" % target_id}
	var pickups: Array = level.get("pickups", [])
	for pickup_value in pickups:
		if not pickup_value is Dictionary:
			continue
		var pickup_id := str(pickup_value.get("id", ""))
		if not pickup_id in (sim.state.get("pickupsCollected", []) as Array):
			return {"ok": false, "message": "固定解漏掉了星徽 %s" % pickup_id}
	return {
		"ok": true,
		"message": "固定解到达全部终点",
		"stats": {
			"shots": int(sim.state.get("shotsFired", 0)),
			"stars": sim.stars(),
			"shieldBreaks": int(sim.state.get("shieldBreaks", 0)),
			"elapsed": float(sim.state.get("elapsed", 0.0)),
			"tanks": sim.tank_count(),
		},
	}


static func _simulate_seconds(sim: Variant, seconds: float) -> void:
	var remaining := maxf(0.0, seconds)
	var guard := 0
	while remaining > 0.000001 and guard < 30000:
		var step := minf(LOGIC_STEP, remaining)
		sim._step(step)
		remaining -= step
		guard += 1


static func _normalize_level(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {}
	var raw: Dictionary = value
	var width := _strict_int(raw.get("width", null))
	var height := _strict_int(raw.get("height", null))
	if width <= 0 or height <= 0:
		return {}
	var layout_value: Variant = raw.get("layout", null)
	if not layout_value is Array or (layout_value as Array).size() != height:
		return {}
	var layout: Array = []
	var defense_layout := raw.has("waves") or raw.has("base")
	var allowed_tiles := ["#", ".", "B", "S", "W", "G"] if defense_layout else ["#", "."]
	for raw_row in layout_value:
		if not raw_row is String:
			return {}
		var row := str(raw_row)
		if row.length() != width:
			return {}
		for column in width:
			if not row.substr(column, 1) in allowed_tiles:
				return {}
		layout.append(row)
	var level := raw.duplicate(true)
	level["id"] = str(raw.get("id", ""))
	level["mode"] = str(raw.get("mode", "adventure"))
	level["band"] = str(raw.get("band", "easy"))
	level["title"] = str(raw.get("title", ""))
	level["levelNumber"] = _int_value(raw.get("levelNumber", -1), -1)
	level["width"] = width
	level["height"] = height
	level["layout"] = layout
	for key in ["starts", "goals", "targets", "gates", "movers", "emitters", "pickups", "checkpoints"]:
		var array_value: Variant = raw.get(key, [])
		level[key] = array_value.duplicate(true) if array_value is Array else []
	level["parShots"] = _strict_int(raw.get("parShots", 0))
	level["hint"] = str(raw.get("hint", ""))
	level["explanation"] = str(raw.get("explanation", ""))
	level["base"] = (raw.get("base", {}) as Dictionary).duplicate(true) if raw.get("base") is Dictionary else {}
	level["waves"] = (raw.get("waves", []) as Array).duplicate(true) if raw.get("waves") is Array else []
	var solution_value: Variant = raw.get("solution", [])
	level["solution"] = solution_value.duplicate(true) if solution_value is Array else []
	return level


static func _layout_wall(layout: Array, cell: Vector2i, width: int) -> bool:
	if cell.y < 0 or cell.y >= layout.size() or cell.x < 0 or cell.x >= width:
		return true
	return str(layout[cell.y]).substr(cell.x, 1) == "#"


static func _cell(value: Variant) -> Vector2i:
	if not value is Dictionary:
		return Vector2i(-1, -1)
	return Vector2i(_strict_int(value.get("x", null)), _strict_int(value.get("y", null)))


static func _cell_key(cell: Vector2i) -> String:
	return "%s:%s" % [cell.x, cell.y]


static func _inside(cell: Vector2i, width: int, height: int) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < width and cell.y < height


static func _safe_direction(value: String) -> String:
	return value if value in DIRECTIONS else "right"


static func _strict_int(value: Variant) -> int:
	if value is int:
		return int(value)
	if value is float and is_finite(float(value)) and is_equal_approx(float(value), float(int(value))):
		return int(value)
	return -2147483648


static func _int_value(value: Variant, fallback: int) -> int:
	var parsed := _strict_int(value)
	return fallback if parsed == -2147483648 else parsed


static func _finite_float(value: Variant) -> float:
	if (value is int or value is float) and is_finite(float(value)):
		return float(value)
	return 0.0


static func _float_value(value: Variant, fallback: float) -> float:
	if (value is int or value is float) and is_finite(float(value)):
		return float(value)
	return fallback
