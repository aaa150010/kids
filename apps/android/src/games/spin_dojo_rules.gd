class_name SpinDojoRules
extends GameSession

const VERSION := 1
const MODE := "classic"
const MAX_EVENTS := 48
const ARENA_CENTER := Vector2(0.5, 0.5)
const ARENA_RADIUS := 0.40

var _accumulator := 0.0
var _arenas: Array = []


static func validate_catalog(value: Variant) -> Dictionary:
	var issues: Array[String] = []
	if not value is Dictionary:
		return {"ok": false, "issues": ["spin_dojo.json 必须是对象"], "arenas": []}
	if int(value.get("version", 0)) != VERSION:
		issues.append("内容版本必须为 %s" % VERSION)
	var raw_arenas: Variant = value.get("arenas", [])
	if not raw_arenas is Array or raw_arenas.is_empty():
		issues.append("arenas 不能为空")
		return {"ok": false, "issues": issues, "arenas": []}
	var arenas: Array = []
	var seen := {}
	for raw in raw_arenas:
		if not raw is Dictionary:
			issues.append("arena 必须是对象")
			continue
		var arena: Dictionary = raw
		var identifier := str(arena.get("id", "")).strip_edges()
		if identifier.is_empty() or seen.has(identifier):
			issues.append("arena.id 必须非空且唯一")
			continue
		seen[identifier] = true
		var dummies: Array = []
		var raw_dummies: Variant = arena.get("dummies", [])
		if not raw_dummies is Array or raw_dummies.is_empty():
			issues.append("%s 至少需要一个固定木桩" % identifier)
			continue
		for raw_dummy in raw_dummies:
			if not raw_dummy is Dictionary:
				issues.append("%s 的木桩必须是对象" % identifier)
				continue
			var dummy: Dictionary = raw_dummy
			dummies.append({
				"x": clampf(float(dummy.get("x", 0.5)), 0.12, 0.88),
				"y": clampf(float(dummy.get("y", 0.5)), 0.12, 0.88),
				"orbit": clampf(float(dummy.get("orbit", 0.02)), 0.0, 0.12),
				"phase": float(dummy.get("phase", 0.0)),
				"speed": clampf(float(dummy.get("speed", 0.8)), 0.1, 2.5),
				"hp": clampi(int(dummy.get("hp", 2)), 1, 5),
			})
		arenas.append({
			"id": identifier,
			"title": str(arena.get("title", "旋转小武场")),
			"band": str(arena.get("band", "normal")),
			"timeSeconds": clampf(float(arena.get("timeSeconds", 55.0)), 20.0, 120.0),
			"maxHp": clampi(int(arena.get("maxHp", 3)), 2, 5),
			"moveSpeed": clampf(float(arena.get("moveSpeed", 0.27)), 0.16, 0.45),
			"dummies": dummies,
		})
	return {"ok": issues.is_empty(), "issues": issues, "arenas": arenas}


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var validation := validate_catalog(context.get("content", {}))
	_arenas = validation.get("arenas", []) if validation.get("arenas") is Array else []
	var arena := _select_arena(str(context.get("difficulty", "normal")))
	_accumulator = 0.0
	var players_value: Variant = state.get("players", [])
	var player_count: int = players_value.size() if players_value is Array else 0
	if arena.is_empty() or player_count < 1 or player_count > 2:
		state.merge({
			"spinDojoVersion": VERSION,
			"gameId": "spin_dojo",
			"modeId": MODE,
			"phase": "empty",
			"reason": "旋转武场内容没有准备好",
			"events": [],
		}, true)
		return state
	var fighters: Array = []
	for seat in player_count:
		fighters.append({
			"seat": seat,
			"x": 0.34 if seat == 0 else 0.66,
			"y": 0.68 if seat == 0 else 0.32,
			"targetX": 0.34 if seat == 0 else 0.66,
			"targetY": 0.68 if seat == 0 else 0.32,
			"facingX": 0.0,
			"facingY": -1.0,
			"hp": int(arena.maxHp),
			"charge": 0.0,
			"charging": false,
			"swing": 0.0,
			"swingStrength": 0.0,
			"cooldown": 0.0,
			"invulnerable": 0.0,
			"hits": 0,
		})
	var dummies: Array = []
	for index in arena.dummies.size():
		var dummy: Dictionary = arena.dummies[index].duplicate(true)
		dummy.index = index
		dummy.currentX = dummy.x
		dummy.currentY = dummy.y
		dummy.maxHp = int(dummy.hp)
		dummies.append(dummy)
	state.merge({
		"spinDojoVersion": VERSION,
		"gameId": "spin_dojo",
		"modeId": MODE,
		"phase": "playing",
		"arena": arena,
		"fighters": fighters,
		"dummies": dummies,
		"score": 0,
		"hits": 0,
		"maxCombo": 0,
		"combo": 0,
		"timer": float(arena.timeSeconds),
		"elapsed": 0.0,
		"winner": -1,
		"success": false,
		"reason": "",
		"events": [],
		"reported": false,
		"difficulty": str(context.get("difficulty", "normal")),
		"physicsAccumulator": 0.0,
	}, true)
	_add_event({"type": "round_start", "x": 0.5, "y": 0.5})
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
		fighter.targetX = float(fighter.get("x", 0.5))
		fighter.targetY = float(fighter.get("y", 0.5))
		fighter.vx = 0.0
		fighter.vy = 0.0
		fighter.charging = false
		fighter.charge = 0.0
		fighters[index] = fighter
	state.fighters = fighters


