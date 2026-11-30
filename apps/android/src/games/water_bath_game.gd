class_name NativeWaterBathGame
extends NativeGameScreen

const RULES = preload("res://src/games/water_bath_rules.gd")
const FIELD = preload("res://src/ui/water_bath_field.gd")
const TOOL_NAMES := {"vacuum": "集水器", "dropper": "滴水器", "absorber": "吸水器"}
const VARIANT_NAMES := {"normal": "经典引水", "avoid": "避开小鸭", "upside_down": "颠倒挑战", "driller": "钻头挑战", "melody": "五音小鸭", "guest_star": "角色客串", "duck_swap": "换色小鸭"}

var engine = RULES.new()
var field: WaterBathField
var portrait: WaterBathField
var view := "map"
var _catalog: Dictionary = {}
var _levels: Array[Dictionary] = []
var _saved_progress: Dictionary = {"levels": {}, "collections": []}
var _save_clock := 0.0
var _result_visible := false
var _terminal_shown := false
var _active_tool := ""
var _stroke_saved := false
var _observed_ducks := -1
var _level_label: Label
var _goal_label: Label
var _duck_label: Label
var _phase_label: Label
var _timer_label: Label
var _hint_label: Label
var _start_button: Button
var _tool_buttons: Dictionary = {}


func _ready() -> void:
	game_id = "water_bath"
	mode_id = "adventure"
	if str(game_meta.get("title", "")).is_empty():
		game_meta.title = "小鳄鱼爱洗澡"
	accent = PlaygroundUI.color(str(game_meta.get("accent", "#087fca")))
	_catalog = ContentDB.water_bath_data.duplicate(true)
	for raw in _catalog.get("levels", []):
		if raw is Dictionary and not str(raw.get("id", "")).is_empty():
			_levels.append(raw)
	SaveStore.set_context(game_id, mode_id, players.map(func(player): return str(player.id)))
	build_shell()
	pause_changed.connect(_on_pause_changed)
	var stored := SaveStore.load_state(game_id, players.map(func(player): return str(player.id)))
	if not players.is_empty():
		var learning := SaveStore.learning(str(players[0].id), game_id, mode_id)
		_saved_progress = RULES.merge_progress(learning.get("waterBathProgress", {}), RULES.progress_from_snapshot(stored, str(players[0].id)))
	var restored := false
	if not stored.is_empty():
		restored = engine.restore(stored)
	if restored:
		players = engine.state.players.duplicate(true)
		session_id = str(engine.state.get("sessionId", ""))
		_saved_progress = RULES.merge_progress(_saved_progress, engine.state.get("progress", {}))
		engine.state.progress = _saved_progress.duplicate(true)
		view = str(stored.get("view", "board"))
		if view == "board" and engine.available():
			_build_board()
			_refresh()
		else:
			_show_map()
	else:
		engine.state = {}
		_show_map()
		if not stored.is_empty():
			call_deferred("show_toast", "上次的水流状态没有完整恢复，关卡成绩已保留，请从地图重新进入。", 4.0)


func _show_initial_resume_pause() -> void:
	if view == "board" and engine.available():
		super._show_initial_resume_pause()


func preview_ready() -> void:
	_refresh()


func _progress() -> Dictionary:
	var value: Variant = engine.state.get("progress", _saved_progress)
	return value if value is Dictionary else _saved_progress


