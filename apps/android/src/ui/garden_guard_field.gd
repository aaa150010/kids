class_name GardenGuardField
extends Control

signal action_requested(action: Dictionary)

const TAP_SLOP := 22.0
const MAX_PARTICLES := 180
const MAX_POPUPS := 24
const MAX_BANNERS := 5

var engine
var game_screen
var accent := Color("#71516b")
var soft := Color("#f2e2e9")
var interactive := true
var selected_card := ""
var shovel_mode := false

var _bank_rect := Rect2()
var _lawn_rect := Rect2()
var _house_rect := Rect2()
var _footer_rect := Rect2()
var _sun_rect := Rect2()
var _shovel_rect := Rect2()
var _card_rects: Dictionary = {}
var _card_order: Array[String] = []
var _cell_size := 1.0
var _clock := 0.0
var _style_cache: Dictionary = {}
var _particles: Array = []
var _popups: Array = []
var _banners: Array = []
var _notice := ""
var _notice_time := 0.0
var _shake_time := 0.0
var _shake := Vector2.ZERO
var _press_position := Vector2.ZERO
var _pressed_target: Dictionary = {}
var _pointer_index := -999
var _last_touch_msec := -1000
var _drag_card := ""
var _drag_point := Vector2.ZERO
var _drag_cell := Vector2i(-1, -1)


func _ready() -> void:
	custom_minimum_size = Vector2(760, 520)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	set_process(true)
	resized.connect(_layout_rects)
	_layout_rects()


func bind(value, screen = null) -> void:
	engine = value
	game_screen = screen
	selected_card = ""
	shovel_mode = false
	_particles.clear()
	_popups.clear()
	_banners.clear()
	_notice = ""
	_notice_time = 0.0
	_press_position = Vector2.ZERO
	_pressed_target = {}
	_pointer_index = -999
	_drag_card = ""
	_drag_point = Vector2.ZERO
	_drag_cell = Vector2i(-1, -1)
	_style_cache.clear()
	_layout_rects()
	queue_redraw()


func preview_ready() -> void:
	if engine != null and str(engine.state.get("phase", "")) == "playing":
		var cards: Array = engine.allowed_plant_ids()
		if not cards.is_empty():
			selected_card = str(cards[0])
	queue_redraw()


func clear_selection() -> void:
	selected_card = ""
	shovel_mode = false
	queue_redraw()


func cancel_inputs() -> void:
	_pointer_index = -999
	_pressed_target = {}
	_press_position = Vector2.ZERO
	_drag_card = ""
	_drag_point = Vector2.ZERO
	_drag_cell = Vector2i(-1, -1)
	queue_redraw()


func set_interactive(value: bool) -> void:
	interactive = value
	if not value:
		cancel_inputs()
	queue_redraw()


func flash_notice(message: String, seconds: float = 2.0) -> void:
	_notice = message
	_notice_time = maxf(0.35, seconds)
	queue_redraw()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		cancel_inputs()


func _process(delta: float) -> void:
	if _parent_paused():
		return
	_clock += delta
	_notice_time = maxf(0.0, _notice_time - delta)
	_shake_time = maxf(0.0, _shake_time - delta)
	_shake = Vector2.ZERO if _shake_time <= 0.0 else Vector2(
		randf_range(-1.0, 1.0) * _shake_time * 18.0,
		randf_range(-1.0, 1.0) * _shake_time * 18.0
	)
	for index in range(_particles.size() - 1, -1, -1):
		var raw: Variant = _particles[index]
		if not raw is Dictionary:
			_particles.remove_at(index)
			continue
		var particle: Dictionary = raw
		particle.age = float(particle.get("age", 0.0)) + delta
		if float(particle.age) >= float(particle.get("life", 0.5)):
			_particles.remove_at(index)
			continue
		var velocity: Vector2 = particle.get("velocity", Vector2.ZERO)
		velocity.y += float(particle.get("gravity", 0.0)) * delta
		particle.velocity = velocity
		particle.position = particle.get("position", Vector2.ZERO) + velocity * delta
		_particles[index] = particle
	for index in range(_popups.size() - 1, -1, -1):
		var raw: Variant = _popups[index]
		if not raw is Dictionary:
			_popups.remove_at(index)
			continue
		var popup: Dictionary = raw
		popup.age = float(popup.get("age", 0.0)) + delta
		if float(popup.age) >= float(popup.get("life", 0.85)):
			_popups.remove_at(index)
			continue
		popup.position = popup.get("position", Vector2.ZERO) + Vector2(0, -34.0 * delta)
		_popups[index] = popup
	for index in range(_banners.size() - 1, -1, -1):
		var raw: Variant = _banners[index]
		if not raw is Dictionary:
			_banners.remove_at(index)
			continue
		var banner: Dictionary = raw
		banner.age = float(banner.get("age", 0.0)) + delta
		if float(banner.age) >= float(banner.get("life", 2.2)):
			_banners.remove_at(index)
			continue
		_banners[index] = banner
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
		cancel_inputs()
		return
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		accept_event()
		if event.pressed:
			if _pointer_index == -999:
				_pointer_index = event.index
				_pointer_down(event.position)
		elif event.index == _pointer_index:
			_pointer_up(event.position)
	elif event is InputEventScreenDrag:
		_last_touch_msec = Time.get_ticks_msec()
		if event.index == _pointer_index:
			_update_drag(event.position)
			if _press_position.distance_to(event.position) > TAP_SLOP and _drag_card.is_empty():
				_pressed_target = {}
			accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		accept_event()
		if event.pressed:
			_pointer_index = -1
			_pointer_down(event.position)
		elif _pointer_index == -1:
			_pointer_up(event.position)
	elif event is InputEventMouseMotion and _pointer_index == -1:
		_update_drag(event.position)
		if _press_position.distance_to(event.position) > TAP_SLOP and _drag_card.is_empty():
			_pressed_target = {}
		accept_event()


func _pointer_down(point: Vector2) -> void:
	_press_position = point
	_pressed_target = _target_at(point)
	_drag_card = ""
	_drag_point = point
	_drag_cell = Vector2i(-1, -1)
	if not _pressed_target.is_empty() and str(_pressed_target.get("type", "")) == "card":
		_drag_card = str(_pressed_target.get("id", ""))
	queue_redraw()


func _pointer_up(point: Vector2) -> void:
	var drag_card := _drag_card
	var drag_cell := _cell_at(point)
	_drag_card = ""
	_drag_point = Vector2.ZERO
	_drag_cell = Vector2i(-1, -1)
	if not drag_card.is_empty() and drag_cell.x >= 0 and drag_cell.y >= 0 and _press_position.distance_to(point) > TAP_SLOP:
		var drag_definition: Dictionary = engine.plant_definition(drag_card) if engine != null else {}
		if engine == null or not engine.card_is_selectable(drag_card):
			flash_notice("%s现在还不能种" % str(drag_definition.get("name", "这张灵植卡")))
			AudioFX.play("wrong")
			_pointer_index = -999
			_pressed_target = {}
			queue_redraw()
			return
		selected_card = drag_card
		shovel_mode = false
		action_requested.emit({
			"type": "plant",
			"row": drag_cell.y,
			"column": drag_cell.x,
			"cardId": drag_card,
		})
		_pointer_index = -999
		_pressed_target = {}
		queue_redraw()
		return
	var released := _target_at(point)
	var pressed := _pressed_target
	_pointer_index = -999
	_pressed_target = {}
	if not pressed.is_empty() and not released.is_empty() and _same_target(pressed, released) and _press_position.distance_to(point) <= TAP_SLOP:
		_activate_target(pressed)
	queue_redraw()


func _update_drag(point: Vector2) -> void:
	if _drag_card.is_empty():
		return
	_drag_point = point
	_drag_cell = _cell_at(point)
	queue_redraw()


func _same_target(first: Dictionary, second: Dictionary) -> bool:
	return (
		str(first.get("type", "")) == str(second.get("type", ""))
		and str(first.get("id", "")) == str(second.get("id", ""))
		and int(first.get("row", -1)) == int(second.get("row", -1))
		and int(first.get("column", -1)) == int(second.get("column", -1))
	)


