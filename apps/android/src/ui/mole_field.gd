class_name MoleField
extends Control

signal hole_pressed(hole: int)

const MAX_EFFECTS := 48

var engine
var accent := Color("#a96b3f")
var soft := Color("#f4e4d4")
var interactive := true

var _press_hole := -1
var _press_position := Vector2.ZERO
var _press_points: Dictionary = {}
var _last_touch_msec := -1000
var _clock := 0.0
var _effects: Array = []
var _effect_cursor := 0
var _shake := Vector2.ZERO
var _shake_time := 0.0
var _wave_banner := ""
var _wave_banner_time := 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(760, 520)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	set_process(true)
	resized.connect(queue_redraw)
	_ensure_effects()


func bind(value) -> void:
	engine = value
	_press_hole = -1
	_effects.clear()
	_effect_cursor = 0
	_ensure_effects()
	_wave_banner = ""
	_wave_banner_time = 0.0
	queue_redraw()


func set_interactive(value: bool) -> void:
	interactive = value
	if not value:
		cancel_gesture()
	queue_redraw()


func cancel_gesture() -> void:
	_press_hole = -1
	_press_points.clear()
	queue_redraw()


func flash_hit() -> void:
	_press_hole = -1
	queue_redraw()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		cancel_gesture()


func _process(delta: float) -> void:
	if _parent_paused():
		return
	_clock += delta
	_wave_banner_time = maxf(0.0, _wave_banner_time - delta)
	_shake_time = maxf(0.0, _shake_time - delta)
	_shake = Vector2.ZERO if _shake_time <= 0.0 else Vector2(
		randf_range(-1.0, 1.0) * _shake_time * 22.0,
		randf_range(-1.0, 1.0) * _shake_time * 22.0
	)
	var active := false
	for effect in _effects:
		if bool(effect.get("active", false)):
			effect.age = float(effect.get("age", 0.0)) + delta
			if float(effect.age) >= float(effect.get("life", 0.4)):
				effect.active = false
			active = true
	if active or _wave_banner_time > 0.0 or _shake_time > 0.0:
		queue_redraw()


func _parent_paused() -> bool:
	var owner := get_parent()
	while owner != null:
		if owner is NativeGameScreen:
			return owner.paused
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
		if event.canceled:
			_press_points.erase(event.index)
			_press_hole = -1
			accept_event()
			return
		if event.pressed:
			_press_hole = _hole_at(event.position)
			_press_position = event.position
			_press_points[event.index] = {"hole": _press_hole, "position": event.position}
		else:
			_release(event.position, event.index)
		accept_event()
	elif event is InputEventScreenDrag:
		_last_touch_msec = Time.get_ticks_msec()
		if _press_points.has(event.index) and Vector2(_press_points[event.index].position).distance_to(event.position) > 20.0:
			_press_points.erase(event.index)
		if not _press_points.is_empty():
			_press_hole = -1
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if event.pressed:
			_press_hole = _hole_at(event.position)
			_press_position = event.position
			_press_points[-1] = {"hole": _press_hole, "position": event.position}
		else:
			_release(event.position, -1)
		accept_event()
	elif event is InputEventMouseMotion and _press_hole >= 0:
		if _press_position.distance_to(event.position) > 20.0:
			_press_hole = -1
		accept_event()


func _release(point: Vector2, pointer: int) -> void:
	var released := _hole_at(point)
	var pressed := int(_press_points.get(pointer, {}).get("hole", -1))
	_press_points.erase(pointer)
	_press_hole = -1
	if pressed >= 0 and released == pressed:
		hole_pressed.emit(released)
	queue_redraw()


func _blocked() -> bool:
	if engine == null or str(engine.state.get("phase", "")) != "playing":
		return true
	var owner := get_parent()
	while owner != null:
		if owner is NativeGameScreen:
			return owner.is_input_blocked()
		owner = owner.get_parent()
	return false


func _hole_rects() -> Array[Rect2]:
	var cols := maxi(2, int(engine.config.get("columns", 4)))
	var rows := maxi(2, int(engine.config.get("rows", 4)))
	var margin := clampf(minf(size.x, size.y) * 0.06, 18.0, 42.0)
	var gap := clampf(minf(size.x, size.y) * 0.026, 8.0, 20.0)
	var available := Vector2(size.x - margin * 2.0, size.y - margin * 2.0 - 54.0)
	var cell := minf(
		(available.x - gap * float(maxi(0, cols - 1))) / float(cols),
		(available.y - gap * float(maxi(0, rows - 1))) / float(rows)
	)
	var extent := Vector2(
		cell * float(cols) + gap * float(maxi(0, cols - 1)),
		cell * float(rows) + gap * float(maxi(0, rows - 1))
	)
	var origin := Vector2((size.x - extent.x) * 0.5, margin + 48.0 + (available.y - extent.y) * 0.5)
	var result: Array[Rect2] = []
	for row in rows:
		for col in cols:
			result.append(Rect2(origin + Vector2(float(col) * (cell + gap), float(row) * (cell + gap)), Vector2(cell, cell)))
	return result


