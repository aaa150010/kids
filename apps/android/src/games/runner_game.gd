class_name NativeRunnerGame
extends NativeGameScreen

const RUNNER_ACCENT := "#5d743c"
const RUNNER_SOFT := "#e8f0da"
const RUNNER_RULES := preload("res://src/games/runner_rules.gd")

var engine = RUNNER_RULES.new()
var field: RunnerField
var hud: ArcadeHud
var _save_clock := 0.0
var _finished := false
var _best_score := 0
var _result_delay := 0.0


func _ready() -> void:
	if game_id.is_empty():
		game_id = "runner"
	if str(game_meta.get("title", "")).strip_edges().is_empty():
		game_meta.title = "森林小飞跑"
	if str(game_meta.get("accent", "")).strip_edges().is_empty():
		game_meta.accent = RUNNER_ACCENT
	if str(game_meta.get("soft", "")).strip_edges().is_empty():
		game_meta.soft = RUNNER_SOFT
	accent = PlaygroundUI.color(str(game_meta.get("accent", RUNNER_ACCENT)))
	mode_id = "arcade"
	SaveStore.set_context(game_id, mode_id, players.map(func(player): return str(player.id)))
	build_shell()
	pause_changed.connect(_on_pause_changed)
	_best_score = _best_for_player()
	var stored := SaveStore.load_state(game_id, players.map(func(player): return str(player.id)))
	if not stored.is_empty() and engine.restore(stored):
		players = engine.state.players.duplicate(true)
	else:
		_new_run()
	_build_screen()
	_refresh()
	_save("森林小飞跑准备")
	if str(engine.state.get("phase", "")) == "result":
		call_deferred("_show_result")


func _new_run() -> void:
	engine.create_session({
		"gameId": game_id,
		"modeId": "arcade",
		"players": players.duplicate(true),
		"difficulty": difficulty,
		"config": _content_config(),
		"seed": Time.get_ticks_usec(),
	})
	session_id = str(engine.state.get("sessionId", ""))
	_finished = false
	_save_clock = 0.0


func _content_config() -> Dictionary:
	var path := "res://content/runner.json"
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed.get("config", {}) if parsed is Dictionary else {}


func _build_screen() -> void:
	PlaygroundUI.clear(content_root)
	hud = ArcadeHud.new()
	hud.configure("森林小飞跑", accent, PlaygroundUI.color(RUNNER_SOFT))
	content_root.add_child(hud)
	field = RunnerField.new()
	field.accent = accent
	field.soft = PlaygroundUI.color(RUNNER_SOFT)
	field.bind(engine)
	field.jump_requested.connect(_do_jump)
	field.slide_requested.connect(_do_slide)
	field.jump_released.connect(func(): engine.handle_input({"type":"jump_release"}))
	field.slide_released.connect(func(): engine.handle_input({"type":"slide_release"}))
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_root.add_child(field)
	var tools := HFlowContainer.new()
	tools.alignment = FlowContainer.ALIGNMENT_CENTER
	tools.add_theme_constant_override("h_separation", 12)
	tools.add_theme_constant_override("v_separation", 6)
	var jump_button := PlaygroundUI.button("按住跳高", accent, _do_jump, "primary")
	jump_button.custom_minimum_size = Vector2(180, 56)
	jump_button.button_up.connect(func(): engine.handle_input({"type":"jump_release"}))
	tools.add_child(jump_button)
	var slide_button := PlaygroundUI.button("滑过去", accent, _do_slide, "soft")
	slide_button.custom_minimum_size = Vector2(180, 56)
	slide_button.button_up.connect(func(): engine.handle_input({"type":"slide_release"}))
	tools.add_child(slide_button)
	set_game_tools(tools)


func _process(delta: float) -> void:
	super._process(delta)
	if paused or not is_instance_valid(field) or is_input_blocked():
		return
	var phase := str(engine.state.get("phase", ""))
	if phase == "result":
		if _result_delay > 0.0:
			_result_delay = maxf(0.0, _result_delay - delta)
			field.queue_redraw()
			return
		_show_result()
		return
	if phase == "playing":
		engine.tick(delta)
		var events: Array = engine.drain_events()
		if not events.is_empty():
			field.consume_events(events)
			for event in events:
				match str(event.get("type", "")):
					"buffered_jump":
						field.flash_action("jump")
						SfxMap.play(&"jump")
					"buffered_slide", "land":
						SfxMap.play(&"drop")
					"hit":
						SfxMap.play(&"mistake")
						FeedbackKit.haptic(10)
					"magnet", "shield", "stage":
						SfxMap.play(&"success")
		field.queue_redraw()
		_save_clock += delta
		if _save_clock >= 2.0:
			_save_clock = 0.0
			_save("森林小飞跑自动保存")
		_refresh()
		if str(engine.state.get("phase", "")) == "result":
			_save("森林小飞跑本局结束", false)
			_result_delay = 0.56
	else:
		_save_clock = 0.0


