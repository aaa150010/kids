class_name NativeTetrisGame
extends NativeGameScreen

const TETRIS_SOFT := "#e4ecf5"
const TETRIS_ACCENT := "#4d6f91"
const TETRIS_RULES_SCRIPT := preload("res://src/games/tetris_rules.gd")

var engine = TETRIS_RULES_SCRIPT.new()
var field: TetrisField
var hud: ArcadeHud
var _save_clock := 0.0
var _finished := false
var _best_score := 0
var _result_delay := 0.0


func _ready() -> void:
	if game_id.is_empty():
		game_id = "tetris"
	if str(game_meta.get("title", "")).strip_edges().is_empty():
		game_meta.title = "积木落落乐"
	if str(game_meta.get("accent", "")).strip_edges().is_empty():
		game_meta.accent = TETRIS_ACCENT
	if str(game_meta.get("soft", "")).strip_edges().is_empty():
		game_meta.soft = TETRIS_SOFT
	accent = PlaygroundUI.color(str(game_meta.get("accent", TETRIS_ACCENT)))
	mode_id = "arcade"
	SaveStore.set_context(game_id, mode_id, players.map(func(player): return str(player.id)))
	build_shell()
	pause_changed.connect(_on_pause_changed)
	var stored := SaveStore.load_state(game_id, players.map(func(player): return str(player.id)))
	if not stored.is_empty() and engine.restore(stored):
		players = engine.state.players.duplicate(true)
		_best_score = _best_for_player()
		if str(engine.state.get("phase", "")) == "result":
			_build_screen()
			_refresh()
			call_deferred("_show_result")
			return
	else:
		_new_run()
	_best_score = _best_for_player()
	_build_screen()
	_refresh()
	_save("积木落落乐准备")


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
	var path := "res://content/tetris.json"
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed.get("config", {}) if parsed is Dictionary else {}


func _build_screen() -> void:
	PlaygroundUI.clear(content_root)
	hud = ArcadeHud.new()
	hud.configure("积木落落乐", accent, PlaygroundUI.color(TETRIS_SOFT))
	content_root.add_child(hud)
	field = TetrisField.new()
	field.accent = accent
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	field.bind(engine)
	field.action_requested.connect(_on_field_action)
	content_root.add_child(field)
	var controls := HFlowContainer.new()
	controls.alignment = FlowContainer.ALIGNMENT_CENTER
	controls.add_theme_constant_override("h_separation", 8)
	controls.add_theme_constant_override("v_separation", 6)
	controls.add_child(_button("左移", func(): _do_action({"type": "move", "dir": "left"})))
	controls.add_child(_button("暂存", func(): _do_action({"type": "hold"})))
	controls.add_child(_button("旋转", func(): _do_action({"type": "rotate"})))
	controls.add_child(_button("右移", func(): _do_action({"type": "move", "dir": "right"})))
	controls.add_child(_button("软降", func(): _do_action({"type": "soft_drop"})))
	controls.add_child(_button("落下", func(): _do_action({"type": "hard_drop"})))
	set_game_tools(controls)


func _button(text: String, callback: Callable) -> Button:
	var button := PlaygroundUI.button(text, accent, callback, "soft")
	button.custom_minimum_size = Vector2(108, 54)
	button.add_theme_font_size_override("font_size", 18)
	return button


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
		if not events.is_empty() and is_instance_valid(field):
			field.consume_events(events)
		field.queue_redraw()
		_save_clock += delta
		if _save_clock >= 2.0:
			_save_clock = 0.0
			_save("积木落落乐自动保存")
		_refresh()
		if str(engine.state.get("phase", "")) == "result":
			_save("积木落落乐本局结束", false)
			_result_delay = 0.62


func _on_field_action(action: Dictionary) -> void:
	_do_action(action)


func _do_action(action: Dictionary) -> void:
	if _finished or is_input_blocked() or str(engine.state.get("phase", "")) != "playing":
		return
	var result := engine.handle_input(action)
	if not bool(result.get("ok", false)):
		show_toast(str(result.get("message", "现在不能这样操作")))
		return
	if bool(result.get("changed", false)):
		if field != null and is_instance_valid(field):
			field.consume_action(action, result)
			var events: Array = engine.drain_events()
			if not events.is_empty():
				field.consume_events(events)
		SfxMap.play(&"move" if str(action.get("type", "")) == "move" else &"tap")
		_save("积木落落乐操作保存")
		_refresh()
	if str(engine.state.get("phase", "")) == "result":
		_save("积木落落乐本局结束", false)
		_result_delay = 0.62


