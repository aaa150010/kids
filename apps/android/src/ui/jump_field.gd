class_name JumpField
extends Control

signal charge_pressed
signal charge_released
signal charge_cancelled

const MAX_EFFECTS := 40

var engine: JumpRules
var accent := Color("#b25f3f")
var soft := Color("#f5e1d7")
var interactive := true
var _pressed := false
var _touch_index := -1
var _last_touch_msec := -1000
var _clock := 0.0
var _effects: Array = []
var _effect_cursor := 0
var _shake := Vector2.ZERO
var _shake_time := 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(760, 520)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	set_process(true)
	resized.connect(queue_redraw)
	_ensure_effects()


func bind(value: JumpRules) -> void:
	engine = value
	_effects.clear()
	_effect_cursor = 0
	_ensure_effects()
	_shake = Vector2.ZERO
	_shake_time = 0.0
	queue_redraw()


func set_interaction_enabled(value: bool) -> void:
	interactive = value
	if not value:
		cancel_gesture()


func cancel_gesture() -> void:
	var was_pressed := _pressed
	_pressed = false
	_touch_index = -1
	if was_pressed:
		charge_cancelled.emit()


func consume_events(events: Array) -> void:
	for raw in events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		var kind := str(event.get("type", ""))
		match kind:
			"jump":
				_add_effect("jump", _world_point(float(event.get("x", 0.0)), float(event.get("y", 0.74))), 0.36, {
					"color": accent,
					"strength": float(event.get("charge", 0.0)),
				})
				SfxMap.play(&"whoosh")
			"land":
				var platform := _platform_point(int(event.get("index", -1)))
				_add_effect("land", platform, 0.54, {
					"color": accent,
					"perfect": bool(event.get("perfect", false)),
					"combo": int(event.get("combo", 0)),
				})
				SfxMap.play(&"confirm" if bool(event.get("perfect", false)) else &"tap")
			"rescue":
				_add_effect("rescue", _platform_point(int(event.get("platform", -1))), 0.64, {"color": Color("#e6b84f")})
				SfxMap.play(&"correct")
			"failed":
				_add_effect("failed", _world_point(float(event.get("x", 0.5)), 0.98), 0.62, {"color": Color("#d76b5d")})
				_shake_time = maxf(_shake_time, 0.25)
				SfxMap.play(&"error")
	queue_redraw()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		cancel_gesture()


func _process(delta: float) -> void:
	if _parent_paused():
		return
	_clock += delta
	_shake_time = maxf(0.0, _shake_time - delta)
	_shake = Vector2.ZERO if _shake_time <= 0.0 else Vector2(
		randf_range(-1.0, 1.0) * _shake_time * 16.0,
		randf_range(-1.0, 1.0) * _shake_time * 16.0
	)
	var active := _shake_time > 0.0
	for effect in _effects:
		if not bool(effect.get("active", false)):
			continue
		effect.age = float(effect.get("age", 0.0)) + delta
		if float(effect.age) >= float(effect.get("life", 0.5)):
			effect.active = false
		else:
			active = true
	if active or _pressed or (engine != null and bool((engine.state.get("player", {}) as Dictionary).get("charging", false))):
		queue_redraw()


func _parent_paused() -> bool:
	var owner := get_parent()
	while owner != null:
		if owner is NativeGameScreen:
			return owner.paused
		owner = owner.get_parent()
	return false


