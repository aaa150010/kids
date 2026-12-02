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
var _bursts: Array = []
var _floaters: Array = []
var _cut_pulses: Dictionary = {}
var _flash_color := Color.TRANSPARENT
var _flash_time := 0.0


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


func react_cut(index: int) -> void:
	_cut_pulses[index] = 0.32
	_spawn_burst_at(candy_screen_point(), Color("#f0d2a3"), 10, 0.55)


func react_to_event(event: Dictionary) -> void:
	match str(event.get("type", "")):
		"star":
			var count := maxi(1, int(event.get("count", 1)))
			_spawn_burst_at(candy_screen_point(), Color("#f0bf3f"), 12 + count * 4, 0.75)
			_spawn_floater(candy_screen_point() + Vector2(0, -30), "+%s 星" % count, Color("#b77b0b"))
		"room":
			_spawn_burst_at(goal_screen_point(), accent, 24, 1.0)
			_spawn_floater(goal_screen_point() + Vector2(0, -44), "进入下一房间", accent)
			_flash(PlaygroundUI.mix(accent, Color.WHITE, 0.25))
		"shield":
			_spawn_burst_at(candy_screen_point(), Color("#66c6d8"), 18, 0.8)
			_spawn_floater(candy_screen_point() + Vector2(0, -38), "软垫接住啦", Color("#267f8d"))
			_flash(Color("#b8eff4"))
		"power":
			_spawn_burst_at(candy_screen_point(), Color("#e9a5cf"), 16, 0.75)
			_spawn_floater(candy_screen_point() + Vector2(0, -36), str(event.get("kind", "道具")), accent)


func candy_screen_point() -> Vector2:
	if engine == null or engine.state.is_empty():
		return size * 0.5
	var candy: Dictionary = engine.state.get("candy", {})
	var sky := Rect2(18, 18, size.x - 36, size.y - 36)
	return _to_screen(Vector2(float(candy.get("x", 0.5)), float(candy.get("y", 0.4))), sky)


func goal_screen_point() -> Vector2:
	if engine == null or engine.state.is_empty():
		return size * 0.5
	var goal: Dictionary = engine.state.get("goal", {})
	var sky := Rect2(18, 18, size.x - 36, size.y - 36)
	return _to_screen(Vector2(float(goal.get("x", 0.5)), float(goal.get("y", 0.88))), sky)


func _spawn_burst_at(center: Vector2, tint: Color, count: int, strength: float) -> void:
	var scaled_count := clampi(roundi(float(count) * RuntimeQuality.effects_scale), 5, count)
	for index in scaled_count:
		var angle := randf() * TAU
		var speed := randf_range(55.0, 170.0) * strength
		_bursts.append({
			"pos": center,
			"vel": Vector2(cos(angle), sin(angle)) * speed + Vector2(0, -40.0),
			"age": 0.0,
			"life": randf_range(0.42, 0.78),
			"radius": randf_range(3.0, 7.0),
			"color": tint if index % 3 else Color.WHITE,
		})
	queue_redraw()


func _spawn_floater(center: Vector2, text: String, tint: Color) -> void:
	_floaters.append({"pos": center, "text": text, "color": tint, "age": 0.0, "life": 0.9})
	queue_redraw()


func _flash(tint: Color) -> void:
	_flash_color = tint
	_flash_time = 0.32
	queue_redraw()


