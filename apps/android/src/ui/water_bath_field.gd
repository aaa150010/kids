class_name WaterBathField
extends Control

signal dig_requested(start: Vector2, finish: Vector2, radius: float, finished: bool)
signal device_requested(identifier: String)
signal tool_requested(kind: String, point: Vector2)
signal camera_changed(value: float)

const FLUID_COLORS := [Color("#219fef"), Color("#925bd4"), Color("#e1f1fa"), Color("#dfad29"), Color("#a77c57")]
const TERRAIN_COLORS := [Color.TRANSPARENT, Color("#af7447"), Color("#394f64"), Color("#69a64e"), Color("#e47e3a"), Color("#b7eafa")]
const PIPE_COLORS := [Color("#7ad5d1"), Color("#e1af6b"), Color("#bca7ec")]
const FLUID_SHADER = preload("res://src/ui/water_bath_fluid.gdshader")

class FluidCanvas extends Node2D:
	var droplets := PackedFloat32Array()
	var board_scale := 1.0
	var camera_y := 0.0

	func _draw() -> void:
		for offset in range(0, droplets.size(), 3):
			var point := Vector2(droplets[offset], droplets[offset + 1] - camera_y) * board_scale
			if point.y < -4.0 or point.y > get_viewport_rect().size.y + 4.0:
				continue
			var radius := maxf(1.2, droplets[offset + 2] * board_scale * 1.35)
			draw_circle(point, radius, Color(1, 1, 1, 0.7), true)

class OverlayCanvas extends Node2D:
	var host: Control

	func _draw() -> void:
		if is_instance_valid(host):
			host.call("draw_overlays", self)

var engine: Variant
var accent := Color("#087fca")
var soft := Color("#def6ff")
var interactive := true
var selected_tool := ""
var brush_radius := 0.34
var camera_y := 0.0
var hint_points: Array = []
var portrait_only := false
var _terrain_texture: ImageTexture
var _terrain_dirty := true
var _terrain_revision := -1
var _fluid_views: Array[SubViewport] = []
var _fluid_canvases: Array[FluidCanvas] = []
var _fluid_images: Array[TextureRect] = []
var _overlay: OverlayCanvas
var _pointer := -2
var _stroke := false
var _last_point := Vector2.ZERO
var _touch_msec := -1000
var _art: Dictionary = {}
var _clock := 0.0
var _event_pulses: Array = []
var _last_duck_states: Dictionary = {}
var _last_gates: Dictionary = {}
var _last_goal_amount := 0
var _last_phase := ""


func _ready() -> void:
	custom_minimum_size = Vector2(430, 520) if not portrait_only else Vector2(160, 240)
	mouse_filter = Control.MOUSE_FILTER_STOP if not portrait_only else Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	for asset_name in ["crocodile", "duck", "bath"]:
		_art[asset_name] = ArtLibrary.semantic_texture("water_bath_" + asset_name, "game")
	resized.connect(_layout_layers)
	if not portrait_only:
		_build_fluid_layers()
		_overlay = OverlayCanvas.new()
		_overlay.host = self
		add_child(_overlay)
	_layout_layers()
	set_process(true)


func bind(value: Variant) -> void:
	engine = value
	_terrain_dirty = true
	_terrain_revision = -1
	_event_pulses.clear()
	_last_duck_states.clear()
	_last_gates.clear()
	_last_goal_amount = 0
	_last_phase = ""
	_clock = 0.0
	camera_y = float(engine.state.get("cameraY", 0.0)) if engine != null else 0.0
	refresh(true)


func set_interaction_enabled(value: bool) -> void:
	if not value:
		cancel_gesture()
	interactive = value


func cancel_gesture() -> void:
	if _pointer == -2:
		return
	_stroke = false
	_pointer = -2
	queue_redraw()


