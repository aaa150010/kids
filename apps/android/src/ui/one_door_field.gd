class_name OneDoorField
extends Control

signal action_requested(action: Dictionary)

const TOUCH_MIN := 52.0
const DIRECTION_NAMES := {"up": "上", "down": "下", "left": "左", "right": "右"}
const DIRECTION_SLOTS := {
	"up": Vector2i(1, 0),
	"left": Vector2i(0, 1),
	"right": Vector2i(2, 1),
	"down": Vector2i(1, 2),
}

var engine: OneDoorRules
var accent := Color("#7a4c3a")
var soft := Color("#f1e4d6")
var interactive := true
var _board := Rect2()
var _control_area := Rect2()
var _button_rects: Dictionary = {}
var _pointers: Dictionary = {}
var _last_touch_msec := -1000
var _clock := 0.0
var _effects: Array = []
var _effect_cursor := 0
var _cell_size := 1.0
var _last_actor_cells: Array = []
var _actor_offsets: Array = []


func _ready() -> void:
	custom_minimum_size = Vector2(760, 500)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	resized.connect(_layout)
	_layout()
	for index in 24:
		_effects.append({"active": false, "kind": "", "cell": Vector2i.ZERO, "age": 0.0, "life": 0.5})


func bind(value: OneDoorRules) -> void:
	engine = value
	_pointers.clear()
	_effects.clear()
	for index in 24:
		_effects.append({"active": false, "kind": "", "cell": Vector2i.ZERO, "age": 0.0, "life": 0.5})
	_layout()
	sync_state()
	queue_redraw()


func sync_state() -> void:
	if engine == null or engine.state.is_empty():
		_last_actor_cells.clear()
		_actor_offsets.clear()
		return
	var current: Array[Vector2i] = []
	for actor in engine.state.get("actors", []):
		if actor is Dictionary:
			current.append(Vector2i(int(floor(float(actor.get("x", -1)))), int(floor(float(actor.get("y", -1))))))
	if _actor_offsets.size() != current.size():
		_actor_offsets.resize(current.size())
		_actor_offsets.fill(Vector2.ZERO)
		_last_actor_cells = current.duplicate()
		return
	for index in current.size():
		if index < _last_actor_cells.size() and current[index] != _last_actor_cells[index]:
			_actor_offsets[index] = Vector2(_last_actor_cells[index] - current[index]) * _cell_size
	_last_actor_cells = current.duplicate()
	queue_redraw()


func set_interaction_enabled(value: bool) -> void:
	interactive = value
	if not value:
		_pointers.clear()


func cancel_gesture() -> void:
	for pointer in _pointers.values():
		if pointer is Dictionary and pointer.has("player"):
			action_requested.emit({"type": "release", "player": int(pointer.player)})
	_pointers.clear()
	queue_redraw()


func consume_events(events: Array) -> void:
	for raw in events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		var kind := str(event.get("type", ""))
		var cell := Vector2i(int(event.get("x", 0)), int(event.get("y", 0)))
		match kind:
			"bump":
				_add_effect(kind, cell, 0.34)
				SfxMap.play(&"cancel")
			"drop":
				_add_effect(kind, cell, 0.58)
				SfxMap.play(&"error")
			"checkpoint":
				_add_effect(kind, cell, 0.55)
				SfxMap.play(&"success")
			"door":
				_add_effect(kind, cell, 0.8)
				SfxMap.play(&"win")
			"hazard_phase":
				SfxMap.play(&"move" if bool(event.get("active", false)) else &"tap")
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
	var moved := false
	for index in _actor_offsets.size():
		if _actor_offsets[index].length_squared() <= 0.01:
			continue
		_actor_offsets[index] = _actor_offsets[index].move_toward(Vector2.ZERO, delta * _cell_size * 13.0)
		moved = true
	if moved:
		queue_redraw()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		cancel_gesture()


