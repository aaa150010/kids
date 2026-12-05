class_name NativeMoleGame
extends NativeGameScreen

const CONTENT_PATH := "res://content/mole.json"
const FALLBACK_TITLE := "草帽地鼠"
const FALLBACK_ACCENT := "#a96b3f"
const FALLBACK_SOFT := "#f4e4d4"

var engine := MoleRules.new()
var hud: ArcadeHud
var field: MoleField
var soft_accent := Color(FALLBACK_SOFT)
var _content: Dictionary = {}
var _save_clock := 0.0
var _finished := false
var _previous_best := 0


func _ready() -> void:
	if game_id.is_empty():
		game_id = "mole"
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
		_save("草帽地鼠准备")
		Speech.speak("草帽地鼠。等泥土松动，点探出头的地鼠。不要点小鸡和危险物。", "mole-ready")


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
	field = MoleField.new()
	field.accent = accent
	field.soft = soft_accent
	field.bind(engine)
	field.hole_pressed.connect(_on_hole_pressed)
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
	if str(engine.state.get("phase", "")) != "playing":
		return
	engine.tick(delta)
	field.consume_events(engine.drain_events())
	_refresh_hud()
	field.queue_redraw()
	_save_clock += delta
	if _save_clock >= 2.0:
		_save_clock = 0.0
		_save("草帽地鼠自动保存")
	if str(engine.state.get("phase", "")) == "result":
		defer_result_dialog(_show_result)


func _refresh_hud() -> void:
	if hud == null or not is_instance_valid(hud):
		return
	hud.set_values(
		int(engine.state.get("score", 0)),
		maxi(_previous_best, int(engine.state.get("score", 0))),
		float(engine.state.get("elapsed", 0.0)),
		"%s · 剩余 %s 秒 · 护盾 %s" % [
			str(engine.state.get("waveTitle", "草帽任务")),
			maxi(0, ceili(float(engine.state.get("waveSeconds", 20.0)) - float(engine.state.get("waveElapsed", 0.0)))),
			int(engine.state.get("shields", 0)),
		],
		"%s · %s/%s · 连击 x%s" % [
			str(engine.state.get("waveObjective", "敲中地鼠")),
			int(engine.state.get("waveHits", 0)),
			int(engine.state.get("waveTarget", 8)),
			int(engine.state.get("combo", 0)),
		]
	)


func _on_hole_pressed(hole: int) -> void:
	if is_input_blocked() or str(engine.state.get("phase", "")) != "playing":
		return
	var result := engine.handle_input({"type": "hit", "hole": hole})
	if not bool(result.get("ok", false)):
		SfxMap.play(&"error")
		return
	field.consume_events(engine.drain_events())
	if bool(result.get("bomb", false)) or bool(result.get("protected", false)):
		SfxMap.play(&"error")
		FeedbackKit.haptic(18)
	elif bool(result.get("locked", false)):
		SfxMap.play(&"error")
	else:
		SfxMap.play(&"move" if str(result.get("kind", "")) == "chain" else &"tap")
		FeedbackKit.haptic(5)
	if is_instance_valid(field):
		field.flash_hit()
		field.queue_redraw()
	_save("草帽地鼠点位保存")
	_refresh_hud()


func _on_pause_changed(is_paused: bool) -> void:
	if is_paused:
		_save("草帽地鼠暂停保存")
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
		if mode_id == "adventure" and int(summary.get("stagesCompleted", 0)) >= 3:
			saved = SaveStore.complete_level(primary_id, game_id, 1, 3 if int(summary.get("shields", 3)) >= 3 else 2, "adventure", score) and saved
		engine.state.reported = saved
		_save("草帽地鼠本局完成", false)
	var best := maxi(_previous_best, score)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	content.add_child(PlaygroundUI.label("得分 %s" % score, 42, accent, 700))
	content.add_child(PlaygroundUI.label(
		"完成 %s 个短任务 · 打到第 %s 波 · 命中 %s 只\n安全送走小鸡 %s 只 · 最高连击 x%s" % [
			int(summary.get("stagesCompleted", 0)),
			int(summary.get("wave", 1)),
			int(summary.get("hits", 0)),
			int(summary.get("savedChicks", 0)),
			int(summary.get("maxCombo", 0)),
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
	open_modal("地鼠回家啦", content, [
		{"text": "再敲一轮", "icon": "restart", "kind": "soft", "callback": func(): Speech.stop_owner("mole-result"); _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): Speech.stop_owner("mole-result"); _close_top_modal(); back_requested.emit()},
	], "本款最佳保存在这台平板", false)
	Speech.speak("草帽地鼠结束啦，本局得分 %s。" % score, "mole-result")
	if not primary_id.is_empty() and not bool(engine.state.get("reported", false)):
		show_toast("记录暂未保存，请点“再试一次保存”", 3.0)
		open_modal("保存这次挑战", PlaygroundUI.label("成绩还在这台平板的当前页面里。", 20, PlaygroundUI.INK_SOFT, 500, true), [
			{"text": "再试一次保存", "kind": "primary", "callback": func(): _close_top_modal(); _finished = false; _show_result()},
		], "不会重复记录同一局", false)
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
