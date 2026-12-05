class_name RopeCandyRules
extends GameSession

const VERSION := 3
const MODE := "arcade"
const GRAVITY := 1.18
const MAX_HEARTS := 3
const EVENT_LIMIT := 36
const STEP := 1.0 / 120.0
const CANDY_RADIUS := 0.026
const MAX_SPEED := 2.5
const CONSTRAINT_ITERATIONS := 6

var config: Dictionary = {}
var templates: Array = []
var _accumulator := 0.0


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var content_value: Variant = context.get("content", {})
	var content: Dictionary = content_value if content_value is Dictionary else {}
	var mode_id := str(context.get("modeId", MODE))
	if mode_id not in ["arcade", "adventure"]:
		mode_id = MODE
	config = _make_config(content, str(context.get("difficulty", "normal")))
	templates = _levels_for(content, mode_id)
	var selected := clampi(int(context.get("levelId", 1)), 1, maxi(1, templates.size()))
	state.merge({
		"ropeCandyVersion": VERSION,
		"gameId": "rope_candy",
		"modeId": mode_id,
		"phase": "ready",
		"candy": {"x": 0.50, "y": 0.38, "vx": 0.0, "vy": 0.0, "radius": CANDY_RADIUS},
		"ropes": [],
		"stars": [],
		"mechanisms": [],
		"goal": {"x": 0.50, "y": 0.88, "width": 0.20},
		"room": 1,
		"levelId": selected,
		"levelCount": templates.size(),
		"score": 0,
		"elapsed": 0.0,
		"levelElapsed": 0.0,
		"hearts": MAX_HEARTS,
		"starsCollected": 0,
		"roomsCleared": 0,
		"levelStars": 0,
		"levelAttempts": 0,
		"combo": 0,
		"maxCombo": 0,
		"gravity": float(config.get("gravity", GRAVITY)),
		"difficulty": str(context.get("difficulty", "normal")),
		"config": config,
		"templates": templates.duplicate(true),
		"reason": "",
		"reported": false,
		"winner": -1,
		"events": [],
		"windTimer": 0.0,
		"windDirection": 0,
		"slowTimer": 0.0,
		"magnetTimer": 0.0,
		"bubbleId": -1,
		"shieldActive": true,
		"shieldsUsed": 0,
	}, true)
	_start_room(selected)
	_sync_rng_state()
	return state


func handle_input(action: Dictionary) -> Dictionary:
	match str(action.get("type", "")):
		"start":
			return start_run()
		"cut":
			return cut_rope(int(action.get("index", -1)))
		"pop_bubble":
			return pop_bubble()
		"activate":
			return activate_mechanism(str(action.get("id", "")))
		"restart_room":
			return restart_room()
	return {"ok": false, "changed": false, "message": "划过绳子剪断它，气泡和风扇也可以点一点"}


func start_run() -> Dictionary:
	if str(state.get("phase", "")) not in ["ready", "failed"]:
		return {"ok": false, "changed": false, "message": "这一局已经开始啦"}
	if str(state.get("phase", "")) == "failed":
		return restart_room()
	state.phase = "playing"
	state.windTimer = float(state.get("windDuration", 0.0))
	_add_event({"type": "start"})
	return {"ok": true, "changed": true, "started": true}


func cut_rope(index: int) -> Dictionary:
	if str(state.get("phase", "")) not in ["ready", "playing"]:
		return {"ok": false, "changed": false, "message": "先重新挑战这一关吧"}
	var ropes: Array = state.get("ropes", []).duplicate(true)
	if index < 0 or index >= ropes.size() or not ropes[index] is Dictionary:
		return {"ok": false, "changed": false, "message": "这根绳子已经不在啦"}
	var rope: Dictionary = ropes[index]
	if bool(rope.get("cut", false)):
		return {"ok": false, "changed": false, "message": "这根绳子已经剪断啦"}
	if str(state.phase) == "ready":
		start_run()
	rope.cut = true
	ropes[index] = rope
	state.ropes = ropes
	_add_event({"type": "cut", "index": index})
	if str(rope.get("kind", "")) == "power":
		var power := str(rope.get("power", "magnet"))
		var timer_key := "slowTimer" if power == "slow" else "magnetTimer"
		state[timer_key] = maxf(float(state.get(timer_key, 0.0)), float(rope.get("powerSeconds", 6.0)))
		_add_event({"type": "power", "kind": power})
	return {"ok": true, "changed": true, "index": index}


