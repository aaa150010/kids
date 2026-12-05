class_name ReefGrowField
extends Control

signal move_requested(seat: int, x: float, y: float)

var engine: ReefGrowRules
var accent := Color("#167f88")
var soft := Color("#d9f2ed")
var interactive := true
var fx: ArcadeFxLayer
var _clock := 0.0
var _last_touch_msec := -1000
var _pointer_seats: Dictionary = {}
var _mouse_down := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	custom_minimum_size = Vector2(840, 520)
	clip_contents = true
	fx = ArcadeFxLayer.new()
	fx.set_palette(accent, soft)
	add_child(fx)
	resized.connect(queue_redraw)


func bind(value: ReefGrowRules) -> void:
	engine = value
	_pointer_seats.clear()
	queue_redraw()


func set_interaction_enabled(value: bool) -> void:
	interactive = value
	if not value:
		cancel_inputs()


func cancel_inputs() -> void:
	_pointer_seats.clear()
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
		if event.canceled:
			_pointer_seats.erase(event.index)
			accept_event()
			return
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		if event.pressed:
			if _pointer_seats.has(event.index):
				accept_event()
				return
			var seat := _seat_for_position(event.position)
			var active_seats: Array = _pointer_seats.values()
			if active_seats.has(seat):
				accept_event()
				return
			_pointer_seats[event.index] = seat
			_emit_move(seat, event.position)
		else:
			_pointer_seats.erase(event.index)
		accept_event()
	elif event is InputEventScreenDrag:
		_last_touch_msec = Time.get_ticks_msec()
		if _pointer_seats.has(event.index):
			_emit_move(int(_pointer_seats[event.index]), event.position)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		_mouse_down = event.pressed
		if event.pressed:
			_emit_move(_seat_for_position(event.position), event.position)
		accept_event()
	elif event is InputEventMouseMotion and _mouse_down:
		if Time.get_ticks_msec() - _last_touch_msec >= 500:
			_emit_move(_seat_for_position(event.position), event.position)
		accept_event()


func _seat_for_position(position: Vector2) -> int:
	var count := 1
	var players_value: Variant = engine.state.get("playerStates", []) if engine != null else []
	if players_value is Array:
		count = mini(2, players_value.size())
	if count <= 1:
		return 0
	return 0 if position.x < size.x * 0.5 else 1


func _emit_move(seat: int, position: Vector2) -> void:
	var ocean := _ocean_rect()
	var point := _pixel_to_world(position, ocean)
	move_requested.emit(seat, point.x, point.y)


func consume_events(events: Array) -> void:
	if not is_instance_valid(fx):
		return
	for raw in events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		var point := _world_to_pixel(Vector2(float(event.get("x", 0.5)), float(event.get("y", 0.5))), _ocean_rect())
		var kind := str(event.get("type", ""))
		match kind:
			"eat":
				var fish_size := int(event.get("size", 1))
				var color := _fish_color(fish_size)
				fx.emit_burst(point, color, 8 + fish_size * 2, {"speed": 48.0, "life": 0.44, "size": 3.0, "kind": "bubble"})
				fx.popup("+%s" % int(event.get("points", 0)), point, color, 20, 0.66)
			"grow":
				fx.ring(point, Color("#fff0a2"), 46.0, 0.56, 4.0)
				fx.emit_burst(point, Color("#ffe17c"), 18, {"speed": 86.0, "life": 0.72, "size": 4.0, "kind": "star"})
				fx.popup("长大啦", point, accent, 24, 0.86)
			"hurt":
				fx.emit_burst(point, Color("#ef846f"), 16, {"speed": 70.0, "life": 0.46, "size": 3.4})
				fx.ring(point, Color("#ef846f"), 34.0, 0.34, 3.0)
				fx.popup("少一颗心", point, Color("#d45e52"), 20, 0.72)
				fx.shake(3.2, 0.18)
			"stage", "stage_clear":
				fx.emit_burst(point, Color("#fff4bf"), 26, {"speed": 94.0, "life": 0.76, "size": 4.0, "kind": "star"})
				fx.ring(point, Color("#ffe28d"), 62.0, 0.68, 4.0)
			"finish":
				fx.emit_confetti(point, accent, 28)


