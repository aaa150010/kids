class_name SpinDojoField
extends Control

signal action_requested(action: Dictionary)

const MAX_EFFECTS := 56

var engine: SpinDojoRules
var game_screen: NativeGameScreen
var accent := Color("#8b5bb3")
var interactive := true

var _arena_rect := Rect2()
var _attack_buttons: Array = []
var _guard_buttons: Array = []
var _pointers: Dictionary = {}
var _effects: Array = []
var _clock := 0.0
var _last_touch_msec := -1000
var _notice := ""
var _notice_time := 0.0
var _style_cache: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(760, 500)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	clip_contents = true
	set_process(true)
	resized.connect(_request_layout)


func bind(value: SpinDojoRules, screen: NativeGameScreen) -> void:
	engine = value
	game_screen = screen
	_pointers.clear()
	_effects.clear()
	_style_cache.clear()
	_request_layout()


func set_interactive(value: bool) -> void:
	interactive = value
	if not value:
		cancel_inputs()
	queue_redraw()


func cancel_inputs() -> void:
	for pointer_id in _pointers.keys():
		var pointer: Dictionary = _pointers[pointer_id]
		if str(pointer.get("kind", "")) == "attack":
			action_requested.emit({"type": "cancel", "seat": int(pointer.get("seat", 0))})
	_pointers.clear()
	queue_redraw()


func suspend_effects() -> void:
	cancel_inputs()
	_effects.clear()
	queue_redraw()


func flash_notice(text: String, seconds: float = 1.4) -> void:
	_notice = text
	_notice_time = maxf(0.2, seconds)
	queue_redraw()


func consume_events(events: Array) -> void:
	for raw in events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		var point := _world_to_pixel(Vector2(float(event.get("x", 0.5)), float(event.get("y", 0.5))))
		match str(event.get("type", "")):
			"swing":
				_push_effect("ring", point, _seat_color(int(event.get("seat", 0))), 0.28, 46.0)
			"windup":
				_push_effect("ring", point, Color("#ffe4a1"), 0.20, 28.0)
			"block":
				_push_effect("ring", point, Color("#9ed9f1"), 0.40, 48.0)
				flash_notice("正面格挡成功", 0.65)
			"hit":
				_push_effect("burst", point, Color("#ffd45c"), 0.42, 24.0 + float(event.get("strength", 0.5)) * 22.0)
				_push_effect("ring", point, Color.WHITE, 0.34, 36.0)
			"break":
				_push_effect("burst", point, Color("#b38bd3"), 0.62, 48.0)
			"complete":
				_push_effect("burst", Vector2(size.x * 0.5, size.y * 0.42), Color("#ffe27b"), 0.9, 80.0)
			"round_start":
				flash_notice("旋刃已磨亮，开始！")


func _request_layout() -> void:
	_layout()
	queue_redraw()


func _layout() -> void:
	if size.x < 2.0 or size.y < 2.0:
		return
	var available := Rect2(22, 22, size.x - 44, maxf(160, size.y - 126))
	var extent := minf(available.size.x, available.size.y) * 0.92
	_arena_rect = Rect2(
		available.position + (available.size - Vector2(extent, extent)) * 0.5,
		Vector2(extent, extent)
	)
	_attack_buttons.clear()
	_guard_buttons.clear()
	var count := 1 if engine.players_count() == 1 else engine.players_count() if engine != null else 1
	for seat in count:
		var x_ratio := 0.42 if count == 1 else (0.28 if seat == 0 else 0.72)
		var center := Vector2(_arena_rect.position.x + _arena_rect.size.x * x_ratio, _arena_rect.end.y + 43.0)
		_attack_buttons.append({
			"seat": seat,
			"rect": Rect2(center - Vector2(34, 34), Vector2(68, 68)),
			"color": _seat_color(seat),
		})
		var guard_center := center + Vector2(-94 if count == 1 else (-84 if seat == 0 else 84), 0)
		_guard_buttons.append({"seat": seat, "rect": Rect2(guard_center - Vector2(29, 29), Vector2(58, 58)), "color": _seat_color(seat)})


func _process(delta: float) -> void:
	if _parent_paused():
		return
	_clock += delta
	_notice_time = maxf(0.0, _notice_time - delta)
	for index in range(_effects.size() - 1, -1, -1):
		var effect: Dictionary = _effects[index]
		effect.age = float(effect.age) + delta
		if float(effect.age) >= float(effect.life):
			_effects.remove_at(index)
		else:
			_effects[index] = effect
	queue_redraw()