func _hole_at(point: Vector2) -> int:
	var rects := _hole_rects()
	for index in rects.size():
		if rects[index].grow(6.0).has_point(point):
			return index
	return -1


func _draw() -> void:
	if engine == null or size.x <= 1.0 or size.y <= 1.0:
		return
	var shake := _shake
	ArcadeArt.draw_backdrop(self, "mole", Rect2(Vector2.ZERO, size), 0.10, Vector2(0.50, 0.54))
	draw_style_box(
		PlaygroundUI.style(Color(0.02, 0.03, 0.03, 0.10), 14, Color(accent, 0.42), 2, 8, Color(0, 0, 0, 0.08)),
		Rect2(Vector2(8, 8), size - Vector2(16, 16))
	)
	_draw_stage(shake)
	var rects := _hole_rects()
	for index in rects.size():
		_draw_hole(rects[index], index, shake)
	for raw in engine.state.get("active", []):
		if raw is Dictionary:
			_draw_target(rects, raw, shake)
	_draw_wave_progress()
	_draw_effects(shake)
	_draw_banner()


func _draw_stage(shake: Vector2) -> void:
	var wave := int(engine.state.get("wave", 1))
	var themes: Array = engine.content_data.get("config", {}).get("themes", [])
	var theme: Dictionary = themes[clampi(wave - 1, 0, maxi(0, themes.size() - 1))] if not themes.is_empty() else {}
	var sky := Color(str(theme.get("sky", "#e8f7d8")))
	var soil := Color(str(theme.get("soil", "#c99a63")))
	var grass := Color(str(theme.get("grass", "#7bb56a")))
	var stage := Rect2(Vector2(18, 18), size - Vector2(36, 36))
	draw_style_box(PlaygroundUI.style(Color(0.03, 0.04, 0.04, 0.10), 14, Color(accent, 0.18), 1), stage)
	var ground := Rect2(stage.position + Vector2(0, stage.size.y * 0.18), Vector2(stage.size.x, stage.size.y * 0.82))
	draw_style_box(PlaygroundUI.style(Color(soil.darkened(0.52), 0.44), 18, soil.darkened(0.58), 2), ground)
	for index in 12:
		var x := fmod(float(index) * 0.117 + float(wave) * 0.04, 1.0) * stage.size.x
		var y := stage.position.y + stage.size.y * (0.08 + float(index % 4) * 0.025)
		draw_circle(Vector2(x, y) + shake, 18.0, Color(grass, 0.18))
	for index in 8:
		var x := fmod(float(index) * 0.19 + 0.05, 1.0) * stage.size.x
		var y := ground.position.y + ground.size.y * (0.86 - float(index % 3) * 0.03)
		draw_line(Vector2(x, y) + shake, Vector2(x + 12.0, y - 24.0) + shake, Color(grass.darkened(0.12), 0.42), 3.0, true)


func _draw_hole(rect: Rect2, index: int, shake: Vector2) -> void:
	var center := rect.get_center() + Vector2(0, rect.size.y * 0.18) + shake
	var state: String = str(engine.hole_state(index))
	var pressed := index == _press_hole
	draw_set_transform(center, 0.0, Vector2(1.0, 0.38))
	draw_circle(Vector2.ZERO, rect.size.x * 0.40, Color("#4e3124", 0.28))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if pressed:
		draw_circle(center, rect.size.x * 0.32, Color(accent, 0.18))
	draw_arc(center, rect.size.x * 0.36, 0.1, PI - 0.1, 28, Color("#71492f", 0.82), maxf(2.0, rect.size.x * 0.05), true)
	draw_arc(center + Vector2(0, -4), rect.size.x * 0.29, 0.1, PI - 0.1, 24, Color("#d9ab6d", 0.62), maxf(1.5, rect.size.x * 0.028), true)
	if state == "locked":
		var board := Rect2(center - Vector2(rect.size.x * 0.34, rect.size.y * 0.10), Vector2(rect.size.x * 0.68, rect.size.y * 0.20))
		draw_style_box(PlaygroundUI.style(Color("#a2704b"), 10, Color("#6d452d"), 2), board)
		draw_line(board.position + Vector2(8, board.size.y * 0.5), board.end - Vector2(8, board.size.y * 0.5), Color("#7d5233"), 2.5, true)
	elif state == "bonus":
		draw_arc(center, rect.size.x * 0.45, 0, TAU, 32, Color("#f3cc62", 0.72), maxf(2.0, rect.size.x * 0.035), true)
		draw_string(PlaygroundUI.font(), center + Vector2(-rect.size.x * 0.16, rect.size.y * 0.30), "x2", HORIZONTAL_ALIGNMENT_LEFT, 34, maxi(11, int(rect.size.x * 0.09)), Color("#a2751b"))


