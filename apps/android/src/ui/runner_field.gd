class_name RunnerField
extends Control

signal jump_requested
signal slide_requested

const PLAYER_X := 0.20

var engine
var accent := Color("#5d743c")
var soft := Color("#e8f0da")
var interactive := true

var _pointer_start := Vector2.ZERO
var _pressing := false
var _touch_index := -1
var _mouse_down := false
var _last_touch_msec := -1000
var _clock := 0.0
var _effects: Array = []


func _ready() -> void:
	custom_minimum_size = Vector2(760, 560)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	set_process(true)
	resized.connect(queue_redraw)


func bind(value) -> void:
	engine = value
	_effects.clear()
	queue_redraw()


func set_interaction_enabled(value: bool) -> void:
	interactive = value
	if not value:
		cancel_gesture()
	queue_redraw()


func cancel_gesture() -> void:
	_pressing = false
	_touch_index = -1
	_mouse_down = false


func consume_events(events: Array) -> void:
	for raw in events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		var event_type := str(event.get("type", ""))
		if event_type in ["hit", "coin", "chunk"]:
			_effects.append({
				"type": event_type,
				"x": float(event.get("x", 0.5)),
				"y": float(event.get("y", 0.5)),
				"age": 0.0,
				"life": 0.38,
			})
	while _effects.size() > 24:
		_effects.pop_front()


func _process(delta: float) -> void:
	_clock += delta
	for effect in _effects:
		effect.age = float(effect.get("age", 0.0)) + delta
	_effects = _effects.filter(func(effect): return float(effect.get("age", 0.0)) < float(effect.get("life", 0.38)))
	if not _effects.is_empty():
		queue_redraw()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		cancel_gesture()


func _blocked() -> bool:
	if engine == null or str(engine.state.get("phase", "")) != "playing":
		return true
	var owner := get_parent()
	while owner != null:
		if owner is NativeGameScreen:
			return owner.is_input_blocked()
		owner = owner.get_parent()
	return false


func _gui_input(event: InputEvent) -> void:
	if not interactive or _blocked():
		cancel_gesture()
		return
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		if event.pressed:
			if _pressing:
				accept_event()
				return
			_touch_index = event.index
			_pressing = true
			_pointer_start = event.position
		elif event.index == _touch_index:
			_finish_gesture(event.position)
			_touch_index = -1
		accept_event()
	elif event is InputEventScreenDrag:
		_last_touch_msec = Time.get_ticks_msec()
		if _pressing and event.index == _touch_index and event.position.y - _pointer_start.y > 0.07 * size.y:
			_pressing = false
			slide_requested.emit()
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if event.pressed:
			if _pressing:
				accept_event()
				return
			_mouse_down = true
			_pressing = true
			_pointer_start = event.position
		else:
			_finish_gesture(event.position)
			_mouse_down = false
		accept_event()


func _finish_gesture(position: Vector2) -> void:
	if not _pressing:
		return
	_pressing = false
	var delta := position - _pointer_start
	if delta.y > size.y * 0.07 and absf(delta.y) > absf(delta.x):
		slide_requested.emit()
	else:
		jump_requested.emit()


func _draw() -> void:
	if engine == null or engine.state.is_empty() or size.x < 10.0 or size.y < 10.0:
		return
	_draw_background()
	_draw_objects()
	_draw_player()
	_draw_effects()
	_draw_footer()


func _point(x: float, y: float) -> Vector2:
	return Vector2(x * size.x, y * size.y)


func _draw_background() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#ddf1ec"))
	draw_rect(Rect2(0, size.y * 0.78, size.x, size.y * 0.22), Color("#b4d28f"))
	for index in 6:
		var x := fmod(float(index) * 0.21 + 0.04, 1.0) * size.x
		var base := size.y * (0.22 + float(index % 2) * 0.08)
		draw_circle(Vector2(x, base), size.y * 0.10, Color("#8bbf86", 0.55))
		draw_circle(Vector2(x + size.x * 0.055, base + 8), size.y * 0.075, Color("#73ad76", 0.55))
	for index in 9:
		var x := fmod(float(index) * 0.137 + 0.03, 1.0) * size.x
		var y := (0.54 + float(index % 3) * 0.055) * size.y
		draw_line(Vector2(x, y), Vector2(x - 12, y - 25), Color("#5d9c62", 0.36), 3.0, true)
	draw_line(Vector2(0, size.y * 0.80), Vector2(size.x, size.y * 0.80), Color("#668f54"), 4.0, true)


