class_name NativeSudokuGame
extends NativeGameScreen

# 交互依据 reference-matrix.sudoku / Simon Tatham's Solo（MIT）：
# 候选数、数字输入、冲突、提示、撤销和固定题。

var engine := SudokuRules.new()
var board: SudokuBoard
var number_buttons: Array[Button] = []
var candidate_button: Button
var candidate_mode := false
var status: Label
var active_grid: Control
var game_tools: Control
var title_row: Control
var side_nav: Control
var _puzzle_index := 0
var _result_visible := false
var _result_scheduled := false
var _puzzle_cache: Array = []


func _ready() -> void:
	build_shell()
	if mode_id == "adventure":
		_show_map()
		return
	_create()
	_build_session()
	_refresh()
	call_deferred("begin_lesson")


func _puzzles() -> Array:
	if _puzzle_cache.is_empty():
		_puzzle_cache = ContentDB.sudoku_puzzles().duplicate(true)
	return _puzzle_cache


func _create(index: int = -1) -> void:
	_result_scheduled = false
	_result_visible = false
	var puzzles := _puzzles()
	_puzzle_index = clampi(index if index >= 0 else _puzzle_index, 0, maxi(0, puzzles.size() - 1))
	level_id = _puzzle_index + 1
	var definition: Dictionary = puzzles[_puzzle_index] if not puzzles.is_empty() else {}
	engine.create_session({
		"gameId": game_id, "modeId": mode_id, "players": players.duplicate(true),
		"levelId": level_id, "seed": Time.get_ticks_usec(), "puzzle": definition,
		"difficulty": str(definition.get("difficulty", "normal")),
		"hintsMax": int(GameTuning.value(game_id, difficulty, "hints", 3)),
		"undosMax": int(GameTuning.value(game_id, difficulty, "undos", 3)),
	})
	session_id = str(engine.state.sessionId)


func preview_ready() -> void:
	_refresh()


func _show_map() -> void:
	set_game_tools(null)
	set_stage_status("")
	PlaygroundUI.clear(content_root)
	var entries: Array = []
	var puzzles := _puzzles()
	var active_level := level_id if str(engine.state.get("phase", "")) == "playing" else -1
	for index in puzzles.size():
		var number := index + 1
		var puzzle: Dictionary = puzzles[index]
		entries.append({
			"id": number,
			"title": str(puzzle.get("title", "数独")),
			"subtitle": "四宫格" if int(puzzle.get("size", 9)) == 4 else "九宫格",
			"locked": not SaveStore.level_available(game_id, number, mode_id),
			"stars": SaveStore.level_rating(game_id, number, mode_id),
			"in_progress": number == active_level,
		})
	var browser := GameBrowser.new()
	browser.configure(entries, {
		"title": "今天挑战哪一格？",
		"subtitle": "32 道固定题全部可选，从四宫格慢慢挑战到九宫格。",
		"accent": accent,
	})
	browser.entry_selected.connect(func(number: Variant): _choose_level(int(number)))
	content_root.add_child(browser)


func _choose_level(number: int) -> void:
	if not SaveStore.level_available(game_id, number, mode_id):
		show_toast("先完成前一题，这一题就会亮起来")
		return
	guard_level_switch(number, func(): _start_level(number), func():
		_build_session()
		_refresh()
	)


func _start_level(number: int) -> void:
	_create(number - 1)
	_build_session()
	_refresh()
	begin_lesson()


func _show_puzzle_picker() -> void:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(860, 420)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	var grid := GridContainer.new()
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	var puzzles := _puzzles()
	for index in puzzles.size():
		var puzzle: Dictionary = puzzles[index]
		var button := PlaygroundUI.button(
			"%s\n%s" % [str(puzzle.get("title", "数独")), "四宫格" if int(puzzle.get("size", 9)) == 4 else "九宫格"],
			accent,
			_open_puzzle_index.bind(index),
			"primary" if index == _puzzle_index else "soft"
		)
		button.custom_minimum_size = Vector2(0, 92)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(button)
	scroll.add_child(grid)
	open_modal("选择一道数独", scroll, [
		{"text": "继续这题", "icon": "back", "kind": "soft", "callback": func(): _close_top_modal()},
	], "自由数独")


func _open_puzzle_index(index: int) -> void:
	_close_top_modal()
	_create(index)
	_build_session()
	_refresh()


