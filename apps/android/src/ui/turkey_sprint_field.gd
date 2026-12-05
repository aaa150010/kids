class_name TurkeySprintField
extends Control

signal action_requested(action: String)

var engine: TurkeySprintRules
var accent := Color("#b65b42")
var soft := Color("#f7e4d5")
var interactive := true
var fx: ArcadeFxLayer
var _clock := 0.0
var _last_touch_msec := -1000
var _presses: Dictionary = {}
var _mouse_press := {}
var _pointer_id := -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	custom_minimum_size = Vector2(880, 510)
	clip_contents = true
	fx = ArcadeFxLayer.new()
	fx.set_palette(accent, soft)
	add_child(fx)
	resized.connect(queue_redraw)


func bind(value: TurkeySprintRules) -> void:
	engine = value
	cancel_inputs()
	queue_redraw()


func set_interaction_enabled(value: bool) -> void:
	interactive = value
	if not value:
		cancel_inputs()


func cancel_inputs() -> void:
	_presses.clear()
	_mouse_press = {}
	_pointer_id = -1
	if engine != null and not engine.state.is_empty():
		engine.state.jumpHeld = false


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
			cancel_inputs()
			accept_event()
			return
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		if event.pressed and _pointer_id < 0:
			_pointer_id = event.index
			_presses[event.index] = {"start": event.position, "last": event.position}
			engine.state.jumpHeld = true
		elif event.index == _pointer_id and _presses.has(event.index):
			var press: Dictionary = _presses[event.index]
			_presses.erase(event.index)
			_pointer_id = -1
			engine.state.jumpHeld = false
			_resolve_swipe(Vector2(press.start), event.position)
		accept_event()
	elif event is InputEventScreenDrag and _presses.has(event.index):
		_last_touch_msec = Time.get_ticks_msec()
		var press: Dictionary = _presses[event.index]
		press.last = event.position
		_presses[event.index] = press
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if event.pressed:
			_mouse_press = {"start": event.position, "last": event.position}
			engine.state.jumpHeld = true
		elif not _mouse_press.is_empty():
			engine.state.jumpHeld = false
			_resolve_swipe(Vector2(_mouse_press.start), event.position)
			_mouse_press = {}
		accept_event()
	elif event is InputEventMouseMotion and not _mouse_press.is_empty():
		if Time.get_ticks_msec() - _last_touch_msec >= 500:
			_mouse_press.last = event.position
		accept_event()


func _resolve_swipe(start: Vector2, finish: Vector2) -> void:
	var delta := finish - start
	if delta.length() < 24.0:
		action_requested.emit("boost")
	elif absf(delta.x) > absf(delta.y):
		action_requested.emit("right" if delta.x > 0.0 else "left")
	else:
		action_requested.emit("slide" if delta.y > 0.0 else "jump")


func consume_events(events: Array) -> void:
	if not is_instance_valid(fx):
		return
	for raw in events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		var point := _runner_point()
		match str(event.get("type", "")):
			"jump":
				fx.emit_burst(point + Vector2(0, 18), Color("#fff0b1"), 8, {"speed": 42.0, "life": 0.32, "size": 3.0})
			"slide":
				fx.emit_star_trail(point + Vector2(0, 15), Color("#d9a76c"), 7)
			"boost":
				fx.emit_directional_streak(point + Vector2(-20, 14), Vector2.LEFT, Color("#ffe37e"), 10)
			"corn":
				fx.emit_burst(point + Vector2(0, -45), Color("#ffd65a"), 9, {"speed": 52.0, "life": 0.40, "size": 3.0, "kind": "star"})
				fx.popup("+1 玉米", point + Vector2(0, -65), Color("#9b691e"), 17, 0.56)
			"clear":
				fx.ring(point + Vector2(0, 12), Color("#fff1b8"), 28.0, 0.32, 2.5)
			"hurt":
				fx.emit_burst(point, Color("#dc7164"), 16, {"speed": 68.0, "life": 0.45, "size": 3.4})
				fx.shake(3.4, 0.18)
			"stage_clear":
				fx.emit_confetti(size * 0.5, accent, 24)
			"finish":
				fx.emit_confetti(size * 0.5, Color("#ffd74f"), 32)


