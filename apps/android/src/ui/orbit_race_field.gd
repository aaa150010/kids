class_name OrbitRaceField
extends Control

signal direction_requested(seat: int, direction: int)
signal boost_requested(seat: int)

var engine: OrbitRaceRules
var accent := Color("#6f4b98")
var soft := Color("#e9def5")
var interactive := true
var fx: ArcadeFxLayer
var _clock := 0.0
var _last_touch_msec := -1000
var _presses: Dictionary = {}
var _mouse_seat := -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	custom_minimum_size = Vector2(880, 500)
	clip_contents = true
	fx = ArcadeFxLayer.new()
	fx.set_palette(accent, soft)
	add_child(fx)
	resized.connect(queue_redraw)


func bind(value: OrbitRaceRules) -> void:
	engine = value
	cancel_inputs()
	queue_redraw()


func set_interaction_enabled(value: bool) -> void:
	interactive = value
	if not value:
		cancel_inputs()


func cancel_inputs() -> void:
	_presses.clear()
	_mouse_seat = -1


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
		if event.canceled:
			_presses.erase(event.index)
			accept_event()
			return
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		if event.pressed:
			var seat := _seat_for_position(event.position)
			_presses[event.index] = {"seat": seat, "start": event.position, "last": event.position}
		elif _presses.has(event.index):
			var press: Dictionary = _presses[event.index]
			_presses.erase(event.index)
			_finish_press(int(press.get("seat", 0)), Vector2(press.get("start", event.position)), event.position, bool(press.get("dragged", false)))
		accept_event()
	elif event is InputEventScreenDrag and _presses.has(event.index):
		_last_touch_msec = Time.get_ticks_msec()
		var press: Dictionary = _presses[event.index]
		press.last = event.position
		var start: Vector2 = press.start
		var dx: float = event.position.x - start.x
		if absf(dx) > 18.0:
			direction_requested.emit(int(press.seat), 1 if dx > 0.0 else -1)
			press.start = event.position
			press.dragged = true
		_presses[event.index] = press
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if event.pressed:
			_mouse_seat = _seat_for_position(event.position)
			_presses[-1] = {"seat": _mouse_seat, "start": event.position, "last": event.position}
		elif _mouse_seat >= 0 and _presses.has(-1):
			var press: Dictionary = _presses[-1]
			_presses.erase(-1)
			_finish_press(_mouse_seat, Vector2(press.get("start", event.position)), event.position, bool(press.get("dragged", false)))
			_mouse_seat = -1
		accept_event()
	elif event is InputEventMouseMotion and _presses.has(-1):
		if Time.get_ticks_msec() - _last_touch_msec >= 500:
			var press: Dictionary = _presses[-1]
			var start: Vector2 = press.get("start", event.position)
			var dx: float = event.position.x - start.x
			if absf(dx) > 18.0:
				direction_requested.emit(int(press.get("seat", 0)), 1 if dx > 0.0 else -1)
				press.start = event.position
				press.dragged = true
			_presses[-1] = press
		accept_event()


func _finish_press(seat: int, start: Vector2, finish: Vector2, dragged: bool = false) -> void:
	if not dragged and start.distance_to(finish) <= 18.0:
		boost_requested.emit(seat)


func _seat_for_position(position: Vector2) -> int:
	var runners_value: Variant = engine.state.get("runners", []) if engine != null else []
	var count := 1
	if runners_value is Array:
		count = mini(2, runners_value.size())
	if count <= 1:
		return 0
	return 0 if position.x < size.x * 0.5 else 1


