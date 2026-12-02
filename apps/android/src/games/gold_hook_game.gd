class_name NativeGoldHookGame
extends NativeGameScreen

const CONTENT_PATH := "res://content/gold_hook.json"
const FALLBACK_TITLE := "矿场小钩手"
const FALLBACK_ACCENT := "#b0782a"
const FALLBACK_SOFT := "#f3e5c6"

var engine := GoldHookRules.new()
var hud: ArcadeHud
var field: GoldHookField
var soft_accent := Color(FALLBACK_SOFT)
var _content: Dictionary = {}
var _save_clock := 0.0
var _finished := false
var _previous_best := 0
var _result_delay := 0.0


func _ready() -> void:
	if game_id.is_empty():
		game_id = "gold_hook"
	if str(game_meta.get("title", "")).strip_edges().is_empty():
		game_meta.title = FALLBACK_TITLE
	if str(game_meta.get("accent", "")).strip_edges().is_empty():
		game_meta.accent = FALLBACK_ACCENT
	if str(game_meta.get("soft", "")).strip_edges().is_empty():
		game_meta.soft = FALLBACK_SOFT
	accent = PlaygroundUI.color(str(game_meta.get("accent", FALLBACK_ACCENT)))
	soft_accent = PlaygroundUI.color(str(game_meta.get("soft", FALLBACK_SOFT)))
	mode_id = "arcade"
	_content = _load_content()
	SaveStore.set_context(game_id, mode_id, players.map(func(player): return str(player.id)))
	build_shell()
	pause_changed.connect(_on_pause_changed)
	var stored := SaveStore.load_state(game_id, players.map(func(player): return str(player.id)))
	if not stored.is_empty() and engine.restore(stored):
		players = engine.state.players.duplicate(true)
		difficulty = str(engine.state.get("difficulty", difficulty))
		session_id = str(engine.state.get("sessionId", ""))
	else:
		engine.state = {}
		_start_new_run()
	_previous_best = _best_for_primary()
	_build_screen()
	if str(engine.state.get("phase", "")) == "result":
		call_deferred("_show_result")
	else:
		_save("矿场小钩手准备")
		Speech.speak("矿场小钩手。轻点屏幕放下钩子，抓宝石和宝箱，注意时间。", "gold-hook-ready")


func _start_new_run() -> void:
	engine.create_session({
		"gameId": game_id,
		"modeId": mode_id,
		"players": players.duplicate(true),
		"difficulty": difficulty,
		"seed": Time.get_ticks_usec(),
		"content": _content,
	})
	session_id = str(engine.state.get("sessionId", ""))
	_finished = false
	_save_clock = 0.0


func _build_screen() -> void:
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 4)
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hud = ArcadeHud.new()
	hud.configure(FALLBACK_TITLE, accent, soft_accent)
	hud.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.add_child(hud)
	field = GoldHookField.new()
	field.accent = accent
	field.soft = soft_accent
	field.bind(engine, self)
	field.action_requested.connect(_on_field_action)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(field)
	set_content(layout)
	_refresh_hud()
	field.queue_redraw()


func _process(delta: float) -> void:
	super._process(delta)
	if paused or not is_instance_valid(field) or is_input_blocked():
		return
	if str(engine.state.get("phase", "")) == "result":
		if _result_delay > 0.0:
			_result_delay = maxf(0.0, _result_delay - delta)
			field.queue_redraw()
			return
		_show_result()
		return
	if str(engine.state.get("phase", "")) != "playing":
		return
	engine.tick(delta)
	var events: Array = engine.drain_events()
	if not events.is_empty() and is_instance_valid(field):
		field.consume_events(events)
	_refresh_hud()
	field.queue_redraw()
	_save_clock += delta
	if _save_clock >= 2.0:
		_save_clock = 0.0
		_save("矿场小钩手自动保存")
	if str(engine.state.get("phase", "")) == "result":
		_result_delay = 0.58


