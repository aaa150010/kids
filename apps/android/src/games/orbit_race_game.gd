class_name NativeOrbitRaceGame
extends NativeGameScreen

const RULES = preload("res://src/games/orbit_race_rules.gd")
const FIELD = preload("res://src/ui/orbit_race_field.gd")
const CONTENT_PATH := "res://content/orbit_race.json"
const FALLBACK_TITLE := "星轨转转赛"
const FALLBACK_ACCENT := "#6f4b98"
const FALLBACK_SOFT := "#e9def5"

var engine := RULES.new()
var field: OrbitRaceField
var hud: ArcadeHud
var soft_accent := Color(FALLBACK_SOFT)
var _content: Dictionary = {}
var _result_visible := false
var _run_peak := 0


func _ready() -> void:
	if game_id.is_empty():
		game_id = "orbit_race"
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
	_run_peak = 0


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
	field.direction_requested.connect(_set_direction)
	field.boost_requested.connect(_boost)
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
		defer_result_dialog(_show_result, 0.72)


func _set_direction(seat: int, direction: int) -> void:
	if is_input_blocked() or _result_visible:
		return
	var result := engine.handle_input({"type": "lane", "seat": seat, "delta": -1 if direction < 0 else 1})
	if bool(result.get("ok", false)):
		SfxMap.play(&"move")
		FeedbackKit.haptic(3)
		field.queue_redraw()


func _boost(seat: int) -> void:
	if is_input_blocked() or _result_visible:
		return
	var result := engine.handle_input({"type": "boost", "seat": seat})
	if not bool(result.get("ok", false)):
		show_toast(str(result.get("message", "加速器还在冷却")), 0.8)
		return
	SfxMap.play(&"confirm")
	FeedbackKit.haptic(6)
	field.queue_redraw()


func _consume_events(events: Array) -> void:
	if is_instance_valid(field):
		field.consume_events(events)
	for raw in events:
		if not raw is Dictionary:
			continue
		match str(raw.get("type", "")):
			"lap":
				AudioFX.play("turn")
				FeedbackKit.haptic(6)
			"boost", "boost_gate":
				SfxMap.play(&"success")
			"stage_clear":
				AudioFX.play("win")
				show_toast("这段星环完成，下一站准备出发。", 1.1)
			"stage":
				show_toast("新的星轨亮起，注意加速带和红色路障。", 1.2)
			"finish":
				AudioFX.play("win")


func _refresh() -> void:
	if not is_instance_valid(field) or not is_instance_valid(hud):
		return
	var runners_value: Variant = engine.state.get("runners", [])
	var runners: Array = runners_value if runners_value is Array else []
	var seats := PackedStringArray()
	var total_progress := 0
	for index in runners.size():
		var runner: Dictionary = runners[index]
		var progress := int(runner.get("laps", 0)) * 1000 + int(float(runner.get("totalTravelled", 0.0)) * 28.0)
		total_progress += progress
		var lap_time := float(runner.get("bestLap", 0.0))
		seats.append("%s %s圈 · %s" % [
			"电脑" if bool(runner.get("cpu", false)) else "P%s" % (index + 1),
			int(runner.get("laps", 0)),
			"最佳 %.2f 秒" % lap_time if lap_time > 0.0 else "尾流 %d%%" % int(float(runner.get("boostCharge", 0.0)) * 100.0),
		])
	_run_peak = maxi(_run_peak, total_progress)
	hud.set_values(
		total_progress,
		_run_peak,
		float(engine.state.get("elapsed", 0.0)),
		"准备起跑" if str(engine.state.get("phase", "")) == "countdown" else "换道与超车" if str(engine.state.get("phase", "")) == "playing" else "准备下一段",
		" · ".join(seats)
	)
	set_stage_status("第 %s 段 · 左右换道，跟随前车攒尾流，点按冲刺" % (int(engine.state.get("levelIndex", 0)) + 1))
	field.queue_redraw()


func _show_result() -> void:
	if _result_visible or str(engine.state.get("phase", "")) != "finished":
		return
	_result_visible = true
	var summary := engine.result()
	var scores_value: Variant = summary.get("scores", [])
	var scores: Array = scores_value if scores_value is Array else []
	var wins_value: Variant = summary.get("stageWins", [])
	var wins: Array = wins_value if wins_value is Array else []
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.add_child(PlaygroundUI.label("星轨转转赛完成", 34, accent, 700))
	for index in scores.size():
		var runner: Dictionary = summary.get("runners", [])[index]
		body.add_child(PlaygroundUI.label(
			"%s · 完成 %s 圈 · 赢得 %s 段" % [
				"电脑车手" if bool(runner.get("cpu", false)) else "玩家%s" % ("一" if index == 0 else "二"),
				int(scores[index]),
				int(wins[index]) if index < wins.size() else 0,
			],
			21,
			PlaygroundUI.INK,
			600,
			true
		))
	open_modal("本局结束", body, [
		{"text": "再玩一局", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): _close_top_modal(); back_requested.emit()},
	], "退出后本局成绩不会保留", false)
	celebrate_stage("星轨终点到达")
	AudioFX.play("win")


func show_help() -> void:
	var lines := [
		"左右滑动切换三条车道，通过终点线才算一圈。弯道内外线速度不同。",
		"跟随前车可积攒尾流；能量满后轻点自己半屏冲刺，黄色能量门会立即充满能量。",
		"避开红色占道障碍，先完成规定圈数赢得赛段；全部赛段结束时比较胜场。",
	]
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	for line in lines:
		body.add_child(PlaygroundUI.label(line, 18, PlaygroundUI.INK, 600, true))
	open_modal("星轨转转赛规则", body, [
		{"text": "读给我听", "icon": "speech", "kind": "soft", "callback": func(): Speech.speak(" ".join(PackedStringArray(lines)), "orbit-help")},
		{"text": "知道了", "icon": "check", "kind": "primary", "callback": func(): _close_top_modal()},
	], "单人计时或双人同屏")
	Speech.speak(" ".join(PackedStringArray(lines)), "orbit-help")


func begin_lesson(force: bool = false) -> void:
	if not force:
		return
	if not paused:
		_open_pause_tools()
	lesson_texts = [
		"在属于自己的半屏左右拖动，平滑切换到另一条车道。",
		"跟随前车攒满尾流，再轻点半屏超车；黄色能量门可以立即补满。",
		"弯道选内线省距离，外线更稳定；避开红色占道障碍。",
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
	var value: Variant = ContentDB.get("orbit_race_data")
	if value is Dictionary and not (value as Dictionary).is_empty():
		return value
	if not FileAccess.file_exists(CONTENT_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
	return parsed if parsed is Dictionary else {}
