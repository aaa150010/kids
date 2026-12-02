class_name Match3Field
extends Control

signal cell_pressed(index: int)

const SIZE := 8

var engine: Match3Rules
var accent := Color("#d45b78")
var soft := Color("#f8dde5")
var interactive := true

var _origin := Vector2.ZERO
var _cell_size := 1.0
var _last_touch_msec := -1000
var _clock := 0.0
var _pointer_index := -1
var _pointer_cell := -1
var _pointer_start := Vector2.ZERO
var _pointer_used := false
var _last_touch_device := -1
var _resolution: Dictionary = {}
var _resolution_time := 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(680, 540)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	resized.connect(_layout)
	_layout()


func bind(value: Match3Rules) -> void:
	engine = value
	_layout()
	queue_redraw()


func set_interaction_enabled(value: bool) -> void:
	interactive = value
	if not value:
		cancel_gesture()


func cancel_gesture() -> void:
	_pointer_index = -1
	_pointer_cell = -1
	_pointer_used = false
	_last_touch_device = -1
	_resolution = {}
	_resolution_time = 0.0


func _notification(what: int) -> void:
	if what in [
		NOTIFICATION_APPLICATION_FOCUS_OUT,
		NOTIFICATION_APPLICATION_PAUSED,
		NOTIFICATION_WM_CLOSE_REQUEST,
	]:
		cancel_gesture()


func consume_events(events: Array) -> void:
	for event in events:
		if not event is Dictionary:
			continue
		if str(event.get("type", "")) in ["resolution", "invalid_swap"]:
			_resolution = event.duplicate(true)
			_resolution_time = 0.001
			break
	queue_redraw()


func is_resolving() -> bool:
	return not _resolution.is_empty()


func _layout() -> void:
	var usable := minf(size.x - 48.0, size.y - 42.0)
	_cell_size = maxf(24.0, usable / float(SIZE))
	_origin = (size - Vector2(_cell_size * SIZE, _cell_size * SIZE)) * 0.5


func cell_rect(index: int) -> Rect2:
	var column := index % SIZE
	var row := int(index / SIZE)
	return Rect2(_origin + Vector2(column, row) * _cell_size, Vector2(_cell_size, _cell_size)).grow(-2.0)


func index_at(point: Vector2) -> int:
	var column := int(floor((point.x - _origin.x) / _cell_size))
	var row := int(floor((point.y - _origin.y) / _cell_size))
	if column < 0 or row < 0 or column >= SIZE or row >= SIZE:
		return -1
	var index := row * SIZE + column
	return index if cell_rect(index).grow(1.0).has_point(point) else -1


func _process(delta: float) -> void:
	_clock += delta
	if not _resolution.is_empty():
		_resolution_time += clampf(delta, 0.0, 0.1)
		if _resolution_time > _resolution_duration():
			_resolution = {}
			_resolution_time = 0.0
	queue_redraw()


func _draw() -> void:
	if engine == null or engine.state.is_empty():
		return
	draw_style_box(PlaygroundUI.style(PlaygroundUI.mix(soft, Color.WHITE, 0.28), 30, PlaygroundUI.mix(accent, Color.WHITE, 0.40), 2, 10, Color(0, 0, 0, 0.10)), Rect2(Vector2.ZERO, size))
	var board: Array = engine.state.get("board", [])
	var palette: Array = engine.state.get("palette", [])
	var selected := int(engine.state.get("selected", -1))
	var hint: Array = engine.state.get("hintCells", [])
	var resolving := not _resolution.is_empty()
	if resolving:
		board = _visual_board()
		selected = -1
		hint = []
	for index in mini(SIZE * SIZE, board.size()):
		var rect := cell_rect(index).grow(-3.0)
		var value := int(board[index])
		var tint := _color_for(palette, value)
		draw_style_box(PlaygroundUI.style(Color("#fffdf7"), maxi(8, int(_cell_size * 0.16)), Color(accent, 0.10), 1), rect)
		if value <= 0:
			continue
		var inner := rect.grow(-_cell_size * 0.12)
		draw_circle(inner.get_center() + Vector2(0, _cell_size * 0.08), inner.size.x * 0.28, Color(0.1, 0.08, 0.08, 0.14))
		_draw_candy(inner, value, tint)
		if index in hint:
			draw_arc(rect.get_center(), rect.size.x * 0.46, 0, TAU, 30, Color("#f1bb3e"), maxf(2.0, _cell_size * 0.04), true)
		if index == selected:
			draw_style_box(PlaygroundUI.style(Color(1, 1, 1, 0.0), 14, Color.WHITE, 4), rect)
		if resolving and index in _visual_highlight():
			var pulse := 0.5 + 0.5 * sin(_clock * 22.0)
			draw_style_box(PlaygroundUI.style(Color(1, 1, 1, 0.06 + pulse * 0.10), 14, Color(accent.lightened(0.35), 0.55), 3), rect)
	if str(engine.state.get("phase", "")) == "ready":
		_draw_center_hint("点击开始，交换相邻糖果")
	elif str(engine.state.get("phase", "")) == "finished":
		_draw_center_hint("时间到，看看糖果分数")


