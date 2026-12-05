class_name OrbitRaceRules
extends GameSession

## 4399 行为研究：https://www.4399.com/flash/10305.htm
## 只参考“双人同屏绕轨道竞速”的通用循环。
## 运动和赛道绘制为项目独立实现，参考 godot-demo-projects（MIT）。

const VERSION := 1
const MODE := "classic"
const MAX_PLAYERS := 2
const TAU_VALUE := TAU
const EVENT_LIMIT := 48
const CHECKPOINT_ANGLES := [PI * 0.5, PI, PI * 1.5, 0.0]


static func validate_catalog(value: Dictionary) -> Dictionary:
	var issues: Array[String] = []
	var stages_value: Variant = value.get("stages", [])
	if not stages_value is Array or stages_value.is_empty():
		issues.append("缺少 stages")
	else:
		for index in stages_value.size():
			var raw: Variant = stages_value[index]
			if not raw is Dictionary:
				issues.append("第 %s 关不是对象" % (index + 1))
				continue
			if int(raw.get("laps", 0)) < 1:
				issues.append("第 %s 关圈数无效" % (index + 1))
			if float(raw.get("baseSpeed", 0.0)) <= 0.0:
				issues.append("第 %s 关速度无效" % (index + 1))
	return {"ok": issues.is_empty(), "issues": issues}


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var content_value: Variant = context.get("content", {})
	var content: Dictionary = content_value if content_value is Dictionary else {}
	var player_values: Array = context.get("players", [])
	var players_state: Array = []
	for index in mini(MAX_PLAYERS, player_values.size()):
		players_state.append({
			"seat": index,
			"angle": 0.0,
			"direction": 1,
			"laps": 0,
			"totalLaps": 0,
			"checkpointIndex": 0,
			"totalTravelled": 0.0,
			"boostTime": 0.0,
			"boostCooldown": 0.0,
			"slowTime": 0.0,
			"lastSpeed": 0.0,
			"trail": [],
			"stageWins": 0,
		})
	state.merge({
		"orbitRaceVersion": VERSION,
		"gameId": "orbit_race",
		"modeId": MODE,
		"phase": "playing",
		"players": player_values.duplicate(true),
		"runners": players_state,
		"stages": content.get("stages", []),
		"tracks": content.get("tracks", []),
		"levelIndex": 0,
		"stageClearTimer": 0.0,
		"elapsed": 0.0,
		"events": [],
		"winner": -1,
		"reason": "",
		"difficulty": str(context.get("difficulty", "normal")),
		"reported": false,
	}, true)
	_add_event({"type": "stage", "level": 1, "x": 0.5, "y": 0.5})
	return state


func handle_input(action: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false}
	var runners: Array = state.get("runners", [])
	var seat := clampi(int(action.get("seat", 0)), 0, maxi(0, runners.size() - 1))
	if seat < 0 or seat >= runners.size():
		return {"ok": false, "changed": false}
	var runner: Dictionary = runners[seat]
	var kind := str(action.get("type", ""))
	if kind == "direction":
		var direction := signf(float(action.get("direction", 1.0)))
		runner.direction = 1 if direction >= 0.0 else -1
		runners[seat] = runner
		state.runners = runners
		return {"ok": true, "changed": true}
	if kind == "boost":
		if float(runner.get("boostCooldown", 0.0)) > 0.0:
			return {"ok": false, "changed": false, "message": "加速器还没准备好"}
		runner.boostTime = 0.36
		runner.boostCooldown = 1.3
		runners[seat] = runner
		state.runners = runners
		_add_event({"type": "boost", "seat": seat, "x": 0.5, "y": 0.5})
		return {"ok": true, "changed": true}
	return {"ok": false, "changed": false}


