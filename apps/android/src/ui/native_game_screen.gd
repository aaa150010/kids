class_name NativeGameScreen
extends Control

signal back_requested
signal restart_requested
signal pause_changed(paused: bool)

class TouchRipple:
	extends Control
	var progress := 0.0
	var tint := Color("#167d74")
	var _animation: Tween

	func play(at: Vector2, color: Color, owner: Node = null) -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		z_index = 45
		tint = color
		size = Vector2(84, 84)
		position = at - size * 0.5
		_animation = create_tween()
		if owner != null:
			MotionKit.adopt(owner, _animation)
		_animation.tween_method(_advance, 0.0, 1.0, 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_animation.tween_callback(queue_free)

	func _advance(value: float) -> void:
		progress = value
		queue_redraw()

	func _draw() -> void:
		var center := size * 0.5
		for ring_index in 2:
			var delay := float(ring_index) * 0.13
			var local := clampf((progress - delay) / maxf(0.01, 1.0 - delay), 0.0, 1.0)
			if local <= 0.0:
				continue
			var radius := 11.0 + local * 27.0
			var alpha := (1.0 - local) * (0.46 if ring_index == 0 else 0.26)
			draw_arc(center, radius, 0.0, TAU, 34, Color(tint, alpha), 2.5, true)
		var dot_alpha := (1.0 - progress) * 0.34
		draw_circle(center, 7.0 + progress * 3.0, Color(Color.WHITE, dot_alpha))


class CelebrationFx:
	extends Control
	const MAX_DURATION := 1.8
	const COLORS := [
		Color("#f2b21e"),
		Color("#ee7957"),
		Color("#62ad68"),
		Color("#4f9fd3"),
		Color("#9467bd"),
	]
	var tint := Color("#167d74")
	var _pieces: Array = []
	var _elapsed := 0.0
	var _seeded := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		z_index = 45
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _seed_particles() -> void:
		if _seeded or size.x < 8.0 or size.y < 8.0:
			return
		_seeded = true
		var count := clampi(roundi(34.0 * RuntimeQuality.effects_scale), 10, 34)
		for index in count:
			var angle := randf_range(-PI * 0.92, -PI * 0.08)
			var speed := randf_range(150.0, 360.0)
			_pieces.append({
				"pos": Vector2(size.x * randf_range(0.18, 0.82), size.y * randf_range(0.34, 0.62)),
				"vel": Vector2(cos(angle), sin(angle)) * speed,
				"age": randf_range(0.0, 0.08),
				"life": randf_range(0.95, 1.55),
				"rotation": randf() * TAU,
				"spin": randf_range(-7.0, 7.0),
				"size": randf_range(5.0, 10.0),
				"color": COLORS[index % COLORS.size()] if index % 4 != 0 else tint,
			})

	func _process(delta: float) -> void:
		if _screen_paused():
			return
		_seed_particles()
		_elapsed += delta
		for piece in _pieces:
			var velocity: Vector2 = piece.vel
			velocity.y += 290.0 * delta
			piece.vel = velocity
			piece.pos += velocity * delta
			piece.rotation = float(piece.rotation) + float(piece.spin) * delta
			piece.age = float(piece.age) + delta
		queue_redraw()
		if _elapsed >= MAX_DURATION:
			queue_free()

	func _screen_paused() -> bool:
		var node := get_parent()
		while node != null:
			if node is NativeGameScreen:
				return node.paused
			node = node.get_parent()
		return false

	func _draw() -> void:
		for piece in _pieces:
			var age := float(piece.age)
			var life := float(piece.life)
			if age < 0.0 or age >= life:
				continue
			var alpha := clampf(1.0 - age / life, 0.0, 1.0)
			var color: Color = piece.color
			color.a *= alpha
			var extent := float(piece.size) * (0.55 + alpha * 0.45)
			draw_set_transform(Vector2(piece.pos), float(piece.rotation), Vector2.ONE)
			draw_rect(Rect2(-extent, -extent * 0.42, extent * 2.0, extent * 0.84), color)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


var game_id := ""
var game_meta: Dictionary = {}
var players: Array = []
var accent := Color("#167d74")
var paused := false
var immersive := false
var content_root: VBoxContainer
var stage_frame: PanelContainer
var game_identity: PanelContainer
var game_identity_title: Label
var game_identity_detail: Label
var stage_status: PanelContainer
var stage_status_label: Label
var tools_dock: PanelContainer
var tools_root: HFlowContainer
var overlay_root: Control
var layout_root: VBoxContainer
var _toast_canvas: Control
var _tap_fx_layer: Control
var _interaction_seat := -1
var _last_actor_seat := -1
var _last_touch_msec := -1000
var _arcade_theme := false
var _last_ripple_touch_msec := -1000
var toast_label: Label
var _toast_tween: Tween
var _modal_stack: Array[Control] = []
var _pause_root_layer: Control
var _pause_origin_seat := -1
var _left_pause_rail: PanelContainer
var _right_pause_rail: PanelContainer
var _rail_press: Dictionary = {}
var mode_id := "classic"
var level_id := 1
var session_id := ""
var difficulty_pref := "auto"
var difficulty := "normal"
var lesson_banner: PanelContainer
var lesson_label: Label
var lesson_step := 0
var lesson_actions: Array = []
var lesson_texts: Array = []
var lesson_visible := false
var _lesson_icons: Array[String] = []
var _resume_on_start := false
var _suppress_resume_on_close := false
var _last_status_text := ""
var _result_dialog_pending := false
var _visible_pause_button: Button
const RAIL_WIDTH := 60.0
const SYSTEM_GESTURE_GUARD := 24.0
const RAIL_MIN_HEIGHT_RATIO := 0.18
const RAIL_MAX_HEIGHT_RATIO := 0.82
const RAIL_TAP_SLOP := 16.0


func setup(meta: Dictionary, selected_players: Array) -> void:
	game_meta = meta
	game_id = str(meta.get("id", ""))
	players = selected_players
	accent = PlaygroundUI.color(str(meta.get("accent", "#167d74")))
	mode_id = str(meta.get("modeId", "classic"))
	difficulty_pref = str(meta.get("difficultyPreference", "normal"))
	var normalized_difficulty := GameTuning.normalize(difficulty_pref)
	difficulty = "normal" if normalized_difficulty == "auto" else normalized_difficulty
	if not GameTuning.supports(game_id):
		difficulty_pref = "normal"
	SaveStore.set_context(game_id, mode_id, players.map(func(player): return str(player.id)))
	_resume_on_start = false


func build_shell() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	PlaygroundUI.install_theme(self)
	_arcade_theme = ArcadeArt.has_stage(game_id)
	var illustrated := _arcade_theme
	if illustrated:
		if game_id != "fruit_slice":
			var stage_texture := ArcadeArt.stage_texture(game_id)
			if stage_texture != null:
				var stage := TextureRect.new()
				stage.texture = stage_texture
				stage.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				stage.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
				stage.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
				stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
				stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				add_child(stage)
		else:
			var orchard_back := ColorRect.new()
			orchard_back.color = Color("#d7eefa")
			orchard_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
			orchard_back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			add_child(orchard_back)
		var shade := ColorRect.new()
		shade.color = Color(0.025, 0.035, 0.045, 0.30)
		shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(shade)
	else:
		add_child(PlaygroundUI.background(accent))
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var metrics := PlaygroundUI.layout_metrics(get_viewport_rect().size)
	var safe := PlaygroundUI.safe_insets(get_viewport_rect().size)
	var side_margin := maxf(metrics.margin - 4.0, float(safe.left) + SYSTEM_GESTURE_GUARD + RAIL_WIDTH + 4.0)
	var opposite_margin := maxf(metrics.margin - 4.0, float(safe.right) + SYSTEM_GESTURE_GUARD + RAIL_WIDTH + 4.0)
	margin.add_theme_constant_override("margin_left", int(side_margin))
	margin.add_theme_constant_override("margin_right", int(opposite_margin))
	margin.add_theme_constant_override("margin_top", int(maxf(8.0,float(safe.top)+4.0)))
	margin.add_theme_constant_override("margin_bottom", int(maxf(8.0,float(safe.bottom)+4.0)))
	add_child(margin)
	layout_root = VBoxContainer.new()
	layout_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layout_root.add_theme_constant_override("separation", 6)
	margin.add_child(layout_root)
	immersive = true
	lesson_banner = PlaygroundUI.panel(PlaygroundUI.mix(accent, Color.WHITE, 0.85), 18, accent, 2)
	var lesson_row := HBoxContainer.new()
	lesson_label = PlaygroundUI.label("", 18, PlaygroundUI.INK, 700, true)
	lesson_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lesson_row.add_child(lesson_label)
	lesson_row.add_child(PlaygroundUI.button("跳过教学", accent, _finish_lesson, "soft"))
	lesson_banner.add_child(lesson_row)
	layout_root.add_child(lesson_banner)
	lesson_banner.hide()
	stage_frame = PanelContainer.new()
	stage_frame.name = "GameStage"
	stage_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage_frame.mouse_filter = Control.MOUSE_FILTER_PASS
	stage_frame.add_theme_stylebox_override("panel", PlaygroundUI.style(
		Color(ArcadeArt.surface(accent), 0.18) if illustrated else PlaygroundUI.mix(PlaygroundUI.PAPER, accent, 0.035),
		12 if illustrated else 28,
		Color(accent, 0.36 if illustrated else 0.20),
		1,
		6,
		Color(0.08, 0.05, 0.03, 0.08)
	))
	layout_root.add_child(stage_frame)
	var stage_pad := MarginContainer.new()
	stage_pad.add_theme_constant_override("margin_left", 4)
	stage_pad.add_theme_constant_override("margin_right", 4)
	stage_pad.add_theme_constant_override("margin_top", 4)
	stage_pad.add_theme_constant_override("margin_bottom", 4)
	stage_frame.add_child(stage_pad)
	var stage_column := VBoxContainer.new()
	stage_column.add_theme_constant_override("separation", 4)
	stage_pad.add_child(stage_column)
	_build_game_identity()
	stage_column.add_child(game_identity)
	var status_fill := ArcadeArt.surface(accent, 0.24) if illustrated else PlaygroundUI.mix(accent, Color.WHITE, 0.88)
	stage_status = PlaygroundUI.panel(status_fill, 8 if illustrated else 14, Color(accent, 0.34), 1)
	stage_status.custom_minimum_size.y = 38
	stage_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_status_label = PlaygroundUI.label("", 18 if illustrated else 16, ArcadeArt.FOREGROUND if illustrated else PlaygroundUI.INK, 700)
	stage_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stage_status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	stage_status.add_child(stage_status_label)
	stage_status.hide()
	stage_column.add_child(stage_status)
	content_root = VBoxContainer.new()
	content_root.name = "GameContent"
	content_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_root.add_theme_constant_override("separation", 4)
	stage_column.add_child(content_root)
	tools_dock = PlaygroundUI.panel(PlaygroundUI.CREAM, 18, Color(accent, 0.30), 1)
	tools_dock.name = "GameTools"
	tools_dock.visible = false
	tools_dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tools_root = HFlowContainer.new()
	tools_root.alignment = FlowContainer.ALIGNMENT_CENTER
	tools_root.add_theme_constant_override("h_separation", 8)
	tools_root.add_theme_constant_override("v_separation", 6)
	tools_dock.add_child(tools_root)
	stage_column.add_child(tools_dock)
	overlay_root = Control.new()
	overlay_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay_root)
	var visible_pause := PlaygroundUI.semantic_icon_button("pause", "暂停", accent, func(): toggle_pause(true), "soft", 16)
	visible_pause.name = "VisiblePauseButton"
	visible_pause.custom_minimum_size = Vector2(96, 50)
	visible_pause.z_index = 8
	_visible_pause_button = visible_pause
	overlay_root.add_child(visible_pause)
	visible_pause.resized.connect(func(): visible_pause.position = Vector2(SYSTEM_GESTURE_GUARD + 8, 12))
	overlay_root.resized.connect(func(): visible_pause.position = Vector2(SYSTEM_GESTURE_GUARD + 8, 12))
	_tap_fx_layer = Control.new()
	_tap_fx_layer.name = "TapRippleLayer"
	_tap_fx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tap_fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay_root.add_child(_tap_fx_layer)
	_build_pause_rails()
	_toast_canvas = Control.new()
	_toast_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toast_canvas)
	TabletopLayout.layout_canvas(_toast_canvas, get_viewport_rect().size, 0.0)
	toast_label = PlaygroundUI.label("", 18, Color.WHITE, 700)
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.z_index = 55
	toast_label.add_theme_stylebox_override("normal", PlaygroundUI.style(Color(0.15, 0.18, 0.16, 0.94), 12, Color.TRANSPARENT, 0))
	toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_label.modulate.a = 0.0
	toast_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast_label.position = Vector2(0, 24)
	_toast_canvas.add_child(toast_label)
	resized.connect(_layout_pause_rails)
	call_deferred("_animate_shell_in")


