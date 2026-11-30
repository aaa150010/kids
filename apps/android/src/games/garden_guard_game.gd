class_name NativeGardenGuardGame
extends NativeGameScreen

const CONTENT_PATH := "res://content/garden_guard.json"
const RULES_SCRIPT := preload("res://src/games/garden_guard_rules.gd")
const FIELD_SCRIPT := preload("res://src/ui/garden_guard_field.gd")
const FALLBACK_TITLE := "蟠桃园小卫士"
const FALLBACK_ACCENT := "#71516b"
const FALLBACK_SOFT := "#f2e2e9"
const BAND_LABELS := {"easy": "轻松", "normal": "标准", "challenge": "挑战"}
const BAND_AGES := {"easy": "推荐 6–7 岁", "normal": "推荐 8–9 岁", "challenge": "推荐 10–12 岁"}

var engine = RULES_SCRIPT.new()
var field
var soft_accent := Color(FALLBACK_SOFT)
var _content: Dictionary = {}
var _catalog_issues: Array[String] = []
var _catalog_valid := false
var _save_clock := 0.0
var _result_visible := false
var _map_visible := true


func _ready() -> void:
	if game_id.is_empty():
		game_id = "garden_guard"
	if str(game_meta.get("title", "")).strip_edges().is_empty():
		game_meta.title = FALLBACK_TITLE
	if str(game_meta.get("accent", "")).strip_edges().is_empty():
		game_meta.accent = FALLBACK_ACCENT
	if str(game_meta.get("soft", "")).strip_edges().is_empty():
		game_meta.soft = FALLBACK_SOFT
	accent = PlaygroundUI.color(str(game_meta.get("accent", FALLBACK_ACCENT)))
	soft_accent = PlaygroundUI.color(str(game_meta.get("soft", FALLBACK_SOFT)))
	mode_id = "adventure"
	_content = _load_content()
	_catalog_issues.clear()
	if not _content.is_empty():
		var validation: Dictionary = RULES_SCRIPT.validate_catalog(_content)
		for issue in validation.get("issues", []):
			_catalog_issues.append(str(issue))
		_catalog_valid = bool(validation.get("ok", false))
	else:
		_catalog_issues.append("找不到 garden_guard.json")
	engine.set_content(_content)
	SaveStore.set_context(game_id, mode_id, players.map(func(player): return str(player.id)))
	build_shell()
	pause_changed.connect(_on_pause_changed)
	if not _catalog_valid:
		engine.state = {}
		_show_map()
		if not _catalog_issues.is_empty():
			show_toast("桃园内容有 %s 处需要检查" % _catalog_issues.size(), 3.0)
		return
	var stored := SaveStore.load_state(game_id, players.map(func(player): return str(player.id)))
	if not stored.is_empty() and engine.restore(stored):
		players = engine.state.players.duplicate(true)
		difficulty = str(engine.state.get("difficulty", difficulty))
		session_id = str(engine.state.get("sessionId", ""))
		level_id = int(engine.state.get("levelId", 1))
		if str(engine.state.get("phase", "")) == "playing":
			_map_visible = false
			_build_board()
			_save("接着守桃园")
			return
	else:
		engine.state = {}
		if not stored.is_empty() and not players.is_empty():
			SaveStore.clear_state(game_id, str(players[0].get("id", "")))
	_show_map()
	if not _catalog_issues.is_empty():
		show_toast("桃园内容有 %s 处需要检查" % _catalog_issues.size(), 3.0)


func preview_ready() -> void:
	if is_instance_valid(field) and field.has_method("preview_ready"):
		field.call("preview_ready")


func _load_content() -> Dictionary:
	if ContentDB != null and not ContentDB.garden_guard_data.is_empty():
		return ContentDB.garden_guard_data.duplicate(true)
	if not FileAccess.file_exists(CONTENT_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTENT_PATH))
	return parsed.duplicate(true) if parsed is Dictionary else {}


