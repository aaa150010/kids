class_name MoleField
extends Control

signal hole_pressed(hole: int)

var engine
var accent := Color("#a96b3f")
var soft := Color("#f4e4d4")
var interactive := true

var _press_hole := -1
var _press_position := Vector2.ZERO
var _last_touch_msec := -1000
var _clock := 0.0
var _hit_flash := 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(720, 460)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	set_process(true)
	resized.connect(queue_redraw)


func bind(value) -> void:
	engine = value
	_press_hole = -1
	queue_redraw()


func set_interactive(value: bool) -> void:
	interactive = value
	if not value:
		cancel_gesture()
	queue_redraw()


func cancel_gesture() -> void:
	_press_hole = -1
	queue_redraw()


func flash_hit() -> void:
	_hit_flash = 0.16
	queue_redraw()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		cancel_gesture()


func _process(delta: float) -> void:
	_clock += delta
	_hit_flash = maxf(0.0, _hit_flash - delta)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not interactive or _blocked():
		cancel_gesture()
		return
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		if event.pressed:
			_press_hole = _hole_at(event.position)
			_press_position = event.position
		else:
			_release(event.position)
		accept_event()
	elif event is InputEventScreenDrag:
		_last_touch_msec = Time.get_ticks_msec()
		if _press_position.distance_to(event.position) > 20.0:
			_press_hole = -1
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if event.pressed:
			_press_hole = _hole_at(event.position)
			_press_position = event.position
		else:
			_release(event.position)
		accept_event()
	elif event is InputEventMouseMotion and _press_hole >= 0:
		if _press_position.distance_to(event.position) > 20.0:
			_press_hole = -1
		accept_event()


func _release(point: Vector2) -> void:
	var released := _hole_at(point)
	var pressed := _press_hole
	_press_hole = -1
	if pressed >= 0 and released == pressed:
		hole_pressed.emit(released)
	queue_redraw()


func _blocked() -> bool:
	if engine == null or str(engine.state.get("phase", "")) != "playing":
		return true
	var owner := get_parent()
	while owner != null:
		if owner is NativeGameScreen:
			return owner.is_input_blocked()
		owner = owner.get_parent()
	return false


func _hole_rects() -> Array[Rect2]:
	var cols := int(engine.config.get("columns", 3))
	var rows := int(engine.config.get("rows", 3))
	var margin := clampf(minf(size.x, size.y) * 0.08, 20.0, 48.0)
	var gap := clampf(minf(size.x, size.y) * 0.035, 10.0, 26.0)
	var available := Vector2(size.x - margin * 2.0, size.y - margin * 2.0)
	var cell := minf(
		(available.x - gap * float(maxi(0, cols - 1))) / float(cols),
		(available.y - gap * float(maxi(0, rows - 1))) / float(rows)
	)
	var extent := Vector2(
		cell * float(cols) + gap * float(maxi(0, cols - 1)),
		cell * float(rows) + gap * float(maxi(0, rows - 1))
	)
	var origin := (size - extent) * 0.5
	var result: Array[Rect2] = []
	for row in rows:
		for col in cols:
			result.append(Rect2(origin + Vector2(float(col) * (cell + gap), float(row) * (cell + gap)), Vector2(cell, cell)))
	return result


func _hole_at(point: Vector2) -> int:
	var rects := _hole_rects()
	for index in rects.size():
		if rects[index].grow(8.0).has_point(point):
			return index
	return -1


func _draw() -> void:
	if engine == null or size.x <= 1.0 or size.y <= 1.0:
		return
	draw_style_box(
		PlaygroundUI.style(PlaygroundUI.mix(soft, Color.WHITE, 0.24), 28, PlaygroundUI.mix(accent, Color.WHITE, 0.50), 2, 8, Color(0.06, 0.04, 0.03, 0.12)),
		Rect2(Vector2(8, 8), size - Vector2(16, 16))
	)
	var rects := _hole_rects()
	for index in rects.size():
		_draw_hole(rects[index], index)
	for raw in engine.state.get("active", []):
		if raw is Dictionary:
			_draw_mole(rects, raw)
	_draw_header_hint()


