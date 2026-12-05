class_name NativeEggEscapeGame
extends NativeGameScreen

const RULES = preload("res://src/games/egg_escape_rules.gd")
const FIELD = preload("res://src/ui/egg_escape_field.gd")
const CONTENT_PATH := "res://content/egg_escape.json"
const FALLBACK_TITLE := "圆圆蛋机关屋"
const FALLBACK_ACCENT := "#b8862f"
const FALLBACK_SOFT := "#f5ead0"

var engine = RULES.new()
var field: EggEscapeField
var soft_accent := Color(FALLBACK_SOFT)
var _content: Dictionary = {}
var _result_visible := false


func _ready() -> void:
	if game_id.is_empty():
		game_id = "egg_escape"
	_apply_fallbacks()
	mode_id = "arcade"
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
	var restart_room := PlaygroundUI.semantic_icon_button("restart", "重开机关间", accent, func(): _on_field_action({"type": "restart_room"}), "soft", 17)
	restart_room.custom_minimum_size = Vector2(170, 50)
	tools.add_child(restart_room)
	tools.add_child(PlaygroundUI.chip("滚动蓄速 · 按住跳高 · 靠近拉杆点“拉”", accent))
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
		return
	if str(action.get("type", "")) == "jump":
		FeedbackKit.haptic(4)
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
	if not events.is_empty() and is_instance_valid(field):
		field.consume_events(events)
	for raw in events:
		if not raw is Dictionary:
			continue
		if str(raw.get("type", "")) == "room":
			show_toast(str(engine.state.get("level", {}).get("intent", "机关间通过，观察下一间的新机关。")), 2.0)
		elif str(raw.get("type", "")) == "room_retry":
			show_toast("圆圆蛋回到本间起点，再试一次。", 1.3)


func _refresh() -> void:
	if engine.state.is_empty():
		return
	var levels_value: Variant = engine.state.get("levels", [])
	var level_count: int = levels_value.size() if levels_value is Array else 0
	var player: Dictionary = engine.state.get("player", {})
	var coins: Array = engine.state.get("coinsRuntime", [])
	var coins_left := 0
	for coin in coins:
		if not bool(coin.get("taken", false)):
			coins_left += 1
	set_stage_status("机关间 %s/%s · 金币剩 %s · 失误 %s · %s" % [
		int(engine.state.get("levelIndex", 0)) + 1,
		level_count,
		coins_left,
		int(engine.state.get("drops", 0)),
		"站稳可跳 · 齿轮会带着走" if bool(player.get("grounded", false)) else "按住跳高 · 松开提前落下",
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
	body.add_child(PlaygroundUI.label("圆圆蛋推开了命运之门", 34, accent, 700, true))
	body.add_child(PlaygroundUI.label("通过 %s 个机关间 · 收集 %s 枚金币 · 失误 %s 次" % [
		int(summary.get("roomsCleared", 0)),
		int(summary.get("coins", 0)),
		int(summary.get("drops", 0)),
	], 21, PlaygroundUI.INK, 600, true))
	open_modal("圆圆蛋机关屋 · 本局完成", body, [
		{"text": "再走一次", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): _close_top_modal(); back_requested.emit()},
	], "单人机关解谜", false)
	AudioFX.play("win")
	FeedbackKit.haptic(14)
	Speech.speak("圆圆蛋推开了命运之门，本局完成。", "egg-escape-result")


func show_help() -> void:
	var lines := [
		"按住左、右按钮滚动蓄速；按住跳跃更高，松开提前落下。",
		"绿色弹簧会把圆蛋弹得更高，黄色齿轮平台会沿着轨道移动。",
		"靠近拉杆点“拉”开门，踏板要持续踩住；掉进机关会回到本间起点。",
	]
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	for line in lines:
		body.add_child(PlaygroundUI.label(line, 19, PlaygroundUI.INK, 600, true))
	open_modal("圆圆蛋机关屋怎么玩", body, [
		{"text": "读给我听", "icon": "speech", "kind": "soft", "callback": func(): Speech.speak(" ".join(PackedStringArray(lines)), "egg-escape-help")},
		{"text": "开始闯关", "icon": "check", "kind": "primary", "callback": func(): _close_top_modal()},
	], "单人轻平台解谜")
	Speech.speak(" ".join(PackedStringArray(lines)), "egg-escape-help")


func begin_lesson(force: bool = false) -> void:
	if players.is_empty() or not force:
		return
	if not paused:
		_open_pause_tools()
	lesson_step = 0
	lesson_actions = ["move", "gear", "exit"]
	lesson_texts = [
		"按住左、右按钮滚动；跳跃支持短按和长按，离开边缘后仍有短暂起跳机会。",
		"绿色弹簧会把圆蛋弹得更高，黄色齿轮平台会来回移动，等落点稳定再跳。",
		"收集金币并到达绿色出口。掉下去会回到本间起点，从暂停页可以重新打开这份小课堂。",
	]
	_lesson_icons = ["game", "next", "pause"]
	super._show_lesson_page(0)


func _finish_lesson_and_resume() -> void:
	_finish_lesson()
	_close_top_modal()


func _on_pause_changed(_value: bool) -> void:
	if is_instance_valid(field):
		field.cancel_gesture()
	if not engine.state.is_empty():
		engine.state.axis = 0.0
		engine.state.player.jumpHeld = false


func _load_content() -> Dictionary:
	if FileAccess.file_exists(CONTENT_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
		if parsed is Dictionary:
			return parsed
	return {}