func _show_map() -> void:
	if is_instance_valid(field):
		field.cancel_gesture()
	view = "map"
	_result_visible = false
	field = null
	portrait = null
	Speech.stop()
	PlaygroundUI.clear(content_root)
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 12)
	var title := PlaygroundUI.label("小鳄鱼的地下水世界", 32, accent, 700, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	heading.add_child(PlaygroundUI.semantic_icon_button("favorite", "收藏", accent, _show_collections, "soft"))
	heading.add_child(PlaygroundUI.semantic_icon_button("rules", "怎么玩", accent, show_help, "soft"))
	content_root.add_child(heading)
	var source_note := PlaygroundUI.label(_catalog_note(), 18, PlaygroundUI.INK_SOFT, 500, true)
	content_root.add_child(source_note)
	if not engine.available():
		var notice := PlaygroundUI.panel(Color("#fff9ed"), 18, Color("#d9c9a8"), 2)
		notice.add_child(PlaygroundUI.label("流体内核尚未编译。关卡与玩法资料可以查看，安装包含 ARM64 流体内核的版本后才能进入水流实验。", 19, PlaygroundUI.INK, 600, true))
		content_root.add_child(notice)
	var scroll := SmoothScrollContainer.create() as ScrollContainer
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 18)
	scroll.add_child(rows)
	content_root.add_child(scroll)
	var original_levels: Array[Dictionary] = []
	var sample_levels: Array[Dictionary] = []
	for level in _levels:
		if _is_sample(level):
			sample_levels.append(level)
		else:
			original_levels.append(level)
	if original_levels.is_empty():
		rows.add_child(_empty_original_card())
	else:
		_build_chapter_rows(rows, original_levels, false)
	if not sample_levels.is_empty():
		_build_chapter_rows(rows, sample_levels, true)
	if _levels.is_empty():
		rows.add_child(PlaygroundUI.label("尚未导入经过核对的关卡数据。", 22, PlaygroundUI.INK_SOFT, 600, true))
	_save("查看引水地图")


func _catalog_note() -> String:
	return str(_catalog.get("notice", "挖开泥土，让水流进浴室。物理样章用于体验引水机制，原版关卡会按核对后的资料单独导入。"))


func _empty_original_card() -> Control:
	var card := PlaygroundUI.panel(Color("#eef8fc"), 24, Color("#a8cddd"), 2)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	body.add_child(PlaygroundUI.label("原版关卡资料待导入", 25, accent, 700, true))
	body.add_child(PlaygroundUI.label("地图不使用自编关卡冒充原作。完整章节、关卡几何和机关数据核对后，会出现在这里。", 18, PlaygroundUI.INK_SOFT, 500, true))
	card.add_child(body)
	return card


func _is_sample(level: Dictionary) -> bool:
	var provenance: Variant = level.get("provenance", {})
	var source := str(provenance.get("kind", provenance.get("type", ""))) if provenance is Dictionary else str(provenance)
	return bool(level.get("sample", false)) or bool(level.get("prototype", false)) or str(level.get("id", "")).begins_with("sample") or str(level.get("chapter", "")).contains("sample") or source in ["original", "original_sample", "prototype", "sample", "physics_sample", "independent-sample"]


func _build_chapter_rows(parent: VBoxContainer, levels: Array[Dictionary], samples: bool) -> void:
	var groups := {}
	var chapter_order: Array[String] = []
	for level in levels:
		var chapter := str(level.get("chapter", "物理样章" if samples else "地下水世界"))
		if not groups.has(chapter):
			groups[chapter] = []
			chapter_order.append(chapter)
		groups[chapter].append(level)
	for chapter in chapter_order:
		var title := "物理样章 · " + _chapter_title(chapter) if samples else _chapter_title(chapter)
		parent.add_child(PlaygroundUI.label(title, 26, accent, 700, true))
		var grid := GridContainer.new()
		grid.columns = 3 if get_viewport_rect().size.x >= 1300 else 2
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", 14)
		grid.add_theme_constant_override("v_separation", 14)
		parent.add_child(grid)
		for level in groups[chapter]:
			grid.add_child(_level_card(level, samples))


func _chapter_title(identifier: String) -> String:
	for chapter in _catalog.get("chapters", []):
		if chapter is Dictionary and str(chapter.get("id", "")) == identifier:
			return str(chapter.get("title", chapter.get("name", identifier)))
	return identifier


func _level_card(level: Dictionary, samples: bool) -> Control:
	var identifier := str(level.id)
	var progress: Dictionary = _progress().get("levels", {}).get(identifier, {})
	var unlocked := _level_unlocked(identifier)
	var current := str(engine.state.get("levelId", "")) == identifier and str(engine.state.get("phase", "")) in ["ready", "playing"]
	var status := "接着引水" if current else "已通关 · %s 只鸭子" % int(progress.get("ducks", 0)) if bool(progress.get("cleared", false)) else "可以挑战" if unlocked else "先完成前一关"
	var card := PlaygroundUI.semantic_icon_button("continue" if current else "play" if unlocked else "lock", "%s\n%s" % [str(level.get("title", identifier)), status], accent, func(): _open_level_options(level), "primary" if current else "soft", 21)
	card.custom_minimum_size = Vector2(0, 130)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.disabled = not unlocked
	card.tooltip_text = "物理样章" if samples else str(level.get("description", ""))
	return card


