class_name NativeMerge2048Game
extends NativeGameScreen

const MERGE_ACCENT := "#3f7f72"
const MERGE_SOFT := "#dff0eb"
const MERGE_RULES_SCRIPT := preload("res://src/games/merge2048_rules.gd")

var engine = MERGE_RULES_SCRIPT.new()
var field: Merge2048Field
var hud: ArcadeHud
var _save_clock := 0.0
var _finished := false
var _best_score := 0
var _pending_result := false


func _ready() -> void:
	if game_id.is_empty():
		game_id = "merge2048"
	if str(game_meta.get("title", "")).strip_edges().is_empty():
		game_meta.title = "数字合并岛"
	if str(game_meta.get("accent", "")).strip_edges().is_empty():
		game_meta.accent = MERGE_ACCENT
	if str(game_meta.get("soft", "")).strip_edges().is_empty():
		game_meta.soft = MERGE_SOFT
	accent = PlaygroundUI.color(str(game_meta.get("accent", MERGE_ACCENT)))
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
	_save("数字合并岛准备")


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
	var path := "res://content/merge2048.json"
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed.get("config", {}) if parsed is Dictionary else {}


func _build_screen() -> void:
	PlaygroundUI.clear(content_root)
	hud = ArcadeHud.new()
	hud.configure("数字合并岛", accent, PlaygroundUI.color(MERGE_SOFT))
	content_root.add_child(hud)
	field = Merge2048Field.new()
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
	controls.add_child(_button("向上", func(): _do_action({"type": "move", "dir": "up"})))
	controls.add_child(_button("向下", func(): _do_action({"type": "move", "dir": "down"})))
	controls.add_child(_button("向左", func(): _do_action({"type": "move", "dir": "left"})))
	controls.add_child(_button("向右", func(): _do_action({"type": "move", "dir": "right"})))
	controls.add_child(_button("撤销", func(): _do_action({"type": "undo"})))
	set_game_tools(controls)


func _button(text: String, callback: Callable) -> Button:
	var button := PlaygroundUI.button(text, accent, callback, "soft")
	button.custom_minimum_size = Vector2(102, 54)
	button.add_theme_font_size_override("font_size", 18)
	return button


func _process(delta: float) -> void:
	super._process(delta)
	if paused or not is_instance_valid(field) or is_input_blocked():
		return
	if str(engine.state.get("phase", "")) == "result":
		if field.is_resolving():
			return
		if _pending_result:
			_pending_result = false
			_save("数字合并岛本局结束", false)
			_show_result()
		return
	if str(engine.state.get("phase", "")) == "playing":
		engine.tick(delta)
		field.queue_redraw()
		_save_clock += delta
		if _save_clock >= 2.0:
			_save_clock = 0.0
			_save("数字合并岛自动保存")
		_refresh()
		if str(engine.state.get("phase", "")) == "result":
			_pending_result = true


func _on_field_action(action: Dictionary) -> void:
	_do_action(action)


func _do_action(action: Dictionary) -> void:
	if (
		_finished
		or is_input_blocked()
		or (field != null and is_instance_valid(field) and field.is_resolving())
		or str(engine.state.get("phase", "")) != "playing"
	):
		return
	var result := engine.handle_input(action)
	if not bool(result.get("ok", false)):
		show_toast(str(result.get("message", "现在不能这样操作")))
		return
	if bool(result.get("changed", false)):
		var merged := false
		for event in result.get("events", []):
			if event is Dictionary and not (event.get("merges", []) as Array).is_empty():
				merged = true
				break
		if field != null and is_instance_valid(field):
			field.consume_events(result.get("events", []))
		var sound := &"pair"
		if not merged:
			sound = &"move" if str(action.get("type", "")) == "move" else &"tap"
		SfxMap.play(sound)
		if merged:
			FeedbackKit.haptic(5)
		_save("数字合并岛操作保存")
		_refresh()
	if str(engine.state.get("phase", "")) == "result":
		_pending_result = true


func _refresh() -> void:
	if hud == null or not is_instance_valid(hud):
		return
	var score := int(engine.state.get("score", 0))
	_best_score = maxi(_best_score, _best_for_player())
	hud.set_values(score, _best_score, float(engine.state.get("elapsed", 0.0)), "最高数字 %s" % int(engine.state.get("bestTile", 0)), "步数 %s" % int(engine.state.get("moves", 0)))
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
		_save("数字合并岛本局完成", false)
	var score := int(engine.state.get("score", 0))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.add_child(PlaygroundUI.label("本局得分 %s" % score, 42, accent, 700))
	body.add_child(PlaygroundUI.label("最高数字 %s · 移动 %s 次 · 本局最高 %s" % [
		int(engine.state.get("bestTile", 0)),
		int(engine.state.get("moves", 0)),
		maxi(_best_score, score),
	], 20, PlaygroundUI.INK, 600, true))
	body.add_child(PlaygroundUI.label("棋盘被小岛填满时结束，点“再来一局”重新开始。", 17, PlaygroundUI.INK_SOFT, 500, true))
	open_modal("数字合并岛 · 本局结束", body, [
		{"text": "再来一局", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): _close_top_modal(); back_requested.emit()},
	], "退出后本局成绩不会保留", false)
	Speech.speak("本局得分 %s，最高数字 %s。" % [score, int(engine.state.get("bestTile", 0))], "merge2048-result")
	AudioFX.play("win")


func show_help() -> void:
	var lines := [
		"用方向按钮或滑动棋盘，把相同数字推到相邻格子里。",
		"两个相同数字会合成更大的数，每次移动会新长出一块数字。",
		"没有空位也没有相邻相同数字时结束；退出后下一局会重新开始。",
	]
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	for line in lines:
		body.add_child(PlaygroundUI.label(line, 18, PlaygroundUI.INK, 600, true))
	open_modal("数字合并岛规则", body, [
		{"text": "读给我听", "icon": "speech", "kind": "soft", "callback": func(): Speech.speak(" ".join(PackedStringArray(lines)), "merge2048-help")},
		{"text": "知道了", "icon": "check", "kind": "primary", "callback": func(): _close_top_modal()},
	], "单人街机 · 最高分挑战")
	Speech.speak(" ".join(PackedStringArray(lines)), "merge2048-help")


func begin_lesson(force: bool = false) -> void:
	if force:
		show_help()


func _on_pause_changed(value: bool) -> void:
	if value:
		_save_clock = 0.0
		_save("数字合并岛暂停补存")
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
