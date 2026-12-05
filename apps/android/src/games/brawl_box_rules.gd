class_name BrawlBoxRules
extends GameSession

const VERSION := 2
const MODE := "classic"
const MAX_EVENTS := 64
const STEP := 1.0 / 120.0
const GRAVITY := 1.85
const WINDUP := 0.16
const ACTIVE := 0.12
const RECOVERY := 0.26
const ACTOR_WIDTH := 0.052
const ACTOR_HEIGHT := 0.105

var _accumulator := 0.0
var _waves: Array = []
var _platforms: Array = []


static func validate_catalog(value: Variant) -> Dictionary:
	var issues: Array[String] = []
	if not value is Dictionary:
		return {"ok": false, "issues": ["brawl_box.json 必须是对象"], "waves": [], "platforms": []}
	var platforms: Array = []
	for raw in value.get("platforms", []):
		if raw is Dictionary:
			platforms.append({"x": clampf(float(raw.get("x", 0.1)), 0.0, 0.95), "y": clampf(float(raw.get("y", 0.8)), 0.1, 0.96), "w": clampf(float(raw.get("w", 0.25)), 0.08, 0.9), "h": clampf(float(raw.get("h", 0.035)), 0.02, 0.08)})
	if platforms.is_empty():
		issues.append("platforms 不能为空")
	var waves: Array = []
	for raw in value.get("waves", []):
		if not raw is Dictionary:
			continue
		var enemies: Array = []
		for raw_enemy in raw.get("enemies", []):
			if raw_enemy is Dictionary:
				enemies.append({"x": clampf(float(raw_enemy.get("x", 0.5)), 0.08, 0.92), "y": clampf(float(raw_enemy.get("y", 0.78)), 0.14, 0.90), "minX": clampf(float(raw_enemy.get("minX", 0.16)), 0.03, 0.94), "maxX": clampf(float(raw_enemy.get("maxX", 0.84)), 0.06, 0.97), "direction": 1.0 if float(raw_enemy.get("direction", 1.0)) >= 0.0 else -1.0, "speed": clampf(float(raw_enemy.get("speed", 0.12)), 0.04, 0.32), "hp": clampi(int(raw_enemy.get("hp", 2)), 1, 5), "kind": str(raw_enemy.get("kind", "patrol"))})
		if enemies.is_empty():
			issues.append("%s 至少需要一个纸箱怪" % str(raw.get("id", "")))
			continue
		waves.append({"id": str(raw.get("id", "wave")), "title": str(raw.get("title", "纸箱擂台")), "band": str(raw.get("band", "normal")), "enemies": enemies})
	if waves.is_empty():
		issues.append("waves 不能为空")
	return {"ok": issues.is_empty(), "issues": issues, "waves": waves, "platforms": platforms}


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var validation := validate_catalog(context.get("content", {}))
	_waves = validation.get("waves", []) if validation.get("waves") is Array else []
	_platforms = validation.get("platforms", []) if validation.get("platforms") is Array else []
	var selected := _select_waves(str(context.get("difficulty", "normal")))
	_accumulator = 0.0
	if players_count() < 1 or players_count() > 2 or selected.is_empty() or _platforms.is_empty():
		state.merge({"brawlVersion": VERSION, "gameId": "brawl_box", "modeId": MODE, "phase": "empty", "reason": "纸箱擂台内容没有准备好", "events": [], "reported": false}, true)
		return state
	var fighters: Array = []
	for seat in players_count():
		fighters.append(_actor(seat, 0.34 if seat == 0 else 0.66, 0.80, false))
	state.merge({
		"brawlVersion": VERSION, "gameId": "brawl_box", "modeId": MODE, "phase": "playing", "platforms": _platforms.duplicate(true),
		"waveList": selected.duplicate(true), "waveIndex": 0, "wave": {}, "waveIntermission": 0.0, "fighters": fighters, "enemies": [],
		"pickups": [], "pickupTimer": 4.5, "pickupSerial": 0, "score": 0, "enemiesDefeated": 0, "combo": 0, "maxCombo": 0, "elapsed": 0.0,
		"winner": -1, "success": false, "reason": "", "events": [], "reported": false, "difficulty": str(context.get("difficulty", "normal")), "physicsAccumulator": 0.0,
	}, true)
	_load_wave(0)
	return state


