extends SceneTree

const GOLD_RULES := preload("res://src/games/gold_hook_rules.gd")
const MOLE_RULES := preload("res://src/games/mole_rules.gd")

var failures: Array[String] = []


func _initialize() -> void:
	var player := {"id":"arcade-a-child","name":"小矿工","age":8,"avatar":"🦊","color":"#b0782a"}
	var gold_data: Variant = _json("gold_hook.json")
	var mole_data: Variant = _json("mole.json")
	check(gold_data is Dictionary, "gold hook content loads")
	check(mole_data is Dictionary, "mole content loads")
	if gold_data is Dictionary:
		_check_gold(gold_data, player)
	if mole_data is Dictionary:
		_check_mole(mole_data, player)
	if failures.is_empty():
		print("arcade A fixture checks passed")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _json(name: String) -> Variant:
	var root := ProjectSettings.globalize_path("res://").path_join("../..").simplify_path()
	var path := root.path_join("content-src/data").path_join(name)
	if not FileAccess.file_exists(path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func _check_gold(data: Dictionary, player: Dictionary) -> void:
	var rules = GOLD_RULES.new()
	rules.create_session({
		"gameId":"gold_hook", "modeId":"arcade", "players":[player],
		"difficulty":"normal", "levelId":1, "content":data, "seed":1401,
	})
	check(str(rules.state.get("phase", "")) == "playing", "gold hook starts an arcade run")
	check((rules.state.get("objects", []) as Array).size() >= 4, "gold hook spawns mine objects")
	var fired := rules.fire()
	check(bool(fired.get("ok", false)), "gold hook accepts a shot")
	check(str(rules.state.get("hookState", "")) == "extend", "gold hook enters extending state")
	var snapshot: Dictionary = rules.snapshot()
	var restored = GOLD_RULES.new()
	check(restored.restore(snapshot), "gold hook snapshot restores")
	check(int(restored.state.get("shots", 0)) == int(rules.state.get("shots", 0)), "gold hook restores shot state")
	_tick_seconds(rules, 0.6)
	check(float(rules.state.get("elapsed", 0.0)) > 0.5, "gold hook clock advances")
	var deterministic_a = GOLD_RULES.new()
	var deterministic_b = GOLD_RULES.new()
	for candidate in [deterministic_a, deterministic_b]:
		candidate.create_session({
			"gameId":"gold_hook", "modeId":"arcade", "players":[player],
			"difficulty":"normal", "levelId":1, "content":data, "seed":1402,
		})
	_tick_seconds(deterministic_a, 0.8)
	_tick_seconds(deterministic_b, 0.8)
	check(deterministic_a.state.get("objects") == deterministic_b.state.get("objects"), "gold hook object layout is seed deterministic")
	_tick_seconds(rules, 61.0)
	check(str(rules.state.get("phase", "")) == "result", "gold hook finishes when the arcade clock ends")
	_check_gold_spacing(data, player)


func _check_gold_spacing(data: Dictionary, player: Dictionary) -> void:
	for iteration in 20:
		var rules = GOLD_RULES.new()
		rules.create_session({
			"gameId":"gold_hook", "modeId":"arcade", "players":[player],
			"difficulty":"normal", "levelId":1, "content":data, "seed":1600 + iteration,
		})
		var objects_value: Variant = rules.state.get("objects", [])
		var objects: Array = objects_value if objects_value is Array else []
		var slots := {}
		for raw in objects:
			if not raw is Dictionary:
				check(false, "gold hook only creates dictionary objects")
				continue
			var object: Dictionary = raw
			var slot := int(object.get("slot", -1))
			check(slot >= 0 and not slots.has(slot), "gold hook object slots are unique")
			slots[slot] = true
		for first_index in objects.size():
			var first: Dictionary = objects[first_index]
			for second_index in range(first_index + 1, objects.size()):
				var second: Dictionary = objects[second_index]
				if absf(float(first.get("y", 0.0)) - float(second.get("y", 0.0))) > 0.001:
					continue
				var first_radius := float(first.get("radius", 0.04))
				var second_radius := float(second.get("radius", 0.04))
				var label_span := maxf(0.12, (first_radius + second_radius) * 1.15 + 0.04)
				check(
					absf(float(first.get("x", 0.0)) - float(second.get("x", 0.0))) >= label_span,
					"gold hook same-row labels keep a safe horizontal gap"
				)


func _check_mole(data: Dictionary, player: Dictionary) -> void:
	var rules = MOLE_RULES.new()
	rules.create_session({
		"gameId":"mole", "modeId":"arcade", "players":[player],
		"difficulty":"normal", "levelId":1, "content":data, "seed":1501,
	})
	check(str(rules.state.get("phase", "")) == "playing", "mole starts an arcade run")
	_tick_seconds(rules, 1.1)
	var active_value: Variant = rules.state.get("active", [])
	check(active_value is Array and not (active_value as Array).is_empty(), "mole spawns active targets")
	var hit_result: Dictionary = {}
	if active_value is Array:
		for raw in active_value:
			if raw is Dictionary and str(raw.get("kind", "")) != "bomb":
				hit_result = rules.hit_hole(int(raw.get("hole", -1)))
				break
	check(bool(hit_result.get("ok", false)), "mole accepts a valid hole hit")
	check(int(rules.state.get("hits", 0)) >= 1, "mole increases hit count")
	var snapshot: Dictionary = rules.snapshot()
	var restored = MOLE_RULES.new()
	check(restored.restore(snapshot), "mole snapshot restores")
	check(int(restored.state.get("score", 0)) == int(rules.state.get("score", 0)), "mole restores score")
	var deterministic_a = MOLE_RULES.new()
	var deterministic_b = MOLE_RULES.new()
	for candidate in [deterministic_a, deterministic_b]:
		candidate.create_session({
			"gameId":"mole", "modeId":"arcade", "players":[player],
			"difficulty":"normal", "levelId":1, "content":data, "seed":1502,
		})
	_tick_seconds(deterministic_a, 2.0)
	_tick_seconds(deterministic_b, 2.0)
	check(deterministic_a.state.get("active") == deterministic_b.state.get("active"), "mole spawn schedule is seed deterministic")
	_tick_seconds(rules, 61.0)
	check(str(rules.state.get("phase", "")) == "result", "mole finishes when the arcade clock ends")


func _tick_seconds(rules, seconds: float) -> void:
	var remaining := maxf(0.0, seconds)
	var guard := 0
	while remaining > 0.0001 and guard < 24000 and str(rules.state.get("phase", "")) == "playing":
		var step := minf(0.05, remaining)
		rules.tick(step)
		remaining -= step
		guard += 1
