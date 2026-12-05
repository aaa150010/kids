class_name Match3Field
extends Control

signal cell_pressed(index: int)
signal swap_requested(first: int, second: int)

const SIZE := 8
const MAX_EFFECTS := 72
const SWAP_DURATION := 0.12
const CLEAR_DURATION := 0.10
const FALL_DURATION := 0.15
const MAX_VISIBLE_CASCADES := 5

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
var _mouse_down := false
var _resolution: Dictionary = {}
var _resolution_time := 0.0
var _stage_feedback := -1
var _effects: Array = []
var _effect_cursor := 0
var _shake := Vector2.ZERO
var _shake_time := 0.0
var _combo_banner := ""
var _combo_time := 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(680, 540)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	resized.connect(_layout)
	_layout()
	_ensure_effects()


func bind(value: Match3Rules) -> void:
	engine = value
	cancel_gesture()
	_resolution = {}
	_resolution_time = 0.0
	_effects.clear()
	_effect_cursor = 0
	_ensure_effects()
	_shake = Vector2.ZERO
	_shake_time = 0.0
	_combo_banner = ""
	_combo_time = 0.0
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
	_mouse_down = false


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
		var kind := str(event.get("type", ""))
		if kind in ["resolution", "invalid_swap"]:
			_resolution = event.duplicate(true)
			_resolution_time = 0.001
			_stage_feedback = -1
			if kind == "invalid_swap":
				_add_effect("invalid", cell_rect(int(event.get("first", -1))).get_center(), 0.28, {"color": Color("#cf6b6b")})
				_add_effect("invalid", cell_rect(int(event.get("second", -1))).get_center(), 0.28, {"color": Color("#cf6b6b")})
				_shake_time = maxf(_shake_time, 0.14)
		elif kind == "cascade":
			_combo_banner = "连锁 x%s" % int(event.get("chain", 2))
			_combo_time = 0.9
			_shake_time = maxf(_shake_time, 0.12)
		elif kind == "special" and int(event.get("triggered", 0)) > 0:
			_combo_banner = "特殊糖已引爆"
			_combo_time = 0.8
			_shake_time = maxf(_shake_time, 0.18)
		elif kind == "wave_clear":
			_add_effect("celebrate", size * 0.5, 0.9, {"color": Color("#f2c84b")})
			_combo_banner = "第 %s 波" % int(event.get("wave", 1))
			_combo_time = 1.2
		elif kind in ["crate_hit", "jelly_clear"]:
			_add_effect("match", cell_rect(int(event.get("index", -1))).get_center(), 0.30, {"color": Color("#ffe3a0") if kind == "crate_hit" else Color("#ffaad2")})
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
	if _parent_paused():
		return
	_clock += delta
	_shake_time = maxf(0.0, _shake_time - delta)
	_shake = Vector2.ZERO if _shake_time <= 0.0 else Vector2(
		randf_range(-1.0, 1.0) * _shake_time * 18.0,
		randf_range(-1.0, 1.0) * _shake_time * 18.0
	)
	_combo_time = maxf(0.0, _combo_time - delta)
	for effect in _effects:
		if not bool(effect.get("active", false)):
			continue
		effect.age = float(effect.get("age", 0.0)) + delta
		if float(effect.age) >= float(effect.get("life", 0.45)):
			effect.active = false
	if not _resolution.is_empty():
		_resolution_time += clampf(delta, 0.0, 0.1)
		_play_stage_feedback()
		if _resolution_time > _resolution_duration():
			_resolution = {}
			_resolution_time = 0.0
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
	ArcadeArt.draw_backdrop(self, "match3", Rect2(Vector2.ZERO, size), 0.16, Vector2(0.50, 0.46))
	var board_bounds := Rect2(_origin - Vector2(14, 14), Vector2(_cell_size * SIZE + 28, _cell_size * SIZE + 28))
	draw_style_box(PlaygroundUI.style(Color(0.05, 0.09, 0.14, 0.78), 24, Color(accent, 0.62), 2, 12, Color(0, 0, 0, 0.26)), board_bounds)
	var board: Array = engine.state.get("board", [])
	var palette: Array = engine.state.get("palette", [])
	var selected := int(engine.state.get("selected", -1))
	var hint: Array = engine.state.get("hintCells", [])
	var jelly: Array = engine.state.get("jelly", [])
	var crates: Array = engine.state.get("crates", [])
	var resolving := not _resolution.is_empty()
	var motions: Dictionary = {}
	var highlight: Array = []
	if resolving:
		var visual := _visual_animation()
		board = visual.board
		motions = visual.get("motions", {})
		highlight = visual.get("highlight", [])
		jelly = visual.get("jelly", jelly)
		crates = visual.get("crates", crates)
		selected = -1
		hint = []
	for index in mini(SIZE * SIZE, board.size()):
		var rect := cell_rect(index).grow(-3.0)
		rect.position += shake
		var value := int(board[index])
		var tint := _color_for(palette, value)
		draw_style_box(PlaygroundUI.style(Color(0.08, 0.12, 0.18, 0.68), maxi(7, int(_cell_size * 0.14)), Color(accent, 0.24), 1), rect)
		if index < jelly.size() and int(jelly[index]) > 0:
			_draw_jelly(rect.grow(-2), int(jelly[index]))
		if index in hint:
			draw_arc(rect.get_center(), rect.size.x * 0.46, 0, TAU, 30, Color("#f1bb3e"), maxf(2.0, _cell_size * 0.04), true)
		if index == selected:
			draw_style_box(PlaygroundUI.style(Color(1, 1, 1, 0.0), 14, Color.WHITE, 4), rect)
		if index in highlight:
			var pulse := 0.5 + 0.5 * sin(_clock * 22.0)
			draw_style_box(PlaygroundUI.style(Color(1, 1, 1, 0.06 + pulse * 0.10), 14, Color(accent.lightened(0.35), 0.55), 3), rect)
	for index in mini(SIZE * SIZE, board.size()):
		var value := int(board[index])
		if value <= 0:
			continue
		var inner := cell_rect(index).grow(-3.0 - _cell_size * 0.12)
		inner.position += shake + Vector2(motions.get(index, Vector2.ZERO))
		if inner.get_center().y < _origin.y + _cell_size * 0.22:
			continue
		draw_circle(inner.get_center() + Vector2(0, _cell_size * 0.08), inner.size.x * 0.28, Color(0.1, 0.08, 0.08, 0.14))
		_draw_candy(inner, Match3Rules.candy_color(value), _color_for(palette, value))
		_draw_special(inner, Match3Rules.candy_kind(value))
	for index in mini(SIZE * SIZE, crates.size()):
		if int(crates[index]) > 0:
			_draw_crate(cell_rect(index).grow(-3), int(crates[index]))
	if str(engine.state.get("phase", "")) == "ready":
		_draw_center_hint("点击开始，交换相邻糖果")
	elif str(engine.state.get("phase", "")) == "finished":
		_draw_center_hint("花园目标完成" if bool(engine.state.get("won", false)) else "看看还差多少，再试一次吧")
	_draw_effects(shake)
	_draw_combo_banner()