func activate_mechanism(identifier: String) -> Dictionary:
	if str(state.get("phase", "")) not in ["ready", "playing"]:
		return {"ok": false, "changed": false}
	var mechanisms: Array = state.get("mechanisms", [])
	for index in mechanisms.size():
		var mechanism: Dictionary = mechanisms[index]
		if str(mechanism.get("id", "")) != identifier:
			continue
		if str(state.get("phase", "")) == "ready":
			start_run()
		match str(mechanism.get("type", "")):
			"bubble":
				return pop_bubble()
			"fan":
				mechanism.active = not bool(mechanism.get("active", true))
				mechanisms[index] = mechanism
				state.mechanisms = mechanisms
				_add_event({"type": "fan", "direction": float(mechanism.get("direction", 1.0)), "active": mechanism.active, "x": float(mechanism.get("x", 0.5)), "y": float(mechanism.get("y", 0.5))})
			"moving_anchor":
				_add_event({"type": "anchor", "id": identifier})
			_:
				return {"ok": false, "changed": false}
		return {"ok": true, "changed": true, "id": identifier}
	return {"ok": false, "changed": false, "message": "这个机关已经用过啦"}


func pop_bubble() -> Dictionary:
	if str(state.get("phase", "")) not in ["ready", "playing"] or int(state.get("bubbleId", -1)) < 0:
		return {"ok": false, "changed": false, "message": "先让糖果碰到气泡"}
	state.bubbleId = -1
	_add_event({"type": "bubble_pop", "x": state.candy.x, "y": state.candy.y})
	return {"ok": true, "changed": true}


func restart_room() -> Dictionary:
	if str(state.get("modeId", MODE)) == "adventure":
		_start_room(int(state.get("levelId", 1)))
		return {"ok": true, "changed": true, "event": "retry"}
	_lose_heart()
	return {"ok": true, "changed": true, "event": "retry"}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) == "ready":
		state.previewElapsed = float(state.get("previewElapsed", 0.0)) + clampf(delta, 0.0, 0.05)
		_tick_mechanisms()
		return true
	if str(state.get("phase", "")) != "playing" or delta <= 0.0:
		return false
	_accumulator = minf(_accumulator + delta, 0.1)
	var changed := false
	while _accumulator >= STEP and str(state.phase) == "playing":
		_accumulator -= STEP
		_step(STEP)
		changed = true
	return changed


func _step(step: float) -> void:
	state.elapsed = float(state.get("elapsed", 0.0)) + step
	state.levelElapsed = float(state.get("levelElapsed", 0.0)) + step
	state.windTimer = maxf(0.0, float(state.get("windTimer", 0.0)) - step)
	state.slowTimer = maxf(0.0, float(state.get("slowTimer", 0.0)) - step)
	state.magnetTimer = maxf(0.0, float(state.get("magnetTimer", 0.0)) - step)
	_tick_mechanisms()
	var candy: Dictionary = state.candy
	var previous := Vector2(float(candy.x), float(candy.y))
	var velocity := Vector2(float(candy.vx), float(candy.vy))
	var motion_step := step * (0.65 if float(state.slowTimer) > 0.0 else 1.0)
	velocity.y += float(state.get("gravity", GRAVITY)) * motion_step
	if int(state.get("bubbleId", -1)) >= 0:
		velocity.y -= float(state.get("gravity", GRAVITY)) * 1.55 * motion_step
		velocity *= 0.994
		velocity.y = clampf(velocity.y, -0.24, 0.28)
	for mechanism in state.get("mechanisms", []):
		if not mechanism is Dictionary:
			continue
		if str(mechanism.get("type", "")) == "fan" and _fan_contains(mechanism, previous):
			if bool(mechanism.get("active", true)):
				velocity.x += float(mechanism.get("direction", 1.0)) * float(mechanism.get("force", 0.48)) * motion_step
	if float(state.get("windTimer", 0.0)) > 0.0:
		velocity.x += float(state.get("windDirection", 0.0)) * 0.08 * motion_step
	velocity = velocity.limit_length(MAX_SPEED)
	var center := previous + velocity * motion_step
	var motion := _solve_ropes(center, velocity, motion_step)
	for mechanism in state.get("mechanisms", []):
		if not mechanism is Dictionary:
			continue
		match str(mechanism.get("type", "")):
			"bubble":
				var point := Vector2(float(mechanism.get("x", 0.5)), float(mechanism.get("y", 0.5)))
				if not bool(mechanism.get("used", false)) and motion[0].distance_to(point) <= CANDY_RADIUS + float(mechanism.get("radius", 0.07)):
					mechanism.used = true
					state.bubbleId = int(mechanism.get("index", 0))
					_add_event({"type": "bubble", "x": point.x, "y": point.y})
			"bumper":
				motion = _bounce(mechanism, motion)
	center = motion[0]
	velocity = motion[1]
	state.candy = {"x": center.x, "y": center.y, "vx": velocity.x, "vy": velocity.y, "radius": CANDY_RADIUS}
	_collect_stars(previous, center)
	if _in_goal(previous, center):
		_clear_room()
		return
	if center.y > 1.08 or center.x < -0.12 or center.x > 1.12:
		if str(state.get("modeId", MODE)) == "adventure":
			_fail_level("糖果没有落进篮子，再调整切绳时机吧")
		elif bool(state.get("shieldActive", true)):
			state.shieldsUsed = int(state.get("shieldsUsed", 0)) + 1
			_retry_room("shield")
		else:
			_lose_heart()


