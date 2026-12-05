class_name NativeShooterGame
extends NativeGameScreen

const SHOOTER_ACCENT := "#456fa3"
const SHOOTER_SOFT := "#e0eaf7"
const SHOOTER_RULES := preload("res://src/games/shooter_rules.gd")

var engine = SHOOTER_RULES.new()
var field: ShooterField
var hud: ArcadeHud
var _save_clock := 0.0
var _finished := false
var _best_score := 0
var _result_delay := 0.0


func _ready() -> void:
	if game_id.is_empty():
		game_id = "shooter"
	if str(game_meta.get("title", "")).strip_edges().is_empty():
		game_meta.title = "云朵飞行队"
	if str(game_meta.get("accent", "")).strip_edges().is_empty():
		game_meta.accent = SHOOTER_ACCENT
	if str(game_meta.get("soft", "")).strip_edges().is_empty():
		game_meta.soft = SHOOTER_SOFT
	accent = PlaygroundUI.color(str(game_meta.get("accent", SHOOTER_ACCENT)))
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
	_save("云朵飞行队准备")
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
	var path := "res://content/shooter.json"
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed.get("config", {}) if parsed is Dictionary else {}


func _build_screen() -> void:
	PlaygroundUI.clear(content_root)
	hud = ArcadeHud.new()
	hud.configure("云朵飞行队", accent, PlaygroundUI.color(SHOOTER_SOFT))
	content_root.add_child(hud)
	field = ShooterField.new()
	field.accent = accent
	field.soft = PlaygroundUI.color(SHOOTER_SOFT)
	field.bind(engine)
	field.move_requested.connect(_on_move_requested)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_root.add_child(field)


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
		field.queue_redraw()
		_save_clock += delta
		if _save_clock >= 2.0:
			_save_clock = 0.0
			_save("云朵飞行队自动保存")
		_refresh()
		if str(engine.state.get("phase", "")) == "result":
			_save("云朵飞行队本局结束", false)
			_result_delay = 0.64
	else:
		_save_clock = 0.0


func _on_move_requested(value: Vector2) -> void:
	if _finished or is_input_blocked() or str(engine.state.get("phase", "")) != "playing":
		return
	engine.handle_input({"type": "move", "x": value.x, "y": value.y})
	field.queue_redraw()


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
		"生命 %s/%s" % [int(player.get("hearts", 0)), int(player.get("maxHearts", 5))],
		"波次 %s · 火力 %s · 母舰阶段 %s" % [int(engine.state.get("wave", 0)), int(player.get("power", 1)), int(engine.state.get("bossPhase", 0))]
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
		_save("云朵飞行队本局完成", false)
	var summary: Dictionary = engine.result()
	var score := int(summary.get("score", 0))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.add_child(PlaygroundUI.label("得分 %s" % score, 42, accent, 700))
	body.add_child(PlaygroundUI.label(
		"击落 %s 架 · 到达第 %s 波 · %s" % [
			int(summary.get("kills", 0)),
			int(summary.get("wave", 0)),
			"击退风暴母舰" if bool(summary.get("bossDefeated", false)) else "下次挑战母舰",
		],
		21,
		PlaygroundUI.INK,
		600,
		true
	))
	body.add_child(PlaygroundUI.label("云朵飞机会在下一局重新出发。退出游戏后不会保留本局成绩。", 17, PlaygroundUI.INK_SOFT, 500, true))
	open_modal("云朵飞行队 · 本局结束", body, [
		{"text": "再来一局", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): _close_top_modal(); back_requested.emit()},
	], "退出后本局成绩不会保留", false)
	Speech.speak("本局得分 %s，击落 %s 架敌机，到达第 %s 波。" % [score, int(summary.get("kills", 0)), int(summary.get("wave", 0))], "shooter-result")
	AudioFX.play("win")


func show_help() -> void:
	var lines := [
		"按住飞机附近并相对拖动，飞机会跟随手指方向移动并自动开火。",
		"敌机攻击前会亮起瞄准线；躲开红色弹丸，接住金色补给升级火力。",
		"穿过巡逻、双翼和波浪编队，挑战三阶段风暴母舰；阶段变化会清空旧弹幕。",
	]
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	for line in lines:
		body.add_child(PlaygroundUI.label(line, 18, PlaygroundUI.INK, 600, true))
	open_modal("云朵飞行队规则", body, [
		{"text": "读给我听", "icon": "speech", "kind": "soft", "callback": func(): Speech.speak(" ".join(PackedStringArray(lines)), "shooter-help")},
		{"text": "知道了", "icon": "check", "kind": "primary", "callback": func(): _close_top_modal()},
	], "单人街机 · 最高分挑战")
	Speech.speak(" ".join(PackedStringArray(lines)), "shooter-help")


func begin_lesson(force: bool = false) -> void:
	if force:
		show_help()


func _on_pause_changed(value: bool) -> void:
	if value:
		_save_clock = 0.0
		_save("云朵飞行队暂停补存")
	if field != null and is_instance_valid(field):
		field.cancel_gesture()
		field.queue_redraw()


func _best_for_player() -> int:
	if players.is_empty():
		return 0
	var record: Dictionary = SaveStore.records_for(str(players[0].id))
	var games_value: Variant = record.get("games", {})
	var entry: Variant = games_value.get(game_id, {}) if games_value is Dictionary else {}
	return maxi(0, int(entry.get("bestScore", 0))) if entry is Dictionary else 0


func _save(note: String, resume: bool = true) -> void:
	if engine.state.is_empty() or players.is_empty():
		return
	SaveStore.save_state(game_id, str(players[0].id), engine.snapshot(), note, resume and str(engine.state.get("phase", "")) == "playing")
