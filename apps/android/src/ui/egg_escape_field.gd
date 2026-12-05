class_name EggEscapeField
extends Control

signal action_requested(action: Dictionary)

const TOUCH_MIN := 52.0
const MAX_EFFECTS := 28

var engine: EggEscapeRules
var accent := Color("#b8862f")
var soft := Color("#f5ead0")
var interactive := true
var _world := Rect2()
var _controls := Rect2()
var _button_rects: Dictionary = {}
var _pointers: Dictionary = {}
var _last_touch_msec := -1000
var _clock := 0.0
var _effects: Array = []
var _effect_cursor := 0


func _ready() -> void:
	custom_minimum_size = Vector2(760, 500)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	resized.connect(_layout)
	_layout()
	for index in MAX_EFFECTS:
		_effects.append({"active": false, "kind": "", "position": Vector2.ZERO, "age": 0.0, "life": 0.5, "color": accent})


func bind(value: EggEscapeRules) -> void:
	engine = value
	_pointers.clear()
	_effects.clear()
	for index in MAX_EFFECTS:
		_effects.append({"active": false, "kind": "", "position": Vector2.ZERO, "age": 0.0, "life": 0.5, "color": accent})
	_layout()
	queue_redraw()


func set_interaction_enabled(value: bool) -> void:
	interactive = value
	if not value:
		cancel_gesture()


func cancel_gesture() -> void:
	if engine != null and not engine.state.is_empty():
		action_requested.emit({"type": "axis", "axis": 0.0})
		action_requested.emit({"type":"jump_release"})
	_pointers.clear()


func consume_events(events: Array) -> void:
	for raw in events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		var kind := str(event.get("type", ""))
		var at := _world_position(float(event.get("x", 0.5)), float(event.get("y", 0.5)))
		match kind:
			"jump":
				_add_effect(kind, at, 0.35, Color("#e4b74b"))
				SfxMap.play(&"jump")
			"spring":
				_add_effect(kind, at, 0.52, Color("#69a36a"))
				SfxMap.play(&"success")
			"coin":
				_add_effect(kind, at, 0.46, Color("#f1ca4f"))
				SfxMap.play(&"select")
			"drop":
				_add_effect(kind, at, 0.62, Color("#d76b5d"))
				SfxMap.play(&"error")
			"room":
				_add_effect(kind, at, 0.8, Color("#69a36a"))
				SfxMap.play(&"win")
			"land", "bump":
				_add_effect(kind, at, 0.24, Color("#c6b480"))
			"switch":
				_add_effect(kind, at, 0.58, Color("#e0c060"))
				SfxMap.play(&"confirm")
	queue_redraw()


func _process(delta: float) -> void:
	if _blocked():
		return
	_clock += delta
	var active := false
	for effect in _effects:
		if not bool(effect.get("active", false)):
			continue
		effect.age = float(effect.get("age", 0.0)) + delta
		if float(effect.age) >= float(effect.get("life", 0.5)):
			effect.active = false
		else:
			active = true
	if active:
		queue_redraw()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		cancel_gesture()


func _layout() -> void:
	_button_rects.clear()
	var control_height := clampf(size.y * 0.19, 130.0, 176.0)
	_world = Rect2(14, 12, maxf(320.0, size.x - 28.0), maxf(260.0, size.y - control_height - 28.0))
	_controls = Rect2(14, _world.end.y + 8.0, maxf(320.0, size.x - 28.0), control_height - 8.0)
	var button := clampf(minf(_controls.size.x * 0.16, _controls.size.y * 0.56), TOUCH_MIN, 88.0)
	var center_y := _controls.position.y + (_controls.size.y - button) * 0.52
	_button_rects["left"] = Rect2(Vector2(_controls.position.x + 18.0, center_y), Vector2(button, button))
	_button_rects["right"] = Rect2(Vector2(_controls.position.x + 30.0 + button, center_y), Vector2(button, button))
	_button_rects["jump"] = Rect2(Vector2(_controls.end.x - button - 18.0, center_y), Vector2(button, button))
	_button_rects["interact"] = Rect2(Vector2(_controls.end.x - button * 2.0 - 30.0, center_y), Vector2(button, button))
	queue_redraw()