func _draw() -> void:
	if engine == null or engine.state.is_empty():
		return
	var shake := _shake
	ArcadeArt.draw_backdrop(self, "jump", Rect2(Vector2.ZERO, size), 0.11, Vector2(0.50, 0.48))
	draw_style_box(PlaygroundUI.style(Color(0.04, 0.06, 0.07, 0.22), 14, Color(accent, 0.42), 2), Rect2(Vector2.ZERO, size))
	var sky := Rect2(18, 18, size.x - 36, size.y - 36)
	draw_style_box(PlaygroundUI.style(Color(0.03, 0.05, 0.07, 0.16), 16, Color(accent, 0.30), 1), sky)
	for index in 5:
		var x := sky.position.x + fmod(float(index) * 0.21 + float(engine.state.get("camera", 0.0)) * 0.02, 1.0) * sky.size.x
		draw_circle(Vector2(x, sky.position.y + sky.size.y * (0.13 + float(index % 3) * 0.07)) + shake * 0.16, sky.size.y * 0.045, Color(accent.lightened(0.72), 0.5))
	var camera := float(engine.state.get("camera", 0.0))
	var scale_x := sky.size.x / 0.88
	var scale_y := sky.size.y
	var platforms: Array = engine.state.get("platforms", [])
	for index in platforms.size():
		if not platforms[index] is Dictionary:
			continue
		var platform: Dictionary = platforms[index]
		var left := float(platform.get("x", 0.0)) - camera
		var width := float(platform.get("width", 0.16))
		var rect := Rect2(
			Vector2(sky.position.x + left * scale_x, sky.position.y + float(platform.get("y", 0.74)) * scale_y),
			Vector2(width * scale_x, 18)
		)
		rect.position += shake
		if rect.end.x < sky.position.x or rect.position.x > sky.end.x:
			continue
		var kind := str(platform.get("kind", "normal"))
		var tint := Color("#58a0ac") if kind == "moving" else Color("#dca64c") if kind == "spring" else accent
		draw_style_box(PlaygroundUI.style(tint.darkened(0.12), 8, tint.darkened(0.36), 2), Rect2(rect.position, Vector2(rect.size.x, 20)))
		draw_rect(Rect2(rect.position + Vector2(4, 4), Vector2(maxf(1.0, rect.size.x - 8), 4)), Color(1, 1, 1, 0.20))
		if kind == "moving":
			draw_line(rect.get_center() + Vector2(-14, 0), rect.get_center() + Vector2(14, 0), Color("#e2fbff"), 2.0, true)
		elif kind == "spring":
			draw_line(rect.position + Vector2(rect.size.x * 0.3, 2), rect.position + Vector2(rect.size.x * 0.7, 2), Color("#fff4b4"), 4.0, true)
	var player: Dictionary = engine.state.get("player", {})
	var px := sky.position.x + (float(player.get("x", 0.0)) - camera) * scale_x
	var py := sky.position.y + float(player.get("y", 0.74)) * scale_y
	px += shake.x
	py += shake.y
	var block_size := clampf(scale_x * 0.07, 24.0, 48.0)
	if not ArcadeArt.draw_prop(self, "jump", "actor", Rect2(Vector2(px - block_size * 0.78, py - block_size * 1.30), Vector2(block_size * 1.56, block_size * 1.56))):
		draw_style_box(PlaygroundUI.style(accent, 9, accent.darkened(0.35), 2), Rect2(Vector2(px - block_size * 0.5, py - block_size), Vector2(block_size, block_size)))
		draw_circle(Vector2(px - block_size * 0.17, py - block_size * 0.46), block_size * 0.08, Color("#fff8e8"))
		draw_circle(Vector2(px + block_size * 0.17, py - block_size * 0.46), block_size * 0.08, Color("#fff8e8"))
	if bool(player.get("charging", false)):
		var meter := Rect2(sky.position.x + 24, sky.end.y - 72, sky.size.x - 48, 22)
		draw_style_box(PlaygroundUI.style(Color("#e6d6c8"), 11), meter)
		var charge := clampf(float(player.get("charge", 0.0)), 0.0, 1.0)
		draw_style_box(PlaygroundUI.style(accent.lerp(Color("#efc14c"), charge), 11), Rect2(meter.position, Vector2(meter.size.x * charge, meter.size.y)))
		_text("松手起跳", Vector2(meter.get_center().x, meter.position.y - 12), 18, accent)
		var pulse := 0.5 + 0.5 * sin(_clock * 12.0)
		draw_arc(Vector2(px, py - block_size * 0.5), block_size * (0.78 + charge * 0.36), 0, TAU, 28, Color(accent, 0.18 + pulse * 0.22), 2.5, true)
		_draw_trajectory(sky, player, scale_x, scale_y, camera, shake)
	_draw_effects(sky, camera, scale_x, scale_y)
	if str(engine.state.get("phase", "")) == "ready":
		_text("按住屏幕蓄力，松手跳到下一块平台", Vector2(size.x * 0.5, sky.position.y + 38), 22, accent)
	elif str(engine.state.get("phase", "")) == "result":
		_text("本局结束 · 得分 %s" % int(engine.state.get("score", 0)), Vector2(size.x * 0.5, sky.position.y + 38), 24, accent)


func _draw_trajectory(
	sky: Rect2,
	player: Dictionary,
	scale_x: float,
	scale_y: float,
	camera: float,
	shake: Vector2
) -> void:
	var charge := clampf(float(player.get("charge", 0.0)), 0.0, 1.0)
	var power := 0.18 + 0.72 * charge
	if float(engine.state.get("boostTimer", 0.0)) > 0.0:
		power *= 1.12
	var p0 := Vector2(float(player.get("x", 0.0)), float(player.get("y", 0.74)))
	var velocity := Vector2(power, -1.12 - charge * 0.25)
	var gravity := float(engine.state.get("gravity", 1.75))
	for index in 9:
		var time := 0.08 + float(index) * 0.072
		var predicted := p0 + Vector2(velocity.x, velocity.y) * time + Vector2(0, 0.5 * gravity * time * time)
		if predicted.y > 1.02:
			break
		var position := Vector2(
			sky.position.x + (predicted.x - camera) * scale_x,
			sky.position.y + predicted.y * scale_y
		) + shake
		if not sky.grow(5.0).has_point(position):
			continue
		var radius := 3.0 + float(index % 3)
		draw_circle(position, radius + 2.0, Color(accent, 0.12))
		draw_circle(position, radius, Color(accent, 0.42 + charge * 0.28))