func _level_unlocked(identifier: String) -> bool:
	for index in _levels.size():
		var level := _levels[index]
		if str(level.id) != identifier:
			continue
		if index == 0 or bool(level.get("unlocked", false)):
			return true
		var previous := _levels[index - 1]
		if _is_sample(previous) != _is_sample(level):
			return true
		return bool(_progress().get("levels", {}).get(str(previous.id), {}).get("cleared", false))
	return false


func _open_level_options(level: Dictionary) -> void:
	if not _level_unlocked(str(level.id)):
		return
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.add_child(PlaygroundUI.label(str(level.get("description", "挖开泥土，收集鸭子，把足够的清水送进浴室。")), 20, PlaygroundUI.INK, 500, true))
	if _is_sample(level):
		body.add_child(PlaygroundUI.label("这是本项目的物理样章，关卡布局为原创实验场景。", 17, PlaygroundUI.INK_SOFT, 500, true))
	var variants: Array[String] = []
	for raw in level.get("variants", []):
		var identifier := str(raw.get("id", "")) if raw is Dictionary else str(raw)
		if not identifier.is_empty() and identifier not in variants:
			variants.append(identifier)
	for variant in variants:
		var button := PlaygroundUI.semantic_icon_button("play", str(VARIANT_NAMES.get(variant, variant)), accent, func(): _close_top_modal(); _request_start(level, variant), "primary" if variant == "normal" else "soft", 21)
		button.custom_minimum_size.y = 60
		button.disabled = not engine.available()
		body.add_child(button)
	if not engine.available():
		body.add_child(PlaygroundUI.label("当前安装缺少流体内核，暂时无法开始。", 18, PlaygroundUI.INK_SOFT, 600, true))
	open_modal(str(level.get("title", "引水挑战")), body, [{"text": "返回地图", "icon": "back", "kind": "soft", "callback": _close_top_modal}], "选择挑战")


func _request_start(level: Dictionary, variant: String) -> void:
	if not engine.available():
		return
	var same_level := str(engine.state.get("levelId", "")) == str(level.id) and str(engine.state.get("variant", "normal")) == variant
	if same_level and str(engine.state.get("phase", "")) in ["ready", "playing"]:
		_build_board()
		_save("继续引水")
		return
	if str(engine.state.get("phase", "")) in ["ready", "playing"]:
		var body := PlaygroundUI.label("当前水流已经保存。进入另一个关卡后，本局水流会重新开始，已收集的通关成绩继续保留。", 20, PlaygroundUI.INK, 500, true)
		open_modal("换一个地下水世界？", body, [
			{"text": "继续本关", "icon": "continue", "kind": "soft", "callback": func(): _close_top_modal(); _build_board()},
			{"text": "进入新关", "icon": "next", "kind": "primary", "callback": func(): _close_top_modal(); _start_level(level, variant)},
		])
		return
	_start_level(level, variant)


func _start_level(level: Dictionary, variant: String) -> void:
	var progress := _progress().duplicate(true)
	var tuning: Dictionary = ContentDB.tuning.get("games", {}).get(game_id, {})
	engine.create_session({
		"gameId": game_id, "modeId": mode_id, "players": players.duplicate(true),
		"level": level, "variant": variant, "tuning": tuning,
		"progress": progress, "seed": Time.get_ticks_usec(),
	})
	if str(engine.state.get("phase", "")) in ["unavailable", "invalid"]:
		_saved_progress = progress
		_show_map()
		show_toast("这一关尚未准备好，已有成绩会继续保留。", 3.5)
		return
	_terminal_shown = false
	_result_visible = false
	_active_tool = ""
	_observed_ducks = -1
	_save_clock = 0.0
	session_id = str(engine.state.get("sessionId", ""))
	_build_board()
	_save("开始引水")