func refresh(terrain_changed: bool = false) -> void:
	_terrain_dirty = _terrain_dirty or terrain_changed
	if not is_inside_tree():
		return
	if portrait_only:
		queue_redraw()
		return
	if engine == null or not engine.available():
		return
	_detect_state_events()
	var revision: int = engine.terrain_revision()
	if _terrain_dirty or revision != _terrain_revision:
		_update_terrain()
		_terrain_revision = revision
		_terrain_dirty = false
	var droplets: PackedFloat32Array = engine.particles()
	var by_material: Array[PackedFloat32Array] = []
	for _material_id in FLUID_COLORS.size():
		by_material.append(PackedFloat32Array())
	for offset in range(0, droplets.size(), 5):
		var material_id := int(droplets[offset + 2])
		var layer: PackedFloat32Array = by_material[material_id]
		layer.push_back(droplets[offset])
		layer.push_back(droplets[offset + 1])
		layer.push_back(droplets[offset + 4])
		by_material[material_id] = layer
	var board := _board_rect()
	var factor := board.size.x / _world_size().x * 0.5
	for index in _fluid_canvases.size():
		var fluid_canvas := _fluid_canvases[index]
		var active := not by_material[index].is_empty()
		_fluid_images[index].visible = active
		_fluid_views[index].render_target_update_mode = SubViewport.UPDATE_ONCE if active else SubViewport.UPDATE_DISABLED
		if not active:
			continue
		fluid_canvas.droplets = by_material[index]
		fluid_canvas.board_scale = factor
		fluid_canvas.camera_y = camera_y
		fluid_canvas.queue_redraw()
	if is_instance_valid(_overlay):
		_overlay.queue_redraw()
	queue_redraw()


func _process(delta: float) -> void:
	if portrait_only or not interactive:
		return
	_clock += delta
	var changed := false
	for index in range(_event_pulses.size() - 1, -1, -1):
		if _clock - float(_event_pulses[index].get("started", 0.0)) > 1.25:
			_event_pulses.remove_at(index)
			changed = true
	if changed or not _event_pulses.is_empty():
		if is_instance_valid(_overlay):
			_overlay.queue_redraw()


func pan_camera(direction: float) -> void:
	var maximum := maxf(0.0, _world_size().y - _visible_height())
	camera_y = clampf(camera_y + direction * _visible_height() * 0.65, 0.0, maximum)
	camera_changed.emit(camera_y)
	refresh()


func _world_size() -> Vector2:
	if engine == null:
		return Vector2(12, 18)
	var definition: Dictionary = engine.state.get("level", {})
	var world: Variant = definition.get("world", {})
	if world is Dictionary:
		return Vector2(maxf(1.0, float(world.get("width", 12))), maxf(1.0, float(world.get("height", 18))))
	if world is Array and world.size() >= 2:
		return Vector2(maxf(1.0, float(world[0])), maxf(1.0, float(world[1])))
	return Vector2(12, maxf(18.0, float(definition.get("height", 18))))


func _visible_height() -> float:
	var world_height := _world_size().y
	if engine != null and (engine.state.get("level", {}).has("rush") or world_height > 28.0):
		return minf(float(engine.state.get("tuning", {}).get("cameraHeight", 18.0)), world_height)
	return world_height


func can_pan() -> bool:
	return _world_size().y > _visible_height()


func _board_rect() -> Rect2:
	var available := Vector2(maxf(1.0, size.x - 20.0), maxf(1.0, size.y - 20.0))
	var factor := minf(available.x / _world_size().x, available.y / _visible_height())
	var board_size := Vector2(_world_size().x, _visible_height()) * factor
	return Rect2((size - board_size) * 0.5, board_size)


func _to_screen(point: Vector2) -> Vector2:
	var board := _board_rect()
	return board.position + Vector2(point.x, point.y - camera_y) * (board.size.x / _world_size().x)


func _to_world(point: Vector2) -> Vector2:
	var board := _board_rect()
	return (point - board.position) / (board.size.x / _world_size().x) + Vector2(0, camera_y)


func _build_fluid_layers() -> void:
	for material_id in FLUID_COLORS.size():
		var viewport := SubViewport.new()
		viewport.disable_3d = true
		viewport.transparent_bg = true
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		viewport.gui_disable_input = true
		add_child(viewport)
		var fluid_canvas := FluidCanvas.new()
		var paint := CanvasItemMaterial.new()
		paint.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		fluid_canvas.material = paint
		viewport.add_child(fluid_canvas)
		var image := TextureRect.new()
		image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		image.texture = viewport.get_texture()
		image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		var surface := ShaderMaterial.new()
		surface.shader = FLUID_SHADER
		surface.set_shader_parameter("fluid_color", FLUID_COLORS[material_id])
		surface.set_shader_parameter("steam", material_id == 2)
		image.material = surface
		add_child(image)
		_fluid_views.append(viewport)
		_fluid_canvases.append(fluid_canvas)
		_fluid_images.append(image)


