class_name GardenGuardRules
extends GameSession

const VERSION := 2
const MODE := "adventure"
const STEP := 1.0 / 60.0
const MAX_FRAME_STEP := 0.20
const EVENT_LIMIT := 180
const MAX_SUNS := 18
const PLANT_KINDS := ["producer", "shooter", "wall", "row_bomb", "burst"]
const LANE_ORDERS := [
	[0, 2, 4, 1, 3],
	[1, 3, 0, 4, 2],
	[4, 1, 3, 0, 2],
	[2, 0, 4, 3, 1],
	[3, 1, 4, 0, 2],
]

var content_data: Dictionary = {}
var plants_catalog: Dictionary = {}
var enemies_catalog: Dictionary = {}
var level: Dictionary = {}
var config: Dictionary = {}


static func validate_catalog(value: Variant) -> Dictionary:
	var issues: Array[String] = []
	if not value is Dictionary:
		return {"ok": false, "issues": ["garden_guard.json 必须是对象"]}
	var data: Dictionary = value
	if int(data.get("schemaVersion", 0)) != 1:
		issues.append("garden_guard.json schemaVersion 必须为 1")
	var rows := int(data.get("rows", 0))
	var columns := int(data.get("columns", 0))
	if rows != 5:
		issues.append("草坪必须为 5 行")
	if columns != 9:
		issues.append("草坪必须为 9 列")
	var plant_ids := {}
	var plants_value: Variant = data.get("plants")
	if not plants_value is Array or plants_value.is_empty():
		issues.append("缺少灵植目录")
	else:
		if plants_value.size() != 7:
			issues.append("灵植目录应为 7 种，实际 %s 种" % plants_value.size())
		for raw in plants_value:
			if not raw is Dictionary:
				issues.append("灵植条目格式错误")
				continue
			var plant: Dictionary = raw
			var identifier := str(plant.get("id", "")).strip_edges()
			if identifier.is_empty() or plant_ids.has(identifier):
				issues.append("灵植 ID 为空或重复")
				continue
			plant_ids[identifier] = true
			if str(plant.get("name", "")).strip_edges().is_empty():
				issues.append("%s 缺少名称" % identifier)
			if int(plant.get("cost", 0)) <= 0:
				issues.append("%s 的阳光价格必须大于 0" % identifier)
			if float(plant.get("cooldown", 0.0)) < 0.0:
				issues.append("%s 的冷却不能为负数" % identifier)
			if int(plant.get("hp", 0)) <= 0:
				issues.append("%s 的生命值必须大于 0" % identifier)
			if not str(plant.get("kind", "")) in PLANT_KINDS:
				issues.append("%s 的灵植类型未知" % identifier)
			if str(plant.get("kind", "")) == "shooter" and float(plant.get("interval", 0.0)) <= 0.0:
				issues.append("%s 缺少射击间隔" % identifier)
	var enemy_ids := {}
	var enemies_value: Variant = data.get("enemies")
	if not enemies_value is Array or enemies_value.is_empty():
		issues.append("缺少小妖目录")
	else:
		if enemies_value.size() != 6:
			issues.append("小妖目录应为 6 种，实际 %s 种" % enemies_value.size())
		for raw in enemies_value:
			if not raw is Dictionary:
				issues.append("小妖条目格式错误")
				continue
			var enemy: Dictionary = raw
			var identifier := str(enemy.get("id", "")).strip_edges()
			if identifier.is_empty() or enemy_ids.has(identifier):
				issues.append("小妖 ID 为空或重复")
				continue
			enemy_ids[identifier] = true
			if str(enemy.get("name", "")).strip_edges().is_empty():
				issues.append("%s 缺少名称" % identifier)
			if int(enemy.get("hp", 0)) <= 0:
				issues.append("%s 的生命值必须大于 0" % identifier)
			if float(enemy.get("speed", 0.0)) <= 0.0:
				issues.append("%s 的移动速度必须大于 0" % identifier)
			if int(enemy.get("damage", 0)) <= 0:
				issues.append("%s 的攻击力必须大于 0" % identifier)
			if float(enemy.get("attackSeconds", 0.0)) <= 0.0:
				issues.append("%s 缺少啃咬间隔" % identifier)
	var levels_value: Variant = data.get("levels")
	if not levels_value is Array or levels_value.is_empty():
		issues.append("缺少关卡")
	else:
		if levels_value.size() != 12:
			issues.append("桃园关卡应为 12 关，实际 %s 关" % levels_value.size())
		var level_ids := {}
		for index in levels_value.size():
			var raw: Variant = levels_value[index]
			if not raw is Dictionary:
				issues.append("第 %s 关格式错误" % (index + 1))
				continue
			var entry: Dictionary = raw
			var identifier := str(entry.get("id", "")).strip_edges()
			if identifier.is_empty() or level_ids.has(identifier):
				issues.append("关卡 ID 为空或重复")
			level_ids[identifier] = true
			if str(entry.get("title", "")).strip_edges().is_empty():
				issues.append("%s 缺少标题" % identifier)
			if not str(entry.get("band", "")) in ["easy", "normal", "challenge"]:
				issues.append("%s 的难度档未知" % identifier)
			if int(entry.get("startSun", 0)) < 0:
				issues.append("%s 的初始阳光不能为负" % identifier)
			if float(entry.get("sunSeconds", 0.0)) <= 0.0:
				issues.append("%s 的仙露间隔必须大于 0" % identifier)
			var allowed_value: Variant = entry.get("plants", [])
			if not allowed_value is Array or allowed_value.is_empty():
				issues.append("%s 没有可选择灵植" % identifier)
			else:
				for plant_id in allowed_value:
					if not plant_ids.has(str(plant_id)):
						issues.append("%s 引用了不存在的灵植 %s" % [identifier, str(plant_id)])
			var waves_value: Variant = entry.get("waves", [])
			if not waves_value is Array or waves_value.is_empty():
				issues.append("%s 没有波次" % identifier)
				continue
			var total := 0
			for wave_raw in waves_value:
				if not wave_raw is Dictionary:
					issues.append("%s 的波次格式错误" % identifier)
					continue
				var groups_value: Variant = wave_raw.get("enemies", [])
				if not groups_value is Array or groups_value.is_empty():
					issues.append("%s 的波次没有小妖" % identifier)
					continue
				for group_raw in groups_value:
					if not group_raw is Dictionary:
						issues.append("%s 的小妖组格式错误" % identifier)
						continue
					var count := int(group_raw.get("count", 0))
					var kind := str(group_raw.get("kind", ""))
					if count <= 0:
						issues.append("%s 的小妖数量必须大于 0" % identifier)
					if not enemy_ids.has(kind):
						issues.append("%s 引用了不存在的小妖 %s" % [identifier, kind])
					total += maxi(0, count)
			if total < 8:
				issues.append("%s 的小妖数量过少" % identifier)
	return {"ok": issues.is_empty(), "issues": issues}


