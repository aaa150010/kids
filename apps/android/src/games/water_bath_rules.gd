class_name WaterBathRules
extends GameSession

const VERSION := 1
const VARIANTS := ["normal", "avoid", "upside_down", "driller", "melody", "guest_star", "duck_swap"]
const MATERIALS := [0, 1, 2, 3, 4]
const NATIVE_METHODS := ["configure", "cut_segment", "step", "get_particles", "remove_particles", "set_gate", "apply_tool", "export_state", "import_state", "get_terrain", "get_terrain_size"]

var native: Variant = null
var _accumulator := 0.0
var _dry_clock := 0.0
var _particle_cache := PackedFloat32Array()
var _previous_positions: Dictionary = {}
var _native_status: Dictionary = {}


static func validate_catalog(value: Variant) -> Dictionary:
	var issues: Array[String] = []
	if not value is Dictionary or int(value.get("version", 0)) != VERSION:
		return {"ok": false, "issues": ["water_bath.json 版本不受支持"], "levels": []}
	if not value.get("levels") is Array or not value.get("chapters") is Array:
		return {"ok": false, "issues": ["缺少章节或关卡数组"], "levels": []}
	var chapters := {}
	for chapter_value in value.chapters:
		if not chapter_value is Dictionary or str(chapter_value.get("id", "")).is_empty():
			issues.append("章节必须有 id")
			continue
		var identifier := str(chapter_value.id)
		if chapters.has(identifier):
			issues.append("章节 id 重复：%s" % identifier)
		chapters[identifier] = true
	var ids := {}
	var valid_levels: Array = []
	for level_value in value.levels:
		var level_issues := validate_level(level_value)
		if not level_issues.is_empty():
			issues.append_array(level_issues)
			continue
		var level: Dictionary = level_value
		var identifier := str(level.id)
		if ids.has(identifier) or not chapters.has(str(level.get("chapter", ""))):
			issues.append("关卡 id 重复或章节不存在：%s" % identifier)
			continue
		ids[identifier] = true
		valid_levels.append(level)
	return {"ok": issues.is_empty(), "issues": issues, "levels": valid_levels}


