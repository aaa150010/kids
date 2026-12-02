class_name JumpField
extends Control

signal charge_pressed
signal charge_released
signal charge_cancelled

var engine: JumpRules
var accent := Color("#b25f3f")
var soft := Color("#f5e1d7")
var interactive := true
var _pressed := false
var _touch_index := -1
var _last_touch_msec := -1000


func _ready() -> void:
	custom_minimum_size = Vector2(760, 520)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	resized.connect(queue_redraw)


func bind(value: JumpRules) -> void:
	engine = value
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


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		cancel_gesture()


func _draw() -> void:
	if engine == null or engine.state.is_empty():
		return
	draw_style_box(PlaygroundUI.style(PlaygroundUI.mix(soft, Color.WHITE, 0.24), 28, PlaygroundUI.mix(accent, Color.WHITE, 0.42), 2, 9, Color(0.08, 0.06, 0.04, 0.12)), Rect2(Vector2.ZERO, size))
	var sky := Rect2(18, 18, size.x - 36, size.y - 36)
	draw_style_box(PlaygroundUI.style(Color("#fffaf0"), 22, Color(accent, 0.15), 1), sky)
	for index in 5:
		var x := sky.position.x + fmod(float(index) * 0.21 + float(engine.state.get("camera", 0.0)) * 0.02, 1.0) * sky.size.x
		draw_circle(Vector2(x, sky.position.y + sky.size.y * (0.13 + float(index % 3) * 0.07)), sky.size.y * 0.045, Color(accent.lightened(0.72), 0.5))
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
		if rect.end.x < sky.position.x or rect.position.x > sky.end.x:
			continue
		draw_style_box(PlaygroundUI.style(accent.darkened(0.18), 8, accent.darkened(0.36), 2), Rect2(rect.position, Vector2(rect.size.x, 20)))
		draw_rect(Rect2(rect.position + Vector2(4, 4), Vector2(maxf(1.0, rect.size.x - 8), 4)), Color(1, 1, 1, 0.20))
	var player: Dictionary = engine.state.get("player", {})
	var px := sky.position.x + (float(player.get("x", 0.0)) - camera) * scale_x
	var py := sky.position.y + float(player.get("y", 0.74)) * scale_y
	var block_size := clampf(scale_x * 0.07, 24.0, 48.0)
	draw_style_box(PlaygroundUI.style(accent, 9, accent.darkened(0.35), 2), Rect2(Vector2(px - block_size * 0.5, py - block_size), Vector2(block_size, block_size)))
	draw_circle(Vector2(px - block_size * 0.17, py - block_size * 0.46), block_size * 0.08, Color("#fff8e8"))
	draw_circle(Vector2(px + block_size * 0.17, py - block_size * 0.46), block_size * 0.08, Color("#fff8e8"))
	if bool(player.get("charging", false)):
		var meter := Rect2(sky.position.x + 24, sky.end.y - 72, sky.size.x - 48, 22)
		draw_style_box(PlaygroundUI.style(Color("#e6d6c8"), 11), meter)
		draw_style_box(PlaygroundUI.style(accent, 11), Rect2(meter.position, Vector2(meter.size.x * float(player.get("charge", 0.0)), meter.size.y)))
		_text("松手起跳", Vector2(meter.get_center().x, meter.position.y - 12), 18, accent)
	if str(engine.state.get("phase", "")) == "ready":
		_text("按住屏幕蓄力，松手跳到下一块平台", Vector2(size.x * 0.5, sky.position.y + 38), 22, accent)
	elif str(engine.state.get("phase", "")) == "result":
		_text("本局结束 · 得分 %s" % int(engine.state.get("score", 0)), Vector2(size.x * 0.5, sky.position.y + 38), 24, accent)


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
