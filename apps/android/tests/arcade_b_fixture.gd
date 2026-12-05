extends Node

const PLAYER := {
	"id": "arcade-b-player",
	"name": "小花",
	"avatar": "🦊",
	"color": "#d45b78",
}

var failures: Array[String] = []


func _ready() -> void:
	var project_root := ProjectSettings.globalize_path("res://").path_join("../..").simplify_path()
	var match_content := _json(project_root.path_join("content-src/data/match3.json"))
	var link_content := _json(project_root.path_join("content-src/data/link.json"))
	_test_match3(match_content)
	_test_link(link_content)
	if failures.is_empty():
		print("ARCADE_B_FIXTURE_OK")
		get_tree().quit(0)
	else:
		for failure in failures:
			push_error(failure)
		get_tree().quit(1)


func _json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var value: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return value if value is Dictionary else {}


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _test_match3(content: Dictionary) -> void:
	var rules = Match3Rules.new()
	rules.create_session({
		"gameId": "match3",
		"modeId": "arcade",
		"players": [PLAYER],
		"difficulty": "normal",
		"seed": 7201,
		"content": content,
	})
	check(str(rules.state.get("phase", "")) == "ready", "match3 starts ready")
	var board: Array = rules.state.get("board", [])
	check(board.size() == 64, "match3 board is 8x8")
	check(rules._runs(board).is_empty(), "match3 initial board has no automatic match")
	check(rules._has_possible_move(board), "match3 initial board has a legal move")
	rules.start_run()
	check(str(rules.state.get("phase", "")) == "playing", "match3 starts endless run")
	var swapped := false
	for first in board.size():
		for second in rules._neighbors(first):
			if rules._would_match_after_swap(board, first, second):
				rules.tap_cell(first)
				var result_b: Dictionary = rules.tap_cell(second)
				swapped = bool(result_b.get("swapped", false))
				break
		if swapped:
			break
	check(swapped, "match3 legal adjacent swap resolves")
	check(int(rules.state.get("score", 0)) > 0, "match3 swap adds score")
	check(int(rules.state.get("waveTarget", 0)) >= 300, "match3 starts a wave target")
	check(int(rules.config.get("shuffleCost", 0)) > 0, "match3 shuffle has a score cost")
	var shuffled := rules.shuffle_board()
	check(bool(shuffled.get("ok", false)), "match3 shuffle succeeds while playing")
	var snapshot: Dictionary = rules.snapshot()
	var restored = Match3Rules.new()
	check(restored.restore(snapshot), "match3 snapshot restores")
	check(int(restored.state.get("score", 0)) == int(rules.state.get("score", 0)), "match3 restore keeps score")
	for _step in 400:
		rules.tick(0.2)
	check(str(rules.state.get("phase", "")) == "finished", "match3 timer ends run")
	check(int(rules.result().get("score", 0)) >= 0, "match3 result exposes score")
	_test_match3_adventure(content)


func _test_match3_adventure(content: Dictionary) -> void:
	var rules = Match3Rules.new()
	rules.create_session({
		"gameId": "match3",
		"modeId": "adventure",
		"levelId": 1,
		"players": [PLAYER],
		"difficulty": "normal",
		"seed": 7201,
		"content": content,
	})
	var initial_moves := int(rules.state.get("movesLeft", 0))
	check(initial_moves > 0 and not rules.state.goal.is_empty(), "match3 adventure loads an authored goal and move limit")
	rules.start_run()
	for _step in 400:
		rules.tick(0.2)
	check(str(rules.state.phase) == "playing" and int(rules.state.movesLeft) == initial_moves, "match3 adventure gives the child unlimited thinking time")
	var hinted: Dictionary = rules.hint()
	var cells: Array = hinted.get("cells", [])
	check(cells.size() == 2, "match3 adventure gives a legal move hint")
	if cells.size() == 2:
		var swap: Dictionary = rules.swap_cells(int(cells[0]), int(cells[1]))
		check(bool(swap.get("swapped", false)) and int(rules.state.movesLeft) == initial_moves - 1, "match3 adventure spends one move on an accepted swap")


func _test_link(content: Dictionary) -> void:
	var rules = LinkRules.new()
	rules.create_session({
		"gameId": "link",
		"modeId": "arcade",
		"players": [PLAYER],
		"difficulty": "normal",
		"seed": 7202,
		"content": content,
	})
	check(str(rules.state.get("phase", "")) == "ready", "link starts ready")
	var board: Array = rules.state.get("board", [])
	check(board.size() == 64, "link board is 8x8")
	check(rules._has_any_pair(board), "link initial board has a connectable pair")
	rules.start_run()
	var pair: Array = rules._find_pair(board)
	check(pair.size() == 2, "link exposes a connectable pair")
	if pair.size() == 2:
		var first: Dictionary = rules.tap_cell(int(pair[0]))
		var second: Dictionary = rules.tap_cell(int(pair[1]))
		check(bool(first.get("ok", false)) and bool(second.get("ok", false)), "link accepts selected pair")
		check(int(rules.state.get("pairs", 0)) == 1, "link removes matched pair")
		check(int(rules.state.get("score", 0)) > 0, "link pair adds score")
	check(int(rules.state.get("combo", 0)) >= 1, "link tracks pair combo")
	check(int(rules.state.get("waveTarget", 0)) >= 10, "link starts a wave target")
	check(int(rules.config.get("shuffleCost", 0)) > 0, "link shuffle has a score cost")
	var snapshot: Dictionary = rules.snapshot()
	var restored = LinkRules.new()
	check(restored.restore(snapshot), "link snapshot restores")
	check(int(restored.state.get("score", 0)) == int(rules.state.get("score", 0)), "link restore keeps score")
	for _step in 500:
		rules.tick(0.2)
	check(str(rules.state.get("phase", "")) == "finished", "link timer ends run")
	check(int(rules.result().get("score", 0)) >= 0, "link result exposes score")