func _layout_layers() -> void:
	var board := _board_rect()
	for index in _fluid_views.size():
		_fluid_views[index].size = Vector2i(maxi(1, ceili(board.size.x * 0.5)), maxi(1, ceili(board.size.y * 0.5)))
		_fluid_images[index].position = board.position
		_fluid_images[index].size = board.size
	_terrain_dirty = true
	refresh()


func _update_terrain() -> void:
	var dimensions: Vector2i = engine.terrain_size()
	var cells: PackedByteArray = engine.terrain()
	if dimensions.x <= 0 or dimensions.y <= 0 or cells.size() != dimensions.x * dimensions.y:
		return
	var colors := PackedByteArray()
	colors.resize(cells.size() * 4)
	for index in cells.size():
		var material_id := clampi(int(cells[index]), 0, TERRAIN_COLORS.size() - 1)
		var tint: Color = TERRAIN_COLORS[material_id]
		if material_id > 0:
			var grain := float((index * 73 + int(index / dimensions.x) * 19) % 11) / 11.0
			tint = tint.lightened(grain * 0.055)
		colors[index * 4] = roundi(tint.r * 255)
		colors[index * 4 + 1] = roundi(tint.g * 255)
		colors[index * 4 + 2] = roundi(tint.b * 255)
		colors[index * 4 + 3] = roundi(tint.a * 255)
	var image := Image.create_from_data(dimensions.x, dimensions.y, false, Image.FORMAT_RGBA8, colors)
	if _terrain_texture == null or _terrain_texture.get_width() != dimensions.x or _terrain_texture.get_height() != dimensions.y:
		_terrain_texture = ImageTexture.create_from_image(image)
	else:
		_terrain_texture.update(image)


func _draw() -> void:
	if portrait_only:
		_draw_portrait()
		return
	var board := _board_rect()
	ArcadeArt.draw_backdrop(self, "water_bath", Rect2(Vector2.ZERO, size), 0.12, Vector2(0.50, 0.50))
	draw_style_box(PlaygroundUI.style(Color(0.02, 0.08, 0.12, 0.42), 16, Color("#63b6d7"), 3, 5), board.grow(5.0))
	draw_style_box(PlaygroundUI.style(Color("#173e56"), 18, Color.TRANSPARENT, 0), board)
	if _terrain_texture != null:
		var world := _world_size()
		var texture_size := Vector2(_terrain_texture.get_width(), _terrain_texture.get_height())
		var source := Rect2(0, camera_y / world.y * texture_size.y, texture_size.x, _visible_height() / world.y * texture_size.y)
		draw_texture_rect_region(_terrain_texture, board, source)


