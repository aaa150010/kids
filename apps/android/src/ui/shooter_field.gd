class_name ShooterField
extends Control

signal move_requested(position: Vector2)

var engine
var accent := Color("#456fa3")
var soft := Color("#e0eaf7")
var interactive := true

var _pointer_active := false
var _touch_index := -1
var _mouse_down := false
var _last_touch_msec := -1000
var _clock := 0.0
var _effects: Array = []
var _particles: Array = []
var _shake := Vector2.ZERO
var _shake_time := 0.0
var _notice := ""
var _notice_time := 0.0
var _pointer_position := Vector2.ZERO
var _pointer_visible := false
var _drag_origin := Vector2.ZERO
var _plane_origin := Vector2.ZERO


func _ready() -> void:
	custom_minimum_size = Vector2(760, 560)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	set_process(true)
	resized.connect(queue_redraw)


func bind(value) -> void:
	engine = value
	_effects.clear()
	_particles.clear()
	_shake = Vector2.ZERO
	_shake_time = 0.0
	_notice = ""
	_notice_time = 0.0
	queue_redraw()


func set_interaction_enabled(value: bool) -> void:
	interactive = value
	if not value:
		cancel_gesture()
	queue_redraw()


func cancel_gesture() -> void:
	_pointer_active = false
	_touch_index = -1
	_mouse_down = false
	_pointer_visible = false


func consume_events(events: Array) -> void:
	for raw in events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		var event_type := str(event.get("type", ""))
		if event_type in ["enemy_down", "hurt", "heal", "power", "enemy_fire", "fire", "boss_phase", "boss_warning", "boss_down"]:
			_effects.append({
				"type": event_type,
				"x": float(event.get("x", 0.5)),
				"y": float(event.get("y", 0.8)),
				"age": 0.0,
				"life": 0.38 if event_type != "hurt" else 0.6,
			})
			if event_type == "enemy_down":
				_spawn_particles(Vector2(float(event.get("x", 0.5)), float(event.get("y", 0.0))), Color("#f7d46b"), 12)
				_notice = "击落敌机"
				_notice_time = 0.52
				_shake_time = maxf(_shake_time, 0.12)
			elif event_type == "hurt":
				_spawn_particles(Vector2(float(event.get("x", 0.5)), float(event.get("y", 0.8))), Color("#e67368"), 16)
				_notice = "受到撞击"
				_notice_time = 0.72
				_shake_time = maxf(_shake_time, 0.24)
			elif event_type == "heal":
				_spawn_particles(Vector2(float(event.get("x", 0.5)), float(event.get("y", 0.8))), Color("#e97a8b"), 10)
				_notice = "生命 +1"
				_notice_time = 0.8
			elif event_type == "power":
				_spawn_particles(Vector2(float(event.get("x", 0.5)), float(event.get("y", 0.8))), Color("#f2c64d"), 10)
				_notice = "火力提升"
				_notice_time = 0.8
			elif event_type == "enemy_fire":
				_spawn_particles(Vector2(float(event.get("x", 0.5)), float(event.get("y", 0.0))), Color("#e8897d"), 4)
			elif event_type == "boss_phase":
				_notice = "风暴母舰 · 第 %s 阶段" % int(event.get("phase", 1))
				_notice_time = 1.5
			elif event_type == "boss_warning":
				_notice = "母舰蓄力，先看弹幕空隙"
				_notice_time = 0.70
			elif event_type == "boss_down":
				_spawn_particles(Vector2(float(event.get("x", 0.5)), float(event.get("y", 0.2))), Color("#ffe397"), 30)
				_notice = "风暴散开了！"
				_notice_time = 1.8
	while _effects.size() > 32:
		_effects.pop_front()


