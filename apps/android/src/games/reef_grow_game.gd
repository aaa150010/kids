class_name NativeReefGrowGame
extends NativeGameScreen

const RULES = preload("res://src/games/reef_grow_rules.gd")
const FIELD = preload("res://src/ui/reef_grow_field.gd")
const CONTENT_PATH := "res://content/reef_grow.json"
const FALLBACK_TITLE := "珊瑚湾长大记"
const FALLBACK_ACCENT := "#167f88"
const FALLBACK_SOFT := "#d9f2ed"

var engine := RULES.new()
var field: ReefGrowField
var hud: ArcadeHud
var soft_accent := Color(FALLBACK_SOFT)
var _content: Dictionary = {}
var _result_visible := false
var _peak_score := 0


func _ready() -> void:
	if game_id.is_empty():
		game_id = "reef_grow"
	_apply_fallbacks()
	mode_id = "classic"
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
	field.move_requested.connect(_move_player)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(field)
	set_content(root)
	_refresh()


func _process(delta: float) -> void:
	super._process(delta)
	if paused or not is_instance_valid(field) or is_input_blocked():
		return
	var phase := str(engine.state.get("phase", ""))
	if phase == "finished":
		if not _result_visible:
			defer_result_dialog(_show_result)
		return
	engine.tick(delta)
	var events: Array = engine.drain_events()
	if not events.is_empty():
		_consume_events(events)
	_refresh()
	if str(engine.state.get("phase", "")) == "finished" and not _result_visible:
		defer_result_dialog(_show_result, 0.72)


func _move_player(seat: int, x: float, y: float) -> void:
	if is_input_blocked() or _result_visible:
		return
	var result := engine.handle_input({"type": "move", "seat": seat, "x": x, "y": y})
	if not bool(result.get("changed", false)):
		return
	if is_instance_valid(field):
		field.queue_redraw()


func _consume_events(events: Array) -> void:
	if is_instance_valid(field):
		field.consume_events(events)
	for raw in events:
		if not raw is Dictionary:
			continue
		match str(raw.get("type", "")):
			"eat":
				SfxMap.play(&"select")
				FeedbackKit.haptic(4)
			"grow":
				AudioFX.play("win")
				FeedbackKit.haptic(10)
			"hurt":
				SfxMap.play(&"error")
				FeedbackKit.haptic(14)
			"stage_clear":
				AudioFX.play("turn")
				show_toast("这片珊瑚湾清理完成，继续深处探险。", 1.1)
			"stage":
				show_toast("新的珊瑚湾鱼群正在靠近。", 1.2)
			"finish":
				AudioFX.play("win")


func _refresh() -> void:
	if not is_instance_valid(field) or not is_instance_valid(hud):
		return
	var player_states: Array = engine.state.get("playerStates", [])
	var total_score := 0
	var lives := PackedStringArray()
	for raw in player_states:
		if not raw is Dictionary:
			continue
		total_score += int(raw.get("score", 0))
		lives.append(str(int(raw.get("lives", 0))))
	_peak_score = maxi(_peak_score, total_score)
	var phase := str(engine.state.get("phase", ""))
	var status := "小鱼成长中" if phase == "playing" else "准备下一片珊瑚湾" if phase == "stage_clear" else "本局结束"
	hud.set_values(
		total_score,
		_peak_score,
		float(engine.state.get("elapsed", 0.0)),
		status,
		"第 %s 关 · 心 %s" % [
			int(engine.state.get("levelIndex", 0)) + 1,
			" / ".join(lives),
		]
	)
	if player_states.size() > 1:
		set_stage_status("%s · 两位玩家各自吃小鱼，大鱼会扣心" % status)
	else:
		set_stage_status("%s · 拖动小鱼吃小鱼，避开大鱼" % status)
	field.queue_redraw()


func _show_result() -> void:
	if _result_visible or str(engine.state.get("phase", "")) != "finished":
		return
	_result_visible = true
	var summary: Dictionary = engine.result()
	var scores_value: Variant = summary.get("scores", [])
	var scores: Array = scores_value if scores_value is Array else []
	var stage_values: Variant = engine.state.get("stages", [])
	var stage_total := maxi(1, stage_values.size() if stage_values is Array else 1)
	var completed := int(summary.get("level", 0)) >= stage_total and not scores.is_empty() and str(summary.get("reason", "")).contains("完成")
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.add_child(PlaygroundUI.label("珊瑚湾探险完成" if completed else "这次先回到浅湾", 34, accent, 700))
	for index in scores.size():
		body.add_child(PlaygroundUI.label(
			"玩家%s · 得分 %s" % ["一" if index == 0 else "二", int(scores[index])],
			22,
			PlaygroundUI.INK,
			650
		))
	body.add_child(PlaygroundUI.label(
		"探索 %s / %s 片珊瑚湾" % [int(summary.get("level", 0)), stage_total],
		19,
		PlaygroundUI.INK_SOFT,
		550,
		true
	))
	open_modal("本局结束", body, [
		{"text": "再玩一局", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): _close_top_modal(); back_requested.emit()},
	], "退出后本局成绩不会保留", false)
	if completed:
		celebrate_stage("珊瑚湾探险完成")
		AudioFX.play("win")
	else:
		AudioFX.play("turn")


func show_help() -> void:
	var lines := [
		"拖动自己的小鱼在珊瑚湾里移动。双人模式中，左半边和右半边分别控制两位玩家。",
		"吃掉和自己一样大或更小的鱼会得分并积累成长，长大以后能吃更大的鱼。",
		"碰到更大的鱼会少一颗心并缩小一级。所有玩家都失去生命后本局结束。",
	]
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	for line in lines:
		body.add_child(PlaygroundUI.label(line, 18, PlaygroundUI.INK, 600, true))
	open_modal("珊瑚湾长大记规则", body, [
		{"text": "读给我听", "icon": "speech", "kind": "soft", "callback": func(): Speech.speak(" ".join(PackedStringArray(lines)), "reef-help")},
		{"text": "知道了", "icon": "check", "kind": "primary", "callback": func(): _close_top_modal()},
	], "单人探险或双人同屏")
	Speech.speak(" ".join(PackedStringArray(lines)), "reef-help")


func begin_lesson(force: bool = false) -> void:
	if not force:
		return
	if not paused:
		_open_pause_tools()
	lesson_texts = [
		"拖动自己的小鱼在珊瑚湾里移动，双人时各用左右半屏。",
		"吃掉相同体型或更小的鱼会得分，积累足够成长后会升一级。",
		"见到更大的鱼要及时躲开，否则会扣一颗心并缩小一级。",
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
	if is_instance_valid(field):
		if value:
			field.suspend_effects()
		else:
			field.cancel_inputs()


func checkpoint(_note: String = "") -> void:
	# 对局只属于当前运行实例，暂停只冻结，不写入跨启动进度。
	pass


func _load_content() -> Dictionary:
	var value: Variant = ContentDB.get("reef_grow_data")
	if value is Dictionary and not (value as Dictionary).is_empty():
		return value
	if not FileAccess.file_exists(CONTENT_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
	return parsed if parsed is Dictionary else {}