func _draw() -> void:
	if engine == null or engine.state.is_empty():
		return
	var bounds := Rect2(Vector2.ZERO, size)
	ArcadeArt.draw_backdrop(self, "turkey_sprint", bounds, 0.06, Vector2(0.50, 0.48))
	draw_style_box(PlaygroundUI.style(Color(0.04, 0.06, 0.05, 0.10), 14, Color(accent, 0.48), 3), bounds)
	var field := Rect2(24, 24, size.x - 48, size.y - 48)
	_draw_background(field)
	_draw_objects(field)
	_draw_turkey(field)
	_draw_progress(field)
	_draw_chase(field)


func _draw_background(rect: Rect2) -> void:
	draw_rect(rect, Color(0.04, 0.06, 0.06, 0.04))
	var horizon := rect.position.y + rect.size.y * 0.18
	draw_circle(Vector2(rect.end.x - 90, rect.position.y + 72), 42, Color("#f4c66f", 0.36))
	for index in 14:
		var x := rect.position.x + fmod(float(index) * 91.0 + _clock * 6.0, rect.size.x)
		var y := rect.position.y + 22.0 + fmod(float(index) * 43.0, rect.size.y * 0.44)
		draw_circle(Vector2(x, y), 16.0 + index % 3 * 4.0, Color(1, 1, 1, 0.10))
	var road := PackedVector2Array([
		Vector2(rect.position.x + rect.size.x * 0.42, horizon),
		Vector2(rect.position.x + rect.size.x * 0.58, horizon),
		Vector2(rect.end.x - 20.0, rect.end.y - 18.0),
		Vector2(rect.position.x + 20.0, rect.end.y - 18.0),
	])
	draw_colored_polygon(road, Color("#8f6944", 0.62))
	for lane in [1, 2]:
		var x_ratio := 0.33 + float(lane) * 0.17
		draw_line(
			Vector2(rect.position.x + rect.size.x * (0.42 + float(lane) * 0.08), horizon),
			Vector2(rect.position.x + rect.size.x * x_ratio, rect.end.y - 22.0),
			Color(1, 0.95, 0.76, 0.48),
			3.0,
			true
		)
	for index in 18:
		var z := fmod(float(index) / 18.0 + _clock * 0.20, 1.0)
		var y := rect.end.y - 28.0 - z * (rect.end.y - 28.0 - horizon)
		var half := lerpf(rect.size.x * 0.44, rect.size.x * 0.08, z)
		draw_line(Vector2(rect.position.x + rect.size.x * 0.5 - half, y), Vector2(rect.position.x + rect.size.x * 0.5 + half, y), Color(0.73, 0.43, 0.21, 0.28 * (1.0 - z)), 2.0, true)


