class_name ChessBoard
extends Control

signal cell_pressed(position: int)

var rules: ChessRules
var current_side := 0
var selected := -1
var targets: Array = []
var interactive := true
var accent := Color("#167d74")
var face_to_face := false
var _touch_index := -1
var _touch_guard_msec := -1000
var _clock := 0.0
var _pressed_cell := -1
var _preview_cell := -1
var _press_seat := 0
var notice: Dictionary = {}
var _style_cache: Dictionary = {}
var _style_accent := Color(-1, -1, -1, -1)
var _metrics_cache: Dictionary = {}
var _metrics_size := Vector2(-1.0, -1.0)
var _metrics_face := false
var _pulse_redraw_elapsed := 0.0
var _preview_message := ""
var _preview_selected := -2
var _preview_cell_cached := -2
var _preview_rules_id := 0
var _motion := 1.0
var _move_from := -1
var _move_to := -1
var _capture_ghost := ""
var _last_animation_key := ""
var _invalid_cell := -1
var _invalid_elapsed := 0.0

const PULSE_INTERVAL := 1.0 / 30.0
const MOVE_ANIMATION_TIME := 0.24
const INVALID_ANIMATION_TIME := 0.25

# 交互依据：reference-matrix.chess / lila (AGPL, behavior only)
# 与 chessground (GPL, behavior only)。本文件只实现选中、合法点、
# 拖动预览、错招和将军反馈，独立绘制，不复制上游代码或素材。


func _ready() -> void:
	custom_minimum_size = Vector2(520, 420)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	set_process(false)
	resized.connect(queue_redraw)


func update_board(value: ChessRules, side: int, selected_position: int, legal: Array, animate: bool = false) -> void:
	rules = value
	face_to_face = TabletopLayout.enabled("chess", value.state.get("players", []), str(value.state.get("modeId", "classic")))
	current_side = side
	selected = selected_position
	targets = legal.duplicate()
	if not interactive:
		_cancel_press()
	notice = value.state.get("interactionNote", {}).duplicate(true) if value.state.get("interactionNote", {}) is Dictionary else {}
	_preview_message = ""
	_preview_selected = -2
	_preview_cell_cached = -2
	var last: Dictionary = value.state.get("lastMove", {})
	var animation_key := "%s:%s:%s:%s" % [
		int(value.state.get("moveCount", 0)),
		int(last.get("from", -1)),
		int(last.get("to", -1)),
		str(last.get("captured", "")),
	]
	if animate and last.has("from") and last.has("to") and animation_key != _last_animation_key:
		_last_animation_key = animation_key
		_move_from = int(last.get("from", -1))
		_move_to = int(last.get("to", -1))
		_capture_ghost = str(last.get("captured", ""))
		_motion = 0.0
	elif last.is_empty():
		_motion = 1.0
		_move_from = -1
		_move_to = -1
		_capture_ghost = ""
	set_process(_needs_frames())
	queue_redraw()


func _process(delta: float) -> void:
	if not interactive:
		_cancel_press()
		if _motion >= 1.0 and _invalid_cell < 0:
			set_process(false)
			return
	if TabletopLayout.input_blocked(self):
		_cancel_press()
		return
	_clock += delta
	if _motion < 1.0:
		_motion = minf(1.0, _motion + delta / MOVE_ANIMATION_TIME)
		queue_redraw()
	if _invalid_cell >= 0:
		_invalid_elapsed += delta
		if _invalid_elapsed >= INVALID_ANIMATION_TIME:
			_invalid_cell = -1
			_invalid_elapsed = 0.0
		queue_redraw()
	_pulse_redraw_elapsed += delta
	if interactive and selected >= 0 and _pulse_redraw_elapsed >= PULSE_INTERVAL:
		_pulse_redraw_elapsed -= PULSE_INTERVAL
		queue_redraw()
	set_process(_needs_frames())


func _needs_frames() -> bool:
	return _motion < 1.0 or _invalid_cell >= 0 or (interactive and (selected >= 0 or _pressed_cell >= 0))


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		_cancel_press()


func _pulse() -> float:
	return 0.5 + 0.5 * sin(_clock * 3.4)


