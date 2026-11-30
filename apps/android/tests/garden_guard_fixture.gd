extends RefCounted

const RULES_SCRIPT := preload("res://src/games/garden_guard_rules.gd")


func run(content, check: Callable) -> void:
	var data: Dictionary = content.garden_guard_data
	check.call(not data.is_empty(), "GardenGuard content is loaded")
	if data.is_empty():
		return
	var levels_value: Variant = data.get("levels", [])
	check.call(levels_value is Array and levels_value.size() == 12, "GardenGuard has twelve levels")
	if not levels_value is Array or levels_value.is_empty():
		return
	var level: Dictionary = levels_value[0].duplicate(true)
	var player := {
		"id": "garden-fixture-child",
		"name": "小桃",
		"age": 8,
		"avatar": "🦊",
		"color": "#71516b",
	}
	var rules = RULES_SCRIPT.new()
	rules.set_content(data)
	var state: Dictionary = rules.create_session({
		"gameId": "garden_guard",
		"modeId": "adventure",
		"players": [player],
		"levelId": 1,
		"level": level,
		"difficulty": "normal",
		"seed": 3011,
	})
	check.call(str(state.get("phase", "")) == "playing", "GardenGuard first level starts playing")
	check.call(int(state.get("rows", 0)) == 5 and int(state.get("columns", 0)) == 9, "GardenGuard starts on a five by nine lawn")
	check.call(int(state.get("sun", 0)) == 175, "GardenGuard first level starts with authored sun")
	check.call(state.get("spawnQueue") is Array and state.spawnQueue.size() > 0, "GardenGuard builds a fixed enemy schedule")
	var before_plant := int(state.get("sun", 0))
	var planted: Dictionary = rules.plant_at(0, 1, "sun_peach")
	check.call(bool(planted.get("ok", false)), "GardenGuard can plant an allowed producer")
	check.call(int(state.get("sun", 0)) == before_plant - 50, "GardenGuard planting spends sun")
	check.call(state.get("plants") is Array and state.plants.size() == 1, "GardenGuard keeps the planted entity")
	check.call(not bool(rules.plant_at(0, 1, "pea_sprout").get("ok", true)), "GardenGuard rejects a second plant on the same cell")
	var snapshot: Dictionary = rules.snapshot()
	var restored = RULES_SCRIPT.new()
	restored.set_content(data)
	check.call(restored.restore(snapshot), "GardenGuard snapshot restores")
	check.call(restored.state.get("plants") is Array and restored.state.plants.size() == 1, "GardenGuard restore keeps plants")
	var bad_version: Dictionary = snapshot.duplicate(true)
	bad_version.gardenGuardVersion = 999
	check.call(not restored.restore(bad_version), "GardenGuard rejects an unsupported snapshot version")