func _draw_candy(rect: Rect2, value: int, tint: Color) -> void:
	var center := rect.get_center() + Vector2(0, sin(_clock * 2.2 + value) * _cell_size * 0.018)
	var radius := rect.size.x * 0.31
	if value >= 1 and value <= 6:
		var sprite_bounds := Rect2(center - Vector2(radius * 1.40, radius * 1.40), Vector2(radius * 2.80, radius * 2.80))
		if ArcadeArt.draw_prop(self, "match3", "gem-%s" % value, sprite_bounds):
			return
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


func _draw_special(rect: Rect2, kind: int) -> void:
	var center := rect.get_center()
	var marker_size := rect.size.x * 0.20
	if kind in [Match3Rules.KIND_ROW, Match3Rules.KIND_COLUMN]:
		var direction := Vector2.RIGHT if kind == Match3Rules.KIND_ROW else Vector2.DOWN
		var offset := direction.orthogonal() * marker_size * 0.44
		for side in [-1, 1]:
			var line_center: Vector2 = center + offset * side
			draw_line(line_center - direction * marker_size, line_center + direction * marker_size, Color.WHITE, 3.0, true)
	elif kind == Match3Rules.KIND_COLOR:
		draw_circle(center, marker_size, Color("#202c49"))
		draw_arc(center, marker_size * 0.76, 0, TAU, 16, Color("#fff2b4"), 2.0, true)
		draw_circle(center, marker_size * 0.28, Color.WHITE)
	elif kind == Match3Rules.KIND_WRAPPED:
		draw_arc(center, marker_size * 1.1, 0, TAU, 20, Color("#fff6b8"), 4.0, true)
		for ray in 6:
			var angle := TAU * float(ray) / 6.0
			draw_circle(center + Vector2(cos(angle), sin(angle)) * marker_size * 0.8, 2.5, Color.WHITE)


