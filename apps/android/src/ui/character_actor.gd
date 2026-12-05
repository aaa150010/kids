class_name CharacterActor
extends Control

signal state_changed(previous: StringName, current: StringName)
signal action_finished(state: StringName)

enum Pose { IDLE, MOVE, ACTION, HIT, SUCCESS, FAIL }

const POSE_NAMES: Array[StringName] = [&"idle", &"move", &"action", &"hit", &"success", &"fail"]
const POSE_DURATIONS: Array[float] = [0.0, 0.0, 0.32, 0.42, 0.9, 0.7]

var character_id := ""
var asset_root := ""
var accent := Color("#2878c8")
var facing := 1.0
var allow_fallback := true
var motion_enabled := true
var reduced_motion := false:
	set(value):
		reduced_motion = value
		if value:
			_state_time = 0.0
			_apply_pose()
			queue_redraw()

var state: StringName = &"idle"
var _state_time := 0.0
var _state_duration := 0.0
var _return_state: StringName = &"idle"
var _return_state_explicit := false
var _clock := 0.0
var _strength := 0.0
var _textures: Dictionary = {}
var _fallback_palette := SceneTheme.palette(accent)
var _asset_paths: Dictionary = {}
var _visual_position := Vector2.ZERO
var _visual_initialized := false
var _in_container := false
var _last_reduced_motion := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	_in_container = get_parent() is Container
	if _in_container:
		set_meta(&"container_transform_managed", true)
	reduced_motion = SceneTheme.reduced_motion()
	_last_reduced_motion = reduced_motion
	_fallback_palette = SceneTheme.palette(accent)
	set_process(true)


func configure(identifier: String, root: String, tint: Color = accent) -> void:
	character_id = identifier
	asset_root = root.strip_edges().trim_suffix("/")
	accent = tint
	_fallback_palette = SceneTheme.palette(accent)
	_textures.clear()
	_asset_paths.clear()
	if is_node_ready():
		_apply_pose()
		queue_redraw()


func set_pose(pose: Pose, strength: float = 1.0, return_to_idle: bool = true) -> void:
	_return_state_explicit = not return_to_idle
	_set_state(POSE_NAMES[clampi(int(pose), 0, POSE_NAMES.size() - 1)], strength, return_to_idle)


func _set_state(next: StringName, strength: float = 1.0, return_to_idle: bool = true) -> void:
	if not next in POSE_NAMES:
		next = &"idle"
	var previous := state
	state = next
	_state_time = 0.0
	_strength = clampf(strength, 0.0, 1.0)
	var index := POSE_NAMES.find(next)
	_state_duration = POSE_DURATIONS[index]
	_return_state = &"idle" if return_to_idle or _state_duration <= 0.0 else next
	if next in [&"move", &"fail"]:
		_return_state = next
	elif next == &"success" and not _return_state_explicit:
		_return_state = next
	_return_state_explicit = false
	if previous != next:
		state_changed.emit(previous, next)
	_apply_pose()
	queue_redraw()


func play_action(strength: float = 1.0) -> void:
	set_pose(Pose.ACTION, strength)


func hit(strength: float = 1.0) -> void:
	set_pose(Pose.HIT, strength)


func celebrate() -> void:
	set_pose(Pose.SUCCESS)


func fail() -> void:
	set_pose(Pose.FAIL)


func consume_event(event: Dictionary) -> void:
	match str(event.get("type", "")):
		"move", "run":
			set_pose(Pose.MOVE, float(event.get("strength", 0.6)), false)
		"jump", "launch", "fire":
			set_pose(Pose.ACTION, float(event.get("strength", 0.6)))
		"slice", "attack", "match", "merge", "place", "switch":
			play_action(float(event.get("strength", 0.7)))
		"hit", "hurt", "miss", "invalid", "drop":
			hit(float(event.get("strength", 0.7)))
		"complete", "win", "goal", "celebrate", "correct":
			celebrate()
		"lose", "failed", "game_over":
			fail()
		"land", "idle", "cancel":
			set_pose(Pose.IDLE)


