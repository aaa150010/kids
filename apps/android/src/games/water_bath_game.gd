class_name NativeWaterBathGame
extends NativeGameScreen

const RULES = preload("res://src/games/water_bath_rules.gd")
const FIELD = preload("res://src/ui/water_bath_field.gd")
const TOOL_NAMES := {"vacuum": "集水器", "dropper": "滴水器", "absorber": "吸水器"}
const VARIANT_NAMES := {"normal": "引水", "avoid": "避开小鸭", "upside_down": "颠倒挑战", "driller": "钻头挑战", "melody": "五音小鸭", "guest_star": "角色客串", "duck_swap": "换色小鸭"}

var engine = RULES.new()
var field: WaterBathField
var view := "map"
var _catalog: Dictionary = {}
var _levels: Array[Dictionary] = []
var _result_visible := false
var _terminal_shown := false
var _active_tool := ""
var _observed_ducks := 0
var _goal_label: Label
var _goal_meter: ProgressBar
var _duck_label: Label
var _start_button: Button
var _hint_button: Button
var _tool_buttons: Dictionary = {}


func _ready() -> void:
	game_id = "water_bath"
	mode_id = "adventure"
	if str(game_meta.get("title", "")).is_empty():
		game_meta.title = "小鳄鱼爱洗澡"
	accent = PlaygroundUI.color(str(game_meta.get("accent", "#087fca")))
	_catalog = ContentDB.water_bath_data
	var validation := RULES.validate_catalog(_catalog)
	for level in validation.get("levels", []):
		_levels.append(level)
	build_shell()
	pause_changed.connect(_on_pause_changed)
	_show_map()


func preview_ready() -> void:
	_refresh()


func _show_map() -> void:
	if is_instance_valid(field):
		field.cancel_gesture()
	view = "map"
	_result_visible = false
	field = null
	Speech.stop()
	set_stage_status("")
	set_game_tools(null)
	PlaygroundUI.clear(content_root)
	if not engine.available():
		content_root.add_child(PlaygroundUI.label("当前安装缺少流体内核，暂时无法开始。", 21, PlaygroundUI.INK, 600, true))
	if _levels.is_empty():
		content_root.add_child(PlaygroundUI.label("暂时没有可以开启的水路。", 21, PlaygroundUI.INK, 600, true))
		return
	var scroll := SmoothScrollContainer.create() as ScrollContainer
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content_root.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 16)
	scroll.add_child(rows)
	for chapter in _catalog.get("chapters", []):
		if chapter is Dictionary:
			_add_chapter(rows, chapter)


func _add_chapter(parent: VBoxContainer, chapter: Dictionary) -> void:
	parent.add_child(PlaygroundUI.label(str(chapter.title), 26, accent, 700))
	var grid := GridContainer.new()
	grid.columns = 3 if get_viewport_rect().size.x >= 1300 else 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	parent.add_child(grid)
	for level in _levels:
		if level.chapter != chapter.id:
			continue
		var current := _level_active(level)
		var band := str({"easy": "轻松", "normal": "标准", "challenge": "挑战"}.get(str(level.get("band", "normal")), "标准"))
		var subtitle := "进行中" if current else "%s · 直接挑战" % band
		var card := PlaygroundUI.semantic_icon_button("continue" if current else "play", "%s\n%s" % [str(level.title), subtitle], accent, _choose_level.bind(level), "primary" if current else "soft", 21)
		card.custom_minimum_size.y = 86.0
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.disabled = not engine.available()
		grid.add_child(card)


func _level_active(level: Dictionary) -> bool:
	return str(engine.state.get("levelId", "")) == str(level.id) and str(engine.state.get("phase", "")) in ["ready", "playing"]


