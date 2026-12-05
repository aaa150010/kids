class_name SnakeField
extends Control

signal direction_selected(direction: String)

const DIRECTIONS := ["up", "down", "left", "right"]
const MIN_BUTTON := 58.0
const MAX_EFFECTS := 40

var engine: SnakeRules
var accent := Color("#4f8f59")
var soft := Color("#e2f1dc")
var interactive := true
var _grid_rect := Rect2()
var _origin := Vector2.ZERO
var _cell := 1.0
var _buttons: Dictionary = {}
var _last_touch_msec := -1000
var _down_position := Vector2.ZERO
var _tracking_touch := false
var _touch_index := -1
var _clock := 0.0
var _effects: Array = []
var _effect_cursor := 0
var _shake := Vector2.ZERO
var _shake_time := 0.0
var _press_direction := ""


func _ready() -> void:
	custom_minimum_size = Vector2(760, 520)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	set_process(true)
	resized.connect(_layout)
	_layout()
	_ensure_effects()


func bind(value: SnakeRules) -> void:
	engine = value
	_effects.clear()
	_effect_cursor = 0
	_ensure_effects()
	_shake = Vector2.ZERO
	_shake_time = 0.0
	_layout()
	queue_redraw()


func cancel_gesture() -> void:
	_tracking_touch = false
	_touch_index = -1
	_press_direction = ""


func consume_events(events: Array) -> void:
	for raw in events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		var cell := Vector2i(int(event.get("x", 0)), int(event.get("y", 0)))
		var center := _origin + (Vector2(cell) + Vector2(0.5, 0.5)) * _cell
		match str(event.get("type", "")):
			"eat":
				_add_effect("eat", center, 0.58, {
					"color": Color("#efc64e") if str(event.get("kind", "normal")) == "golden" else accent,
					"text": "+%s" % int(event.get("points", 0)),
					"special": str(event.get("kind", "normal")) != "normal",
				})
				SfxMap.play(&"collect")
				FeedbackKit.haptic(4)
			"shield":
				_add_effect("shield", center, 0.74, {"color": Color("#e7bd58"), "text": "救回"})
				_shake_time = maxf(_shake_time, 0.2)
				SfxMap.play(&"correct")
			"wave":
				_add_effect("wave", _grid_rect.get_center(), 0.82, {
					"color": Color("#8bc78a"),
					"text": "第 %s 阶" % int(event.get("stage", 1)),
				})
				SfxMap.play(&"confirm")
			"finished":
				_add_effect("finished", _grid_rect.get_center(), 0.7, {"color": Color("#d76b5d")})
				_shake_time = maxf(_shake_time, 0.28)
				SfxMap.play(&"error")
	queue_redraw()


func _process(delta: float) -> void:
	if _parent_paused():
		return
	_clock += delta
	_shake_time = maxf(0.0, _shake_time - delta)
	_shake = Vector2.ZERO if _shake_time <= 0.0 else Vector2(
		randf_range(-1.0, 1.0) * _shake_time * 17.0,
		randf_range(-1.0, 1.0) * _shake_time * 17.0
	)
	var active := _shake_time > 0.0
	for effect in _effects:
		if not bool(effect.get("active", false)):
			continue
		effect.age = float(effect.get("age", 0.0)) + delta
		if float(effect.age) >= float(effect.get("life", 0.45)):
			effect.active = false
		else:
			active = true
	if active or (engine != null and str(engine.state.get("phase", "")) == "playing"):
		queue_redraw()


func _parent_paused() -> bool:
	var owner := get_parent()
	while owner != null:
		if owner is NativeGameScreen:
			return owner.paused
		owner = owner.get_parent()
	return false