func _draw_mole(rects: Array[Rect2], raw: Dictionary, shake: Vector2) -> void:
	var hole := int(raw.get("hole", -1))
	if hole < 0 or hole >= rects.size():
		return
	var rect := rects[hole]
	var kind := str(raw.get("kind", "normal"))
	var born := float(raw.get("bornAt", 0.0))
	var expires := float(raw.get("expiresAt", born + 1.0))
	var now := float(engine.state.get("elapsed", 0.0))
	var life_ratio := clampf(1.0 - (now - born) / maxf(0.1, expires - born), 0.0, 1.0)
	var center := rect.get_center() - Vector2(0, rect.size.y * 0.08) + shake
	center.y += (1.0 - life_ratio) * rect.size.y * 0.12
	if kind == "bomb":
		_draw_bomb(center, rect.size.x)
		return
	var tint := Color("#c98750")
	var radius := rect.size.x * 0.27
	match kind:
		"golden":
			tint = Color("#e6b947")
		"time":
			tint = Color("#79b7d4")
		"chain":
			tint = Color("#8f7ec2")
	draw_circle(center + Vector2(0, radius * 0.28), radius * 0.96, Color(0.11, 0.07, 0.04, 0.18))
	if ArcadeArt.draw_prop(self, "mole", "actor", Rect2(center - Vector2(radius * 1.42, radius * 1.78), Vector2(radius * 2.84, radius * 2.84)), tint.lightened(0.20)):
		if kind == "golden":
			draw_arc(center, radius * 1.28, 0, TAU, 28, Color(1.0, 0.88, 0.35, 0.78), maxf(2.0, radius * 0.10), true)
		elif kind == "chain":
			draw_arc(center, radius * 1.22, 0, TAU, 28, Color("#d7c8ff", 0.78), maxf(2.0, radius * 0.08), true)
		continue
	draw_circle(center, radius, tint)
	draw_circle(center + Vector2(-radius * 0.33, -radius * 0.10), radius * 0.12, Color("#412a1c"))
	draw_circle(center + Vector2(radius * 0.33, -radius * 0.10), radius * 0.12, Color("#412a1c"))
	draw_arc(center + Vector2(0, radius * 0.20), radius * 0.38, 0.18, PI - 0.18, 14, Color("#412a1c"), maxf(1.5, radius * 0.06), true)
	if kind == "golden":
		draw_arc(center, radius * 1.28, 0, TAU, 28, Color(1.0, 0.88, 0.35, 0.78), maxf(2.0, radius * 0.10), true)
	elif kind == "time":
		draw_string(PlaygroundUI.font(), center + Vector2(-radius * 0.25, radius * 0.62), "+时", HORIZONTAL_ALIGNMENT_LEFT, 36, maxi(10, int(radius * 0.32)), Color("#265f78"))
	elif kind == "chain":
		draw_arc(center, radius * 1.22, 0, TAU, 28, Color("#d7c8ff", 0.78), maxf(2.0, radius * 0.08), true)
	_draw_hat(center + Vector2(0, -radius * 0.82), radius * 1.05, tint.darkened(0.16))