func _actor(seat: int, x: float, y: float, cpu: bool) -> Dictionary:
	return {
		"seat": seat, "x": x, "y": y, "vx": 0.0, "vy": 0.0, "axis": 0.0, "grounded": false, "facing": 1.0 if seat == 0 else -1.0,
		"hearts": 3, "invulnerable": 0.0, "attackCooldown": 0.0, "attackFlash": 0.0, "hits": 0, "attackPhase": "idle", "attackTime": 0.0,
		"attackHit": [], "stun": 0.0, "damage": 0.0, "shieldTime": 0.0, "powerTime": 0.0, "cpu": cpu, "cpuThink": 0.0,
		"coyote": 0.0, "jumpBuffer": 0.0, "landedPlatform": -1,
	}


func players_count() -> int:
	var value: Variant = state.get("players", [])
	return value.size() if value is Array else 0


func cancel_inputs() -> void:
	var fighters: Array = state.get("fighters", [])
	for index in fighters.size():
		fighters[index].axis = 0.0
	state.fighters = fighters


func handle_input(action: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "message": "这一局已经结束了"}
	var seat := clampi(int(action.get("seat", 0)), 0, maxi(0, players_count() - 1))
	var fighters: Array = state.get("fighters", [])
	if seat >= fighters.size():
		return {"ok": false, "message": "找不到这名纸箱小人"}
	var fighter: Dictionary = fighters[seat]
	if int(fighter.get("hearts", 0)) <= 0:
		return {"ok": false, "message": "这一位正在休息"}
	match str(action.get("type", "")):
		"move":
			if float(fighter.get("stun", 0.0)) > 0.0:
				return {"ok": false, "message": "被拍飞了，等站稳再动"}
			if str(fighter.get("attackPhase", "idle")) == "active":
				return {"ok": false, "message": "正在拍击，等收招再移动"}
			fighter.axis = clampf(float(action.get("axis", 0.0)), -1.0, 1.0)
			if not is_zero_approx(fighter.axis):
				fighter.facing = signf(fighter.axis)
		"jump":
			if float(fighter.get("stun", 0.0)) > 0.0 or str(fighter.get("attackPhase", "idle")) != "idle":
				return {"ok": false, "message": "先站稳，再跳"}
			fighter.jumpBuffer = 0.13
			if bool(fighter.grounded) or float(fighter.coyote) > 0.0:
				_start_jump(fighter)
		"attack":
			return _attack(seat)
		"release":
			fighter.axis = 0.0
		_:
			return {"ok": false, "message": "使用左右、跳跃和拍击按钮"}
	fighters[seat] = fighter
	state.fighters = fighters
	return {"ok": true, "seat": seat}


func _start_jump(actor: Dictionary) -> void:
	actor.vy = -0.98
	actor.grounded = false
	actor.coyote = 0.0
	actor.jumpBuffer = 0.0
	_add_event({"type": "jump", "seat": int(actor.seat), "x": actor.x, "y": actor.y})


func _attack(seat: int) -> Dictionary:
	var fighters: Array = state.fighters
	var fighter: Dictionary = fighters[seat]
	if float(fighter.attackCooldown) > 0.0 or float(fighter.stun) > 0.0 or int(fighter.hearts) <= 0:
		return {"ok": false, "message": "拍击正在回气"}
	fighter.attackPhase = "windup"
	fighter.attackTime = 0.0
	fighter.attackHit = []
	fighter.attackCooldown = WINDUP + ACTIVE + RECOVERY
	fighter.attackFlash = WINDUP + ACTIVE
	fighters[seat] = fighter
	state.fighters = fighters
	_add_event({"type": "windup", "seat": seat, "x": fighter.x, "y": fighter.y, "facing": fighter.facing})
	return {"ok": true, "seat": seat}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing":
		return false
	_accumulator = minf(0.2, _accumulator + maxf(0.0, delta))
	var changed := false
	while _accumulator + 0.000001 >= STEP:
		_accumulator = maxf(0.0, _accumulator - STEP)
		_simulate(STEP)
		changed = true
		if str(state.get("phase", "")) != "playing":
			break
	return changed


func _simulate(delta: float) -> void:
	state.elapsed = float(state.elapsed) + delta
	state.pickupTimer = float(state.get("pickupTimer", 4.5)) - delta
	if float(state.pickupTimer) <= 0.0:
		state.pickupTimer = 7.0
		_spawn_pickup()
	_tick_group(state.fighters, delta, false)
	_tick_group(state.enemies, delta, true)
	_collect_pickups()
	if float(state.waveIntermission) > 0.0:
		state.waveIntermission = maxf(0.0, float(state.waveIntermission) - delta)
		if float(state.waveIntermission) <= 0.0:
			var next := int(state.waveIndex) + 1
			if next >= state.waveList.size():
				state.phase = "finished"
				state.success = true
				state.winner = 0
				state.reason = "所有固定波次都守住了"
				_add_event({"type": "complete", "x": 0.5, "y": 0.5})
			else:
				_load_wave(next)
		return
	_check_wave()