func _build_session() -> void:
	PlaygroundUI.clear(content_root)
	number_buttons.clear()
	title_row = HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 10)
	title_row.add_child(PlaygroundUI.chip(engine.puzzle().get("title", "数独"), accent))
	title_row.add_child(PlaygroundUI.chip("已填 %s 格" % _filled_count(), accent))
	if mode_id != "adventure":
		title_row.add_child(PlaygroundUI.button("选题", accent, _show_puzzle_picker, "soft"))
	content_root.add_child(title_row)
	var main := HBoxContainer.new()
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 18)
	content_root.add_child(main)
	var board_wrap := Control.new()
	board_wrap.custom_minimum_size = Vector2(520, 520)
	board_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board_wrap.size_flags_stretch_ratio = 1.8
	main.add_child(board_wrap)
	board = SudokuBoard.new()
	board.accent = accent
	board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.cell_pressed.connect(_cell)
	board_wrap.add_child(board)
	board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	active_grid = board_wrap
	var side_panel := PlaygroundUI.panel(PlaygroundUI.mix(accent, Color.WHITE, 0.91), 24, PlaygroundUI.mix(accent, Color.WHITE, 0.52), 2)
	side_panel.custom_minimum_size.x = 310
	side_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(side_panel)
	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 12)
	side_panel.add_child(side)
	side.add_child(PlaygroundUI.label("选数字填进空格", 24, accent, 700))
	var numbers := GridContainer.new()
	numbers.columns = 3 if engine.size() == 9 else 2
	numbers.add_theme_constant_override("h_separation", 8)
	numbers.add_theme_constant_override("v_separation", 8)
	numbers.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var dimension: int = engine.size()
	for digit in range(1, dimension + 1):
		var button := PlaygroundUI.button(str(digit), accent, func(): _input_digit(digit), "primary")
		button.custom_minimum_size = Vector2(72, 64)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 28)
		numbers.add_child(button)
		number_buttons.append(button)
	side.add_child(numbers)
	candidate_button = PlaygroundUI.semantic_icon_button("practice", "候选数", accent, _toggle_candidate_mode, "soft")
	side.add_child(candidate_button)
	side.add_child(PlaygroundUI.semantic_icon_button("hint", "看提示", accent, _explain_hint, "soft"))
	side.add_child(PlaygroundUI.semantic_icon_button("undo", "撤回", accent, _undo, "soft"))
	side.add_child(PlaygroundUI.semantic_icon_button("erase", "擦掉", accent, _clear_cell, "soft"))
	status = PlaygroundUI.label("先点一个空格，再点数字。", 19, PlaygroundUI.INK_SOFT, 600, true)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(status)
	var filler := Control.new()
	filler.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side.add_child(filler)
	var nav := HFlowContainer.new()
	nav.add_theme_constant_override("h_separation", 8)
	nav.add_theme_constant_override("v_separation", 8)
	if mode_id == "adventure":
		nav.add_child(PlaygroundUI.semantic_icon_button("back", "关卡", accent, _show_map, "ghost"))
	else:
		nav.add_child(PlaygroundUI.semantic_icon_button("shuffle", "换一题", accent, _confirm_next_puzzle, "ghost"))
	nav.add_child(PlaygroundUI.semantic_icon_button("restart", "重玩", accent, _confirm_restart, "ghost"))
	side.add_child(nav)
	side_nav = nav
	game_tools = side
	_on_immersive_changed(immersive)


func show_game_rules() -> void:
	_show_rules()


func _on_immersive_changed(value: bool) -> void:
	if game_tools != null and is_instance_valid(game_tools):
		game_tools.show()
	if title_row != null and is_instance_valid(title_row):
		title_row.visible = not value
	if side_nav != null and is_instance_valid(side_nav):
		side_nav.visible = not value
	if status != null and is_instance_valid(status):
		status.show()


func _filled_count() -> int:
	var count := 0
	for character in str(engine.state.get("values", "")):
		if character != "0":
			count += 1
	return count


func _refresh() -> void:
	if board == null or not is_instance_valid(board) or engine.state.is_empty():
		return
	board.interactive = not paused and str(engine.state.phase) == "playing"
	board.update_board(engine)
	if candidate_button != null and is_instance_valid(candidate_button):
		candidate_button.text = "正在记候选" if candidate_mode else "候选数"
		var selected_for_notes := int(engine.state.get("selected", -1))
		for digit in range(1, engine.size() + 1):
			if digit - 1 < number_buttons.size():
				var button := number_buttons[digit - 1]
				var available := selected_for_notes < 0 or not engine.conflicts(selected_for_notes, digit)
				button.modulate = Color(1,1,1,1 if available else 0.48)
	var selected := int(engine.state.get("selected", -1))
	if selected < 0:
		status.text = "先点一个空格。同行、同列和同宫会一起亮起。"
	else:
		var digit := int(str(engine.state.get("values", ""))[selected])
		if digit <= 0:
			status.text = "空格已选好，点右边数字填入。"
		elif engine.conflicts(selected, digit):
			status.text = "这个 %s 和圈出的格子重复，可以撤回或擦掉。" % digit
		else:
			status.text = "这一格现在填的是 %s。" % digit
	if int(engine.state.get("mistakes", 0)) > 0:
		status.text += "\n本局已发现 %s 次重复。" % int(engine.state.mistakes)
	status.text += "\n提示 %s / %s · 撤回 %s / %s" % [
		int(engine.state.get("hints", 0)), int(engine.state.get("hintsMax", 3)),
		int(engine.state.get("undos", 0)), int(engine.state.get("undosMax", 3)),
	]
	if engine.state.phase == "finished" and not _result_visible:
		_schedule_result()