func _draw() -> void:
	if engine == null or engine.state.is_empty():
		return
	var ocean := _ocean_rect()
	ArcadeArt.draw_backdrop(self, "reef_grow", Rect2(Vector2.ZERO, size), 0.08, Vector2(0.50, 0.48))
	var frame_style := PlaygroundUI.style(Color(0.01, 0.05, 0.08, 0.22), 14, Color(accent, 0.52), 2, 8, Color(0, 0, 0, 0.20))
	draw_style_box(frame_style, Rect2(Vector2.ZERO, size))
	draw_style_box(PlaygroundUI.style(Color(0.01, 0.28, 0.34, 0.18), 18, Color(accent, 0.42), 2), ocean)
	for band in 18:
		var amount := float(band) / 17.0
		var tint := Color("#1a7c91").lerp(Color("#0a4a63"), amount)
		draw_rect(Rect2(ocean.position.x, ocean.position.y + ocean.size.y * amount, ocean.size.x, ocean.size.y / 17.0 + 1.0), Color(tint, 0.20))
	_draw_light_rays(ocean)
	_draw_coral(ocean)
	_draw_player_zones(ocean)
	_draw_fish(ocean)
	_draw_players(ocean)
	_draw_stage_progress(ocean)


func _ocean_rect() -> Rect2:
	return Rect2(22, 22, maxf(1.0, size.x - 44), maxf(1.0, size.y - 44))


func _pixel_to_world(point: Vector2, rect: Rect2) -> Vector2:
	return Vector2(
		clampf((point.x - rect.position.x) / maxf(1.0, rect.size.x), 0.05, 0.95),
		clampf((point.y - rect.position.y) / maxf(1.0, rect.size.y), 0.18, 0.90)
	)


func _world_to_pixel(point: Vector2, rect: Rect2) -> Vector2:
	return rect.position + Vector2(point.x * rect.size.x, point.y * rect.size.y)


func _draw_light_rays(ocean: Rect2) -> void:
	for index in 5:
		var x := ocean.position.x + ocean.size.x * (0.12 + index * 0.19)
		draw_line(Vector2(x, ocean.position.y), Vector2(x + ocean.size.x * 0.08, ocean.end.y), Color(1, 0.92, 0.64, 0.055), 24.0, true)
	for index in 14:
		var x := ocean.position.x + 20.0 + fmod(float(index) * 83.0 + _clock * (7.0 + index), maxf(20.0, ocean.size.x - 40.0))
		var y := ocean.position.y + 22.0 + fmod(float(index) * 67.0 - _clock * (9.0 + index % 4), maxf(20.0, ocean.size.y - 44.0))
		draw_circle(Vector2(x, y), 2.0 + float(index % 3), Color(0.84, 0.96, 1.0, 0.18))


func _draw_coral(ocean: Rect2) -> void:
	var sand_y := ocean.end.y - 30.0
	draw_rect(Rect2(ocean.position.x, sand_y, ocean.size.x, 30.0), Color("#dfbd76"))
	for index in 9:
		var x := ocean.position.x + ocean.size.x * (0.05 + float(index) * 0.115)
		var height := 20.0 + float(index % 4) * 9.0
		var tint: Color = [Color("#e98276"), Color("#d86fa1"), Color("#e8b95d")][index % 3]
		draw_line(Vector2(x, sand_y), Vector2(x, sand_y - height), tint, 5.0, true)
		draw_line(Vector2(x, sand_y - height * 0.55), Vector2(x - 7, sand_y - height * 0.82), tint, 4.0, true)
		draw_line(Vector2(x, sand_y - height * 0.45), Vector2(x + 8, sand_y - height * 0.72), tint.lightened(0.12), 4.0, true)