func _parent_paused() -> bool:
	var node := get_parent()
	while node != null:
		if node is NativeGameScreen:
			return node.paused
		node = node.get_parent()
	return false


func _blocked() -> bool:
	if engine == null or str(engine.state.get("phase", "")) != "playing":
		return true
	if game_screen != null and game_screen.is_input_blocked():
		return true
	return TabletopLayout.input_blocked(self)


func _draw() -> void:
	_draw_backdrop()
	if engine == null or engine.state.is_empty() or str(engine.state.get("phase", "")) == "empty":
		draw_string(
			PlaygroundUI.font(),
			Vector2(size.x * 0.5 - 150, size.y * 0.5),
			"旋转武场正在准备",
			HORIZONTAL_ALIGNMENT_CENTER,
			300,
			24,
			ArcadeArt.FOREGROUND
		)
		return
	_draw_dojo()
	_draw_dummies()
	_draw_fighters()
	_draw_controls()
	_draw_effects()
	_draw_notice()


func _draw_backdrop() -> void:
	ArcadeArt.draw_backdrop(self, "spin_dojo", Rect2(Vector2.ZERO, size), 0.08, Vector2(0.50, 0.50))
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.02, 0.02, 0.18))
	for index in 14:
		var x := fmod(float(index) * 107.0 + _clock * 4.0, size.x + 120.0) - 60.0
		var y := 54.0 + float(index % 4) * 54.0
		draw_circle(Vector2(x, y), 9.0 + float(index % 3) * 3.0, Color(Color("#fff6dc"), 0.35))


func _draw_dojo() -> void:
	var center := _arena_rect.get_center()
	var radius := _arena_rect.size.x * 0.5
	draw_circle(center + Vector2(0, 10), radius + 14.0, Color(0.16, 0.10, 0.08, 0.16))
	draw_circle(center, radius + 10.0, Color("#6c4267", 0.72))
	draw_circle(center, radius, Color("#d9b77d", 0.62))
	for ring_index in 4:
		draw_arc(center, radius * (0.26 + float(ring_index) * 0.17), 0, TAU, 72, Color(Color("#fff0c9"), 0.22), 2.0, true)
	draw_circle(center, radius * 0.11, Color("#8d5b4c", 0.76))
	draw_arc(center, radius - 7.0, 0, TAU, 80, Color("#f6e4bd"), 6.0, true)
	for marker in 8:
		var angle := TAU * float(marker) / 8.0
		var point := center + Vector2(cos(angle), sin(angle)) * (radius - 24.0)
		draw_line(point + Vector2(-7, 0), point + Vector2(7, 0), Color("#8f5b37"), 2.5, true)


func _draw_dummies() -> void:
	var dummies_value: Variant = engine.state.get("dummies", [])
	if not dummies_value is Array:
		return
	for raw in dummies_value:
		if not raw is Dictionary or int(raw.get("hp", 0)) <= 0:
			continue
		var dummy: Dictionary = raw
		var center := _world_to_pixel(Vector2(float(dummy.get("currentX", dummy.get("x", 0.5))), float(dummy.get("currentY", dummy.get("y", 0.5)))))
		var pulse := 0.96 + sin(_clock * 3.0 + float(dummy.get("phase", 0.0))) * 0.04
		draw_circle(center + Vector2(0, 7), 22.0, Color(0.2, 0.12, 0.08, 0.14))
		if ArcadeArt.draw_prop(self, "spin_dojo", "actor", Rect2(center - Vector2(30, 42) * pulse, Vector2(60, 84) * pulse)):
			var hp := int(dummy.get("hp", 0))
			for hp_index in maxi(0, int(dummy.get("maxHp", hp))):
				draw_circle(center + Vector2(-15 + hp_index * 15, 35), 4.0, Color("#f7d05b") if hp_index < hp else Color("#8f806e"))
			continue
		draw_style_box(_style(Color("#b77d4f"), 9, Color("#70462e"), 4), Rect2(center - Vector2(17, 26) * pulse, Vector2(34, 49) * pulse))
		draw_line(center + Vector2(-18, -4), center + Vector2(18, -4), Color("#f0c77e"), 5.0, true)
		draw_line(center + Vector2(0, -24), center + Vector2(0, 24), Color("#f0c77e"), 3.0, true)
		var hp := int(dummy.get("hp", 0))
		for hp_index in maxi(0, int(dummy.get("maxHp", hp))):
			draw_circle(center + Vector2(-15 + hp_index * 15, 35), 4.0, Color("#f7d05b") if hp_index < hp else Color("#8f806e"))


