class_name LobbyGameCard
extends PanelContainer

signal launch_requested(game_id: String)
signal help_requested(game_id: String)
signal move_requested(game_id: String, direction: int)
signal sort_drag_started(game_id: String, global_pos: Vector2)
signal sort_drag_moved(game_id: String, global_pos: Vector2)
signal sort_drag_ended(game_id: String, global_pos: Vector2)

var game: Dictionary = {}
var game_id := ""
var accent := Color("#d56c29")
var soft := Color("#ffead3")
var sorting := false
var viewport_size := Vector2(1600, 1000)

var _recognizer: GestureRecognizer = null
var _cover: TextureRect = null
var _cover_fallback: Control = null
var _sort_dragging := false
var _pressed_visual := false
var _last_global := Vector2.ZERO
var _hover_bound := false


func configure(meta: Dictionary, _resume: bool, sort_mode: bool, current_viewport_size: Vector2 = Vector2(1600, 1000), _resume_entry: Dictionary = {}) -> void:
	game = meta
	game_id = str(meta.get("id", ""))
	accent = PlaygroundUI.color(str(meta.get("accent", "#d56c29")))
	soft = PlaygroundUI.color(str(meta.get("soft", "#ffead3")))
	sorting = sort_mode
	viewport_size = current_viewport_size
	_build(true)


# 排序开关切换：只重建卡片内部，封面走缓存，不动大厅树
func set_sorting(value: bool) -> void:
	if sorting == value:
		return
	sorting = value
	_build(false)


func set_viewport_size(value: Vector2) -> void:
	if viewport_size.is_equal_approx(value):
		return
	viewport_size = value
	_build(false)


