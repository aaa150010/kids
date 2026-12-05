class_name SpinDojoRules
extends GameSession

const VERSION := 2
const MODE := "classic"
const MAX_EVENTS := 48
const ARENA_CENTER := Vector2(0.5, 0.5)
const ARENA_RADIUS := 0.40
const STEP := 1.0 / 120.0
const WINDUP := 0.18
const ACTIVE := 0.18
const RECOVERY := 0.28
const ATTACK_RANGE := 0.17

var _accumulator := 0.0
var _arenas: Array = []


static func validate_catalog(value: Variant) -> Dictionary:
	var issues: Array[String] = []
	if not value is Dictionary:
		return {"ok": false, "issues": ["spin_dojo.json 必须是对象"], "arenas": []}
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
		for raw_dummy in arena.get("dummies", []):
			if not raw_dummy is Dictionary:
				continue
			dummies.append({"x": clampf(float(raw_dummy.get("x", 0.5)), 0.12, 0.88), "y": clampf(float(raw_dummy.get("y", 0.5)), 0.12, 0.88), "orbit": clampf(float(raw_dummy.get("orbit", 0.02)), 0.0, 0.12), "phase": float(raw_dummy.get("phase", 0.0)), "speed": clampf(float(raw_dummy.get("speed", 0.8)), 0.1, 2.5), "hp": clampi(int(raw_dummy.get("hp", 2)), 1, 5)})
		if dummies.is_empty():
			issues.append("%s 至少需要一个固定木桩" % identifier)
		arenas.append({
			"id": identifier, "title": str(arena.get("title", "旋转小武场")), "band": str(arena.get("band", "normal")),
			"timeSeconds": clampf(float(arena.get("timeSeconds", 55.0)), 20.0, 120.0), "maxHp": clampi(int(arena.get("maxHp", 3)), 2, 5),
			"moveSpeed": clampf(float(arena.get("moveSpeed", 0.27)), 0.16, 0.45), "dummies": dummies,
			"cpuSkill": clampf(float(arena.get("cpuSkill", 0.70)), 0.3, 1.0),
			"knockback": clampf(float(arena.get("knockback", 0.10)), 0.06, 0.16),
		})
	return {"ok": issues.is_empty(), "issues": issues, "arenas": arenas}


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var validation := validate_catalog(context.get("content", {}))
	_arenas = validation.get("arenas", []) if validation.get("arenas") is Array else []
	var difficulty := str(context.get("difficulty", "normal"))
	var arena := _select_arena(difficulty)
	_accumulator = 0.0
	if arena.is_empty() or players_count() < 1 or players_count() > 2:
		state.merge({"spinDojoVersion": VERSION, "gameId": "spin_dojo", "modeId": MODE, "phase": "empty", "reason": "旋转武场内容没有准备好", "events": []}, true)
		return state
	var fighters: Array = []
	for seat in 2:
		fighters.append(_fighter(seat, int(arena.maxHp)))
	var dummies: Array = []
	for index in arena.dummies.size():
		var dummy: Dictionary = arena.dummies[index].duplicate(true)
		dummy.index = index
		dummy.currentX = dummy.x
		dummy.currentY = dummy.y
		dummy.maxHp = int(dummy.hp)
		dummies.append(dummy)
	state.merge({
		"spinDojoVersion": VERSION, "gameId": "spin_dojo", "modeId": MODE, "phase": "playing", "arena": arena,
		"fighters": fighters, "dummies": dummies, "score": 0, "hits": 0, "maxCombo": 0, "combo": 0,
		"timer": float(arena.timeSeconds), "elapsed": 0.0, "winner": -1, "success": false, "reason": "",
		"events": [], "reported": false, "difficulty": difficulty, "physicsAccumulator": 0.0,
	}, true)
	_add_event({"type": "round_start", "x": 0.5, "y": 0.5})
	return state


func _fighter(seat: int, hp: int) -> Dictionary:
	return {
		"seat": seat, "x": 0.34 if seat == 0 else 0.66, "y": 0.68 if seat == 0 else 0.32,
		"targetX": 0.34 if seat == 0 else 0.66, "targetY": 0.68 if seat == 0 else 0.32,
		"vx": 0.0, "vy": 0.0, "facingX": 0.0, "facingY": -1.0,
		"hp": hp, "charge": 0.0, "charging": false, "swing": 0.0, "swingStrength": 0.0, "cooldown": 0.0,
		"attackPhase": "idle", "attackElapsed": 0.0, "attackAngle": -PI * 0.5, "attackHit": [], "previousBlade": Vector2.ZERO,
		"guarding": false, "guardAngle": -PI * 0.5, "stun": 0.0, "invulnerable": 0.0, "hits": 0, "blocks": 0,
		"cpu": players_count() == 1 and seat == 1, "cpuThink": 0.0, "cpuDecision": "approach",
	}