func _draw_target(rects: Array[Rect2], raw: Dictionary, shake: Vector2) -> void:
	var hole := int(raw.get("hole", -1))
	if hole < 0 or hole >= rects.size():
		return
	var rect := rects[hole]
	var phase := str(raw.get("phase", "active"))
	var now := float(engine.state.get("elapsed", 0.0))
	if phase == "warning":
		var center := rect.get_center() + shake + Vector2(0, rect.size.y * 0.15)
		for index in 3:
			var angle := TAU * float(index) / 3.0 + now * 1.8
			draw_circle(center + Vector2(cos(angle), sin(angle) * 0.35) * rect.size.x * 0.27, 4.0, Color("#dbb07a"))
		draw_arc(rect.get_center() + shake, rect.size.x * 0.40, 0, TAU, 24, Color("#f7d789", 0.75), 3.0, true)
		return
	var offset := 0.0
	if phase == "emerging":
		offset = clampf((float(raw.get("activeAt", now)) - now) / maxf(0.08, float(raw.get("activeAt", now)) - float(raw.get("emergeAt", now))), 0.0, 1.0)
	elif phase == "retreating":
		offset = 0.55
	elif phase == "hit":
		offset = 0.12
	if phase == "hit":
		draw_circle(rect.get_center() + shake - Vector2(0, rect.size.y * 0.2), rect.size.x * 0.22, Color(1.0, 0.91, 0.52, 0.65))
		return
	_draw_mole(rects, raw, shake + Vector2(0, offset * rect.size.y))
	if str(raw.get("kind", "")) == "helmet" and not bool(raw.get("helmetBroken", false)):
		var center := rect.get_center() + shake - Vector2(0, rect.size.y * 0.24)
		draw_arc(center, rect.size.x * 0.26, PI, TAU, 20, Color("#71889c"), rect.size.x * 0.13, true)
		draw_line(center - Vector2(rect.size.x * 0.27, 0), center + Vector2(rect.size.x * 0.27, 0), Color("#c7d7e0"), 4.0, true)
	elif str(raw.get("kind", "")) == "burrower":
		draw_circle(rect.get_center() + shake + Vector2(rect.size.x * 0.18, -rect.size.y * 0.24), 5.0, Color("#d6ecff"))


func _draw_bomb(center: Vector2, scale: float) -> void:
	var radius := scale * 0.27
	draw_circle(center, radius, Color("#34363b"))
	draw_arc(center, radius * 1.18, 0, TAU, 28, Color("#e3b657", 0.82), maxf(2.0, radius * 0.08), true)
	draw_line(center + Vector2(radius * 0.55, -radius * 0.85), center + Vector2(radius * 1.05, -radius * 1.35), Color("#e3b657"), maxf(2.0, radius * 0.08), true)
	draw_circle(center + Vector2(radius * 1.10, -radius * 1.40), radius * 0.22, Color("#f2cf66"))


func _draw_hat(origin: Vector2, width: float, tint: Color) -> void:
	draw_colored_polygon(PackedVector2Array([
		origin + Vector2(-width * 0.52, 0),
		origin + Vector2(width * 0.52, 0),
		origin + Vector2(width * 0.32, -width * 0.28),
		origin + Vector2(-width * 0.32, -width * 0.28),
	]), tint)
	draw_rect(Rect2(origin + Vector2(-width * 0.72, -width * 0.04), Vector2(width * 1.44, width * 0.11)), tint.darkened(0.20))


func _draw_wave_progress() -> void:
	var wave := int(engine.state.get("wave", 1))
	var hits := int(engine.state.get("waveHits", 0))
	var target := int(engine.state.get("waveTarget", 8))
	var shields := int(engine.state.get("shields", 3))
	var hammer := float(engine.state.get("hammerCooldown", 0.0))
	var font := PlaygroundUI.font()
	var text := "第 %s 波 · 目标 %s/%s · 护盾 %s" % [wave, hits, target, shields]
	draw_string(font, Vector2(28, 40), text, HORIZONTAL_ALIGNMENT_LEFT, size.x - 150, 17, ArcadeArt.FOREGROUND)
	var bar := Rect2(28, 50, size.x - 56, 8)
	draw_style_box(PlaygroundUI.style(Color("#e5d3b9"), 4), bar)
	draw_style_box(PlaygroundUI.style(accent, 4), Rect2(bar.position, Vector2(bar.size.x * clampf(float(hits) / float(maxi(1, target)), 0.0, 1.0), bar.size.y)))
	if hammer > 0.0:
		draw_string(font, Vector2(size.x - 132, 40), "锤子回位", HORIZONTAL_ALIGNMENT_LEFT, 104, 14, Color("#8f5f34"))


