class_name BumperBayField
extends Control

signal action_requested(action: Dictionary)

const MAX_EFFECTS := 48

var engine: BumperBayRules
var game_screen: NativeGameScreen
var accent := Color("#e26d3f")
var interactive := true

var _arena_rect := Rect2()
var _dash_buttons: Array = []
var _pointers: Dictionary = {}
var _clock := 0.0
var _last_touch_msec := -1000
var _effects: Array = []
var _notice := ""
var _notice_time := 0.0
var _style_cache: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(760, 500)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	clip_contents = true
	resized.connect(_request_layout)
	set_process(true)


func bind(value: BumperBayRules, screen: NativeGameScreen) -> void:
	engine = value
	game_screen = screen
	_pointers.clear()
	_effects.clear()
	_style_cache.clear()
	_request_layout()


func set_interactive(value: bool) -> void:
	interactive = value
	if not value:
		cancel_inputs()
	queue_redraw()


func cancel_inputs() -> void:
	var seats := {}
	for raw in _pointers.values():
		if raw is Dictionary:
			seats[int(raw.get("seat", 0))] = true
			if bool(raw.get("charging", false)):
				action_requested.emit({"type": "cancel", "seat": int(raw.get("seat", 0))})
	var cars_value: Variant = engine.state.get("cars", []) if engine != null else []
	if cars_value is Array and not seats.is_empty():
		for seat in seats:
			if int(seat) >= 0 and int(seat) < cars_value.size() and cars_value[int(seat)] is Dictionary:
				var car: Dictionary = cars_value[int(seat)]
				action_requested.emit({"type": "steer_release", "seat": int(seat)})
	_pointers.clear()
	queue_redraw()


func suspend_effects() -> void:
	cancel_inputs()
	_effects.clear()
	queue_redraw()


func flash_notice(text: String, seconds: float = 1.4) -> void:
	_notice = text
	_notice_time = maxf(0.2, seconds)
	queue_redraw()


func consume_events(events: Array) -> void:
	for raw in events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		var point := _world_to_pixel(Vector2(float(event.get("x", 0.5)), float(event.get("y", 0.5))))
		match str(event.get("type", "")):
			"dash":
				_push_effect("ring", point, _seat_color(int(event.get("seat", 0))), 0.34, 28.0)
			"bump":
				_push_effect("burst", point, Color("#fff0a7"), 0.38, 18.0 + float(event.get("power", 0.5)) * 10.0)
				_push_effect("ring", point, accent, 0.44, 44.0)
			"target":
				_push_effect("burst", point, Color("#ffd451"), 0.52, 30.0)
				_push_effect("ring", point, Color.WHITE, 0.42, 52.0)
			"ring_out":
				_push_effect("burst", point, Color("#70bcd1"), 0.62, 42.0)
				flash_notice("碰碰车冲出安全海域")
			"round_start":
				flash_notice("第 %s 回合开始" % int(event.get("round", 1)))
			"charge_full":
				flash_notice("冲撞蓄力已满，松手出发", 0.7)
			"complete":
				_push_effect("burst", Vector2(size.x * 0.5, size.y * 0.42), Color("#ffd451"), 0.9, 72.0)


func _request_layout() -> void:
	_layout()
	queue_redraw()


func _layout() -> void:
	if size.x < 2.0 or size.y < 2.0:
		return
	var top := 22.0
	var reserve := 92.0
	var available := Rect2(20.0, top, size.x - 40.0, maxf(120.0, size.y - top - reserve))
	var extent := minf(available.size.x, available.size.y) * 0.94
	_arena_rect = Rect2(
		available.position + (available.size - Vector2(extent, extent)) * 0.5,
		Vector2(extent, extent)
	)
	_dash_buttons.clear()
	var count := engine.players_count() if engine != null else 1
	var center_y := _arena_rect.end.y + 44.0
	for seat in count:
		var button_center := Vector2(
			_arena_rect.position.x + _arena_rect.size.x * (0.33 if count == 1 else (0.28 if seat == 0 else 0.72)),
			center_y
		)
		_dash_buttons.append({
			"seat": seat,
			"rect": Rect2(button_center - Vector2(34, 34), Vector2(68, 68)),
			"color": _seat_color(seat),
		})


func _process(delta: float) -> void:
	if _parent_paused():
		return
	_clock += delta
	_notice_time = maxf(0.0, _notice_time - delta)
	for index in range(_effects.size() - 1, -1, -1):
		var effect: Dictionary = _effects[index]
		effect.age = float(effect.age) + delta
		if float(effect.age) >= float(effect.life):
			_effects.remove_at(index)
		else:
			_effects[index] = effect
	queue_redraw()


