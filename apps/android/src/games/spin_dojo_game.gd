class_name NativeSpinDojoGame
extends NativeGameScreen

# 玩法行为参考：4399《炫酷旋转忍者2》的移动与蓄力近战循环；2D 输入结构参考
# godotengine/godot-demo-projects（MIT）。本作名称、武场、角色和固定关卡原创。
const RULES = preload("res://src/games/spin_dojo_rules.gd")
const FIELD = preload("res://src/ui/spin_dojo_field.gd")
const CONTENT_PATH := "res://content/spin_dojo.json"
const FALLBACK_TITLE := "旋转小武场"
const FALLBACK_ACCENT := "#8b5bb3"
const FALLBACK_SOFT := "#efe4fb"

var engine := RULES.new()
var field: SpinDojoField
var hud: ArcadeHud
var soft_accent := Color(FALLBACK_SOFT)
var _content: Dictionary = {}
var _save_clock := 0.0
var _result_visible := false
var _result_pending := false
var _peak_score := 0


func _ready() -> void:
	if game_id.is_empty():
		game_id = "spin_dojo"
	_apply_fallbacks()
	mode_id = "classic"
	_content = _load_content()
	SaveStore.set_context(game_id, mode_id, players.map(func(player): return str(player.id)))
	build_shell()
	pause_changed.connect(_on_pause_changed)
	_start_session()
	_build_ui()
	_save("旋转小武场开局")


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
	_save_clock = 0.0
	_result_visible = false
	_result_pending = false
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
	_refresh()


func _process(delta: float) -> void:
	super._process(delta)
	if paused or not is_instance_valid(field) or is_input_blocked():
		return
	if str(engine.state.get("phase", "")) == "finished":
		if not _result_pending and not _result_visible:
			_result_pending = true
			_save("旋转小武场结束", false)
			defer_result_dialog(_show_result, 0.55)
		return
	engine.tick(delta)
	var events := engine.drain_events()
	if not events.is_empty():
		field.consume_events(events)
		_for_event_sounds(events)
	_save_clock += delta
	if _save_clock >= 2.0:
		_save_clock = 0.0
		_save("旋转小武场自动检查点")
	_refresh()


func _on_field_action(action: Dictionary) -> void:
	if paused or is_input_blocked() or _result_visible:
		return
	var result := engine.handle_input(action)
	if not bool(result.get("ok", false)):
		if str(action.get("type", "")) in ["charge", "release", "strike"]:
			show_toast(str(result.get("message", "旋刃正在回气。")))
		return
	match str(action.get("type", "")):
		"charge":
			SfxMap.play(&"select")
		"release", "strike":
			SfxMap.play(&"move")
			FeedbackKit.haptic(8)
	var events := engine.drain_events()
	if not events.is_empty():
		field.consume_events(events)
		_for_event_sounds(events)
	_save("旋转小武场操作检查点")
	_refresh()


func _for_event_sounds(events: Array) -> void:
	for raw in events:
		if not raw is Dictionary:
			continue
		match str(raw.get("type", "")):
			"hit":
				AudioFX.play("capture")
				FeedbackKit.haptic(12)
			"break":
				AudioFX.play("pair")
				FeedbackKit.haptic(10)
			"block":
				AudioFX.play("turn")
				FeedbackKit.haptic(8)
			"windup":
				SfxMap.play(&"select")
			"complete":
				AudioFX.play("win")
				FeedbackKit.haptic(16)
			"swing":
				SfxMap.play(&"move")


func _refresh() -> void:
	if not is_instance_valid(hud) or not is_instance_valid(field):
		return
	if str(engine.state.get("phase", "")) == "empty":
		hud.set_values(0, 0, 0.0, "内容未准备", str(engine.state.get("reason", "")))
		field.queue_redraw()
		return
	var score := int(engine.state.get("score", 0))
	_peak_score = maxi(_peak_score, score)
	var extra := ""
	if engine.players_count() == 1:
		var remaining := 0
		var dummies_value: Variant = engine.state.get("dummies", [])
		if dummies_value is Array:
			for raw in dummies_value:
				if raw is Dictionary and int(raw.get("hp", 0)) > 0:
					remaining += 1
		extra = "剩余木桩 %s · 连击 %s" % [remaining, int(engine.state.get("combo", 0))]
	else:
		var fighters: Array = engine.state.get("fighters", [])
		extra = "体力 %s:%s" % [int(fighters[0].get("hp", 0)), int(fighters[1].get("hp", 0))]
	var time_left := float(engine.state.get("timer", 0.0))
	hud.set_values(score, _peak_score, float(engine.state.get("elapsed", 0.0)), "看前摇、选方向、适时格挡", "%s · %02d:%02d" % [extra, int(time_left) / 60, int(time_left) % 60])
	set_stage_status("拖动朝向 · 按住旋刃蓄力后松开 · 按住“挡”正面格挡")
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
			SaveStore.record_outcome(str(players[index].id), game_id, outcome, int(summary.get("score", 0)), 0, 0, {"strategy": {"correct": 1 if outcome == "win" else 0, "answered": 1}}, session_id + ":" + str(index))
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	content.add_child(PlaygroundUI.label(str(summary.get("reason", "这一局结束啦")), 28, accent, 700, true))
	if engine.players_count() == 1:
		content.add_child(PlaygroundUI.label("命中 %s 次 · 最高连击 %s · 得分 %s" % [int(summary.get("hits", 0)), int(summary.get("maxCombo", 0)), int(summary.get("score", 0))], 20, PlaygroundUI.INK, 600, true))
	else:
		var fighters: Array = summary.get("fighters", [])
		content.add_child(PlaygroundUI.label("玩家一体力 %s · 玩家二体力 %s" % [int(fighters[0].get("hp", 0)), int(fighters[1].get("hp", 0))], 20, PlaygroundUI.INK, 600, true))
	open_modal("旋转小武场收工", content, [
		{"text": "再挥一轮", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): _close_top_modal(); back_requested.emit()},
	], "武场已经安静下来", false)
	AudioFX.play("win")
	celebrate_stage("旋转小武场收工")
	Speech.speak(str(summary.get("reason", "旋转小武场这一局结束啦")), "spin-dojo-result")


func _on_pause_changed(value: bool) -> void:
	engine.cancel_inputs()
	if value:
		_save("旋转小武场暂停")
		_save_clock = 0.0
	if is_instance_valid(field):
		field.cancel_inputs()


func checkpoint(note: String = "") -> void:
	_save(note if not note.is_empty() else "旋转小武场检查点")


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
		"拖动小武者移动并选择朝向；松开后会先举起旋刃预警，再挥击。",
		"按住“挡”朝正面格挡；背后攻击仍会命中，格挡成功会让对手短暂停顿。",
		"单人模式击破全部木桩，双人模式先打掉对方全部体力获胜。",
	]
	_lesson_icons = ["game", "next", "check"]
	_show_lesson_page(0)


func _finish_lesson_and_resume() -> void:
	_finish_lesson()
	_close_top_modal()


func _load_content() -> Dictionary:
	var value: Variant = ContentDB.get("spin_dojo_data")
	if value is Dictionary and not value.is_empty():
		return value.duplicate(true)
	if not FileAccess.file_exists(CONTENT_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
	return parsed.duplicate(true) if parsed is Dictionary else {}