func _build_board() -> void:
	view = "board"
	PlaygroundUI.clear(content_root)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_root.add_child(row)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 195
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 0.32
	left.add_theme_constant_override("separation", 12)
	row.add_child(left)
	var definition: Dictionary = engine.state.get("level", {})
	_level_label = PlaygroundUI.label(str(definition.get("title", "引水小世界")), 26, accent, 700, true)
	left.add_child(_level_label)
	left.add_child(PlaygroundUI.label("物理样章" if _is_sample(definition) else _chapter_title(str(definition.get("chapter", ""))), 17, PlaygroundUI.INK_SOFT, 500, true))
	left.add_child(PlaygroundUI.label(str(VARIANT_NAMES.get(str(engine.state.get("variant", "normal")), "经典引水")), 19, accent, 600, true))
	portrait = FIELD.new()
	portrait.portrait_only = true
	portrait.engine = engine
	portrait.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(portrait)
	_phase_label = PlaygroundUI.label("", 23, accent, 700, true)
	left.add_child(_phase_label)
	_goal_label = PlaygroundUI.label("", 20, PlaygroundUI.INK, 600, true)
	left.add_child(_goal_label)
	field = FIELD.new()
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.size_flags_stretch_ratio = 1.0
	field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	field.accent = accent
	field.soft = Color("#def6ff")
	field.dig_requested.connect(_on_dig)
	field.device_requested.connect(_on_device)
	field.tool_requested.connect(_on_tool_point)
	field.camera_changed.connect(_on_camera_changed)
	row.add_child(field)
	field.bind(engine)
	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 190
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 0.27
	right.add_theme_constant_override("separation", 12)
	row.add_child(right)
	_duck_label = PlaygroundUI.label("", 23, accent, 700, true)
	right.add_child(_duck_label)
	_timer_label = PlaygroundUI.label("", 19, PlaygroundUI.INK_SOFT, 600, true)
	right.add_child(_timer_label)
	_start_button = PlaygroundUI.semantic_icon_button("play", "放水开始", accent, _start_water, "primary", 22)
	_start_button.custom_minimum_size.y = 60
	right.add_child(_start_button)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(spacer)
	if _world_height(definition) > 18.0 and not definition.has("rush"):
		right.add_child(PlaygroundUI.semantic_icon_button("back", "查看上方", accent, func(): field.pan_camera(-1), "soft", 19))
		right.add_child(PlaygroundUI.semantic_icon_button("next", "查看下方", accent, func(): field.pan_camera(1), "soft", 19))
	_hint_label = PlaygroundUI.label("", 18, PlaygroundUI.INK_SOFT, 500, true)
	right.add_child(_hint_label)
	right.add_child(PlaygroundUI.semantic_icon_button("hint", "分步提示", accent, _hint, "soft", 21))
	var tool_row := HBoxContainer.new()
	tool_row.add_theme_constant_override("separation", 10)
	content_root.add_child(tool_row)
	_tool_buttons.clear()
	for kind in ["vacuum", "dropper", "absorber"]:
		var button := PlaygroundUI.semantic_icon_button("game", str(TOOL_NAMES[kind]), accent, func(): _select_tool(kind), "soft", 20)
		button.custom_minimum_size.y = 56
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tool_row.add_child(button)
		_tool_buttons[kind] = button
	tool_row.add_child(PlaygroundUI.semantic_icon_button("erase", "挖土", accent, func(): _select_tool(""), "soft", 20))
	_refresh()


func _world_height(level: Dictionary) -> float:
	var world: Variant = level.get("world", {})
	if world is Dictionary:
		return float(world.get("height", 18))
	if world is Array and world.size() >= 2:
		return float(world[1])
	return float(level.get("height", 18))


func _process(delta: float) -> void:
	super._process(delta)
	if view != "board" or paused or is_input_blocked() or not engine.available():
		return
	var phase := str(engine.state.get("phase", ""))
	if phase == "playing":
		engine.tick(delta)
		_save_clock += delta
		if _save_clock >= 2.0:
			_save_clock = 0.0
			_save("水流自动保存")
	_refresh()
	if str(engine.state.get("phase", "")) in ["finished", "failed"] and not _terminal_shown:
		_terminal_shown = true
		_save("引水挑战结算")
		call_deferred("_show_result")