func draw_overlays(canvas: Node2D) -> void:
	if engine == null or engine.state.is_empty():
		return
	var definition: Dictionary = engine.state.get("level", {})
	var factor := _board_rect().size.x / _world_size().x
	for raw in definition.get("sources", []):
		if not raw is Dictionary:
			continue
		var source: Dictionary = raw
		var point := _definition_point(source)
		if not _on_board(point):
			continue
		var center := _to_screen(point)
		var material_id := clampi(int(source.get("material", 0)), 0, FLUID_COLORS.size() - 1)
		canvas.draw_circle(center, factor * 0.30, Color("#d2e3e6"))
		canvas.draw_circle(center, factor * 0.20, FLUID_COLORS[material_id])
	var pipe_index := 0
	for raw in definition.get("devices", []):
		if raw is Dictionary:
			_draw_device(canvas, raw, factor, PIPE_COLORS[pipe_index % PIPE_COLORS.size()])
			if str(raw.get("type", "")) == "pipe":
				pipe_index += 1
	for raw in definition.get("pipes", []):
		if not raw is Dictionary:
			continue
		var pipe_point := _definition_point(raw)
		if not _on_board(pipe_point):
			continue
		var pipe_center := _to_screen(pipe_point)
		var pipe_angle := deg_to_rad(float(raw.get("angle", 0.0)))
		var pipe_direction := Vector2(cos(pipe_angle), sin(pipe_angle))
		var pipe_length := factor * (0.48 if bool(raw.get("straight", false)) else 0.30)
		canvas.draw_line(pipe_center - pipe_direction * pipe_length, pipe_center + pipe_direction * pipe_length, Color("#426b7c"), 9, true)
		canvas.draw_line(pipe_center - pipe_direction * pipe_length, pipe_center + pipe_direction * pipe_length, Color("#9bc9d7"), 5, true)
		canvas.draw_circle(pipe_center - pipe_direction * pipe_length, 5.0, Color("#d4edf2"))
		canvas.draw_circle(pipe_center + pipe_direction * pipe_length, 5.0, Color("#d4edf2"))
	var duck_states: Dictionary = engine.state.get("ducks", {})
	for raw in definition.get("ducks", []):
		if not raw is Dictionary:
			continue
		var identifier := str(raw.get("id", ""))
		var status: Dictionary = duck_states.get(identifier, {})
		var point := _definition_point(raw)
		if not _on_board(point):
			continue
		var center := _to_screen(point)
		var ratio := clampf(float(status.get("amount", 0)) / maxf(1.0, float(raw.get("capacity", 3))), 0.0, 1.0)
		if ratio > 0.0:
			canvas.draw_arc(center, factor * 0.55, -PI * 0.5, TAU * ratio - PI * 0.5, 24, Color("#fff1a0"), 3, true)
		_draw_duck(canvas, center, factor * 0.42, bool(status.get("complete", false)), bool(status.get("destroyed", false)))
	var goal: Dictionary = definition.get("goal", {})
	if not goal.is_empty():
		var point := _definition_point(goal)
		if _on_board(point):
			var center := _to_screen(point)
			canvas.draw_style_box(PlaygroundUI.style(Color("#dbf4ff"), 10, accent, 3), Rect2(center - Vector2(factor * 0.55, factor * 0.35), Vector2(factor * 1.1, factor * 0.7)))
			canvas.draw_line(center + Vector2(-factor * 0.30, -factor * 0.45), center + Vector2(factor * 0.30, -factor * 0.45), Color("#a7d4e3"), 7, true)
			for offset in [-0.20, 0.0, 0.20]:
				canvas.draw_line(center + Vector2(offset * factor, -factor * 0.28), center + Vector2(offset * factor, factor * 0.16), accent, 3, true)
	for raw in hint_points:
		if raw is Array and raw.size() >= 2:
			var point := Vector2(float(raw[0]), float(raw[1]))
			if _on_board(point):
				canvas.draw_arc(_to_screen(point), factor * 0.45, 0, TAU, 32, Color("#fff4a7"), 5, true)
	_draw_event_pulses(canvas, factor)
	if _stroke:
		canvas.draw_arc(_to_screen(_last_point), brush_radius * factor, 0, TAU, 32, Color(1, 1, 1, 0.75), 2, true)


func _detect_state_events() -> void:
	if engine == null:
		return
	var current_ducks: Dictionary = engine.state.get("ducks", {})
	for identifier in current_ducks:
		var current: Variant = current_ducks[identifier]
		var previous: Variant = _last_duck_states.get(identifier, {})
		if not current is Dictionary or not previous is Dictionary:
			continue
		if bool(current.get("complete", false)) and not bool(previous.get("complete", false)):
			var point := _definition_by_id("ducks", str(identifier))
			if point.x >= 0.0:
				_event_pulses.append({"kind": "duck", "point": point, "started": _clock})
		elif bool(current.get("destroyed", false)) and not bool(previous.get("destroyed", false)):
			var point := _definition_by_id("ducks", str(identifier))
			if point.x >= 0.0:
				_event_pulses.append({"kind": "duck_lost", "point": point, "started": _clock})
	var current_gates: Dictionary = engine.state.get("gates", {})
	for identifier in current_gates:
		var opened := bool(current_gates[identifier])
		if _last_gates.has(identifier) and opened != bool(_last_gates[identifier]):
			var point := _definition_by_id("devices", str(identifier))
			if point.x >= 0.0:
				_event_pulses.append({"kind": "gate_open" if opened else "gate_close", "point": point, "started": _clock})
	var phase := str(engine.state.get("phase", ""))
	var goal_amount := int(engine.state.get("goalAmount", 0))
	var goal: Dictionary = engine.state.get("level", {}).get("goal", {})
	var goal_capacity := int(goal.get("capacity", 999999))
	var reached_goal := goal_amount >= goal_capacity and _last_goal_amount < goal_capacity
	if (phase == "finished" and _last_phase != "finished") or reached_goal:
		var point := _definition_point(goal) if not goal.is_empty() else Vector2(_world_size().x * 0.5, camera_y + _visible_height() * 0.5)
		_event_pulses.append({"kind": "goal", "point": point, "started": _clock})
	_last_duck_states = current_ducks.duplicate(true)
	_last_gates = current_gates.duplicate(true)
	_last_goal_amount = goal_amount
	_last_phase = phase
	for index in range(_event_pulses.size() - 1, -1, -1):
		if _clock - float(_event_pulses[index].get("started", 0.0)) > 1.25:
			_event_pulses.remove_at(index)


