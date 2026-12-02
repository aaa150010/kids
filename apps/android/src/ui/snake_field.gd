class_name SnakeField
extends Control

signal direction_selected(direction: String)

const DIRECTIONS := ["up", "down", "left", "right"]
const MIN_BUTTON := 58.0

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


func _ready() -> void:
	custom_minimum_size = Vector2(760, 520)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	resized.connect(_layout)
	_layout()


func bind(value: SnakeRules) -> void:
	engine = value
	_layout()
	queue_redraw()


func cancel_gesture() -> void:
	_tracking_touch = false
	_touch_index = -1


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
	draw_style_box(PlaygroundUI.style(PlaygroundUI.mix(soft, Color.WHITE, 0.22), 28, PlaygroundUI.mix(accent, Color.WHITE, 0.42), 2, 10, Color(0.05, 0.08, 0.05, 0.12)), Rect2(Vector2.ZERO, size))
	draw_style_box(PlaygroundUI.style(Color("#fbfdf4"), 24, PlaygroundUI.mix(accent, Color.WHITE, 0.42), 2), _grid_rect.grow(10.0))
	for y in engine.height():
		for x in engine.width():
			var rect := Rect2(_origin + Vector2(x, y) * _cell, Vector2(_cell, _cell)).grow(-1.0)
			draw_rect(rect, Color("#eff7e7") if (x + y) % 2 == 0 else Color("#e9f3df"))
	var body := engine.body_cells()
	for index in body.size():
		var center := _origin + (Vector2(body[index]) + Vector2(0.5, 0.5)) * _cell
		var radius := _cell * (0.43 if index == 0 else 0.37)
		draw_circle(center + Vector2(0, _cell * 0.08), radius * 0.94, Color(0.10, 0.18, 0.09, 0.14))
		draw_circle(center, radius, accent.lightened(0.10 if index == 0 else 0.20))
		if index == 0:
			draw_circle(center + Vector2(-radius * 0.28, -radius * 0.14), radius * 0.12, Color("#fff8df"))
			draw_circle(center + Vector2(radius * 0.28, -radius * 0.14), radius * 0.12, Color("#fff8df"))
	var food_value: Variant = engine.state.get("food", {})
	if food_value is Dictionary and not food_value.is_empty():
		var food := Vector2i(int(food_value.get("x", 0)), int(food_value.get("y", 0)))
		var food_center := _origin + (Vector2(food) + Vector2(0.5, 0.5)) * _cell
		_draw_star(food_center, _cell * 0.26, Color("#e7b53d"), Color("#fff2a1"))
	for direction in _buttons:
		var rect: Rect2 = _buttons[direction]
		var color := accent.darkened(0.10)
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
	if str(engine.state.get("phase", "")) == "ready":
		var font := PlaygroundUI.font()
		var text := "滑动或点方向，开始彩带小蛇"
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 42.0
		var rect := Rect2((size.x - width) * 0.5, _grid_rect.position.y + 16, width, 42)
		draw_style_box(PlaygroundUI.style(Color(0.16, 0.22, 0.14, 0.90), 14), rect)
		draw_string(font, rect.position + Vector2(21, 28), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)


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
			_tracking_touch = true
		elif event.index == _touch_index:
			_emit_at(event.position)
			_tracking_touch = false
			_touch_index = -1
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
		accept_event()


func _emit_at(point: Vector2) -> void:
	if _tracking_touch and _down_position.distance_to(point) > 36.0:
		var delta := point - _down_position
		if absf(delta.x) > absf(delta.y):
			direction_selected.emit("right" if delta.x > 0.0 else "left")
		else:
			direction_selected.emit("down" if delta.y > 0.0 else "up")
		return
	for direction in _buttons:
		if (_buttons[direction] as Rect2).has_point(point):
			direction_selected.emit(str(direction))
			return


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