func _choose_level(level: Dictionary) -> void:
	if _level_active(level):
		_build_board()
		return
	var variants: Array = level.get("variants", [])
	if variants.size() == 1:
		_request_start(level, str(variants[0]))
		return
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	for raw in variants:
		var variant := str(raw)
		var callback := func() -> void:
			_close_top_modal()
			_request_start(level, variant)
		body.add_child(PlaygroundUI.semantic_icon_button("play", str(VARIANT_NAMES.get(variant, "引水")), accent, callback, "soft", 20))
	open_modal(str(level.title), body, [{"text": "返回地图", "icon": "back", "kind": "soft", "callback": _close_top_modal}])


func _request_start(level: Dictionary, variant: String) -> void:
	if not engine.available():
		return
	if str(engine.state.get("phase", "")) in ["ready", "playing"]:
		var body := PlaygroundUI.label("进入另一关会结束现在的水路。", 20, PlaygroundUI.INK, 500, true)
		open_modal("换一条水路？", body, [
			{"text": "继续本关", "icon": "continue", "kind": "soft", "callback": func(): _close_top_modal(); _build_board()},
			{"text": "进入新关", "icon": "next", "kind": "primary", "callback": func(): _close_top_modal(); _start_level(level, variant)},
		])
		return
	_start_level(level, variant)


func _start_level(level: Dictionary, variant: String) -> void:
	engine.create_session({
		"gameId": game_id, "modeId": mode_id, "players": players.duplicate(true),
		"level": level, "variant": variant, "tuning": ContentDB.tuning.get("games", {}).get(game_id, {}),
		"progress": {"levels": {}, "collections": []}, "seed": Time.get_ticks_usec(),
	})
	if str(engine.state.get("phase", "")) in ["unavailable", "invalid"]:
		_show_map()
		show_toast("这条水路暂时无法开启。")
		return
	_terminal_shown = false
	_result_visible = false
	_active_tool = ""
	_observed_ducks = 0
	session_id = str(engine.state.get("sessionId", ""))
	_build_board()
	SfxMap.play(&"select")
	var objective := str(level.get("description", "把清水引进浴室。"))
	show_toast(objective)
	Speech.speak(objective, "water-bath-objective")


func _build_board() -> void:
	view = "board"
	var definition: Dictionary = engine.state.get("level", {})
	var stage := VBoxContainer.new()
	stage.add_theme_constant_override("separation", 6)
	var status := HBoxContainer.new()
	status.alignment = BoxContainer.ALIGNMENT_CENTER
	status.add_theme_constant_override("separation", 18)
	stage.add_child(status)
	_goal_label = PlaygroundUI.label("", 21, PlaygroundUI.INK, 700)
	status.add_child(_goal_label)
	_goal_meter = ProgressBar.new()
	_goal_meter.show_percentage = false
	_goal_meter.custom_minimum_size = Vector2(150, 14)
	_goal_meter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_goal_meter.add_theme_stylebox_override("background", PlaygroundUI.style(Color("#dce7ec"), 8))
	_goal_meter.add_theme_stylebox_override("fill", PlaygroundUI.style(accent, 8))
	status.add_child(_goal_meter)
	status.add_child(ArtLibrary.semantic_picture("water_bath_duck", "game", Vector2(32, 32)))
	_duck_label = PlaygroundUI.label("", 21, PlaygroundUI.INK, 700)
	status.add_child(_duck_label)

	field = FIELD.new()
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	field.accent = accent
	field.soft = PlaygroundUI.color(str(game_meta.get("soft", "#def6ff")))
	field.dig_requested.connect(_on_dig)
	field.device_requested.connect(_on_device)
	field.tool_requested.connect(_on_tool_point)
	field.camera_changed.connect(_on_camera_changed)
	stage.add_child(field)
	set_content(stage)
	field.bind(engine)

	var tools := HFlowContainer.new()
	tools.alignment = FlowContainer.ALIGNMENT_CENTER
	tools.add_theme_constant_override("h_separation", 10)
	_start_button = _add_tool(tools, "play", "放水", _start_water, "primary")
	_hint_button = _add_tool(tools, "hint", "提示", _hint)
	if field.can_pan() and not definition.has("rush"):
		_add_tool(tools, "back", "看上方", func(): field.pan_camera(-1))
		_add_tool(tools, "next", "看下方", func(): field.pan_camera(1))
	_tool_buttons.clear()
	for raw in definition.get("tools", []):
		var kind := str(raw)
		if TOOL_NAMES.has(kind):
			_tool_buttons[kind] = _add_tool(tools, "game", str(TOOL_NAMES[kind]), _select_tool.bind(kind))
	if not _tool_buttons.is_empty():
		_add_tool(tools, "erase", "挖土", _select_tool.bind(""))
	set_game_tools(tools)
	_refresh()


