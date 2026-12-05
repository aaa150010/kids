class_name OneDoorRules
extends GameSession

const VERSION := 2
const STEP := 1.0 / 120.0
const GRAVITY := 2.3
const MOVE_SPEED := 0.32
const JUMP_SPEED := -0.86
const JUMP_BUFFER := 0.14
const COYOTE_TIME := 0.11
const PLAYER_RADIUS := 0.17
const RESPAWN_SECONDS := 0.42
const DIRS := {"up": Vector2i(0, -1), "down": Vector2i(0, 1), "left": Vector2i(-1, 0), "right": Vector2i(1, 0)}

var levels: Array = []
var config: Dictionary = {}
var _accumulator := 0.0


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var content: Dictionary = context.get("content", {}) if context.get("content") is Dictionary else {}
	levels = content.get("levels", []).duplicate(true) if content.get("levels") is Array else []
	config = content.get("config", {}).duplicate(true) if content.get("config") is Dictionary else {}
	var players_value: Variant = state.get("players", [])
	var player_count := clampi(players_value.size(), 1, 2) if players_value is Array else 1
	if int(content.get("version", 0)) < 1 or levels.is_empty():
		state.merge({"oneDoorVersion": VERSION, "gameId": "one_door", "modeId": str(context.get("modeId", "classic")), "phase": "finished", "reason": "机关房门还没有准备好", "loadError": "机关房门还没有准备好", "events": []}, true)
		return state
	state.merge({
		"oneDoorVersion": VERSION, "gameId": "one_door", "modeId": str(context.get("modeId", "classic")), "phase": "playing",
		"difficulty": str(context.get("difficulty", "normal")), "playerCount": player_count, "levelIndex": 0, "roomsCleared": 0,
		"drops": 0, "totalDrops": 0, "elapsed": 0.0, "roomElapsed": 0.0, "hazardActive": true, "winner": -1, "reason": "", "reported": false,
		"events": [], "levels": levels, "config": config, "roomWait": 0.0, "physicsAccumulator": 0.0,
	}, true)
	_start_level(0)
	return state


func handle_input(action: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false}
	var actors: Array = _actors()
	var seat := clampi(int(action.get("player", action.get("seat", 0))), 0, maxi(0, actors.size() - 1))
	if actors.is_empty():
		return {"ok": false, "changed": false}
	var actor: Dictionary = actors[seat]
	var changed := false
	match str(action.get("type", "")):
		"move":
			var direction := str(action.get("direction", ""))
			if not DIRS.has(direction):
				return {"ok": false, "changed": false, "message": "按住左右移动，点跳跃越过机关"}
			actor.axis = 0.0 if direction in ["up", "down"] else -1.0 if direction == "left" else 1.0
			if direction == "up":
				return _jump(seat)
			changed = true
		"axis":
			actor.axis = clampf(float(action.get("axis", 0.0)), -1.0, 1.0)
			changed = true
		"release":
			actor.axis = 0.0
			actor.jumpHeld = false
			changed = true
		"jump":
			return _jump(seat)
		"jump_release":
			actor.jumpHeld = false
			changed = true
		"restart_room":
			_start_level(int(state.get("levelIndex", 0)))
			return {"ok": true, "changed": true, "event": "room_retry"}
		_:
			return {"ok": false, "changed": false}
	actors[seat] = actor
	state.actors = actors
	return {"ok": true, "changed": changed}


func _jump(seat: int) -> Dictionary:
	var actors: Array = _actors()
	var actor: Dictionary = actors[seat]
	if float(actor.get("respawn", 0.0)) > 0.0 or str(actor.get("phase", "")) == "waiting":
		return {"ok": false, "changed": false}
	actor.jumpHeld = true
	actor.jumpBuffer = JUMP_BUFFER
	actors[seat] = actor
	state.actors = actors
	if bool(actor.get("grounded", false)) or float(actor.get("coyote", 0.0)) > 0.0:
		_start_jump(actor)
		actors[seat] = actor
		state.actors = actors
	return {"ok": true, "changed": true, "event": "jump"}


