class_name TetrisField
extends Control

signal action_requested(action: Dictionary)

const COLORS := {
	"I": Color("#56b7c9"),
	"O": Color("#e2b84d"),
	"T": Color("#9a70c4"),
	"S": Color("#79ae59"),
	"Z": Color("#d26e5d"),
	"J": Color("#547fbf"),
	"L": Color("#d28a4b"),
}
const RULES := preload("res://src/games/tetris_rules.gd")

var engine
var accent := Color("#4d6f91")
var soft := Color("#e4ecf5")
var interactive := true

var _board_rect := Rect2()
var _origin := Vector2.ZERO
var _cell := 1.0
var _pointer_start := Vector2.ZERO
var _pointer_used := false
var _touch_device := -1
var _last_touch_msec := -1000
var _mouse_down := false
var _held_direction := ""
var _repeat_remaining := 0.0
var _repeat_started := false
var _clock := 0.0
var _clear_rows: Array = []
var _clear_flash := 0.0
var _shake := Vector2.ZERO
var _shake_time := 0.0
var _action_flash := 0.0
var _combo_text := ""
var _combo_time := 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(460, 580)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	set_process(true)
	resized.connect(_layout)
	_layout()


func bind(value) -> void:
	engine = value
	_clear_rows.clear()
	_clear_flash = 0.0
	_shake = Vector2.ZERO
	_shake_time = 0.0
	_action_flash = 0.0
	_combo_text = ""
	_combo_time = 0.0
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
	_held_direction = ""
	_repeat_remaining = 0.0
	_repeat_started = false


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
	var margin := clampf(minf(size.x, size.y) * 0.035, 12.0, 26.0)
	var available := size - Vector2.ONE * margin * 2.0
	_cell = minf(available.x / 10.0, available.y / 20.0)
	var extent := Vector2(_cell * 10.0, _cell * 20.0)
	_board_rect = Rect2((size - extent) * 0.5, extent)
	_origin = _board_rect.position


func consume_events(events: Array) -> void:
	for raw in events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		match str(event.get("type", "")):
			"lock":
				_action_flash = 0.18
			"line_clear":
				_clear_rows = event.get("rows", []).duplicate()
				_clear_flash = 0.52
				_combo_text = "消 %s 行" % int(event.get("count", 1))
				if int(event.get("combo", 0)) >= 2:
					_combo_text += " · 连锁 x%s" % int(event.get("combo", 1))
				_combo_time = 1.0
				_shake_time = maxf(_shake_time, 0.14 + float(event.get("count", 1)) * 0.035)
				SfxMap.play(&"match")
				FeedbackKit.haptic(6)
			"finished":
				_shake_time = maxf(_shake_time, 0.26)
				SfxMap.play(&"error")
	queue_redraw()


func consume_action(action: Dictionary, result: Dictionary) -> void:
	if not bool(result.get("changed", false)):
		return
	match str(action.get("type", "")):
		"move":
			_action_flash = 0.10
		"rotate":
			_action_flash = 0.16
		"hold":
			_action_flash = 0.22
		"hard_drop":
			_action_flash = 0.30
			_shake_time = maxf(_shake_time, 0.10)
	queue_redraw()