func set_content(value: Dictionary) -> void:
	content_data = value.duplicate(true)
	plants_catalog.clear()
	enemies_catalog.clear()
	var plants_value: Variant = content_data.get("plants", [])
	if plants_value is Array:
		for raw in plants_value:
			if raw is Dictionary and not str(raw.get("id", "")).is_empty():
				plants_catalog[str(raw.id)] = raw.duplicate(true)
	var enemies_value: Variant = content_data.get("enemies", [])
	if enemies_value is Array:
		for raw in enemies_value:
			if raw is Dictionary and not str(raw.get("id", "")).is_empty():
				enemies_catalog[str(raw.id)] = raw.duplicate(true)


func create_session(context: Dictionary) -> Dictionary:
	var content_value: Variant = context.get("content", {})
	if content_value is Dictionary and not (content_value as Dictionary).is_empty():
		set_content(content_value as Dictionary)
	super.create_session(context)
	var players_value: Variant = context.get("players", [])
	var players_array: Array = players_value if players_value is Array else []
	var difficulty := str(context.get("difficulty", "normal"))
	if not difficulty in ["easy", "normal", "challenge"]:
		difficulty = GameTuning.resolve("auto", players_array)
	config = _difficulty_config(difficulty)
	var requested_number := int(context.get("levelId", 1))
	var level_value: Variant = context.get("level", {})
	if level_value is Dictionary and not (level_value as Dictionary).is_empty():
		level = (level_value as Dictionary).duplicate(true)
	else:
		level = level_by_number(requested_number)
	if level.is_empty():
		state.merge({
			"gardenGuardVersion": VERSION,
			"gameId": "garden_guard",
			"modeId": MODE,
			"phase": "invalid",
			"reason": "这一页桃园还没有准备好",
			"levelId": 0,
			"players": players_array.duplicate(true),
			"difficulty": difficulty,
			"events": [],
		}, true)
		return state
	var wave_value: Variant = level.get("waves", [])
	if plants_catalog.is_empty() or enemies_catalog.is_empty():
		state.merge({
			"gardenGuardVersion": VERSION,
			"gameId": "garden_guard",
			"modeId": MODE,
			"phase": "invalid",
			"reason": "灵植或小妖目录没有准备好",
			"levelId": requested_number,
			"players": players_array.duplicate(true),
			"difficulty": difficulty,
			"events": [],
		}, true)
		return state
	if int(content_data.get("rows", 0)) < 1 or int(content_data.get("columns", 0)) < 1 or not wave_value is Array or wave_value.is_empty():
		state.merge({
			"gardenGuardVersion": VERSION,
			"gameId": "garden_guard",
			"modeId": MODE,
			"phase": "invalid",
			"reason": "草坪尺寸或波次数据不完整",
			"levelId": requested_number,
			"players": players_array.duplicate(true),
			"difficulty": difficulty,
			"events": [],
		}, true)
		return state
	var level_number := _level_number(level)
	if level_number <= 0:
		level_number = requested_number
	var rows := int(content_data.get("rows", 5))
	var columns := int(content_data.get("columns", 9))
	var start_sun := int(level.get("startSun", 100)) + int(config.get("startSunBonus", 0))
	var sun_seconds := maxf(2.5, float(level.get("sunSeconds", 6.0)) * float(config.get("sunSecondsScale", 1.0)))
	state.merge({
		"gardenGuardVersion": VERSION,
		"gameId": "garden_guard",
		"modeId": MODE,
		"phase": "playing",
		"levelId": level_number,
		"levelTitle": str(level.get("title", "蟠桃园")),
		"rows": rows,
		"columns": columns,
		"difficulty": difficulty,
		"config": config.duplicate(true),
		"sun": clampi(start_sun, 0, 999),
		"elapsed": 0.0,
		"sunSeconds": sun_seconds,
		"nextSkySunAt": 2.3,
		"plants": [],
		"enemies": [],
		"projectiles": [],
		"suns": [],
		"mowers": _make_mowers(rows),
		"cardReadyAt": {},
		"spawnQueue": [],
		"waveStarts": [],
		"waveIndex": 0,
		"waveTotal": 0,
		"score": 0,
		"kills": 0,
		"sunCollected": 0,
		"plantsPlanted": 0,
		"plantsLost": 0,
		"mowersUsed": 0,
		"nextSunId": 1,
		"nextPlantId": 1,
		"nextEnemyId": 1,
		"nextShotId": 1,
		"nextBossActionAt": 0.0,
		"windUntil": 0.0,
		"clearSeconds": 0.0,
		"won": false,
		"stars": 0,
		"reason": "",
		"reported": false,
		"view": "board",
		"events": [],
	}, true)
	state.erase("content")
	_build_wave_queue()
	if int(state.get("waveTotal", 0)) <= 0 or not state.get("spawnQueue") is Array or state.spawnQueue.is_empty():
		state.phase = "invalid"
		state.reason = "这一页桃园没有可执行的小妖波次"
		state.waveIndex = 0
		return state
	_add_event({"type": "level_start", "title": str(level.get("title", "蟠桃园")), "waves": int(state.waveTotal)})
	_sync_rng_state()
	return state


func handle_input(action: Dictionary) -> Dictionary:
	var action_type := str(action.get("type", ""))
	match action_type:
		"plant":
			return plant_at(int(_number(action.get("row", -1))), int(_number(action.get("column", -1))), str(action.get("cardId", "")))
		"shovel":
			return shovel_at(int(_number(action.get("row", -1))), int(_number(action.get("column", -1))))
		"collect_sun":
			return collect_sun(str(action.get("id", "")))
		"select_card":
			return select_card(str(action.get("cardId", "")))
	return {"ok": false, "changed": false, "message": "这个操作现在不能用"}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing":
		return false
	var frame := clampf(delta, 0.0, MAX_FRAME_STEP)
	if frame <= 0.0:
		return false
	var slices := maxi(1, ceili(frame / STEP))
	var step := frame / float(slices)
	for _index in slices:
		if str(state.get("phase", "")) != "playing":
			break
		_simulate(step)
	_sync_rng_state()
	return true


