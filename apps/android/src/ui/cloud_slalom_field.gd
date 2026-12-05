class_name CloudSlalomField
extends Control

signal move_requested(x: float, y: float)

var engine: CloudSlalomRules
var accent := Color("#3e78a3")
var soft := Color("#dff0fa")
var interactive := true
var fx: ArcadeFxLayer
var _clock := 0.0
var _last_touch_msec := -1000
var _pointer_id := -1
var _mouse_down := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	custom_minimum_size = Vector2(880, 520)
	clip_contents = true
	fx = ArcadeFxLayer.new()
	fx.set_palette(accent, soft)
	add_child(fx)
	resized.connect(queue_redraw)


func bind(value: CloudSlalomRules) -> void:
	engine = value
	cancel_inputs()
	queue_redraw()


func set_interaction_enabled(value: bool) -> void:
	interactive = value
	if not value:
		cancel_inputs()


func cancel_inputs() -> void:
	_pointer_id = -1
	_mouse_down = false


func suspend_effects() -> void:
	cancel_inputs()
	if is_instance_valid(fx):
		fx.suspend_effects()


func _parent_paused() -> bool:
	var node := get_parent()
	while node != null:
		if node is NativeGameScreen:
			return node.paused
		node = node.get_parent()
	return false


func _process(delta: float) -> void:
	if _parent_paused():
		return
	var frame := clampf(delta, 0.0, 0.1)
	_clock += frame
	if is_instance_valid(fx):
		fx.tick(frame)
	queue_redraw()


func _notification(what: int) -> void:
	if what in [
		NOTIFICATION_APPLICATION_FOCUS_OUT,
		NOTIFICATION_APPLICATION_PAUSED,
		NOTIFICATION_WM_CLOSE_REQUEST,
	]:
		cancel_inputs()


func _gui_input(event: InputEvent) -> void:
	if not interactive or _blocked():
		cancel_inputs()
		return
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		if event.pressed and _pointer_id < 0:
			_pointer_id = event.index
			_emit_move(event.position)
		elif event.index == _pointer_id:
			cancel_inputs()
		accept_event()
	elif event is InputEventScreenDrag and event.index == _pointer_id:
		_last_touch_msec = Time.get_ticks_msec()
		_emit_move(event.position)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		_mouse_down = event.pressed
		if event.pressed:
			_emit_move(event.position)
		accept_event()
	elif event is InputEventMouseMotion and _mouse_down:
		if Time.get_ticks_msec() - _last_touch_msec >= 500:
			_emit_move(event.position)
		accept_event()


func _emit_move(point: Vector2) -> void:
	var play_rect := _play_rect()
	var normalized := Vector2(
		clampf((point.x - play_rect.position.x) / maxf(1.0, play_rect.size.x), 0.08, 0.92),
		clampf((point.y - play_rect.position.y) / maxf(1.0, play_rect.size.y), 0.22, 0.88)
	)
	move_requested.emit(normalized.x, normalized.y)


func consume_events(events: Array) -> void:
	if not is_instance_valid(fx):
		return
	for raw in events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		var point := _world_to_pixel(Vector2(float(event.get("x", 0.5)), float(event.get("y", 0.5))))
		match str(event.get("type", "")):
			"gate":
				fx.emit_burst(point, Color("#ffe27e"), 10, {"speed": 56.0, "life": 0.42, "size": 3.0, "kind": "star"})
				fx.popup("+20", point + Vector2(0, -22), Color("#c38c17"), 18, 0.56)
			"hurt":
				fx.emit_burst(point, Color("#d86b6b"), 14, {"speed": 68.0, "life": 0.44, "size": 3.4})
				fx.ring(point, Color("#e88378"), 34.0, 0.35, 3.0)
				fx.shake(3.4, 0.18)
			"shield":
				fx.emit_burst(point, Color("#9de8ee"), 12, {"speed": 54.0, "life": 0.40, "size": 3.0, "kind": "bubble"})
				fx.ring(point, Color("#c8fbff"), 34.0, 0.36, 3.0)
			"stage_clear":
				fx.emit_confetti(point, Color("#ffe17e"), 24)
			"finish":
				fx.emit_confetti(point, accent, 30)


func _draw() -> void:
	if engine == null or engine.state.is_empty():
		return
	var frame := Rect2(Vector2.ZERO, size)
	ArcadeArt.draw_backdrop(self, "cloud_slalom", frame, 0.06, Vector2(0.50, 0.44))
	draw_style_box(PlaygroundUI.style(Color(0.02, 0.05, 0.08, 0.12), 14, Color(accent, 0.48), 2), frame)
	var sky := _play_rect()
	draw_rect(sky, Color(0.02, 0.06, 0.10, 0.10))
	_draw_cloud_decor(sky)
	_draw_obstacles(sky)
	_draw_plane(sky)
	_draw_progress(sky)


