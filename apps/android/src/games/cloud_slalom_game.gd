class_name NativeCloudSlalomGame
extends NativeGameScreen

const RULES = preload("res://src/games/cloud_slalom_rules.gd")
const FIELD = preload("res://src/ui/cloud_slalom_field.gd")
const CONTENT_PATH := "res://content/cloud_slalom.json"
const FALLBACK_TITLE := "云层穿越机"
const FALLBACK_ACCENT := "#3e78a3"
const FALLBACK_SOFT := "#dff0fa"

var engine := RULES.new()
var field: CloudSlalomField
var hud: ArcadeHud
var soft_accent := Color(FALLBACK_SOFT)
var _content: Dictionary = {}
var _result_visible := false
var _peak_score := 0


func _ready() -> void:
	if game_id.is_empty():
		game_id = "cloud_slalom"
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
	field.move_requested.connect(_move_plane)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(field)
	set_content(root)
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


func _move_plane(x: float, y: float) -> void:
	if is_input_blocked() or _result_visible:
		return
	engine.handle_input({"type": "move", "x": x, "y": y})
	if is_instance_valid(field):
		field.queue_redraw()


func _consume_events(events: Array) -> void:
	if is_instance_valid(field):
		field.consume_events(events)
	for raw in events:
		if not raw is Dictionary:
			continue
		match str(raw.get("type", "")):
			"gate":
				SfxMap.play(&"success")
				FeedbackKit.haptic(4)
			"near_miss":
				SfxMap.play(&"success")
				show_toast("擦过雷暴 +12", 0.7)
			"weather":
				show_toast("顺风加速" if str(raw.get("kind", "")) == "updraft" else "乱流来了，轻轻修正", 0.8)
			"hurt":
				SfxMap.play(&"error")
				FeedbackKit.haptic(13)
			"shield":
				SfxMap.play(&"success")
				FeedbackKit.haptic(5)
			"stage_clear":
				AudioFX.play("turn")
				show_toast("穿过这一层云海，继续向上。", 1.0)
			"finish":
				AudioFX.play("win")


func _refresh() -> void:
	if not is_instance_valid(field) or not is_instance_valid(hud):
		return
	var score := int(engine.state.get("score", 0))
	_peak_score = maxi(_peak_score, score)
	var phase := str(engine.state.get("phase", ""))
	var status := "躲开云墙" if phase == "playing" else "准备下一层" if phase == "stage_clear" else "本局结束"
	var shield_text := " · 护盾已充能" if bool(engine.state.get("shieldCharge", false)) else ""
	hud.set_values(
		score,
		_peak_score,
		float(engine.state.get("elapsed", 0.0)),
		status,
		"第 %s 层 · 生命 %s · 星星 %s · 气流 %.1f%s" % [
			int(engine.state.get("stageIndex", 0)) + 1,
			int(engine.state.get("lives", 0)),
			int(engine.state.get("stars", 0)),
			float(engine.state.get("windX", 0.0)),
			shield_text,
		]
	)
	set_stage_status("%s · 拖动引导，松手后飞机会缓慢停下" % status)
	field.queue_redraw()


func _show_result() -> void:
	if _result_visible or str(engine.state.get("phase", "")) != "finished":
		return
	_result_visible = true
	var summary := engine.result()
	var stage_values: Variant = engine.state.get("stages", [])
	var stage_total := maxi(1, stage_values.size() if stage_values is Array else 1)
	var completed := int(summary.get("level", 0)) >= stage_total and int(summary.get("lives", 0)) > 0 and int(summary.get("winner", -1)) == 0
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.add_child(PlaygroundUI.label("穿过全部云层" if completed else "这次停在云海", 34, accent, 700))
	body.add_child(PlaygroundUI.label(
		"得分 %s · 星星 %s · 飞行距离 %s" % [
			int(summary.get("score", 0)),
			int(summary.get("stars", 0)),
			int(summary.get("distance", 0)),
		],
		22,
		PlaygroundUI.INK,
		600,
		true
	))
	body.add_child(PlaygroundUI.label("下一次换一条更稳的云路，继续挑战。", 18, PlaygroundUI.INK_SOFT, 500, true))
	open_modal("本局结束", body, [
		{"text": "再飞一次", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): _close_top_modal(); back_requested.emit()},
	], "退出后本局成绩不会保留", false)
	if completed:
		celebrate_stage("穿过最后一层云海")
		AudioFX.play("win")
	else:
		AudioFX.play("turn")


func show_help() -> void:
	var lines := [
		"拖动屏幕控制飞机上下左右移动，飞机会自动向前穿越云层。",
		"从云墙中间的缝隙穿过会得分，偏在一侧的风险星奖励更高，但更靠近云墙。",
		"绿色顺风会推动飞机，紫色乱流会摇晃；雷暴出现预警后才会落雷，提前绕开。",
	]
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	for line in lines:
		body.add_child(PlaygroundUI.label(line, 18, PlaygroundUI.INK, 600, true))
	open_modal("云层穿越机规则", body, [
		{"text": "读给我听", "icon": "speech", "kind": "soft", "callback": func(): Speech.speak(" ".join(PackedStringArray(lines)), "cloud-help")},
		{"text": "知道了", "icon": "check", "kind": "primary", "callback": func(): _close_top_modal()},
	], "单人敏捷挑战")
	Speech.speak(" ".join(PackedStringArray(lines)), "cloud-help")


func begin_lesson(force: bool = false) -> void:
	if not force:
		return
	if not paused:
		_open_pause_tools()
	lesson_texts = [
		"按住并拖动画面，控制飞机上下左右移动。",
		"顺着绿色气流能省力，紫色乱流要提前减速修正。",
		"雷暴预警后再落雷；护盾可以挡住一次碰撞，风险星要靠边缘收集。",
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
	engine.cancel_input()
	if is_instance_valid(field) and value:
		field.suspend_effects()
	elif is_instance_valid(field):
		field.cancel_inputs()


func checkpoint(_note: String = "") -> void:
	pass


func _load_content() -> Dictionary:
	var value: Variant = ContentDB.get("cloud_slalom_data")
	if value is Dictionary and not (value as Dictionary).is_empty():
		return value
	if not FileAccess.file_exists(CONTENT_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
	return parsed if parsed is Dictionary else {}
