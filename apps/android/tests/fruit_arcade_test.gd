extends Node

const RULES := preload("res://src/games/fruit_rules.gd")
const PLAYER := {"id":"fruit-test","name":"小果农","avatar":"🦊","color":"#c25b42"}

var failures: Array[String] = []
var tuning: Dictionary = {}
var fruit_data: Dictionary = {}


func _ready() -> void:
	_load_sources()
	_test_difficulty_curve()
	for difficulty in ["easy", "normal", "challenge"]:
		_test_launch_geometry(difficulty)
		_test_mode_density(difficulty)
		_test_authored_practice(difficulty)
	_test_closing_rhythm()
	_test_snapshot_round_trip()
	if failures.is_empty():
		print("水果切切乐抛射、生成与难度回归通过。")
		get_tree().quit(0)
	else:
		for failure in failures:
			push_error(failure)
		get_tree().quit(1)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _load_sources() -> void:
	var root := ProjectSettings.globalize_path("res://")
	var tuning_path := root.path_join("../../content-src/data/tuning.json")
	var fruit_path := "res://content/fruit_slice.json"
	if FileAccess.file_exists(tuning_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(tuning_path))
		if parsed is Dictionary:
			tuning = parsed.get("games", {}).get("fruit_slice", {})
	if FileAccess.file_exists(fruit_path):
		var parsed_fruit: Variant = JSON.parse_string(FileAccess.get_file_as_string(fruit_path))
		if parsed_fruit is Dictionary:
			fruit_data = parsed_fruit
	check(not tuning.is_empty(), "fruit difficulty tuning loads from content source")
	check(fruit_data.get("fruits", []).size() == 12, "fruit palette still has twelve original fruits")


func _test_difficulty_curve() -> void:
	var easy := _config("easy", "challenge")
	var normal := _config("normal", "challenge")
	var challenge := _config("challenge", "challenge")
	check(float(easy.fruitRadius) > float(normal.fruitRadius) and float(normal.fruitRadius) > float(challenge.fruitRadius), "age difficulty visibly changes fruit size")
	check(float(easy.gravity) < float(normal.gravity) and float(normal.gravity) < float(challenge.gravity), "age difficulty changes launch speed and gravity")
	check(int(easy.maxFruits) < int(challenge.maxFruits), "age difficulty changes simultaneous fruit density")
	check(float(easy.bombChance) < float(challenge.bombChance), "age difficulty changes bomb ratio")
	check(float(easy.spawnDelay) > float(challenge.spawnDelay), "age difficulty changes refill cadence")


func _tuning_number(key: String, difficulty: String, fallback: float) -> float:
	var value: Variant = tuning.get(key, fallback)
	if value is Dictionary:
		value = value.get(difficulty, fallback)
	return float(value) if value is int or value is float else fallback


func _config(difficulty: String, mode: String) -> Dictionary:
	var practice := mode == "practice"
	return {
		"practiceWaves": 3,
		"practiceFruits": 24,
		"challengeSeconds": 60.0,
		"spawnDelay": _tuning_number("spawnDelay", difficulty, 1.0),
		"maxFruits": int(_tuning_number("practiceMaxFruits" if practice else "challengeMaxFruits", difficulty, 8.0)),
		"minActive": int(_tuning_number("practiceMinActive" if practice else "challengeMinActive", difficulty, 3.0)),
		"volleyMin": int(_tuning_number("practiceVolleyMin" if practice else "challengeVolleyMin", difficulty, 2.0)),
		"volleyMax": int(_tuning_number("practiceVolleyMax" if practice else "challengeVolleyMax", difficulty, 3.0)),
		"bombChance": 0.0 if practice else _tuning_number("bombChance", difficulty, 0.1),
		"bonusChance": _tuning_number("bonusChance", difficulty, 0.1),
		"comboWindow": _tuning_number("comboWindow", difficulty, 0.46),
		"fruitRadius": _tuning_number("fruitRadius", difficulty, 0.06),
		"gravity": _tuning_number("gravity", difficulty, 1.9),
		"targetTopMin": _tuning_number("targetTopMin", difficulty, 0.12),
		"targetTopMax": _tuning_number("targetTopMax", difficulty, 0.28),
		"cornerShare": _tuning_number("cornerShare", difficulty, 0.36),
		"challengeWaveSeconds": _tuning_number("challengeWaveSeconds", difficulty, 12.0),
		"closingSeconds": _tuning_number("closingSeconds", difficulty, 5.0),
		"bombPenalty": 5,
		"bonusPoints": 50,
		"bombRadius": 0.06,
		"bonusRadius": 0.058,
	}


func _session(difficulty: String, mode: String, legacy_practice: bool = false):
	var rules = RULES.new()
	rules.create_session({
		"gameId":"fruit_slice",
		"modeId":mode,
		"players":[PLAYER.duplicate(true)],
		"difficulty":difficulty,
		"seed":700 + difficulty.length() + mode.length(),
		"fruitData":fruit_data,
		"legacyMode":legacy_practice,
		"config":_config(difficulty, mode),
	})
	rules.handle_input({"type":"start"})
	return rules


