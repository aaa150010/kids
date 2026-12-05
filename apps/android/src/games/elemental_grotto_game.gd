class_name NativeElementalGrottoGame
extends NativeGameScreen

const RULES = preload("res://src/games/elemental_grotto_rules.gd")
const FIELD = preload("res://src/ui/elemental_grotto_field.gd")
const CONTENT_PATH := "res://content/elemental_grotto.json"
const FALLBACK_TITLE := "冰火晶洞"
const FALLBACK_ACCENT := "#3e6d9c"
const FALLBACK_SOFT := "#e4edf7"

var engine = RULES.new()
var field: ElementalGrottoField
var soft_accent := Color(FALLBACK_SOFT)
var _content: Dictionary = {}
var _result_visible := false


func _ready() -> void:
	if game_id.is_empty():
		game_id = "elemental_grotto"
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
	var restart_room := PlaygroundUI.semantic_icon_button("restart", "重开晶室", accent, func(): _on_field_action({"type": "restart_room"}), "soft", 17)
	restart_room.custom_minimum_size = Vector2(150, 50)
	tools.add_child(restart_room)
	if players.size() > 1:
		tools.add_child(PlaygroundUI.chip("左右各控一位 · 共同抵达出口", accent))
	else:
		tools.add_child(PlaygroundUI.chip("用“互换”切换冰火伙伴", accent))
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
	if str(action.get("type", "")) == "jump":
		FeedbackKit.haptic(4)
	elif str(action.get("type", "")) == "switch":
		SfxMap.play(&"select")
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
			show_toast("晶室通过，下一间入口亮起。", 1.1)
		elif str(raw.get("type", "")) == "room_retry":
			show_toast("这一间重新开始，慢慢找安全路线。", 1.3)


func _refresh() -> void:
	if engine.state.is_empty():
		return
	var room := int(engine.state.get("levelIndex", 0)) + 1
	var level_values: Variant = engine.state.get("levels", [])
	var level_count: int = level_values.size() if level_values is Array else 0
	var gems_left := 0
	for gem in engine.state.get("gems", []):
		if not bool(gem.get("taken", false)):
			gems_left += 1
	var active := int(engine.state.get("active", 0))
	var active_name := "火晶" if active == 0 else "冰晶"
	var control_hint := "共同探索" if players.size() > 1 else "当前控制 " + active_name
	set_stage_status("晶室 %s/%s · 剩余晶石 %s · %s" % [
		room,
		level_count,
		gems_left,
		control_hint,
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
	body.add_child(PlaygroundUI.label("冰火晶心一起归位啦", 36, accent, 700, true))
	body.add_child(PlaygroundUI.label("穿过 %s 个晶室 · 收集 %s 颗宝石 · 失误 %s 次" % [
		int(summary.get("roomsCleared", 0)),
		int(summary.get("gemsCollected", 0)),
		int(summary.get("drops", 0)),
	], 21, PlaygroundUI.INK, 600, true))
	body.add_child(PlaygroundUI.label("下一局会从第一晶室重新开始。", 17, PlaygroundUI.INK_SOFT, 500, true))
	open_modal("冰火晶洞 · 本局完成", body, [
		{"text": "再玩一次", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): _close_top_modal(); back_requested.emit()},
	], "合作闯关", false)
	AudioFX.play("win")
	FeedbackKit.haptic(14)
	Speech.speak("冰火晶心一起归位啦，穿过 %s 个晶室。" % int(summary.get("roomsCleared", 0)), "elemental-result")


func show_help() -> void:
	var lines := [
		"火晶能经过暖泉，冰晶能经过冰溪。两人都要避开绿色深潭。",
		"收集相应颜色的晶石，让对应伙伴一直站在同色踏板上，晶门才会开启。",
		"单人用“互换”切换角色，双人各用一组方向和跳跃键。两位角色都抵达对应出口即可通过。",
	]
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	for line in lines:
		body.add_child(PlaygroundUI.label(line, 19, PlaygroundUI.INK, 600, true))
	open_modal("冰火晶洞怎么玩", body, [
		{"text": "读给我听", "icon": "speech", "kind": "soft", "callback": func(): Speech.speak(" ".join(PackedStringArray(lines)), "elemental-help")},
		{"text": "开始闯关", "icon": "check", "kind": "primary", "callback": func(): _close_top_modal()},
	], "单人或双人合作")
	Speech.speak(" ".join(PackedStringArray(lines)), "elemental-help")


func begin_lesson(force: bool = false) -> void:
	if players.is_empty() or not force:
		return
	if not paused:
		_open_pause_tools()
	lesson_step = 0
	lesson_actions = ["move", "avoid", "exit"]
	lesson_texts = [
		"按住左、右移动，点跳跃登上平台。双人各控一位，单人用“互换”切换角色。",
		"火晶经过暖泉，冰晶经过冰溪。按住跳得高，轻点跳得低；让伙伴一直站在踏板上，另一位伙伴穿过晶门。",
		"两位角色都到达自己的出口即可通过。离开踏板会关门，伙伴还在门口时会等TA离开再关。失足后回到本间出生点。",
	]
	_lesson_icons = ["game", "hint", "pause"]
	super._show_lesson_page(0)


func _finish_lesson_and_resume() -> void:
	_finish_lesson()
	_close_top_modal()


func _on_pause_changed(_value: bool) -> void:
	if is_instance_valid(field):
		field.cancel_gesture()
	engine.cancel_inputs()


func _load_content() -> Dictionary:
	if FileAccess.file_exists(CONTENT_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
		if parsed is Dictionary:
			return parsed
	return {}
