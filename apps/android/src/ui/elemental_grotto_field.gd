class_name ElementalGrottoField
extends Control

signal action_requested(action: Dictionary)

const TOUCH_MIN := 52.0
const MAX_EFFECTS := 28

var engine: ElementalGrottoRules
var accent := Color("#3e6d9c")
var soft := Color("#e4edf7")
var interactive := true
var _world := Rect2()
var _controls := Rect2()
var _button_rects: Dictionary = {}
var _pointers: Dictionary = {}
var _last_touch_msec := -1000
var _clock := 0.0
var _effects: Array = []
var _effect_cursor := 0


func _ready() -> void:
	custom_minimum_size = Vector2(760, 500)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	resized.connect(_layout)
	_layout()
	for index in MAX_EFFECTS:
		_effects.append({"active": false, "kind": "", "position": Vector2.ZERO, "age": 0.0, "life": 0.5, "color": accent})


func bind(value: ElementalGrottoRules) -> void:
	engine = value
	cancel_gesture()
	_effects.clear()
	for index in MAX_EFFECTS:
		_effects.append({"active": false, "kind": "", "position": Vector2.ZERO, "age": 0.0, "life": 0.5, "color": accent})
	_layout()
	queue_redraw()


func set_interaction_enabled(value: bool) -> void:
	interactive = value
	if not value:
		cancel_gesture()


func cancel_gesture() -> void:
	_pointers.clear()
	if engine != null:
		engine.cancel_inputs()
	queue_redraw()


func consume_events(events: Array) -> void:
	for raw in events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		var kind := str(event.get("type", ""))
		if kind in ["drop", "room_start"]:
			cancel_gesture()
		if kind in ["gem", "drop", "switch", "room", "room_retry", "room_start", "plate", "gate", "gate_close", "land", "bump"]:
			var at := _world_position(float(event.get("x", 0.5)), float(event.get("y", 0.5)))
			_add_effect(kind, at, 0.55, _event_color(kind))
			if kind in ["gem", "plate"]:
				SfxMap.play(&"success")
			elif kind == "gate":
				SfxMap.play(&"win")
			elif kind in ["gate_close", "bump"]:
				SfxMap.play(&"tap")
			elif kind == "drop":
				SfxMap.play(&"error")
			elif kind == "room":
				SfxMap.play(&"win")
	queue_redraw()


func _process(delta: float) -> void:
	if _blocked():
		return
	_clock += delta
	var active := false
	for effect in _effects:
		if not bool(effect.get("active", false)):
			continue
		effect.age = float(effect.get("age", 0.0)) + delta
		if float(effect.age) >= float(effect.get("life", 0.5)):
			effect.active = false
		else:
			active = true
	if active:
		queue_redraw()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		cancel_gesture()


func _layout() -> void:
	_button_rects.clear()
	var control_height := clampf(size.y * 0.19, 128.0, 178.0)
	_world = Rect2(14, 12, maxf(320.0, size.x - 28.0), maxf(250.0, size.y - control_height - 28.0))
	_controls = Rect2(14, _world.end.y + 8.0, maxf(320.0, size.x - 28.0), control_height - 8.0)
	var count := 2 if engine != null and not engine.state.is_empty() and int(engine.state.get("playerCount", 1)) > 1 else 1
	var cluster_width := _controls.size.x / float(count)
	for player_index in count:
		var left := _controls.position.x + cluster_width * float(player_index)
		var center_y := _controls.position.y + _controls.size.y * 0.56
		var size_value := clampf(minf(cluster_width * 0.20, _controls.size.y * 0.33), TOUCH_MIN, 82.0)
		_button_rects["%s_left" % player_index] = Rect2(Vector2(left + 14.0, center_y - size_value * 0.5), Vector2(size_value, size_value))
		_button_rects["%s_right" % player_index] = Rect2(Vector2(left + 24.0 + size_value, center_y - size_value * 0.5), Vector2(size_value, size_value))
		_button_rects["%s_jump" % player_index] = Rect2(Vector2(left + cluster_width - size_value - 16.0, center_y - size_value * 0.5), Vector2(size_value, size_value))
	if count == 1:
		var switch_size := clampf(_controls.size.y * 0.40, 48.0, 70.0)
		_button_rects["switch"] = Rect2(Vector2(_controls.end.x - switch_size - 14.0, _controls.position.y + 8.0), Vector2(switch_size, switch_size))
	queue_redraw()


