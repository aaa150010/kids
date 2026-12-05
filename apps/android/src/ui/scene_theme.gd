class_name SceneTheme
extends RefCounted

const DEFAULT_ACCENT := Color("#2878c8")
const DEFAULT_SOFT := Color("#dcecff")
const LIGHT := Color("#fff7df")
const DEEP := Color("#15243a")

static var _gradient_cache: Dictionary = {}
static var _style_cache: Dictionary = {}


static func palette(accent: Color, soft: Color = DEFAULT_SOFT) -> Dictionary:
	return {
		"accent": accent,
		"soft": soft,
		"highlight": accent.lerp(LIGHT, 0.62),
		"edge": accent.lerp(DEEP, 0.36),
		"contact": Color(DEEP, 0.28),
		"ink": DEEP,
		"on_accent": PlaygroundUI.on_accent(accent),
	}


static func gradient(key: String, colors: PackedColorArray, vertical: bool = true) -> GradientTexture2D:
	var cache_key := key + (":vertical" if vertical else ":horizontal")
	if _gradient_cache.has(cache_key):
		return _gradient_cache[cache_key] as GradientTexture2D
	var gradient_value := Gradient.new()
	gradient_value.colors = colors
	var texture := GradientTexture2D.new()
	texture.gradient = gradient_value
	texture.width = 32
	texture.height = 256 if vertical else 32
	texture.fill_from = Vector2.ZERO
	texture.fill_to = Vector2(0.0, 1.0) if vertical else Vector2(1.0, 0.0)
	_gradient_cache[cache_key] = texture
	return texture


static func material(kind: StringName, accent: Color, soft: Color = DEFAULT_SOFT) -> GradientTexture2D:
	var colors := PackedColorArray()
	match kind:
		&"toy":
			colors = PackedColorArray([
				accent.lerp(Color.WHITE, 0.68),
				accent.lightened(0.14),
				accent,
				accent.lerp(DEEP, 0.28),
			])
		&"wood":
			colors = PackedColorArray([
				Color("#ffe1a6"), Color("#d49a58"), Color("#ac7040"), Color("#774a30"),
			])
		&"metal":
			colors = PackedColorArray([
				Color("#f1f7fc"), Color("#a5b7ca"), Color("#e2ecf3"), Color("#5b718b"),
			])
		&"paper":
			colors = PackedColorArray([
				soft.lerp(Color.WHITE, 0.75), Color("#fffdf7"), soft,
			])
		_:
			colors = PackedColorArray([soft, accent])
	return gradient("material:%s:%s:%s" % [kind, accent.to_html(), soft.to_html()], colors)


static func style_rounded(background: Color, radius: int, border: Color = Color.TRANSPARENT, border_width: int = 0) -> StyleBoxFlat:
	var key := "round:%s:%s:%s:%s" % [background.to_html(), radius, border.to_html(), border_width]
	if not _style_cache.has(key):
		_style_cache[key] = PlaygroundUI.style(background, radius, border, border_width)
	return _style_cache[key] as StyleBoxFlat


static func style_ellipse(color: Color, squash: float = 1.0) -> StyleBoxFlat:
	var key := "ellipse:%s:%s" % [color.to_html(), squash]
	if not _style_cache.has(key):
		var style_value := StyleBoxFlat.new()
		style_value.bg_color = color
		style_value.corner_radius_top_left = 999
		style_value.corner_radius_top_right = 999
		style_value.corner_radius_bottom_left = 999
		style_value.corner_radius_bottom_right = 999
		_style_cache[key] = style_value
	return _style_cache[key] as StyleBoxFlat


static func reduced_motion() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return false
	var store := tree.root.get_node_or_null("SaveStore")
	if store == null:
		return false
	var store_data: Variant = store.get("data")
	if not store_data is Dictionary:
		return false
	var settings: Variant = store_data.get("settings", {})
	if not settings is Dictionary:
		return false
	return bool(settings.get("reduceMotion", settings.get("reducedMotion", false)))