func _draw_objects() -> void:
	for raw in engine.state.get("objects", []):
		if not raw is Dictionary:
			continue
		var object: Dictionary = raw
		var center := _point(float(object.get("x", 0.5)), float(object.get("y", 0.5)))
		if str(object.get("type", "")) == "coin":
			draw_circle(center, size.y * 0.026, Color("#f7c64e"))
			draw_circle(center, size.y * 0.016, Color("#fff1aa"))
			continue
		var kind := str(object.get("kind", "low"))
		if kind == "high":
			draw_line(center + Vector2(-size.y * 0.055, -size.y * 0.15), center + Vector2(size.y * 0.055, -size.y * 0.15), Color("#86513c"), 12.0, true)
			draw_line(center + Vector2(-size.y * 0.035, -size.y * 0.15), center + Vector2(-size.y * 0.035, -size.y * 0.03), Color("#86513c"), 8.0, true)
		else:
			draw_style_box(PlaygroundUI.style(Color("#c98258"), 10, Color("#8f5036"), 2), Rect2(center + Vector2(-size.y * 0.045, -size.y * 0.10), Vector2(size.y * 0.09, size.y * 0.10)))


func _draw_player() -> void:
	var player: Dictionary = engine.state.get("player", {})
	var base := _point(PLAYER_X, 0.80 + float(player.get("y", 0.0)))
	var height := size.y * 0.075
	var tint := accent
	if float(player.get("invuln", 0.0)) > 0.0 and int(_clock * 16.0) % 2 == 0:
		tint = accent.lightened(0.45)
	if bool(player.get("sliding", false)):
		draw_style_box(PlaygroundUI.style(tint, 10, tint.darkened(0.28), 2), Rect2(base + Vector2(-height * 0.62, -height * 0.30), Vector2(height * 1.24, height * 0.30)))
	else:
		draw_circle(base + Vector2(0, -height * 0.52), height * 0.26, Color("#f4cf9b"))
		draw_style_box(PlaygroundUI.style(tint, 10, tint.darkened(0.28), 2), Rect2(base + Vector2(-height * 0.28, -height * 0.46), Vector2(height * 0.56, height * 0.46)))
		draw_circle(base + Vector2(-height * 0.12, -height * 0.72), height * 0.05, Color("#5c4636"))
		draw_circle(base + Vector2(height * 0.12, -height * 0.72), height * 0.05, Color("#5c4636"))
		draw_line(base + Vector2(-height * 0.32, -height * 0.18), base + Vector2(-height * 0.58, height * 0.06), tint.darkened(0.22), maxf(2.0, height * 0.08), true)
		draw_line(base + Vector2(height * 0.32, -height * 0.18), base + Vector2(height * 0.58, height * 0.06), tint.darkened(0.22), maxf(2.0, height * 0.08), true)


func _draw_effects() -> void:
	for raw in _effects:
		if not raw is Dictionary:
			continue
		var effect: Dictionary = raw
		var ratio := clampf(float(effect.get("age", 0.0)) / maxf(0.01, float(effect.get("life", 0.38))), 0.0, 1.0)
		var center := _point(float(effect.get("x", 0.5)), 0.80)
		var color := Color("#e7aa4d") if str(effect.get("type", "")) == "coin" else Color("#d36a58")
		draw_arc(center, size.y * (0.03 + ratio * 0.07), 0, TAU, 20, Color(color, 0.62 * (1.0 - ratio)), 2.5, true)


func _draw_footer() -> void:
	var font := PlaygroundUI.font()
	draw_string(font, Vector2(24, 34), "轻点跳 · 下滑滑铲", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(accent.darkened(0.28), 0.62))
	draw_string(font, Vector2(24, size.y - 26), "收集金币，越过木桩和树枝", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(accent.darkened(0.28), 0.54))