func _draw() -> void:
	if engine == null or engine.state.is_empty():
		return
	ArcadeArt.draw_backdrop(self, "elemental_grotto", Rect2(Vector2.ZERO, size), 0.13, Vector2(0.50, 0.50))
	_draw_world()
	_draw_controls()
	_draw_effects()


func _draw_world() -> void:
	draw_style_box(PlaygroundUI.style(Color(0.04, 0.07, 0.12, 0.62), 18, Color(accent, 0.50), 2), _world)
	var inner := _world.grow(-10.0)
	for index in 12:
		var x := inner.position.x + fmod(float(index) * 0.173, 1.0) * inner.size.x
		var y := inner.position.y + fmod(float(index) * 0.291, 1.0) * inner.size.y * 0.82
		draw_circle(Vector2(x, y), 12.0 + float(index % 4) * 5.0, Color(accent, 0.035))
	var level: Dictionary = engine.state.get("level", {})
	for raw in level.get("platforms", []):
		if raw is Dictionary:
			var rect := _normalized_rect(raw)
			var one_way := bool(raw.get("oneWay", false))
			draw_rect(Rect2(rect.position + Vector2(0, 7), rect.size), Color(0.01, 0.02, 0.03, 0.34))
			draw_style_box(PlaygroundUI.style(Color("#263b45", 0.76) if one_way else Color("#1b2630", 0.95), 5, Color("#93c6cc") if one_way else Color("#a47755"), 2), rect)
			draw_rect(Rect2(rect.position + Vector2(4, 3), Vector2(maxf(1.0, rect.size.x - 8), 3)), Color("#f2cf91", 0.38))
			if one_way:
				for marker in range(1, maxi(2, int(rect.size.x / 30.0))):
					var x := rect.position.x + float(marker) * 30.0
					if x > rect.end.x - 8.0:
						continue
					draw_line(Vector2(x - 5, rect.end.y - 6), Vector2(x, rect.end.y - 11), Color("#bce5e2", 0.72), 2.0, true)
					draw_line(Vector2(x, rect.end.y - 11), Vector2(x + 5, rect.end.y - 6), Color("#bce5e2", 0.72), 2.0, true)
	for raw in level.get("hazards", []):
		if not raw is Dictionary:
			continue
		var hazard: Dictionary = raw
		var rect := _normalized_rect(hazard)
		var kind := str(hazard.get("kind", "neutral"))
		var color := Color("#ef9a4e") if kind == "fire" else Color("#56a9d8") if kind == "water" else Color("#7fb76b")
		draw_style_box(PlaygroundUI.style(Color(color, 0.72), 8, Color(color.darkened(0.22), 0.9), 2), rect)
		for bubble in 4:
			var point := rect.position + Vector2(rect.size.x * (0.18 + bubble * 0.21), rect.size.y * (0.32 + float(bubble % 2) * 0.28))
			draw_circle(point + Vector2(sin(_clock * 2.0 + bubble) * 3.0, 0), 2.8, Color(1, 1, 1, 0.48))
	_draw_gate_circuits(level)
	for raw in engine.state.get("gems", []):
		if not raw is Dictionary or bool(raw.get("taken", false)):
			continue
		var gem: Dictionary = raw
		var center := _world_position(float(gem.get("x", 0.5)), float(gem.get("y", 0.5)))
		var kind := str(gem.get("kind", "neutral"))
		var tint := Color("#f2a54f") if kind == "fire" else Color("#58afd8") if kind == "water" else Color("#e9ca55")
		_draw_diamond(center + Vector2(0, sin(_clock * 3.0 + center.x) * 2.0), 10.0, tint)
	var exits: Dictionary = level.get("exits", {})
	for kind in ["fire", "water"]:
		var exit_value: Variant = exits.get(kind, [0.9, 0.82])
		var exit_point: Array = exit_value if exit_value is Array else [0.9, 0.82]
		var at := _world_position(float(exit_point[0]), float(exit_point[1]))
		var tint := Color("#ef8e47") if kind == "fire" else Color("#4aa4d4")
		draw_arc(at + Vector2(0, -18), 21, PI, TAU, 24, tint, 5.0, true)
		draw_line(at + Vector2(-21, -18), at + Vector2(-21, 3), tint, 4.0, true)
		draw_line(at + Vector2(21, -18), at + Vector2(21, 3), tint, 4.0, true)
	var actors: Array = engine.state.get("actors", [])
	var active := int(engine.state.get("active", 0))
	for index in actors.size():
		if not actors[index] is Dictionary:
			continue
		var actor: Dictionary = actors[index]
		var at := _world_position(float(actor.get("x", 0.5)), float(actor.get("y", 0.8)))
		var radius := 17.0
		var tint := Color("#ef8e47") if str(actor.get("kind", "fire")) == "fire" else Color("#4aa4d4")
		if actors.size() == 1 or index == active:
			draw_arc(at + Vector2(0, -radius), radius + 7.0 + sin(_clock * 5.0) * 2.0, 0, TAU, 28, Color(1, 1, 1, 0.78), 2.5, true)
		var element := "fire" if index == 0 else "water"
		var pose := "idle"
		if not bool(actor.get("grounded", false)):
			pose = "jump" if float(actor.get("vy", 0.0)) < 0.0 else "land"
		elif absf(float(actor.get("vx", 0.0))) > 0.015:
			pose = "run"
		draw_circle(at + Vector2(0, 2), 19.0, Color(0.0, 0.0, 0.0, 0.32))
		var sprite_bounds := Rect2(at + Vector2(-36, -82), Vector2(72, 82))
		if ArcadeArt.draw_prop(self, "elemental_grotto", element + "-" + pose, sprite_bounds, Color.WHITE, float(actor.get("facing", 1.0)) < 0.0, 0.0, Vector2(0.5, 1.0)):
			continue
		draw_circle(at + Vector2(0, -radius), radius, tint.darkened(0.18))
		draw_circle(at + Vector2(0, -radius - 2), radius * 0.84, tint)
		draw_circle(at + Vector2(-5, -radius - 5), 2.2, Color("#fff9e9"))
		draw_circle(at + Vector2(5, -radius - 5), 2.2, Color("#fff9e9"))
		draw_arc(at + Vector2(0, -radius + 5), 5.0, 0.15, PI - 0.15, 10, Color("#fff9e9"), 1.6, true)
	var title := str(level.get("title", "冰火晶洞"))
	draw_string(PlaygroundUI.font(), inner.position + Vector2(18, 31), title, HORIZONTAL_ALIGNMENT_LEFT, inner.size.x - 36, 20, ArcadeArt.FOREGROUND)