func metrics() -> Dictionary:
	if _metrics_size == size and _metrics_face == face_to_face:
		return _metrics_cache
	var steps := Vector2(9, 8) if face_to_face else Vector2(8, 9)
	var gap_x := maxf(1.0, (size.x - 84.0) / (steps.x + 1.24))
	var gap_y := maxf(1.0, (size.y - 76.0) / (steps.y + 1.24))
	var extent := Vector2(steps.x * gap_x, steps.y * gap_y)
	var origin := (size - extent) * 0.5
	_metrics_cache = {"gap": minf(gap_x, gap_y), "gap_x": gap_x, "gap_y": gap_y, "origin": origin}
	_metrics_size = size
	_metrics_face = face_to_face
	return _metrics_cache


func position_for(index: int) -> Vector2:
	var layout := metrics()
	var row := int(index / ChessRules.COLS)
	var col := index % ChessRules.COLS
	var gap_x := float(layout.gap_x)
	var gap_y := float(layout.gap_y)
	var x := (9.0 - float(row)) * gap_x if face_to_face else float(col) * gap_x
	var y := float(col) * gap_y if face_to_face else float(row) * gap_y
	return Vector2(layout.origin) + Vector2(x, y)


func cell_at(point: Vector2) -> int:
	var layout := metrics()
	var gap := float(layout.gap)
	if gap <= 0:
		return -1
	var local: Vector2 = point - layout.origin
	var gap_x := float(layout.gap_x)
	var gap_y := float(layout.gap_y)
	var screen_x := roundi(local.x / gap_x)
	var screen_y := roundi(local.y / gap_y)
	var row := 9 - screen_x if face_to_face else screen_y
	var col := screen_y if face_to_face else screen_x
	if row < 0 or row >= ChessRules.ROWS or col < 0 or col >= ChessRules.COLS:
		return -1
	if absf(local.x - float(screen_x) * gap_x) > gap_x * 0.48 or absf(local.y - float(screen_y) * gap_y) > gap_y * 0.48:
		return -1
	if point.distance_to(position_for(row * ChessRules.COLS + col)) > gap * 0.58:
		return -1
	return row * ChessRules.COLS + col


func audit_bounds() -> Rect2:
	var layout := metrics()
	var steps := Vector2(9, 8) if face_to_face else Vector2(8, 9)
	var gap := Vector2(float(layout.gap_x), float(layout.gap_y))
	return Rect2(Vector2(layout.origin) - gap * 0.62, steps * gap + gap * 1.24)


func is_blank_at(point: Vector2) -> bool:
	return cell_at(point) < 0


func _draw() -> void:
	var layout := metrics()
	var gap := float(layout.gap)
	var origin: Vector2 = layout.origin
	if gap <= 0:
		return
	_ensure_style_accent()
	ArcadeArt.draw_backdrop(self, "chess", Rect2(Vector2.ZERO, size), 0.12, Vector2(0.50, 0.50))
	draw_style_box(_cached_style("board_outer", Color(0.025, 0.04, 0.035, 0.18), 14, Color(accent, 0.62), 2), Rect2(Vector2.ZERO, size))
	var board_rect := audit_bounds()
	draw_style_box(_cached_style("board_paper", Color(0.14, 0.09, 0.055, 0.90), 15, Color("#d7b17b"), 3, 8, Color(0, 0, 0, 0.28)), board_rect)
	_draw_grid(origin, gap)
	_draw_palaces(origin, gap)
	_draw_river(origin, float(layout.gap_x), gap)
	if rules != null and not rules.state.get("lastMove", {}).is_empty():
		var last: Dictionary = rules.state.lastMove
		if last.has("from") and last.has("to"):
			var from := position_for(int(last.from))
			var to := position_for(int(last.to))
			draw_line(from, to, Color(0.95, 0.66, 0.18, 0.28), maxf(3.0, gap * 0.045), true)
			if _motion < 1.0:
				var head := from.lerp(to, _ease_out(_motion))
				draw_line(from, head, Color(0.95, 0.66, 0.18, 0.72), maxf(2.0, gap * 0.055), true)
				draw_circle(head, maxf(3.0, gap * 0.075), Color(1.0, 0.88, 0.40, 0.75))
	var pieces: Array = rules.state.get("pieces", []) if rules != null else []
	for piece in pieces:
		if piece is Dictionary and int(piece.get("position", -1)) >= 0:
			_draw_piece(piece, gap)
	if _motion < 1.0 and not _capture_ghost.is_empty() and _move_to >= 0:
		var capture_center := position_for(_move_to)
		var fade := 1.0 - _ease_out(_motion)
		draw_arc(capture_center, gap * (0.38 + 0.28 * _motion), 0, TAU, 42, Color(0.90, 0.30, 0.22, fade * 0.65), maxf(2.0, gap * 0.045), true)
		_text(_piece_kind_name(_capture_ghost), capture_center + Vector2(0, -gap * 0.16 * _motion), maxf(18.0, gap * 0.42), Color(0.72, 0.29, 0.22, fade))
	_draw_move_hints(gap)
	_draw_board_feedback(gap)
	if rules != null:
		TabletopLayout.draw_turn_marks(self, rules.state.get("players", []), current_side, face_to_face, [Color("#b23b32"), Color("#29313a")], str(rules.state.get("phase", "")) == "finished")
	if rules != null and rules.state.get("phase", "") == "finished":
		var panel := Rect2(size.x * 0.20, size.y * 0.44, size.x * 0.60, size.y * 0.12)
		draw_style_box(_cached_style("finished_panel", Color("#fff9e9"), 24, accent, 3, 8, Color(0, 0, 0, 0.18)), panel)
		_text(str(rules.state.get("reason", "本局结束")), panel.get_center(), maxf(20.0, gap * 0.33), accent)