func _target_at(point: Vector2) -> Dictionary:
	for identifier in _card_order:
		var rect: Rect2 = _card_rects.get(identifier, Rect2())
		if rect.grow(5.0).has_point(point):
			return {"type": "card", "id": identifier}
	if _shovel_rect.grow(5.0).has_point(point):
		return {"type": "shovel_toggle"}
	var suns: Array = engine.state.get("suns", []) if engine != null else []
	for index in range(suns.size() - 1, -1, -1):
		var raw: Variant = suns[index]
		if not raw is Dictionary:
			continue
		var center := _world_to_screen(float(raw.get("x", 0.0)), maxf(0.08, float(raw.get("y", 0.0))))
		if point.distance_to(center) <= maxf(24.0, _cell_size * 0.42):
			return {"type": "sun", "id": str(raw.get("id", ""))}
	if not _lawn_rect.has_point(point):
		return {}
	var cell := _cell_at(point)
	if cell.x >= 0 and cell.y >= 0:
		return {"type": "cell", "row": cell.y, "column": cell.x}
	return {}


func _activate_target(target: Dictionary) -> void:
	match str(target.get("type", "")):
		"card":
			var identifier := str(target.get("id", ""))
			if engine == null or not engine.card_is_selectable(identifier):
				var definition: Dictionary = engine.plant_definition(identifier) if engine != null else {}
				var name := str(definition.get("name", "这张灵植卡"))
				if engine != null and engine.card_cooldown_left(identifier) > 0.0:
					flash_notice("%s还在生长，再等 %s 秒" % [name, ceili(engine.card_cooldown_left(identifier))])
				else:
					flash_notice("%s现在还不能种" % name)
				AudioFX.play("wrong")
				return
			selected_card = identifier
			shovel_mode = false
			action_requested.emit({"type": "select_card", "cardId": identifier})
			AudioFX.play("select")
		"shovel_toggle":
			selected_card = ""
			shovel_mode = not shovel_mode
			AudioFX.play("select")
			flash_notice("铲子拿好了，再点一株灵植" if shovel_mode else "把铲子放回工具袋")
		"sun":
			action_requested.emit({"type": "collect_sun", "id": str(target.get("id", ""))})
		"cell":
			if shovel_mode:
				action_requested.emit({"type": "shovel", "row": int(target.get("row", -1)), "column": int(target.get("column", -1))})
			elif not selected_card.is_empty():
				action_requested.emit({"type": "plant", "row": int(target.get("row", -1)), "column": int(target.get("column", -1)), "cardId": selected_card})
			else:
				flash_notice("先点一张灵植卡，再点草坪")
				AudioFX.play("tap")


func _cell_at(point: Vector2) -> Vector2i:
	if _lawn_rect.size.x <= 1.0 or _lawn_rect.size.y <= 1.0 or not _lawn_rect.has_point(point):
		return Vector2i(-1, -1)
	var column := int(floor((point.x - _lawn_rect.position.x) / _cell_size))
	var row := int(floor((point.y - _lawn_rect.position.y) / _cell_size))
	if column < 0 or column >= int(engine.state.get("columns", 9)):
		return Vector2i(-1, -1)
	if row < 0 or row >= int(engine.state.get("rows", 5)):
		return Vector2i(-1, -1)
	return Vector2i(column, row)


func _blocked() -> bool:
	if engine == null or str(engine.state.get("phase", "")) != "playing":
		return true
	if game_screen != null and game_screen.has_method("is_input_blocked") and bool(game_screen.call("is_input_blocked")):
		return true
	return false


func _layout_rects() -> void:
	if size.x <= 1.0 or size.y <= 1.0:
		return
	var margin := clampf(minf(size.x, size.y) * 0.012, 8.0, 16.0)
	var bank_height := clampf(size.y * 0.145, 94.0, 134.0)
	var footer_height := clampf(size.y * 0.056, 42.0, 58.0)
	var gap := 8.0
	_bank_rect = Rect2(Vector2(margin, margin), Vector2(size.x - margin * 2.0, bank_height))
	_footer_rect = Rect2(Vector2(margin, size.y - margin - footer_height), Vector2(size.x - margin * 2.0, footer_height))
	var rows := maxi(1, int(engine.state.get("rows", 5))) if engine != null else 5
	var columns := maxi(1, int(engine.state.get("columns", 9))) if engine != null else 9
	var room_rect := Rect2(
		Vector2(margin + 8.0, _bank_rect.end.y + gap),
		Vector2(size.x - margin * 2.0 - 16.0, maxf(80.0, _footer_rect.position.y - _bank_rect.end.y - gap * 2.0))
	)
	var house_ratio := 0.92
	_cell_size = minf(room_rect.size.x / (float(columns) + house_ratio), room_rect.size.y / float(rows))
	_cell_size = maxf(20.0, _cell_size)
	var lawn_size := Vector2(_cell_size * float(columns), _cell_size * float(rows))
	var house_width := _cell_size * house_ratio
	var total_width := lawn_size.x + house_width
	var origin := Vector2(
		room_rect.position.x + (room_rect.size.x - total_width) * 0.5,
		room_rect.position.y + (room_rect.size.y - lawn_size.y) * 0.5
	)
	_house_rect = Rect2(origin, Vector2(house_width, lawn_size.y))
	_lawn_rect = Rect2(origin + Vector2(house_width, 0), lawn_size)
	_layout_bank()
	_layout_footer()
	queue_redraw()


func _layout_bank() -> void:
	_card_rects.clear()
	_card_order.clear()
	var inner := _bank_rect.grow(-7.0)
	var desired_sun := clampf(inner.size.y * 0.98, 78.0, 118.0)
	var sun_width := desired_sun * 1.18
	var shovel_width := desired_sun * 0.83
	var gap := 8.0
	_sun_rect = Rect2(inner.position, Vector2(sun_width, inner.size.y))
	_shovel_rect = Rect2(Vector2(inner.end.x - shovel_width, inner.position.y), Vector2(shovel_width, inner.size.y))
	var cards_left := _sun_rect.end.x + gap
	var cards_right := _shovel_rect.position.x - gap
	var cards_width := maxf(1.0, cards_right - cards_left)
	var card_ids: Array = engine.allowed_plant_ids() if engine != null else []
	if card_ids.is_empty():
		return
	var card_gap := 7.0
	var card_width := clampf((cards_width - card_gap * float(card_ids.size() - 1)) / float(card_ids.size()), 64.0, 142.0)
	var total_width := card_width * float(card_ids.size()) + card_gap * float(card_ids.size() - 1)
	var start_x := cards_left + maxf(0.0, (cards_width - total_width) * 0.5)
	for index in card_ids.size():
		var identifier := str(card_ids[index])
		_card_order.append(identifier)
		_card_rects[identifier] = Rect2(
			Vector2(start_x + float(index) * (card_width + card_gap), inner.position.y + 2.0),
			Vector2(card_width, inner.size.y - 4.0)
		)


func _layout_footer() -> void:
	_footer_rect = Rect2(_footer_rect.position, _footer_rect.size)


func _draw() -> void:
	ArcadeArt.draw_backdrop(self, "garden_guard", Rect2(Vector2.ZERO, size), 0.10, Vector2(0.50, 0.52))
	draw_style_box(
		_style("field-shell", Color(0.03, 0.04, 0.04, 0.18), 14, Color(accent, 0.52), 2, 8, Color(0, 0, 0, 0.12)),
		Rect2(Vector2(4, 4), size - Vector2(8, 8))
	)
	if engine == null or size.x <= 1.0 or size.y <= 1.0:
		_draw_empty()
		return
	_draw_bank()
	_draw_lawn()
	_draw_selection()
	_draw_drag_card()
	_draw_plants()
	_draw_suns()
	_draw_enemies()
	_draw_projectiles()
	_draw_footer()
	_draw_effects()
	_draw_notice()


func _draw_empty() -> void:
	var font := PlaygroundUI.font()
	var text := "桃园正在整理"
	draw_string(font, size * 0.5 - Vector2(90, 0), text, HORIZONTAL_ALIGNMENT_CENTER, 180, 24, ArcadeArt.FOREGROUND)


func _draw_bank() -> void:
	draw_style_box(_style("bank", Color(0.04, 0.04, 0.05, 0.72), 14, Color(accent, 0.52), 2, 5, Color(0, 0, 0, 0.20)), _bank_rect)
	_draw_sun_counter()
	for identifier in _card_order:
		var card_rect: Rect2 = _card_rects.get(identifier, Rect2())
		_draw_seed_card(identifier, card_rect)
	_draw_shovel()


