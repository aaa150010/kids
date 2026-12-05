class_name MazeField
extends Control

signal direction_selected(direction: String)
signal direction_released(seat: int)
signal direction_held(seat: int, direction: String)

const DIRECTIONS := ["up", "down", "left", "right"]
const DIRECTION_NAMES := {
	"up": "上",
	"down": "下",
	"left": "左",
	"right": "右",
}
const MIN_TOUCH := 48.0

var level: Dictionary = {}
var state: Dictionary = {}
var accent := Color("#5d7436")
var soft := Color("#edf2dd")
var interactive := true

var _map_rect := Rect2()
var _origin := Vector2.ZERO
var _cell_size := 1.0
var _dpad_rects: Dictionary = {}
var _presses: Dictionary = {}
var _last_touch_msec := -1000
var _hold_delay := 0.0
var _hold_timer := 0.0
var _clock := 0.0
var _trail: Array = []
var _effect_pulses: Array = []
var _blocked_cell := Vector2i(-1, -1)
var _blocked_started := -100.0
var _goal_ready_started := -100.0
var _held_seats: Dictionary = {}


func _ready() -> void:
	custom_minimum_size = Vector2(760, 500)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	resized.connect(_layout)
	_layout()


func configure(value: Dictionary, tint: Color, soft_tint: Color) -> void:
	level = value.duplicate(true)
	accent = tint
	soft = soft_tint
	state = {}
	interactive = true
	_held_seats.clear()
	_presses.clear()
	_trail.clear()
	_effect_pulses.clear()
	_blocked_cell = Vector2i(-1, -1)
	_goal_ready_started = -100.0
	_layout()
	queue_redraw()


func set_state(value: Dictionary) -> void:
	var previous_player: Vector2i = _point(state.get("player", {})) if not state.is_empty() else Vector2i(-1, -1)
	var previous_keys: Array = state.get("keysCollected", []) if not state.is_empty() else []
	var previous_doors: Array = state.get("doorsOpen", []) if not state.is_empty() else []
	var previous_goal_ready := bool(state.get("_goalReady", false)) if not state.is_empty() else false
	state = value.duplicate(true)
	var next_player: Vector2i = _point(state.get("player", {}))
	if previous_player.x >= 0 and next_player != previous_player:
		_trail.append({"cell": previous_player, "started": _clock})
		while _trail.size() > 12:
			_trail.pop_front()
	if state.get("level") is Dictionary:
		level = state.level.duplicate(true)
	for identifier in state.get("keysCollected", []):
		if identifier in previous_keys:
			continue
		var key_position := _definition_position(level.get("keys", []), str(identifier))
		if key_position.x >= 0:
			_effect_pulses.append({"kind": "key", "cell": key_position, "started": _clock})
	for identifier in state.get("doorsOpen", []):
		if identifier in previous_doors:
			continue
		var door_position := _definition_position(level.get("doors", []), str(identifier))
		if door_position.x >= 0:
			_effect_pulses.append({"kind": "door", "cell": door_position, "started": _clock})
	var goal_ready := bool(state.get("_goalReady", false))
	if goal_ready and not previous_goal_ready:
		_goal_ready_started = _clock
	_layout()
	queue_redraw()


func set_interaction_enabled(value: bool) -> void:
	interactive = value
	if not value:
		cancel_gesture()
	queue_redraw()


func cancel_gesture() -> void:
	for seat in _held_seats.keys():
		direction_released.emit(int(seat))
	_held_seats.clear()
	_presses.clear()
	queue_redraw()


func _process(delta: float) -> void:
	if TabletopLayout.input_blocked(self):
		if not _presses.is_empty():
			cancel_gesture()
		return
	_clock += delta
	for index in range(_trail.size() - 1, -1, -1):
		if _clock - float(_trail[index].get("started", 0.0)) > 1.1:
			_trail.remove_at(index)
	for index in range(_effect_pulses.size() - 1, -1, -1):
		if _clock - float(_effect_pulses[index].get("started", 0.0)) > 1.15:
			_effect_pulses.remove_at(index)
	if not _trail.is_empty() or not _effect_pulses.is_empty() or _clock - _blocked_started < 0.42 or _clock - _goal_ready_started < 1.1:
		queue_redraw()
	if _held_seats.is_empty() or not interactive or _blocked():
		return
	_hold_delay = maxf(0.0, _hold_delay - delta)
	queue_redraw()