func _parent_paused() -> bool:
	var node := get_parent()
	while node != null:
		if node is NativeGameScreen:
			return node.paused
		node = node.get_parent()
	return false


func _blocked() -> bool:
	if engine == null or str(engine.state.get("phase", "")) != "playing":
		return true
	if game_screen != null and game_screen.is_input_blocked():
		return true
	return TabletopLayout.input_blocked(self)


func _draw() -> void:
	ArcadeArt.draw_backdrop(self, "bumper_bay", Rect2(Vector2.ZERO, size), 0.08, Vector2(0.50, 0.48))
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.06, 0.08, 0.16))
	_draw_horizon()
	if engine == null or engine.state.is_empty() or str(engine.state.get("phase", "")) == "empty":
		_draw_empty()
		return
	_draw_arena()
	_draw_targets()
	_draw_cars()
	_draw_controls()
	_draw_effects()
	_draw_status()
	_draw_notice()


func _draw_horizon() -> void:
	for index in 16:
		var y := float(index) * size.y / 15.0
		draw_rect(Rect2(0, y, size.x, size.y / 15.0 + 1.0), Color(0.10, 0.23, 0.25, 0.08 + float(index) * 0.004))
	var sun_center := Vector2(size.x * 0.84, size.y * 0.17)
	draw_circle(sun_center, 54.0, Color("#ffd26c"))
	draw_circle(sun_center, 39.0, Color("#fff0a8"))
	for index in 5:
		var x := fmod(float(index) * 211.0 + _clock * (7.0 + index), size.x + 160.0) - 80.0
		var y := 70.0 + float(index % 3) * 48.0
		draw_circle(Vector2(x, y), 22.0 + float(index), Color(1, 1, 1, 0.28))


func _draw_empty() -> void:
	draw_string(
		PlaygroundUI.font(),
		Vector2(size.x * 0.5 - 150, size.y * 0.5),
		"碰碰海湾正在准备",
		HORIZONTAL_ALIGNMENT_CENTER,
		300,
		24,
		ArcadeArt.FOREGROUND
	)


func _draw_arena() -> void:
	var center := _arena_rect.get_center()
	var radius := _arena_rect.size.x * 0.5
	draw_circle(center + Vector2(0, 9), radius + 12.0, Color(0.18, 0.12, 0.08, 0.16))
	draw_circle(center, radius + 9.0, Color("#b7dfdc", 0.70))
	draw_circle(center, radius, Color("#75c8cf", 0.58))
	for ring_index in 5:
		draw_arc(
			center,
			radius * (0.22 + float(ring_index) * 0.16) + sin(_clock * 1.3 + ring_index) * 2.0,
			0,
			TAU,
			64,
			Color(1, 1, 1, 0.13),
			2.0,
			true
		)
	draw_arc(center, radius - 5.0, 0, TAU, 80, Color("#fff0c1"), 6.0, true)
	var safe_ratio := float(engine.state.arena.get("safeRadius", 0.36)) / 0.43
	draw_arc(center, radius * safe_ratio, 0, TAU, 72, Color(0.95, 0.94, 0.69, 0.36), 2.0, true)
	for raw in engine.state.arena.get("hazards", []):
		if not raw is Dictionary:
			continue
		var vortex := _world_to_pixel(Vector2(float(raw.x), float(raw.y)))
		var vortex_radius := float(raw.radius) * _arena_rect.size.x
		for ring_index in 3:
			var start := _clock * 1.4 + float(raw.get("phase", 0.0)) + float(ring_index) * 0.5
			draw_arc(vortex, vortex_radius * (0.35 + float(ring_index) * 0.25), start, start + PI * 1.25, 32, Color(0.26, 0.54, 0.68, 0.68), 3.0, true)
	for marker in 12:
		var angle := TAU * float(marker) / 12.0 + _clock * 0.02
		var point := center + Vector2(cos(angle), sin(angle)) * (radius - 14.0)
		var tangent := Vector2(-sin(angle), cos(angle))
		draw_line(point - tangent * 8.0, point + tangent * 8.0, Color("#e27d46"), 3.0, true)
	if bool(engine.state.get("roundOver", false)):
		draw_style_box(
			_style(Color(0.08, 0.16, 0.18, 0.72), 20, Color.TRANSPARENT, 0),
			Rect2(center - Vector2(190, 38), Vector2(380, 76))
		)
		draw_string(
			PlaygroundUI.font(),
			center + Vector2(-170, 9),
			"下一回合准备…",
			HORIZONTAL_ALIGNMENT_CENTER,
			340,
			24,
			Color("#fff4cf")
		)