func _refresh_hud() -> void:
	if hud == null or not is_instance_valid(hud):
		return
	hud.set_values(
		int(engine.state.get("score", 0)),
		maxi(_previous_best, int(engine.state.get("score", 0))),
		maxf(0.0, float(engine.state.get("roundSeconds", 0.0)) - float(engine.state.get("roundElapsed", 0.0))),
		"第 %s 轮 · 钩爪 Lv.%s" % [int(engine.state.get("round", 1)), int(engine.state.get("hookLevel", 1))],
		"目标 %s/%s" % [int(engine.state.get("roundScore", 0)), int(engine.state.get("targetScore", 0))]
	)


func _on_field_action(action: Dictionary) -> void:
	if is_input_blocked() or str(engine.state.get("phase", "")) != "playing":
		return
	var result := engine.handle_input(action)
	if not bool(result.get("ok", false)):
		if is_instance_valid(field):
			field.flash_notice(str(result.get("message", "现在还不能放下钩子")))
		return
	SfxMap.play(&"tap")
	if is_instance_valid(field):
		var events: Array = engine.drain_events()
		if not events.is_empty():
			field.consume_events(events)
	_finished = false
	_save("矿场小钩手操作保存")
	_refresh_hud()
	if is_instance_valid(field):
		field.queue_redraw()


func _on_pause_changed(is_paused: bool) -> void:
	if is_paused:
		_save("矿场小钩手暂停保存")
		_save_clock = 0.0
	if is_instance_valid(field):
		field.cancel_gesture()


func _show_result() -> void:
	if _finished or str(engine.state.get("phase", "")) != "result":
		return
	_finished = true
	var summary := engine.result()
	var primary: Dictionary = players[0] if not players.is_empty() else {}
	var primary_id := str(primary.get("id", ""))
	var score := int(summary.get("score", 0))
	if not primary_id.is_empty() and not bool(engine.state.get("reported", false)):
		engine.state.reported = true
		SaveStore.record_outcome(
			primary_id,
			game_id,
			"played",
			score,
			0,
			0,
			{},
			str(engine.state.get("sessionId", session_id))
		)
		_save("矿场小钩手本局完成", false)
	var best := maxi(_previous_best, score)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	content.add_child(PlaygroundUI.label("得分 %s" % score, 42, accent, 700))
	content.add_child(PlaygroundUI.label(
		"抓到 %s 件宝物 · 第 %s 轮 · 钩爪 Lv.%s\n宝箱连锁 %s 次 · 时间宝石 %s 次 · 障碍 %s 次" % [
			int(summary.get("objectsCollected", 0)),
			int(summary.get("round", 1)),
			int(summary.get("hookLevel", 1)),
			int(summary.get("chains", 0)),
			int(summary.get("timeGems", 0)),
			int(summary.get("obstaclesHit", 0)),
		],
		20,
		PlaygroundUI.INK,
		600,
		true
	))
	content.add_child(PlaygroundUI.label(
		"本局最高分 %s" % best,
		18,
		PlaygroundUI.INK_SOFT,
		500,
		true
	))
	open_modal("矿车收工啦", content, [
		{"text": "再开一局", "icon": "restart", "kind": "soft", "callback": func(): Speech.stop_owner("gold-hook-result"); _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): Speech.stop_owner("gold-hook-result"); _close_top_modal(); back_requested.emit()},
	], "退出后本局成绩不会保留", false)
	Speech.speak("矿车收工啦，本局得分 %s。" % score, "gold-hook-result")
	AudioFX.play("win")
	FeedbackKit.haptic(14)


func _save(note: String, resume: bool = true) -> void:
	if engine.state.is_empty():
		return
	var primary: Dictionary = players[0] if not players.is_empty() else {}
	var primary_id := str(primary.get("id", ""))
	if primary_id.is_empty():
		primary_id = SaveStore.primary_id(game_id)
	if primary_id.is_empty():
		return
	SaveStore.save_state(game_id, primary_id, engine.snapshot(), note, resume and str(engine.state.get("phase", "")) == "playing")


func _best_for_primary() -> int:
	if players.is_empty():
		return 0
	var record := SaveStore.records_for(str(players[0].id))
	var games_value: Variant = record.get("games", {})
	if not games_value is Dictionary:
		return 0
	var value: Variant = games_value.get(game_id, {})
	return int(value.get("bestScore", 0)) if value is Dictionary else 0


func _load_content() -> Dictionary:
	if not FileAccess.file_exists(CONTENT_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
	return parsed if parsed is Dictionary else {}