func _refresh() -> void:
	if view != "board" or not is_instance_valid(field):
		return
	var phase := str(engine.state.get("phase", ""))
	var duck_count := 0
	var duck_states: Dictionary = engine.state.get("ducks", {})
	for value in duck_states.values():
		if value is Dictionary and bool(value.get("complete", false)):
			duck_count += 1
	if _observed_ducks >= 0 and duck_count > _observed_ducks and str(engine.state.get("variant", "normal")) != "avoid":
		SfxMap.play(&"success")
		Speech.speak("收集到一只小鸭。", "water-bath-duck")
		_save("收集小鸭已保存")
	_observed_ducks = duck_count
	var level: Dictionary = engine.state.get("level", {})
	var goal: Dictionary = level.get("goal", {})
	var goal_required := int(goal.get("capacity", 0))
	_duck_label.text = "鸭子 %s / %s" % [duck_count, level.get("ducks", []).size()]
	var target_name: String = str({0: "清水", 1: "紫色清洁水", 2: "蒸汽", 3: "软泥", 4: "泥水"}.get(int(goal.get("material", 0)), "清水"))
	_goal_label.text = "%s目标\n%s / %s" % [target_name, int(engine.state.get("goalAmount", 0)), goal_required]
	_phase_label.text = {"ready": "准备好再放水", "playing": "小鳄鱼等水来", "finished": "洗澡时间到啦", "failed": "再试一条水路"}.get(phase, "正在准备")
	var elapsed := int(float(engine.state.get("elapsed", 0.0)))
	_timer_label.text = "%02d:%02d" % [int(elapsed / 60), elapsed % 60]
	_start_button.visible = phase == "ready"
	for kind in _tool_buttons:
		var button: Button = _tool_buttons[kind]
		button.text = ("已选 · " if _active_tool == kind else "") + str(TOOL_NAMES[kind])
		button.disabled = phase not in ["ready", "playing"]
	field.selected_tool = _active_tool
	field.brush_radius = float(engine.state.get("tuning", {}).get("digRadius", 0.34))
	if level.has("rush"):
		field.camera_y = float(engine.state.get("cameraY", field.camera_y))
	field.set_interaction_enabled(phase in ["ready", "playing"] and not paused and not is_input_blocked())
	field.refresh()
	if is_instance_valid(portrait):
		portrait.queue_redraw()


func _start_water() -> void:
	_apply_action({"type": "start"}, "开始放水")


func _on_dig(start: Vector2, finish: Vector2, radius: float, finished: bool) -> void:
	if paused or is_input_blocked():
		return
	var response: Dictionary = engine.handle_input({"type": "dig", "from": [start.x, start.y], "to": [finish.x, finish.y], "radius": radius, "finished": finished})
	if bool(response.get("ok", false)):
		field.refresh(true)
		if not _stroke_saved or finished:
			_save("挖土路径已保存")
			_stroke_saved = true
	elif finished:
		_save("挖土结束保存")
	if finished:
		SaveStore.flush()
		SfxMap.play(&"move")
		_stroke_saved = false


func _on_device(identifier: String) -> void:
	_apply_action({"type": "gate", "id": identifier}, "机关状态已保存")


func _select_tool(kind: String) -> void:
	if paused or is_input_blocked():
		return
	if is_instance_valid(field):
		field.cancel_gesture()
	_active_tool = "" if kind == _active_tool else kind
	SfxMap.play(&"select")
	if not _active_tool.is_empty():
		show_toast("%s已就位，点一下水流位置即可使用。" % str(TOOL_NAMES[_active_tool]), 3.0)
	_refresh()


func _on_tool_point(kind: String, point: Vector2) -> void:
	_apply_action({"type": "tool", "kind": kind, "point": [point.x, point.y]}, "引水工具操作已保存")


func _apply_action(action: Dictionary, note: String) -> void:
	if paused or is_input_blocked() or not engine.available():
		return
	var response: Dictionary = engine.handle_input(action)
	if not bool(response.get("ok", false)):
		SfxMap.play(&"error")
		var message := str(response.get("message", "这个位置暂时不能操作。"))
		show_toast(message)
		return
	SfxMap.play(&"select")
	_save(note)
	_refresh()


