class_name NativeMatch3Game
extends NativeGameScreen

const RULES = preload("res://src/games/match3_rules.gd")
const FIELD = preload("res://src/ui/match3_field.gd")
const CONTENT_PATH := "res://content/match3.json"
const FALLBACK_TITLE := "彩糖花园"
const FALLBACK_ACCENT := "#d45b78"
const FALLBACK_SOFT := "#f8dde5"
const SAVE_INTERVAL := 2.0
const LOGIC_STEP := 1.0 / 60.0

var engine := RULES.new()
var field: Match3Field
var hud: ArcadeHud
var soft_accent := Color(FALLBACK_SOFT)
var _content: Dictionary = {}
var _save_clock := 0.0
var _tick_accum := 0.0
var _result_visible := false
var _result_delay := 0.0


func _ready() -> void:
	if game_id.is_empty():
		game_id = "match3"
	_apply_fallbacks()
	_content = _load_content()
	if mode_id != "arcade":
		mode_id = "arcade"
	SaveStore.set_context(game_id, mode_id, players.map(func(player): return str(player.id)))
	build_shell()
	pause_changed.connect(_on_pause_changed)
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
		_save("彩糖花园准备")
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
	var loaded: Variant = ContentDB.get("match3_data")
	if loaded is Dictionary and not (loaded as Dictionary).is_empty():
		return loaded
	if not FileAccess.file_exists(CONTENT_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
	return parsed if parsed is Dictionary else {}


func _new_session() -> void:
	var primary: Dictionary = players[0] if not players.is_empty() else {}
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
	field.swap_requested.connect(_on_swap_requested)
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
	if field.is_resolving():
		_refresh()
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
		_save_clock += delta
		if _save_clock >= SAVE_INTERVAL:
			_save_clock = 0.0
			_save("彩糖花园自动保存")
		if str(engine.state.get("phase", "")) == "finished":
			_save("彩糖花园完成", false)
			_result_delay = 0.62
	_refresh()


func _refresh() -> void:
	if not is_instance_valid(field) or not is_instance_valid(hud):
		return
	field.queue_redraw()
	var phase := str(engine.state.get("phase", ""))
	var status := "点击开始" if phase == "ready" else "交换糖果" if phase == "playing" else "本局结束"
	hud.set_values(int(engine.state.get("score", 0)), _best_score(), float(engine.state.get("elapsed", 0.0)), status, "连锁 x%s" % int(engine.state.get("maxCombo", 0)))


func _on_cell_pressed(index: int) -> void:
	if (
		is_input_blocked()
		or _result_visible
		or (field != null and is_instance_valid(field) and field.is_resolving())
	):
		return
	var phase := str(engine.state.get("phase", ""))
	if phase == "ready":
		engine.start_run()
		AudioFX.play("select")
		_save("彩糖花园开始")
		_refresh()
		return
	if phase != "playing":
		return
	var result := engine.handle_input({"type": "tap", "index": index})
	if not bool(result.get("ok", false)):
		show_toast(str(result.get("message", "这个操作现在不能用")))
		return
	if field != null and is_instance_valid(field):
		field.consume_events(result.get("events", []))
	_consume_rule_events()
	SfxMap.play(&"select" if bool(result.get("changed", false)) else &"error")
	_save("彩糖花园操作保存")
	_refresh()


func _on_swap_requested(first: int, second: int) -> void:
	if is_input_blocked() or _result_visible or (field != null and is_instance_valid(field) and field.is_resolving()):
		return
	if str(engine.state.get("phase", "")) == "ready":
		engine.start_run()
	var result := engine.handle_input({"type": "swap", "first": first, "second": second})
	if not bool(result.get("ok", false)):
		show_toast(str(result.get("message", "这两颗糖现在不能交换")))
		return
	field.consume_events(result.get("events", []))
	_consume_rule_events()
	SfxMap.play(&"select")
	_save("彩糖花园交换保存")
	_refresh()


func _on_pause_changed(value: bool) -> void:
	if value and is_instance_valid(field):
		field.cancel_gesture()


func _show_hint() -> void:
	if is_input_blocked():
		return
	var result := engine.hint()
	if not bool(result.get("changed", false)):
		show_toast(str(result.get("message", "暂时没有可交换组合")))
		return
	show_toast(str(result.get("message", "看看发光的糖果")))
	_consume_rule_events()
	_save("彩糖花园提示")
	_refresh()


func _shuffle() -> void:
	if is_input_blocked():
		return
	engine.shuffle_board()
	_consume_rule_events()
	SfxMap.play(&"tap")
	_save("彩糖花园洗牌")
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
		engine.state.reported = true
		SaveStore.record_outcome(primary_id, game_id, "played", score, 0, 0, {}, str(engine.state.get("sessionId", "match3")))
		_save("彩糖花园结算", false)
	var best := maxi(previous, score)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	content.add_child(PlaygroundUI.label("得分 %s" % score, 40, accent, 700))
	content.add_child(PlaygroundUI.label(
		"消除 %s 颗糖果 · 最高连锁 x%s · 洗牌 %s 次" % [
			int(engine.state.get("matches", 0)),
			int(engine.state.get("maxCombo", 0)),
			int(engine.state.get("shuffles", 0)),
		], 20, PlaygroundUI.INK, 600, true))
	content.add_child(PlaygroundUI.label(
		"本局最高 %s 分" % best,
		18, accent, 700, true))
	open_modal("彩糖花园收工", content, [
		{"text": "再玩一局", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): _close_top_modal(); back_requested.emit()},
	], "退出后本局成绩不会保留", false)
	AudioFX.play("win")
	Speech.speak("本局得分 %s，消除 %s 颗糖果。" % [score, int(engine.state.get("matches", 0))], "match3-result")


func _best_score() -> int:
	var primary: Dictionary = players[0] if not players.is_empty() else {}
	var profile_id := str(primary.get("id", ""))
	if profile_id.is_empty():
		return 0
	var record := SaveStore.records_for(profile_id)
	var games: Variant = record.get("games", {})
	if not games is Dictionary:
		return 0
	var entry: Variant = games.get(game_id, {})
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
		"先点一颗糖果，再点它上下左右相邻的糖果，两颗就会交换。",
		"横着或竖着连成三颗以上就会消除；四颗会留下行列糖，五颗会留下爆破糖。",
		"没有可交换组合时会自动洗牌，也可以点下方的提示或洗牌按钮。",
	]
	_lesson_icons = ["play", "hint", "star"]
	_show_lesson_page(0)
