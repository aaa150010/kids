class_name BrawlBoxField
extends Control

signal action_requested(action: Dictionary)

const MAX_EFFECTS := 64

var engine: BrawlBoxRules
var game_screen: NativeGameScreen
var accent := Color("#6f8e4e")
var interactive := true

var _world_rect := Rect2()
var _buttons: Array = []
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


func bind(value: BrawlBoxRules, screen: NativeGameScreen) -> void:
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
	for raw in _pointers.values():
		if raw is Dictionary and int(raw.get("seat", 0)) < engine.players_count():
			action_requested.emit({"type": "move", "seat": int(raw.seat), "axis": 0.0})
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
			"jump":
				_push_effect("dust", point + Vector2(0, 22), _seat_color(int(event.get("seat", 0))), 0.32, 24.0)
			"hit":
				_push_effect("burst", point, Color("#ffe36c"), 0.38, 28.0)
				_push_effect("ring", point, Color.WHITE, 0.3, 34.0)
			"break":
				_push_effect("burst", point, Color("#bf8952"), 0.58, 46.0)
			"hurt":
				_push_effect("burst", point, Color("#db695a"), 0.52, 34.0)
				flash_notice("纸箱小人被撞到了")
			"fall":
				_push_effect("dust", point, Color("#cfb18a"), 0.52, 42.0)
			"wave_clear":
				flash_notice("这一波守住啦，准备下一波")
			"windup", "enemy_windup":
				_push_effect("ring", point, Color("#ffe0a0"), 0.20, 32.0)
			"shield":
				flash_notice("护盾挡住了这次拍击")
			"pickup":
				flash_notice("弹力护盾准备好啦" if str(event.get("kind", "")) == "shield" else "强力胶带：击飞更远")
			"wave_start":
				flash_notice("第 %s 波纸箱怪" % int(event.get("wave", 1)))
			"complete":
				_push_effect("burst", Vector2(size.x * 0.5, size.y * 0.38), Color("#ffe36c"), 0.9, 82.0)


func _request_layout() -> void:
	_layout()
	queue_redraw()


func _layout() -> void:
	if size.x < 2.0 or size.y < 2.0:
		return
	_world_rect = Rect2(20.0, 20.0, size.x - 40.0, maxf(220.0, size.y - 150.0))
	_buttons.clear()
	var count := engine.players_count() if engine != null else 1
	var control_height := 58.0
	var gap := 9.0
	var button_width := clampf((size.x / float(count) - 42.0 - gap * 3.0) / 4.0, 52.0, 76.0)
	for seat in count:
		var section_left := float(seat) * size.x / float(count)
		var section_width := size.x / float(count)
		var total_width := button_width * 4.0 + gap * 3.0
		var start_x := section_left + (section_width - total_width) * 0.5
		var y := size.y - control_height - 13.0
		for action_index in ["left", "right", "jump", "attack"]:
			var index := _buttons.size() % 4
			_buttons.append({
				"seat": seat,
				"action": action_index,
				"rect": Rect2(start_x + float(index) * (button_width + gap), y, button_width, control_height),
				"color": _seat_color(seat),
			})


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
	ArcadeArt.draw_backdrop(self, "brawl_box", Rect2(Vector2.ZERO, size), 0.06, Vector2(0.50, 0.48))
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.06, 0.04, 0.02, 0.10))
	_draw_sky()
	if engine == null or engine.state.is_empty() or str(engine.state.get("phase", "")) == "empty":
		draw_string(
			PlaygroundUI.font(),
			Vector2(size.x * 0.5 - 170, size.y * 0.5),
			"纸箱擂台正在准备",
			HORIZONTAL_ALIGNMENT_CENTER,
			340,
			24,
		ArcadeArt.FOREGROUND
		)
		return
	_draw_world()
	_draw_platforms()
	_draw_enemies()
	_draw_fighters()
	_draw_controls()
	_draw_effects()
	_draw_notice()