func _draw_player_zones(ocean: Rect2) -> void:
	var players_value: Variant = engine.state.get("playerStates", [])
	if not players_value is Array or players_value.size() < 2:
		return
	var divider_x := ocean.position.x + ocean.size.x * 0.5
	for index in 8:
		var y := ocean.position.y + 70.0 + float(index) * maxf(20.0, (ocean.size.y - 110.0) / 8.0)
		draw_line(Vector2(divider_x, y), Vector2(divider_x, y + 12.0), Color(1, 1, 1, 0.12), 2.0, true)
	draw_string(PlaygroundUI.font(), Vector2(ocean.position.x + 18.0, ocean.end.y - 12.0), "玩家一区域", HORIZONTAL_ALIGNMENT_LEFT, 150.0, 14, Color(1, 1, 1, 0.58))
	draw_string(PlaygroundUI.font(), Vector2(divider_x + 18.0, ocean.end.y - 12.0), "玩家二区域", HORIZONTAL_ALIGNMENT_LEFT, 150.0, 14, Color(1, 1, 1, 0.58))


func _draw_fish(ocean: Rect2) -> void:
	var fish_value: Variant = engine.state.get("fish", [])
	if not fish_value is Array:
		return
	for raw in fish_value:
		if not raw is Dictionary:
			continue
		var fish: Dictionary = raw
		var size_index := clampi(int(fish.get("size", 1)), 1, 5)
		var radius := 7.0 + float(size_index) * 3.2
		var world := Vector2(float(fish.get("x", 0.5)), float(fish.get("y", 0.5)))
		var center := _world_to_pixel(world, ocean)
		center.y += sin(float(fish.get("wobble", 0.0))) * 4.0
		var direction := signf(float(fish.get("direction", 1.0)))
		var color := _fish_color(size_index)
		var shape := str(fish.get("shape", "round"))
		draw_circle(center + Vector2(0, radius * 0.25), radius * 0.98, Color(0.02, 0.12, 0.16, 0.20))
		if shape == "long":
			_draw_ellipse(center, Vector2(radius * 1.32, radius * 0.72), color)
		else:
			draw_circle(center, radius, color)
		var tail_x := center.x - direction * radius * 1.08
		draw_colored_polygon(PackedVector2Array([
			Vector2(tail_x, center.y),
			Vector2(tail_x - direction * radius * 0.65, center.y - radius * 0.52),
			Vector2(tail_x - direction * radius * 0.65, center.y + radius * 0.52),
		]), color.darkened(0.08))
		draw_circle(center + Vector2(direction * radius * 0.40, -radius * 0.20), maxf(1.8, radius * 0.14), PlaygroundUI.INK)
		if size_index >= 4:
			draw_arc(center, radius * 1.22, 0.0, TAU, 26, Color("#ffd2bf", 0.64), 2.0, true)