func _draw_effects(sky: Rect2, camera: float, scale_x: float, scale_y: float) -> void:
	for effect in _effects:
		if not bool(effect.get("active", false)):
			continue
		var ratio := clampf(float(effect.get("age", 0.0)) / maxf(0.04, float(effect.get("life", 0.5))), 0.0, 1.0)
		var center := _world_to_screen(Vector2(effect.get("position", Vector2.ZERO)), sky, camera, scale_x, scale_y)
		var tint: Color = effect.get("color", accent)
		match str(effect.get("kind", "")):
			"jump":
				var strength := float(effect.get("strength", 0.4))
				for index in 8:
					var angle := PI + TAU * float(index) / 8.0
					var endpoint := center + Vector2(cos(angle), sin(angle)) * (12.0 + ratio * (24.0 + strength * 30.0))
					draw_line(center, endpoint, Color(tint, (1.0 - ratio) * 0.58), 2.2, true)
			"land", "rescue":
				draw_arc(center, 14.0 + ratio * 34.0, 0.1, PI - 0.1, 22, Color(tint, (1.0 - ratio) * 0.76), 3.0, true)
				if bool(effect.get("perfect", false)):
					draw_string(
						PlaygroundUI.font(),
						center + Vector2(-55, -24.0 - ratio * 28.0),
						"完美落点",
						HORIZONTAL_ALIGNMENT_CENTER,
						110,
						18,
						Color(tint.darkened(0.25), 1.0 - ratio)
					)
			"failed":
				draw_line(center + Vector2(-14, -14), center + Vector2(14, 14), Color(tint, (1.0 - ratio) * 0.84), 4.0, true)
				draw_line(center + Vector2(14, -14), center + Vector2(-14, 14), Color(tint, (1.0 - ratio) * 0.84), 4.0, true)


func _add_effect(kind: String, position: Vector2, life: float, data: Dictionary = {}) -> void:
	var effect: Dictionary = _effects[_effect_cursor]
	effect.active = true
	effect.kind = kind
	effect.position = position
	effect.age = 0.0
	effect.life = life
	for key in data:
		effect[key] = data[key]
	_effect_cursor = (_effect_cursor + 1) % _effects.size()


func _ensure_effects() -> void:
	while _effects.size() < MAX_EFFECTS:
		_effects.append({
			"active": false,
			"kind": "",
			"position": Vector2.ZERO,
			"age": 0.0,
			"life": 0.5,
			"color": accent,
			"strength": 0.0,
			"perfect": false,
			"combo": 0,
		})


func _world_point(x: float, y: float) -> Vector2:
	return Vector2(x, y)


func _platform_point(index: int) -> Vector2:
	if engine == null or index < 0:
		return Vector2(0.5, 0.74)
	var platforms: Array = engine.state.get("platforms", [])
	if index >= platforms.size() or not platforms[index] is Dictionary:
		return Vector2(0.5, 0.74)
	var platform: Dictionary = platforms[index]
	return Vector2(float(platform.get("x", 0.0)) + float(platform.get("width", 0.16)) * 0.5, float(platform.get("y", 0.74)))


func _world_to_screen(
	world: Vector2,
	sky: Rect2,
	camera: float,
	scale_x: float,
	scale_y: float
) -> Vector2:
	return Vector2(
		sky.position.x + (world.x - camera) * scale_x,
		sky.position.y + world.y * scale_y
	) + _shake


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
		if event.pressed:
			if _pressed:
				accept_event()
				return
			_touch_index = event.index
			_pressed = true
			charge_pressed.emit()
		else:
			if event.index == _touch_index:
				_touch_index = -1
				_pressed = false
				charge_released.emit()
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if event.pressed:
			if _pressed:
				accept_event()
				return
			_pressed = true
			charge_pressed.emit()
		else:
			if _pressed:
				_touch_index = -1
				_pressed = false
				charge_released.emit()
		accept_event()


func _blocked() -> bool:
	var owner := get_parent()
	while owner != null:
		if owner is NativeGameScreen:
			return owner.is_input_blocked()
		owner = owner.get_parent()
	return false