func tick(delta: float) -> bool:
	var step := clampf(delta, 0.0, 0.1)
	if step <= 0.0:
		return false
	if str(state.get("phase", "")) == "stage_clear":
		state.stageClearTimer = maxf(0.0, float(state.get("stageClearTimer", 0.0)) - step)
		if float(state.stageClearTimer) <= 0.0:
			_advance_stage()
		return true
	if str(state.get("phase", "")) != "playing":
		return false
	state.elapsed = float(state.get("elapsed", 0.0)) + step
	var stage := _stage()
	var speed_scale := clampf(float(GameTuning.value("orbit_race", str(state.get("difficulty", "normal")), "speedScale", 1.0)), 0.65, 1.45)
	var base_speed := maxf(0.3, float(stage.get("baseSpeed", 1.18))) * speed_scale
	var lap_goal := target_laps()
	var boost_angles: Array = stage.get("boostAngles", [])
	var hazard_angles: Array = stage.get("hazardAngles", [])
	var runners: Array = state.get("runners", []).duplicate(true)
	var finish_fractions: Dictionary = {}
	for seat in runners.size():
		var runner: Dictionary = runners[seat]
		runner.boostCooldown = maxf(0.0, float(runner.get("boostCooldown", 0.0)) - step)
		runner.boostTime = maxf(0.0, float(runner.get("boostTime", 0.0)) - step)
		runner.slowTime = maxf(0.0, float(runner.get("slowTime", 0.0)) - step)
		var speed := base_speed * (0.54 if float(runner.get("slowTime", 0.0)) > 0.0 else 1.0)
		if float(runner.get("boostTime", 0.0)) > 0.0:
			speed *= 1.62
		var direction := 1 if int(runner.get("direction", 1)) >= 0 else -1
		var old_angle := float(runner.get("angle", 0.0))
		var travelled := speed * step
		var angle := fposmod(old_angle + direction * travelled, TAU_VALUE)
		runner.angle = angle
		runner.lastSpeed = speed
		var checkpoint := int(runner.get("checkpointIndex", 0))
		var checkpoint_distance := _crossing_distance(old_angle, _checkpoint_angle(checkpoint, direction), direction)
		if checkpoint_distance <= travelled:
			runner.checkpointIndex = (checkpoint + 1) % CHECKPOINT_ANGLES.size()
			if int(runner.checkpointIndex) == 0:
				runner.laps = int(runner.laps) + 1
				runner.totalLaps = int(runner.get("totalLaps", 0)) + 1
				_add_event({"type": "lap", "seat": seat, "laps": int(runner.laps), "x": 0.5, "y": 0.5})
				if int(runner.laps) >= lap_goal:
					finish_fractions[seat] = checkpoint_distance / travelled
		runner.totalTravelled = float(runner.laps) * TAU + float(runner.get("checkpointIndex", 0)) * PI * 0.5
		if _crosses_any(old_angle, travelled, direction, boost_angles):
			if float(runner.get("boostTime", 0.0)) <= 0.0 and float(runner.get("boostCooldown", 0.0)) <= 0.0:
				runner.boostTime = 0.28
				runner.boostCooldown = 0.9
				_add_event({"type": "boost_gate", "seat": seat, "x": 0.5, "y": 0.5})
		if _crosses_any(old_angle, travelled, direction, hazard_angles):
			runner.slowTime = maxf(float(runner.get("slowTime", 0.0)), 0.55)
			_add_event({"type": "slow", "seat": seat, "x": 0.5, "y": 0.5})
		var trail: Array = runner.get("trail", [])
		trail.push_front({"angle": old_angle, "direction": direction, "age": 0.0})
		for item in trail:
			item.age = float(item.get("age", 0.0)) + step
		runner.trail = trail.slice(0, 8)
		runners[seat] = runner
	state.runners = runners
	if not finish_fractions.is_empty():
		_clear_stage(finish_fractions)
	return true


func result() -> Dictionary:
	if str(state.get("phase", "")) != "finished":
		return {}
	var runners: Array = state.get("runners", [])
	var scores: Array = []
	var wins: Array = []
	for runner in runners:
		scores.append(int(runner.get("totalLaps", runner.get("laps", 0))))
		wins.append(int(runner.get("stageWins", 0)))
	return {
		"winner": int(state.get("winner", -1)),
		"scores": scores,
		"stageWins": wins,
		"level": int(state.get("levelIndex", 0)) + 1,
		"reason": str(state.get("reason", "星轨竞速完成")),
	}


func drain_events() -> Array:
	var events_value: Variant = state.get("events", [])
	var events: Array = events_value.duplicate(true) if events_value is Array else []
	state.events = []
	return events


func restore(value: Dictionary) -> bool:
	if not super.restore(value):
		return false
	if str(state.get("gameId", "")) != "orbit_race" or str(state.get("modeId", "")) != MODE:
		state = {}
		return false
	if str(state.get("phase", "")) not in ["playing", "stage_clear", "finished"]:
		state = {}
		return false
	if not state.get("runners") is Array or state.runners.is_empty() or state.runners.size() > MAX_PLAYERS:
		state = {}
		return false
	for runner in state.runners:
		if not runner is Dictionary:
			state = {}
			return false
		for key in ["angle", "direction", "laps", "totalTravelled"]:
			if not _is_number(runner.get(key)):
				state = {}
				return false
	state.events = []
	return true