func _solve_ropes(center: Vector2, velocity: Vector2, step: float) -> Array[Vector2]:
	for iteration in CONSTRAINT_ITERATIONS:
		for raw in state.get("ropes", []):
			if not raw is Dictionary or bool(raw.get("cut", false)):
				continue
			var anchor := _anchor_position(raw)
			var reach := maxf(0.08, float(raw.length))
			var offset := center - anchor
			if offset.length_squared() > reach * reach:
				var normal := offset.normalized()
				center = anchor + normal * reach
				velocity -= normal * maxf(0.0, velocity.dot(normal))
			elif iteration == 0 and str(raw.get("kind", "")) == "elastic":
				var normal := offset.normalized()
				velocity -= normal * (reach - offset.length()) / maxf(0.001, step) * 0.14
	return [center, velocity.limit_length(MAX_SPEED)]


func _tick_mechanisms() -> void:
	var mechanisms: Array = state.get("mechanisms", [])
	for index in mechanisms.size():
		var mechanism: Dictionary = mechanisms[index]
		if str(mechanism.get("type", "")) == "moving_anchor":
			var base := Vector2(float(mechanism.get("baseX", 0.5)), float(mechanism.get("baseY", 0.16)))
			var clock := float(state.get("levelElapsed", 0.0) if str(state.get("phase", "")) == "playing" else state.get("previewElapsed", 0.0))
			var offset := sin(clock * float(mechanism.get("speed", 1.0))) * float(mechanism.get("amplitude", 0.16))
			mechanism.x = base.x + offset
			mechanism.y = base.y
			mechanisms[index] = mechanism
	state.mechanisms = mechanisms


func _anchor_position(rope: Dictionary) -> Vector2:
	var anchor_id := str(rope.get("anchorId", ""))
	for mechanism in state.get("mechanisms", []):
		if mechanism is Dictionary and str(mechanism.get("id", "")) == anchor_id:
			return Vector2(float(mechanism.get("x", rope.ax)), float(mechanism.get("y", rope.ay)))
	return Vector2(float(rope.get("ax", 0.5)), float(rope.get("ay", 0.16)))


func _fan_contains(fan: Dictionary, candy: Vector2) -> bool:
	return Rect2(Vector2(float(fan.get("x", 0.5)), float(fan.get("y", 0.5))), Vector2(float(fan.get("width", 0.2)), float(fan.get("height", 0.5)))).has_point(candy)


