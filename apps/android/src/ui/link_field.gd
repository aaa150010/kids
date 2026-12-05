class_name LinkField
extends Control

signal cell_pressed(index: int)

const SIZE := 8
const MAX_EFFECTS := 40

var engine: LinkRules
var accent := Color("#7b5b9d")
var soft := Color("#ece4f5")
var interactive := true

var _origin := Vector2.ZERO
var _cell_size := 1.0
var _last_touch_msec := -1000
var _clock := 0.0
var _effects: Array = []
var _effect_cursor := 0
var _shake := Vector2.ZERO
var _shake_time := 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(680, 540)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	set_process(true)
	resized.connect(_layout)
	_layout()
	_ensure_effects()


func bind(value: LinkRules) -> void:
	engine = value
	_effects.clear()
	_effect_cursor = 0
	_ensure_effects()
	_shake = Vector2.ZERO
	_shake_time = 0.0
	_layout()
	queue_redraw()


func set_interaction_enabled(value: bool) -> void:
	interactive = value


func consume_events(events: Array) -> void:
	for raw in events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		var kind := str(event.get("type", ""))
		match kind:
			"select":
				_add_effect("select", cell_rect(int(event.get("index", -1))).get_center(), 0.24, {"color": accent})
			"match":
				var path_value: Variant = event.get("path", [])
				var path: Array = path_value if path_value is Array else []
				_add_effect("match", _path_center(path), 0.62, {
					"color": accent,
					"path": path,
					"text": "+%s" % int(event.get("points", 0)),
					"special": bool(event.get("special", false)),
				})
			"mismatch", "invalid_path":
				var first := int(event.get("first", -1))
				var second := int(event.get("second", -1))
				if first >= 0:
					_add_effect("invalid", cell_rect(first).get_center(), 0.28, {"color": Color("#cf6f5b")})
				if second >= 0:
					_add_effect("invalid", cell_rect(second).get_center(), 0.28, {"color": Color("#cf6f5b")})
				_shake_time = maxf(_shake_time, 0.14)
			"hint":
				for index in event.get("cells", []):
					_add_effect("hint", cell_rect(int(index)).get_center(), 0.7, {"color": Color("#e7b63f")})
			"wave_clear", "new_round":
				_add_effect("celebrate", size * 0.5, 0.82, {"color": Color("#f0c951")})
				_shake_time = maxf(_shake_time, 0.16)
	queue_redraw()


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
	if _parent_paused():
		return
	_clock += delta
	_shake_time = maxf(0.0, _shake_time - delta)
	_shake = Vector2.ZERO if _shake_time <= 0.0 else Vector2(
		randf_range(-1.0, 1.0) * _shake_time * 14.0,
		randf_range(-1.0, 1.0) * _shake_time * 14.0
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
	if active or engine != null:
		queue_redraw()


func _parent_paused() -> bool:
	var owner := get_parent()
	while owner != null:
		if owner is NativeGameScreen:
			return owner.paused
		owner = owner.get_parent()
	return false


func _draw() -> void:
	if engine == null or engine.state.is_empty():
		return
	var shake := _shake
	ArcadeArt.draw_backdrop(self, "link", Rect2(Vector2.ZERO, size), 0.12, Vector2(0.50, 0.48))
	draw_style_box(PlaygroundUI.style(Color(0.04, 0.06, 0.10, 0.38), 16, Color(accent, 0.48), 2), Rect2(Vector2.ZERO, size))
	var board: Array = engine.state.get("board", [])
	var icons: Array = engine.state.get("icons", [])
	var selected := int(engine.state.get("selected", -1))
	var hint: Array = engine.state.get("hintPair", [])
	for index in mini(SIZE * SIZE, board.size()):
		var rect := cell_rect(index).grow(-3.0)
		rect.position += shake
		draw_style_box(PlaygroundUI.style(Color(0.06, 0.09, 0.14, 0.76), maxi(6, int(_cell_size * 0.14)), Color(accent, 0.36), 1), rect)
		var value := int(board[index])
		if value <= 0:
			continue
		var icon: Dictionary = icons[value - 1] if value <= icons.size() and icons[value - 1] is Dictionary else {}
		var tint := Color(str(icon.get("color", "#7b5b9d")))
		var label := str(icon.get("label", "图"))
		var inner := rect.grow(-_cell_size * 0.16)
		if not ArcadeArt.draw_prop(self, "link", "actor", inner.grow(1.0)):
			draw_style_box(PlaygroundUI.style(PlaygroundUI.mix(tint, Color.WHITE, 0.82), maxi(6, int(_cell_size * 0.18)), tint.darkened(0.20), 2), inner)
		draw_circle(inner.get_center(), inner.size.x * 0.28, Color(tint, 0.20))
		_text(label, inner.get_center(), maxi(15, int(_cell_size * 0.42)), tint.darkened(0.28), true)
		if index in hint:
			var hint_pulse := 0.5 + 0.5 * sin(_clock * 7.0)
			draw_arc(rect.get_center(), rect.size.x * (0.43 + hint_pulse * 0.06), 0, TAU, 30, Color("#e6a734", 0.68 + hint_pulse * 0.24), maxf(2.0, _cell_size * 0.045), true)
		if index == selected:
			var selected_scale := 1.0 + 0.028 * sin(_clock * 8.0)
			var selected_rect := Rect2(rect.get_center() - rect.size * selected_scale * 0.5, rect.size * selected_scale)
			draw_style_box(PlaygroundUI.style(Color(accent, 0.08), 12, Color.WHITE, 4), selected_rect)
	_draw_last_path()
	_draw_effects(shake)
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
		var sparkle := a.lerp(b, fmod(_clock * 1.8 + float(index) * 0.27, 1.0))
		draw_circle(sparkle, maxf(2.2, _cell_size * 0.045), Color("#fff0a8"))


func _draw_center_hint(text: String) -> void:
	var font := PlaygroundUI.font()
	var width := minf(size.x - 90.0, font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x + 58.0)
	var rect := Rect2((size.x - width) * 0.5, size.y - 58.0, width, 42.0)
	draw_style_box(PlaygroundUI.style(Color(0.15, 0.18, 0.17, 0.88), 15, Color(1, 1, 1, 0.12), 1), rect)
	draw_string(font, rect.position + Vector2(24, 28), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color.WHITE)


func _draw_effects(shake: Vector2) -> void:
	for effect in _effects:
		if not bool(effect.get("active", false)):
			continue
		var ratio := clampf(float(effect.get("age", 0.0)) / maxf(0.04, float(effect.get("life", 0.4))), 0.0, 1.0)
		var center := Vector2(effect.get("position", Vector2.ZERO)) + shake
		var tint: Color = effect.get("color", accent)
		match str(effect.get("kind", "")):
			"select", "hint":
				draw_arc(center, _cell_size * (0.35 + ratio * 0.32), 0, TAU, 26, Color(tint, (1.0 - ratio) * 0.72), 2.5, true)
			"invalid":
				draw_arc(center, _cell_size * (0.30 + ratio * 0.22), 0, TAU, 24, Color(tint, (1.0 - ratio) * 0.86), 4.0, true)
			"match":
				var path: Array = effect.get("path", [])
				for index in range(1, path.size()):
					var a := _path_pixel(path[index - 1]) + shake
					var b := _path_pixel(path[index]) + shake
					var travel := fmod(_clock * 2.5 + float(index) * 0.2, 1.0)
					draw_circle(a.lerp(b, travel), 4.0 * (1.0 - ratio), Color(tint, 1.0 - ratio))
				draw_string(
					PlaygroundUI.font(),
					center + Vector2(-42, -14.0 - ratio * 32.0),
					str(effect.get("text", "")),
					HORIZONTAL_ALIGNMENT_CENTER,
					84,
					20,
					Color(tint.darkened(0.26), 1.0 - ratio)
				)
			"celebrate":
				draw_arc(center, 28.0 + ratio * 72.0, 0, TAU, 32, Color(tint, (1.0 - ratio) * 0.68), 4.0, true)


func _path_center(path: Array) -> Vector2:
	if path.is_empty():
		return size * 0.5
	var total := Vector2.ZERO
	for raw in path:
		total += _path_pixel(raw)
	return total / float(path.size())


func _path_pixel(raw: Variant) -> Vector2:
	if not raw is Dictionary:
		return size * 0.5
	var point: Dictionary = raw
	return _origin + (Vector2(float(point.get("x", 0)), float(point.get("y", 0))) + Vector2(0.5, 0.5)) * _cell_size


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
			"path": [],
			"text": "",
			"special": false,
		})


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
