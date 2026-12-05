class_name SpotBoard
extends Control

signal point_tapped(position: Vector2, touch_radius: float, side: String, player_index: int)
var player_index := 0

var scene: Dictionary = {}
var found_ids: Array = []
var hint_id := ""
var accent := Color("#526f88")
var interactive := true
var _clock := 0.0
var _wrong_at := Vector2(-1, -1)
var _wrong_remaining := 0.0
var _last_touch_msec := -1000
var _press_position := Vector2.ZERO
var _press_active := false
var _tap_ripples: Array = []
var _found_pulses: Array = []
var _scene_textures: Array = []
var _zoom := 1.0
var _view_center := Vector2(0.5, 0.5)
var _touches: Dictionary = {}
var _multi_touch_active := false
var _pinch_distance := 0.0
var _pinch_center := Vector2.ZERO
var _single_panning := false
var _last_drag_position := Vector2.ZERO
const MIN_TOUCH_DIAMETER := 44.0
const TAP_SLOP := 12.0
const MIN_ZOOM := 1.0
const MAX_ZOOM := 2.6


func _ready() -> void:
	custom_minimum_size = Vector2(720, 480)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	resized.connect(queue_redraw)


func configure(value: Dictionary, tint: Color = Color("#526f88")) -> void:
	scene = value.duplicate(true)
	accent = tint
	_scene_textures = []
	var scene_id := str(scene.get("id", ""))
	for side in ["left", "right"]:
		var path := "res://assets/spot/%s-%s.svg" % [scene_id, side]
		var texture: Texture2D = null
		if ResourceLoader.exists(path):
			texture = load(path) as Texture2D
		_scene_textures.append(texture)
	found_ids.clear()
	_found_pulses.clear()
	hint_id = ""
	interactive = true
	_wrong_at = Vector2(-1, -1)
	_wrong_remaining = 0.0
	_press_active = false
	_zoom = 1.0
	_view_center = Vector2(0.5, 0.5)
	_touches.clear()
	_multi_touch_active = false
	_single_panning = false
	set_process(false)
	queue_redraw()


func update_progress(found: Array, hint: String, wrong_at: Vector2 = Vector2(-1, -1)) -> void:
	var previous_found := found_ids.duplicate()
	found_ids = found.duplicate()
	for identifier in found_ids:
		if identifier in previous_found:
			continue
		var difference := _difference_by_id(str(identifier))
		if not difference.is_empty():
			_found_pulses.append({
				"point": Vector2(float(difference.get("x", 0.0)), float(difference.get("y", 0.0))),
				"radius": float(difference.get("radius", 0.08)),
				"started": _clock,
			})
	hint_id = hint
	if wrong_at.x >= 0.0 and wrong_at.y >= 0.0:
		_wrong_at = wrong_at
		_wrong_remaining = 0.65
	else:
		_wrong_at = Vector2(-1, -1)
		_wrong_remaining = 0.0
	set_process(not hint_id.is_empty() or _wrong_remaining > 0.0 or not _found_pulses.is_empty())
	queue_redraw()


func stop_interaction() -> void:
	interactive = false
	_touches.clear()
	_multi_touch_active = false
	_single_panning = false
	set_process(false)
	queue_redraw()


func reset_view() -> void:
	_zoom = 1.0
	_view_center = Vector2(0.5, 0.5)
	_touches.clear()
	_multi_touch_active = false
	_single_panning = false
	_press_active = false
	queue_redraw()


func _process(delta: float) -> void:
	if TabletopLayout.input_blocked(self):
		return
	_clock += delta
	_wrong_remaining = maxf(0.0, _wrong_remaining - delta)
	for index in range(_tap_ripples.size() - 1, -1, -1):
		var ripple: Dictionary = _tap_ripples[index]
		ripple.life = float(ripple.get("life", 0.0)) - delta
		if float(ripple.life) <= 0.0:
			_tap_ripples.remove_at(index)
		else:
			_tap_ripples[index] = ripple
	for index in range(_found_pulses.size() - 1, -1, -1):
		if _clock - float(_found_pulses[index].get("started", 0.0)) > 1.0:
			_found_pulses.remove_at(index)
	queue_redraw()
	if hint_id.is_empty() and _wrong_remaining <= 0.0 and _tap_ripples.is_empty() and _found_pulses.is_empty():
		set_process(false)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_CLOSE_REQUEST]:
		_press_active = false
		_touches.clear()
		_multi_touch_active = false
		_single_panning = false
		queue_redraw()


