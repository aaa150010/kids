extends Control

const GAME_SCRIPTS := {
	"jungle": "res://src/games/board_game.gd",
	"poetry": "res://src/games/poetry_game.gd",
	"math": "res://src/games/quiz_game.gd",
	"pinyin": "res://src/games/quiz_game.gd",
	"memory": "res://src/games/memory_game.gd",
	"patterns": "res://src/games/quiz_game.gd",
	"animals": "res://src/games/quiz_game.gd",
	"trivia": "res://src/games/quiz_game.gd",
	"tangram": "res://src/games/tangram_game.gd",
	"spot": "res://src/games/spot_game.gd",
	"shop": "res://src/games/shop_game.gd",
	"fruit_slice": "res://src/games/fruit_slice_game.gd",
	"robot": "res://src/games/robot_game.gd",
	"sentence_train": "res://src/games/sentence_train_game.gd",
	"pipes": "res://src/games/pipe_game.gd",
	"tank": "res://src/games/tank_game.gd",
	"sokoban": "res://src/games/sokoban_game.gd",
	"circuit": "res://src/games/circuit_game.gd",
	"pinball": "res://src/games/pinball_game.gd",
	"breakout": "res://src/games/breakout_game.gd",
	"air_hockey": "res://src/games/air_hockey_game.gd",
	"rhythm": "res://src/games/rhythm_game.gd",
	"garbage_sort": "res://src/games/garbage_sort_game.gd",
	"kitchen": "res://src/games/kitchen_game.gd",
	"maze": "res://src/games/maze_game.gd",
	"slide_puzzle": "res://src/games/slide_puzzle_game.gd",
	"bubble": "res://src/games/bubble_game.gd",
	"pixel_art": "res://src/games/pixel_art_game.gd",
	"gomoku": "res://src/games/board_game.gd",
	"chess": "res://src/games/chess_game.gd",
	"sudoku": "res://src/games/sudoku_game.gd",
	"military": "res://src/games/military_game.gd",
	"workbook": "res://src/games/quiz_game.gd",
	"stories": "res://src/games/story_game.gd",
	"gold_hook": "res://src/games/gold_hook_game.gd",
	"mole": "res://src/games/mole_game.gd",
	"match3": "res://src/games/match3_game.gd",
	"link": "res://src/games/link_game.gd",
	"tetris": "res://src/games/tetris_game.gd",
	"merge2048": "res://src/games/merge2048_game.gd",
	"shooter": "res://src/games/shooter_game.gd",
	"runner": "res://src/games/runner_game.gd",
	"snake": "res://src/games/snake_game.gd",
	"jump": "res://src/games/jump_game.gd",
	"rope_candy": "res://src/games/rope_candy_game.gd",
	"water_bath": "res://src/games/water_bath_game.gd",
	"garden_guard": "res://src/games/garden_guard_game.gd",
	"elemental_grotto": "res://src/games/elemental_grotto_game.gd",
	"bumper_bay": "res://src/games/bumper_bay_game.gd",
	"reef_grow": "res://src/games/reef_grow_game.gd",
	"spin_dojo": "res://src/games/spin_dojo_game.gd",
	"orbit_race": "res://src/games/orbit_race_game.gd",
	"one_door": "res://src/games/one_door_game.gd",
	"brawl_box": "res://src/games/brawl_box_game.gd",
	"cloud_slalom": "res://src/games/cloud_slalom_game.gd",
	"turkey_sprint": "res://src/games/turkey_sprint_game.gd",
	"egg_escape": "res://src/games/egg_escape_game.gd",
}
const MUSIC_THEMES := {
	"jungle": "forest",
	"poetry": "poetry",
	"math": "water",
	"pinyin": "forest",
	"memory": "rainbow",
	"patterns": "rainbow",
	"animals": "forest",
	"trivia": "rainbow",
	"tangram": "rainbow",
	"spot": "forest",
	"shop": "lobby",
	"fruit_slice": "rainbow",
	"robot": "rainbow",
	"sentence_train": "forest",
	"pipes": "rainbow",
	"tank": "rainbow",
	"sokoban": "lobby",
	"circuit": "math",
	"pinball": "night",
	"breakout": "rainbow",
	"air_hockey": "water",
	"rhythm": "rainbow",
	"garbage_sort": "forest",
	"kitchen": "lobby",
	"maze": "forest",
	"slide_puzzle": "math",
	"bubble": "rainbow",
	"pixel_art": "rainbow",
	"gomoku": "lobby",
	"chess": "poetry",
	"sudoku": "math",
	"military": "night",
	"workbook": "math",
	"stories": "poetry",
	"gold_hook": "water",
	"mole": "rainbow",
	"match3": "rainbow",
	"link": "night",
	"tetris": "math",
	"merge2048": "math",
	"shooter": "night",
	"runner": "forest",
	"snake": "rainbow",
	"jump": "rainbow",
	"rope_candy": "rainbow",
	"water_bath": "water",
	"garden_guard": "garden",
	"elemental_grotto": "night",
	"bumper_bay": "rainbow",
	"reef_grow": "water",
	"spin_dojo": "rainbow",
	"orbit_race": "night",
	"one_door": "forest",
	"brawl_box": "lobby",
	"cloud_slalom": "water",
	"turkey_sprint": "forest",
	"egg_escape": "rainbow",
}
const ToyIslandHero = preload("res://src/ui/toy_island_hero.gd")
const SEAT_COLORS := ["#d56c29", "#2878c8"]

var lobby_root: Control
var screen_root: Control
var modal_root: Control
var card_grid: GridContainer
var scroll: ScrollContainer
var sorting := false
var current_screen: NativeGameScreen
var modal_stack: Array[Control] = []
var ipc: InteractionController
var dialogs: DialogManager
var _game_order: Array[String] = []
var _screen_game := ""
var _pending_update: Dictionary = {}
var _manual_check := false
var _launch_modes: Dictionary = {}
var _lobby_scroll_offset := 0
var intro_sequence = null
var _sort_drag: DragController = null
var _sort_drag_card: LobbyGameCard = null
var _insert_line: ColorRect = null
var _drag_pointer := Vector2.ZERO
var _lobby_query := ""
var _lobby_filter := "all"
var _filter_buttons: Array[Button] = []
var _search_edit: LineEdit = null
var _search_timer: Timer = null
var _search_holder: Control = null
var _search_empty: VBoxContainer = null
var _search_empty_label: Label = null
var _lobby_title_label: Label = null
var _lobby_main_content: VBoxContainer = null
var _lobby_filter_section: VBoxContainer = null
var _card_grids: Array[GridContainer] = []
var _section_blocks: Array[Control] = []
var _picker_page: Control = null
var _picker_content: Control = null
var _toy_island_hero: ToyIslandHero = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not OS.has_feature("editor"):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	PlaygroundUI.install_theme(self)
	screen_root = Control.new()
	screen_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(screen_root)
	modal_root = Control.new()
	modal_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modal_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal_root.z_index = 100
	add_child(modal_root)
	# 全局交互中枢：通过 main_hub 组暴露 ipc（输入仲裁）与 dialogs（统一弹窗）
	add_to_group("main_hub")
	ipc = InteractionController.new()
	ipc.name = "InteractionController"
	add_child(ipc)
	dialogs = DialogManager.new()
	dialogs.name = "DialogManager"
	add_child(dialogs)
	dialogs.dialog_closed.connect(_on_dialog_closed)
	dialogs.dialog_opened.connect(func(_layer: Control): _cancel_sort_drag())
	_search_timer = Timer.new()
	_search_timer.one_shot = true
	_search_timer.wait_time = 0.18
	_search_timer.timeout.connect(_apply_lobby_search)
	add_child(_search_timer)
	# 排序拖拽编排（ghost 浮层 / 插入位指示线）
	_sort_drag = DragController.new()
	_sort_drag.name = "LobbySortDrag"
	add_child(_sort_drag)
	get_viewport().size_changed.connect(_on_resize)
	UpdateService.update_available.connect(_on_update_available)
	UpdateService.check_finished.connect(_on_check_finished)
	UpdateService.content_downloaded.connect(func(version: int): show_toast("新内容已下载，下次启动会生效（内容版本 %s）" % version))
	UpdateService.check_failed.connect(_on_update_error)
	Speech.unavailable.connect(func(message: String): show_toast(message, 3.0))
	SaveStore.save_failed.connect(func(_message: String): show_toast("应用设置刚才没保存，我稍后再试。", 3.0))
	_rebuild_lobby()
	AudioFX.stop_music()
	intro_sequence = load("res://src/ui/intro_sequence.gd").new()
	intro_sequence.finished.connect(_on_intro_finished)
	add_child(intro_sequence)


