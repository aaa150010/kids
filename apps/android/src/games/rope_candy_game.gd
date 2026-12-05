class_name NativeRopeCandyGame
extends NativeGameScreen

const RULES = preload("res://src/games/rope_candy_rules.gd")
const FIELD = preload("res://src/ui/rope_candy_field.gd")
const CONTENT_PATH := "res://content/rope_candy.json"
const FALLBACK_TITLE := "糖果吊绳"
const FALLBACK_ACCENT := "#9b5a7e"
const FALLBACK_SOFT := "#f4e2ec"

var engine := RULES.new()
var field: RopeCandyField
var hud: ArcadeHud
var soft_accent := Color(FALLBACK_SOFT)
var _content: Dictionary = {}
var _save_clock := 0.0
var _result_visible := false
var _view := "board"


func _ready() -> void:
	if game_id.is_empty():
		game_id = "rope_candy"
	_apply_fallbacks()
	if mode_id not in ["arcade", "adventure"]:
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
	elif mode_id == "adventure":
		_show_map()
	else:
		engine.state = {}
		_start_run()
	if _view == "board":
		_build_ui()
	if str(engine.state.get("phase", "")) == "result":
		call_deferred("_show_result")
	else:
		_save("糖果吊绳准备")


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
		"levelId": level_id,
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
	field.rope_pressed.connect(_on_rope_pressed)
	field.mechanism_pressed.connect(_on_mechanism_pressed)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(field)
	set_content(root)
	# 事件只用于即时反馈；恢复旧局时丢弃历史事件，避免重播或保留非法字段。
	engine.state.events = []
	_refresh()


func _process(delta: float) -> void:
	super._process(delta)
	if paused or not is_instance_valid(field) or is_input_blocked():
		return
	if _view == "map":
		return
	if str(engine.state.get("phase", "")) == "ready":
		engine.tick(delta)
		_refresh()
		return
	if str(engine.state.get("phase", "")) == "complete" and not _result_visible:
		_consume_field_events()
		_complete_adventure()
		return
	if str(engine.state.get("phase", "")) == "failed" and not _result_visible:
		_consume_field_events()
		_show_retry()
		return
	if str(engine.state.get("phase", "")) != "playing":
		return
	engine.tick(delta)
	_consume_field_events()
	_save_clock += delta
	if _save_clock >= 2.0:
		_save_clock = 0.0
		_save("糖果吊绳自动保存")
	if str(engine.state.get("phase", "")) == "result":
		_save("糖果吊绳结束", false)
		_show_result()
	_refresh()


func _refresh() -> void:
	if not is_instance_valid(field) or not is_instance_valid(hud):
		return
	var phase := str(engine.state.get("phase", ""))
	var combo := int(engine.state.get("combo", 0))
	var status := str(engine.state.get("roomName", "吊绳工坊")) if phase != "result" else "本局结束"
	if combo > 1 and phase == "playing":
		status = "连收 ×%s" % combo
	hud.set_values(int(engine.state.get("score", 0)), _best_score(), float(engine.state.get("elapsed", 0.0)), status, "房间 %s · 心 %s" % [int(engine.state.get("room", 1)), int(engine.state.get("hearts", 3))])
	field.queue_redraw()


func _on_rope_pressed(index: int) -> void:
	if is_input_blocked() or _result_visible or str(engine.state.get("phase", "")) not in ["ready", "playing"]:
		return
	var result := engine.handle_input({"type": "cut", "index": index})
	if not bool(result.get("ok", false)):
		show_toast(str(result.get("message", "这根绳子已经剪断啦")))
		return
	if is_instance_valid(field):
		field.react_cut(index)
	SfxMap.play(&"select")
	FeedbackKit.haptic(7)
	_save("糖果吊绳剪绳保存")
	_refresh()


func _on_mechanism_pressed(identifier: String) -> void:
	if is_input_blocked() or _result_visible or str(engine.state.get("phase", "")) not in ["ready", "playing"]:
		return
	var result := engine.handle_input({"type": "activate", "id": identifier})
	if not bool(result.get("ok", false)):
		show_toast(str(result.get("message", "这个机关现在还不能用")))
		return
	_consume_field_events()
	SfxMap.play(&"select")
	_refresh()


func _show_map() -> void:
	_view = "map"
	_result_visible = false
	field = null
	set_game_tools(null)
	var entries: Array = []
	for raw in _content.get("levels", []):
		if not raw is Dictionary:
			continue
		var number := entries.size() + 1
		entries.append({"id": number, "title": str(raw.get("name", "糖果房间")), "subtitle": str(raw.get("hint", "观察机关，再划断绳子")), "locked": not SaveStore.level_available(game_id, number, "adventure"), "rating": SaveStore.level_rating(game_id, number, "adventure")})
	var browser := GameBrowser.new()
	browser.configure(entries, {"accent": accent, "title": "糖果机关屋", "subtitle": "观察、试验、划断绳子，让糖果落进篮子"})
	browser.entry_selected.connect(_choose_level)
	set_content(browser)


