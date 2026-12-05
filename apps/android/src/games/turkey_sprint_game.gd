class_name NativeTurkeySprintGame
extends NativeGameScreen

const RULES = preload("res://src/games/turkey_sprint_rules.gd")
const FIELD = preload("res://src/ui/turkey_sprint_field.gd")
const CONTENT_PATH := "res://content/turkey_sprint.json"
const FALLBACK_TITLE := "火鸡快跑"
const FALLBACK_ACCENT := "#b65b42"
const FALLBACK_SOFT := "#f7e4d5"

var engine := RULES.new()
var field: TurkeySprintField
var hud: ArcadeHud
var soft_accent := Color(FALLBACK_SOFT)
var _content: Dictionary = {}
var _result_visible := false
var _peak_score := 0


func _ready() -> void:
	if game_id.is_empty():
		game_id = "turkey_sprint"
	_apply_fallbacks()
	mode_id = "arcade"
	_content = _load_content()
	SaveStore.set_context(game_id, mode_id, players.map(func(player): return str(player.id)))
	build_shell()
	pause_changed.connect(_on_pause_changed)
	_start_run()
	_build_ui()
	_refresh()


func _apply_fallbacks() -> void:
	if str(game_meta.get("title", "")).strip_edges().is_empty():
		game_meta.title = FALLBACK_TITLE
	if str(game_meta.get("accent", "")).strip_edges().is_empty():
		game_meta.accent = FALLBACK_ACCENT
	if str(game_meta.get("soft", "")).strip_edges().is_empty():
		game_meta.soft = FALLBACK_SOFT
	accent = PlaygroundUI.color(str(game_meta.get("accent", FALLBACK_ACCENT)))
	soft_accent = PlaygroundUI.color(str(game_meta.get("soft", FALLBACK_SOFT)))


func _start_run() -> void:
	engine.create_session({
		"gameId": game_id,
		"modeId": mode_id,
		"players": players.duplicate(true),
		"difficulty": difficulty,
		"content": _content,
		"seed": Time.get_ticks_usec(),
	})
	session_id = str(engine.state.get("sessionId", ""))
	_result_visible = false
	_peak_score = 0


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 4)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hud = ArcadeHud.new()
	hud.configure(FALLBACK_TITLE, accent, soft_accent)
	hud.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(hud)
	field = FIELD.new()
	field.accent = accent
	field.soft = soft_accent
	field.bind(engine)
	field.action_requested.connect(_perform)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(field)
	set_content(root)
	var tools := HFlowContainer.new()
	tools.alignment = FlowContainer.ALIGNMENT_CENTER
	tools.add_theme_constant_override("h_separation", 8)
	for entry in [
		["左换道", "left", "soft"],
		["右换道", "right", "soft"],
		["跳过", "jump", "primary"],
		["滑铲", "slide", "soft"],
		["冲刺", "boost", "soft"],
	]:
		var button := PlaygroundUI.button(str(entry[0]), accent, _perform.bind(str(entry[1])), str(entry[2]))
		button.custom_minimum_size = Vector2(126, 54)
		tools.add_child(button)
	set_game_tools(tools)
	_refresh()


func _process(delta: float) -> void:
	super._process(delta)
	if paused or not is_instance_valid(field) or is_input_blocked():
		return
	engine.tick(delta)
	var events := engine.drain_events()
	if not events.is_empty():
		_consume_events(events)
	_refresh()
	if str(engine.state.get("phase", "")) == "finished" and not _result_visible:
		defer_result_dialog(_show_result, 0.68)


func _perform(action: String) -> void:
	if is_input_blocked() or _result_visible:
		return
	var result := engine.handle_input({"type": action})
	if not bool(result.get("ok", false)):
		return
	match action:
		"jump": SfxMap.play(&"jump")
		"slide": SfxMap.play(&"drop")
		"boost": SfxMap.play(&"success")
		_: SfxMap.play(&"move")
	FeedbackKit.haptic(4)
	field.queue_redraw()


func _consume_events(events: Array) -> void:
	if is_instance_valid(field):
		field.consume_events(events)
	for raw in events:
		if not raw is Dictionary:
			continue
		match str(raw.get("type", "")):
			"corn":
				AudioFX.play("select")
				FeedbackKit.haptic(4)
			"clear":
				AudioFX.play("move")
			"hurt":
				AudioFX.play("wrong")
				FeedbackKit.haptic(14)
			"stage_clear":
				AudioFX.play("win")
				show_toast("这一段完成，读清新障碍再出发。", 1.1)
			"stage":
				show_toast(str(engine._stage().get("objective", "换道、跳跃和滑铲配合")), 1.8)
			"chase_hit":
				AudioFX.play("wrong")
				show_toast("追逐车靠近了，吃玉米或用冲刺拉开距离。", 1.5)
			"finish":
				AudioFX.play("win")