func _on_intro_finished() -> void:
	if is_instance_valid(intro_sequence):
		intro_sequence.hide()
		intro_sequence.queue_free()
	intro_sequence = null
	AudioFX.start_music("lobby")


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		if current_screen != null and current_screen.has_method("toggle_pause") and not current_screen.paused:
			current_screen.toggle_pause(true)
		AudioFX.stop_music()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		if is_instance_valid(intro_sequence):
			return
		if current_screen == null:
			AudioFX.start_music("lobby")
		elif not current_screen.paused:
			AudioFX.start_music(str(MUSIC_THEMES.get(_screen_game, "lobby")))


func _process(delta: float) -> void:
	LobbyCoverCache.poll()
	# 排序拖拽贴近滚动区上下边缘时自动滚动
	if _sort_drag != null and _sort_drag.active:
		_sort_auto_scroll(delta)


func _on_resize() -> void:
	var columns := _columns()
	var content_viewport := _content_viewport_size()
	for grid in _card_grids:
		if not is_instance_valid(grid):
			continue
		grid.columns = columns
		for card in grid.get_children():
			if card is LobbyGameCard:
				card.set_viewport_size(content_viewport)
	if is_instance_valid(_picker_content):
		_picker_content.pivot_offset = _picker_content.size * 0.5


func _columns() -> int:
	return int(PlaygroundUI.layout_metrics(_content_viewport_size()).columns)


func _rail_width(viewport_width: float) -> float:
	return clampf(viewport_width * 0.17, 218.0, 276.0)


func _content_viewport_size() -> Vector2:
	var viewport := get_viewport_rect().size
	var metrics := PlaygroundUI.layout_metrics(viewport)
	var width := viewport.x - _rail_width(viewport.x) - float(metrics.margin) * 2.0 - 18.0
	return Vector2(maxf(1.0, width), viewport.y)


func _rebuild_lobby() -> void:
	_cancel_sort_drag()
	if is_instance_valid(_picker_page):
		_picker_page.queue_free()
	_picker_page = null
	_picker_content = null
	_card_grids.clear()
	_section_blocks.clear()
	_toy_island_hero = null
	card_grid = null
	if sorting:
		_lobby_query = ""
		_lobby_filter = "all"
	if is_instance_valid(scroll):
		_lobby_scroll_offset = scroll.scroll_vertical
	if is_instance_valid(lobby_root):
		lobby_root.queue_free()
	lobby_root = Control.new()
	lobby_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen_root.add_child(lobby_root)
	lobby_root.add_child(ToyIslandHero.lobby_background())
	var metrics := PlaygroundUI.layout_metrics(get_viewport_rect().size)
	var safe := PlaygroundUI.safe_insets(get_viewport_rect().size)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", int(maxf(metrics.margin,float(safe.left)+12.0)))
	margin.add_theme_constant_override("margin_right", int(maxf(metrics.margin,float(safe.right)+12.0)))
	margin.add_theme_constant_override("margin_top", int(maxf(12.0,float(safe.top)+8.0)))
	margin.add_theme_constant_override("margin_bottom", int(maxf(12.0,float(safe.bottom)+8.0)))
	lobby_root.add_child(margin)
	var shell := HBoxContainer.new()
	shell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shell.add_theme_constant_override("separation", 18)
	margin.add_child(shell)
	shell.add_child(_lobby_nav_rail())
	scroll = SmoothScrollContainer.create()
	var page_scroll := scroll
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	shell.add_child(scroll)
	_lobby_main_content = VBoxContainer.new()
	_lobby_main_content.name = "LobbyPage"
	_lobby_main_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lobby_main_content.custom_minimum_size.x = maxf(1.0, page_scroll.size.x)
	_lobby_main_content.add_theme_constant_override("separation", 16)
	scroll.add_child(_lobby_main_content)
	page_scroll.resized.connect(func(): _lobby_main_content.custom_minimum_size.x = maxf(1.0, page_scroll.size.x))
	_lobby_main_content.add_child(_lobby_header())
	if not sorting:
		_toy_island_hero = ToyIslandHero.new()
		_toy_island_hero.game_selected.connect(_open_game_picker)
		_lobby_main_content.add_child(_toy_island_hero)
	_game_order = SaveStore.lobby_order(ContentDB.default_order())
	var ordered := ContentDB.ordered_games(_game_order)
	if sorting:
		_lobby_main_content.add_child(_lobby_section_block(
			"整理玩具盒",
			"按住卡片拖到新位置，松手后会记住",
			ordered,
			Color("#a86d2b")
		))
		if not _card_grids.is_empty():
			card_grid = _card_grids[0]
	else:
		var grouped := [
			{"id":"games", "title":"小游戏", "hint":"探索、挑战和合作，都从这里出发", "accent":Color("#d27a2b")},
			{"id":"practice", "title":"练习角", "hint":"诗词、数学和故事，慢慢学也很棒", "accent":Color("#2f7a63")},
		]
		for group in grouped:
			var group_games: Array = []
			for meta in ordered:
				if str(meta.get("group", "games")) == str(group.id):
					group_games.append(meta)
			if group_games.is_empty():
				continue
			_lobby_main_content.add_child(_lobby_section_block(
				str(group.title),
				str(group.hint),
				group_games,
				group.accent
			))
		if card_grid == null and not _card_grids.is_empty():
			card_grid = _card_grids[0]
	_search_empty = VBoxContainer.new()
	_search_empty.alignment = BoxContainer.ALIGNMENT_CENTER
	_search_empty.add_theme_constant_override("separation", 14)
	_search_empty.visible = false
	_search_empty_label = PlaygroundUI.label("", 22, PlaygroundUI.INK_SOFT, 600, true)
	_search_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_search_empty.add_child(_search_empty_label)
	var clear_search := PlaygroundUI.semantic_icon_button("close", "清空搜索", Color("#99644f"), _clear_lobby_search, "soft")
	clear_search.custom_minimum_size = Vector2(226, 56)
	clear_search.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_search_empty.add_child(clear_search)
	_lobby_main_content.add_child(_search_empty)
	var bottom_spacer := Control.new()
	bottom_spacer.custom_minimum_size.y = 18
	_lobby_main_content.add_child(bottom_spacer)
	AudioFX.start_music("lobby")
	PlaygroundUI.fade_in(lobby_root, 0.18, 0.0)
	page_scroll.set_deferred("scroll_vertical", _lobby_scroll_offset)
	_apply_lobby_search()
	if sorting:
		show_toast("按住任意游戏卡拖到新位置")


func _lobby_nav_rail() -> Control:
	var metrics := PlaygroundUI.layout_metrics(get_viewport_rect().size)
	var compact := bool(metrics.compact_cards)
	var rail := PlaygroundUI.panel(Color("#173e66"), 30, Color("#356f8c"), 2)
	rail.custom_minimum_size.x = _rail_width(get_viewport_rect().size.x)
	rail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var rail_style := rail.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	rail_style.content_margin_left = 18
	rail_style.content_margin_right = 18
	rail_style.content_margin_top = 18
	rail_style.content_margin_bottom = 18
	rail.add_theme_stylebox_override("panel", rail_style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	rail.add_child(column)
	var brand_row := HBoxContainer.new()
	brand_row.add_theme_constant_override("separation", 11)
	var mark := PlaygroundUI.panel(Color("#f1c65c"), 20, Color("#9e7622"), 2)
	mark.custom_minimum_size = Vector2(58, 58)
	var mark_style := mark.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	mark_style.content_margin_left = 6
	mark_style.content_margin_right = 6
	mark_style.content_margin_top = 6
	mark_style.content_margin_bottom = 6
	mark.add_theme_stylebox_override("panel", mark_style)
	var logo := TextureRect.new()
	logo.texture = load("res://assets/branding/app-icon-512.png")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(46, 46)
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.add_child(logo)
	brand_row.add_child(mark)
	var brand := VBoxContainer.new()
	brand.add_theme_constant_override("separation", 0)
	brand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brand.add_child(PlaygroundUI.label("童心游乐场", 20 if compact else 25, Color("#fff4dc"), 700))
	brand.add_child(PlaygroundUI.label("玩具岛等你出发", 14, Color("#b9e0ed"), 500))
	brand_row.add_child(brand)
	column.add_child(brand_row)
	column.add_child(PlaygroundUI.separator(Color("#4c7691")))
	_lobby_filter_section = _lobby_filters()
	_lobby_filter_section.visible = not sorting
	column.add_child(_lobby_filter_section)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)
	column.add_child(PlaygroundUI.separator(Color("#4c7691")))
	var utilities := VBoxContainer.new()
	utilities.add_theme_constant_override("separation", 8)
	var settings_button := PlaygroundUI.semantic_icon_button("settings", "设置", Color("#f1c65c"), _show_settings, "soft", 16)
	settings_button.custom_minimum_size = Vector2(0, 50)
	settings_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	utilities.add_child(settings_button)
	var tool_text := "工具 · 新" if not _pending_update.is_empty() else "工具"
	var tool_icon := "restart" if not _pending_update.is_empty() else "sort"
	var tools_button := PlaygroundUI.semantic_icon_button(tool_icon, tool_text, Color("#f1c65c"), _show_app_tools, "soft", 16)
	tools_button.custom_minimum_size = Vector2(0, 50)
	tools_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	utilities.add_child(tools_button)
	column.add_child(utilities)
	return rail