func handle_input(action: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "message": "这一局已经结束了"}
	var seat := clampi(int(action.get("seat", 0)), 0, maxi(0, players_count() - 1))
	var fighters_value: Variant = state.get("fighters", [])
	if not fighters_value is Array or seat >= fighters_value.size():
		return {"ok": false, "message": "找不到这名小武者"}
	match str(action.get("type", "")):
		"steer":
			var fighters: Array = fighters_value
			var fighter: Dictionary = fighters[seat]
			fighter.targetX = clampf(float(action.get("x", 0.5)), 0.08, 0.92)
			fighter.targetY = clampf(float(action.get("y", 0.5)), 0.08, 0.92)
			fighters[seat] = fighter
			state.fighters = fighters
			return {"ok": true, "seat": seat}
		"charge":
			var fighters: Array = fighters_value
			var fighter: Dictionary = fighters[seat]
			if float(fighter.cooldown) > 0.0 or float(fighter.swing) > 0.0:
				return {"ok": false, "message": "旋刃还没准备好"}
			fighter.charging = true
			fighter.charge = 0.12
			fighters[seat] = fighter
			state.fighters = fighters
			return {"ok": true, "seat": seat, "charging": true}
		"release", "strike":
			return _release(seat)
		"cancel":
			var fighters: Array = fighters_value
			var fighter: Dictionary = fighters[seat]
			fighter.charging = false
			fighter.charge = 0.0
			fighters[seat] = fighter
			state.fighters = fighters
			return {"ok": true, "seat": seat}
	return {"ok": false, "message": "拖动小武者，按住旋刃蓄力"}


func _release(seat: int) -> Dictionary:
	var fighters: Array = state.fighters
	var fighter: Dictionary = fighters[seat]
	if float(fighter.cooldown) > 0.0 or float(fighter.swing) > 0.0:
		return {"ok": false, "message": "旋刃正在回气"}
	var strength := clampf(float(fighter.charge), 0.22, 1.0) if bool(fighter.charging) else 0.28
	fighter.charging = false
	fighter.charge = 0.0
	fighter.swing = 0.22 + strength * 0.18
	fighter.swingStrength = strength
	fighter.cooldown = 0.28 + strength * 0.42
	fighters[seat] = fighter
	state.fighters = fighters
	_add_event({"type": "swing", "seat": seat, "x": fighter.x, "y": fighter.y, "strength": strength})
	_resolve_swing(seat)
	return {"ok": true, "seat": seat, "strength": strength}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing":
		return false
	var frame := clampf(delta, 0.0, 0.2)
	_accumulator += frame
	var steps := mini(14, int(floor(_accumulator * 120.0 + 0.00001)))
	_accumulator = maxf(0.0, _accumulator - float(steps) / 120.0)
	for _step in steps:
		_simulate(1.0 / 120.0)
		if str(state.get("phase", "")) != "playing":
			break
	return steps > 0