func bump(direction: String) -> void:
	var movement: Vector2i = {
		"up": Vector2i.UP,
		"down": Vector2i.DOWN,
		"left": Vector2i.LEFT,
		"right": Vector2i.RIGHT,
	}.get(direction, Vector2i.ZERO)
	if movement == Vector2i.ZERO:
		return
	_blocked_cell = _point(state.get("player", {})) + movement
	_blocked_started = _clock
	queue_redraw()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_CLOSE_REQUEST]:
		cancel_gesture()


func _blocked() -> bool:
	var owner := get_parent()
	while owner != null:
		if owner is NativeGameScreen:
			return owner.is_input_blocked()
		owner = owner.get_parent()
	return false


func _layout() -> void:
	if size.x < 1.0 or size.y < 1.0:
		return
	_dpad_rects.clear()
	var margin := 12.0
	var gap := 14.0
	var dpad_width := clampf(size.x * 0.205, 190.0, 272.0)
	_map_rect = Rect2(margin, margin, maxf(320.0, size.x - margin * 2.0 - gap - dpad_width), size.y - margin * 2.0)
	var dpad_room := Rect2(
		Vector2(_map_rect.end.x + gap, margin),
		Vector2(dpad_width, size.y - margin * 2.0)
	)
	var width := maxi(5, int(level.get("width", 8)))
	var height := maxi(5, int(level.get("height", 8)))
	var room := Rect2(_map_rect.position + Vector2(18.0, 18.0), _map_rect.size - Vector2(36.0, 36.0))
	_cell_size = maxf(8.0, minf(room.size.x / float(width), room.size.y / float(height)))
	var extent := Vector2(_cell_size * float(width), _cell_size * float(height))
	_origin = room.position + (room.size - extent) * 0.5
	var button := minf(82.0, maxf(MIN_TOUCH, minf(dpad_room.size.x - 24.0, dpad_room.size.y - 24.0) / 3.2))
	var block := button * 3.0 + 10.0 * 2.0
	var start := dpad_room.position + (dpad_room.size - Vector2(block, block)) * 0.5
	var slots := {
		"up": Vector2(1, 0),
		"left": Vector2(0, 1),
		"right": Vector2(2, 1),
		"down": Vector2(1, 2),
	}
	for direction in DIRECTIONS:
		var slot: Vector2 = slots[direction]
		_dpad_rects[direction] = Rect2(
			start + Vector2(slot.x * (button + 10.0), slot.y * (button + 10.0)),
			Vector2(button, button)
		)


func _draw() -> void:
	if level.is_empty() or state.is_empty():
		return
	ArcadeArt.draw_backdrop(self, "maze", Rect2(Vector2.ZERO, size), 0.12, Vector2(0.50, 0.50))
	draw_style_box(PlaygroundUI.style(Color(0.03, 0.05, 0.04, 0.32), 14, Color(accent, 0.50), 2), Rect2(Vector2.ZERO, size))
	draw_style_box(PlaygroundUI.style(Color(0.035, 0.06, 0.045, 0.78), 14, Color(accent, 0.55), 3), _map_rect)
	var width := int(level.get("width", 0))
	var height := int(level.get("height", 0))
	for y in height:
		for x in width:
			var cell := Vector2i(x, y)
			var rect := Rect2(_origin + Vector2(float(x), float(y)) * _cell_size, Vector2(_cell_size, _cell_size)).grow(-1.0)
			if _is_wall(cell):
				draw_style_box(PlaygroundUI.style(Color("#253028"), 3, Color("#8c9272"), 1), rect)
				draw_line(rect.position + Vector2(3, 3), rect.position + Vector2(rect.size.x - 3, 3), Color("#c2c7a0", 0.28), 1.5, true)
			else:
				var tint := Color(0.10, 0.15, 0.10, 0.80) if (x + y) % 2 == 0 else Color(0.08, 0.13, 0.09, 0.78)
				draw_rect(rect, tint)
				if (x + y) % 5 == 0:
					draw_circle(rect.position + Vector2(rect.size.x * 0.24, rect.size.y * 0.24), maxf(1.5, _cell_size * 0.045), Color(accent, 0.13))
	_draw_patrol_paths()
	_draw_checkpoints()
	_draw_goal()
	_draw_keys()
	_draw_doors()
	_draw_stars()
	_draw_movement_trail()
	_draw_patrols()
	_draw_player()
	_draw_effect_pulses()
	_draw_blocked_feedback()
	_draw_partner_goal()
	_draw_dpad()
	_draw_hint()