func _animate_shell_in() -> void:
	if not is_instance_valid(stage_frame) or RuntimeQuality.effects_scale <= 0.05:
		return
	stage_frame.pivot_offset = Vector2(stage_frame.size.x * 0.5, stage_frame.size.y * 0.5)
	stage_frame.modulate.a = 0.0
	stage_frame.scale = Vector2(0.988, 0.988)
	var animation := MotionKit.tween(stage_frame)
	animation.set_parallel(true)
	animation.tween_property(stage_frame, "modulate:a", 1.0, MotionKit.PAGE_FADE)
	animation.tween_property(stage_frame, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _build_game_identity() -> void:
	game_identity = PanelContainer.new()
	game_identity.name = "GameIdentity"
	game_identity.custom_minimum_size.y = 50
	game_identity.visible = not _arcade_theme
	game_identity.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var identity_style := PlaygroundUI.style(
		PlaygroundUI.mix(accent, Color.WHITE, 0.88),
		16,
		Color(accent, 0.34),
		1,
		2,
		Color(0.08, 0.05, 0.03, 0.05)
	)
	identity_style.content_margin_left = 12
	identity_style.content_margin_right = 14
	identity_style.content_margin_top = 5
	identity_style.content_margin_bottom = 5
	game_identity.add_theme_stylebox_override("panel", identity_style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game_identity.add_child(row)
	var color_rail := ColorRect.new()
	color_rail.color = accent
	color_rail.custom_minimum_size = Vector2(6, 32)
	color_rail.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	color_rail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(color_rail)
	var icon_token := "practice" if str(game_meta.get("group", "games")) == "practice" else "game"
	row.add_child(ArtLibrary.semantic_picture(icon_token, "ui", Vector2(28, 28)))
	game_identity_title = PlaygroundUI.label(
		str(game_meta.get("title", "小游戏")),
		19,
		PlaygroundUI.INK_DARK,
		700,
		false
	)
	game_identity_title.custom_minimum_size = Vector2(250, 28)
	game_identity_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	game_identity_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	game_identity_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(game_identity_title)
	var mode_name := str(ContentDB.mode(game_id, mode_id).get("name", "开始游戏"))
	var seat_label := "单人" if players.size() == 1 else "双人"
	game_identity_detail = PlaygroundUI.label(
		"%s · %s" % [mode_name, seat_label],
		13,
		PlaygroundUI.INK_SOFT,
		600,
		false
	)
	game_identity_detail.custom_minimum_size = Vector2(160, 24)
	game_identity_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	game_identity_detail.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	game_identity_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(game_identity_detail)
	if GameTuning.supports(game_id):
		var difficulty_chip := PlaygroundUI.chip(GameTuning.label(difficulty), accent)
		difficulty_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(difficulty_chip)


func _build_pause_rails() -> void:
	_left_pause_rail = _make_pause_rail(-1)
	_right_pause_rail = _make_pause_rail(1)
	overlay_root.add_child(_left_pause_rail)
	overlay_root.add_child(_right_pause_rail)
	call_deferred("_layout_pause_rails")


func _make_pause_rail(side: int) -> PanelContainer:
	var rail := PanelContainer.new()
	rail.name = "LeftPauseRail" if side < 0 else "RightPauseRail"
	rail.mouse_filter = Control.MOUSE_FILTER_STOP
	rail.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	rail.focus_mode = Control.FOCUS_NONE
	rail.set_meta("pause_side", side)
	var illustrated := _arcade_theme
	var rail_color := ArcadeArt.surface(accent, 0.28) if illustrated else Color(1, 1, 1, 0.24)
	if game_id == "fruit_slice":
		rail_color = Color(accent.lightened(0.86), 0.82)
	var paper := PlaygroundUI.style(rail_color, 12 if illustrated else 24, Color(accent, 0.38 if illustrated else 0.22), 1)
	paper.content_margin_left = 0
	paper.content_margin_right = 0
	paper.content_margin_top = 0
	paper.content_margin_bottom = 0
	rail.add_theme_stylebox_override("panel", paper)
	var fold := VBoxContainer.new()
	fold.alignment = BoxContainer.ALIGNMENT_CENTER
	fold.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fold.add_theme_constant_override("separation", 6)
	var pause_icon := ArtLibrary.semantic_picture("pause", "ui", Vector2(34, 34))
	pause_icon.modulate = Color(1, 1, 1, 0.72)
	fold.add_child(pause_icon)
	if not illustrated:
		for index in 3:
			var dot := ColorRect.new()
			dot.color = Color(accent, 0.55)
			dot.custom_minimum_size = Vector2(5, 5)
			dot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			fold.add_child(dot)
	rail.add_child(fold)
	rail.gui_input.connect(_on_pause_rail_input.bind(side))
	rail.mouse_entered.connect(func():
		rail.modulate = Color(1.05, 1.05, 1.05, 1.0)
	)
	rail.mouse_exited.connect(func():
		rail.modulate = Color.WHITE
		_rail_press.erase(side)
	)
	return rail


func _layout_pause_rails() -> void:
	if not is_instance_valid(_left_pause_rail) or not is_instance_valid(_right_pause_rail):
		return
	var viewport := get_viewport_rect().size
	var safe := PlaygroundUI.safe_insets(viewport)
	var left_offset := float(safe.get("left", 0.0)) + SYSTEM_GESTURE_GUARD
	var right_offset := float(safe.get("right", 0.0)) + SYSTEM_GESTURE_GUARD
	var top := maxf(float(safe.get("top", 0.0)) + 34.0, viewport.y * 0.08)
	var bottom := minf(viewport.y - float(safe.get("bottom", 0.0)) - 34.0, viewport.y * 0.92)
	_left_pause_rail.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_left_pause_rail.position = Vector2(left_offset, top)
	_left_pause_rail.size = Vector2(RAIL_WIDTH, bottom - top)
	_right_pause_rail.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_right_pause_rail.position = Vector2(viewport.x - right_offset - RAIL_WIDTH, top)
	_right_pause_rail.size = Vector2(RAIL_WIDTH, bottom - top)
	var rails_visible := immersive and not paused and _modal_stack.is_empty()
	if is_instance_valid(_visible_pause_button):
		_visible_pause_button.visible = rails_visible
	_left_pause_rail.visible = rails_visible
	_right_pause_rail.visible = rails_visible


func _on_pause_rail_input(event: InputEvent, side: int) -> void:
	if paused or not _modal_stack.is_empty():
		_rail_press.erase(side)
		return
	get_viewport().set_input_as_handled()
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		if event.pressed:
			_rail_press[side] = {"start": event.position, "last": event.position}
		else:
			_finish_rail_tap(side, event.position)
	elif event is InputEventScreenDrag:
		_last_touch_msec = Time.get_ticks_msec()
		if _rail_press.has(side):
			var press: Dictionary = _rail_press[side]
			press["last"] = event.position
			var start: Vector2 = press.get("start", event.position)
			if start.distance_to(event.position) > RAIL_TAP_SLOP:
				_rail_press.erase(side)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		if event.pressed:
			_rail_press[side] = {"start": event.position, "last": event.position}
		else:
			_finish_rail_tap(side, event.position)
	elif event is InputEventMouseMotion and _rail_press.has(side):
		var press: Dictionary = _rail_press[side]
		press["last"] = event.position
		var start: Vector2 = press.get("start", event.position)
		if start.distance_to(event.position) > RAIL_TAP_SLOP:
			_rail_press.erase(side)


func _finish_rail_tap(side: int, position: Vector2) -> void:
	if not _rail_press.has(side):
		return
	var press: Dictionary = _rail_press[side]
	_rail_press.erase(side)
	var start: Vector2 = press.get("start", position)
	if start.distance_to(position) > RAIL_TAP_SLOP:
		return
	_interaction_seat = 0 if side < 0 else 1
	toggle_pause(true)


func _show_initial_resume_pause() -> void:
	if not paused and _modal_stack.is_empty():
		toggle_pause(true)


func face_to_face() -> bool:
	return TabletopLayout.enabled(game_id, players, mode_id)


func is_input_blocked() -> bool:
	return paused or not _modal_stack.is_empty()


func _current_seat() -> int:
	if not face_to_face():
		return 0
	var rules: Variant = get("engine")
	return clampi(int(rules.state.get("turn", 0)), 0, 1) if rules != null else 0


func _overlay_angle() -> float:
	return TabletopLayout.facing_angle(_interaction_seat if _interaction_seat >= 0 else _current_seat(), face_to_face())


func show_game_rules() -> void:
	show_help()


func _on_immersive_changed(_value: bool) -> void:
	pass


func _clear_overlay_seat_if_idle() -> void:
	if _modal_stack.is_empty():
		_interaction_seat = -1


func _player_pill(player: Dictionary, first: bool) -> Control:
	var tint := PlaygroundUI.color(str(player.get("color", "#d56c29")))
	var pill := PlaygroundUI.panel(PlaygroundUI.mix(tint, Color.WHITE, 0.88), 18, PlaygroundUI.mix(tint, Color.WHITE, 0.3), 2)
	pill.custom_minimum_size = Vector2(145, 58)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	pill.add_child(row)
	var seat_badge := PlaygroundUI.label("1" if first else "2", 18, tint, 700)
	seat_badge.custom_minimum_size = Vector2(34, 34)
	seat_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seat_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(seat_badge)
	var text := VBoxContainer.new()
	text.add_theme_constant_override("separation", 0)
	text.add_child(PlaygroundUI.label(str(player.get("name", "玩家一" if first else "玩家二")), 16, PlaygroundUI.INK, 700))
	text.add_child(PlaygroundUI.label("先手" if first else "后手", 11, PlaygroundUI.INK_SOFT))
	row.add_child(text)
	return pill


func set_content(node: Control) -> void:
	PlaygroundUI.clear(content_root)
	set_stage_status("")
	set_game_tools(null)
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_root.add_child(node)
	if RuntimeQuality.effects_scale <= 0.05:
		return
	node.modulate.a = 0.0
	node.scale = Vector2(0.985, 0.985)
	call_deferred("_animate_content_in", node)


func _animate_content_in(node: Control) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree():
		return
	node.pivot_offset = node.size * 0.5
	var animation := MotionKit.tween(node)
	animation.set_parallel(true)
	animation.tween_property(node, "modulate:a", 1.0, MotionKit.PAGE_FADE)
	animation.tween_property(node, "scale", Vector2.ONE, MotionKit.PAGE_FADE).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func set_stage_status(text: String) -> void:
	if not is_instance_valid(stage_status) or not is_instance_valid(stage_status_label):
		return
	var normalized := text.strip_edges()
	var changed := normalized != _last_status_text
	_last_status_text = normalized
	stage_status_label.text = normalized
	stage_status.visible = not stage_status_label.text.is_empty()
	if changed and not normalized.is_empty() and RuntimeQuality.effects_scale > 0.05 and not _arcade_theme:
		MotionKit.kill_owner(stage_status)
		stage_status.pivot_offset = stage_status.size * 0.5
		stage_status.modulate = Color(1.08, 1.08, 1.08, 0.82)
		stage_status.scale = Vector2(0.985, 0.92)
		var pulse := MotionKit.tween(stage_status)
		pulse.set_parallel(true)
		pulse.tween_property(stage_status, "modulate", Color.WHITE, MotionKit.PRESS_UP)
		pulse.tween_property(stage_status, "scale", Vector2.ONE, MotionKit.PRESS_UP).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func set_game_tools(node: Control) -> void:
	if not is_instance_valid(tools_root) or not is_instance_valid(tools_dock):
		return
	PlaygroundUI.clear(tools_root)
	if node == null:
		tools_dock.hide()
		return
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tools_root.add_child(node)
	tools_dock.show()
	call_deferred("_animate_tools_dock_in")


func _animate_tools_dock_in() -> void:
	if not is_instance_valid(tools_dock) or not tools_dock.visible or RuntimeQuality.effects_scale <= 0.05:
		return
	MotionKit.kill_owner(tools_dock)
	tools_dock.pivot_offset = Vector2(tools_dock.size.x * 0.5, tools_dock.size.y)
	tools_dock.modulate.a = 0.0
	tools_dock.scale = Vector2(0.985, 0.9)
	var animation := MotionKit.tween(tools_dock)
	animation.set_parallel(true)
	animation.tween_property(tools_dock, "modulate:a", 1.0, MotionKit.PAGE_FADE)
	animation.tween_property(tools_dock, "scale", Vector2.ONE, MotionKit.PAGE_FADE).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## 共享庆祝层：游戏层完成关键目标时调用，保持各游戏配色但有统一完成反馈。
func celebrate_stage(message: String = "", tint: Color = Color.TRANSPARENT) -> void:
	if RuntimeQuality.effects_scale > 0.05 and is_instance_valid(overlay_root):
		var confetti := CelebrationFx.new()
		confetti.tint = accent if tint.a <= 0.0 else tint
		confetti.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		overlay_root.add_child(confetti)
	if not message.strip_edges().is_empty():
		show_toast(message, 1.8)


## 规则完成后先给 Field 留出命中/过关反馈时间，再打开实色结算层。
func defer_result_dialog(action: Callable, delay: float = 0.55) -> void:
	if _result_dialog_pending or not action.is_valid():
		return
	_result_dialog_pending = true
	var animation := MotionKit.tween(self)
	animation.tween_interval(maxf(0.12, delay))
	animation.tween_callback(func():
		_result_dialog_pending = false
		if is_inside_tree():
			action.call()
	)


func show_help() -> void:
	if not paused:
		_open_pause_tools()
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 14)
	var guide := ContentDB.guide(game_id)
	var icons := ["play", "next", "check", "hint"]
	for index in guide.size():
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 14)
		var image := ArtLibrary.semantic_picture(str(icons[mini(index, icons.size() - 1)]), "ui", Vector2(44, 44))
		line.add_child(image)
		var text := PlaygroundUI.label(str(guide[index]), 20, PlaygroundUI.INK if index < 3 else PlaygroundUI.INK_SOFT, 600 if index < 3 else 500, true)
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(text)
		content.add_child(line)
	var spoken_guide := PackedStringArray()
	for line in guide:
		spoken_guide.append(str(line))
	var spoken := "%s玩法。%s" % [
		str(game_meta.get("title", "小游戏")),
		" ".join(spoken_guide),
	]
	Speech.speak(spoken, "game-help")
	var extra := HBoxContainer.new()
	extra.add_theme_constant_override("separation", 10)
	extra.add_child(PlaygroundUI.semantic_icon_button("play", "三步小课堂", accent, func(): _close_top_modal(); begin_lesson(true), "soft"))
	if has_method("_show_rules"):
		extra.add_child(PlaygroundUI.semantic_icon_button("rules", "更多规则", accent, func(): _close_top_modal(); call("_show_rules"), "soft"))
	content.add_child(PlaygroundUI.separator(PlaygroundUI.TOOL_LINE))
	content.add_child(extra)
	var actions := [
		{"text": "再读一遍", "icon": "repeat", "kind": "soft", "callback": func(): Speech.repeat()},
		{"text": "知道了", "icon": "check", "kind": "primary", "callback": func(): _close_top_modal()},
	]
	open_modal("怎么玩", content, actions, "小玩家指南")


