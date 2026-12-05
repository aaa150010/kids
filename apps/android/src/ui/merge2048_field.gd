class_name Merge2048Field
extends Control

signal action_requested(action: Dictionary)

var engine
var accent := Color("#3f7f72")
var soft := Color("#dff0eb")
var interactive := true

var _board_rect := Rect2()
var _origin := Vector2.ZERO
var _cell := 1.0
var _gap := 8.0
var _pointer_start := Vector2.ZERO
var _pointer_used := false
var _touch_device := -1
var _last_touch_msec := -1000
var _mouse_down := false
var _resolution_time := 0.0
var _resolution: Dictionary = {}
var _clock := 0.0
var _effects: Array = []
var _effect_cursor := 0
var _shake := Vector2.ZERO
var _shake_time := 0.0

const MAX_EFFECTS := 48

const TILE_COLORS := {
	2: Color("#f8f1db"),
	4: Color("#f5e4bd"),
	8: Color("#f3c978"),
	16: Color("#edae63"),
	32: Color("#e58c5a"),
	64: Color("#d86b4f"),
	128: Color("#d5b74d"),
	256: Color("#c9a33f"),
	512: Color("#9e9f52"),
	1024: Color("#6e9d66"),
	2048: Color("#3f8c79"),
}


func _ready() -> void:
	custom_minimum_size = Vector2(440, 440)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	resized.connect(_layout)
	_layout()
	_ensure_effects()


func bind(value) -> void:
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
	if not value:
		cancel_gesture()
	queue_redraw()


func cancel_gesture() -> void:
	_pointer_used = false
	_touch_device = -1
	_mouse_down = false
	_resolution_time = 0.0
	_resolution = {}


func _notification(what: int) -> void:
	if what in [
		NOTIFICATION_APPLICATION_FOCUS_OUT,
		NOTIFICATION_APPLICATION_PAUSED,
		NOTIFICATION_WM_CLOSE_REQUEST,
	]:
		cancel_gesture()


func _layout() -> void:
	if size.x < 1.0 or size.y < 1.0:
		return
	var margin := clampf(minf(size.x, size.y) * 0.045, 14.0, 30.0)
	var room := size - Vector2.ONE * margin * 2.0
	_cell = minf((room.x - _gap * 3.0) / 4.0, (room.y - _gap * 3.0) / 4.0)
	var extent := Vector2(_cell * 4.0 + _gap * 3.0, _cell * 4.0 + _gap * 3.0)
	_board_rect = Rect2((size - extent) * 0.5, extent)
	_origin = _board_rect.position


func consume_events(events: Array) -> void:
	for event in events:
		if event is Dictionary and str(event.get("type", "")) == "resolution":
			_resolution = event.duplicate(true)
			_resolution_time = 0.001
			var merges: Array = event.get("merges", [])
			for merge_value in merges:
				if not merge_value is Dictionary:
					continue
				var merge: Dictionary = merge_value
				var index := int(merge.get("index", -1))
				if index < 0:
					continue
				var value := int(merge.get("value", 0))
				_add_effect("merge", _cell_center(index), 0.62, {
					"color": TILE_COLORS.get(value, accent),
					"value": value,
				})
			if not merges.is_empty():
				_shake_time = maxf(_shake_time, 0.12)
			break
	queue_redraw()


func is_resolving() -> bool:
	return not _resolution.is_empty() and _resolution_time < 0.52


func _process(delta: float) -> void:
	if _parent_paused():
		return
	_clock += delta
	_shake_time = maxf(0.0, _shake_time - delta)
	_shake = Vector2.ZERO if _shake_time <= 0.0 else Vector2(
		randf_range(-1.0, 1.0) * _shake_time * 15.0,
		randf_range(-1.0, 1.0) * _shake_time * 15.0
	)
	var active := _shake_time > 0.0
	for effect in _effects:
		if not bool(effect.get("active", false)):
			continue
		effect.age = float(effect.get("age", 0.0)) + delta
		if float(effect.age) >= float(effect.get("life", 0.5)):
			effect.active = false
		else:
			active = true
	if _resolution.is_empty():
		if active:
			queue_redraw()
		return
	_resolution_time = minf(0.52, _resolution_time + clampf(delta, 0.0, 0.1))
	if _resolution_time >= 0.52:
		_resolution = {}
	if active or not _resolution.is_empty():
		queue_redraw()


func _parent_paused() -> bool:
	var owner := get_parent()
	while owner != null:
		if owner is NativeGameScreen:
			return owner.paused
		owner = owner.get_parent()
	return false