func _draw_event_pulses(canvas: Node2D, factor: float) -> void:
	for entry in _event_pulses:
		var point: Vector2 = entry.get("point", Vector2(-1, -1))
		if not _on_board(point):
			continue
		var age := _clock - float(entry.get("started", 0.0))
		if age < 0.0 or age > 1.25:
			continue
		var ratio := clampf(age / 1.25, 0.0, 1.0)
		var kind := str(entry.get("kind", ""))
		var tint := Color("#f4cb4d") if kind == "duck" else Color("#78c6dd")
		if kind == "duck_lost":
			tint = Color("#be684f")
		elif kind == "goal":
			tint = Color("#75b683")
		var center := _to_screen(point)
		canvas.draw_arc(center, factor * (0.28 + ratio * 0.58), 0, TAU, 36, Color(tint, 0.72 * (1.0 - ratio)), 3.0, true)
		var count := maxi(4, int(round(10.0 * clampf(RuntimeQuality.effects_scale, 0.35, 1.0))))
		for index in count:
			var angle := TAU * float(index) / float(count)
			var distance := factor * (0.18 + ratio * 0.52)
			canvas.draw_circle(center + Vector2(cos(angle), sin(angle)) * distance, maxf(1.2, factor * 0.018 * (1.0 - ratio)), Color(tint, 0.56 * (1.0 - ratio)))


func _definition_by_id(collection_name: String, identifier: String) -> Vector2:
	if engine == null:
		return Vector2(-1, -1)
	var values: Variant = engine.state.get("level", {}).get(collection_name, [])
	if values is Array:
		for raw in values:
			if raw is Dictionary and str(raw.get("id", "")) == identifier:
				return _definition_point(raw)
	return Vector2(-1, -1)


func _draw_device(canvas: Node2D, definition: Dictionary, factor: float, pipe_color: Color) -> void:
	var point := _definition_point(definition)
	if not _on_board(point):
		return
	var center := _to_screen(point)
	var kind := str(definition.get("type", definition.get("kind", "gate")))
	var radius := maxf(21.0, factor * 0.42)
	if kind in ["gate", "switch", "valve"]:
		var opened := bool(engine.state.get("gates", {}).get(str(definition.get("id", "")), false))
		var gate_origin := _to_screen(Vector2(float(definition.get("x", 0)), float(definition.get("y", 0))))
		var gate_size := Vector2(float(definition.get("width", 1)), float(definition.get("height", 0.3))) * factor
		var gate_rect := Rect2(gate_origin, gate_size)
		if opened:
			for edge in [gate_rect.position.x, gate_rect.end.x]:
				canvas.draw_circle(Vector2(edge, center.y), radius * 0.30, Color("#a4d7bd"))
		else:
			canvas.draw_style_box(PlaygroundUI.style(Color("#a98057"), 4, Color("#442f25"), 2), gate_rect)
		var ring := Color("#a4d7bd") if opened else Color("#e7ba72")
		canvas.draw_circle(center, radius * 0.82, Color("#1a303b"))
		canvas.draw_arc(center, radius * 0.80, 0, TAU, 28, ring, 4, true)
		var grip := Vector2(1.0, -0.5 if opened else 0.0).normalized() * radius * 0.57
		canvas.draw_line(center - grip, center + grip, ring, 4, true)
		canvas.draw_circle(center, radius * 0.16, ring)
	elif kind == "fan":
		canvas.draw_circle(center, radius, Color("#d7edf4"))
		canvas.draw_arc(center, radius, 0, TAU, 28, Color("#477a8d"), 3, true)
		for blade in 4:
			var angle := float(blade) * PI * 0.5 + float(engine.state.get("elapsed", 0.0)) * 1.8
			canvas.draw_line(center, center + Vector2(cos(angle), sin(angle)) * radius * 0.7, Color("#6baac4"), 7, true)
	else:
		canvas.draw_circle(center, radius * 0.79, Color("#192f3c"))
		canvas.draw_arc(center, radius * 0.78, 0, TAU, 32, pipe_color, 4, true)
		canvas.draw_polyline(PackedVector2Array([center + Vector2(-6, -2), center + Vector2(0, 4), center + Vector2(6, -2)]), pipe_color, 3.0, true)
		if definition.has("toX") and definition.has("toY"):
			var exit := Vector2(float(definition.toX), float(definition.toY))
			if _on_board(exit):
				var outlet := _to_screen(exit) + Vector2(0, -radius * 0.55)
				canvas.draw_circle(outlet, radius * 0.62, Color("#192f3c"))
				canvas.draw_arc(outlet, radius * 0.61, 0, TAU, 24, pipe_color, 3, true)
				canvas.draw_line(outlet + Vector2(-5, 0), outlet + Vector2(5, 0), pipe_color, 2, true)


