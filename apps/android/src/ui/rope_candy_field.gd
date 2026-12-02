class_name RopeCandyField
extends Control

signal rope_pressed(index: int)
signal start_pressed

var engine: RopeCandyRules
var accent := Color("#9b5a7e")
var soft := Color("#f4e2ec")
var interactive := true
var _last_touch_msec := -1000
var _pointer_active := false
var _pointer_index := -1
var _mouse_down := false
var _cut_this_gesture: Dictionary = {}


func _ready() -> void:
	custom_minimum_size = Vector2(760, 520)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	resized.connect(queue_redraw)


func bind(value: RopeCandyRules) -> void:
	engine = value
	queue_redraw()


func set_interaction_enabled(value: bool) -> void:
	interactive = value
	if not value:
		cancel_gesture()


func cancel_gesture() -> void:
	_pointer_active = false
	_pointer_index = -1
	_mouse_down = false
	_cut_this_gesture.clear()


func _notification(what: int) -> void:
	if what in [
		NOTIFICATION_APPLICATION_FOCUS_OUT,
		NOTIFICATION_APPLICATION_PAUSED,
		NOTIFICATION_WM_CLOSE_REQUEST,
	]:
		cancel_gesture()


func _draw() -> void:
	if engine == null or engine.state.is_empty():
		return
	draw_style_box(PlaygroundUI.style(PlaygroundUI.mix(soft, Color.WHITE, 0.25), 28, PlaygroundUI.mix(accent, Color.WHITE, 0.42), 2, 9, Color(0.08, 0.04, 0.07, 0.12)), Rect2(Vector2.ZERO, size))
	var sky := Rect2(18, 18, size.x - 36, size.y - 36)
	draw_style_box(PlaygroundUI.style(Color("#fffaf4"), 22, Color(accent, 0.14), 1), sky)
	var candy: Dictionary = engine.state.get("candy", {})
	var goal: Dictionary = engine.state.get("goal", {})
	var ropes: Array = engine.state.get("ropes", [])
	for index in ropes.size():
		if not ropes[index] is Dictionary:
			continue
		var rope: Dictionary = ropes[index]
		var anchor := _to_screen(Vector2(float(rope.get("ax", 0.5)), float(rope.get("ay", 0.16))), sky)
		var end := _to_screen(Vector2(float(candy.get("x", 0.5)), float(candy.get("y", 0.4))), sky)
		if bool(rope.get("cut", false)):
			draw_line(anchor, anchor + Vector2(0, 28), Color(accent.darkened(0.35), 0.25), 3.0, true)
		else:
			draw_line(anchor, end, Color("#8d6a51"), 7.0, true)
			draw_line(anchor, end, Color("#e4c79b"), 3.0, true)
			draw_circle(anchor, 10.0, Color("#9b7a5b"))
			draw_circle(anchor, 5.0, Color("#f5e7c8"))
	var goal_center := _to_screen(Vector2(float(goal.get("x", 0.5)), float(goal.get("y", 0.88))), sky)
	var goal_width := float(goal.get("width", 0.20)) * sky.size.x
	draw_style_box(PlaygroundUI.style(Color("#e8bd68"), 14, Color("#9b653d"), 3), Rect2(goal_center - Vector2(goal_width * 0.5, 15), Vector2(goal_width, 30)))
	draw_line(goal_center + Vector2(-goal_width * 0.45, -16), goal_center + Vector2(goal_width * 0.45, -16), Color("#9b653d"), 3.0, true)
	for raw in engine.state.get("stars", []):
		if not raw is Dictionary or bool(raw.get("taken", false)):
			continue
		var star: Dictionary = raw
		var center := _to_screen(Vector2(float(star.get("x", 0.5)), float(star.get("y", 0.5))), sky)
		_draw_star(center, 14.0, Color("#e7b53d"), Color("#fff1a5"))
	var candy_center := _to_screen(Vector2(float(candy.get("x", 0.5)), float(candy.get("y", 0.4))), sky)
	draw_circle(candy_center + Vector2(0, 11), 24.0, Color(0.12, 0.07, 0.10, 0.16))
	draw_circle(candy_center, 22.0, Color("#d97393"))
	draw_circle(candy_center + Vector2(-7, -7), 6.0, Color(1, 1, 1, 0.35))
	draw_arc(candy_center, 22.0, 0, TAU, 28, Color("#8f4865"), 2.0, true)
	var hearts := int(engine.state.get("hearts", 3))
	for index in 3:
		draw_circle(Vector2(sky.end.x - 34 - index * 25, sky.position.y + 24), 8.0, Color("#d65f63") if index < hearts else Color("#e6d4d8"))
	if str(engine.state.get("phase", "")) == "ready":
		_text("点击绳子剪断它，把糖果送进篮子", Vector2(sky.get_center().x, sky.position.y + 48), 22, accent)
	elif str(engine.state.get("phase", "")) == "result":
		_text("本局结束 · 得分 %s" % int(engine.state.get("score", 0)), Vector2(sky.get_center().x, sky.position.y + 48), 24, accent)