func _layout() -> void:
	_button_rects.clear()
	if engine == null or engine.state.is_empty():
		return
	var player_count := int(engine.state.get("playerCount", 1))
	var control_width := clampf(size.x * 0.25, 210.0, 310.0)
	_board = Rect2(14, 14, maxf(340.0, size.x - control_width - 38.0), maxf(280.0, size.y - 28.0))
	_control_area = Rect2(_board.end.x + 12.0, 14.0, control_width, size.y - 28.0)
	var cluster_height := _control_area.size.y / float(maxi(1, player_count))
	for player_index in player_count:
		var button := clampf(minf(_control_area.size.x * 0.23, cluster_height * 0.22), TOUCH_MIN, 72.0)
		var gap := 6.0
		var block := button * 2.0 + gap * 2.0
		var origin := _control_area.position + Vector2(
			(_control_area.size.x - block) * 0.5,
			cluster_height * float(player_index) + maxf(36.0, (cluster_height - block) * 0.56)
		)
		for direction in ["left", "right", "up"]:
			var slot := Vector2i(1 if direction == "right" else 0, 1 if direction == "up" else 0)
			_button_rects["%s_%s" % [player_index, direction]] = Rect2(
				origin + Vector2(slot.x * (button + gap), slot.y * (button + gap)),
				Vector2(button, button)
			)
	queue_redraw()


func _draw() -> void:
	if engine == null or engine.state.is_empty():
		return
	ArcadeArt.draw_backdrop(self, "one_door", Rect2(Vector2.ZERO, size), 0.13, Vector2(0.50, 0.50))
	draw_style_box(PlaygroundUI.style(Color(0.03, 0.04, 0.05, 0.22), 14, Color(accent, 0.46), 2), Rect2(Vector2.ZERO, size))
	_draw_board()
	_draw_controls()
	_draw_effects()


