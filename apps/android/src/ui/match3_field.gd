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
	queue_redraw()


func _draw() -> void:
	if engine == null or engine.state.is_empty():
		return
	draw_style_box(PlaygroundUI.style(PlaygroundUI.mix(soft, Color.WHITE, 0.28), 30, PlaygroundUI.mix(accent, Color.WHITE, 0.40), 2, 10, Color(0, 0, 0, 0.10)), Rect2(Vector2.ZERO, size))
	var board: Array = engine.state.get("board", [])
	var palette: Array = engine.state.get("palette", [])
	var selected := int(engine.state.get("selected", -1))
	var hint: Array = engine.state.get("hintCells", [])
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
	if not interactive or engine == null or str(engine.state.get("phase", "")) == "finished":
		return
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		if not event.pressed:
			var index := index_at(event.position)
			if index >= 0:
				cell_pressed.emit(index)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if not event.pressed:
			var index := index_at(event.position)
			if index >= 0:
				cell_pressed.emit(index)
		accept_event()