func players_count() -> int:
	var value: Variant = state.get("players", [])
	return value.size() if value is Array else 0


func is_cpu(seat: int) -> bool:
	var fighters: Array = state.get("fighters", [])
	return seat >= 0 and seat < fighters.size() and bool(fighters[seat].get("cpu", false))


func cancel_inputs() -> void:
	var fighters: Array = state.get("fighters", [])
	for index in fighters.size():
		var fighter: Dictionary = fighters[index]
		fighter.targetX = float(fighter.get("x", 0.5))
		fighter.targetY = float(fighter.get("y", 0.5))
		fighter.vx = 0.0
		fighter.vy = 0.0
		fighter.charging = false
		fighter.charge = 0.0
		fighter.guarding = false
		fighters[index] = fighter
	state.fighters = fighters


func handle_input(action: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "message": "这一局已经结束了"}
	var seat := clampi(int(action.get("seat", 0)), 0, maxi(0, players_count() - 1))
	var fighters: Array = state.get("fighters", [])
	if seat >= fighters.size() or is_cpu(seat):
		return {"ok": false, "message": "这位小武者由电脑操作"}
	var fighter: Dictionary = fighters[seat]
	match str(action.get("type", "")):
		"steer":
			fighter.targetX = clampf(float(action.get("x", 0.5)), 0.08, 0.92)
			fighter.targetY = clampf(float(action.get("y", 0.5)), 0.08, 0.92)
			if str(fighter.get("attackPhase", "idle")) == "idle" and float(fighter.get("stun", 0.0)) <= 0.0:
				var direction := Vector2(float(fighter.targetX) - float(fighter.x), float(fighter.targetY) - float(fighter.y))
				if direction.length_squared() > 0.0001:
					fighter.facingX = direction.normalized().x
					fighter.facingY = direction.normalized().y
		"charge":
			if float(fighter.cooldown) > 0.0 or str(fighter.get("attackPhase", "idle")) != "idle" or float(fighter.stun) > 0.0:
				return {"ok": false, "message": "旋刃还没准备好"}
			fighter.charging = true
			fighter.guarding = false
			fighter.charge = 0.12
		"release", "strike":
			return _release(seat)
		"guard":
			if str(fighter.get("attackPhase", "idle")) != "idle" or float(fighter.stun) > 0.0:
				return {"ok": false, "message": "攻击中不能格挡"}
			fighter.guarding = bool(action.get("active", true))
			fighter.charging = false
			if fighter.guarding:
				fighter.guardAngle = Vector2(float(fighter.facingX), float(fighter.facingY)).angle()
		"cancel":
			fighter.charging = false
			fighter.charge = 0.0
			fighter.guarding = false
		_:
			return {"ok": false, "message": "拖动移动，按住旋刃蓄力，或用格挡保护自己"}
	fighters[seat] = fighter
	state.fighters = fighters
	return {"ok": true, "seat": seat}


func _release(seat: int) -> Dictionary:
	var fighters: Array = state.fighters
	var fighter: Dictionary = fighters[seat]
	if float(fighter.cooldown) > 0.0 or str(fighter.get("attackPhase", "idle")) != "idle":
		return {"ok": false, "message": "旋刃正在回气"}
	var strength := clampf(float(fighter.charge), 0.22, 1.0) if bool(fighter.charging) else 0.28
	fighter.charging = false
	fighter.charge = 0.0
	fighter.attackPhase = "windup"
	fighter.attackElapsed = 0.0
	fighter.attackAngle = Vector2(float(fighter.facingX), float(fighter.facingY)).angle()
	fighter.attackHit = []
	fighter.swingStrength = strength
	fighter.swing = WINDUP + ACTIVE + RECOVERY
	fighter.cooldown = WINDUP + ACTIVE + RECOVERY + 0.18
	fighter.previousBlade = _blade_tip(fighter, fighter.attackAngle)
	fighters[seat] = fighter
	state.fighters = fighters
	_add_event({"type": "windup", "seat": seat, "x": fighter.x, "y": fighter.y, "strength": strength, "angle": fighter.attackAngle})
	return {"ok": true, "seat": seat, "strength": strength}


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
	state.timer = maxf(0.0, float(state.timer) - delta)
	_move_dummies()
	var fighters: Array = state.fighters
	for index in fighters.size():
		if bool(fighters[index].get("cpu", false)):
			_think_cpu(index, delta)
		_update_fighter(index, delta)
	for index in fighters.size():
		if str(fighters[index].get("attackPhase", "idle")) == "active":
			_resolve_active_attack(index, delta)
	_check_fighter_contact()
	if float(state.timer) <= 0.0:
		_finish_by_time()