func consume_events(events: Array) -> void:
	if not is_instance_valid(fx):
		return
	for raw in events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		var kind := str(event.get("type", ""))
		var seat := int(event.get("seat", 0))
		var point := _runner_pixel(seat)
		match kind:
			"lap":
				var color := _runner_color(seat)
				fx.ring(point, color, 42.0, 0.54, 3.5)
				fx.popup("第 %s 圈" % int(event.get("laps", 1)), point, color, 20, 0.72)
			"boost", "boost_gate":
				fx.emit_directional_streak(point, Vector2.RIGHT.rotated(_runner_angle(seat)), _runner_color(seat), 10)
			"slow":
				fx.ring(point, Color("#ffc578"), 24.0, 0.28, 2.5)
			"stage_clear":
				fx.emit_confetti(Vector2(size.x * 0.5, size.y * 0.5), _runner_color(maxi(0, int(event.get("winner", 0)))), 28)
			"stage":
				fx.ring(Vector2(size.x * 0.5, size.y * 0.5), Color(1, 0.88, 0.44, 0.58), 78.0, 0.72, 4.0)
			"finish":
				fx.emit_confetti(Vector2(size.x * 0.5, size.y * 0.5), accent, 34)


func _draw() -> void:
	if engine == null or engine.state.is_empty():
		return
	var bounds := Rect2(Vector2.ZERO, size)
	ArcadeArt.draw_backdrop(self, "orbit_race", bounds, 0.12, Vector2(0.50, 0.50))
	draw_style_box(PlaygroundUI.style(Color(0.02, 0.03, 0.09, 0.56), 14, Color(accent, 0.54), 3), bounds)
	_draw_stars()
	var center := Vector2(size.x * 0.5, size.y * 0.52)
	var radius := Vector2(maxf(210.0, size.x * 0.31), maxf(130.0, size.y * 0.29))
	_draw_track(center, radius)
	_draw_markings(center, radius)
	_draw_runners(center, radius)
	_draw_control_hints()
	_draw_stage_hud(center, radius)


func _draw_stars() -> void:
	for index in 28:
		var x := fmod(float(index) * 103.0 + _clock * (2.0 + index % 3), maxf(1.0, size.x))
		var y := fmod(float(index) * 61.0 + _clock * (1.0 + index % 4), maxf(1.0, size.y))
		var alpha := 0.16 + float(index % 5) * 0.035
		draw_circle(Vector2(x, y), 1.4 + float(index % 3), Color(1, 0.92, 0.62, alpha))


func _draw_track(center: Vector2, radius: Vector2) -> void:
	for width in [132.0, 104.0, 82.0]:
		draw_ellipse_outline(center, radius + Vector2(width * 0.5, width * 0.33), Color(0.08, 0.11, 0.27, 0.56), width, 96)
	draw_ellipse_outline(center, radius, Color("#303e72"), 76.0, 96)
	for lane in 3:
		var lane_radius := radius + Vector2.ONE * _lane_offset(lane)
		draw_ellipse_outline(center, lane_radius, Color(accent, 0.42), 23.0, 96)
		draw_ellipse_outline(center, lane_radius, Color(0.9, 0.95, 1.0, 0.25), 1.0, 96)
	for dash_index in 30:
		if dash_index % 2 != 0:
			continue
		var angle_a := TAU * float(dash_index) / 30.0
		var angle_b := TAU * float(dash_index + 1) / 30.0
		draw_line(_ellipse_point(center, radius, angle_a), _ellipse_point(center, radius, angle_b), Color("#fff0b3", 0.46), 2.0, true)


