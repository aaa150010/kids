class_name NativeChessGame
extends NativeGameScreen

# 交互依据 reference-matrix.chess：lila 的合法落点、错招、将军和结算，
# 以及 chessground 的选中、拖动预览和抬手提交。均为行为参考。

var engine := ChessRules.new()
var board: ChessBoard
var status: Label
var game_tools: Control
var _last_immersive_turn := -1
var _recovery_snapshot: Dictionary = {}
var _result_visible := false
var _result_scheduled := false
var _replay_board: ChessBoard
var _replay_label: Label
var _replay_index := 0


func _ready() -> void:
	build_shell()
	_create()
	_build_board()
	_refresh()
	call_deferred("begin_lesson")


func _create(number: int = 1) -> void:
	_result_scheduled = false
	_result_visible = false
	level_id = maxi(1, number)
	if mode_id == "puzzle":
		var puzzles := ContentDB.chess_puzzles()
		if puzzles.is_empty():
			engine.create_session({"gameId": game_id, "modeId": "puzzle", "players": players, "puzzle": {}})
		else:
			level_id = clampi(level_id, 1, puzzles.size())
			engine.create_session({
				"gameId": game_id, "modeId": "puzzle", "players": players,
				"levelId": level_id, "puzzle": puzzles[level_id - 1], "seed": Time.get_ticks_usec(),
				"hintsMax": int(GameTuning.value(game_id, difficulty, "hints", 2)),
				"undosMax": int(GameTuning.value(game_id, difficulty, "undos", 3)),
			})
	else:
		engine.create_session({
			"gameId": game_id, "modeId": "classic", "players": players, "seed": Time.get_ticks_usec(),
			"hintsMax": int(GameTuning.value(game_id, difficulty, "hints", 2)),
			"undosMax": int(GameTuning.value(game_id, difficulty, "undos", 3)),
		})
	if not _recovery_snapshot.is_empty():
		engine.state.recoverySnapshot = _recovery_snapshot.duplicate(true)
	session_id = str(engine.state.sessionId)


func preview_ready() -> void:
	_refresh()


func _build_board() -> void:
	PlaygroundUI.clear(content_root)
	content_root.rotation = 0.0
	board = ChessBoard.new()
	board.accent = accent
	board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.cell_pressed.connect(_cell)
	content_root.add_child(board)
	status = PlaygroundUI.label("", 22, accent, 700, true)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var tools := HFlowContainer.new()
	tools.alignment = FlowContainer.ALIGNMENT_CENTER
	tools.add_theme_constant_override("h_separation", 12)
	if mode_id == "puzzle":
		tools.add_child(PlaygroundUI.button("关卡列表", accent, _show_puzzle_map, "soft"))
		tools.add_child(PlaygroundUI.button("看提示", accent, _hint, "soft"))
	tools.add_child(PlaygroundUI.button("悔棋", accent, _undo, "soft"))
	tools.add_child(PlaygroundUI.button("重新开始", accent, _confirm_restart, "ghost"))
	game_tools = tools
	set_game_tools(tools)
	_on_immersive_changed(immersive)


func show_game_rules() -> void:
	_show_rules()


func _on_immersive_changed(value: bool) -> void:
	if status != null and is_instance_valid(status):
		status.show()
	if game_tools != null and is_instance_valid(game_tools):
		game_tools.show()
	if value:
		_last_immersive_turn = int(engine.state.get("turn", 0)) if not engine.state.is_empty() else -1


func _extra_pause_actions() -> Array:
	var actions: Array = [{"text":"悔棋", "icon":"undo", "kind":"soft", "callback":func(): _close_pause_tools(); _undo()}]
	if mode_id == "puzzle":
		actions.append({"text":"残局列表", "icon":"back", "kind":"soft", "callback":func(): _close_pause_tools(); _show_puzzle_map()})
		actions.append({"text":"看提示", "icon":"hint", "kind":"soft", "callback":func(): _close_pause_tools(); _hint()})
	return actions