func _lobby_filters() -> Control:
	_filter_buttons.clear()
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 9)
	var group := ButtonGroup.new()
	section.add_child(PlaygroundUI.label("逛一逛", 15, Color("#b9e0ed"), 700))
	var broad_entries := [
		["all", "全部玩具", "game"],
		["games", "小游戏", "game"],
		["practice", "练习角", "practice"],
	]
	for entry in broad_entries:
		var value := str(entry[0])
		var button := _rail_filter_button(str(entry[2]), str(entry[1]), value, group, Vector2(0, 50), 17)
		button.pressed.connect(_set_lobby_filter.bind(value))
		section.add_child(button)
		_filter_buttons.append(button)
	section.add_child(PlaygroundUI.separator(Color("#4c7691")))
	section.add_child(PlaygroundUI.label("按主题找", 15, Color("#b9e0ed"), 700))
	var category_grid := GridContainer.new()
	category_grid.columns = 2
	category_grid.add_theme_constant_override("h_separation", 8)
	category_grid.add_theme_constant_override("v_separation", 8)
	var category_entries := [
		["think", "动脑"],
		["language", "语言"],
		["science", "科学"],
		["life", "生活"],
		["board", "棋类"],
		["story", "故事"],
	]
	for entry in category_entries:
		var value := str(entry[0])
		var button := PlaygroundUI.choice_button(str(entry[1]), Color("#f1c65c"), group, value, value == _lobby_filter, Vector2(0, 48), 15)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_set_lobby_filter.bind(value))
		category_grid.add_child(button)
		_filter_buttons.append(button)
	section.add_child(category_grid)
	var random_button := PlaygroundUI.semantic_icon_button(
		"shuffle",
		"随机挑一个",
		Color("#f1c65c"),
		_show_random_game,
		"primary",
		18
	)
	random_button.custom_minimum_size = Vector2(0, 54)
	section.add_child(random_button)
	return section


func _rail_filter_button(
	semantic: String,
	text: String,
	value: String,
	group: ButtonGroup,
	minimum_size: Vector2,
	font_size: int
) -> Button:
	var tint := Color("#f1c65c")
	var button := PlaygroundUI.semantic_icon_button(semantic, text, tint, Callable(), "soft", font_size)
	button.toggle_mode = true
	button.button_group = group
	button.button_pressed = value == _lobby_filter
	button.custom_minimum_size = minimum_size
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.set_meta("choice_value", value)
	var active := PlaygroundUI.style(tint, 16, Color("#9e7622"), 2, 3, Color(0, 0, 0, 0.18))
	active.content_margin_left = 58
	active.content_margin_right = 10
	var hover_active := active.duplicate() as StyleBoxFlat
	hover_active.bg_color = PlaygroundUI.mix(tint, Color.WHITE, 0.10)
	var foreground := PlaygroundUI.on_accent(tint)
	button.add_theme_stylebox_override("pressed", active)
	button.add_theme_stylebox_override("hover_pressed", hover_active)
	button.add_theme_color_override("font_pressed_color", foreground)
	button.add_theme_color_override("font_hover_pressed_color", foreground)
	return button


func _set_lobby_filter(value: String) -> void:
	_lobby_filter = value
	AudioFX.play("select")
	for button in _filter_buttons:
		if is_instance_valid(button):
			button.set_pressed_no_signal(str(button.get_meta("choice_value", "")) == value)
	_update_lobby_title()
	_apply_lobby_search()


func _game_matches_filter(meta: Dictionary, filter_id: String) -> bool:
	if filter_id == "all" or filter_id.is_empty():
		return true
	if filter_id in ["games", "practice"]:
		return str(meta.get("group", "games")) == filter_id
	var category := str(meta.get("category", ""))
	var groups := {
		"think": ["数学思维", "空间拼搭", "编程思维", "空间逻辑", "空间规划", "动作策略", "动作物理", "桌面运动", "音乐节奏", "空间探索", "数字逻辑", "观察消除", "创意美术", "逻辑观察", "观察记忆", "观察发现", "合作机关", "物理对战", "深海成长", "动作竞技", "双人竞速", "机关闯关", "平台合战", "纵向躲避", "街头跑酷", "机关平台"],
		"language": ["识字启蒙", "诗词文化", "语言表达", "故事听读"],
		"science": ["科学常识", "常识百科", "科学实验", "动作观察", "深海成长"],
		"life": ["生活应用", "生活实践"],
		"board": ["双人棋局"],
		"story": ["故事听读"],
	}
	return category in groups.get(filter_id, [])


func _lobby_section_block(
	title: String,
	hint: String,
	games: Array,
	accent: Color
) -> Control:
	var block := PlaygroundUI.panel(
		PlaygroundUI.mix(accent, Color("#fff9ee"), 0.90),
		28,
		PlaygroundUI.mix(accent, Color.WHITE, 0.52),
		2
	)
	block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var block_style := block.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	block_style.content_margin_left = 18
	block_style.content_margin_right = 18
	block_style.content_margin_top = 16
	block_style.content_margin_bottom = 18
	block.add_theme_stylebox_override("panel", block_style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 13)
	block.add_child(column)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 11)
	var icon_kind := "practice" if title == "练习角" else "game"
	var icon := ArtLibrary.semantic_picture(icon_kind, "ui", Vector2(34, 34))
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(icon)
	var copy := VBoxContainer.new()
	copy.add_theme_constant_override("separation", 0)
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.add_child(PlaygroundUI.label(title, 26, accent, 700))
	copy.add_child(PlaygroundUI.label(hint, 14, PlaygroundUI.INK_SOFT, 500))
	header.add_child(copy)
	column.add_child(header)
	column.add_child(PlaygroundUI.separator(PlaygroundUI.mix(accent, Color.WHITE, 0.66)))
	var grid := GridContainer.new()
	grid.columns = _columns()
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 18)
	column.add_child(grid)
	for meta in games:
		var card := LobbyGameCard.new()
		card.configure(meta, false, sorting, _content_viewport_size())
		card.launch_requested.connect(_open_game_picker)
		card.help_requested.connect(_show_game_help)
		card.move_requested.connect(_move_game)
		card.sort_drag_started.connect(_on_card_sort_started)
		card.sort_drag_moved.connect(_on_card_sort_moved)
		card.sort_drag_ended.connect(_on_card_sort_ended)
		grid.add_child(card)
	_card_grids.append(grid)
	_section_blocks.append(block)
	return block


func _lobby_search() -> Control:
	var panel := PlaygroundUI.panel(Color("#fffdf7"), 20, Color("#d8c9a9"), 2)
	panel.custom_minimum_size.y = 58
	panel.visible = not sorting
	var panel_style := panel.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	panel_style.content_margin_left = 8
	panel_style.content_margin_right = 8
	panel_style.content_margin_top = 4
	panel_style.content_margin_bottom = 4
	panel.add_theme_stylebox_override("panel", panel_style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)
	var icon := ArtLibrary.semantic_picture("search", "ui", Vector2(30, 30))
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	_search_edit = PlaygroundUI.text_field("搜索游戏名、分类或玩法，例如：拼图、数学", _lobby_query, Color("#99644f"))
	_search_edit.name = "LobbySearch"
	_search_edit.custom_minimum_size.y = 50
	_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_edit.clear_button_enabled = true
	_search_edit.text_changed.connect(_on_lobby_search_changed)
	_search_edit.text_submitted.connect(func(_value: String):
		if is_instance_valid(_search_timer):
			_search_timer.stop()
		_apply_lobby_search()
	)
	row.add_child(_search_edit)
	return panel