func _layout() -> void:
	if engine == null or size.x < 1.0 or size.y < 1.0:
		return
	_buttons.clear()
	var margin := 14.0
	var button_size := clampf(minf(size.x * 0.11, size.y * 0.16), MIN_BUTTON, 84.0)
	var board_rect := Rect2(margin, margin, size.x - margin * 2.0, maxf(250.0, size.y - button_size * 3.0 - margin * 2.0 - 18.0))
	var columns := maxi(1, engine.width())
	var rows := maxi(1, engine.height())
	_cell = minf((board_rect.size.x - 24.0) / float(columns), (board_rect.size.y - 24.0) / float(rows))
	_cell = maxf(8.0, _cell)
	_grid_rect = Rect2(
		Vector2((size.x - _cell * columns) * 0.5, margin + (board_rect.size.y - _cell * rows) * 0.5),
		Vector2(_cell * columns, _cell * rows)
	)
	_origin = _grid_rect.position
	var origin := Vector2((size.x - button_size * 3.0) * 0.5, size.y - button_size * 3.0 - margin)
	var slots := {"up": Vector2(1, 0), "left": Vector2(0, 1), "right": Vector2(2, 1), "down": Vector2(1, 2)}
	for direction in DIRECTIONS:
		var slot: Vector2 = slots[direction]
		_buttons[direction] = Rect2(origin + slot * (button_size + 5.0), Vector2(button_size, button_size))


