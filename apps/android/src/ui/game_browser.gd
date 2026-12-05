class_name GameBrowser
extends VBoxContainer

signal entry_selected(entry_id: Variant)

var accent := Color("#99644f")
var _entries: Array = []
var _cards: Array[Button] = []
var _grid: GridContainer
var _scroll: ScrollContainer
var _empty: Control
var _empty_label: Label
var _search: LineEdit
var _query := ""
var _options: Dictionary = {}
var _illustrated := false


func configure(entries: Array, options: Dictionary = {}) -> void:
	_entries = entries.duplicate(true)
	_options = options.duplicate(true)
	_query = ""
	accent = options.get("accent", accent)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	_build()


func _build() -> void:
	PlaygroundUI.clear(self)
	_cards.clear()
	var game_id := str(_options.get("game_id", ""))
	_illustrated = game_id.is_empty() or ArcadeArt.has_stage(game_id)
	var title := str(_options.get("title", "")).strip_edges()
	var subtitle := str(_options.get("subtitle", "")).strip_edges()
	if not title.is_empty() or not subtitle.is_empty() or not _entries.is_empty():
		var heading_panel := PanelContainer.new()
		heading_panel.custom_minimum_size.y = 76
		heading_panel.add_theme_stylebox_override("panel", PlaygroundUI.style(
				Color(0.025, 0.04, 0.05, 0.56) if _illustrated else PlaygroundUI.mix(accent, Color.WHITE, 0.90),
			18,
			Color(accent, 0.30),
			1,
			3,
			Color(0.08, 0.05, 0.03, 0.06)
		))
		var heading := HBoxContainer.new()
		heading.add_theme_constant_override("separation", 14)
		heading_panel.add_child(heading)
		var color_rail := ColorRect.new()
		color_rail.color = accent
		color_rail.custom_minimum_size = Vector2(6, 40)
		color_rail.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		heading.add_child(color_rail)
		if not title.is_empty():
			var title_label := PlaygroundUI.label(title, 25, ArcadeArt.FOREGROUND if _illustrated else PlaygroundUI.INK_DARK, 700, false)
			title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			heading.add_child(title_label)
		if not subtitle.is_empty():
			var subtitle_label := PlaygroundUI.label(subtitle, 14, ArcadeArt.MUTED if _illustrated else PlaygroundUI.INK_SOFT, 500, false)
			subtitle_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			heading.add_child(subtitle_label)
		heading.add_child(PlaygroundUI.chip("%s 关 · 全部开放" % _entries.size(), accent))
		add_child(heading_panel)
	if _entries.size() > 8:
		var search_row := HBoxContainer.new()
		search_row.add_theme_constant_override("separation", 8)
		_search = PlaygroundUI.text_field("搜索关卡或标题", _query, accent)
		_search.custom_minimum_size.y = 52
		_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_search.clear_button_enabled = true
		_search.text_changed.connect(func(value: String):
			_query = value
			_apply_filter()
		)
		search_row.add_child(_search)
		add_child(search_row)
	_scroll = SmoothScrollContainer.create() as ScrollContainer
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_grid = GridContainer.new()
	_grid.columns = 4
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 12)
	_grid.add_theme_constant_override("v_separation", 12)
	_scroll.add_child(_grid)
	add_child(_scroll)
	_empty = VBoxContainer.new()
	_empty.alignment = BoxContainer.ALIGNMENT_CENTER
	_empty.visible = false
	_empty_label = PlaygroundUI.label("没有找到这一页", 21, ArcadeArt.MUTED if _illustrated else PlaygroundUI.INK_SOFT, 600, true)
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.add_child(_empty_label)
	add_child(_empty)
	if not resized.is_connected(_apply_columns):
		resized.connect(_apply_columns)
	if not tree_entered.is_connected(_apply_columns):
		tree_entered.connect(_apply_columns)
	if is_inside_tree():
		_apply_columns()
	for entry in _entries:
		_add_entry(entry)
	_apply_filter()


func _apply_columns() -> void:
	if not is_inside_tree() or not is_instance_valid(_grid):
		return
	var width := size.x if size.x > 1.0 else get_viewport_rect().size.x
	_grid.columns = 2 if width < 980.0 else 3 if width < 1320.0 else 4