func _draw_sky() -> void:
	for index in 12:
		var y := _world_rect.position.y + _world_rect.size.y * float(index) / 11.0
		draw_rect(
			Rect2(_world_rect.position.x, y, _world_rect.size.x, _world_rect.size.y / 11.0 + 1.0),
			Color(0.18, 0.16, 0.11, 0.06)
		)
	var sun := Vector2(_world_rect.end.x - 82, _world_rect.position.y + 72)
	draw_circle(sun, 42.0, Color("#ffe27b", 0.20))
	draw_circle(sun, 31.0, Color("#fff5bd", 0.22))
	for index in 7:
		var x := fmod(float(index) * 173.0 + _clock * 5.0, _world_rect.size.x + 140.0) + _world_rect.position.x - 70.0
		draw_circle(Vector2(x, _world_rect.position.y + 60.0 + float(index % 3) * 46.0), 22.0 + float(index % 2) * 8.0, Color(1, 1, 1, 0.28))


func _draw_world() -> void:
	draw_style_box(_style(Color(0.10, 0.08, 0.04, 0.38), 14, Color(accent, 0.44), 4), _world_rect)
	var stage := _world_rect.grow(-12.0)
	draw_style_box(_style(Color(0.04, 0.05, 0.03, 0.20), 12, Color(0.58, 0.48, 0.28, 0.42), 2), stage)
	for index in 9:
		var x := stage.position.x + 30.0 + fmod(float(index) * 139.0, maxf(40.0, stage.size.x - 60.0))
		var y := stage.position.y + 40.0 + float(index % 4) * 79.0
		_draw_leaf(Vector2(x, y), 12.0 + float(index % 3) * 3.0, Color(Color("#7aa36b"), 0.32))


func _draw_platforms() -> void:
	var platforms_value: Variant = engine.state.get("platforms", [])
	if not platforms_value is Array:
		return
	for raw in platforms_value:
		if not raw is Dictionary:
			continue
		var platform: Dictionary = raw
		var rect := Rect2(
			_world_to_pixel(Vector2(float(platform.x), float(platform.y))),
			Vector2(float(platform.w) * _world_rect.size.x, float(platform.h) * _world_rect.size.y)
		)
		draw_style_box(_style(Color("#8c6545"), 12, Color("#5c3d2a"), 3), Rect2(rect.position + Vector2(0, 5), rect.size))
		draw_style_box(_style(Color("#c89b62"), 12, Color("#795039"), 2), rect)
		var board_width := rect.size.x / 6.0
		for board in 6:
			draw_line(
				Vector2(rect.position.x + board_width * float(board), rect.position.y + 3),
				Vector2(rect.position.x + board_width * float(board), rect.end.y - 3),
				Color("#9e7449"),
				1.2,
				true
			)


func _draw_enemies() -> void:
	var enemies_value: Variant = engine.state.get("enemies", [])
	if not enemies_value is Array:
		return
	for raw in enemies_value:
		if not raw is Dictionary or int(raw.get("hp", 0)) <= 0:
			continue
		var enemy: Dictionary = raw
		var center := _world_to_pixel(Vector2(float(enemy.x), float(enemy.y))) + Vector2(0, -25)
		var hit_flash := clampf(float(enemy.get("hitFlash", 0.0)) / 0.24, 0.0, 1.0)
		var tint := Color("#bd8953").lerp(Color.WHITE, hit_flash)
		draw_style_box(_style(Color(0.20, 0.13, 0.08, 0.16), 9, Color.TRANSPARENT, 0), Rect2(center + Vector2(-26, 24), Vector2(52, 16)))
		draw_style_box(_style(tint, 10, Color("#67452f"), 3), Rect2(center - Vector2(23, 27), Vector2(46, 54)))
		draw_line(center + Vector2(-18, -4), center + Vector2(18, -4), Color("#e7c78d"), 3.0, true)
		draw_line(center + Vector2(0, -24), center + Vector2(0, 24), Color("#e7c78d"), 2.0, true)
		draw_circle(center + Vector2(-9, -14), 4, PlaygroundUI.INK)
		draw_circle(center + Vector2(9, -14), 4, PlaygroundUI.INK)
		var hp := int(enemy.get("hp", 0))
		var max_hp := maxi(1, int(enemy.get("maxHp", hp)))
		for hp_index in max_hp:
			draw_circle(center + Vector2(-float(max_hp - 1) * 5.0 + float(hp_index) * 10.0, 34), 3.4, Color("#ffe46f") if hp_index < hp else Color("#8b806f"))
		if str(enemy.get("attackPhase", "idle")) == "windup":
			draw_arc(center, 39.0, -PI * 0.5, PI * 0.5, 22, Color("#ffe1a1"), 5.0, true)
		draw_string(PlaygroundUI.font(), center + Vector2(-30, -37), "%d%%" % int(enemy.get("damage", 0.0)), HORIZONTAL_ALIGNMENT_CENTER, 60, 14, Color("#fff0c7"))


