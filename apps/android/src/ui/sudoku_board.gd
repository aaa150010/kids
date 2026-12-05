class_name SudokuBoard
extends Control

# 交互依据：reference-matrix.sudoku / Simon Tatham's Portable Puzzle
# Collection "Solo"（MIT，仅参考候选数、输入、冲突、提示和撤销）。
# 棋盘、数字造型与动画均在本文件独立实现。

signal cell_pressed(position: int)

var rules: SudokuRules
var interactive := true
var accent := Color("#51418f")
var _touch_index := -1
var _touch_guard_msec := -1000
var _press_point := Vector2.ZERO
var _pressing := false
var _clock := 0.0
var _previous_values := ""
var _digit_change_index := -1
var _digit_motion := 1.0
var _notes_signature := ""
var _notes_motion := 1.0
var _invalid_index := -1
var _invalid_elapsed := 0.0
var _completion_motion := 1.0
var _previous_phase := ""
var _pulse_redraw_elapsed := 0.0

const PULSE_INTERVAL := 1.0 / 30.0
const DIGIT_ANIMATION_TIME := 0.20
const INVALID_ANIMATION_TIME := 0.26
const COMPLETION_ANIMATION_TIME := 0.42


func _ready() -> void:
	custom_minimum_size = Vector2(440, 440)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	resized.connect(queue_redraw)


func update_board(value: SudokuRules) -> void:
	rules = value
	var values := str(value.state.get("values", ""))
	if not _previous_values.is_empty() and values != _previous_values:
		_digit_change_index = _changed_index(_previous_values, values)
		_digit_motion = 0.0
	var notes_signature := str(value.state.get("notes", {}))
	if not _notes_signature.is_empty() and notes_signature != _notes_signature:
		_notes_motion = 0.0
	var phase := str(value.state.get("phase", ""))
	if phase == "finished" and _previous_phase != "finished":
		_completion_motion = 0.0
	_previous_values = values
	_notes_signature = notes_signature
	_previous_phase = phase
	set_process(true)
	queue_redraw()


func _process(delta: float) -> void:
	if not interactive:
		_pressing = false
		if _digit_motion >= 1.0 and _notes_motion >= 1.0 and _invalid_index < 0 and _completion_motion >= 1.0:
			set_process(false)
			return
	if TabletopLayout.input_blocked(self):
		_pressing = false
		return
	_clock += delta
	var redraw := false
	if _digit_motion < 1.0:
		_digit_motion = minf(1.0, _digit_motion + delta / DIGIT_ANIMATION_TIME)
		redraw = true
	if _notes_motion < 1.0:
		_notes_motion = minf(1.0, _notes_motion + delta / DIGIT_ANIMATION_TIME)
		redraw = true
	if _invalid_index >= 0:
		_invalid_elapsed += delta
		if _invalid_elapsed >= INVALID_ANIMATION_TIME:
			_invalid_index = -1
			_invalid_elapsed = 0.0
		redraw = true
	if _completion_motion < 1.0:
		_completion_motion = minf(1.0, _completion_motion + delta / COMPLETION_ANIMATION_TIME)
		redraw = true
	var selected := int(rules.state.get("selected", -1)) if rules != null else -1
	if interactive and selected >= 0:
		_pulse_redraw_elapsed += delta
		if _pulse_redraw_elapsed >= PULSE_INTERVAL:
			_pulse_redraw_elapsed -= PULSE_INTERVAL
			redraw = true
	if redraw:
		queue_redraw()
	if _needs_frames():
		return
	set_process(false)


func _needs_frames() -> bool:
	if rules == null:
		return false
	return (
		_digit_motion < 1.0
		or _notes_motion < 1.0
		or _invalid_index >= 0
		or _completion_motion < 1.0
		or (interactive and int(rules.state.get("selected", -1)) >= 0)
	)


func metrics() -> Dictionary:
	if rules == null:
		return {"cell": 48.0, "origin": Vector2.ZERO}
	var dimension := rules.size()
	var margin := clampf(minf(size.x, size.y) * 0.045, 18.0, 46.0)
	var cell := minf((size.x - margin * 2.0) / float(dimension), (size.y - margin * 2.0) / float(dimension))
	var extent := Vector2(cell * float(dimension), cell * float(dimension))
	return {"cell": cell, "origin": (size - extent) * 0.5}


func position_for(index: int) -> Vector2:
	var layout := metrics()
	var dimension := rules.size()
	return layout.origin + Vector2(float(index % dimension), float(int(index / dimension))) * float(layout.cell)


func cell_at(point: Vector2) -> int:
	if rules == null:
		return -1
	var layout := metrics()
	var cell := float(layout.cell)
	if cell <= 0:
		return -1
	var local: Vector2 = point - layout.origin
	var col := int(floor(local.x / cell))
	var row := int(floor(local.y / cell))
	var dimension := rules.size()
	if row < 0 or row >= dimension or col < 0 or col >= dimension:
		return -1
	return row * dimension + col