func _start_jump(actor: Dictionary) -> void:
	actor.vy = JUMP_SPEED
	actor.grounded = false
	actor.coyote = 0.0
	actor.jumpBuffer = 0.0
	_add_event({"type": "jump", "player": int(actor.get("seat", 0)), "x": actor.x, "y": actor.y})


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing" or delta <= 0.0:
		return false
	_accumulator = minf(0.20, _accumulator + delta)
	var changed := false
	while _accumulator + 0.000001 >= STEP:
		_accumulator = maxf(0.0, _accumulator - STEP)
		_step(STEP)
		changed = true
		if str(state.get("phase", "")) != "playing":
			break
	return changed


func _step(step: float) -> void:
	state.elapsed = float(state.elapsed) + step
	state.roomElapsed = float(state.get("roomElapsed", 0.0)) + step
	_update_hazards()
	var actors: Array = _actors()
	for index in actors.size():
		_step_actor(index, step)
	_check_plates_and_goal()
	if float(state.get("roomWait", 0.0)) > 0.0:
		state.roomWait = maxf(0.0, float(state.roomWait) - step)
		if float(state.roomWait) <= 0.0:
			var next := int(state.get("levelIndex", 0)) + 1
			if next >= levels.size():
				_finish("大家穿过最后一道门")
			else:
				_start_level(next)


func _step_actor(index: int, step: float) -> void:
	var actors: Array = _actors()
	var actor: Dictionary = actors[index]
	actor.jumpBuffer = maxf(0.0, float(actor.get("jumpBuffer", 0.0)) - step)
	if float(actor.get("respawn", 0.0)) > 0.0 or str(actor.get("phase", "")) == "waiting":
		actor.respawn = maxf(0.0, float(actor.respawn) - step)
		if float(actor.respawn) <= 0.0:
			_respawn_actor(actor)
		actors[index] = actor
		state.actors = actors
		return
	if str(actor.get("phase", "")) == "waiting":
		actors[index] = actor
		state.actors = actors
		return
	var position := Vector2(float(actor.x), float(actor.y))
	var previous := position
	actor.coyote = maxf(0.0, float(actor.get("coyote", 0.0)) - step)
	actor.vx = move_toward(float(actor.get("vx", 0.0)), float(actor.get("axis", 0.0)) * MOVE_SPEED, step * 2.6)
	actor.vy = minf(1.15, float(actor.get("vy", 0.0)) + GRAVITY * step * (0.48 if bool(actor.get("jumpHeld", false)) and float(actor.vy) < 0.0 else 1.0))
	if float(actor.jumpBuffer) > 0.0 and (bool(actor.grounded) or float(actor.coyote) > 0.0):
		_start_jump(actor)
	position.x += float(actor.vx) * step
	_resolve_horizontal(actor, position)
	position.y += float(actor.vy) * step
	actor.grounded = false
	_resolve_vertical(actor, position, previous.y)
	actor.x = position.x
	actor.y = position.y
	_check_checkpoint(actor)
	if _actor_hazard(actor):
		_drop_to_checkpoint(index)
		return
	if position.y > float(state.get("rowCount", 6)) + 0.5:
		_drop_to_checkpoint(index)
		return
	actors[index] = actor
	state.actors = actors


func _resolve_horizontal(actor: Dictionary, position: Vector2) -> void:
	var top := position.y - 0.78
	var bottom := position.y - 0.16
	var direction := signf(float(actor.get("vx", 0.0)))
	if is_zero_approx(direction):
		return
	var x := position.x + direction * PLAYER_RADIUS
	if _solid_world(x, top) or _solid_world(x, bottom):
		var cell := int(floor(x))
		position.x = float(cell) - PLAYER_RADIUS - 0.001 if direction > 0.0 else float(cell + 1) + PLAYER_RADIUS + 0.001
		actor.vx = 0.0


func _resolve_vertical(actor: Dictionary, position: Vector2, previous_y: float) -> void:
	var left := position.x - PLAYER_RADIUS * 0.78
	var right := position.x + PLAYER_RADIUS * 0.78
	if float(actor.vy) >= 0.0 and (_solid_world(left, position.y) or _solid_world(right, position.y)):
		position.y = float(floor(position.y)) - 0.001
		actor.vy = 0.0
		actor.grounded = true
		actor.coyote = COYOTE_TIME
	elif float(actor.vy) < 0.0:
		var head := position.y - 0.82
		if _solid_world(left, head) or _solid_world(right, head):
			position.y = float(floor(head) + 1) + 0.821
			actor.vy = 0.0