func _test_launch_geometry(difficulty: String) -> void:
	var rules = _session(difficulty, "practice", true)
	var spawn_points := {}
	var min_y := 2.0
	var min_x := 2.0
	var max_x := -1.0
	for index in 32:
		rules.state.fruits = []
		rules.call("_spawn_one")
		var fruits: Array = rules.state.fruits
		if fruits.is_empty():
			continue
		var fruit: Dictionary = fruits[0]
		spawn_points[str(fruit.get("spawnPoint", ""))] = true
		min_y = minf(min_y, float(fruit.get("y", 1.0)))
		var y := float(fruit.get("y", 1.0))
		var x := float(fruit.get("x", 0.0))
		var vy := float(fruit.get("vy", 0.0))
		var gravity := float(fruit.get("gravity", 1.9))
		var vx := float(fruit.get("vx", 0.0))
		for _step in 240:
			x += vx / 120.0
			y += vy / 120.0
			vy += gravity / 120.0
			min_y = minf(min_y, y)
			min_x = minf(min_x, x)
			max_x = maxf(max_x, x)
	check(min_y < 0.34, "fruit %s launches reach the upper half (min y %.3f)" % [difficulty, min_y])
	check(min_x < 0.12 and max_x > 0.88, "fruit %s trajectories cross both lower corners" % difficulty)
	for point in ["left_corner", "right_corner", "bottom_left", "bottom_center", "bottom_right"]:
		check(bool(spawn_points.get(point, false)), "fruit %s launch pattern includes %s" % [difficulty, point])


func _test_mode_density(difficulty: String) -> void:
	var practice = _session(difficulty, "practice", true)
	var challenge = _session(difficulty, "challenge")
	var practice_config: Dictionary = practice.state.config
	var challenge_config: Dictionary = challenge.state.config
	check(int(challenge_config.maxFruits) > int(practice_config.maxFruits), "challenge has more simultaneous fruit than practice at %s" % difficulty)
	check(float(practice_config.bombChance) == 0.0, "practice never spawns bombs at %s" % difficulty)
	check(float(challenge_config.bombChance) > 0.0, "challenge enables bombs at %s" % difficulty)
	var active_floor := 0
	for _step in 360:
		practice.tick(1.0 / 120.0)
		active_floor = maxi(active_floor, (practice.state.fruits as Array).size())
	check(active_floor >= int(practice_config.minActive), "practice refills to its minimum active fruit target at %s" % difficulty)
	var radius_easy := float(_config(difficulty, "challenge").fruitRadius)
	check(radius_easy > 0.03, "fruit radius remains playable at %s" % difficulty)


func _test_authored_practice(difficulty: String) -> void:
	var rules = _session(difficulty, "practice")
	check(bool(rules.state.scripted) and rules.state.waves.size() == 12, "practice loads all twelve authored waves at %s" % difficulty)
	check(rules.state.fruits.size() == 1, "the first authored wave starts with one fruit at %s" % difficulty)
	for _step in 1200:
		rules.tick(1.0 / 120.0)
		if int(rules.state.wave) > 1:
			break
		for fruit in rules.state.fruits:
			if float(fruit.y) > 0.80:
				continue
			var point := {"x": float(fruit.x), "y": float(fruit.y)}
			rules.handle_input({"type": "slice", "from": point, "to": point, "tap": true})
	check(int(rules.state.sliced) == 4, "the authored tutorial asks for four cuts at %s" % difficulty)
	check(int(rules.state.completedWaves) == 1 and int(rules.state.wave) == 2, "the tutorial goal opens the second authored wave at %s" % difficulty)


func _test_closing_rhythm() -> void:
	var rules = _session("normal", "challenge")
	rules.state.config.bombChance = 1.0
	rules.state.remaining = float(rules.state.config.closingSeconds) - 0.1
	rules.tick(1.0 / 60.0)
	check(bool(rules.state.closing), "challenge enters a closing rhythm near the timer end")
	rules.state.fruits = []
	for index in 12:
		rules.call("_spawn_one")
		var fruits: Array = rules.state.fruits
		check(fruits.is_empty() or str(fruits.back().get("special", "")) != "bomb", "closing rhythm stops spawning bombs")
		rules.state.fruits = []
	check(rules.state.warnings.is_empty(), "closing rhythm stops scheduling bomb warnings")


func _test_snapshot_round_trip() -> void:
	var rules = _session("challenge", "challenge")
	for _step in 240:
		rules.tick(1.0 / 120.0)
	var restored = RULES.new()
	var snapshot: Dictionary = rules.snapshot()
	var restored_ok := restored.restore(snapshot)
	if not restored_ok:
		print("fruit restore config valid=", rules.call("_config_is_valid", snapshot.config))
		print("fruit restore fruits valid=", rules.call("_valid_fruits", snapshot.fruits, snapshot.palette, snapshot.modeId, snapshot.config))
		print("fruit restore rng value=", snapshot.get("rngState"), " type=", typeof(snapshot.get("rngState")), " valid=", str(snapshot.get("rngState")).is_valid_int())
		print("fruit restore snapshot=", snapshot)
	check(restored_ok, "fruit snapshot restores multi-point launch state")
	check(restored.state.get("launchIndex", -1) == rules.state.get("launchIndex", -2), "fruit restore keeps launch-point cycling")
