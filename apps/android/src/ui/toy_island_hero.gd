class_name ToyIslandHero
extends VBoxContainer

signal game_selected(game_id: String)

const ENTRANCES := [
	{"id": "fruit_slice", "title": "水果切切乐", "subtitle": "划出闪亮一刀", "accent": "#c25b42", "soft": "#ffe2b8"},
	{"id": "match3", "title": "彩糖花园", "subtitle": "连成甜蜜连锁", "accent": "#71516b", "soft": "#eadcf2"},
	{"id": "elemental_grotto", "title": "冰火晶洞", "subtitle": "两位伙伴去探险", "accent": "#356f9b", "soft": "#d9eff6"},
	{"id": "runner", "title": "森林小飞跑", "subtitle": "向着树梢出发", "accent": "#4b834b", "soft": "#e0efca"},
]

var _world: IslandWorld
var _character: CharacterActor
var _companion: CharacterActor
var _buttons: Array[Button] = []
var _clock := 0.0


func _ready() -> void:
	name = "ToyIslandHero"
	add_theme_constant_override("separation", 10)
	set_meta("art_status", "temporary_programmatic_whitebox")
	_world = IslandWorld.new()
	_world.name = "ToyIslandWhitebox"
	_world.custom_minimum_size.y = 224.0
	_world.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_world.clip_contents = true
	add_child(_world)
	_world.resized.connect(_place_characters)
	_character = PlaygroundUI.character("fire", "res://assets/arcade/elemental_grotto", Color("#e68146"))
	_character.name = "FireGuide"
	_character.size = Vector2(90, 116)
	_world.add_child(_character)
	_companion = PlaygroundUI.character("water", "res://assets/arcade/elemental_grotto", Color("#439ccb"))
	_companion.name = "WaterGuide"
	_companion.size = Vector2(82, 106)
	_companion.facing = -1.0
	_world.add_child(_companion)
	var welcome := PlaygroundUI.label("跟着晶心伙伴，挑一座小岛出发", 18, Color("#234766"), 700)
	welcome.name = "IslandInvitation"
	welcome.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_world.add_child(welcome)
	var status := PlaygroundUI.label("场景白盒 · 正式美术待接入", 12, Color("#426984"), 500)
	status.name = "WhiteboxLabel"
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_world.add_child(status)
	_place_characters()
	var entrances := HBoxContainer.new()
	entrances.name = "IslandEntrances"
	entrances.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	entrances.add_theme_constant_override("separation", 12)
	add_child(entrances)
	for definition in ENTRANCES:
		var entry: Dictionary = definition
		var game_id := str(entry.id)
		var tint := PlaygroundUI.color(str(entry.accent))
		var button := PlaygroundUI.button("", tint, func(): _choose(game_id), "soft")
		button.name = "Entrance_" + game_id
		button.tooltip_text = str(entry.title) + " · " + str(entry.subtitle)
		button.custom_minimum_size = Vector2(150, 86)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_stylebox_override("normal", PlaygroundUI.style(PlaygroundUI.color(str(entry.soft)), 22, tint.lightened(0.18), 2, 4, Color(0.10, 0.21, 0.29, 0.13)))
		button.add_theme_stylebox_override("hover", PlaygroundUI.style(PlaygroundUI.color(str(entry.soft)).lightened(0.12), 22, tint, 3, 5, Color(0.10, 0.21, 0.29, 0.16)))
		button.add_theme_stylebox_override("pressed", PlaygroundUI.style(tint.lightened(0.16), 22, tint.darkened(0.16), 2, 1, Color(0.10, 0.21, 0.29, 0.10)))
		button.add_theme_stylebox_override("focus", PlaygroundUI.style(Color.TRANSPARENT, 22, Color("#173e66"), 3))
		var copy := VBoxContainer.new()
		copy.alignment = BoxContainer.ALIGNMENT_CENTER
		copy.mouse_filter = Control.MOUSE_FILTER_IGNORE
		copy.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		copy.offset_left = 8.0
		copy.offset_right = -8.0
		copy.add_theme_constant_override("separation", 3)
		var title := PlaygroundUI.label(str(entry.title), 20, tint.darkened(0.15), 700, true)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		copy.add_child(title)
		var subtitle := PlaygroundUI.label(str(entry.subtitle), 13, Color("#3d5869"), 500, true)
		subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
		copy.add_child(subtitle)
		button.add_child(copy)
		entrances.add_child(button)
		_buttons.append(button)
		PressFeedback.attach(button, &"select")


func _choose(game_id: String) -> void:
	for button in _buttons:
		if button.name == "Entrance_" + game_id:
			MotionKit.press_pop(button)
			break
	if is_instance_valid(_character):
		_character.celebrate()
	if is_instance_valid(_companion):
		_companion.play_action(0.5)
	game_selected.emit(game_id)


func _process(delta: float) -> void:
	if not is_visible_in_tree() or SceneTheme.reduced_motion():
		return
	_clock += delta
	if is_instance_valid(_world):
		_world.clock = _clock
		_world.queue_redraw()


func _place_characters() -> void:
	if not is_instance_valid(_world):
		return
	var extent := _world.size
	if is_instance_valid(_character):
		_character.position = Vector2(extent.x * 0.72, extent.y * 0.56)
	if is_instance_valid(_companion):
		_companion.position = Vector2(extent.x * 0.84, extent.y * 0.60)
	var welcome := _world.get_node_or_null("IslandInvitation") as Label
	if welcome != null:
		welcome.position = Vector2(24, 18)
		welcome.size = Vector2(minf(440.0, extent.x * 0.54), 32)
	var status := _world.get_node_or_null("WhiteboxLabel") as Label
	if status != null:
		status.position = Vector2(maxf(20.0, extent.x - 238.0), 18)
		status.size = Vector2(220, 24)