func _solid_world(x: float, y: float) -> bool:
	if x < 0.0 or x >= float(state.get("columns", 1)):
		return true
	var cell := Vector2i(int(floor(x)), int(floor(y)))
	var tile := _tile(cell.x, cell.y)
	if tile == "#":
		return true
	if tile == "G":
		return not bool(state.get("gateOpen", false))
	for platform in state.get("movingPlatforms", []):
		if platform is Dictionary and x >= float(platform.get("x", -10.0)) and x <= float(platform.get("x", -10.0)) + 1.0 and int(floor(y)) == int(platform.get("y", -10)):
			return true
	return false


func _update_hazards() -> void:
	var phase := float(state.get("roomElapsed", 0.0))
	var active := false
	var spikes: Array = []
	for raw in _find_all_chars(["^"]):
		var offset := float(raw.x) * 0.32 + float(raw.y) * 0.11
		var on := fposmod(phase + offset, float(state.hazardPeriod)) < float(state.hazardOn)
		var cycle := fposmod(phase + offset, float(state.hazardPeriod))
		var warning := cycle > float(state.hazardPeriod) - 0.28
		spikes.append({"x": raw.x, "y": raw.y, "active": on, "warning": warning})
		active = active or on
	state.spikes = spikes
	if active != bool(state.get("hazardActive", false)):
		_add_event({"type": "hazard_phase", "active": active, "x": 0.5, "y": 0.16})
	state.hazardActive = active
	var platforms: Array = state.get("movingPlatforms", [])
	for index in platforms.size():
		var platform: Dictionary = platforms[index]
		platform.x = float(platform.baseX) + sin(phase * float(platform.speed)) * float(platform.amplitude)
		platforms[index] = platform
	state.movingPlatforms = platforms


func _actor_hazard(actor: Dictionary) -> bool:
	var point := Vector2(float(actor.x), float(actor.y) - 0.035)
	for spike in state.get("spikes", []):
		if bool(spike.get("active", false)) and int(floor(point.x)) == int(spike.x) and absf(float(actor.y) - (float(spike.y) + 0.98)) < 0.16:
			return true
	return false


func _check_checkpoint(actor: Dictionary) -> void:
	var cell := Vector2i(int(floor(float(actor.x))), int(floor(float(actor.y))))
	if bool(actor.get("grounded", false)):
		cell.y = int(floor(float(actor.y) + 0.02))
	if _tile(cell.x, cell.y) != "C":
		return
	var checkpoint: Dictionary = actor.get("checkpoint", {})
	if int(checkpoint.get("x", -1)) == cell.x and int(checkpoint.get("y", -1)) == cell.y:
		return
	actor.checkpoint = {"x": cell.x, "y": cell.y}
	_add_event({"type": "checkpoint", "player": int(actor.get("seat", 0)), "x": cell.x, "y": cell.y})


func _check_plates_and_goal() -> void:
	_update_plate_links()
	var open := bool(state.get("gateOpen", false))
	if open != bool(state.get("gateWasOpen", open)):
		_add_event({"type": "switch", "active": open, "x": 0.5, "y": 0.5})
	state.gateWasOpen = open
	if str(state.get("phase", "")) != "playing" or float(state.get("roomWait", 0.0)) > 0.0:
		return
	var door := _tile_position("D")
	if door.x < 0:
		return
	for actor in _actors():
		if str(actor.get("phase", "")) == "waiting":
			continue
		var cell := Vector2i(int(floor(float(actor.x))), int(floor(float(actor.y) + 0.02)))
		if cell == door and bool(actor.get("grounded", false)):
			actor.phase = "waiting"
			actor.axis = 0.0
			var actors := _actors()
			actors[int(actor.get("seat", 0))] = actor
			state.actors = actors
	for actor in _actors():
		if str(actor.get("phase", "")) != "waiting":
			return
	state.roomsCleared = int(state.roomsCleared) + 1
	state.roomWait = 1.0
	_add_event({"type": "door", "room": int(state.get("levelIndex", 0)) + 1, "x": door.x, "y": door.y})