func _simulate(delta: float) -> void:
	state.elapsed = float(state.elapsed) + delta
	state.timer = maxf(0.0, float(state.timer) - delta)
	var fighters: Array = state.fighters
	for index in fighters.size():
		var fighter: Dictionary = fighters[index]
		var position := Vector2(float(fighter.x), float(fighter.y))
		var target := Vector2(float(fighter.targetX), float(fighter.targetY))
		var movement := target - position
		if movement.length_squared() > 0.00005:
			var direction := movement.normalized()
			var travel := minf(movement.length(), float(state.arena.moveSpeed) * delta)
			position += direction * travel
			fighter.facingX = direction.x
			fighter.facingY = direction.y
		var offset := position - ARENA_CENTER
		if offset.length() > ARENA_RADIUS:
			position = ARENA_CENTER + offset.normalized() * ARENA_RADIUS
			fighter.targetX = position.x
			fighter.targetY = position.y
		fighter.x = position.x
		fighter.y = position.y
		if bool(fighter.charging):
			fighter.charge = minf(1.0, float(fighter.charge) + delta * 1.35)
		fighter.swing = maxf(0.0, float(fighter.swing) - delta)
		fighter.cooldown = maxf(0.0, float(fighter.cooldown) - delta)
		fighter.invulnerable = maxf(0.0, float(fighter.invulnerable) - delta)
		if float(fighter.swing) <= 0.0:
			fighter.swingStrength = 0.0
		fighters[index] = fighter
	state.fighters = fighters
	if players_count() == 1:
		_move_dummies()
	if float(state.timer) <= 0.0:
		_finish_by_time()


func _move_dummies() -> void:
	var dummies: Array = state.dummies
	for index in dummies.size():
		var dummy: Dictionary = dummies[index]
		if int(dummy.hp) <= 0:
			continue
		var angle := float(dummy.phase) + float(state.elapsed) * float(dummy.speed)
		var orbit := float(dummy.orbit)
		dummy.currentX = clampf(float(dummy.x) + cos(angle) * orbit, 0.08, 0.92)
		dummy.currentY = clampf(float(dummy.y) + sin(angle * 1.23) * orbit, 0.08, 0.92)
		dummies[index] = dummy
	state.dummies = dummies


func _resolve_swing(seat: int) -> void:
	var fighters: Array = state.fighters
	var fighter: Dictionary = fighters[seat]
	var origin := Vector2(float(fighter.x), float(fighter.y))
	var facing := Vector2(float(fighter.facingX), float(fighter.facingY))
	if facing.length_squared() <= 0.001:
		facing = Vector2.UP
	facing = facing.normalized()
	var reach := 0.105 + float(fighter.swingStrength) * 0.085
	var strike_center := origin + facing * reach
	if players_count() == 1:
		var dummies: Array = state.dummies
		var hit_count := 0
		for index in dummies.size():
			var dummy: Dictionary = dummies[index]
			if int(dummy.hp) <= 0:
				continue
			var point := Vector2(float(dummy.currentX), float(dummy.currentY))
			if point.distance_to(strike_center) <= 0.095 + float(fighter.swingStrength) * 0.025:
				dummy.hp = maxi(0, int(dummy.hp) - 1)
				dummy.hitFlash = 0.22
				dummies[index] = dummy
				hit_count += 1
				_add_event({"type": "hit", "seat": seat, "x": point.x, "y": point.y, "strength": fighter.swingStrength, "remaining": int(dummy.hp)})
				if int(dummy.hp) <= 0:
					_add_event({"type": "break", "x": point.x, "y": point.y})
		state.dummies = dummies
		if hit_count > 0:
			state.combo = int(state.combo) + hit_count
			state.maxCombo = maxi(int(state.maxCombo), int(state.combo))
			state.hits = int(state.hits) + hit_count
			state.score = int(state.score) + hit_count * (80 + int(fighter.swingStrength * 60)) + maxi(0, int(state.combo) - 1) * 15
		else:
			state.combo = 0
		var alive := false
		for raw in dummies:
			if int(raw.get("hp", 0)) > 0:
				alive = true
				break
		if not alive:
			state.phase = "finished"
			state.success = true
			state.winner = 0
			state.reason = "所有木桩都被旋刃点亮啦"
			_add_event({"type": "complete", "x": 0.5, "y": 0.5})
		return
	var target_seat := 1 - seat
	var target_fighter: Dictionary = fighters[target_seat]
	if float(target_fighter.invulnerable) > 0.0 or int(target_fighter.hp) <= 0:
		return
	var target_point := Vector2(float(target_fighter.x), float(target_fighter.y))
	if target_point.distance_to(strike_center) > 0.12 + float(fighter.swingStrength) * 0.03:
		return
	target_fighter.hp = maxi(0, int(target_fighter.hp) - 1)
	target_fighter.invulnerable = 0.48
	var knockback := (target_point - origin).normalized() * (0.06 + float(fighter.swingStrength) * 0.07)
	target_fighter.x = clampf(float(target_fighter.x) + knockback.x, 0.08, 0.92)
	target_fighter.y = clampf(float(target_fighter.y) + knockback.y, 0.08, 0.92)
	fighters[target_seat] = target_fighter
	fighter.hits = int(fighter.hits) + 1
	fighters[seat] = fighter
	state.fighters = fighters
	state.score = int(state.score) + 100
	_add_event({"type": "hit", "seat": seat, "x": target_point.x, "y": target_point.y, "strength": fighter.swingStrength, "remaining": int(target_fighter.hp)})
	if int(target_fighter.hp) <= 0:
		state.phase = "finished"
		state.success = true
		state.winner = seat
		state.reason = "%s 的旋刃先击中了对手" % _player_name(seat)
		_add_event({"type": "complete", "x": target_point.x, "y": target_point.y})