func set_animation_paused(value: bool) -> void:
	set_process(not value)
	if value:
		_apply_pose()


func reset() -> void:
	_clock = 0.0
	set_pose(Pose.IDLE)


func _process(delta: float) -> void:
	if _paused() or not visible:
		return
	var next_reduced := SceneTheme.reduced_motion()
	if next_reduced != _last_reduced_motion:
		reduced_motion = next_reduced
		_last_reduced_motion = next_reduced
		_apply_pose()
		queue_redraw()
	if reduced_motion:
		return
	_clock += delta
	_state_time += delta
	if _state_duration > 0.0 and _state_time >= _state_duration and _return_state != state:
		action_finished.emit(state)
		_set_state(_return_state)
	_apply_pose()
	queue_redraw()


func _apply_pose() -> void:
	if not is_node_ready():
		return
	var phase := clampf(_state_time / maxf(0.001, _state_duration), 0.0, 1.0)
	var wave := sin(phase * PI)
	var idle_wave := sin(_clock * 2.3)
	pivot_offset = Vector2(size.x * 0.5, size.y)
	if not _visual_initialized:
		_visual_position = position
		_visual_initialized = true
	if not _in_container:
		position = _visual_position
	rotation = 0.0
	scale = Vector2.ONE
	if not motion_enabled or reduced_motion:
		return
	match state:
		&"idle":
			scale = Vector2(1.0 - idle_wave * 0.008, 1.0 + idle_wave * 0.012)
		&"move":
			if not _in_container:
				position.y -= absf(sin(_clock * 10.0)) * minf(3.0, size.y * 0.025)
			rotation = sin(_clock * 12.0) * 0.035
			scale = Vector2(1.0 + idle_wave * 0.022, 1.0 - idle_wave * 0.018)
		&"action":
			scale = Vector2(1.0 + wave * 0.10, 1.0 - wave * 0.06) * (1.0 + _strength * 0.025)
			rotation = wave * -0.075 * facing * _strength
		&"hit":
			rotation = sin(phase * PI * 5.0) * (1.0 - phase) * 0.12 * _strength
			scale = Vector2(1.0 + wave * 0.12, 1.0 - wave * 0.14)
		&"success":
			if not _in_container:
				position.y -= wave * minf(12.0, size.y * 0.09)
			scale = Vector2.ONE * (1.0 + wave * 0.09)
			rotation = sin(phase * PI * 4.0) * 0.07 * (1.0 - phase)
		&"fail":
			rotation = -0.06 * _strength
			scale = Vector2(1.04, 0.96)


func _draw() -> void:
	if size.x < 2.0 or size.y < 2.0:
		return
	var rect := Rect2(Vector2.ZERO, size)
	var texture := _state_texture(state)
	if texture == null and state == &"move":
		texture = _state_texture(&"action")
	if texture == null:
		texture = _state_texture(&"idle")
	if texture == null and state == &"fail":
		texture = _state_texture(&"hit")
	if texture != null:
		var image_size := texture.get_size()
		var factor := minf(size.x / image_size.x, size.y / image_size.y)
		var destination := Rect2((size - image_size * factor) * 0.5, image_size * factor)
		if facing < 0.0:
			draw_set_transform(Vector2(size.x, 0.0), 0.0, Vector2(-1.0, 1.0))
			draw_texture_rect(texture, destination, false)
			draw_set_transform(Vector2.ZERO)
		else:
			draw_texture_rect(texture, destination, false)
		return
	if allow_fallback:
		_draw_toy(rect)


