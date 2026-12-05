class_name NativeOneDoorGame
extends NativeGameScreen

const RULES = preload("res://src/games/one_door_rules.gd")
const FIELD = preload("res://src/ui/one_door_field.gd")
const CONTENT_PATH := "res://content/one_door.json"
const FALLBACK_TITLE := "门里门外"
const FALLBACK_ACCENT := "#7a4c3a"
const FALLBACK_SOFT := "#f1e4d6"

var engine = RULES.new()
var field: OneDoorField
var soft_accent := Color(FALLBACK_SOFT)
var _content: Dictionary = {}
var _result_visible := false


func _ready() -> void:
	if game_id.is_empty():
		game_id = "one_door"
	_apply_fallbacks()
	mode_id = "classic"
	_content = _load_content()
	SaveStore.set_context(game_id, mode_id, players.map(func(player): return str(player.id)))
	build_shell()
	pause_changed.connect(_on_pause_changed)
	_start_session()


func _apply_fallbacks() -> void:
	if str(game_meta.get("title", "")).strip_edges().is_empty():
		game_meta.title = FALLBACK_TITLE
	if str(game_meta.get("accent", "")).strip_edges().is_empty():
		game_meta.accent = FALLBACK_ACCENT
	if str(game_meta.get("soft", "")).strip_edges().is_empty():
		game_meta.soft = FALLBACK_SOFT
	accent = PlaygroundUI.color(str(game_meta.get("accent", FALLBACK_ACCENT)))
	soft_accent = PlaygroundUI.color(str(game_meta.get("soft", FALLBACK_SOFT)))


func _start_session() -> void:
	engine.create_session({
		"gameId": game_id,
		"modeId": mode_id,
		"players": players.duplicate(true),
		"difficulty": difficulty,
		"seed": Time.get_ticks_usec(),
		"content": _content,
	})
	var load_error := str(engine.state.get("loadError", ""))
	if str(engine.state.get("phase", "")) == "finished" and not load_error.is_empty():
		_show_unavailable(load_error)
		return
	_build_ui()
	_refresh()


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 4)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	field = FIELD.new()
	field.accent = accent
	field.soft = soft_accent
	field.bind(engine)
	field.action_requested.connect(_on_field_action)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(field)
	set_content(root)
	var tools := HFlowContainer.new()
	tools.alignment = FlowContainer.ALIGNMENT_CENTER
	tools.add_theme_constant_override("h_separation", 10)
	var restart_room := PlaygroundUI.semantic_icon_button("restart", "重开机关房", accent, func(): _on_field_action({"type": "restart_room"}), "soft", 17)
	restart_room.custom_minimum_size = Vector2(170, 50)
	tools.add_child(restart_room)
	tools.add_child(PlaygroundUI.chip("按住左右移动 · 点跳跃 · 踩压板开门 · 检查点回位", accent))
	set_game_tools(tools)


func _show_unavailable(message: String) -> void:
	PlaygroundUI.clear(content_root)
	engine.state = {}
	var body := VBoxContainer.new()
	body.alignment = BoxContainer.ALIGNMENT_CENTER
	body.add_theme_constant_override("separation", 14)
	body.add_child(ArtLibrary.semantic_picture("game", "ui", Vector2(72, 72)))
	body.add_child(PlaygroundUI.label(message, 25, accent, 700, true))
	body.add_child(PlaygroundUI.button("回游戏大厅", accent, func(): back_requested.emit()))
	content_root.add_child(body)


func _on_field_action(action: Dictionary) -> void:
	if paused or is_input_blocked() or engine.state.is_empty():
		return
	var result: Dictionary = engine.handle_input(action)
	if not bool(result.get("ok", false)):
		if result.has("message"):
			show_toast(str(result.message))
		return
	if bool(result.get("hit", false)):
		FeedbackKit.haptic(12)
	_capture_events()
	_refresh()


func _process(delta: float) -> void:
	super._process(delta)
	if paused or not is_instance_valid(field) or engine.state.is_empty():
		return
	if str(engine.state.get("phase", "")) == "playing":
		engine.tick(delta)
		_capture_events()
		_refresh()
	elif str(engine.state.get("phase", "")) == "finished":
		defer_result_dialog(_show_result)