func _bounce(bumper: Dictionary, motion: Array[Vector2]) -> Array[Vector2]:
	if float(state.get("levelElapsed", 0.0)) < float(bumper.get("cooldown", 0.0)):
		return motion
	var center := motion[0]
	var velocity := motion[1]
	var bounds := Rect2(Vector2(float(bumper.get("x", 0.5)), float(bumper.get("y", 0.5))), Vector2(float(bumper.get("width", 0.2)), float(bumper.get("height", 0.05))))
	var expanded := bounds.grow(CANDY_RADIUS)
	if not expanded.has_point(center):
		return motion
	if not (velocity.y > 0.0 and center.y <= bounds.position.y + CANDY_RADIUS):
		return motion
	var distances := [absf(center.y - bounds.position.y), absf(bounds.end.y - center.y), absf(center.x - bounds.position.x), absf(bounds.end.x - center.x)]
	var side := distances.find(distances.min())
	var normal := Vector2.UP if side == 0 else Vector2.DOWN if side == 1 else Vector2.LEFT if side == 2 else Vector2.RIGHT
	if velocity.dot(normal) >= 0.0:
		return motion
	if side == 0:
		center.y = bounds.position.y - CANDY_RADIUS
	elif side == 1:
		center.y = bounds.end.y + CANDY_RADIUS
	elif side == 2:
		center.x = bounds.position.x - CANDY_RADIUS
	else:
		center.x = bounds.end.x + CANDY_RADIUS
	velocity = (velocity.bounce(normal) * 0.84 + normal * float(bumper.get("power", 0.64))).limit_length(MAX_SPEED)
	bumper.cooldown = float(state.get("levelElapsed", 0.0)) + 0.20
	_add_event({"type": "bounce", "x": center.x, "y": center.y})
	return [center, velocity]


func result() -> Dictionary:
	return {
		"score": int(state.get("score", 0)),
		"elapsed": float(state.get("elapsed", 0.0)),
		"roomsCleared": int(state.get("roomsCleared", 0)),
		"starsCollected": int(state.get("starsCollected", 0)),
		"maxCombo": int(state.get("maxCombo", 0)),
		"levelId": int(state.get("levelId", 1)),
		"levelStars": int(state.get("levelStars", 0)),
		"levelAttempts": int(state.get("levelAttempts", 0)),
		"completed": str(state.get("phase", "")) == "complete",
		"reason": str(state.get("reason", "糖果掉进花园深处啦")),
	}


func drain_events() -> Array:
	var events: Array = state.get("events", [])
	state.events = []
	return events


func restore(value: Dictionary) -> bool:
	if not super.restore(value):
		return false
	if str(value.get("gameId", "")) != "rope_candy" or str(value.get("modeId", MODE)) not in ["arcade", "adventure"]:
		return _reject_restore()
	if str(value.get("phase", "")) not in ["ready", "playing", "failed", "result", "complete"]:
		return _reject_restore()
	if int(value.get("room", 0)) < 1 or int(value.get("hearts", -1)) > MAX_HEARTS:
		return _reject_restore()
	var saved_events: Variant = state.get("events", [])
	state.events = saved_events if saved_events is Array else []
	var saved_config: Variant = state.get("config", {})
	config = saved_config if saved_config is Dictionary else {}
	var saved_templates: Variant = state.get("templates", [])
	templates = saved_templates if saved_templates is Array else []
	var candy_value: Variant = state.get("candy", null)
	var ropes_value: Variant = state.get("ropes", null)
	var stars_value: Variant = state.get("stars", null)
	var goal_value: Variant = state.get("goal", null)
	if not candy_value is Dictionary or not ropes_value is Array or not stars_value is Array or not goal_value is Dictionary:
		return _reject_restore()
	for key in ["x", "y", "vx", "vy"]:
		if not _finite(candy_value.get(key)):
			return _reject_restore()
	for raw in ropes_value:
		if not raw is Dictionary:
			return _reject_restore()
		var rope: Dictionary = raw
		if not _finite(rope.get("ax")) or not _finite(rope.get("ay")) or not _finite(rope.get("length")):
			return _reject_restore()
		if not _finite(rope.get("powerSeconds", 6.0)):
			return _reject_restore()
	for raw in stars_value:
		if not raw is Dictionary or not _finite(raw.get("x")) or not _finite(raw.get("y")):
			return _reject_restore()
	for raw in state.get("mechanisms", []):
		if not raw is Dictionary or not _finite(raw.get("x")) or not _finite(raw.get("y")):
			return _reject_restore()
	if int(value.get("hearts", 3)) < 0 or int(value.get("shieldsUsed", 0)) < 0:
		return _reject_restore()
	_accumulator = 0.0
	return true


func rope_cut(index: int) -> bool:
	var ropes: Array = state.get("ropes", [])
	return index >= 0 and index < ropes.size() and ropes[index] is Dictionary and bool(ropes[index].get("cut", false))


func anchor_position(rope: Dictionary) -> Vector2:
	return _anchor_position(rope)