func _refresh() -> void:
	if hud == null or not is_instance_valid(hud):
		return
	var score := int(engine.state.get("score", 0))
	_best_score = maxi(_best_score, _best_for_player())
	hud.set_values(score, _best_score, float(engine.state.get("elapsed", 0.0)), "等级 %s" % int(engine.state.get("level", 1)), "消行 %s" % int(engine.state.get("lines", 0)))
	if field != null and is_instance_valid(field):
		field.set_interaction_enabled(str(engine.state.get("phase", "")) == "playing")
		field.queue_redraw()


func _show_result() -> void:
	if _finished or str(engine.state.get("phase", "")) != "result":
		return
	_finished = true
	if not bool(engine.state.get("reported", false)) and not players.is_empty():
		engine.state.reported = true
		SaveStore.record_outcome(
			str(players[0].id),
			game_id,
			"played",
			int(engine.state.get("score", 0)),
			0,
			0,
			{},
			str(engine.state.get("sessionId", session_id))
		)
		_save("积木落落乐本局完成", false)
	var score := int(engine.state.get("score", 0))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.add_child(PlaygroundUI.label("本局得分 %s" % score, 42, accent, 700))
	body.add_child(PlaygroundUI.label("消行 %s · 等级 %s · 本局最高 %s" % [
		int(engine.state.get("lines", 0)),
		int(engine.state.get("level", 1)),
		maxi(_best_score, score),
	], 20, PlaygroundUI.INK, 600, true))
	body.add_child(PlaygroundUI.label("积木堆到顶端也没关系，再开一局继续练。", 17, PlaygroundUI.INK_SOFT, 500, true))
	open_modal("积木落落乐 · 本局结束", body, [
		{"text": "再来一局", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): _close_top_modal(); back_requested.emit()},
	], "退出后本局成绩不会保留", false)
	Speech.speak("本局得分 %s，消行 %s，等级 %s。" % [score, int(engine.state.get("lines", 0)), int(engine.state.get("level", 1))], "tetris-result")
	AudioFX.play("win")


func show_help() -> void:
	var lines := [
		"用底部按钮或左右滑动移动积木，点“旋转”换方向。",
		"积木落地并停住后会锁定；填满一整行就会消除并得分。",
		"消行越多速度越快，积木堆到顶端就结束。按暂存键可以换一块，落地后暂存块才会恢复。",
	]
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	for line in lines:
		body.add_child(PlaygroundUI.label(line, 18, PlaygroundUI.INK, 600, true))
	open_modal("积木落落乐规则", body, [
		{"text": "读给我听", "icon": "speech", "kind": "soft", "callback": func(): Speech.speak(" ".join(PackedStringArray(lines)), "tetris-help")},
		{"text": "知道了", "icon": "check", "kind": "primary", "callback": func(): _close_top_modal()},
	], "单人街机 · 最高分挑战")
	Speech.speak(" ".join(PackedStringArray(lines)), "tetris-help")


func begin_lesson(force: bool = false) -> void:
	if force:
		show_help()


func _on_pause_changed(value: bool) -> void:
	if value:
		_save_clock = 0.0
		_save("积木落落乐暂停补存")
	elif field != null and is_instance_valid(field):
		field.queue_redraw()


func _best_for_player() -> int:
	if players.is_empty():
		return 0
	var record := SaveStore.records_for(str(players[0].id))
	var games_value: Variant = record.get("games", {})
	var entry: Variant = games_value.get(game_id, {}) if games_value is Dictionary else {}
	return maxi(0, int(entry.get("bestScore", 0))) if entry is Dictionary else 0


func _save(note: String, resume: bool = true) -> void:
	if engine.state.is_empty() or players.is_empty():
		return
	SaveStore.save_state(game_id, str(players[0].id), engine.snapshot(), note, resume and str(engine.state.get("phase", "")) == "playing")