func _process(delta: float) -> void:
	if _parent_paused():
		return
	_clock += delta
	_shake_time = maxf(0.0, _shake_time - delta)
	_shake = Vector2.ZERO if _shake_time <= 0.0 else Vector2(
		randf_range(-1.0, 1.0) * _shake_time * 20.0,
		randf_range(-1.0, 1.0) * _shake_time * 20.0
	)
	_notice_time = maxf(0.0, _notice_time - delta)
	for effect in _effects:
		effect.age = float(effect.get("age", 0.0)) + delta
	for index in range(_effects.size() - 1, -1, -1):
		if float(_effects[index].get("age", 0.0)) >= float(_effects[index].get("life", 0.4)):
			_effects.remove_at(index)
	for particle in _particles:
		particle.age = float(particle.get("age", 0.0)) + delta
		particle.position = Vector2(particle.get("position", Vector2.ZERO)) + Vector2(particle.get("velocity", Vector2.ZERO)) * delta
		particle.velocity = Vector2(particle.get("velocity", Vector2.ZERO)) * 0.965 + Vector2(0, 42.0) * delta
	for index in range(_particles.size() - 1, -1, -1):
		if float(_particles[index].get("age", 0.0)) >= float(_particles[index].get("life", 0.5)):
			_particles.remove_at(index)
	if not _effects.is_empty() or not _particles.is_empty() or _shake_time > 0.0 or _notice_time > 0.0:
		queue_redraw()


func _parent_paused() -> bool:
	var owner := get_parent()
	while owner != null:
		if owner is NativeGameScreen:
			return owner.paused
		owner = owner.get_parent()
	return false


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		cancel_gesture()


func _blocked() -> bool:
	if engine == null or str(engine.state.get("phase", "")) != "playing":
		return true
	var owner := get_parent()
	while owner != null:
		if owner is NativeGameScreen:
			return owner.is_input_blocked()
		owner = owner.get_parent()
	return false


func _gui_input(event: InputEvent) -> void:
	if not interactive or _blocked():
		cancel_gesture()
		return
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		if event.pressed:
			if _pointer_active:
				accept_event()
				return
			_touch_index = event.index
			_pointer_active = true
			_begin_drag(event.position)
		elif event.index == _touch_index:
			cancel_gesture()
		accept_event()
	elif event is InputEventScreenDrag:
		_last_touch_msec = Time.get_ticks_msec()
		if _pointer_active and event.index == _touch_index:
			_drag_to(event.position)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if event.pressed:
			if _pointer_active:
				accept_event()
				return
			_mouse_down = true
			_pointer_active = true
			_begin_drag(event.position)
		else:
			cancel_gesture()
		accept_event()
	elif event is InputEventMouseMotion and _pointer_active and _mouse_down:
		_drag_to(event.position)
		accept_event()


func _begin_drag(position: Vector2) -> void:
	var player: Dictionary = engine.state.get("player", {})
	_drag_origin = position
	_plane_origin = Vector2(float(player.get("x", 0.5)), float(player.get("y", 0.82)))
	_pointer_position = position
	_pointer_visible = true


func _drag_to(position: Vector2) -> void:
	var offset := (position - _drag_origin) / Vector2(maxf(1.0, size.x), maxf(1.0, size.y)) * 1.12
	var target := (_plane_origin + offset).clamp(Vector2(0.08, 0.46), Vector2(0.92, 0.92))
	_pointer_position = position
	_pointer_visible = true
	move_requested.emit(target)


func _move_to(position: Vector2) -> void:
	_pointer_position = position
	_pointer_visible = true
	var normalized := Vector2(
		clampf(position.x / maxf(1.0, size.x), 0.0, 1.0),
		clampf(position.y / maxf(1.0, size.y), 0.0, 1.0)
	)
	move_requested.emit(normalized)


func _draw() -> void:
	if engine == null or engine.state.is_empty() or size.x < 10.0 or size.y < 10.0:
		return
	_draw_sky()
	_draw_clouds()
	_draw_pickups()
	_draw_enemy_bullets()
	_draw_enemies()
	_draw_player_bullets()
	_draw_player()
	_draw_effects()
	_draw_particles()
	_draw_pointer_feedback()
	_draw_notice()
	_draw_hints()


func _point(x: float, y: float) -> Vector2:
	return Vector2(x * size.x, y * size.y) + _shake


func _draw_sky() -> void:
	ArcadeArt.draw_backdrop(self, "shooter", Rect2(Vector2.ZERO, size), 0.08, Vector2(0.50, 0.46))
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.05, 0.08, 0.18))
	for index in 18:
		var x := fmod(float(index) * 0.231 + 0.05, 1.0) * size.x
		var y := (0.08 + fmod(float(index) * 0.137, 0.72)) * size.y
		draw_circle(Vector2(x, y), 2.0 + float(index % 3), Color(0.78, 0.92, 1.0, 0.34))