func _draw_fighters() -> void:
	var fighters_value: Variant = engine.state.get("fighters", [])
	if not fighters_value is Array:
		return
	for raw in fighters_value:
		if not raw is Dictionary:
			continue
		var fighter: Dictionary = raw
		var seat := int(fighter.get("seat", 0))
		var center := _world_to_pixel(Vector2(float(fighter.get("x", 0.5)), float(fighter.get("y", 0.8)))) + Vector2(0, -27)
		var tint := _seat_color(seat)
		if float(fighter.get("invulnerable", 0.0)) > 0.0 and fmod(_clock * 12.0, 2.0) < 0.8:
			tint.a = 0.45
		var attack_flash := float(fighter.get("attackFlash", 0.0))
		if str(fighter.get("attackPhase", "idle")) == "windup":
			draw_arc(center, 35.0, -PI * 0.7, PI * 0.3, 24, Color("#fff0a6"), 4.0, true)
		if attack_flash > 0.0:
			draw_circle(center + Vector2(32 if seat == 0 else -32, 0), 26.0 + attack_flash * 30.0, Color(Color("#fff0a2"), 0.22))
			draw_line(center + Vector2(16, 0), center + Vector2(48, 0), Color(Color("#ffdf6f"), 0.8), 6.0, true)
		draw_circle(center + Vector2(0, 28), 24.0, Color(0.18, 0.12, 0.08, 0.16))
		if ArcadeArt.draw_prop(self, "brawl_box", "actor", Rect2(center - Vector2(34, 52), Vector2(68, 82)), tint.lightened(0.24), seat == 1):
			var hearts := int(fighter.get("hearts", 0))
			for heart_index in 3:
				draw_circle(center + Vector2(float(heart_index - 1) * 12.0, 38), 4.5, Color("#e96c5e") if heart_index < hearts else Color("#bcae9b"))
				_draw_fighter_status(center, fighter)
				continue
		draw_style_box(_style(tint, 14, Color("#fff7d7"), 4), Rect2(center - Vector2(22, 27), Vector2(44, 54)))
		draw_rect(Rect2(center - Vector2(15, 19), Vector2(30, 15)), PlaygroundUI.mix(tint, Color.WHITE, 0.32), true)
		draw_circle(center + Vector2(-9, -8), 4.0, PlaygroundUI.INK)
		draw_circle(center + Vector2(9, -8), 4.0, PlaygroundUI.INK)
		draw_arc(center + Vector2(0, 5), 8.0, 0.2, PI - 0.2, 16, PlaygroundUI.INK, 2.0, true)
		var hearts := int(fighter.get("hearts", 0))
		for heart_index in 3:
			draw_circle(center + Vector2(float(heart_index - 1) * 12.0, 38), 4.5, Color("#e96c5e") if heart_index < hearts else Color("#bcae9b"))
		_draw_fighter_status(center, fighter)


