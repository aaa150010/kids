class_name NativeLinkGame
extends NativeGameScreen

const RULES = preload("res://src/games/link_rules.gd")
const FIELD = preload("res://src/ui/link_field.gd")
const CONTENT_PATH := "res://content/link.json"
const FALLBACK_TITLE := "图案连连看"
const FALLBACK_ACCENT := "#7b5b9d"
const FALLBACK_SOFT := "#ece4f5"
const SAVE_INTERVAL := 2.0
const LOGIC_STEP := 1.0 / 60.0

var engine := RULES.new()
var field: LinkField
var hud: ArcadeHud
var soft_accent := Color(FALLBACK_SOFT)
var _content: Dictionary = {}
var _save_clock := 0.0
var _tick_accum := 0.0
var _result_visible := false
var _result_delay := 0.0


func _ready() -> void:
	if game_id.is_empty():
		game_id = "link"
	_apply_fallbacks()
	_content = _load_content()
	mode_id = "arcade"
	SaveStore.set_context(game_id, mode_id, players.map(func(player): return str(player.id)))
	build_shell()
	var stored := SaveStore.load_state(game_id, players.map(func(player): return str(player.id)))
	var resumed := false
	if not stored.is_empty() and engine.restore(stored):
		players = engine.state.players.duplicate(true)
		difficulty = str(engine.state.get("difficulty", difficulty))
		resumed = true
	else:
		engine.state = {}
		_new_session()
	_build_ui()
	if resumed and str(engine.state.get("phase", "")) == "finished":
		call_deferred("_show_result")
	else:
		_save("图案连连看准备")
	call_deferred("begin_lesson")


func _apply_fallbacks() -> void:
	if str(game_meta.get("title", "")).strip_edges().is_empty():
		game_meta.title = FALLBACK_TITLE
	if str(game_meta.get("accent", "")).strip_edges().is_empty():
		game_meta.accent = FALLBACK_ACCENT
	if str(game_meta.get("soft", "")).strip_edges().is_empty():
		game_meta.soft = FALLBACK_SOFT
	accent = PlaygroundUI.color(str(game_meta.get("accent", FALLBACK_ACCENT)))
	soft_accent = PlaygroundUI.color(str(game_meta.get("soft", FALLBACK_SOFT)))