func _levels_for(content: Dictionary, mode_id: String) -> Array:
	if mode_id == "adventure" and content.get("levels") is Array:
		return content.get("levels", []).filter(func(value): return value is Dictionary)
	return content.get("rooms", []).filter(func(value): return value is Dictionary) if content.get("rooms") is Array else []


func _start_room(index: int) -> void:
	var room := index
	var template := _template_for(room)
	var anchor_values: Array = template.get("anchors", []) if template.get("anchors") is Array else []
	var ropes: Array = []
	for anchor_index in anchor_values.size():
		var raw: Variant = anchor_values[anchor_index]
		if not raw is Dictionary:
			continue
		var anchor: Dictionary = raw
		ropes.append({
			"id": "r%s-%s" % [room, anchor_index],
			"ax": float(anchor.get("x", 0.5)),
			"ay": float(anchor.get("y", 0.16)),
			"length": float(anchor.get("length", 0.30)),
			"cut": false,
			"kind": str(anchor.get("kind", "rope")),
			"anchorId": str(anchor.get("anchorId", "")),
			"power": str(anchor.get("power", "magnet")),
			"powerSeconds": clampf(float(anchor.get("powerSeconds", config.get("powerSeconds", 6.0))), 2.0, 12.0),
		})
	var stars: Array = []
	for raw in template.get("stars", []):
		if raw is Dictionary:
			stars.append({"x": float(raw.get("x", 0.5)), "y": float(raw.get("y", 0.55)), "taken": false})
	var mechanisms: Array = []
	for raw in template.get("mechanisms", []):
		if not raw is Dictionary:
			continue
		var mechanism: Dictionary = raw.duplicate(true)
		mechanism["index"] = mechanisms.size()
		mechanism["id"] = str(mechanism.get("id", "mechanism-%s" % mechanisms.size()))
		mechanism["used"] = false
		mechanism["active"] = bool(mechanism.get("active", true))
		mechanism["x"] = float(mechanism.get("x", 0.5))
		mechanism["y"] = float(mechanism.get("y", 0.5))
		if str(mechanism.get("type", "")) == "moving_anchor":
			mechanism["baseX"] = float(mechanism.get("x", 0.5))
			mechanism["baseY"] = float(mechanism.get("y", 0.16))
		mechanisms.append(mechanism)
	var goal_value: Variant = template.get("goal", {})
	var goal: Dictionary = goal_value if goal_value is Dictionary else {}
	state.room = room
	state.phase = "ready"
	state.roomName = str(template.get("name", "吊绳工坊"))
	state.levelHint = str(template.get("hint", "划过绳子，让糖果落入篮子"))
	state.levelSolution = str(template.get("solution", ""))
	state.levelStars = 0
	state.candy = {"x": float(template.get("startX", 0.5)), "y": float(template.get("startY", 0.38)), "vx": 0.0, "vy": 0.0, "radius": CANDY_RADIUS}
	state.ropes = ropes
	state.stars = stars
	state.mechanisms = mechanisms
	state.bubbleId = -1
	state.windTimer = 0.0
	state.windDuration = clampf(float(template.get("windSeconds", 0.0)), 0.0, 6.0)
	state.windDirection = clampf(float(template.get("windDirection", 0.0)), -1.0, 1.0)
	state.slowTimer = 0.0
	state.magnetTimer = 0.0
	state.shieldActive = true
	state.levelElapsed = 0.0
	state.levelAttempts = int(state.get("levelAttempts", 0)) + 1
	_accumulator = 0.0
	state.goal = {"x": float(goal.get("x", 0.50)), "y": float(goal.get("y", 0.88)), "width": float(goal.get("width", 0.20))}
	state.roomStartScore = int(state.get("score", 0))
	state.roomStartStars = int(state.get("starsCollected", 0))


func _collect_stars(previous: Vector2, center: Vector2) -> void:
	var stars: Array = state.get("stars", [])
	var collected := 0
	var radius := float(config.get("starRadius", 0.065)) * (1.7 if float(state.magnetTimer) > 0.0 else 1.0)
	for index in stars.size():
		if not stars[index] is Dictionary or bool(stars[index].get("taken", false)):
			continue
		var star: Dictionary = stars[index]
		var point := Vector2(float(star.x), float(star.y))
		if point.distance_to(Geometry2D.get_closest_point_to_segment(point, previous, center)) <= radius:
			star.taken = true
			stars[index] = star
			collected += 1
	if collected > 0:
		state.stars = stars
		state.starsCollected = int(state.get("starsCollected", 0)) + collected
		state.levelStars = int(state.get("levelStars", 0)) + collected
		state.combo = int(state.get("combo", 0)) + collected
		state.maxCombo = maxi(int(state.get("maxCombo", 0)), int(state.get("combo", 0)))
		state.score = int(state.get("score", 0)) + collected * int(config.get("starPoints", 25))
		_add_event({"type": "star", "count": collected})