func _draw() -> void:
	if engine == null or engine.state.is_empty():
		return
	ArcadeArt.draw_backdrop(self, "egg_escape", Rect2(Vector2.ZERO, size), 0.12, Vector2(0.50, 0.52))
	draw_style_box(PlaygroundUI.style(Color(0.03, 0.05, 0.04, 0.20), 14, Color(accent, 0.46), 2), Rect2(Vector2.ZERO, size))
	_draw_world()
	_draw_controls()
	_draw_effects()


func _draw_world() -> void:
	draw_style_box(PlaygroundUI.style(Color(0.03, 0.05, 0.04, 0.42), 16, Color(accent, 0.46), 3), _world)
	var inner := _world.grow(-12.0)
	for index in 10:
		var cloud := Vector2(inner.position.x + fmod(float(index) * 0.223, 1.0) * inner.size.x, inner.position.y + fmod(float(index) * 0.177, 1.0) * inner.size.y * 0.74)
		draw_circle(cloud, 24.0 + float(index % 3) * 7.0, Color(accent.lightened(0.70), 0.20))
	var level: Dictionary = engine.state.get("level", {})
	for raw in level.get("platforms", []):
		if raw is Dictionary:
			var rect := _normalized_rect(raw)
			draw_style_box(PlaygroundUI.style(Color("#4d493b"), 6, Color("#b6a872"), 2), rect)
			draw_rect(Rect2(rect.position + Vector2(4, 3), Vector2(maxf(1.0, rect.size.x - 8), 3)), Color("#e2c674", 0.42))
	for raw in _gear_platforms():
		if raw is Dictionary:
			var rect := _normalized_rect(raw)
			draw_style_box(PlaygroundUI.style(Color("#b78b43"), 9, Color("#70522d"), 2), rect)
			var center := rect.get_center()
			draw_arc(center, minf(rect.size.x, rect.size.y) * 0.34, _clock * 2.0, _clock * 2.0 + PI * 1.5, 20, Color("#f3d376"), 2.0, true)
	for raw in level.get("springs", []):
		if raw is Dictionary:
			var spring: Dictionary = raw
			var at := _world_position(float(spring.get("x", 0.0)), float(spring.get("y", 0.0)))
			for index in 4:
				var y := at.y - 3.0 + index * 5.0
				draw_line(Vector2(at.x - 11, y), Vector2(at.x + 11, y + 2), Color("#5d9e63"), 3.0, true)
			draw_line(Vector2(at.x - 14, at.y + 18), Vector2(at.x + 14, at.y + 18), Color("#427c4b"), 4.0, true)
	for raw in level.get("hazards", []):
		if raw is Dictionary:
			var rect := _normalized_rect(raw)
			draw_style_box(PlaygroundUI.style(Color("#d87361", 0.76), 8, Color("#a94e40"), 2), rect)
			for spike in 4:
				var x := rect.position.x + rect.size.x * (0.15 + spike * 0.23)
				draw_colored_polygon(PackedVector2Array([
					Vector2(x - 5, rect.end.y),
					Vector2(x, rect.position.y + 2),
					Vector2(x + 5, rect.end.y),
				]), Color("#fff0dc", 0.80))
	for raw in engine.state.get("coinsRuntime", []):
		if not raw is Dictionary or bool(raw.get("taken", false)):
			continue
		var coin: Dictionary = raw
		var at := _world_position(float(coin.get("x", 0.5)), float(coin.get("y", 0.5)))
		draw_circle(at + Vector2(0, sin(_clock * 4.0 + at.x) * 2.0), 10.0, Color("#f0c74d"))
		draw_circle(at + Vector2(0, sin(_clock * 4.0 + at.x) * 2.0), 5.0, Color("#fff0a2"))
	var exit_value: Variant = level.get("exit", [0.9, 0.3])
	var exit_point: Array = exit_value if exit_value is Array else [0.9, 0.3]
	var exit_at := _world_position(float(exit_point[0]), float(exit_point[1]))
	draw_style_box(PlaygroundUI.style(Color("#8dbf71"), 12, Color("#4f7d43"), 3), Rect2(exit_at - Vector2(22, 30), Vector2(44, 52)))
	draw_circle(exit_at + Vector2(11, 3), 3.0, Color("#fff2c8"))
	for raw in level.get("gates", []):
		if not raw is Dictionary or bool(engine.state.get("gatesOpen", {}).get(str(raw.get("id", "")), false)):
			continue
		var gate_rect := _normalized_rect(raw)
		draw_style_box(PlaygroundUI.style(Color("#6e725e"), 5, Color("#e2cf85"), 2), gate_rect)
		for index in 3:
			var x := gate_rect.position.x + gate_rect.size.x * float(index + 1) / 4.0
			draw_line(Vector2(x, gate_rect.position.y + 4), Vector2(x, gate_rect.end.y - 4), Color("#d4bd70"), 3.0, true)
	for raw in level.get("switches", []):
		if not raw is Dictionary:
			continue
		var at := _world_position(float(raw.get("x", 0.0)), float(raw.get("y", 0.8)))
		var enabled := bool(engine.state.get("switches", {}).get(str(raw.get("id", "")), false))
		draw_rect(Rect2(at - Vector2(14, 3), Vector2(28, 6)), Color("#6c644d"))
		draw_line(at, at + Vector2(-9 if enabled else 9, -22), Color("#f4d880"), 5.0, true)
		draw_circle(at + Vector2(-9 if enabled else 9, -22), 6.0, Color("#b8d48a") if enabled else accent)
	var player: Dictionary = engine.state.get("player", {})
	var player_at := _world_position(float(player.get("x", 0.1)), float(player.get("y", 0.82)))
	var radius := 15.0
	draw_circle(player_at + Vector2(0, -radius), radius + 4.0, Color(accent.darkened(0.18), 0.22))
	draw_set_transform(player_at - Vector2(0, radius), float(player.get("roll", 0.0)), Vector2.ONE)
	if not ArcadeArt.draw_prop(self, "egg_escape", "actor", Rect2(Vector2(-radius * 2.4, -radius * 2.2), Vector2(radius * 4.8, radius * 4.8))):
		draw_circle(Vector2.ZERO, radius, Color("#f6e2aa"))
		draw_arc(Vector2.ZERO, radius, 0, TAU, 28, accent, 2.5, true)
		draw_circle(Vector2(-5, -3), 2.1, accent)
		draw_circle(Vector2(5, -3), 2.1, accent)
		draw_arc(Vector2(0, 4), 5.0, 0.15, PI - 0.15, 10, accent, 1.5, true)
	draw_set_transform(Vector2.ZERO)
	var title := str(level.get("title", "圆圆蛋机关屋"))
	draw_string(PlaygroundUI.font(), _world.position + Vector2(24, 34), title, HORIZONTAL_ALIGNMENT_LEFT, _world.size.x - 48, 21, ArcadeArt.FOREGROUND)