func _load_content() -> Dictionary:
	var loaded: Variant = ContentDB.get("link_data")
	if loaded is Dictionary and not (loaded as Dictionary).is_empty():
		return loaded
	if not FileAccess.file_exists(CONTENT_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
	return parsed if parsed is Dictionary else {}


func _new_session() -> void:
	engine.create_session({
		"gameId": game_id,
		"modeId": "arcade",
		"players": players.duplicate(true),
		"difficulty": difficulty,
		"seed": Time.get_ticks_usec(),
		"bestScore": _best_score(),
		"content": _content,
	})
	session_id = str(engine.state.get("sessionId", ""))
	_result_visible = false
	_save_clock = 0.0
	_tick_accum = 0.0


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
	field.bind(engine)
	field.cell_pressed.connect(_on_cell_pressed)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(field)
	var tools := HFlowContainer.new()
	tools.alignment = FlowContainer.ALIGNMENT_CENTER
	tools.add_theme_constant_override("h_separation", 10)
	tools.add_theme_constant_override("v_separation", 6)
	tools.add_child(PlaygroundUI.semantic_icon_button("hint", "提示", accent, _show_hint, "soft", 17))
	tools.add_child(PlaygroundUI.semantic_icon_button("shuffle", "洗牌", accent, _shuffle, "soft", 17))
	tools.add_child(PlaygroundUI.semantic_icon_button("restart", "重开", accent, _confirm_restart, "ghost", 17))
	set_content(root)
	set_game_tools(tools)
	_refresh()


func _process(delta: float) -> void:
	super._process(delta)
	if paused or not is_instance_valid(field) or is_input_blocked():
		return
	var phase := str(engine.state.get("phase", ""))
	if phase == "finished":
		if _result_delay > 0.0:
			_result_delay = maxf(0.0, _result_delay - delta)
			field.queue_redraw()
			return
		_show_result()
		return
	if phase == "playing":
		_tick_accum = minf(_tick_accum + delta, 0.25)
		var steps := 0
		while _tick_accum >= LOGIC_STEP and steps < 8:
			engine.tick(LOGIC_STEP)
			_tick_accum -= LOGIC_STEP
			steps += 1
			if str(engine.state.get("phase", "")) == "finished":
				break
		_consume_rule_events()
		_save_clock += delta
		if _save_clock >= SAVE_INTERVAL:
			_save_clock = 0.0
			_save("图案连连看自动保存")
		if str(engine.state.get("phase", "")) == "finished":
			_save("图案连连看完成", false)
			_result_delay = 0.50
	_refresh()


func _refresh() -> void:
	if not is_instance_valid(field) or not is_instance_valid(hud):
		return
	field.queue_redraw()
	var phase := str(engine.state.get("phase", ""))
	var status := "点击开始" if phase == "ready" else "寻找相同图案" if phase == "playing" else "本局结束"
	hud.set_values(int(engine.state.get("score", 0)), _best_score(), float(engine.state.get("elapsed", 0.0)), status, "连成 %s 对" % int(engine.state.get("pairs", 0)))


func _on_cell_pressed(index: int) -> void:
	if is_input_blocked() or _result_visible:
		return
	var phase := str(engine.state.get("phase", ""))
	if phase == "ready":
		engine.start_run()
		_consume_rule_events()
		AudioFX.play("select")
		_save("图案连连看开始")
		_refresh()
		return
	if phase != "playing":
		return
	var result := engine.handle_input({"type": "tap", "index": index})
	if not bool(result.get("ok", false)):
		show_toast(str(result.get("message", "这个操作现在不能用")))
		return
	_consume_rule_events()
	var path_value: Variant = result.get("path", [])
	if not str(result.get("message", "")).is_empty() and path_value is Array and not (path_value as Array).is_empty():
		SfxMap.play(&"match")
	else:
		SfxMap.play(&"select")
	_save("图案连连看操作保存")
	_refresh()


func _show_hint() -> void:
	if is_input_blocked():
		return
	var result := engine.hint()
	if not bool(result.get("changed", false)):
		show_toast(str(result.get("message", "现在没有可连的图案")))
		return
	show_toast(str(result.get("message", "看看发光的图案")))
	_consume_rule_events()
	_save("图案连连看提示")
	_refresh()


func _shuffle() -> void:
	if is_input_blocked():
		return
	engine.shuffle_board()
	_consume_rule_events()
	SfxMap.play(&"tap")
	_save("图案连连看洗牌")
	_refresh()


func _show_result() -> void:
	if _result_visible or str(engine.state.get("phase", "")) != "finished":
		return
	_result_visible = true
	var primary: Dictionary = players[0] if not players.is_empty() else {}
	var primary_id := str(primary.get("id", ""))
	var score := int(engine.state.get("score", 0))
	var previous := _best_score()
	if not primary_id.is_empty() and not bool(engine.state.get("reported", false)):
		var saved := SaveStore.record_outcome(primary_id, game_id, "played", score, 0, 0, {}, str(engine.state.get("sessionId", "link")))
		engine.state.reported = saved
		_save("图案连连看结算", false)
	var best := maxi(previous, score)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	content.add_child(PlaygroundUI.label("得分 %s" % score, 40, accent, 700))
	content.add_child(PlaygroundUI.label(
		"连成 %s 对 · 过 %s 轮 · 提示 %s 次" % [
			int(engine.state.get("pairs", 0)),
			int(engine.state.get("rounds", 0)),
			int(engine.state.get("hints", 0)),
		], 20, PlaygroundUI.INK, 600, true))
	content.add_child(PlaygroundUI.label(
		"本局最高 %s 分" % best,
		18, accent, 700, true))
	open_modal("图案连连看收工", content, [
		{"text": "再玩一局", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): _close_top_modal(); back_requested.emit()},
	], "本款最佳保存在这台平板", false)
	AudioFX.play("win")
	Speech.speak("本局得分 %s，连成 %s 对图案。" % [score, int(engine.state.get("pairs", 0))], "link-result")


func _best_score() -> int:
	var primary: Dictionary = players[0] if not players.is_empty() else {}
	var profile_id := str(primary.get("id", ""))
	if profile_id.is_empty():
		return 0
	var record := SaveStore.records_for(profile_id)
	var games_value: Variant = record.get("games", {})
	if not games_value is Dictionary:
		return 0
	var entry: Variant = games_value.get(game_id, {})
	return maxi(0, int(entry.get("bestScore", 0))) if entry is Dictionary else 0


func _consume_rule_events() -> void:
	if not is_instance_valid(field):
		return
	var events: Array = engine.drain_events()
	if not events.is_empty():
		field.consume_events(events)


func _save(note: String, resume: bool = true) -> void:
	if engine.state.is_empty() or players.is_empty():
		return
	var primary: Dictionary = players[0]
	var phase := str(engine.state.get("phase", ""))
	SaveStore.save_state(game_id, str(primary.get("id", "")), engine.snapshot(), note, resume and phase in ["ready", "playing"])


func begin_lesson(force: bool = false) -> void:
	if not force:
		return
	if not paused:
		_open_pause_tools()
	lesson_actions = ["play", "hint", "star"]
	lesson_texts = [
		"点一张图案，再点另一个相同图案，路线最多只能拐两个弯。",
		"连成后两张图案会消失，中间的空位可以用来绕过其他图案。",
		"没有可连组合时可以点提示或洗牌，倒计时结束前尽量多连几对。",
	]
	_lesson_icons = ["play", "hint", "star"]
	_show_lesson_page(0)