func _draw_sun_counter() -> void:
	draw_style_box(_style("sun-panel", PlaygroundUI.mix(Color("#f3c557"), soft, 0.54), 19, Color("#c69032"), 2), _sun_rect)
	var center := _sun_rect.position + Vector2(_sun_rect.size.x * 0.33, _sun_rect.size.y * 0.5)
	var radius := minf(_sun_rect.size.x, _sun_rect.size.y) * 0.22
	for ray in 8:
		var angle := TAU * float(ray) / 8.0 + _clock * 0.16
		draw_line(
			center + Vector2(cos(angle), sin(angle)) * radius * 1.25,
			center + Vector2(cos(angle), sin(angle)) * radius * 1.62,
			Color("#f4cf6a", 0.9),
			maxf(2.0, radius * 0.10),
			true
		)
	draw_circle(center, radius, Color("#f4c74e"))
	draw_circle(center - Vector2(radius * 0.24, radius * 0.26), radius * 0.48, Color(1.0, 0.94, 0.66, 0.9))
	var font := PlaygroundUI.font()
	draw_string(font, _sun_rect.position + Vector2(_sun_rect.size.x * 0.52, _sun_rect.size.y * 0.52), str(int(engine.state.get("sun", 0))), HORIZONTAL_ALIGNMENT_LEFT, _sun_rect.size.x * 0.46, maxi(20, int(_sun_rect.size.y * 0.27)), PlaygroundUI.INK)
	draw_string(font, _sun_rect.position + Vector2(_sun_rect.size.x * 0.55, _sun_rect.size.y * 0.84), "仙露", HORIZONTAL_ALIGNMENT_LEFT, _sun_rect.size.x * 0.4, maxi(11, int(_sun_rect.size.y * 0.13)), PlaygroundUI.INK_SOFT)


func _draw_seed_card(identifier: String, rect: Rect2) -> void:
	if rect.size.x <= 1.0 or rect.size.y <= 1.0:
		return
	var definition: Dictionary = engine.plant_definition(identifier)
	if definition.is_empty():
		return
	var tint := Color(str(definition.get("color", "#68a94b")))
	var light := Color(str(definition.get("soft", "#dff0c9")))
	var selected := identifier == selected_card
	var cost := int(definition.get("cost", 0))
	var cool_left: float = float(engine.card_cooldown_left(identifier))
	var affordable := int(engine.state.get("sun", 0)) >= cost
	var card_rect := rect
	if selected:
		card_rect.position.y -= 2.0
		card_rect.size.y += 2.0
	draw_style_box(
		_style(
			"card-" + identifier + "-" + ("on" if selected else "off"),
			PlaygroundUI.mix(light, Color.WHITE, 0.18 if affordable else 0.48),
			18,
			accent if selected else PlaygroundUI.mix(tint, Color.WHITE, 0.28),
			3 if selected else 1,
			6 if selected else 2,
			Color(0.08, 0.05, 0.03, 0.16 if selected else 0.06)
		),
		card_rect
	)
	var icon_radius := minf(card_rect.size.y * 0.28, card_rect.size.x * 0.31)
	if selected:
		draw_arc(card_rect.get_center() + Vector2(0, -card_rect.size.y * 0.20), icon_radius * 1.55, 0, TAU, 30, Color(accent, 0.16), 8.0, true)
	_draw_plant_shape(card_rect.position + Vector2(card_rect.size.x * 0.5, card_rect.size.y * 0.34), icon_radius, definition, 1.0 if affordable else 0.66, false)
	var font := PlaygroundUI.font()
	var name_size := maxi(12, int(card_rect.size.y * 0.145))
	var name_y := card_rect.position.y + card_rect.size.y * 0.73
	draw_string(font, Vector2(card_rect.position.x + 7.0, name_y), str(definition.get("name", identifier)), HORIZONTAL_ALIGNMENT_LEFT, card_rect.size.x - 14.0, name_size, PlaygroundUI.INK if affordable else PlaygroundUI.INK_SOFT)
	var cost_center := Vector2(card_rect.position.x + card_rect.size.x - 18.0, card_rect.position.y + card_rect.size.y - 18.0)
	draw_circle(cost_center, maxf(8.0, card_rect.size.y * 0.095), Color("#f3c557"))
	draw_circle(cost_center - Vector2(2.0, 2.5), maxf(4.0, card_rect.size.y * 0.048), Color(1, 0.95, 0.70, 0.8))
	var cost_size := maxi(10, int(card_rect.size.y * 0.12))
	draw_string(font, Vector2(cost_center.x - 15.0, cost_center.y + cost_size * 0.36), str(cost), HORIZONTAL_ALIGNMENT_CENTER, 30.0, cost_size, Color("#654719"))
	if cool_left > 0.001:
		var cooldown_total := maxf(0.2, float(definition.get("cooldown", 1.0)))
		var ratio := clampf(cool_left / cooldown_total, 0.0, 1.0)
		var shade := Rect2(card_rect.position, Vector2(card_rect.size.x, card_rect.size.y * ratio))
		draw_rect(shade, Color(0.16, 0.14, 0.12, 0.38), true)
		var cooldown_center := card_rect.get_center()
		var cooldown_radius := minf(card_rect.size.x, card_rect.size.y) * 0.40
		draw_arc(
			cooldown_center,
			cooldown_radius,
			-PI * 0.5,
			-PI * 0.5 + TAU * (1.0 - ratio),
			30,
			Color("#f3d172", 0.88),
			maxf(3.0, card_rect.size.y * 0.028),
			true
		)
		draw_string(font, card_rect.position + Vector2(0, card_rect.size.y * 0.5 + 6.0), "%ds" % ceili(cool_left), HORIZONTAL_ALIGNMENT_CENTER, card_rect.size.x, maxi(14, int(card_rect.size.y * 0.17)), Color(1, 0.96, 0.86))
	elif not affordable:
		draw_rect(Rect2(card_rect.position, card_rect.size), Color(0.15, 0.13, 0.11, 0.12), true)


func _draw_shovel() -> void:
	draw_style_box(
		_style(
			"shovel-on" if shovel_mode else "shovel-off",
			PlaygroundUI.mix(Color("#f4ead6"), Color.WHITE, 0.22),
			19,
			accent if shovel_mode else PlaygroundUI.TOOL_LINE,
			3 if shovel_mode else 1
		),
		_shovel_rect
	)
	var center := _shovel_rect.get_center() + Vector2(0, -4.0)
	var scale := minf(_shovel_rect.size.x, _shovel_rect.size.y) * 0.22
	var handle_color := accent if shovel_mode else Color("#7b6655")
	draw_line(center + Vector2(-scale * 0.70, -scale * 1.35), center + Vector2(scale * 0.42, scale * 0.38), handle_color, maxf(4.0, scale * 0.28), true)
	draw_line(center + Vector2(-scale * 1.03, -scale * 1.67), center + Vector2(-scale * 0.39, -scale * 1.55), handle_color, maxf(4.0, scale * 0.30), true)
	var blade := PackedVector2Array([
		center + Vector2(scale * 0.05, scale * 0.12),
		center + Vector2(scale * 0.88, scale * 0.28),
		center + Vector2(scale * 0.72, scale * 1.18),
		center + Vector2(scale * 0.25, scale * 1.46),
		center + Vector2(-scale * 0.35, scale * 0.95),
	])
	draw_colored_polygon(blade, PlaygroundUI.mix(Color("#aab3b1"), Color.WHITE, 0.12))
	draw_string(PlaygroundUI.font(), _shovel_rect.position + Vector2(0, _shovel_rect.size.y - 10.0), "铲除", HORIZONTAL_ALIGNMENT_CENTER, _shovel_rect.size.x, maxi(10, int(_shovel_rect.size.y * 0.12)), PlaygroundUI.INK_SOFT)