func _draw_jelly(rect: Rect2, layers: int) -> void:
	var tint := Color("#f68cb9") if layers == 1 else Color("#a582e7")
	draw_style_box(PlaygroundUI.style(Color(tint, 0.40), int(rect.size.x * 0.22), Color(tint.lightened(0.24), 0.8), 2), rect)
	for dot in 3:
		var offset := Vector2((dot - 1) * rect.size.x * 0.17, sin(_clock * 1.8 + dot) * 3.0 - rect.size.y * 0.28)
		draw_circle(rect.get_center() + offset, maxf(2.0, rect.size.x * 0.035), Color(1, 1, 1, 0.55))


func _draw_crate(rect: Rect2, hp: int) -> void:
	var center := rect.get_center()
	var side := rect.size.x * 0.40
	var bounds := Rect2(center - Vector2(side, side), Vector2(side * 2, side * 2))
	draw_style_box(PlaygroundUI.style(Color("#c38b54"), 10, Color("#ffe0a3"), 3), bounds)
	draw_style_box(PlaygroundUI.style(Color("#e9b875"), 7, Color("#865a39"), 2), bounds.grow(-6))
	draw_line(bounds.position + Vector2(8, 8), bounds.end - Vector2(8, 8), Color("#a66e3f"), 5.0, true)
	draw_line(Vector2(bounds.end.x - 8, bounds.position.y + 8), Vector2(bounds.position.x + 8, bounds.end.y - 8), Color("#a66e3f"), 5.0, true)
	if hp > 1:
		draw_style_box(PlaygroundUI.style(Color("#fff0bd"), 8, Color("#986a42"), 1), Rect2(center - Vector2(13, 11), Vector2(26, 22)))
		draw_string(PlaygroundUI.font(), center + Vector2(-6, 8), str(hp), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color("#65422d"))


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
		var ratio := clampf(float(effect.get("age", 0.0)) / maxf(0.04, float(effect.get("life", 0.45))), 0.0, 1.0)
		var center := Vector2(effect.get("position", Vector2.ZERO)) + shake
		var tint: Color = effect.get("color", accent)
		match str(effect.get("kind", "")):
			"match":
				draw_arc(center, _cell_size * (0.22 + ratio * 0.32), 0, TAU, 24, Color(tint, (1.0 - ratio) * 0.74), 2.4, true)
				for spark_index in 6:
					var angle := TAU * float(spark_index) / 6.0 + _clock
					var radius := _cell_size * (0.08 + ratio * 0.38)
					draw_circle(center + Vector2(cos(angle), sin(angle)) * radius, maxf(1.4, 2.8 * (1.0 - ratio)), Color(tint, 1.0 - ratio))
			"invalid":
				draw_line(center + Vector2(-10, -10), center + Vector2(10, 10), Color(tint, (1.0 - ratio) * 0.9), 4.0, true)
				draw_line(center + Vector2(10, -10), center + Vector2(-10, 10), Color(tint, (1.0 - ratio) * 0.9), 4.0, true)
			"celebrate":
				draw_arc(center, 28.0 + ratio * 76.0, 0, TAU, 32, Color(tint, (1.0 - ratio) * 0.72), 4.0, true)


func _draw_combo_banner() -> void:
	if _combo_time <= 0.0 or _combo_banner.is_empty():
		return
	var ratio := clampf(_combo_time / 1.0, 0.0, 1.0)
	var font := PlaygroundUI.font()
	var width := font.get_string_size(_combo_banner, HORIZONTAL_ALIGNMENT_LEFT, -1, 23).x + 48.0
	var rect := Rect2(Vector2((size.x - width) * 0.5, 22.0), Vector2(width, 44.0))
	draw_style_box(PlaygroundUI.style(Color(accent, 0.86 * ratio), 16, Color(1, 1, 1, 0.18 * ratio), 1), rect)
	draw_string(font, rect.position + Vector2(24, 30), _combo_banner, HORIZONTAL_ALIGNMENT_LEFT, width - 48.0, 22, Color(1, 1, 1, ratio))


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
			"life": 0.45,
			"color": accent,
			"chain": 1,
		})


func _color_for(palette: Array, value: int) -> Color:
	var color_index := Match3Rules.candy_color(value)
	if color_index > 0 and color_index <= palette.size():
		return Color(str(palette[color_index - 1]))
	return Color("#c5b9c5")


