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
	if mode_id not in ["arcade", "adventure"]:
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
		"levelId":level_id,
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
	if str(engine.state.get("phase", "")) == "shop":
		if _modal_stack.is_empty():
			_show_supply()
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
		"%s · 钩爪 Lv.%s" % [str(engine.state.get("mineTitle", "第 %s 轮" % int(engine.state.get("round", 1)))), int(engine.state.get("hookLevel", 1))],
		"目标 %s/%s · 炸药 %s" % [int(engine.state.get("roundScore", 0)), int(engine.state.get("targetScore", 0)), int(engine.state.get("tools", {}).get("dynamite", 0))]
	)


func _on_field_action(action: Dictionary) -> void:
	if is_input_blocked() or str(engine.state.get("phase", "")) not in ["playing", "shop"]:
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
	if str(engine.state.get("phase", "")) == "shop":
		_show_supply()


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
	var saved := false
	if not primary_id.is_empty() and not bool(engine.state.get("reported", false)):
		engine.state.reported = true
		saved = SaveStore.record_outcome(
			primary_id,
			game_id,
			"played",
			score,
			0,
			0,
			{},
			str(engine.state.get("sessionId", session_id))
		)
		if mode_id == "adventure" and bool(engine.state.get("completed", false)):
			saved = SaveStore.complete_level(primary_id, game_id, 1, 3 if bool(engine.state.get("completed", false)) else 1, "adventure", score) and saved
		engine.state.reported = saved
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
		"本款最佳 %s 分" % best,
		18,
		PlaygroundUI.INK_SOFT,
		500,
		true
	))
	open_modal("矿车收工啦", content, [
		{"text": "再开一局", "icon": "restart", "kind": "soft", "callback": func(): Speech.stop_owner("gold-hook-result"); _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): Speech.stop_owner("gold-hook-result"); _close_top_modal(); back_requested.emit()},
	], "本款最佳会保留；重开后从第一片矿区开始", false)
	Speech.speak("矿车收工啦，本局得分 %s。" % score, "gold-hook-result")
	if not primary_id.is_empty() and not bool(engine.state.get("reported", false)):
		open_modal("保存这次矿区成绩", PlaygroundUI.label("写入没有完成，可以再试一次；不会重复记录同一局。", 20, PlaygroundUI.INK_SOFT, 500, true), [
			{"text": "再试一次保存", "kind": "primary", "callback": func(): _close_top_modal(); _finished = false; _show_result()},
		], "成绩仍在当前页面", false)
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
	return maxi(int(value.get("bestScore", 0)) if value is Dictionary else 0, SaveStore.best_score(game_id, mode_id))


func _load_content() -> Dictionary:
	if not FileAccess.file_exists(CONTENT_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
	return parsed if parsed is Dictionary else {}


func _show_supply() -> void:
	if is_input_blocked():
		return
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	content.add_child(PlaygroundUI.label("矿车装满了！选一件带去下一矿区。", 24, accent, 700, true))
	var choices := GridContainer.new()
	choices.columns = 2
	choices.add_theme_constant_override("h_separation", 10)
	choices.add_theme_constant_override("v_separation", 10)
	for item in [
		{"id":"dynamite", "name":"炸药", "description":"抓重物时点道具区丢掉它", "icon":"blast"},
		{"id":"strength", "name":"力量药水", "description":"下一矿区回拉快 55%", "icon":"power"},
		{"id":"lucky_bag", "name":"幸运袋", "description":"下一矿区宝箱多值 60 分", "icon":"gift"},
		{"id":"clock", "name":"时间齿轮", "description":"下一矿区多 10 秒", "icon":"clock"},
	]:
		var button := PlaygroundUI.semantic_icon_button(str(item.icon), "%s\n%s" % [item.name, item.description], accent, func(): _choose_supply(str(item.id)), "soft", 18)
		button.custom_minimum_size = Vector2(250, 84)
		choices.add_child(button)
	content.add_child(choices)
	open_modal("矿区补给", content, [
		{"text":"带上炸药继续", "icon":"play", "kind":"primary", "callback":func(): _choose_supply("dynamite")},
	], "道具只在这一局生效；完成后仍可重新挑战", false)
	Speech.speak("矿区完成。选一件补给，带往下一矿区。炸药能丢掉重物，力量让回拉更快。", "gold-hook-supply")


func _choose_supply(identifier: String) -> void:
	if str(engine.state.get("phase", "")) != "shop":
		return
	_close_top_modal()
	engine.handle_input({"type":"tool", "id":identifier})
	_refresh_hud()
	Speech.stop_owner("gold-hook-supply")
	Speech.speak(str(engine.state.get("mineSubtitle", "看准角度，放下钩子。")), "gold-hook-mine")