func _draw_lawn() -> void:
	var shake := _shake
	var lawn := Rect2(_lawn_rect.position + shake, _lawn_rect.size)
	var house := Rect2(_house_rect.position + shake, _house_rect.size)
	draw_style_box(_style("lawn-frame", Color(0.05, 0.07, 0.05, 0.44), 14, Color(accent, 0.48), 3, 5, Color(0, 0, 0, 0.24)), Rect2(house.position - Vector2(5, 5), Vector2(house.size.x + lawn.size.x + 10.0, lawn.size.y + 10.0)))
	draw_rect(house, Color(0.17, 0.07, 0.10, 0.82))
	draw_rect(house.grow(-6.0), Color(0.38, 0.15, 0.18, 0.76))
	for row in int(engine.state.get("rows", 5)):
		var row_rect := Rect2(lawn.position + Vector2(0, float(row) * _cell_size), Vector2(lawn.size.x, _cell_size))
		var row_tint := Color(0.27, 0.45, 0.22, 0.64) if row % 2 == 0 else Color(0.21, 0.38, 0.20, 0.64)
		draw_rect(row_rect, row_tint)
		draw_line(row_rect.position, Vector2(row_rect.end.x, row_rect.position.y), Color(1, 1, 1, 0.075), 1.0)
		for col in int(engine.state.get("columns", 9)):
			var center := row_rect.position + Vector2((float(col) + 0.5) * _cell_size, _cell_size * 0.5)
			var mark := (row * 13 + col * 7) % 11
			if mark == 1:
				draw_circle(center + Vector2(_cell_size * 0.24, _cell_size * 0.17), maxf(1.5, _cell_size * 0.035), Color("#d9e8a6", 0.7))
			elif mark == 5:
				draw_line(center + Vector2(-4, 5), center + Vector2(2, -6), Color("#4f7b42", 0.55), 2.0, true)
				draw_circle(center + Vector2(4, -6), maxf(2.0, _cell_size * 0.035), Color("#f1d06d", 0.82))
	for col in int(engine.state.get("columns", 9)):
		var x := lawn.position.x + float(col) * _cell_size
		draw_line(Vector2(x, lawn.position.y), Vector2(x, lawn.end.y), Color(0.16, 0.26, 0.13, 0.09), 1.0)
	for row in int(engine.state.get("rows", 5)):
		var y := lawn.position.y + float(row) * _cell_size
		draw_line(Vector2(lawn.position.x, y), Vector2(lawn.end.x, y), Color(0.13, 0.20, 0.10, 0.15), 1.0)
		_draw_mower(row, house)
	draw_style_box(_style("lawn-border", Color.TRANSPARENT, 22, Color("#8d6840"), 3), Rect2(house.position - Vector2(5, 5), Vector2(house.size.x + lawn.size.x + 10.0, lawn.size.y + 10.0)))
	draw_style_box(_style("lawn-inner", Color.TRANSPARENT, 14, Color(1, 1, 1, 0.20), 1), Rect2(lawn.position + Vector2(2, 2), lawn.size - Vector2(4, 4)))
	draw_string(
		PlaygroundUI.font(),
		house.position + Vector2(4.0, 22.0),
		"蟠桃园",
		HORIZONTAL_ALIGNMENT_CENTER,
		house.size.x - 8.0,
		maxi(11, int(_cell_size * 0.28)),
		Color(1.0, 0.94, 0.78, 0.86)
	)


func _draw_mower(row: int, house: Rect2) -> void:
	var armed := true
	for raw in engine.state.get("mowers", []):
		if raw is Dictionary and int(raw.get("row", -1)) == row:
			armed = bool(raw.get("armed", true))
			break
	var center := Vector2(house.get_center().x, house.position.y + (float(row) + 0.54) * _cell_size)
	var radius := _cell_size * 0.24
	var body := accent if armed else Color("#8f887c")
	if armed:
		draw_circle(center + Vector2(0, radius * 0.78), radius * 1.10, Color(0.08, 0.05, 0.03, 0.18))
	draw_style_box(_style("mower-body-" + str(armed), body, int(radius), body.darkened(0.18), 2), Rect2(center - Vector2(radius * 1.05, radius * 0.64), Vector2(radius * 2.10, radius * 1.28)))
	draw_circle(center + Vector2(-radius * 0.58, radius * 0.62), radius * 0.36, Color("#4e3b2e"))
	draw_circle(center + Vector2(radius * 0.58, radius * 0.62), radius * 0.36, Color("#4e3b2e"))
	draw_circle(center + Vector2(-radius * 0.58, radius * 0.62), radius * 0.18, Color("#b68852"))
	draw_circle(center + Vector2(radius * 0.58, radius * 0.62), radius * 0.18, Color("#b68852"))
	if armed:
		draw_circle(center + Vector2(-radius * 0.28, -radius * 0.18), radius * 0.08, Color("#2e241f"))
		draw_circle(center + Vector2(radius * 0.28, -radius * 0.18), radius * 0.08, Color("#2e241f"))
		draw_arc(center + Vector2(0, radius * 0.03), radius * 0.29, 0.18, PI - 0.18, 12, Color("#2e241f"), maxf(1.5, radius * 0.06), true)
		draw_circle(center + Vector2(0, -radius * 0.66), radius * 0.28, Color("#f5c653"))
		draw_circle(center + Vector2(0, -radius * 0.66), radius * 0.14, Color("#fff1af"))
	else:
		draw_line(center + Vector2(-radius * 0.58, -radius * 0.28), center + Vector2(radius * 0.58, radius * 0.32), Color(1, 1, 1, 0.25), 3.0, true)


func _draw_selection() -> void:
	if selected_card.is_empty() and not shovel_mode:
		return
	var font := PlaygroundUI.font()
	for row in int(engine.state.get("rows", 5)):
		for column in int(engine.state.get("columns", 9)):
			var occupied: bool = not bool(engine.cell_empty(row, column))
			if (shovel_mode and not occupied) or (not shovel_mode and occupied):
				continue
			var rect := Rect2(
				_lawn_rect.position + Vector2(float(column) * _cell_size, float(row) * _cell_size),
				Vector2(_cell_size, _cell_size)
			).grow(-3.0)
			var tint := Color("#c75c45") if shovel_mode else accent
			draw_style_box(_style("select-cell-" + str(shovel_mode), Color(tint, 0.15), 12, Color(tint, 0.42), 2), rect)
	var text := "铲子：点一株灵植收回" if shovel_mode else "已选 %s · 点草地种下" % str(engine.plant_definition(selected_card).get("name", "灵植"))
	var pill_width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(12, int(_cell_size * 0.24))).x + 34.0
	var pill := Rect2(Vector2(_lawn_rect.get_center().x - pill_width * 0.5, _lawn_rect.position.y + 5.0), Vector2(pill_width, maxf(30.0, _cell_size * 0.34)))
	draw_style_box(_style("select-pill", Color(0.13, 0.12, 0.10, 0.76), 14), pill)
	draw_string(font, pill.position + Vector2(17, pill.size.y * 0.68), text, HORIZONTAL_ALIGNMENT_LEFT, pill.size.x - 34.0, maxi(12, int(_cell_size * 0.24)), Color(1, 0.96, 0.86))


func _draw_drag_card() -> void:
	if _drag_card.is_empty():
		return
	var definition: Dictionary = engine.plant_definition(_drag_card)
	if definition.is_empty():
		return
	if _drag_cell.x >= 0 and _drag_cell.y >= 0:
		var cell_rect := Rect2(
			_lawn_rect.position + Vector2(float(_drag_cell.x) * _cell_size, float(_drag_cell.y) * _cell_size),
			Vector2.ONE * _cell_size
		).grow(-3.0)
		var available := bool(engine.cell_empty(_drag_cell.y, _drag_cell.x))
		var tint := Color(accent, 0.22) if available else Color("#a95142", 0.22)
		draw_style_box(_style("drag-cell", tint, 12, Color(accent if available else Color("#a95142"), 0.74), 3), cell_rect)
	var radius := clampf(_cell_size * 0.52, 26.0, 54.0)
	draw_circle(_drag_point + Vector2(0, 6), radius * 1.18, Color(0.12, 0.08, 0.05, 0.16))
	_draw_plant_shape(_drag_point, radius, definition, 0.94, true)
	if _drag_cell.x < 0 or _drag_cell.y < 0:
		draw_arc(_drag_point, radius * 1.35, 0, TAU, 30, Color(accent, 0.55), 3.0, true)


func _draw_plants() -> void:
	var shake := _shake
	var plants: Array = engine.state.get("plants", [])
	for raw in plants:
		if not raw is Dictionary:
			continue
		var definition: Dictionary = engine.plant_definition(str(raw.get("kind", "")))
		if definition.is_empty():
			continue
		var center := _cell_center(int(raw.get("row", 0)), int(raw.get("column", 0))) + shake
		var bob := sin(_clock * 2.1 + float(int(raw.get("column", 0)) * 7 + int(raw.get("row", 0)) * 3)) * _cell_size * 0.018
		center.y += bob
		var shape := str(definition.get("shape", ""))
		var radius := _cell_size * (0.33 if shape in ["nut", "peach", "pepper"] else 0.31)
		draw_set_transform(center + Vector2(0, radius * 0.76), 0.0, Vector2(1.0, 0.33))
		draw_circle(Vector2.ZERO, radius * 0.92, Color(0.08, 0.06, 0.03, 0.18))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var hp_ratio := clampf(float(raw.get("hp", 1)) / maxf(1.0, float(raw.get("maxHp", 1))), 0.0, 1.0)
		if hp_ratio < 0.999:
			var bar := Rect2(center + Vector2(-radius, radius * 1.23), Vector2(radius * 2.0, maxf(4.0, _cell_size * 0.055)))
			draw_rect(bar, Color("#533927"))
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * hp_ratio, bar.size.y)), Color("#79b04f").lerp(Color("#d05b4f"), 1.0 - hp_ratio))
		if shape in ["pea", "ice", "twin"]:
			var plant_tint := Color(str(definition.get("color", "#68a94b"))).lightened(0.18)
			if ArcadeArt.draw_prop(self, "garden_guard", "actor", Rect2(center - Vector2(radius * 1.40, radius * 2.30), Vector2(radius * 2.80, radius * 2.80)), plant_tint):
				continue
		_draw_plant_shape(center, radius, definition, 1.0, true)
		if str(definition.get("kind", "")) in ["row_bomb", "burst"]:
			var fuse_ratio := clampf(float(raw.get("fuse", 0.0)) / maxf(0.1, float(definition.get("fuse", 0.6))), 0.0, 1.0)
			if fuse_ratio > 0.0 and fmod(_clock * 8.0, 1.0) > 0.42:
				draw_circle(center + Vector2(0, -radius * 0.85), radius * 0.16, Color("#ffe387"))
				draw_circle(center + Vector2(0, -radius * 0.85), radius * 0.08, Color("#f27e46"))