func _show_map() -> void:
	Speech.stop()
	_map_visible = true
	_result_visible = false
	field = null
	PlaygroundUI.clear(content_root)
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 12)
	var copy := VBoxContainer.new()
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.add_theme_constant_override("separation", 2)
	copy.add_child(PlaygroundUI.label("蟠桃园守园图", 30, accent, 700, true))
	copy.add_child(PlaygroundUI.label("先收仙露，再点灵植卡和草坪。灵植会自己战斗，石狮子负责最后一道防线。", 18, PlaygroundUI.INK_SOFT, 500, true))
	heading.add_child(copy)
	heading.add_child(PlaygroundUI.chip("%s 片桃园" % _level_count(), accent))
	heading.add_child(PlaygroundUI.semantic_icon_button("rules", "怎么玩", accent, show_help, "soft"))
	content_root.add_child(heading)
	if not _catalog_issues.is_empty():
		var warning := PlaygroundUI.panel(PlaygroundUI.mix(soft_accent, Color.WHITE, 0.25), 16, PlaygroundUI.mix(accent, Color.WHITE, 0.45), 1)
		warning.add_child(PlaygroundUI.label(
			"桃园数据有 %s 处需要检查%s" % [_catalog_issues.size(), "，暂时不能开园。" if not _catalog_valid else "，只显示能确认的关卡。"],
			16,
			PlaygroundUI.INK_SOFT,
			600,
			true
		))
		content_root.add_child(warning)
	if not _catalog_valid:
		var blocked := PlaygroundUI.panel(PlaygroundUI.mix(soft_accent, Color.WHITE, 0.24), 22, PlaygroundUI.TOOL_LINE, 2)
		var issue_copy := VBoxContainer.new()
		issue_copy.add_theme_constant_override("separation", 8)
		issue_copy.add_child(PlaygroundUI.label("桃园还不能开园", 22, PlaygroundUI.INK, 700, true))
		for issue in _catalog_issues.slice(0, mini(4, _catalog_issues.size())):
			issue_copy.add_child(PlaygroundUI.label(str(issue), 15, PlaygroundUI.INK_SOFT, 500, true))
		blocked.add_child(issue_copy)
		content_root.add_child(blocked)
		return
	var entries: Array = []
	for number in _level_count():
		var entry := _level_for(number)
		if entry.is_empty():
			continue
		entries.append({
			"id": number,
			"title": str(entry.get("title", "桃园")),
			"subtitle": "%s · %s · %s 种灵植" % [
				str(BAND_LABELS.get(str(entry.get("band", "normal")), "标准")),
				str(BAND_AGES.get(str(entry.get("band", "normal")), "")),
				str(entry.get("plants", []).size()) if entry.get("plants") is Array else "0",
			],
			"locked": not _level_unlocked(number),
			"stars": _star_count(number),
			"in_progress": _is_active_level(number),
		})
	if entries.is_empty():
		var empty := PlaygroundUI.panel(PlaygroundUI.mix(soft_accent, Color.WHITE, 0.3), 22, PlaygroundUI.TOOL_LINE, 2)
		empty.add_child(PlaygroundUI.label("桃园还没有准备好，先检查内容文件。", 20, PlaygroundUI.INK_SOFT, 600, true))
		content_root.add_child(empty)
		return
	var browser := GameBrowser.new()
	browser.configure(entries, {
		"accent": accent,
		"title": "选一片桃园",
		"subtitle": "守住全部波次就能拿到星星；漏进小妖时，石狮子会帮你一次。",
	})
	browser.entry_selected.connect(func(number: Variant): _choose_level(int(number)))
	content_root.add_child(browser)


func _level_count() -> int:
	var levels_value: Variant = _content.get("levels", [])
	return levels_value.size() if levels_value is Array else 0


func _level_for(number: int) -> Dictionary:
	var levels_value: Variant = _content.get("levels", [])
	if not levels_value is Array or number < 1 or number > levels_value.size():
		return {}
	var entry: Variant = levels_value[number - 1]
	return entry.duplicate(true) if entry is Dictionary else {}


func _star_count(number: int) -> int:
	if players.is_empty():
		return 0
	var progress := SaveStore.learning(str(players[0].id), game_id, mode_id)
	var stars_value: Variant = progress.get("stars", {})
	return clampi(int(stars_value.get(str(number), 0)) if stars_value is Dictionary else 0, 0, 3)


