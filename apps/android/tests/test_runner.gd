extends Node

const BoardRulesResource = preload("res://src/games/board_rules.gd")
const QuizRulesResource = preload("res://src/games/quiz_rules.gd")
const MemoryRulesResource = preload("res://src/games/memory_rules.gd")
const StoryFixtures = preload("res://tests/story_fixtures.gd")
const GardenGuardFixture = preload("res://tests/garden_guard_fixture.gd")

var failures: Array[String] = []


func _ready() -> void:
	call_deferred("_run")


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
		push_error(message)


func all_scripts(path: String) -> Array[String]:
	var result: Array[String] = []
	var directory := DirAccess.open(path)
	if directory == null:
		return result
	for file_name in directory.get_files():
		if file_name.ends_with(".gd"):
			result.append(path.path_join(file_name))
	for directory_name in directory.get_directories():
		result.append_array(all_scripts(path.path_join(directory_name)))
	return result


func _run() -> void:
	var content = get_tree().root.get_node_or_null("/root/ContentDB")
	check(content != null, "ContentDB autoload is available")
	if content == null:
		get_tree().quit(1)
		return
	for script_path in all_scripts("res://src"):
		var script: GDScript = load(script_path)
		check(script != null and script.can_instantiate(), "%s parses and can be instantiated" % script_path)
	check(content.games.size() == 57, "catalog contains 57 entries including the ten new arcade games")
	check(int(content.content_version) == 33, "content package version is 33")
	var app_version_value: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://version.json"))
	check(
		app_version_value is Dictionary
		and int(app_version_value.get("versionCode", 0)) == 29
		and str(app_version_value.get("versionName", "")) == "4.2.0",
		"app version is 4.2.0 (29)"
	)
	check(content.tuning.get("games", {}).size() == content.games.size(), "tuning covers all catalog entries")
	for content_issue in content.content_issues():
		check(false, "content validation: %s" % str(content_issue))
	StoryFixtures.new().run(content, Callable(self, "check"))
	GardenGuardFixture.new().run(content, Callable(self, "check"))
	for icon_path in [
		"res://assets/branding/app-icon-192.png",
		"res://assets/branding/app-icon-512.png",
		"res://assets/branding/app-icon-1024.png",
		"res://assets/branding/app-icon-foreground-432.png",
		"res://assets/branding/app-icon-background-432.png",
	]:
		check(FileAccess.file_exists(icon_path), "%s is bundled" % icon_path)
	var runtime_quality := get_tree().root.get_node_or_null("/root/RuntimeQuality")
	check(runtime_quality != null and int(runtime_quality.target_fps) >= 60, "runtime quality targets high refresh")
	for game_id in content.game_map:
		check(not GameTuning.definition(str(game_id)).is_empty(), "%s has a tuning definition" % game_id)
	check(GameTuning.resolve("auto", []) == "normal", "automatic difficulty defaults to normal without player metadata")
	check(GameTuning.resolve("challenge", []) == "challenge", "an explicit difficulty override remains available")
	check(GameTuning.stars("math", "easy", 3, 6) == 1, "easy quiz star threshold is applied")
	check(GameTuning.stars("math", "normal", 8, 8) == 3, "perfect quiz earns three stars")
	check(content.workbook_questions.size() >= 100, "workbook bank is loaded")
	check(content.poems.size() >= 300, "poetry bank is loaded")
	for game_id in ["math", "pinyin", "patterns", "animals"]:
		check(content.quizzes.get(game_id, []).size() > 0, "%s questions are loaded" % game_id)
	check(content.trivia_questions.size() >= 160, "trivia bank contains at least 160 questions")
	for game_id in ["jungle", "gomoku", "memory", "math", "pinyin", "patterns", "animals", "workbook"]:
		check(content.chapters.get(game_id, []).size() > 0, "%s adventure levels are loaded" % game_id)
	for game_id in ["jungle", "gomoku"]:
		check(content.puzzles.get(game_id, []).size() > 0, "%s puzzle fixtures are loaded" % game_id)
	check(content.chess_puzzles().size() == 12, "chess has twelve fixed one-move puzzles")
	check(content.sudoku_puzzles().size() == 32, "sudoku has 32 fixed puzzles")
	check(content.military_formations().size() == 3, "military has three preset formations")
	check(content.military_puzzles().size() == 24, "military has 24 fixed endgame puzzles")
	check(content.tangram_levels_data().size() == 24, "tangram has 24 playable outlines")
	check(content.spot_scene_data().size() == 24, "spot-the-difference has 24 scenes")
	check(content.shop_items().size() == 16, "little shop has 16 products")
	check(content.shop_orders().size() == 24, "little shop has 24 orders")
	check(content.fruit_types().size() == 12, "fruit slice has 12 original fruit types")
	check(content.robot_levels().size() == 24, "robot has 24 playable routes")
	check(content.sentence_stations().size() == 24, "sentence train has 24 stations")
	check(content.pipe_levels().size() == 36, "pipes has 36 playable gardens")
	check(content.tank_levels().size() == 30, "tank has 30 fixed mazes")
	check(content.sokoban_levels().size() == 48, "sokoban has 48 warehouse levels")
	check(content.circuit_levels().size() == 32, "circuit workshop has 32 low-voltage circuits")
	check(content.bubble_levels().size() == 24, "bubble has 24 levels")
	check(content.rhythm_charts().size() == 24, "rhythm has 24 charts")
	check(content.garbage_levels().size() == 30, "garbage sorting has 30 levels")
	check(content.kitchen_levels().size() == 24, "little kitchen has 24 orders")
	check(content.maze_levels().size() == 32, "maze has 32 levels")
	check(content.slide_levels().size() == 32, "slide puzzle has 32 boards")
	check(content.pixel_art_pages().size() == 30, "pixel art has 30 pictures")
	check(content.pinball_tables().size() == 24, "pinball has 24 tables")
	check(content.breakout_levels().size() == 24, "breakout has 24 levels")
	check(content.air_hockey_arenas().size() == 21, "air hockey has 21 arenas")
	check(content.garden_guard_data.get("levels", []).size() == 12, "garden guard has twelve fixed peach-garden levels")
	var new_game_catalogs := {
		"elemental_grotto": [content.elemental_grotto_data, "levels", 6],
		"one_door": [content.one_door_data, "levels", 6],
		"egg_escape": [content.egg_escape_data, "levels", 6],
		"bumper_bay": [content.bumper_bay_data, "arenas", 3],
		"spin_dojo": [content.spin_dojo_data, "arenas", 3],
		"brawl_box": [content.brawl_box_data, "waves", 9],
		"reef_grow": [content.reef_grow_data, "stages", 6],
		"orbit_race": [content.orbit_race_data, "stages", 6],
		"cloud_slalom": [content.cloud_slalom_data, "stages", 6],
		"turkey_sprint": [content.turkey_sprint_data, "stages", 6],
	}
	for game_id in new_game_catalogs:
		var entry: Array = new_game_catalogs[game_id]
		var data: Dictionary = entry[0]
		var values: Variant = data.get(str(entry[1]), [])
		check(content.game_map.has(game_id), "%s is in the lobby catalog" % game_id)
		check(values is Array and values.size() >= int(entry[2]), "%s has a complete fixed catalog" % game_id)
	for cover_path in [
		"res://assets/covers/tangram.svg",
		"res://assets/covers/spot.svg",
		"res://assets/covers/shop.svg",
		"res://assets/covers/fruit_slice.svg",
		"res://assets/covers/robot.svg",
		"res://assets/covers/sentence_train.svg",
		"res://assets/covers/pipes.svg",
		"res://assets/covers/tank.svg",
		"res://assets/covers/sokoban.svg",
		"res://assets/covers/circuit.svg",
		"res://assets/covers/bubble.svg",
		"res://assets/covers/rhythm.svg",
		"res://assets/covers/garbage_sort.svg",
		"res://assets/covers/kitchen.svg",
		"res://assets/covers/maze.svg",
		"res://assets/covers/slide_puzzle.svg",
		"res://assets/covers/pixel_art.svg",
		"res://assets/covers/pinball.svg",
		"res://assets/covers/breakout.svg",
		"res://assets/covers/air_hockey.svg",
		"res://assets/covers/garden_guard.svg",
		"res://assets/covers/elemental_grotto.svg",
		"res://assets/covers/one_door.svg",
		"res://assets/covers/egg_escape.svg",
		"res://assets/covers/bumper_bay.svg",
		"res://assets/covers/spin_dojo.svg",
		"res://assets/covers/brawl_box.svg",
		"res://assets/covers/reef_grow.svg",
		"res://assets/covers/orbit_race.svg",
		"res://assets/covers/cloud_slalom.svg",
		"res://assets/covers/turkey_sprint.svg",
	]:
		check(FileAccess.file_exists(cover_path), "%s is bundled" % cover_path)
	check(content.search_games("拼图").has("tangram"), "lobby search finds tangram by Chinese alias")
	check(content.search_games("水果").has("fruit_slice"), "lobby search finds fruit slice by category alias")
	check(content.search_games("数学").has("math") and content.search_games("数学").has("workbook"), "lobby search matches multiple math games")
	check(content.search_games("tangram").has("tangram"), "lobby search accepts English game ids")
	check(content.search_games("编程").has("robot"), "lobby search finds the robot by learning goal")
	check(content.search_games("组句").has("sentence_train"), "lobby search finds sentence train by alias")
	check(content.search_games("水管").has("pipes"), "lobby search finds pipes by alias")
	check(content.search_games("坦克大战").has("tank"), "lobby search finds tank by alias")
	check(content.search_games("推箱子").has("sokoban"), "lobby search finds sokoban by alias")
	check(content.search_games("灯泡").has("circuit"), "lobby search finds circuit by alias")
	check(content.search_games("弹珠").has("pinball"), "lobby search finds pinball by alias")
	check(content.search_games("打砖块").has("breakout"), "lobby search finds breakout by alias")
	check(content.search_games("冰球").has("air_hockey"), "lobby search finds air hockey by alias")
	check(content.search_games("节奏").has("rhythm"), "lobby search finds rhythm by alias")
	check(content.search_games("垃圾分类").has("garbage_sort"), "lobby search finds garbage sorting by alias")
	check(content.search_games("厨房").has("kitchen"), "lobby search finds kitchen by alias")
	check(content.search_games("华容道").has("maze") or content.search_games("华容道").has("slide_puzzle"), "lobby search finds maze and sliding puzzle aliases")
	check(content.search_games("像素画").has("pixel_art"), "lobby search finds pixel art by alias")
	check(content.search_games("泡泡").has("bubble"), "lobby search finds bubble by alias")
	check(content.search_games("冰火").has("elemental_grotto"), "lobby search finds elemental grotto")
	check(content.search_games("碰碰车").has("bumper_bay"), "lobby search finds bumper bay")
	check(content.search_games("吃小鱼").has("reef_grow"), "lobby search finds reef growth")
	check(content.search_games("旋转忍者").has("spin_dojo"), "lobby search finds spinning dojo")
	check(content.search_games("双人赛车").has("orbit_race"), "lobby search finds orbit race")
	check(content.search_games("一道门").has("one_door"), "lobby search finds one-door rooms")
	check(content.search_games("小人战斗").has("brawl_box"), "lobby search finds box brawler")
	check(content.search_games("飞机障碍").has("cloud_slalom"), "lobby search finds cloud slalom")
	check(content.search_games("火鸡").has("turkey_sprint"), "lobby search finds turkey sprint")
	check(content.search_games("圆蛋").has("egg_escape"), "lobby search finds egg escape")
	check(content.search_games("完全不存在的小游戏").is_empty(), "lobby search returns an empty result for an unknown query")
	for quiz_game_id in ["math", "pinyin", "patterns", "animals"]:
		var rounds_needed := int(GameTuning.value(quiz_game_id, "normal", "rounds", 10))
		check(content.quizzes.get(quiz_game_id, []).size() >= rounds_needed, "%s has a full standard-difficulty pool" % quiz_game_id)
	check(content.trivia_questions.size() >= int(GameTuning.value("trivia", "normal", "rounds", 10)), "trivia has a full standard-difficulty pool")

	var fake_player = {
		"id": "seat_1",
		"seat": 0,
		"name": "玩家一",
		"avatar": "circle",
		"color": "#d56c29",
	}
	var fake_player_two: Dictionary = fake_player.duplicate(true)
	fake_player_two.id = "seat_2"
	fake_player_two.seat = 1
	fake_player_two.name = "玩家二"
	fake_player_two.avatar = "diamond"
	fake_player_two.color = "#2878c8"
	var new_rule_specs := [
		{"id": "elemental_grotto", "mode": "classic", "rules": "res://src/games/elemental_grotto_rules.gd", "data": content.elemental_grotto_data, "players": [fake_player, fake_player_two]},
		{"id": "one_door", "mode": "classic", "rules": "res://src/games/one_door_rules.gd", "data": content.one_door_data, "players": [fake_player, fake_player_two]},
		{"id": "egg_escape", "mode": "arcade", "rules": "res://src/games/egg_escape_rules.gd", "data": content.egg_escape_data, "players": [fake_player]},
		{"id": "bumper_bay", "mode": "classic", "rules": "res://src/games/bumper_bay_rules.gd", "data": content.bumper_bay_data, "players": [fake_player, fake_player_two]},
		{"id": "spin_dojo", "mode": "classic", "rules": "res://src/games/spin_dojo_rules.gd", "data": content.spin_dojo_data, "players": [fake_player, fake_player_two]},
		{"id": "brawl_box", "mode": "classic", "rules": "res://src/games/brawl_box_rules.gd", "data": content.brawl_box_data, "players": [fake_player, fake_player_two]},
		{"id": "reef_grow", "mode": "classic", "rules": "res://src/games/reef_grow_rules.gd", "data": content.reef_grow_data, "players": [fake_player, fake_player_two]},
		{"id": "orbit_race", "mode": "classic", "rules": "res://src/games/orbit_race_rules.gd", "data": content.orbit_race_data, "players": [fake_player, fake_player_two]},
		{"id": "cloud_slalom", "mode": "arcade", "rules": "res://src/games/cloud_slalom_rules.gd", "data": content.cloud_slalom_data, "players": [fake_player]},
		{"id": "turkey_sprint", "mode": "arcade", "rules": "res://src/games/turkey_sprint_rules.gd", "data": content.turkey_sprint_data, "players": [fake_player]},
	]
	for spec in new_rule_specs:
		var script: GDScript = load(str(spec.rules))
		check(script != null and script.can_instantiate(), "%s rules script loads" % str(spec.id))
		if script == null:
			continue
		var rules = script.new()
		var created: Dictionary = rules.create_session({
			"gameId": str(spec.id),
			"modeId": str(spec.mode),
			"players": spec.players.duplicate(true),
			"seed": 8400 + new_rule_specs.find(spec),
			"content": spec.data.duplicate(true),
		})
		check(not created.is_empty() and str(created.get("phase", "")) != "empty", "%s starts a playable session" % str(spec.id))
		var snapshot_value: Dictionary = rules.snapshot()
		var restored_rules = script.new()
		check(restored_rules.restore(snapshot_value), "%s session snapshot restores" % str(spec.id))
	var board_rules = BoardRulesResource.new()
	var jungle_levels: Array = content.puzzles.get("jungle", [])
	var jungle_puzzle: Dictionary = jungle_levels[0]
	var jungle_state: Dictionary = board_rules.create_session({
		"gameId": "jungle",
		"modeId": "puzzle",
		"players": [fake_player],
		"seed": 42,
		"puzzle": jungle_puzzle,
	})
	var selected: Dictionary = board_rules.handle_input({"type":"select","to":24})
	check(bool(selected.ok), "jungle piece can be selected")
	var captured: Dictionary = board_rules.handle_input({"type":"move","to":25})
	check(bool(captured.ok) and jungle_state.phase == "finished", "jungle mouse catches elephant in a puzzle")
	var restored_jungle = BoardRulesResource.new()
	check(restored_jungle.restore(board_rules.snapshot()), "jungle snapshot restores")
	check(str(restored_jungle.state.modeId) == "puzzle", "jungle snapshot preserves the mode")

	var gomoku_levels: Array = content.puzzles.get("gomoku", [])
	var gomoku_puzzle: Dictionary = gomoku_levels[0]
	var gomoku_rules = BoardRulesResource.new()
	var gomoku_state: Dictionary = gomoku_rules.create_session({
		"gameId": "gomoku",
		"modeId": "puzzle",
		"players": [fake_player, fake_player_two],
		"seed": 43,
		"puzzle": gomoku_puzzle,
	})
	var gomoku_move: Dictionary = gomoku_rules.handle_input({"type":"move","to":gomoku_puzzle.line[0].to})
	check(bool(gomoku_move.ok) and gomoku_state.phase == "finished", "gomoku puzzle completes at the prepared line")
	check(gomoku_state.winningLine.size() >= 5, "gomoku puzzle exposes a winning line")

	var chess_puzzle: Dictionary = content.chess_puzzles()[0]
	var chess_rules = ChessRules.new()
	var chess_state: Dictionary = chess_rules.create_session({
		"gameId": "chess",
		"modeId": "puzzle",
		"players": [fake_player],
		"seed": 46,
		"puzzle": chess_puzzle,
	})
	var chess_line: Dictionary = chess_puzzle.line[0]
	check(bool(chess_rules.handle_input({"type":"select","position":int(chess_line.from)}).ok), "chess puzzle piece can be selected")
	check(bool(chess_rules.handle_input({"type":"move","to":int(chess_line.to)}).ok) and chess_state.phase == "finished", "chess puzzle completes a one-move capture")
	check(int(chess_state.winner) == 0, "chess puzzle awards the attacking player")
	var chess_classic = ChessRules.new()
	var chess_classic_state: Dictionary = chess_classic.create_session({
		"gameId": "chess",
		"modeId": "classic",
		"players": [fake_player, fake_player_two],
		"seed": 48,
	})
	check(chess_classic_state.phase == "playing" and chess_classic_state.pieces.size() == 32, "chess classic starts with 32 pieces")
	for side in 2:
		var faction: Array = chess_classic_state.pieces.filter(func(piece): return int(piece.side) == side)
		var soldiers: Array = faction.filter(func(piece): return str(piece.kind) == "soldier")
		check(faction.size() == 16 and soldiers.size() == 5, "chess side %s starts with sixteen pieces and five soldiers" % side)
		for soldier in soldiers:
			check(chess_classic.piece_name(soldier) == ("兵" if side == 0 else "卒"), "soldier names follow their faction")
	for cannon_position in [19, 25, 64, 70]:
		check(str(chess_classic.piece_at(cannon_position).get("kind", "")) == "cannon", "chess cannon starts on its standard position %s" % cannon_position)
	var restored_chess = ChessRules.new()
	check(restored_chess.restore(chess_classic.snapshot()), "chess snapshot restores")
	var chess_before_query: Dictionary = chess_classic.snapshot()
	var cannon_targets: Array = chess_classic.legal_targets(64)
	check(chess_classic.state == chess_before_query, "querying legal targets does not mutate the chess session")
	check(1 in cannon_targets, "red cannon can capture the black horse over one screen")
	check(bool(chess_classic.handle_input({"type":"select", "position":64}).ok), "red cannon can be selected")
	check(bool(chess_classic.handle_input({"type":"move", "to":1}).ok), "red cannon captures the black horse")
	check(int(chess_classic.piece_at(1).get("side", -1)) == 0, "capturing piece remains red across the board")
	var chess_after_capture: Dictionary = chess_classic.snapshot()
	var restored_capture = ChessRules.new()
	check(restored_capture.restore(chess_after_capture), "chess capture snapshot restores")
	check(restored_capture.state.pieces == chess_after_capture.pieces, "restoring a capture does not revive captured pieces")
	restored_capture.legal_targets(0)
	check(restored_capture.state.pieces == chess_after_capture.pieces, "querying a reply does not revive captured pieces")
	check(restored_capture.undo_last_move(), "a restored capture can be undone")
	check(restored_capture.state.pieces == chess_before_query.pieces, "undo restores the exact captured piece and initial board")

	var sudoku_puzzle: Dictionary = content.sudoku_puzzles()[0]
	var sudoku_rules = SudokuRules.new()
	var sudoku_state: Dictionary = sudoku_rules.create_session({
		"gameId": "sudoku",
		"modeId": "classic",
		"players": [fake_player],
		"seed": 49,
		"puzzle": sudoku_puzzle,
	})
	check(int(sudoku_rules.size()) == 4, "mini sudoku uses a 4x4 grid")
	check(bool(sudoku_rules.is_given(0)), "sudoku givens are protected")
	var first_empty := -1
	for index in str(sudoku_state.values).length():
		if str(sudoku_state.values)[index] == "0":
			first_empty = index
			break
	sudoku_state.selected = first_empty
	var sudoku_value := int(str(sudoku_state.solution)[first_empty])
	check(bool(sudoku_rules.set_number(sudoku_value).ok), "sudoku accepts a correct number")
	var restored_sudoku = SudokuRules.new()
	check(restored_sudoku.restore(sudoku_rules.snapshot()), "sudoku snapshot restores")

	var military_puzzle: Dictionary = content.military_puzzles()[0]
	var military_rules = MilitaryRules.new()
	var military_state: Dictionary = military_rules.create_session({
		"gameId": "military",
		"modeId": "puzzle",
		"players": [fake_player],
		"seed": 44,
		"puzzle": military_puzzle,
	})
	var military_from := int(military_puzzle.pieces[0].position)
	var military_flag := int(military_puzzle.pieces[1].position)
	check(bool(military_rules.handle_input({"type":"select","position":military_from}).ok), "military puzzle piece can be selected")
	check(bool(military_rules.handle_input({"type":"move","to":military_flag}).ok) and military_state.phase == "finished", "military puzzle captures the flag")
	check(int(military_state.winner) == 0, "military puzzle awards the attacking player")

	var military_classic = MilitaryRules.new()
	var military_classic_state: Dictionary = military_classic.create_session({
		"gameId": "military",
		"modeId": "classic",
		"players": [fake_player, fake_player_two],
		"seed": 47,
	})
	check(military_classic_state.phase == "playing" and military_classic_state.pieces.size() == 50, "military classic starts immediately with both formations")
	check(bool(military_classic_state.revealAll), "military classic reveals both sides from the start")
	check(not bool(military_classic_state.needsHandoff), "military classic skips the device handoff")
	var military_snapshot: Dictionary = military_classic.snapshot()
	var restored_military = MilitaryRules.new()
	check(restored_military.restore(military_snapshot), "military snapshot restores")
	var legacy_military = MilitaryRules.new()
	var legacy_save: Dictionary = military_snapshot.duplicate(true)
	legacy_save.militaryVersion = 2
	legacy_save.revealAll = false
	legacy_save.needsHandoff = true
	check(legacy_military.restore(legacy_save), "military v2 snapshot migrates")
	check(bool(legacy_military.state.revealAll) and not bool(legacy_military.state.needsHandoff), "military v2 hidden snapshot opens up")
	var old_military = MilitaryRules.new()
	var old_save: Dictionary = military_snapshot.duplicate(true)
	old_save.erase("militaryVersion")
	check(not old_military.restore(old_save), "legacy flipping chess snapshot is rejected safely")

	var quiz = QuizRulesResource.new()
	var quiz_pool: Array = content.quizzes.get("math", []).slice(0, 2)
	var quiz_state: Dictionary = quiz.create_session({
		"gameId": "math",
		"modeId": "adventure",
		"players": [fake_player],
		"seed": 45,
		"pools": [quiz_pool],
		"rounds": 2,
	})
	var question: Dictionary = quiz.question()
	var answer: Dictionary = quiz.handle_input({"type":"answer","index":int(question.answer)})
	check(bool(answer.ok) and quiz_state.phase == "feedback", "quiz keeps the explanation after answering")
	check(question.get("explanation", "") != "", "quiz feedback has an explanation")
	check(bool(quiz.handle_input({"type":"next"}).ok), "quiz advances only after the next action")

	var memory = MemoryRulesResource.new()
	var memory_cards: Array = content.memory_cards().slice(0, 2)
	var memory_state: Dictionary = memory.create_session({
		"gameId": "memory",
		"modeId": "adventure",
		"players": [fake_player],
		"seed": 46,
		"cards": memory_cards,
		"pairs": 2,
	})
	var first_index := 0
	var second_index := 1
	for index in memory_state.deck.size():
		for other in range(index + 1, memory_state.deck.size()):
			if str(memory_state.deck[index]) == str(memory_state.deck[other]):
				first_index = index
				second_index = other
	var first_flip: Dictionary = memory.handle_input({"type":"flip","index":first_index})
	var second_flip: Dictionary = memory.handle_input({"type":"flip","index":second_index})
	check(bool(first_flip.ok) and bool(second_flip.ok) and bool(memory_state.pending), "memory waits for a pair before advancing")
	memory.tick(1.0)
	check(memory_state.matched.size() == 2, "memory resolves a matching pair")
	check(int(memory_state.get("attempts", [])[0]) == 1, "memory records the current player's attempt")
	var memory_two = MemoryRulesResource.new()
	var memory_two_state: Dictionary = memory_two.create_session({
		"gameId": "memory",
		"modeId": "classic",
		"players": [fake_player, fake_player_two],
		"seed": 48,
		"cards": content.memory_cards().slice(0, 4),
		"pairs": 4,
	})
	var match_a := -1
	var match_b := -1
	for index in memory_two_state.deck.size():
		for other in range(index + 1, memory_two_state.deck.size()):
			if str(memory_two_state.deck[index]) == str(memory_two_state.deck[other]):
				match_a = index
				match_b = other
				break
		if match_a >= 0:
			break
	memory_two.handle_input({"type":"flip","index":match_a})
	memory_two.handle_input({"type":"flip","index":match_b})
	memory_two.tick(1.0)
	check(int(memory_two_state.currentPlayer) == 0, "memory match keeps the current player's turn")
	var mismatch_a := -1
	var mismatch_b := -1
	for index in memory_two_state.deck.size():
		if index in memory_two_state.matched:
			continue
		for other in range(index + 1, memory_two_state.deck.size()):
			if other in memory_two_state.matched:
				continue
			if str(memory_two_state.deck[index]) != str(memory_two_state.deck[other]):
				mismatch_a = index
				mismatch_b = other
				break
		if mismatch_a >= 0:
			break
	memory_two.handle_input({"type":"flip","index":mismatch_a})
	memory_two.handle_input({"type":"flip","index":mismatch_b})
	memory_two.tick(1.0)
	memory_two.tick(1.0)
	check(int(memory_two_state.currentPlayer) == 1, "memory mismatch passes the turn")
	var poetry_screen = load("res://src/games/poetry_game.gd").new()
	var poetry_poem: Dictionary = content.poems[0]
	var poetry_snapshot := {
		"schemaVersion": 1,
		"player": fake_player,
		"currentPoemId": str(poetry_poem.id),
		"mode": "draw",
		"knownIds": [],
		"reviewIds": [],
		"usedIds": [str(poetry_poem.id)],
		"poemScrolls": {
			str(poetry_poem.id): {"line": 5, "ratio": 0.5},
			"missing-poem": {"line": 99, "ratio": 2.0},
		},
	}
	check(poetry_screen._restore_snapshot(poetry_snapshot, str(fake_player.id)), "poetry snapshot with semantic scroll anchor restores")
	check(int(poetry_screen.poem_scrolls.get(str(poetry_poem.id), {}).get("line", -1)) == 5, "poetry keeps the first visible line anchor")
	check(not poetry_screen.poem_scrolls.has("missing-poem"), "poetry drops scroll anchors for unknown poems")
	check(poetry_screen._new_attempt_id() != poetry_screen._new_attempt_id(), "poetry attempt ids are unique across draws")
	poetry_screen.free()

	_check_refactor_rules(content, fake_player, fake_player_two)
	_check_new_games(content, fake_player, fake_player_two)
	_check_action_games(content, fake_player, fake_player_two)
	_check_arcade_catalog(content)

	var save_store := get_tree().root.get_node_or_null("/root/SaveStore")
	check(save_store != null, "SaveStore autoload is available")
	_check_start_options_and_seats(save_store)
	_check_shared_ui_structure(content)
	if save_store != null:
		save_store.data.difficulty.erase("test-default")
		check(save_store.difficulty("test-default") == "normal", "difficulty defaults to normal without a saved override")
		check(save_store.difficulty("test-default", "ignored-seat") == "normal", "seat identifiers do not change the default difficulty")
		check(save_store.level_unlocked("seat_1", "math", 24, "adventure"), "fixed levels are directly accessible")

	var isolated := OS.get_environment("KIDS_PLAYGROUND_SAVE_PATH").begins_with("user://")
	check(isolated, "save tests run against an isolated save path")
	if isolated and save_store != null:
		_check_refactor_saves(save_store)
	_check_content_gzip_roundtrip()

	if failures.is_empty():
		print("Native content, board, quiz and memory checks passed.")
		get_tree().quit(0)
	else:
		print("Native checks failed: %d" % failures.size())
		get_tree().quit(1)