func _draw_objects(rect: Rect2) -> void:
	var objects_value: Variant = engine.state.get("obstacles", [])
	if not objects_value is Array:
		return
	for raw in objects_value:
		if not raw is Dictionary:
			continue
		var item: Dictionary = raw
		var z := clampf(float(item.get("z", 0.0)), 0.0, 1.0)
		var lane := clampi(int(item.get("lane", 1)), 0, 2)
		var point := _object_point(rect, lane, z)
		var scale_value := lerpf(1.25, 0.38, z)
		if bool(item.get("resolved", false)):
			continue
		if str(item.get("type", "")) == "boost":
			draw_arc(point, 18.0 * scale_value, 0, TAU, 24, Color("#ffe391"), 5.0 * scale_value, true)
			draw_line(point + Vector2(-10, 8) * scale_value, point + Vector2(0, -9) * scale_value, Color("#ffe391"), 4.0 * scale_value, true)
			draw_line(point + Vector2(0, -9) * scale_value, point + Vector2(10, 8) * scale_value, Color("#ffe391"), 4.0 * scale_value, true)
		elif str(item.get("type", "")) == "corn":
			draw_circle(point, 11.0 * scale_value, Color("#f3bd3e"))
			draw_circle(point + Vector2(-2, -2), 3.0 * scale_value, Color("#fff0a1"))
		elif str(item.get("kind", "fence")) == "branch":
			draw_arc(point + Vector2(0, 10) * scale_value, 32.0 * scale_value, PI, TAU, 24, Color("#815737"), 8.0 * scale_value, true)
			draw_line(point + Vector2(-34, 12) * scale_value, point + Vector2(-34, -16) * scale_value, Color("#815737"), 6.0 * scale_value, true)
			draw_line(point + Vector2(34, 12) * scale_value, point + Vector2(34, -16) * scale_value, Color("#815737"), 6.0 * scale_value, true)
		else:
			var fence_rect := Rect2(point - Vector2(28, 17) * scale_value, Vector2(56, 34) * scale_value)
			draw_rect(fence_rect, Color("#d9843f"), true)
			draw_rect(fence_rect, Color("#7f4d2b"), false, maxf(1.0, 2.0 * scale_value))
			draw_line(point + Vector2(-20, -8) * scale_value, point + Vector2(20, 8) * scale_value, Color("#ffd188"), 3.0 * scale_value, true)


func _draw_turkey(rect: Rect2) -> void:
	var lane := float(engine.state.get("lanePosition", 1.0))
	var base := _lane_point(rect, lane, 0.02)
	var jump_arc := float(engine.state.get("jumpHeight", 0.0)) * rect.size.y * 0.72
	var center := base + Vector2(0, -jump_arc)
	var squash := Vector2(1.22, 0.62) if bool(engine.state.get("sliding", false)) else Vector2.ONE
	draw_circle(center + Vector2(0, 8), 30.0 * squash.x, Color(0.30, 0.14, 0.08, 0.22))
	var sprite_size := Vector2(112, 86) * squash
	if ArcadeArt.draw_prop(self, "turkey_sprint", "actor", Rect2(center - sprite_size * 0.5, sprite_size)):
		if float(engine.state.get("boostTime", 0.0)) > 0.0:
			for index in 4:
				draw_line(center + Vector2(-38 - index * 14, -3 + index * 6), center + Vector2(-82 - index * 18, -3 + index * 6), Color("#ffe07a", 0.48 - float(index) * 0.09), 3.0, true)
		return
	for plume_index in 7:
		var angle := -PI * 0.88 + float(plume_index) * PI * 0.13
		var plume := center + Vector2(cos(angle), sin(angle)) * 30.0
		draw_circle(plume, 11.0, [Color("#c65b45"), Color("#e19349"), Color("#f1c454")][plume_index % 3])
	draw_circle(center, 27.0, Color("#8b5b3c"))
	draw_circle(center + Vector2(9, -5), 17.0, Color("#9e6b48"))
	draw_circle(center + Vector2(16, -10), 4.0, Color.WHITE)
	draw_circle(center + Vector2(18, -10), 2.0, PlaygroundUI.INK)
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(28, -2),
		center + Vector2(43, 3),
		center + Vector2(28, 9),
	]), Color("#f2b840"))
	draw_line(center + Vector2(-8, 21), center + Vector2(-12, 34), Color("#e8a03f"), 5.0, true)
	draw_line(center + Vector2(8, 21), center + Vector2(12, 34), Color("#e8a03f"), 5.0, true)
	if float(engine.state.get("boostTime", 0.0)) > 0.0:
		for index in 4:
			draw_line(center + Vector2(-30 - index * 14, -3 + index * 6), center + Vector2(-72 - index * 18, -3 + index * 6), Color("#ffe07a", 0.48 - float(index) * 0.09), 3.0, true)