func toggle_pause(force: Variant = null) -> void:
	var target := not paused if force == null else bool(force)
	if target:
		if paused:
			return
		_open_pause_tools()
	else:
		if not paused:
			return
		_close_pause_tools()


func _open_pause_tools() -> void:
	if paused:
		return
	_pause_origin_seat = _interaction_seat
	if _pause_origin_seat < 0 and _last_actor_seat >= 0:
		_pause_origin_seat = _last_actor_seat
	if _pause_origin_seat < 0:
		_pause_origin_seat = _current_seat()
	_interaction_seat = _pause_origin_seat
	checkpoint("暂停游戏")
	lesson_action("pause")
	paused = true
	Speech.stop()
	AudioFX.stop_all()
	_rail_press.clear()
	MotionKit.set_paused_tree(self, true)
	pause_changed.emit(true)
	AudioFX.play("pause")
	var summary_text := PlaygroundUI.label(
		"%s · %s" % [
			str(game_meta.get("title", "小游戏")),
			str(ContentDB.mode(game_id, mode_id).get("name", "正在玩")),
		],
		20,
		PlaygroundUI.INK,
		600,
		true
	)
	summary_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var pause_status := "本局不会跨启动保留"
	var primary_action := {
		"text": "接着读" if game_id == "stories" else "继续游戏",
		"icon": "play",
		"kind": "primary",
		"callback": func(): _close_top_modal(),
	}
	var tool_actions := [
		{"text": "怎么玩", "icon": "rules", "kind": "soft", "callback": func(): show_help()},
		{"text": "声音与朗读", "icon": "sound", "kind": "soft", "callback": func(): _show_settings()},
		{"text": "重开本局", "icon": "restart", "kind": "danger", "callback": func(): _confirm_restart()},
		{"text": "回游戏大厅", "icon": "home", "kind": "soft", "callback": func(): _confirm_exit()},
	]
	_pause_root_layer = open_modal("暂停一下", summary_text, [], pause_status, false, {
		"layout": "pause",
		"primary_action": primary_action,
		"tool_actions": tool_actions,
		"extra_actions": _extra_pause_actions(),
		"width": 800.0,
		"size": "L",
		"fit_content": true,
	})
	_pause_root_layer.set_meta("pause_root", true)
	_pause_root_layer.set_meta("pause_seat", _pause_origin_seat)
	_layout_pause_rails()