func _state_texture(pose: StringName) -> Texture2D:
	if _asset_paths.is_empty() and not asset_root.is_empty():
		_asset_paths = ArcadeArt.character_assets(character_id, asset_root)
	if _asset_paths.is_empty():
		return null
	var key := str(pose)
	if _textures.has(key):
		return _textures[key] as Texture2D
	var path := str(_asset_paths.get(key, ""))
	var texture := load(path) as Texture2D if ResourceLoader.exists(path) else null
	_textures[key] = texture
	return texture


func _draw_toy(bounds: Rect2) -> void:
	var unit := minf(bounds.size.x, bounds.size.y) / 160.0
	var center := bounds.get_center() + Vector2(0.0, bounds.size.y * 0.03)
	var edge: Color = _fallback_palette.edge
	var body: Color = _fallback_palette.accent
	var light: Color = _fallback_palette.highlight
	var shadow := Rect2(center + Vector2(-45, 49) * unit, Vector2(90, 17) * unit)
	draw_style_box(SceneTheme.style_ellipse(_fallback_palette.contact, 0.8), shadow)
	for side in [-1.0, 1.0]:
		var leg := Rect2(center + Vector2(side * 22.0 - 10.0, 40.0) * unit, Vector2(20, 27) * unit)
		draw_style_box(SceneTheme.style_rounded(body.darkened(0.20), 9, edge, 2), leg)
	var torso := Rect2(center + Vector2(-38, -3) * unit, Vector2(76, 68) * unit)
	draw_style_box(SceneTheme.style_rounded(body, 28, edge, 2), torso)
	var belly := Rect2(center + Vector2(-26, 14) * unit, Vector2(52, 39) * unit)
	draw_style_box(SceneTheme.style_rounded(light, 19), belly)
	var head := Rect2(center + Vector2(-49, -65) * unit, Vector2(98, 80) * unit)
	draw_style_box(SceneTheme.style_rounded(body.lightened(0.10), 36, edge, 2), head)
	var muzzle := Rect2(center + Vector2(-29, -22) * unit, Vector2(58, 31) * unit)
	draw_style_box(SceneTheme.style_rounded(light, 15), muzzle)
	for side in [-1.0, 1.0]:
		var ear := Rect2(center + Vector2(side * 30.0 - 12.0, -76.0) * unit, Vector2(24, 32) * unit)
		draw_style_box(SceneTheme.style_rounded(body, 10, edge, 2), ear)
		var eye := center + Vector2(side * 20.0, -31.0) * unit
		draw_circle(eye, 7.0 * unit, Color("#fffdf7"))
		draw_circle(eye + Vector2(1.0, 0.0) * unit * facing, 3.2 * unit, edge)
		draw_circle(eye + Vector2(0.0, -1.0) * unit, 1.0 * unit, Color.WHITE)
		var arm_center := center + Vector2(side * 41.0, 18.0) * unit
		draw_circle(arm_center, 12.0 * unit, body.lightened(0.08))
		draw_arc(arm_center, 12.0 * unit, 0.0, TAU, 24, edge, 1.5 * unit, true)
	var nose := center + Vector2(0.0, -12.0) * unit
	draw_circle(nose, 4.5 * unit, edge)
	var mouth_start := center + Vector2(-10.0, -2.0) * unit
	var mouth_end := center + Vector2(10.0, -2.0) * unit
	if state == &"hit" or state == &"fail":
		draw_line(mouth_start, center + Vector2(0, 4) * unit, edge, 2.0 * unit, true)
		draw_line(center + Vector2(0, 4) * unit, mouth_end, edge, 2.0 * unit, true)
	else:
		draw_arc(nose + Vector2(0, 7) * unit, 10.0 * unit, 0.15, PI - 0.15, 20, edge, 2.0 * unit, true)
	if state == &"success":
		draw_arc(center + Vector2(0, -3) * unit, 54.0 * unit, PI + 0.20, TAU - 0.20, 32, light, 3.0 * unit, true)


func _paused() -> bool:
	var owner := get_parent()
	while owner != null:
		if owner is NativeGameScreen:
			return owner.paused
		owner = owner.get_parent()
	return false