func _on_lobby_search_changed(value: String) -> void:
	_lobby_query = value
	if is_instance_valid(_search_timer):
		_search_timer.start()
	else:
		_apply_lobby_search()


func _apply_lobby_search() -> void:
	if sorting:
		return
	var matched := {}
	for game_id in ContentDB.search_games(_lobby_query):
		matched[str(game_id)] = true
	var has_query := not _lobby_query.strip_edges().is_empty()
	if is_instance_valid(_toy_island_hero):
		_toy_island_hero.visible = not sorting and not has_query and _lobby_filter == "all"
	var visible_count := 0
	var section_has_visible: Array[bool] = []
	for grid in _card_grids:
		var grid_has_visible := false
		for card in grid.get_children():
			if card is LobbyGameCard:
				var search_ok := matched.has(card.game_id) if has_query else true
				var filter_ok := _game_matches_filter(ContentDB.game(card.game_id), _lobby_filter)
				var is_visible := search_ok and filter_ok
				card.visible = is_visible
				if is_visible:
					grid_has_visible = true
					visible_count += 1
		section_has_visible.append(grid_has_visible)
	for index in _section_blocks.size():
		if index < section_has_visible.size():
			_section_blocks[index].visible = section_has_visible[index]
	if is_instance_valid(_search_empty) and is_instance_valid(_search_empty_label):
		var no_results := visible_count == 0 and (has_query or _lobby_filter != "all")
		_search_empty.visible = no_results
		if no_results:
			if has_query:
				_search_empty_label.text = "没有找到“%s”这个小游戏\n换个词试试，或者清空搜索。" % _lobby_query.strip_edges()
			else:
				_search_empty_label.text = "这个主题里暂时没有小游戏\n可以看看别的分类，或者回到全部玩具。"


func _clear_lobby_search() -> void:
	_lobby_query = ""
	_lobby_filter = "all"
	if is_instance_valid(_search_edit):
		_search_edit.text = ""
	if is_instance_valid(_search_timer):
		_search_timer.stop()
	for button in _filter_buttons:
		if is_instance_valid(button):
			button.set_pressed_no_signal(str(button.get_meta("choice_value", "")) == "all")
	_update_lobby_title()
	_apply_lobby_search()
	if is_instance_valid(_search_edit):
		_search_edit.grab_focus()


func _lobby_header() -> Control:
	var metrics := PlaygroundUI.layout_metrics(get_viewport_rect().size)
	var compact := bool(metrics.compact_cards)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var copy := VBoxContainer.new()
	copy.add_theme_constant_override("separation", 0)
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lobby_title_label = PlaygroundUI.label(_lobby_filter_title(), 30 if compact else 34, PlaygroundUI.INK, 700)
	copy.add_child(_lobby_title_label)
	copy.add_child(PlaygroundUI.label(
		"点开封面卡，再选择一个人或两个人玩" if not sorting else "拖动卡片调整位置，整理完点右侧按钮",
		15,
		PlaygroundUI.INK_SOFT,
		500
	))
	row.add_child(copy)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	if sorting:
		var done := PlaygroundUI.button("整理好了", Color("#99644f"), _toggle_lobby_sort, "primary")
		done.custom_minimum_size = Vector2(142, 52)
		row.add_child(done)
	content.add_child(row)
	_search_holder = _lobby_search()
	content.add_child(_search_holder)
	return content


func _lobby_filter_title() -> String:
	if sorting:
		return "整理玩具盒"
	var titles := {
		"all": "今天玩什么？",
		"games": "小游戏",
		"practice": "练习角",
		"think": "动脑小挑战",
		"language": "语言小发现",
		"science": "科学探索",
		"life": "生活小能手",
		"board": "棋类对弈",
		"story": "故事时间",
	}
	return str(titles.get(_lobby_filter, "今天玩什么？"))


func _update_lobby_title() -> void:
	if is_instance_valid(_lobby_title_label):
		_lobby_title_label.text = _lobby_filter_title()


func _show_app_tools() -> void:
	var tint := Color("#99644f")
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	content.add_child(grid)
	var organize := PlaygroundUI.semantic_icon_button("sort", "整理卡片", tint, func(): _close_top_modal(); _toggle_lobby_sort(), "soft")
	organize.custom_minimum_size = Vector2(300, 76)
	grid.add_child(organize)
	var reset := PlaygroundUI.semantic_icon_button("undo", "恢复默认摆放", tint, _confirm_default_order, "ghost")
	reset.custom_minimum_size = Vector2(300, 76)
	grid.add_child(reset)
	var settings := PlaygroundUI.semantic_icon_button("settings", "声音与朗读", tint, func(): _close_top_modal(); _show_settings(), "soft")
	settings.custom_minimum_size = Vector2(300, 76)
	grid.add_child(settings)
	if not _pending_update.is_empty():
		var update := PlaygroundUI.semantic_icon_button("restart", "安装新版本", tint, func(): _close_top_modal(); _show_update_dialog(), "soft")
		update.custom_minimum_size = Vector2(300, 76)
		grid.add_child(update)
	else:
		var check_update := PlaygroundUI.semantic_icon_button("restart", "检查新版本", tint, func():
			_manual_check = true
			show_toast("正在检查更新…")
			UpdateService.check_for_updates(true)
		, "ghost")
		check_update.custom_minimum_size = Vector2(300, 76)
		grid.add_child(check_update)
	_open_modal("应用工具", content, [], "大厅整理与应用设置", true, {
		"accent": tint,
		"width": 720.0,
		"fit_content": true,
	})


func _toggle_lobby_sort() -> void:
	sorting = not sorting
	AudioFX.play("select")
	_rebuild_lobby()


func _confirm_default_order() -> void:
	var content := PlaygroundUI.label("游戏和练习会回到默认位置。声音与应用设置不会改变。", 20, PlaygroundUI.INK_SOFT, 500, true)
	_open_modal("重新摆好玩具柜？", content, [
		{"text":"先不调整","kind":"ghost","callback":func(): _close_top_modal()},
		{"text":"恢复摆放","kind":"primary","callback":_reset_lobby_order},
	], "只调整卡片顺序", true, {"accent":Color("#99644f")})


func _reset_lobby_order() -> void:
	SaveStore.set_lobby_order(ContentDB.default_order())
	_close_top_modal()
	_rebuild_lobby()