# 排序落位/左右移动后的轻弹提示（只动 scale）
func pulse() -> void:
	_sync_pivot()
	MotionKit.kill_owner(self)
	modulate.a = 1.0
	var pop := MotionKit.tween(self)
	pop.tween_property(self, "scale", Vector2(1.045, 1.045), 0.09)
	pop.tween_property(self, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if sorting:
		pop.tween_callback(_start_breathe)


func _build(animate: bool = true) -> void:
	MotionKit.kill_owner(self)
	scale = Vector2.ONE
	modulate = Color.WHITE
	for child in get_children():
		remove_child(child)
		child.queue_free()
	# 手势识别器（tap / 长按 / 拖动仲裁），Node 类型不参与 Container 布局
	_recognizer = GestureRecognizer.new()
	_recognizer.name = "GestureRecognizer"
	add_child(_recognizer)
	_recognizer.tap.connect(_on_tap)
	_recognizer.long_press.connect(_on_long_press)
	_recognizer.drag_start.connect(_on_recognizer_drag_start)
	_recognizer.drag_move.connect(_on_recognizer_drag_move)
	_recognizer.drag_end.connect(_on_recognizer_drag_end)
	if not resized.is_connected(_sync_pivot):
		resized.connect(_sync_pivot)
	_sync_pivot()
	var metrics := PlaygroundUI.layout_metrics(viewport_size)
	var compact := bool(metrics.compact_cards)
	var columns := int(metrics.columns)
	var grid_margin := float(metrics.margin)
	var grid_gap := float(metrics.gap)
	var estimated_grid_width: float = viewport_size.x - grid_margin * 2.0 - 8.0 - grid_gap * float(columns - 1)
	var estimated_card_width: float = estimated_grid_width / float(columns)
	var cover_height: float = maxf(132.0, roundf(maxf(1.0, estimated_card_width - 32.0) * 9.0 / 16.0))
	var arcade_card := ArcadeArt.has_stage(game_id)
	var foreground := ArcadeArt.FOREGROUND if arcade_card else PlaygroundUI.on_accent(accent)
	var card_style := PlaygroundUI.style(
		ArcadeArt.surface(accent, 0.18) if arcade_card else accent,
		14 if arcade_card else 26,
		Color(accent, 0.72) if arcade_card else PlaygroundUI.mix(accent, Color.BLACK, 0.22),
		2,
		9,
		Color(0.10, 0.07, 0.04, 0.18)
	)
	card_style.content_margin_left = 0
	card_style.content_margin_right = 0
	card_style.content_margin_top = 0
	card_style.content_margin_bottom = 0
	add_theme_stylebox_override("panel", card_style)
	custom_minimum_size = Vector2(metrics.card_min_width, cover_height + (154 if compact else 164))
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	focus_mode = Control.FOCUS_ALL
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 0)
	add_child(column)
	var cover_wrap := PanelContainer.new()
	cover_wrap.custom_minimum_size.y = cover_height
	cover_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cover_wrap.clip_contents = true
	cover_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cover_style := PlaygroundUI.style(ArcadeArt.surface(accent, 0.10) if arcade_card else soft, 10 if arcade_card else 20, Color.TRANSPARENT)
	cover_style.corner_radius_bottom_left = 0
	cover_style.corner_radius_bottom_right = 0
	cover_style.content_margin_left = 0
	cover_style.content_margin_right = 0
	cover_style.content_margin_top = 0
	cover_style.content_margin_bottom = 0
	cover_wrap.add_theme_stylebox_override("panel", cover_style)
	var cover_canvas := Control.new()
	cover_canvas.mouse_filter = Control.MOUSE_FILTER_PASS
	cover_canvas.clip_contents = true
	cover_wrap.add_child(cover_canvas)
	_cover = TextureRect.new()
	_cover.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_cover.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_cover.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var illustrated_path := "res://assets/covers/%s.webp" % game_id
	var original_cover := LobbyCoverCache.texture(illustrated_path)
	if original_cover != null:
		_cover.texture = original_cover
	else:
		if ResourceLoader.exists(illustrated_path):
			var fallback_name := str(game.get("title", "小游戏"))
			_cover_fallback = ArtLibrary.semantic_picture(fallback_name, "cover", Vector2(240, 135))
			_cover_fallback.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			cover_canvas.add_child(_cover_fallback)
			LobbyCoverCache.request(illustrated_path, func(texture: Texture2D):
				if texture != null and is_instance_valid(_cover):
					_cover.texture = texture
					if is_instance_valid(_cover_fallback):
						_cover_fallback.hide()
			)
		else:
			var atlas_cover := ArtLibrary.cover_texture(game_id)
			if atlas_cover != null:
				_cover.texture = atlas_cover
			else:
				var fallback_name := str(game.get("title", "小游戏"))
				_cover_fallback = ArtLibrary.semantic_picture(fallback_name, "cover", Vector2(240, 135))
				_cover_fallback.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				cover_canvas.add_child(_cover_fallback)
	cover_canvas.add_child(_cover)
	var category := PlaygroundUI.chip(str(game.get("category", "小游戏")), accent)
	category.position = Vector2(14, 12)
	category.visible = not sorting
	_make_noninteractive(category)
	cover_canvas.add_child(category)
	column.add_child(cover_wrap)
	var help := PlaygroundUI.icon_asset_button("rules", accent, func(): help_requested.emit(game_id), "查看玩法")
	help.custom_minimum_size = Vector2(48, 48)
	help.size = Vector2(48, 48)
	help.tooltip_text = "查看玩法"
	help.visible = not sorting
	help.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE)
	help.position = Vector2(-56, 10)
	cover_canvas.add_child(help)
	var info_margin := MarginContainer.new()
	info_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_margin.add_theme_constant_override("margin_left", 15)
	info_margin.add_theme_constant_override("margin_right", 15)
	info_margin.add_theme_constant_override("margin_top", 10)
	info_margin.add_theme_constant_override("margin_bottom", 12)
	column.add_child(info_margin)
	var info := VBoxContainer.new()
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_theme_constant_override("separation", 4)
	info_margin.add_child(info)
	var title := PlaygroundUI.label(str(game.get("title", "小游戏")), 23 if compact else 26, foreground, 700, true)
	title.max_lines_visible = 1
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(title)
	var subtitle := PlaygroundUI.label(str(game.get("subtitle", "")), 13 if compact else 14, foreground, 500, true)
	subtitle.max_lines_visible = 1
	subtitle.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(subtitle)
	var stretch := Control.new()
	stretch.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stretch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(stretch)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	footer.clip_contents = true
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var metadata := PlaygroundUI.label(_metadata_text(), 12, foreground, 700)
	metadata.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	metadata.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	metadata.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_child(metadata)
	var start := PlaygroundUI.semantic_icon_button("play", "开始", accent, func(): launch_requested.emit(game_id), "primary" if arcade_card else "soft", 19)
	start.custom_minimum_size = Vector2(120, 46)
	start.disabled = sorting
	start.visible = not sorting
	footer.add_child(start)
	info.add_child(footer)
	if sorting:
		var grip := PlaygroundUI.chip("长按拖动", accent)
		grip.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE)
		grip.position = Vector2(-118, 12)
		_make_noninteractive(grip)
		add_child(grip)
		var controls := HBoxContainer.new()
		controls.set_anchors_preset(Control.PRESET_TOP_LEFT)
		controls.position = Vector2(10, 10)
		controls.add_theme_constant_override("separation", 4)
		var left := PlaygroundUI.semantic_icon_button("back", "前移", accent, func(): move_requested.emit(game_id, -1), "soft", 15)
		var right := PlaygroundUI.semantic_icon_button("next", "后移", accent, func(): move_requested.emit(game_id, 1), "soft", 15)
		left.custom_minimum_size = Vector2(82, 48)
		right.custom_minimum_size = Vector2(82, 48)
		controls.add_child(left)
		controls.add_child(right)
		add_child(controls)
		_start_breathe()
	_bind_hover_once()
	if animate:
		MotionKit.fade_in(self, self, MotionKit.CARD_IN, 0.0)