func _draw_gate_circuits(level: Dictionary) -> void:
	var pressed: Dictionary = engine.state.get("platesPressed", {})
	var opened: Dictionary = engine.state.get("gatesOpen", {})
	var plates_by_id: Dictionary = {}
	for plate in level.get("plates", []):
		plates_by_id[str(plate.id)] = plate
	for gate in level.get("gates", []):
		var rect := _normalized_rect(gate)
		var is_open := bool(opened.get(str(gate.id), false))
		var waiting_clear := not is_open and engine.is_gate_waiting_to_close(str(gate.id))
		for plate_id in gate.get("plates", []):
			var plate: Dictionary = plates_by_id.get(str(plate_id), {})
			if plate.is_empty():
				continue
			var point := _world_position(float(plate.x), float(plate.y))
			var wire := Color("#ffe9a1") if bool(pressed.get(str(plate_id), false)) else Color("#9180a6")
			var route := PackedVector2Array([point, point + Vector2(0.0, 15.0), Vector2(rect.get_center().x, point.y + 15.0), rect.get_center()])
			draw_polyline(route, Color(wire, 0.55), 2.5, true)
		if is_open:
			draw_style_box(PlaygroundUI.style(Color("#aaf0e2"), 4), Rect2(rect.position, Vector2(rect.size.x, 10.0)))
			continue
		var gate_tint := Color("#e5ba70") if waiting_clear else Color("#af91c8")
		draw_style_box(PlaygroundUI.style(Color("#514364"), 6, gate_tint, 2), rect)
		for index in 5:
			var y := rect.position.y + rect.size.y * (float(index) + 0.5) / 5.0
			draw_line(Vector2(rect.position.x + 5.0, y), Vector2(rect.end.x - 5.0, y), gate_tint, 2.5, true)
	for plate in level.get("plates", []):
		var point := _world_position(float(plate.x), float(plate.y))
		var tint := Color("#ef8e47") if str(plate.kind) == "fire" else Color("#65c4e6") if str(plate.kind) == "water" else Color("#e9ca55")
		var is_pressed := bool(pressed.get(str(plate.id), false))
		var rect := Rect2(point + Vector2(-23.0, -8.0 if is_pressed else -13.0), Vector2(46.0, 10.0))
		draw_style_box(PlaygroundUI.style(tint, 4, tint.darkened(0.48), 2), rect)
		_draw_diamond(rect.get_center(), 6.0, Color("#ffffff") if is_pressed else tint.darkened(0.42))


