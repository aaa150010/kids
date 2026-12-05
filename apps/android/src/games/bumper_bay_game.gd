class_name NativeBumperBayGame
extends NativeGameScreen

# 玩法行为参考：4399《双人碰碰车3D》的碰撞淘汰循环；实现架构参考
# godotengine/godot-demo-projects（MIT）的 2D 输入与碰撞示例。本作名称、美术和关卡原创。
const RULES = preload("res://src/games/bumper_bay_rules.gd")
const FIELD = preload("res://src/ui/bumper_bay_field.gd")
const CONTENT_PATH := "res://content/bumper_bay.json"
const FALLBACK_TITLE := "碰碰海湾"
const FALLBACK_ACCENT := "#e26d3f"
const FALLBACK_SOFT := "#ffe6d4"

var engine := RULES.new()
var field: BumperBayField
var hud: ArcadeHud
var soft_accent := Color(FALLBACK_SOFT)
var _content: Dictionary = {}
var _catalog_issues: Array[String] = []
var _save_clock := 0.0
var _result_visible := false
var _result_pending := false
var _peak_score := 0


func _ready() -> void:
	if game_id.is_empty():
		game_id = "bumper_bay"
	_apply_fallbacks()
	mode_id = "classic"
	_content = _load_content()
	var validation := RULES.validate_catalog(_content)
	for issue in validation.get("issues", []):
		_catalog_issues.append(str(issue))
	SaveStore.set_context(game_id, mode_id, players.map(func(player): return str(player.id)))
	build_shell()
	pause_changed.connect(_on_pause_changed)
	_start_session()
	_build_ui()
	_save("碰碰海湾开局")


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
	SfxMap.play(&"select")
	engine.create_session({
		"gameId": game_id,
		"modeId": "classic",
		"players": players.duplicate(true),
		"difficulty": difficulty,
		"seed": Time.get_ticks_usec(),
		"content": _content,
	})
	session_id = str(engine.state.get("sessionId", ""))
	_result_visible = false
	_result_pending = false
	_save_clock = 0.0
	_peak_score = 0


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 4)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hud = ArcadeHud.new()
	hud.configure(str(engine.state.get("arena", {}).get("title", FALLBACK_TITLE)), accent, soft_accent)
	hud.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(hud)
	field = FIELD.new()
	field.accent = accent
	field.bind(engine, self)
	field.action_requested.connect(_on_field_action)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(field)
	set_content(root)
	if not _catalog_issues.is_empty():
		show_toast("碰碰海湾内容有 %s 处问题，已使用可玩的固定场。" % _catalog_issues.size(), 2.6)
	_refresh()

func _process(delta: float) -> void:
	super._process(delta)
	if paused or not is_instance_valid(field) or is_input_blocked():
		return
	var phase := str(engine.state.get("phase", ""))
	if phase == "finished":
		if not _result_pending and not _result_visible:
			_result_pending = true
			_save("碰碰海湾结束", false)
			defer_result_dialog(_show_result, 0.55)
		return
	if phase != "playing":
		return
	engine.tick(delta)
	var events := engine.drain_events()
	if not events.is_empty():
		field.consume_events(events)
		_handle_event_sounds(events)
	_save_clock += delta
	if _save_clock >= 2.0:
		_save_clock = 0.0
		_save("碰碰海湾自动检查点")
	_refresh()


func _on_field_action(action: Dictionary) -> void:
	if paused or is_input_blocked() or _result_visible:
		return
	var result := engine.handle_input(action)
	if not bool(result.get("ok", false)):
		if action.get("type", "") in ["dash", "dash_release", "charge"]:
			show_toast(str(result.get("message", "冲撞还在回气。")))
		return
	if action.get("type") in ["dash", "dash_release"]:
		SfxMap.play(&"move")
		FeedbackKit.haptic(7)
	elif action.get("type") == "charge":
		SfxMap.play(&"select")
	var events := engine.drain_events()
	if not events.is_empty():
		field.consume_events(events)
		_handle_event_sounds(events)
	_save("碰碰海湾操作检查点")
	_refresh()


func _handle_event_sounds(events: Array) -> void:
	for raw in events:
		if not raw is Dictionary:
			continue
		match str(raw.get("type", "")):
			"bump":
				AudioFX.play("capture")
				FeedbackKit.haptic(12)
			"target":
				AudioFX.play("pair")
				FeedbackKit.haptic(8)
			"ring_out":
				AudioFX.play("turn")
				FeedbackKit.haptic(14)
			"round_start":
				AudioFX.play("select")
			"complete":
				AudioFX.play("win")
				FeedbackKit.haptic(16)