func _draw_progress(rect: Rect2) -> void:
	var stage := _stage()
	var bar := Rect2(rect.position.x + 18, rect.position.y + 18, minf(rect.size.x - 36, 360), 12)
	draw_style_box(PlaygroundUI.style(Color(1, 1, 1, 0.58), 6), bar)
	var ratio := clampf(float(engine.state.get("distance", 0.0)) / maxf(1.0, float(stage.get("distance", 1.0))), 0.0, 1.0)
	draw_style_box(PlaygroundUI.style(accent, 6), Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)))
	draw_string(PlaygroundUI.font(), bar.position + Vector2(0, -6), "%s · %s%%" % [str(stage.get("name", "丰收路")), roundi(ratio * 100.0)], HORIZONTAL_ALIGNMENT_LEFT, bar.size.x, 14, ArcadeArt.FOREGROUND)
	var hint := Rect2(rect.end.x - 300, rect.end.y - 52, 280, 34)
	draw_style_box(PlaygroundUI.style(Color(1, 1, 1, 0.58), 14, Color(accent, 0.28), 1), hint)
	draw_string(PlaygroundUI.font(), hint.position + Vector2(12, 22), "左右换道 · 上滑跳 · 下滑铲 · 点按冲刺", HORIZONTAL_ALIGNMENT_LEFT, hint.size.x - 24, 13, ArcadeArt.FOREGROUND)


func _draw_chase(rect: Rect2) -> void:
	var gap := float(engine.state.get("chaseGap", 1.0))
	var bar := Rect2(rect.end.x - 232, rect.position.y + 18, 214, 12)
	draw_style_box(PlaygroundUI.style(Color(1, 1, 1, 0.58), 6), bar)
	draw_style_box(PlaygroundUI.style(Color("#e0ad54").lerp(Color("#8ab574"), gap), 6), Rect2(bar.position, Vector2(bar.size.x * gap, bar.size.y)))
	draw_string(PlaygroundUI.font(), bar.position + Vector2(0, -6), "追逐距离 · 玉米能拉开", HORIZONTAL_ALIGNMENT_LEFT, bar.size.x, 14, ArcadeArt.FOREGROUND)
	var pursuer := _object_point(rect, 0, -0.08 + (1.0 - gap) * 0.13) + Vector2(-30, 36)
	draw_circle(pursuer, 22.0 + (1.0 - gap) * 9.0, Color("#654e3b", 0.72))
	draw_circle(pursuer + Vector2(-8, -6), 4.0, Color("#fff1ce"))
	draw_circle(pursuer + Vector2(8, -6), 4.0, Color("#fff1ce"))


func _object_point(rect: Rect2, lane: int, z: float) -> Vector2:
	return _lane_point(rect, float(lane), z)


func _lane_point(rect: Rect2, lane: float, z: float) -> Vector2:
	var bottom_x := rect.position.x + rect.size.x * (0.33 + float(lane) * 0.17)
	var top_x := rect.position.x + rect.size.x * (0.44 + float(lane) * 0.06)
	var y := rect.end.y - 72.0 - z * (rect.end.y - 72.0 - (rect.position.y + rect.size.y * 0.18))
	return Vector2(lerpf(bottom_x, top_x, z), y)


func _runner_point() -> Vector2:
	var rect := Rect2(24, 24, size.x - 48, size.y - 48)
	return _lane_point(rect, float(engine.state.get("lanePosition", 1.0)), 0.02) + Vector2(0, -float(engine.state.get("jumpHeight", 0.0)) * rect.size.y * 0.72 - 25)


func _stage() -> Dictionary:
	var stages_value: Variant = engine.state.get("stages", [])
	var stages: Array = stages_value if stages_value is Array else []
	if stages.is_empty():
		return {}
	var index := clampi(int(engine.state.get("stageIndex", 0)), 0, stages.size() - 1)
	return stages[index] if stages[index] is Dictionary else {}


func _blocked() -> bool:
	var node := get_parent()
	while node != null:
		if node is NativeGameScreen:
			return node.is_input_blocked()
		node = node.get_parent()
	return false