func _draw_board() -> void:
	draw_style_box(PlaygroundUI.style(Color(0.05, 0.06, 0.07, 0.70), 16, Color(accent, 0.54), 2), _board)
	var rows: Array = engine.state.get("rows", [])
	if rows.is_empty():
		return
	var columns := 1
	for row in rows:
		columns = maxi(columns, str(row).length())
	var room := _board.grow(-30.0)
	_cell_size = maxf(8.0, minf(room.size.x / float(columns), room.size.y / float(maxi(1, rows.size()))))
	var extent := Vector2(_cell_size * float(columns), _cell_size * float(rows.size()))
	var origin := room.position + (room.size - extent) * 0.5
	var hazard_active := bool(engine.state.get("hazardActive", true))
	var spikes: Array = engine.state.get("spikes", [])
	var actors: Array = engine.state.get("actors", [])
	for y in rows.size():
		var row := str(rows[y])
		for x in row.length():
			var rect := Rect2(origin + Vector2(x, y) * _cell_size, Vector2(_cell_size, _cell_size)).grow(-1.0)
			var tile := row.substr(x, 1)
			if tile == "#":
				draw_style_box(PlaygroundUI.style(Color("#756354"), 5, Color("#56483d"), 1), rect)
			else:
				draw_rect(rect, Color(0.10, 0.11, 0.10, 0.62) if (x + y) % 2 == 0 else Color(0.07, 0.08, 0.08, 0.58))
				if tile == "^":
					var active := hazard_active
					for spike in spikes:
						if int(spike.get("x", -1)) == x and int(spike.get("y", -1)) == y:
							active = bool(spike.get("active", false))
					var tint := Color("#d46d59") if active else Color("#b6a99a")
					var pulse := 1.0 if active else 0.45
					for spike in 3:
						var offset := rect.size.x * (0.22 + spike * 0.28)
						draw_colored_polygon(PackedVector2Array([
							rect.position + Vector2(offset - 5, rect.size.y * 0.70),
							rect.position + Vector2(offset, rect.size.y * 0.24),
							rect.position + Vector2(offset + 5, rect.size.y * 0.70),
						]), Color(tint, pulse))
				elif tile == "G":
					draw_style_box(PlaygroundUI.style(Color("#bda678", 0.20 if bool(engine.state.get("gateOpen", false)) else 0.92), 7, Color("#f2d482"), 2), rect.grow(-_cell_size * 0.10))
				elif tile == "P":
					draw_circle(rect.get_center(), rect.size.x * 0.30, Color("#f3ce63") if bool(engine.state.get("gateOpen", false)) else Color("#9c8763"))
					draw_arc(rect.get_center(), rect.size.x * 0.30, 0, TAU, 28, Color("#fff2b4"), 2.0, true)
				elif tile == "D":
					var door_rect := rect.grow(-_cell_size * 0.18)
					if not ArcadeArt.draw_prop(self, "one_door", "actor", door_rect):
						draw_style_box(PlaygroundUI.style(Color("#d8ad59"), 7, Color("#7b5d31"), 3), door_rect)
						draw_circle(door_rect.position + Vector2(door_rect.size.x * 0.74, door_rect.size.y * 0.52), maxf(2.0, _cell_size * 0.06), Color("#6e4d26"))
				elif tile == "C":
					var pole_x := rect.position.x + rect.size.x * 0.40
					draw_line(Vector2(pole_x, rect.position.y + rect.size.y * 0.72), Vector2(pole_x, rect.position.y + rect.size.y * 0.24), Color("#497956"), 3.0, true)
					draw_colored_polygon(PackedVector2Array([
						Vector2(pole_x, rect.position.y + rect.size.y * 0.26),
						Vector2(pole_x + rect.size.x * 0.34, rect.position.y + rect.size.y * 0.36),
						Vector2(pole_x, rect.position.y + rect.size.y * 0.47),
					]), Color("#67a477"))
	for index in actors.size():
		var actor: Dictionary = actors[index]
		var cell := Vector2i(int(floor(float(actor.get("x", -1)))), int(floor(float(actor.get("y", -1)))))
		var center := origin + Vector2(float(actor.get("x", 0.5)), float(actor.get("y", 1.0))) * _cell_size
		if actors.size() > 1:
			var first_cell := Vector2i(int(floor(float(actors[0].get("x", -1)))), int(floor(float(actors[0].get("y", -1)))))
			var second_cell := Vector2i(int(floor(float(actors[1].get("x", -1)))), int(floor(float(actors[1].get("y", -1)))))
			if first_cell == second_cell:
				center.x += (-1.0 if index == 0 else 1.0) * _cell_size * 0.13
		if float(actor.get("respawn", 0.0)) > 0.0:
			continue
		var tint := Color("#ef8e47") if index == 0 else Color("#4aa4d4")
		draw_circle(center, _cell_size * 0.31, tint.darkened(0.18))
		draw_circle(center + Vector2(0, -2), _cell_size * 0.25, tint)
		draw_circle(center + Vector2(-_cell_size * 0.08, -_cell_size * 0.04), maxf(1.2, _cell_size * 0.035), Color.WHITE)
		draw_circle(center + Vector2(_cell_size * 0.08, -_cell_size * 0.04), maxf(1.2, _cell_size * 0.035), Color.WHITE)
		if str(actor.get("phase", "")) == "waiting":
			draw_arc(center, _cell_size * 0.38, 0, TAU, 28, Color("#ffe394"), 3.0, true)
	for platform in engine.state.get("movingPlatforms", []):
		var platform_rect := Rect2(origin + Vector2(float(platform.get("x", 0.0)), float(platform.get("y", 0.0))) * _cell_size, Vector2(_cell_size, _cell_size * 0.22))
		draw_style_box(PlaygroundUI.style(Color("#d8b76a"), 7, Color("#fff0b5"), 2), platform_rect)
	var period := maxf(0.2, float(engine.state.get("hazardPeriod", 2.0)))
	var active_time := clampf(float(engine.state.get("hazardOn", 1.0)), 0.0, period)
	var phase := fmod(float(engine.state.get("elapsed", 0.0)), period)
	var ratio := 1.0 if phase < active_time else 0.0
	var timer_rect := Rect2(_board.position.x + 22, _board.end.y - 30, _board.size.x - 44, 10)
	draw_style_box(PlaygroundUI.style(Color("#ddd0c1"), 5), timer_rect)
	draw_style_box(PlaygroundUI.style(Color("#d46d59") if hazard_active else Color("#67a477"), 5), Rect2(timer_rect.position, Vector2(timer_rect.size.x * ratio, timer_rect.size.y)))
	draw_string(PlaygroundUI.font(), Vector2(timer_rect.position.x, timer_rect.position.y - 8), "看尖刺预警 · 压住踏板开门 · 到达门口等伙伴", HORIZONTAL_ALIGNMENT_LEFT, timer_rect.size.x, 14, ArcadeArt.MUTED)


func _draw_controls() -> void:
	var player_count := int(engine.state.get("playerCount", 1))
	var cluster_height := _control_area.size.y / float(maxi(1, player_count))
	for player_index in player_count:
		var tint := Color("#ef8e47") if player_index == 0 else Color("#4aa4d4")
		var label := "玩家一" if player_index == 0 else "玩家二"
		draw_string(PlaygroundUI.font(), Vector2(_control_area.position.x, _control_area.position.y + cluster_height * float(player_index) + 27), label, HORIZONTAL_ALIGNMENT_CENTER, _control_area.size.x, 18, tint)
		for direction in ["left", "right", "up"]:
			_draw_button("%s_%s" % [player_index, direction], "跳" if direction == "up" else DIRECTION_NAMES[direction], tint)