func _extra_pause_actions() -> Array:
	return []


func _close_pause_tools() -> void:
	if not is_instance_valid(_pause_root_layer):
		_resume_after_pause()
		return
	var manager := _dialog_manager()
	if manager != null and manager.owns_layer(_pause_root_layer):
		while manager.has_open_dialog() and manager.top_layer() != _pause_root_layer:
			manager.close_top()
		manager.close_layer(_pause_root_layer)
		return
	_close_top_modal()


func _resume_after_pause() -> void:
	if not paused:
		return
	paused = false
	_suppress_resume_on_close = false
	_pause_root_layer = null
	_pause_origin_seat = -1
	_interaction_seat = -1
	_resume_on_start = false
	checkpoint("继续游戏")
	MotionKit.set_paused_tree(self, false)
	pause_changed.emit(false)
	AudioFX.play("tap")
	_layout_pause_rails()


func _show_settings() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	var settings := SaveStore.settings()
	if GameTuning.supports(game_id):
		box.add_child(PlaygroundUI.label("本局难度", 17, PlaygroundUI.INK, 700))
		var difficulty_row := HFlowContainer.new()
		difficulty_row.add_theme_constant_override("h_separation", 8)
		difficulty_row.add_theme_constant_override("v_separation", 8)
		var difficulty_group := ButtonGroup.new()
		for value in ["easy", "normal", "challenge"]:
			var choice := PlaygroundUI.choice_button(
				GameTuning.label(value),
				accent,
				difficulty_group,
				value,
				value == difficulty,
				Vector2(112, 52),
				17
			)
			choice.pressed.connect(_change_difficulty.bind(value))
			difficulty_row.add_child(choice)
		box.add_child(difficulty_row)
		box.add_child(PlaygroundUI.label("换难度会重新开始这一局，并记住该游戏的选择。", 14, PlaygroundUI.INK_SOFT, 500, true))
		box.add_child(PlaygroundUI.separator())
	var buttons := [
		{"icon": "sound", "label": "音效", "key": "soundOn"},
		{"icon": "music", "label": "音乐", "key": "musicOn"},
		{"icon": "speech", "label": "中文朗读", "key": "speechOn"},
		{"icon": "haptics", "label": "触感", "key": "hapticsOn"},
	]
	var toggle_grid := GridContainer.new()
	toggle_grid.columns = 2
	toggle_grid.add_theme_constant_override("h_separation", 8)
	toggle_grid.add_theme_constant_override("v_separation", 8)
	for entry in buttons:
		var key := str(entry["key"])
		var button := PlaygroundUI.semantic_icon_button(str(entry["icon"]), "%s：%s" % [str(entry["label"]), "开" if bool(settings.get(key, true)) else "关"], accent, Callable(), "soft")
		var toggle := func():
			var value := not bool(SaveStore.settings().get(key, true))
			SaveStore.set_setting(key, value)
			button.text = "%s：%s" % [str(entry["label"]), "开" if value else "关"]
			AudioFX.refresh_settings()
			Speech.stop()
		button.pressed.connect(toggle)
		button.custom_minimum_size = Vector2(0, 54)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		toggle_grid.add_child(button)
	box.add_child(toggle_grid)
	box.add_child(volume_controls(accent))
	open_modal("游戏设置", box, [
		{"text": "回到暂停", "icon": "back", "kind": "primary", "callback": func(): _close_top_modal()},
	], "开关会立即生效")