func _do_jump() -> void:
	if _finished or is_input_blocked() or not is_instance_valid(field):
		return
	var result: Dictionary = engine.handle_input({"type": "jump"})
	if bool(result.get("changed", false)):
		field.queue_redraw()
		field.flash_action("jump")
		SfxMap.play(&"jump")
		FeedbackKit.haptic(4)
		_save("森林小飞跑跳跃保存")


func _do_slide() -> void:
	if _finished or is_input_blocked() or not is_instance_valid(field):
		return
	var result: Dictionary = engine.handle_input({"type": "slide"})
	if bool(result.get("changed", false)):
		field.queue_redraw()
		field.flash_action("slide")
		SfxMap.play(&"drop")
		_save("森林小飞跑滑铲保存")


func _refresh() -> void:
	if hud == null or not is_instance_valid(hud):
		return
	var player: Dictionary = engine.state.get("player", {}) if engine.state.get("player") is Dictionary else {}
	var score := int(engine.state.get("score", 0))
	_best_score = maxi(_best_score, _best_for_player())
	hud.set_values(
		score,
		_best_score,
		float(engine.state.get("elapsed", 0.0)),
		"生命 %s/%s" % [int(player.get("hearts", 0)), int(player.get("maxHearts", 3))],
		"第 %s/3 段 · 金币 %s" % [mini(3, int(engine.state.get("stage", 1))), int(engine.state.get("coins", 0))]
	)
	if field != null and is_instance_valid(field):
		field.queue_redraw()


func _show_result() -> void:
	if _finished or str(engine.state.get("phase", "")) != "result":
		return
	_finished = true
	if not bool(engine.state.get("reported", false)) and not players.is_empty():
		engine.state.reported = true
		var summary: Dictionary = engine.result()
		SaveStore.record_outcome(
			str(players[0].id),
			game_id,
			"played",
			int(summary.get("score", 0)),
			0,
			0,
			{},
			str(engine.state.get("sessionId", session_id))
		)
		_save("森林小飞跑本局完成", false)
	var summary: Dictionary = engine.result()
	var score := int(summary.get("score", 0))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.add_child(PlaygroundUI.label("森林路线完成" if bool(engine.state.get("courseComplete", false)) else "得分 %s" % score, 38, accent, 700))
	body.add_child(PlaygroundUI.label("本局得分 %s" % score, 26, accent, 700, true))
	body.add_child(PlaygroundUI.label(
		"完成 %s/3 段 · 收集 %s 枚金币 · 本款最佳 %s" % [
			mini(3, int(engine.state.get("stage", 1))),
			int(summary.get("coins", 0)),
			maxi(_best_score, score),
		],
		21,
		PlaygroundUI.INK,
		600,
		true
	))
	open_modal("森林小飞跑 · 本局结束", body, [
		{"text": "再来一局", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): _close_top_modal(); back_requested.emit()},
	], "本款最佳会保留；重开从草坡轻跳开始", false)
	Speech.speak("本局完成 %s 段路线，收集 %s 枚金币，得分 %s。" % [mini(3, int(engine.state.get("stage", 1))), int(summary.get("coins", 0)), score], "runner-result")
	AudioFX.play("win")


func show_help() -> void:
	var lines := [
		"按下画面或跳跃按钮立即起跳，按得久跳得高，松开提前落下。",
		"自动向前跑，越跑越快；金币会增加分数，撞到障碍会少一颗心。",
		"空中下滑会快速落地并接滑铲。离开边缘后仍有短暂起跳机会。",
	]
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	for line in lines:
		body.add_child(PlaygroundUI.label(line, 18, PlaygroundUI.INK, 600, true))
	open_modal("森林小飞跑规则", body, [
		{"text": "读给我听", "icon": "speech", "kind": "soft", "callback": func(): Speech.speak(" ".join(PackedStringArray(lines)), "runner-help")},
		{"text": "知道了", "icon": "check", "kind": "primary", "callback": func(): _close_top_modal()},
	], "单人路线 · 三段森林练习")
	Speech.speak(" ".join(PackedStringArray(lines)), "runner-help")


func begin_lesson(force: bool = false) -> void:
	if force:
		show_help()


func _on_pause_changed(value: bool) -> void:
	if value:
		_save_clock = 0.0
		engine.cancel_buffered_input()
		if is_instance_valid(field):
			field.cancel_gesture()
		_save("森林小飞跑暂停补存")
	elif field != null and is_instance_valid(field):
		field.queue_redraw()


func _best_for_player() -> int:
	if players.is_empty():
		return 0
	var record: Dictionary = SaveStore.records_for(str(players[0].id))
	var games_value: Variant = record.get("games", {})
	var entry: Variant = games_value.get(game_id, {}) if games_value is Dictionary else {}
	return maxi(maxi(0, int(entry.get("bestScore", 0))) if entry is Dictionary else 0, int(SaveStore.progress(game_id).get("bestScore", 0)))


func _save(note: String, resume: bool = true) -> void:
	if engine.state.is_empty() or players.is_empty():
		return
	SaveStore.save_state(game_id, str(players[0].id), engine.snapshot(), note, resume and str(engine.state.get("phase", "")) == "playing")