func _add_tool(container: HFlowContainer, icon: String, label: String, callback: Callable, kind: String = "soft") -> Button:
	var button := PlaygroundUI.semantic_icon_button(icon, label, accent, callback, kind, 20)
	button.custom_minimum_size = Vector2(104, 56)
	container.add_child(button)
	return button


func _process(delta: float) -> void:
	super._process(delta)
	if view != "board" or paused or is_input_blocked() or not is_instance_valid(field):
		return
	if str(engine.state.get("phase", "")) == "playing":
		if engine.tick(delta):
			_refresh()
	if str(engine.state.get("phase", "")) in ["finished", "failed"] and not _terminal_shown:
		_terminal_shown = true
		defer_result_dialog(_show_result)


func _refresh() -> void:
	if view != "board" or not is_instance_valid(field):
		return
	var phase := str(engine.state.get("phase", ""))
	var duck_count := 0
	var duck_states: Dictionary = engine.state.get("ducks", {})
	for value in duck_states.values():
		if value is Dictionary and bool(value.get("complete", false)):
			duck_count += 1
	if duck_count > _observed_ducks and str(engine.state.get("variant", "normal")) != "avoid":
		SfxMap.play(&"success")
		FeedbackKit.haptic(6)
	_observed_ducks = duck_count
	var level: Dictionary = engine.state.get("level", {})
	var goal: Dictionary = level.get("goal", {})
	var required := maxi(1, int(goal.get("capacity", 0)))
	var amount := mini(required, int(engine.state.get("goalAmount", 0)))
	var target_name := str({0: "清水", 1: "紫水", 2: "蒸汽", 3: "软泥", 4: "泥水"}.get(int(goal.get("material", 0)), "清水"))
	_goal_label.text = "%s %s / %s" % [target_name, amount, required]
	_goal_meter.max_value = required
	_goal_meter.value = amount
	_duck_label.text = "%s / %s" % [duck_count, duck_states.size()]
	var active := phase in ["ready", "playing"]
	_start_button.disabled = phase != "ready"
	_hint_button.disabled = not active
	for kind in _tool_buttons:
		var button: Button = _tool_buttons[kind]
		button.text = ("已选 · " if _active_tool == kind else "") + str(TOOL_NAMES[kind])
		button.disabled = not active
	field.selected_tool = _active_tool
	field.brush_radius = float(engine.state.get("tuning", {}).get("digRadius", 0.38))
	if level.has("rush"):
		field.camera_y = float(engine.state.get("cameraY", field.camera_y))
	field.set_interaction_enabled(active and not paused and not is_input_blocked())
	field.refresh()


func _start_water() -> void:
	_apply_action({"type": "start"})


func _on_dig(start: Vector2, finish: Vector2, radius: float, finished: bool) -> void:
	if paused or is_input_blocked():
		return
	var response: Dictionary = engine.handle_input({"type": "dig", "from": start, "to": finish, "radius": radius, "finished": finished})
	if bool(response.get("changed", false)):
		_refresh()
	if finished:
		SfxMap.play(&"move")


func _on_device(identifier: String) -> void:
	_apply_action({"type": "gate", "id": identifier})
	FeedbackKit.haptic(7)


