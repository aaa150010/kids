extends SceneTree

class FixtureWorld extends RefCounted:
	var values := PackedFloat32Array()
	var source_level: Dictionary = {}
	var mask := PackedByteArray()
	var steps := 0

	func configure(level: Dictionary, _tuning: Dictionary) -> Dictionary:
		source_level = level.duplicate(true)
		mask.resize(int(level.world.gridWidth) * int(level.world.gridHeight))
		return {"ok": true}

	func cut_segment(_from: Vector2, _to: Vector2, _radius: float, _drill: bool) -> bool:
		return true

	func step(_delta: float) -> void:
		steps += 1

	func get_particles() -> PackedFloat32Array:
		return values

	func remove_particles(ids: PackedInt32Array) -> void:
		var remaining := PackedFloat32Array()
		for offset in range(0, values.size(), 5):
			if int(values[offset + 3]) not in ids:
				remaining.append_array(values.slice(offset, offset + 5))
		values = remaining

	func set_gate(_identifier: String, _open: bool) -> void:
		pass

	func apply_tool(_kind: String, _point: Vector2) -> bool:
		return true

	func get_terrain() -> PackedByteArray:
		return mask

	func get_terrain_size() -> Vector2i:
		return Vector2i(source_level.world.gridWidth, source_level.world.gridHeight)

	func export_state() -> Dictionary:
		return {"particles": Array(values), "steps": steps}

	func import_state(value: Dictionary) -> bool:
		if not value.get("particles") is Array:
			return false
		values = PackedFloat32Array(value.particles)
		steps = int(value.get("steps", 0))
		return true


class FixtureRules extends WaterBathRules:
	func available() -> bool:
		return true

	func _make_native() -> Variant:
		return FixtureWorld.new()


const PLAYER := {"id": "bath-fixture-child", "name": "小禾", "avatar": "fox", "color": "#087fca"}
var failures: Array[String] = []
var catalog: Dictionary = {}
var tuning: Dictionary = {}


func _init() -> void:
	call_deferred("_run")


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _run() -> void:
	catalog = JSON.parse_string(FileAccess.get_file_as_string("res://content/water_bath.json"))
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/tuning.json"))
	tuning = data.games.water_bath
	check(bool(WaterBathRules.validate_catalog(catalog).ok), "water bath catalog validates")
	var malformed := catalog.duplicate(true)
	malformed.levels[0].world.width = NAN
	check(not bool(WaterBathRules.validate_catalog(malformed).ok), "nonfinite world is rejected")
	_test_counting()
	_test_avoid()
	_test_restore()
	_test_progress()
	_test_fixed_clock()
	if failures.is_empty():
		print("WATER_BATH_RULE_FIXTURE_OK")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _rules(variant: String = "normal") -> FixtureRules:
	var level_issues := WaterBathRules.validate_level(catalog.levels[0])
	check(level_issues.is_empty(), "sample level validation: %s" % "; ".join(level_issues))
	check(WaterBathRules._tuning_valid(tuning), "sample tuning validates")
	var rules := FixtureRules.new()
	var fixture_level: Dictionary = catalog.levels[0].duplicate(true)
	if variant not in fixture_level.variants:
		fixture_level.variants.append(variant)
	rules.create_session({"gameId": "water_bath", "modeId": "adventure", "players": [PLAYER], "level": fixture_level, "variant": variant, "tuning": tuning, "seed": 901})
	check(str(rules.state.phase) == "ready", "fixture starts ready: %s" % str(rules.state.get("reason", "")))
	if str(rules.state.phase) != "ready":
		for issue in level_issues:
			push_error("water bath level validation: %s" % issue)
	return rules