func _draw() -> void:
	if rules == null:
		return
	var layout := metrics()
	var cell := float(layout.cell)
	if cell <= 0:
		return
	var dimension := rules.size()
	var extent := cell * float(dimension)
	ArcadeArt.draw_backdrop(self, "sudoku", Rect2(Vector2.ZERO, size), 0.14, Vector2(0.50, 0.50))
	draw_style_box(PlaygroundUI.style(Color(0.025, 0.035, 0.055, 0.18), 14, Color(accent, 0.62), 3), Rect2(Vector2.ZERO, size))
	var origin: Vector2 = layout.origin
	draw_style_box(PlaygroundUI.style(Color(0.045, 0.065, 0.095, 0.86), 10, Color(accent, 0.72), 3, 8, Color(0, 0, 0, 0.24)), Rect2(origin, Vector2(extent, extent)))
	var selected_index := int(rules.state.get("selected", -1))
	var same_digit := int(str(rules.state.get("values", ""))[selected_index]) if selected_index >= 0 and selected_index < str(rules.state.get("values", "")).length() else 0
	var pulse := _pulse()
	var conflict_cells: Array = []
	if selected_index >= 0 and same_digit > 0:
		conflict_cells = rules.conflict_cells(selected_index, same_digit)
	for index in dimension * dimension:
		var cell_origin := position_for(index)
		if index == _invalid_index:
			var invalid_progress := clampf(_invalid_elapsed / INVALID_ANIMATION_TIME, 0.0, 1.0)
			cell_origin.x += sin(invalid_progress * TAU * 3.0) * cell * 0.08 * (1.0 - invalid_progress)
		var rect := Rect2(cell_origin, Vector2(cell, cell))
		var given := rules.is_given(index)
		var selected_row := int(selected_index / dimension) if selected_index >= 0 else -1
		var selected_col := selected_index % dimension if selected_index >= 0 else -1
		if selected_index >= 0 and (int(index / dimension) == selected_row or index % dimension == selected_col):
			draw_rect(rect, Color(accent.r, accent.g, accent.b, 0.08))
		if selected_index >= 0 and int(int(index / dimension) / rules.box_rows()) == int(selected_row / rules.box_rows()) and int((index % dimension) / rules.box_cols()) == int(selected_col / rules.box_cols()):
			draw_rect(rect, Color(accent.r, accent.g, accent.b, 0.09))
		if index == selected_index:
			draw_rect(rect, Color(1.0, 0.84, 0.38, 0.38 + pulse * 0.14))
			draw_rect(rect.grow(-2.0), Color(accent.r, accent.g, accent.b, 0.68), false, maxf(2.0, cell * 0.035), true)
		elif index == int(rules.state.get("hintCell", -1)):
			draw_rect(rect, Color(0.45, 0.80, 0.55, 0.20 + pulse * 0.16))
			draw_arc(rect.get_center(), cell * (0.35 + pulse * 0.025), 0, TAU, 30, Color(0.30, 0.68, 0.42, 0.68), maxf(2.0, cell * 0.035), true)
		elif given:
			draw_rect(rect, Color(accent.r, accent.g, accent.b, 0.10))
		var digit := int(str(rules.state.get("values", ""))[index])
		if digit > 0:
			var bad := rules.conflicts(index, digit)
			var tint := Color(accent.lightened(0.35), 1.0) if given else Color("#efb34e") if bad else ArcadeArt.FOREGROUND
			var digit_scale := 1.0
			if index == _digit_change_index and _digit_motion < 1.0:
				digit_scale = 0.72 + 0.28 * _back_out(_digit_motion)
			_text(str(digit), rect.get_center(), cell * 0.54 * digit_scale, tint, given)
			if digit == same_digit and index != selected_index:
				draw_arc(rect.get_center(), cell * (0.35 + pulse * 0.018), 0, TAU, 28, Color(1.0, 0.80, 0.28, 0.62 + pulse * 0.28), 2.0, true)
		else:
			var notes: Array = rules.notes_for(index)
			if not notes.is_empty():
				var note_columns := rules.box_cols() if dimension >= 9 else 2
				var note_rows := ceili(float(dimension) / float(note_columns))
				var note_size := maxf(9.0, cell * 0.20)
				if _notes_motion < 1.0:
					note_size *= 0.72 + 0.28 * _back_out(_notes_motion)
				for note_index in notes.size():
					var note_digit := int(notes[note_index])
					var note_col := (note_digit - 1) % note_columns
					var note_row := int((note_digit - 1) / note_columns)
					if note_row >= note_rows:
						continue
					var note_center := rect.position + Vector2(
						cell * (float(note_col) + 0.5) / float(note_columns),
						cell * (float(note_row) + 0.5) / float(note_rows)
					)
					_text(str(note_digit), note_center, note_size, PlaygroundUI.mix(accent, ArcadeArt.FOREGROUND, 0.55))
		if index in conflict_cells and int(str(rules.state.get("values", ""))[index]) == same_digit:
			draw_rect(rect.grow(-2.0), Color(0.84, 0.25, 0.18, 0.58 + pulse * 0.38), false, maxf(2.0, cell * 0.045), true)
	var box_rows := rules.box_rows()
	var box_cols := rules.box_cols()
	for row in dimension + 1:
		var weight := 4.0 if row % box_rows == 0 else 1.4
		draw_line(origin + Vector2(0, cell * float(row)), origin + Vector2(extent, cell * float(row)), accent, weight, true)
	for col in dimension + 1:
		var weight := 4.0 if col % box_cols == 0 else 1.4
		draw_line(origin + Vector2(cell * float(col), 0), origin + Vector2(cell * float(col), extent), accent, weight, true)
	if str(rules.state.get("phase", "")) == "finished":
		var banner := Rect2(size.x * 0.18, size.y * 0.44, size.x * 0.64, size.y * 0.12)
		var reveal := _ease_out(_completion_motion)
		banner = banner.grow(-banner.size.x * 0.06 * (1.0 - reveal))
		draw_style_box(PlaygroundUI.style(Color(1.0, 0.98, 0.91, reveal), 22, Color(accent.r, accent.g, accent.b, reveal), 3, 8, Color(0, 0, 0, 0.16 * reveal)), banner)
		_text("完成啦！", banner.get_center(), maxf(22.0, cell * 0.48 * (0.78 + reveal * 0.22)), Color(accent.r, accent.g, accent.b, reveal))
	if _invalid_index >= 0:
		var invalid_progress := clampf(_invalid_elapsed / INVALID_ANIMATION_TIME, 0.0, 1.0)
		var invalid_center := position_for(_invalid_index)
		var alpha := 1.0 - invalid_progress
		var arm := cell * 0.18
		draw_line(invalid_center - Vector2(arm, arm), invalid_center + Vector2(arm, arm), Color(0.88, 0.25, 0.18, alpha), maxf(2.0, cell * 0.035), true)
		draw_line(invalid_center - Vector2(arm, -arm), invalid_center + Vector2(arm, -arm), Color(0.88, 0.25, 0.18, alpha), maxf(2.0, cell * 0.035), true)