func _draw_suns() -> void:
	var font := PlaygroundUI.font()
	for raw in engine.state.get("suns", []):
		if not raw is Dictionary:
			continue
		var y := maxf(0.08, float(raw.get("y", 0.0)))
		var center := _world_to_screen(float(raw.get("x", 0.0)), y)
		var radius := clampf(_cell_size * 0.24, 14.0, 27.0)
		var wobble := sin(_clock * 3.0 + float(raw.get("row", 0))) * 2.5
		center.x += wobble
		for ray in 8:
			var angle := TAU * float(ray) / 8.0 + _clock * 0.12
			draw_line(
				center + Vector2(cos(angle), sin(angle)) * radius * 1.1,
				center + Vector2(cos(angle), sin(angle)) * radius * 1.48,
				Color("#f4d269", 0.72),
				maxf(2.0, radius * 0.10),
				true
			)
		draw_circle(center, radius, Color("#f2c24c"))
		draw_circle(center - Vector2(radius * 0.25, radius * 0.28), radius * 0.55, Color(1.0, 0.94, 0.65, 0.84))
		draw_arc(center, radius * 0.98, 0, TAU, 22, Color("#c58b33", 0.68), maxf(1.5, radius * 0.08), true)
		var amount := str(int(raw.get("value", 25)))
		draw_string(font, center + Vector2(-radius, radius * 0.22), amount, HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, maxi(10, int(radius * 0.70)), Color("#72501d"))


func _draw_enemies() -> void:
	var shake := _shake
	for raw in engine.state.get("enemies", []):
		if not raw is Dictionary:
			continue
		var definition: Dictionary = engine.enemy_definition(str(raw.get("kind", "")))
		if definition.is_empty():
			continue
		var row := int(raw.get("row", 0))
		var center := _world_to_screen(float(raw.get("x", 0.0)), float(row) + 0.5) + shake
		var radius := _cell_size * (0.39 if bool(raw.get("boss", false)) else 0.30)
		if center.x < _lawn_rect.position.x - radius * 2.0 or center.x > _lawn_rect.end.x + radius * 3.0:
			continue
		if float(engine.state.get("elapsed", 0.0)) < float(raw.get("slowUntil", 0.0)):
			draw_circle(center, radius * 1.35, Color(0.52, 0.80, 0.96, 0.17))
			draw_arc(center, radius * 1.32, 0, TAU, 28, Color(0.66, 0.90, 1.0, 0.60), 2.5, true)
		if float(raw.get("armor", 0.0)) > 0.0:
			draw_arc(center, radius * 1.12, PI, TAU, 20, Color("#dce4e8"), 4.0, true)
			draw_string(PlaygroundUI.font(), center + Vector2(-28, -radius * 1.1), "护盔", HORIZONTAL_ALIGNMENT_CENTER, 56, 12, Color("#f3ebd5"))
		if bool(raw.get("boss", false)):
			draw_string(PlaygroundUI.font(), center + Vector2(-50, -radius * 1.6), "妖王 · 第 %s 阶段" % int(raw.get("bossPhase", 1)), HORIZONTAL_ALIGNMENT_CENTER, 100, 13, Color("#ffe8a0"))
		if float(raw.get("summonReadyAt", INF)) - float(engine.state.get("elapsed", 0.0)) > 0.0:
			draw_arc(center, radius * 1.38 + sin(_clock * 9.0) * 3.0, 0, TAU, 30, Color("#f2d185"), 3.0, true)
		draw_set_transform(center + Vector2(0, radius * 0.73), 0.0, Vector2(1.0, 0.32))
		draw_circle(Vector2.ZERO, radius * 0.96, Color(0.07, 0.05, 0.03, 0.20))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if str(definition.get("shape", "")) == "imp" and ArcadeArt.draw_prop(self, "garden_guard", "actor", Rect2(center - Vector2(radius * 1.25, radius * 1.65), Vector2(radius * 2.5, radius * 2.5)), Color("#a9c98e")):
			continue
		_draw_enemy_shape(center, radius, definition, raw)
		var hp_ratio := clampf(float(raw.get("hp", 1)) / maxf(1.0, float(raw.get("maxHp", 1))), 0.0, 1.0)
		if hp_ratio < 0.999:
			var bar := Rect2(center + Vector2(-radius * 1.12, radius * 1.23), Vector2(radius * 2.24, maxf(4.0, _cell_size * 0.055)))
			draw_rect(bar, Color("#4d2923"))
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * hp_ratio, bar.size.y)), Color("#d45d45"))


func _draw_projectiles() -> void:
	for raw in engine.state.get("projectiles", []):
		if not raw is Dictionary:
			continue
		var center := _world_to_screen(float(raw.get("x", 0.0)), float(raw.get("row", 0)) + 0.46)
		var radius := clampf(_cell_size * 0.085, 5.0, 12.0)
		var tint := Color("#83c65d") if str(raw.get("kind", "pea")) != "ice" else Color("#9cdbf1")
		draw_line(center - Vector2(radius * 2.1, 0), center - Vector2(radius * 0.4, 0), Color(tint, 0.35), radius * 0.9, true)
		draw_circle(center, radius, tint)
		draw_circle(center - Vector2(radius * 0.24, radius * 0.28), radius * 0.35, Color(1, 1, 1, 0.56))


func _draw_footer() -> void:
	var font := PlaygroundUI.font()
	var wave := int(engine.state.get("waveIndex", 0))
	var total := maxi(1, int(engine.state.get("waveTotal", 1)))
	var elapsed := float(engine.state.get("elapsed", 0.0))
	var title := str(engine.state.get("levelTitle", "蟠桃园"))
	var band: String = str({"easy": "轻松", "normal": "标准", "challenge": "挑战"}.get(str(engine.state.get("difficulty", "normal")), "标准"))
	draw_string(font, _footer_rect.position + Vector2(12, 19), "%s · %s" % [title, band], HORIZONTAL_ALIGNMENT_LEFT, _footer_rect.size.x * 0.28, maxi(11, int(_footer_rect.size.y * 0.27)), ArcadeArt.FOREGROUND)
	var wave_text := "准备守园" if wave <= 0 else "第 %s / %s 波" % [mini(wave, total), total]
	draw_string(font, _footer_rect.position + Vector2(_footer_rect.size.x * 0.31, 19), wave_text, HORIZONTAL_ALIGNMENT_LEFT, _footer_rect.size.x * 0.28, maxi(11, int(_footer_rect.size.y * 0.25)), accent)
	draw_string(font, _footer_rect.position + Vector2(_footer_rect.size.x - 102, 19), _format_time(elapsed), HORIZONTAL_ALIGNMENT_RIGHT, 90.0, maxi(11, int(_footer_rect.size.y * 0.25)), ArcadeArt.MUTED)
	var track := Rect2(_footer_rect.position + Vector2(12, _footer_rect.size.y * 0.55), Vector2(_footer_rect.size.x - 24, maxf(6.0, _footer_rect.size.y * 0.14)))
	draw_style_box(_style("wave-track", Color("#d9c8a5"), 4), track)
	draw_style_box(_style("wave-fill", accent, 4), Rect2(track.position, Vector2(track.size.x * clampf(float(wave) / float(total), 0.0, 1.0), track.size.y)))
	var hint := "点仙露收集 · 点灵植卡，再点草坪"
	if not selected_card.is_empty():
		hint = "已选 %s · 点草坪种下" % str(engine.plant_definition(selected_card).get("name", "灵植"))
	elif shovel_mode:
		hint = "铲子已拿起 · 点一株灵植收回"
	draw_string(font, _footer_rect.position + Vector2(0, _footer_rect.size.y - 3.0), hint, HORIZONTAL_ALIGNMENT_CENTER, _footer_rect.size.x, maxi(10, int(_footer_rect.size.y * 0.22)), ArcadeArt.MUTED)