static func validate_level(value: Variant) -> Array[String]:
	var issues: Array[String] = []
	if not value is Dictionary:
		return ["洗澡关卡必须是对象"]
	var identifier := str(value.get("id", ""))
	if identifier.is_empty() or str(value.get("title", "")).strip_edges().is_empty():
		issues.append("洗澡关卡缺少 id 或标题")
	var world_value: Variant = value.get("world")
	if not world_value is Dictionary:
		return ["%s 缺少世界尺寸" % identifier]
	var width := _number(world_value.get("width"), -1.0)
	var height := _number(world_value.get("height"), -1.0)
	var grid_width := _number(world_value.get("gridWidth"), -1.0)
	var grid_height := _number(world_value.get("gridHeight"), -1.0)
	if width < 4.0 or width > 40.0 or height < 4.0 or height > 80.0:
		issues.append("%s 世界尺寸超出范围" % identifier)
		return issues
	if grid_width < 32 or grid_width > 512 or grid_height < 32 or grid_height > 1024 or grid_width * grid_height > 262144:
		issues.append("%s 地形尺寸超出范围" % identifier)
		return issues
	if not value.get("terrain") is Dictionary or not value.terrain.get("rectangles") is Array:
		issues.append("%s 缺少地形" % identifier)
	else:
		for rectangle in value.terrain.rectangles:
			if not _rect_valid(rectangle, width, height) or str(rectangle.get("material", "")) not in ["air", "dirt", "rock", "algae", "heat", "ice"]:
				issues.append("%s 地形矩形不合法" % identifier)
	var total := 0
	if not value.get("sources") is Array or value.sources.is_empty():
		issues.append("%s 缺少流体来源" % identifier)
	else:
		for source in value.sources:
			if not _rect_valid(source, width, height) or not _material_valid(source.get("material")):
				issues.append("%s 流体来源不合法" % identifier)
				continue
			var count := _number(source.get("count"), -1)
			if count != floor(count) or count < 1 or count > 8000:
				issues.append("%s 初始水量不合法" % identifier)
			total += int(count)
	if total > 8000:
		issues.append("%s 初始粒子总数超过上限" % identifier)
	var goal_value: Variant = value.get("goal")
	if not _rect_valid(goal_value, width, height):
		issues.append("%s 缺少有效终点" % identifier)
	elif not _material_valid(goal_value.get("material")) or _number(goal_value.get("capacity"), 0) <= 0:
		issues.append("%s 终点材料或计量不合法" % identifier)
	var duck_ids := {}
	if not value.get("ducks") is Array or value.ducks.size() > 32:
		issues.append("%s 小鸭数组不合法" % identifier)
	else:
		for duck in value.ducks:
			if not duck is Dictionary:
				issues.append("%s 小鸭不是对象" % identifier)
				continue
			var duck_id := str(duck.get("id", ""))
			var point := Vector2(_number(duck.get("x"), -1), _number(duck.get("y"), -1))
			if duck_id.is_empty() or duck_ids.has(duck_id) or not Rect2(0, 0, width, height).has_point(point) or not _material_valid(duck.get("material")) or _number(duck.get("radius"), 0) <= 0 or _number(duck.get("capacity"), 0) <= 0:
				issues.append("%s 小鸭定义不合法" % identifier)
			duck_ids[duck_id] = true
	var device_ids := {}
	if not value.get("devices", []) is Array:
		issues.append("%s 机关数组不合法" % identifier)
	else:
		for device in value.get("devices", []):
			if not _rect_valid(device, width, height):
				issues.append("%s 机关位置不合法" % identifier)
				continue
			var device_id := str(device.get("id", ""))
			if device_id.is_empty() or device_ids.has(device_id) or str(device.get("type", "")) not in ["gate", "fan", "pipe"]:
				issues.append("%s 机关定义不合法" % identifier)
			device_ids[device_id] = true
	if not value.get("variants", []) is Array or value.get("variants", []).is_empty():
		issues.append("%s 缺少挑战列表" % identifier)
	else:
		for variant in value.variants:
			if str(variant) not in VARIANTS:
				issues.append("%s 挑战类型不受支持" % identifier)
	if not value.get("hintSteps", []) is Array:
		issues.append("%s 提示步骤必须是数组" % identifier)
	return issues


static func _number(value: Variant, fallback: float) -> float:
	return float(value) if (value is int or value is float) and is_finite(float(value)) else fallback


static func _material_valid(value: Variant) -> bool:
	var number := _number(value, -1)
	return number == floor(number) and int(number) in MATERIALS


static func _rect_valid(value: Variant, width: float, height: float) -> bool:
	if not value is Dictionary:
		return false
	var point := Vector2(_number(value.get("x"), -1), _number(value.get("y"), -1))
	var dimensions := Vector2(_number(value.get("width"), -1), _number(value.get("height"), -1))
	return point.x >= 0 and point.y >= 0 and dimensions.x > 0 and dimensions.y > 0 and point.x + dimensions.x <= width + 0.001 and point.y + dimensions.y <= height + 0.001


func available() -> bool:
	return ClassDB.class_exists("BathFluidWorld") and ClassDB.can_instantiate("BathFluidWorld")


func _make_native() -> Variant:
	if not available():
		return null
	var instance: Variant = ClassDB.instantiate("BathFluidWorld")
	for method in NATIVE_METHODS:
		if not instance.has_method(method):
			return null
	return instance


