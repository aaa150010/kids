class_name ShopCounter
extends Control

signal item_pressed(item_id: String)

var items: Array = []
var basket: Dictionary = {}
var accent := Color("#7c7a2d")
var enabled := true
var stage := "checkout"
var paused := false
var _pressed_index := -1
var _pressed_pointer := -1
var _last_touch_msec := -1000
var _clock := 0.0
var _stage_started := -100.0
var _item_pulses: Dictionary = {}
var _scan_item_id := ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(540, 440)
	resized.connect(queue_redraw)
	set_process(true)


func configure(values: Array, tint: Color) -> void:
	items = values.duplicate(true)
	accent = tint
	_pressed_index = -1
	_pressed_pointer = -1
	_stage_started = _clock
	_item_pulses.clear()
	_scan_item_id = ""
	queue_redraw()


func set_basket(value: Dictionary) -> void:
	basket = value.duplicate(true)
	queue_redraw()


func set_enabled(value: bool) -> void:
	enabled = value
	if not enabled:
		_pressed_index = -1
		_pressed_pointer = -1
	queue_redraw()


func set_paused(value: bool) -> void:
	paused = value
	if paused:
		_pressed_index = -1
		_pressed_pointer = -1
	queue_redraw()


func set_stage(value: String) -> void:
	var next_stage := value if value in ["checkout", "scan", "pay", "change", "bag_items", "done"] else "checkout"
	if next_stage != stage:
		_stage_started = _clock
	stage = next_stage
	queue_redraw()


func pulse_item(item_id: String) -> void:
	if item_id.is_empty():
		return
	_item_pulses[item_id] = _clock
	queue_redraw()


func play_scan(item_id: String = "") -> void:
	_scan_item_id = item_id
	_stage_started = _clock
	queue_redraw()


func play_coins() -> void:
	_stage_started = _clock
	queue_redraw()


func play_bag() -> void:
	_stage_started = _clock
	queue_redraw()


func _process(delta: float) -> void:
	if paused:
		return
	_clock += delta
	var item_animating := false
	for item_id in _item_pulses.keys():
		if _clock - float(_item_pulses[item_id]) <= 0.36:
			item_animating = true
		else:
			_item_pulses.erase(item_id)
	if stage in ["scan", "pay", "change", "bag_items"] or not enabled or item_animating:
		queue_redraw()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		_pressed_index = -1
		_pressed_pointer = -1
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if paused or not enabled or _blocked():
		_pressed_index = -1
		_pressed_pointer = -1
		return
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		if event.pressed:
			if _pressed_pointer >= 0:
				return
			_pressed_pointer = event.index
			_pressed_index = _hit_index(event.position)
			accept_event()
		else:
			if _pressed_pointer != event.index:
				return
			var released_index := _hit_index(event.position)
			if _pressed_index >= 0 and released_index == _pressed_index:
				_emit_item(_pressed_index)
			_pressed_index = -1
			_pressed_pointer = -1
			accept_event()
	elif event is InputEventScreenDrag:
		_last_touch_msec = Time.get_ticks_msec()
		if _pressed_pointer == event.index:
			_pressed_index = -1
			_pressed_pointer = -1
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if event.pressed:
			if _pressed_pointer >= 0:
				return
			_pressed_pointer = 0
			_pressed_index = _hit_index(event.position)
			accept_event()
		else:
			if _pressed_pointer != 0:
				return
			var released_index := _hit_index(event.position)
			if _pressed_index >= 0 and released_index == _pressed_index:
				_emit_item(_pressed_index)
			_pressed_index = -1
			_pressed_pointer = -1
			accept_event()


func _blocked() -> bool:
	var owner := get_parent()
	while owner != null:
		if owner is NativeGameScreen:
			return owner.is_input_blocked()
		owner = owner.get_parent()
	return false


func _emit_item(index: int) -> void:
	if index < 0 or index >= items.size():
		return
	var item: Dictionary = items[index]
	item_pressed.emit(str(item.get("id", "")))