func _capture_events() -> void:
	var events: Array = engine.drain_events()
	if is_instance_valid(field):
		field.sync_state()
		if not events.is_empty():
			field.consume_events(events)
	for raw in events:
		if not raw is Dictionary:
			continue
		if str(raw.get("type", "")) == "door":
			show_toast("唯一出口打开，进入下一间机关房。", 1.1)
		elif str(raw.get("type", "")) == "room_retry":
			show_toast("回到本间起点，观察尖刺节奏再走。", 1.4)


func _refresh() -> void:
	if engine.state.is_empty():
		return
	var rooms_value: Variant = engine.state.get("levels", [])
	var room_count: int = rooms_value.size() if rooms_value is Array else 0
	var hazard := "尖刺危险" if bool(engine.state.get("hazardActive", true)) else "通过窗口"
	set_stage_status("机关房 %s/%s · %s · 失误 %s · 唯一出口已点亮" % [
		int(engine.state.get("levelIndex", 0)) + 1,
		room_count,
		hazard,
		int(engine.state.get("drops", 0)),
	])
	if is_instance_valid(field):
		field.queue_redraw()


func _show_result() -> void:
	if _result_visible or str(engine.state.get("phase", "")) != "finished":
		return
	_result_visible = true
	var summary: Dictionary = engine.result()
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.add_child(PlaygroundUI.label("大家穿过了最后一道门", 34, accent, 700, true))
	body.add_child(PlaygroundUI.label("通过 %s 个机关房 · 触发检查点 %s 次 · 用时 %s 秒" % [
		int(summary.get("roomsCleared", 0)),
		int(summary.get("drops", 0)),
		roundi(float(summary.get("elapsed", 0.0))),
	], 21, PlaygroundUI.INK, 600, true))
	open_modal("门里门外 · 本局完成", body, [
		{"text": "再闯一次", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): _close_top_modal(); back_requested.emit()},
	], "先观察，再出发", false)
	AudioFX.play("win")
	FeedbackKit.haptic(14)
	Speech.speak("大家穿过了最后一道门，本局完成。", "one-door-result")


func show_help() -> void:
	var lines := [
		"每间机关房只有一扇门，所有人到达门口就能进入下一间。",
		"红色尖刺亮起时不能走进去，等它熄灭再移动。",
		"绿色小旗是检查点，碰到尖刺会回到最近的检查点；机关都有可见预警。",
	]
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	for line in lines:
		body.add_child(PlaygroundUI.label(line, 19, PlaygroundUI.INK, 600, true))
	open_modal("门里门外怎么玩", body, [
		{"text": "读给我听", "icon": "speech", "kind": "soft", "callback": func(): Speech.speak(" ".join(PackedStringArray(lines)), "one-door-help")},
		{"text": "开始闯关", "icon": "check", "kind": "primary", "callback": func(): _close_top_modal()},
	], "单人或双人机关房")
	Speech.speak(" ".join(PackedStringArray(lines)), "one-door-help")


func begin_lesson(force: bool = false) -> void:
	if players.is_empty() or not force:
		return
	if not paused:
		_open_pause_tools()
	lesson_step = 0
	lesson_actions = ["observe", "move", "door"]
	lesson_texts = [
		"每间机关房只有一扇门，先看尖刺颜色和通道路线，再开始移动。",
		"红色尖刺亮起时不能走进去，熄灭后才能通过；碰到尖刺会回到最近的绿色检查点。",
		"单人控制一位角色，双人各有一位角色。所有角色到达唯一门后进入下一间，暂停页会保留课堂入口。",
	]
	_lesson_icons = ["game", "hint", "pause"]
	super._show_lesson_page(0)


func _finish_lesson_and_resume() -> void:
	_finish_lesson()
	_close_top_modal()


func _on_pause_changed(_value: bool) -> void:
	if is_instance_valid(field):
		field.cancel_gesture()


func _load_content() -> Dictionary:
	if FileAccess.file_exists(CONTENT_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
		if parsed is Dictionary:
			return parsed
	return {}