func _open_game_picker(game_id: String, chosen_mode: String = "") -> void:
	if sorting:
		return
	var meta := ContentDB.game(game_id)
	if meta.is_empty():
		return
	var options := _start_options(game_id, chosen_mode)
	if options.is_empty():
		show_toast("这个游戏暂时没有可用模式")
		return
	if options.size() == 1:
		_launch_start_option(options[0])
		return
	if is_instance_valid(_picker_page):
		_close_game_picker(false)
	if not is_instance_valid(lobby_root):
		return
	var tint := PlaygroundUI.color(str(meta.get("accent", "#d56c29")))
	var viewport := get_viewport_rect().size
	var safe := PlaygroundUI.safe_insets(viewport)
	_picker_page = Control.new()
	_picker_page.name = "GameStartPage"
	_picker_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_picker_page.mouse_filter = Control.MOUSE_FILTER_STOP
	_picker_page.z_index = 20
	lobby_root.add_child(_picker_page)
	var background := ColorRect.new()
	background.color = ArcadeArt.surface(tint, 0.12)
	background.mouse_filter = Control.MOUSE_FILTER_STOP
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_picker_page.add_child(background)
	var cover := ArtLibrary.cover_texture(game_id)
	if cover != null:
		var backdrop := TextureRect.new()
		backdrop.texture = cover
		backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		backdrop.modulate = Color(1, 1, 1, 0.50)
		backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_picker_page.add_child(backdrop)
		var veil := ColorRect.new()
		veil.color = Color(0.02, 0.04, 0.05, 0.42)
		veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
		veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_picker_page.add_child(veil)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", maxi(20, int(safe.left) + 18))
	margin.add_theme_constant_override("margin_right", maxi(20, int(safe.right) + 18))
	margin.add_theme_constant_override("margin_top", maxi(18, int(safe.top) + 14))
	margin.add_theme_constant_override("margin_bottom", maxi(18, int(safe.bottom) + 14))
	_picker_page.add_child(margin)
	_picker_content = HBoxContainer.new()
	_picker_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picker_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_picker_content.add_theme_constant_override("separation", 18)
	margin.add_child(_picker_content)
	var hero_width := clampf(viewport.x * 0.285, 342.0, 438.0)
	_picker_content.add_child(_picker_hero(meta, hero_width))
	var selection := PlaygroundUI.panel(PlaygroundUI.PAPER, 32, PlaygroundUI.mix(tint, Color.WHITE, 0.48), 2)
	selection.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	selection.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var selection_style := selection.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	selection_style.content_margin_left = 24
	selection_style.content_margin_right = 24
	selection_style.content_margin_top = 22
	selection_style.content_margin_bottom = 22
	selection.add_theme_stylebox_override("panel", selection_style)
	_picker_content.add_child(selection)
	var selection_column := VBoxContainer.new()
	selection_column.add_theme_constant_override("separation", 12)
	selection.add_child(selection_column)
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 10)
	var back := PlaygroundUI.semantic_icon_button("back", "返回大厅", tint, func(): _close_game_picker(), "soft", 18)
	back.custom_minimum_size = Vector2(154, 52)
	top_row.add_child(back)
	var top_spacer := Control.new()
	top_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(top_spacer)
	top_row.add_child(PlaygroundUI.chip("选择人数与玩法", tint))
	selection_column.add_child(top_row)
	selection_column.add_child(PlaygroundUI.label("想怎么玩？", 34, PlaygroundUI.INK_DARK, 700))
	selection_column.add_child(PlaygroundUI.label(
		"下面按人数分组。点一张玩法卡，就会直接开始这一局。",
		16,
		PlaygroundUI.INK_SOFT,
		500,
		true
	))
	selection_column.add_child(PlaygroundUI.separator())
	var mode_scroll := ScrollContainer.new()
	mode_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mode_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mode_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	mode_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	selection_column.add_child(mode_scroll)
	var modes := VBoxContainer.new()
	modes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	modes.add_theme_constant_override("separation", 14)
	mode_scroll.add_child(modes)
	mode_scroll.resized.connect(func(): modes.custom_minimum_size.x = maxf(1.0, mode_scroll.size.x))
	var singles: Array = options.filter(func(option): return int(option.get("playerCount", 1)) == 1)
	var doubles: Array = options.filter(func(option): return int(option.get("playerCount", 1)) == 2)
	if not singles.is_empty():
		modes.add_child(_picker_mode_group(
			"一个人玩",
			"自己挑战，或按自己的节奏练习",
			singles,
			tint,
			"game"
		))
	if not doubles.is_empty():
		modes.add_child(_picker_mode_group(
			"两个人玩",
			"轮流或一起操作，开局后按座位提示进行",
			doubles,
			tint,
			"next"
		))
	_picker_content.resized.connect(func():
		_picker_content.pivot_offset = _picker_content.size * 0.5
	)
	_picker_content.scale = Vector2(0.985, 0.985)
	var entrance := MotionKit.tween(_picker_content)
	entrance.tween_property(_picker_content, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _picker_hero(meta: Dictionary, hero_width: float) -> Control:
	var game_id := str(meta.get("id", ""))
	var tint := PlaygroundUI.color(str(meta.get("accent", "#d56c29")))
	var foreground := PlaygroundUI.on_accent(tint)
	var hero := PlaygroundUI.panel(
		tint,
		32,
		PlaygroundUI.mix(tint, Color.BLACK, 0.22),
		3,
	)
	hero.custom_minimum_size.x = hero_width
	hero.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var hero_style := hero.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	hero_style.content_margin_left = 22
	hero_style.content_margin_right = 22
	hero_style.content_margin_top = 22
	hero_style.content_margin_bottom = 22
	hero.add_theme_stylebox_override("panel", hero_style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	hero.add_child(column)
	var cover_height := maxf(176.0, roundf(maxf(1.0, hero_width - 44.0) * 9.0 / 16.0))
	var cover_wrap := PanelContainer.new()
	cover_wrap.custom_minimum_size.y = cover_height
	cover_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cover_wrap.clip_contents = true
	cover_wrap.add_theme_stylebox_override(
		"panel",
		PlaygroundUI.style(PlaygroundUI.mix(tint, Color.WHITE, 0.82), 22, Color.TRANSPARENT, 0, 5, Color(0, 0, 0, 0.18))
	)
	column.add_child(cover_wrap)
	var cover_canvas := Control.new()
	cover_canvas.clip_contents = true
	cover_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover_wrap.add_child(cover_canvas)
	var cover_texture := ArtLibrary.cover_texture(game_id)
	if cover_texture != null:
		var cover := TextureRect.new()
		cover.texture = cover_texture
		cover.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		cover.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		cover.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cover_canvas.add_child(cover)
	else:
		var fallback := ArtLibrary.semantic_picture(str(meta.get("title", "小游戏")), "cover", Vector2(360, 203))
		fallback.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		cover_canvas.add_child(fallback)
	column.add_child(PlaygroundUI.chip(str(meta.get("category", "小游戏")), tint))
	var title := PlaygroundUI.label(str(meta.get("title", "小游戏")), 38, foreground, 700, true)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(title)
	column.add_child(PlaygroundUI.label(str(meta.get("subtitle", "")), 18, foreground, 500, true))
	column.add_child(PlaygroundUI.label(str(meta.get("players", "1–2 人")), 16, foreground, 700))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)
	var help := PlaygroundUI.semantic_icon_button(
		"rules",
		"看看怎么玩",
		tint,
		_show_game_help.bind(game_id),
		"soft",
		18
	)
	help.custom_minimum_size = Vector2(0, 54)
	column.add_child(help)
	return hero


func _picker_mode_group(
	title: String,
	hint: String,
	entries: Array,
	tint: Color,
	icon_kind: String
) -> Control:
	var group := PlaygroundUI.panel(
		PlaygroundUI.mix(tint, Color("#fffdf7"), 0.92),
		23,
		PlaygroundUI.mix(tint, Color.WHITE, 0.58),
		2
	)
	group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var group_style := group.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	group_style.content_margin_left = 15
	group_style.content_margin_right = 15
	group_style.content_margin_top = 14
	group_style.content_margin_bottom = 15
	group.add_theme_stylebox_override("panel", group_style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	group.add_child(column)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 9)
	var icon := ArtLibrary.semantic_picture(icon_kind, "ui", Vector2(30, 30))
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(icon)
	var copy := VBoxContainer.new()
	copy.add_theme_constant_override("separation", 0)
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.add_child(PlaygroundUI.label(title, 21, tint, 700))
	copy.add_child(PlaygroundUI.label(hint, 14, PlaygroundUI.INK_SOFT, 500))
	header.add_child(copy)
	column.add_child(header)
	var cards := GridContainer.new()
	cards.columns = 1 if entries.size() == 1 else 2
	cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards.add_theme_constant_override("h_separation", 10)
	cards.add_theme_constant_override("v_separation", 10)
	for option in entries:
		cards.add_child(_picker_mode_card(option, tint))
	column.add_child(cards)
	return group


func _picker_mode_card(option: Dictionary, tint: Color) -> Button:
	var title := str(option.get("label", "开始游戏"))
	var detail := str(option.get("description", "")).strip_edges()
	var text := title
	if not detail.is_empty():
		text += "\n" + detail
	var button := PlaygroundUI.semantic_icon_button(
		"play",
		text,
		tint,
		_launch_start_option.bind(option),
		"soft",
		20
	)
	button.custom_minimum_size = Vector2(0, 120 if not detail.is_empty() else 94)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var base := PlaygroundUI.mix(tint, PlaygroundUI.PAPER, 0.86)
	var normal := PlaygroundUI.style(
		base,
		19,
		PlaygroundUI.mix(tint, Color.WHITE, 0.38),
		2,
		3,
		Color(0, 0, 0, 0.08)
	)
	normal.content_margin_left = 64
	normal.content_margin_right = 18
	normal.content_margin_top = 12
	normal.content_margin_bottom = 12
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = PlaygroundUI.mix(base, Color.WHITE, 0.18)
	hover.border_color = tint
	var pressed := PlaygroundUI.style(tint, 19, PlaygroundUI.mix(tint, Color.BLACK, 0.2), 2, 1)
	pressed.content_margin_left = 64
	pressed.content_margin_right = 18
	pressed.content_margin_top = 12
	pressed.content_margin_bottom = 12
	var focus := normal.duplicate() as StyleBoxFlat
	focus.border_color = tint
	focus.border_width_left = 3
	focus.border_width_top = 3
	focus.border_width_right = 3
	focus.border_width_bottom = 3
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", focus)
	button.add_theme_color_override("font_color", PlaygroundUI.INK_DARK)
	button.add_theme_color_override("font_hover_color", PlaygroundUI.INK_DARK)
	button.add_theme_color_override("font_pressed_color", PlaygroundUI.on_accent(tint))
	return button


func _close_game_picker(play_sound: bool = true) -> void:
	if not is_instance_valid(_picker_page):
		return
	if play_sound:
		AudioFX.play("back")
	var page := _picker_page
	_picker_page = null
	_picker_content = null
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.queue_free()


func _start_options(game_id: String, chosen_mode: String = "") -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for mode in ContentDB.modes(game_id):
		var mode_id := str(mode.get("id", "classic"))
		if not chosen_mode.is_empty() and mode_id != chosen_mode:
			continue
		var range_value: Variant = mode.get("player_range", [1, 1])
		if not range_value is Array or range_value.size() < 2:
			continue
		var minimum := maxi(1, int(range_value[0]))
		var maximum := clampi(int(range_value[1]), minimum, 2)
		for player_count in range(minimum, maximum + 1):
			var count_label := "单人" if player_count == 1 else "双人"
			result.append({
				"gameId": game_id,
				"modeId": mode_id,
				"playerCount": player_count,
				"label": "%s · %s" % [str(mode.get("name", "开始游戏")), count_label],
				"description": str(mode.get("description", "")),
			})
	return result


func _launch_start_option(option: Dictionary) -> void:
	var game_id := str(option.get("gameId", ""))
	var mode_id := str(option.get("modeId", "classic"))
	var player_count := int(option.get("playerCount", 1))
	_close_game_picker(false)
	_close_lobby_modals()
	AudioFX.play("confirm")
	_start_game(game_id, _synthetic_players(player_count), mode_id, SaveStore.difficulty(game_id))


func _synthetic_players(count: int) -> Array:
	var selected: Array = []
	for index in range(clampi(count, 1, 2)):
		selected.append({
			"id": "seat_%s" % (index + 1),
			"seat": index,
			"name": "玩家%s" % ["一", "二"][index],
			"color": SEAT_COLORS[index],
			"avatar": "circle" if index == 0 else "diamond",
		})
	return selected


func _close_lobby_modals() -> void:
	if is_instance_valid(_picker_page):
		_close_game_picker(false)
	while not modal_stack.is_empty():
		_close_top_modal()


func _start_game(
	game_id: String,
	selected: Array,
	chosen_mode: String = "",
	difficulty_pref: String = "normal",
	_resume_existing: bool = false
) -> void:
	if selected.is_empty() or not GAME_SCRIPTS.has(game_id):
		return
	var target_mode := chosen_mode if not chosen_mode.is_empty() else str(_launch_modes.get(game_id,"classic"))
	var definition := ContentDB.mode(game_id,target_mode)
	if definition.is_empty():
		_open_game_picker(game_id)
		return
	if selected.size() < int(definition.player_range[0]) or selected.size() > int(definition.player_range[1]):
		_open_game_picker(game_id,target_mode)
		return
	var meta := ContentDB.game(game_id).duplicate(true)
	meta.modeId = target_mode
	meta.resume = false
	meta.freshStart = true
	if not GameTuning.supports(game_id):
		difficulty_pref = "normal"
	meta.difficultyPreference = difficulty_pref
	SaveStore.set_difficulty(game_id, str(selected[0].id), difficulty_pref)
	Close_previous_screen()
	SaveStore.begin_session(
		game_id,
		target_mode,
		selected.map(func(player): return str(player.id))
	)
	var script = load(GAME_SCRIPTS[game_id])
	var screen = script.new()
	screen.setup(meta,selected)
	screen.back_requested.connect(_return_to_lobby)
	screen.restart_requested.connect(func():
		_start_game(game_id,selected,target_mode,SaveStore.difficulty(game_id))
	)
	screen.pause_changed.connect(func(is_paused: bool):
		if is_paused:
			AudioFX.stop_all()
		else:
			AudioFX.start_music(str(MUSIC_THEMES.get(game_id,"lobby")))
	)
	screen_root.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.modulate.a = 0.0
	var entrance := MotionKit.tween(screen)
	entrance.tween_property(screen, "modulate:a", 1.0, MotionKit.PAGE_FADE)
	current_screen = screen
	_screen_game = game_id
	_launch_modes[game_id] = target_mode
	if is_instance_valid(lobby_root):
		lobby_root.hide()
	AudioFX.start_music(str(MUSIC_THEMES.get(game_id,"lobby")))


func Close_previous_screen() -> void:
	if is_instance_valid(current_screen):
		current_screen.set_process(false)
		current_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
		current_screen.queue_free()
	current_screen = null
	if not _screen_game.is_empty():
		SaveStore.end_session(_screen_game)
	_screen_game = ""


func _return_to_lobby() -> void:
	var leaving := current_screen
	var leaving_game := _screen_game
	current_screen = null
	_screen_game = ""
	Speech.stop()
	AudioFX.stop_all()
	SaveStore.end_session(leaving_game)
	if is_instance_valid(leaving):
		leaving.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fade := MotionKit.tween(leaving)
		fade.tween_property(leaving, "modulate:a", 0.0, 0.16)
		await fade.finished
		if is_instance_valid(leaving):
			leaving.queue_free()
	_rebuild_lobby()
	if is_instance_valid(lobby_root):
		lobby_root.show()
	AudioFX.start_music("lobby")


func _show_game_help(game_id: String) -> void:
	var meta := ContentDB.game(game_id)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	for index in meta.get("guide", []).size():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.add_child(PlaygroundUI.chip(str(index + 1), PlaygroundUI.color(str(meta.accent))))
		row.add_child(PlaygroundUI.label(str(meta.guide[index]), 17, PlaygroundUI.INK_SOFT, 500, true))
		content.add_child(row)
	Speech.speak("%s玩法。%s" % [meta.title, " ".join(meta.guide)])
	_open_modal("%s怎么玩" % str(meta.title), content, [
		{"text": "再读一遍", "kind": "soft", "callback": func(): Speech.repeat()},
		{"text": "知道啦", "kind": "primary", "callback": func(): _close_top_modal()},
	], "给大小玩家")


func _show_random_game() -> void:
	var games := ContentDB.ordered_games(_game_order)
	if games.is_empty():
		return
	var result: Dictionary = games.pick_random()
	var content := VBoxContainer.new()
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 12)
	var icon := ArtLibrary.semantic_picture("shuffle", "ui", Vector2(74, 74))
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	content.add_child(icon)
	var title := PlaygroundUI.label("转盘转动中…", 32, PlaygroundUI.INK, 700)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(title)
	var subtitle := PlaygroundUI.label("看看今天停在哪一款", 16, PlaygroundUI.INK_SOFT, 500)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(subtitle)
	AudioFX.play("select")
	var random_layer := _open_modal("随机游戏", content, [
		{"text": "再转一次", "icon": "repeat", "kind": "soft", "callback": func(): _close_top_modal(); _show_random_game()},
		{"text": "就玩这个", "icon": "play", "kind": "primary", "callback": _play_random_result.bind(str(result.id))},
	], "今天玩什么？", false)
	var accept_button: Button
	for control in random_layer.find_children("*", "Button", true, false):
		if control is Button and control.text == "就玩这个":
			accept_button = control
			break
	if is_instance_valid(accept_button):
		accept_button.disabled = true
	for tick in 14:
		if not is_instance_valid(title):
			return
		var preview: Dictionary = games.pick_random()
		title.text = str(preview.title)
		AudioFX.play("tap")
		await get_tree().create_timer(0.07 + tick * 0.006).timeout
	if is_instance_valid(title):
		title.text = str(result.title)
		var old_icon := icon
		icon = ArtLibrary.semantic_picture("continue", "ui", Vector2(74, 74))
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		content.add_child(icon)
		content.move_child(icon,0)
		if is_instance_valid(old_icon):
			old_icon.queue_free()
		subtitle.text = "转盘停在这里，由你决定是否出发"
		if is_instance_valid(accept_button):
			accept_button.disabled = false
		AudioFX.play("win")