func _hit_index(point: Vector2) -> int:
	if items.is_empty():
		return -1
	var layout := _layout()
	var columns := int(layout.columns)
	var cell: Vector2 = layout.cell
	var gap := float(layout.gap)
	var origin: Vector2 = layout.origin
	for index in items.size():
		var column := index % columns
		var row := int(index / columns)
		var rect := Rect2(origin + Vector2(column * (cell.x + gap), row * (cell.y + gap)), cell)
		if rect.has_point(point):
			return index
	return -1


func _layout() -> Dictionary:
	var columns := 4 if size.x >= 620.0 else 3
	var gap := 12.0
	var margin := 14.0
	var row_count := ceili(float(items.size()) / float(maxi(1, columns)))
	var lane_height := 112.0
	var available := Vector2(maxf(1.0, size.x - margin * 2.0), maxf(1.0, size.y - 52.0 - margin - lane_height))
	var cell := Vector2(
		maxf(1.0, (available.x - gap * float(columns - 1)) / float(columns)),
		maxf(1.0, (available.y - gap * float(maxi(0, row_count - 1))) / float(maxi(1, row_count)))
	)
	return {"columns": columns, "gap": gap, "cell": cell, "origin": Vector2(margin, 46.0)}


func _draw() -> void:
	var font := PlaygroundUI.font()
	ArcadeArt.draw_backdrop(self, "shop", Rect2(Vector2.ZERO, size), 0.08, Vector2(0.50, 0.48))
	draw_style_box(PlaygroundUI.style(Color(0.035, 0.03, 0.025, 0.42), 18, Color(accent, 0.62), 2, 6, Color(0, 0, 0, 0.22)), Rect2(Vector2.ZERO, size))
	draw_string(font, Vector2(18, 29), "小商店货架", HORIZONTAL_ALIGNMENT_LEFT, -1, 19, ArcadeArt.FOREGROUND)
	var stage_name: String = {
		"checkout": "把商品送到收银台",
		"scan": "收银台正在扫码",
		"pay": "顾客正在付款",
		"change": "数清找零再交付",
		"bag_items": "把商品装进纸袋",
		"done": "顾客已经把商品带走",
	}.get(stage, "点商品放进购物篮")
	draw_string(font, Vector2(size.x - 260, 29), str(stage_name), HORIZONTAL_ALIGNMENT_RIGHT, 240, 14, ArcadeArt.MUTED)
	if items.is_empty():
		_draw_checkout_lane(font)
		return
	var layout := _layout()
	var columns := int(layout.columns)
	var cell: Vector2 = layout.cell
	var gap := float(layout.gap)
	var origin: Vector2 = layout.origin
	for index in items.size():
		var item: Dictionary = items[index]
		var column := index % columns
		var row := int(index / columns)
		var rect := Rect2(origin + Vector2(column * (cell.x + gap), row * (cell.y + gap)), cell)
		var is_pressed := index == _pressed_index and enabled
		var pulse_age := _clock - float(_item_pulses.get(str(item.get("id", "")), -100.0))
		var pulse := 0.0
		if pulse_age >= 0.0 and pulse_age < 0.36:
			pulse = sin((pulse_age / 0.36) * PI) * 5.0
		var draw_rect_value := rect.grow(pulse)
		var card_color := PlaygroundUI.mix(accent, Color.WHITE, 0.86 if not is_pressed else 0.72)
		draw_style_box(PlaygroundUI.style(card_color, 16, accent if is_pressed or pulse > 0.0 else PlaygroundUI.mix(accent, Color.WHITE, 0.5), 3 if is_pressed or pulse > 0.0 else 1), draw_rect_value)
		var art_size := minf(cell.x * 0.35, cell.y * 0.5)
		_draw_item_icon(
			str(item.get("id", "")),
			draw_rect_value.position + Vector2(12.0 + art_size * 0.5, 10.0 + art_size * 0.5),
			art_size
		)
		var name := str(item.get("name", "商品"))
		var price := "%s 元" % int(item.get("price", 0))
		var text_x := draw_rect_value.position.x + 16.0 + art_size + 8.0
		draw_string(font, Vector2(text_x, draw_rect_value.position.y + 32), name, HORIZONTAL_ALIGNMENT_LEFT, draw_rect_value.size.x - (text_x - draw_rect_value.position.x) - 10.0, 19, PlaygroundUI.INK)
		draw_string(font, Vector2(text_x, draw_rect_value.position.y + 57), price, HORIZONTAL_ALIGNMENT_LEFT, draw_rect_value.size.x - (text_x - draw_rect_value.position.x) - 10.0, 16, accent)
		var count := int(basket.get(str(item.get("id", "")), 0))
		if count > 0:
			var badge_extra := pulse * 0.35
			draw_circle(draw_rect_value.position + Vector2(draw_rect_value.size.x - 18, 17) - Vector2(0, pulse * 0.35), 15.0 + badge_extra, accent)
			draw_string(font, draw_rect_value.position + Vector2(draw_rect_value.size.x - 25, 23) - Vector2(0, pulse * 0.35), str(count), HORIZONTAL_ALIGNMENT_LEFT, 20, 15, Color.WHITE)
	if not enabled:
		draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.18))
	_draw_checkout_lane(font)