func _draw_targets() -> void:
	var targets_value: Variant = engine.state.get("targets", [])
	if not targets_value is Array:
		return
	for raw in targets_value:
		if not raw is Dictionary or bool(raw.get("taken", false)):
			continue
		var target: Dictionary = raw
		var center := _world_to_pixel(Vector2(
			float(target.get("currentX", target.get("x", 0.5))),
			float(target.get("currentY", target.get("y", 0.5)))
		))
		var pulse := 0.92 + sin(_clock * 3.2 + float(target.get("phase", 0.0))) * 0.08
		draw_circle(center, 22.0 * pulse, Color(1.0, 0.78, 0.20, 0.18))
		_draw_star(center, 14.0 * pulse, Color("#ffd34e"), Color("#fff2ab"), _clock * 0.4)


func _draw_cars() -> void:
	var cars_value: Variant = engine.state.get("cars", [])
	if not cars_value is Array:
		return
	for raw in cars_value:
		if not raw is Dictionary:
			continue
		var car: Dictionary = raw
		var seat := int(car.get("seat", 0))
		var center := _world_to_pixel(Vector2(float(car.get("x", 0.5)), float(car.get("y", 0.5))))
		var velocity := Vector2(float(car.get("vx", 0.0)), float(car.get("vy", 0.0)))
		var angle := float(car.get("heading", 0.0)) + PI * 0.5
		var tint := Color("#e8b24c") if bool(car.get("cpu", false)) else _seat_color(seat)
		if float(car.get("edgeDanger", 0.0)) > 0.5:
			draw_arc(center, 35.0 + sin(_clock * 10.0) * 3.0, 0, TAU, 32, Color("#ffc46b"), 4.0, true)
		if float(car.get("charge", 0.0)) > 0.0:
			draw_arc(center, 40.0, -PI * 0.5, -PI * 0.5 + TAU * float(car.charge), 36, Color("#fff0a4"), 5.0, true)
		for trail_index in 3:
			var ghost := center - velocity.normalized() * 18.0 * float(trail_index + 1) if velocity.length_squared() > 0.001 else center
			draw_circle(ghost, 24.0 - float(trail_index) * 4.0, Color(tint, 0.08 - float(trail_index) * 0.018))
		if ArcadeArt.draw_prop(self, "bumper_bay", "actor", Rect2(center - Vector2(36, 36), Vector2(72, 72)), tint.lightened(0.25), false, angle):
			var dash_ready := float(car.get("dashReady", 0.0))
			if dash_ready > 0.0:
				draw_arc(center, 34, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - dash_ready / maxf(0.1, float(engine.state.arena.get("dashCooldown", 1.25)))), 28, Color(tint, 0.72), 3.0, true)
			continue
		draw_set_transform(center + Vector2(0, 7), angle, Vector2.ONE)
		draw_style_box(_style(Color(0.16, 0.12, 0.10, 0.18), 16, Color.TRANSPARENT, 0), Rect2(-30, -19, 60, 38))
		draw_set_transform(center, angle, Vector2.ONE)
		draw_style_box(_style(tint, 16, Color("#fff8dc"), 4), Rect2(-30, -19, 60, 38))
		draw_rect(Rect2(-20, -24, 40, 10), tint.darkened(0.22))
		draw_circle(Vector2.ZERO, 10, Color("#fff5d7"))
		draw_circle(Vector2.ZERO, 6, tint.darkened(0.22))
		draw_circle(Vector2(-22, -17), 5, Color("#3a3130"))
		draw_circle(Vector2(22, -17), 5, Color("#3a3130"))
		draw_circle(Vector2(-22, 17), 5, Color("#3a3130"))
		draw_circle(Vector2(22, 17), 5, Color("#3a3130"))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var dash_ready := float(car.get("dashReady", 0.0))
		if dash_ready > 0.0:
			draw_arc(center, 34, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - dash_ready / maxf(0.1, float(engine.state.arena.get("dashCooldown", 1.25)))), 28, Color(tint, 0.72), 3.0, true)


