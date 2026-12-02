class_name NativeJumpGame
extends NativeGameScreen

const RULES = preload("res://src/games/jump_rules.gd")
const FIELD = preload("res://src/ui/jump_field.gd")
const CONTENT_PATH := "res://content/jump.json"
const FALLBACK_TITLE := "跳跳小方块"
const FALLBACK_ACCENT := "#b25f3f"
const FALLBACK_SOFT := "#f5e1d7"

var engine := RULES.new()
var field: JumpField
var hud: ArcadeHud
var soft_accent := Color(FALLBACK_SOFT)
var _content: Dictionary = {}
var _save_clock := 0.0
var _result_visible := false
var _result_delay := 0.0


func _ready() -> void:
	if game_id.is_empty():
		game_id = "jump"
	_apply_fallbacks()
	mode_id = "arcade"
	_content = _load_content()
	SaveStore.set_context(game_id, mode_id, players.map(func(player): return str(player.id)))
	build_shell()
	pause_changed.connect(_on_pause_changed)
	var stored := SaveStore.load_state(game_id, players.map(func(player): return str(player.id)))
	if not stored.is_empty() and engine.restore(stored):
		players = engine.state.players.duplicate(true)
		session_id = str(engine.state.get("sessionId", ""))
		difficulty = str(engine.state.get("difficulty", difficulty))
	else:
		engine.state = {}
		_start_run()
	_build_ui()
	if str(engine.state.get("phase", "")) == "result":
		call_deferred("_show_result")
	else:
		_save("跳跳小方块准备")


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
		"seed": Time.get_ticks_usec(),
		"content": _content,
	})
	session_id = str(engine.state.get("sessionId", ""))
	_result_visible = false
	_save_clock = 0.0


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
	field.charge_pressed.connect(_on_press)
	field.charge_released.connect(_on_release)
	field.charge_cancelled.connect(_on_charge_cancelled)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(field)
	set_content(root)
	_refresh()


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
	if phase != "playing":
		return
	engine.tick(delta)
	var events: Array = engine.drain_events()
	if not events.is_empty() and is_instance_valid(field):
		field.consume_events(events)
	_save_clock += delta
	if _save_clock >= 2.0:
		_save_clock = 0.0
		_save("跳跳小方块自动保存")
	if str(engine.state.get("phase", "")) == "result":
		_save("跳跳小方块结束", false)
		_result_delay = 0.52
	_refresh()


func _refresh() -> void:
	if not is_instance_valid(field) or not is_instance_valid(hud):
		return
	var phase := str(engine.state.get("phase", ""))
	var status := "按住蓄力" if phase == "playing" else "点击开始" if phase == "ready" else "本局结束"
	hud.set_values(int(engine.state.get("score", 0)), _best_score(), float(engine.state.get("elapsed", 0.0)), status, "连跳 %s" % int(engine.state.get("combo", 0)))
	field.queue_redraw()


func _on_press() -> void:
	if is_input_blocked() or _result_visible:
		return
	var result := engine.handle_input({"type": "press"})
	if not bool(result.get("ok", false)):
		show_toast(str(result.get("message", "先等小方块落下")))
		return
	_save("跳跳小方块蓄力保存")
	_refresh()


func _on_release() -> void:
	if is_input_blocked() or _result_visible:
		return
	var result := engine.handle_input({"type": "release"})
	if not bool(result.get("ok", false)):
		return
	SfxMap.play(&"tap")
	if is_instance_valid(field):
		var events: Array = engine.drain_events()
		if not events.is_empty():
			field.consume_events(events)
	_save("跳跳小方块起跳保存")
	_refresh()


func _on_charge_cancelled() -> void:
	if engine.state.is_empty():
		return
	engine.handle_input({"type": "cancel"})
	_refresh()


func _on_pause_changed(value: bool) -> void:
	if value:
		_save("跳跳小方块暂停保存")
		_save_clock = 0.0
	if is_instance_valid(field):
		field.cancel_gesture()


func _show_result() -> void:
	if _result_visible or str(engine.state.get("phase", "")) != "result":
		return
	_result_visible = true
	var summary := engine.result()
	var primary: Dictionary = players[0] if not players.is_empty() else {}
	var primary_id := str(primary.get("id", ""))
	var score := int(summary.get("score", 0))
	var previous := _best_score()
	if not primary_id.is_empty() and not bool(engine.state.get("reported", false)):
		engine.state.reported = true
		SaveStore.record_outcome(primary_id, game_id, "played", score, 0, 0, {}, str(engine.state.get("sessionId", "jump")))
		_save("跳跳小方块结算", false)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	content.add_child(PlaygroundUI.label("得分 %s" % score, 40, accent, 700))
	content.add_child(PlaygroundUI.label("跳了 %s 次 · 完美落点 %s 次" % [int(summary.get("jumps", 0)), int(summary.get("perfects", 0))], 20, PlaygroundUI.INK, 600, true))
	content.add_child(PlaygroundUI.label("本局最高 %s 分" % maxi(previous, score), 18, accent, 700, true))
	open_modal("跳跳小方块收工", content, [
		{"text": "再玩一局", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): _close_top_modal(); back_requested.emit()},
	], "退出后本局成绩不会保留", false)
	AudioFX.play("win")
	Speech.speak("跳跳小方块本局得分 %s，完美落点 %s 次。" % [score, int(summary.get("perfects", 0))], "jump-result")


func begin_lesson(force: bool = false) -> void:
	if not force:
		return
	if not paused:
		_open_pause_tools()
	lesson_texts = [
		"按住屏幕给方块蓄力，松手后它就会跳出去。",
		"蓄力越久跳得越远，落在平台中心会得到完美落点奖励。",
		"掉到花园外面就结束这一局。后台切换或弹窗会取消正在蓄力的跳跃。",
	]
	_lesson_icons = ["play", "next", "check"]
	call("_show_lesson_page", 0)


func _save(note: String, resume: bool = true) -> void:
	if engine.state.is_empty() or players.is_empty():
		return
	var primary: Dictionary = players[0]
	var phase := str(engine.state.get("phase", ""))
	SaveStore.save_state(game_id, str(primary.get("id", "")), engine.snapshot(), note, resume and phase in ["ready", "playing"])


func _best_score() -> int:
	if players.is_empty():
		return 0
	var record := SaveStore.records_for(str(players[0].id))
	var games: Variant = record.get("games", {})
	if not games is Dictionary:
		return 0
	var entry: Variant = games.get(game_id, {})
	return maxi(0, int(entry.get("bestScore", 0))) if entry is Dictionary else 0


func _load_content() -> Dictionary:
	var value: Variant = ContentDB.get("jump_data")
	if value is Dictionary and not (value as Dictionary).is_empty():
		return value
	if not FileAccess.file_exists(CONTENT_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
	return parsed if parsed is Dictionary else {}