func _draw_controls() -> void:
	var count := 2 if int(engine.state.get("playerCount", 1)) > 1 else 1
	for player_index in count:
		_draw_button("%s_left" % player_index, "左", Color("#ef8e47") if player_index == 0 else Color("#4aa4d4"))
		_draw_button("%s_right" % player_index, "右", Color("#ef8e47") if player_index == 0 else Color("#4aa4d4"))
		_draw_button("%s_jump" % player_index, "跳", accent)
		var role := player_index if count == 2 else int(engine.state.get("active", 0))
		var label := "火晶" if role == 0 else "冰晶"
		draw_string(PlaygroundUI.font(), Vector2(_button_rects["%s_left" % player_index].position.x, _controls.position.y + 25), label, HORIZONTAL_ALIGNMENT_LEFT, 120, 18, accent)
	if count == 1:
		_draw_button("switch", "互换", accent, 15)


func _draw_button(key: String, text: String, tint: Color, font_size: int = 21) -> void:
	if not _button_rects.has(key):
		return
	var rect: Rect2 = _button_rects[key]
	var pressed := false
	for value in _pointers.values():
		pressed = pressed or str(value.get("button", "")) == key
	var fill := tint.darkened(0.10) if pressed else PlaygroundUI.mix(tint, Color.WHITE, 0.12)
	draw_style_box(PlaygroundUI.style(fill, 16, tint.darkened(0.28), 2, 3, Color(0, 0, 0, 0.12)), rect)
	draw_string(PlaygroundUI.font(), Vector2(rect.position.x, rect.position.y + rect.size.y * 0.62), text, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, font_size, PlaygroundUI.on_accent(tint))


func _gui_input(event: InputEvent) -> void:
	if not interactive or _blocked():
		return
	if event is InputEventScreenTouch and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event.canceled:
			_release_button(event.index)
			accept_event()
			return
		_last_touch_msec = Time.get_ticks_msec()
		if event.pressed:
			_press_button(event.index, event.position)
		else:
			_release_button(event.index)
		accept_event()
	elif event is InputEventScreenDrag:
		_last_touch_msec = Time.get_ticks_msec()
		_move_pointer(event.index, event.position)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if event.pressed:
			_press_button(-1, event.position)
		else:
			_release_button(-1)
		accept_event()
	elif event is InputEventMouseMotion and _pointers.has(-1):
		_move_pointer(-1, event.position)
		accept_event()


func _press_button(identifier: int, position: Vector2) -> void:
	if _pointers.has(identifier):
		return
	for key in _button_rects:
		if not (_button_rects[key] as Rect2).has_point(position):
			continue
		var key_text := str(key)
		if key_text == "switch":
			_pointers.clear()
			action_requested.emit({"type": "jump_release", "player": 0})
			action_requested.emit({"type": "jump_release", "player": 1})
			action_requested.emit({"type": "switch"})
			queue_redraw()
			return
		var player := -1
		if key_text.begins_with("0_") or key_text.begins_with("1_"):
			player = int(key_text.get_slice("_", 0))
		var axis := 0.0
		if key_text.ends_with("_left"):
			axis = -1.0
		elif key_text.ends_with("_right"):
			axis = 1.0
		_pointers[identifier] = {"button": key_text, "player": player, "axis": axis}
		if key_text.ends_with("_jump"):
			action_requested.emit({"type": "jump", "player": player})
		else:
			action_requested.emit({"type": "axis", "player": player, "axis": axis})
		queue_redraw()
		return