func result() -> Dictionary:
	if str(state.get("phase", "")) != "finished":
		return {}
	return {
		"won": bool(state.get("won", false)),
		"score": int(state.get("score", 0)),
		"stars": int(state.get("stars", 0)),
		"kills": int(state.get("kills", 0)),
		"sunCollected": int(state.get("sunCollected", 0)),
		"plantsPlanted": int(state.get("plantsPlanted", 0)),
		"plantsLost": int(state.get("plantsLost", 0)),
		"mowersUsed": int(state.get("mowersUsed", 0)),
		"elapsed": float(state.get("elapsed", 0.0)),
		"levelId": int(state.get("levelId", 1)),
		"reason": str(state.get("reason", "")),
	}


func drain_events() -> Array:
	var events_value: Variant = state.get("events", [])
	var result_value: Array = events_value.duplicate(true) if events_value is Array else []
	state.events = []
	return result_value


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value.events = []
	value.gardenGuardVersion = VERSION
	value.config = config.duplicate(true)
	return value


func restore(value: Dictionary) -> bool:
	if not value is Dictionary or int(value.get("gardenGuardVersion", 0)) not in [1, VERSION]:
		return false
	if str(value.get("gameId", "")) != "garden_guard" or str(value.get("modeId", "")) != MODE:
		return false
	if not super.restore(value):
		return _reject_restore()
	var level_number := int(state.get("levelId", 0))
	var restored_level := level_by_number(level_number)
	if restored_level.is_empty():
		return _reject_restore()
	if str(state.get("phase", "")) not in ["playing", "finished"]:
		return _reject_restore()
	var rows := int(content_data.get("rows", 5))
	var columns := int(content_data.get("columns", 9))
	if int(state.get("rows", 0)) != rows or int(state.get("columns", 0)) != columns:
		return _reject_restore()
	if not state.get("config") is Dictionary:
		return _reject_restore()
	if not state.get("cardReadyAt") is Dictionary or not state.get("spawnQueue") is Array or not state.get("waveStarts") is Array:
		return _reject_restore()
	if not state.get("mowers") is Array or state.mowers.size() != rows:
		return _reject_restore()
	if not _valid_entity_arrays(rows, columns):
		return _reject_restore()
	level = restored_level
	config = state.config.duplicate(true)
	state.events = []
	state.gardenGuardVersion = VERSION
	for enemy in state.get("enemies", []):
		if not enemy is Dictionary:
			continue
		enemy.armor = float(enemy.get("armor", 0.4 if str(enemy.get("kind", "")) == "stone_guard" else 0.0))
		enemy.bossPhase = int(enemy.get("bossPhase", 1 if bool(enemy.get("boss", false)) else 0))
	_sync_rng_state()
	return true


func level_count() -> int:
	var levels_value: Variant = content_data.get("levels", [])
	return levels_value.size() if levels_value is Array else 0


func level_by_number(number: int) -> Dictionary:
	var levels_value: Variant = content_data.get("levels", [])
	if not levels_value is Array or number < 1 or number > levels_value.size():
		return {}
	var value: Variant = levels_value[number - 1]
	return value.duplicate(true) if value is Dictionary else {}


func allowed_plant_ids() -> Array:
	var value: Variant = level.get("plants", [])
	return value.duplicate() if value is Array else []


func plant_definition(identifier: String) -> Dictionary:
	var value: Variant = plants_catalog.get(identifier, {})
	return value if value is Dictionary else {}


func enemy_definition(identifier: String) -> Dictionary:
	var value: Variant = enemies_catalog.get(identifier, {})
	return value if value is Dictionary else {}


func plant_cost(identifier: String) -> int:
	return int(plant_definition(identifier).get("cost", 0))


func card_cooldown_left(identifier: String) -> float:
	var ready_value: Variant = state.get("cardReadyAt", {}).get(identifier, 0.0)
	return maxf(0.0, float(ready_value) - float(state.get("elapsed", 0.0)))


func card_is_selectable(identifier: String) -> bool:
	return identifier in allowed_plant_ids() and plants_catalog.has(identifier) and card_cooldown_left(identifier) <= 0.001


func select_card(identifier: String) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一局已经结束啦"}
	if not identifier in allowed_plant_ids() or not plants_catalog.has(identifier):
		return {"ok": false, "changed": false, "message": "这一页还不能种这种灵植"}
	if card_cooldown_left(identifier) > 0.001:
		return {"ok": false, "changed": false, "message": "%s还在生长，稍等一下" % str(plant_definition(identifier).get("name", "灵植"))}
	return {"ok": true, "changed": false, "cardId": identifier}


func plant_at(row: int, column: int, identifier: String) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一局已经结束啦"}
	if not identifier in allowed_plant_ids() or not plants_catalog.has(identifier):
		return {"ok": false, "changed": false, "message": "这一页还不能种这种灵植"}
	if row < 0 or row >= int(state.rows) or column < 0 or column >= int(state.columns):
		return {"ok": false, "changed": false, "message": "请点草坪里的小格子"}
	if not cell_empty(row, column):
		return {"ok": false, "changed": false, "message": "这里已经有灵植啦"}
	if card_cooldown_left(identifier) > 0.001:
		return {"ok": false, "changed": false, "message": "%s还在生长，稍等一下" % str(plant_definition(identifier).get("name", "灵植"))}
	var definition := plant_definition(identifier)
	var cost := int(definition.get("cost", 0))
	if int(state.get("sun", 0)) < cost:
		return {"ok": false, "changed": false, "message": "仙露还差 %s 颗" % (cost - int(state.get("sun", 0)))}
	state.sun = int(state.get("sun", 0)) - cost
	var cooldown := float(definition.get("cooldown", 0.0)) * float(config.get("cooldownScale", 1.0))
	var ready_at := float(state.get("elapsed", 0.0)) + cooldown
	var ready_table: Dictionary = state.get("cardReadyAt", {})
	ready_table[identifier] = ready_at
	state.cardReadyAt = ready_table
	var timer := 0.2
	if str(definition.get("kind", "")) == "producer":
		timer = maxf(2.0, float(definition.get("produceSeconds", 8.0)) * 0.58)
	var plant := {
		"id": "p-%s" % int(state.get("nextPlantId", 1)),
		"kind": identifier,
		"row": row,
		"column": column,
		"hp": int(definition.get("hp", 100)),
		"maxHp": int(definition.get("hp", 100)),
		"timer": timer,
		"fuse": float(definition.get("fuse", 0.0)),
	}
	var plants: Array = state.get("plants", [])
	plants.append(plant)
	state.plants = plants
	state.nextPlantId = int(state.get("nextPlantId", 1)) + 1
	state.plantsPlanted = int(state.get("plantsPlanted", 0)) + 1
	state.score = int(state.get("score", 0)) + 2
	_add_event({"type": "plant", "row": row, "column": column, "kind": identifier, "name": str(definition.get("name", "灵植"))})
	_sync_rng_state()
	return {"ok": true, "changed": true, "message": "种下了%s" % str(definition.get("name", "灵植"))}