func create_session(context: Dictionary) -> Dictionary:
	var progress_value: Variant = context.get("progress", state.get("progress", {"levels": {}, "collections": []}))
	var progress: Dictionary = progress_value.duplicate(true) if _progress_valid(progress_value) else {"levels": {}, "collections": []}
	super.create_session(context)
	state.merge({"bathVersion": VERSION, "gameId": "water_bath", "modeId": "adventure", "phase": "invalid", "reason": "", "progress": progress}, true)
	if not state.get("players") is Array or state.players.size() != 1:
		state.reason = "这款游戏是单人玩法。"
		return state
	var issues := validate_level(context.get("level"))
	var variant := str(context.get("variant", "normal"))
	if not issues.is_empty() or variant not in context.get("level", {}).get("variants", []):
		state.reason = "这一关的内容不完整。"
		return state
	var level := _variant_level(context.level, variant)
	var tuning_value: Variant = context.get("tuning", {})
	if not tuning_value is Dictionary or not _tuning_valid(tuning_value):
		state.reason = "流体参数尚未装入。"
		return state
	var instance: Variant = _make_native()
	if instance == null:
		state.phase = "unavailable"
		state.reason = "流体内核尚未编译，请先准备原生扩展。"
		return state
	var parameters: Dictionary = tuning_value.duplicate(true)
	if variant == "upside_down":
		parameters.gravity = -absf(float(parameters.get("gravity", 9.8)))
	var configured: Dictionary = instance.configure(level, parameters)
	if not bool(configured.get("ok", false)):
		state.reason = str(configured.get("message", "这一关的流体初始化失败。"))
		return state
	native = instance
	var ducks := {}
	for duck in level.ducks:
		ducks[str(duck.id)] = {"amount": 0, "complete": false, "destroyed": false, "seen": {}}
	var gates := {}
	for device in level.get("devices", []):
		if str(device.get("type", "")) == "gate":
			gates[str(device.id)] = bool(device.get("open", false))
	state.merge({
		"phase": "ready", "levelId": str(level.id), "level": level, "variant": variant,
		"tuning": parameters, "ducks": ducks, "gates": gates,
		"goalAmount": 0, "elapsed": 0.0, "tick": 0, "cameraY": 0.0,
		"rushStarted": false, "hintIndex": 0, "toolsUsed": 0, "digCount": 0,
		"melodyIndex": 0, "goalSeen": {}, "reason": "", "score": 0,
	}, true)
	_dry_clock = 0.0
	clear_accumulator()
	_refresh_particles()
	_refresh_native_status()
	return state


static func _tuning_valid(value: Dictionary) -> bool:
	var step_limit := _number(value.get("maxCatchupSteps"), 0)
	return _number(value.get("physicsHz"), 0) == 60 and _number(value.get("particleRadius"), 0) > 0 and _number(value.get("digRadius"), 0) > 0 and step_limit >= 1 and step_limit <= 12 and step_limit == floor(step_limit) and _number(value.get("cameraHeight"), 0) > 0


static func _variant_level(source: Dictionary, variant: String) -> Dictionary:
	var level := source.duplicate(true)
	var ducks: Array = level.get("ducks", [])
	level.ducks = ducks if variant == "melody" else ducks.slice(0, 6 if level.has("rush") else 3)
	if variant == "upside_down":
		var width := float(level.world.width)
		var height := float(level.world.height)
		for collection in [level.terrain.rectangles, level.sources, level.get("devices", []), [level.goal]]:
			for rectangle in collection:
				rectangle.x = width - float(rectangle.x) - float(rectangle.width)
				rectangle.y = height - float(rectangle.y) - float(rectangle.height)
				if rectangle.has("toX"):
					rectangle.toX = width - float(rectangle.toX)
					rectangle.toY = height - float(rectangle.toY)
		for duck in level.ducks:
			duck.x = width - float(duck.x)
			duck.y = height - float(duck.y)
	elif variant == "guest_star":
		var previous := int(level.goal.material)
		var replacement := 2 if previous == 0 else 0
		level.goal.material = replacement
		level.character = "allie" if replacement == 2 else "swampy"
		for source_value in level.sources:
			if int(source_value.material) == previous:
				source_value.material = replacement
		for duck in level.ducks:
			duck.material = replacement
	elif variant == "duck_swap":
		for duck in level.ducks:
			duck.material = 1 if int(level.goal.material) == 0 else 0
	var overrides_value: Variant = source.get("variantOverrides", {}).get(variant, {})
	if overrides_value is Dictionary:
		level.merge(overrides_value.duplicate(true), true)
	return level