func _refresh() -> void:
	if not is_instance_valid(hud) or not is_instance_valid(field):
		return
	if str(engine.state.get("phase", "")) == "empty":
		hud.set_values(0, 0, 0.0, "内容未准备", str(engine.state.get("reason", "")))
		field.queue_redraw()
		return
	var score := int(engine.state.get("score", 0))
	_peak_score = maxi(_peak_score, score)
	var time_left := float(engine.state.get("timeLeft", 0.0))
	var status := "拖动碰碰车"
	var extra := ""
	if engine.players_count() == 1:
		status = "撞亮全部浮标" if str(engine.state.phase) == "playing" else "本局结束"
		extra = "浮标 %s/%s · 连撞 %s" % [
			int(engine.state.get("targetsHit", 0)),
			int(engine.state.get("targetTotal", 0)),
			int(engine.state.get("combo", 0)),
		]
	else:
		var wins: Array = engine.state.get("wins", [0, 0])
		status = "第 %s 回合" % int(engine.state.get("round", 1)) if not bool(engine.state.get("roundOver", false)) else "回合结束"
		extra = "局分 %s:%s · 碰撞 %s" % [int(wins[0]), int(wins[1]), int(engine.state.get("bumps", 0))]
	hud.set_values(score, _peak_score, float(engine.state.get("elapsed", 0.0)), status, "%s · %02d:%02d" % [extra, int(time_left) / 60, int(time_left) % 60])
	set_stage_status("拖动转向并加速 · 按住“冲”蓄力，松手冲撞 · 外圈危险")
	field.queue_redraw()


func _show_result() -> void:
	if _result_visible or str(engine.state.get("phase", "")) != "finished":
		return
	_result_visible = true
	var summary := engine.result()
	if not bool(engine.state.get("reported", false)):
		engine.state.reported = true
		var winner := int(summary.get("winner", -1))
		for index in players.size():
			var outcome := "played"
			if winner >= 0:
				outcome = "win" if index == winner else "loss"
			elif engine.players_count() == 1 and bool(summary.get("success", false)):
				outcome = "win"
			SaveStore.record_outcome(str(players[index].id), game_id, outcome, int(summary.get("score", 0)), 0, 0, {"strategy": {"correct": 1 if outcome == "win" else 0, "answered": 1}}, str(summary.get("sessionId", session_id)) + ":" + str(index))
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	content.add_child(PlaygroundUI.label(str(summary.get("reason", "这一局结束啦")), 28, accent, 700, true))
	if engine.players_count() == 1:
		content.add_child(PlaygroundUI.label("撞亮 %s / %s 个浮标 · 得分 %s" % [int(summary.get("targetsHit", 0)), int(summary.get("targetTotal", 0)), int(summary.get("score", 0))], 20, PlaygroundUI.INK, 600, true))
	else:
		var wins: Array = summary.get("wins", [0, 0])
		content.add_child(PlaygroundUI.label("局分 %s : %s · 共发生 %s 次碰撞" % [int(wins[0]), int(wins[1]), int(summary.get("bumps", 0))], 20, PlaygroundUI.INK, 600, true))
	open_modal("碰碰海湾收工", content, [
		{"text": "再碰一局", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): _close_top_modal(); back_requested.emit()},
	], "海湾边休息一下", false)
	AudioFX.play("win")
	celebrate_stage("碰碰海湾收工")
	Speech.speak(str(summary.get("reason", "碰碰海湾这一局结束啦")), "bumper-result")


func _on_pause_changed(value: bool) -> void:
	engine.cancel_inputs()
	if value:
		_save("碰碰海湾暂停")
		_save_clock = 0.0
	if is_instance_valid(field):
		field.cancel_inputs()


func checkpoint(note: String = "") -> void:
	_save(note if not note.is_empty() else "碰碰海湾检查点")


func _save(note: String, resume: bool = true) -> void:
	if engine.state.is_empty() or players.is_empty():
		return
	SaveStore.save_state(game_id, SaveStore.primary_id(game_id), engine.snapshot(), note, resume and str(engine.state.get("phase", "")) in ["playing", "finished"])


func begin_lesson(force: bool = false) -> void:
	if not force:
		return
	if not paused:
		_open_pause_tools()
	lesson_texts = [
		"拖动自己的碰碰车控制车头方向，松开拖动后让车滑行。",
		"按住“冲”蓄力，松手向车头冲撞；外侧黄色边缘有落水危险。",
		"单人模式撞亮全部浮标，双人模式把对手推出海湾，先赢两回合获胜。",
	]
	_lesson_icons = ["game", "next", "check"]
	_show_lesson_page(0)


func _finish_lesson_and_resume() -> void:
	_finish_lesson()
	_close_top_modal()


func _load_content() -> Dictionary:
	var value: Variant = ContentDB.get("bumper_bay_data")
	if value is Dictionary and not value.is_empty():
		return value.duplicate(true)
	if not FileAccess.file_exists(CONTENT_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
	return parsed.duplicate(true) if parsed is Dictionary else {}