func _refresh() -> void:
	if not is_instance_valid(field) or not is_instance_valid(hud):
		return
	var score := int(engine.state.get("score", 0))
	_peak_score = maxi(_peak_score, score)
	var phase := str(engine.state.get("phase", ""))
	var status := "跳过矮栏，滑过树枝" if phase == "playing" else "准备下一段" if phase == "stage_clear" else "本局结束"
	hud.set_values(
		score,
		_peak_score,
		float(engine.state.get("elapsed", 0.0)),
		status,
		"第 %s 段 · 玉米 %s · 心 %s" % [
			int(engine.state.get("stageIndex", 0)) + 1,
			int(engine.state.get("coins", 0)),
			int(engine.state.get("hearts", 0)),
		]
	)
	set_stage_status("%s · 左右滑动换道，向上跳过，向下滑铲" % status)
	field.queue_redraw()


func _show_result() -> void:
	if _result_visible or str(engine.state.get("phase", "")) != "finished":
		return
	_result_visible = true
	var summary := engine.result()
	var stage_values: Variant = engine.state.get("stages", [])
	var stage_total := maxi(1, stage_values.size() if stage_values is Array else 1)
	var completed := int(summary.get("level", 0)) >= stage_total and int(summary.get("hearts", 0)) > 0
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.add_child(PlaygroundUI.label("火鸡跑到终点啦" if completed else "火鸡先休息一下", 34, accent, 700))
	body.add_child(PlaygroundUI.label(
		"得分 %s · 玉米 %s · 距离 %s" % [
			int(summary.get("score", 0)),
			int(summary.get("coins", 0)),
			int(summary.get("distance", 0)),
		],
		22,
		PlaygroundUI.INK,
		600,
		true
	))
	body.add_child(PlaygroundUI.label("换道、跳跃和滑铲组合起来，下一局能跑得更远。", 18, PlaygroundUI.INK_SOFT, 500, true))
	open_modal("本局结束", body, [
		{"text": "再跑一次", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): _close_top_modal(); back_requested.emit()},
	], "退出后本局成绩不会保留", false)
	if completed:
		celebrate_stage("丰收终点到达")
		AudioFX.play("win")
	else:
		AudioFX.play("turn")


func show_help() -> void:
	var lines := [
		"在画面左右滑动可以换到相邻跑道，向上滑并按住跳得更高，向下滑从树枝下钻过。",
		"轻点画面或按冲刺按钮会短暂加速；玉米能增加得分并拉开追逐车。",
		"安全路和玉米奖励路可以任选；追逐车靠近时会少一颗心。",
	]
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	for line in lines:
		body.add_child(PlaygroundUI.label(line, 18, PlaygroundUI.INK, 600, true))
	open_modal("火鸡快跑规则", body, [
		{"text": "读给我听", "icon": "speech", "kind": "soft", "callback": func(): Speech.speak(" ".join(PackedStringArray(lines)), "turkey-help")},
		{"text": "知道了", "icon": "check", "kind": "primary", "callback": func(): _close_top_modal()},
	], "单人跑酷挑战")
	Speech.speak(" ".join(PackedStringArray(lines)), "turkey-help")


func begin_lesson(force: bool = false) -> void:
	if not force:
		return
	if not paused:
		_open_pause_tools()
	lesson_texts = [
		"在画面左右滑动或按换道按钮，在三条道路之间移动。",
		"向上滑或点跳过越矮栏，向下滑或点滑铲钻过树枝。",
		"收玉米保持追逐距离；必要时冲刺，也可以放弃奖励走安全路。",
	]
	_lesson_icons = ["play", "next", "check"]
	super._show_lesson_page(0)


func _finish_lesson_and_resume() -> void:
	_finish_lesson()
	if _modal_stack.is_empty():
		return
	var top: Control = _modal_stack.back()
	if bool(top.get_meta("pause_root", false)):
		return
	_close_top_modal()


func _on_pause_changed(value: bool) -> void:
	if not is_instance_valid(field):
		return
	if value:
		field.suspend_effects()
	else:
		field.cancel_inputs()


func checkpoint(_note: String = "") -> void:
	pass


func _load_content() -> Dictionary:
	var value: Variant = ContentDB.get("turkey_sprint_data")
	if value is Dictionary and not (value as Dictionary).is_empty():
		return value
	if not FileAccess.file_exists(CONTENT_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
	return parsed if parsed is Dictionary else {}