func handle_input(action: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) not in ["ready", "playing"] or native == null:
		return {"ok": false, "changed": false, "message": str(state.get("reason", "这一关已经结束。"))}
	match str(action.get("type", "")):
		"dig":
			var from_point := _point(action.get("from"))
			var to_point := _point(action.get("to"))
			if not _point_inside(from_point) or not _point_inside(to_point):
				return {"ok": false, "changed": false}
			var radius := float(state.tuning.digRadius)
			var changed: bool = native.cut_segment(from_point, to_point, radius, str(state.variant) == "driller")
			if changed:
				_refresh_native_status()
				_start_flow()
				state.digCount = int(state.digCount) + 1
			return {"ok": true, "changed": changed, "finished": bool(action.get("finished", false))}
		"start":
			_start_flow()
			return {"ok": true, "changed": true}
		"gate":
			var identifier := str(action.get("id", ""))
			if not state.gates.has(identifier):
				return {"ok": false, "changed": false}
			if str(state.variant) == "driller":
				_finish(false, "钻岩挑战中不能切换机关，再试一次。")
				return {"ok": true, "changed": true}
			state.gates[identifier] = not bool(state.gates[identifier])
			native.set_gate(identifier, state.gates[identifier])
			_start_flow()
			return {"ok": true, "changed": true}
		"tool":
			var point := _point(action.get("point"))
			var kind := str(action.get("kind", ""))
			if not _point_inside(point) or kind not in ["vacuum", "dropper", "absorber"]:
				return {"ok": false, "changed": false}
			var changed: bool = native.apply_tool(kind, point)
			if changed:
				state.toolsUsed = int(state.toolsUsed) + 1
				_start_flow()
			return {"ok": changed, "changed": changed}
		"hint":
			var steps: Array = state.level.get("hintSteps", [])
			if steps.is_empty():
				return {"ok": false, "changed": false, "message": "先看看水源，再看看终点需要哪种水。"}
			var index := mini(int(state.hintIndex), steps.size() - 1)
			state.hintIndex = mini(index + 1, steps.size())
			var step: Variant = steps[index]
			var message := str(step.get("text", "")) if step is Dictionary else str(step)
			return {"ok": true, "changed": true, "message": message}
	return {"ok": false, "changed": false}


func _start_flow() -> void:
	state.phase = "playing"
	state.rushStarted = state.level.has("rush")


func _point_inside(point: Vector2) -> bool:
	return is_finite(point.x) and is_finite(point.y) and Rect2(0, 0, float(state.level.world.width), float(state.level.world.height)).has_point(point)


static func _point(value: Variant) -> Vector2:
	if value is Vector2:
		return value
	if value is Array and value.size() == 2:
		return Vector2(_number(value[0], -1), _number(value[1], -1))
	return Vector2(-1, -1)


func tick(delta: float) -> bool:
	if native == null or str(state.get("phase", "")) != "playing" or not is_finite(delta) or delta <= 0:
		return false
	var fixed_step := 1.0 / float(state.tuning.physicsHz)
	var max_steps := int(state.tuning.maxCatchupSteps)
	_accumulator = minf(_accumulator + delta, fixed_step * max_steps)
	var changed := false
	while _accumulator >= fixed_step and str(state.phase) == "playing":
		_accumulator -= fixed_step
		native.step(fixed_step)
		state.tick = int(state.tick) + 1
		state.elapsed = float(state.elapsed) + fixed_step
		_refresh_particles()
		_refresh_native_status()
		_measure_targets()
		if state.level.has("rush") and str(state.phase) == "playing":
			_update_camera(fixed_step)
		_check_failure(fixed_step)
		changed = true
	return changed


func clear_accumulator() -> void:
	_accumulator = 0.0
	_previous_positions.clear()


func _refresh_particles() -> void:
	_particle_cache = native.get_particles() if native != null else PackedFloat32Array()