func _draw() -> void:
	if engine == null or engine.state.is_empty():
		return
	var shake := _shake
	ArcadeArt.draw_backdrop(self, "snake", Rect2(Vector2.ZERO, size), 0.13, Vector2(0.50, 0.48))
	draw_style_box(PlaygroundUI.style(Color(0.03, 0.05, 0.08, 0.34), 14, Color(accent, 0.42), 2), Rect2(Vector2.ZERO, size))
	draw_style_box(PlaygroundUI.style(Color(0.03, 0.05, 0.08, 0.82), 14, Color(accent, 0.34), 2), Rect2(_grid_rect.position + shake, _grid_rect.size).grow(10.0))
	for y in engine.height():
		for x in engine.width():
			var rect := Rect2(_origin + Vector2(x, y) * _cell + shake, Vector2(_cell, _cell)).grow(-1.0)
			draw_rect(rect, Color(0.10, 0.15, 0.19, 0.42) if (x + y) % 2 == 0 else Color(0.08, 0.12, 0.16, 0.38))
	for raw in engine.state.get("obstacles", []):
		if not raw is Dictionary:
			continue
		var point := Vector2i(int(raw.get("x", 0)), int(raw.get("y", 0)))
		var center := _origin + (Vector2(point) + Vector2(0.5, 0.5)) * _cell + shake
		draw_style_box(PlaygroundUI.style(Color("#815c3f"), int(_cell * 0.2), Color("#d3a26a"), 2), Rect2(center - Vector2.ONE * _cell * 0.34, Vector2.ONE * _cell * 0.68))
		draw_line(center - Vector2(_cell * 0.22, _cell * 0.18), center + Vector2(_cell * 0.20, _cell * 0.17), Color("#bd8a57"), 2.0, true)
	var body := engine.body_cells()
	for index in body.size():
		var center := _origin + (Vector2(body[index]) + Vector2(0.5, 0.5)) * _cell + shake
		var pulse := 1.0 + (0.045 * sin(_clock * 8.0 + float(index) * 0.55) if index == 0 else 0.0)
		var radius := _cell * (0.43 if index == 0 else 0.37) * pulse
		draw_circle(center + Vector2(0, _cell * 0.08), radius * 0.94, Color(0.10, 0.18, 0.09, 0.14))
		var tail_fade := 1.0 - float(index) / maxf(1.0, float(body.size())) * 0.22
		draw_circle(center, radius, Color(accent.lightened(0.10 if index == 0 else 0.20), tail_fade))
		if index == 0:
			if ArcadeArt.draw_prop(self, "snake", "actor", Rect2(center - Vector2(radius * 1.22, radius * 1.22), Vector2(radius * 2.44, radius * 2.44))):
				continue
			draw_circle(center + Vector2(-radius * 0.28, -radius * 0.14), radius * 0.12, Color("#fff8df"))
			draw_circle(center + Vector2(radius * 0.28, -radius * 0.14), radius * 0.12, Color("#fff8df"))
			draw_circle(center + Vector2(-radius * 0.28, -radius * 0.14), radius * 0.052, Color("#3e4a32"))
			draw_circle(center + Vector2(radius * 0.28, -radius * 0.14), radius * 0.052, Color("#3e4a32"))
	var food_value: Variant = engine.state.get("food", {})
	if food_value is Dictionary and not food_value.is_empty():
		var food := Vector2i(int(food_value.get("x", 0)), int(food_value.get("y", 0)))
		var food_center := _origin + (Vector2(food) + Vector2(0.5, 0.5)) * _cell + shake
		var food_pulse := 0.92 + 0.12 * sin(_clock * 5.0)
		draw_circle(food_center, _cell * 0.33, Color(1.0, 0.84, 0.28, 0.14))
		_draw_star(food_center, _cell * 0.26 * food_pulse, Color("#e7b53d"), Color("#fff2a1"))
	for direction in _buttons:
		var rect: Rect2 = _buttons[direction]
		rect.position += shake
		var color := accent.darkened(0.10)
		if str(direction) == _press_direction:
			color = PlaygroundUI.mix(color, Color.WHITE, 0.18)
			rect = rect.grow(2.0)
		draw_style_box(PlaygroundUI.style(color, 16, Color.WHITE, 2, 4, Color(0, 0, 0, 0.12)), rect)
		var center := rect.get_center()
		var size_value := minf(rect.size.x, rect.size.y) * 0.22
		var points := PackedVector2Array()
		match direction:
			"up":
				points = PackedVector2Array([center + Vector2(0, -size_value), center + Vector2(-size_value * 0.6, size_value * 0.55), center + Vector2(size_value * 0.6, size_value * 0.55)])
			"down":
				points = PackedVector2Array([center + Vector2(0, size_value), center + Vector2(-size_value * 0.6, -size_value * 0.55), center + Vector2(size_value * 0.6, -size_value * 0.55)])
			"left":
				points = PackedVector2Array([center + Vector2(-size_value, 0), center + Vector2(size_value * 0.55, -size_value * 0.6), center + Vector2(size_value * 0.55, size_value * 0.6)])
			"right":
				points = PackedVector2Array([center + Vector2(size_value, 0), center + Vector2(-size_value * 0.55, -size_value * 0.6), center + Vector2(-size_value * 0.55, size_value * 0.6)])
		draw_colored_polygon(points, Color("#fff9e9"))
	_draw_effects(shake)
	if str(engine.state.get("phase", "")) == "ready":
		var font := PlaygroundUI.font()
		var text := "滑动或点方向，开始彩带小蛇"
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 42.0
		var rect := Rect2((size.x - width) * 0.5, _grid_rect.position.y + 16, width, 42)
		draw_style_box(PlaygroundUI.style(Color(0.16, 0.22, 0.14, 0.90), 14), rect)
		draw_string(font, rect.position + Vector2(21, 28), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)