func _changed_index(before: String, after: String) -> int:
	var limit := mini(before.length(), after.length())
	for index in limit:
		if before[index] != after[index]:
			return index
	return -1


func _pulse() -> float:
	return 0.5 + 0.5 * sin(_clock * 3.2)


func _back_out(value: float) -> float:
	var u := clampf(value, 0.0, 1.0) - 1.0
	return 1.0 + 2.70158 * u * u * u + 1.70158 * u * u


func _ease_out(value: float) -> float:
	var t := clampf(value, 0.0, 1.0)
	return 1.0 - pow(1.0 - t, 3.0)


func shake(index: int) -> void:
	if rules == null or index < 0 or index >= rules.size() * rules.size():
		return
	_invalid_index = index
	_invalid_elapsed = 0.0
	set_process(true)
	queue_redraw()


func _text(value: String, center: Vector2, font_size: float, tint: Color, bold: bool = false) -> void:
	var pixels := maxi(14, int(font_size))
	var font := PlaygroundUI.font()
	var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	draw_string(font, center + Vector2(-width * 0.5, pixels * 0.35), value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, tint)
	if bold:
		draw_string(font, center + Vector2(-width * 0.5 + 1.0, pixels * 0.35), value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, Color(tint.r, tint.g, tint.b, 0.25))


func _gui_input(event: InputEvent) -> void:
	if not interactive or TabletopLayout.input_blocked(self):
		_pressing = false
		return
	if event is InputEventScreenTouch:
		_touch_guard_msec = Time.get_ticks_msec()
		if event.index != _touch_index and not event.pressed:
			return
		if event.pressed:
			_touch_index = event.index
			_pressing = true
			_press_point = event.position
		else:
			_touch_index = -1
			_finish_press(event.position, event.canceled)
	elif event is InputEventScreenDrag:
		_touch_guard_msec = Time.get_ticks_msec()
		if event.index == _touch_index and _press_point.distance_to(event.position) > 16.0:
			_pressing = false
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _touch_guard_msec < 500:
			return
		if event.pressed:
			_pressing = true
			_press_point = event.position
		else:
			_finish_press(event.position, false)
	elif event is InputEventMouseMotion and _pressing:
		if _press_point.distance_to(event.position) > 16.0:
			_pressing = false
	else:
		return
	accept_event()


func _finish_press(point: Vector2, cancelled: bool) -> void:
	if not _pressing:
		return
	_pressing = false
	if cancelled or _press_point.distance_to(point) > 16.0:
		return
	var index := cell_at(point)
	if index >= 0:
		cell_pressed.emit(index)
