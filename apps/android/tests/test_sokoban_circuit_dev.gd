extends SceneTree

const PLAYER_A := {"id": "fixture-a", "name": "测试一号", "age": 8, "avatar": "🦊", "color": "#d56c29"}
const PLAYER_B := {"id": "fixture-b", "name": "测试二号", "age": 9, "avatar": "🐼", "color": "#2878c8"}

var failures: Array[String] = []


func _initialize() -> void:
	_check_sokoban()
	_check_circuit()
	if failures.is_empty():
		print("sokoban/circuit fixture checks passed")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _check_sokoban() -> void:
	var path := ProjectSettings.globalize_path("res://../../content-src/data/sokoban.json")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		failures.append("sokoban content could not be read")
		return
	var validation: Dictionary = SokobanRules.validate_catalog(parsed)
	if not bool(validation.get("ok", false)):
		failures.append("sokoban catalog: %s" % " | ".join(PackedStringArray(validation.get("issues", []))))
		return
	var levels: Array = parsed.get("levels", [])
	for index in levels.size():
		var level: Dictionary = levels[index]
		var coop := bool(level.get("coop", false))
		var mode := "classic" if coop else "adventure"
		var engine := SokobanRules.new()
		engine.create_session({
			"gameId": "sokoban",
			"modeId": mode,
			"players": [PLAYER_A, PLAYER_B] if coop else [PLAYER_A],
			"levelId": index + 1,
			"level": level,
			"seed": 100 + index,
		})
		if str(engine.state.get("phase", "")) != "playing":
			failures.append("sokoban %s did not start" % level.id)
			continue
		for raw_step in level.get("solution", []):
			var step: Dictionary
			if raw_step is Dictionary:
				step = raw_step
			else:
				step = {"direction": str(raw_step), "seat": engine.current_player_index()}
			var result: Dictionary = engine.handle_input({
				"type": "move",
				"direction": str(step.get("direction", "")),
				"seat": int(step.get("seat", engine.current_player_index())),
			})
			if not bool(result.get("ok", false)):
				failures.append("sokoban %s seed replay blocked: %s" % [level.id, result])
				break
		if str(engine.state.get("phase", "")) != "finished":
			failures.append("sokoban %s seed replay did not finish" % level.id)
		var restored := SokobanRules.new()
		if not restored.restore(engine.snapshot()):
			failures.append("sokoban %s snapshot did not restore" % level.id)
		if coop and not bool(level.get("workers", []) is Array and level.get("workers").size() == 2):
			failures.append("sokoban %s coop level lacks two workers" % level.id)


func _check_circuit() -> void:
	var path := ProjectSettings.globalize_path("res://../../content-src/data/circuit.json")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		failures.append("circuit content could not be read")
		return
	var validation: Dictionary = CircuitRules.validate_catalog(parsed)
	if not bool(validation.get("ok", false)):
		failures.append("circuit catalog: %s" % " | ".join(PackedStringArray(validation.get("issues", []))))
		return
	var levels: Array = parsed.get("levels", [])
	for index in levels.size():
		var level: Dictionary = levels[index]
		var mode := str(level.get("mode", "adventure"))
		var engine := CircuitRules.new()
		engine.create_session({
			"gameId": "circuit",
			"modeId": mode,
			"players": [PLAYER_A, PLAYER_B] if mode == "classic" else [PLAYER_A],
			"levelId": (index + 1) if mode == "adventure" else (index - 23),
			"level": level,
			"seed": 200 + index,
		})
		if str(engine.state.get("phase", "")) != "playing":
			failures.append("circuit %s did not start" % level.id)
			continue
		if index == 16:
			var hint := engine.hint()
			if not bool(hint.get("ok", false)) or not hint.get("region", {}) is Dictionary or hint.get("region", {}).is_empty():
				failures.append("circuit hint does not return a nearby region")
		for step_value in level.get("solution", []):
			var step: Dictionary = step_value
			var part_index := int(step.get("index", -1))
			if step.has("rotation"):
				var guard := 0
				while int(engine.piece_at(part_index).get("rotation", -1)) != int(step.rotation) and guard < 4:
					engine.rotate_part(part_index)
					guard += 1
			elif step.has("closed"):
				if bool(engine.piece_at(part_index).get("closed", false)) != bool(step.closed):
					engine.toggle_switch(part_index)
		if not engine.goals_completed():
			failures.append("circuit %s seed replay did not power all goals" % level.id)
		var restored := CircuitRules.new()
		if not restored.restore(engine.snapshot()):
			failures.append("circuit %s snapshot did not restore" % level.id)
		if str(level.get("band", "")) == "challenge" and not bool(level.get("solutionUnique", false)):
			failures.append("circuit challenge %s is not marked unique" % level.id)