static func effects_scale() -> float:
	if reduced_motion():
		return 0.0
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return 1.0
	var quality := tree.root.get_node_or_null("RuntimeQuality")
	if quality == null:
		return 1.0
	return clampf(float(quality.get("effects_scale")), 0.35, 1.0)


static func world(game_id: String, accent: Color, soft: Color = DEFAULT_SOFT) -> LayeredWorld:
	var result := LayeredWorld.new()
	result.configure(game_id, accent, soft)
	return result


class LayeredWorld extends Control:
	var game_id := ""
	var accent := DEFAULT_ACCENT
	var soft := DEFAULT_SOFT
	var parallax_enabled := true

	var far: Control
	var middle: Control
	var playfield: Control
	var foreground: Control
	var feedback: ArcadeFxLayer

	var _clock := 0.0
	var _layers: Array = []
	var _has_environment_motion := false
	var _reduced_motion := false


	func configure(value: String, main: Color, secondary: Color = DEFAULT_SOFT) -> void:
		game_id = value
		accent = main
		soft = secondary
		if is_node_ready():
			_apply_palette()


	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true
		far = _layer("Far")
		middle = _layer("Middle")
		playfield = _layer("Playfield")
		foreground = _layer("Foreground")
		feedback = ArcadeFxLayer.new()
		feedback.name = "Feedback"
		add_child(feedback)
		_layers = [far, middle, foreground]
		_add_scene_texture(far, "background")
		_add_scene_texture(middle, "midground")
		_add_scene_texture(foreground, "foreground")
		_apply_palette()
		_apply_motion_setting()


	func _layer(layer_name: String) -> Control:
		var result := Control.new()
		result.name = layer_name
		result.mouse_filter = Control.MOUSE_FILTER_IGNORE
		result.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(result)
		return result


	func _add_scene_texture(parent: Control, layer_name: String) -> void:
		var texture := ArcadeArt.layer_texture(game_id, layer_name)
		if texture == null and layer_name == "background":
			texture = ArcadeArt.stage_texture(game_id)
		if texture == null:
			if layer_name != "background":
				return
			var paper := TextureRect.new()
			paper.texture = SceneTheme.material(&"paper", accent, soft)
			paper.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			paper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
			parent.add_child(paper)
			return
		var image := TextureRect.new()
		image.texture = texture
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		parent.add_child(image)
		if layer_name != "background":
			_has_environment_motion = true


	func _apply_palette() -> void:
		if is_instance_valid(feedback):
			feedback.set_palette(accent, soft)


	func _process(delta: float) -> void:
		if not _has_environment_motion or _suspended() or not parallax_enabled or _reduced_motion:
			return
		_clock += delta
		for index in _layers.size():
			var layer: Control = _layers[index]
			if not is_instance_valid(layer):
				continue
			var phase := _clock * 0.34 + float(index)
			layer.modulate.a = 0.97 + sin(phase) * 0.03


	func set_animation_paused(value: bool) -> void:
		set_process(not value)
		if is_instance_valid(feedback) and value:
			feedback.clear_effects()


	func _notification(what: int) -> void:
		if what in [NOTIFICATION_VISIBILITY_CHANGED, NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED]:
			_apply_motion_setting()


	func _apply_motion_setting() -> void:
		_reduced_motion = SceneTheme.reduced_motion()
		for layer in _layers:
			layer.modulate.a = 1.0
		if _reduced_motion and is_instance_valid(feedback):
			feedback.clear_effects()


	func reset() -> void:
		_clock = 0.0
		if is_instance_valid(feedback):
			feedback.clear_effects()


	func _suspended() -> bool:
		var owner := get_parent()
		while owner != null:
			if owner is NativeGameScreen:
				return owner.paused
			owner = owner.get_parent()
		return false