func _to_screen(value: Vector2, rect: Rect2) -> Vector2:
	return rect.position + Vector2(value.x * rect.size.x, value.y * rect.size.y)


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


func _text(value: String, center: Vector2, pixels: int, tint: Color) -> void:
	var font := PlaygroundUI.font()
	var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	draw_string(font, center - Vector2(width * 0.5, 0), value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, tint)


func _gui_input(event: InputEvent) -> void:
	if not interactive or _blocked():
		return
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		if event.pressed and not _pointer_active:
			_pointer_active = true
			_pointer_index = event.index
			_cut_this_gesture.clear()
			_emit_at(event.position)
		elif not event.pressed and event.index == _pointer_index:
			_emit_at(event.position)
			cancel_gesture()
		accept_event()
	elif event is InputEventScreenDrag and event.index == _pointer_index:
		_emit_at(event.position)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if event.pressed and not _pointer_active:
			_pointer_active = true
			_mouse_down = true
			_cut_this_gesture.clear()
			_emit_at(event.position)
		elif not event.pressed and _pointer_active:
			_emit_at(event.position)
			cancel_gesture()
		accept_event()
	elif event is InputEventMouseMotion and _pointer_active and _mouse_down:
		_emit_at(event.position)
		accept_event()


func _emit_at(point: Vector2) -> void:
	if engine == null:
		return
	if str(engine.state.get("phase", "")) == "ready":
		start_pressed.emit()
		return
	var candy: Dictionary = engine.state.get("candy", {})
	var end := Vector2(float(candy.get("x", 0.5)), float(candy.get("y", 0.4)))
	var best := -1
	var best_distance := 32.0
	var ropes: Array = engine.state.get("ropes", [])
	for index in ropes.size():
		if not ropes[index] is Dictionary or bool(ropes[index].get("cut", false)):
			continue
		var rope: Dictionary = ropes[index]
		var anchor := Vector2(float(rope.get("ax", 0.5)), float(rope.get("ay", 0.16)))
		var sky_rect := Rect2(18, 18, size.x - 36.0, size.y - 36.0)
		var start := _to_screen(anchor, sky_rect)
		var finish := _to_screen(end, sky_rect)
		var distance := _distance_to_segment(point, start, finish)
		if distance < best_distance:
			best_distance = distance
			best = index
	if best >= 0:
		if _cut_this_gesture.has(best):
			return
		_cut_this_gesture[best] = true
		rope_pressed.emit(best)


func _blocked() -> bool:
	var owner := get_parent()
	while owner != null:
		if owner is NativeGameScreen:
			return owner.is_input_blocked()
		owner = owner.get_parent()
	return false


func _distance_to_segment(point: Vector2, start: Vector2, finish: Vector2) -> float:
	var line := finish - start
	var length_squared := line.length_squared()
	if length_squared <= 0.0001:
		return point.distance_to(start)
	var t := clampf((point - start).dot(line) / length_squared, 0.0, 1.0)
	return point.distance_to(start + line * t)