func _move_pointer(identifier: int, position: Vector2) -> void:
	if not _pointers.has(identifier):
		return
	var pointer: Dictionary = _pointers[identifier]
	var key := str(pointer.get("button", ""))
	if key.is_empty() or not _button_rects.has(key):
		return
	var rect: Rect2 = _button_rects[key]
	if rect.grow(14.0).has_point(position):
		return
	_release_button(identifier)


func _release_button(identifier: int) -> void:
	if not _pointers.has(identifier):
		return
	var pointer: Dictionary = _pointers[identifier]
	_pointers.erase(identifier)
	var player := int(pointer.get("player", -1))
	if not is_zero_approx(float(pointer.get("axis", 0.0))):
		var axis := 0.0
		for other in _pointers.values():
			if int(other.get("player", -1)) == player and not is_zero_approx(float(other.get("axis", 0.0))):
				axis = float(other.axis)
		action_requested.emit({"type": "axis", "player": player, "axis": axis})
	elif str(pointer.get("button", "")).ends_with("_jump"):
		action_requested.emit({"type": "jump_release", "player": player})
	queue_redraw()


func _draw_effects() -> void:
	for effect in _effects:
		if not bool(effect.get("active", false)):
			continue
		var ratio := clampf(float(effect.get("age", 0.0)) / maxf(0.02, float(effect.get("life", 0.5))), 0.0, 1.0)
		var tint: Color = effect.get("color", accent)
		var center: Vector2 = effect.get("position", Vector2.ZERO)
		draw_arc(center, 12.0 + ratio * 34.0, 0, TAU, 28, Color(tint, (1.0 - ratio) * 0.72), 3.0, true)
		if str(effect.get("kind", "")) == "drop":
			draw_line(center + Vector2(-12, -12), center + Vector2(12, 12), Color(tint, 1.0 - ratio), 3.0, true)
			draw_line(center + Vector2(12, -12), center + Vector2(-12, 12), Color(tint, 1.0 - ratio), 3.0, true)


func _add_effect(kind: String, position: Vector2, life: float, tint: Color) -> void:
	var effect: Dictionary = _effects[_effect_cursor]
	effect.active = true
	effect.kind = kind
	effect.position = position
	effect.age = 0.0
	effect.life = life
	effect.color = tint
	_effect_cursor = (_effect_cursor + 1) % _effects.size()


func _event_color(kind: String) -> Color:
	if kind == "drop":
		return Color("#d96355")
	if kind == "room":
		return Color("#e8bf4f")
	if kind == "switch":
		return accent
	return PlaygroundUI.mix(accent, Color.WHITE, 0.2)


func _normalized_rect(value: Dictionary) -> Rect2:
	var inner := _world.grow(-18.0)
	var top_left := _world_position(float(value.get("x", 0.0)), float(value.get("y", 0.0)))
	var extent := Vector2(float(value.get("w", 0.1)) * inner.size.x, float(value.get("h", 0.04)) * inner.size.y)
	return Rect2(top_left, extent)


func _world_position(x: float, y: float) -> Vector2:
	var inner := _world.grow(-18.0)
	return inner.position + Vector2(clampf(x, 0.0, 1.0) * inner.size.x, clampf(y, 0.0, 1.0) * inner.size.y)


func _draw_diamond(center: Vector2, radius: float, tint: Color) -> void:
	var points := PackedVector2Array([
		center + Vector2(0, -radius),
		center + Vector2(radius * 0.78, 0),
		center + Vector2(0, radius),
		center + Vector2(-radius * 0.78, 0),
	])
	draw_colored_polygon(points, tint)
	draw_polyline(PackedVector2Array([points[0], points[1], points[2], points[3], points[0]]), tint.lightened(0.35), 2.0, true)


func _blocked() -> bool:
	var node := get_parent()
	while node != null:
		if node is NativeGameScreen:
			return node.is_input_blocked()
		node = node.get_parent()
	return false