func _play_random_result(game_id: String) -> void:
	_close_top_modal()
	var meta := ContentDB.game(game_id)
	if meta.is_empty():
		return
	_open_game_picker(game_id)


func _reorder_game(from_id: String, to_id: String) -> void:
	var from_index := _game_order.find(from_id)
	if from_index < 0 or not (to_id in _game_order):
		return
	_game_order.remove_at(from_index)
	var target_index := _game_order.find(to_id)
	_game_order.insert(target_index if target_index >= 0 else _game_order.size(), from_id)
	SaveStore.set_lobby_order(_game_order)
	AudioFX.play("confirm")
	_rebuild_lobby()


func _move_game(game_id: String, direction: int) -> void:
	var index := _game_order.find(game_id)
	var target := clampi(index + direction, 0, _game_order.size() - 1)
	if index < 0 or target == index:
		return
	_game_order.remove_at(index)
	_game_order.insert(target, game_id)
	SaveStore.set_lobby_order(_game_order)
	AudioFX.play("select")
	_rebuild_lobby()


func _show_settings() -> void:
	var tint := Color("#99644f")
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 14)
	content.add_child(PlaygroundUI.label("声音与操作", 18, PlaygroundUI.INK, 700))
	var toggle_grid := GridContainer.new()
	toggle_grid.columns = 2
	toggle_grid.add_theme_constant_override("h_separation", 10)
	toggle_grid.add_theme_constant_override("v_separation", 10)
	content.add_child(toggle_grid)
	var settings := SaveStore.settings()
	var labels := {
		"soundOn": {"icon": "sound", "text": "音效"},
		"musicOn": {"icon": "music", "text": "背景音乐"},
		"speechOn": {"icon": "speech", "text": "中文朗读"},
		"hapticsOn": {"icon": "haptics", "text": "触感反馈"},
	}
	for key in ["soundOn", "musicOn", "speechOn", "hapticsOn"]:
		var state := "开" if bool(settings.get(key, true)) else "关"
		var entry: Dictionary = labels[key]
		var button := PlaygroundUI.semantic_icon_button(str(entry["icon"]), "%s：%s" % [str(entry["text"]), state], tint, Callable(), "soft")
		var toggle := func():
			var value := not bool(SaveStore.settings().get(key, true))
			SaveStore.set_setting(key, value)
			button.text = "%s：%s" % [str(entry["text"]), "开" if value else "关"]
			AudioFX.refresh_settings()
			Speech.stop()
		button.pressed.connect(toggle)
		button.custom_minimum_size = Vector2(0, 62)
		toggle_grid.add_child(button)
	var motion := PlaygroundUI.semantic_icon_button("play", "减少动态效果：" + ("开" if bool(settings.get("reduceMotion", false)) else "关"), tint, Callable(), "soft")
	motion.pressed.connect(func():
		var value := not bool(SaveStore.settings().get("reduceMotion", false))
		SaveStore.set_setting("reduceMotion", value)
		motion.text = "减少动态效果：" + ("开" if value else "关")
	)
	motion.custom_minimum_size.y = 60
	content.add_child(motion)
	content.add_child(PlaygroundUI.label("音量", 18, PlaygroundUI.INK, 700))
	content.add_child(NativeGameScreen.volume_controls(tint))
	var backup_info := SaveStore.external_backup_info()
	if not backup_info.is_empty():
		var restore := PlaygroundUI.semantic_icon_button(
			"undo",
			"恢复下载目录中的设置备份",
			tint,
			_restore_settings_backup,
			"soft"
		)
		restore.custom_minimum_size.y = 60
		content.add_child(restore)
	content.add_child(PlaygroundUI.button("家长工具：清空本机进度", tint, _confirm_clear_progress, "soft"))
	_open_modal("设置", content, [{"text": "关闭", "icon": "close", "kind": "primary", "callback": func(): _close_top_modal()}], "大厅与游戏共用", true, {
		"accent": tint,
		"width": 820.0,
		"fit_content": true,
	})