func _draw_markings(center: Vector2, radius: Vector2) -> void:
	var stage := _stage()
	for raw in stage.get("gates", []):
		if not raw is Dictionary:
			continue
		var angle := float(raw.get("angle", 0.0))
		var lane := int(raw.get("lane", 1))
		var point := _ellipse_point(center, radius + Vector2.ONE * _lane_offset(lane), angle)
		if str(raw.get("type", "boost")) == "boost":
			draw_circle(point, 13.0, Color("#ffe277"))
			draw_arc(point, 18.0, 0, TAU, 28, Color("#fff3af"), 3.0, true)
			draw_line(point + Vector2(-8, -7), point + Vector2(1, 0), Color("#8f6d2e"), 3.0, true)
			draw_line(point + Vector2(1, 0), point + Vector2(-8, 7), Color("#8f6d2e"), 3.0, true)
		else:
			draw_circle(point, 16.0, Color("#cf7091"))
			draw_line(point + Vector2(-8, -8), point + Vector2(8, 8), Color("#fff1e8"), 3.0, true)
			draw_line(point + Vector2(8, -8), point + Vector2(-8, 8), Color("#fff1e8"), 3.0, true)
	for raw in stage.get("curveRanges", []):
		if raw is Array and raw.size() == 2:
			var points := PackedVector2Array()
			for index in 22:
				var angle := lerpf(float(raw[0]), float(raw[1]), float(index) / 21.0)
				points.append(_ellipse_point(center, radius + Vector2.ONE * 42.0, angle))
			draw_polyline(points, Color("#c3d4ef", 0.42), 3.0, true)
	var start := _ellipse_point(center, radius, 0.0)
	draw_line(start + Vector2(-32, 0), start + Vector2(32, 0), Color.WHITE, 4.0, true)


func _draw_runners(center: Vector2, radius: Vector2) -> void:
	var runners_value: Variant = engine.state.get("runners", [])
	if not runners_value is Array:
		return
	for seat in runners_value.size():
		if not runners_value[seat] is Dictionary:
			continue
		var runner: Dictionary = runners_value[seat]
		var tint := _runner_color(seat)
		var lane := _lane_offset(int(round(float(runner.get("lane", 0.0)))))
		var trail: Array = runner.get("trail", [])
		for trail_index in trail.size():
			var trail_entry: Dictionary = trail[trail_index]
			var ghost := _ellipse_point(center, radius + Vector2.ONE * _lane_offset(int(round(float(trail_entry.get("lane", 0.0))))), float(trail_entry.get("angle", 0.0)))
			draw_circle(ghost, 9.0 - float(trail_index) * 0.7, Color(tint, 0.17 - float(trail_index) * 0.015))
		var point := _ellipse_point(center, radius + Vector2.ONE * _lane_offset(int(round(float(runner.get("lane", 0.0))))), float(runner.get("angle", 0.0)))
		var direction := int(runner.get("direction", 1))
		var orbit_angle := float(runner.get("angle", 0.0))
		var tangent := Vector2(-sin(orbit_angle) * (radius.x + lane), cos(orbit_angle) * (radius.y + lane))
		var heading := tangent.angle() if direction >= 0 else tangent.angle() + PI
		draw_circle(point + Vector2(0, 4), 15.0, Color(0, 0, 0, 0.25))
		if ArcadeArt.draw_prop(self, "orbit_race", "actor", Rect2(point - Vector2(24, 24), Vector2(48, 48)), tint.lightened(0.35), false, heading):
			if float(runner.get("boostTime", 0.0)) > 0.0:
				draw_arc(point, 20.0, 0.0, TAU, 28, Color("#fff1a1", 0.82), 3.0, true)
			continue
		draw_circle(point, 14.0, tint)
		draw_circle(point - Vector2(4, 4), 5.0, Color.WHITE)
		draw_colored_polygon(PackedVector2Array([
			point + Vector2(9 * direction, -10),
			point + Vector2(16 * direction, 0),
			point + Vector2(9 * direction, 10),
		]), tint.lightened(0.16))
		draw_string(PlaygroundUI.font(), point + Vector2(-23, -23), "电脑" if bool(runner.get("cpu", false)) else "P%s" % (seat + 1), HORIZONTAL_ALIGNMENT_CENTER, 46, 13, Color.WHITE)
		if float(runner.get("boostTime", 0.0)) > 0.0:
			draw_arc(point, 20.0, 0.0, TAU, 28, Color("#fff1a1", 0.82), 3.0, true)


