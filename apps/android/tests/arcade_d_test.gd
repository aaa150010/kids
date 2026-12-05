extends Node

const SHOOTER := preload("res://src/games/shooter_rules.gd")
const RUNNER := preload("res://src/games/runner_rules.gd")

var failures: Array[String] = []


func _ready() -> void:
	var player := {"id":"arcade-d-child","name":"小飞手","avatar":"🦊","color":"#456fa3"}
	var shooter_data: Variant = _json("shooter.json")
	var runner_data: Variant = _json("runner.json")
	check(shooter_data is Dictionary, "shooter content loads")
	check(runner_data is Dictionary, "runner content loads")
	if shooter_data is Dictionary:
		_check_shooter(shooter_data, player)
	if runner_data is Dictionary:
		_check_runner(runner_data, player)
	if failures.is_empty():
		print("arcade D fixture checks passed")
		get_tree().quit(0)
	else:
		for failure in failures:
			push_error(failure)
		get_tree().quit(1)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _json(name: String) -> Variant:
	var root := ProjectSettings.globalize_path("res://").path_join("../..").simplify_path()
	var path := root.path_join("content-src/data").path_join(name)
	if not FileAccess.file_exists(path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func _check_shooter(data: Dictionary, player: Dictionary) -> void:
	var rules = SHOOTER.new()
	rules.create_session({
		"gameId":"shooter", "modeId":"arcade", "players":[player],
		"difficulty":"normal", "config":data.get("config", {}), "seed":1601,
	})
	check(str(rules.state.get("phase", "")) == "playing", "shooter starts an arcade run")
	_tick_seconds(rules, 2.6)
	check((rules.state.get("enemies", []) as Array).size() > 0, "shooter spawns authored waves")
	check(int(rules.state.get("waveTarget", 0)) >= 1, "shooter tracks a wave target")
	var moved: Dictionary = rules.handle_input({"type":"move", "x":0.28, "y":0.76})
	check(bool(moved.get("ok", false)), "shooter accepts drag movement")
	rules.state.enemies = [{"id":"fixture-enemy","x":0.5,"y":0.5,"pattern":"straight","speed":0.0,"hp":1,"shootEvery":9.0,"shootTimer":9.0,"phase":0.0,"radius":0.045,"kind":"cloud"}]
	rules.state.playerBullets = [{"id":901,"x":0.5,"y":0.5,"vx":0.0,"vy":-1.0,"radius":0.012}]
	rules._check_collisions()
	check(int(rules.state.get("score", 0)) > 0, "shooter bullet destroys an enemy and scores")
	var snapshot: Dictionary = rules.snapshot()
	var restored = SHOOTER.new()
	check(restored.restore(snapshot), "shooter snapshot restores")
	check(int(restored.state.get("score", 0)) == int(rules.state.get("score", 0)), "shooter restores score")
	var deterministic_a = SHOOTER.new()
	var deterministic_b = SHOOTER.new()
	for candidate in [deterministic_a, deterministic_b]:
		candidate.create_session({
			"gameId":"shooter", "modeId":"arcade", "players":[player],
			"difficulty":"normal", "config":data.get("config", {}), "seed":1602,
		})
	_tick_seconds(deterministic_a, 3.0)
	_tick_seconds(deterministic_b, 3.0)
	check(deterministic_a.state.get("enemies") == deterministic_b.state.get("enemies"), "shooter waves are seed deterministic")
	check(deterministic_a.state.get("player") == deterministic_b.state.get("player"), "shooter player state is deterministic")
	rules._finish("fixture")
	check(str(rules.state.get("phase", "")) == "result", "shooter can finish a run")
	check(int(rules.result().get("score", -1)) >= 0, "shooter result exposes score")


func _check_runner(data: Dictionary, player: Dictionary) -> void:
	var rules = RUNNER.new()
	rules.create_session({
		"gameId":"runner", "modeId":"arcade", "players":[player],
		"difficulty":"normal", "config":data.get("config", {}), "seed":1701,
	})
	check(str(rules.state.get("phase", "")) == "playing", "runner starts an arcade run")
	check(int(rules.state.get("stage", 0)) == 1, "runner starts stage one")
	check(float(rules.state.get("stageTarget", 0.0)) >= 12.0, "runner has a stage distance target")
	var jumped: Dictionary = rules.handle_input({"type":"jump"})
	check(bool(jumped.get("changed", false)), "runner accepts jump")
	_tick_seconds(rules, 0.18)
	var slide: Dictionary = rules.handle_input({"type":"slide"})
	check(bool(slide.get("ok", false)), "runner accepts slide")
	rules.state.player.sliding = false
	rules.state.player.y = 0.0
	rules.state.player.vy = 0.0
	rules.state.player.jumping = false
	rules.state.player.invuln = 0.0
	rules.state.objects = [{"id":"fixture-obstacle","type":"obstacle","kind":"low","x":0.20,"y":0.0,"radius":0.055}]
	var hearts_before := int(rules.state.player.hearts)
	rules._check_collisions()
	check(int(rules.state.player.hearts) == hearts_before - 1, "runner obstacle costs one heart")
	_tick_seconds(rules, 2.0)
	check((rules.state.get("objects", []) as Array).size() > 0, "runner spawns obstacle chunks")
	var snapshot: Dictionary = rules.snapshot()
	var restored = RUNNER.new()
	check(restored.restore(snapshot), "runner snapshot restores")
	check(int(restored.state.get("score", 0)) == int(rules.state.get("score", 0)), "runner restores score")
	var deterministic_a = RUNNER.new()
	var deterministic_b = RUNNER.new()
	for candidate in [deterministic_a, deterministic_b]:
		candidate.create_session({
			"gameId":"runner", "modeId":"arcade", "players":[player],
			"difficulty":"normal", "config":data.get("config", {}), "seed":1702,
		})
	_tick_seconds(deterministic_a, 2.0)
	_tick_seconds(deterministic_b, 2.0)
	check(deterministic_a.state.get("objects") == deterministic_b.state.get("objects"), "runner chunk layout is seed deterministic")
	rules._finish("fixture")
	check(str(rules.state.get("phase", "")) == "result", "runner can finish a run")
	check(int(rules.result().get("score", -1)) >= 0, "runner result exposes score")


func _tick_seconds(rules, seconds: float) -> void:
	var remaining := maxf(0.0, seconds)
	var guard := 0
	while remaining > 0.0001 and guard < 24000 and str(rules.state.get("phase", "")) == "playing":
		var step := minf(0.05, remaining)
		rules.tick(step)
		remaining -= step
		guard += 1