func particles() -> PackedFloat32Array:
	return _particle_cache


func _refresh_native_status() -> void:
	_native_status = native.get_status() if native != null and native.has_method("get_status") else {}


func terrain_revision() -> int:
	return int(_native_status.get("terrainRevision", 0))


func terrain() -> PackedByteArray:
	return native.get_terrain() if native != null else PackedByteArray()


func terrain_size() -> Vector2i:
	return native.get_terrain_size() if native != null else Vector2i.ZERO


func _measure_targets() -> void:
	var removed := PackedInt32Array()
	var positions := {}
	var teleported := {}
	var teleported_ids: Variant = _native_status.get("lastTeleportedIDs", [])
	if teleported_ids is Array:
		for identifier in teleported_ids:
			teleported[int(identifier)] = true
	var goal: Dictionary = state.level.goal
	var goal_rect := Rect2(float(goal.x), float(goal.y), float(goal.width), float(goal.height))
	var duck_definitions: Array = state.level.ducks
	for offset in range(0, _particle_cache.size(), 5):
		var point := Vector2(_particle_cache[offset], _particle_cache[offset + 1])
		var material := int(_particle_cache[offset + 2])
		var identifier := int(_particle_cache[offset + 3])
		var previous: Vector2 = _previous_positions.get(identifier, point)
		if teleported.has(identifier):
			previous = point
		positions[identifier] = point
		for duck_value in duck_definitions:
			var duck: Dictionary = duck_value
			var entry: Dictionary = state.ducks[str(duck.id)]
			if bool(entry.complete) or bool(entry.destroyed) or entry.seen.has(str(identifier)):
				continue
			var center := Vector2(float(duck.x), float(duck.y))
			var closest := Geometry2D.get_closest_point_to_segment(center, previous, point)
			if center.distance_squared_to(closest) > pow(float(duck.radius), 2):
				continue
			if material != int(duck.material):
				if material in [1, 3]:
					entry.destroyed = true
				continue
			if str(state.variant) == "melody" and int(duck.get("order", 0)) != int(state.melodyIndex) + 1:
				continue
			entry.seen[str(identifier)] = true
			entry.amount = mini(int(entry.amount) + 1, int(duck.capacity))
			if int(entry.amount) >= int(duck.capacity):
				entry.complete = true
				if str(state.variant) == "melody":
					state.melodyIndex = int(state.melodyIndex) + 1
				if str(state.variant) == "avoid":
					_finish(false, "这次要避开小鸭，重新规划水路吧。")
					return
		if _segment_hits_rect(previous, point, goal_rect):
			if not state.goalSeen.has(str(identifier)):
				state.goalSeen[str(identifier)] = true
				removed.append(identifier)
				if material == int(goal.material):
					state.goalAmount = int(state.goalAmount) + 1
				elif material in [1, 3] and int(goal.material) != material:
					native.remove_particles(removed)
					_finish(false, "终点收到了不合适的水，再试一次。")
					return
	_previous_positions = positions
	if not removed.is_empty():
		native.remove_particles(removed)
		_refresh_particles()
	var enough_water := int(state.goalAmount) >= int(goal.capacity)
	var enough_notes := str(state.variant) != "melody" or int(state.melodyIndex) >= duck_definitions.size()
	if enough_water and enough_notes:
		_finish(true, "水路接通了！")


static func _segment_hits_rect(from_point: Vector2, to_point: Vector2, rectangle: Rect2) -> bool:
	if rectangle.has_point(from_point) or rectangle.has_point(to_point):
		return true
	var corners := [rectangle.position, Vector2(rectangle.end.x, rectangle.position.y), rectangle.end, Vector2(rectangle.position.x, rectangle.end.y)]
	for index in 4:
		if Geometry2D.segment_intersects_segment(from_point, to_point, corners[index], corners[(index + 1) % 4]) != null:
			return true
	return false