func _is_wall(cell: Vector2i) -> bool:
	var rows: Array = level.get("layout", [])
	if cell.y < 0 or cell.y >= rows.size():
		return true
	var row := str(rows[cell.y])
	return cell.x < 0 or cell.x >= row.length() or row.substr(cell.x, 1) == "#"


func _cell_rect(cell: Vector2i) -> Rect2:
	return Rect2(_origin + Vector2(float(cell.x), float(cell.y)) * _cell_size, Vector2(_cell_size, _cell_size))


func _draw_patrol_paths() -> void:
	for raw in level.get("patrols", []):
		if not raw is Dictionary:
			continue
		var path: Array = raw.get("path", [])
		for index in range(1, path.size()):
			var first := _cell_rect(_point(path[index - 1])).get_center()
			var second := _cell_rect(_point(path[index])).get_center()
			draw_line(first, second, Color(accent.darkened(0.25), 0.30), maxf(2.0, _cell_size * 0.055), true)
		if path.size() > 1:
			draw_line(_cell_rect(_point(path.back())).get_center(), _cell_rect(_point(path[0])).get_center(), Color(accent.darkened(0.25), 0.18), maxf(1.5, _cell_size * 0.035), true)


func _draw_checkpoints() -> void:
	for raw in level.get("checkpoints", []):
		if not raw is Dictionary:
			continue
		var rect := _cell_rect(_point(raw))
		var active := str(raw.get("id", "")) == str(state.get("checkpointId", ""))
		draw_style_box(PlaygroundUI.style(Color("#fff8cf") if active else Color("#fffdf0"), 10, Color("#d9b84d") if active else PlaygroundUI.mix(accent, Color.WHITE, 0.42), 2), rect.grow(-_cell_size * 0.16))
		var pole := rect.position + Vector2(rect.size.x * 0.34, rect.size.y * 0.25)
		draw_line(pole, pole + Vector2(0, rect.size.y * 0.48), accent.darkened(0.25), maxf(2.0, _cell_size * 0.05), true)
		var flag := PackedVector2Array([
			pole + Vector2(0, 2),
			pole + Vector2(rect.size.x * 0.34, rect.size.y * 0.08),
			pole + Vector2(rect.size.x * 0.34, rect.size.y * 0.25),
			pole + Vector2(0, rect.size.y * 0.20),
		])
		draw_colored_polygon(flag, Color("#efc94c") if not active else Color("#f39a3c"))


func _draw_goal() -> void:
	var rect := _cell_rect(_point(level.get("goal", {})))
	var ready: bool = bool(state.get("_goalReady", false))
	draw_style_box(PlaygroundUI.style(Color("#fff1a9"), 12, Color("#d7ab2f"), 3), rect.grow(-_cell_size * 0.12))
	draw_circle(rect.get_center() + Vector2(0, -rect.size.y * 0.04), rect.size.x * 0.24, Color("#f6d95e"))
	draw_circle(rect.get_center() + Vector2(-rect.size.x * 0.08, -rect.size.y * 0.07), rect.size.x * 0.035, Color("#7a5b22"))
	draw_circle(rect.get_center() + Vector2(rect.size.x * 0.08, -rect.size.y * 0.07), rect.size.x * 0.035, Color("#7a5b22"))
	draw_arc(rect.get_center() + Vector2(0, rect.size.y * 0.03), rect.size.x * 0.11, 0.1, PI - 0.1, 18, Color("#7a5b22"), maxf(1.5, _cell_size * 0.035), true)
	if ready:
		draw_arc(rect.get_center(), rect.size.x * 0.43, 0, TAU, 28, Color("#fff6b0"), maxf(2.0, _cell_size * 0.045), true)
		var ready_age := _clock - _goal_ready_started
		if ready_age >= 0.0 and ready_age < 1.1:
			var ratio := clampf(ready_age / 1.1, 0.0, 1.0)
			draw_arc(rect.get_center(), rect.size.x * (0.44 + ratio * 0.42), 0, TAU, 34, Color("#fff2a6", 0.64 * (1.0 - ratio)), maxf(2.0, _cell_size * 0.05), true)