func _draw_plant_shape(center: Vector2, radius: float, definition: Dictionary, alpha: float, with_face: bool) -> void:
	var shape := str(definition.get("shape", "pea"))
	var tint := Color(str(definition.get("color", "#68a94b")))
	var light := Color(str(definition.get("soft", "#dff0c9")))
	var ink := Color("#35402c")
	tint.a = alpha
	light.a = alpha
	ink.a = alpha
	match shape:
		"sun":
			draw_line(center + Vector2(0, radius * 0.30), center + Vector2(0, radius * 1.15), Color(0.24, 0.47, 0.22, alpha), maxf(3.0, radius * 0.13), true)
			_draw_leaf(center + Vector2(-radius * 0.18, radius * 0.74), -0.6, radius, Color(0.31, 0.58, 0.26, alpha))
			_draw_leaf(center + Vector2(radius * 0.18, radius * 0.92), 2.4, radius, Color(0.36, 0.64, 0.28, alpha))
			for petal in 12:
				var angle := TAU * float(petal) / 12.0 + _clock * 0.04
				var petal_center := center + Vector2(cos(angle), sin(angle)) * radius * 0.72
				draw_set_transform(petal_center, angle, Vector2(1.0, 0.58))
				draw_circle(Vector2.ZERO, radius * 0.29, Color(light, alpha))
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			draw_circle(center, radius * 0.68, Color(tint, alpha))
			draw_circle(center - Vector2(radius * 0.18, radius * 0.24), radius * 0.30, Color(light, alpha * 0.75))
			if with_face:
				_draw_face(center, radius * 0.38, ink, alpha)
		"nut":
			draw_set_transform(center, 0.0, Vector2(1.0, 1.08))
			draw_circle(Vector2.ZERO, radius * 0.86, tint)
			draw_circle(Vector2(-radius * 0.25, -radius * 0.28), radius * 0.32, Color(light, alpha * 0.50))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			draw_arc(center, radius * 0.88, 0.1, PI - 0.15, 24, Color(0.34, 0.22, 0.13, alpha * 0.45), maxf(1.5, radius * 0.06), true)
			draw_line(center + Vector2(radius * 0.48, -radius * 0.52), center + Vector2(radius * 0.28, -radius * 0.16), Color(0.36, 0.23, 0.13, alpha * 0.38), maxf(1.0, radius * 0.04))
			if with_face:
				_draw_face(center + Vector2(0, -radius * 0.06), radius * 0.38, ink, alpha)
		"twin":
			draw_line(center + Vector2(0, radius * 0.28), center + Vector2(0, radius * 1.12), Color(0.24, 0.47, 0.22, alpha), maxf(3.0, radius * 0.12), true)
			_draw_leaf(center + Vector2(-radius * 0.25, radius * 0.72), -0.55, radius, Color(0.31, 0.58, 0.26, alpha))
			_draw_leaf(center + Vector2(radius * 0.25, radius * 0.90), 2.5, radius, Color(0.36, 0.64, 0.28, alpha))
			for flip in [-1.0, 1.0]:
				var head := center + Vector2(float(flip) * radius * 0.38, -radius * 0.12)
				draw_circle(head, radius * 0.53, tint)
				draw_circle(head + Vector2(-radius * 0.16 * float(flip), -radius * 0.18), radius * 0.18, Color(light, alpha * 0.65))
				if with_face:
					_draw_face(head, radius * 0.25, ink, alpha)
		"pepper":
			var body := PackedVector2Array([
				center + Vector2(-radius * 0.42, -radius * 0.38),
				center + Vector2(radius * 0.38, -radius * 0.42),
				center + Vector2(radius * 0.50, radius * 0.32),
				center + Vector2(radius * 0.24, radius * 0.78),
				center + Vector2(-radius * 0.12, radius * 0.92),
				center + Vector2(-radius * 0.48, radius * 0.34),
			])
			draw_colored_polygon(body, tint)
			draw_circle(center + Vector2(-radius * 0.12, -radius * 0.08), radius * 0.26, Color(light, alpha * 0.35))
			draw_line(center + Vector2(-radius * 0.30, -radius * 0.42), center + Vector2(radius * 0.28, -radius * 0.44), Color(0.22, 0.48, 0.20, alpha), maxf(3.0, radius * 0.14), true)
			draw_line(center + Vector2(radius * 0.16, -radius * 0.44), center + Vector2(radius * 0.34, -radius * 0.88), Color(0.22, 0.48, 0.20, alpha), maxf(2.0, radius * 0.09), true)
			if with_face:
				_draw_face(center + Vector2(0, radius * 0.05), radius * 0.30, ink, alpha)
		"peach":
			draw_circle(center, radius * 0.82, tint)
			draw_circle(center + Vector2(-radius * 0.30, radius * 0.16), radius * 0.52, Color(tint.darkened(0.08), alpha))
			draw_line(center + Vector2(0, -radius * 0.74), center + Vector2(radius * 0.02, radius * 0.38), Color(0.48, 0.18, 0.22, alpha * 0.30), maxf(1.0, radius * 0.035))
			_draw_leaf(center + Vector2(radius * 0.16, -radius * 0.68), -0.5, radius * 0.9, Color(0.24, 0.53, 0.25, alpha))
			if with_face:
				_draw_face(center + Vector2(0, -radius * 0.04), radius * 0.34, ink, alpha)
		"ice":
			draw_line(center + Vector2(0, radius * 0.28), center + Vector2(0, radius * 1.10), Color(0.22, 0.45, 0.46, alpha), maxf(3.0, radius * 0.12), true)
			_draw_leaf(center + Vector2(-radius * 0.24, radius * 0.76), -0.6, radius, Color(0.30, 0.60, 0.57, alpha))
			_draw_leaf(center + Vector2(radius * 0.25, radius * 0.92), 2.5, radius, Color(0.36, 0.68, 0.64, alpha))
			draw_circle(center, radius * 0.72, tint)
			draw_circle(center + Vector2(-radius * 0.24, -radius * 0.24), radius * 0.28, Color(light, alpha * 0.72))
			for angle_index in 6:
				var angle := TAU * float(angle_index) / 6.0
				draw_line(center + Vector2(cos(angle), sin(angle)) * radius * 0.40, center + Vector2(cos(angle), sin(angle)) * radius * 0.68, Color(1, 1, 1, alpha * 0.60), maxf(1.0, radius * 0.04), true)
			if with_face:
				_draw_face(center, radius * 0.38, ink, alpha)
		_:
			draw_line(center + Vector2(0, radius * 0.24), center + Vector2(0, radius * 1.12), Color(0.24, 0.47, 0.22, alpha), maxf(3.0, radius * 0.13), true)
			_draw_leaf(center + Vector2(-radius * 0.20, radius * 0.78), -0.6, radius, Color(0.31, 0.58, 0.26, alpha))
			_draw_leaf(center + Vector2(radius * 0.22, radius * 0.96), 2.4, radius, Color(0.36, 0.64, 0.28, alpha))
			draw_circle(center, radius * 0.72, tint)
			draw_circle(center + Vector2(-radius * 0.24, -radius * 0.24), radius * 0.28, Color(light, alpha * 0.66))
			draw_set_transform(center + Vector2(radius * 0.64, 0), 0.0, Vector2(1.0, 0.72))
			draw_circle(Vector2.ZERO, radius * 0.27, tint.darkened(0.09))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			if with_face:
				_draw_face(center + Vector2(-radius * 0.04, -radius * 0.02), radius * 0.35, ink, alpha)


func _draw_leaf(origin: Vector2, rotation: float, radius: float, color: Color) -> void:
	draw_set_transform(origin, rotation, Vector2(1.0, 0.55))
	draw_circle(Vector2.ZERO, radius * 0.28, color)
	draw_line(Vector2(-radius * 0.30, 0), Vector2(radius * 0.30, 0), Color(0.12, 0.25, 0.10, color.a * 0.42), maxf(1.0, radius * 0.03))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_face(center: Vector2, radius: float, ink: Color, alpha: float) -> void:
	draw_circle(center + Vector2(-radius * 0.42, -radius * 0.16), radius * 0.17, Color(ink, alpha))
	draw_circle(center + Vector2(radius * 0.42, -radius * 0.16), radius * 0.17, Color(ink, alpha))
	draw_circle(center + Vector2(-radius * 0.47, -radius * 0.22), radius * 0.05, Color(1, 1, 1, alpha * 0.9))
	draw_circle(center + Vector2(radius * 0.37, -radius * 0.22), radius * 0.05, Color(1, 1, 1, alpha * 0.9))
	draw_arc(center + Vector2(0, radius * 0.20), radius * 0.34, 0.20, PI - 0.20, 12, Color(ink, alpha), maxf(1.2, radius * 0.075), true)
	draw_circle(center + Vector2(-radius * 0.62, radius * 0.18), radius * 0.12, Color(0.91, 0.45, 0.42, alpha * 0.45))
	draw_circle(center + Vector2(radius * 0.62, radius * 0.18), radius * 0.12, Color(0.91, 0.45, 0.42, alpha * 0.45))