func _draw_banner() -> void:
	if _wave_banner_time <= 0.0 or _wave_banner.is_empty():
		return
	var alpha := clampf(_wave_banner_time / 0.4, 0.0, 1.0)
	var font := PlaygroundUI.font()
	var width := font.get_string_size(_wave_banner, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x + 48.0
	var rect := Rect2(Vector2((size.x - width) * 0.5, 18), Vector2(width, 46))
	draw_style_box(PlaygroundUI.style(Color(0.15, 0.10, 0.06, 0.88 * alpha), 16), rect)
	draw_string(font, rect.position + Vector2(24, 30), _wave_banner, HORIZONTAL_ALIGNMENT_LEFT, width - 48, 22, Color(1, 0.94, 0.82, alpha))


func _draw_effects(shake: Vector2) -> void:
	for effect in _effects:
		if not bool(effect.get("active", false)):
			continue
		var ratio := clampf(float(effect.get("age", 0.0)) / maxf(0.05, float(effect.get("life", 0.4))), 0.0, 1.0)
		var position: Vector2 = effect.get("position", Vector2.ZERO)
		match str(effect.get("kind", "")):
			"hit":
				draw_arc(position + shake, float(effect.get("radius", 20.0)) * (0.5 + ratio), 0, TAU, 28, Color(1.0, 0.86, 0.42, (1.0 - ratio) * 0.78), maxf(2.0, 16.0 * (1.0 - ratio)), true)
				for index in 7:
					var angle := TAU * float(index) / 7.0 + float(effect.get("combo", 0)) * 0.23
					var radius := float(effect.get("radius", 20.0)) * (0.28 + ratio * 0.72)
					draw_circle(position + shake + Vector2(cos(angle), sin(angle)) * radius, maxf(1.2, 3.4 * (1.0 - ratio)), Color(1.0, 0.90, 0.50, 1.0 - ratio))
				draw_string(
					PlaygroundUI.font(),
					position + shake + Vector2(-45, -22.0 - ratio * 30.0),
					"+%s" % int(effect.get("value", 0)),
					HORIZONTAL_ALIGNMENT_CENTER,
					90,
					21,
					Color(0.37, 0.22, 0.08, 1.0 - ratio)
				)
				if int(effect.get("combo", 0)) >= 2:
					draw_string(
						PlaygroundUI.font(),
						position + shake + Vector2(-45, -46.0 - ratio * 28.0),
						"连击 x%s" % int(effect.get("combo", 0)),
						HORIZONTAL_ALIGNMENT_CENTER,
						90,
						15,
						Color(accent.darkened(0.18), 1.0 - ratio)
					)
			"bomb":
				draw_circle(position + shake, float(effect.get("radius", 26.0)) * (0.6 + ratio * 0.8), Color(1.0, 0.48, 0.28, (1.0 - ratio) * 0.38))
				draw_string(
					PlaygroundUI.font(),
					position + shake + Vector2(-54, -22.0 - ratio * 26.0),
					"-%s" % int(effect.get("penalty", 0)),
					HORIZONTAL_ALIGNMENT_CENTER,
					108,
					20,
					Color(0.55, 0.18, 0.13, 1.0 - ratio)
				)
			"chain":
				draw_line(position + shake, position + Vector2(float(effect.get("targetX", position.x)), float(effect.get("targetY", position.y))) + shake, Color("#d8c7ff", (1.0 - ratio) * 0.78), maxf(2.0, 10.0 * (1.0 - ratio)), true)
			"miss":
				draw_line(position + shake + Vector2(-16, 0), position + shake + Vector2(16, 0), Color("#e06f5f", (1.0 - ratio) * 0.80), 4.0, true)


func consume_events(events: Array) -> void:
	for raw in events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		var type := str(event.get("type", ""))
		var rects := _hole_rects()
		var hole := int(event.get("hole", -1))
		var position := rects[hole].get_center() if hole >= 0 and hole < rects.size() else size * 0.5
		match type:
			"hit":
				_add_effect("hit", position, 0.48, {
					"radius": rects[0].size.x * 0.34,
					"value": int(event.get("value", 0)),
					"combo": int(event.get("combo", 0)),
					"moleKind": str(event.get("kind", "normal")),
				})
			"bomb":
				_add_effect("bomb", position, 0.52, {
					"radius": rects[0].size.x * 0.46,
					"penalty": int(event.get("penalty", 0)),
				})
				_shake_time = 0.28
			"chain":
				_add_effect("chain", position, 0.42, {"targetX": position.x + 80.0, "targetY": position.y - 40.0})
			"miss":
				_add_effect("miss", position, 0.34, {})
				_shake_time = maxf(_shake_time, 0.16)
			"wave_clear":
				_wave_banner = "第 %s 波完成 +%s" % [int(event.get("wave", 1)), int(event.get("bonus", 0))]
				_wave_banner_time = 1.2
			"wave_timeout":
				_wave_banner = "时间到，护盾 -1"
				_wave_banner_time = 1.0
				_shake_time = 0.24
	queue_redraw()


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
		_effects.append({"active": false, "kind": "", "position": Vector2.ZERO, "age": 0.0, "life": 0.4, "radius": 20.0})