func _gui_input(event: InputEvent) -> void:
	if is_resolving() or not interactive or engine == null or str(engine.state.get("phase", "")) == "finished":
		cancel_gesture()
		return
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if event.canceled:
			cancel_gesture()
			accept_event()
			return
		_last_touch_msec = Time.get_ticks_msec()
		if event.pressed:
			if _pointer_index >= 0 or _mouse_down:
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
			if _pointer_index >= 0:
				return
			_mouse_down = true
			_pointer_cell = index_at(event.position)
			_pointer_start = event.position
			_pointer_used = false
		elif _mouse_down:
			_finish_gesture(event.position)
		accept_event()
	elif event is InputEventMouseMotion and _mouse_down:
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
		swap_requested.emit(_pointer_cell, target)


func _finish_gesture(point: Vector2) -> void:
	_drag_gesture(point)
	if not _pointer_used and _pointer_cell >= 0:
		var index := index_at(point)
		if index == _pointer_cell:
			cell_pressed.emit(index)
	cancel_gesture()


func _visual_animation() -> Dictionary:
	var before: Array = _resolution.get("beforeBoard", [])
	var swapped: Array = _resolution.get("swappedBoard", before)
	if str(_resolution.get("type", "")) == "invalid_swap":
		return {
			"board": swapped if _resolution_time < 0.16 else before,
			"motions": {},
			"highlight": [_resolution.get("first", -1), _resolution.get("second", -1)],
		}
	if _resolution_time < 0.14:
		return {"board": before, "motions": {}, "highlight": []}
	if _resolution_time < 0.26:
		var first := int(_resolution.get("first", -1))
		var second := int(_resolution.get("second", -1))
		var progress := clampf((_resolution_time - 0.14) / 0.12, 0.0, 1.0)
		var offset := cell_rect(second).position - cell_rect(first).position
		return {"board": swapped, "motions": {first: -offset * progress, second: offset * progress}, "highlight": []}
	var stages: Array = _resolution.get("stages", [])
	var stage_cursor := _resolution_time - 0.26
	for stage_value in stages:
		if not stage_value is Dictionary:
			continue
		if stage_cursor < 0.13:
			return {
				"board": stage_value.get("matchedBoard", swapped),
				"motions": {},
				"highlight": stage_value.get("matches", []),
				"jelly": stage_value.get("beforeJelly", engine.state.get("jelly", [])),
				"crates": stage_value.get("beforeCrates", engine.state.get("crates", [])),
			}
		stage_cursor -= 0.13
		if stage_cursor < 0.13:
			return {
				"board": stage_value.get("clearedBoard", swapped),
				"motions": {},
				"highlight": stage_value.get("matches", []),
				"jelly": stage_value.get("jelly", engine.state.get("jelly", [])),
				"crates": stage_value.get("crates", engine.state.get("crates", [])),
			}
		stage_cursor -= 0.13
		if stage_cursor < 0.13:
			var motions: Dictionary = {}
			var progress := clampf(stage_cursor / 0.13, 0.0, 1.0)
			for fall in stage_value.get("falls", []):
				if not fall is Dictionary:
					continue
				var fall_index := int(fall.get("index", -1))
				if fall_index >= 0:
					motions[fall_index] = Vector2(0, -float(fall.get("rows", 0)) * _cell_size * (1.0 - progress))
			return {
				"board": stage_value.get("refilledBoard", swapped),
				"motions": motions,
				"highlight": [],
				"jelly": stage_value.get("jelly", engine.state.get("jelly", [])),
				"crates": stage_value.get("crates", engine.state.get("crates", [])),
			}
		stage_cursor -= 0.13
		swapped = stage_value.get("refilledBoard", swapped)
	return {
		"board": _resolution.get("finalBoard", engine.state.get("board", before)),
		"motions": {},
		"highlight": [],
	}


func _play_stage_feedback() -> void:
	if _resolution.is_empty() or str(_resolution.get("type", "")) == "invalid_swap" or _resolution_time < 0.26:
		return
	var stages: Array = _resolution.get("stages", [])
	if stages.is_empty():
		return
	var stage_index := clampi(int(floor((_resolution_time - 0.26) / 0.39)), 0, stages.size() - 1)
	if stage_index == _stage_feedback:
		return
	_stage_feedback = stage_index
	var stage_value: Variant = stages[stage_index]
	if not stage_value is Dictionary:
		return
	var matched_board: Array = stage_value.get("matchedBoard", [])
	var palette: Array = engine.state.get("palette", [])
	for raw_index in stage_value.get("matches", []):
		var index := int(raw_index)
		var value := int(matched_board[index]) if index >= 0 and index < matched_board.size() else 0
		_add_effect("match", cell_rect(index).get_center(), 0.34, {
			"color": _color_for(palette, value),
			"chain": stage_index + 1,
		})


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