func _hint() -> void:
	if paused or is_input_blocked():
		return
	var response: Dictionary = engine.handle_input({"type": "hint"})
	if not bool(response.get("ok", false)):
		show_toast(str(response.get("message", "这一关还没有提示资料。")))
		return
	var message := str(response.get("message", "沿着提示圈出的地方想一想水会往哪里走。"))
	_hint_label.text = message
	var level: Dictionary = engine.state.get("level", {})
	var steps: Array = level.get("hintSteps", [])
	var hint_index := clampi(int(engine.state.get("hintIndex", 1)) - 1, 0, maxi(0, steps.size() - 1))
	if not steps.is_empty() and steps[hint_index] is Dictionary:
		field.hint_points = steps[hint_index].get("points", [])
	elif hint_index > 0:
		field.hint_points = []
		for point in level.get("hintPath", []):
			if point is Dictionary:
				field.hint_points.append([float(point.get("x", 0)), float(point.get("y", 0))])
	_save("分步提示已保存")
	SfxMap.play(&"select")
	Speech.speak(message, "water-bath-hint")
	_refresh()


func _on_camera_changed(value: float) -> void:
	engine.state.cameraY = value
	_save("长关卡位置已保存")


func _on_pause_changed(value: bool) -> void:
	if is_instance_valid(field):
		field.cancel_gesture()
	engine.clear_accumulator()
	_save_clock = 0.0
	if value:
		_save("引水暂停保存")
	_refresh()


func _extra_pause_actions() -> Array:
	return [
		{"text": "关卡地图", "icon": "game", "kind": "soft", "callback": _map_from_pause},
		{"text": "收藏册", "icon": "favorite", "kind": "soft", "callback": _show_collections},
	]


func _map_from_pause() -> void:
	_save("返回引水地图")
	_suppress_resume_on_close = true
	_close_all_game_dialogs()
	paused = false
	_pause_root_layer = null
	_resume_on_start = false
	MotionKit.set_paused_tree(self, false)
	pause_changed.emit(false)
	_show_map()


func _confirm_restart() -> void:
	var level: Dictionary = engine.state.get("level", {})
	if level.is_empty():
		show_toast("先从地图选择一个关卡。")
		return
	var variant := str(engine.state.get("variant", "normal"))
	var body := PlaygroundUI.label("重新放好这一关的泥土和水滴。已经完成的关卡、鸭子纪录和收藏都会保留。", 20, PlaygroundUI.INK, 500, true)
	open_modal("重新引水？", body, [
		{"text": "继续本局", "icon": "continue", "kind": "soft", "callback": _close_top_modal},
		{"text": "重新开始", "icon": "restart", "kind": "primary", "callback": _restart_level.bind(level, variant)},
	])


func _restart_level(level: Dictionary, variant: String) -> void:
	_suppress_resume_on_close = true
	_close_all_game_dialogs()
	paused = false
	_pause_root_layer = null
	_resume_on_start = false
	MotionKit.set_paused_tree(self, false)
	pause_changed.emit(false)
	_start_level(level, variant)


func _show_collections() -> void:
	var progress := _progress()
	var totals := 0
	var cleared := 0
	for value in progress.get("levels", {}).values():
		if value is Dictionary:
			totals += int(value.get("ducks", 0))
			cleared += 1 if bool(value.get("cleared", false)) else 0
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.add_child(PlaygroundUI.label("已完成 %s 关 · 收集 %s 只鸭子" % [cleared, totals], 25, accent, 700, true))
	var collected: Array = progress.get("collections", [])
	if collected.is_empty():
		body.add_child(PlaygroundUI.label("收藏架还是空的。关卡中遇到收藏物时，把它找出来带回小浴室。", 20, PlaygroundUI.INK_SOFT, 500, true))
	else:
		for item in collected:
			var copy := str(item.get("title", item.get("id", "小收藏"))) if item is Dictionary else _collection_title(str(item))
			body.add_child(PlaygroundUI.label(copy, 22, PlaygroundUI.INK, 600, true))
	open_modal("小浴室收藏册", body, [{"text": "收好收藏册", "icon": "close", "kind": "primary", "callback": _close_top_modal}], "本机收藏")