func _update_camera(delta: float) -> void:
	var view_height := float(state.tuning.cameraHeight)
	var maximum := maxf(0, float(state.level.world.height) - view_height)
	var speed := _number(state.level.rush.get("speed"), 0.5)
	state.cameraY = minf(maximum, float(state.cameraY) + speed * delta)
	var discarded := PackedInt32Array()
	for offset in range(0, _particle_cache.size(), 5):
		if _particle_cache[offset + 1] < float(state.cameraY) - 0.3:
			discarded.append(int(_particle_cache[offset + 3]))
	if not discarded.is_empty():
		native.remove_particles(discarded)
		_refresh_particles()


func _check_failure(delta: float) -> void:
	if str(state.phase) != "playing":
		return
	var available_count := _particle_cache.size() / 5
	var reservoir: Variant = _native_status.get("reservoir", {})
	if reservoir is Dictionary:
		for amount in reservoir.values():
			available_count += int(amount)
	if available_count == 0:
		_dry_clock += delta
	else:
		_dry_clock = 0
	if _dry_clock >= float(state.tuning.get("dryFailureSeconds", 1.5)):
		_finish(false, "水暂时用完了，可以重新试一条路线。")
	elif float(state.elapsed) >= float(state.tuning.get("maxLevelSeconds", 600)):
		_finish(false, "先歇一会儿，再来试试新的水路。")


func result() -> Dictionary:
	if str(state.get("phase", "")) not in ["finished", "failed"]:
		return {}
	var collected := 0
	for entry in state.ducks.values():
		collected += 1 if bool(entry.get("complete", false)) else 0
	return {"cleared": str(state.phase) == "finished", "ducks": collected, "totalDucks": state.ducks.size(), "score": int(state.score), "reason": str(state.reason)}


func _finish(cleared: bool, reason: String) -> void:
	state.phase = "finished" if cleared else "failed"
	state.reason = reason
	var collected := 0
	for entry in state.ducks.values():
		collected += 1 if bool(entry.complete) else 0
	state.score = int(state.goalAmount) + collected * 100 + (500 if cleared else 0)
	if not cleared:
		return
	var levels: Dictionary = state.progress.get("levels", {})
	var entry: Dictionary = levels.get(str(state.levelId), {"cleared": false, "ducks": 0, "bestScore": 0, "variants": {}})
	var variant: Dictionary = entry.variants.get(str(state.variant), {"cleared": false, "ducks": 0})
	variant.cleared = true
	variant.ducks = maxi(int(variant.ducks), collected)
	entry.variants[str(state.variant)] = variant
	if str(state.variant) == "normal":
		entry.cleared = true
		entry.ducks = maxi(int(entry.ducks), collected)
	entry.bestScore = maxi(int(entry.bestScore), int(state.score))
	levels[str(state.levelId)] = entry
	state.progress.levels = levels
	var collections: Array = state.progress.get("collections", [])
	if collected == state.ducks.size() and collected > 0:
		var collection_id := "%s:%s" % [str(state.levelId), str(state.variant)]
		if collection_id not in collections:
			collections.append(collection_id)
	state.progress.collections = collections


func snapshot() -> Dictionary:
	if native == null or str(state.get("phase", "")) not in ["ready", "playing", "finished", "failed"]:
		return {}
	var value := super.snapshot()
	value.fluid = native.export_state()
	value.dryClock = _dry_clock
	return value