func _metadata_text() -> String:
	var option_count := 0
	var modes_value: Variant = game.get("modes", [])
	if modes_value is Array:
		for mode_value in modes_value:
			if not mode_value is Dictionary:
				continue
			var mode: Dictionary = mode_value
			var range_value: Variant = mode.get("player_range", [1, 1])
			if range_value is Array and range_value.size() >= 2:
				option_count += maxi(1, int(range_value[1]) - int(range_value[0]) + 1)
	var mode_text := "直接开始" if option_count <= 1 else "%s 种玩法" % option_count
	return "%s · %s" % [str(game.get("players", "1 人")), mode_text]


func _make_noninteractive(control: Control) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in control.find_children("*", "Control", true, false):
		var control_child := child as Control
		if control_child != null:
			control_child.mouse_filter = Control.MOUSE_FILTER_IGNORE


# 排序模式的呼吸摆动提示（仅 scale，交错相位避免整屏同步晃动）
func _start_breathe() -> void:
	if not sorting or not is_inside_tree():
		return
	_sync_pivot()
	var phase := float(absi(hash(game_id)) % 100) / 100.0 * 0.4
	var breathe := MotionKit.tween(self)
	breathe.set_loops()
	breathe.tween_interval(phase)
	breathe.tween_property(self, "scale", Vector2(1.015, 1.015), 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	breathe.tween_property(self, "scale", Vector2.ONE, 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _sync_pivot() -> void:
	pivot_offset = size * 0.5


func _bind_hover_once() -> void:
	if _hover_bound:
		return
	_hover_bound = true
	mouse_entered.connect(_on_hover_enter)
	mouse_exited.connect(_on_hover_exit)


func _on_hover_enter() -> void:
	if sorting or _sort_dragging or _pressed_visual:
		return
	MotionKit.kill_owner(self)
	MotionKit.tween(self).tween_property(self, "scale", Vector2(1.012, 1.012), 0.12)


func _on_hover_exit() -> void:
	if sorting or _sort_dragging:
		return # 排序态的呼吸动画自行管理 scale
	MotionKit.kill_owner(self)
	MotionKit.tween(self).tween_property(self, "scale", Vector2.ONE, 0.12)


# 手势仲裁入口：卡片抢占触点焦点，之后的拖动/松开先到本卡
# ——普通拖动不 accept，事件冒泡给上层 SmoothScrollContainer 滚动；
# ——排序模式长按 ≥0.45s 且位移 <16px 才进入排序拖拽，之后拖动由本卡 accept
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch and event.canceled:
		cancel_gesture()
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		# 触摸事件在 _gui_input 中本来就是视口全局坐标
		_last_global = event.position
	elif event is InputEventMouse:
		# 鼠标事件在 _gui_input 中已被转换为卡片本地坐标，换回全局
		_last_global = get_global_transform_with_canvas() * event.position
	var is_press: bool = (event is InputEventScreenTouch and event.pressed) \
		or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT)
	var is_release: bool = (event is InputEventScreenTouch and not event.pressed) \
		or (event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT)
	if is_press:
		_press_visual(true)
		accept_event()
	elif is_release:
		accept_event()
		if _sort_dragging:
			# 长按后未拖满 16px 时识别器不会发 drag_end，这里兜底收尾
			_sort_dragging = false
			sort_drag_ended.emit(game_id, _last_global)
		_recognizer.forward(event)
		_press_visual(false)
		return
	elif (event is InputEventScreenDrag or event is InputEventMouseMotion) and _sort_dragging:
		accept_event()
	_recognizer.forward(event)


func _press_visual(pressed: bool) -> void:
	if pressed == _pressed_visual:
		return
	_pressed_visual = pressed
	_sync_pivot()
	MotionKit.kill_owner(self)
	if pressed:
		SfxMap.play(&"tap")
		MotionKit.tween(self).tween_property(self, "scale", Vector2.ONE * 0.97, MotionKit.PRESS_DOWN)
	else:
		var back := MotionKit.tween(self)
		back.tween_property(self, "scale", Vector2.ONE, MotionKit.PRESS_UP).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		if sorting and not _sort_dragging:
			back.tween_callback(_start_breathe)


func _on_tap(_position: Vector2, _index: int) -> void:
	if sorting:
		return
	launch_requested.emit(game_id)


func _on_long_press(_position: Vector2, _index: int) -> void:
	if not sorting or _sort_dragging:
		return
	_sort_dragging = true
	_press_visual(false)
	sort_drag_started.emit(game_id, _last_global)


func _on_recognizer_drag_start(_position: Vector2, _index: int) -> void:
	if _sort_dragging:
		return
	# 位移超过阈值：判定为滚动，取消按压态，事件冒泡给滚动容器
	_press_visual(false)


func _on_recognizer_drag_move(_position: Vector2, _delta: Vector2, _index: int) -> void:
	if _sort_dragging:
		sort_drag_moved.emit(game_id, _last_global)


func _on_recognizer_drag_end(_position: Vector2, _index: int) -> void:
	if _sort_dragging:
		_sort_dragging = false
		sort_drag_ended.emit(game_id, _last_global)
	_press_visual(false)


func cancel_gesture() -> void:
	if is_instance_valid(_recognizer):
		_recognizer.cancel_all()
	_sort_dragging = false
	_press_visual(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_SCROLL_BEGIN or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		cancel_gesture()