func _add_entry(entry: Dictionary) -> void:
	var number := int(entry.get("id", _cards.size() + 1))
	var in_progress := bool(entry.get("in_progress", false))
	var locked := bool(entry.get("locked", false))
	var rating := clampi(int(entry.get("rating", entry.get("stars", 0))), 0, 3)
	var title := str(entry.get("title", "第 %s 关" % number))
	var band := str(entry.get("subtitle", "")).strip_edges()
	var status := "完成前一关后开放" if locked else "进行中" if in_progress else "直接挑战"
	var band_label: String = str({"easy": "入门", "normal": "标准", "challenge": "挑战"}.get(band, band))
	var detail := status
	if not band_label.is_empty():
		detail += " · " + str(band_label)
	var button := PlaygroundUI.button("", accent, func(): entry_selected.emit(number), "soft")
	button.disabled = locked
	button.focus_mode = Control.FOCUS_NONE if locked else Control.FOCUS_ALL
	button.custom_minimum_size = Vector2(0, 112)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.set_meta("entry", entry)
	button.set_meta("search_text", "%s %s %s %s" % [number, title, band_label, status])
	var normal_fill := Color(0.045, 0.055, 0.065, 0.68) if _illustrated else PlaygroundUI.mix(accent, Color.WHITE, 0.86 if in_progress else 0.93)
	var normal := PlaygroundUI.style(normal_fill, 16, Color(accent, 0.46 if in_progress else 0.24), 2, 3, Color(0.08, 0.05, 0.03, 0.08))
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = PlaygroundUI.mix(normal_fill, accent, 0.08)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = PlaygroundUI.mix(normal_fill, accent, 0.14)
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var box := (hover if state == "hover" else pressed if state == "pressed" else normal).duplicate() as StyleBoxFlat
		box.content_margin_left = 62
		box.content_margin_right = 100
		button.add_theme_stylebox_override(state, box)
	var icon := ArtLibrary.semantic_picture("lock" if locked else "continue" if in_progress else "play", "ui", Vector2(34, 34))
	icon.position = Vector2(16, 39)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(icon)
	var copy := VBoxContainer.new()
	copy.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	copy.offset_left = 62
	copy.offset_top = 18
	copy.offset_right = -100
	copy.offset_bottom = -16
	copy.add_theme_constant_override("separation", 2)
	copy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var title_label := PlaygroundUI.label(title, 18, ArcadeArt.FOREGROUND if _illustrated else PlaygroundUI.INK, 700, false)
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	copy.add_child(title_label)
	var detail_color := ArcadeArt.highlight(accent) if _illustrated else (accent if in_progress else PlaygroundUI.INK_SOFT)
	var detail_label := PlaygroundUI.label(detail, 13, detail_color, 600, false)
	detail_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	detail_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	copy.add_child(detail_label)
	button.add_child(copy)
	var number_badge := PlaygroundUI.label("%02d" % number if rating == 0 else "%02d · %s" % [number, "★".repeat(rating)], 15, accent, 700)
	number_badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	number_badge.offset_left = -76
	number_badge.offset_top = 14
	number_badge.offset_right = -16
	number_badge.offset_bottom = 42
	number_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	number_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(number_badge)
	if in_progress:
		var marker := ColorRect.new()
		marker.color = accent
		marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
		marker.position = Vector2(0, 14)
		marker.size = Vector2(6, 84)
		button.add_child(marker)
	_grid.add_child(button)
	_cards.append(button)


func _apply_filter() -> void:
	if not is_instance_valid(_grid):
		return
	var needle := _query.strip_edges().to_lower()
	var visible := 0
	for card in _cards:
		if not is_instance_valid(card):
			continue
		var entry: Dictionary = card.get_meta("entry", {})
		var search_text := str(card.get_meta("search_text", "")).to_lower()
		card.visible = needle.is_empty() or search_text.contains(needle)
		if card.visible:
			visible += 1
	if is_instance_valid(_empty) and is_instance_valid(_empty_label):
		var no_results := visible == 0
		_scroll.visible = not no_results
		_empty.visible = no_results
		if no_results:
			if _entries.is_empty():
				_empty_label.text = "这里还没有关卡"
			else:
				_empty_label.text = "没有找到“%s”这一页\n换个词试试。" % _query.strip_edges()