func _draw_controls() -> void:
	_draw_button("left", "左", accent)
	_draw_button("right", "右", accent)
	_draw_button("jump", "跳", Color("#6b9d61"), 24)
	_draw_button("interact", "拉", Color("#d5ad5e"), 24)
	draw_string(PlaygroundUI.font(), Vector2(_controls.position.x + 20, _controls.position.y + 24), "按住方向滚动 · 按住跳高 · 靠近拉杆点“拉”", HORIZONTAL_ALIGNMENT_LEFT, _controls.size.x - 40, 15, ArcadeArt.MUTED)


func _draw_button(key: String, text: String, tint: Color, font_size: int = 21) -> void:
	if not _button_rects.has(key):
		return
	var rect: Rect2 = _button_rects[key]
	var pressed := false
	for value in _pointers.values():
		pressed = pressed or str(value.get("button", "")) == key
	var fill := tint.darkened(0.12) if pressed else PlaygroundUI.mix(tint, Color.WHITE, 0.12)
	draw_style_box(PlaygroundUI.style(fill, 18, tint.darkened(0.28), 2, 3, Color(0, 0, 0, 0.12)), rect)
	draw_string(PlaygroundUI.font(), Vector2(rect.position.x, rect.position.y + rect.size.y * 0.62), text, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, font_size, PlaygroundUI.on_accent(tint))


func _gear_platforms() -> Array:
	var result: Array = []
	var level: Dictionary = engine.state.get("level", {})
	var elapsed := float(engine.state.get("roomTime", 0.0))
	for raw in level.get("gears", []):
		if not raw is Dictionary:
			continue
		var gear: Dictionary = raw.duplicate(true)
		var offset := sin(elapsed * float(gear.get("speed", 1.0))) * float(gear.get("range", 0.1))
		if str(gear.get("axis", "x")) == "x":
			gear.x = float(gear.get("x", 0.4)) + offset
		else:
			gear.y = float(gear.get("y", 0.5)) + offset
		gear.w = float(gear.get("w", 0.12))
		gear.h = 0.035
		result.append(gear)
	return result