func _draw_checkout_lane(font: Font) -> void:
	var lane := Rect2(Vector2(14.0, size.y - 116.0), Vector2(maxf(1.0, size.x - 28.0), 102.0))
	draw_style_box(PlaygroundUI.style(Color("#f4ead8"), 18, PlaygroundUI.mix(accent, Color.WHITE, 0.55), 1), lane)
	var pulse := 0.5 + sin(_clock * 5.0) * 0.5
	var stage_age := _clock - _stage_started
	var station_index: int = {
		"checkout": 0,
		"scan": 1,
		"pay": 2,
		"change": 2,
		"bag_items": 3,
		"done": 4,
	}.get(stage, 0)
	var slot_width := (lane.size.x - 26.0) / 5.0
	for index in 5:
		var rect := Rect2(lane.position + Vector2(10.0 + float(index) * slot_width, 10.0), Vector2(slot_width - 6.0, 82.0))
		var active := index == int(station_index)
		var completed := index < int(station_index)
		draw_style_box(
			PlaygroundUI.style(
				PlaygroundUI.mix(accent, Color.WHITE, 0.84 if not active else 0.68),
				13,
				Color(accent, 0.78) if active else PlaygroundUI.mix(accent, Color.WHITE, 0.45),
				3 if active else 1,
				4 if active else 1,
				Color(accent, 0.12 + pulse * 0.10) if active else Color(0, 0, 0, 0.04)
			),
			rect
		)
		var center := rect.position + Vector2(rect.size.x * 0.5, 29.0)
		_draw_station_icon(index, center, 17.0, accent)
		var labels := ["购物篮", "扫码枪", "现金桌", "纸袋", "交付"]
		draw_string(font, rect.position + Vector2(4.0, 60.0), labels[index], HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 8.0, 14, PlaygroundUI.INK if active or completed else PlaygroundUI.INK_SOFT)
		if completed:
			draw_circle(rect.position + Vector2(rect.size.x - 14.0, 14.0), 9.0, Color("#6f9b69"))
			draw_line(rect.position + Vector2(rect.size.x - 18.0, 14.0), rect.position + Vector2(rect.size.x - 14.5, 17.0), Color.WHITE, 2.0, true)
			draw_line(rect.position + Vector2(rect.size.x - 14.5, 17.0), rect.position + Vector2(rect.size.x - 9.5, 10.0), Color.WHITE, 2.0, true)
	_draw_stage_action(font, lane, station_index, stage_age)