func _confirm_clear_progress() -> void:
	_open_modal("清空这台平板上的游戏进度？", PlaygroundUI.label("会清除已完成的关卡、评价、本款最佳、故事书签和收藏。声音、朗读、难度与大厅摆放不会改变。请家长继续操作。", 19, PlaygroundUI.INK_SOFT, 500, true), [
		{"text": "先保留", "kind": "primary", "callback": func(): _close_top_modal()},
		{"text": "确认清空", "icon": "undo", "kind": "soft", "callback": func(): SaveStore.clear_progress(); _close_top_modal(); _rebuild_lobby(); show_toast("本机进度已清空，声音和设置保留")},
	], "此操作不能恢复", true, {"accent": Color("#99644f")})


func _restore_settings_backup() -> void:
	if SaveStore.restore_external_backup():
		AudioFX.refresh_settings()
		_close_top_modal()
		_rebuild_lobby()
		show_toast("声音和显示设置已恢复")
		AudioFX.play("confirm")
	else:
		show_toast("设置备份无法读取")


func _on_update_available(info: Dictionary) -> void:
	_pending_update = info
	if is_instance_valid(lobby_root) and current_screen == null:
		show_toast("发现新版本，可在“应用工具”中查看")
		_rebuild_lobby()


func _on_update_error(message: String) -> void:
	if _manual_check:
		_manual_check = false
		show_toast(message)


func _on_check_finished(info: Dictionary) -> void:
	if _manual_check:
		var apk: Dictionary = info.get("apk", {})
		if int(apk.get("versionCode", 0)) <= UpdateService.app_version_code():
			show_toast("当前已经是最新版本")
		_manual_check = false


func _show_update_dialog() -> void:
	if _pending_update.is_empty():
		show_toast("当前已经是最新版本")
		return
	var apk: Dictionary = _pending_update.get("apk", {})
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	content.add_child(PlaygroundUI.label("新版本 %s（%s）" % [apk.get("versionName", ""), apk.get("versionCode", "")], 24, PlaygroundUI.INK, 700))
	if not str(apk.get("notes", "")).is_empty():
		content.add_child(PlaygroundUI.label(str(apk.get("notes", "")), 15, PlaygroundUI.INK_SOFT, 500, true))
	content.add_child(PlaygroundUI.label("请选择“更新”覆盖安装。声音、显示和大厅排序会保留，正在玩的这一局会结束。", 15, PlaygroundUI.INK_SOFT, 500, true))
	var actions := [
		{"text": "稍后更新", "kind": "soft", "callback": func(): _close_top_modal()},
	]
	if not UpdateService.install_permission_allowed():
		actions.append({"text": "允许安装更新", "kind": "soft", "callback": func(): UpdateService.open_install_permission_settings()})
	var download_action := func():
		_close_top_modal()
		show_toast("正在下载安装包…", 4.0)
		UpdateService.download_apk()
	actions.append({"text": "下载并安装", "kind": "primary", "callback": download_action})
	_open_modal("发现新版本", content, actions, "更新检测")


func _open_modal(
	title: String,
	content: Control,
	actions: Array,
	eyebrow: String = "",
	dismissible: bool = true,
	options: Dictionary = {}
) -> Control:
	if dialogs != null:
		# 统一走 DialogManager（全局弹窗栈），本地 modal_stack 只做镜像供返回键判断
		var opts := options.duplicate()
		opts["title"] = title
		opts["body"] = content
		opts["buttons"] = actions
		opts["eyebrow"] = eyebrow
		opts["dismissible"] = dismissible
		if not opts.has("accent"):
			opts["accent"] = Color("#167d74")
		if not opts.has("width"):
			opts["width"] = 840.0
		var managed: Control = dialogs.show_dialog(opts)
		modal_stack.append(managed)
		return managed
	var metrics := PlaygroundUI.layout_metrics(get_viewport_rect().size)
	var viewport_size := get_viewport_rect().size
	var layer := Control.new()
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.z_index = 120
	layer.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.12, 0.16, 0.13, 0.44)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(center)
	var card := PlaygroundUI.panel(PlaygroundUI.PAPER, 30, Color("#d8c9a9"), 2)
	var modal_width := minf(float(options.get("width", 780.0)), maxf(360.0, viewport_size.x - metrics.margin * 4.0))
	card.custom_minimum_size = Vector2(modal_width, 0.0)
	card.modulate.a = 0.0
	card.scale = Vector2(0.97, 0.97)
	center.add_child(card)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", int(options.get("separation", 13)))
	card.add_child(column)
	if not eyebrow.is_empty():
		column.add_child(PlaygroundUI.label(eyebrow, 13, Color("#167d74"), 700))
	column.add_child(PlaygroundUI.label(title, 31, PlaygroundUI.INK, 700, true))
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if bool(options.get("scroll", true)):
		var content_scroll := ScrollContainer.new()
		content_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		content_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
		content_scroll.add_child(content)
		var max_height := minf(float(options.get("max_content_height", 430.0)), viewport_size.y * 0.46)
		var desired_content_height := clampf(content.get_combined_minimum_size().y + 8.0, 72.0, max_height)
		content_scroll.custom_minimum_size.y = desired_content_height
		column.add_child(content_scroll)
	else:
		column.add_child(content)
	if not actions.is_empty():
		var action_row := HFlowContainer.new()
		action_row.alignment = FlowContainer.ALIGNMENT_END
		action_row.add_theme_constant_override("separation", 10)
		for action in actions:
			var button := PlaygroundUI.button(str(action.text), Color("#167d74"), action.callback, str(action.get("kind", "primary")))
			button.custom_minimum_size.x = 132
			action_row.add_child(button)
		column.add_child(action_row)
	modal_root.add_child(layer)
	modal_stack.append(layer)
	card.resized.connect(func(): card.pivot_offset = Vector2(card.size.x * 0.5, 0))
	var animation := MotionKit.tween(self)
	animation.set_parallel(true)
	animation.tween_property(card, "modulate:a", 1.0, MotionKit.MODAL_IN)
	animation.tween_property(card, "scale", Vector2.ONE, MotionKit.MODAL_IN).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return layer


