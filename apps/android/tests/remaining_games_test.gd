extends Node
const MAZE_RULES := preload("res://src/games/maze_rules.gd")
const SLIDE_RULES := preload("res://src/games/slide_puzzle_rules.gd")
const PIXEL_RULES := preload("res://src/games/pixel_art_rules.gd")
const PIPE_RULES := preload("res://src/games/pipe_rules.gd")
const ROBOT_RULES := preload("res://src/games/robot_rules.gd")
const SENTENCE_RULES := preload("res://src/games/sentence_rules.gd")
const QUIZ_RULES := preload("res://src/games/quiz_rules.gd")
const GROTTO_RULES := preload("res://src/games/elemental_grotto_rules.gd")

const PLAYER := {"id":"remaining-a","name":"小探险家","avatar":"🦊","color":"#4266a8"}

var failures: Array[String] = []


func _ready() -> void:
	_test_maze()
	_test_slide()
	_test_pixel()
	_test_pipes()
	_test_robot()
	_test_sentence()
	_test_quiz()
	_test_grotto_platforms()
	if failures.is_empty():
		print("剩余七款近期新游回归通过。")
		get_tree().quit(0)
	else:
		for failure in failures:
			push_error(failure)
		get_tree().quit(1)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _json(name: String) -> Variant:
	var path := "res://content/%s" % name
	if not FileAccess.file_exists(path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func _players(two: bool = false) -> Array:
	var result := [PLAYER.duplicate(true)]
	if two:
		result.append({"id":"remaining-b","name":"小搭档","avatar":"🐼","color":"#a35a2d"})
	return result


func _test_grotto_platforms() -> void:
	var data: Variant = _json("elemental_grotto.json")
	if not data is Dictionary:
		check(false, "elemental grotto content loads")
		return
	var rules = GROTTO_RULES.new()
	rules.create_session({
		"gameId": "elemental_grotto", "modeId": "classic", "players": _players(true),
		"difficulty": "normal", "content": data, "seed": 3101,
	})
	check(str(rules.state.get("phase", "")) == "playing", "elemental grotto starts its first room")
	for _step in 12:
		rules.tick(1.0 / 120.0)
	var actors: Array = rules.state.get("actors", [])
	if actors.size() != 2:
		check(false, "elemental grotto creates both elemental partners")
		return
	rules.state.active = 0
	rules.handle_input({"type": "axis", "player": 0, "axis": 1.0})
	for _step in 45:
		rules.tick(1.0 / 120.0)
	rules.handle_input({"type": "axis", "player": 0, "axis": 0.0})
	for _step in 6:
		rules.tick(1.0 / 120.0)
	actors = rules.state.get("actors", [])
	check(float(actors[0].get("x", 0.0)) > 0.14 and float(actors[0].get("x", 0.0)) < 0.30, "elemental partner moves under the raised one-way ledge")
	rules.handle_input({"type": "jump", "player": 0})
	var highest := 1.0
	var landed := false
	for step in 240:
		rules.tick(1.0 / 120.0)
		actors = rules.state.get("actors", [])
		highest = minf(highest, float(actors[0].get("y", 1.0)))
		if step > 20 and bool(actors[0].get("grounded", false)):
			landed = true
			break
	check(highest < 0.69, "one-way grotto ledge lets the child jump through from below")
	check(landed and absf(float(actors[0].get("y", 0.0)) - 0.69) < 0.015, "one-way grotto ledge catches the child on the way down")


func _test_maze() -> void:
	var data: Variant = _json("maze.json")
	if not data is Dictionary:
		check(false, "maze content loads")
		return
	var validation: Dictionary = MAZE_RULES.validate_catalog(data)
	check(bool(validation.get("ok", false)), "maze catalog validates 24 + 8 authored levels")
	var level: Dictionary = data.levels[0]
	var sim = MAZE_RULES.new()
	sim.create_session({
		"gameId":"maze","modeId":"adventure","players":_players(),
		"levelId":1,"level":level,"seed":1,
	})
	check(str(sim.state.phase) == "playing", "maze opens its first authored route")
	var restored = MAZE_RULES.new()
	var initial: Dictionary = sim.snapshot()
	var did_restore: bool = restored.restore(initial)
	check(did_restore, "maze snapshot restores after the continuous-input UI change")
	check(not initial.patrols.is_empty(), "maze tutorial route has its authored patrol")
	if not did_restore or initial.patrols.is_empty():
		return
	var original_patrol: Dictionary = initial.patrols[0]
	check(restored.state.patrols[0].position == original_patrol.position, "maze restore preserves the patrol position")
	sim.tick(0.15)
	for _frame in 3:
		restored.tick(0.05)
	check(sim.state.patrols[0].position != original_patrol.position, "maze patrol moves within its first path segment")
	check(restored.state.patrols == sim.state.patrols, "maze patrol advances deterministically across frame batches and snapshot restore")
	for _frame in 5:
		sim.tick(0.2)
	check(int(sim.state.patrols[0].index) == 1 and float(sim.state.patrols[0].position.x) > 2.3, "maze patrol smoothly turns back at the second waypoint")
	sim.handle_input({"type":"restart"})
	check(sim.state.patrols == initial.patrols and is_zero_approx(float(sim.state.elapsed)), "maze restart restores the authored patrol phase")
	sim.handle_input({"type":"direction","direction":"right"})
	sim.tick(0.2)
	var events: Array = sim.drain_events()
	check(events.any(func(event: Dictionary) -> bool: return str(event.get("type", "")) == "star"), "maze continuous movement exposes star pickup events to the game screen")
	check(sim.drain_events().is_empty(), "maze consumes movement events once")


func _test_slide() -> void:
	var data: Variant = _json("slide_puzzle.json")
	if not data is Dictionary:
		check(false, "slide puzzle content loads")
		return
	var validation: Dictionary = SLIDE_RULES.validate_catalog(data)
	check(bool(validation.get("ok", false)), "slide puzzle catalog validates every authored solution")
	var level: Dictionary = data.levels[0]
	var sim = SLIDE_RULES.new()
	sim.create_session({
		"gameId":"slide_puzzle","modeId":"adventure","players":_players(),
		"levelId":1,"level":level,"seed":2,
	})
	var solution := str(level.get("solution", ""))
	var size_value := int(level.get("size", 3))
	var steps := 0
	for index in solution.length():
		if str(sim.state.phase) == "finished":
			break
		var vector: Vector2i = {
			"u":Vector2i(0, -1), "d":Vector2i(0, 1),
			"l":Vector2i(-1, 0), "r":Vector2i(1, 0),
		}.get(solution.substr(index, 1), Vector2i.ZERO)
		var blank := int(sim.state.blank)
		var column := blank % size_value
		var target_column: int = column + vector.x
		if target_column < 0 or target_column >= size_value:
			continue
		var target: int = blank + vector.y * size_value + vector.x
		if target < 0 or target >= size_value * size_value:
			continue
		var result: Dictionary = sim.handle_input({"type":"move","index":target})
		check(bool(result.get("ok", false)), "slide puzzle accepts authored move")
		steps += 1
	check(steps > 0 and str(sim.state.phase) == "finished", "slide puzzle finishes its authored solution")
	check(SLIDE_RULES.new().restore(sim.snapshot()), "slide puzzle completed snapshot restores")


func _test_pixel() -> void:
	var data: Variant = _json("pixel_art.json")
	if not data is Dictionary:
		check(false, "pixel art content loads")
		return
	var validation: Dictionary = PIXEL_RULES.validate_catalog(data)
	check(bool(validation.get("ok", false)), "pixel art catalog validates 24 + 6 canvases")
	var level: Dictionary = data.levels[0]
	var sim = PIXEL_RULES.new()
	sim.create_session({
		"gameId":"pixel_art","modeId":"adventure","players":_players(),
		"levelId":1,"level":level,"seed":3,
	})
	var target: Array = sim.state.target
	for index in target.size():
		if str(sim.state.phase) == "finished":
			break
		var color := int(target[index])
		if color <= 0:
			continue
		sim.handle_input({"type":"select_color","color":color})
		sim.handle_input({"type":"paint","index":index})
	check(str(sim.state.phase) == "finished", "pixel art completes by painting authored color numbers")
	check(PIXEL_RULES.new().restore(sim.snapshot()), "pixel art snapshot restores after continuous brush changes")


func _test_pipes() -> void:
	var data: Variant = _json("pipes.json")
	if not data is Dictionary:
		check(false, "pipes content loads")
		return
	check(data.get("levels", []).size() == 36, "pipes keeps 36 garden levels")
	var completed := 0
	for level_index in data.levels.size():
		var level: Dictionary = data.levels[level_index]
		var sim = PIPE_RULES.new()
		sim.create_session({
			"gameId":"pipes","modeId":"adventure","players":_players(),
			"levelId":level_index + 1,"level":level,"seed":10 + level_index,
		})
		if str(sim.state.phase) == "empty":
			check(false, "pipes level %s opens" % (level_index + 1))
			continue
		for piece_index in sim.piece_count():
			var target_rotation := int(level.get("pieces", [])[piece_index].get("solutionRotation", 0))
			var guard := 0
			while int(sim.piece_at(piece_index).get("rotation", 0)) != target_rotation and guard < 4:
				if not bool(sim.rotate_piece(piece_index).get("ok", false)):
					break
				guard += 1
		if sim.goals_completed():
			completed += 1
	check(completed == 36, "pipes reaches every authored garden after rotating to solution orientation")


func _test_robot() -> void:
	var data: Variant = _json("robot.json")
	if not data is Dictionary:
		check(false, "robot content loads")
		return
	var validation: Dictionary = ROBOT_RULES.validate_catalog(data)
	check(bool(validation.get("ok", false)), "robot catalog validates 24 authored routes")
	var level: Dictionary = data.levels[0]
	var sim = ROBOT_RULES.new()
	sim.create_session({
		"gameId":"robot","modeId":"adventure","players":_players(),
		"levelId":1,"level":level,"seed":4,
	})
	check(str(sim.state.phase) == "program", "robot opens in program mode")
	var solution: Array = level.get("solution", [])
	if not solution.is_empty():
		var first := str(solution[0])
		if first in ["up","down","left","right"]:
			check(bool(sim.handle_input({"type":"add_command","command":first}).get("ok", false)), "robot accepts a route command")


func _test_sentence() -> void:
	var data: Variant = _json("sentence_train.json")
	if not data is Dictionary:
		check(false, "sentence train content loads")
		return
	var station: Dictionary = data.stations[0]
	check(data.stations.size() == 24, "sentence train keeps 24 stations")
	var sentence_total := 0
	for station_entry in data.stations:
		if station_entry is Dictionary and station_entry.get("sentences") is Array:
			sentence_total += station_entry.sentences.size()
	check(sentence_total == 120, "sentence train keeps 120 authored sentences")
	var sentence: Dictionary = station.sentences[0]
	var chunks: Array = sentence.chunks
	check(chunks.size() >= 2, "sentence train fixture has draggable chunks")
	var sim = SENTENCE_RULES.new()
	sim.create_session({
		"gameId":"sentence_train","modeId":"adventure","players":_players(),
		"levelId":1,"station":station,"seed":5,
	})
	var first_id := str(chunks[0].id)
	var second_id := str(chunks[1].id)
	check(bool(sim.handle_input({"type":"place_chunk_at","chunkId":first_id,"index":0}).get("ok", false)), "sentence train accepts a dragged tray card")
	check(bool(sim.handle_input({"type":"place_chunk_at","chunkId":second_id,"index":0}).get("ok", false)), "sentence train can insert a card before another carriage")
	check(str(sim.state.placedIds[0]) == second_id, "sentence train insertion respects the dropped position")
	check(bool(sim.handle_input({"type":"move_chunk_to","chunkId":second_id,"index":1}).get("ok", false)), "sentence train reorders an existing carriage")
	check(str(sim.state.placedIds[1]) == second_id, "sentence train keeps reordered carriage position")
	check(SENTENCE_RULES.new().restore(sim.snapshot()), "sentence train snapshot restores dragged order")


func _test_quiz() -> void:
	var data: Variant = _json("trivia.json")
	if not data is Array:
		check(false, "trivia content loads")
		return
	check(data.size() == 160, "trivia keeps 160 questions")
	for question_entry in data:
		check(
			question_entry is Dictionary
			and question_entry.get("options") is Array
			and question_entry.options.size() == 3
			and int(question_entry.get("answer", -1)) in [0, 1, 2]
			and str(question_entry.get("explanation", "")).strip_edges().length() > 0,
			"trivia question has three options, a valid answer and an explanation"
		)
	var pool: Array = []
	for question in data.slice(0, 3):
		if question is Dictionary:
			pool.append(question.duplicate(true))
	var sim = QUIZ_RULES.new()
	sim.create_session({
		"gameId":"trivia","modeId":"practice","players":_players(),
		"levelId":1,"pools":[pool],"recentIds":[[],],
		"rounds":3,"seed":6,
	})
	var question: Dictionary = sim.question()
	check(not question.is_empty() and question.options.size() == 3, "trivia presents one three-choice question")
	var selected := (int(question.answer) + 1) % 3
	var answered: Dictionary = sim.handle_input({"type":"answer","index":selected})
	check(bool(answered.get("ok", false)) and str(sim.state.phase) == "feedback", "trivia keeps the explanation phase until next")
	check(str(sim.state.answers[0].get("selected", -1)) == str(selected), "trivia persists the selected answer")
	check(not sim.question().is_empty(), "trivia question remains available during feedback")