func _draw_clouds() -> void:
	for index in 5:
		var x := fmod(float(index) * 0.29 + _clock * (0.012 + float(index) * 0.002), 1.15) * size.x
		var y := (0.13 + float(index % 3) * 0.18) * size.y
		draw_circle(Vector2(x, y), size.x * 0.10, Color(1, 1, 1, 0.25))
		draw_circle(Vector2(x + size.x * 0.07, y + 4), size.x * 0.075, Color(1, 1, 1, 0.22))
		draw_circle(Vector2(x - size.x * 0.07, y + 6), size.x * 0.065, Color(1, 1, 1, 0.19))


func _draw_player() -> void:
	var player: Dictionary = engine.state.get("player", {})
	var center := _point(float(player.get("x", 0.5)), float(player.get("y", 0.82)))
	var scale := minf(size.x, size.y) * 0.045
	var alpha := 1.0
	if float(player.get("invuln", 0.0)) > 0.0:
		alpha = 0.55 + 0.45 * absf(sin(_clock * 18.0))
	draw_set_transform(center + Vector2(0, scale * 0.55), 0.0, Vector2(1.0, 0.35))
	draw_circle(Vector2.ZERO, scale * 0.95, Color(0.14, 0.27, 0.36, 0.16))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var sprite_bounds := Rect2(center - Vector2(scale * 1.65, scale * 1.90), Vector2(scale * 3.30, scale * 3.30))
	if ArcadeArt.draw_prop(self, "shooter", "actor", sprite_bounds, Color(1.0, 1.0, 1.0, alpha)):
		if float(player.get("shield", 0.0)) > 0.0:
			draw_arc(center, scale * 2.0, 0.0, TAU, 30, Color("#e7fff2", 0.72), 2.5, true)
		return
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(0, -scale * 1.20),
		center + Vector2(scale * 0.62, scale * 0.50),
		center + Vector2(scale * 0.20, scale * 0.30),
		center + Vector2(-scale * 0.20, scale * 0.30),
		center + Vector2(-scale * 0.62, scale * 0.50),
	]), Color(accent.darkened(0.12), alpha))
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(0, -scale * 0.86),
		center + Vector2(scale * 0.28, scale * 0.20),
		center + Vector2(-scale * 0.28, scale * 0.20),
	]), Color("#f6e7b1", alpha))
	draw_circle(center + Vector2(0, -scale * 0.18), scale * 0.16, Color("#fff8dc", alpha))
	if int(player.get("hearts", 0)) > 0:
		for index in int(player.get("power", 1)):
			draw_circle(center + Vector2(scale * 0.65 + index * scale * 0.24, -scale * 0.82), scale * 0.08, Color("#f3c84b", alpha))


func _draw_enemies() -> void:
	for raw in engine.state.get("enemies", []):
		if not raw is Dictionary:
			continue
		var enemy: Dictionary = raw
		var center := _point(float(enemy.get("x", 0.5)), float(enemy.get("y", 0.0)))
		center.y += sin(_clock * 7.0 + float(enemy.get("x", 0.0)) * 9.0) * 2.0
		var boss := str(enemy.get("kind", "")) == "boss"
		var scale := minf(size.x, size.y) * (0.10 if boss else 0.042)
		if boss:
			_draw_boss(enemy, center, scale)
			continue
		if bool(enemy.get("telegraph", false)):
			var player: Dictionary = engine.state.get("player", {})
			draw_line(center, _point(float(player.get("x", 0.5)), float(player.get("y", 0.82))), Color("#ffd591", 0.44), 2.0, true)
			draw_arc(center, scale * 1.6, 0, TAU, 28, Color("#ffdf9b"), 3.0, true)
		draw_circle(center, scale * 1.05, Color("#c9e3ef"))
		draw_circle(center, scale * 0.75, Color("#6f9fc3"))
		draw_circle(center + Vector2(-scale * 0.28, 0), scale * 0.16, Color("#eefcff"))
		draw_circle(center + Vector2(scale * 0.28, 0), scale * 0.16, Color("#eefcff"))
		draw_line(center + Vector2(-scale * 0.45, scale * 0.40), center + Vector2(scale * 0.45, scale * 0.40), Color("#436b8e"), maxf(1.0, scale * 0.08), true)