func _draw_fighters() -> void:
	var fighters_value: Variant = engine.state.get("fighters", [])
	if not fighters_value is Array:
		return
	for raw in fighters_value:
		if not raw is Dictionary:
			continue
		var fighter: Dictionary = raw
		var seat := int(fighter.get("seat", 0))
		var center := _world_to_pixel(Vector2(float(fighter.get("x", 0.5)), float(fighter.get("y", 0.5))))
		var tint := _seat_color(seat)
		var facing := Vector2(float(fighter.get("facingX", 0.0)), float(fighter.get("facingY", -1.0)))
		if facing.length_squared() <= 0.001:
			facing = Vector2.UP
		facing = facing.normalized()
		var swing := float(fighter.get("swing", 0.0))
		var charge := clampf(float(fighter.get("charge", 0.0)), 0.0, 1.0)
		var phase := str(fighter.get("attackPhase", "idle"))
		var strike_progress := clampf(float(fighter.get("attackElapsed", 0.0)) / 0.18, 0.0, 1.0)
		var attack_angle := float(fighter.get("attackAngle", facing.angle()))
		var blade_angle := attack_angle - 0.64 + strike_progress * 1.48 if phase == "active" else attack_angle - 0.18 if phase == "windup" else facing.angle() + sin(_clock * 4.0) * 0.06
		var blade_length := 37.0 + (float(fighter.get("swingStrength", 0.0)) * 26.0 if swing > 0.0 else charge * 12.0)
		var blade_start := center + Vector2(cos(blade_angle), sin(blade_angle)) * 14.0
		var blade_end := center + Vector2(cos(blade_angle), sin(blade_angle)) * blade_length
		draw_line(blade_start, blade_end, tint.darkened(0.32), 8.0, true)
		draw_line(blade_start, blade_end, Color("#fff4c8"), 3.0, true)
		draw_circle(center + Vector2(0, 7), 23.0, Color(0.18, 0.10, 0.08, 0.16))
		draw_circle(center, 21.0, tint)
		draw_arc(center, 21.0, 0, TAU, 30, Color("#fff8de"), 4.0, true)
		draw_circle(center + Vector2(-7, -9), 5.0, Color.WHITE)
		draw_circle(center + Vector2(7, -9), 5.0, Color.WHITE)
		draw_circle(center + Vector2(-7, -9), 2.2, PlaygroundUI.INK)
		draw_circle(center + Vector2(7, -9), 2.2, PlaygroundUI.INK)
		if bool(fighter.get("charging", false)):
			draw_arc(center, 28.0, -PI * 0.5, -PI * 0.5 + TAU * charge, 34, Color("#ffe36e"), 4.0, true)
		if bool(fighter.get("guarding", false)):
			var shield_angle := float(fighter.get("guardAngle", facing.angle()))
			draw_arc(center, 32.0, shield_angle - 0.9, shield_angle + 0.9, 26, Color("#b0e9ff"), 7.0, true)
		if phase == "windup":
			draw_arc(center, 37.0, attack_angle - 0.5, attack_angle + 0.5, 28, Color("#ffe5a0"), 3.0, true)
		if float(fighter.get("stun", 0.0)) > 0.0:
			draw_arc(center, 25.0, 0, TAU, 22, Color("#d6b9ed"), 3.0, true)
		var hp := int(fighter.get("hp", 0))
		var max_hp := maxi(1, int(engine.state.arena.maxHp))
		for hp_index in max_hp:
			draw_circle(center + Vector2(float(hp_index) * 13.0 - float(max_hp - 1) * 6.5, 28.0), 4.0, Color("#ffe57a") if hp_index < hp else Color("#a18e79"))