func _level_unlocked(number: int) -> bool:
	if players.is_empty():
		return false
	return SaveStore.level_unlocked(str(players[0].id), game_id, number, mode_id)


func _is_active_level(number: int) -> bool:
	return (
		not engine.state.is_empty()
		and int(engine.state.get("levelId", -1)) == number
		and str(engine.state.get("phase", "")) == "playing"
	)


func _choose_level(number: int) -> void:
	if not _catalog_valid:
		AudioFX.play("wrong")
		show_toast("桃园数据还没有准备好，暂时不能开园。")
		return
	if not _level_unlocked(number):
		AudioFX.play("wrong")
		show_toast("先守住上一片桃园，再来这里。")
		return
	AudioFX.play("select")
	if _is_active_level(number):
		_build_board()
		_save("继续守桃园")
		return
	if not engine.state.is_empty() and str(engine.state.get("phase", "")) == "playing":
		guard_level_switch(number, func(): _start_level(number), func(): _build_board())
		return
	_start_level(number)


func _start_level(number: int) -> bool:
	if not _catalog_valid:
		show_toast("桃园数据还没有准备好，暂时不能开园。")
		return false
	if players.is_empty():
		show_toast("先选择小朋友，再来守桃园。")
		return false
	var entry := _level_for(number)
	if entry.is_empty():
		show_toast("这一片桃园还没有准备好。")
		return false
	level_id = number
	_result_visible = false
	engine.create_session({
		"gameId": game_id,
		"modeId": mode_id,
		"players": players.duplicate(true),
		"levelId": number,
		"level": entry,
		"difficulty": difficulty,
		"seed": Time.get_ticks_usec(),
		"content": _content,
	})
	if str(engine.state.get("phase", "")) != "playing":
		var reason := str(engine.state.get("reason", "这一片桃园暂时种不下灵植。"))
		engine.state = {}
		show_toast(reason)
		_show_map()
		return false
	session_id = str(engine.state.get("sessionId", ""))
	_build_board()
	_save("开始守桃园")
	Speech.stop()
	Speech.speak(
		"第 %s 关，%s。先收仙露，再点灵植卡和草坪。守住全部小妖就到终点。" % [number, str(entry.get("title", "桃园"))],
		"garden-guard-start"
	)
	return true


func _build_board() -> void:
	if engine.state.is_empty() or str(engine.state.get("phase", "")) == "invalid":
		_show_map()
		return
	_map_visible = false
	PlaygroundUI.clear(content_root)
	field = FIELD_SCRIPT.new()
	field.accent = accent
	field.soft = soft_accent
	field.bind(engine, self)
	field.action_requested.connect(_on_field_action)
	set_content(field)
	field.queue_redraw()


func _process(delta: float) -> void:
	super._process(delta)
	if paused or _map_visible or not is_instance_valid(field) or is_input_blocked():
		return
	if engine.state.is_empty() or str(engine.state.get("phase", "")) != "playing":
		return
	engine.tick(delta)
	_handle_events(engine.drain_events())
	if is_instance_valid(field):
		field.queue_redraw()
	_save_clock += delta
	if _save_clock >= 2.0:
		_save_clock = 0.0
		_save("桃园自动保存")
	if str(engine.state.get("phase", "")) == "finished":
		_show_result()


func _on_field_action(action: Dictionary) -> void:
	if is_input_blocked() or field == null:
		return
	var result: Dictionary = engine.handle_input(action)
	if not bool(result.get("ok", false)):
		if is_instance_valid(field):
			field.flash_notice(str(result.get("message", "现在还不能这么做")))
		AudioFX.play("wrong")
		return
	if str(action.get("type", "")) == "plant":
		FeedbackKit.tap("garden_plant", 7)
		if is_instance_valid(field):
			field.clear_selection()
	elif str(action.get("type", "")) == "shovel":
		AudioFX.play("garden_shovel")
		FeedbackKit.haptic(7)
		if is_instance_valid(field):
			field.clear_selection()
	elif str(action.get("type", "")) == "collect_sun":
		FeedbackKit.tap("garden_sun", 5)
	_handle_events(engine.drain_events())
	if is_instance_valid(field):
		field.queue_redraw()
	if not bool(result.get("changed", false)):
		return
	_save("桃园操作保存")