func _tick_group(group: Array, delta: float, enemy_group: bool) -> void:
	for index in group.size():
		var actor: Dictionary = group[index]
		if enemy_group and float(state.get("waveIntermission", 0.0)) > 0.0:
			continue
		if int(actor.get("hp", actor.get("hearts", 1))) <= 0:
			group[index] = actor
			continue
		if bool(actor.get("cpu", false)):
			_tick_enemy_brain(actor, delta)
		if float(actor.get("stun", 0.0)) > 0.0:
			actor.attackPhase = "idle"
		actor.invulnerable = maxf(0.0, float(actor.get("invulnerable", 0.0)) - delta)
		actor.attackCooldown = maxf(0.0, float(actor.get("attackCooldown", 0.0)) - delta)
		actor.attackFlash = maxf(0.0, float(actor.get("attackFlash", 0.0)) - delta)
		actor.stun = maxf(0.0, float(actor.get("stun", 0.0)) - delta)
		actor.shieldTime = maxf(0.0, float(actor.get("shieldTime", 0.0)) - delta)
		actor.powerTime = maxf(0.0, float(actor.get("powerTime", 0.0)) - delta)
		if str(actor.get("attackPhase", "idle")) in ["windup", "active", "recovery"]:
			actor.attackFlash = maxf(0.0, float(actor.get("attackFlash", 0.0)) - delta)
		actor.coyote = maxf(0.0, float(actor.get("coyote", 0.0)) - delta)
		actor.jumpBuffer = maxf(0.0, float(actor.get("jumpBuffer", 0.0)) - delta)
		if float(actor.stun) > 0.0:
			actor.axis = 0.0
			actor.attackPhase = "idle"
		if str(actor.get("attackPhase", "idle")) == "windup":
			actor.attackTime = float(actor.attackTime) + delta
			if float(actor.attackTime) >= WINDUP:
				actor.attackPhase = "active"
				actor.attackTime -= WINDUP
		elif str(actor.get("attackPhase", "idle")) == "active":
			actor.attackTime = float(actor.attackTime) + delta
			_resolve_attack(actor, enemy_group)
			if float(actor.attackTime) >= ACTIVE:
				actor.attackPhase = "recovery"
				actor.attackTime -= ACTIVE
		elif str(actor.get("attackPhase", "idle")) == "recovery":
			actor.attackTime = float(actor.attackTime) + delta
			if float(actor.attackTime) >= RECOVERY:
				actor.attackPhase = "idle"
				actor.attackTime = 0.0
		var movement_scale := 0.28 if str(actor.get("attackPhase", "idle")) in ["windup", "active"] else 1.0
		var speed := 0.31 * (float(actor.get("speed", 1.0)) if enemy_group else 1.0)
		var target_speed := float(actor.get("axis", 0.0)) * speed * movement_scale
		actor.vx = move_toward(float(actor.vx), target_speed, delta * (1.0 if float(actor.stun) > 0.0 else 2.3))
		if float(actor.jumpBuffer) > 0.0 and (bool(actor.grounded) or float(actor.coyote) > 0.0):
			_start_jump(actor)
		var previous_y := float(actor.y)
		actor.vy = minf(1.45, float(actor.vy) + GRAVITY * delta)
		actor.x = float(actor.x) + float(actor.vx) * delta
		actor.y = float(actor.y) + float(actor.vy) * delta
		actor.grounded = false
		_land_on_platforms(actor, previous_y)
		if float(actor.y) > 1.12:
			if enemy_group:
				actor.hp = 0
				state.enemiesDefeated = int(state.enemiesDefeated) + 1
				state.score = int(state.score) + 120
				_add_event({"type": "break", "x": actor.x, "y": 0.94})
			else:
				actor.hearts = maxi(0, int(actor.hearts) - 1)
				_add_event({"type": "fall", "seat": int(actor.seat), "x": actor.x, "y": 0.94})
				if int(actor.hearts) > 0:
					actor.x = 0.34 if int(actor.seat) == 0 else 0.66
					actor.y = 0.76
					actor.vx = 0.0
					actor.vy = 0.0
					actor.invulnerable = 1.2
					actor.damage = 0.0
		group[index] = actor