func _close_top_modal() -> void:
	if modal_stack.is_empty():
		return
	var layer: Control = modal_stack.back()
	if dialogs != null and dialogs.owns_layer(layer):
		dialogs.close_layer(layer)
		return
	modal_stack.erase(layer)
	if not is_instance_valid(layer):
		return
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MotionKit.fade_out_and_free(layer, self, MotionKit.MODAL_OUT)


func show_toast(message: String, seconds: float = 2.4) -> void:
	if dialogs != null:
		dialogs.show_toast(message, seconds)
		return
	var toast := PlaygroundUI.panel(Color(0.15, 0.18, 0.16, 0.92), 15, Color.TRANSPARENT)
	toast.z_index = 200
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast.position = Vector2(0, 72)
	toast.add_child(PlaygroundUI.label(message, 15, Color.WHITE, 700))
	add_child(toast)
	toast.modulate.a = 0.0
	var tween := MotionKit.tween(self)
	tween.tween_property(toast, "modulate:a", 1.0, 0.14)
	tween.tween_interval(seconds)
	tween.tween_property(toast, "modulate:a", 0.0, 0.25)
	tween.tween_callback(toast.queue_free)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if current_screen != null:
			return
		if dialogs != null and dialogs.has_open_dialog():
			dialogs.close_top(true)
		elif is_instance_valid(_picker_page):
			_close_game_picker()
		elif sorting:
			_toggle_lobby_sort()
		elif not modal_stack.is_empty():
			if bool(modal_stack.back().get_meta("dismissible", true)):
				_close_top_modal()
		else:
			_confirm_exit_app()
		get_viewport().set_input_as_handled()


func _on_dialog_closed(layer: Control) -> void:
	Speech.stop()
	modal_stack.erase(layer)


func _on_card_sort_started(game_id: String, global_pos: Vector2) -> void:
	if not sorting or dialogs.has_open_dialog():
		return
	for card in card_grid.get_children():
		if card is LobbyGameCard and card.game_id == game_id:
			_sort_drag_card = card
			break
	if not is_instance_valid(_sort_drag_card):
		return
	if scroll is SmoothScrollContainer:
		scroll.cancel_gesture()
	_drag_pointer = global_pos
	var started := _sort_drag.begin(game_id, func():
		var ghost := PlaygroundUI.panel(PlaygroundUI.PAPER, 24, _sort_drag_card.accent, 2)
		ghost.custom_minimum_size = Vector2(240, 90)
		ghost.size = ghost.custom_minimum_size
		ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ghost.add_child(PlaygroundUI.label(str(_sort_drag_card.game.get("title", "游戏")), 24, _sort_drag_card.accent, 700))
		return ghost
	, {"start": global_pos, "hit_test": _sort_hit_test, "on_drop": _sort_drop, "on_cancel": _clear_sort_visuals})
	if not started:
		_sort_drag_card.cancel_gesture()
		_clear_sort_visuals()
		return
	_sort_drag_card.modulate.a = 0.45
	_insert_line = ColorRect.new()
	_insert_line.color = _sort_drag_card.accent
	_insert_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal_root.add_child(_insert_line)
	_update_insert_line()


func _on_card_sort_moved(_game_id: String, global_pos: Vector2) -> void:
	_drag_pointer = global_pos
	_sort_drag.move_to(global_pos)
	_update_insert_line()


func _on_card_sort_ended(_game_id: String, global_pos: Vector2) -> void:
	_sort_drag.drop(global_pos)


func _sort_hit_test(global_pos: Vector2) -> Variant:
	if not is_instance_valid(card_grid) or not scroll.get_global_rect().has_point(global_pos):
		return null
	for card in card_grid.get_children():
		if card is LobbyGameCard and card != _sort_drag_card and card.get_global_rect().has_point(global_pos):
			return card.game_id
	return null


func _update_insert_line() -> void:
	if not is_instance_valid(_insert_line):
		return
	var target: Variant = _sort_hit_test(_drag_pointer)
	_insert_line.visible = target != null
	if target == null:
		return
	for card in card_grid.get_children():
		if card is LobbyGameCard and card.game_id == target:
			var rect: Rect2 = card.get_global_rect()
			var insert_after := _sort_insert_after(rect)
			var line_x := rect.end.x + 2.0 if insert_after else rect.position.x - 7.0
			_insert_line.position = modal_root.get_global_transform_with_canvas().affine_inverse() * Vector2(line_x, rect.position.y)
			_insert_line.size = Vector2(5, rect.size.y)
			return


func _sort_auto_scroll(delta: float) -> void:
	if not is_instance_valid(scroll):
		_cancel_sort_drag()
		return
	var rect := scroll.get_global_rect()
	var direction := 0.0
	if _drag_pointer.y < rect.position.y + 64.0:
		direction = -1.0
	elif _drag_pointer.y > rect.end.y - 64.0:
		direction = 1.0
	scroll.scroll_vertical += roundi(direction * 560.0 * delta)
	_sort_drag.move_to(_drag_pointer)
	_update_insert_line()


func _sort_drop(payload: Variant, _position: Vector2, target: Variant) -> void:
	_clear_sort_visuals()
	if target == null or payload == target:
		return
	var from := _game_order.find(str(payload))
	if from < 0:
		return
	var insert_after := false
	for card in card_grid.get_children():
		if card is LobbyGameCard and card.game_id == str(target):
			var rect: Rect2 = (card as LobbyGameCard).get_global_rect()
			insert_after = _sort_insert_after(rect)
			break
	_game_order.remove_at(from)
	var target_index := _game_order.find(str(target))
	if target_index < 0:
		target_index = _game_order.size() - 1
	_game_order.insert(target_index + (1 if insert_after else 0), str(payload))
	SaveStore.set_lobby_order(_game_order)
	for index in _game_order.size():
		for card in card_grid.get_children():
			if card is LobbyGameCard and card.game_id == _game_order[index]:
				card_grid.move_child(card, index)
				break


func _sort_insert_after(rect: Rect2) -> bool:
	return _drag_pointer.y > rect.get_center().y + rect.size.y * 0.18 or (
		absf(_drag_pointer.y - rect.get_center().y) <= rect.size.y * 0.32
		and _drag_pointer.x > rect.get_center().x
	)


func _clear_sort_visuals() -> void:
	if is_instance_valid(_sort_drag_card):
		_sort_drag_card.modulate = Color.WHITE
		_sort_drag_card.cancel_gesture()
	_sort_drag_card = null
	if is_instance_valid(_insert_line):
		_insert_line.queue_free()
	_insert_line = null


func _cancel_sort_drag() -> void:
	if is_instance_valid(_sort_drag) and _sort_drag.active:
		_sort_drag.cancel()
	_clear_sort_visuals()


func _confirm_exit_app() -> void:
	var content := VBoxContainer.new()
	content.add_child(PlaygroundUI.label("正在玩的这一局会在退出后结束。声音和大厅排序会保留。确定要关闭童心游乐场吗？", 17, PlaygroundUI.INK_SOFT, 500, true))
	_open_modal("退出应用？", content, [
		{"text": "继续玩", "kind": "soft", "callback": func(): _close_top_modal()},
		{"text": "退出", "kind": "primary", "callback": _quit_after_save},
	], "返回键")


func _quit_after_save() -> void:
	SaveStore.flush()
	get_tree().quit()