func _draw_fighter_status(center: Vector2, fighter: Dictionary) -> void:
	draw_string(PlaygroundUI.font(), center + Vector2(-34, -48), "击飞 %d%%" % int(fighter.get("damage", 0.0)), HORIZONTAL_ALIGNMENT_CENTER, 68, 14, Color("#fff0c7"))
	if float(fighter.get("shieldTime", 0.0)) > 0.0:
		draw_arc(center, 42.0, 0, TAU, 32, Color("#9dd9ec"), 4.0, true)
	if float(fighter.get("powerTime", 0.0)) > 0.0:
		draw_line(center + Vector2(-24, 30), center + Vector2(24, 30), Color("#ffcf5e"), 4.0, true)


func _draw_controls() -> void:
	for raw in engine.state.get("pickups", []):
		if not raw is Dictionary or bool(raw.get("taken", false)):
			continue
		var point := _world_to_pixel(Vector2(float(raw.x), float(raw.y))) - Vector2(0, 24)
		draw_circle(point, 20.0, Color("#9dd9ec") if str(raw.kind) == "shield" else Color("#f3c15b"))
		draw_arc(point, 15.0, 0, TAU, 24, Color("#fff9de"), 3.0, true)
	for raw in _buttons:
		var entry: Dictionary = raw
		var rect: Rect2 = entry.rect
		var action := str(entry.action)
		var tint: Color = entry.color
		var held := _button_held(int(entry.seat), action)
		var fill := PlaygroundUI.mix(tint, Color.WHITE, 0.56 if held else 0.80)
		draw_style_box(_style(Color(0.16, 0.11, 0.08, 0.13), 16, Color.TRANSPARENT, 0), Rect2(rect.position + Vector2(0, 4), rect.size))
		draw_style_box(_style(fill, 16, tint, 3), rect)
		_draw_control_icon(action, rect.get_center(), tint.darkened(0.18))
	for seat in engine.players_count():
		var x := size.x / float(engine.players_count()) * (float(seat) + 0.5)
		draw_string(
			PlaygroundUI.font(),
			Vector2(x - 100, size.y - 82),
			"玩家一" if seat == 0 else "玩家二",
			HORIZONTAL_ALIGNMENT_CENTER,
			200,
			15,
			_seat_color(seat)
		)


func _draw_effects() -> void:
	for raw in _effects:
		var effect: Dictionary = raw
		var ratio := clampf(float(effect.age) / maxf(0.01, float(effect.life)), 0.0, 1.0)
		var point: Vector2 = effect.position
		var tint: Color = effect.color
		if str(effect.kind) == "ring":
			draw_arc(point, float(effect.size) * (0.3 + ratio), 0, TAU, 34, Color(tint, 1.0 - ratio), 3.0, true)
		elif str(effect.kind) == "dust":
			for index in 7:
				var angle := TAU * float(index) / 7.0
				var radius := float(effect.size) * ratio
				draw_circle(point + Vector2(cos(angle), sin(angle)) * radius, 4.0 * (1.0 - ratio), Color(tint, 1.0 - ratio))
		else:
			for index in 11:
				var angle := TAU * float(index) / 11.0 + float(index % 2) * 0.2
				var radius := float(effect.size) * (0.18 + ratio * 0.82)
				draw_circle(point + Vector2(cos(angle), sin(angle)) * radius, 4.2 * (1.0 - ratio), Color(tint, 1.0 - ratio))