func _change_difficulty(value: String) -> void:
	var normalized := GameTuning.normalize(value)
	if normalized == "auto" or normalized == difficulty:
		return
	var tint := accent
	var body := PlaygroundUI.label(
		"切换到“%s”会结束当前局面并重新开始。声音、朗读和大厅排序不会改变。" % GameTuning.label(normalized),
		18,
		PlaygroundUI.INK_SOFT,
		500,
		true
	)
	open_modal("重新开始这一局？", body, [
		{"text": "继续当前难度", "icon": "back", "kind": "soft", "callback": func(): _close_top_modal()},
		{"text": "换难度重开", "icon": "restart", "kind": "primary", "callback": func(): _apply_difficulty_and_restart(normalized)},
	], "难度", true, {"accent": tint})


func _apply_difficulty_and_restart(normalized: String) -> void:
	SaveStore.set_difficulty(game_id, str(players[0].get("id", "seat_1")), normalized)
	difficulty_pref = normalized
	difficulty = normalized
	_suppress_resume_on_close = true
	_close_all_game_dialogs()
	paused = false
	_pause_root_layer = null
	MotionKit.set_paused_tree(self, false)
	pause_changed.emit(false)
	restart_requested.emit()


static func volume_controls(tint: Color) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	var settings := SaveStore.settings()
	for entry in [["音效音量", "sfxVolume", "set_sfx_volume"], ["音乐音量", "musicVolume", "set_music_volume"], ["朗读音量", "speechVolume", "set_speech_volume"]]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var value := clampf(float(settings.get(entry[1], 1.0)), 0.0, 1.0)
		var caption := PlaygroundUI.label("%s %s%%" % [entry[0], roundi(value * 100.0)], 16, tint, 700)
		caption.custom_minimum_size.x = 160
		row.add_child(caption)
		var slider := HSlider.new()
		slider.min_value = 0.0
		slider.max_value = 1.0
		slider.step = 0.01
		slider.value = value
		slider.custom_minimum_size = Vector2(120, 48)
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var slider_theme := PlaygroundUI.slider_style(tint)
		slider.add_theme_stylebox_override("slider", slider_theme.track)
		slider.add_theme_stylebox_override("grabber_area", slider_theme.fill)
		slider.add_theme_stylebox_override("grabber_area_highlight", slider_theme.fill)
		slider.add_theme_icon_override("grabber", _slider_grabber_icon(slider_theme.grabber))
		slider.add_theme_icon_override("grabber_highlight", _slider_grabber_icon(slider_theme.grabber))
		slider.value_changed.connect(func(volume: float):
			caption.text = "%s %s%%" % [entry[0], roundi(volume * 100.0)]
			SaveStore.set_setting(str(entry[1]), volume, false)
		)
		slider.drag_ended.connect(func(_changed: bool): SaveStore.flush())
		slider.focus_exited.connect(func(): SaveStore.flush())
		row.add_child(slider)
		box.add_child(row)
	return box