func restore(value: Dictionary) -> bool:
	if int(value.get("bathVersion", 0)) != VERSION or str(value.get("gameId", "")) != "water_bath" or str(value.get("modeId", "")) != "adventure":
		return false
	if not validate_level(value.get("level")).is_empty() or str(value.get("variant", "")) not in VARIANTS or str(value.get("levelId", "")) != str(value.level.id):
		return false
	if str(value.get("phase", "")) not in ["ready", "playing", "finished", "failed"] or not value.get("fluid") is Dictionary:
		return false
	if not value.get("tuning") is Dictionary or not _tuning_valid(value.tuning) or not _progress_valid(value.get("progress")):
		return false
	if not value.get("players") is Array or value.players.size() != 1 or not value.get("ducks") is Dictionary or not value.get("gates") is Dictionary or not value.get("goalSeen") is Dictionary:
		return false
	for key in ["goalAmount", "elapsed", "tick", "cameraY", "hintIndex", "toolsUsed", "digCount", "melodyIndex", "score", "dryClock"]:
		if _number(value.get(key), -1) < 0:
			return false
	if float(value.cameraY) > maxf(0, float(value.level.world.height) - float(value.tuning.cameraHeight)) + 0.001:
		return false
	if value.ducks.size() != value.level.ducks.size():
		return false
	for duck in value.level.ducks:
		var entry: Variant = value.ducks.get(str(duck.id))
		if not entry is Dictionary or not entry.get("seen") is Dictionary or _number(entry.get("amount"), -1) < 0 or _number(entry.get("amount"), -1) > float(duck.capacity):
			return false
		if not entry.get("complete") is bool or not entry.get("destroyed") is bool or bool(entry.complete) != (int(entry.amount) >= int(duck.capacity)):
			return false
	var probe := GameSession.new()
	if not probe.restore(value):
		return false
	var instance: Variant = _make_native()
	if instance == null:
		return false
	var configured: Dictionary = instance.configure(value.level, value.tuning)
	if not bool(configured.get("ok", false)) or not bool(instance.import_state(value.fluid)):
		return false
	if not super.restore(value):
		return false
	native = instance
	_dry_clock = float(value.dryClock)
	clear_accumulator()
	_refresh_particles()
	_refresh_native_status()
	return true


static func _progress_valid(value: Variant) -> bool:
	if not value is Dictionary or not value.get("levels") is Dictionary or not value.get("collections") is Array:
		return false
	for entry in value.levels.values():
		if not entry is Dictionary or not entry.get("cleared") is bool or _number(entry.get("ducks"), -1) < 0 or _number(entry.get("bestScore"), -1) < 0 or not entry.get("variants") is Dictionary:
			return false
		for variant in entry.variants:
			var result_value: Variant = entry.variants[variant]
			if str(variant) not in VARIANTS or not result_value is Dictionary or not result_value.get("cleared") is bool or _number(result_value.get("ducks"), -1) < 0:
				return false
	return true


static func merge_progress(first: Variant, second: Variant) -> Dictionary:
	var merged := {"levels": {}, "collections": []}
	for source_value in [first, second]:
		if not _progress_valid(source_value):
			continue
		var source: Dictionary = source_value
		for identifier in source.levels:
			var entry: Dictionary = source.levels[identifier]
			var target: Dictionary = merged.levels.get(identifier, {"cleared": false, "ducks": 0, "bestScore": 0, "variants": {}})
			target.cleared = bool(target.cleared) or bool(entry.cleared)
			target.ducks = maxi(int(target.ducks), int(entry.ducks))
			target.bestScore = maxi(int(target.bestScore), int(entry.bestScore))
			for variant in entry.variants:
				var result_value: Dictionary = entry.variants[variant]
				var previous: Dictionary = target.variants.get(variant, {"cleared": false, "ducks": 0})
				target.variants[variant] = {"cleared": bool(previous.cleared) or bool(result_value.cleared), "ducks": maxi(int(previous.ducks), int(result_value.ducks))}
			merged.levels[identifier] = target
		for collection in source.collections:
			if collection is String and collection not in merged.collections:
				merged.collections.append(collection)
	return merged


static func progress_from_snapshot(value: Dictionary, profile_id: String) -> Dictionary:
	if int(value.get("bathVersion", 0)) != VERSION or str(value.get("gameId", "")) != "water_bath" or str(value.get("modeId", "")) != "adventure":
		return {"levels": {}, "collections": []}
	var players_value: Variant = value.get("players")
	if not players_value is Array or players_value.size() != 1 or not players_value[0] is Dictionary or str(players_value[0].get("id", "")) != profile_id or not _progress_valid(value.get("progress")):
		return {"levels": {}, "collections": []}
	return value.progress.duplicate(true)