func _handle_events(events: Array) -> void:
	for raw in events:
		if not raw is Dictionary:
			continue
		var event: Dictionary = raw
		match str(event.get("type", "")):
			"level_start":
				AudioFX.play("garden_wave")
			"shoot":
				AudioFX.play("garden_shoot")
			"enemy_hit":
				AudioFX.play("garden_hit")
			"enemy_down":
				AudioFX.play("garden_down")
			"bite":
				AudioFX.play("garden_bite")
			"plant_lost":
				AudioFX.play("garden_bite")
			"explode":
				AudioFX.play("garden_boom")
				FeedbackKit.haptic(14)
			"mower":
				AudioFX.play("garden_mower")
				FeedbackKit.haptic(16)
			"wave_start":
				AudioFX.play("garden_wave")
			"win":
				AudioFX.play("win")
			"lose":
				AudioFX.play("wrong")
	if is_instance_valid(field):
		field.consume_events(events)


func _on_pause_changed(is_paused: bool) -> void:
	if is_paused:
		_save("桃园暂停保存")
		_save_clock = 0.0
		Speech.stop_owner("garden-guard-start")
	if is_instance_valid(field):
		field.cancel_inputs()


func _save(note: String, allow_resume: bool = true) -> void:
	if engine.state.is_empty():
		return
	var phase := str(engine.state.get("phase", ""))
	if phase not in ["playing", "finished"]:
		return
	var primary: Dictionary = players[0] if not players.is_empty() else {}
	var primary_id := str(primary.get("id", ""))
	if primary_id.is_empty():
		primary_id = SaveStore.primary_id(game_id)
	if primary_id.is_empty():
		return
	SaveStore.save_state(game_id, primary_id, engine.snapshot(), note, allow_resume and phase == "playing")


func _show_result() -> void:
	if _result_visible or str(engine.state.get("phase", "")) != "finished":
		return
	_result_visible = true
	var summary := engine.result()
	var won := bool(summary.get("won", false))
	var stars := int(summary.get("stars", 0))
	var score := int(summary.get("score", 0))
	var skill_scores := {"strategy": {"correct": stars, "answered": 3}}
	var primary: Dictionary = players[0] if not players.is_empty() else {}
	var primary_id := str(primary.get("id", ""))
	if not primary_id.is_empty() and not bool(engine.state.get("reported", false)):
		var recorded := SaveStore.record_outcome(
			primary_id,
			game_id,
			"win" if won else "loss",
			score,
			0,
			0,
			skill_scores,
			str(engine.state.get("sessionId", session_id))
		)
		if recorded:
			engine.state.reported = true
			if won:
				SaveStore.complete_level(primary_id, game_id, level_id, stars, mode_id)
	_save("桃园本局完成", false)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	var star_image := ArtLibrary.semantic_picture("star", "ui", Vector2(58, 58))
	star_image.modulate = Color(1.0, 1.0, 1.0, 1.0 if won else 0.55)
	head.add_child(star_image)
	var head_copy := VBoxContainer.new()
	head_copy.add_theme_constant_override("separation", 2)
	head_copy.add_child(PlaygroundUI.label("桃园守住啦" if won else "桃园失守了", 34, accent if won else Color("#b66148"), 700, true))
	head_copy.add_child(PlaygroundUI.label(
		("守住 %s 波，获得 %s 颗星" % [int(engine.state.get("waveTotal", 1)), stars]) if won else str(summary.get("reason", "小妖闯进了桃园")),
		18,
		PlaygroundUI.INK_SOFT,
		500,
		true
	))
	head.add_child(head_copy)
	content.add_child(head)
	content.add_child(PlaygroundUI.label(
		"得分 %s · 击退 %s 个小妖\n收集仙露 %s · 种下灵植 %s · 收回灵植 %s · 石狮出动 %s 次" % [
			score,
			int(summary.get("kills", 0)),
			int(summary.get("sunCollected", 0)),
			int(summary.get("plantsPlanted", 0)),
			int(summary.get("plantsLost", 0)),
			int(summary.get("mowersUsed", 0)),
		],
		19,
		PlaygroundUI.INK,
		600,
		true
	))
	content.add_child(PlaygroundUI.label(
		"最稳妥的守园评价是三颗星：不让石狮出动，也少让灵植被啃掉。",
		16,
		PlaygroundUI.INK_SOFT,
		500,
		true
	))
	var actions: Array = []
	if won and level_id < _level_count():
		actions.append({"text": "回选关", "icon": "back", "kind": "soft", "callback": func(): _close_top_modal(); _show_map()})
		actions.append({"text": "再守一次", "icon": "restart", "kind": "soft", "callback": func(): _close_top_modal(); _start_level(level_id)})
		actions.append({"text": "下一关", "icon": "next", "kind": "primary", "callback": func(): _close_top_modal(); _start_level(level_id + 1)})
	elif won:
		actions.append({"text": "回选关", "icon": "back", "kind": "soft", "callback": func(): _close_top_modal(); _show_map()})
		actions.append({"text": "再守一次", "icon": "restart", "kind": "primary", "callback": func(): _close_top_modal(); _start_level(level_id)})
	else:
		actions.append({"text": "回选关", "icon": "back", "kind": "soft", "callback": func(): _close_top_modal(); _show_map()})
		actions.append({"text": "再试一次", "icon": "restart", "kind": "primary", "callback": func(): _close_top_modal(); _start_level(level_id)})
	open_modal(
		"守园结束",
		content,
		actions,
		"本局已自动保存",
		false
	)
	Speech.speak(
		"守园结束。得分 %s，%s。%s" % [
			score,
			"获得 %s 颗星" % stars if won else "桃园失守",
			"可以选下一片桃园了" if won and level_id < _level_count() else "再来一次也可以",
		],
		"garden-guard-result"
	)
	FeedbackKit.haptic(14 if won else 18)


