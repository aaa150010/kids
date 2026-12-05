extends Node

const PLAYER := {
	"id": "arcade-e-player",
	"name": "小鹿",
	"avatar": "🦌",
	"color": "#4f8f59",
}

var failures: Array[String] = []


func _ready() -> void:
	var project_root := ProjectSettings.globalize_path("res://").path_join("../..").simplify_path()
	_test_snake(_json(project_root.path_join("content-src/data/snake.json")))
	_test_jump(_json(project_root.path_join("content-src/data/jump.json")))
	var rope_content := _json(project_root.path_join("content-src/data/rope_candy.json"))
	_test_rope(rope_content)
	_test_rope_bumper(rope_content)
	if failures.is_empty():
		print("ARCADE_E_FIXTURE_OK")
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


func _test_snake(content: Dictionary) -> void:
	var rules = SnakeRules.new()
	rules.create_session({
		"gameId": "snake",
		"modeId": "arcade",
		"players": [PLAYER],
		"difficulty": "normal",
		"seed": 9101,
		"content": content,
	})
	check(str(rules.state.get("phase", "")) == "ready", "snake starts ready")
	check(rules.state.get("food", {}).size() >= 2, "snake starts with one food")
	check(int(rules.state.get("waveTarget", 0)) >= 6, "snake starts a wave target")
	check(int(rules.state.get("shields", 0)) >= 1, "snake starts with a rescue shield")
	rules.handle_input({"type": "turn", "direction": "right"})
	check(str(rules.state.get("phase", "")) == "playing", "snake starts on first direction")
	for _step in 8:
		rules.tick(0.1)
	var snapshot: Dictionary = rules.snapshot()
	var restored = SnakeRules.new()
	check(restored.restore(snapshot), "snake snapshot restores")
	check(restored.body_cells().size() == rules.body_cells().size(), "snake restore keeps body")
	check(restored.state.get("food") == rules.state.get("food"), "snake restore keeps food")
	for _step in 30:
		rules.tick(0.1)
	check(str(rules.state.get("phase", "")) in ["playing", "result"], "snake remains playable or settles")


func _test_jump(content: Dictionary) -> void:
	var rules = JumpRules.new()
	rules.create_session({
		"gameId": "jump",
		"modeId": "arcade",
		"players": [PLAYER],
		"difficulty": "normal",
		"seed": 9102,
		"content": content,
	})
	check(str(rules.state.get("phase", "")) == "ready", "jump starts ready")
	check(int(rules.state.get("rescueCharges", 0)) >= 1, "jump starts with a rescue charge")
	rules.handle_input({"type": "press"})
	for _step in 4:
		rules.tick(0.1)
	check(float(rules.state.get("player", {}).get("charge", 0.0)) > 0.0, "jump charges while pressed")
	rules.handle_input({"type": "release"})
	for _step in 14:
		rules.tick(0.1)
	check(str(rules.state.get("phase", "")) in ["playing", "result"], "jump advances after release")
	var snapshot: Dictionary = rules.snapshot()
	var restored = JumpRules.new()
	check(restored.restore(snapshot), "jump snapshot restores")
	check(int(restored.state.get("score", 0)) == int(rules.state.get("score", 0)), "jump restore keeps score")


func _test_rope(content: Dictionary) -> void:
	var rules = RopeCandyRules.new()
	rules.create_session({
		"gameId": "rope_candy",
		"modeId": "arcade",
		"players": [PLAYER],
		"difficulty": "normal",
		"seed": 9103,
		"content": content,
	})
	check(str(rules.state.get("phase", "")) == "ready", "rope candy starts ready")
	check(rules.state.ropes.size() == 1, "rope candy first room teaches cutting with one rope")
	rules.handle_input({"type": "start"})
	check(str(rules.state.get("phase", "")) == "playing", "rope candy starts")
	check(bool(rules.state.get("shieldActive", false)), "rope candy starts with a one-time room shield")
	rules.handle_input({"type": "cut", "index": 0})
	for _step in 12:
		rules.tick(0.1)
	check(int(rules.state.roomsCleared) == 1 and int(rules.state.room) == 2, "rope candy first cut guides candy to the basket and opens room two")
	check(rules.state.ropes.size() == 2, "rope candy second room introduces a pair of ropes")
	rules.handle_input({"type": "cut", "index": 0})
	for _step in 8:
		rules.tick(0.1)
	var snapshot: Dictionary = rules.snapshot()
	var restored = RopeCandyRules.new()
	check(restored.restore(snapshot), "rope candy snapshot restores")
	check(int(restored.state.get("score", 0)) == int(rules.state.get("score", 0)), "rope candy restore keeps score")
	check(restored.rope_cut(0) and not restored.rope_cut(1), "rope candy restore keeps the cut and uncut ropes distinct")
	if rules.state.ropes.size() == 2:
		var anchor: Vector2 = rules.anchor_position(rules.state.ropes[1])
		var candy := Vector2(float(rules.state.candy.x), float(rules.state.candy.y))
		check(candy.distance_to(anchor) <= float(rules.state.ropes[1].length) + 0.001, "rope candy remaining rope holds the candy within reach")


func _test_rope_bumper(content: Dictionary) -> void:
	var rules := RopeCandyRules.new()
	rules.create_session({
		"gameId": "rope_candy",
		"modeId": "adventure",
		"levelId": 4,
		"players": [PLAYER],
		"difficulty": "normal",
		"seed": 9104,
		"content": content,
	})
	rules.handle_input({"type": "activate", "id": "fan-east"})
	rules.handle_input({"type": "cut", "index": 0})
	var bounced := false
	for _step in 240:
		rules.tick(RopeCandyRules.STEP)
		if rules.drain_events().any(func(event: Dictionary): return event.get("type") == "bounce"):
			bounced = true
			break
	check(bounced and float(rules.state.candy.vy) < 0.0, "rope candy bumper gives the falling candy upward velocity")