func _draw_controls() -> void:
	for raw in _guard_buttons:
		var entry: Dictionary = raw
		var seat := int(entry.seat)
		var rect: Rect2 = entry.rect
		var fighter: Dictionary = engine.state.fighters[seat]
		var tint: Color = entry.color
		var active := bool(fighter.get("guarding", false))
		draw_circle(rect.get_center(), rect.size.x * 0.5, tint.lightened(0.18) if active else Color("#d6d4c7"))
		draw_arc(rect.get_center(), 19, -PI * 0.9, -PI * 0.1, 24, Color("#fff9e4"), 5.0, true)
		draw_line(rect.get_center() + Vector2(-16, 0), rect.get_center() + Vector2(16, 0), Color("#fff9e4"), 4.0, true)
		draw_string(PlaygroundUI.font(), Vector2(rect.position.x - 8, rect.position.y + 18), "挡", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x + 16, 19, Color("#fff9e4"))
	for raw in _attack_buttons:
		var entry: Dictionary = raw
		var seat := int(entry.seat)
		var rect: Rect2 = entry.rect
		var tint: Color = entry.color
		var fighter: Dictionary = engine.state.fighters[seat]
		var active := bool(fighter.get("charging", false))
		var ready := float(fighter.get("cooldown", 0.0)) <= 0.0 and float(fighter.get("swing", 0.0)) <= 0.0
		draw_circle(rect.get_center() + Vector2(0, 4), rect.size.x * 0.5, Color(0.15, 0.10, 0.08, 0.16))
		draw_circle(rect.get_center(), rect.size.x * 0.5, tint if ready else PlaygroundUI.mix(tint, Color.WHITE, 0.58))
		if active:
			draw_arc(rect.get_center(), rect.size.x * 0.43, -PI * 0.5, -PI * 0.5 + TAU * float(fighter.charge), 30, Color("#fff0a0"), 5.0, true)
		draw_line(rect.get_center() + Vector2(-18, -17), rect.get_center() + Vector2(18, 1), Color("#fff2c3"), 4.0, true)
		draw_line(rect.get_center() + Vector2(18, -17), rect.get_center() + Vector2(-18, 1), Color("#fff2c3"), 4.0, true)
		draw_circle(rect.get_center() + Vector2(0, -8), 5.0, tint.darkened(0.3))
		draw_string(
			PlaygroundUI.font(),
			Vector2(rect.position.x, rect.position.y + 40),
			"旋",
			HORIZONTAL_ALIGNMENT_CENTER,
			rect.size.x,
			24,
			Color.WHITE
		)
		draw_string(
			PlaygroundUI.font(),
			Vector2(rect.position.x - 30, rect.position.y - 8),
			"玩家一" if seat == 0 else "玩家二",
			HORIZONTAL_ALIGNMENT_CENTER,
			rect.size.x + 60,
			15,
			tint
		)


func _draw_effects() -> void:
	for raw in _effects:
		var effect: Dictionary = raw
		var ratio := clampf(float(effect.age) / maxf(0.01, float(effect.life)), 0.0, 1.0)
		var point: Vector2 = effect.position
		var tint: Color = effect.color
		if str(effect.kind) == "ring":
			draw_arc(point, float(effect.size) * (0.32 + ratio * 0.95), 0, TAU, 38, Color(tint, 1.0 - ratio), 3.0, true)
		else:
			for index in 12:
				var angle := TAU * float(index) / 12.0 + float(index % 2) * 0.2
				var radius := float(effect.size) * (0.18 + ratio * 0.82)
				draw_circle(point + Vector2(cos(angle), sin(angle)) * radius, 4.0 * (1.0 - ratio), Color(tint, 1.0 - ratio))


func _draw_notice() -> void:
	if _notice_time <= 0.0 or _notice.is_empty():
		return
	var alpha := clampf(_notice_time / 0.35, 0.0, 1.0)
	var rect := Rect2(Vector2(size.x * 0.5 - 190, _arena_rect.end.y - 60), Vector2(380, 46))
	draw_style_box(_style(Color(0.15, 0.10, 0.16, 0.84 * alpha), 18, Color.TRANSPARENT, 0), rect)
	draw_string(
		PlaygroundUI.font(),
		rect.position + Vector2(16, 30),
		_notice,
		HORIZONTAL_ALIGNMENT_CENTER,
		rect.size.x - 32,
		19,
		Color(1, 0.94, 0.78, alpha)
	)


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
		accept_event()
		if event.pressed:
			_pointer_down(event.index, event.position)
		else:
			_pointer_up(event.index)
	elif event is InputEventScreenDrag:
		_last_touch_msec = Time.get_ticks_msec()
		if _pointers.has(event.index):
			_pointer_move(event.index, event.position)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		accept_event()
		if event.pressed:
			_pointer_down(-1, event.position)
		else:
			_pointer_up(-1)
	elif event is InputEventMouseMotion and _pointers.has(-1):
		if Time.get_ticks_msec() - _last_touch_msec >= 500:
			_pointer_move(-1, event.position)
		accept_event()