func _resolve_attack(actor: Dictionary, from_enemy: bool) -> void:
	var targets: Array = state.fighters if from_enemy else state.enemies
	var origin := Vector2(float(actor.x), float(actor.y))
	var direction := float(actor.get("facing", 1.0))
	var reach := 0.13
	for index in targets.size():
		var target: Dictionary = targets[index]
		if int(target.get("hp", target.get("hearts", 1))) <= 0 or index in actor.attackHit:
			continue
		var point := Vector2(float(target.x), float(target.y))
		var offset := point - origin
		if offset.x * direction < 0.015 or absf(offset.x) > reach or absf(offset.y) > 0.105:
			continue
		actor.attackHit.append(index)
		_hit_target(actor, target, from_enemy)
		targets[index] = target
	if from_enemy:
		state.fighters = targets
	else:
		state.enemies = targets


func _hit_target(attacker: Dictionary, target: Dictionary, from_enemy: bool) -> void:
	if float(target.get("invulnerable", 0.0)) > 0.0:
		return
	if float(target.get("shieldTime", 0.0)) > 0.0:
		target.shieldTime = 0.0
		_add_event({"type": "shield", "seat": int(target.seat), "x": target.x, "y": target.y})
		return
	var direction := signf(float(target.x) - float(attacker.x))
	if is_zero_approx(direction):
		direction = float(attacker.get("facing", 1.0))
	var accumulated := float(target.get("damage", 0.0)) + (14.0 if from_enemy else 22.0) * (1.4 if float(attacker.get("powerTime", 0.0)) > 0.0 else 1.0)
	target.damage = accumulated
	var power := 0.24 + accumulated * 0.0045
	target.vx = direction * power
	target.vy = -0.30 - accumulated * 0.0018
	target.grounded = false
	target.stun = 0.19 + minf(0.18, accumulated * 0.0015)
	target.attackPhase = "idle"
	if from_enemy:
		_add_event({"type": "hurt", "seat": int(target.seat), "x": target.x, "y": target.y, "damage": accumulated})
		state.combo = 0
	else:
		target.hitFlash = 0.24
		attacker.hits = int(attacker.hits) + 1
		state.hits = int(state.get("hits", 0)) + 1
		state.combo = int(state.combo) + 1
		state.maxCombo = maxi(int(state.maxCombo), int(state.combo))
		state.score = int(state.score) + 40 + int(accumulated)
		_add_event({"type": "hit", "seat": int(attacker.seat), "x": target.x, "y": target.y, "damage": accumulated})


func _tick_enemy_brain(actor: Dictionary, delta: float) -> void:
	actor.cpuThink = float(actor.get("cpuThink", 0.0)) - delta
	if float(actor.cpuThink) > 0.0 or str(actor.get("attackPhase", "idle")) != "idle" or float(actor.stun) > 0.0:
		return
	actor.cpuThink = 0.16 if str(state.difficulty) == "challenge" else 0.24
	var fighters: Array = state.fighters.filter(func(fighter): return int(fighter.get("hearts", 0)) > 0)
	if fighters.is_empty():
		actor.axis = 0.0
		return
	var closest: Dictionary = fighters[0]
	for fighter in fighters:
		if absf(float(fighter.x) - float(actor.x)) < absf(float(closest.x) - float(actor.x)):
			closest = fighter
	var distance := float(closest.x) - float(actor.x)
	actor.facing = signf(distance) if not is_zero_approx(distance) else float(actor.get("facing", 1.0))
	actor.axis = 0.0 if absf(distance) < 0.095 else signf(distance)
	if absf(distance) < 0.135 and absf(float(closest.y) - float(actor.y)) < 0.12:
		if float(actor.get("attackCooldown", 0.0)) <= 0.0:
			actor.attackPhase = "windup"
			actor.attackTime = 0.0
			actor.attackHit = []
			actor.attackCooldown = WINDUP + ACTIVE + RECOVERY + 0.40
			actor.attackFlash = WINDUP + ACTIVE
			_add_event({"type": "enemy_windup", "x": actor.x, "y": actor.y})
	elif float(closest.y) < float(actor.y) - 0.14:
		actor.jumpBuffer = 0.13


func _land_on_platforms(actor: Dictionary, previous_y: float) -> void:
	if float(actor.vy) < 0.0:
		return
	var x := float(actor.x)
	var y := float(actor.y)
	for raw in state.platforms:
		if not raw is Dictionary:
			continue
		var left := float(raw.x)
		if x < left - ACTOR_WIDTH or x > left + float(raw.w) + ACTOR_WIDTH:
			continue
		var top := float(raw.y)
		if previous_y <= top + 0.015 and y >= top:
			actor.y = top
			actor.vy = 0.0
			actor.grounded = true
			actor.coyote = 0.10
			return