func _process(delta: float) -> void:
	if _blocked():
		return
	if not _cut_pulses.is_empty():
		for key in _cut_pulses.keys():
			_cut_pulses[key] = maxf(0.0, float(_cut_pulses[key]) - delta)
			if float(_cut_pulses[key]) <= 0.0:
				_cut_pulses.erase(key)
	if not _bursts.is_empty():
		var alive: Array = []
		for raw in _bursts:
			var particle: Dictionary = raw
			particle.age = float(particle.age) + delta
			if float(particle.age) >= float(particle.life):
				continue
			particle.vel.y += 230.0 * delta
			particle.pos += particle.vel * delta
			alive.append(particle)
		_bursts = alive
	if not _floaters.is_empty():
		var alive_floaters: Array = []
		for raw in _floaters:
			var floater: Dictionary = raw
			floater.age = float(floater.age) + delta
			if float(floater.age) < float(floater.life):
				floater.pos += Vector2(0, -28.0 * delta)
				alive_floaters.append(floater)
		_floaters = alive_floaters
	_flash_time = maxf(0.0, _flash_time - delta)
	queue_redraw()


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
			var pulse := float(_cut_pulses.get(index, 0.0))
			var swing := sin(float(engine.state.get("elapsed", 0.0)) * 5.0 + index) * (6.0 + pulse * 10.0)
			var frayed_end := anchor + Vector2(swing, 26.0 + pulse * 28.0)
			draw_line(anchor, frayed_end, Color(accent.darkened(0.35), 0.28), 3.0, true)
			draw_line(frayed_end, frayed_end + Vector2(-4, 6), Color("#e4c79b", 0.22), 1.5, true)
			draw_line(frayed_end, frayed_end + Vector2(4, 7), Color("#e4c79b", 0.22), 1.5, true)
		else:
			_draw_rope_path(anchor, end, index)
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
		var twinkle := 0.88 + sin(float(engine.state.get("elapsed", 0.0)) * 4.0 + float(star.get("x", 0.5)) * 9.0) * 0.12
		draw_circle(center, 20.0 * twinkle, Color(1.0, 0.85, 0.34, 0.13))
		_draw_star(center, 14.0 * twinkle, Color("#e7b53d"), Color("#fff1a5"))
	var candy_center := _to_screen(Vector2(float(candy.get("x", 0.5)), float(candy.get("y", 0.4))), sky)
	var candy_velocity := Vector2(float(candy.get("vx", 0.0)), float(candy.get("vy", 0.0)))
	for trail_index in 3:
		var trail_center := candy_center - candy_velocity * sky.size * (0.028 * float(trail_index + 1))
		draw_circle(trail_center, 19.0 - trail_index * 4.0, Color(accent, 0.08 - trail_index * 0.018))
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
	if float(engine.state.get("windTimer", 0.0)) > 0.0:
		var direction := signf(float(engine.state.get("windDirection", 0)))
		for index in 3:
			var y := sky.position.y + 82.0 + index * 34.0
			var start_x := sky.position.x + (60.0 if direction < 0.0 else sky.size.x - 60.0)
			draw_line(Vector2(start_x, y), Vector2(start_x + direction * 56.0, y), Color(accent, 0.24), 3.0, true)
			draw_line(Vector2(start_x + direction * 30.0, y + 7.0), Vector2(start_x + direction * 78.0, y + 7.0), Color(accent, 0.16), 2.0, true)
	_draw_transient_fx()
	if _flash_time > 0.0:
		draw_style_box(PlaygroundUI.style(Color(_flash_color, _flash_time * 0.72), 26, Color.WHITE, 4), Rect2(18, 18, size.x - 36, size.y - 36))


func _draw_rope_path(anchor: Vector2, end: Vector2, index: int) -> void:
	# reference-matrix.rope_candy / godot-demo-projects（MIT）：绳段弯曲只表达约束受力，物理结果仍由独立规则层决定。
	var elapsed := float(engine.state.get("elapsed", 0.0))
	var span := anchor.distance_to(end)
	var sag := clampf(span * 0.055, 5.0, 18.0)
	var side := sin(elapsed * 2.4 + index * 1.7) * 4.0
	var control := (anchor + end) * 0.5 + Vector2(side, sag)
	var points := PackedVector2Array()
	for point_index in 15:
		var t := float(point_index) / 14.0
		points.append(anchor.lerp(control, t).lerp(control.lerp(end, t), t))
	draw_polyline(points, Color("#75513c"), 7.0, true)
	draw_polyline(points, Color("#e4c79b"), 3.0, true)
	draw_polyline(points, Color(1, 1, 1, 0.32), 1.0, true)


func _draw_transient_fx() -> void:
	for raw in _bursts:
		var particle: Dictionary = raw
		var alpha := clampf(1.0 - float(particle.age) / maxf(0.01, float(particle.life)), 0.0, 1.0)
		var tint: Color = particle.color
		tint.a *= alpha
		var radius := float(particle.radius) * (0.5 + alpha * 0.5)
		draw_circle(particle.pos, radius, tint)
	for raw in _floaters:
		var floater: Dictionary = raw
		var alpha := clampf(1.0 - float(floater.age) / maxf(0.01, float(floater.life)), 0.0, 1.0)
		var tint: Color = floater.color
		tint.a *= alpha
		var font := PlaygroundUI.font()
		var font_size := 18
		var text := str(floater.text)
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		draw_string(font, Vector2(float(floater.pos.x) - width * 0.5, float(floater.pos.y)), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, tint)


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