func _refresh(animate: bool = false) -> void:
	if board == null or not is_instance_valid(board) or engine.state.is_empty():
		return
	board.interactive = not paused and engine.state.phase == "playing"
	var selected := int(engine.state.get("selected", -1))
	var targets := engine.legal_targets(selected) if selected >= 0 else []
	board.update_board(engine, int(engine.state.get("turn", 0)), selected, targets, animate)
	var turn := int(engine.state.get("turn", 0))
	if immersive and engine.state.phase == "playing" and turn != _last_immersive_turn:
		_last_immersive_turn = turn
		show_toast("%s走棋" % engine.side_name(turn), 1.2)
	if engine.state.phase == "finished":
		status.text = "%s · 本局共走 %s 步" % [
			str(engine.state.get("reason", "本局结束")),
			int(engine.state.get("moveCount", 0)),
		]
	elif mode_id == "puzzle":
		status.text = "第 %s 关 · 已试 %s 次 · 提示 %s / %s · %s" % [
			level_id,
			int(engine.state.get("mistakes", 0)),
			int(engine.state.get("hints", 0)),
			int(engine.state.get("hintsMax", 2)),
			str(engine.state.get("lastPuzzleReply", engine.state.get("puzzle", {}).get("hint", "找一步直接吃掉黑将的走法。"))),
		]
	else:
		var turn_copy := "%s走棋" % engine.side_name(turn)
		if selected < 0:
			status.text = "%s · 第 %s 步 · 点自己的棋子" % [turn_copy, int(engine.state.get("moveCount", 0)) + 1]
		else:
			var selected_piece := engine.piece_at(selected)
			var captures := targets.filter(func(target): return not engine.piece_at(int(target)).is_empty()).size()
			status.text = "%s · %s · 可走 %s 格 · 可吃 %s 枚" % [
				turn_copy,
				engine.piece_name(selected_piece),
				targets.size() - captures,
				captures,
			]
	set_stage_status(status.text)
	if engine.state.phase == "finished" and not _result_visible:
		_schedule_result()


func _cell(position: int) -> void:
	if paused or engine.state.phase != "playing":
		return
	var selected := int(engine.state.get("selected", -1))
	var piece := engine.piece_at(position)
	var action: Dictionary
	if selected >= 0 and position in engine.legal_targets(selected):
		action = {"type": "move", "to": position}
	elif selected >= 0:
		var explanation := engine.explain_move(selected, position)
		engine.state.interactionNote = {
			"message": str(explanation.get("message", engine.piece_hint(engine.piece_at(selected)))),
			"cells": explanation.get("cells", [position]),
			"side": int(engine.state.turn),
		}
		if position != selected and not piece.is_empty() and int(piece.side) == int(engine.state.turn) and not engine.legal_targets(position).is_empty():
			action = {"type": "select", "position": position}
		else:
			SfxMap.play(&"error")
			FeedbackKit.haptic(12)
			board.shake(position)
			_save("正在查看走法原因")
			_refresh()
			return
	elif not piece.is_empty() and int(piece.side) == int(engine.state.turn):
		if engine.legal_targets(position).is_empty():
			var hint := engine.piece_hint(piece)
			engine.state.interactionNote = {"message": hint, "cells": [position], "side": int(engine.state.turn)}
			SfxMap.play(&"error")
			FeedbackKit.haptic(10)
			board.shake(position)
			_refresh()
			return
		action = {"type": "select", "position": position}
	else:
		var hint := "先选自己这一方的棋子" if piece.is_empty() else "这是对方的棋子，先选自己的"
		engine.state.interactionNote = {"message": hint, "cells": [position] if position >= 0 else [], "side": int(engine.state.turn)}
		SfxMap.play(&"error")
		FeedbackKit.haptic(10)
		board.shake(position if position >= 0 else selected)
		_refresh()
		return
	var result := engine.handle_input(action)
	if not bool(result.get("ok", false)):
		if state_is_puzzle_miss(result):
			engine.state.interactionNote = {
				"message": str(result.get("message", "这一步还不是一步杀")),
				"cells": result.get("cells", [position]),
				"side": 0,
			}
			_save("一步杀再试一次")
			board.shake(position)
			_refresh()
		SfxMap.play(&"error")
		FeedbackKit.haptic(12)
		show_toast(str(result.get("message", "试试亮起的位置")))
		return
	if action.type == "select":
		SfxMap.play(&"select")
		FeedbackKit.haptic(5)
	else:
		SfxMap.play(&"move")
		FeedbackKit.haptic(11 if str(result.get("captured", "")).is_empty() else 16)
		if not str(result.get("captured", "")).is_empty():
			show_toast("吃掉%s！" % str(ChessRules.NAMES.get(str(result.captured), "棋子")), 1.2)
		elif bool(result.get("check", false)):
			show_toast("将军！", 1.1)
	engine.state.interactionNote = {}
	_save("中国象棋进行中")
	_refresh(action.type == "move")
	if engine.state.phase == "finished":
		_schedule_result()
	elif mode_id == "classic" and players.size() == 1 and int(engine.state.get("turn", 0)) == 1:
		_take_computer_turn()