func _draw_enemy_shape(center: Vector2, radius: float, definition: Dictionary, raw: Dictionary) -> void:
	var shape := str(definition.get("shape", "imp"))
	var tint := Color(str(definition.get("color", "#7b9165")))
	var light := Color(str(definition.get("soft", "#d9e7c5")))
	var ink := Color("#2e2b25")
	var wobble := sin(_clock * 4.2 + float(str(raw.get("id", "0")).hash() % 11)) * 0.10
	if bool(raw.get("attacking", false)):
		wobble = sin(_clock * 11.0) * 0.14
	if shape == "king":
		draw_colored_polygon(PackedVector2Array([
			center + Vector2(-radius * 0.82, radius * 0.40),
			center + Vector2(radius * 0.82, radius * 0.40),
			center + Vector2(radius * 0.68, radius * 1.08),
			center + Vector2(-radius * 0.68, radius * 1.08),
		]), Color("#5e3d75"))
		draw_circle(center + Vector2(0, -radius * 0.16), radius * 0.68, tint)
		draw_circle(center + Vector2(-radius * 0.28, -radius * 0.34), radius * 0.24, Color(light, 0.45))
		draw_colored_polygon(PackedVector2Array([
			center + Vector2(-radius * 0.52, -radius * 0.72),
			center + Vector2(-radius * 0.30, -radius * 1.12),
			center + Vector2(-radius * 0.04, -radius * 0.78),
			center + Vector2(radius * 0.24, -radius * 1.15),
			center + Vector2(radius * 0.54, -radius * 0.70),
		]), Color("#e7bd4d"))
		draw_circle(center + Vector2(-radius * 0.25, -radius * 0.18), radius * 0.11, Color("#ffe48b"))
		draw_circle(center + Vector2(radius * 0.25, -radius * 0.18), radius * 0.11, Color("#ffe48b"))
		_draw_enemy_face(center + Vector2(0, -radius * 0.10), radius * 0.44, ink)
		draw_line(center + Vector2(-radius * 0.48, radius * 0.54), center + Vector2(-radius * 0.72, radius * 0.94), tint, maxf(3.0, radius * 0.12), true)
		draw_line(center + Vector2(radius * 0.48, radius * 0.54), center + Vector2(radius * 0.72, radius * 0.94), tint, maxf(3.0, radius * 0.12), true)
		return
	var head := center + Vector2(0, -radius * 0.12 + wobble)
	draw_line(center + Vector2(-radius * 0.30, radius * 0.44), center + Vector2(-radius * 0.48, radius * 0.93), tint.darkened(0.12), maxf(3.0, radius * 0.12), true)
	draw_line(center + Vector2(radius * 0.30, radius * 0.44), center + Vector2(radius * 0.48, radius * 0.93), tint.darkened(0.12), maxf(3.0, radius * 0.12), true)
	draw_circle(center + Vector2(0, radius * 0.18), radius * 0.58, tint)
	draw_circle(center + Vector2(0, radius * 0.30), radius * 0.35, Color(light, 0.34))
	draw_circle(head, radius * 0.57, tint)
	draw_circle(head + Vector2(-radius * 0.20, -radius * 0.21), radius * 0.20, Color(light, 0.56))
	if shape == "cone":
		var hat := PackedVector2Array([
			head + Vector2(-radius * 0.50, -radius * 0.40),
			head + Vector2(radius * 0.48, -radius * 0.40),
			head + Vector2(radius * 0.04, -radius * 1.30),
		])
		draw_colored_polygon(hat, Color("#e4bc65"))
		draw_line(head + Vector2(-radius * 0.28, -radius * 0.77), head + Vector2(radius * 0.20, -radius * 0.72), Color(0.56, 0.38, 0.15, 0.55), maxf(1.5, radius * 0.06), true)
	elif shape == "helm":
		draw_style_box(_style("helm", Color("#8b969e"), int(radius * 0.44), Color("#5e666d"), 2), Rect2(head + Vector2(-radius * 0.50, -radius * 0.70), Vector2(radius, radius * 0.48)))
		draw_line(head + Vector2(-radius * 0.62, -radius * 0.30), head + Vector2(radius * 0.62, -radius * 0.30), Color("#586168"), maxf(2.0, radius * 0.08), true)
	elif shape == "runner":
		draw_line(head + Vector2(-radius * 0.52, -radius * 0.04), head + Vector2(-radius * 1.10, radius * 0.18), Color("#d06e5a"), maxf(3.0, radius * 0.14), true)
		draw_line(center + Vector2(radius * 0.40, radius * 0.53), center + Vector2(radius * 0.93, radius * 0.30), Color(1, 0.97, 0.84, 0.66), maxf(1.5, radius * 0.05), true)
		draw_line(center + Vector2(radius * 0.35, radius * 0.65), center + Vector2(radius * 0.82, radius * 0.73), Color(1, 0.97, 0.84, 0.48), maxf(1.5, radius * 0.05), true)
	elif shape == "bull":
		var left_horn := PackedVector2Array([
			head + Vector2(-radius * 0.48, -radius * 0.38),
			head + Vector2(-radius * 0.92, -radius * 0.72),
			head + Vector2(-radius * 0.55, -radius * 0.10),
		])
		var right_horn := PackedVector2Array([
			head + Vector2(radius * 0.48, -radius * 0.38),
			head + Vector2(radius * 0.92, -radius * 0.72),
			head + Vector2(radius * 0.55, -radius * 0.10),
		])
		draw_colored_polygon(left_horn, Color("#e4d7b6"))
		draw_colored_polygon(right_horn, Color("#e4d7b6"))
		draw_circle(center + Vector2(0, radius * 0.34), radius * 0.34, Color(light, 0.55))
	_draw_enemy_face(head, radius * 0.38, ink)
	if shape == "imp":
		draw_line(head + Vector2(-radius * 0.18, -radius * 0.52), head + Vector2(-radius * 0.34, -radius * 0.86), Color(0.27, 0.49, 0.23), maxf(2.0, radius * 0.08), true)
		draw_line(head + Vector2(0.10 * radius, -radius * 0.54), head + Vector2(radius * 0.24, -radius * 0.90), Color(0.27, 0.49, 0.23), maxf(2.0, radius * 0.08), true)
		draw_circle(head + Vector2(radius * 0.22, -radius * 0.91), radius * 0.15, Color("#f1cc62"))


func _draw_enemy_face(center: Vector2, radius: float, ink: Color) -> void:
	draw_circle(center + Vector2(-radius * 0.38, -radius * 0.12), radius * 0.15, ink)
	draw_circle(center + Vector2(radius * 0.38, -radius * 0.12), radius * 0.15, ink)
	draw_circle(center + Vector2(-radius * 0.42, -radius * 0.17), radius * 0.045, Color(1, 1, 1, 0.8))
	draw_circle(center + Vector2(radius * 0.34, -radius * 0.17), radius * 0.045, Color(1, 1, 1, 0.8))
	draw_arc(center + Vector2(0, radius * 0.20), radius * 0.26, PI + 0.18, TAU - 0.18, 12, ink, maxf(1.2, radius * 0.075), true)


func _draw_effects() -> void:
	var font := PlaygroundUI.font()
	for raw in _particles:
		if not raw is Dictionary:
			continue
		var ratio := clampf(float(raw.get("age", 0.0)) / maxf(0.05, float(raw.get("life", 0.4))), 0.0, 1.0)
		var tint: Color = raw.get("color", Color("#f5c653"))
		tint.a = (1.0 - ratio) * float(raw.get("alpha", 0.9))
		var position: Vector2 = raw.get("position", Vector2.ZERO)
		draw_circle(position, maxf(1.0, float(raw.get("radius", 4.0)) * (1.0 - ratio * 0.35)), tint)
	for raw in _popups:
		if not raw is Dictionary:
			continue
		var ratio := clampf(float(raw.get("age", 0.0)) / maxf(0.1, float(raw.get("life", 0.9))), 0.0, 1.0)
		var tint: Color = raw.get("color", accent)
		tint.a = 1.0 - ratio
		var position: Vector2 = raw.get("position", Vector2.ZERO)
		draw_string(font, position, str(raw.get("text", "")), HORIZONTAL_ALIGNMENT_CENTER, 90.0, int(raw.get("size", 18)), tint)
	for raw in _banners:
		if not raw is Dictionary:
			continue
		var age := float(raw.get("age", 0.0))
		var life := maxf(0.4, float(raw.get("life", 2.2)))
		var alpha := clampf(minf(age / 0.16, (life - age) / 0.35), 0.0, 1.0)
		var text := str(raw.get("text", ""))
		var size := int(raw.get("size", 24))
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x + 52.0
		var rect := Rect2(Vector2(_lawn_rect.get_center().x - width * 0.5, _lawn_rect.position.y + _cell_size * 0.42), Vector2(width, 46.0))
		var tint: Color = raw.get("color", accent)
		draw_style_box(PlaygroundUI.style(Color(0.14, 0.11, 0.08, 0.88 * alpha), 17, Color(tint, 0.6 * alpha), 2), rect)
		draw_string(font, rect.position + Vector2(0, 30), text, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, size, Color(1.0, 0.95, 0.83, alpha))