func _test_counting() -> void:
	var rules := _rules()
	if str(rules.state.phase) != "ready":
		return
	var duck: Dictionary = rules.state.level.ducks[0]
	rules.native.values = PackedFloat32Array([duck.x, duck.y, duck.material, 10, 0.09])
	rules.handle_input({"type": "start"})
	for step in 20:
		rules.tick(1.0 / 60.0)
	check(int(rules.state.ducks[str(duck.id)].amount) == 1, "one stationary particle only fills a duck once")
	var goal: Dictionary = rules.state.level.goal
	var particles := PackedFloat32Array()
	for identifier in int(goal.capacity):
		particles.append_array(PackedFloat32Array([float(goal.x) + 0.2, float(goal.y) + 0.2, int(goal.material), identifier + 100, 0.09]))
	rules.native.values = particles
	rules.tick(1.0 / 60.0)
	check(str(rules.state.phase) == "finished", "target can clear with zero ducks")
	check(int(rules.result().ducks) == 0, "clear status does not fabricate a duck or star")
	check(bool(rules.state.progress.levels[str(rules.state.levelId)].cleared), "zero duck clear unlocks progression")


func _test_avoid() -> void:
	var rules := _rules("avoid")
	if str(rules.state.phase) != "ready":
		return
	var duck: Dictionary = rules.state.level.ducks[0]
	var particles := PackedFloat32Array()
	for identifier in int(duck.capacity):
		particles.append_array(PackedFloat32Array([duck.x, duck.y, duck.material, identifier + 1, 0.09]))
	rules.native.values = particles
	rules.handle_input({"type": "start"})
	rules.tick(1.0 / 60.0)
	check(str(rules.state.phase) == "failed", "avoid mode fails when a duck fills")
	check(rules.state.progress.levels.is_empty(), "failed challenge does not unlock a level")


func _test_restore() -> void:
	var rules := _rules()
	if str(rules.state.phase) != "ready":
		return
	rules.native.values = PackedFloat32Array([2.0, 3.0, 0, 1, 0.09])
	rules.handle_input({"type": "start"})
	rules.tick(1.0 / 60.0)
	var saved := rules.snapshot()
	var recovered := FixtureRules.new()
	check(recovered.restore(saved), "complete snapshot restores")
	check(recovered.particles() == rules.particles(), "restored fluid state matches")
	check(recovered.state.ducks == rules.state.ducks, "duck meters persist")
	var corrupt := saved.duplicate(true)
	corrupt.fluid = {"particles": "broken"}
	check(not recovered.restore(corrupt), "corrupt fluid snapshot is rejected")
	check(recovered.particles() == rules.particles(), "failed restore leaves previous fluid state intact")
	corrupt = saved.duplicate(true)
	corrupt.elapsed = INF
	check(not recovered.restore(corrupt), "infinite clock is rejected")
	check(WaterBathRules.progress_from_snapshot(saved, "different-child").levels.is_empty(), "progress does not leak to another child")


func _test_progress() -> void:
	var first := {"levels": {"level-a": {"cleared": true, "ducks": 1, "bestScore": 600, "variants": {"normal": {"cleared": true, "ducks": 1}}}}, "collections": ["first"]}
	var second := {"levels": {"level-a": {"cleared": false, "ducks": 3, "bestScore": 800, "variants": {"avoid": {"cleared": true, "ducks": 0}}}}, "collections": ["second"]}
	var merged := WaterBathRules.merge_progress(first, second)
	check(bool(merged.levels["level-a"].cleared) and int(merged.levels["level-a"].ducks) == 3, "progress merge keeps clear and best ducks")
	check(merged.levels["level-a"].variants.size() == 2 and merged.collections.size() == 2, "variants and collections merge without loss")
	check(first.levels["level-a"].variants.size() == 1, "merge does not mutate source data")


func _test_fixed_clock() -> void:
	var rules := _rules()
	if str(rules.state.phase) != "ready":
		return
	rules.handle_input({"type": "start"})
	rules.native.values = PackedFloat32Array([2.0, 3.0, 0, 1, 0.09])
	rules.tick(60.0)
	check(int(rules.state.tick) <= int(tuning.maxCatchupSteps), "long frame cannot replay background minutes")
	rules.clear_accumulator()
	var clock := int(rules.state.tick)
	rules.tick(0)
	check(int(rules.state.tick) == clock, "pause does not advance rules")