func state_is_puzzle_miss(result: Dictionary) -> bool:
	return bool(result.get("puzzleMiss", false))


func _undo() -> void:
	if paused or engine.state.phase != "playing" or engine.state.history.is_empty():
		show_toast("现在没有可以撤回的走法")
		return
	if int(engine.state.get("undos", 0)) >= int(engine.state.get("undosMax", 3)):
		show_toast("这一档难度的悔棋次数已经用完。")
		return
	if mode_id == "classic" and players.size() == 2:
		open_modal("悔棋确认", PlaygroundUI.label("请玩家二确认，是否撤回最近一步？", 21, PlaygroundUI.INK, 500, true), [
			{"text": "继续下棋", "kind": "soft", "callback": func(): _close_top_modal()},
			{"text": "同意撤回", "kind": "primary", "callback": _perform_undo},
		], "双方棋局")
		return
	_perform_undo()


func _perform_undo() -> void:
	if not _modal_stack.is_empty():
		var top: Control = _modal_stack.back()
		if is_instance_valid(top):
			_close_top_modal()
	if not engine.undo_last_move():
		show_toast("现在没有可以撤回的走法")
		return
	_save("撤回了一步")
	_refresh()


func _take_computer_turn() -> void:
	var action: Dictionary = engine.computer_move()
	if action.is_empty():
		return
	var from := int(action.get("position", -1))
	var select_result := engine.handle_input(action)
	if not bool(select_result.get("ok", false)):
		return
	var move_result := engine.handle_input(action.get("then", {}))
	if bool(move_result.get("ok", false)):
		SfxMap.play(&"move")
		FeedbackKit.haptic(7)
		_save("电脑象棋应手")
		_refresh(true)
		if engine.state.phase == "finished":
			_schedule_result()
	else:
		engine.state.selected = -1


func _hint() -> void:
	if paused or engine.state.phase != "playing" or mode_id != "puzzle":
		return
	var result := engine.handle_input({"type": "hint"})
	if not bool(result.get("ok", false)):
		show_toast(str(result.get("message", "现在没有可用提示。")))
		return
	var text := str(result.get("hint", "找一步直接吃掉黑将的走法。"))
	var target := int(result.get("cell", -1))
	engine.state.interactionNote = {"message": text, "cells": [target] if target >= 0 else [], "side": 0}
	Speech.speak(text)
	_save("看过一步杀提示")
	_refresh()


func _confirm_restart() -> void:
	open_modal("重新开始？", PlaygroundUI.label("当前局面会保存为上一局，确认后重新开局。", 19, PlaygroundUI.INK, 500, true), [
		{"text": "继续下棋", "kind": "soft", "callback": func(): _close_top_modal()},
		{"text": "重新开始", "kind": "primary", "callback": func(): _restart_game()},
	], "中国象棋")


func _restart_game() -> void:
	_close_top_modal()
	if paused:
		toggle_pause(false)
	_result_visible = false
	_create(level_id)
	_build_board()
	_refresh()


func _show_puzzle_map() -> void:
	if mode_id != "puzzle":
		return
	var puzzles := ContentDB.chess_puzzles()
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	for index in puzzles.size():
		var puzzle: Dictionary = puzzles[index]
		var number := index + 1
		var button := PlaygroundUI.button(
			"%s\n一步杀" % str(puzzle.get("title", "一步杀")),
			accent,
			_open_puzzle.bind(index),
			"primary" if number == level_id else "soft"
		)
		button.custom_minimum_size = Vector2(0, 76)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(button)
	body.add_child(grid)
	open_modal("中国象棋残局", body, [{"text": "关闭", "kind": "soft", "callback": func(): _close_top_modal()}], "一步杀练习")


func _open_puzzle(index: int) -> void:
	var number := index + 1
	_close_top_modal()
	if str(engine.state.get("phase", "")) == "playing" and mode_id == "puzzle":
		if number == level_id:
			_result_visible = false
			_build_board()
			_refresh()
			return
		guard_level_switch(number, func(): _start_puzzle(number))
		return
	_start_puzzle(number)


func _start_puzzle(number: int) -> void:
	_result_visible = false
	_create(number)
	_build_board()
	_refresh()