func _update_plate_links() -> void:
	var plates: Array = state.get("plateLinks", [])
	var any_pressed := false
	for index in plates.size():
		var plate: Dictionary = plates[index]
		var occupied := false
		for actor in _actors():
			if float(actor.get("respawn", 0.0)) > 0.0:
				continue
			if Vector2(actor.x, actor.y).distance_to(Vector2(float(plate.x) + 0.5, float(plate.y) + 0.96)) < 0.46:
				occupied = true
		plate.occupied = occupied
		if occupied != bool(plate.get("lastOccupied", false)):
			_add_event({"type": "plate", "id": str(plate.id), "active": occupied, "x": plate.x, "y": plate.y})
		plate.lastOccupied = occupied
		any_pressed = any_pressed or occupied
		plates[index] = plate
	state.plateLinks = plates
	state.gateOpen = any_pressed


func _drop_to_checkpoint(index: int) -> void:
	var actors: Array = _actors()
	if index < 0 or index >= actors.size() or float(actors[index].get("respawn", 0.0)) > 0.0:
		return
	var actor: Dictionary = actors[index]
	actor.respawn = RESPAWN_SECONDS
	actor.axis = 0.0
	actor.vx = 0.0
	actor.vy = 0.0
	actor.jumpHeld = false
	actors[index] = actor
	state.actors = actors
	state.drops = int(state.get("drops", 0)) + 1
	state.totalDrops = int(state.get("totalDrops", 0)) + 1
	_add_event({"type": "drop", "player": index, "x": actor.x, "y": actor.y})


func _respawn_actor(actor: Dictionary) -> void:
	var checkpoint: Dictionary = actor.get("checkpoint", {})
	actor.x = float(checkpoint.get("x", 1)) + 0.5
	actor.y = float(checkpoint.get("y", 1)) + 0.98
	actor.vx = 0.0
	actor.vy = 0.0
	actor.grounded = true
	actor.respawn = 0.0
	actor.phase = "active"


func _start_level(index: int) -> void:
	var safe_index := clampi(index, 0, levels.size() - 1)
	state.level = levels[safe_index].duplicate(true)
	state.rows = _apply_level_checkpoints(state.level.get("layout", []), state.level)
	state.levelIndex = safe_index
	state.columns = 1
	for row in state.rows:
		state.columns = maxi(int(state.columns), str(row).length())
	state.rowCount = state.rows.size()
	state.drops = 0
	state.roomElapsed = 0.0
	state.roomWait = 0.0
	state.gateOpen = false
	state.gateWasOpen = false
	state.plateLinks = []
	for raw in _find_all_chars(["P"]):
		state.plateLinks.append({"id": "plate-%s-%s" % [raw.x, raw.y], "x": raw.x, "y": raw.y, "occupied": false, "lastOccupied": false})
	for raw in _find_all_chars(["G"]):
		state.plateLinks.append({"id": "gate-%s-%s" % [raw.x, raw.y], "x": raw.x, "y": raw.y, "occupied": false, "lastOccupied": false})
	state.hazardPeriod = maxf(0.9, float(state.level.get("hazardPeriod", config.get("hazardPeriod", 2.0))))
	state.hazardOn = clampf(float(state.level.get("hazardOn", config.get("hazardOnSeconds", 1.1))), 0.25, float(state.hazardPeriod) - 0.12)
	state.hazardActive = true
	state.movingPlatforms = []
	for raw in state.level.get("movingPlatforms", []):
		if raw is Dictionary:
			state.movingPlatforms.append({"x": float(raw.get("x", 4)), "y": float(raw.get("y", 4)), "baseX": float(raw.get("x", 4)), "baseY": float(raw.get("y", 4)), "amplitude": clampf(float(raw.get("amplitude", 1.0)), 0.0, 2.0), "speed": float(raw.get("speed", 1.0))})
	var actors: Array = []
	for raw in _find_all_chars(["A", "B"]):
		actors.append({"seat": actors.size(), "x": float(raw.x) + 0.5, "y": float(raw.y) + 0.98, "vx": 0.0, "vy": 0.0, "axis": 0.0, "grounded": true, "coyote": COYOTE_TIME, "jumpBuffer": 0.0, "jumpHeld": false, "respawn": 0.0, "phase": "active", "checkpoint": {"x": raw.x, "y": raw.y}})
	while actors.size() < int(state.get("playerCount", 1)):
		actors.append(actors[0].duplicate(true) if not actors.is_empty() else {"seat": 0, "x": 1.5, "y": 1.98, "vx": 0.0, "vy": 0.0, "axis": 0.0, "grounded": true, "coyote": COYOTE_TIME, "jumpBuffer": 0.0, "jumpHeld": false, "respawn": 0.0, "phase": "active", "checkpoint": {"x": 1, "y": 1}})
	for index in actors.size():
		actors[index].seat = index
	state.actors = actors.slice(0, int(state.get("playerCount", 1)))
	_accumulator = 0.0
	_update_hazards()
	_add_event({"type": "room_start", "room": safe_index + 1})