func _spawn_pickup() -> void:
	var pickups: Array = state.pickups
	if pickups.size() >= 2:
		return
	var kind := "shield" if int(state.pickupSerial) % 2 == 0 else "power"
	var x := 0.5 if int(state.pickupSerial) % 2 == 0 else 0.25
	pickups.append({"id": int(state.pickupSerial), "kind": kind, "x": x, "y": 0.43, "taken": false})
	state.pickupSerial = int(state.pickupSerial) + 1
	state.pickups = pickups
	_add_event({"type": "pickup_spawn", "x": x, "y": 0.43, "kind": kind})


func _collect_pickups() -> void:
	var pickups: Array = state.pickups
	var fighters: Array = state.fighters
	for index in pickups.size():
		var pickup: Dictionary = pickups[index]
		if bool(pickup.get("taken", false)):
			continue
		for seat in fighters.size():
			if int(fighters[seat].get("hearts", 0)) <= 0:
				continue
			if absf(float(fighters[seat].x) - float(pickup.x)) < 0.065 and absf(float(fighters[seat].y) - float(pickup.y)) < 0.15:
				pickup.taken = true
				if str(pickup.kind) == "shield":
					fighters[seat].shieldTime = 6.0
				else:
					fighters[seat].powerTime = 5.0
				_add_event({"type": "pickup", "seat": seat, "x": pickup.x, "y": pickup.y, "kind": pickup.kind})
				break
		pickups[index] = pickup
	state.pickups = pickups
	state.fighters = fighters


func _check_wave() -> void:
	var fighters: Array = state.fighters
	if fighters.all(func(fighter): return int(fighter.get("hearts", 0)) <= 0):
		state.phase = "finished"
		state.success = false
		state.reason = "纸箱小人需要休息，下一局再守擂"
		return
	if float(state.waveIntermission) > 0.0:
		return
	if state.enemies.any(func(enemy): return int(enemy.get("hp", 0)) > 0):
		return
	state.waveIntermission = 1.3
	state.combo = 0
	_add_event({"type": "wave_clear", "wave": int(state.waveIndex) + 1, "x": 0.5, "y": 0.48})


func _load_wave(index: int) -> void:
	var wave: Dictionary = state.waveList[index].duplicate(true)
	var enemies: Array = []
	for enemy_index in wave.enemies.size():
		var source: Dictionary = wave.enemies[enemy_index]
		var enemy := _actor(-1, float(source.x), float(source.y), true)
		enemy.id = enemy_index
		enemy.hp = int(source.get("hp", 2))
		enemy.maxHp = int(enemy.hp)
		enemy.hitFlash = 0.0
		enemy.speed = float(source.get("speed", 0.12)) / 0.12
		enemy.kind = str(source.get("kind", "patrol"))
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
	return selected if not selected.is_empty() else _waves.duplicate(true)


func _add_event(event: Dictionary) -> void:
	var events: Array = state.get("events", [])
	events.append(event.duplicate(true))
	while events.size() > MAX_EVENTS:
		events.pop_front()
	state.events = events


func drain_events() -> Array:
	var events: Array = state.get("events", []).duplicate(true)
	state.events = []
	return events


func result() -> Dictionary:
	if str(state.get("phase", "")) != "finished":
		return {}
	return {"winner": int(state.get("winner", -1)), "success": bool(state.get("success", false)), "reason": str(state.get("reason", "")), "score": int(state.get("score", 0)), "enemiesDefeated": int(state.get("enemiesDefeated", 0)), "maxCombo": int(state.get("maxCombo", 0)), "wave": int(state.get("waveIndex", 0)) + 1, "waveTotal": state.get("waveList", []).size(), "fighters": state.get("fighters", []).duplicate(true)}


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value.brawlVersion = VERSION
	value.physicsAccumulator = _accumulator
	value.events = []
	return value


func restore(value: Dictionary) -> bool:
	if int(value.get("brawlVersion", 0)) != VERSION or not super.restore(value):
		return false
	if not value.get("fighters") is Array or value.fighters.is_empty() or value.fighters.size() > 2 or not value.get("enemies") is Array or not value.get("waveList") is Array:
		return false
	_accumulator = clampf(float(value.get("physicsAccumulator", 0.0)), 0.0, 0.3)
	state.events = []
	return str(state.get("phase", "playing")) in ["playing", "finished"]