func _draw_hole(rect: Rect2, index: int) -> void:
	var center := rect.get_center() + Vector2(0, rect.size.y * 0.18)
	var pressed := index == _press_hole
	draw_set_transform(center, 0.0, Vector2(1.0, 0.38))
	draw_circle(Vector2.ZERO, rect.size.x * 0.38, Color("#5a3a2a", 0.25))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if pressed:
		draw_circle(center, rect.size.x * 0.30, Color(accent, 0.16))
	# A shallow layered hole gives the 4399-style read without using third-party art.
	draw_arc(center, rect.size.x * 0.34, 0.1, PI - 0.1, 24, Color("#7f5435", 0.68), maxf(2.0, rect.size.x * 0.045), true)
	draw_arc(center + Vector2(0, -4), rect.size.x * 0.28, 0.1, PI - 0.1, 24, Color("#d7ae72", 0.54), maxf(1.5, rect.size.x * 0.025), true)
	draw_string(PlaygroundUI.font(), rect.position + Vector2(10, 22), str(index + 1), HORIZONTAL_ALIGNMENT_LEFT, 24, maxi(11, int(rect.size.x * 0.075)), Color(PlaygroundUI.INK_SOFT, 0.55))


func _draw_mole(rects: Array[Rect2], raw: Dictionary) -> void:
	var hole := int(raw.get("hole", -1))
	if hole < 0 or hole >= rects.size():
		return
	var rect := rects[hole]
	var kind := str(raw.get("kind", "mole"))
	var born := float(raw.get("bornAt", 0.0))
	var expires := float(raw.get("expiresAt", born + 1.0))
	var now := float(engine.state.get("elapsed", 0.0))
	var life_ratio := clampf(1.0 - (now - born) / maxf(0.1, expires - born), 0.0, 1.0)
	var center := rect.get_center() - Vector2(0, rect.size.y * 0.08)
	var rise := (1.0 - life_ratio) * rect.size.y * 0.14
	center.y += rise
	if kind == "bomb":
		draw_circle(center, rect.size.x * 0.28, Color("#34363b"))
		draw_arc(center, rect.size.x * 0.31, 0, TAU, 24, Color("#e3b657"), maxf(2.0, rect.size.x * 0.025), true)
		draw_line(center + Vector2(rect.size.x * 0.15, -rect.size.x * 0.24), center + Vector2(rect.size.x * 0.28, -rect.size.x * 0.38), Color("#e3b657"), maxf(2.0, rect.size.x * 0.025), true)
		draw_circle(center + Vector2(rect.size.x * 0.30, -rect.size.x * 0.40), rect.size.x * 0.07, Color("#f2cf66"))
		return
	var tint := Color("#c98750") if kind == "mole" else Color("#e6b947")
	draw_circle(center, rect.size.x * 0.27, tint)
	draw_circle(center + Vector2(-rect.size.x * 0.09, -rect.size.x * 0.04), rect.size.x * 0.035, Color("#4f3124"))
	draw_circle(center + Vector2(rect.size.x * 0.09, -rect.size.x * 0.04), rect.size.x * 0.035, Color("#4f3124"))
	draw_arc(center + Vector2(0, rect.size.x * 0.06), rect.size.x * 0.10, 0.15, PI - 0.15, 12, Color("#4f3124"), maxf(1.5, rect.size.x * 0.018), true)
	if kind == "golden":
		draw_arc(center, rect.size.x * 0.33, 0, TAU, 24, Color(1, 0.88, 0.35, 0.72), maxf(2.0, rect.size.x * 0.035), true)
	_draw_hat(center + Vector2(0, -rect.size.x * 0.22), rect.size.x * 0.28, tint.darkened(0.18))
	if _hit_flash > 0.0:
		draw_circle(center, rect.size.x * 0.36, Color(1.0, 0.88, 0.48, _hit_flash * 1.6))


func _draw_hat(origin: Vector2, width: float, tint: Color) -> void:
	draw_colored_polygon(PackedVector2Array([
		origin + Vector2(-width * 0.52, 0),
		origin + Vector2(width * 0.52, 0),
		origin + Vector2(width * 0.32, -width * 0.28),
		origin + Vector2(-width * 0.32, -width * 0.28),
	]), tint)
	draw_rect(Rect2(origin + Vector2(-width * 0.72, -width * 0.04), Vector2(width * 1.44, width * 0.11)), tint.darkened(0.20))


func _draw_header_hint() -> void:
	var text := "点地鼠！金色地鼠更值分，炸弹不要点"
	draw_string(PlaygroundUI.font(), Vector2(24, 26), text, HORIZONTAL_ALIGNMENT_LEFT, size.x - 48, 15, Color(PlaygroundUI.INK_SOFT, 0.74))