func _draw_controls() -> void:
	for raw in _dash_buttons:
		var entry: Dictionary = raw
		var rect: Rect2 = entry.rect
		var tint: Color = entry.color
		var seat := int(entry.seat)
		var car: Dictionary = engine.state.cars[seat]
		var ready := float(car.get("dashReady", 0.0)) <= 0.0
		var charge := float(car.get("charge", 0.0))
		draw_circle(rect.get_center() + Vector2(0, 4), rect.size.x * 0.5, Color(0.16, 0.10, 0.08, 0.16))
		draw_circle(rect.get_center(), rect.size.x * 0.5, tint if ready else PlaygroundUI.mix(tint, Color.WHITE, 0.62))
		draw_arc(rect.get_center(), rect.size.x * 0.46, 0, TAU, 34, Color("#fff9df"), 3.0, true)
		if charge > 0.0:
			draw_arc(rect.get_center(), rect.size.x * 0.44, -PI * 0.5, -PI * 0.5 + TAU * charge, 36, Color("#fff1a2"), 5.0, true)
		for streak in 3:
			var streak_y := rect.get_center().y - 20.0 + float(streak) * 7.0
			draw_line(Vector2(rect.get_center().x - 17.0, streak_y), Vector2(rect.get_center().x - 4.0, streak_y), Color(1, 1, 1, 0.52), 2.0, true)
		draw_string(
			PlaygroundUI.font(),
			Vector2(rect.position.x, rect.position.y + 40),
			"冲",
			HORIZONTAL_ALIGNMENT_CENTER,
			rect.size.x,
			24,
			Color.WHITE if ready else PlaygroundUI.INK_SOFT
		)
		draw_string(
			PlaygroundUI.font(),
			Vector2(rect.position.x - 24, rect.position.y - 8),
			"玩家一" if seat == 0 else "按住蓄力",
			HORIZONTAL_ALIGNMENT_CENTER,
			rect.size.x + 48,
			15,
			tint
		)
	for pointer_id in _pointers:
		var pointer: Dictionary = _pointers[pointer_id]
		var point: Vector2 = pointer.get("position", Vector2.ZERO)
		var tint := _seat_color(int(pointer.get("seat", 0)))
		draw_circle(point, 28.0 + sin(_clock * 4.0) * 3.0, Color(tint, 0.12))
		draw_arc(point, 22.0, 0, TAU, 28, Color(tint, 0.72), 2.0, true)


func _draw_effects() -> void:
	for raw in _effects:
		var effect: Dictionary = raw
		var ratio := clampf(float(effect.age) / maxf(0.01, float(effect.life)), 0.0, 1.0)
		var point: Vector2 = effect.position
		var tint: Color = effect.color
		if str(effect.kind) == "ring":
			draw_arc(point, float(effect.size) * (0.35 + ratio * 0.9), 0, TAU, 34, Color(tint, 1.0 - ratio), 3.0, true)
		else:
			for index in 10:
				var angle := TAU * float(index) / 10.0 + float(index % 2) * 0.18
				var radius := float(effect.size) * (0.22 + ratio * 0.78)
				draw_circle(point + Vector2(cos(angle), sin(angle)) * radius, 4.0 * (1.0 - ratio), Color(tint, 1.0 - ratio))


func _draw_status() -> void:
	var status := "撞亮全部浮标" if engine.players_count() == 1 else "把对手推出安全圈"
	draw_string(
		PlaygroundUI.font(),
		Vector2(24, 32),
		"%s · 剩余 %02d:%02d" % [status, int(float(engine.state.timeLeft)) / 60, int(float(engine.state.timeLeft)) % 60],
		HORIZONTAL_ALIGNMENT_LEFT,
		size.x - 48,
		18,
		ArcadeArt.FOREGROUND
	)
	if engine.players_count() == 2:
		var wins: Array = engine.state.get("wins", [0, 0])
		draw_string(
			PlaygroundUI.font(),
			Vector2(size.x - 190, 32),
			"局分 %s : %s" % [int(wins[0]), int(wins[1])],
			HORIZONTAL_ALIGNMENT_RIGHT,
			166,
			18,
			ArcadeArt.MUTED
		)
	else:
		draw_string(PlaygroundUI.font(), Vector2(size.x - 260, 32), "训练车会守内线，但不会读取你的输入", HORIZONTAL_ALIGNMENT_RIGHT, 236, 14, ArcadeArt.MUTED)


func _draw_notice() -> void:
	if _notice_time <= 0.0 or _notice.is_empty():
		return
	var alpha := clampf(_notice_time / 0.35, 0.0, 1.0)
	var width := 420.0
	var rect := Rect2(Vector2((size.x - width) * 0.5, _arena_rect.end.y - 64.0), Vector2(width, 48))
	draw_style_box(_style(Color(0.10, 0.16, 0.16, 0.84 * alpha), 18, Color.TRANSPARENT, 0), rect)
	draw_string(
		PlaygroundUI.font(),
		rect.position + Vector2(18, 31),
		_notice,
		HORIZONTAL_ALIGNMENT_CENTER,
		rect.size.x - 36,
		19,
		Color(1, 0.94, 0.78, alpha)
	)