func _update_fighter(index: int, delta: float) -> void:
	var fighters: Array = state.fighters
	var fighter: Dictionary = fighters[index]
	var phase := str(fighter.get("attackPhase", "idle"))
	var movement_scale := 0.45 if bool(fighter.get("charging", false)) else 0.30 if bool(fighter.get("guarding", false)) else 0.0 if float(fighter.stun) > 0.0 else 1.0
	if phase in ["windup", "active"]:
		movement_scale *= 0.24
	elif phase == "recovery":
		movement_scale *= 0.48
	var position := Vector2(float(fighter.x), float(fighter.y))
	var direction := Vector2(float(fighter.targetX), float(fighter.targetY)) - position
	if direction.length_squared() > 0.00005 and movement_scale > 0.0:
		position += direction.normalized() * minf(direction.length(), float(state.arena.moveSpeed) * movement_scale * delta)
	var offset := position - ARENA_CENTER
	if offset.length() > ARENA_RADIUS:
		position = ARENA_CENTER + offset.normalized() * ARENA_RADIUS
	fighter.x = position.x
	fighter.y = position.y
	if bool(fighter.charging):
		fighter.charge = minf(1.0, float(fighter.charge) + delta * 1.35)
	fighter.cooldown = maxf(0.0, float(fighter.cooldown) - delta)
	fighter.invulnerable = maxf(0.0, float(fighter.invulnerable) - delta)
	fighter.stun = maxf(0.0, float(fighter.stun) - delta)
	fighter.swing = maxf(0.0, float(fighter.swing) - delta)
	if phase != "idle":
		fighter.attackElapsed = float(fighter.attackElapsed) + delta
		if phase == "windup" and float(fighter.attackElapsed) >= WINDUP:
			fighter.attackPhase = "active"
			fighter.attackElapsed -= WINDUP
			fighter.previousBlade = _blade_tip(fighter, float(fighter.attackAngle) - 0.64)
			_add_event({"type": "swing", "seat": index, "x": fighter.x, "y": fighter.y, "strength": fighter.swingStrength})
		elif phase == "active" and float(fighter.attackElapsed) >= ACTIVE:
			fighter.attackPhase = "recovery"
			fighter.attackElapsed -= ACTIVE
		elif phase == "recovery" and float(fighter.attackElapsed) >= RECOVERY:
			fighter.attackPhase = "idle"
			fighter.attackElapsed = 0.0
			fighter.swingStrength = 0.0
			fighter.attackHit = []
	fighters[index] = fighter
	state.fighters = fighters


func _blade_tip(fighter: Dictionary, angle: float) -> Vector2:
	var reach := ATTACK_RANGE + float(fighter.get("swingStrength", 0.0)) * 0.055
	return Vector2(float(fighter.x), float(fighter.y)) + Vector2.from_angle(angle) * reach


func _blade_segment(fighter: Dictionary, delta: float) -> Array[Vector2]:
	var start_angle := float(fighter.get("attackAngle", 0.0)) - 0.64
	var progress := clampf(float(fighter.get("attackElapsed", 0.0)) / ACTIVE, 0.0, 1.0)
	var angle := start_angle + progress * 1.48
	return [Vector2(float(fighter.x), float(fighter.y)) + Vector2.from_angle(angle) * 0.07, _blade_tip(fighter, angle)]