func _draw_players(ocean: Rect2) -> void:
	var players_value: Variant = engine.state.get("playerStates", [])
	if not players_value is Array:
		return
	for player_index in players_value.size():
		if not players_value[player_index] is Dictionary:
			continue
		var player: Dictionary = players_value[player_index]
		var center := _world_to_pixel(Vector2(float(player.get("x", 0.5)), float(player.get("y", 0.5))), ocean)
		var size_level := clampi(int(player.get("size", 1)), 1, 5)
		var radius := 11.0 + float(size_level) * 3.6
		var tint := Color("#f26b65") if player_index == 0 else Color("#4b9fe6")
		var trail: Array = player.get("trail", [])
		for trail_index in trail.size():
			var ghost: Dictionary = trail[trail_index]
			var alpha := 0.15 * (1.0 - float(trail_index) / maxf(1.0, float(trail.size())))
			draw_circle(_world_to_pixel(Vector2(float(ghost.get("x", 0.5)), float(ghost.get("y", 0.5))), ocean), radius * 0.68, Color(tint, alpha))
		draw_circle(center + Vector2(0, radius * 0.3), radius * 1.06, Color(0.01, 0.06, 0.08, 0.25))
		if ArcadeArt.draw_prop(self, "reef_grow", "actor", Rect2(center - Vector2(radius * 1.8, radius * 1.35), Vector2(radius * 3.6, radius * 2.7)), tint.lightened(0.20)):
			draw_circle(center + Vector2(radius * 0.28, -radius * 0.22), maxf(2.0, radius * 0.08), Color("#fff7cf", 0.82))
			continue
		draw_circle(center, radius, tint)
		draw_colored_polygon(PackedVector2Array([
			center + Vector2(radius * 1.02, 0),
			center + Vector2(radius * 0.45, -radius * 0.55),
			center + Vector2(radius * 0.45, radius * 0.55),
		]), tint.lightened(0.14))
		draw_circle(center + Vector2(radius * 0.28, -radius * 0.22), maxf(2.0, radius * 0.15), Color.WHITE)
		draw_circle(center + Vector2(radius * 0.34, -radius * 0.22), maxf(1.0, radius * 0.07), PlaygroundUI.INK)
		draw_string(
			PlaygroundUI.font(),
			center + Vector2(-radius, radius + 16.0),
			"玩家%s" % ("一" if player_index == 0 else "二"),
			HORIZONTAL_ALIGNMENT_CENTER,
			radius * 2.0,
			13,
			Color.WHITE
		)
		if float(player.get("invulnerable", 0.0)) > 0.0:
			var pulse := 3.0 + sin(_clock * 8.0) * 2.0
			draw_arc(center, radius + 7.0 + pulse, 0.0, TAU, 30, Color("#fff4bb", 0.78), 2.5, true)
		var lives := int(player.get("lives", 0))
		for heart_index in 3:
			draw_circle(center + Vector2(float(heart_index - 1) * 10.0, -radius - 13.0), 3.5, Color("#ff8d83") if heart_index < lives else Color(1, 1, 1, 0.18))


func _draw_stage_progress(ocean: Rect2) -> void:
	var stages_value: Variant = engine.state.get("stages", [])
	var stages: Array = stages_value if stages_value is Array else []
	var stage_index := clampi(int(state_stage_index()), 0, maxi(0, stages.size() - 1))
	var stage: Dictionary = stages[stage_index] if stage_index < stages.size() and stages[stage_index] is Dictionary else {}
	var score := 0
	for player in engine.state.get("playerStates", []):
		score += int(player.get("score", 0))
	var target := maxi(1, int(stage.get("targetScore", 1)))
	var bar := Rect2(ocean.position.x + 18.0, ocean.position.y + 16.0, minf(320.0, ocean.size.x * 0.36), 12.0)
	draw_style_box(PlaygroundUI.style(Color(0.04, 0.20, 0.25, 0.74), 6), bar)
	draw_style_box(PlaygroundUI.style(Color("#ffe17b"), 6), Rect2(bar.position, Vector2(bar.size.x * clampf(float(score) / float(target), 0.0, 1.0), bar.size.y)))
	draw_string(
		PlaygroundUI.font(),
		bar.position + Vector2(0, -8),
		"%s · %s/%s" % [str(stage.get("name", "珊瑚湾")), score, target],
		HORIZONTAL_ALIGNMENT_LEFT,
		bar.size.x,
		15,
		Color.WHITE
	)


func state_stage_index() -> int:
	return int(engine.state.get("levelIndex", 0))


func _fish_color(size_index: int) -> Color:
	var palette := [Color("#f2c14e"), Color("#69bfd0"), Color("#ef8b77"), Color("#7fc59a"), Color("#9b7bc4")]
	return palette[clampi(size_index - 1, 0, palette.size() - 1)]


func _draw_ellipse(center: Vector2, radius: Vector2, color: Color) -> void:
	var points := PackedVector2Array()
	for index in 20:
		var angle := TAU * float(index) / 20.0
		points.append(center + Vector2(cos(angle) * radius.x, sin(angle) * radius.y))
	draw_colored_polygon(points, color)


func _blocked() -> bool:
	var node := get_parent()
	while node != null:
		if node is NativeGameScreen:
			return node.is_input_blocked()
		node = node.get_parent()
	return false