func _draw_keys() -> void:
	var collected: Array = state.get("keysCollected", [])
	for raw in level.get("keys", []):
		if not raw is Dictionary or str(raw.get("id", "")) in collected:
			continue
		var rect := _cell_rect(_point(raw))
		var center := rect.get_center() + Vector2(0, sin(_clock * 4.0 + float(_point(raw).x)) * 1.5)
		var ring := rect.size.x * 0.16
		draw_arc(center + Vector2(-rect.size.x * 0.10, -rect.size.y * 0.06), ring, 0, TAU, 20, Color("#8c6724"), maxf(2.0, _cell_size * 0.055), true)
		draw_line(center + Vector2(-rect.size.x * 0.01, -rect.size.y * 0.01), center + Vector2(rect.size.x * 0.22, rect.size.y * 0.17), Color("#8c6724"), maxf(2.0, _cell_size * 0.055), true)
		draw_line(center + Vector2(rect.size.x * 0.12, rect.size.y * 0.09), center + Vector2(rect.size.x * 0.18, rect.size.y * 0.03), Color("#8c6724"), maxf(1.5, _cell_size * 0.045), true)
		draw_line(center + Vector2(rect.size.x * 0.18, rect.size.y * 0.15), center + Vector2(rect.size.x * 0.24, rect.size.y * 0.09), Color("#8c6724"), maxf(1.5, _cell_size * 0.045), true)


func _draw_doors() -> void:
	var opened: Array = state.get("doorsOpen", [])
	for raw in level.get("doors", []):
		if not raw is Dictionary:
			continue
		var rect := _cell_rect(_point(raw))
		var is_open := str(raw.get("id", "")) in opened
		var arch := Rect2(rect.position + rect.size * Vector2(0.18, 0.12), rect.size * Vector2(0.64, 0.76))
		if is_open:
			draw_style_box(PlaygroundUI.style(Color("#f7e7bf"), 8, Color("#96713b"), 2), arch)
			draw_rect(Rect2(arch.position + arch.size * Vector2(0.12, 0.16), arch.size * Vector2(0.76, 0.78)), Color("#fffaf0"))
			draw_arc(arch.get_center(), arch.size.x * 0.42, PI, TAU, 18, Color("#96713b"), maxf(2.0, _cell_size * 0.045), true)
		else:
			draw_style_box(PlaygroundUI.style(Color("#e5bf76"), 8, Color("#76542a"), 2), arch)
			draw_circle(arch.get_center() + Vector2(0, -arch.size.y * 0.08), arch.size.x * 0.18, Color("#fff4d2"))
			draw_line(arch.get_center() + Vector2(0, arch.size.y * 0.00), arch.get_center() + Vector2(0, arch.size.y * 0.18), Color("#76542a"), maxf(2.0, _cell_size * 0.05), true)


func _draw_stars() -> void:
	var collected: Array = state.get("starsCollected", [])
	for raw in level.get("stars", []):
		if not raw is Dictionary or str(raw.get("id", "")) in collected:
			continue
		_star(_cell_rect(_point(raw)).get_center(), _cell_size * 0.22, Color("#f2bd32"), Color("#96711c"))


