class_name NativeSnakeGame
extends NativeGameScreen

const RULES = preload("res://src/games/snake_rules.gd")
const FIELD = preload("res://src/ui/snake_field.gd")
const CONTENT_PATH := "res://content/snake.json"
const FALLBACK_TITLE := "彩带小蛇"
const FALLBACK_ACCENT := "#4f8f59"
const FALLBACK_SOFT := "#e2f1dc"

var engine := RULES.new()
var field: SnakeField
var hud: ArcadeHud
var soft_accent := Color(FALLBACK_SOFT)
var _content: Dictionary = {}
var _save_clock := 0.0
var _result_visible := false
var _result_delay := 0.0


func _ready() -> void:
	if game_id.is_empty():
		game_id = "snake"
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
		_save("彩带小蛇准备")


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
	field.accent = accent
	field.soft = soft_accent
	field.bind(engine)
	field.direction_selected.connect(_on_direction)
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
		_save("彩带小蛇自动保存")
	if str(engine.state.get("phase", "")) == "result":
		_save("彩带小蛇结束", false)
		_result_delay = 0.48
	_refresh()


func _refresh() -> void:
	if not is_instance_valid(field) or not is_instance_valid(hud):
		return
	var phase := str(engine.state.get("phase", ""))
	var status := "点击方向开始" if phase == "ready" else "撞墙或碰自己就结束" if phase == "playing" else "本局结束"
	hud.set_values(int(engine.state.get("score", 0)), _best_score(), float(engine.state.get("elapsed", 0.0)), status, "长度 %s" % (engine.state.get("body", []) as Array).size())
	field.queue_redraw()


func _on_direction(direction: String) -> void:
	if is_input_blocked() or _result_visible:
		return
	var result := engine.handle_input({"type": "turn", "direction": direction})
	if not bool(result.get("ok", false)):
		show_toast(str(result.get("message", "这个方向不能转")))
		return
	var events: Array = engine.drain_events()
	if not events.is_empty() and is_instance_valid(field):
		field.consume_events(events)
	SfxMap.play(&"move" if str(engine.state.get("phase", "")) == "playing" else &"tap")
	_save("彩带小蛇方向保存")
	_refresh()


func _on_pause_changed(value: bool) -> void:
	if value:
		_save("彩带小蛇暂停保存")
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
		SaveStore.record_outcome(primary_id, game_id, "played", score, 0, 0, {}, str(engine.state.get("sessionId", "snake")))
		_save("彩带小蛇结算", false)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	content.add_child(PlaygroundUI.label("得分 %s" % score, 40, accent, 700))
	content.add_child(PlaygroundUI.label("吃掉 %s 颗星星 · 长度 %s" % [int(summary.get("foodEaten", 0)), int(summary.get("length", 0))], 20, PlaygroundUI.INK, 600, true))
	content.add_child(PlaygroundUI.label("本局最高 %s 分" % maxi(previous, score), 18, accent, 700, true))
	open_modal("彩带小蛇收工", content, [
		{"text": "再玩一局", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): _close_top_modal(); back_requested.emit()},
	], "退出后本局成绩不会保留", false)
	AudioFX.play("win")
	Speech.speak("彩带小蛇本局得分 %s，吃掉 %s 颗星星。" % [score, int(summary.get("foodEaten", 0))], "snake-result")


func begin_lesson(force: bool = false) -> void:
	if not force:
		return
	if not paused:
		_open_pause_tools()
	lesson_texts = [
		"先滑动屏幕或点四个方向键，小蛇会沿着方向前进。",
		"吃到星星会变长并稍微加速，不能直接掉头撞自己。",
		"撞到花园边缘或自己的身体就结束。方向输入最多缓存一步，不能直接折返。",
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
	var value: Variant = ContentDB.get("snake_data")
	if value is Dictionary and not (value as Dictionary).is_empty():
		return value
	if not FileAccess.file_exists(CONTENT_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
	return parsed if parsed is Dictionary else {}