static func _slider_grabber_icon(box: StyleBoxFlat) -> ImageTexture:
	var size := 20
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color.TRANSPARENT)
	for y in size:
		for x in size:
			var dx := float(x) - (size - 1) * 0.5
			var dy := float(y) - (size - 1) * 0.5
			if dx * dx + dy * dy <= pow(float(size) * 0.5 - 1.0, 2.0):
				image.set_pixel(x, y, box.bg_color)
	for angle_index in 40:
		var angle := TAU * float(angle_index) / 40.0
		var radius := float(size) * 0.5 - 1.5
		var px := clampi(int(round((size - 1) * 0.5 + cos(angle) * radius)), 0, size - 1)
		var py := clampi(int(round((size - 1) * 0.5 + sin(angle) * radius)), 0, size - 1)
		image.set_pixel(px, py, box.border_color)
	return ImageTexture.create_from_image(image)


func _toggle_setting(key: String) -> void:
	SaveStore.set_setting(key, not bool(SaveStore.settings().get(key, true)))
	AudioFX.refresh_settings()
	Speech.stop()


func open_modal(
	title: String,
	content: Control,
	actions: Array,
	eyebrow: String = "",
	dismissible: bool = true,
	options: Dictionary = {}
) -> Control:
	# System tools stay upright even when the board is seated from its short edge.
	var angle := 0.0
	var manager := _dialog_manager()
	if manager != null:
		if not manager.dialog_closed.is_connected(_on_dialog_closed):
			manager.dialog_closed.connect(_on_dialog_closed)
		# 本地栈按关闭信号同步，不能根据全局栈顶猜测身份
		var opts := options.duplicate()
		opts["title"] = title
		opts["body"] = content
		opts["buttons"] = actions
		opts["eyebrow"] = eyebrow
		opts["dismissible"] = dismissible
		opts["accent"] = accent
		opts["arcade_game"] = game_id
		if not opts.has("size"):
			opts["size"] = "L"
		opts["facing_angle"] = 0.0
		var layer: Control = manager.show_dialog(opts)
		_modal_stack.append(layer)
		_layout_pause_rails()
		return layer
	return _open_modal_fallback(title, content, actions, eyebrow, dismissible, angle, options)


func _dialog_manager() -> DialogManager:
	var tree := get_tree()
	if tree == null:
		return null
	var hub := tree.get_first_node_in_group("main_hub")
	if hub == null:
		return null
	return hub.get("dialogs")