func _stage() -> Dictionary:
	var stages_value: Variant = state.get("stages", [])
	var stages: Array = stages_value if stages_value is Array else []
	if stages.is_empty():
		return {}
	var index := clampi(int(state.get("levelIndex", 0)), 0, stages.size() - 1)
	return stages[index] if stages[index] is Dictionary else {}


func target_laps() -> int:
	var difficulty := str(state.get("difficulty", "normal"))
	var normal := int(GameTuning.value("orbit_race", "normal", "laps", 3))
	var chosen := int(GameTuning.value("orbit_race", difficulty, "laps", normal))
	return maxi(1, int(_stage().get("laps", 1)) + chosen - normal)


func _clear_stage(finish_fractions: Dictionary) -> void:
	state.phase = "stage_clear"
	state.stageClearTimer = 1.15
	var winner := -1
	var runners: Array = state.get("runners", [])
	var first_crossing := INF
	var tied := false
	for seat in finish_fractions:
		var fraction := float(finish_fractions[seat])
		if fraction < first_crossing - 0.0001:
			winner = int(seat)
			first_crossing = fraction
			tied = false
		elif absf(fraction - first_crossing) <= 0.0001:
			tied = true
	if tied:
		winner = -1
	if winner < 0:
		state.stageWinner = -1
		_add_event({"type": "stage_clear", "winner": -1, "level": int(state.get("levelIndex", 0)) + 1, "x": 0.5, "y": 0.5})
		return
	var winner_entry: Dictionary = runners[winner]
	winner_entry.stageWins = int(winner_entry.get("stageWins", 0)) + 1
	runners[winner] = winner_entry
	state.runners = runners
	state.stageWinner = winner
	_add_event({"type": "stage_clear", "winner": winner, "level": int(state.get("levelIndex", 0)) + 1, "x": 0.5, "y": 0.5})


func _advance_stage() -> void:
	var stages_value: Variant = state.get("stages", [])
	var stages: Array = stages_value if stages_value is Array else []
	var next_index := int(state.get("levelIndex", 0)) + 1
	if next_index >= stages.size():
		_finish("星轨竞速全部完成")
		return
	state.levelIndex = next_index
	state.phase = "playing"
	state.stageClearTimer = 0.0
	var runners: Array = state.get("runners", []).duplicate(true)
	for index in runners.size():
		var runner: Dictionary = runners[index]
		runner.angle = 0.0
		runner.direction = 1
		runner.laps = 0
		runner.checkpointIndex = 0
		runner.totalTravelled = 0.0
		runner.trail = []
		runner.boostTime = 0.0
		runner.boostCooldown = 0.0
		runner.slowTime = 0.0
		runners[index] = runner
	state.runners = runners
	_add_event({"type": "stage", "level": next_index + 1, "x": 0.5, "y": 0.5})


func _finish(reason: String) -> void:
	if str(state.get("phase", "")) == "finished":
		return
	state.phase = "finished"
	state.reason = reason
	var runners: Array = state.get("runners", [])
	if runners.size() >= 2:
		var first_wins := int(runners[0].get("stageWins", 0))
		var second_wins := int(runners[1].get("stageWins", 0))
		if first_wins == second_wins:
			state.winner = -1
			state.reason = "星轨竞速打平"
		else:
			state.winner = 0 if first_wins > second_wins else 1
	elif not runners.is_empty():
		state.winner = 0
	_add_event({"type": "finish", "x": 0.5, "y": 0.5})


func _crosses_any(start: float, travel: float, direction: int, values: Array) -> bool:
	for raw in values:
		if _is_number(raw) and _crossing_distance(start, float(raw), direction) <= travel:
			return true
	return false


func _crossing_distance(start: float, target: float, direction: int) -> float:
	var distance := fposmod((target - start) * direction, TAU)
	return TAU if distance <= 0.000001 else distance


func _checkpoint_angle(index: int, direction: int) -> float:
	var safe_index := clampi(index, 0, CHECKPOINT_ANGLES.size() - 1)
	if direction < 0 and safe_index < CHECKPOINT_ANGLES.size() - 1:
		return TAU_VALUE - float(CHECKPOINT_ANGLES[safe_index])
	return float(CHECKPOINT_ANGLES[safe_index])


func _add_event(event: Dictionary) -> void:
	var events: Array = state.get("events", [])
	events.append(event)
	if events.size() > EVENT_LIMIT:
		events = events.slice(events.size() - EVENT_LIMIT)
	state.events = events


func _is_number(value: Variant) -> bool:
	return value is int or value is float