func _draw_patrols() -> void:
	var runtime: Array = state.get("patrols", [])
	var sources: Array = level.get("patrols", [])
	for index in runtime.size():
		if index >= sources.size():
			break
		var path: Array = sources[index].get("path", [])
		if path.is_empty():
			continue
		var path_index := int(runtime[index].get("index", 0))
		if path_index < 0 or path_index >= path.size():
			continue
		var next_index := (path_index + 1) % path.size()
		var warning_rect := _cell_rect(_point(path[next_index]))
		var pulse := 0.5 + 0.5 * sin(_clock * 5.0 + float(index))
		draw_circle(warning_rect.get_center(), warning_rect.size.x * (0.28 + pulse * 0.06), Color("#d47a3e", 0.10 + pulse * 0.06))
		draw_arc(warning_rect.get_center(), warning_rect.size.x * 0.34, 0, TAU, 26, Color("#b65a43", 0.38 + pulse * 0.22), 2.0, true)
		var runtime_position: Dictionary = runtime[index].get("position", {}) if runtime[index] is Dictionary else {}
		var fallback_center := _cell_rect(_point(path[path_index])).get_center()
		var center := (
			_origin + Vector2(
				float(runtime_position.get("x", fallback_center.x)),
				float(runtime_position.get("y", fallback_center.y))
			) * _cell_size
		) if not runtime_position.is_empty() else fallback_center
		var body_size := Vector2(warning_rect.size.x * 0.66, warning_rect.size.y * 0.66)
		draw_circle(center, body_size.x * 0.33, Color("#f4c95d"))
		draw_circle(center, body_size.x * 0.25, Color("#e58e43"))
		draw_circle(center + Vector2(-body_size.x * 0.07, -body_size.y * 0.04), maxf(1.5, body_size.x * 0.035), Color("#5f3f25"))
		draw_circle(center + Vector2(body_size.x * 0.07, -body_size.y * 0.04), maxf(1.5, body_size.x * 0.035), Color("#5f3f25"))
		draw_line(center + Vector2(-body_size.x * 0.08, body_size.y * 0.08), center + Vector2(body_size.x * 0.08, body_size.y * 0.08), Color("#7c4e28"), maxf(1.5, body_size.x * 0.035), true)


func _draw_movement_trail() -> void:
	for entry in _trail:
		var cell: Vector2i = entry.get("cell", Vector2i(-1, -1))
		if cell.x < 0:
			continue
		var age := _clock - float(entry.get("started", 0.0))
		var life := clampf(1.0 - age / 1.1, 0.0, 1.0)
		var center := _cell_rect(cell).get_center()
		var side := Vector2(-_cell_size * 0.12, _cell_size * 0.12)
		draw_circle(center - side, maxf(1.5, _cell_size * 0.035), Color(accent.darkened(0.25), 0.22 * life))
		draw_circle(center + side, maxf(1.5, _cell_size * 0.035), Color(accent.darkened(0.25), 0.22 * life))


func _draw_effect_pulses() -> void:
	for entry in _effect_pulses:
		var cell: Vector2i = entry.get("cell", Vector2i(-1, -1))
		if cell.x < 0:
			continue
		var age := _clock - float(entry.get("started", 0.0))
		if age < 0.0 or age > 1.15:
			continue
		var ratio := clampf(age / 1.15, 0.0, 1.0)
		var center := _cell_rect(cell).get_center()
		var tint := Color("#e3b638") if str(entry.get("kind", "")) == "key" else Color("#cf9654")
		draw_arc(center, _cell_size * (0.20 + ratio * 0.40), 0, TAU, 28, Color(tint, 0.72 * (1.0 - ratio)), maxf(2.0, _cell_size * 0.045), true)
		var count := maxi(4, int(round(10.0 * clampf(RuntimeQuality.effects_scale, 0.35, 1.0))))
		for index in count:
			var angle := TAU * float(index) / float(count)
			var distance := _cell_size * (0.12 + ratio * 0.36)
			draw_circle(center + Vector2(cos(angle), sin(angle)) * distance, maxf(1.2, _cell_size * 0.020 * (1.0 - ratio)), Color(tint, 0.54 * (1.0 - ratio)))