func _apply_level_checkpoints(rows: Array, level: Dictionary) -> Array:
	var copy := rows.duplicate()
	for raw in level.get("checkpoints", []):
		var parts := str(raw).split(",", false)
		if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
			continue
		var x := int(parts[0])
		var y := int(parts[1])
		if y < 0 or y >= copy.size():
			continue
		var row := str(copy[y])
		if x < 0 or x >= row.length() or row.substr(x, 1) not in [".", "^", " "]:
			continue
		copy[y] = row.substr(0, x) + "C" + row.substr(x + 1)
	return copy


func _finish(reason: String) -> void:
	state.phase = "finished"
	state.winner = 0
	state.reason = reason


func _actors() -> Array:
	return state.get("actors", []) if state.get("actors") is Array else []


func _tile(x: int, y: int) -> String:
	var rows: Array = state.get("rows", [])
	if y < 0 or y >= rows.size():
		return "#"
	var row := str(rows[y])
	return row.substr(x, 1) if x >= 0 and x < row.length() else "#"


func _tile_position(character: String) -> Vector2i:
	for raw in _find_all_chars([character]):
		return raw
	return Vector2i(-1, -1)


func _find_all_chars(characters: Array) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for y in state.get("rows", []).size():
		var row := str(state.rows[y])
		for x in row.length():
			if row.substr(x, 1) in characters:
				result.append(Vector2i(x, y))
	return result


func _add_event(event: Dictionary) -> void:
	var events: Array = state.get("events", [])
	events.append(event.duplicate(true))
	if events.size() > 48:
		events = events.slice(events.size() - 48)
	state.events = events


func drain_events() -> Array:
	var events: Array = state.get("events", [])
	state.events = []
	return events


func result() -> Dictionary:
	return {"winner": int(state.get("winner", -1)), "reason": str(state.get("reason", "")), "roomsCleared": int(state.get("roomsCleared", 0)), "drops": int(state.get("totalDrops", 0)), "elapsed": float(state.get("elapsed", 0.0))}


func snapshot() -> Dictionary:
	state.oneDoorVersion = VERSION
	state.physicsAccumulator = _accumulator
	state.events = []
	return super.snapshot()


func restore(value: Dictionary) -> bool:
	if not super.restore(value):
		return false
	if str(value.get("gameId", "")) != "one_door" or int(value.get("oneDoorVersion", 0)) != VERSION:
		return false
	if not value.get("rows") is Array or not value.get("actors") is Array or not value.get("level") is Dictionary:
		return false
	if str(value.get("phase", "")) not in ["playing", "finished"] or value.actors.is_empty():
		return false
	for actor in value.actors:
		if not actor is Dictionary:
			return false
		for key in ["x", "y", "vx", "vy", "axis"]:
			if not (actor.get(key) is float or actor.get(key) is int):
				return false
	levels = value.get("levels", []) if value.get("levels") is Array else []
	config = value.get("config", {}) if value.get("config") is Dictionary else {}
	_accumulator = clampf(float(value.get("physicsAccumulator", 0.0)), 0.0, 0.2)
	return not levels.is_empty()