func _open_modal_fallback(
	title: String,
	content: Control,
	actions: Array,
	eyebrow: String = "",
	dismissible: bool = true,
	angle: float = 0.0,
	options: Dictionary = {}
) -> Control:
	var layer := Control.new()
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.z_index = 60
	layer.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.set_meta("dismissible",dismissible)
	var dim := ColorRect.new()
	dim.color = Color(0.12, 0.16, 0.13, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var canvas := Control.new()
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(canvas)
	var available := TabletopLayout.canvas_size(get_viewport_rect().size, angle)
	TabletopLayout.layout_canvas(canvas, get_viewport_rect().size, angle)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(center)
	var card_width := clampf(
		float(options.get("width", minf(800.0, available.x - maxf(32.0, available.x * 0.08)))),
		360.0,
		maxf(360.0, available.x - 32.0)
	)
	var panel_opts := options.duplicate()
	panel_opts["title"] = title
	panel_opts["body"] = content
	panel_opts["buttons"] = actions
	panel_opts["eyebrow"] = eyebrow
	panel_opts["dismissible"] = dismissible
	panel_opts["accent"] = accent
	panel_opts["arcade_game"] = game_id
	var panel := DialogPanel.build(
		panel_opts,
		available,
		card_width,
		func(): _close_top_modal()
	)
	var card: PanelContainer = panel.card
	card.modulate.a = 1.0
	card.scale = Vector2(0.97, 0.97)
	card.pivot_offset = Vector2(card.size.x * 0.5, 0)
	center.add_child(card)
	overlay_root.add_child(layer)
	_modal_stack.append(layer)
	_update_fallback_panel(panel, available, panel_opts)
	var animation := MotionKit.tween(self)
	animation.set_parallel(true)
	animation.tween_property(card, "scale", Vector2.ONE, MotionKit.MODAL_IN).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var controls := card.find_children("*", "Button", true, false).filter(
		func(control):
			var button := control as Button
			return button != null and button.focus_mode != Control.FOCUS_NONE and button.is_visible_in_tree() and not button.disabled
	)
	if not controls.is_empty():
		controls[0].call_deferred("grab_focus")
	return layer


func _update_fallback_panel(panel: Dictionary, available: Vector2, opts: Dictionary) -> void:
	if panel.get("body_scroll") is ScrollContainer and panel.get("body") is Control:
		DialogPanel.update_body_limit(panel.body_scroll, panel.body, available, opts)


func _close_top_modal() -> void:
	if _modal_stack.is_empty():
		return
	var layer: Control = _modal_stack.back()
	var manager := _dialog_manager()
	if manager != null and manager.owns_layer(layer):
		manager.close_layer(layer)
		return
	_modal_stack.erase(layer)
	if not is_instance_valid(layer):
		return
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MotionKit.fade_out_and_free(layer, self, MotionKit.MODAL_OUT)
	call_deferred("_clear_overlay_seat_if_idle")


func _on_dialog_closed(layer: Control) -> void:
	_modal_stack.erase(layer)
	Speech.stop_owner("game-help")
	if layer == _pause_root_layer:
		_pause_root_layer = null
		if paused and not _suppress_resume_on_close:
			_resume_after_pause()
	call_deferred("_clear_overlay_seat_if_idle")
	call_deferred("_layout_pause_rails")


func _exit_tree() -> void:
	var manager := _dialog_manager()
	if manager != null:
		for layer in _modal_stack.duplicate():
			if manager.owns_layer(layer):
				manager.close_layer(layer)
	_modal_stack.clear()


func _confirm_restart() -> void:
	var text := PlaygroundUI.label("这一局会从头开始，本局分数和关卡状态都会清空。", 18, PlaygroundUI.INK_SOFT, 500, true)
	var restart_action := func():
		_suppress_resume_on_close = true
		_close_all_game_dialogs()
		paused = false
		_pause_root_layer = null
		MotionKit.set_paused_tree(self, false)
		pause_changed.emit(false)
		restart_requested.emit()
	open_modal("重开本局？", text, [
		{"text": "继续这局", "icon": "back", "kind": "soft", "callback": func(): _close_top_modal()},
		{"text": "重新开始", "icon": "restart", "kind": "primary", "callback": restart_action},
	], "当前游戏")


func _confirm_exit() -> void:
	var text := PlaygroundUI.label("回大厅会结束这一局，下次进入从头开始。声音和大厅排序设置会保留。", 18, PlaygroundUI.INK_SOFT, 500, true)
	var back_action := func():
		Speech.stop()
		AudioFX.stop_music()
		_suppress_resume_on_close = true
		_close_all_game_dialogs()
		back_requested.emit()
	open_modal("回游戏大厅？", text, [
		{"text": "留在这里", "icon": "back", "kind": "soft", "callback": func(): _close_top_modal()},
		{"text": "回大厅", "icon": "home", "kind": "primary", "callback": back_action},
	], "本局即将结束")


func _close_all_game_dialogs() -> void:
	var manager := _dialog_manager()
	if manager != null:
		for layer in _modal_stack.duplicate():
			if manager.owns_layer(layer):
				manager.close_layer(layer)
	_modal_stack.clear()
	_pause_root_layer = null


func _handle_back() -> void:
	var manager := _dialog_manager()
	if manager != null and manager.has_open_dialog():
		var top := manager.top_layer()
		if top in _modal_stack:
			if bool(top.get_meta("pause_root", false)):
				_close_pause_tools()
			else:
				manager.close_layer(top, true)
		return
	if not _modal_stack.is_empty():
		var top: Control = _modal_stack.back()
		if bool(top.get_meta("dismissible", true)):
			_close_top_modal()
		return
	if paused:
		_close_pause_tools()
		return
	toggle_pause(true)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_handle_back()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		_handle_back()
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if paused or not _modal_stack.is_empty() or RuntimeQuality.effects_scale <= 0.05:
		return
	if event is InputEventScreenTouch and event.pressed and event.device != InputEvent.DEVICE_ID_EMULATION:
		_last_ripple_touch_msec = Time.get_ticks_msec()
		_spawn_touch_ripple(event.position)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if event.device != InputEvent.DEVICE_ID_EMULATION and Time.get_ticks_msec() - _last_ripple_touch_msec > 160:
			_spawn_touch_ripple(event.position)


func _spawn_touch_ripple(at: Vector2) -> void:
	if not is_instance_valid(_tap_fx_layer):
		return
	var ripple := TouchRipple.new()
	_tap_fx_layer.add_child(ripple)
	ripple.play(at, accent, self)


func show_toast(message: String, seconds: float = 2.4) -> void:
	if _toast_tween != null and is_instance_valid(_toast_tween):
		_toast_tween.kill()
	TabletopLayout.layout_canvas(_toast_canvas, get_viewport_rect().size, TabletopLayout.facing_angle(_current_seat(), face_to_face()))
	toast_label.text = message
	toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var toast_font_size := maxi(16, toast_label.get_theme_font_size("font_size"))
	var toast_available := maxf(220.0, _toast_canvas.size.x - 56.0)
	var one_line_width := PlaygroundUI.font().get_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, -1, toast_font_size).x + 42.0
	var toast_width := minf(toast_available, maxf(220.0, one_line_width))
	var line_count := maxi(1, ceili(maxf(1.0, one_line_width - 42.0) / maxf(80.0, toast_width - 32.0)))
	var toast_height := maxf(46.0, float(line_count) * float(toast_font_size) * 1.34 + 24.0)
	toast_label.custom_minimum_size = Vector2(toast_width, toast_height)
	toast_label.size = Vector2(toast_width, toast_height)
	toast_label.add_theme_stylebox_override(
		"normal",
		PlaygroundUI.style(Color(0.12, 0.15, 0.13, 0.96), 14, Color(accent, 0.72), 2, 3, Color(0, 0, 0, 0.16))
	)
	toast_label.pivot_offset = toast_label.size * 0.5
	var toast_y := 24.0
	if face_to_face():
		toast_y = _toast_canvas.size.y - toast_label.size.y - 24.0
	elif is_instance_valid(stage_frame):
		toast_y = stage_frame.position.y + (56.0 if is_instance_valid(stage_status) and stage_status.visible else 10.0)
	toast_label.position = Vector2((_toast_canvas.size.x - toast_label.size.x) * 0.5, toast_y)
	toast_label.scale = Vector2(0.94, 0.94)
	toast_label.modulate.a = 1.0
	_toast_tween = MotionKit.tween(self)
	_toast_tween.tween_property(toast_label, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_toast_tween.tween_interval(seconds)
	_toast_tween.tween_property(toast_label, "modulate:a", 0.0, 0.25)


func add_saved_meta(_note: String, _resume: bool = true) -> void:
	pass


func guard_level_switch(target_level: int, start_action: Callable, resume_action: Callable = Callable()) -> void:
	var rules: Variant = get("engine")
	if rules == null or not rules.get("state") is Dictionary:
		start_action.call()
		return
	var current_state: Dictionary = rules.get("state")
	var phase := str(current_state.get("phase", ""))
	if not phase in ["playing", "question", "feedback", "pay", "basket", "scene", "program", "running", "retry"]:
		start_action.call()
		return
	var active_level := int(current_state.get("levelId", level_id))
	if active_level == target_level:
		if resume_action.is_valid():
			resume_action.call()
		return
	var body := PlaygroundUI.label(
		"第 %s 关还没完成。现在换关会结束当前关卡状态，新关卡会从头开始。" % active_level,
		19,
		PlaygroundUI.INK_SOFT,
		500,
		true
	)
	open_modal("这一关还没完成", body, [
		{"text": "继续本关", "icon": "play", "kind": "primary", "callback": func(): _close_top_modal()},
		{"text": "换一关", "icon": "next", "kind": "soft", "callback": func(): _close_top_modal(); start_action.call()},
	], "切换关卡")


func checkpoint(_note: String = "") -> void:
	pass


func _process(delta: float) -> void:
	pass


func _notification(what: int) -> void:
	if is_inside_tree() and content_root != null and what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		checkpoint("切后台暂停")
		Speech.stop()
		AudioFX.stop_all()
		if not paused:
			call_deferred("toggle_pause", true)


func level_map(on_chosen: Callable) -> Control:
	var entries: Array = []
	var rules: Variant = get("engine")
	var state_value: Variant = rules.get("state") if rules != null else {}
	var state: Dictionary = state_value if state_value is Dictionary else {}
	var active_level := -1
	if str(state.get("phase", "")) in ["playing", "question", "feedback", "pending"]:
		active_level = int(state.get("levelId", level_id))
	for entry in ContentDB.chapters.get(game_id, []):
		var number := int(entry.id)
		var chapter := ContentDB.level(game_id, number)
		var persistent := game_id == "math" and mode_id == "adventure"
		entries.append({
			"id": number,
			"title": str(chapter.get("title", entry.get("title", ""))),
			"subtitle": str(chapter.get("skill", "")),
			"locked": persistent and not SaveStore.level_available(game_id, number, mode_id),
			"rating": SaveStore.level_rating(game_id, number, mode_id) if persistent else 0,
			"in_progress": number == active_level,
		})
	var browser := GameBrowser.new()
	browser.configure(entries, {
		"game_id": game_id,
		"accent": accent,
		"title": "选择关卡",
		"subtitle": "完成一条航线，下一条就会亮起" if game_id == "math" else "选择想挑战的关卡",
	})
	browser.entry_selected.connect(func(number: Variant): on_chosen.call(int(number)))
	return browser


func begin_lesson(force: bool = false) -> void:
	if players.is_empty():
		return
	if not force:
		return
	if not paused:
		_open_pause_tools()
	lesson_step = 0
	var icon_names: Array[String] = []
	if game_id in ["math","pinyin","patterns","animals","workbook"]:
		lesson_actions = ["listen","answer","next"]
		lesson_texts = ["点听题，听听这一题在问什么。","点一个答案，看看正确答案与讲解。","读完讲解，再点下面的下一题。"]
		icon_names = ["listen","next","check"]
	elif game_id == "military":
		lesson_actions = ["select","move","pause"]
		lesson_texts = ["双方棋子全部明示，红方先走。","点自己的棋子，再点亮起的位置移动。","两边都会显示可攻击结果，战斗后仍会留在棋盘上。"]
		icon_names = ["game","next","hint"]
	elif game_id == "sudoku":
		lesson_actions = ["select","move","pause"]
		lesson_texts = ["先点一个空格。","再点右边的数字。","每行每列和小宫都不能重复，重复处会一起圈出。"]
		icon_names = ["next","erase","hint"]
	elif game_id == "chess":
		lesson_actions = ["select","move","pause"]
		lesson_texts = ["红方先走，点自己的棋子。","按住目标先预览，松手确认，滑开取消。","马腿、象眼、炮架等阻挡原因会留在棋盘上。"]
		icon_names = ["game","next","hint"]
	elif game_id in ["jungle","gomoku"]:
		lesson_actions = ["select","move","pause"]
		lesson_texts = ["点一枚自己的棋子；五子棋请按住空交叉点。","按住目标先预览，松手确认，滑开取消。","轻点两侧纸边，打开暂停和规则。"]
		icon_names = ["game","next","pause"]
	elif game_id == "memory":
		lesson_actions = ["flip","pair","pause"]
		lesson_texts = ["点一张卡，把它翻过来。","再翻一张，记住两张图案的位置。","点暂停，回来还会停在这一局。"]
		icon_names = ["game","search","pause"]
	elif game_id == "poetry":
		lesson_actions = ["draw","evaluate","next"]
		lesson_texts = ["请家长拿好平板，点抽一首。","让孩子背对屏幕，背完后选择背对了或再复习。","原诗会留下，点下一首才继续。"]
		icon_names = ["poem","speech","next"]
	elif game_id == "stories":
		lesson_actions = ["open_story","listen","pause"]
		lesson_texts = ["选一个故事，翻开故事书。","点系统朗读开始听；没有点播放时不会自动开口。","轻点两侧纸边暂停，回来会从当前段落接着读。"]
		icon_names = ["story","speech","pause"]
	else:
		lesson_actions = ["roll","answer","pause"]
		lesson_texts = ["点掷骰子，看看角色走到哪里。","遇到题目慢慢答，讲解会留下。","试试暂停，回来继续本次冒险。"]
		icon_names = ["game","next","pause"]
	_lesson_icons = icon_names
	_show_lesson_page(0)


func _show_lesson_page(index: int) -> void:
	if lesson_texts.is_empty():
		return
	var page := clampi(index, 0, lesson_texts.size() - 1)
	Speech.stop()
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	var icon_name := str(_lesson_icons[page]) if page < _lesson_icons.size() else "game"
	var icon := ArtLibrary.semantic_picture(icon_name, "ui", Vector2(72, 72))
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	body.add_child(icon)
	var step_label := PlaygroundUI.label("第 %s 步 · 共 %s 步" % [page + 1, lesson_texts.size()], 16, accent, 700)
	step_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(step_label)
	var copy := PlaygroundUI.label(str(lesson_texts[page]), 24, PlaygroundUI.INK, 600, true)
	copy.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	copy.custom_minimum_size.y = 76
	body.add_child(copy)
	var dots := HBoxContainer.new()
	dots.alignment = BoxContainer.ALIGNMENT_CENTER
	dots.add_theme_constant_override("separation", 8)
	for dot_index in lesson_texts.size():
		var dot := PanelContainer.new()
		var dot_color := accent if dot_index == page else PlaygroundUI.mix(accent, Color.WHITE, 0.72)
		dot.add_theme_stylebox_override("panel", PlaygroundUI.style(dot_color, 999, accent if dot_index == page else PlaygroundUI.TOOL_LINE, 1))
		dot.custom_minimum_size = Vector2(10 if dot_index != page else 24, 10)
		dots.add_child(dot)
	body.add_child(dots)
	Speech.speak(str(lesson_texts[page]), "game-help")
	var actions: Array = []
	if page > 0:
		actions.append({
			"text": "上一步",
			"icon": "back",
			"kind": "soft",
			"callback": func(): _close_top_modal(); call_deferred("_show_lesson_page", page - 1),
		})
	if page < lesson_texts.size() - 1:
		actions.append({
			"text": "下一步",
			"icon": "next",
			"kind": "primary",
			"callback": func(): _close_top_modal(); call_deferred("_show_lesson_page", page + 1),
		})
	else:
		actions.append({
			"text": "开始试玩",
			"icon": "play",
			"kind": "primary",
			"callback": _finish_lesson_and_resume,
		})
	open_modal("三步小课堂", body, actions, "跟着小纸片一步一步来")


func _finish_lesson_and_resume() -> void:
	_finish_lesson()
	_close_top_modal()
	call_deferred("_close_pause_tools")


func lesson_action(action: String) -> void:
	# 小课堂现在是一次展示三步说明，不再根据真实操作假装推进状态。
	pass


func _show_lesson_step() -> void:
	lesson_banner.visible = not immersive
	lesson_label.text = "小课堂 %s/%s  ·  %s" % [lesson_step+1,lesson_actions.size(),lesson_texts[lesson_step]]
	Speech.speak(str(lesson_texts[lesson_step]))


func _finish_lesson() -> void:
	lesson_visible = false
	lesson_banner.hide()