func shovel_at(row: int, column: int) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一局已经结束啦"}
	var plants: Array = state.get("plants", [])
	for index in range(plants.size() - 1, -1, -1):
		var raw: Variant = plants[index]
		if not raw is Dictionary:
			continue
		if int(raw.get("row", -1)) != row or int(raw.get("column", -1)) != column:
			continue
		var definition := plant_definition(str(raw.get("kind", "")))
		plants.remove_at(index)
		state.plants = plants
		_add_event({"type": "shovel", "row": row, "column": column, "kind": str(raw.get("kind", ""))})
		return {"ok": true, "changed": true, "message": "收回了%s" % str(definition.get("name", "灵植"))}
	return {"ok": false, "changed": false, "message": "这一格没有灵植"}


func collect_sun(identifier: String) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false, "message": "这一局已经结束啦"}
	var suns: Array = state.get("suns", [])
	for index in range(suns.size() - 1, -1, -1):
		var raw: Variant = suns[index]
		if not raw is Dictionary or str(raw.get("id", "")) != identifier:
			continue
		var amount := int(raw.get("value", 25))
		suns.remove_at(index)
		state.suns = suns
		state.sun = mini(999, int(state.get("sun", 0)) + amount)
		state.sunCollected = int(state.get("sunCollected", 0)) + amount
		state.score = int(state.get("score", 0)) + maxi(1, int(amount / 25))
		_add_event({"type": "sun_collect", "amount": amount, "row": int(raw.get("row", 0)), "x": float(raw.get("x", 0.0))})
		_sync_rng_state()
		return {"ok": true, "changed": true, "amount": amount}
	return {"ok": false, "changed": false, "message": "这颗仙露已经收走啦"}


func cell_empty(row: int, column: int) -> bool:
	for raw in state.get("plants", []):
		if raw is Dictionary and int(raw.get("row", -1)) == row and int(raw.get("column", -1)) == column:
			return false
	return true


func _simulate(step: float) -> void:
	state.elapsed = float(state.get("elapsed", 0.0)) + step
	_update_waves()
	_update_suns(step)
	_update_plants(step)
	_update_projectiles(step)
	_update_enemies(step)
	_check_clear(step)


func _update_waves() -> void:
	var starts: Array = state.get("waveStarts", [])
	var wave_index := int(state.get("waveIndex", 0))
	while wave_index < starts.size() and float(state.get("elapsed", 0.0)) >= float(starts[wave_index]):
		wave_index += 1
		state.waveIndex = wave_index
		var upcoming: Array = []
		for spawn in state.get("spawnQueue", []):
			if int(spawn.get("wave", 0)) == wave_index and not int(spawn.get("row", 0)) in upcoming:
				upcoming.append(int(spawn.get("row", 0)))
		_add_event({"type": "wave_warning", "wave": wave_index, "rows": upcoming, "title": _wave_title(wave_index - 1)})
		_add_event({"type": "wave_start", "wave": wave_index, "total": int(state.get("waveTotal", starts.size()))})
	var queue: Array = state.get("spawnQueue", [])
	while not queue.is_empty():
		var raw: Variant = queue[0]
		if not raw is Dictionary:
			queue.pop_front()
			continue
		if float(raw.get("at", 0.0)) > float(state.get("elapsed", 0.0)):
			break
		queue.pop_front()
		_spawn_enemy(raw)
	state.spawnQueue = queue


func _update_suns(step: float) -> void:
	var suns: Array = state.get("suns", [])
	for index in range(suns.size() - 1, -1, -1):
		var raw: Variant = suns[index]
		if not raw is Dictionary:
			suns.remove_at(index)
			continue
		if float(raw.get("y", 0.0)) < float(raw.get("targetY", 0.0)):
			raw.y = minf(float(raw.get("targetY", 0.0)), float(raw.get("y", 0.0)) + 1.25 * step)
			suns[index] = raw
			continue
		raw.life = float(raw.get("life", 0.0)) + step
		if float(raw.life) > 11.5:
			suns.remove_at(index)
			_add_event({"type": "sun_expire", "row": int(raw.get("row", 0)), "x": float(raw.get("x", 0.0))})
		else:
			suns[index] = raw
	if float(state.get("elapsed", 0.0)) >= float(state.get("nextSkySunAt", 2.3)) and suns.size() < MAX_SUNS:
		_spawn_sky_sun()
		var interval := maxf(2.0, float(state.get("sunSeconds", 6.0)))
		state.nextSkySunAt = float(state.get("elapsed", 0.0)) + interval * random.generator.randf_range(0.82, 1.18)
	state.suns = suns