func panel_rects() -> Array:
	var margin := clampf(size.x * 0.014, 10.0, 20.0)
	var label_height := 34.0
	var gap := 16.0
	var panel_width := (size.x - margin * 2.0 - gap) * 0.5
	var panel_height := size.y - margin * 2.0 - label_height
	return [
		Rect2(Vector2(margin, margin + label_height), Vector2(panel_width, panel_height)),
		Rect2(Vector2(margin + panel_width + gap, margin + label_height), Vector2(panel_width, panel_height)),
	]


func normalized_at(point: Vector2) -> Dictionary:
	var rects := panel_rects()
	for side in rects.size():
		var rect := content_rect(rects[side])
		if rect.has_point(point):
			var view := (point - rect.position) / rect.size
			var scene_point := _view_center + (view - Vector2(0.5, 0.5)) / _zoom
			if scene_point.x < 0.0 or scene_point.x > 1.0 or scene_point.y < 0.0 or scene_point.y > 1.0:
				return {}
			return {
				"side": side,
				"x": scene_point.x,
				"y": scene_point.y,
			}
	return {}


func touch_radius_normalized() -> float:
	var rects := panel_rects()
	if rects.is_empty():
		return 0.06
	var rect := content_rect(rects[0])
	var shortest := maxf(1.0, minf(rect.size.x, rect.size.y))
	return clampf((MIN_TOUCH_DIAMETER * 0.5) / shortest / _zoom, 0.018, 0.2)


func content_rect(panel: Rect2) -> Rect2:
	var inset := clampf(minf(panel.size.x, panel.size.y) * 0.016, 6.0, 12.0)
	return panel.grow(-inset)


func _gui_input(event: InputEvent) -> void:
	if not interactive:
		return
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		if event.pressed:
			_touches[event.index] = event.position
			if _touches.size() >= 2:
				_multi_touch_active = true
				_press_active = false
				_single_panning = false
				_begin_multi_touch()
			else:
				_press_position = event.position
				_last_drag_position = event.position
				_single_panning = false
				_press_active = true
		else:
			_touches.erase(event.index)
			if event.canceled:
				_press_active = false
				_single_panning = false
				_multi_touch_active = _touches.size() >= 2
				accept_event()
				return
			if _multi_touch_active:
				if _touches.size() < 2:
					_multi_touch_active = false
				_press_active = false
				_single_panning = false
				accept_event()
				return
			_release_tap(event.position)
			_press_active = false
			_single_panning = false
		accept_event()
	elif event is InputEventScreenDrag:
		_last_touch_msec = Time.get_ticks_msec()
		if _touches.has(event.index):
			_touches[event.index] = event.position
		if _multi_touch_active or _touches.size() >= 2:
			_update_multi_touch()
			accept_event()
			return
		if _press_active and _press_position.distance_to(event.position) > TAP_SLOP:
			_press_active = false
			_single_panning = _zoom > 1.01
		if _single_panning:
			var rect := content_rect(panel_rects()[0])
			_view_center -= (event.position - _last_drag_position) / Vector2(maxf(1.0, rect.size.x), maxf(1.0, rect.size.y)) / _zoom
			_clamp_view()
			_last_drag_position = event.position
			queue_redraw()
			accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if event.pressed:
			_press_position = event.position
			_last_drag_position = event.position
			_single_panning = false
			_press_active = true
		else:
			_release_tap(event.position)
			_press_active = false
			_single_panning = false
	elif event is InputEventMouseMotion and _press_active:
		if _press_position.distance_to(event.position) > TAP_SLOP:
			_press_active = false
			_single_panning = _zoom > 1.01
	elif event is InputEventMouseMotion and _single_panning:
		var rect := content_rect(panel_rects()[0])
		_view_center -= (event.position - _last_drag_position) / Vector2(maxf(1.0, rect.size.x), maxf(1.0, rect.size.y)) / _zoom
		_clamp_view()
		_last_drag_position = event.position
		queue_redraw()
		accept_event()
	elif event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and event.pressed:
		var factor := 1.14 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.88
		_zoom_around(event.position, factor)
		accept_event()
	elif event is InputEventMagnifyGesture:
		_zoom_around(event.position, event.factor)
		accept_event()


func _release_tap(point: Vector2) -> void:
	if not _press_active or _press_position.distance_to(point) > TAP_SLOP:
		return
	_emit_tap(point)


func _begin_multi_touch() -> void:
	var values: Array = _touches.values()
	if values.size() < 2:
		return
	var first: Vector2 = values[0]
	var second: Vector2 = values[1]
	_pinch_distance = first.distance_to(second)
	_pinch_center = (first + second) * 0.5