func _pointer_down(identifier: int, position: Vector2) -> void:
	for raw in _guard_buttons:
		var entry: Dictionary = raw
		if (entry.get("rect", Rect2()) as Rect2).grow(8.0).has_point(position):
			var seat := int(entry.get("seat", 0))
			_pointers[identifier] = {"kind": "guard", "seat": seat, "position": position}
			action_requested.emit({"type": "guard", "seat": seat, "active": true})
			return
	for raw in _attack_buttons:
		var entry: Dictionary = raw
		var rect: Rect2 = entry.get("rect", Rect2())
		if rect.grow(8.0).has_point(position):
			var seat := int(entry.get("seat", 0))
			_pointers[identifier] = {"kind": "attack", "seat": seat, "position": position}
			action_requested.emit({"type": "charge", "seat": seat})
			return
	if not _arena_rect.has_point(position):
		return
	var seat := 0
	if engine.players_count() == 2:
		seat = 0 if position.x < _arena_rect.get_center().x else 1
	for raw in _pointers.values():
		if raw is Dictionary and int(raw.get("seat", -1)) == seat and str(raw.get("kind", "")) == "move":
			return
	_pointers[identifier] = {"kind": "move", "seat": seat, "position": position}
	_emit_steer(seat, position)


func _pointer_move(identifier: int, position: Vector2) -> void:
	if not _pointers.has(identifier):
		return
	var pointer: Dictionary = _pointers[identifier]
	if str(pointer.get("kind", "")) != "move":
		return
	pointer.position = position
	_pointers[identifier] = pointer
	_emit_steer(int(pointer.seat), position)


func _pointer_up(identifier: int) -> void:
	if not _pointers.has(identifier):
		return
	var pointer: Dictionary = _pointers[identifier]
	_pointers.erase(identifier)
	if str(pointer.get("kind", "")) == "attack":
		action_requested.emit({"type": "release", "seat": int(pointer.get("seat", 0))})
	elif str(pointer.get("kind", "")) == "guard":
		action_requested.emit({"type": "guard", "seat": int(pointer.get("seat", 0)), "active": false})


func _emit_steer(seat: int, position: Vector2) -> void:
	var world := _pixel_to_world(position)
	action_requested.emit({"type": "steer", "seat": seat, "x": world.x, "y": world.y})


func _world_to_pixel(world: Vector2) -> Vector2:
	return _arena_rect.position + world * _arena_rect.size


func _pixel_to_world(pixel: Vector2) -> Vector2:
	var normalized := (pixel - _arena_rect.position) / _arena_rect.size
	var offset := normalized - Vector2(0.5, 0.5)
	if offset.length() > 0.5:
		offset = offset.normalized() * 0.5
	normalized = Vector2(0.5, 0.5) + offset
	return Vector2(clampf(normalized.x, 0.07, 0.93), clampf(normalized.y, 0.07, 0.93))


func _seat_color(seat: int) -> Color:
	var players_value: Variant = engine.state.get("players", []) if engine != null else []
	if players_value is Array and seat >= 0 and seat < players_value.size():
		return PlaygroundUI.color(str(players_value[seat].get("color", "#8b5bb3")))
	return Color("#8b5bb3") if seat == 0 else Color("#d18a39")


func _push_effect(kind: String, point: Vector2, color: Color, life: float, effect_size: float) -> void:
	_effects.append({"kind": kind, "position": point, "color": color, "life": life, "age": 0.0, "size": effect_size})
	while _effects.size() > MAX_EFFECTS:
		_effects.pop_front()


func _style(fill: Color, radius: int, border: Color, width: int) -> StyleBoxFlat:
	var key := "%s|%s|%s|%s" % [fill, radius, border, width]
	if _style_cache.has(key):
		return _style_cache[key]
	var value := PlaygroundUI.style(fill, radius, border, width)
	_style_cache[key] = value
	return value