func _draw_grid(_origin: Vector2, gap: float) -> void:
	var line_color := Color("#d0a979")
	var width := maxf(1.5, gap * 0.022)
	for row in ChessRules.ROWS:
		draw_line(position_for(row * ChessRules.COLS), position_for(row * ChessRules.COLS + 8), line_color, width, true)
	for col in ChessRules.COLS:
		if col == 0 or col == ChessRules.COLS - 1:
			draw_line(position_for(col), position_for(81 + col), line_color, width, true)
		else:
			draw_line(position_for(col), position_for(36 + col), line_color, width, true)
			draw_line(position_for(45 + col), position_for(81 + col), line_color, width, true)


func _draw_palaces(_origin: Vector2, gap: float) -> void:
	var line_color := Color("#d0a979")
	var width := maxf(1.5, gap * 0.022)
	for row in [0, 7]:
		draw_line(position_for(int(row) * 9 + 3), position_for((int(row) + 2) * 9 + 5), line_color, width, true)
		draw_line(position_for(int(row) * 9 + 5), position_for((int(row) + 2) * 9 + 3), line_color, width, true)


func _draw_river(origin: Vector2, gap_x: float, gap: float) -> void:
	var center := (position_for(4 * ChessRules.COLS + 4) + position_for(5 * ChessRules.COLS + 4)) * 0.5
	if face_to_face:
		for side in 2:
			var label_center := center + Vector2(0, gap * (-2.15 if side == 0 else 2.15))
			draw_set_transform(label_center, TabletopLayout.facing_angle(side), Vector2.ONE)
			_text("楚 河" if side == 0 else "汉 界", Vector2.ZERO, gap * 0.26, Color("#9a5b3b"))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		center = (position_for(4 * ChessRules.COLS + 4) + position_for(5 * ChessRules.COLS + 4)) * 0.5
		_text("楚 河", center + Vector2(-gap_x * 2.0, 0), gap * 0.28, Color("#9a5b3b"))
		_text("汉 界", center + Vector2(gap_x * 2.0, 0), gap * 0.28, Color("#9a5b3b"))