func _play_rect() -> Rect2:
	return Rect2(22, 22, maxf(1.0, size.x - 44), maxf(1.0, size.y - 44))


func _world_to_pixel(point: Vector2) -> Vector2:
	var rect := _play_rect()
	return rect.position + Vector2(point.x * rect.size.x, point.y * rect.size.y)


func _draw_cloud_decor(rect: Rect2) -> void:
	for index in 10:
		var x := rect.position.x + fmod(float(index) * 157.0 + _clock * (5.0 + index), maxf(1.0, rect.size.x))
		var y := rect.position.y + 36.0 + fmod(float(index) * 71.0, rect.size.y * 0.74)
		draw_circle(Vector2(x, y), 22.0 + index % 4 * 5.0, Color(1, 1, 1, 0.12))
		draw_circle(Vector2(x + 24, y + 4), 15.0, Color(1, 1, 1, 0.10))


func _draw_obstacles(rect: Rect2) -> void:
	for raw in engine.state.get("obstacles", []):
		if not raw is Dictionary:
			continue
		var obstacle: Dictionary = raw
		var y := rect.position.y + float(obstacle.get("y", 0.0)) * rect.size.y
		var gap := rect.position.x + float(obstacle.get("gap", 0.5)) * rect.size.x
		var gap_width := float(obstacle.get("gapWidth", 0.28)) * rect.size.x
		var kind := str(obstacle.get("kind", "gate"))
		if kind == "storm":
			var storm := Rect2(gap - gap_width * 0.5, y - 30, gap_width, 60)
			var charged := float(obstacle.get("age", 0.0)) >= float(obstacle.get("warning", 0.85))
			draw_style_box(PlaygroundUI.style(Color("#485d85", 0.88), 16, Color("#ffe48a") if charged else Color("#d2e6f1"), 3), storm)
			draw_circle(Vector2(gap, y - 10), 12.0, Color("#6c79a0"))
			if charged and not bool(obstacle.get("scored", false)):
				draw_polyline(PackedVector2Array([Vector2(gap - 5, y - 2), Vector2(gap + 5, y + 8), Vector2(gap - 3, y + 13), Vector2(gap + 5, y + 24)]), Color("#ffe58a"), 3.0, true)
			else:
				draw_string(PlaygroundUI.font(), Vector2(gap - 35, y + 6), "雷暴预警", HORIZONTAL_ALIGNMENT_CENTER, 70, 13, Color("#e6f5ff"))
			continue
		if kind in ["updraft", "turbulence"]:
			var tint := Color("#b5f4d1") if kind == "updraft" else Color("#dbc7ed")
			var width := gap_width if kind == "updraft" else rect.size.x
			var center_x := gap if kind == "updraft" else rect.get_center().x
			draw_line(Vector2(center_x - width * 0.5, y), Vector2(center_x + width * 0.5, y), tint, 4.0, true)
			for index in 5:
				var x := center_x - width * 0.4 + width * float(index) / 4.0
				draw_line(Vector2(x, y + 18), Vector2(x + sin(_clock * 3.0 + index) * 10.0, y - 18), Color(tint, 0.80), 2.0, true)
			draw_string(PlaygroundUI.font(), Vector2(center_x - 54, y - 24), "顺风气流" if kind == "updraft" else "乱流 · 稳住", HORIZONTAL_ALIGNMENT_CENTER, 108, 15, Color("#254e69"))
			continue
		var left_end := gap - gap_width * 0.5
		var right_start := gap + gap_width * 0.5
		_draw_cloud_bank(Rect2(rect.position.x - 20, y - 28, left_end - rect.position.x + 20, 56))
		_draw_cloud_bank(Rect2(right_start, y - 28, rect.end.x - right_start + 20, 56))
		if bool(obstacle.get("star", false)) and not bool(obstacle.get("scored", false)):
			var risk_offset := gap_width * 0.38 if bool(obstacle.get("risk", false)) else 0.0
			_draw_star(Vector2(gap + risk_offset, y), 12.0 + sin(_clock * 4.0) * 1.5, Color("#ffe17c"))
			if bool(obstacle.get("risk", false)):
				draw_string(PlaygroundUI.font(), Vector2(gap + risk_offset - 28, y + 31), "风险星", HORIZONTAL_ALIGNMENT_CENTER, 56, 12, Color("#805f25"))
		if not bool(obstacle.get("scored", false)):
			draw_line(Vector2(gap, y - 24), Vector2(gap, y + 24), Color(1, 1, 1, 0.24), 1.5, true)