func _resolve_active_attack(seat: int, delta: float) -> void:
	var fighters: Array = state.fighters
	var fighter: Dictionary = fighters[seat]
	var segment := _blade_segment(fighter, delta)
	var center := (segment[0] + segment[1]) * 0.5
	var radius := (segment[0].distance_to(segment[1])) * 0.5 + 0.035
	if players_count() == 1:
		var dummies: Array = state.dummies
		for index in dummies.size():
			var dummy: Dictionary = dummies[index]
			if int(dummy.hp) <= 0 or dummy.index in fighter.attackHit:
				continue
			var point := Vector2(float(dummy.currentX), float(dummy.currentY))
			if point.distance_to(center) <= radius:
				fighter.attackHit.append(dummy.index)
				dummy.hp = maxi(0, int(dummy.hp) - 1)
				dummy.hitFlash = 0.22
				dummies[index] = dummy
				state.hits = int(state.hits) + 1
				state.combo = int(state.combo) + 1
				state.maxCombo = maxi(int(state.maxCombo), int(state.combo))
				state.score = int(state.score) + 80 + int(float(fighter.swingStrength) * 60) + int(state.combo) * 5
				_add_event({"type": "hit", "seat": seat, "x": point.x, "y": point.y, "strength": fighter.swingStrength, "remaining": int(dummy.hp)})
				if int(dummy.hp) <= 0:
					_add_event({"type": "break", "x": point.x, "y": point.y})
		state.dummies = dummies
		fighters[seat] = fighter
		state.fighters = fighters
		if not dummies.any(func(dummy): return int(dummy.get("hp", 0)) > 0):
			state.phase = "finished"
			state.success = true
			state.winner = 0
			state.reason = "所有木桩都被旋刃点亮啦"
			_add_event({"type": "complete", "x": 0.5, "y": 0.5})
		return
	var target_seat := 1 - seat
	var target: Dictionary = fighters[target_seat]
	if target_seat in fighter.attackHit or float(target.invulnerable) > 0.0 or int(target.hp) <= 0:
		return
	var target_point := Vector2(float(target.x), float(target.y))
	if target_point.distance_to(center) > radius + 0.035:
		return
	fighter.attackHit.append(target_seat)
	var incoming := (Vector2(float(fighter.x), float(fighter.y)) - target_point).normalized()
	var guarded := bool(target.guarding) and absf(angle_difference(float(target.guardAngle), incoming.angle())) < 0.82
	if guarded:
		target.blocks = int(target.blocks) + 1
		fighter.stun = 0.38
		fighter.attackPhase = "recovery"
		fighter.attackElapsed = 0.0
		_add_event({"type": "block", "seat": target_seat, "x": target_point.x, "y": target_point.y, "strength": fighter.swingStrength})
	else:
		target.hp = maxi(0, int(target.hp) - 1)
		target.invulnerable = 0.44
		target.stun = 0.20
		target.charging = false
		var knockback := (target_point - Vector2(float(fighter.x), float(fighter.y))).normalized() * float(state.arena.get("knockback", 0.10))
		target.x = clampf(float(target.x) + knockback.x, 0.08, 0.92)
		target.y = clampf(float(target.y) + knockback.y, 0.08, 0.92)
		fighter.hits = int(fighter.hits) + 1
		state.score = int(state.score) + 100
		_add_event({"type": "hit", "seat": seat, "x": target_point.x, "y": target_point.y, "strength": fighter.swingStrength, "remaining": int(target.hp)})
	fighters[seat] = fighter
	fighters[target_seat] = target
	state.fighters = fighters
	if int(target.hp) <= 0:
		state.phase = "finished"
		state.success = true
		state.winner = seat
		state.reason = "%s 的旋刃先击中了对手" % _player_name(seat)
		_add_event({"type": "complete", "x": target_point.x, "y": target_point.y})


func _think_cpu(seat: int, delta: float) -> void:
	var fighters: Array = state.fighters
	var cpu: Dictionary = fighters[seat]
	var target: Dictionary = fighters[0]
	var cpu_point := Vector2(float(cpu.x), float(cpu.y))
	var target_point := Vector2(float(target.x), float(target.y))
	var distance := cpu_point.distance_to(target_point)
	var skill := float(state.arena.get("cpuSkill", 0.7))
	cpu.cpuThink = float(cpu.get("cpuThink", 0.0)) - delta
	if str(cpu.get("attackPhase", "idle")) != "idle" or float(cpu.stun) > 0.0:
		return
	if str(target.get("attackPhase", "")) == "windup" and distance < 0.28:
		cpu.guarding = true
		cpu.charging = false
		cpu.guardAngle = (cpu_point - target_point).angle()
		cpu.targetX = cpu.x
		cpu.targetY = cpu.y
		fighters[seat] = cpu
		state.fighters = fighters
		return
	if bool(cpu.guarding) and str(target.get("attackPhase", "idle")) in ["active", "recovery"]:
		return
	cpu.guarding = false
	if cpu.cpuThink <= 0.0:
		cpu.cpuThink = lerpf(0.34, 0.15, skill)
		cpu.cpuDecision = "attack" if distance < 0.22 else "approach"
	var destination := target_point
	if str(cpu.cpuDecision) == "attack":
		var approach := (target_point - cpu_point).normalized()
		destination = target_point - approach * ATTACK_RANGE * 0.82
	cpu.targetX = destination.x
	cpu.targetY = destination.y
	var facing := (target_point - cpu_point).normalized()
	cpu.facingX = facing.x
	cpu.facingY = facing.y
	if str(cpu.cpuDecision) == "attack" and float(cpu.cooldown) <= 0.0 and not bool(cpu.charging):
		cpu.charging = true
		cpu.charge = 0.12
	if bool(cpu.charging) and float(cpu.charge) >= 0.28 + (1.0 - skill) * 0.25:
		fighters[seat] = cpu
		state.fighters = fighters
		_release(seat)
	else:
		fighters[seat] = cpu
		state.fighters = fighters