func _draw_notice() -> void:
	if _notice_time <= 0.0 or _notice.is_empty():
		return
	var font := PlaygroundUI.font()
	var alpha := clampf(_notice_time / 0.3, 0.0, 1.0)
	var width := minf(size.x - 100.0, font.get_string_size(_notice, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x + 42.0)
	var rect := Rect2(Vector2((size.x - width) * 0.5, _lawn_rect.end.y - 52.0), Vector2(width, 36.0))
	draw_style_box(PlaygroundUI.style(Color(0.14, 0.11, 0.08, 0.86 * alpha), 14), rect)
	draw_string(font, rect.position + Vector2(0, 24), _notice, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 17, Color(1, 0.96, 0.86, alpha))


func consume_events(events: Array) -> void:
	if engine == null:
		return
	for raw in events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		var kind := str(event.get("type", ""))
		match kind:
			"plant":
				var center := _cell_center(int(event.get("row", 0)), int(event.get("column", 0)))
				_add_burst(center, 9, Color("#b9e078"), 0.55, 46.0)
				_popup(center + Vector2(0, -18), "种下啦", Color("#f0f4cf"), 16)
			"shoot":
				var center := _cell_center(int(event.get("row", 0)), int(event.get("column", 0))) + Vector2(_cell_size * 0.31, -_cell_size * 0.08)
				_add_burst(center, 2, Color("#d8f39d"), 0.26, 24.0)
			"enemy_hit":
				var pos := _enemy_event_position(event)
				_add_burst(pos, 4, Color("#f8e4a1"), 0.32, 32.0)
			"enemy_down":
				var pos := _enemy_event_position(event)
				_add_burst(pos, 12, Color("#f5cf68"), 0.62, 70.0)
				_popup(pos + Vector2(0, -28), "+%s" % int(event.get("score", 10)), Color("#fff0a8"), 18)
				if bool(event.get("boss", false)):
					_shake_time = 0.34
					_banner("妖王退场！", Color("#f5cf68"), 2.4)
			"bite":
				var pos := _cell_center(int(event.get("row", 0)), int(event.get("column", 0)))
				_add_burst(pos + Vector2(0, -_cell_size * 0.15), 5, Color("#e6b45a"), 0.36, 34.0)
			"sun_collect":
				var pos := _world_to_screen(float(event.get("x", 4.5)), float(event.get("row", 0)) + 0.52)
				_add_burst(pos, 10, Color("#f4d365"), 0.56, 60.0)
				_popup(pos + Vector2(0, -20), "+%s" % int(event.get("amount", 25)), Color("#ffe99a"), 17)
			"explode":
				var center := _cell_center(int(event.get("row", 0)), int(event.get("column", 0)))
				var radius := float(event.get("radius", 0))
				_shake_time = 0.30
				_add_burst(center, 24 if radius > 0 else 18, Color("#f2a05d"), 0.72, 100.0)
				_banner("火椒出击！" if radius <= 0 else "仙桃爆开！", Color("#f28e58"), 1.6)
			"mower":
				var row := int(event.get("row", 0))
				var center := _house_rect.position + Vector2(_house_rect.size.x * 0.55, (float(row) + 0.5) * _cell_size)
				_shake_time = 0.34
				_add_burst(center, 18, Color("#f3d595"), 0.65, 84.0)
				_banner("石狮巡园！", Color("#f0b75b"), 1.5)
			"wave_start":
				var wave := int(event.get("wave", 1))
				var total := int(event.get("total", 1))
				_banner("第 %s / %s 波" % [wave, total], accent, 1.8)
			"wave_warning":
				_banner(str(event.get("title", "小妖来袭")), Color("#f2cb7c"), 2.0)
				for row in event.get("rows", []):
					var point := _world_to_screen(float(engine.state.get("columns", 9)), float(row) + 0.5)
					_add_burst(point, 8, Color("#f5cf84"), 0.9, 40.0)
			"boss_warning":
				_banner("妖王蓄力 · 即将召来援军" if int(event.get("phase", 2)) == 2 else "妖王举起风旗 · 快妖将加速", Color("#e7c5ff"), 2.2)
			"boss_summon":
				_banner("两侧入口打开", Color("#edceff"), 1.6)
			"boss_gust":
				_shake_time = 0.22
				_banner("狂风来了，稳住每一路", Color("#d8d1f5"), 1.6)
			"armor_break":
				_add_burst(_enemy_event_position(event), 9, Color("#e2e7eb"), 0.45, 60.0)
				_popup(_enemy_event_position(event), "破甲", Color("#e8f0f5"), 17)
			"level_start":
				_banner(str(event.get("title", "蟠桃园")), accent, 2.2)
			"win":
				_shake_time = 0.26
				_banner("桃园守住啦！", Color("#f5c653"), 2.8)
			"lose":
				_shake_time = 0.42
				_banner("小妖闯进桃园了", Color("#dc765d"), 2.8)
	queue_redraw()


func _add_burst(center: Vector2, count: int, tint: Color, life: float, speed: float) -> void:
	for index in count:
		if _particles.size() >= MAX_PARTICLES:
			break
		var angle := randf_range(0.0, TAU)
		var velocity := Vector2(cos(angle), sin(angle)) * randf_range(speed * 0.35, speed)
		_particles.append({
			"position": center,
			"velocity": velocity,
			"color": tint,
			"radius": randf_range(2.0, 5.2),
			"age": 0.0,
			"life": life * randf_range(0.65, 1.15),
			"gravity": 85.0,
			"alpha": 0.92,
		})


func _popup(center: Vector2, text: String, tint: Color, size: int) -> void:
	if _popups.size() >= MAX_POPUPS:
		_popups.pop_front()
	_popups.append({"position": center - Vector2(45, 0), "text": text, "color": tint, "size": size, "age": 0.0, "life": 0.9})


func _banner(text: String, tint: Color, life: float) -> void:
	if _banners.size() >= MAX_BANNERS:
		_banners.pop_front()
	_banners.append({"text": text, "color": tint, "age": 0.0, "life": maxf(0.8, life), "size": 24})


func _enemy_event_position(event: Dictionary) -> Vector2:
	var x := float(event.get("x", -1.0))
	if x < 0.0:
		x = float(engine.state.get("columns", 9)) - 0.8
	return _world_to_screen(x, float(event.get("row", 0)) + 0.48)


func _cell_center(row: int, column: int) -> Vector2:
	return _lawn_rect.position + Vector2((float(column) + 0.5) * _cell_size, (float(row) + 0.5) * _cell_size)


func _world_to_screen(world_x: float, world_y: float) -> Vector2:
	var columns := maxf(1.0, float(engine.state.get("columns", 9)))
	var rows := maxf(1.0, float(engine.state.get("rows", 5)))
	return _lawn_rect.position + Vector2(world_x / columns * _lawn_rect.size.x, world_y / rows * _lawn_rect.size.y)


func _format_time(seconds: float) -> String:
	var whole := int(floor(maxf(0.0, seconds)))
	return "%02d:%02d" % [int(whole / 60), whole % 60]


func _style(
	key: String,
	background: Color,
	radius: int,
	border_color: Color = Color.TRANSPARENT,
	border_width: int = 0,
	shadow_size: int = 0,
	shadow_color: Color = Color.TRANSPARENT
) -> StyleBoxFlat:
	var signature := "%s|%s|%d|%s|%d|%d" % [key, background.to_html(), radius, border_color.to_html(), border_width, shadow_size]
	if _style_cache.has(signature):
		return _style_cache[signature] as StyleBoxFlat
	var box := PlaygroundUI.style(background, radius, border_color, border_width, shadow_size, shadow_color)
	_style_cache[signature] = box
	return box
