class_name GoldHookField
extends Control
signal action_requested(action: Dictionary)

const MAX_EFFECTS := 48

var engine
var accent := Color("#b0782a")
var soft := Color("#f3e5c6")
var interactive := true

var _press_index := -1
var _press_position := Vector2.ZERO
var _last_touch_msec := -1000
var _notice := ""
var _notice_time := 0.0
var _clock := 0.0
var _effects: Array = []
var _effect_cursor := 0
var _shake := Vector2.ZERO
var _shake_time := 0.0
var _last_hook_state := ""


func _ready() -> void:
	custom_minimum_size = Vector2(720, 460)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	set_process(true)
	resized.connect(queue_redraw)
	_ensure_effects()


func bind(value, _screen: NativeGameScreen) -> void:
	engine = value
	_notice = ""
	_notice_time = 0.0
	_effects.clear()
	_effect_cursor = 0
	_ensure_effects()
	_shake = Vector2.ZERO
	_shake_time = 0.0
	_last_hook_state = ""
	queue_redraw()


func set_interactive(value: bool) -> void:
	interactive = value
	if not value:
		cancel_gesture()
	queue_redraw()


func cancel_gesture() -> void:
	_press_index = -1
	queue_redraw()


func flash_notice(message: String, seconds: float = 1.6) -> void:
	_notice = message
	_notice_time = seconds
	queue_redraw()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		cancel_gesture()


func _process(delta: float) -> void:
	if _parent_paused():
		return
	_clock += delta
	_notice_time = maxf(0.0, _notice_time - delta)
	_shake_time = maxf(0.0, _shake_time - delta)
	_shake = Vector2.ZERO if _shake_time <= 0.0 else Vector2(
		randf_range(-1.0, 1.0) * _shake_time * 18.0,
		randf_range(-1.0, 1.0) * _shake_time * 18.0
	)
	var active := _shake_time > 0.0
	for effect in _effects:
		if not bool(effect.get("active", false)):
			continue
		effect.age = float(effect.get("age", 0.0)) + delta
		if float(effect.age) >= float(effect.get("life", 0.4)):
			effect.active = false
		else:
			active = true
	if active or _notice_time > 0.0:
		queue_redraw()


func _parent_paused() -> bool:
	var owner := get_parent()
	while owner != null:
		if owner is NativeGameScreen:
			return owner.paused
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
			_press_index = event.index
			_press_position = event.position
		else:
			_release(event.position, event.index)
		accept_event()
	elif event is InputEventScreenDrag:
		_last_touch_msec = Time.get_ticks_msec()
		if _press_index == event.index and _press_position.distance_to(event.position) > 22.0:
			_press_index = -1
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if event.pressed:
			_press_index = 0
			_press_position = event.position
		else:
			_release(event.position, 0)
		accept_event()
	elif event is InputEventMouseMotion and _press_index == 0:
		if _press_position.distance_to(event.position) > 22.0:
			_press_index = -1
		accept_event()


func _release(point: Vector2, index: int) -> void:
	if _press_index != index:
		return
	_press_index = -1
	if _press_position.distance_to(point) > 22.0:
		return
	action_requested.emit({"type": "fire"})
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


func _draw() -> void:
	if engine == null or size.x <= 1.0 or size.y <= 1.0:
		return
	var shake := _shake
	ArcadeArt.draw_backdrop(self, "gold_hook", Rect2(Vector2.ZERO, size), 0.13, Vector2(0.50, 0.50))
	var board := Rect2(Vector2(8, 8), size - Vector2(16, 16))
	draw_style_box(
		PlaygroundUI.style(Color(0.04, 0.05, 0.06, 0.56), 14, Color(accent, 0.50), 2, 8, Color(0, 0, 0, 0.24)),
		board
	)
	var inner := board.grow(-14.0)
	_draw_mine(inner)
	var objects_value: Variant = engine.state.get("objects", [])
	var objects: Array = objects_value if objects_value is Array else []
	for raw in objects:
		if raw is Dictionary:
			_draw_object(raw, inner, shake)
	_draw_rope(inner, shake)
	_draw_effects(inner, shake)
	_draw_hint(inner)
	_draw_notice(inner)