func _draw_button(key: String, text: String, tint: Color) -> void:
	if not _button_rects.has(key):
		return
	var rect: Rect2 = _button_rects[key]
	var pressed := false
	for value in _pointers.values():
		pressed = pressed or str(value.get("button", "")) == key
	draw_style_box(PlaygroundUI.style((tint.darkened(0.12) if pressed else PlaygroundUI.mix(tint, Color.WHITE, 0.15)), 16, tint.darkened(0.28), 2, 3 if pressed else 4, Color(0, 0, 0, 0.12)), rect)
	draw_string(PlaygroundUI.font(), Vector2(rect.position.x, rect.position.y + rect.size.y * 0.62), text, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 22, PlaygroundUI.on_accent(tint))


func _draw_effects() -> void:
	if engine == null or engine.state.is_empty():
		return
	var rows: Array = engine.state.get("rows", [])
	if rows.is_empty():
		return
	var columns := 1
	for row in rows:
		columns = maxi(columns, str(row).length())
	var room := _board.grow(-30.0)
	var cell_size := maxf(8.0, minf(room.size.x / float(columns), room.size.y / float(maxi(1, rows.size()))))
	var origin := room.position + (Vector2(cell_size * float(columns), cell_size * float(rows.size())) * -1.0 + room.size) * 0.5
	for effect in _effects:
		if not bool(effect.get("active", false)):
			continue
		var ratio := clampf(float(effect.get("age", 0.0)) / maxf(0.02, float(effect.get("life", 0.5))), 0.0, 1.0)
		var cell: Vector2i = effect.get("cell", Vector2i.ZERO)
		var center := origin + (Vector2(cell) + Vector2(0.5, 0.5)) * cell_size
		var tint := Color("#67a477") if str(effect.kind) == "checkpoint" else Color("#d46d59") if str(effect.kind) in ["drop", "bump"] else Color("#d8ad59")
		draw_arc(center, cell_size * (0.4 + ratio * 0.65), 0, TAU, 24, Color(tint, (1.0 - ratio) * 0.78), 3.0, true)
		if str(effect.kind) in ["drop", "bump"]:
			draw_line(center + Vector2(-8, -8), center + Vector2(8, 8), Color(tint, 1.0 - ratio), 3.0, true)
			draw_line(center + Vector2(8, -8), center + Vector2(-8, 8), Color(tint, 1.0 - ratio), 3.0, true)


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
			_release(event.index)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if event.pressed:
			_press(-1, event.position)
		else:
			_release(-1)
			_release(-1)
		accept_event()


func _press(identifier: int, position: Vector2) -> void:
	for key in _button_rects:
		if not (_button_rects[key] as Rect2).has_point(position):
			continue
		var key_text := str(key)
		var player := int(key_text.get_slice("_", 0))
		var direction := key_text.get_slice("_", 1)
		_pointers[identifier] = {"button": key_text, "start": position}
		if direction == "up":
			action_requested.emit({"type": "jump", "player": player})
		else:
			action_requested.emit({"type": "axis", "player": player, "axis": -1.0 if direction == "left" else 1.0})
		SfxMap.play(&"move")
		FeedbackKit.haptic(4)
		queue_redraw()


func _release(identifier: int) -> void:
	if not _pointers.has(identifier):
		return
	var pointer: Dictionary = _pointers[identifier]
	var player := int(str(pointer.get("button", "0_up")).get_slice("_", 0))
	var direction := str(pointer.get("button", "0_up")).get_slice("_", 1)
	action_requested.emit({"type": "jump_release" if direction == "up" else "release", "player": player})


func _add_effect(kind: String, cell: Vector2i, life: float) -> void:
	var effect: Dictionary = _effects[_effect_cursor]
	effect.active = true
	effect.kind = kind
	effect.cell = cell
	effect.age = 0.0
	effect.life = life
	_effect_cursor = (_effect_cursor + 1) % _effects.size()


func _blocked() -> bool:
	var node := get_parent()
	while node != null:
		if node is NativeGameScreen:
			return node.is_input_blocked()
		node = node.get_parent()
	return false