func _draw_effects(shake: Vector2) -> void:
	for effect in _effects:
		if not bool(effect.get("active", false)):
			continue
		var ratio := clampf(float(effect.get("age", 0.0)) / maxf(0.04, float(effect.get("life", 0.5))), 0.0, 1.0)
		var center := Vector2(effect.get("position", Vector2.ZERO)) + shake
		var tint: Color = effect.get("color", accent)
		match str(effect.get("kind", "")):
			"eat":
				draw_arc(center, _cell * (0.35 + ratio * 0.65), 0, TAU, 24, Color(tint, (1.0 - ratio) * 0.78), 3.0, true)
				for index in 8:
					var angle := TAU * float(index) / 8.0
					var endpoint := center + Vector2(cos(angle), sin(angle)) * _cell * (0.32 + ratio * 0.55)
					draw_circle(endpoint, 2.5 * (1.0 - ratio), Color(tint, 1.0 - ratio))
				var text := str(effect.get("text", ""))
				draw_string(
					PlaygroundUI.font(),
					center + Vector2(-44, -_cell * (0.5 + ratio * 0.42)),
					text,
					HORIZONTAL_ALIGNMENT_CENTER,
					88,
					20 if bool(effect.get("special", false)) else 18,
					Color(tint.darkened(0.25), 1.0 - ratio)
				)
			"shield", "wave", "finished":
				draw_arc(center, _cell * (1.2 + ratio * 4.5), 0, TAU, 32, Color(tint, (1.0 - ratio) * 0.64), 3.0, true)
				var text := str(effect.get("text", ""))
				if not text.is_empty():
					draw_string(
						PlaygroundUI.font(),
						center + Vector2(-80, -30.0 - ratio * 28.0),
						text,
						HORIZONTAL_ALIGNMENT_CENTER,
						160,
						24,
						Color(tint.darkened(0.26), 1.0 - ratio)
					)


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
			"life": 0.5,
			"color": accent,
			"text": "",
			"special": false,
		})


func _draw_star(center: Vector2, radius: float, fill: Color, outline: Color) -> void:
	var points := PackedVector2Array()
	for index in 10:
		var angle := -PI * 0.5 + TAU * float(index) / 10.0
		var length := radius if index % 2 == 0 else radius * 0.45
		points.append(center + Vector2(cos(angle), sin(angle)) * length)
	draw_colored_polygon(points, fill)
	var outline_points := points.duplicate()
	outline_points.append(points[0])
	draw_polyline(outline_points, outline, 1.6, true)


func _gui_input(event: InputEvent) -> void:
	if not interactive or _blocked():
		return
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		if event.pressed:
			if _tracking_touch:
				accept_event()
				return
			_touch_index = event.index
			_down_position = event.position
			_press_direction = _direction_at(event.position)
			_tracking_touch = true
		elif event.index == _touch_index:
			_emit_at(event.position)
			_tracking_touch = false
			_touch_index = -1
			_press_direction = ""
		accept_event()
	elif event is InputEventScreenDrag:
		_last_touch_msec = Time.get_ticks_msec()
		if event.index == _touch_index and _tracking_touch and _down_position.distance_to(event.position) > 36.0:
			var delta: Vector2 = event.position - _down_position
			if absf(delta.x) > absf(delta.y):
				direction_selected.emit("right" if delta.x > 0.0 else "left")
			else:
				direction_selected.emit("down" if delta.y > 0.0 else "up")
			_tracking_touch = false
			_touch_index = -1
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if not event.pressed:
			_emit_at(event.position)
			_press_direction = ""
		accept_event()


func _emit_at(point: Vector2) -> void:
	if _tracking_touch and _down_position.distance_to(point) > 36.0:
		var delta := point - _down_position
		if absf(delta.x) > absf(delta.y):
			direction_selected.emit("right" if delta.x > 0.0 else "left")
		else:
			direction_selected.emit("down" if delta.y > 0.0 else "up")
		return
	var direction := _direction_at(point)
	if not direction.is_empty():
		direction_selected.emit(direction)


func _direction_at(point: Vector2) -> String:
	for direction in _buttons:
		if (_buttons[direction] as Rect2).has_point(point):
			return str(direction)
	return ""


func _notification(what: int) -> void:
	if what in [
		NOTIFICATION_APPLICATION_FOCUS_OUT,
		NOTIFICATION_APPLICATION_PAUSED,
		NOTIFICATION_WM_CLOSE_REQUEST,
	]:
		cancel_gesture()
		_last_touch_msec = -1000


func _blocked() -> bool:
	var owner := get_parent()
	while owner != null:
		if owner is NativeGameScreen:
			return owner.is_input_blocked()
		owner = owner.get_parent()
	return false