func _collection_title(identifier: String) -> String:
	for item in _catalog.get("collections", []):
		if item is Dictionary and str(item.get("id", "")) == identifier:
			return str(item.get("title", identifier))
	var parts := identifier.split(":")
	if parts.size() >= 2:
		for level in _levels:
			if str(level.id) == parts[0]:
				return "%s · %s纪念" % [str(level.get("title", "引水小世界")), str(VARIANT_NAMES.get(parts[1], "引水"))]
	return "水路小纪念"


func _show_result() -> void:
	if _result_visible or str(engine.state.get("phase", "")) not in ["finished", "failed"]:
		return
	_result_visible = true
	_record_result()
	_save("引水结果已保存")
	var result: Dictionary = engine.result()
	var success := bool(result.get("cleared", false))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	body.add_child(ArtLibrary.semantic_picture("check" if success else "restart", "ui", Vector2(68, 68)))
	body.add_child(PlaygroundUI.label("小鳄鱼洗上澡啦！" if success else "换一条水路再试试", 29, accent, 700, true))
	body.add_child(PlaygroundUI.label("鸭子 %s / %s · 得分 %s" % [int(result.get("ducks", 0)), int(result.get("totalDucks", 3)), int(result.get("score", 0))], 23, PlaygroundUI.INK, 600, true))
	var reason := str(result.get("reason", "清水已经顺利流到浴室。" if success else "清水还没有达到洗澡需要的水量。"))
	body.add_child(PlaygroundUI.label(reason, 20, PlaygroundUI.INK_SOFT, 500, true))
	var level: Dictionary = engine.state.get("level", {}).duplicate(true)
	var variant := str(engine.state.get("variant", "normal"))
	open_modal("引水挑战完成" if success else "小鳄鱼再等一等", body, [
		{"text": "回看水路", "icon": "back", "kind": "soft", "callback": func(): _result_visible = false; _close_top_modal()},
		{"text": "再试本关", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); _start_level(level, variant)},
		{"text": "关卡地图", "icon": "game", "kind": "primary", "callback": func(): _close_top_modal(); _show_map()},
	], SaveStore.save_status_text(), false)
	SfxMap.play(&"win" if success else &"error")
	Speech.speak("小鳄鱼洗上澡啦，收集了%s只鸭子。" % int(result.get("ducks", 0)) if success else reason, "water-bath-result")


func _record_result() -> void:
	if players.is_empty() or bool(engine.state.get("reported", false)):
		return
	var result: Dictionary = engine.result()
	if result.is_empty():
		return
	var success := bool(result.get("cleared", false))
	var skills := {"logic": {"correct": 1 if success else 0, "answered": 1}, "science": {"correct": 1 if success else 0, "answered": 1}}
	var recorded := SaveStore.record_outcome(str(players[0].id), game_id, "win" if success else "loss", int(result.get("score", 0)), 0, 0, skills, str(engine.state.get("sessionId", "")))
	if recorded:
		engine.state.reported = true


func _save(note: String = "引水自动保存", resume: bool = true) -> void:
	if players.is_empty() or engine.state.is_empty() or str(engine.state.get("phase", "")) not in ["ready", "playing", "finished", "failed"]:
		return
	engine.state.view = view
	if is_instance_valid(field) and not engine.state.get("level", {}).has("rush"):
		engine.state.cameraY = field.camera_y
	_saved_progress = _progress().duplicate(true)
	var learning := SaveStore.learning(str(players[0].id), game_id, mode_id)
	learning.waterBathProgress = RULES.merge_progress(learning.get("waterBathProgress", {}), _saved_progress)
	SaveStore.set_context(game_id, mode_id, players.map(func(player): return str(player.id)))
	SaveStore.save_state(game_id, str(players[0].id), engine.snapshot(), note, resume)


func begin_lesson(force: bool = false) -> void:
	if not force:
		return
	if not paused:
		_open_pause_tools()
	lesson_texts = [
		"按住泥土慢慢划出一条路，水就会开始流动。普通挑战中岩石不能挖。",
		"清水往低处流，蒸汽往高处飘。看清机关，再决定先挖哪一段。",
		"用清水收集鸭子，再把足够的清水送进浴室。需要时可以用免费工具或分步提示。",
	]
	_lesson_icons = ["erase", "game", "hint"]
	call("_show_lesson_page", 0)