func _update_multi_touch() -> void:
	var values: Array = _touches.values()
	if values.size() < 2:
		return
	var first: Vector2 = values[0]
	var second: Vector2 = values[1]
	var distance := first.distance_to(second)
	var center := (first + second) * 0.5
	var rect := content_rect(panel_rects()[0])
	if _pinch_distance > 0.0:
		_zoom = clampf(_zoom * distance / _pinch_distance, MIN_ZOOM, MAX_ZOOM)
	_view_center -= (center - _pinch_center) / Vector2(maxf(1.0, rect.size.x), maxf(1.0, rect.size.y)) / _zoom
	_clamp_view()
	_pinch_distance = distance
	_pinch_center = center
	queue_redraw()


func _zoom_around(screen_point: Vector2, factor: float) -> void:
	var rects := panel_rects()
	var rect := content_rect(rects[0] if not rects.is_empty() else Rect2())
	for candidate in rects:
		var content := content_rect(candidate)
		if content.has_point(screen_point):
			rect = content
			break
	if not rect.has_point(screen_point):
		screen_point = rect.get_center()
	var safe_size := Vector2(maxf(1.0, rect.size.x), maxf(1.0, rect.size.y))
	var before := _view_center + ((screen_point - rect.position) / safe_size - Vector2(0.5, 0.5)) / _zoom
	_zoom = clampf(_zoom * factor, MIN_ZOOM, MAX_ZOOM)
	_view_center = before - ((screen_point - rect.position) / safe_size - Vector2(0.5, 0.5)) / _zoom
	_clamp_view()
	queue_redraw()


func _clamp_view() -> void:
	var half := Vector2(0.5, 0.5) / _zoom
	_view_center.x = clampf(_view_center.x, half.x, 1.0 - half.x)
	_view_center.y = clampf(_view_center.y, half.y, 1.0 - half.y)


func _emit_tap(point: Vector2) -> void:
	var local := normalized_at(point)
	if local.is_empty():
		return
	_tap_ripples.append({
		"position": point,
		"life": 0.36,
		"color": accent,
	})
	set_process(true)
	point_tapped.emit(
		Vector2(float(local.x), float(local.y)),
		touch_radius_normalized(),
		"left" if int(local.side) == 0 else "right",
		player_index
	)


