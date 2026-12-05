extends SceneTree

var failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _run() -> void:
	check(ClassDB.class_exists("BathFluidWorld"), "BathFluidWorld is registered")
	if not ClassDB.class_exists("BathFluidWorld"):
		_finish()
		return
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/water_bath.json"))
	var tuning_file: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/tuning.json"))
	var level: Dictionary = catalog.levels[0]
	var tuning: Dictionary = tuning_file.games.water_bath
	var world: Variant = ClassDB.instantiate("BathFluidWorld")
	var configured: Dictionary = world.configure(level, tuning)
	check(bool(configured.get("ok", false)), "native world configures: %s" % str(configured.get("message", "")))
	if not bool(configured.get("ok", false)):
		_finish()
		return
	var initial: PackedFloat32Array = world.get_particles()
	var source_total := 0
	for source in level.sources:
		source_total += int(source.count)
	check(initial.size() == source_total * 5, "native source spawns the declared particle count")
	check(world.get_terrain_size() == Vector2i(int(level.world.gridWidth), int(level.world.gridHeight)), "native terrain dimensions match")
	var terrain_before: PackedByteArray = world.get_terrain()
	check(terrain_before.size() == int(level.world.gridWidth) * int(level.world.gridHeight), "native terrain mask is complete")
	var opening: Array = level.hintSteps[0].points[0]
	var center := Vector2(float(opening[0]), float(opening[1]))
	var from := center - Vector2(0, 0.5)
	var to := center + Vector2(0, 0.5)
	check(world.cut_segment(from, to, float(tuning.digRadius), false), "native cut removes dirt from the authored opening")
	var terrain_after: PackedByteArray = world.get_terrain()
	check(terrain_after.count(1) < terrain_before.count(1) and terrain_after.count(2) == terrain_before.count(2), "native digging clears dirt and preserves rock")
	check(not world.cut_segment(from, to, float(tuning.digRadius), false), "native cut cannot remove the same dirt twice")
	for _tick in 12:
		world.step(1.0 / 60.0)
	var living: PackedFloat32Array = world.get_particles()
	check(living.size() > 0, "particles remain after simulation")
	check(living.size() % 5 == 0, "native particle buffer is aligned")
	var snapshot: Dictionary = world.export_state()
	check(int(snapshot.get("version", 0)) == 1, "native snapshot version is present")
	var restored: Variant = ClassDB.instantiate("BathFluidWorld")
	var restored_configured: Dictionary = restored.configure(level, tuning)
	check(bool(restored_configured.get("ok", false)), "restored world configures")
	check(restored.import_state(snapshot), "native snapshot imports")
	check(restored.get_particles().size() == living.size(), "native snapshot keeps every particle")
	check(restored.get_terrain().size() == world.get_terrain().size(), "native snapshot keeps terrain shape")
	for level_value in catalog.levels:
		var level_data: Dictionary = level_value
		var probe: Variant = ClassDB.instantiate("BathFluidWorld")
		var probe_result: Dictionary = probe.configure(level_data, tuning)
		check(bool(probe_result.get("ok", false)), "native level configures: %s %s" % [str(level_data.get("id", "")), str(probe_result.get("message", ""))])
		if not bool(probe_result.get("ok", false)):
			continue
		var expected := 0
		for source in level_data.sources:
			expected += int(source.count)
		check(probe.get_particles().size() == expected * 5, "native level spawns all particles: %s" % str(level_data.get("id", "")))
	_finish()


func _finish() -> void:
	if failures.is_empty():
		print("WATER_BATH_NATIVE_FIXTURE_OK")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)