func _draw_mine(rect: Rect2) -> void:
	draw_rect(Rect2(rect.position + Vector2(0, rect.size.y * 0.48), Vector2(rect.size.x, rect.size.y * 0.52)), Color("#080706", 0.28))
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, rect.size.y * 0.48)), Color("#04080b", 0.10))
	for layer in 3:
		var y := rect.position.y + rect.size.y * (0.22 + float(layer) * 0.17)
		draw_line(Vector2(rect.position.x + 12, y), Vector2(rect.end.x - 12, y), Color("#b49a76", 0.35), 1.5, true)
		for index in 8:
			var x := rect.position.x + 28.0 + float(index) * (rect.size.x - 56.0) / 7.0
			draw_circle(Vector2(x, y + 10.0), 2.0, Color("#9b7c59", 0.32))
	var rail_y := rect.end.y - 56.0
	draw_rect(Rect2(rect.position.x + 18, rail_y, rect.size.x - 36, 5), Color("#6e5139", 0.52))
	draw_line(Vector2(rect.position.x + 24, rail_y + 6), Vector2(rect.end.x - 24, rail_y + 6), Color("#f5e4be", 0.46), 2.0, true)


func _draw_object(object: Dictionary, rect: Rect2, shake: Vector2 = Vector2.ZERO) -> void:
	var center := Vector2(float(object.get("x", 0.5)) * rect.size.x, float(object.get("y", 0.5)) * rect.size.y) + rect.position
	center += shake
	var radius := maxf(8.0, float(object.get("radius", 0.04)) * minf(rect.size.x, rect.size.y) * 1.55)
	var color := _safe_color(str(object.get("color", "#e2b84e")))
	var kind := str(object.get("kind", "gem_small"))
	draw_set_transform(center + Vector2(0, radius * 0.8), 0.0, Vector2(1.0, 0.28))
	draw_circle(Vector2.ZERO, radius * 0.86, Color(0.08, 0.06, 0.04, 0.16))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if kind in ["gem_small", "gem_large", "star"]:
		var points := PackedVector2Array()
		var sides := 6 if kind != "star" else 10
		for index in sides:
			var angle := -PI * 0.5 + TAU * float(index) / float(sides)
			var distance := radius if index % 2 == 0 or kind != "star" else radius * 0.42
			points.append(center + Vector2(cos(angle), sin(angle)) * distance)
		draw_colored_polygon(points, color)
		draw_polyline(points, color.lightened(0.38), 2.0, true)
		draw_circle(center - Vector2(radius * 0.22, radius * 0.25), radius * 0.18, Color(1, 1, 1, 0.58))
	elif kind == "rock":
		draw_circle(center, radius, color)
		draw_circle(center + Vector2(-radius * 0.28, -radius * 0.30), radius * 0.34, color.lightened(0.16))
		draw_arc(center, radius * 0.72, 0.3, PI - 0.25, 16, color.darkened(0.24), 2.0, true)
	else:
		draw_style_box(PlaygroundUI.style(color, maxi(5, int(radius * 0.24)), color.darkened(0.28), 2), Rect2(center - Vector2(radius, radius * 0.66), Vector2(radius * 2.0, radius * 1.32)))
		draw_rect(Rect2(center + Vector2(-radius * 0.52, -radius * 0.34), Vector2(radius * 1.04, radius * 0.12)), color.lightened(0.30))
		draw_circle(center + Vector2(0, radius * 0.12), radius * 0.18, Color("#f7df8b"))
	var label := str(object.get("name", ""))
	var label_font := clampi(int(minf(rect.size.x, rect.size.y) * 0.022), 12, 18)
	var label_width := maxf(radius * 1.15 + 18.0, PlaygroundUI.font().get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, label_font).x + 16.0)
	var label_height := float(label_font + 8)
	var label_position := Vector2(center.x - label_width * 0.5, center.y + radius * 0.86 + 8.0)
	var label_rect := Rect2(label_position, Vector2(label_width, label_height))
	draw_style_box(PlaygroundUI.style(Color("#fff8e8", 0.90), maxi(6, int(label_height * 0.34)), Color(accent, 0.28), 1), label_rect)
	draw_string(
		PlaygroundUI.font(),
		Vector2(label_rect.position.x + 8.0, label_rect.position.y + label_font + 2.0),
		label,
		HORIZONTAL_ALIGNMENT_CENTER,
		label_rect.size.x - 16.0,
		label_font,
		Color(ArcadeArt.FOREGROUND, 0.92)
	)