func _draw_candy(rect: Rect2, value: int, tint: Color) -> void:
	var center := rect.get_center() + Vector2(0, sin(_clock * 2.2 + value) * _cell_size * 0.018)
	var radius := rect.size.x * 0.31
	if value % 3 == 0:
		draw_circle(center, radius, tint)
		draw_circle(center + Vector2(-radius * 0.28, -radius * 0.28), radius * 0.24, Color(1, 1, 1, 0.38))
	elif value % 3 == 1:
		draw_colored_polygon(PackedVector2Array([
			center + Vector2(0, -radius),
			center + Vector2(radius * 0.88, radius * 0.58),
			center + Vector2(-radius * 0.88, radius * 0.58),
		]), tint)
		draw_circle(center + Vector2(-radius * 0.18, -radius * 0.20), radius * 0.16, Color(1, 1, 1, 0.38))
	else:
		draw_style_box(PlaygroundUI.style(tint, maxi(8, int(radius * 0.6)), tint.darkened(0.20), 2), Rect2(center - Vector2(radius, radius), Vector2(radius * 2, radius * 2)))
		draw_circle(center + Vector2(-radius * 0.28, -radius * 0.28), radius * 0.18, Color(1, 1, 1, 0.36))
	draw_arc(center, radius * 1.03, 0, TAU, 30, Color(tint.darkened(0.28), 0.72), maxf(1.2, _cell_size * 0.018), true)


func _draw_center_hint(text: String) -> void:
	var font := PlaygroundUI.font()
	var width := minf(size.x - 90.0, font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x + 58.0)
	var rect := Rect2((size.x - width) * 0.5, size.y - 58.0, width, 42.0)
	draw_style_box(PlaygroundUI.style(Color(0.15, 0.18, 0.17, 0.88), 15, Color(1, 1, 1, 0.12), 1), rect)
	draw_string(font, rect.position + Vector2(24, 28), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color.WHITE)


func _color_for(palette: Array, value: int) -> Color:
	if value > 0 and value <= palette.size():
		return Color(str(palette[value - 1]))
	return Color("#c5b9c5")


func _gui_input(event: InputEvent) -> void:
	if is_resolving() or not interactive or engine == null or str(engine.state.get("phase", "")) == "finished":
		cancel_gesture()
		return
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		if event.pressed:
			if _pointer_index >= 0:
				accept_event()
				return
			_pointer_index = event.index
			_pointer_cell = index_at(event.position)
			_pointer_start = event.position
			_pointer_used = false
		elif event.index == _pointer_index:
			_finish_gesture(event.position)
		accept_event()
	elif event is InputEventScreenDrag and event.index == _pointer_index:
		_drag_gesture(event.position)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if event.pressed:
			if _last_touch_device >= 0:
				return
			_pointer_index = -1
			_pointer_cell = -2
			_pointer_start = event.position
			_pointer_used = false
		else:
			_finish_gesture(event.position)
		accept_event()
	elif event is InputEventMouseMotion and _pointer_cell == -2 and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
		_drag_gesture(event.position)
		accept_event()


func _drag_gesture(point: Vector2) -> void:
	if _pointer_used or _pointer_cell < 0:
		return
	var delta := point - _pointer_start
	if delta.length() < maxf(24.0, _cell_size * 0.28):
		return
	var target := -1
	if absf(delta.x) > absf(delta.y):
		var column_delta := 1 if delta.x > 0.0 else -1
		var column := _pointer_cell % SIZE + column_delta
		if column >= 0 and column < SIZE:
			target = int(_pointer_cell / SIZE) * SIZE + column
	else:
		var row_delta := 1 if delta.y > 0.0 else -1
		var row := int(_pointer_cell / SIZE) + row_delta
		if row >= 0 and row < SIZE:
			target = row * SIZE + _pointer_cell % SIZE
	_pointer_used = true
	if target >= 0:
		cell_pressed.emit(_pointer_cell)
		cell_pressed.emit(target)


func _finish_gesture(point: Vector2) -> void:
	if not _pointer_used and _pointer_cell >= 0:
		var index := index_at(point)
		if index == _pointer_cell:
			cell_pressed.emit(index)
	_pointer_index = -1
	_pointer_cell = -1
	_pointer_used = false


func _visual_board() -> Array:
	var before: Array = _resolution.get("beforeBoard", [])
	var swapped: Array = _resolution.get("swappedBoard", before)
	if str(_resolution.get("type", "")) == "invalid_swap":
		return swapped if _resolution_time < 0.16 else before
	if _resolution_time < 0.14:
		return before
	if _resolution_time < 0.26:
		return swapped
	var stages: Array = _resolution.get("stages", [])
	var stage_cursor := _resolution_time - 0.26
	for stage_value in stages:
		if not stage_value is Dictionary:
			continue
		if stage_cursor < 0.13:
			return stage_value.get("matchedBoard", swapped)
		stage_cursor -= 0.13
		if stage_cursor < 0.13:
			return stage_value.get("clearedBoard", swapped)
		stage_cursor -= 0.13
		if stage_cursor < 0.13:
			return stage_value.get("refilledBoard", swapped)
		stage_cursor -= 0.13
		swapped = stage_value.get("refilledBoard", swapped)
	return _resolution.get("finalBoard", engine.state.get("board", before))


func _visual_highlight() -> Array:
	if str(_resolution.get("type", "")) == "invalid_swap":
		return [_resolution.get("first", -1), _resolution.get("second", -1)] if _resolution_time >= 0.14 else []
	var stages: Array = _resolution.get("stages", [])
	var stage_cursor := _resolution_time - 0.26
	for stage_value in stages:
		if not stage_value is Dictionary:
			continue
		if stage_cursor >= 0.0 and stage_cursor < 0.13:
			return stage_value.get("matches", [])
		stage_cursor -= 0.39
	return []


func _resolution_duration() -> float:
	if str(_resolution.get("type", "")) == "invalid_swap":
		return 0.30
	return 0.26 + float((_resolution.get("stages", []) as Array).size()) * 0.39 + 0.08