func _finish_by_time() -> void:
	if players_count() == 1:
		state.success = false
		state.reason = "时间到，木桩还没有全部点亮"
		state.phase = "finished"
		return
	var fighters: Array = state.fighters
	var first := int(fighters[0].hp)
	var second := int(fighters[1].hp)
	if first == second:
		var first_hits := int(fighters[0].hits)
		var second_hits := int(fighters[1].hits)
		state.winner = 0 if first_hits > second_hits else 1 if second_hits > first_hits else -1
	else:
		state.winner = 0 if first > second else 1
	state.success = int(state.winner) >= 0
	state.reason = "时间到，%s" % ("双方打成平手" if int(state.winner) < 0 else "%s 剩余体力更多" % _player_name(int(state.winner)))
	state.phase = "finished"


func _player_name(seat: int) -> String:
	var players_value: Variant = state.get("players", [])
	if players_value is Array and seat >= 0 and seat < players_value.size():
		return str(players_value[seat].get("name", "玩家一" if seat == 0 else "玩家二"))
	return "玩家一" if seat == 0 else "玩家二"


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
		"hits": int(state.get("hits", 0)),
		"maxCombo": int(state.get("maxCombo", 0)),
		"fighters": state.get("fighters", []).duplicate(true),
		"dummies": state.get("dummies", []).duplicate(true),
	}


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value.spinDojoVersion = VERSION
	value.physicsAccumulator = _accumulator
	value.events = []
	return value


func restore(value: Dictionary) -> bool:
	if int(value.get("spinDojoVersion", 0)) != VERSION or not super.restore(value):
		return false
	if not value.get("fighters") is Array or value.fighters.is_empty() or value.fighters.size() > 2:
		return false
	if not value.get("arena") is Dictionary:
		return false
	_accumulator = clampf(float(value.get("physicsAccumulator", 0.0)), 0.0, 0.3)
	state.events = value.get("events", []) if value.get("events") is Array else []
	state.phase = str(state.get("phase", "playing"))
	state.timer = maxf(0.0, float(state.get("timer", 0.0)))
	return state.phase in ["playing", "finished"]


func _select_arena(difficulty: String) -> Dictionary:
	if _arenas.is_empty():
		return {}
	for raw in _arenas:
		if raw is Dictionary and str(raw.get("band", "normal")) == difficulty:
			return raw.duplicate(true)
	return _arenas[0].duplicate(true)