func _draw_rope(rect: Rect2, shake: Vector2 = Vector2.ZERO) -> void:
	var pivot := Vector2(rect.position.x + rect.size.x * 0.5, rect.end.y - 42.0) + shake
	var angle := float(engine.state.get("angle", 0.0))
	var length := float(engine.state.get("hookLength", 0.0)) * minf(rect.size.x, rect.size.y)
	var direction := Vector2(sin(angle), -cos(angle))
	var tip := pivot + direction * length
	var status := str(engine.state.get("hookState", "swing"))
	draw_line(pivot, tip, Color("#44352a", 0.88), 5.0, true)
	draw_line(pivot, tip, Color("#d5b476", 0.72), 2.0, true)
	var dash_count := 7
	for index in dash_count:
		var amount := fmod(float(index) / float(dash_count) + _clock * 1.7, 1.0)
		var sparkle := pivot.lerp(tip, amount)
		draw_circle(sparkle, 1.8, Color(1.0, 0.86, 0.43, 0.22 + amount * 0.32))
	draw_circle(pivot, 11.0, Color("#f1cb73"))
	draw_circle(pivot, 5.0, Color("#76522f"))
	if not ArcadeArt.draw_prop(self, "gold_hook", "actor", Rect2(tip - Vector2(22, 24), Vector2(44, 44)), Color.WHITE, false, angle):
		draw_set_transform(tip, angle, Vector2.ONE)
		draw_line(Vector2(0, 0), Vector2(-11, 13), Color("#4b392b"), 4.0, true)
		draw_line(Vector2(0, 0), Vector2(11, 13), Color("#4b392b"), 4.0, true)
		draw_arc(Vector2(0, 4), 14.0, 0.15, PI - 0.15, 14, Color("#f2d58e"), 2.0, true)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if status in ["extend", "retract"]:
		var pulse := 0.5 + 0.5 * sin(_clock * 13.0)
		draw_arc(tip, 18.0 + pulse * 4.0, 0, TAU, 20, Color(1, 0.91, 0.53, 0.46 + pulse * 0.22), 2.0, true)


func _draw_hint(rect: Rect2) -> void:
	if str(engine.state.get("phase", "")) != "playing":
		return
	var text := "轻点屏幕，放下钩子"
	if str(engine.state.get("hookState", "swing")) != "swing":
		text = "等钩子回到矿车旁"
	draw_string(PlaygroundUI.font(), rect.position + Vector2(20, 30), text, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 40, 16, Color(ArcadeArt.FOREGROUND, 0.82))


func _draw_notice(rect: Rect2) -> void:
	if _notice_time <= 0.0 or _notice.is_empty():
		return
	var alpha := clampf(_notice_time / 0.3, 0.0, 1.0)
	var width := minf(rect.size.x - 70.0, 390.0)
	var panel := Rect2(Vector2(rect.get_center().x - width * 0.5, rect.end.y - 56.0), Vector2(width, 36.0))
	draw_style_box(PlaygroundUI.style(Color(0.13, 0.12, 0.10, 0.88 * alpha), 13), panel)
	draw_string(PlaygroundUI.font(), panel.position + Vector2(18, 24), _notice, HORIZONTAL_ALIGNMENT_CENTER, width - 36, 16, Color(1, 1, 1, alpha))


func consume_events(events: Array) -> void:
	var rect := Rect2(Vector2(22, 22), size - Vector2(44, 44))
	for raw in events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		var kind := str(event.get("type", ""))
		var point := _event_point(event, rect)
		match kind:
			"fire":
				_add_effect("fire", rect.get_center() + Vector2(0, rect.size.y * 0.44), 0.26, {"color": Color("#f5c85e")})
				AudioFX.play("whoosh")
			"grab":
				_add_effect("grab", point, 0.36, {"color": _safe_color(str(event.get("color", "#f2cc63")))})
				AudioFX.play("tap")
			"collect":
				var tint := _safe_color(str(event.get("color", "#f2cc63")))
				_add_effect("collect", point, 0.62, {
					"color": tint,
					"text": "+%s" % int(event.get("value", 0)),
					"combo": int(event.get("combo", 0)),
				})
				AudioFX.play("collect")
			"chain":
				_add_effect("spark", point, 0.42, {"color": Color("#f0cb63")})
			"obstacle":
				_add_effect("obstacle", point, 0.46, {"color": Color("#b97655")})
				_shake_time = maxf(_shake_time, 0.22)
				AudioFX.play("wrong")
			"expire":
				_add_effect("expire", point, 0.34, {"color": Color("#7fb9cf")})
			"upgrade":
				var pivot := rect.get_center() + Vector2(0, rect.size.y * 0.40)
				_add_effect("upgrade", pivot, 0.72, {"color": Color("#f1ce6b"), "text": "Lv.%s" % int(event.get("level", 1))})
				AudioFX.play("confirm")
			"round_clear":
				_add_effect("round", rect.get_center(), 0.9, {"color": Color("#ffe08a"), "text": "+%s" % int(event.get("bonus", 0))})
				_shake_time = maxf(_shake_time, 0.18)
				AudioFX.play("win")
	queue_redraw()


