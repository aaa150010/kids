class_name RopeCandyRules
extends GameSession

const VERSION := 2
const MODE := "arcade"
const GRAVITY := 1.18
const MAX_HEARTS := 3
const EVENT_LIMIT := 36

var config: Dictionary = {}
var templates: Array = []


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var content_value: Variant = context.get("content", {})
	var content: Dictionary = content_value if content_value is Dictionary else {}
	config = _make_config(content, str(context.get("difficulty", "normal")))
	templates = content.get("rooms", []) if content.get("rooms") is Array else []
	state.merge({
		"ropeCandyVersion": VERSION,
		"gameId": "rope_candy",
		"modeId": MODE,
		"phase": "ready",
		"candy": {"x": 0.50, "y": 0.38, "vx": 0.0, "vy": 0.0},
		"ropes": [],
		"stars": [],
		"goal": {"x": 0.50, "y": 0.88, "width": 0.20},
		"room": 1,
		"score": 0,
		"elapsed": 0.0,
		"hearts": MAX_HEARTS,
		"starsCollected": 0,
		"roomsCleared": 0,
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
		"shieldActive": true,
		"shieldsUsed": 0,
	}, true)
	_start_room(1)
	_sync_rng_state()
	return state


func handle_input(action: Dictionary) -> Dictionary:
	match str(action.get("type", "")):
		"start":
			return start_run()
		"cut":
			return cut_rope(int(action.get("index", -1)))
	return {"ok": false, "changed": false, "message": "点一根绳子剪断它"}


func start_run() -> Dictionary:
	if str(state.get("phase", "")) != "ready":
		return {"ok": false, "changed": false, "message": "这一局已经开始啦"}
	state.phase = "playing"
	state.elapsed = 0.0
	return {"ok": true, "changed": true, "started": true}


func cut_rope(index: int) -> Dictionary:
	if str(state.get("phase", "")) == "ready":
		start_run()
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一局已经结束啦"}
	var ropes: Array = state.get("ropes", []).duplicate(true)
	if index < 0 or index >= ropes.size() or not ropes[index] is Dictionary:
		return {"ok": false, "changed": false, "message": "这根绳子已经不在啦"}
	var rope: Dictionary = ropes[index]
	if bool(rope.get("cut", false)):
		return {"ok": false, "changed": false, "message": "这根绳子已经剪断啦"}
	rope.cut = true
	ropes[index] = rope
	state.ropes = ropes
	return {"ok": true, "changed": true, "index": index}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing":
		return false
	var step := clampf(delta, 0.0, 0.10)
	if step <= 0.0:
		return false
	state.elapsed = float(state.get("elapsed", 0.0)) + step
	state.windTimer = maxf(0.0, float(state.get("windTimer", 0.0)) - step)
	if int(state.get("room", 1)) % 3 == 0 and float(state.windTimer) <= 0.0:
		state.windTimer = 2.0
		state.windDirection = 1 if int(state.get("room", 1)) % 2 == 0 else -1
	var candy: Dictionary = state.get("candy", {}).duplicate(true)
	state.powerTimer = maxf(0.0, float(state.get("powerTimer", 0.0)) - step)
	candy.vy = float(candy.get("vy", 0.0)) + float(state.get("gravity", GRAVITY)) * step
	candy.x = float(candy.get("x", 0.5)) + float(candy.get("vx", 0.0)) * step
	if float(state.get("windTimer", 0.0)) > 0.0:
		candy.x += float(state.get("windDirection", 0)) * 0.05 * step
	candy.y = float(candy.get("y", 0.4)) + float(candy.get("vy", 0.0)) * step
	var ropes: Array = state.get("ropes", [])
	for raw in ropes:
		if not raw is Dictionary:
			continue
		var rope: Dictionary = raw
		if bool(rope.get("cut", false)):
			continue
		if str(rope.get("kind", "rope")) == "power":
			state.powerTimer = maxf(0.0, float(state.get("powerTimer", 0.0))) + float(rope.get("powerSeconds", 6.0))
			state.events = (state.get("events", []) as Array) + [{"type": "power", "kind": str(rope.get("power", "magnet")), "room": int(state.get("room", 1))}]
	for raw in ropes:
		if not raw is Dictionary:
			continue
		var rope: Dictionary = raw
		if bool(rope.get("cut", false)):
			continue
		var anchor := Vector2(float(rope.get("ax", 0.5)), float(rope.get("ay", 0.16)))
		var center := Vector2(float(candy.get("x", 0.5)), float(candy.get("y", 0.4)))
		var delta_vector := center - anchor
		var distance := delta_vector.length()
		var length := maxf(0.08, float(rope.get("length", 0.30)))
		if distance <= length or distance <= 0.0001:
			continue
		var normal := delta_vector / distance
		candy.x = anchor.x + normal.x * length
		candy.y = anchor.y + normal.y * length
		var outward := float(candy.get("vx", 0.0)) * normal.x + float(candy.get("vy", 0.0)) * normal.y
		if outward > 0.0:
			candy.vx = float(candy.get("vx", 0.0)) - outward * normal.x
			candy.vy = float(candy.get("vy", 0.0)) - outward * normal.y
	state.candy = candy
	_collect_stars()
	if _in_goal():
		_clear_room()
		return true
	if float(candy.get("y", 0.0)) > 1.08:
		if bool(state.get("shieldActive", true)):
			state.shieldActive = false
			state.shieldsUsed = int(state.get("shieldsUsed", 0)) + 1
			state.candy = candy
			state.combo = 0
			state.events = (state.get("events", []) as Array) + [{"type": "shield", "room": int(state.get("room", 1))}]
			return true
		_lose_heart()
		return true
	_sync_rng_state()
	return true