func _draw_stage_action(font: Font, lane: Rect2, station_index: int, stage_age: float) -> void:
	if stage_age < 0.0 or stage_age > 1.25:
		return
	var slot_width := (lane.size.x - 26.0) / 5.0
	var rect := Rect2(lane.position + Vector2(10.0 + float(station_index) * slot_width, 10.0), Vector2(slot_width - 6.0, 82.0))
	var center := rect.get_center()
	if stage == "scan":
		var sweep := fmod(stage_age * 2.5, 1.0)
		var beam_x := rect.position.x + 12.0 + (rect.size.x - 24.0) * sweep
		draw_line(Vector2(beam_x, rect.position.y + 9.0), Vector2(beam_x, rect.end.y - 9.0), Color("#e7483f"), 3.0, true)
		for index in 3:
			var point := Vector2(beam_x, rect.position.y + 18.0 + float(index) * 20.0)
			draw_line(point - Vector2(7, 0), point + Vector2(7, 0), Color("#ff8d78"), 2.0, true)
		if not _scan_item_id.is_empty():
			var item := _item_by_id(_scan_item_id)
			_draw_item_icon(_scan_item_id, Vector2(size.x * 0.5, lane.position.y - 18.0), 34.0)
			draw_string(font, Vector2(size.x * 0.5 + 30.0, lane.position.y - 11.0), str(item.get("name", "商品")), HORIZONTAL_ALIGNMENT_LEFT, 140.0, 16, accent)
	elif stage in ["pay", "change"]:
		var bounce := absf(sin(stage_age * 12.0)) * 20.0 * clampf(1.0 - stage_age / 1.25, 0.0, 1.0)
		for index in 3:
			var coin_center := center + Vector2((float(index) - 1.0) * 18.0, 10.0 - bounce - float(index % 2) * 6.0)
			draw_circle(coin_center, 8.0, Color("#d9a733"))
			draw_circle(coin_center, 4.5, Color("#f6da7e"))
	elif stage == "bag_items":
		var wobble := sin(stage_age * 18.0) * maxf(0.0, 1.0 - stage_age / 0.65) * 5.0
		draw_style_box(PlaygroundUI.style(Color("#d6a96d"), 7, Color("#8f6137"), 2), Rect2(center + Vector2(-25.0 + wobble, -19.0), Vector2(50.0, 42.0)))
		draw_line(center + Vector2(-18.0 + wobble, -16.0), center + Vector2(0, -35.0 - absf(wobble)), Color("#8f6137"), 3.0, true)
		draw_line(center + Vector2(18.0 + wobble, -16.0), center + Vector2(0, -35.0 - absf(wobble)), Color("#8f6137"), 3.0, true)


func _item_by_id(item_id: String) -> Dictionary:
	for raw in items:
		if raw is Dictionary and str(raw.get("id", "")) == item_id:
			return raw
	return {"id": item_id, "name": "商品"}


