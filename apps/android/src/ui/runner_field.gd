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
var _shake := Vector2.ZERO
var _shake_time := 0.0
var _banner := ""
var _banner_time := 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(760, 560)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	set_process(true)
	resized.connect(queue_redraw)


func bind(value) -> void:
	engine = value
	_effects.clear()
	_shake = Vector2.ZERO
	_shake_time = 0.0
	_banner = ""
	_banner_time = 0.0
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
		if event_type in ["hit", "coin", "chunk", "stage", "magnet", "shield", "finished"]:
			_effects.append({
				"type": event_type,
				"x": float(event.get("x", 0.5)),
				"y": float(event.get("y", 0.5)),
				"age": 0.0,
				"life": 0.62 if event_type in ["stage", "magnet", "shield"] else 0.46,
				"data": event.duplicate(true),
			})
			if event_type in ["hit", "finished"]:
				_shake_time = maxf(_shake_time, 0.24)
			elif event_type in ["stage", "shield"]:
				_banner = "进入第 %s 阶段" % int(event.get("stage", 1)) if event_type == "stage" else "星星护盾出现"
				_banner_time = 1.0
	while _effects.size() > 32:
		_effects.pop_front()


func flash_action(kind: String) -> void:
	var player: Dictionary = engine.state.get("player", {}) if engine != null else {}
	_effects.append({
		"type": "jump_input" if kind == "jump" else "slide_input",
		"x": PLAYER_X,
		"y": float(player.get("y", 0.0)),
		"age": 0.0,
		"life": 0.32,
		"data": {},
	})
	queue_redraw()


func _process(delta: float) -> void:
	if _parent_paused():
		return
	_clock += delta
	_shake_time = maxf(0.0, _shake_time - delta)
	_shake = Vector2.ZERO if _shake_time <= 0.0 else Vector2(
		randf_range(-1.0, 1.0) * _shake_time * 18.0,
		randf_range(-1.0, 1.0) * _shake_time * 18.0
	)
	_banner_time = maxf(0.0, _banner_time - delta)
	for effect in _effects:
		effect.age = float(effect.get("age", 0.0)) + delta
	for index in range(_effects.size() - 1, -1, -1):
		if float(_effects[index].get("age", 0.0)) >= float(_effects[index].get("life", 0.38)):
			_effects.remove_at(index)
	if not _effects.is_empty() or _shake_time > 0.0 or _banner_time > 0.0 or (engine != null and str(engine.state.get("phase", "")) == "playing"):
		queue_redraw()


func _parent_paused() -> bool:
	var owner := get_parent()
	while owner != null:
		if owner is NativeGameScreen:
			return owner.paused
		owner = owner.get_parent()
	return false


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
	_draw_speed_lines()
	_draw_objects()
	_draw_player()
	_draw_effects()
	_draw_input_feedback()
	_draw_banner()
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


func _draw_speed_lines() -> void:
	var distance := float(engine.state.get("distance", 0.0))
	var speed_mix := clampf(distance / 40.0, 0.15, 0.75)
	for index in 12:
		var y := fmod(float(index) * 71.0 + _clock * (110.0 + distance * 0.8), maxf(1.0, size.y * 0.72))
		var length := 18.0 + float(index % 4) * 11.0 + speed_mix * 20.0
		var x := fmod(float(index) * 137.0 - _clock * (180.0 + distance), size.x + length * 2.0) - length
		draw_line(
			Vector2(x, y),
			Vector2(x + length, y),
			Color(1, 1, 1, 0.12 + speed_mix * 0.10),
			1.5 + float(index % 2),
			true
		)


func _draw_objects() -> void:
	for raw in engine.state.get("objects", []):
		if not raw is Dictionary:
			continue
		var object: Dictionary = raw
		var center := _point(float(object.get("x", 0.5)), float(object.get("y", 0.5))) + _shake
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
	var base := _point(PLAYER_X, 0.80 + float(player.get("y", 0.0))) + _shake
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
		var center := _point(float(effect.get("x", 0.5)), 0.80) + _shake
		var color := Color("#e7aa4d") if str(effect.get("type", "")) == "coin" else Color("#d36a58")
		draw_arc(center, size.y * (0.03 + ratio * 0.07), 0, TAU, 20, Color(color, 0.62 * (1.0 - ratio)), 2.5, true)
		if str(effect.get("type", "")) == "coin":
			for spark_index in 5:
				var angle := TAU * float(spark_index) / 5.0 + _clock
				var radius := size.y * (0.025 + ratio * 0.075)
				draw_circle(center + Vector2(cos(angle), sin(angle)) * radius, 2.4 * (1.0 - ratio), Color(color, 1.0 - ratio))
		elif str(effect.get("type", "")) == "hit":
			draw_line(center + Vector2(-16, -12), center + Vector2(16, 12), Color(color, (1.0 - ratio) * 0.8), 4.0, true)
			draw_line(center + Vector2(16, -12), center + Vector2(-16, 12), Color(color, (1.0 - ratio) * 0.8), 4.0, true)
		elif str(effect.get("type", "")) == "jump_input":
			for index in 6:
				var angle := PI + TAU * float(index) / 12.0
				var endpoint := center + Vector2(cos(angle), sin(angle)) * size.y * (0.025 + ratio * 0.07)
				draw_line(center, endpoint, Color(accent, (1.0 - ratio) * 0.62), 2.0, true)
		elif str(effect.get("type", "")) == "slide_input":
			draw_line(center + Vector2(-34, 12), center + Vector2(34, 12), Color(accent, (1.0 - ratio) * 0.60), 3.0, true)


func _draw_input_feedback() -> void:
	if not _pressing:
		return
	draw_arc(_pointer_start, 24.0 + sin(_clock * 10.0) * 3.0, 0, TAU, 26, Color(accent, 0.48), 3.0, true)
	draw_line(_pointer_start + Vector2(-10, 0), _pointer_start + Vector2(10, 0), Color(accent, 0.60), 2.0, true)
	draw_line(_pointer_start + Vector2(0, -10), _pointer_start + Vector2(0, 10), Color(accent, 0.60), 2.0, true)


func _draw_banner() -> void:
	if _banner_time <= 0.0 or _banner.is_empty():
		return
	var alpha := clampf(_banner_time / 0.28, 0.0, 1.0)
	var font := PlaygroundUI.font()
	var width := font.get_string_size(_banner, HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x + 44.0
	var rect := Rect2(Vector2((size.x - width) * 0.5, 22.0), Vector2(width, 42.0))
	draw_style_box(PlaygroundUI.style(Color(accent, 0.88 * alpha), 15, Color(1, 1, 1, 0.18 * alpha), 1), rect)
	draw_string(font, rect.position + Vector2(22, 28), _banner, HORIZONTAL_ALIGNMENT_LEFT, width - 44.0, 20, Color(1, 1, 1, alpha))


func _draw_footer() -> void:
	var font := PlaygroundUI.font()
	draw_string(font, Vector2(24, 34), "轻点跳 · 下滑滑铲", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(accent.darkened(0.28), 0.62))
	draw_string(font, Vector2(24, size.y - 26), "收集金币，越过木桩和树枝", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(accent.darkened(0.28), 0.54))