func _process(delta: float) -> void:
	if _parent_paused():
		return
	_clock += delta
	_clear_flash = maxf(0.0, _clear_flash - delta)
	_action_flash = maxf(0.0, _action_flash - delta)
	_combo_time = maxf(0.0, _combo_time - delta)
	_shake_time = maxf(0.0, _shake_time - delta)
	_shake = Vector2.ZERO if _shake_time <= 0.0 else Vector2(
		randf_range(-1.0, 1.0) * _shake_time * 16.0,
		randf_range(-1.0, 1.0) * _shake_time * 16.0
	)
	if _clear_flash > 0.0 or _action_flash > 0.0 or _combo_time > 0.0 or _shake_time > 0.0:
		queue_redraw()
	if not _held_direction.is_empty() and _pointer_used:
		_repeat_remaining -= clampf(delta, 0.0, 0.1)
		if _repeat_remaining <= 0.0:
			action_requested.emit({"type": "move", "dir": _held_direction})
			_repeat_remaining = 0.055 if _repeat_started else 0.18
			_repeat_started = true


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
	ArcadeArt.draw_backdrop(self, "tetris", Rect2(Vector2.ZERO, size), 0.16, Vector2(0.50, 0.48))
	var board := Rect2(_board_rect.position + shake, _board_rect.size).grow(12.0)
	draw_style_box(PlaygroundUI.style(Color(0.03, 0.05, 0.08, 0.82), 14, Color(accent, 0.54), 3), board)
	draw_style_box(PlaygroundUI.style(Color(0.02, 0.04, 0.07, 0.90), 10, Color(accent, 0.34), 1), Rect2(_board_rect.position + shake, _board_rect.size))
	for y in 20:
		for x in 10:
			var value := int(engine.board_cell(x, y))
			var rect := Rect2(_origin + Vector2(float(x), float(y)) * _cell + shake, Vector2(_cell, _cell)).grow(-1.2)
			_draw_cell(rect, value)
	var active: Dictionary = engine.state.get("active", {})
	if not active.is_empty():
		var ghost_y := int(engine.ghost_y())
		for cell in engine.current_cells(ghost_y):
			if cell.y < 0 or cell.y >= 20:
				continue
			_draw_empty_piece(Rect2(_origin + Vector2(float(cell.x), float(cell.y)) * _cell + shake, Vector2(_cell, _cell)).grow(-1.2))
		for cell in engine.current_cells():
			if cell.y < 0 or cell.y >= 20:
				continue
			_draw_piece(Rect2(_origin + Vector2(float(cell.x), float(cell.y)) * _cell + shake, Vector2(_cell, _cell)).grow(-1.2), str(active.get("kind", "")))
	_draw_clear_effects(shake)
	_draw_hold()
	_draw_next()