func _select_tool(kind: String) -> void:
	if paused or is_input_blocked() or not is_instance_valid(field):
		return
	field.cancel_gesture()
	_active_tool = "" if kind == _active_tool else kind
	SfxMap.play(&"select")
	_refresh()


func _on_tool_point(kind: String, point: Vector2) -> void:
	_apply_action({"type": "tool", "kind": kind, "point": point})


func _apply_action(action: Dictionary) -> void:
	if paused or is_input_blocked():
		return
	var response: Dictionary = engine.handle_input(action)
	if not bool(response.get("ok", false)):
		SfxMap.play(&"error")
		show_toast(str(response.get("message", "这个位置暂时不能操作。")))
		return
	SfxMap.play(&"select")
	_refresh()


func _hint() -> void:
	if paused or is_input_blocked() or not is_instance_valid(field):
		return
	var response: Dictionary = engine.handle_input({"type": "hint"})
	var message := str(response.get("message", "先看看水源和浴室，再找可以挖开的松土。"))
	var steps: Array = engine.state.get("level", {}).get("hintSteps", [])
	var hint_index := int(engine.state.get("hintIndex", 0)) - 1
	if hint_index >= 0 and hint_index < steps.size() and steps[hint_index] is Dictionary:
		field.hint_points = steps[hint_index].get("points", [])
	show_toast(message)
	SfxMap.play(&"select")
	Speech.speak(message, "water-bath-hint")
	_refresh()


func _on_camera_changed(value: float) -> void:
	engine.state.cameraY = value


func _on_pause_changed(_value: bool) -> void:
	if is_instance_valid(field):
		field.cancel_gesture()
	engine.clear_accumulator()
	_refresh()


func _extra_pause_actions() -> Array:
	return [{"text": "关卡地图", "icon": "game", "kind": "soft", "callback": _map_from_pause}]


func _map_from_pause() -> void:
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
	if view != "board" or level.is_empty():
		show_toast("先从地图选择一条水路。")
		return
	var variant := str(engine.state.get("variant", "normal"))
	var body := PlaygroundUI.label("泥土、水和机关都会回到起点。", 20, PlaygroundUI.INK, 500, true)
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


func _show_result() -> void:
	if _result_visible or view != "board" or str(engine.state.get("phase", "")) not in ["finished", "failed"]:
		return
	_result_visible = true
	var result: Dictionary = engine.result()
	var success := bool(result.get("cleared", false))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.add_child(ArtLibrary.semantic_picture("check" if success else "restart", "ui", Vector2(68, 68)))
	var reason := str(result.get("reason", "水路接通了！" if success else "这条水路没有接通。"))
	body.add_child(PlaygroundUI.label(reason, 26, accent, 700, true))
	body.add_child(PlaygroundUI.label("本关小鸭 %s / %s" % [int(result.get("ducks", 0)), int(result.get("totalDucks", 0))], 21, PlaygroundUI.INK, 600, true))
	var level: Dictionary = engine.state.get("level", {}).duplicate(true)
	var variant := str(engine.state.get("variant", "normal"))
	open_modal("引水完成" if success else "再试一条水路", body, [
		{"text": "回看水路", "icon": "back", "kind": "soft", "callback": func(): _result_visible = false; _close_top_modal()},
		{"text": "再试本关", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); _start_level(level, variant)},
		{"text": "关卡地图", "icon": "game", "kind": "primary", "callback": func(): _close_top_modal(); _show_map()},
	], "", false)
	SfxMap.play(&"win" if success else &"error")
	Speech.speak(reason, "water-bath-result")


func begin_lesson(force: bool = false) -> void:
	if not force:
		return
	if not paused:
		_open_pause_tools()
	lesson_texts = [
		"按住松土划出一条路。水会向低处流，灰色岩石需要绕开。",
		"点击阀轮可以开闸。同色的两个管口彼此连通。",
		"把足够的清水引进浴室。沿路经过的小鸭也能收集。",
	]
	_lesson_icons = ["erase", "game", "hint"]
	_show_lesson_page(0)