func _draw_blocked_feedback() -> void:
	var age := _clock - _blocked_started
	if _blocked_cell.x < 0 or age < 0.0 or age > 0.42:
		return
	var rect := _cell_rect(_blocked_cell).grow(-_cell_size * 0.12)
	var strength := 1.0 - age / 0.42
	rect.position.x += sin(age * 95.0) * 3.5 * strength
	draw_style_box(PlaygroundUI.style(Color("#c75f4710"), 8, Color("#b64f3c", 0.78 * strength), 3), rect)
	var inset := _cell_size * 0.28
	draw_line(rect.position + Vector2(inset, inset), rect.end - Vector2(inset, inset), Color("#b64f3c", strength), 3.0, true)
	draw_line(Vector2(rect.end.x - inset, rect.position.y + inset), Vector2(rect.position.x + inset, rect.end.y - inset), Color("#b64f3c", strength), 3.0, true)


func _draw_player() -> void:
	var cell := _point(state.get("player", {}))
	var rect := _cell_rect(cell)
	var position: Dictionary = state.get("playerPosition", {})
	var center := _origin + Vector2(float(position.get("x", float(cell.x) + 0.5)), float(position.get("y", float(cell.y) + 0.5))) * _cell_size if not position.is_empty() else rect.get_center()
	_draw_soft_ellipse(center + Vector2(0, rect.size.y * 0.28), Vector2(rect.size.x * 0.27, rect.size.y * 0.10), Color(0.2, 0.18, 0.12, 0.20))
	draw_circle(center + Vector2(0, rect.size.y * 0.10), rect.size.x * 0.22, Color("#79a6c7"))
	draw_circle(center + Vector2(0, -rect.size.y * 0.08), rect.size.x * 0.21, Color("#f0c89e"))
	draw_arc(center + Vector2(0, -rect.size.y * 0.09), rect.size.x * 0.18, PI, TAU, 18, accent.darkened(0.2), maxf(2.0, rect.size.x * 0.045), true)
	draw_circle(center + Vector2(-rect.size.x * 0.07, -rect.size.y * 0.08), maxf(1.4, rect.size.x * 0.026), Color("#503c2d"))
	draw_circle(center + Vector2(rect.size.x * 0.07, -rect.size.y * 0.08), maxf(1.4, rect.size.x * 0.026), Color("#503c2d"))
	draw_line(center + Vector2(-rect.size.x * 0.05, rect.size.y * 0.02), center + Vector2(rect.size.x * 0.05, rect.size.y * 0.02), Color("#7b4f3a"), maxf(1.2, rect.size.x * 0.022), true)
	if str(state.get("modeId", "")) == "classic":
		var partner: Dictionary = state.get("partnerPosition", {})
		var partner_center := _origin + Vector2(float(partner.get("x", float(cell.x) + 1.5)), float(partner.get("y", float(cell.y) + 0.5))) * _cell_size
		draw_circle(partner_center, rect.size.x * 0.22, Color("#e4b064"))
		draw_arc(partner_center, rect.size.x * 0.28, 0, TAU, 24, Color("#fff0bf"), 2.0, true)


func _draw_partner_goal() -> void:
	if str(state.get("modeId", "")) != "classic":
		return
	var used := int(state.get("partnerAssistsUsed", 0))
	var maximum := maxi(1, int(state.get("partnerAssistMax", 2)))
	var complete := bool(state.get("partnerGoalComplete", false))
	var rect := Rect2(_map_rect.position + Vector2(14, 12), Vector2(150, 32))
	var tint := Color("#4e8f5b") if complete else Color("#f0c85c")
	draw_style_box(PlaygroundUI.style(Color(0.04, 0.07, 0.05, 0.82), 8, tint, 2), rect)
	_text("伙伴指引 %s/%s%s" % [used, maximum, " · 完成" if complete else ""], rect.get_center(), 13, ArcadeArt.FOREGROUND)