func _cell(position: int) -> void:
	if paused or str(engine.state.phase) != "playing":
		return
	if engine.is_given(position):
		engine.state.selected = position
		_save("查看数独题目数字")
		FeedbackKit.haptic(4)
		_refresh()
		return
	engine.state.selected = position
	SfxMap.play(&"select")
	FeedbackKit.haptic(5)
	_save("选择数独格子")
	_refresh()


func _input_digit(digit: int) -> void:
	if paused or str(engine.state.phase) != "playing":
		return
	var result: Dictionary = engine.toggle_candidate(digit) if candidate_mode else engine.set_number(digit)
	if not bool(result.ok):
		SfxMap.play(&"error")
		FeedbackKit.haptic(10)
		board.shake(int(engine.state.get("selected", -1)))
		show_toast(str(result.message))
		return
	if candidate_mode:
		SfxMap.play(&"select")
		FeedbackKit.haptic(4)
		_refresh()
		return
	if bool(result.get("invalid", false)):
		SfxMap.play(&"error")
		FeedbackKit.haptic(12)
		board.shake(int(engine.state.get("selected", -1)))
		show_toast("这里有重复数字")
	else:
		SfxMap.play(&"tap")
		FeedbackKit.haptic(7)
	if bool(result.get("complete", false)):
		engine.finish()
	_save("填写数独")
	_refresh()
	if engine.state.phase == "finished":
		_schedule_result()


func _toggle_candidate_mode() -> void:
	candidate_mode = not candidate_mode
	SfxMap.play(&"select")
	FeedbackKit.haptic(4)
	_refresh()


func _clear_cell() -> void:
	if paused:
		return
	var result: Dictionary = engine.clear_cell()
	if bool(result.ok):
		_save("擦掉一个数字")
		SfxMap.play(&"deselect")
		FeedbackKit.haptic(5)
		_refresh()


func _hint() -> void:
	_explain_hint()


func _explain_hint() -> void:
	if paused:
		return
	if int(engine.state.get("hints", 0)) >= int(engine.state.get("hintsMax", 3)):
		show_toast("这一档难度的提示次数已经用完。")
		return
	var result: Dictionary = engine.hint_analysis()
	if not bool(result.ok):
		show_toast(str(result.message))
		return
	SfxMap.play(&"select")
	FeedbackKit.haptic(4)
	_save("正在查看数独提示")
	_refresh()
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	var hint_icon := ArtLibrary.semantic_picture("hint", "ui", Vector2(56, 56))
	hint_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	body.add_child(hint_icon)
	body.add_child(PlaygroundUI.label(str(result.get("reason", "从候选最少的格子开始观察。")), 20, PlaygroundUI.INK, 600, true))
	if int(result.get("digit", -1)) > 0:
		body.add_child(PlaygroundUI.label("提示数字：%s" % int(result.digit), 24, accent, 700))
	var hint_position := int(result.get("position", -1))
	var cell_empty := hint_position >= 0 and str(engine.state.get("values", ""))[hint_position] == "0"
	var actions := [{"text":"自己再想想", "icon":"back", "kind":"soft", "callback":func(): _close_top_modal()}]
	if cell_empty:
		actions.append({"text":"帮我填一格", "icon":"check", "kind":"primary", "callback":_fill_hint})
	else:
		actions.append({"text":"知道了", "icon":"check", "kind":"primary", "callback":func(): _close_top_modal()})
	open_modal("先看线索，再决定", body, actions, "提示会留下圈线")


func _fill_hint() -> void:
	_close_top_modal()
	var result := engine.fill_hint()
	if not bool(result.ok):
		show_toast(str(result.get("message", "先看一次提示")))
		return
	SfxMap.play(&"select")
	FeedbackKit.haptic(6)
	if bool(result.get("complete", false)):
		engine.finish()
	_save("使用数独提示")
	_refresh()
	if engine.state.phase == "finished":
		_schedule_result()