func _draw_notice() -> void:
	if _notice_time <= 0.0 or _notice.is_empty():
		return
	var alpha := clampf(_notice_time / 0.35, 0.0, 1.0)
	var rect := Rect2(Vector2(size.x * 0.5 - 240, _world_rect.end.y - 62), Vector2(480, 46))
	draw_style_box(_style(Color(0.14, 0.13, 0.08, 0.84 * alpha), 18, Color.TRANSPARENT, 0), rect)
	draw_string(
		PlaygroundUI.font(),
		rect.position + Vector2(16, 30),
		_notice,
		HORIZONTAL_ALIGNMENT_CENTER,
		rect.size.x - 32,
		19,
		Color(1, 0.95, 0.76, alpha)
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
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		accept_event()
		if event.pressed:
			_pointer_down(-1, event.position)
		else:
			_pointer_up(-1)


func _pointer_down(identifier: int, position: Vector2) -> void:
	for raw in _buttons:
		var entry: Dictionary = raw
		var rect: Rect2 = entry.rect
		if not rect.grow(6.0).has_point(position):
			continue
		var seat := int(entry.seat)
		var action := str(entry.action)
		if action in ["jump", "attack"]:
			action_requested.emit({"type": action, "seat": seat})
			return
		_pointers[identifier] = {"seat": seat, "action": action, "position": position}
		_emit_axis(seat)
		return


func _pointer_up(identifier: int) -> void:
	if not _pointers.has(identifier):
		return
	var pointer: Dictionary = _pointers[identifier]
	_pointers.erase(identifier)
	_emit_axis(int(pointer.get("seat", 0)))


func _button_held(seat: int, action: String) -> bool:
	for raw in _pointers.values():
		if raw is Dictionary and int(raw.get("seat", -1)) == seat and str(raw.get("action", "")) == action:
			return true
	return false


func _emit_axis(seat: int) -> void:
	var axis := 0.0
	if _button_held(seat, "left"):
		axis -= 1.0
	if _button_held(seat, "right"):
		axis += 1.0
	action_requested.emit({"type": "move", "seat": seat, "axis": axis})


func _world_to_pixel(world: Vector2) -> Vector2:
	return _world_rect.position + Vector2(world.x * _world_rect.size.x, world.y * _world_rect.size.y)


func _seat_color(seat: int) -> Color:
	var players_value: Variant = engine.state.get("players", []) if engine != null else []
	if players_value is Array and seat >= 0 and seat < players_value.size():
		return PlaygroundUI.color(str(players_value[seat].get("color", "#6f8e4e")))
	return Color("#6f8e4e") if seat == 0 else Color("#d47b3e")


func _push_effect(kind: String, point: Vector2, color: Color, life: float, effect_size: float) -> void:
	_effects.append({"kind": kind, "position": point, "color": color, "life": life, "age": 0.0, "size": effect_size})
	while _effects.size() > MAX_EFFECTS:
		_effects.pop_front()


func _draw_leaf(center: Vector2, radius: float, color: Color) -> void:
	draw_set_transform(center, -0.5, Vector2(1.0, 0.62))
	draw_circle(Vector2.ZERO, radius, color)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_control_icon(action: String, center: Vector2, tint: Color) -> void:
	match action:
		"left", "right":
			var direction := -1.0 if action == "left" else 1.0
			draw_line(center + Vector2(-direction * 9, 0), center + Vector2(direction * 12, 0), tint, 6.0, true)
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(direction * 19, 0),
				center + Vector2(direction * 7, -10),
				center + Vector2(direction * 7, 10),
			]), tint)
		"jump":
			draw_line(center + Vector2(0, 13), center + Vector2(0, -12), tint, 6.0, true)
			draw_line(center + Vector2(-12, 0), center + Vector2(0, -13), tint, 6.0, true)
			draw_line(center + Vector2(12, 0), center + Vector2(0, -13), tint, 6.0, true)
			draw_line(center + Vector2(-15, 15), center + Vector2(15, 15), Color(tint, 0.55), 3.0, true)
		"attack":
			_draw_star(center, 16.0, tint, Color("#fff7d7"), _clock * 0.2)


func _draw_star(center: Vector2, radius: float, fill: Color, outline: Color, rotation: float) -> void:
	var points := PackedVector2Array()
	for index in 10:
		var angle := rotation - PI * 0.5 + TAU * float(index) / 10.0
		var length := radius if index % 2 == 0 else radius * 0.45
		points.append(center + Vector2(cos(angle), sin(angle)) * length)
	draw_colored_polygon(points, fill)
	var border := points.duplicate()
	border.append(points[0])
	draw_polyline(border, outline, 1.5, true)


func _style(fill: Color, radius: int, border: Color, width: int) -> StyleBoxFlat:
	var key := "%s|%s|%s|%s" % [fill, radius, border, width]
	if _style_cache.has(key):
		return _style_cache[key]
	var value := PlaygroundUI.style(fill, radius, border, width)
	_style_cache[key] = value
	return value