func _draw_duck(canvas: Node2D, center: Vector2, radius: float, collected: bool, destroyed: bool) -> void:
	var tint := Color("#f6c94e") if not destroyed else Color("#a4a6a7")
	if collected:
		canvas.draw_arc(center, radius * 1.28, 0, TAU, 32, Color("#fff3b4"), 3, true)
	if _art.get("duck") is Texture2D:
		canvas.draw_texture_rect(_art.duck, Rect2(center - Vector2.ONE * radius * 1.15, Vector2.ONE * radius * 2.3), false, Color(1, 1, 1, 0.35) if destroyed else Color.WHITE)
		return
	canvas.draw_circle(center + Vector2(0, radius * 0.22), radius * 0.79, tint)
	canvas.draw_circle(center + Vector2(radius * 0.30, -radius * 0.37), radius * 0.49, tint)
	canvas.draw_circle(center + Vector2(radius * 0.46, -radius * 0.47), radius * 0.075, Color("#4b473d"))
	canvas.draw_colored_polygon(PackedVector2Array([center + Vector2(radius * 0.66, -radius * 0.30), center + Vector2(radius * 1.03, -radius * 0.20), center + Vector2(radius * 0.68, -radius * 0.08)]), Color("#df8e38"))
	canvas.draw_arc(center + Vector2(-radius * 0.17, radius * 0.23), radius * 0.35, 0.0, PI, 16, tint.darkened(0.15), 2, true)
	if destroyed:
		canvas.draw_line(center - Vector2(radius * 0.6, radius * 0.6), center + Vector2(radius * 0.6, radius * 0.6), Color("#656f76"), 3, true)


func _draw_portrait() -> void:
	var width := minf(size.x, size.y * 0.66)
	var origin := Vector2(size.x * 0.5, size.y * 0.68)
	var happy := engine != null and str(engine.state.get("phase", "")) == "finished"
	if _art.get("crocodile") is Texture2D:
		var texture: Texture2D = _art.crocodile
		var picture_size := Vector2(width, width * float(texture.get_height()) / maxf(1.0, texture.get_width()))
		draw_texture_rect(texture, Rect2(Vector2((size.x - picture_size.x) * 0.5, maxf(0.0, size.y - picture_size.y) * 0.7), picture_size), false)
		return
	draw_circle(origin + Vector2(0, width * 0.35), width * 0.41, Color(0.08, 0.27, 0.31, 0.08))
	draw_circle(origin + Vector2(0, width * 0.03), width * 0.35, Color("#77b86d"))
	draw_circle(origin + Vector2(width * 0.07, width * 0.08), width * 0.24, Color("#c5dc96"))
	draw_style_box(PlaygroundUI.style(Color("#7dbf74"), 30, Color("#4f895b"), 3), Rect2(origin + Vector2(-width * 0.48, -width * 0.29), Vector2(width * 0.91, width * 0.35)))
	for side in [-1.0, 1.0]:
		var eye := origin + Vector2(side * width * 0.16, -width * 0.31)
		draw_circle(eye, width * 0.12, Color("#86c77a"))
		draw_circle(eye + Vector2(0, -width * 0.015), width * 0.081, Color("#fffbee"))
		draw_circle(eye + Vector2(width * 0.014, -width * 0.01), width * 0.035, Color("#314a49"))
		draw_circle(eye + Vector2(width * 0.026, -width * 0.025), width * 0.012, Color.WHITE)
	draw_arc(origin + Vector2(-width * 0.05, -width * 0.11), width * 0.26, 0.10, PI - 0.12, 25, Color("#477e50"), 3, true)
	var tub := Rect2(origin + Vector2(-width * 0.52, width * 0.15), Vector2(width * 1.04, width * 0.38))
	draw_style_box(PlaygroundUI.style(Color("#e9f9ff"), 26, Color("#6faac4"), 3, 5), tub)
	draw_line(tub.position + Vector2(8, 3), tub.position + Vector2(tub.size.x - 8, 3), Color("#b4e4f6"), 10, true)
	if happy:
		for index in 5:
			draw_circle(origin + Vector2((index - 2) * width * 0.13, width * 0.13 - (index % 2) * 9), width * 0.11, Color(1, 1, 1, 0.92))
	else:
		draw_circle(origin + Vector2(width * 0.26, width * 0.24), width * 0.075, Color("#cfedf7"))