func _draw_piece(piece: Dictionary, gap: float) -> void:
	var center := _piece_center(piece, gap)
	var side := int(piece.get("side", 0))
	var tint := Color("#b23b32") if side == 0 else Color("#29313a")
	var radius := gap * 0.44
	var text_angle := TabletopLayout.facing_angle(side, face_to_face)
	var is_general_in_check := str(piece.kind) == "general" and rules.in_check(side) and str(rules.state.get("phase", "")) == "playing"
	if str(piece.kind) == "general" and rules.in_check(side) and str(rules.state.get("phase", "")) == "playing":
		var warning := _pulse()
		draw_circle(center, radius * (1.18 + warning * 0.09), Color(0.88, 0.22, 0.18, 0.12 + warning * 0.06))
		draw_arc(center, radius * (1.18 + warning * 0.09), 0.0, TAU, 44, Color("#c83c32"), 4.0, true)
	if int(piece.position) == selected:
		var pulse := _pulse()
		draw_circle(center + Vector2(0, gap * 0.06), radius * 1.12, Color(0, 0, 0, 0.10))
		draw_circle(center, radius * (1.15 + pulse * 0.08), Color(0.95, 0.74, 0.25, 0.20 + pulse * 0.10))
		draw_arc(center, radius * (1.14 + pulse * 0.05), 0, TAU, 40, Color("#e4ac28"), maxf(3.0, gap * 0.04), true)
	draw_circle(center + Vector2(0, gap * 0.045), radius, Color(0, 0, 0, 0.16))
	draw_circle(center, radius, Color("#fffaf0"))
	draw_arc(center, radius, 0, TAU, 48, tint, maxf(2.5, gap * 0.035), true)
	draw_arc(center, radius * 0.86, 0, TAU, 48, tint, maxf(1.0, gap * 0.012), true)
	draw_set_transform(center, text_angle, Vector2.ONE)
	_text(engine_name(piece), Vector2.ZERO, maxf(18.0, gap * 0.48), tint)
	if is_general_in_check:
		_text("将军", Vector2(0.0, -radius * 1.42), maxf(14.0, gap * 0.19), Color("#b23b32"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _piece_center(piece: Dictionary, gap: float) -> Vector2:
	var position := int(piece.get("position", -1))
	var center := position_for(position)
	if position == _move_to and _motion < 1.0 and _move_from >= 0:
		center = position_for(_move_from).lerp(center, _ease_out(_motion))
	if position == selected:
		center.y -= gap * (0.035 + 0.018 * _pulse())
	if _invalid_cell >= 0 and position == _invalid_cell:
		var progress := clampf(_invalid_elapsed / INVALID_ANIMATION_TIME, 0.0, 1.0)
		center.x += sin(progress * TAU * 3.2) * gap * 0.12 * (1.0 - progress)
	return center


func _draw_board_feedback(gap: float) -> void:
	if rules == null:
		return
	for value in notice.get("cells", []):
		var index := int(value)
		if index >= 0 and index < ChessRules.CELLS:
			draw_arc(position_for(index), gap * 0.52, 0, TAU, 40, Color("#c67c20"), 3.0, true)
	var last: Dictionary = rules.state.get("lastMove", {})
	if last.has("to"):
		var last_center := position_for(int(last.to))
		var pulse := _pulse()
		draw_circle(last_center, gap * (0.32 + pulse * 0.025), Color(0.95, 0.71, 0.24, 0.08 + pulse * 0.05))
		draw_arc(last_center, gap * (0.29 + pulse * 0.02), 0, TAU, 32, Color("#d5a02e"), 3.0, true)
	if _invalid_cell >= 0:
		var progress := clampf(_invalid_elapsed / INVALID_ANIMATION_TIME, 0.0, 1.0)
		var center := position_for(_invalid_cell)
		var alpha := 1.0 - progress
		var arm := gap * 0.18
		draw_line(center - Vector2(arm, arm), center + Vector2(arm, arm), Color(0.88, 0.26, 0.20, alpha), maxf(2.0, gap * 0.04), true)
		draw_line(center - Vector2(arm, -arm), center + Vector2(arm, -arm), Color(0.88, 0.26, 0.20, alpha), maxf(2.0, gap * 0.04), true)
	if _preview_cell >= 0:
		var center := position_for(_preview_cell)
		draw_arc(center, gap * 0.57, 0, TAU, 40, accent, 4.0, true)
		var piece := rules.piece_at(_preview_cell)
		var message := rules.piece_hint(piece) if not piece.is_empty() and int(piece.side) == current_side else _cached_preview_message()
		TabletopLayout.draw_note(self, center, message, TabletopLayout.facing_angle(_press_seat, face_to_face), accent)
	elif not str(notice.get("message", "")).is_empty():
		var cells: Array = notice.get("cells", [])
		var anchor := position_for(int(cells[0])) if not cells.is_empty() and int(cells[0]) in range(ChessRules.CELLS) else size * 0.5
		TabletopLayout.draw_note(self, anchor, str(notice.message), TabletopLayout.facing_angle(int(notice.get("side", current_side)), face_to_face), accent)


func _cached_preview_message() -> String:
	var rules_id := rules.get_instance_id() if rules != null else 0
	if _preview_cell_cached == _preview_cell and _preview_selected == selected and _preview_rules_id == rules_id:
		return _preview_message
	_preview_cell_cached = _preview_cell
	_preview_selected = selected
	_preview_rules_id = rules_id
	_preview_message = str(rules.explain_move(selected, _preview_cell).message) if rules != null else ""
	return _preview_message


func engine_name(piece: Dictionary) -> String:
	if rules == null:
		return ""
	return rules.piece_name(piece)


func _draw_move_hints(gap: float) -> void:
	if rules == null or selected < 0 or targets.is_empty():
		return
	var piece := rules.piece_at(selected)
	if piece.is_empty():
		return
	var start := position_for(selected)
	var kind := str(piece.get("kind", ""))
	var route_color := accent
	route_color.a = 0.30
	var pulse := _pulse()
	draw_arc(start, gap * (0.53 + 0.03 * pulse), 0, TAU, 44, Color("#e4ac28"), 4.0, true)
	for value in targets:
		var target := int(value)
		var finish := position_for(target)
		match kind:
			"horse":
				_draw_horse_route(start, finish, gap, route_color)
			"elephant":
				_draw_elephant_route(start, finish, gap, route_color)
			"chariot", "cannon":
				draw_line(start, finish, route_color, maxf(2.0, gap * 0.045), true)
			"advisor", "general":
				draw_line(start, finish, route_color, maxf(2.0, gap * 0.05), true)
			"soldier":
				_draw_arrow(start, finish, route_color, maxf(2.5, gap * 0.055), gap * 0.13)
			_:
				draw_line(start, finish, route_color, maxf(2.0, gap * 0.045), true)
		_draw_target_marker(finish, not rules.piece_at(target).is_empty(), gap, pulse)


func _draw_horse_route(start: Vector2, finish: Vector2, gap: float, tint: Color) -> void:
	var rect := Rect2(Vector2(minf(start.x, finish.x), minf(start.y, finish.y)), (finish - start).abs())
	var strong := Color(tint.r, tint.g, tint.b, minf(1.0, tint.a + 0.34))
	draw_rect(rect, strong, false, maxf(2.5, gap * 0.042))
	var middle := rect.get_center()
	if absf(finish.x - start.x) >= absf(finish.y - start.y):
		draw_line(Vector2(middle.x, rect.position.y), Vector2(middle.x, rect.end.y), strong, maxf(2.2, gap * 0.036), true)
	else:
		draw_line(Vector2(rect.position.x, middle.y), Vector2(rect.end.x, middle.y), strong, maxf(2.2, gap * 0.036), true)
	var glyph := Color(tint.r, tint.g, tint.b, 0.92)
	_text("日", middle, gap * 0.36, glyph)


func _draw_elephant_route(start: Vector2, finish: Vector2, gap: float, tint: Color) -> void:
	var rect := Rect2(Vector2(minf(start.x, finish.x), minf(start.y, finish.y)), (finish - start).abs())
	var strong := Color(tint.r, tint.g, tint.b, minf(1.0, tint.a + 0.34))
	draw_rect(rect, strong, false, maxf(2.5, gap * 0.042))
	var middle := rect.get_center()
	draw_line(Vector2(middle.x, rect.position.y), Vector2(middle.x, rect.end.y), strong, maxf(2.2, gap * 0.034), true)
	draw_line(Vector2(rect.position.x, middle.y), Vector2(rect.end.x, middle.y), strong, maxf(2.2, gap * 0.034), true)
	_text("田", middle, gap * 0.36, Color(tint.r, tint.g, tint.b, 0.92))


func _draw_arrow(start: Vector2, finish: Vector2, tint: Color, width: float, head: float) -> void:
	draw_line(start, finish, tint, width, true)
	var direction := (finish - start).normalized()
	if direction.is_zero_approx():
		return
	var side := Vector2(-direction.y, direction.x)
	draw_colored_polygon(PackedVector2Array([
		finish,
		finish - direction * head + side * head * 0.55,
		finish - direction * head - side * head * 0.55,
	]), tint)


func _draw_target_marker(center: Vector2, captured: bool, gap: float, pulse: float) -> void:
	var red := Color("#e04b3f")
	if captured:
		draw_circle(center, gap * (0.55 + 0.025 * pulse), Color(red, 0.10))
		draw_arc(center, gap * (0.53 + 0.025 * pulse), 0, TAU, 40, red, maxf(3.0, gap * 0.05), true)
		draw_circle(center + Vector2(0, -gap * 0.52), gap * 0.075, red)
	else:
		draw_circle(center, gap * (0.25 + 0.025 * pulse), Color(red, 0.16))
		draw_circle(center, gap * (0.13 + 0.012 * pulse), red)
		draw_circle(center, gap * 0.045, Color("#fff7df"))


func _text(value: String, center: Vector2, font_size: float, tint: Color) -> void:
	var pixels := maxi(12, int(font_size))
	var font := PlaygroundUI.font()
	var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	draw_string(font, center + Vector2(-width * 0.5, pixels * 0.35), value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, tint)


func _piece_kind_name(kind: String) -> String:
	return str(ChessRules.NAMES.get(kind, "棋子"))


func _ease_out(value: float) -> float:
	var t := clampf(value, 0.0, 1.0)
	return 1.0 - pow(1.0 - t, 3.0)


func shake(index: int) -> void:
	if index < 0 or index >= ChessRules.CELLS:
		return
	_invalid_cell = index
	_invalid_elapsed = 0.0
	set_process(true)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not interactive or TabletopLayout.input_blocked(self):
		_cancel_press()
		return
	if _motion < 1.0:
		accept_event()
		return
	if event is InputEventScreenTouch:
		_touch_guard_msec = Time.get_ticks_msec()
		if event.pressed and _touch_index >= 0 and event.index != _touch_index:
			return
		if not event.pressed and event.index != _touch_index:
			return
		if event.pressed:
			_touch_index = event.index
			_begin_press(event.position)
		else:
			_touch_index = -1
			if event.canceled:
				_cancel_press()
			else:
				_finish_press(event.position)
	elif event is InputEventScreenDrag:
		_touch_guard_msec = Time.get_ticks_msec()
		if event.index == _touch_index:
			_move_press(event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _touch_guard_msec < 500:
			return
		if event.pressed:
			_begin_press(event.position)
		else:
			_finish_press(event.position)
	elif event is InputEventMouseMotion and _pressed_cell >= 0:
		_move_press(event.position)
	else:
		return
	accept_event()


func _begin_press(point: Vector2) -> void:
	_pressed_cell = cell_at(point)
	_preview_cell = _pressed_cell
	_press_seat = current_side
	TabletopLayout.remember_seat(self, _press_seat)
	queue_redraw()


func _move_press(point: Vector2) -> void:
	_preview_cell = cell_at(point)
	if _preview_cell >= 0:
		TabletopLayout.remember_seat(self, _press_seat)
	queue_redraw()


func _finish_press(point: Vector2) -> void:
	var target := cell_at(point)
	var drag_commit := (
		selected >= 0
		and _pressed_cell == selected
		and target in targets
	)
	var commit := _pressed_cell >= 0 and (target == _pressed_cell or drag_commit) and not TabletopLayout.input_blocked(self)
	_cancel_press()
	if commit:
		cell_pressed.emit(target)


func _cancel_press() -> void:
	if _touch_index < 0 and _pressed_cell < 0 and _preview_cell < 0:
		return
	_touch_index = -1
	_pressed_cell = -1
	_preview_cell = -1
	set_process(_needs_frames())
	queue_redraw()


func _ensure_style_accent() -> void:
	if _style_accent == accent:
		return
	_style_accent = accent
	_style_cache.clear()


func _cached_style(
	cache_key: String,
	background: Color,
	radius: int = 20,
	border: Color = Color.TRANSPARENT,
	border_width: int = 0,
	shadow_size: int = 0,
	shadow_color: Color = Color.TRANSPARENT
) -> StyleBoxFlat:
	if _style_cache.has(cache_key):
		return _style_cache[cache_key]
	var style := PlaygroundUI.style(background, radius, border, border_width, shadow_size, shadow_color)
	_style_cache[cache_key] = style
	return style
