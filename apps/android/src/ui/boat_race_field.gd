class_name BoatRaceField
extends Control

var accent := Color("#2878c8")
var progress: Array = []
var current_player := 0
var feedback_correct := false
var _clock := 0.0
var _celebration := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size.y = 176
	set_process(true)


func update_race(values: Array, active: int, correct: bool = false) -> void:
	progress = values.duplicate()
	current_player = active
	if correct:
		_celebration = 0.75
	feedback_correct = false
	queue_redraw()


func _process(delta: float) -> void:
	if SceneTheme.reduced_motion() or _paused():
		return
	_clock += delta
	_celebration = maxf(0.0, _celebration - delta)
	queue_redraw()


func _draw() -> void:
	var bounds := Rect2(Vector2.ZERO, size)
	if bounds.size.y < 100.0:
		return
	draw_style_box(PlaygroundUI.style(Color("#c7eafa"), 24, Color("#d9f5ff"), 2), bounds)
	var horizon := size.y * 0.40
	draw_rect(Rect2(0, horizon, size.x, size.y - horizon), Color("#4daacf"))
	for island in 5:
		var center := Vector2(size.x * (0.10 + island * 0.19), horizon)
		draw_circle(center, 23.0, Color("#84b46d"))
		draw_circle(center + Vector2(6, -12), 13.0, Color("#77a965"))
	for lane in 2:
		var y := size.y * (0.58 + lane * 0.21)
		draw_line(Vector2(44, y + 20), Vector2(size.x - 40, y + 20), Color(1, 1, 1, 0.22), 2.0, true)
		for dash in 13:
			var x := 65.0 + dash * (size.x - 120.0) / 12.0
			draw_arc(Vector2(x, y + 21), 10, 0, PI, 12, Color(1, 1, 1, 0.40), 2.0, true)
		var amount := clampf(float(progress[lane]) if lane < progress.size() else 0.0, 0.0, 1.0)
		var boat_x := lerpf(75.0, size.x - 100.0, amount)
		var bounce := sin(_clock * 4.0 + lane) * 2.0
		if lane == current_player and _celebration > 0.0:
			bounce -= sin((1.0 - _celebration / 0.75) * PI) * 8.0
		_draw_boat(Vector2(boat_x, y + bounce), Color("#e7983d") if lane == 0 else Color("#637bd0"), lane == current_player)
	var finish_x := size.x - 53.0
	draw_line(Vector2(finish_x, horizon + 2), Vector2(finish_x, size.y - 16), Color("#fff3c4"), 5.0, true)
	for row in 4:
		for column in 2:
			var tint := Color("#fff9e9") if (row + column) % 2 == 0 else accent
			draw_rect(Rect2(finish_x - 8 + column * 10, horizon + 10 + row * 10, 10, 10), tint)
	var font := PlaygroundUI.font()
	draw_string(font, Vector2(24, 30), "答对一题，小船就向终点前进一步", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color("#204f70"))
	if progress.size() == 1:
		draw_string(font, Vector2(size.x - 145, 30), "一个人的航线", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color("#3f6c87"))


func _draw_boat(center: Vector2, tint: Color, active: bool) -> void:
	var scale_factor := 1.1 if active else 1.0
	var hull := PackedVector2Array([
		center + Vector2(-31, 1) * scale_factor,
		center + Vector2(31, 1) * scale_factor,
		center + Vector2(19, 18) * scale_factor,
		center + Vector2(-21, 18) * scale_factor,
	])
	draw_circle(center + Vector2(0, 18), 27.0, Color(0.05, 0.19, 0.28, 0.12))
	draw_colored_polygon(hull, tint)
	draw_polyline(PackedVector2Array([hull[0], hull[1], hull[2], hull[3], hull[0]]), tint.darkened(0.25), 2.0, true)
	draw_line(center + Vector2(0, 1), center + Vector2(0, -42) * scale_factor, Color("#805936"), 4.0, true)
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(3, -40) * scale_factor,
		center + Vector2(27, -8) * scale_factor,
		center + Vector2(3, -8) * scale_factor,
	]), Color("#fff6d4"))
	draw_circle(center + Vector2(-11, 9), 4.0, Color("#fff9e9"))
	if active:
		draw_arc(center + Vector2(0, -9), 44, PI * 1.12, PI * 1.88, 24, Color(1, 1, 1, 0.60), 2.0, true)


func _paused() -> bool:
	var owner := get_parent()
	while owner != null:
		if owner is NativeGameScreen:
			return owner.paused or owner.is_input_blocked()
		owner = owner.get_parent()
	return false