func _draw_dpad() -> void:
	var labels := {"up": "上", "down": "下", "left": "左", "right": "右"}
	for direction in _dpad_rects:
		var rect: Rect2 = _dpad_rects[direction]
		var pressed := false
		for press in _presses.values():
			if str(press.get("kind", "")) == "dpad" and str(press.get("dpad", "")) == direction:
				pressed = true
		var bg := accent.darkened(0.10) if pressed else accent
		draw_style_box(PlaygroundUI.style(bg, 20, Color.WHITE, 2, 5, Color(0, 0, 0, 0.15)), rect)
		var center := rect.get_center()
		var size := minf(rect.size.x, rect.size.y) * 0.22
		var points := PackedVector2Array()
		match direction:
			"up":
				points = PackedVector2Array([center + Vector2(0, -size), center + Vector2(-size, size * 0.55), center + Vector2(size, size * 0.55)])
			"down":
				points = PackedVector2Array([center + Vector2(0, size), center + Vector2(-size, -size * 0.55), center + Vector2(size, -size * 0.55)])
			"left":
				points = PackedVector2Array([center + Vector2(-size, 0), center + Vector2(size * 0.55, -size), center + Vector2(size * 0.55, size)])
			"right":
				points = PackedVector2Array([center + Vector2(size, 0), center + Vector2(-size * 0.55, -size), center + Vector2(-size * 0.55, size)])
		draw_colored_polygon(points, Color("#fff9e9"))
		_text(str(labels.get(direction, "")), center + Vector2(0, rect.size.y * 0.29), rect.size.y * 0.14, Color("#fff9e9"))


func _draw_hint() -> void:
	var direction := str(state.get("hintDirection", ""))
	if direction.is_empty():
		return
	var cell := _point(state.get("player", {}))
	var center := _cell_rect(cell).get_center()
	var vector: Vector2 = {"up": Vector2(0, -1), "down": Vector2(0, 1), "left": Vector2(-1, 0), "right": Vector2(1, 0)}.get(direction, Vector2.ZERO)
	var tip: Vector2 = center + vector * _cell_size * 0.42
	var side := Vector2(-vector.y, vector.x) * _cell_size * 0.13
	draw_line(center + vector * _cell_size * 0.16, tip, Color("#fff6c9"), maxf(3.0, _cell_size * 0.07), true)
	draw_colored_polygon(PackedVector2Array([tip, tip - vector * _cell_size * 0.18 + side, tip - vector * _cell_size * 0.18 - side]), Color("#fff6c9"))


func _gui_input(event: InputEvent) -> void:
	if not interactive or _blocked():
		cancel_gesture()
		return
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		if event.pressed:
			var press := _target_at(event.position)
			press["screenIndex"] = event.index
			press["start"] = event.position
			press["seat"] = 1 if str(state.get("modeId", "")) == "classic" and event.position.x >= size.x * 0.5 else 0
			_presses[event.index] = press.duplicate()
			if str(press.get("kind", "")) == "dpad":
				_start_hold(event.index, str(press.get("dpad", "")))
		else:
			_release(event.position, event.index)
		accept_event()
	elif event is InputEventScreenDrag:
		_last_touch_msec = Time.get_ticks_msec()
		if _presses.has(event.index):
			var press: Dictionary = _presses[event.index]
			var start: Vector2 = press.get("start", event.position)
			if start.distance_to(event.position) > 26.0:
				if str(press.get("kind", "")) == "dpad":
					direction_released.emit(int(press.get("seat", 0)))
					_held_seats.erase(int(press.get("seat", 0)))
				press = {"kind": "swipe", "screenIndex": event.index, "start": start, "seat": int(press.get("seat", 0))}
				_presses[event.index] = press.duplicate()
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if event.pressed:
			var press := _target_at(event.position)
			press["screenIndex"] = 0
			press["start"] = event.position
			press["seat"] = 1 if str(state.get("modeId", "")) == "classic" and event.position.x >= size.x * 0.5 else 0
			_presses[0] = press.duplicate()
			if str(press.get("kind", "")) == "dpad":
				_start_hold(0, str(press.get("dpad", "")))
		else:
			_release(event.position, 0)
		accept_event()
	elif event is InputEventMouseMotion and _presses.has(0):
		var press: Dictionary = _presses[0]
		var start: Vector2 = press.get("start", event.position)
		if start.distance_to(event.position) > 26.0:
				if str(press.get("kind", "")) == "dpad":
					direction_released.emit(int(press.get("seat", 0)))
					_held_seats.erase(int(press.get("seat", 0)))
				press = {"kind": "swipe", "screenIndex": 0, "start": start, "seat": int(press.get("seat", 0))}
				_presses[0] = press.duplicate()
		accept_event()