func _draw_clear_effects(shake: Vector2) -> void:
	if _action_flash > 0.0:
		var action_ratio := clampf(_action_flash / 0.30, 0.0, 1.0)
		draw_style_box(
			PlaygroundUI.style(Color(accent, 0.10 * action_ratio), 15, Color(accent.lightened(0.32), 0.44 * action_ratio), 3),
			Rect2(_board_rect.position + shake, _board_rect.size)
		)
	if _clear_flash > 0.0:
		var clear_ratio := clampf(_clear_flash / 0.52, 0.0, 1.0)
		for raw_row in _clear_rows:
			var row := int(raw_row)
			var row_rect := Rect2(
				_origin + Vector2(0, float(row) * _cell) + shake,
				Vector2(_cell * 10.0, _cell)
			)
			draw_style_box(PlaygroundUI.style(Color(1.0, 0.91, 0.56, 0.42 * clear_ratio), 4, Color(1.0, 0.98, 0.78, 0.82), 2), row_rect)
			var scan_x := row_rect.position.x + row_rect.size.x * (1.0 - clear_ratio)
			draw_line(
				Vector2(scan_x, row_rect.position.y - 5.0),
				Vector2(scan_x, row_rect.end.y + 5.0),
				Color(1.0, 0.98, 0.78, clear_ratio),
				4.0,
				true
			)
	if _combo_time > 0.0 and not _combo_text.is_empty():
		var combo_ratio := clampf(_combo_time / 1.0, 0.0, 1.0)
		var font := PlaygroundUI.font()
		var width := font.get_string_size(_combo_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 38.0
		var rect := Rect2(Vector2(_board_rect.get_center().x - width * 0.5, _board_rect.position.y + 14.0), Vector2(width, 38.0))
		draw_style_box(PlaygroundUI.style(Color(accent, 0.88 * combo_ratio), 14, Color(1, 1, 1, 0.18), 1), rect)
		draw_string(font, rect.position + Vector2(19, 26), _combo_text, HORIZONTAL_ALIGNMENT_LEFT, width - 38.0, 19, Color(1, 1, 1, combo_ratio))


func _draw_cell(rect: Rect2, value: int) -> void:
	if value <= 0:
		draw_style_box(PlaygroundUI.style(Color(0.10, 0.14, 0.18, 0.42), 3, Color(0.48, 0.58, 0.62, 0.16), 1), rect)
		return
	var kind: String = str(RULES.KINDS[clampi(value - 1, 0, RULES.KINDS.size() - 1)])
	_draw_piece(rect, kind)


func _draw_piece(rect: Rect2, kind: String) -> void:
	var tint: Color = COLORS.get(kind, accent)
	draw_style_box(PlaygroundUI.style(tint.darkened(0.24), 5, tint.darkened(0.42), 1), Rect2(rect.position + Vector2(0, 3), rect.size))
	draw_style_box(PlaygroundUI.style(tint, 5, tint.darkened(0.34), 1), rect)
	draw_line(rect.position + Vector2(4, 4), rect.position + Vector2(rect.size.x - 4, 4), Color(1, 1, 1, 0.24), maxf(1.0, rect.size.x * 0.05), true)


func _draw_empty_piece(rect: Rect2) -> void:
	draw_style_box(PlaygroundUI.style(Color(1, 1, 1, 0.10), 5, Color(accent, 0.22), 1), rect)


func _draw_next() -> void:
	var next := str(engine.state.get("next", ""))
	if next.is_empty():
		return
	var panel := Rect2(size.x - 138.0, 18.0, 118.0, 98.0)
	draw_style_box(PlaygroundUI.style(Color(0.03, 0.05, 0.08, 0.76), 10, Color(accent, 0.34), 1), panel)
	draw_string(PlaygroundUI.font(), panel.position + Vector2(12, 23), "下一块", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ArcadeArt.MUTED)
	var cells: Array = RULES.SHAPES.get(next, [])
	if cells.is_empty():
		return
	var shape: Array = cells[0]
	var min_x := 99
	var max_x := -99
	var min_y := 99
	var max_y := -99
	for cell in shape:
		min_x = mini(min_x, int(cell.x))
		max_x = maxi(max_x, int(cell.x))
		min_y = mini(min_y, int(cell.y))
		max_y = maxi(max_y, int(cell.y))
	var size_cell := 18.0
	var shape_size := Vector2(float(max_x - min_x + 1) * size_cell, float(max_y - min_y + 1) * size_cell)
	var start := panel.get_center() + Vector2(0, 8) - shape_size * 0.5
	for cell in shape:
		_draw_piece(Rect2(start + Vector2(float(cell.x - min_x), float(cell.y - min_y)) * size_cell, Vector2.ONE * size_cell).grow(-1.5), next)


func _draw_hold() -> void:
	var held := str(engine.state.get("hold", ""))
	var panel := Rect2(18.0, 18.0, 108.0, 92.0)
	draw_style_box(PlaygroundUI.style(Color(0.03, 0.05, 0.08, 0.76), 10, Color(accent, 0.34), 1), panel)
	draw_string(PlaygroundUI.font(), panel.position + Vector2(12, 23), "暂存", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ArcadeArt.MUTED)
	if held.is_empty():
		draw_string(PlaygroundUI.font(), panel.get_center() + Vector2(-24, 8), "空", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, ArcadeArt.MUTED)
		return
	var tint := Color(COLORS.get(held, accent), 0.72 if bool(engine.state.get("holdUsed", false)) else 1.0)
	var center := panel.get_center() + Vector2(0, 10)
	draw_style_box(PlaygroundUI.style(tint, 10, tint.darkened(0.28), 2), Rect2(center - Vector2(22, 22), Vector2(44, 44)))
	var font := PlaygroundUI.font()
	var text_size := font.get_string_size(held, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
	draw_string(font, center + Vector2(-text_size * 0.5, 8), held, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, ArcadeArt.FOREGROUND)


func _gui_input(event: InputEvent) -> void:
	if not interactive or engine == null or str(engine.state.get("phase", "")) != "playing":
		return
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		if event.pressed:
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
	if delta.length() < 28.0:
		return
	_pointer_used = true
	if absf(delta.x) > absf(delta.y):
		_held_direction = "right" if delta.x > 0.0 else "left"
		_repeat_remaining = 0.18
		_repeat_started = false
		action_requested.emit({"type": "move", "dir": _held_direction})
	else:
		action_requested.emit({"type": "soft_drop"})


func _release_gesture(point: Vector2) -> void:
	if not _pointer_used and not _pointer_start.is_zero_approx() and point.distance_to(_pointer_start) < 24.0:
		action_requested.emit({"type": "rotate"})
	_pointer_used = false
	_held_direction = ""
	_repeat_remaining = 0.0
	_repeat_started = false