func begin_lesson(force: bool = false) -> void:
	if not force:
		return
	if not paused:
		_open_pause_tools()
	lesson_actions = ["sun", "card", "pause"]
	lesson_texts = [
		"先点金色的仙露，把守园资源攒起来。",
		"点一张灵植卡，再点草坪格子；灵植会自己打退小妖。",
		"石狮子只会帮你一次。轻点左右纸边，可以暂停和看完整规则。",
	]
	_lesson_icons = ["hint", "game", "pause"]
	call("_show_lesson_page", 0)


func _show_rules() -> void:
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	var lines := [
		"仙露：天上会落下仙露，向阳桃也会结出仙露。点一下就能收集。",
		"种植：先点灵植卡，再点除最左侧守园道以外的草地格子。每张卡有冷却时间。",
		"攻击：青豆芽、冰豆苗和双生豆会自动寻找同一行的小妖；坚果根只负责挡路。",
		"救急：火椒侠烧掉一整行，仙桃爆炸开周围九格。种下后短暂冒火花才生效。",
		"防线：小妖走到最左侧时，石狮子会清空这一行一次；已经出动过的行再被突破就失守。",
		"自动保存：收仙露、种灵植、铲除和每一波战斗都会实时保存；暂停、切后台和回大厅前会补存。",
	]
	for index in lines.size():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var icon_names := ["hint", "game", "next", "star", "rules", "check"]
		var icon := ArtLibrary.semantic_picture(str(icon_names[index]), "ui", Vector2(30, 30))
		row.add_child(icon)
		var label := PlaygroundUI.label(str(lines[index]), 17, PlaygroundUI.INK if index < 5 else PlaygroundUI.INK_SOFT, 600 if index < 5 else 500, true)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		body.add_child(row)
	var spoken := PackedStringArray()
	for line in lines:
		spoken.append(str(line))
	Speech.speak("蟠桃园规则。" + " ".join(spoken), "game-help")
	open_modal("蟠桃园规则", body, [
		{"text": "再读一遍", "icon": "repeat", "kind": "soft", "callback": func(): Speech.repeat()},
		{"text": "知道了", "icon": "check", "kind": "primary", "callback": func(): _close_top_modal()},
	], "灵植会自己战斗，你负责种在哪里")
