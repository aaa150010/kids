class_name NativeBrawlBoxGame
extends NativeGameScreen

# 玩法行为参考：4399《疯狂小人战斗》的平台合战与固定波次；平台输入参考
# godotengine/godot-demo-projects（MIT）。本作角色、纸箱波浪和原创舞台不复制原画。
const RULES = preload("res://src/games/brawl_box_rules.gd")
const FIELD = preload("res://src/ui/brawl_box_field.gd")
const CONTENT_PATH := "res://content/brawl_box.json"
const FALLBACK_TITLE := "纸箱小人擂台"
const FALLBACK_ACCENT := "#6f8e4e"
const FALLBACK_SOFT := "#eef2d2"

var engine := RULES.new()
var field: BrawlBoxField
var hud: ArcadeHud
var soft_accent := Color(FALLBACK_SOFT)
var _content: Dictionary = {}
var _save_clock := 0.0
var _result_visible := false
var _result_pending := false
var _peak_score := 0


func _ready() -> void:
	if game_id.is_empty():
		game_id = "brawl_box"
	_apply_fallbacks()
	mode_id = "classic"
	_content = _load_content()
	SaveStore.set_context(game_id, mode_id, players.map(func(player): return str(player.id)))
	build_shell()
	pause_changed.connect(_on_pause_changed)
	_start_session()
	_build_ui()
	_save("纸箱小人擂台开局")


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
	hud.configure(FALLBACK_TITLE, accent, soft_accent)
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
			_save("纸箱小人擂台结束", false)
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
		_save("纸箱小人擂台自动检查点")
	_refresh()


func _on_field_action(action: Dictionary) -> void:
	if paused or is_input_blocked() or _result_visible:
		return
	var result := engine.handle_input(action)
	if not bool(result.get("ok", false)):
		if str(action.get("type", "")) in ["jump", "attack"]:
			show_toast(str(result.get("message", "这个动作现在不能用。")))
		return
	if str(action.get("type", "")) == "jump":
		SfxMap.play(&"tap")
	elif str(action.get("type", "")) == "attack":
		SfxMap.play(&"move")
		FeedbackKit.haptic(7)
	var events := engine.drain_events()
	if not events.is_empty():
		field.consume_events(events)
		_for_event_sounds(events)
	_save("纸箱小人擂台操作检查点")
	_refresh()


func _for_event_sounds(events: Array) -> void:
	for raw in events:
		if not raw is Dictionary:
			continue
		match str(raw.get("type", "")):
			"hit":
				AudioFX.play("capture")
				FeedbackKit.haptic(10)
			"break":
				AudioFX.play("pair")
				FeedbackKit.haptic(8)
			"hurt", "fall":
				AudioFX.play("wrong")
				FeedbackKit.haptic(14)
			"shield", "pickup":
				AudioFX.play("pair")
				FeedbackKit.haptic(8)
			"wave_clear":
				AudioFX.play("correct")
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
	var hearts := PackedStringArray()
	var fighters: Array = engine.state.get("fighters", [])
	for fighter in fighters:
		hearts.append(str(int(fighter.get("hearts", 0))))
	var wave := int(engine.state.get("waveIndex", 0)) + 1
	var wave_total: int = engine.state.get("waveList", []).size()
	var status := "第 %s/%s 波" % [wave, wave_total]
	if float(engine.state.get("waveIntermission", 0.0)) > 0.0:
		status = "下一波准备"
	hud.set_values(score, _peak_score, float(engine.state.get("elapsed", 0.0)), status, "体力 %s · 连击 %s" % ["/".join(hearts), int(engine.state.get("combo", 0))])
	set_stage_status("左右移动、跳跃、拍击纸箱怪 · 单人守擂或双人合战")
	field.queue_redraw()


func _show_result() -> void:
	if _result_visible or str(engine.state.get("phase", "")) != "finished":
		return
	_result_visible = true
	var summary := engine.result()
	if not bool(engine.state.get("reported", false)):
		engine.state.reported = true
		for index in players.size():
			var outcome := "win" if bool(summary.get("success", false)) else "loss"
			SaveStore.record_outcome(str(players[index].id), game_id, outcome, int(summary.get("score", 0)), 0, 0, {"strategy": {"correct": 1 if outcome == "win" else 0, "answered": 1}}, session_id + ":" + str(index))
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	content.add_child(PlaygroundUI.label(str(summary.get("reason", "这一局结束啦")), 28, accent, 700, true))
	content.add_child(PlaygroundUI.label("守住 %s / %s 波 · 击破 %s 个纸箱怪 · 最高连击 %s · 得分 %s" % [
		int(summary.get("wave", 0)),
		int(summary.get("waveTotal", 0)),
		int(summary.get("enemiesDefeated", 0)),
		int(summary.get("maxCombo", 0)),
		int(summary.get("score", 0)),
	], 20, PlaygroundUI.INK, 600, true))
	open_modal("纸箱擂台收工", content, [
		{"text": "再守一轮", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): _close_top_modal(); back_requested.emit()},
	], "纸箱已经收好", false)
	AudioFX.play("win")
	celebrate_stage("纸箱擂台收工")
	Speech.speak(str(summary.get("reason", "纸箱小人擂台这一局结束啦")), "brawl-box-result")


func _on_pause_changed(value: bool) -> void:
	engine.cancel_inputs()
	if value:
		_save("纸箱小人擂台暂停")
		_save_clock = 0.0
	if is_instance_valid(field):
		field.cancel_inputs()


func checkpoint(note: String = "") -> void:
	_save(note if not note.is_empty() else "纸箱小人擂台检查点")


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
		"用左右按钮移动，点“跳”跨过平台，点“拍”攻击身边的纸箱怪。",
		"纸箱怪会朝靠近的队员移动，起手时先亮出动作；抓住前摇躲开，再拍回去。",
		"单人守擂或双人合战都要完成全部固定波次，掉下平台会失去一颗心。",
	]
	_lesson_icons = ["game", "next", "check"]
	_show_lesson_page(0)


func _finish_lesson_and_resume() -> void:
	_finish_lesson()
	_close_top_modal()


func _load_content() -> Dictionary:
	var value: Variant = ContentDB.get("brawl_box_data")
	if value is Dictionary and not value.is_empty():
		return value.duplicate(true)
	if not FileAccess.file_exists(CONTENT_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
	return parsed.duplicate(true) if parsed is Dictionary else {}