func _definition_point(value: Dictionary) -> Vector2:
	var point: Variant = value.get("point", value.get("position", null))
	if point is Array and point.size() >= 2:
		return Vector2(float(point[0]), float(point[1]))
	return Vector2(float(value.get("x", 0)) + float(value.get("width", 0)) * 0.5, float(value.get("y", 0)) + float(value.get("height", 0)) * 0.5)


func _on_board(point: Vector2) -> bool:
	return point.x >= 0 and point.x <= _world_size().x and point.y >= camera_y and point.y <= camera_y + _visible_height()


func _blocked() -> bool:
	if not interactive or engine == null or not engine.available():
		return true
	var ancestor := get_parent()
	while ancestor != null:
		if ancestor is NativeGameScreen:
			return ancestor.is_input_blocked()
		ancestor = ancestor.get_parent()
	return false


func _gui_input(event: InputEvent) -> void:
	if portrait_only or _blocked():
		return
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_touch_msec = Time.get_ticks_msec()
		if event.canceled and event.index == _pointer:
			cancel_gesture()
		elif event.pressed and not event.canceled and _pointer == -2:
			_begin_pointer(event.index, event.position)
		elif not event.pressed and event.index == _pointer:
			_end_pointer(event.position)
		accept_event()
	elif event is InputEventScreenDrag and event.index == _pointer:
		_move_pointer(event.position)
		accept_event()
	elif event is InputEventMouseButton:
		if Time.get_ticks_msec() - _touch_msec < 500:
			return
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and event.pressed:
			pan_camera(-1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and _pointer == -2:
				_begin_pointer(-1, event.position)
			elif not event.pressed and _pointer == -1:
				_end_pointer(event.position)
			accept_event()
	elif event is InputEventMouseMotion and _pointer == -1:
		_move_pointer(event.position)
		accept_event()


func _begin_pointer(identifier: int, point: Vector2) -> void:
	if not _board_rect().has_point(point):
		return
	_pointer = identifier
	_last_point = _to_world(point)
	if not selected_tool.is_empty():
		tool_requested.emit(selected_tool, _last_point)
		return
	var definition: Dictionary = engine.state.get("level", {})
	var nearest := ""
	var nearest_distance := 24.0
	for raw in definition.get("devices", []):
		if not raw is Dictionary or str(raw.get("type", raw.get("kind", ""))) not in ["gate", "switch", "valve"]:
			continue
		var distance := point.distance_to(_to_screen(_definition_point(raw)))
		if distance < nearest_distance:
			nearest_distance = distance
			nearest = str(raw.get("id", ""))
	if not nearest.is_empty():
		device_requested.emit(nearest)
		return
	_stroke = true
	dig_requested.emit(_last_point, _last_point, brush_radius, false)


func _move_pointer(point: Vector2) -> void:
	if not _stroke:
		return
	var next := _to_world(point)
	next.x = clampf(next.x, 0.0, _world_size().x - 0.001)
	next.y = clampf(next.y, camera_y, minf(camera_y + _visible_height(), _world_size().y - 0.001))
	if next.distance_to(_last_point) < 0.015:
		return
	dig_requested.emit(_last_point, next, brush_radius, false)
	_last_point = next


func _end_pointer(point: Vector2) -> void:
	if _stroke:
		_move_pointer(point)
		dig_requested.emit(_last_point, _last_point, brush_radius, true)
	_stroke = false
	_pointer = -2