class IslandWorld extends Control:
	var clock := 0.0


	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)


	func _draw() -> void:
		if size.x < 8.0 or size.y < 8.0:
			return
		draw_texture_rect(SceneTheme.gradient("toy-island-sky", PackedColorArray([Color("#87d8ef"), Color("#d3f1ee"), Color("#fff2c4")])), Rect2(Vector2.ZERO, size), false)
		var sun := Vector2(size.x * 0.10, size.y * 0.30)
		draw_circle(sun, 38.0, Color("#fff0a7", 0.25))
		draw_circle(sun, 27.0, Color("#ffec9c"))
		_cloud(Vector2(size.x * 0.32, size.y * 0.21), 0.92)
		_cloud(Vector2(size.x * 0.91, size.y * 0.27), 0.72)
		_hills()
		_island(Vector2(size.x * 0.29, size.y * 0.61), Vector2(size.x * 0.34, 78), Color("#7cc18b"))
		_island(Vector2(size.x * 0.70, size.y * 0.66), Vector2(size.x * 0.33, 86), Color("#83c7a0"))
		_island(Vector2(size.x * 0.91, size.y * 0.76), Vector2(size.x * 0.20, 64), Color("#72b8a8"))
		_tree(Vector2(size.x * 0.19, size.y * 0.57), 0.8)
		_tree(Vector2(size.x * 0.43, size.y * 0.59), 0.66)
		_crystal(Vector2(size.x * 0.68, size.y * 0.58), Color("#f3b27c"))
		_crystal(Vector2(size.x * 0.77, size.y * 0.60), Color("#a5d9f1"))
		for index in 7:
			var point := Vector2(size.x * (0.13 + index * 0.12), size.y * (0.25 + 0.07 * sin(float(index) * 1.7)))
			point.y += sin(clock * 1.3 + index) * 4.0
			draw_circle(point, 2.0 + float(index % 2), Color("#fffdf0", 0.72))


	func _cloud(center: Vector2, factor: float) -> void:
		var tint := Color("#fffdf3", 0.86)
		draw_circle(center + Vector2(-26, 7) * factor, 17 * factor, tint)
		draw_circle(center + Vector2(-4, -3) * factor, 24 * factor, tint)
		draw_circle(center + Vector2(24, 7) * factor, 18 * factor, tint)
		draw_rect(Rect2(center + Vector2(-27, 5) * factor, Vector2(53, 17) * factor), tint)


	func _hills() -> void:
		var points := PackedVector2Array([Vector2(0, size.y), Vector2(0, size.y * 0.78), Vector2(size.x * 0.12, size.y * 0.65), Vector2(size.x * 0.27, size.y * 0.81), Vector2(size.x * 0.48, size.y * 0.66), Vector2(size.x * 0.69, size.y * 0.81), Vector2(size.x, size.y * 0.66), Vector2(size.x, size.y)])
		draw_colored_polygon(points, Color("#aed9bb", 0.72))


	func _island(center: Vector2, extent: Vector2, grass: Color) -> void:
		var shadow := StyleBoxFlat.new()
		shadow.bg_color = Color("#23577a", 0.13)
		shadow.set_corner_radius_all(999)
		draw_style_box(shadow, Rect2(center - Vector2(extent.x * 0.46, 0), Vector2(extent.x * 0.92, extent.y * 0.63)))
		var underside := PackedVector2Array([center + Vector2(-extent.x * 0.48, 0), center + Vector2(extent.x * 0.48, 0), center + Vector2(extent.x * 0.24, extent.y * 0.57), center + Vector2(0, extent.y * 0.78), center + Vector2(-extent.x * 0.25, extent.y * 0.55)])
		draw_colored_polygon(underside, Color("#ac896b"))
		draw_polyline(PackedVector2Array([underside[1], underside[2], underside[3], underside[4]]), Color("#8e765e"), 2.0, true)
		draw_style_box(SceneTheme.style_ellipse(grass), Rect2(center - Vector2(extent.x * 0.5, 11), Vector2(extent.x, 27)))
		draw_line(center + Vector2(-extent.x * 0.35, -7), center + Vector2(extent.x * 0.25, -7), Color("#d7efae"), 3.0, true)


	func _tree(base: Vector2, factor: float) -> void:
		draw_line(base, base + Vector2(0, -35) * factor, Color("#916e4a"), 7.0 * factor, true)
		draw_circle(base + Vector2(-10, -37) * factor, 18 * factor, Color("#559e76"))
		draw_circle(base + Vector2(8, -42) * factor, 21 * factor, Color("#6fb883"))
		draw_circle(base + Vector2(7, -50) * factor, 9 * factor, Color("#a6d596"))


	func _crystal(base: Vector2, tint: Color) -> void:
		var points := PackedVector2Array([base + Vector2(-10, 0), base + Vector2(-7, -25), base + Vector2(0, -39), base + Vector2(8, -23), base + Vector2(11, 0)])
		draw_colored_polygon(points, tint)
		draw_polyline(PackedVector2Array([points[0], points[1], points[2], points[3], points[4]]), tint.darkened(0.22), 2.0, true)
		draw_line(points[2], base, Color("#ffffff", 0.50), 2.0, true)


static func lobby_background() -> Control:
	var background := TextureRect.new()
	background.name = "LobbySkyBackground"
	background.texture = SceneTheme.gradient("lobby-sky", PackedColorArray([Color("#bce9f5"), Color("#edf7ec"), Color("#fff3d7")]))
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_SCALE
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return background