func _draw_player_bullets() -> void:
	for raw in engine.state.get("playerBullets", []):
		if raw is Dictionary:
			var center := _point(float(raw.get("x", 0.5)), float(raw.get("y", 0.8)))
			draw_line(center + Vector2(0, 12), center - Vector2(0, 12), Color(1.0, 0.95, 0.64, 0.35), 3.0, true)
			draw_circle(center, maxf(3.0, minf(size.x, size.y) * 0.009), Color("#fff7bc"))
			draw_circle(center, maxf(1.5, minf(size.x, size.y) * 0.004), Color.WHITE)


func _draw_enemy_bullets() -> void:
	for raw in engine.state.get("enemyBullets", []):
		if raw is Dictionary:
			var center := _point(float(raw.get("x", 0.5)), float(raw.get("y", 0.0)))
			var radius := maxf(4.0, minf(size.x, size.y) * 0.014)
			draw_line(center - Vector2(0, 13), center, Color("#ea7e72", 0.28), 2.0, true)
			draw_circle(center, radius, Color("#ec806f"))
			draw_circle(center, radius * 0.55, Color("#fff1c8"))


func _draw_boss(enemy: Dictionary, center: Vector2, scale: float) -> void:
	var tint := Color("#63749e") if int(enemy.get("bossPhase", 1)) < 3 else Color("#996e9c")
	draw_style_box(SceneTheme.style_ellipse(Color("#273e61", 0.25)), Rect2(center + Vector2(-scale * 1.2, scale * 0.65), Vector2(scale * 2.4, scale * 0.55)))
	draw_circle(center + Vector2(-scale * 0.8, 0), scale * 0.65, tint)
	draw_circle(center + Vector2(scale * 0.8, 0), scale * 0.65, tint)
	draw_style_box(SceneTheme.style_ellipse(tint), Rect2(center - Vector2(scale * 1.45, scale * 0.75), Vector2(scale * 2.9, scale * 1.5)))
	draw_arc(center, scale * 0.65, 0, TAU, 32, Color("#e5c778"), 4.0, true)
	draw_circle(center + Vector2(-scale * 0.25, 0), scale * 0.11, Color("#fff4c8"))
	draw_circle(center + Vector2(scale * 0.25, 0), scale * 0.11, Color("#fff4c8"))
	if bool(enemy.get("telegraph", false)):
		draw_arc(center, scale * (1.6 + sin(_clock * 18.0) * 0.10), 0, TAU, 42, Color("#ffe8a5"), 5.0, true)
		draw_string(PlaygroundUI.font(), center + Vector2(-90, -scale), "母舰蓄力 · 找空隙", HORIZONTAL_ALIGNMENT_CENTER, 180, 17, Color("#fff0c2"))
	var width := minf(size.x * 0.42, 300.0)
	var bar := Rect2((size.x - width) * 0.5, 44, width, 14)
	draw_style_box(PlaygroundUI.style(Color("#283e5c"), 7), bar)
	draw_style_box(PlaygroundUI.style(Color("#e8be68"), 7), Rect2(bar.position, Vector2(width * clampf(float(enemy.get("hp", 1)) / maxf(1.0, float(enemy.get("maxHp", 42))), 0.0, 1.0), bar.size.y)))
	draw_string(PlaygroundUI.font(), Vector2(bar.position.x, 36), "风暴母舰 · 第 %s 阶段" % int(enemy.get("bossPhase", 1)), HORIZONTAL_ALIGNMENT_LEFT, width, 16, Color("#fff3cf"))


func _draw_pickups() -> void:
	for raw in engine.state.get("pickups", []):
		if not raw is Dictionary:
			continue
		var center := _point(float(raw.get("x", 0.5)), float(raw.get("y", 0.5)))
		var scale := minf(size.x, size.y) * 0.025
		var kind := str(raw.get("kind", "power"))
		draw_circle(center, scale, Color("#fff2ae") if kind == "heart" else Color("#f6c548"))
		if kind == "heart":
			draw_circle(center + Vector2(-scale * 0.34, 0), scale * 0.40, Color("#e96c76"))
			draw_circle(center + Vector2(scale * 0.34, 0), scale * 0.40, Color("#e96c76"))
		else:
			draw_line(center + Vector2(0, -scale * 0.65), center + Vector2(0, scale * 0.65), Color("#9b651b"), maxf(1.0, scale * 0.18), true)