func _check_content_gzip_roundtrip() -> void:
	var source_path := "user://content-gzip-source.txt"
	var gzip_path := "user://content-gzip-test.gz"
	var restored_path := "user://content-gzip-restored.txt"
	var payload := "童心游乐场内容包压缩校验\n".repeat(2048)
	var source := FileAccess.open(source_path, FileAccess.WRITE)
	if source == null:
		check(false, "gzip fixture source can be created")
		return
	source.store_string(payload)
	source.close()
	var compressed := FileAccess.open_compressed(gzip_path, FileAccess.WRITE, FileAccess.COMPRESSION_GZIP)
	if compressed == null:
		check(false, "gzip fixture can be compressed")
		return
	compressed.store_string(payload)
	compressed.close()
	var update_service := get_tree().root.get_node_or_null("/root/UpdateService")
	check(update_service != null and bool(update_service.call("_decompress_gzip", gzip_path, restored_path)), "gzip content helper decompresses a package")
	var restored := FileAccess.get_file_as_string(restored_path)
	check(restored == payload, "gzip content helper preserves package bytes")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(source_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(gzip_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(restored_path))


func _check_start_options_and_seats(save_store: Node) -> void:
	var main_script: GDScript = load("res://src/main.gd")
	check(main_script != null and main_script.can_instantiate(), "main lobby script can instantiate for start-option checks")
	if main_script == null or not main_script.can_instantiate():
		return
	var lobby: Control = main_script.new()
	var all_start_options_valid := true
	for game_id in ContentDB.game_map:
		var game_options: Array = lobby.call("_start_options", str(game_id))
		if game_options.is_empty():
			all_start_options_valid = false
			break
		var option_keys := {}
		for option in game_options:
			var option_key := "%s:%s" % [str(option.get("modeId", "")), int(option.get("playerCount", 0))]
			if option_keys.has(option_key) or option.has("profileId") or option.has("age"):
				all_start_options_valid = false
				break
			option_keys[option_key] = true
		if not all_start_options_valid:
			break
	check(all_start_options_valid, "all 57 games expose unique profile-free single or duo start options")
	var workbook_options: Array = lobby.call("_start_options", "workbook")
	var workbook_classic: Array = workbook_options.filter(func(option): return str(option.modeId) == "classic")
	check(workbook_classic.size() == 2, "workbook classic expands to separate solo and duo starts")
	if workbook_classic.size() == 2:
		var workbook_counts: Array = workbook_classic.map(func(option): return int(option.playerCount))
		workbook_counts.sort()
		check(
			workbook_counts == [1, 2],
			"workbook start options expose player counts one and two"
		)
		check(
			workbook_classic.all(func(option): return str(option.modeId) == "classic"),
			"both workbook starts retain the classic mode id"
		)
		check(
			workbook_options.all(func(option): return not option.has("profileId") and not option.has("age")),
			"start options contain seats and modes without profile or age fields"
		)
	var poetry_options: Array = lobby.call("_start_options", "poetry")
	check(poetry_options.size() == 1, "a single legal start remains a direct one-option launch")
	var fruit_options: Array = lobby.call("_start_options", "fruit_slice")
	check(fruit_options.size() == 2, "single-player multi-mode games expose every mode")
	check(
		fruit_options.all(func(option): return int(option.playerCount) == 1),
		"fruit-slice mode options remain solo starts"
	)
	var two_players: Array = lobby.call("_synthetic_players", 2)
	check(two_players.size() == 2, "two synthetic seats are created for a duo start")
	if two_players.size() == 2:
		check(str(two_players[0].id) == "seat_1" and int(two_players[0].seat) == 0, "player one uses the fixed first seat")
		check(str(two_players[1].id) == "seat_2" and int(two_players[1].seat) == 1, "player two uses the fixed second seat")
		check(str(two_players[0].name) == "玩家一" and str(two_players[1].name) == "玩家二", "synthetic seats use non-personal player labels")
		check(str(two_players[0].avatar) == "circle" and str(two_players[1].avatar) == "diamond", "synthetic seats use fixed generic symbols")
		if save_store != null:
			save_store.begin_session("math", "classic", ["seat_1", "seat_2"])
			check(save_store.primary_id("math") == "seat_1", "save context records the synthetic seat without a profile")
			save_store.end_session("math")
	lobby.free()


func _check_shared_ui_structure(content: Node) -> void:
	var seats: Array = [
		{"id": "ui-seat-1", "name": "玩家一", "color": "#d56c29", "avatar": "circle"},
		{"id": "ui-seat-2", "name": "玩家二", "color": "#2878c8", "avatar": "diamond"},
	]
	var screen := NativeGameScreen.new()
	screen.setup(
		{
			"id": "math",
			"title": "口算碰碰船",
			"accent": "#2878c8",
			"soft": "#dcecff",
			"modeId": "classic",
			"difficultyPreference": "normal",
		},
		seats
	)
	get_tree().root.add_child(screen)
	screen.build_shell()
	var stage_content := Control.new()
	stage_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	screen.set_content(stage_content)
	screen.set_stage_status("玩家一 · 答对 2 题")
	var tools := HBoxContainer.new()
	tools.add_child(PlaygroundUI.button("提示", screen.accent, Callable(), "soft"))
	screen.set_game_tools(tools)
	check(screen.content_root.get_child_count() == 1 and screen.content_root.get_child(0) == stage_content, "game content uses the shared stage")
	check(screen.stage_status.visible and screen.stage_status_label.text.contains("玩家一"), "game facts appear in the compact stage status")
	check(screen.tools_dock.visible and screen.tools_root.get_child_count() == 1, "game tools use the shared bottom dock")
	check(not screen.is_input_blocked(), "shared game stage starts unblocked")
	get_tree().root.remove_child(screen)
	screen.free()


func _check_refactor_rules(content: Node, player_one: Dictionary, player_two: Dictionary) -> void:
	var recent_pool: Array = content.quizzes.get("math", []).slice(0, 12)
	var recent_ids: Array = recent_pool.slice(0, 10).map(func(item): return str(item.id))
	var recent_rules = QuizRulesResource.new()
	var recent_state: Dictionary = recent_rules.create_session({
		"gameId": "math",
		"modeId": "adventure",
		"players": [player_one],
		"seed": 71,
		"pools": [recent_pool],
		"recentIds": [recent_ids],
		"rounds": 6,
	})
	var fresh_in_queue := 0
	for queued_question in recent_state.queues[0]:
		if not (str(queued_question.id) in recent_ids):
			fresh_in_queue += 1
	check(fresh_in_queue == 2, "quiz uses every unseen question before recycling recent ones")

	var military_puzzle_rules = MilitaryRules.new()
	var military_puzzle_state: Dictionary = military_puzzle_rules.create_session({
		"gameId": "military",
		"modeId": "puzzle",
		"players": [player_one],
		"seed": 72,
		"puzzle": content.military_puzzles()[0],
		"hintsMax": 2,
		"undosMax": 3,
	})
	var military_start := int(military_puzzle_state.pieces[0].position)
	var military_goal := int(military_puzzle_state.pieces[1].position)
	var military_targets: Array = military_puzzle_rules.legal_targets(military_start)
	var military_wrong := -1
	for military_target in military_targets:
		if int(military_target) != military_goal:
			military_wrong = int(military_target)
			break
	check(military_wrong >= 0, "military puzzle exposes a non-winning legal move")
	check(bool(military_puzzle_rules.handle_input({"type":"select","position":military_start}).ok), "military puzzle piece can be selected")
	if military_wrong >= 0:
		check(bool(military_puzzle_rules.handle_input({"type":"move","to":military_wrong}).ok), "military puzzle accepts a wrong legal move without freezing")
		check(str(military_puzzle_state.phase) == "playing" and int(military_puzzle_state.winner) != 1, "military wrong move cannot award the opponent")
		check(bool(military_puzzle_state.get("puzzleMiss", false)), "military wrong move is reported as a retry")
		check(military_puzzle_rules.undo_last_move(), "military wrong move can be undone")
	check(bool(military_puzzle_rules.handle_input({"type":"select","position":military_start}).ok), "military puzzle reselects after undo")
	check(bool(military_puzzle_rules.handle_input({"type":"move","to":military_goal}).ok), "military puzzle captures the flag")
	check(str(military_puzzle_state.phase) == "finished" and int(military_puzzle_state.winner) == 0, "military flag capture is the only puzzle win")

	var military_classic_a = MilitaryRules.new()
	var military_state_a: Dictionary = military_classic_a.create_session({
		"gameId": "military", "modeId": "classic", "players": [player_one, player_two], "seed": 701,
	})
	var military_classic_b = MilitaryRules.new()
	var military_state_b: Dictionary = military_classic_b.create_session({
		"gameId": "military", "modeId": "classic", "players": [player_one, player_two], "seed": 702,
	})
	check(military_state_a.formations[0] != military_state_a.formations[1], "military classic uses two different preset formations")
	check(military_state_a.formations != military_state_b.formations, "military formations are seeded instead of fixed")

	var chess_puzzle_rules = ChessRules.new()
	var chess_puzzle_state: Dictionary = chess_puzzle_rules.create_session({
		"gameId": "chess", "modeId": "puzzle", "players": [player_one],
		"seed": 73, "puzzle": content.chess_puzzles()[0], "hintsMax": 2, "undosMax": 3,
	})
	var chess_solution: Dictionary = chess_puzzle_state.puzzle.line[0]
	var chess_start := int(chess_solution.from)
	var chess_goal := int(chess_solution.to)
	check(bool(chess_puzzle_rules.handle_input({"type":"select","position":chess_start}).ok), "chess puzzle can select the attacking piece")
	var chess_targets: Array = chess_puzzle_rules.legal_targets(chess_start)
	var chess_wrong := -1
	for chess_target in chess_targets:
		if int(chess_target) != chess_goal:
			chess_wrong = int(chess_target)
			break
	check(chess_wrong >= 0, "chess puzzle exposes an alternative legal move")
	if chess_wrong >= 0:
		var chess_miss: Dictionary = chess_puzzle_rules.handle_input({"type":"move","to":chess_wrong})
		check(not bool(chess_miss.get("ok", true)) and bool(chess_miss.get("puzzleMiss", false)), "chess wrong move is rejected as a retry")
		check(str(chess_puzzle_state.phase) == "playing" and int(chess_puzzle_state.turn) == 0, "chess wrong move never hands control to black")
	check(bool(chess_puzzle_rules.handle_input({"type":"select","position":chess_start}).ok), "chess puzzle reselects after a retry")
	check(bool(chess_puzzle_rules.handle_input({"type":"move","to":chess_goal}).ok), "chess puzzle accepts the mate move")
	check(str(chess_puzzle_state.phase) == "finished" and int(chess_puzzle_state.winner) == 0, "chess puzzle awards the solo player")

	var hint_chess = ChessRules.new()
	hint_chess.create_session({
		"gameId": "chess", "modeId": "puzzle", "players": [player_one],
		"seed": 74, "puzzle": content.chess_puzzles()[0], "hintsMax": 2, "undosMax": 3,
	})
	var chess_hint: Dictionary = hint_chess.handle_input({"type":"hint"})
	check(bool(chess_hint.get("ok", false)) and str(chess_hint.get("hint", "")) != "", "chess puzzle hint is available")

	var longest_poem: Dictionary = {}
	for poem in content.poems:
		if longest_poem.is_empty() or str(poem.get("fullText", "")).length() > str(longest_poem.get("fullText", "")).length():
			longest_poem = poem
	var ruby := PoemRubyText.new()
	ruby.configure(str(longest_poem.get("fullText", "")), "", 24, false, false)
	ruby.size = Vector2(560, 120)
	get_tree().root.add_child(ruby)
	ruby.call("_layout_line")
	var max_ruby_right := 0.0
	for cell in ruby._cells:
		max_ruby_right = maxf(max_ruby_right, float(cell.x) + float(cell.width))
	check(ruby._height > 120.0, "long poetry wraps onto additional lines")
	check(max_ruby_right <= 561.0, "wrapped poetry stays inside its width")
	ruby.queue_free()


func _check_new_games(content: Node, player_one: Dictionary, player_two: Dictionary) -> void:
	var tangram_levels: Array = content.tangram_levels_data()
	check(not tangram_levels.is_empty(), "tangram levels are available to the rules test")
	if not tangram_levels.is_empty():
		var tangram = TangramRules.new()
		var tangram_state: Dictionary = tangram.create_session({
			"gameId": "tangram",
			"modeId": "adventure",
			"players": [player_one],
			"levelId": 1,
			"level": tangram_levels[0],
			"difficulty": "normal",
			"hintsMax": 2,
			"seed": 801,
		})
		check(str(tangram_state.phase) == "playing" and tangram_state.targetPieces.size() == 7, "tangram starts with seven target pieces")
		for slot_index in tangram_state.targetPieces.size():
			var target_piece: Dictionary = tangram_state.targetPieces[slot_index]
			var piece_index := -1
			for candidate_index in tangram_state.pieces.size():
				var candidate: Dictionary = tangram_state.pieces[candidate_index]
				if not bool(candidate.get("placed", false)) and str(candidate.get("kind", "")) == str(target_piece.get("kind", "")):
					piece_index = candidate_index
					break
			check(piece_index >= 0, "tangram exposes a piece for target slot %s" % slot_index)
			if piece_index < 0:
				continue
			while int(tangram_state.pieces[piece_index].get("rotation", 0)) != int(target_piece.get("rotation", 0)):
				tangram.handle_input({"type": "rotate", "index": piece_index})
			if bool(target_piece.get("mirror", false)):
				tangram.handle_input({"type": "mirror", "index": piece_index})
			var placement: Dictionary = tangram.handle_input({
				"type": "place",
				"index": piece_index,
				"x": float(target_piece.get("x", 0.5)),
				"y": float(target_piece.get("y", 0.5)),
			})
			check(bool(placement.get("ok", false)) and bool(placement.get("snapped", false)), "tangram piece snaps to its matching outline")
		check(str(tangram_state.phase) == "finished" and int(tangram_state.stars) in [1, 2, 3], "tangram completes with a valid star result")
		var tangram_restored = TangramRules.new()
		check(tangram_restored.restore(tangram.snapshot()), "tangram completion snapshot restores")
		check(str(tangram_restored.state.phase) == "finished", "restored tangram keeps its completed state")

	var spot_scenes: Array = content.spot_scene_data()
	check(spot_scenes.size() >= 17, "spot-the-difference scene 17 exists")
	if spot_scenes.size() >= 17:
		var scene: Dictionary = spot_scenes[16]
		var spot = SpotRules.new()
		var spot_state: Dictionary = spot.create_session({
			"gameId": "spot",
			"modeId": "adventure",
			"players": [player_one],
			"levelId": 17,
			"view": "scene",
			"scene": scene,
			"hintsMax": 2,
			"seed": 802,
		})
		check(int(spot_state.levelId) == 17 and str(spot_state.view) == "scene", "spot session keeps its non-first level identity")
		var wrong_point := Vector2(0.5, 0.5)
		var best_clearance := 0.0
		for y_index in 11:
			for x_index in 11:
				var candidate_point := Vector2(float(x_index) / 10.0, float(y_index) / 10.0)
				var clearance := INF
				for difference_entry in scene.differences:
					clearance = minf(clearance, candidate_point.distance_to(Vector2(float(difference_entry.x), float(difference_entry.y))))
				if clearance > best_clearance:
					best_clearance = clearance
					wrong_point = candidate_point
		var wrong_result: Dictionary = spot.handle_input({"type": "tap", "x": wrong_point.x, "y": wrong_point.y})
		check(bool(wrong_result.get("wrong", false)) and int(spot_state.wrongTaps) == 1, "spot wrong tap is recorded without completing the scene")
		var first_difference: Dictionary = scene.differences[0]
		var second_difference: Dictionary = scene.differences[1]
		check(bool(spot.handle_input({"type": "tap", "x": first_difference.x, "y": first_difference.y}).get("ok", false)), "spot accepts the first difference")
		check(bool(spot.handle_input({"type": "tap", "x": second_difference.x, "y": second_difference.y}).get("ok", false)), "spot accepts the second difference")
		var hint_result: Dictionary = spot.handle_input({"type": "hint"})
		check(bool(hint_result.get("ok", false)) and int(spot_state.hints) == 1, "spot hint is available once")
		var spot_restored = SpotRules.new()
		check(spot_restored.restore(spot.snapshot()), "spot mid-scene snapshot restores")
		check(int(spot_restored.state.levelId) == 17 and int(spot_restored.found_count()) == 2, "spot restore keeps the level, found differences and hint state")
		for difference_entry in scene.differences:
			if str(difference_entry.id) in spot_restored.state.foundIds:
				continue
			spot_restored.handle_input({"type": "tap", "x": difference_entry.x, "y": difference_entry.y})
		check(str(spot_restored.state.phase) == "result" and spot_restored.found_count() == 5, "spot completes after all five differences")
		var corrupt_spot: Dictionary = spot_restored.snapshot()
		var broken_object_id := str(corrupt_spot.scene.differences[0].objectId)
		for object_entry in corrupt_spot.scene.objects:
			if str(object_entry.get("id", "")) == broken_object_id:
				object_entry.erase("right")
				break
		var rejected_spot = SpotRules.new()
		check(not rejected_spot.restore(corrupt_spot), "spot rejects a scene with a missing difference override")

	var catalog := {}
	for item in content.shop_items():
		catalog[str(item.id)] = item
	var shop_orders: Array = content.shop_orders()
	check(not shop_orders.is_empty(), "shop orders are available to the rules test")
	if not shop_orders.is_empty():
		var order: Dictionary = shop_orders[0]
		var shop = ShopRules.new()
		var shop_state: Dictionary = shop.create_session({
			"gameId": "shop",
			"modeId": "adventure",
			"players": [player_one],
			"levelId": 1,
			"difficulty": "normal",
			"catalog": catalog,
			"order": order,
			"hintsMax": 2,
			"seed": 803,
		})
		for requirement in order.items:
			for _quantity_index in int(requirement.qty):
				shop.handle_input({"type": "add_item", "item_id": str(requirement.item)})
		check(shop.basket_count() > 0, "shop basket accepts ordered products")
		var checkout: Dictionary = shop.handle_input({"type": "checkout"})
		check(bool(checkout.get("ok", false)) and str(shop_state.phase) == "pay", "shop advances to payment with a matching basket")
		for _scan_index in int(shop_state.get("scannedItems", []).size()):
			shop.handle_input({"type": "scan_next"})
		var total := int(shop_state.total)
		for coin in [50, 20, 10, 5, 2, 1]:
			while int(shop_state.paid) + int(coin) <= total:
				shop.handle_input({"type": "pay", "value": int(coin)})
		check(int(shop_state.paid) == total, "shop coins can pay the exact order total")
		var payment: Dictionary = shop.handle_input({"type": "confirm_payment"})
		check(bool(payment.get("ok", false)) and str(shop_state.get("shopStage", "")) in ["change", "bag"], "shop reaches change or bag after enough payment")
		for _change_index in int(shop_state.get("changeCoins", []).size()):
			shop.handle_input({"type": "count_change"})
		var bagging: Dictionary = shop.handle_input({"type": "bag"})
		check(bool(bagging.get("ok", false)) and str(shop_state.phase) == "finished", "shop completes after scanning, payment, change and bagging")
		check(int(shop_state.change) == 0 and int(shop_state.stars) == 3, "shop keeps exact change and a clean three-star result")
		var shop_restored = ShopRules.new()
		check(shop_restored.restore(shop.snapshot()), "shop completed snapshot restores")
		check(str(shop_restored.state.phase) == "finished" and int(shop_restored.result().stars) == 3, "restored shop keeps its paid order result")

	var robot_level: Dictionary = content.robot_levels()[0]
	var robot = RobotRules.new()
	var robot_state: Dictionary = robot.create_session({
		"gameId": "robot",
		"modeId": "adventure",
		"players": [player_one],
		"levelId": 1,
		"level": robot_level,
		"difficulty": "normal",
		"seed": 906,
	})
	for command in robot_level.solution:
		check(bool(robot.handle_input({"type": "add_command", "command": str(command)}).get("ok", false)), "robot accepts a direction command")
	var robot_steps := 0
	while str(robot_state.phase) != "result" and robot_steps < 20:
		robot.handle_input({"type": "step"})
		robot_steps += 1
	check(str(robot_state.phase) == "result" and int(robot_state.stars) == 3, "robot solution reaches the flag with three stars")
	var robot_restored = RobotRules.new()
	check(robot_restored.restore(robot.snapshot()), "robot completed snapshot restores")
	check(str(robot_restored.state.phase) == "result" and int(robot_restored.result().stars) == 3, "restored robot keeps the completed route result")

	var sentence_station: Dictionary = content.sentence_stations()[0]
	var sentences = SentenceRules.new()
	var sentence_state: Dictionary = sentences.create_session({
		"gameId": "sentence_train",
		"modeId": "adventure",
		"players": [player_one],
		"levelId": 1,
		"station": sentence_station,
		"seed": 907,
	})
	for sentence_index in 5:
		var current_sentence: Dictionary = sentence_state.sentence
		for chunk_id in current_sentence.answerOrder:
			check(bool(sentences.handle_input({"type": "place_chunk", "chunkId": str(chunk_id)}).get("ok", false)), "sentence train accepts a word carriage")
		check(
			bool(sentences.handle_input({
				"type": "select_punctuation",
				"mark": str(sentence_state.get("expectedPunctuation", "")),
			}).get("ok", false)),
			"sentence train accepts the required ending punctuation"
		)
		var sentence_submit: Dictionary = sentences.handle_input({"type": "submit"})
		check(bool(sentence_submit.get("correct", false)), "sentence train accepts the authored word order")
		sentences.handle_input({"type": "next"})
	check(str(sentence_state.phase) == "station_result" and int(sentence_state.stars) == 3, "sentence train completes a station with three stars")
	var sentence_restored = SentenceRules.new()
	check(sentence_restored.restore(sentences.snapshot()), "sentence train station snapshot restores")

	var pipe_level: Dictionary = content.pipe_levels()[0]
	var pipes = PipeRules.new()
	var pipe_state: Dictionary = pipes.create_session({
		"gameId": "pipes",
		"modeId": "adventure",
		"players": [player_one],
		"levelId": 1,
		"level": pipe_level,
		"seed": 908,
	})
	for index in pipe_state.pieces.size():
		var piece: Dictionary = pipe_state.pieces[index]
		if bool(piece.get("locked", false)) or str(piece.get("type", "")) == "cross":
			continue
		var guard := 0
		while int(piece.get("rotation", 0)) != int(piece.get("solutionRotation", 0)) and guard < 5:
			pipes.handle_input({"type": "rotate", "index": index})
			guard += 1
	check(str(pipe_state.phase) == "finished" and int(pipes.result().stars) == 3, "pipes solution waters every goal with three stars")
	var pipe_restored = PipeRules.new()
	check(pipe_restored.restore(pipes.snapshot()), "pipes completed snapshot restores")
	check(int(pipe_restored.result().wetGoals) == int(pipe_restored.result().goalCount), "restored pipes keep every goal watered")

	var fruit_config := {
		"practiceWaves": 1,
		"practiceFruits": 1,
		"challengeSeconds": 60.0,
		"spawnDelay": 0.05,
		"maxFruits": 4,
		"bombChance": 0.0,
		"bonusChance": 0.0,
		"specialFruitChance": 0.0,
		"bombPenalty": 5,
		"bombTimePenalty": 2.0,
		"bonusPoints": 50,
		"bombRadius": 0.06,
		"bonusRadius": 0.055,
	}
	var practice_fruit = FruitRules.new()
	var practice_state: Dictionary = practice_fruit.create_session({
		"gameId": "fruit_slice",
		"modeId": "practice",
		"players": [player_one],
		"difficulty": "normal",
		"seed": 901,
		"fruitTypes": content.fruit_types(),
		"config": fruit_config,
		"legacyMode": true,
	})
	check(str(practice_state.phase) == "ready" and int(practice_state.spawnQueue.size()) > 0, "fruit practice starts ready with a deterministic spawn queue")
	check(bool(practice_fruit.handle_input({"type": "start"}).get("started", false)), "fruit practice starts on the child's tap")
	for _spawn_tick in 3:
		practice_fruit.tick(0.12)
	check(practice_state.fruits.size() == 1, "fruit practice spawns its first fruit")
	if practice_state.fruits.size() == 1:
		var practice_target: Dictionary = practice_state.fruits[0]
		var practice_hit: Dictionary = practice_fruit.handle_input({
			"type": "slice",
			"from": {"x": practice_target.x, "y": practice_target.y},
			"to": {"x": practice_target.x, "y": practice_target.y},
			"tap": true,
		})
		check(bool(practice_hit.get("ok", false)) and int(practice_state.sliced) == 1, "fruit practice accepts a light tap in addition to a swipe")
		var practice_events: Array = practice_fruit.drain_events()
		check(practice_events.any(func(event): return str(event.get("type", "")) == "slice"), "fruit slice emits a visual event")
		check(practice_fruit.drain_events().is_empty(), "fruit visual events drain exactly once")
	practice_fruit.tick(0.12)
	check(str(practice_state.phase) == "result" and str(practice_state.reason).contains("三波"), "fruit practice finishes after its final wave")
	var practice_restored = FruitRules.new()
	check(practice_restored.restore(practice_fruit.snapshot()), "fruit practice result snapshot restores")
	check(str(practice_restored.state.phase) == "result" and int(practice_restored.state.sliced) == 1, "restored fruit practice keeps the completed score and slice count")

	var combo_fruit = FruitRules.new()
	var combo_state: Dictionary = combo_fruit.create_session({
		"gameId": "fruit_slice", "modeId": "challenge", "players": [player_one],
		"difficulty": "normal", "seed": 902, "fruitTypes": content.fruit_types(), "config": fruit_config,
	})
	combo_fruit.handle_input({"type": "start"})
	combo_fruit.call("_spawn_one")
	combo_fruit.call("_spawn_one")
	check(combo_state.fruits.size() == 2, "fruit combo fixture has two active fruits")
	if combo_state.fruits.size() == 2:
		var first_fruit: Dictionary = combo_state.fruits[0]
		var second_fruit: Dictionary = combo_state.fruits[1]
		combo_fruit.handle_input({"type": "begin_stroke", "stroke": 1})
		combo_fruit.handle_input({
			"type": "slice",
			"stroke": 1,
			"from": {"x": first_fruit.x, "y": first_fruit.y},
			"to": {"x": second_fruit.x, "y": second_fruit.y},
		})
	check(int(combo_state.combo) == 2 and int(combo_state.maxCombo) == 2, "fruit combo counts both cuts in one stroke")
	check(int(combo_state.score) == 20 and int(combo_state.sliced) == 2, "fruit cuts award base points before lifting the finger")
	combo_fruit.handle_input({"type": "end_stroke", "stroke": 1})
	check(int(combo_state.score) == 26 and int(combo_state.strokeChains) == 1, "fruit combo awards the stroke bonus on release")
	var combo_snapshot: Dictionary = combo_fruit.snapshot()
	check(combo_snapshot.events.is_empty(), "fruit snapshots never persist transient visual events")
	var combo_restored = FruitRules.new()
	check(combo_restored.restore(combo_snapshot), "fruit mid-challenge snapshot restores")
	check(str(combo_restored.state.rngState) == str(combo_snapshot.rngState), "fruit restore keeps the deterministic RNG state")
	check(combo_restored.state.spawnQueue == combo_snapshot.spawnQueue, "fruit restore keeps the pre-generated spawn queue")
	var broken_fruit: Dictionary = combo_snapshot.duplicate(true)
	broken_fruit.erase("rngState")
	var rejected_fruit = FruitRules.new()
	check(not rejected_fruit.restore(broken_fruit), "fruit rejects a snapshot without its RNG state")

	var bonus_config := fruit_config.duplicate(true)
	bonus_config.bombChance = 0.0
	bonus_config.bonusChance = 1.0
	var bonus_fruit = FruitRules.new()
	var bonus_state: Dictionary = bonus_fruit.create_session({
		"gameId": "fruit_slice", "modeId": "challenge", "players": [player_one],
		"difficulty": "normal", "seed": 903, "fruitTypes": content.fruit_types(), "config": bonus_config,
	})
	bonus_fruit.handle_input({"type": "start"})
	bonus_fruit.call("_spawn_one")
	if not bonus_state.fruits.is_empty():
		var bonus_target: Dictionary = bonus_state.fruits[0]
		check(str(bonus_target.get("special", "")) == "bonus", "fruit bonus fixture spawns a golden fruit")
		var bonus_hit: Dictionary = bonus_fruit.handle_input({
			"type": "slice",
			"from": {"x": bonus_target.x, "y": bonus_target.y},
			"to": {"x": bonus_target.x, "y": bonus_target.y},
			"tap": true,
		})
		check(bool(bonus_hit.get("ok", false)), "fruit bonus target can be sliced")
	check(int(bonus_state.score) == 60, "fruit bonus adds fifty points to the normal slice score")

	var bomb_config := fruit_config.duplicate(true)
	bomb_config.bombChance = 1.0
	bomb_config.bonusChance = 0.0
	var bomb_fruit = FruitRules.new()
	var bomb_state: Dictionary = bomb_fruit.create_session({
		"gameId": "fruit_slice", "modeId": "challenge", "players": [player_one],
		"difficulty": "normal", "seed": 904, "fruitTypes": content.fruit_types(), "config": bomb_config,
	})
	bomb_fruit.handle_input({"type": "start"})
	bomb_fruit.call("_spawn_one")
	check(bomb_state.fruits.is_empty() and bomb_state.warnings.size() == 1, "fruit bomb warns before becoming hittable")
	for _warning_tick in 8:
		bomb_fruit.tick(0.12)
	check(bomb_state.fruits.is_empty(), "fruit bomb cannot be hit during its warning")
	bomb_fruit.tick(0.12)
	check(bomb_state.fruits.size() == 1, "fruit bomb launches after the warning")
	bomb_state.score = 20
	var time_before_bomb := float(bomb_state.remaining)
	if not bomb_state.fruits.is_empty():
		var bomb_target: Dictionary = bomb_state.fruits[0]
		var bomb_hit: Dictionary = bomb_fruit.handle_input({
			"type": "slice",
			"from": {"x": bomb_target.x, "y": bomb_target.y},
			"to": {"x": bomb_target.x, "y": bomb_target.y},
			"tap": true,
		})
		check(bool(bomb_hit.get("changed", false)), "fruit bomb can be sliced after the warning")
	check(int(bomb_state.bombs) == 1 and int(bomb_state.score) == 15, "fruit bomb deducts five points without a life system")
	check(is_equal_approx(time_before_bomb - float(bomb_state.remaining), 2.0), "fruit bomb deducts two seconds of challenge time")
	check(str(bomb_state.phase) == "playing", "fruit bomb keeps the challenge running")

	var timeout_config := fruit_config.duplicate(true)
	timeout_config.challengeSeconds = 0.5
	timeout_config.bombChance = 0.0
	timeout_config.bonusChance = 0.0
	var timeout_fruit = FruitRules.new()
	var timeout_state: Dictionary = timeout_fruit.create_session({
		"gameId": "fruit_slice", "modeId": "challenge", "players": [player_one],
		"difficulty": "normal", "seed": 905, "fruitTypes": content.fruit_types(), "config": timeout_config,
	})
	timeout_fruit.handle_input({"type": "start"})
	for _timer_tick in 5:
		timeout_fruit.tick(0.12)
	check(str(timeout_state.phase) == "result" and str(timeout_state.reason).contains("时间到"), "fruit challenge finishes when its rule timer expires")


func _check_action_games(content: Node, player_one: Dictionary, player_two: Dictionary) -> void:
	_check_tank_rules(content, player_one, player_two)
	_check_sokoban_rules(content, player_one, player_two)
	_check_circuit_rules(content, player_one, player_two)
	_check_arcade_interaction_contracts(content, player_one)


func _check_arcade_interaction_contracts(content: Node, player_one: Dictionary) -> void:
	var jump = JumpRules.new()
	jump.create_session({
		"gameId": "jump", "modeId": "arcade", "players": [player_one],
		"difficulty": "normal", "seed": 3101,
	})
	jump.handle_input({"type": "press"})
	jump.tick(0.18)
	check(bool(jump.state.player.get("charging", false)), "jump starts pointer-owned charging")
	jump.handle_input({"type": "cancel"})
	check(
		not bool(jump.state.player.get("charging", true))
		and is_zero_approx(float(jump.state.player.get("charge", -1.0))),
		"jump cancellation clears a held charge"
	)

	var tetris = TetrisRules.new()
	tetris.create_session({
		"gameId": "tetris", "modeId": "arcade", "players": [player_one],
		"difficulty": "normal", "seed": 3102,
		"config": content.get("tetris_data").get("config", {}) if content.get("tetris_data") is Dictionary else {},
	})
	var first_kind := str(tetris.state.active.get("kind", ""))
	var first_hold: Dictionary = tetris.hold_piece()
	check(bool(first_hold.get("ok", false)) and str(tetris.state.hold) == first_kind, "tetris stores the active piece in hold")
	check(not bool(tetris.hold_piece().get("ok", true)), "tetris allows only one hold before lock")
	check(tetris.state.nextQueue is Array and tetris.state.nextQueue.size() == 3, "tetris exposes a three-piece next queue")

	var merge = Merge2048Rules.new()
	merge.create_session({
		"gameId": "merge2048", "modeId": "arcade", "players": [player_one],
		"difficulty": "normal", "seed": 3103,
	})
	var merge_result: Dictionary = {}
	for direction in ["up", "down", "left", "right"]:
		merge_result = merge.handle_input({"type": "move", "dir": direction})
		if bool(merge_result.get("changed", false)):
			break
	var merge_events: Array = merge_result.get("events", [])
	check(
		not merge_events.is_empty()
		and str(merge_events[0].get("type", "")) == "resolution"
		and merge_events[0].get("beforeBoard") is Array
		and merge_events[0].get("finalBoard") is Array,
		"merge2048 returns staged before, slide, merge, spawn and final boards"
	)

	var match3 = Match3Rules.new()
	match3.create_session({
		"gameId": "match3", "modeId": "arcade", "players": [player_one],
		"difficulty": "normal", "seed": 3104,
		"content": content.get("match3_data") if content.get("match3_data") is Dictionary else {},
	})
	match3.start_run()
	var first := -1
	var second := -1
	var board: Array = match3.state.board
	for index in board.size():
		for other in match3._neighbors(index):
			if match3._would_match_after_swap(board, index, other):
				first = index
				second = other
				break
		if first >= 0:
			break
	check(first >= 0 and second >= 0, "match3 fixture exposes a legal adjacent swap")
	if first >= 0 and second >= 0:
		match3.tap_cell(first)
		var match_result: Dictionary = match3.tap_cell(second)
		var match_events: Array = match_result.get("events", [])
		check(
			not match_events.is_empty()
			and match_events[0].get("stages") is Array
			and not (match_events[0].get("stages") as Array).is_empty(),
			"match3 returns swap, match, clear, fall and refill stages"
		)


func _check_arcade_catalog(content: Node) -> void:
	var arcade_ids := ["gold_hook", "match3", "tetris", "snake", "mole", "merge2048", "shooter", "runner", "link", "jump", "rope_candy"]
	var authored_adventure_ids := ["gold_hook", "match3", "mole", "rope_candy"]
	for game_id in arcade_ids:
		var meta: Dictionary = content.game(game_id)
		check(not meta.is_empty(), "%s is registered in the lobby" % game_id)
		check(str(meta.get("group", "")) == "games", "%s is grouped with games" % game_id)
		check(int(meta.get("player_range", [0, 0])[0]) == 1 and int(meta.get("player_range", [0, 0])[1]) == 1, "%s is a one-child game" % game_id)
		check(FileAccess.file_exists("res://content/%s.json" % game_id), "%s content file exists" % game_id)
		check(content.tuning.get("games", {}).has(game_id), "%s has arcade tuning" % game_id)
		var modes: Array = content.modes(game_id)
		var mode_ids := modes.map(func(mode): return str(mode.get("id", "")))
		mode_ids.sort()
		var expected_modes := ["adventure", "arcade"] if game_id in authored_adventure_ids else ["arcade"]
		check(mode_ids == expected_modes, "%s exposes its authored solo modes" % game_id)
		for mode in modes:
			var player_range: Array = mode.get("player_range", [])
			check(player_range.size() == 2 and int(player_range[0]) == 1 and int(player_range[1]) == 1, "%s mode %s is single-child" % [game_id, mode.id])


func _check_tank_rules(content: Node, player_one: Dictionary, player_two: Dictionary) -> void:
	var levels: Array = content.tank_levels()
	var validation: Dictionary = TankRules.validate_catalog(content.tank_data)
	check(bool(validation.get("ok", false)), "tank catalog validates every authored base-defense level")
	check(levels.filter(func(level): return str(level.get("mode", "")) == "adventure").size() == 24, "tank has 24 solo base-defense levels")
	check(levels.filter(func(level): return str(level.get("mode", "")) == "classic").size() == 6, "tank has 6 cooperative base-defense levels")
	check(not levels.is_empty(), "tank levels are available to the rules test")
	if levels.is_empty():
		return
	var solo_level: Dictionary = levels[0]
	var tank = TankRules.new()
	tank.create_session({
		"gameId": "tank", "modeId": "adventure", "players": [player_one],
		"levelId": 1, "level": solo_level, "seed": 1001,
	})
	check(tank.base_alive() and tank.base_cell().x >= 0, "tank starts with a defendable base")
	check(int(tank.wave_total()) >= 3 and int(tank.total_enemy_count()) >= 12, "tank level exposes multiple authored enemy waves")
	var before_wall: Dictionary = tank.tank_at(0)
	var blocked: Dictionary = tank.move_tank(0, "up")
	check(bool(blocked.get("ok", false)) and not bool(blocked.get("moved", true)), "tank reports a brick wall without rejecting the turn")
	check(int(tank.tank_at(0).get("x", -1)) == int(before_wall.get("x", -2)) and int(tank.tank_at(0).get("y", -1)) == int(before_wall.get("y", -2)), "tank wall collision keeps the tank in place")
	var fired: Dictionary = tank.fire(0)
	check(bool(fired.get("ok", false)) and (tank.state.bullets as Array).size() == 1, "tank creates a foam shot in the rules state")
	var flight_snapshot: Dictionary = tank.snapshot()
	var flight_restore = TankRules.new()
	check(flight_restore.restore(flight_snapshot), "tank mid-flight base-defense snapshot restores")
	check(flight_restore.state.bullets == flight_snapshot.bullets, "tank restore keeps foam shots and trajectory")
	var wrong_tank_level: Dictionary = flight_snapshot.duplicate(true)
	wrong_tank_level.levelId = int(wrong_tank_level.levelId) + 1
	check(not TankRules.new().restore(wrong_tank_level), "tank rejects a snapshot whose level id does not match its level")
	for _hit_index in 3:
		tank.state.tanks[0].invuln = 0.0
		tank._damage_tank(0, "fixture")
	check(int(tank.state.tanks[0].shield) == 3 and int(tank.state.shieldBreaks) == 1, "tank bubble shield refills after three hits")

	var wave_a = TankRules.new()
	var wave_b = TankRules.new()
	for rules in [wave_a, wave_b]:
		rules.create_session({
			"gameId": "tank", "modeId": "adventure", "players": [player_one],
			"levelId": 1, "level": solo_level, "seed": 1019,
		})
	_tick_tank_seconds(wave_a, 2.6)
	_tick_tank_seconds(wave_b, 2.6)
	check(int(wave_a.enemy_count()) > 0, "tank waves spawn authored enemy tanks")
	check(wave_a.state.get("enemies") == wave_b.state.get("enemies"), "tank enemy routes and fire clocks are deterministic without reading the player")
	var base_snapshot: Dictionary = wave_a.snapshot()
	var base_restore = TankRules.new()
	check(base_restore.restore(base_snapshot), "tank in-progress wave snapshot restores")
	check(base_restore.state.get("enemies") == wave_a.state.get("enemies"), "tank restore keeps enemy wave state")

	var coop_level: Dictionary = {}
	for level in levels:
		if str(level.get("mode", "")) == "classic":
			coop_level = level
			break
	check(not coop_level.is_empty(), "tank exposes a cooperative base-defense level")
	if not coop_level.is_empty():
		var coop = TankRules.new()
		coop.create_session({
			"gameId": "tank", "modeId": "classic", "players": [player_one, player_two],
			"levelId": 1, "level": coop_level, "seed": 1011,
		})
		check(coop.tank_count() == 2, "tank cooperative level starts two independent tanks")
		var wrong_mode = TankRules.new()
		wrong_mode.create_session({
			"gameId": "tank", "modeId": "adventure", "players": [player_one],
			"levelId": 1, "level": coop_level, "seed": 1011,
		})
		check(str(wrong_mode.state.get("phase", "")) == "empty", "tank rejects a cooperative level in solo mode")

	var defeat = TankRules.new()
	defeat.create_session({
		"gameId": "tank", "modeId": "adventure", "players": [player_one],
		"levelId": 1, "level": solo_level, "seed": 1022,
	})
	defeat._base_destroyed("fixture")
	check(str(defeat.state.get("phase", "")) == "finished" and str(defeat.result().get("outcome", "")) == "loss", "tank base destruction ends the level as a loss")


func _replay_tank_level(level: Dictionary, players: Array, level_id: int = 1):
	var rules = TankRules.new()
	rules.create_session({
		"gameId": "tank",
		"modeId": str(level.get("mode", "adventure")),
		"players": players,
		"levelId": level_id,
		"level": level,
		"seed": 1010 + level_id,
	})
	for token_value in level.get("solution", []):
		var token := str(token_value)
		if token.begins_with("wait:"):
			_tick_tank_seconds(rules, float(token.substr(5)))
			continue
		var parts := token.split(":")
		if parts.size() < 2:
			continue
		var seat := int(parts[0])
		match str(parts[1]):
			"move":
				rules.move_tank(seat, str(parts[2]))
			"face":
				rules.face_tank(seat, str(parts[2]))
			"fire":
				rules.fire(seat)
	return rules


func _tick_tank_seconds(rules, seconds: float) -> void:
	var remaining := maxf(0.0, seconds)
	var guard := 0
	while remaining > 0.0001 and guard < 6000:
		rules.tick(minf(0.05, remaining))
		remaining -= 0.05
		guard += 1


func _check_sokoban_rules(content: Node, player_one: Dictionary, player_two: Dictionary) -> void:
	var levels: Array = content.sokoban_levels()
	var validation: Dictionary = SokobanRules.validate_catalog({"version": 2, "levels": levels})
	check(bool(validation.get("ok", false)), "sokoban catalog validates all 48 authored solutions")
	check(levels.filter(func(level): return not bool(level.get("coop", false))).size() == 36, "sokoban has 36 solo warehouses")
	check(levels.filter(func(level): return bool(level.get("coop", false))).size() == 12, "sokoban has 12 cooperative warehouses")
	check(not levels.is_empty(), "sokoban levels are available to the rules test")
	if levels.is_empty():
		return
	var first_level: Dictionary = levels[0]
	var rules = SokobanRules.new()
	rules.create_session({
		"gameId": "sokoban", "modeId": "adventure", "players": [player_one],
		"levelId": 1, "level": first_level, "seed": 1020,
	})
	var deadlock: Dictionary = rules.move("down")
	check(bool(deadlock.get("ok", false)), "sokoban accepts the first push toward a dead end")
	deadlock = rules.move("down")
	check(bool(deadlock.get("ok", false)) and bool(deadlock.get("deadlocked", false)), "sokoban reports a box trapped in a corner without deleting the session")
	check(bool(rules.undo().get("ok", false)), "sokoban can undo a dead-end push")
	check(bool(rules.restart().get("ok", false)), "sokoban can restart after a failed plan")
	for direction in first_level.get("solution", []):
		check(bool(rules.move(str(direction)).get("ok", false)), "sokoban accepts every authored direction")
	check(str(rules.state.get("phase", "")) == "finished" and int(rules.state.get("stars", 0)) == 3, "sokoban authored solution completes with three stars")
	var completed_snapshot: Dictionary = rules.snapshot()
	var restored = SokobanRules.new()
	check(restored.restore(completed_snapshot), "sokoban completed snapshot restores")
	check(str(restored.state.get("phase", "")) == "finished" and restored.boxes_on_goals() == restored.goal_count(), "restored sokoban keeps every box on a goal")
	var wrong_sokoban_level: Dictionary = completed_snapshot.duplicate(true)
	wrong_sokoban_level.levelId = int(wrong_sokoban_level.levelId) + 1
	check(not SokobanRules.new().restore(wrong_sokoban_level), "sokoban rejects a snapshot whose level id does not match its level")
	var duplicate_boxes: Dictionary = completed_snapshot.duplicate(true)
	duplicate_boxes.boxes = (duplicate_boxes.boxes as Array).duplicate(true)
	duplicate_boxes.boxes.append((duplicate_boxes.boxes as Array)[0].duplicate(true))
	check(not SokobanRules.new().restore(duplicate_boxes), "sokoban rejects duplicate or extra boxes in a snapshot")
	var wrong_sokoban_mode = SokobanRules.new()
	wrong_sokoban_mode.create_session({
		"gameId": "sokoban", "modeId": "classic", "players": [player_one, player_two],
		"levelId": 1, "level": first_level, "seed": 1022,
	})
	check(str(wrong_sokoban_mode.state.get("phase", "")) == "empty", "sokoban rejects a solo warehouse in cooperative mode")

	var coop_level: Dictionary = {}
	for level in levels:
		if bool(level.get("coop", false)):
			coop_level = level
			break
	check(not coop_level.is_empty(), "sokoban exposes a cooperative warehouse")
	if not coop_level.is_empty():
		var coop = SokobanRules.new()
		coop.create_session({
			"gameId": "sokoban", "modeId": "classic", "players": [player_one, player_two],
			"levelId": 1, "level": coop_level, "seed": 1021,
		})
		var opening_step: Dictionary = (coop_level.get("solution", []) as Array)[0]
		var opening_direction := str(opening_step.get("direction", opening_step.get("dir", "")))
		var opening_seat := int(opening_step.get("seat", 0))
		var opening_result: Dictionary = coop.move(opening_direction, opening_seat)
		check(bool(opening_result.get("ok", false)), "sokoban cooperative warehouse accepts its opening move")
		check(coop.is_cooperative() and int(coop.state.get("turn", -1)) == 1 - opening_seat, "sokoban cooperative move hands the active worker seat to the other child")
		var coop_snapshot: Dictionary = coop.snapshot()
		var coop_restored = SokobanRules.new()
		check(coop_restored.restore(coop_snapshot), "sokoban cooperative snapshot restores")
		check(int(coop_restored.state.get("turn", -1)) == int(coop.state.get("turn", -2)), "restored sokoban keeps the cooperative turn order")


func _check_circuit_rules(content: Node, player_one: Dictionary, player_two: Dictionary) -> void:
	var levels: Array = content.circuit_levels()
	var validation: Dictionary = CircuitRules.validate_catalog({"version": 2, "levels": levels})
	check(bool(validation.get("ok", false)), "circuit catalog validates all 32 solved low-voltage boards")
	check(levels.filter(func(level): return str(level.get("mode", "adventure")) == "adventure").size() == 24, "circuit workshop has 24 solo boards")
	check(levels.filter(func(level): return str(level.get("mode", "")) == "classic").size() == 8, "circuit workshop has 8 cooperative boards")
	check(not levels.is_empty(), "circuit levels are available to the rules test")
	if levels.is_empty():
		return
	var first_level: Dictionary = levels[0]
	var rules = CircuitRules.new()
	rules.create_session({
		"gameId": "circuit", "modeId": "adventure", "players": [player_one],
		"levelId": 1, "level": first_level, "seed": 1030,
	})
	check(rules.fault_index() >= 0 and not rules.last_fault().is_empty(), "circuit explains an open connection before the child starts")
	check(rules.powered_goal_count() == 0 and str(rules.state.get("phase", "")) == "playing", "circuit starts incomplete instead of pre-lit")
	var playing_snapshot: Dictionary = rules.snapshot()
	var restored = CircuitRules.new()
	check(restored.restore(playing_snapshot), "circuit mid-board snapshot restores")
	check(restored.piece_count() == rules.piece_count() and restored.fault_index() == rules.fault_index(), "restored circuit keeps its components and fault hint")
	var solved = _solve_circuit(first_level, [player_one], "adventure", 1)
	check(str(solved.state.get("phase", "")) == "finished" and solved.goals_completed(), "circuit authored solution powers every goal")
	check(int(solved.state.get("stars", 0)) == 3, "circuit clean authored solution earns three stars")
	var completed_snapshot: Dictionary = solved.snapshot()
	var completed_restore = CircuitRules.new()
	check(completed_restore.restore(completed_snapshot), "circuit completed snapshot restores")
	check(str(completed_restore.state.get("phase", "")) == "finished" and completed_restore.goals_completed(), "restored circuit keeps every target powered")
	var wrong_circuit_level: Dictionary = playing_snapshot.duplicate(true)
	wrong_circuit_level.levelId = int(wrong_circuit_level.levelId) + 1
	check(not CircuitRules.new().restore(wrong_circuit_level), "circuit rejects a snapshot whose level id does not match its board")

	var coop_level: Dictionary = {}
	for level in levels:
		if str(level.get("mode", "")) == "classic" and (level.get("solution", []) as Array).size() >= 2:
			coop_level = level
			break
	check(not coop_level.is_empty(), "circuit workshop exposes a cooperative board")
	if not coop_level.is_empty():
		var coop = CircuitRules.new()
		coop.create_session({
			"gameId": "circuit", "modeId": "classic", "players": [player_one, player_two],
			"levelId": 1, "level": coop_level, "seed": 1031,
		})
		var first_step: Dictionary = coop_level.solution[0]
		var index := int(first_step.get("index", -1))
		if first_step.has("rotation"):
			coop.rotate_part(index)
		elif first_step.has("closed"):
			coop.toggle_switch(index)
		check(coop.is_cooperative(), "circuit cooperative board recognizes both children")
		check(str(coop.state.get("phase", "")) == "finished" or int(coop.state.get("turn", -1)) == 1, "circuit cooperative action hands the shared turn to the second child")
		var coop_snapshot: Dictionary = coop.snapshot()
		var coop_restored = CircuitRules.new()
		check(coop_restored.restore(coop_snapshot), "circuit cooperative snapshot restores")
		check(int(coop_restored.state.get("turn", -1)) == int(coop_snapshot.get("turn", -2)), "restored circuit keeps its cooperative turn")
		var one_player_coop = CircuitRules.new()
		one_player_coop.create_session({
			"gameId": "circuit", "modeId": "classic", "players": [player_one],
			"levelId": 1, "level": coop_level, "seed": 1032,
		})
		check(str(one_player_coop.state.get("phase", "")) == "empty", "circuit rejects a cooperative board without two children")


func _solve_circuit(level: Dictionary, players: Array, mode_id: String, level_id: int):
	var rules = CircuitRules.new()
	rules.create_session({
		"gameId": "circuit", "modeId": mode_id, "players": players,
		"levelId": level_id, "level": level, "seed": 1040 + level_id,
	})
	for step_value in level.get("solution", []):
		if not step_value is Dictionary:
			continue
		var step: Dictionary = step_value
		var index := int(step.get("index", -1))
		if step.has("rotation"):
			var guard := 0
			while index >= 0 and int(rules.piece_at(index).get("rotation", -1)) != int(step.get("rotation", 0)) and guard < 4:
				rules.rotate_part(index)
				guard += 1
		if step.has("closed"):
			if index >= 0 and bool(rules.piece_at(index).get("closed", false)) != bool(step.get("closed", false)):
				rules.toggle_switch(index)
	return rules


func _check_refactor_saves(save_store: Node) -> void:
	var forbidden_sections := [
		"profiles",
		"selections",
		"gameSaves",
		"progress",
		"records",
		"sessionSaves",
		"sessionProgress",
		"learning",
		"recordedSessions",
	]
	var save_paths: Dictionary = save_store.storage_paths()
	var save_path := str(save_paths.save)
	var backup_path := str(save_paths.backup)
	for path in [save_path, backup_path, save_path + ".tmp", backup_path + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	var lobby_defaults := ["tangram", "spot", "shop", "fruit_slice", "math", "workbook"]
	save_store.set_lobby_order(["shop", "math"])
	var restored_order: Array = save_store.lobby_order(lobby_defaults)
	check(
		restored_order.size() == lobby_defaults.size()
		and str(restored_order[0]) == "shop"
		and str(restored_order[1]) == "math"
		and "tangram" in restored_order
		and "fruit_slice" in restored_order,
		"saved lobby order is preserved while new games are filled by group"
	)

	save_store.begin_session("math", "classic", ["seat_1", "seat_2"])
	check(save_store.primary_id("math") == "seat_1", "session context uses the first synthetic seat")
	check(save_store.save_state("math", "seat_1", {"gameId":"math", "modeId":"classic", "phase":"playing"}, "", true), "save_state remains a harmless compatibility call")
	check(save_store.load_state("math", ["seat_1", "seat_2"]).is_empty(), "no gameplay snapshot can be loaded across the memory-only boundary")
	check(not save_store.data.has("gameSaves") and not save_store.data.has("sessionSaves"), "memory-only SaveStore exposes no game snapshot sections")
	var first_outcome: bool = save_store.record_outcome("seat_1", "math", "win", 3, 1, 1, {}, "session-once")
	var duplicate_outcome: bool = save_store.record_outcome("seat_1", "math", "win", 3, 1, 1, {}, "session-once")
	check(first_outcome and duplicate_outcome, "session outcomes remain available during the active game")
	check(save_store.best_score("math", "classic") == 3, "settled outcomes save a best score for their mode")
	check(not save_store.level_available("math", 2, "adventure"), "v4 adventure map starts with only the first level available")
	check(save_store.complete_level("seat_1", "math", 1, 2, "adventure", 80), "a completed v4 level can be persisted")
	check(save_store.completed_level("math", 1, "adventure"), "completed level is visible after returning to its map")
	check(save_store.level_available("math", 2, "adventure"), "completing a level opens the next level")
	check(save_store.complete_level("seat_1", "math", 1, 1, "adventure", 60), "a lower replay rating remains a valid settled result")
	check(save_store.level_rating("math", 1, "adventure") == 2, "a lower replay rating never replaces the best rating")
	check(int(save_store.progress("math").completed.adventure["1"].bestScore) == 80, "a lower replay score never replaces the level best")
	var session_game: Dictionary = save_store.records_for("seat_1").games.get("math", {})
	check(int(session_game.get("plays", 0)) == 1, "duplicate result callbacks update the in-memory session once")
	save_store.end_session("math")
	check(int(save_store.records_for("seat_1").games.get("math", {}).get("plays", 0)) == 0, "ending the game clears in-memory results")
	check(save_store.level_unlocked("seat_1", "math", 24, "adventure"), "all fixed levels are directly accessible")
	if OS.get_environment("KIDS_PLAYGROUND_AUDIT") == "1":
		return

	save_store.set_setting("sfxVolume", 0.51)
	check(save_store.flush(), "valid save flush succeeds")
	check(save_store.flush(), "a second valid flush can rotate the primary safely")
	check(FileAccess.file_exists(str(save_paths.backup)), "valid flush rotates a backup")
	for forbidden in forbidden_sections:
		check(not save_store.data.has(forbidden), "runtime settings data omits the %s section" % forbidden)

	var fixture := {
		"schemaVersion": 2,
		"profiles": [{"id":"old-a", "name":"旧档案甲", "age":7}, {"id":"old-b", "name":"旧档案乙", "age":10}],
		"settings": {
			"soundOn": false,
			"musicOn": true,
			"speechOn": false,
			"hapticsOn": true,
			"sfxVolume": 0.37,
			"musicVolume": 0.62,
			"speechVolume": 0.81,
			"poetryFontSize": 42,
		},
		"selections": {"math":["old-a"]},
		"lobbyOrder": ["math", "shop", "fruit_slice"],
		"gameSaves": {"math":{"old-a":{"phase":"playing"}}},
		"progress": {"math":{"resume":true}},
		"records": {"old-a":{"games":{"math":{"plays":9}}}},
		"sessionSaves": {"math":{"legacy":{"phase":"playing"}}},
		"sessionProgress": {"math:legacy":{"resume":true}},
		"learning": {"old-a":{"math":{"stars":{"1":3}}}},
		"recordedSessions": {"old-a":{"old-result":true}},
		"difficulty": {"math":{"old-a":"challenge"}},
	}
	var fixture_file := FileAccess.open(save_path, FileAccess.WRITE)
	check(fixture_file != null, "schema v2 fixture can be written")
	if fixture_file != null:
		fixture_file.store_string(JSON.stringify(fixture, "\t"))
		fixture_file.close()
	var normalized: Dictionary = save_store._load()
	check(int(normalized.get("schemaVersion", 0)) == 4, "schema v2 fixture migrates to schema v4")
	check(
		normalized.get("settings") is Dictionary
		and normalized.settings.get("soundOn") == false
		and is_equal_approx(float(normalized.settings.get("sfxVolume", -1.0)), 0.37)
		and int(normalized.settings.get("poetryFontSize", 0)) == 42,
		"schema migration preserves supported device settings"
	)
	check(
		normalized.get("lobbyOrder") is Array
		and normalized.lobbyOrder == ["math", "shop", "fruit_slice"],
		"schema migration preserves lobby order"
	)
	check(normalized.get("difficulty") is Dictionary and normalized.difficulty.is_empty(), "legacy per-profile difficulty is discarded for the standard default")
	for forbidden in forbidden_sections:
		check(not normalized.has(forbidden), "schema v3 normalization drops %s" % forbidden)

	save_store.data = normalized
	save_store._primary_was_valid = true
	save_store._needs_schema_migration = false
	save_store.set_setting("musicVolume", 0.44)
	check(save_store.flush(), "migrated settings flush successfully")
	check(save_store.flush(), "migrated settings rotate a schema v3 backup")
	save_store.begin_session("chess", "classic", ["seat_1", "seat_2"])
	save_store.record_outcome("seat_1", "chess", "win", 1, 0, 0, {}, "disk-exclusion")
	save_store.save_state("chess", "seat_1", {"gameId":"chess", "modeId":"classic", "phase":"playing"}, "", true)
	check(save_store.flush(), "settings flush succeeds after an in-memory game result")
	var persisted_text := FileAccess.get_file_as_string(save_path)
	check(not persisted_text.contains("disk-exclusion"), "session result identifiers never enter the settings file")
	for forbidden in forbidden_sections:
		check(not persisted_text.contains("\"%s\"" % forbidden), "settings file does not contain the %s section" % forbidden)

	var corrupt_file := FileAccess.open(str(save_paths.save), FileAccess.WRITE)
	corrupt_file.store_string("{broken")
	corrupt_file.close()
	save_store._primary_was_valid = false
	var recovered: Dictionary = save_store._load()
	check(int(recovered.get("schemaVersion", 0)) == 4, "corrupt primary recovers a schema v4 settings backup")
	check(
		recovered.get("settings") is Dictionary
		and is_equal_approx(float(recovered.settings.get("musicVolume", -1.0)), 0.44),
		"corrupt primary restores the latest settings values"
	)
	for forbidden in forbidden_sections:
		check(not recovered.has(forbidden), "corrupt-save recovery does not revive %s" % forbidden)
	save_store.end_session()
	save_store.data = save_store._default_data()
	save_store._needs_schema_migration = false
	check(save_store.flush(), "save store can be reset after failure tests")