func _undo() -> void:
	if int(engine.state.get("undos", 0)) >= int(engine.state.get("undosMax", 3)):
		show_toast("这一档难度的撤回次数已经用完。")
		return
	if paused or not engine.undo_last():
		show_toast("现在没有可以撤回的填写")
		return
	_save("撤回了一个数字")
	SfxMap.play(&"cancel")
	FeedbackKit.haptic(5)
	_refresh()


func _confirm_next_puzzle() -> void:
	if _puzzles().is_empty():
		return
	open_modal("换一道新题？", PlaygroundUI.label("当前这道题的填写会被替换。已经完成的关卡和其他游戏会保留。", 20, PlaygroundUI.INK_SOFT, 500, true), [
		{"text":"继续这题", "kind":"soft", "callback":func(): _close_top_modal()},
		{"text":"换一题", "kind":"primary", "callback":_change_puzzle},
	], "当前这题会被替换")


func _change_puzzle() -> void:
	_close_top_modal()
	_create((_puzzle_index + 1) % maxi(1, _puzzles().size()))
	_build_session()
	_refresh()


func _restart() -> void:
	_result_visible = false
	_create(_puzzle_index)
	_build_session()
	_refresh()


func _confirm_restart() -> void:
	open_modal("重玩这题？", PlaygroundUI.label("当前填写会被清空，重玩同一道题；已完成关卡和其他游戏会保留。", 20, PlaygroundUI.INK_SOFT, 500, true), [
		{"text":"继续这题", "kind":"soft", "callback":func(): _close_top_modal()},
		{"text":"清空重玩", "kind":"primary", "callback":_restart_from_confirm},
	], "数独")


func _show_rules() -> void:
	var lines := [
		"先点一个空格，再点右边的数字。",
		"每一行、每一列、每个粗线小宫里，数字都不能重复。",
		"四宫格用 1 到 4，九宫格用 1 到 9；题目给出的数字会用主题色保持醒目。",
		"填错了会用橙色圈出关联格，可以“撤回”或“擦掉”。",
		"看提示会先说明线索；需要时再点“帮我填一格”。",
	]
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	for index in lines.size():
		var row := HBoxContainer.new()
		row.add_child(PlaygroundUI.chip(str(index + 1), accent))
		var label := PlaygroundUI.label(lines[index], 18, PlaygroundUI.INK_SOFT, 500, true)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		body.add_child(row)
	open_modal("数独规则", body, [
		{"text": "读给我听", "kind": "soft", "callback": func(): Speech.speak(" ".join(PackedStringArray(lines)))},
		{"text": "知道了", "kind": "primary", "callback": func(): _close_top_modal()},
	], "一格一格慢慢填")


func _show_result() -> void:
	var state: Dictionary = engine.state
	if not bool(state.get("reported", false)):
		state.reported = SaveStore.complete_level("seat_1", game_id, level_id, 3, mode_id, int(state.get("filledCount", 0)))
	if _result_visible:
		return
	_result_visible = true
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	var trophy := ArtLibrary.semantic_picture("trophy", "ui", Vector2(88, 88))
	trophy.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	body.add_child(trophy)
	body.add_child(PlaygroundUI.label("数字都排好啦！", 24, accent, 700, true))
	var actions := [
		{"text":"回看棋盘", "kind":"soft", "callback":func(): _result_visible = false; _close_top_modal()},
		{"text":"再来一题", "icon":"next", "kind":"primary", "callback":_show_next_puzzle},
	]
	if mode_id == "adventure":
		actions.insert(1, {"text":"关卡地图", "icon":"back", "kind":"soft", "callback":func(): _result_visible = false; _close_top_modal(); _show_map()})
	open_modal("数独完成", body, actions, "本局完成")
	SfxMap.play(&"win")
	FeedbackKit.haptic(14)


func _schedule_result() -> void:
	if _result_scheduled or _result_visible or str(engine.state.get("phase", "")) != "finished":
		return
	_result_scheduled = true
	var timer := get_tree().create_timer(0.42)
	timer.timeout.connect(func():
		_result_scheduled = false
		if not paused and str(engine.state.get("phase", "")) == "finished":
			_show_result()
	)


func _show_next_puzzle() -> void:
	_result_visible = false
	_close_top_modal()
	_create((_puzzle_index + 1) % maxi(1, _puzzles().size()))
	_build_session()
	_refresh()


func _restart_from_confirm() -> void:
	_close_top_modal()
	if paused:
		toggle_pause(false)
	_restart()


func _save(note: String, resume: bool = true) -> void:
	pass