func _draw_control_hints() -> void:
	var count := mini(2, int((engine.state.get("runners", []) as Array).size()))
	for seat in maxi(1, count):
		var rect := Rect2(20.0 if seat == 0 else size.x - 190.0, size.y - 70.0, 170.0, 48.0)
		var tint := _runner_color(seat)
		draw_style_box(PlaygroundUI.style(Color(0.04, 0.07, 0.18, 0.72), 16, Color(tint, 0.45), 1), rect)
		draw_string(PlaygroundUI.font(), rect.position + Vector2(13, 21), "← 换道  点按冲刺 →" if count == 1 else "P%s 左右换道 · 点按冲刺" % (seat + 1), HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 26, 14, Color(tint.lightened(0.45)))


func _draw_stage_hud(center: Vector2, radius: Vector2) -> void:
	var stage := _stage()
	var runners_value: Variant = engine.state.get("runners", [])
	var runners: Array = runners_value if runners_value is Array else []
	var target_laps := engine.target_laps()
	var title := "P1 %s / %s 圈" % [int(runners[0].get("laps", 0)) if runners.size() > 0 else 0, target_laps]
	if runners.size() > 1:
		title += "    P2 %s / %s 圈" % [int(runners[1].get("laps", 0)), target_laps]
	draw_string(PlaygroundUI.font(), center + Vector2(-radius.x, 35), str(stage.get("name", "星轨竞速")), HORIZONTAL_ALIGNMENT_CENTER, radius.x * 2.0, 22, Color.WHITE)
	draw_string(PlaygroundUI.font(), center + Vector2(-radius.x, 10), title, HORIZONTAL_ALIGNMENT_CENTER, radius.x * 2.0, 16, Color(0.89, 0.84, 0.99))
	if str(engine.state.get("phase", "")) == "countdown":
		var count := maxi(1, ceili(float(engine.state.get("countdown", 0.0))))
		draw_circle(center, 50.0, Color(0.06, 0.10, 0.25, 0.84))
		draw_string(PlaygroundUI.font(), center + Vector2(-50, 18), str(count), HORIZONTAL_ALIGNMENT_CENTER, 100, 48, Color("#fff1a4"))


func _stage() -> Dictionary:
	var stages_value: Variant = engine.state.get("stages", [])
	var stages: Array = stages_value if stages_value is Array else []
	if stages.is_empty():
		return {}
	var index := clampi(int(engine.state.get("levelIndex", 0)), 0, stages.size() - 1)
	return stages[index] if stages[index] is Dictionary else {}


func _runner_angle(seat: int) -> float:
	var runners: Array = engine.state.get("runners", [])
	return float(runners[clampi(seat, 0, runners.size() - 1)].get("angle", 0.0)) if seat >= 0 and seat < runners.size() else 0.0


func _runner_pixel(seat: int) -> Vector2:
	var center := Vector2(size.x * 0.5, size.y * 0.52)
	var radius := Vector2(maxf(210.0, size.x * 0.31), maxf(130.0, size.y * 0.29))
	return _ellipse_point(center, radius + Vector2.ONE * (-18.0 if seat == 0 else 18.0), _runner_angle(seat))


func _runner_color(seat: int) -> Color:
	var runners: Array = engine.state.get("runners", [])
	if seat >= 0 and seat < runners.size() and bool(runners[seat].get("cpu", false)):
		return Color("#e4b351")
	return Color("#f26f65") if seat == 0 else Color("#529de3")


func _lane_offset(lane: int) -> float:
	return -29.0 if lane == 0 else 0.0 if lane == 1 else 29.0


func _ellipse_point(center: Vector2, radius: Vector2, angle: float) -> Vector2:
	return center + Vector2(cos(angle) * radius.x, sin(angle) * radius.y)


func draw_ellipse_outline(center: Vector2, radius: Vector2, tint: Color, width: float, segments: int) -> void:
	var points := PackedVector2Array()
	for index in segments + 1:
		var angle := TAU * float(index) / float(segments)
		points.append(center + Vector2(cos(angle) * radius.x, sin(angle) * radius.y))
	draw_polyline(points, tint, width, true)


func _blocked() -> bool:
	var node := get_parent()
	while node != null:
		if node is NativeGameScreen:
			return node.is_input_blocked()
		node = node.get_parent()
	return false