func _choose_level(number: int) -> void:
	if number < 1 or number > (_content.get("levels", []) as Array).size() or not SaveStore.level_available(game_id, number, "adventure"):
		show_toast("先完成前一间机关屋")
		return
	level_id = number
	_view = "board"
	_start_run()
	_build_ui()


func _show_retry() -> void:
	_result_visible = true
	open_modal("调整一下再试", PlaygroundUI.label(str(engine.state.get("reason", "换个切绳时机试试")), 21, PlaygroundUI.INK, 600, true), [
		{"text": "回房间地图", "kind": "soft", "callback": func(): _close_top_modal(); _show_map()},
		{"text": "再试一次", "kind": "primary", "callback": func():
			_close_top_modal()
			engine.restart_room()
			_result_visible = false
			if is_instance_valid(field):
				field.cancel_gesture()
			_refresh()
		},
	], str(engine.state.get("levelHint", "")), false)


func _complete_adventure() -> void:
	_result_visible = true
	var stars := int(engine.state.get("levelStars", 0))
	var saved := SaveStore.complete_level("seat_1", game_id, level_id, clampi(stars, 1, 3), "adventure", int(engine.state.get("score", 0)))
	open_modal("糖果到家啦", PlaygroundUI.label("收集 %s 颗星星 · 这一关已经完成" % stars, 23, accent, 700, true), [
		{"text": "房间地图", "kind": "soft", "callback": func(): _close_top_modal(); _show_map()},
		{"text": "下一房间" if level_id < int(engine.state.get("levelCount", 1)) else "再玩一次", "kind": "primary", "callback": func(): _close_top_modal(); _choose_level(level_id + 1 if level_id < int(engine.state.get("levelCount", 1)) else level_id)},
	], "完成记录已保存" if saved else "记录暂未保存，请再试一次", false)
	celebrate_stage("糖果到家啦")


func _on_pause_changed(value: bool) -> void:
	if value:
		_save("糖果吊绳暂停保存")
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
		SaveStore.record_outcome(primary_id, game_id, "played", score, 0, 0, {}, str(engine.state.get("sessionId", "rope_candy")))
		_save("糖果吊绳结算", false)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	content.add_child(PlaygroundUI.label("得分 %s" % score, 40, accent, 700))
	content.add_child(PlaygroundUI.label("完成 %s 个房间 · 收集 %s 颗星星" % [int(summary.get("roomsCleared", 0)), int(summary.get("starsCollected", 0))], 20, PlaygroundUI.INK, 600, true))
	content.add_child(PlaygroundUI.label("本局最高 %s 分" % maxi(previous, score), 18, accent, 700, true))
	open_modal("糖果吊绳收工", content, [
		{"text": "再玩一局", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); restart_requested.emit()},
		{"text": "回游戏大厅", "icon": "home", "kind": "primary", "callback": func(): _close_top_modal(); back_requested.emit()},
		], "本款最佳保存在这台平板", false)
	AudioFX.play("win")
	celebrate_stage("糖果吊绳收工")
	Speech.speak("糖果吊绳本局得分 %s，完成 %s 个房间。" % [score, int(summary.get("roomsCleared", 0))], "rope-candy-result")


func _consume_field_events() -> void:
	if not is_instance_valid(field):
		return
	var raw_events: Variant = engine.state.get("events", [])
	if not raw_events is Array or raw_events.is_empty():
		return
	for raw in raw_events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		field.react_to_event(event)
		match str(event.get("type", "")):
			"star":
				SfxMap.play(&"select")
				FeedbackKit.haptic(6)
			"room":
				AudioFX.play("turn")
				FeedbackKit.haptic(9)
			"shield":
				AudioFX.play("turn")
				FeedbackKit.haptic(12)
				show_toast("护垫接住了糖果", 1.2)
			"retry":
				AudioFX.play("wrong")
				show_toast("失去一颗心，重试本房间", 1.2)
			"power":
				SfxMap.play(&"success")
				FeedbackKit.haptic(8)
	engine.state.events = []


func begin_lesson(force: bool = false) -> void:
	if not force:
		return
	if not paused:
		_open_pause_tools()
	lesson_texts = [
		"轻点绳子，或用手指划过它。第一根绳剪断时开始。",
		"糖果会沿着剩下的绳子摆动，碰到星星会加分。",
		"糖果落入篮子后进入下一房间。每个房间的护垫能接住糖果一次。",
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
		return SaveStore.best_score(game_id, mode_id)
	var record := SaveStore.records_for(str(players[0].id))
	var games: Variant = record.get("games", {})
	if not games is Dictionary:
		return 0
	var entry: Variant = games.get(game_id, {})
	var session_score := maxi(0, int(entry.get("bestScore", 0))) if entry is Dictionary else 0
	return maxi(session_score, SaveStore.best_score(game_id, mode_id))


func _load_content() -> Dictionary:
	var value: Variant = ContentDB.get("rope_candy_data")
	if value is Dictionary and not (value as Dictionary).is_empty():
		return value
	if not FileAccess.file_exists(CONTENT_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
	return parsed if parsed is Dictionary else {}