func _draw_station_icon(index: int, center: Vector2, radius: float, tint: Color) -> void:
	match index:
		0:
			draw_arc(center + Vector2(0, 3), radius * 0.72, PI, TAU, 18, tint, 3.0, true)
			draw_arc(center + Vector2(0, -1), radius * 0.44, PI, TAU, 16, tint, 2.5, true)
			draw_line(center + Vector2(-radius * 0.84, 2), center + Vector2(radius * 0.84, 2), Color(tint, 0.72), 2.0, true)
		1:
			draw_line(center + Vector2(-radius * 0.64, radius * 0.44), center + Vector2(radius * 0.34, -radius * 0.46), tint, 5.0, true)
			draw_rect(Rect2(center + Vector2(radius * 0.18, -radius * 0.68), Vector2(radius * 0.46, radius * 0.32)), tint)
			draw_line(center + Vector2(-radius * 0.58, radius * 0.38), center + Vector2(radius * 0.12, radius * 0.38), Color("#f4ead8"), 2.0, true)
		2:
			draw_rect(Rect2(center + Vector2(-radius * 0.72, -radius * 0.20), Vector2(radius * 1.44, radius * 0.72)), Color(tint, 0.22))
			draw_rect(Rect2(center + Vector2(-radius * 0.72, -radius * 0.20), Vector2(radius * 1.44, radius * 0.10)), tint)
			draw_circle(center + Vector2(-radius * 0.24, radius * 0.22), radius * 0.20, Color("#d9a733"))
			draw_circle(center + Vector2(radius * 0.30, radius * 0.22), radius * 0.20, Color("#d9a733"))
		3:
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(-radius * 0.66, -radius * 0.44),
				center + Vector2(radius * 0.66, -radius * 0.44),
				center + Vector2(radius * 0.48, radius * 0.64),
				center + Vector2(-radius * 0.48, radius * 0.64),
			]), Color(tint, 0.28))
			draw_line(center + Vector2(-radius * 0.58, -radius * 0.42), center + Vector2(-radius * 0.92, -radius * 0.78), tint, 3.0, true)
			draw_line(center + Vector2(radius * 0.58, -radius * 0.42), center + Vector2(radius * 0.92, -radius * 0.78), tint, 3.0, true)
		4:
			draw_circle(center + Vector2(0, -radius * 0.24), radius * 0.34, Color(tint, 0.34))
			draw_arc(center + Vector2(0, radius * 0.08), radius * 0.60, 0, PI, 18, tint, 3.0, true)
			draw_circle(center + Vector2(-radius * 0.24, -radius * 0.34), radius * 0.08, tint)
			draw_circle(center + Vector2(radius * 0.24, -radius * 0.34), radius * 0.08, tint)