func _update_plants(step: float) -> void:
	var plants: Array = state.get("plants", [])
	for index in range(plants.size() - 1, -1, -1):
		var raw: Variant = plants[index]
		if not raw is Dictionary:
			plants.remove_at(index)
			continue
		var plant: Dictionary = raw
		var definition := plant_definition(str(plant.get("kind", "")))
		if definition.is_empty():
			plants.remove_at(index)
			continue
		var kind := str(definition.get("kind", ""))
		if kind in ["row_bomb", "burst"]:
			plant.fuse = float(plant.get("fuse", 0.0)) - step
			plants[index] = plant
			if float(plant.fuse) <= 0.0:
				_explode_plant(plant, definition)
				plants = state.get("plants", [])
			continue
		if kind == "producer":
			plant.timer = float(plant.get("timer", 0.0)) - step
			if float(plant.timer) <= 0.0:
				_add_sun_at(int(plant.get("row", 0)), float(plant.get("column", 0)) + 0.5, int(definition.get("produce", 25)), "plant")
				plant.timer = maxf(2.0, float(definition.get("produceSeconds", 8.0)))
				_add_event({"type": "produce", "row": int(plant.get("row", 0)), "column": int(plant.get("column", 0))})
			plants[index] = plant
			continue
		if kind == "shooter":
			plant.timer = maxf(0.0, float(plant.get("timer", 0.0)) - step)
			if float(plant.timer) <= 0.0 and _has_target(int(plant.get("row", 0)), float(plant.get("column", 0)) + 0.6):
				_fire_plant(plant, definition)
				plant.timer = maxf(0.25, float(definition.get("interval", 1.25)))
			plants[index] = plant
	state.plants = plants


func _update_projectiles(step: float) -> void:
	var projectiles: Array = state.get("projectiles", [])
	for index in range(projectiles.size() - 1, -1, -1):
		var raw: Variant = projectiles[index]
		if not raw is Dictionary:
			projectiles.remove_at(index)
			continue
		var projectile: Dictionary = raw
		projectile.x = float(projectile.get("x", 0.0)) + float(projectile.get("speed", 4.6)) * step
		var target_index := _projectile_target_index(projectile)
		if target_index >= 0:
			_damage_enemy(target_index, int(projectile.get("damage", 20)), float(projectile.get("slow", 0.0)), str(projectile.get("kind", "pea")))
			projectiles.remove_at(index)
		elif float(projectile.x) > float(state.columns) + 1.1:
			projectiles.remove_at(index)
		else:
			projectiles[index] = projectile
	state.projectiles = projectiles


func _update_enemies(step: float) -> void:
	var enemies: Array = state.get("enemies", [])
	for index in range(enemies.size() - 1, -1, -1):
		var raw: Variant = enemies[index]
		if not raw is Dictionary:
			enemies.remove_at(index)
			continue
		var enemy: Dictionary = raw
		var row := int(enemy.get("row", 0))
		var x := float(enemy.get("x", float(state.columns) + 0.8))
		if bool(enemy.get("boss", false)):
			_tick_boss(enemy)
			if str(state.get("phase", "")) != "playing":
				return
		if x < -0.08:
			if not _trigger_mower(row):
				state.enemies = enemies
				_finish(false, "小妖闯进了桃园")
				return
			return
		var contact_index := _contact_plant_index(enemy)
		if contact_index >= 0:
			enemy.attacking = true
			enemy.attackTimer = float(enemy.get("attackTimer", 0.0)) - step
			if float(enemy.attackTimer) <= 0.0:
				enemy.attackTimer = float(enemy.get("attackSeconds", 0.8))
				var plants: Array = state.get("plants", [])
				if contact_index < plants.size() and plants[contact_index] is Dictionary:
					var plant: Dictionary = plants[contact_index]
					var plant_def := plant_definition(str(plant.get("kind", "")))
					var bite_scale := 0.50 if str(plant_def.get("kind", "")) == "wall" and str(enemy.get("kind", "")) == "bull_brute" else 1.0
					plant.hp = int(plant.get("hp", 0)) - maxi(1, int(float(enemy.get("damage", 20)) * bite_scale))
					_add_event({"type": "bite", "row": row, "column": int(plant.get("column", 0)), "x": x})
					if int(plant.hp) <= 0:
						plants.remove_at(contact_index)
						state.plantsLost = int(state.get("plantsLost", 0)) + 1
						_add_event({"type": "plant_lost", "row": row, "column": int(plant.get("column", 0)), "kind": str(plant.get("kind", ""))})
					else:
						plants[contact_index] = plant
					state.plants = plants
			enemies[index] = enemy
			continue
		enemy.attacking = false
		var speed_scale := 1.0
		if float(state.get("elapsed", 0.0)) < float(enemy.get("slowUntil", 0.0)):
			speed_scale = 0.52
		if float(state.get("elapsed", 0.0)) < float(state.get("windUntil", 0.0)) and str(enemy.get("kind", "")) == "wind_runner":
			speed_scale *= 1.35
		enemy.x = x - float(enemy.get("speed", 0.13)) * speed_scale * step
		enemies[index] = enemy
	state.enemies = enemies


func _check_clear(step: float) -> void:
	if str(state.get("phase", "")) != "playing":
		return
	var queue: Array = state.get("spawnQueue", [])
	var enemies: Array = state.get("enemies", [])
	if not queue.is_empty() or not enemies.is_empty():
		state.clearSeconds = 0.0
		return
	state.clearSeconds = float(state.get("clearSeconds", 0.0)) + step
	if float(state.clearSeconds) >= 1.1:
		_finish(true, "桃园守住了")


func _difficulty_config(difficulty: String) -> Dictionary:
	return {
		"difficulty": difficulty,
		"startSunBonus": int(GameTuning.value("garden_guard", difficulty, "startSunBonus", 0)),
		"enemyHpScale": float(GameTuning.value("garden_guard", difficulty, "enemyHpScale", 1.0)),
		"enemySpeedScale": float(GameTuning.value("garden_guard", difficulty, "enemySpeedScale", 1.0)),
		"sunSecondsScale": float(GameTuning.value("garden_guard", difficulty, "sunSecondsScale", 1.0)),
		"cooldownScale": float(GameTuning.value("garden_guard", difficulty, "cooldownScale", 1.0)),
		"waveGapScale": float(GameTuning.value("garden_guard", difficulty, "waveGapScale", 1.0)),
	}