func _draw() -> void:
	ArcadeArt.draw_backdrop(self, "spot", Rect2(Vector2.ZERO, size), 0.08, Vector2(0.50, 0.48))
	draw_style_box(PlaygroundUI.style(Color(0.025, 0.035, 0.045, 0.42), 18, Color(accent, 0.58), 2, 7, Color(0, 0, 0, 0.20)), Rect2(Vector2.ZERO, size))
	var font := PlaygroundUI.font()
	for side in 2:
		var rect: Rect2 = panel_rects()[side]
		var label := "原图 · 仔细看" if side == 0 else "变化图 · 找不同"
		draw_string(font, Vector2(rect.position.x + 6.0, rect.position.y - 11.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, ArcadeArt.FOREGROUND)
		_draw_panel(rect, side)
	var divider: float = panel_rects()[0].end.x + 8.0
	draw_line(Vector2(divider, panel_rects()[0].position.y), Vector2(divider, panel_rects()[0].end.y), Color(accent, 0.72), 2.0, true)
	for ripple in _tap_ripples:
		var life := clampf(float(ripple.get("life", 0.0)) / 0.36, 0.0, 1.0)
		var center: Vector2 = ripple.position
		draw_arc(center, 12.0 + (1.0 - life) * 34.0, 0, TAU, 32, Color(ripple.get("color", accent), life * 0.55), 2.0, true)
	_draw_progress_markers()


func _draw_progress_markers() -> void:
	var rects := panel_rects()
	if rects.size() < 2:
		return
	for pulse in _found_pulses:
		var age := _clock - float(pulse.get("started", 0.0))
		if age < 0.0 or age > 1.0:
			continue
		var ratio := clampf(age / 1.0, 0.0, 1.0)
		var radius := float(pulse.get("radius", 0.08))
		for side in 2:
			var content := content_rect(rects[side])
			var scene_point: Vector2 = pulse.get("point", Vector2(0.5, 0.5))
			var center := _point_in_view(content, {"x": scene_point.x, "y": scene_point.y})
			var pixel_radius := radius * minf(content.size.x, content.size.y) * _zoom
			draw_arc(center, pixel_radius * (0.82 + ratio * 0.55), 0, TAU, 36, Color(accent, 0.66 * (1.0 - ratio)), 3.0, true)
			draw_circle(center, maxf(2.0, pixel_radius * (1.0 - ratio) * 0.20), Color("#fff0a6", 0.62 * (1.0 - ratio)))
	var hint := _difference_by_id(hint_id)
	if not hint.is_empty():
		for side in 2:
			var content := content_rect(rects[side])
			var center := _point_in_view(content, {"x": float(hint.get("x", 0.5)), "y": float(hint.get("y", 0.5))})
			var radius := float(hint.get("radius", 0.08)) * minf(content.size.x, content.size.y) * _zoom
			var pulse := 0.5 + 0.5 * sin(_clock * 6.0)
			draw_arc(center, radius * (1.05 + pulse * 0.14), 0, TAU, 40, Color("#f5cf4d", 0.54 + pulse * 0.26), 4.0, true)
			draw_line(center + Vector2(radius * 0.62, radius * 0.62), center + Vector2(radius * 1.12, radius * 1.12), Color("#8d6b25", 0.72), 6.0, true)
			draw_circle(center + Vector2(radius * 1.12, radius * 1.12), radius * 0.23, Color("#ecdaa2", 0.28))
	if _wrong_remaining > 0.0:
		for side in 2:
			var point := _wrong_at
			if point.x < 0.0:
				continue
			var content := content_rect(rects[side])
			var center := _point_in_view(content, {"x": point.x, "y": point.y})
			var strength := clampf(_wrong_remaining / 0.65, 0.0, 1.0)
			var size := 15.0 + (1.0 - strength) * 10.0
			draw_arc(center, size, 0, TAU, 28, Color("#c45c47", 0.78 * strength), 3.0, true)
			draw_line(center + Vector2(-size * 0.42, -size * 0.42), center + Vector2(size * 0.42, size * 0.42), Color("#c45c47", strength), 3.0, true)
			draw_line(center + Vector2(size * 0.42, -size * 0.42), center + Vector2(-size * 0.42, size * 0.42), Color("#c45c47", strength), 3.0, true)


func _difference_by_id(identifier: String) -> Dictionary:
	if identifier.is_empty():
		return {}
	for raw in scene.get("differences", []):
		if raw is Dictionary and str(raw.get("id", "")) == identifier:
			return raw
	return {}


func _draw_panel(rect: Rect2, side: int) -> void:
	var theme_name := str(scene.get("theme", "forest"))
	var sky := Color("#dff3e3")
	var ground := Color("#b8d99a")
	match theme_name:
		"beach":
			sky = Color("#d9f3ff")
			ground = Color("#99d8ef")
		"space":
			sky = Color("#141d44")
			ground = Color("#232b59")
		"kitchen":
			sky = Color("#ffe8ce")
			ground = Color("#e9cda9")
		"garden":
			sky = Color("#e7f6dc")
			ground = Color("#b9db8d")
		"classroom":
			sky = Color("#edf2fb")
			ground = Color("#cbd9ea")
		"farm":
			sky = Color("#eaf6d1")
			ground = Color("#c3da8b")
		"castle":
			sky = Color("#e9ddf5")
			ground = Color("#cbb8de")
	draw_style_box(PlaygroundUI.style(PlaygroundUI.mix(accent, Color.WHITE, 0.94), 22, PlaygroundUI.mix(accent, Color.WHITE, 0.52), 2), rect)
	var picture := content_rect(rect)
	draw_rect(picture.grow(5.0), Color(0.16, 0.12, 0.08, 0.08))
	if side < _scene_textures.size() and _scene_textures[side] is Texture2D:
		var texture: Texture2D = _scene_textures[side]
		var texture_size := texture.get_size()
		var region_size := texture_size / _zoom
		var region_position := (_view_center - Vector2(0.5, 0.5) / _zoom) * texture_size
		region_position.x = clampf(region_position.x, 0.0, maxf(0.0, texture_size.x - region_size.x))
		region_position.y = clampf(region_position.y, 0.0, maxf(0.0, texture_size.y - region_size.y))
		draw_texture_rect_region(texture, picture, Rect2(region_position, region_size))
	else:
		draw_rect(picture, sky)
		var ground_rect := Rect2(picture.position + Vector2(0, picture.size.y * 0.7), Vector2(picture.size.x, picture.size.y * 0.3))
		draw_rect(ground_rect, ground)
		_draw_backdrop(theme_name, picture, side)
		var objects: Variant = scene.get("objects", [])
		if objects is Array:
			for object in objects:
				if not object is Dictionary:
					continue
				_draw_scene_object(picture, object, side)
	var differences: Variant = scene.get("differences", [])
	if differences is Array:
		for difference in differences:
			if not difference is Dictionary:
				continue
			var identifier := str(difference.get("id", ""))
			var center := _point_in_view(picture, difference)
			var radius := maxf(18.0, float(difference.get("radius", 0.07)) * minf(picture.size.x, picture.size.y) * _zoom)
			if not picture.grow(radius).has_point(center):
				continue
			if identifier in found_ids:
				draw_arc(center, radius, 0.0, TAU, 40, accent, 4.0, true)
				draw_circle(center, 6.0, accent)
			elif identifier == hint_id:
				draw_arc(center, radius + 4.0 + sin(_clock * 7.0) * 4.0, 0.0, TAU, 40, Color("#e7b04b"), 4.0, true)
	if _wrong_remaining > 0.0:
		var wrong_center := _point_in_view(picture, {"x": _wrong_at.x, "y": _wrong_at.y})
		if picture.grow(24.0).has_point(wrong_center):
			draw_arc(wrong_center, 21.0, 0.0, TAU, 24, Color("#d66b52"), 3.0, true)
	draw_rect(picture, PlaygroundUI.mix(accent, Color.WHITE, 0.35), false, 1.0)
	if _zoom > 1.01:
		var zoom_text := "%.1f×" % _zoom
		var badge := Rect2(picture.end - Vector2(58, 28), Vector2(50, 24))
		draw_style_box(PlaygroundUI.style(Color(1, 1, 1, 0.88), 10, accent, 1), badge)
		var width := PlaygroundUI.font().get_string_size(zoom_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		draw_string(PlaygroundUI.font(), badge.position + Vector2((badge.size.x - width) * 0.5, 17), zoom_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, accent)


func _draw_backdrop(theme_name: String, rect: Rect2, side: int) -> void:
	match theme_name:
		"forest", "garden", "farm":
			draw_circle(rect.position + Vector2(rect.size.x * 0.82, rect.size.y * 0.18), minf(rect.size.x, rect.size.y) * 0.075, Color("#f2ce5d"))
			draw_circle(rect.position + Vector2(rect.size.x * 0.72, rect.size.y * 0.2), minf(rect.size.x, rect.size.y) * 0.045, Color("#fff4ba"))
		"beach":
			draw_circle(rect.position + Vector2(rect.size.x * 0.82, rect.size.y * 0.18), minf(rect.size.x, rect.size.y) * 0.07, Color("#f1c84e"))
			draw_rect(Rect2(rect.position + Vector2(0, rect.size.y * 0.62), Vector2(rect.size.x, rect.size.y * 0.08)), Color("#84cce4"))
		"space":
			for index in 12:
				var px := rect.position.x + fmod(float(index * 73 + side * 19), rect.size.x)
				var py := rect.position.y + fmod(float(index * 41 + 17), rect.size.y * 0.6)
				draw_circle(Vector2(px, py), 1.5 + float(index % 3), Color("#f6df8b"))
		"kitchen":
			draw_rect(Rect2(rect.position + Vector2(0, rect.size.y * 0.7), Vector2(rect.size.x, rect.size.y * 0.3)), Color("#e5c59b"))
			for index in 4:
				draw_line(rect.position + Vector2(0, rect.size.y * (0.72 + index * 0.06)), rect.position + Vector2(rect.size.x, rect.size.y * (0.72 + index * 0.06)), Color("#c89e6b"), 1.0, true)
		"classroom":
			draw_rect(Rect2(rect.position + Vector2(0, rect.size.y * 0.69), Vector2(rect.size.x, rect.size.y * 0.31)), Color("#c3d2e4"))
			for index in 5:
				draw_line(rect.position + Vector2(0, rect.size.y * (0.75 + index * 0.045)), rect.position + Vector2(rect.size.x, rect.size.y * (0.75 + index * 0.045)), Color("#aebfd3"), 1.0, true)
		"castle":
			draw_rect(Rect2(rect.position + Vector2(0, rect.size.y * 0.66), Vector2(rect.size.x, rect.size.y * 0.34)), Color("#c7b3da"))
			for index in 3:
				draw_rect(Rect2(rect.position + Vector2(rect.size.x * (0.1 + index * 0.3), rect.size.y * 0.08), Vector2(rect.size.x * 0.16, rect.size.y * 0.24)), Color("#d5c1e6"))


func _draw_scene_object(rect: Rect2, object: Dictionary, side: int) -> void:
	var visible_value: Variant = _property(object, side, "visible", true)
	if visible_value is bool and not visible_value:
		return
	var center := _point_in_view(rect, object)
	var u := maxf(12.0, float(_property(object, side, "size", 0.12)) * minf(rect.size.x, rect.size.y) * _zoom)
	if not rect.grow(u).has_point(center):
		return
	var color := PlaygroundUI.color(str(_property(object, side, "color", "#ffffff")))
	var angle := deg_to_rad(float(_property(object, side, "angle", 0.0)))
	var flip_value: Variant = _property(object, side, "flip", false)
	var sx := -1.0 if bool(flip_value) else 1.0
	draw_set_transform(center + Vector2(0, u * 0.28), 0.0, Vector2(1.0, 0.32))
	draw_circle(Vector2.ZERO, u * 0.52, Color(0.12, 0.10, 0.06, 0.12))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_set_transform(center, angle, Vector2(sx, 1.0))
	_draw_object_shape(str(_property(object, side, "kind", "circle")), u, color)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_object_shape(kind: String, u: float, color: Color) -> void:
	var ink := PlaygroundUI.mix(color, Color.BLACK, 0.38)
	match kind:
		"tree":
			draw_rect(Rect2(Vector2(-u * 0.1, 0.0), Vector2(u * 0.2, u * 0.48)), Color("#9b6b3f"))
			draw_circle(Vector2(0, -u * 0.25), u * 0.34, color)
			draw_circle(Vector2(-u * 0.24, -u * 0.1), u * 0.24, color)
			draw_circle(Vector2(u * 0.24, -u * 0.1), u * 0.24, color)
		"bush":
			draw_circle(Vector2(-u * 0.22, 0), u * 0.26, color)
			draw_circle(Vector2(0, -u * 0.1), u * 0.32, color)
			draw_circle(Vector2(u * 0.24, 0), u * 0.25, color)
		"flower":
			draw_line(Vector2(0, u * 0.42), Vector2(0, 0), Color("#4f8b4a"), 3.0, true)
			for index in 5:
				draw_circle(Vector2(cos(TAU * index / 5.0), sin(TAU * index / 5.0)) * u * 0.2, u * 0.13, color)
			draw_circle(Vector2.ZERO, u * 0.1, Color("#f2c84d"))
		"cloud":
			draw_circle(Vector2(-u * 0.23, u * 0.02), u * 0.2, color)
			draw_circle(Vector2(0, -u * 0.08), u * 0.28, color)
			draw_circle(Vector2(u * 0.24, u * 0.02), u * 0.2, color)
		"rain":
			for index in 5:
				var drop_x := -u * 0.36 + float(index) * u * 0.18
				draw_line(Vector2(drop_x, -u * 0.1), Vector2(drop_x - u * 0.08, u * 0.4), color, maxf(2.0, u * 0.04), true)
		"sun":
			draw_circle(Vector2.ZERO, u * 0.3, color)
			for index in 8:
				var direction := Vector2.RIGHT.rotated(TAU * index / 8.0)
				draw_line(direction * u * 0.38, direction * u * 0.5, color, 3.0, true)
		"moon":
			draw_circle(Vector2.ZERO, u * 0.34, color)
			draw_circle(Vector2(u * 0.13, -u * 0.05), u * 0.28, Color("#141d44"))
		"star":
			var points := PackedVector2Array()
			for index in 10:
				var radius := u * 0.44 if index % 2 == 0 else u * 0.2
				var angle := -PI * 0.5 + index * PI / 5.0
				points.append(Vector2(cos(angle), sin(angle)) * radius)
			draw_colored_polygon(points, color)
		"bird":
			draw_circle(Vector2.ZERO, u * 0.18, color)
			draw_line(Vector2(-u * 0.1, 0), Vector2(-u * 0.4, -u * 0.1), color, 4.0, true)
			draw_line(Vector2(u * 0.1, 0), Vector2(u * 0.4, -u * 0.1), color, 4.0, true)
			draw_circle(Vector2(u * 0.12, -u * 0.07), 2.5, ink)
		"kite":
			draw_colored_polygon(PackedVector2Array([Vector2(0, -u * 0.45), Vector2(u * 0.35, 0), Vector2(0, u * 0.42), Vector2(-u * 0.35, 0)]), color)
			draw_line(Vector2(0, u * 0.42), Vector2(u * 0.12, u * 0.7), ink, 2.0, true)
			draw_line(Vector2(u * 0.12, u * 0.7), Vector2(-u * 0.05, u * 0.88), ink, 2.0, true)
		"fish":
			draw_circle(Vector2.ZERO, u * 0.3, color)
			draw_colored_polygon(PackedVector2Array([Vector2(u * 0.25, 0), Vector2(u * 0.48, -u * 0.2), Vector2(u * 0.48, u * 0.2)]), color)
			draw_circle(Vector2(-u * 0.1, -u * 0.06), 2.0, ink)
		"shell":
			draw_arc(Vector2.ZERO, u * 0.34, PI, TAU, 24, color, 8.0, true)
			for index in 4:
				draw_line(Vector2(0, u * 0.28), Vector2(cos(PI + index * PI / 4.0), sin(PI + index * PI / 4.0)) * u * 0.3, color, 2.0, true)
		"boat":
			draw_colored_polygon(PackedVector2Array([Vector2(-u * 0.42, 0), Vector2(u * 0.42, 0), Vector2(u * 0.28, u * 0.22), Vector2(-u * 0.28, u * 0.22)]), color)
			draw_line(Vector2(0, -u * 0.5), Vector2(0, 0), ink, 2.0, true)
			draw_colored_polygon(PackedVector2Array([Vector2(0, -u * 0.45), Vector2(u * 0.3, 0), Vector2(0, 0)]), Color("#fffaf0"))
		"rocket":
			draw_colored_polygon(PackedVector2Array([Vector2(0, -u * 0.5), Vector2(u * 0.22, u * 0.18), Vector2(0, u * 0.34), Vector2(-u * 0.22, u * 0.18)]), color)
			draw_colored_polygon(PackedVector2Array([Vector2(-u * 0.2, u * 0.08), Vector2(-u * 0.42, u * 0.28), Vector2(-u * 0.18, u * 0.28)]), Color("#e58a3f"))
			draw_circle(Vector2(0, -u * 0.12), u * 0.08, Color("#b9e7f3"))
		"tractor":
			draw_rect(Rect2(Vector2(-u * 0.32, -u * 0.24), Vector2(u * 0.52, u * 0.34)), color)
			draw_rect(Rect2(Vector2(-u * 0.12, -u * 0.4), Vector2(u * 0.25, u * 0.22)), PlaygroundUI.mix(color, Color.WHITE, 0.24))
			draw_circle(Vector2(-u * 0.26, u * 0.24), u * 0.18, ink)
			draw_circle(Vector2(u * 0.3, u * 0.24), u * 0.14, ink)
			draw_circle(Vector2(-u * 0.26, u * 0.24), u * 0.08, Color("#f1d17c"))
			draw_circle(Vector2(u * 0.3, u * 0.24), u * 0.06, Color("#f1d17c"))
		"planet":
			draw_circle(Vector2.ZERO, u * 0.34, color)
			draw_arc(Vector2.ZERO, u * 0.44, -PI * 0.16, PI * 1.16, 28, Color("#f0d58a"), 3.0, true)
		"book":
			draw_rect(Rect2(Vector2(-u * 0.42, -u * 0.3), Vector2(u * 0.42, u * 0.6)), color)
			draw_rect(Rect2(Vector2(0, -u * 0.3), Vector2(u * 0.42, u * 0.6)), PlaygroundUI.mix(color, Color.WHITE, 0.18))
			draw_line(Vector2(0, -u * 0.3), Vector2(0, u * 0.3), ink, 2.0, true)
		"cup":
			draw_rect(Rect2(Vector2(-u * 0.25, -u * 0.22), Vector2(u * 0.5, u * 0.44)), color)
			draw_arc(Vector2(u * 0.28, 0), u * 0.18, -PI * 0.5, PI * 0.5, 16, ink, 3.0, true)
		"lamp":
			draw_colored_polygon(PackedVector2Array([Vector2(-u * 0.3, -u * 0.25), Vector2(u * 0.3, -u * 0.25), Vector2(u * 0.18, 0), Vector2(-u * 0.18, 0)]), color)
			draw_line(Vector2(0, 0), Vector2(0, u * 0.28), ink, 3.0, true)
			draw_line(Vector2(-u * 0.22, u * 0.28), Vector2(u * 0.22, u * 0.28), ink, 3.0, true)
		"cat":
			draw_circle(Vector2.ZERO, u * 0.3, color)
			draw_colored_polygon(PackedVector2Array([Vector2(-u * 0.24, -u * 0.18), Vector2(-u * 0.12, -u * 0.48), Vector2(0, -u * 0.2)]), color)
			draw_colored_polygon(PackedVector2Array([Vector2(u * 0.24, -u * 0.18), Vector2(u * 0.12, -u * 0.48), Vector2(0, -u * 0.2)]), color)
			draw_circle(Vector2(-u * 0.1, -u * 0.03), 2.5, ink)
			draw_circle(Vector2(u * 0.1, -u * 0.03), 2.5, ink)
		"apple":
			draw_circle(Vector2.ZERO, u * 0.34, color)
			draw_line(Vector2(0, -u * 0.25), Vector2(u * 0.06, -u * 0.45), ink, 3.0, true)
			draw_circle(Vector2(u * 0.12, -u * 0.38), u * 0.1, Color("#70a94e"))
		"mushroom":
			draw_rect(Rect2(Vector2(-u * 0.12, 0), Vector2(u * 0.24, u * 0.35)), Color("#f1dfc0"))
			draw_arc(Vector2(0, 0), u * 0.34, PI, TAU, 20, color, u * 0.3, true)
			draw_circle(Vector2(-u * 0.12, -u * 0.12), u * 0.06, Color("#fff4dc"))
		"house":
			draw_rect(Rect2(Vector2(-u * 0.36, -u * 0.05), Vector2(u * 0.72, u * 0.45)), color)
			draw_colored_polygon(PackedVector2Array([Vector2(-u * 0.48, -u * 0.05), Vector2(0, -u * 0.48), Vector2(u * 0.48, -u * 0.05)]), PlaygroundUI.mix(color, Color.BLACK, 0.18))
			draw_rect(Rect2(Vector2(-u * 0.08, u * 0.16), Vector2(u * 0.16, u * 0.24)), Color("#8b5c3d"))
		"butterfly":
			draw_circle(Vector2(-u * 0.2, 0), u * 0.2, color)
			draw_circle(Vector2(u * 0.2, 0), u * 0.2, PlaygroundUI.mix(color, Color.WHITE, 0.18))
			draw_line(Vector2(0, -u * 0.2), Vector2(0, u * 0.28), ink, 2.0, true)
		"ball":
			draw_circle(Vector2.ZERO, u * 0.32, color)
			draw_arc(Vector2.ZERO, u * 0.32, -0.8, 0.8, 12, Color("#fffaf0"), 2.0, true)
			draw_arc(Vector2.ZERO, u * 0.32, PI - 0.8, PI + 0.8, 12, Color("#fffaf0"), 2.0, true)
		"robot":
			draw_rect(Rect2(Vector2(-u * 0.26, -u * 0.3), Vector2(u * 0.52, u * 0.5)), color)
			draw_rect(Rect2(Vector2(-u * 0.14, -u * 0.44), Vector2(u * 0.28, u * 0.14)), PlaygroundUI.mix(color, Color.WHITE, 0.25))
			draw_circle(Vector2(-u * 0.1, -u * 0.1), 3.0, ink)
			draw_circle(Vector2(u * 0.1, -u * 0.1), 3.0, ink)
		"bucket":
			draw_colored_polygon(PackedVector2Array([Vector2(-u * 0.3, -u * 0.2), Vector2(u * 0.3, -u * 0.2), Vector2(u * 0.2, u * 0.3), Vector2(-u * 0.2, u * 0.3)]), color)
			draw_line(Vector2(-u * 0.16, -u * 0.2), Vector2(0, -u * 0.45), ink, 2.0, true)
		"crab":
			draw_circle(Vector2.ZERO, u * 0.27, color)
			for side in [-1.0, 1.0]:
				draw_line(Vector2(side * u * 0.2, u * 0.1), Vector2(side * u * 0.42, u * 0.28), color, 2.0, true)
				draw_circle(Vector2(side * u * 0.28, -u * 0.12), u * 0.08, color)
			draw_circle(Vector2(-u * 0.1, -u * 0.08), 2.0, ink)
			draw_circle(Vector2(u * 0.1, -u * 0.08), 2.0, ink)
		"flag":
			draw_line(Vector2(-u * 0.22, -u * 0.42), Vector2(-u * 0.22, u * 0.4), ink, 2.0, true)
			draw_colored_polygon(PackedVector2Array([Vector2(-u * 0.2, -u * 0.38), Vector2(u * 0.34, -u * 0.22), Vector2(-u * 0.2, -u * 0.04)]), color)
		"rock":
			draw_colored_polygon(PackedVector2Array([Vector2(-u * 0.35, u * 0.28), Vector2(-u * 0.18, -u * 0.18), Vector2(u * 0.14, -u * 0.3), Vector2(u * 0.38, u * 0.24)]), color)
		_:
			draw_circle(Vector2.ZERO, u * 0.3, color)


func _property(object: Dictionary, side: int, key: String, fallback: Variant) -> Variant:
	var override_value: Variant = object.get("right" if side == 1 else "left", {})
	if override_value is Dictionary and override_value.has(key):
		return override_value[key]
	return object.get(key, fallback)


func _point_in_view(rect: Rect2, value: Dictionary) -> Vector2:
	var scene_point := Vector2(float(value.get("x", 0.0)), float(value.get("y", 0.0)))
	var view := (scene_point - _view_center) * _zoom + Vector2(0.5, 0.5)
	return rect.position + view * rect.size
