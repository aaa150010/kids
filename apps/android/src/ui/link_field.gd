class_name LinkField
extends Control

signal cell_pressed(index: int)

const SIZE := 8

var engine: LinkRules
var accent := Color("#7b5b9d")
var soft := Color("#ece4f5")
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


func bind(value: LinkRules) -> void:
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
	draw_style_box(PlaygroundUI.style(PlaygroundUI.mix(soft, Color.WHITE, 0.25), 30, PlaygroundUI.mix(accent, Color.WHITE, 0.40), 2, 10, Color(0, 0, 0, 0.10)), Rect2(Vector2.ZERO, size))
	var board: Array = engine.state.get("board", [])
	var icons: Array = engine.state.get("icons", [])
	var selected := int(engine.state.get("selected", -1))
	var hint: Array = engine.state.get("hintPair", [])
	for index in mini(SIZE * SIZE, board.size()):
		var rect := cell_rect(index).grow(-3.0)
		draw_style_box(PlaygroundUI.style(Color("#fffdf7"), maxi(7, int(_cell_size * 0.15)), Color(accent, 0.08), 1), rect)
		var value := int(board[index])
		if value <= 0:
			continue
		var icon: Dictionary = icons[value - 1] if value <= icons.size() and icons[value - 1] is Dictionary else {}
		var tint := Color(str(icon.get("color", "#7b5b9d")))
		var label := str(icon.get("label", "图"))
		var inner := rect.grow(-_cell_size * 0.16)
		draw_style_box(PlaygroundUI.style(PlaygroundUI.mix(tint, Color.WHITE, 0.82), maxi(6, int(_cell_size * 0.18)), tint.darkened(0.20), 2), inner)
		draw_circle(inner.get_center(), inner.size.x * 0.28, Color(tint, 0.20))
		_text(label, inner.get_center(), maxi(15, int(_cell_size * 0.42)), tint.darkened(0.28), true)
		if index in hint:
			draw_arc(rect.get_center(), rect.size.x * 0.47, 0, TAU, 30, Color("#e6a734"), maxf(2.0, _cell_size * 0.045), true)
		if index == selected:
			draw_style_box(PlaygroundUI.style(Color(1, 1, 1, 0.0), 12, Color.WHITE, 4), rect)
	_draw_last_path()
	if str(engine.state.get("phase", "")) == "ready":
		_draw_center_hint("点击开始，找出相同图案")
	elif str(engine.state.get("phase", "")) == "finished":
		_draw_center_hint("时间到，看看连了多少对")


func _draw_last_path() -> void:
	var path: Array = engine.state.get("lastPath", [])
	if path.size() < 2:
		return
	var color := Color(accent, 0.55)
	for index in range(1, path.size()):
		var first: Dictionary = path[index - 1]
		var second: Dictionary = path[index]
		var a := _origin + (Vector2(float(first.get("x", 0)), float(first.get("y", 0))) + Vector2(0.5, 0.5)) * _cell_size
		var b := _origin + (Vector2(float(second.get("x", 0)), float(second.get("y", 0))) + Vector2(0.5, 0.5)) * _cell_size
		draw_line(a, b, Color(1, 1, 1, 0.82), maxf(5.0, _cell_size * 0.08), true)
		draw_line(a, b, color, maxf(2.0, _cell_size * 0.035), true)


func _draw_center_hint(text: String) -> void:
	var font := PlaygroundUI.font()
	var width := minf(size.x - 90.0, font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x + 58.0)
	var rect := Rect2((size.x - width) * 0.5, size.y - 58.0, width, 42.0)
	draw_style_box(PlaygroundUI.style(Color(0.15, 0.18, 0.17, 0.88), 15, Color(1, 1, 1, 0.12), 1), rect)
	draw_string(font, rect.position + Vector2(24, 28), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color.WHITE)


func _text(value: String, center: Vector2, font_size: float, tint: Color, bold: bool = false) -> void:
	var font := PlaygroundUI.font()
	var pixels := maxi(12, int(font_size))
	var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	draw_string(font, center + Vector2(-width * 0.5, pixels * 0.35), value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, tint)
	if bold:
		draw_string(font, center + Vector2(-width * 0.5 + 1.0, pixels * 0.35 + 1.0), value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, Color(0, 0, 0, 0.16))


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