func _build_wave_queue() -> void:
	var waves_value: Variant = level.get("waves", [])
	var waves: Array = waves_value if waves_value is Array else []
	var rows := int(state.rows)
	var schedule: Array = []
	var starts: Array = []
	var cursor := float(level.get("preWaveSeconds", 4.0))
	var wave_gap_scale := float(config.get("waveGapScale", 1.0))
	for wave_index in waves.size():
		var wave_value: Variant = waves[wave_index]
		if not wave_value is Dictionary:
			continue
		var wave: Dictionary = wave_value
		starts.append(cursor)
		var spawn_time := cursor
		var groups_value: Variant = wave.get("enemies", [])
		var groups: Array = groups_value if groups_value is Array else []
		var row_order := _fixed_rows(rows, wave_index)
		var row_cursor := 0
		for group_value in groups:
			if not group_value is Dictionary:
				continue
			var group: Dictionary = group_value
			var kind := str(group.get("kind", ""))
			var count := int(group.get("count", 0))
			var row_values: Array = group.get("rows", []) if group.get("rows") is Array else []
			var group_at := float(group.get("at", 0.0))
			var group_gap := float(group.get("gap", 1.6))
			var next_spawn := cursor
			for _unit in count:
				var at := (cursor + group_at + float(_unit) * group_gap) * wave_gap_scale
				schedule.append({
					"at": at,
					"kind": kind,
					"row": int(row_values[_unit % row_values.size()]) % rows if not row_values.is_empty() else int(row_order[row_cursor % rows]),
					"wave": wave_index + 1,
				})
				row_cursor += 1
				next_spawn = maxf(next_spawn, at)
			spawn_time = maxf(spawn_time, next_spawn)
			spawn_time += group_gap
		var after := float(wave.get("after", 3.0)) * wave_gap_scale
		cursor = maxf(spawn_time + after, cursor + after + 1.0)
	schedule.sort_custom(func(first, second): return float(first.get("at", 0.0)) < float(second.get("at", 0.0)))
	state.spawnQueue = schedule
	state.waveStarts = starts
	state.waveTotal = starts.size()
	state.waveIndex = 0


func _wave_title(index: int) -> String:
	var waves: Array = level.get("waves", [])
	return str(waves[index].get("title", "小妖来袭")) if index >= 0 and index < waves.size() and waves[index] is Dictionary else "小妖来袭"


func _update_boss_phase(enemy: Dictionary) -> void:
	var ratio := float(enemy.get("hp", 1)) / maxf(1.0, float(enemy.get("maxHp", 1)))
	var next_phase := 1 if ratio > 0.67 else 2 if ratio > 0.34 else 3
	if next_phase == int(enemy.get("bossPhase", 1)):
		return
	enemy.bossPhase = next_phase
	enemy.speed = float(enemy.get("speed", 0.095)) * (1.0 if next_phase == 2 else 1.18)
	enemy.attackSeconds = maxf(0.60, float(enemy.get("attackSeconds", 1.0)) * 0.85)
	enemy.summonReadyAt = float(state.get("elapsed", 0.0)) + 2.4
	state.nextBossActionAt = float(state.get("elapsed", 0.0)) + 2.4
	_add_event({"type": "boss_warning", "row": int(enemy.get("row", 0)), "x": float(enemy.get("x", 0.0)), "phase": next_phase, "action": "reinforce" if next_phase == 2 else "gust", "at": float(enemy.summonReadyAt)})


func _tick_boss(enemy: Dictionary) -> void:
	var now := float(state.get("elapsed", 0.0))
	var phase := int(enemy.get("bossPhase", 1))
	if phase >= 2 and now >= float(enemy.get("summonReadyAt", INF)):
		enemy.summonReadyAt = INF
		var rows := [0, 4] if phase == 2 else [1, 3]
		for row in rows:
			_spawn_enemy({"kind": "wind_runner", "row": row})
		state.nextBossActionAt = now + 6.5
		_add_event({"type": "boss_summon", "rows": rows, "phase": phase})
	if phase >= 3 and now >= float(state.get("nextBossActionAt", INF)):
		state.windUntil = now + 3.2
		state.nextBossActionAt = now + 7.0
		_add_event({"type": "boss_gust", "until": float(state.windUntil), "rows": [0, 1, 2, 3, 4]})


func _fixed_rows(rows: int, wave_index: int) -> Array:
	var values: Array = []
	var order: Array = LANE_ORDERS[(int(state.get("levelId", 1)) + wave_index) % LANE_ORDERS.size()]
	for index in rows:
		values.append(int(order[index % order.size()]) % maxi(1, rows))
	return values


func _spawn_enemy(spawn: Dictionary) -> void:
	var definition := enemy_definition(str(spawn.get("kind", "")))
	if definition.is_empty():
		return
	var hp_scale := float(config.get("enemyHpScale", 1.0))
	var speed_scale := float(config.get("enemySpeedScale", 1.0))
	var hp := maxi(1, int(round(float(definition.get("hp", 1)) * hp_scale)))
	var enemy := {
		"id": "e-%s" % int(state.get("nextEnemyId", 1)),
		"kind": str(spawn.get("kind", "")),
		"row": int(spawn.get("row", 0)),
		"x": float(state.get("columns", 9)) + 0.78,
		"hp": hp,
		"maxHp": hp,
		"speed": float(definition.get("speed", 0.13)) * speed_scale,
		"damage": int(definition.get("damage", 20)),
		"attackSeconds": maxf(0.25, float(definition.get("attackSeconds", 0.8))),
		"attackTimer": 0.28,
		"slowUntil": 0.0,
		"boss": bool(definition.get("boss", false)),
		"armor": 0.40 if str(spawn.get("kind", "")) == "stone_guard" else 0.0,
		"bossPhase": 1 if bool(definition.get("boss", false)) else 0,
	}
	var enemies: Array = state.get("enemies", [])
	enemies.append(enemy)
	state.enemies = enemies
	state.nextEnemyId = int(state.get("nextEnemyId", 1)) + 1
	_add_event({"type": "enemy_spawn", "row": int(enemy.row), "kind": str(enemy.kind), "boss": bool(enemy.boss)})
	if bool(enemy.boss):
		state.nextBossActionAt = float(state.get("elapsed", 0.0)) + 4.0


func _spawn_sky_sun() -> void:
	var columns := int(state.get("columns", 9))
	var rows := int(state.get("rows", 5))
	var x := random.generator.randf_range(0.75, float(columns) - 0.35)
	var row := random.generator.randi_range(0, rows - 1)
	var sun := {
		"id": "sun-%s" % int(state.get("nextSunId", 1)),
		"x": x,
		"y": -0.35,
		"targetY": float(row) + 0.52,
		"row": row,
		"value": 25,
		"life": 0.0,
		"source": "sky",
	}
	var suns: Array = state.get("suns", [])
	suns.append(sun)
	state.suns = suns
	state.nextSunId = int(state.get("nextSunId", 1)) + 1
	_add_event({"type": "sun_spawn", "row": row, "x": x})