func _event_point(event: Dictionary, rect: Rect2) -> Vector2:
	if event.has("x") and event.has("y"):
		return rect.position + Vector2(float(event.x), float(event.y)) * rect.size
	var angle := float(engine.state.get("angle", 0.0)) if engine != null else 0.0
	var length := float(engine.state.get("hookLength", 0.0)) if engine != null else 0.0
	var pivot := Vector2(rect.get_center().x, rect.end.y - 42.0)
	return pivot + Vector2(sin(angle), -cos(angle)) * length * minf(rect.size.x, rect.size.y)


func _draw_effects(rect: Rect2, shake: Vector2) -> void:
	for effect in _effects:
		if not bool(effect.get("active", false)):
			continue
		var ratio := clampf(float(effect.get("age", 0.0)) / maxf(0.04, float(effect.get("life", 0.4))), 0.0, 1.0)
		var center := Vector2(effect.get("position", rect.get_center())) + shake
		var tint: Color = effect.get("color", accent)
		match str(effect.get("kind", "")):
			"fire":
				for index in 8:
					var angle := TAU * float(index) / 8.0 + _clock * 0.8
					var endpoint := center + Vector2(cos(angle), sin(angle)) * (18.0 + ratio * 44.0)
					draw_line(center, endpoint, Color(tint, (1.0 - ratio) * 0.58), 2.4, true)
			"grab":
				draw_arc(center, 12.0 + ratio * 20.0, 0, TAU, 22, Color(tint, (1.0 - ratio) * 0.88), 2.5, true)
			"collect", "round", "upgrade":
				draw_arc(center, 18.0 + ratio * 42.0, 0, TAU, 26, Color(tint, (1.0 - ratio) * 0.70), 3.0, true)
				var text := str(effect.get("text", ""))
				if not text.is_empty():
					var font_size := 25 if str(effect.get("kind", "")) == "round" else 21
					draw_string(
						PlaygroundUI.font(),
						center + Vector2(-48, -18.0 - ratio * 34.0),
						text,
						HORIZONTAL_ALIGNMENT_CENTER,
						96,
						font_size,
						Color(tint.darkened(0.28), 1.0 - ratio)
					)
			"obstacle":
				draw_line(center + Vector2(-13, -13), center + Vector2(13, 13), Color(tint, (1.0 - ratio) * 0.85), 4.0, true)
				draw_line(center + Vector2(13, -13), center + Vector2(-13, 13), Color(tint, (1.0 - ratio) * 0.85), 4.0, true)
			"expire":
				draw_arc(center, 8.0 + ratio * 28.0, 0, TAU, 18, Color(tint, (1.0 - ratio) * 0.55), 2.0, true)
			"spark":
				draw_circle(center, 4.0 + (1.0 - ratio) * 7.0, Color(tint, (1.0 - ratio) * 0.78))


func _add_effect(kind: String, position: Vector2, life: float, data: Dictionary = {}) -> void:
	var effect: Dictionary = _effects[_effect_cursor]
	effect.active = true
	effect.kind = kind
	effect.position = position
	effect.age = 0.0
	effect.life = life
	for key in data:
		effect[key] = data[key]
	_effect_cursor = (_effect_cursor + 1) % _effects.size()


func _ensure_effects() -> void:
	while _effects.size() < MAX_EFFECTS:
		_effects.append({
			"active": false,
			"kind": "",
			"position": Vector2.ZERO,
			"age": 0.0,
			"life": 0.4,
			"color": accent,
			"text": "",
			"combo": 0,
		})


func _safe_color(value: String) -> Color:
	return Color(value) if Color.html_is_valid(value) else accent