func _draw_effects() -> void:
	for raw in _effects:
		if not raw is Dictionary:
			continue
		var effect: Dictionary = raw
		var ratio := clampf(float(effect.get("age", 0.0)) / maxf(0.01, float(effect.get("life", 0.4))), 0.0, 1.0)
		var center := _point(float(effect.get("x", 0.5)), float(effect.get("y", 0.5)))
		var color := Color("#fff1a8") if str(effect.get("type", "")) != "hurt" else Color("#eb736b")
		draw_arc(center, minf(size.x, size.y) * (0.025 + ratio * 0.08), 0, TAU, 24, Color(color, 0.55 * (1.0 - ratio)), 3.0, true)


func _draw_hints() -> void:
	var font := PlaygroundUI.font()
	draw_string(font, Vector2(24, 34), "拖动驾驶 · 自动开火", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(ArcadeArt.FOREGROUND, 0.76))
	draw_string(font, Vector2(24, size.y - 26), "躲开红弹与云朵敌机", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(ArcadeArt.MUTED, 0.72))


func _spawn_particles(world: Vector2, color: Color, count: int) -> void:
	var scale := _effects_scale()
	var total := maxi(1, int(round(float(count) * scale)))
	for index in total:
		var angle := TAU * float(index) / float(total) + randf_range(-0.25, 0.25)
		var speed := randf_range(55.0, 125.0)
		_particles.append({
			"position": _point(world.x, world.y),
			"velocity": Vector2(cos(angle), sin(angle)) * speed,
			"color": color,
			"age": 0.0,
			"life": randf_range(0.32, 0.58),
			"size": randf_range(2.0, 4.5),
		})
	while _particles.size() > 96:
		_particles.pop_front()


func _draw_particles() -> void:
	for particle in _particles:
		var ratio := clampf(float(particle.get("age", 0.0)) / maxf(0.01, float(particle.get("life", 0.4))), 0.0, 1.0)
		var tint: Color = particle.get("color", Color.WHITE)
		draw_circle(Vector2(particle.get("position", Vector2.ZERO)), float(particle.get("size", 3.0)) * (1.0 - ratio), Color(tint, 1.0 - ratio))


func _draw_pointer_feedback() -> void:
	if not _pointer_visible or not _pointer_active:
		return
	var radius := 22.0 + sin(_clock * 9.0) * 3.0
	draw_arc(_pointer_position, radius, 0, TAU, 28, Color(accent, 0.48), 2.5, true)
	draw_line(_pointer_position + Vector2(-10, 0), _pointer_position + Vector2(10, 0), Color(accent, 0.62), 2.0, true)
	draw_line(_pointer_position + Vector2(0, -10), _pointer_position + Vector2(0, 10), Color(accent, 0.62), 2.0, true)


func _draw_notice() -> void:
	if _notice_time <= 0.0 or _notice.is_empty():
		return
	var alpha := clampf(_notice_time / 0.2, 0.0, 1.0)
	var font := PlaygroundUI.font()
	var width := font.get_string_size(_notice, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x + 38.0
	var rect := Rect2(Vector2((size.x - width) * 0.5, 18.0), Vector2(width, 38.0))
	draw_style_box(PlaygroundUI.style(Color(accent.darkened(0.16), 0.88 * alpha), 14, Color(1, 1, 1, 0.18 * alpha), 1), rect)
	draw_string(font, rect.position + Vector2(19, 25), _notice, HORIZONTAL_ALIGNMENT_LEFT, width - 38.0, 18, Color(1, 1, 1, alpha))


func _effects_scale() -> float:
	var tree := get_tree()
	if tree == null:
		return 1.0
	var quality := tree.root.get_node_or_null("RuntimeQuality")
	return clampf(float(quality.get("effects_scale")), 0.35, 1.0) if quality != null else 1.0
