extends Node

const GOLD_RULES := preload("res://src/games/gold_hook_rules.gd")
const MOLE_RULES := preload("res://src/games/mole_rules.gd")

var failures: Array[String] = []


func _ready() -> void:
	var player := {"id":"arcade-a-child","name":"小矿工","avatar":"🦊","color":"#b0782a"}
	var gold_data: Variant = _json("gold_hook.json")
	var mole_data: Variant = _json("mole.json")
	check(gold_data is Dictionary, "gold hook content loads")
	check(mole_data is Dictionary, "mole content loads")
	if gold_data is Dictionary:
		_check_gold(gold_data, player)
	if mole_data is Dictionary:
		_check_mole(mole_data, player)
		_check_mole_stage_weights(mole_data, player)
	if failures.is_empty():
		print("arcade A fixture checks passed")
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


func _check_gold(data: Dictionary, player: Dictionary) -> void:
	var rules = GOLD_RULES.new()
	rules.create_session({
		"gameId":"gold_hook", "modeId":"arcade", "players":[player],
		"difficulty":"normal", "levelId":1, "content":data, "seed":1401,
	})
	check(str(rules.state.get("phase", "")) == "playing", "gold hook starts an arcade run")
	check((rules.state.get("objects", []) as Array).size() >= 14, "gold hook spawns a dense mine layer")
	check(int(rules.state.get("targetScore", 0)) >= 180, "gold hook starts with a round target")
	check(int(rules.state.get("hookLevel", 0)) == 1, "gold hook starts with an upgradeable hook")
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
	var broken: Dictionary = rules.snapshot()
	broken.objects = []
	check(not GOLD_RULES.new().restore(broken), "gold hook rejects an empty mine in an active round")
	_tick_seconds(rules, 45.0)
	check(str(rules.state.get("phase", "")) == "result", "gold hook finishes when a round target is missed")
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
	check(int(rules.config.get("columns", 0)) == 4 and int(rules.config.get("rows", 0)) == 4, "mole uses a 4x4 dynamic board")
	check((rules.state.get("holes", []) as Array).size() == 16, "mole creates sixteen dynamic holes")
	check(int(rules.state.get("waveTarget", 0)) >= 6, "mole starts with a wave target")
	check(int(rules.state.get("shields", 0)) >= 2, "mole starts with failure shields")
	_tick_seconds(rules, 0.65)
	var targets: Array = rules.state.get("active", [])
	check(not targets.is_empty(), "mole announces its first target before it emerges")
	if not targets.is_empty():
		var target: Dictionary = targets[0]
		var hole := int(target.get("hole", -1))
		check(str(target.get("phase", "")) == "warning", "mole first target starts in the warning phase")
		var early_hit: Dictionary = rules.hit_hole(hole)
		check(bool(early_hit.get("empty", false)) and int(rules.state.get("hits", 0)) == 0, "mole early tap does not count as a hit")
		var reveal_wait := float(target.get("activeAt", 0.0)) - float(rules.state.get("elapsed", 0.0)) + 0.06
		_tick_seconds(rules, reveal_wait)
		check(str(rules.active_for_hole(hole).get("phase", "")) == "active", "mole exposes the same target after the warning and emerging phases")
		var hit_result: Dictionary = rules.hit_hole(hole)
		check(bool(hit_result.get("ok", false)) and int(hit_result.get("points", 0)) > 0, "mole accepts a valid exposed target hit")
	check(int(rules.state.get("hits", 0)) == 1, "mole increases hit count once")
	check(float(rules.state.get("hammerCooldown", 0.0)) > 0.0, "mole hammer enters cooldown after a hit")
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
	var kinds := {}
	for raw in rules.state.get("active", []):
		if raw is Dictionary:
			kinds[str(raw.get("kind", ""))] = true
	check(kinds.has("normal") or kinds.has("golden") or kinds.has("time") or kinds.has("chain"), "mole spawns reward targets")
	var shields := int(rules.state.get("shields", 0))
	for _second in 120:
		if shields <= 0 or str(rules.state.get("phase", "")) != "playing":
			break
		_tick_seconds(rules, 1.0)
		shields = int(rules.state.get("shields", 0))
	check(str(rules.state.get("phase", "")) == "result", "mole ends when all shields are lost")
	var broken: Dictionary = rules.snapshot().duplicate(true)
	broken.holes = []
	check(not MOLE_RULES.new().restore(broken), "mole rejects a broken dynamic hole layout")


func _check_mole_stage_weights(data: Dictionary, player: Dictionary) -> void:
	var rules := MOLE_RULES.new()
	rules.create_session({
		"gameId": "mole", "modeId": "arcade", "players": [player],
		"difficulty": "normal", "content": data, "seed": 1503,
	})
	var stages: Array = data.get("stages", [])
	check(stages.size() == 3, "mole exposes three weighted stages")
	var samples := 1024
	for stage_index in stages.size():
		rules.state.wave = stage_index + 1
		var weights: Dictionary = stages[stage_index].get("weights", {})
		var total := 0.0
		for weight in weights.values():
			total += float(weight)
		check(total > 0.0, "mole stage %d has positive authored weights" % rules.state.wave)
		if total <= 0.0:
			continue
		var counts := {}
		for _sample in samples:
			var kind := rules._choose_kind()
			counts[kind] = int(counts.get(kind, 0)) + 1
		check(counts.size() == weights.size(), "mole stage %d spawns exactly its authored kinds" % rules.state.wave)
		for kind in weights:
			var observed := float(counts.get(kind, 0)) / samples
			var expected := float(weights[kind]) / total
			check(observed > 0.0 and absf(observed - expected) < 0.07, "mole stage %d honors the %s weight" % [rules.state.wave, kind])
	rules.state.wave = stages.size() + 1
	var bomb_count := 0
	for _sample in samples:
		if rules._choose_kind() == "bomb":
			bomb_count += 1
	check(bomb_count > 0 and absf(float(bomb_count) / samples - float(rules.config.bombChance)) < 0.05, "mole endless waves retain the configured bomb probability")


func _tick_seconds(rules, seconds: float) -> void:
	var remaining := maxf(0.0, seconds)
	var guard := 0
	while remaining > 0.0001 and guard < 24000 and str(rules.state.get("phase", "")) == "playing":
		var step := minf(0.05, remaining)
		rules.tick(step)
		remaining -= step
		guard += 1