func _add_sun_at(row: int, x: float, amount: int, source: String) -> void:
	var suns: Array = state.get("suns", [])
	if suns.size() >= MAX_SUNS:
		return
	var sun := {
		"id": "sun-%s" % int(state.get("nextSunId", 1)),
		"x": clampf(x, 0.45, float(state.get("columns", 9)) - 0.45),
		"y": float(row) + 0.15,
		"targetY": float(row) + 0.52,
		"row": row,
		"value": amount,
		"life": 0.0,
		"source": source,
	}
	suns.append(sun)
	state.suns = suns
	state.nextSunId = int(state.get("nextSunId", 1)) + 1
	_add_event({"type": "sun_spawn", "row": row, "x": float(sun.x), "source": source})


func _has_target(row: int, x: float) -> bool:
	for raw in state.get("enemies", []):
		if raw is Dictionary and int(raw.get("row", -1)) == row and float(raw.get("x", -10.0)) >= x - 0.25:
			return true
	return false


func _fire_plant(plant: Dictionary, definition: Dictionary) -> void:
	var row := int(plant.get("row", 0))
	var column := int(plant.get("column", 0))
	var shots := maxi(1, int(definition.get("shots", 1)))
	var shot_gap := float(definition.get("shotGap", 0.12))
	var projectiles: Array = state.get("projectiles", [])
	for shot in shots:
		projectiles.append({
			"id": "s-%s-%s" % [int(state.get("nextShotId", 1)), shot],
			"row": row,
			"x": float(column) + 0.82 + float(shot) * shot_gap,
			"speed": float(definition.get("projectileSpeed", 4.8)),
			"damage": int(definition.get("damage", 20)),
			"slow": float(definition.get("slow", 0.0)),
			"kind": str(definition.get("shape", "pea")),
		})
	state.projectiles = projectiles
	state.nextShotId = int(state.get("nextShotId", 1)) + shots
	_add_event({"type": "shoot", "row": row, "column": column, "kind": str(definition.get("shape", "pea"))})


func _projectile_target_index(projectile: Dictionary) -> int:
	var enemies: Array = state.get("enemies", [])
	var best_index := -1
	var best_distance := 999.0
	for index in enemies.size():
		var raw: Variant = enemies[index]
		if not raw is Dictionary or int(raw.get("row", -1)) != int(projectile.get("row", -1)):
			continue
		var distance := float(raw.get("x", -10.0)) - float(projectile.get("x", 0.0))
		if distance >= -0.42 and distance <= 0.36 and absf(distance) < best_distance:
			best_distance = absf(distance)
			best_index = index
	return best_index


func _damage_enemy(index: int, damage: int, slow: float, source: String) -> void:
	var enemies: Array = state.get("enemies", [])
	if index < 0 or index >= enemies.size() or not enemies[index] is Dictionary:
		return
	var enemy: Dictionary = enemies[index]
	var applied := float(maxi(1, damage))
	var armor := float(enemy.get("armor", 0.0))
	if armor > 0.0 and source != "explosion":
		if source == "twin":
			armor = maxf(0.0, armor - 0.22)
			enemy.armor = armor
			_add_event({"type": "armor_break", "row": int(enemy.get("row", 0)), "x": float(enemy.get("x", 0.0))})
		else:
			applied *= 1.0 - armor
			_add_event({"type": "armor_block", "row": int(enemy.get("row", 0)), "x": float(enemy.get("x", 0.0))})
	enemy.hp = int(enemy.get("hp", 0)) - maxi(1, int(round(applied)))
	if slow > 0.0:
		enemy.slowUntil = maxf(float(enemy.get("slowUntil", 0.0)), float(state.get("elapsed", 0.0)) + slow)
	if bool(enemy.get("boss", false)):
		_update_boss_phase(enemy)
	if int(enemy.hp) <= 0:
		enemies.remove_at(index)
		state.enemies = enemies
		var definition := enemy_definition(str(enemy.get("kind", "")))
		var score := int(definition.get("score", 10))
		state.score = int(state.get("score", 0)) + score
		state.kills = int(state.get("kills", 0)) + 1
		_add_event({"type": "enemy_down", "row": int(enemy.get("row", 0)), "x": float(enemy.get("x", 0.0)), "kind": str(enemy.get("kind", "")), "boss": bool(enemy.get("boss", false)), "score": score})
	else:
		enemies[index] = enemy
		_add_event({"type": "enemy_hit", "row": int(enemy.get("row", 0)), "x": float(enemy.get("x", 0.0)), "kind": str(enemy.get("kind", "")), "source": source})


func _explode_plant(plant: Dictionary, definition: Dictionary) -> void:
	var row := int(plant.get("row", 0))
	var column := int(plant.get("column", 0))
	var kind := str(definition.get("kind", ""))
	var damage := int(definition.get("damage", 1000))
	var radius := int(definition.get("radius", 1)) if kind == "burst" else 0
	var min_x := -1000.0 if kind == "row_bomb" else float(column) - 1.2
	var max_x := 1000.0 if kind == "row_bomb" else float(column) + 2.3
	var enemies: Array = state.get("enemies", [])
	var target_ids: Array = []
	for raw in enemies:
		if not raw is Dictionary:
			continue
		var enemy: Dictionary = raw
		if absi(int(enemy.get("row", 0)) - row) > radius:
			continue
		if float(enemy.get("x", -10.0)) < min_x or float(enemy.get("x", -10.0)) > max_x:
			continue
		target_ids.append(str(enemy.get("id", "")))
	for identifier in target_ids:
		var target_index := _enemy_index(str(identifier))
		if target_index >= 0:
			_damage_enemy(target_index, damage, 0.0, "explosion")
	var plants: Array = state.get("plants", [])
	for index in range(plants.size() - 1, -1, -1):
		if plants[index] is Dictionary and str(plants[index].get("id", "")) == str(plant.get("id", "")):
			plants.remove_at(index)
			break
	state.plants = plants
	_add_event({"type": "explode", "row": row, "column": column, "radius": radius, "kind": kind})


func _enemy_index(identifier: String) -> int:
	var enemies: Array = state.get("enemies", [])
	for index in enemies.size():
		if enemies[index] is Dictionary and str(enemies[index].get("id", "")) == identifier:
			return index
	return -1