func _draw_item_icon(item_id: String, center: Vector2, icon_size: float) -> void:
	var radius := icon_size * 0.38
	draw_circle(center, icon_size * 0.5, PlaygroundUI.mix(accent, Color.WHITE, 0.82))
	match item_id:
		"apple":
			draw_circle(center + Vector2(-radius * 0.10, radius * 0.06), radius, Color("#df5d50"))
			draw_circle(center + Vector2(-radius * 0.30, -radius * 0.20), radius * 0.22, Color(1, 1, 1, 0.24))
			_draw_small_leaf(center, radius, Color("#4f8d4b"))
		"banana":
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(-radius, radius * 0.30), center + Vector2(-radius * 0.62, -radius * 0.58),
				center + Vector2(radius * 0.70, -radius * 0.56), center + Vector2(radius, -radius * 0.08),
				center + Vector2(radius * 0.4, radius * 0.06), center + Vector2(-radius * 0.38, radius * 0.58),
			]), Color("#edc342"))
			draw_line(center + Vector2(-radius * 0.55, radius * 0.16), center + Vector2(radius * 0.56, -radius * 0.25), Color("#9b7a27"), 2.0, true)
		"orange":
			draw_circle(center, radius, Color("#eb9634"))
			for stripe in 5:
				var angle := TAU * float(stripe) / 5.0
				draw_line(center, center + Vector2(cos(angle), sin(angle)) * radius * 0.82, Color(0.36, 0.22, 0.06, 0.24), 1.5, true)
			_draw_small_leaf(center, radius, Color("#4f8d4b"))
		"strawberry":
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(0, -radius * 0.9), center + Vector2(radius * 0.78, -radius * 0.35),
				center + Vector2(radius * 0.55, radius * 0.55), center + Vector2(0, radius),
				center + Vector2(-radius * 0.55, radius * 0.55), center + Vector2(-radius * 0.78, -radius * 0.35),
			]), Color("#dd5366"))
			draw_circle(center + Vector2(0, -radius * 0.56), radius * 0.16, Color("#5aa04b"))
			for leaf in 5:
				var leaf_angle := -PI * 0.5 + TAU * float(leaf) / 5.0
				draw_line(center + Vector2(0, -radius * 0.56), center + Vector2(cos(leaf_angle), sin(leaf_angle)) * radius * 0.48 + Vector2(0, -radius * 0.42), Color("#5aa04b"), 3.0, true)
			for seed in 5:
				draw_circle(center + Vector2(-radius * 0.35 + float(seed) * radius * 0.17, radius * 0.06 + float(seed % 2) * radius * 0.22), 2.0, Color("#ffe6a3"))
		"watermelon":
			draw_circle(center, radius, Color("#65ae59"))
			draw_circle(center, radius * 0.78, Color("#ef7269"))
			for seed in 6:
				var angle := TAU * float(seed) / 6.0
				draw_circle(center + Vector2(cos(angle), sin(angle)) * radius * 0.44, 2.0, Color("#413b2a"))
		"pear":
			draw_circle(center + Vector2(0, radius * 0.18), radius * 0.70, Color("#a8c554"))
			draw_circle(center + Vector2(0, -radius * 0.40), radius * 0.46, Color("#a8c554"))
			draw_circle(center + Vector2(-radius * 0.18, -radius * 0.02), radius * 0.18, Color(1, 1, 1, 0.18))
			_draw_small_leaf(center, radius, Color("#4f8d4b"))
		"peach":
			draw_circle(center, radius * 0.82, Color("#eea07f"))
			draw_line(center + Vector2(0, -radius * 0.62), center + Vector2(0, radius * 0.78), Color(0.72, 0.32, 0.24, 0.36), 1.6, true)
			_draw_small_leaf(center, radius, Color("#4f8d4b"))
		"pineapple":
			draw_circle(center + Vector2(0, radius * 0.12), radius * 0.68, Color("#cf9a38"))
			for row in 3:
				for column in 3:
					var point := center + Vector2((float(column) - 1.0) * radius * 0.30, (float(row) - 1.0) * radius * 0.28)
					draw_line(point + Vector2(-4, -5), point + Vector2(4, 5), Color(0.58, 0.37, 0.09, 0.46), 1.5)
			for leaf_index in 4:
				draw_colored_polygon(PackedVector2Array([
					center + Vector2(0, -radius * 0.42),
					center + Vector2((float(leaf_index) - 1.5) * radius * 0.28, -radius),
					center + Vector2((float(leaf_index) - 1.1) * radius * 0.18, -radius * 0.40),
				]), Color("#458b4b"))
		"milk":
			var milk_rect := Rect2(center + Vector2(-radius * 0.62, -radius * 0.82), Vector2(radius * 1.24, radius * 1.70))
			draw_style_box(PlaygroundUI.style(Color("#f8f4e8"), 8, Color("#cdbfa3"), 2), milk_rect)
			draw_colored_polygon(PackedVector2Array([
				milk_rect.position, milk_rect.position + Vector2(milk_rect.size.x, 0),
				milk_rect.position + Vector2(milk_rect.size.x * 0.72, milk_rect.size.y * 0.30),
				milk_rect.position + Vector2(milk_rect.size.x * 0.28, milk_rect.size.y * 0.30),
			]), Color("#dceef7"))
			draw_rect(Rect2(center + Vector2(-radius * 0.52, radius * 0.10), Vector2(radius * 1.04, radius * 0.22)), Color("#5a9bc5"))
		"bread":
			draw_style_box(PlaygroundUI.style(Color("#d9a35b"), 18, Color("#9a6838"), 2), Rect2(center + Vector2(-radius * 0.92, -radius * 0.58), Vector2(radius * 1.84, radius * 1.20)))
			for cut in 3:
				draw_line(center + Vector2(-radius * 0.52 + float(cut) * radius * 0.48, -radius * 0.34), center + Vector2(-radius * 0.30 + float(cut) * radius * 0.48, radius * 0.18), Color("#fff0ca"), 2.0, true)
		"egg":
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(0, -radius), center + Vector2(radius * 0.62, -radius * 0.25),
				center + Vector2(radius * 0.48, radius * 0.70), center + Vector2(0, radius),
				center + Vector2(-radius * 0.48, radius * 0.70), center + Vector2(-radius * 0.62, -radius * 0.25),
			]), Color("#fffdf4"))
			draw_circle(center + Vector2(0, radius * 0.05), radius * 0.42, Color("#f3c244"))
			draw_circle(center + Vector2(-radius * 0.12, -radius * 0.08), radius * 0.12, Color(1, 1, 1, 0.35))
		"rice":
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(-radius, radius * 0.18), center + Vector2(radius, radius * 0.18),
				center + Vector2(radius * 0.68, radius), center + Vector2(-radius * 0.68, radius),
			]), Color("#e9ece8"))
			draw_arc(center + Vector2(0, radius * 0.15), radius, 0, PI, 18, Color("#6e8b96"), radius * 0.28, true)
			for grain in 7:
				var grain_angle := TAU * float(grain) / 7.0
				draw_circle(center + Vector2(cos(grain_angle), sin(grain_angle)) * radius * 0.58 + Vector2(0, -radius * 0.12), 2.2, Color("#fffef9"))
			draw_line(center + Vector2(radius * 0.38, -radius * 0.82), center + Vector2(radius * 0.70, radius * 0.02), Color("#9c6f38"), 2.5, true)
			draw_line(center + Vector2(radius * 0.58, -radius * 0.76), center + Vector2(radius * 0.86, radius * 0.06), Color("#9c6f38"), 2.5, true)
		"carrot":
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(-radius * 0.44, -radius * 0.42), center + Vector2(radius * 0.30, -radius * 0.20),
				center + Vector2(0, radius), center + Vector2(-radius * 0.30, radius * 0.28),
			]), Color("#e88835"))
			for leaf in 3:
				draw_line(center + Vector2(-radius * 0.22, -radius * 0.46), center + Vector2((float(leaf) - 1.0) * radius * 0.35, -radius), Color("#4e9149"), 3.0, true)
		"tomato":
			draw_circle(center, radius * 0.82, Color("#e35e4f"))
			for leaf in 5:
				var angle := -PI * 0.5 + TAU * float(leaf) / 5.0
				draw_line(center + Vector2(0, -radius * 0.75), center + Vector2(cos(angle), sin(angle)) * radius * 0.38 + Vector2(0, -radius * 0.6), Color("#4e9149"), 3.0, true)
		"cookie":
			draw_circle(center, radius * 0.84, Color("#d9aa69"))
			for chip in 5:
				var angle := TAU * float(chip) / 5.0 + 0.3
				draw_circle(center + Vector2(cos(angle), sin(angle)) * radius * 0.46, radius * 0.10, Color("#765035"))
		"juice":
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(-radius * 0.56, -radius * 0.56), center + Vector2(radius * 0.56, -radius * 0.56),
				center + Vector2(radius * 0.40, radius), center + Vector2(-radius * 0.40, radius),
			]), Color("#f7dfae"))
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(-radius * 0.50, -radius * 0.18), center + Vector2(radius * 0.50, -radius * 0.18),
				center + Vector2(radius * 0.40, radius * 0.92), center + Vector2(-radius * 0.40, radius * 0.92),
			]), Color("#f1a52f"))
			draw_line(center + Vector2(radius * 0.18, -radius), center + Vector2(radius * 0.06, -radius * 0.54), Color("#e46b55"), 4.0, true)
		_:
			draw_circle(center, radius, PlaygroundUI.mix(accent, Color.WHITE, 0.45))
			draw_circle(center, radius * 0.30, Color.WHITE)


func _draw_small_leaf(center: Vector2, radius: float, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(radius * 0.06, -radius * 0.82),
		center + Vector2(radius * 0.62, -radius * 0.98),
		center + Vector2(radius * 0.30, -radius * 0.58),
	]), color)
	draw_line(center + Vector2(0, -radius * 0.62), center + Vector2(radius * 0.10, -radius * 0.92), Color("#7a5a2f"), 2.0, true)