func _in_goal(previous: Vector2, center: Vector2) -> bool:
	var goal: Dictionary = state.get("goal", {})
	var mouth := float(goal.get("y", 0.88)) - 0.02
	if previous.y >= mouth or center.y < mouth:
		return false
	var x := lerpf(previous.x, center.x, (mouth - previous.y) / (center.y - previous.y))
	return absf(x - float(goal.get("x", 0.5))) <= float(goal.get("width", 0.20)) * 0.5


func _clear_room() -> void:
	state.roomsCleared = int(state.get("roomsCleared", 0)) + 1
	state.score = int(state.get("score", 0)) + int(config.get("roomPoints", 100))
	_add_event({"type": "room", "goal": state.goal.duplicate(true), "levelId": int(state.get("levelId", 1))})
	state.combo = 0
	if str(state.get("modeId", MODE)) == "adventure":
		state.phase = "complete"
		state.reason = "糖果落进篮子啦"
		return
	_start_room(int(state.get("room", 1)) + 1)


func _fail_level(reason: String) -> void:
	state.phase = "failed"
	state.reason = reason
	_add_event({"type": "retry"})


func _lose_heart() -> void:
	state.hearts = maxi(0, int(state.get("hearts", MAX_HEARTS)) - 1)
	state.combo = 0
	if int(state.hearts) <= 0:
		_finish("糖果掉进花园深处啦")
	else:
		_retry_room("retry")


func _retry_room(event_type: String) -> void:
	var previous_stars: Array = state.stars
	state.score = int(state.get("roomStartScore", 0))
	state.starsCollected = int(state.get("roomStartStars", 0))
	_start_room(int(state.room))
	for index in mini(previous_stars.size(), state.stars.size()):
		state.stars[index].taken = bool(previous_stars[index].get("taken", false))
	state.shieldActive = event_type != "shield"
	state.combo = 0
	_add_event({"type": event_type})


func _add_event(event: Dictionary) -> void:
	var events: Array = state.events
	if events.size() == EVENT_LIMIT:
		events.pop_front()
	events.append(event)


func _template_for(index: int) -> Dictionary:
	if not templates.is_empty():
		var value: Variant = templates[posmod(index - 1, templates.size())]
		if value is Dictionary:
			return value
	return {"anchors": [{"x": 0.34, "y": 0.18, "length": 0.28}, {"x": 0.66, "y": 0.18, "length": 0.28}], "stars": [{"x": 0.5, "y": 0.62}, {"x": 0.42, "y": 0.72}], "startX": 0.5, "startY": 0.36, "goal": {"x": 0.5, "y": 0.88, "width": 0.20}}


func _finish(reason: String) -> void:
	if str(state.get("phase", "")) == "result":
		return
	state.phase = "result"
	state.reason = reason
	state.winner = -1


func _make_config(content: Dictionary, difficulty: String) -> Dictionary:
	var source: Dictionary = content.get("config", {}) if content.get("config") is Dictionary else {}
	return {
		"gravity": clampf(float(GameTuning.value("rope_candy", difficulty, "gravity", source.get("gravity", GRAVITY))), 0.7, 2.0),
		"starRadius": clampf(float(GameTuning.value("rope_candy", difficulty, "starRadius", source.get("starRadius", 0.065))), 0.04, 0.10),
		"starPoints": maxi(1, int(GameTuning.value("rope_candy", difficulty, "starPoints", source.get("starPoints", 25)))),
		"roomPoints": maxi(1, int(GameTuning.value("rope_candy", difficulty, "roomPoints", source.get("roomPoints", 100)))),
		"powerSeconds": clampf(float(GameTuning.value("rope_candy", difficulty, "powerSeconds", source.get("powerSeconds", 6.0))), 2.0, 12.0),
	}


func _sync_rng_state() -> void:
	state.rngState = str(random.generator.state)


func _finite(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


func _reject_restore() -> bool:
	state = {}
	return false