func _show_rules() -> void:
	var lines: Array = []
	if mode_id == "puzzle":
		lines = [
			"这是单人一步杀练习：只走红方，目标是一步将死或吃掉黑将。",
			"先点红方棋子，再点亮起的交叉点；不是一步杀的走法不会改变棋盘。",
			"可以看提示，也可以重开；尝试次数和提示次数都会影响星级。",
			"经典双人模式仍然是红方先走，双方轮流走棋。",
		]
	else:
		lines = [
			"红方先走，双方轮流走一步；点自己的棋子，再点亮起的交叉点。",
			"车走直线，炮吃子要隔一个棋子；马走日字，象走田字且不能塞象眼。",
			"士和将只在九宫里走；兵卒没过河只能向前，过河后也能横着走。",
			"不能让将帅直接照面，也不能走出让自己被将军的棋。",
			"将死对方、让对方无棋可走，或吃掉对方的将帅就获胜；离开棋局后再次进入会重新开局。",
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
	open_modal("中国象棋规则", body, [
		{"text": "读给我听", "kind": "soft", "callback": func(): Speech.speak(" ".join(PackedStringArray(lines)))},
		{"text": "知道了", "kind": "primary", "callback": func(): _close_top_modal()},
	], "楚河汉界")


func _show_result() -> void:
	var state := engine.state
	if not bool(state.get("reported", false)):
		state.reported = true
		if mode_id == "puzzle" and int(state.winner) == 0:
			var stars := 1
			if int(state.get("hints", 0)) == 0 and int(state.get("mistakes", 0)) == 0:
				stars = 3
			elif int(state.get("hints", 0)) == 0:
				stars = 2
	if _result_visible:
		return
	_result_visible = true
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	var trophy := ArtLibrary.semantic_picture("trophy", "ui", Vector2(88, 88))
	trophy.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	body.add_child(trophy)
	body.add_child(PlaygroundUI.label(str(state.get("reason", "本局结束")), 24, accent, 700, true))
	open_modal("中国象棋结束", body, [
		{"text": "棋谱回放", "icon": "repeat", "kind": "soft", "callback": func(): _result_visible = false; _close_top_modal(); _show_replay()},
		{"text": "再看棋盘", "kind": "soft", "callback": func(): _result_visible = false; _close_top_modal()},
		{"text": "再来一局", "kind": "primary", "callback": func(): _result_visible = false; _restart_game()},
	], "本局完成")
	var result_sound := &"win"
	if mode_id == "puzzle" and int(state.get("winner", -1)) != 0:
		result_sound = &"lose"
	SfxMap.play(result_sound)
	FeedbackKit.haptic(14)


func _schedule_result() -> void:
	if _result_scheduled or _result_visible or str(engine.state.get("phase", "")) != "finished":
		return
	_result_scheduled = true
	var timer := get_tree().create_timer(0.28)
	timer.timeout.connect(func():
		_result_scheduled = false
		if not paused and str(engine.state.get("phase", "")) == "finished":
			_show_result()
	)


func _show_replay() -> void:
	if engine.state.is_empty() or engine.state.get("history", []).is_empty():
		show_toast("这一局还没有可以回放的步骤")
		return
	_replay_index = 0
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	_replay_board = ChessBoard.new()
	_replay_board.accent = accent
	_replay_board.interactive = false
	_replay_board.custom_minimum_size = Vector2(760, 520)
	body.add_child(_replay_board)
	_replay_label = PlaygroundUI.label("", 18, accent, 700)
	_replay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(_replay_label)
	open_modal("棋谱回放", body, [
		{"text": "上一步", "icon": "back", "kind": "soft", "callback": _replay_step.bind(-1)},
		{"text": "下一步", "icon": "next", "kind": "soft", "callback": _replay_step.bind(1)},
		{"text": "关闭回放", "icon": "close", "kind": "primary", "callback": func(): _close_top_modal()},
	], "回放不会改变当前棋局")
	_refresh_replay()


func _replay_step(direction: int) -> void:
	var count := int(engine.state.get("history", []).size())
	_replay_index = clampi(_replay_index + direction, 0, count)
	_refresh_replay()


func _refresh_replay() -> void:
	if not is_instance_valid(_replay_board):
		return
	var history: Array = engine.state.get("history", [])
	var replay_state := engine.state.duplicate(true)
	if _replay_index < history.size() and history[_replay_index] is Dictionary and history[_replay_index].get("before") is Dictionary:
		replay_state.merge(history[_replay_index].before.duplicate(true), true)
	var replay_rules := ChessRules.new()
	replay_rules.state = replay_state
	var side := int(replay_state.get("turn", 0))
	_replay_board.update_board(replay_rules, side, -1, [])
	_replay_label.text = "第 %s / %s 步 · 只查看，不改变当前局面" % [_replay_index, history.size()]


func _save(note: String, resume: bool = true) -> void:
	pass