func _check_fighter_contact() -> void:
	var fighters: Array = state.fighters
	if fighters.size() < 2:
		return
	var offset := Vector2(float(fighters[1].x) - float(fighters[0].x), float(fighters[1].y) - float(fighters[0].y))
	if offset.length() < 0.075 and offset.length_squared() > 0.000001:
		var shift := offset.normalized() * (0.075 - offset.length()) * 0.5
		fighters[0].x = float(fighters[0].x) - shift.x
		fighters[0].y = float(fighters[0].y) - shift.y
		fighters[1].x = float(fighters[1].x) + shift.x
		fighters[1].y = float(fighters[1].y) + shift.y
		state.fighters = fighters


func _move_dummies() -> void:
	var dummies: Array = state.dummies
	for index in dummies.size():
		var dummy: Dictionary = dummies[index]
		if int(dummy.hp) <= 0:
			continue
		var angle := float(dummy.phase) + float(state.elapsed) * float(dummy.speed)
		dummy.currentX = clampf(float(dummy.x) + cos(angle) * float(dummy.orbit), 0.08, 0.92)
		dummy.currentY = clampf(float(dummy.y) + sin(angle * 1.23) * float(dummy.orbit), 0.08, 0.92)
		dummies[index] = dummy
	state.dummies = dummies


func _finish_by_time() -> void:
	if players_count() == 1:
		state.success = false
		state.reason = "时间到，木桩还没有全部点亮"
		state.phase = "finished"
		return
	var fighters: Array = state.fighters
	var first := int(fighters[0].hp)
	var second := int(fighters[1].hp)
	state.winner = -1 if first == second else 0 if first > second else 1
	state.success = int(state.winner) >= 0
	state.reason = "时间到，%s" % ("双方打成平手" if int(state.winner) < 0 else "%s 剩余体力更多" % _player_name(int(state.winner)))
	state.phase = "finished"


func _player_name(seat: int) -> String:
	var players_value: Variant = state.get("players", [])
	if players_value is Array and seat >= 0 and seat < players_value.size():
		return str(players_value[seat].get("name", "玩家一" if seat == 0 else "玩家二"))
	return "武场练习伙伴" if is_cpu(seat) else ("玩家一" if seat == 0 else "玩家二")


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
	return {"winner": int(state.get("winner", -1)), "success": bool(state.get("success", false)), "reason": str(state.get("reason", "")), "score": int(state.get("score", 0)), "hits": int(state.get("hits", 0)), "maxCombo": int(state.get("maxCombo", 0)), "fighters": state.get("fighters", []).duplicate(true), "dummies": state.get("dummies", []).duplicate(true)}


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value.spinDojoVersion = VERSION
	value.physicsAccumulator = _accumulator
	value.events = []
	return value


func restore(value: Dictionary) -> bool:
	if int(value.get("spinDojoVersion", 0)) != VERSION or not super.restore(value):
		return false
	if not value.get("fighters") is Array or value.fighters.is_empty() or value.fighters.size() > 2 or not value.get("arena") is Dictionary:
		return false
	_accumulator = clampf(float(value.get("physicsAccumulator", 0.0)), 0.0, 0.3)
	state.events = []
	return str(state.get("phase", "playing")) in ["playing", "finished"]


func _select_arena(difficulty: String) -> Dictionary:
	if _arenas.is_empty():
		return {}
	for raw in _arenas:
		if raw is Dictionary and str(raw.get("band", "normal")) == difficulty:
			return raw.duplicate(true)
	return _arenas[0].duplicate(true)