func _draw() -> void:
	if engine == null or engine.state.is_empty() or _cell <= 1.0:
		return
	var shake := _shake
	ArcadeArt.draw_backdrop(self, "merge2048", Rect2(Vector2.ZERO, size), 0.14, Vector2(0.50, 0.48))
	draw_style_box(PlaygroundUI.style(Color(0.04, 0.06, 0.08, 0.72), 14, Color(accent, 0.50), 3), Rect2(_board_rect.position + shake, _board_rect.size).grow(14.0))
	draw_style_box(PlaygroundUI.style(Color(0.08, 0.11, 0.12, 0.82), 10, Color(accent, 0.28), 1), Rect2(_board_rect.position + shake, _board_rect.size))
	var draw_board: Array = engine.state.get("board", [])
	if is_resolving():
		if _resolution_time < 0.11:
			draw_board = _resolution.get("beforeBoard", draw_board)
		elif _resolution_time < 0.25:
			draw_board = _resolution.get("slideBoard", draw_board)
		elif _resolution_time < 0.39:
			draw_board = _resolution.get("mergedBoard", draw_board)
		else:
			draw_board = _resolution.get("finalBoard", draw_board)
	for y in 4:
		for x in 4:
			var cell_index := y * 4 + x
			var value := int(draw_board[cell_index]) if cell_index < draw_board.size() else 0
			var rect := Rect2(_origin + Vector2(float(x), float(y)) * (_cell + _gap) + shake, Vector2.ONE * _cell)
			_draw_tile(rect, value)
			if is_resolving() and _resolution_time >= 0.25 and _resolution_time < 0.42:
				for merge_event in _resolution.get("merges", []):
					if merge_event is Dictionary and int(merge_event.get("index", -1)) == cell_index:
						var pulse := 1.0 - clampf((_resolution_time - 0.25) / 0.17, 0.0, 1.0)
						draw_arc(rect.get_center(), rect.size.x * (0.34 + pulse * 0.22), 0.0, TAU, 28, Color(accent.lightened(0.24), 0.45 + pulse * 0.45), 3.0, true)
		if is_resolving() and _resolution_time >= 0.39:
			var spawn_value: Variant = _resolution.get("spawn", {})
			if spawn_value is Dictionary and not spawn_value.is_empty():
				var spawn_index := int(spawn_value.get("index", -1))
				if spawn_index >= 0 and int(spawn_index / 4) == y:
					var column := spawn_index % 4
					var spawn_rect := Rect2(_origin + Vector2(float(column), float(y)) * (_cell + _gap), Vector2.ONE * _cell)
					var scale := clampf((_resolution_time - 0.39) / 0.13, 0.0, 1.0)
					draw_arc(spawn_rect.get_center(), spawn_rect.size.x * (0.54 - scale * 0.18), 0.0, TAU, 28, Color(accent, 0.75 * (1.0 - scale * 0.35)), 3.0, true)
	if str(engine.state.get("phase", "")) == "result":
		draw_string(PlaygroundUI.font(), Vector2(_board_rect.position.x, _board_rect.end.y + 30.0), "没有可以合并的数字啦", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, accent)
	_draw_effects(shake)


func _draw_tile(rect: Rect2, value: int) -> void:
	var tint: Color = TILE_COLORS.get(value, Color("#326c61"))
	if value == 0:
		draw_style_box(PlaygroundUI.style(Color(0.10, 0.12, 0.10, 0.48), 10, Color(0.48, 0.56, 0.48, 0.18), 1), rect)
		return
	draw_style_box(PlaygroundUI.style(tint.darkened(0.10), 13, tint.darkened(0.24), 2, 3, Color(0, 0, 0, 0.12)), rect)
	var font_size := 40 if value < 100 else 31 if value < 1000 else 25 if value < 10000 else 19
	var text_color := Color("#29473f") if value <= 4 else Color("#fff9ed")
	var text := str(value)
	var font := PlaygroundUI.font()
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_string(font, rect.get_center() + Vector2(-width * 0.5, font_size * 0.34), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, text_color)
	draw_line(rect.position + Vector2(9, 9), rect.position + Vector2(rect.size.x - 9, 9), Color(1, 1, 1, 0.24), 1.5, true)


func _draw_effects(shake: Vector2) -> void:
	for effect in _effects:
		if not bool(effect.get("active", false)):
			continue
		var ratio := clampf(float(effect.get("age", 0.0)) / maxf(0.04, float(effect.get("life", 0.5))), 0.0, 1.0)
		var center := Vector2(effect.get("position", Vector2.ZERO)) + shake
		var tint: Color = effect.get("color", accent)
		match str(effect.get("kind", "")):
			"merge":
				draw_arc(center, _cell * (0.28 + ratio * 0.45), 0, TAU, 28, Color(tint, (1.0 - ratio) * 0.82), 3.2, true)
				var text := "+%s" % int(effect.get("value", 0))
				draw_string(
					PlaygroundUI.font(),
					center + Vector2(-42, -_cell * (0.40 + ratio * 0.48)),
					text,
					HORIZONTAL_ALIGNMENT_CENTER,
					84,
					18,
					Color(tint.darkened(0.30), 1.0 - ratio)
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
			"value": 0,
		})


func _cell_center(index: int) -> Vector2:
	var column := index % 4
	var row := int(index / 4)
	return Vector2(_origin + Vector2(float(column), float(row)) * (_cell + _gap) + Vector2.ONE * _cell * 0.5)


func _gui_input(event: InputEvent) -> void:
	if is_resolving() or not interactive or engine == null or str(engine.state.get("phase", "")) != "playing":
		cancel_gesture()
		return
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		if event.pressed:
			if _touch_device >= 0:
				accept_event()
				return
			_touch_device = event.index
			_pointer_start = event.position
			_pointer_used = false
		elif event.index == _touch_device:
			_release_gesture(event.position)
			_touch_device = -1
		accept_event()
	elif event is InputEventScreenDrag:
		_last_touch_msec = Time.get_ticks_msec()
		if event.index == _touch_device:
			_drag_gesture(event.position)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if event.pressed:
			_mouse_down = true
			_pointer_start = event.position
			_pointer_used = false
		else:
			var was_down := _mouse_down
			_mouse_down = false
			if was_down:
				_release_gesture(event.position)
		accept_event()
	elif event is InputEventMouseMotion and _mouse_down:
		_drag_gesture(event.position)
		accept_event()


func _drag_gesture(point: Vector2) -> void:
	if _pointer_used:
		return
	var delta := point - _pointer_start
	if delta.length() < 24.0:
		return
	_pointer_used = true
	if absf(delta.x) > absf(delta.y):
		action_requested.emit({"type": "move", "dir": "right" if delta.x > 0.0 else "left"})
	else:
		action_requested.emit({"type": "move", "dir": "down" if delta.y > 0.0 else "up"})


func _release_gesture(point: Vector2) -> void:
	_pointer_used = false
