extends Node

const PLAYER_ONE := {
	"id": "arcade-plus-one",
	"name": "甲",
	"avatar": "🦊",
	"color": "#d56c29",
}
const PLAYER_TWO := {
	"id": "arcade-plus-two",
	"name": "乙",
	"avatar": "🐼",
	"color": "#2878c8",
}

var failures: Array[String] = []


func _ready() -> void:
	var root := ProjectSettings.globalize_path("res://").path_join("../..").simplify_path()
	var rhythm = _read_json(root.path_join("content-src/data/rhythm.json"))
	var breakout = _read_json(root.path_join("content-src/data/breakout.json"))
	var bubble = _read_json(root.path_join("content-src/data/bubble.json"))
	var pinball = _read_json(root.path_join("content-src/data/pinball.json"))
	var air_hockey = _read_json(root.path_join("content-src/data/air_hockey.json"))
	_check_catalog("rhythm", RhythmRules.validate_catalog(rhythm))
	_check_catalog("breakout", BreakoutRules.validate_catalog(breakout))
	_check_catalog("bubble", BubbleRules.validate_catalog(bubble))
	_check_catalog("pinball", PinballRules.validate_catalog(pinball))
	var air_catalog := AirHockeyRules.validate_catalog(air_hockey)
	_check_catalog("air hockey", air_catalog)
	var practice_arenas: Array = air_catalog.get("validArenas", []).filter(func(arena: Dictionary): return str(arena.get("mode", "")) == "practice")
	var practice_arena: Dictionary = practice_arenas[0] if not practice_arenas.is_empty() else {}
	_check_snapshot(
		"rhythm",
		RhythmRules.new(),
		{
			"gameId": "rhythm", "modeId": "adventure", "players": [PLAYER_ONE],
			"levelId": 1, "levelNumber": 1, "chart": rhythm.charts[0], "seed": 71,
		}
	)
	_check_snapshot(
		"breakout",
		BreakoutRules.new(),
		{
			"gameId": "breakout", "modeId": "adventure", "players": [PLAYER_ONE],
			"levelId": 1, "level": breakout.levels[0], "seed": 72,
		}
	)
	_check_snapshot(
		"bubble",
		BubbleRules.new(),
		{
			"gameId": "bubble", "modeId": "adventure", "players": [PLAYER_ONE],
			"levelId": 1, "level": bubble.levels[0], "colors": bubble.colors, "seed": 73,
		}
	)
	_check_snapshot(
		"pinball",
		PinballRules.new(),
		{
			"gameId": "pinball", "modeId": "adventure", "players": [PLAYER_ONE],
			"levelId": 1, "level": pinball.tables[0], "seed": 74,
		}
	)
	_check_snapshot(
		"air hockey",
		AirHockeyRules.new(),
		{
			"gameId": "air_hockey", "modeId": "practice", "players": [PLAYER_ONE],
			"levelId": 1, "arena": practice_arena, "seed": 75,
		}
	)
	var field = RhythmField.new()
	var stream: AudioStreamWAV = field.call("_build_chart_stream", rhythm.charts[0])
	if stream == null or stream.get_length() < 40.0:
		failures.append("rhythm 完整曲目生成过短")
	elif not _has_nonzero_byte(stream.data):
		failures.append("rhythm 完整曲目没有音频采样")
	field.free()
	var breakout_rules = BreakoutRules.new()
	breakout_rules.create_session({
		"gameId": "breakout", "modeId": "adventure", "players": [PLAYER_ONE],
		"levelId": 1, "level": breakout.levels[0], "seed": 76,
	})
	for _tick_index in 150:
		breakout_rules.tick(ArcadePhysics.STEP_DELTA)
	breakout_rules.call("_split_balls")
	if int(breakout_rules.state.get("balls", []).size()) < 2:
		failures.append("breakout 多球没有生成第二颗球")
	var breakout_saved: Dictionary = breakout_rules.snapshot()
	if not BreakoutRules.new().restore(breakout_saved):
		failures.append("breakout 多球快照无法恢复")
	var bubble_rules = BubbleRules.new()
	bubble_rules.create_session({
		"gameId": "bubble", "modeId": "adventure", "players": [PLAYER_ONE],
		"levelId": 1, "level": bubble.levels[0], "colors": bubble.colors, "seed": 77,
	})
	var before_pressure: int = (bubble_rules.state.board as Array).size()
	bubble_rules.state.pressureCounter = maxi(0, int(bubble_rules.state.pressureEvery) - 1)
	bubble_rules.call("_apply_ceiling_pressure")
	if (bubble_rules.state.board as Array).size() <= before_pressure:
		failures.append("bubble 顶棚下压没有加入新泡泡")
	var pressure_snapshot: Dictionary = bubble_rules.snapshot()
	if not BubbleRules.new().restore(pressure_snapshot):
		failures.append("bubble 顶棚下压后的快照无法恢复")
	var pinball_rules = PinballRules.new()
	pinball_rules.create_session({
		"gameId": "pinball", "modeId": "adventure", "players": [PLAYER_ONE],
		"levelId": 1, "level": pinball.tables[0], "seed": 78,
	})
	if (pinball_rules.state.get("slingshotHits", []) as Array).size() != 2:
		failures.append("pinball 没有初始化两座弹弓")
	if int(pinball_rules.state.get("kickbackCharges", 0)) < 1:
		failures.append("pinball 没有初始化落球回弹器")
	pinball_rules.call("_spawn_extra_ball", Vector2(0.5, 0.3))
	if (pinball_rules.state.get("extraBalls", []) as Array).is_empty():
		failures.append("pinball 星盘没有生成第二颗弹珠")
	if not PinballRules.new().restore(pinball_rules.snapshot()):
		failures.append("pinball 多球快照无法恢复")
	var air_rules = AirHockeyRules.new()
	air_rules.create_session({
		"gameId": "air_hockey", "modeId": "practice", "players": [PLAYER_ONE],
		"levelId": 1, "arena": practice_arena, "seed": 79,
	})
	for _tick_index in 12:
		air_rules.tick(0.1)
	if (air_rules.state.get("puck", {}) as Dictionary).is_empty():
		failures.append("air hockey 固定发球机没有发球")
	if failures.is_empty():
		print("ARCADE_PLUS_FIXTURE_OK")
		get_tree().quit(0)
		return
	for failure in failures:
		push_error(failure)
	get_tree().quit(1)


func _read_json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		failures.append("无法读取 %s" % path)
		return {}
	return parsed


func _check_catalog(label: String, result: Dictionary) -> void:
	if not bool(result.get("ok", false)):
		failures.append("%s 内容失败：%s" % [label, str(result.get("issues", result.get("message", "")))] )


func _check_snapshot(label: String, rules, context: Dictionary) -> void:
	var state: Dictionary = rules.create_session(context)
	if str(state.get("phase", "")) != "playing":
		failures.append("%s 无法开始：%s" % [label, str(state.get("reason", ""))])
		return
	var saved: Dictionary = rules.snapshot()
	var restored = rules.get_script().new()
	if not restored.restore(saved):
		failures.append("%s 快照无法恢复" % label)


func _has_nonzero_byte(data: PackedByteArray) -> bool:
	for index in mini(data.size(), 4096):
		if data[index] != 0:
			return true
	return false