func _draw_effects() -> void:
	for effect in _effects:
		if not bool(effect.get("active", false)):
			continue
		var ratio := clampf(float(effect.get("age", 0.0)) / maxf(0.02, float(effect.get("life", 0.5))), 0.0, 1.0)
		var tint: Color = effect.get("color", accent)
		var at: Vector2 = effect.get("position", Vector2.ZERO)
		draw_arc(at, 12.0 + ratio * 34.0, 0, TAU, 28, Color(tint, (1.0 - ratio) * 0.76), 3.0, true)
		if str(effect.get("kind", "")) == "coin":
			draw_line(at + Vector2(-8, 0), at + Vector2(8, 0), Color(tint, 1.0 - ratio), 2.0, true)
			draw_line(at + Vector2(0, -8), at + Vector2(0, 8), Color(tint, 1.0 - ratio), 2.0, true)


func _gui_input(event: InputEvent) -> void:
	if not interactive or _blocked():
		return
	if event is InputEventScreenTouch and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event.canceled:
			cancel_gesture()
			accept_event()
			return
		_last_touch_msec = Time.get_ticks_msec()
		if event.pressed:
			_press(event.index, event.position)
		else:
			_release(event.index)
		accept_event()
	elif event is InputEventScreenDrag:
		_move_pointer(event.index, event.position)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if event.pressed:
			_press(-1, event.position)
		else:
			_release(-1)
		accept_event()
	elif event is InputEventMouseMotion and _pointers.has(-1):
		_move_pointer(-1, event.position)
		accept_event()


func _press(identifier: int, position: Vector2) -> void:
	for key in _button_rects:
		if not (_button_rects[key] as Rect2).has_point(position):
			continue
		var key_text := str(key)
		_pointers[identifier] = {"button": key_text, "start": position}
		if key_text in ["jump", "interact"]:
			action_requested.emit({"type": key_text})
		else:
			action_requested.emit({"type": "axis", "axis": -1.0 if key_text == "left" else 1.0})
		queue_redraw()
		return


func _move_pointer(identifier: int, position: Vector2) -> void:
	if not _pointers.has(identifier):
		return
	var pointer: Dictionary = _pointers[identifier]
	var key := str(pointer.get("button", ""))
	if not _button_rects.has(key):
		return
	if not (_button_rects[key] as Rect2).grow(14.0).has_point(position):
		_release(identifier)


func _release(identifier: int) -> void:
	if not _pointers.has(identifier):
		return
	var pointer: Dictionary = _pointers[identifier]
	_pointers.erase(identifier)
	if str(pointer.get("button", "")) in ["left", "right"]:
		action_requested.emit({"type": "axis", "axis": 0.0})
	elif str(pointer.get("button", "")) == "jump":
		action_requested.emit({"type":"jump_release"})
	queue_redraw()


func _add_effect(kind: String, position: Vector2, life: float, tint: Color) -> void:
	var effect: Dictionary = _effects[_effect_cursor]
	effect.active = true
	effect.kind = kind
	effect.position = position
	effect.age = 0.0
	effect.life = life
	effect.color = tint
	_effect_cursor = (_effect_cursor + 1) % _effects.size()


func _normalized_rect(value: Dictionary) -> Rect2:
	var inner := _world.grow(-22.0)
	var top_left := inner.position + Vector2(float(value.get("x", 0.0)) * inner.size.x, float(value.get("y", 0.0)) * inner.size.y)
	return Rect2(top_left, Vector2(float(value.get("w", 0.1)) * inner.size.x, maxf(8.0, float(value.get("h", 0.035)) * inner.size.y)))


func _world_position(x: float, y: float) -> Vector2:
	var inner := _world.grow(-22.0)
	return inner.position + Vector2(clampf(x, 0.0, 1.0) * inner.size.x, clampf(y, 0.0, 1.0) * inner.size.y)


func _blocked() -> bool:
	var node := get_parent()
	while node != null:
		if node is NativeGameScreen:
			return node.is_input_blocked()
		node = node.get_parent()
	return false