func result() -> Dictionary:
	if str(state.get("phase", "")) != "result":
		return {}
	return {
		"score": int(state.get("score", 0)),
		"elapsed": float(state.get("elapsed", 0.0)),
		"roomsCleared": int(state.get("roomsCleared", 0)),
		"starsCollected": int(state.get("starsCollected", 0)),
		"maxCombo": int(state.get("maxCombo", 0)),
		"reason": str(state.get("reason", "糖果掉进花园深处啦")),
	}


func restore(value: Dictionary) -> bool:
	if not super.restore(value):
		return false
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
	var candy: Dictionary = candy_value
	for key in ["x", "y", "vx", "vy"]:
		if not _finite(candy.get(key)):
			return _reject_restore()
	for raw in ropes_value:
		if not raw is Dictionary:
			return _reject_restore()
		var rope: Dictionary = raw
		if not _finite(rope.get("ax")) or not _finite(rope.get("ay")) or not _finite(rope.get("length")):
			return _reject_restore()
		if not _finite(rope.get("powerSeconds", 6.0)):
			return _reject_restore()
	if int(value.get("hearts", 3)) < 0 or int(value.get("shieldsUsed", 0)) < 0:
		return _reject_restore()
	for raw in stars_value:
		if not raw is Dictionary:
			return _reject_restore()
		var star: Dictionary = raw
		if not _finite(star.get("x")) or not _finite(star.get("y")):
			return _reject_restore()
	return true


func rope_cut(index: int) -> bool:
	var ropes: Array = state.get("ropes", [])
	return index >= 0 and index < ropes.size() and ropes[index] is Dictionary and bool(ropes[index].get("cut", false))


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
			"power": str(anchor.get("power", "magnet")),
			"powerSeconds": clampf(float(anchor.get("powerSeconds", 6.0)), 2.0, 12.0),
		})
	var stars_value: Array = template.get("stars", []) if template.get("stars") is Array else []
	var stars: Array = []
	for star_index in stars_value.size():
		var raw: Variant = stars_value[star_index]
		if not raw is Dictionary:
			continue
		var star_data: Dictionary = raw
		stars.append({
			"id": "s%s-%s" % [room, star_index],
			"x": float(star_data.get("x", 0.5)),
			"y": float(star_data.get("y", 0.55)),
			"taken": false,
		})
	var goal_value: Variant = template.get("goal", {})
	var goal: Dictionary = goal_value if goal_value is Dictionary else {}
	state.room = room
	state.candy = {
		"x": float(template.get("startX", 0.5)),
		"y": float(template.get("startY", 0.38)),
		"vx": 0.0,
		"vy": 0.0,
	}
	state.ropes = ropes
	state.stars = stars
	state.windTimer = 0.0
	state.windDirection = 0
	state.shieldActive = true
	state.goal = {
		"x": float(goal.get("x", 0.50)),
		"y": float(goal.get("y", 0.88)),
		"width": float(goal.get("width", 0.20)),
	}


