extends Node

const TETRIS_RULES := preload("res://src/games/tetris_rules.gd")
const MERGE_RULES := preload("res://src/games/merge2048_rules.gd")

const PLAYER := {
	"id": "arcade-c-player",
	"name": "小测试员",
	"age": 8,
	"avatar": "🦊",
	"color": "#4d6f91",
}

var failures: Array[String] = []


func _ready() -> void:
	_test_tetris()
	_test_merge2048()
	if failures.is_empty():
		print("ARCADE_C_FIXTURE_OK")
		get_tree().quit(0)
		return
	for failure in failures:
		push_error(failure)
	get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _test_tetris() -> void:
	var rules = TETRIS_RULES.new()
	var context := {
		"gameId": "tetris",
		"modeId": "arcade",
		"players": [PLAYER],
		"difficulty": "easy",
		"seed": 1001,
		"config": {"easy": {"baseFallSeconds": 0.25, "fallStepSeconds": 0.02, "minimumFallSeconds": 0.12}},
	}
	var state: Dictionary = rules.create_session(context)
	_check(str(state.get("phase", "")) == "playing", "tetris starts a playing run")
	_check((state.get("board", []) as Array).size() == 200, "tetris creates a 10x20 board")
	_check(not (state.get("active", {}) as Dictionary).is_empty(), "tetris spawns an active piece")
	_check(str(state.get("next", "")) in TETRIS_RULES.KINDS, "tetris preloads a next piece")
	_check(int(state.get("config", {}).get("perfectClearBonus", 0)) >= 1200, "tetris defines a perfect-clear bonus")
	_check((state.get("milestones", []) as Array).is_empty(), "tetris starts without milestones")
	var initial_score := int(state.get("score", 0))
	var move: Dictionary = rules.handle_input({"type": "move", "dir": "left"})
	_check(bool(move.get("ok", false)), "tetris accepts a horizontal move")
	var rotate: Dictionary = rules.handle_input({"type": "rotate"})
	_check(bool(rotate.get("ok", false)), "tetris accepts a rotation")
	var hard: Dictionary = rules.handle_input({"type": "hard_drop"})
	_check(bool(hard.get("ok", false)), "tetris accepts hard drop")
	_check(int(rules.state.get("score", 0)) >= initial_score, "tetris hard drop keeps a score")
	var snapshot: Dictionary = rules.snapshot()
	var restored = TETRIS_RULES.new()
	_check(restored.restore(snapshot), "tetris snapshot restores")
	_check(restored.state.get("board") == rules.state.get("board"), "tetris restore keeps the board")
	_check(str(restored.state.get("active", {}).get("kind", "")) == str(rules.state.get("active", {}).get("kind", "")), "tetris restore keeps the active piece")
	var bad: Dictionary = snapshot.duplicate(true)
	bad.board = []
	_check(not TETRIS_RULES.new().restore(bad), "tetris rejects an invalid board")
	var full = TETRIS_RULES.new()
	full.create_session(context)
	for x in 8:
		full.state.board[19 * 10 + x] = 1
	full.state.board[19 * 10 + 8] = 1
	full.state.board[19 * 10 + 9] = 1
	full.state.active = {"kind": "O", "rotation": 0, "x": 3, "y": 17}
	full.call("_lock_piece")
	_check(int(full.state.get("lines", 0)) >= 1, "tetris clears a full row")
	_check(int(full.state.get("score", 0)) > 0, "tetris line clear adds score")


func _test_merge2048() -> void:
	var rules = MERGE_RULES.new()
	var context := {
		"gameId": "merge2048",
		"modeId": "arcade",
		"players": [PLAYER],
		"difficulty": "normal",
		"seed": 2002,
		"config": {"normal": {"fourChance": 0.10}},
	}
	var state: Dictionary = rules.create_session(context)
	_check(str(state.get("phase", "")) == "playing", "2048 starts a playing run")
	_check((state.get("board", []) as Array).size() == 16, "2048 creates a 4x4 board")
	var nonzero := 0
	for value in state.get("board", []):
		if int(value) != 0:
			nonzero += 1
	_check(nonzero == 2, "2048 starts with two tiles")
	_check(int(state.get("config", {}).get("undoCost", 0)) > 0, "2048 undo has a score cost")
	_check(int(state.get("config", {}).get("milestoneBonus", 0)) > 0, "2048 defines tile milestones")
	var score_before := int(state.get("score", 0))
	var result: Dictionary = {}
	for direction in ["left", "down", "right", "up"]:
		result = rules.handle_input({"type": "move", "dir": direction})
		if bool(result.get("changed", false)):
			break
	_check(bool(result.get("ok", false)), "2048 accepts a directional move")
	_check(int(rules.state.get("moves", 0)) == 1, "2048 records one successful move")
	_check(int(rules.state.get("score", 0)) >= score_before, "2048 score is nonnegative")
	_check(bool(rules.state.get("undoAvailable", false)), "2048 enables undo after a move")
	var undone: Dictionary = rules.handle_input({"type": "undo"})
	_check(bool(undone.get("ok", false)) and not bool(rules.state.get("undoAvailable", true)), "2048 undo restores one previous move and disables repeat undo")
	var snapshot: Dictionary = rules.snapshot()
	var restored = MERGE_RULES.new()
	_check(restored.restore(snapshot), "2048 snapshot restores")
	_check(restored.state.get("board") == rules.state.get("board"), "2048 restore keeps the board")
	var bad: Dictionary = snapshot.duplicate(true)
	bad.board = [2, 4]
	_check(not MERGE_RULES.new().restore(bad), "2048 rejects an invalid board")