func _gui_input(event: InputEvent) -> void:
	if not interactive or _blocked():
		cancel_inputs()
		return
	if event is InputEventScreenTouch:
		if event.canceled:
			cancel_inputs()
			accept_event()
			return
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		accept_event()
		if event.pressed:
			_pointer_down(event.index, event.position)
		else:
			_pointer_up(event.index)
	elif event is InputEventScreenDrag:
		_last_touch_msec = Time.get_ticks_msec()
		if _pointers.has(event.index):
			_pointer_move(event.index, event.position)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		accept_event()
		if event.pressed:
			_pointer_down(-1, event.position)
		else:
			_pointer_up(-1)
	elif event is InputEventMouseMotion and _pointers.has(-1):
		if Time.get_ticks_msec() - _last_touch_msec >= 500:
			_pointer_move(-1, event.position)
		accept_event()


func _pointer_down(identifier: int, position: Vector2) -> void:
	for raw in _dash_buttons:
		var entry: Dictionary = raw
		var rect: Rect2 = entry.get("rect", Rect2())
		if rect.grow(8.0).has_point(position):
			_pointers[identifier] = {"seat": int(entry.seat), "position": position, "charging": true}
			action_requested.emit({"type": "charge", "seat": int(entry.seat)})
			return
	if not _arena_rect.has_point(position):
		return
	var seat := 0
	if engine.players_count() == 2:
		seat = 0 if position.x < _arena_rect.get_center().x else 1
	for raw in _pointers.values():
		if raw is Dictionary and int(raw.get("seat", -1)) == seat:
			return
	_pointers[identifier] = {"seat": seat, "position": position}
	_emit_steer(seat, position)


func _pointer_up(identifier: int) -> void:
	if not _pointers.has(identifier):
		return
	var pointer: Dictionary = _pointers[identifier]
	_pointers.erase(identifier)
	if bool(pointer.get("charging", false)):
		action_requested.emit({"type": "dash_release", "seat": int(pointer.get("seat", 0))})
	else:
		action_requested.emit({"type": "steer_release", "seat": int(pointer.get("seat", 0))})


func _pointer_move(identifier: int, position: Vector2) -> void:
	if not _pointers.has(identifier):
		return
	var pointer: Dictionary = _pointers[identifier]
	pointer.position = position
	_pointers[identifier] = pointer
	_emit_steer(int(pointer.seat), position)


func _emit_steer(seat: int, position: Vector2) -> void:
	var world := _pixel_to_world(position)
	action_requested.emit({"type": "steer", "seat": seat, "x": world.x, "y": world.y})


func _world_to_pixel(world: Vector2) -> Vector2:
	return _arena_rect.position + world * _arena_rect.size


func _pixel_to_world(pixel: Vector2) -> Vector2:
	var normalized := (pixel - _arena_rect.position) / _arena_rect.size
	var offset := normalized - Vector2(0.5, 0.5)
	var max_radius := 0.5
	if offset.length() > max_radius:
		offset = offset.normalized() * max_radius
	normalized = Vector2(0.5, 0.5) + offset
	return Vector2(clampf(normalized.x, 0.06, 0.94), clampf(normalized.y, 0.06, 0.94))


func _seat_color(seat: int) -> Color:
	if engine != null and seat >= 0 and seat < engine.state.get("players", []).size():
		return PlaygroundUI.color(str(engine.state.players[seat].get("color", "#e26d3f")))
	return Color("#e26d3f") if seat == 0 else Color("#3f79b8")


func _push_effect(kind: String, point: Vector2, color: Color, life: float, effect_size: float) -> void:
	_effects.append({
		"kind": kind,
		"position": point,
		"color": color,
		"life": life,
		"age": 0.0,
		"size": effect_size,
	})
	while _effects.size() > MAX_EFFECTS:
		_effects.pop_front()


func _draw_star(center: Vector2, radius: float, fill: Color, outline: Color, rotation: float) -> void:
	var points := PackedVector2Array()
	for index in 10:
		var angle := rotation - PI * 0.5 + TAU * float(index) / 10.0
		var length := radius if index % 2 == 0 else radius * 0.46
		points.append(center + Vector2(cos(angle), sin(angle)) * length)
	draw_colored_polygon(points, fill)
	var border := points.duplicate()
	border.append(points[0])
	draw_polyline(border, outline, 1.7, true)


func _style(fill: Color, radius: int, border: Color, width: int) -> StyleBoxFlat:
	var key := "%s|%s|%s|%s" % [fill, radius, border, width]
	if _style_cache.has(key):
		return _style_cache[key]
	var value := PlaygroundUI.style(fill, radius, border, width)
	_style_cache[key] = value
	return value