func _collect_stars() -> void:
	var candy: Dictionary = state.get("candy", {})
	var stars: Array = state.get("stars", []).duplicate(true)
	var collected := 0
	var center := Vector2(float(candy.get("x", 0.5)), float(candy.get("y", 0.4)))
	for index in stars.size():
		if not stars[index] is Dictionary:
			continue
		var star: Dictionary = stars[index]
		if bool(star.get("taken", false)):
			continue
		if center.distance_to(Vector2(float(star.get("x", 0.5)), float(star.get("y", 0.5)))) <= float(config.get("starRadius", 0.065)):
			star.taken = true
			stars[index] = star
			collected += 1
	if collected > 0:
		state.stars = stars
		state.starsCollected = int(state.get("starsCollected", 0)) + collected
		state.combo = int(state.get("combo", 0)) + collected
		state.maxCombo = maxi(int(state.get("maxCombo", 0)), int(state.get("combo", 0)))
		state.score = int(state.get("score", 0)) + collected * int(config.get("starPoints", 25))
		state.events = (state.get("events", []) as Array) + [{"type": "star", "count": collected}]


func _in_goal() -> bool:
	var candy: Dictionary = state.get("candy", {})
	var goal: Dictionary = state.get("goal", {})
	var x := float(candy.get("x", 0.5))
	var y := float(candy.get("y", 0.4))
	var goal_x := float(goal.get("x", 0.5))
	var goal_y := float(goal.get("y", 0.88))
	return absf(x - goal_x) <= float(goal.get("width", 0.20)) * 0.5 and y >= goal_y - 0.10


func _clear_room() -> void:
	state.roomsCleared = int(state.get("roomsCleared", 0)) + 1
	state.score = int(state.get("score", 0)) + int(config.get("roomPoints", 100))
	state.events = (state.get("events", []) as Array) + [{"type": "room", "room": int(state.get("room", 1))}]
	state.combo = 0
	_start_room(int(state.get("room", 1)) + 1)


func _lose_heart() -> void:
	state.hearts = maxi(0, int(state.get("hearts", MAX_HEARTS)) - 1)
	state.combo = 0
	if int(state.hearts) <= 0:
		_finish("糖果掉进花园深处啦")
	else:
		_start_room(int(state.get("room", 1)) + 1)


func _template_for(index: int) -> Dictionary:
	if not templates.is_empty():
		var value: Variant = templates[posmod(index - 1, templates.size())]
		if value is Dictionary:
			return value
	return {
		"anchors": [{"x": 0.34, "y": 0.18, "length": 0.28}, {"x": 0.66, "y": 0.18, "length": 0.28}],
		"stars": [{"x": 0.5, "y": 0.62}, {"x": 0.42, "y": 0.72}],
		"startX": 0.5,
		"startY": 0.36,
		"goal": {"x": 0.5, "y": 0.88, "width": 0.20},
	}


func _finish(reason: String) -> void:
	if str(state.get("phase", "")) == "result":
		return
	state.phase = "result"
	state.reason = reason
	state.winner = -1


func _make_config(content: Dictionary, difficulty: String) -> Dictionary:
	var source_value: Variant = content.get("config", {})
	var source: Dictionary = source_value if source_value is Dictionary else {}
	var gravity := float(source.get("gravity", GRAVITY))
	if difficulty == "easy":
		gravity = 0.95
	elif difficulty == "challenge":
		gravity = 1.36
	gravity = float(GameTuning.value("rope_candy", difficulty, "gravity", gravity))
	return {
		"gravity": clampf(gravity, 0.7, 2.0),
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