func _contact_plant_index(enemy: Dictionary) -> int:
	var plants: Array = state.get("plants", [])
	var best_index := -1
	var best_x := -999.0
	var enemy_x := float(enemy.get("x", 0.0))
	for index in plants.size():
		var raw: Variant = plants[index]
		if not raw is Dictionary or int(raw.get("row", -1)) != int(enemy.get("row", -1)):
			continue
		var center := float(raw.get("column", 0)) + 0.5
		var gap := enemy_x - center
		if gap >= -0.14 and gap <= 0.53 and center > best_x:
			best_x = center
			best_index = index
	return best_index


func _trigger_mower(row: int) -> bool:
	var mowers: Array = state.get("mowers", [])
	for index in mowers.size():
		var raw: Variant = mowers[index]
		if not raw is Dictionary or int(raw.get("row", -1)) != row:
			continue
		if not bool(raw.get("armed", false)):
			return false
		raw.armed = false
		mowers[index] = raw
		state.mowers = mowers
		state.mowersUsed = int(state.get("mowersUsed", 0)) + 1
		var enemies: Array = state.get("enemies", [])
		for enemy_index in range(enemies.size() - 1, -1, -1):
			var enemy: Variant = enemies[enemy_index]
			if not enemy is Dictionary or int(enemy.get("row", -1)) != row:
				continue
			var definition := enemy_definition(str(enemy.get("kind", "")))
			state.score = int(state.get("score", 0)) + int(definition.get("score", 10))
			state.kills = int(state.get("kills", 0)) + 1
			enemies.remove_at(enemy_index)
		state.enemies = enemies
		_add_event({"type": "mower", "row": row})
		return true
	return false


func _finish(won: bool, reason: String) -> void:
	if str(state.get("phase", "")) != "playing":
		return
	state.phase = "finished"
	state.won = won
	state.reason = reason
	state.view = "board"
	state.stars = _stars() if won else 0
	state.clearSeconds = 0.0
	_add_event({"type": "win" if won else "lose", "reason": reason, "stars": int(state.stars)})
	_sync_rng_state()


func _stars() -> int:
	var mowers: Array = state.get("mowers", [])
	var armed := 0
	for raw in mowers:
		if raw is Dictionary and bool(raw.get("armed", false)):
			armed += 1
	var lost := int(state.get("plantsLost", 0))
	if armed == int(state.get("rows", 5)) and lost <= 2:
		return 3
	if armed >= int(state.get("rows", 5)) - 1 and lost <= 6:
		return 2
	return 1


func _make_mowers(rows: int) -> Array:
	var result: Array = []
	for row in rows:
		result.append({"row": row, "armed": true})
	return result


func _valid_entity_arrays(rows: int, columns: int) -> bool:
	var ids := {}
	var plants_value: Variant = state.get("plants", [])
	if not plants_value is Array:
		return false
	for raw in plants_value:
		if not raw is Dictionary:
			return false
		var identifier := str(raw.get("id", ""))
		var kind := str(raw.get("kind", ""))
		if identifier.is_empty() or ids.has(identifier):
			return false
		ids[identifier] = true
		if not plants_catalog.has(kind):
			return false
		if int(raw.get("row", -1)) < 0 or int(raw.get("row", -1)) >= rows:
			return false
		if int(raw.get("column", -1)) < 0 or int(raw.get("column", -1)) >= columns:
			return false
		if int(raw.get("hp", 0)) <= 0 or not is_finite(float(raw.get("timer", 0.0))):
			return false
	var enemies_value: Variant = state.get("enemies", [])
	if not enemies_value is Array:
		return false
	for raw in enemies_value:
		if not raw is Dictionary:
			return false
		var identifier := str(raw.get("id", ""))
		if identifier.is_empty() or ids.has(identifier):
			return false
		ids[identifier] = true
		if not enemies_catalog.has(str(raw.get("kind", ""))):
			return false
		if int(raw.get("row", -1)) < 0 or int(raw.get("row", -1)) >= rows:
			return false
		if not is_finite(float(raw.get("x", 0.0))) or int(raw.get("hp", 0)) <= 0:
			return false
	var projectile_value: Variant = state.get("projectiles", [])
	if not projectile_value is Array:
		return false
	for raw in projectile_value:
		if not raw is Dictionary:
			return false
		var identifier := str(raw.get("id", ""))
		if identifier.is_empty() or ids.has(identifier):
			return false
		ids[identifier] = true
		if int(raw.get("row", -1)) < 0 or int(raw.get("row", -1)) >= rows:
			return false
		if not is_finite(float(raw.get("x", 0.0))) or int(raw.get("damage", 0)) <= 0:
			return false
	var suns_value: Variant = state.get("suns", [])
	if not suns_value is Array:
		return false
	for raw in suns_value:
		if not raw is Dictionary:
			return false
		var identifier := str(raw.get("id", ""))
		if identifier.is_empty() or ids.has(identifier):
			return false
		ids[identifier] = true
		if not is_finite(float(raw.get("x", 0.0))) or not is_finite(float(raw.get("y", 0.0))):
			return false
		if int(raw.get("value", 0)) <= 0:
			return false
	var queue_value: Variant = state.get("spawnQueue", [])
	if not queue_value is Array:
		return false
	for raw in queue_value:
		if not raw is Dictionary or not enemies_catalog.has(str(raw.get("kind", ""))):
			return false
		if int(raw.get("row", -1)) < 0 or int(raw.get("row", -1)) >= rows:
			return false
	var starts_value: Variant = state.get("waveStarts", [])
	if not starts_value is Array:
		return false
	for raw in starts_value:
		if not (raw is int or raw is float) or not is_finite(float(raw)):
			return false
	return true


func _level_number(entry: Dictionary) -> int:
	var levels_value: Variant = content_data.get("levels", [])
	if not levels_value is Array:
		return 0
	for index in levels_value.size():
		if levels_value[index] is Dictionary and str(levels_value[index].get("id", "")) == str(entry.get("id", "")):
			return index + 1
	return 0


func _add_event(event: Dictionary) -> void:
	var events: Array = state.get("events", [])
	events.append(event.duplicate(true))
	if events.size() > EVENT_LIMIT:
		events = events.slice(events.size() - EVENT_LIMIT, events.size())
	state.events = events


func _sync_rng_state() -> void:
	state.rngState = str(random.generator.state)


func _reject_restore() -> bool:
	state = {}
	level = {}
	config = {}
	return false


func _number(value: Variant) -> float:
	if value is int or value is float:
		return float(value)
	return -1.0