func _draw_cloud_bank(rect: Rect2) -> void:
	if rect.size.x <= 1.0:
		return
	draw_rect(rect, Color("#f8fdff"))
	for index in maxi(1, int(rect.size.x / 36.0)):
		var x := rect.position.x + 12.0 + index * 34.0
		draw_circle(Vector2(x, rect.position.y + 9.0), 18.0, Color("#f8fdff"))
		draw_circle(Vector2(x + 10, rect.position.y + rect.size.y - 8.0), 16.0, Color("#e2f2f7"))


func _draw_plane(rect: Rect2) -> void:
	var center := _world_to_pixel(Vector2(float(engine.state.get("x", 0.5)), float(engine.state.get("y", 0.76))))
	var speed := float(engine.state.get("speed", 0.4))
	for index in 5:
		var y := center.y - 20.0 - float(index) * 11.0
		var half := 4.0 + float(index) * 2.5
		draw_line(Vector2(center.x - half, y), Vector2(center.x + half, y), Color(accent, 0.22 - float(index) * 0.03), 2.0, true)
	if ArcadeArt.draw_prop(self, "cloud_slalom", "actor", Rect2(center - Vector2(38, 38), Vector2(76, 76))):
		if float(engine.state.get("shield", 0.0)) > 0.0 or bool(engine.state.get("shieldCharge", false)):
			draw_arc(center, 34.0, 0.0, TAU, 30, Color("#e7fff2", 0.92 if bool(engine.state.get("shieldCharge", false)) else 0.78), 3.0, true)
		return
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(0, -25),
		center + Vector2(17, 10),
		center + Vector2(0, 4),
	]), Color("#f16f66"))
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(0, -25),
		center + Vector2(-17, 10),
		center + Vector2(0, 4),
	]), Color("#fff2a1"))
	draw_line(center + Vector2(0, -17), center + Vector2(0, 15), Color("#2f5873"), 3.0, true)
	draw_circle(center + Vector2(0, -9), 5.0, Color("#dff8ff"))
	draw_circle(center + Vector2(0, -9), 2.2, accent)
	if (engine.state.get("shield", 0.0) is float and float(engine.state.get("shield", 0.0)) > 0.0) or bool(engine.state.get("shieldCharge", false)):
		draw_arc(center, 28.0, 0.0, TAU, 30, Color("#e7fff2", 0.72), 2.5, true)
	draw_string(PlaygroundUI.font(), center + Vector2(-60, 29), "速度 %.1f" % (speed * 6.0), HORIZONTAL_ALIGNMENT_CENTER, 120, 13, Color("#28556d"))


func _draw_progress(rect: Rect2) -> void:
	var stage_value: Variant = engine.state.get("stages", [])
	var stages: Array = stage_value if stage_value is Array else []
	var index := clampi(int(engine.state.get("stageIndex", 0)), 0, maxi(0, stages.size() - 1))
	var stage: Dictionary = stages[index] if index < stages.size() and stages[index] is Dictionary else {}
	var bar := Rect2(rect.position.x + 18, rect.position.y + 18, minf(rect.size.x - 36, 360), 12)
	draw_style_box(PlaygroundUI.style(Color(1, 1, 1, 0.60), 6), bar)
	var ratio := clampf(float(engine.state.get("distance", 0.0)) / maxf(1.0, float(stage.get("distance", 1.0))), 0.0, 1.0)
	draw_style_box(PlaygroundUI.style(Color("#f4c94f"), 6), Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)))
	draw_string(PlaygroundUI.font(), bar.position + Vector2(0, -6), "%s · %s%%" % [str(stage.get("name", "云层")), roundi(ratio * 100.0)], HORIZONTAL_ALIGNMENT_LEFT, bar.size.x, 14, Color("#28556d"))


func _draw_star(center: Vector2, radius: float, color: Color) -> void:
	var points := PackedVector2Array()
	for index in 10:
		var angle := -PI * 0.5 + TAU * float(index) / 10.0
		var length := radius if index % 2 == 0 else radius * 0.42
		points.append(center + Vector2(cos(angle), sin(angle)) * length)
	draw_colored_polygon(points, color)


func _blocked() -> bool:
	var node := get_parent()
	while node != null:
		if node is NativeGameScreen:
			return node.is_input_blocked()
		node = node.get_parent()
	return false