func _target_at(point: Vector2) -> Dictionary:
	for direction in _dpad_rects:
		if _dpad_rects[direction].has_point(point):
			return {"kind": "dpad", "dpad": str(direction)}
	var local := point - _origin
	if local.x < 0.0 or local.y < 0.0:
		return {}
	var width := int(level.get("width", 0))
	var height := int(level.get("height", 0))
	var x := int(floor(local.x / _cell_size))
	var y := int(floor(local.y / _cell_size))
	if x < 0 or y < 0 or x >= width or y >= height:
		return {}
	return {"kind": "cell", "cell": Vector2i(x, y)}


func _release(point: Vector2, screen_index: int) -> void:
	if not _presses.has(screen_index):
		return
	var press: Dictionary = _presses[screen_index]
	_presses.erase(screen_index)
	if str(press.get("kind", "")) == "dpad":
		var seat := int(press.get("seat", 0))
		if _held_seats.has(seat):
			_held_seats.erase(seat)
			direction_released.emit(seat)
	var was_held := not _held_seats.is_empty()
	if str(press.get("kind", "")) == "swipe":
		var start: Vector2 = press.get("start", point)
		var delta := point - start
		if delta.length() >= 26.0:
			var direction := "right" if delta.x >= 0.0 else "left"
			if absf(delta.y) > absf(delta.x):
				direction = "down" if delta.y >= 0.0 else "up"
			direction_selected.emit(direction)
			queue_redraw()
		return
	var target := _target_at(point)
	if str(target.get("kind", "")) != str(press.get("kind", "")):
		queue_redraw()
		return
	if str(target.get("kind", "")) == "dpad" and str(target.get("dpad", "")) == str(press.get("dpad", "")):
		if not bool(press.get("emitted", false)) and not was_held:
			direction_selected.emit(str(target.get("dpad", "")))
	elif str(target.get("kind", "")) == "cell":
		var player := _point(state.get("player", {}))
		var cell: Vector2i = target.get("cell", player)
		var delta := cell - player
		if absi(delta.x) + absi(delta.y) == 1:
			var direction := ""
			if delta.x < 0:
				direction = "left"
			elif delta.x > 0:
				direction = "right"
			elif delta.y < 0:
				direction = "up"
			else:
				direction = "down"
			direction_selected.emit(direction)
	queue_redraw()


func _start_hold(pointer: int, direction: String) -> void:
	if not direction in DIRECTIONS:
		return
	_hold_delay = 0.28
	_hold_timer = 0.13
	var press: Dictionary = _presses.get(pointer, {})
	press["emitted"] = true
	direction_selected.emit(direction)
	var seat := int(press.get("seat", 0))
	_held_seats[seat] = direction
	_presses[pointer] = press.duplicate()
	direction_held.emit(seat, direction)


func _star(center: Vector2, radius: float, fill: Color, outline: Color) -> void:
	var points := PackedVector2Array()
	for index in 10:
		var angle := -PI * 0.5 + TAU * float(index) / 10.0
		var length := radius if index % 2 == 0 else radius * 0.44
		points.append(center + Vector2(cos(angle), sin(angle)) * length)
	draw_colored_polygon(points, fill)
	points.append(points[0])
	draw_polyline(points, outline, maxf(1.0, radius * 0.12), true)


func _definition_position(entries: Array, identifier: String) -> Vector2i:
	for raw in entries:
		if raw is Dictionary and str(raw.get("id", "")) == identifier:
			return _point(raw)
	return Vector2i(-1, -1)


func _draw_soft_ellipse(center: Vector2, radii: Vector2, color: Color) -> void:
	var points := PackedVector2Array()
	for index in 28:
		var angle := TAU * float(index) / 28.0
		points.append(center + Vector2(cos(angle) * radii.x, sin(angle) * radii.y))
	draw_colored_polygon(points, color)


func _text(value: String, center: Vector2, font_size: float, tint: Color) -> void:
	var pixels := maxi(11, int(font_size))
	var font := PlaygroundUI.font()
	var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	draw_string(font, center + Vector2(-width * 0.5, pixels * 0.34), value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, tint)


static func _point(value: Variant) -> Vector2i:
	if not value is Dictionary:
		return Vector2i.ZERO
	return Vector2i(int(value.get("x", 0)), int(value.get("y", 0)))
