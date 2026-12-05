class_name OrbitRaceRules
extends GameSession

const VERSION := 2
const MODE := "classic"
const MAX_PLAYERS := 2
const EVENT_LIMIT := 48
const STEP := 1.0 / 120.0
const LANE_COUNT := 3
const FINISH_DISTANCE := TAU

var _accumulator := 0.0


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
	var content: Dictionary = context.get("content", {}) if context.get("content") is Dictionary else {}
	var player_values: Array = context.get("players", [])
	var runners: Array = []
	for index in mini(MAX_PLAYERS, player_values.size()):
		runners.append(_runner(index, 0))
	state.merge({
		"orbitRaceVersion": VERSION, "gameId": "orbit_race", "modeId": MODE, "phase": "countdown",
		"players": player_values.duplicate(true), "runners": runners, "stages": content.get("stages", []), "tracks": content.get("tracks", []),
		"levelIndex": 0, "stageClearTimer": 0.0, "countdown": 2.6, "elapsed": 0.0, "stageElapsed": 0.0,
		"events": [], "winner": -1, "stageWinner": -1, "reason": "", "difficulty": str(context.get("difficulty", "normal")), "reported": false,
	}, true)
	_add_event({"type": "stage", "level": 1, "x": 0.5, "y": 0.5})
	_add_event({"type": "countdown", "count": 3, "x": 0.5, "y": 0.5})
	return state


func _runner(seat: int, lane: int) -> Dictionary:
	return {
		"seat": seat, "angle": 0.0, "direction": 1, "lane": lane, "targetLane": lane,
		"laps": 0, "totalLaps": 0, "distance": 0.0, "totalTravelled": 0.0, "speed": 0.0,
		"boostTime": 0.0, "boostCooldown": 0.0, "slowTime": 0.0, "collisionCooldown": 0.0,
		"boostCharge": 0.0, "overtakes": 0, "lapTimes": [], "bestLap": 0.0,
		"lastLapAt": 0.0, "trail": [], "stageWins": 0, "finished": false, "finishTime": 0.0,
		"cpu": players_count() == 1 and seat == 1, "cpuThink": 0.0,
	}


func players_count() -> int:
	var players_value: Variant = state.get("players", [])
	return players_value.size() if players_value is Array else 0


func is_cpu(seat: int) -> bool:
	var runners: Array = state.get("runners", [])
	return seat >= 0 and seat < runners.size() and bool(runners[seat].get("cpu", false))


func handle_input(action: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) not in ["playing", "countdown"]:
		return {"ok": false, "changed": false}
	var runners: Array = state.get("runners", [])
	var seat := clampi(int(action.get("seat", 0)), 0, maxi(0, runners.size() - 1))
	if seat < 0 or seat >= runners.size() or is_cpu(seat):
		return {"ok": false, "changed": false, "message": "这辆车由电脑驾驶"}
	var runner: Dictionary = runners[seat]
	match str(action.get("type", "")):
		"direction":
			var target := clampi(int(runner.get("targetLane", runner.get("lane", 0))) + (-1 if float(action.get("direction", 1.0)) < 0.0 else 1), 0, LANE_COUNT - 1)
			if target == int(runner.targetLane):
				return {"ok": false, "changed": false, "message": "已经在最边上的车道啦"}
			runner.targetLane = target
			runners[seat] = runner
			state.runners = runners
			_add_event({"type": "lane", "seat": seat, "lane": target})
			return {"ok": true, "changed": true}
		"lane":
			var target := clampi(int(runner.get("targetLane", runner.get("lane", 0))) + int(action.get("delta", 0)), 0, LANE_COUNT - 1)
			if target == int(runner.targetLane):
				return {"ok": false, "changed": false, "message": "已经在最边上的车道啦"}
			runner.targetLane = target
			runners[seat] = runner
			state.runners = runners
			_add_event({"type": "lane", "seat": seat, "lane": target})
			return {"ok": true, "changed": true}
		"boost":
			if float(runner.get("boostCooldown", 0.0)) > 0.0 or float(runner.get("boostCharge", 0.0)) < 0.95:
				return {"ok": false, "changed": false, "message": "跟着前车收集尾流，攒满能量再加速"}
			runner.boostTime = 0.90
			runner.boostCooldown = 2.2
			runner.boostCharge = 0.0
			runners[seat] = runner
			state.runners = runners
			_add_event({"type": "boost", "seat": seat, "x": 0.5, "y": 0.5})
			return {"ok": true, "changed": true}
	return {"ok": false, "changed": false}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) == "finished":
		return false
	_accumulator = minf(0.2, _accumulator + maxf(0.0, delta))
	var changed := false
	while _accumulator + 0.000001 >= STEP:
		_accumulator = maxf(0.0, _accumulator - STEP)
		_step(STEP)
		changed = true
	return changed


func _step(step: float) -> void:
	var phase := str(state.get("phase", ""))
	if phase == "countdown":
		state.countdown = maxf(0.0, float(state.countdown) - step)
		if float(state.countdown) <= 0.0:
			state.phase = "playing"
			_add_event({"type": "start", "x": 0.5, "y": 0.5})
		return
	if phase == "stage_clear":
		state.stageClearTimer = maxf(0.0, float(state.stageClearTimer) - step)
		if float(state.stageClearTimer) <= 0.0:
			_advance_stage()
		return
	if phase != "playing":
		return
	state.elapsed = float(state.elapsed) + step
	state.stageElapsed = float(state.stageElapsed) + step
	var runners: Array = state.runners
	for index in runners.size():
		if bool(runners[index].get("cpu", false)):
			_drive_cpu(index, step)
		_update_runner(index, step)
	_resolve_overtakes()
	if int(state.get("levelIndex", 0)) == int(state.get("stages", []).size()) - 1:
		if _all_finished():
			_finish("星环竞速全部完成")


func _update_runner(seat: int, step: float) -> void:
	var runners: Array = state.runners
	var runner: Dictionary = runners[seat]
	runner.boostCooldown = maxf(0.0, float(runner.get("boostCooldown", 0.0)) - step)
	runner.boostTime = maxf(0.0, float(runner.get("boostTime", 0.0)) - step)
	runner.slowTime = maxf(0.0, float(runner.get("slowTime", 0.0)) - step)
	runner.collisionCooldown = maxf(0.0, float(runner.get("collisionCooldown", 0.0)) - step)
	runner.lane = move_toward(float(runner.get("lane", 0.0)), float(runner.get("targetLane", 0.0)), step * 6.5)
	if bool(runner.get("finished", false)):
		runner.speed = move_toward(float(runner.speed), 0.0, step * 0.5)
		runners[seat] = runner
		state.runners = runners
		return
	var stage := _stage()
	var speed_scale := clampf(float(GameTuning.value("orbit_race", str(state.get("difficulty", "normal")), "speedScale", 1.0)), 0.65, 1.45)
	var target_speed := maxf(0.3, float(stage.get("baseSpeed", 1.18))) * speed_scale
	var lane := int(round(float(runner.lane)))
	var lane_speed := float(stage.get("laneSpeed", [1.0, 1.0, 1.0])[clampi(lane, 0, LANE_COUNT - 1)])
	target_speed *= lane_speed
	if _is_curve(float(runner.angle), stage):
		target_speed *= 0.72 if lane == 0 else 0.82 if lane == 1 else 0.91
	if _slipstream(seat):
		target_speed *= 1.06
		runner.boostCharge = minf(1.0, float(runner.boostCharge) + step * 0.75)
	else:
		runner.boostCharge = minf(1.0, float(runner.boostCharge) + step * 0.035)
	if float(runner.boostTime) > 0.0:
		target_speed *= 1.48
	if float(runner.slowTime) > 0.0:
		target_speed *= 0.58
	if bool(runner.get("cpu", false)):
		target_speed *= 0.91 + _cpu_skill() * 0.12
	runner.speed = move_toward(float(runner.speed), target_speed, step * 1.4)
	var old_angle := float(runner.angle)
	var travel := float(runner.speed) * step
	runner.angle = fposmod(old_angle + travel, TAU)
	runner.distance = float(runner.distance) + travel
	runner.totalTravelled = float(runner.totalTravelled) + travel
	_check_gate(seat, old_angle, travel)
	if int(runner.laps) >= target_laps():
		runner.finished = true
		runner.finishTime = float(state.stageElapsed)
		runners[seat] = runner
		state.runners = runners
		_add_event({"type": "racer_finish", "seat": seat, "time": runner.finishTime})
		_clear_stage(seat)
		return
	var trail: Array = runner.get("trail", [])
	trail.push_front({"angle": old_angle, "lane": float(runner.lane), "age": 0.0})
	for item in trail:
		item.age = float(item.get("age", 0.0)) + step
	runner.trail = trail.slice(0, 8)
	runners[seat] = runner
	state.runners = runners


func _check_gate(seat: int, old_angle: float, travel: float) -> void:
	var runner: Dictionary = state.runners[seat]
	var stage := _stage()
	var lane := int(round(float(runner.lane)))
	var angle := float(runner.angle)
	for raw in stage.get("gates", []):
		if not raw is Dictionary:
			continue
		if int(raw.get("lane", -1)) != lane:
			continue
		if _crosses(float(raw.get("angle", 0.0)), old_angle, travel):
			match str(raw.get("type", "boost")):
				"boost":
					runner.boostCharge = 1.0
					_add_event({"type": "boost_gate", "seat": seat, "x": 0.5, "y": 0.5})
				"hazard":
					if float(runner.collisionCooldown) <= 0.0:
						runner.slowTime = 0.70
						runner.collisionCooldown = 0.9
						_add_event({"type": "slow", "seat": seat, "x": 0.5, "y": 0.5})
	for raw in stage.get("hazardAngles", []):
		if _crosses(float(raw), old_angle, travel) and lane == 1:
			runner.slowTime = 0.55
			_add_event({"type": "slow", "seat": seat, "x": 0.5, "y": 0.5})
	if _crosses(0.0, old_angle, travel):
		runner.laps = int(runner.laps) + 1
		runner.totalLaps = int(runner.totalLaps) + 1
		var lap_time := float(state.stageElapsed) - float(runner.lastLapAt)
		runner.lastLapAt = float(state.stageElapsed)
		runner.lapTimes.append(lap_time)
		runner.bestLap = lap_time if float(runner.bestLap) <= 0.0 else minf(float(runner.bestLap), lap_time)
		_add_event({"type": "lap", "seat": seat, "laps": int(runner.laps), "time": lap_time, "x": 0.5, "y": 0.5})
	state.runners[seat] = runner


func _drive_cpu(seat: int, delta: float) -> void:
	var runners: Array = state.runners
	var cpu: Dictionary = runners[seat]
	cpu.cpuThink = float(cpu.get("cpuThink", 0.0)) - delta
	if cpu.cpuThink > 0.0:
		return
	cpu.cpuThink = lerpf(0.26, 0.11, _cpu_skill())
	var stage := _stage()
	var next_angle := fposmod(float(cpu.angle) + 0.28, TAU)
	var scores: Array[float] = []
	for lane in LANE_COUNT:
		var score := float(stage.get("laneSpeed", [1.0, 1.0, 1.0])[lane])
		if _is_curve(next_angle, stage):
			score += lane * 0.08
		for gate in stage.get("gates", []):
			if gate is Dictionary and int(gate.get("lane", -1)) == lane and absf(angle_difference(float(gate.get("angle", 0.0)), next_angle)) < 0.24:
				score += 0.32 if str(gate.get("type", "boost")) == "boost" else -0.75
		score -= absf(lane - float(cpu.lane)) * 0.035
		scores.append(score)
	var best := scores.find(scores.max())
	if best != int(cpu.targetLane):
		cpu.targetLane = best
	if _slipstream(seat) and float(cpu.boostCharge) >= 0.95 and float(cpu.boostCooldown) <= 0.0:
		cpu.boostTime = 0.90
		cpu.boostCooldown = 2.2
		cpu.boostCharge = 0.0
		_add_event({"type": "boost", "seat": seat})
	runners[seat] = cpu
	state.runners = runners


func _resolve_overtakes() -> void:
	var runners: Array = state.runners
	if runners.size() < 2:
		return
	var first: Dictionary = runners[0]
	var second: Dictionary = runners[1]
	var distance := float(second.distance) - float(first.distance)
	if absf(distance) < 0.09 and absf(float(first.lane) - float(second.lane)) < 0.40:
		var trailing := 1 if distance >= 0.0 else 0
		var leader := 1 - trailing
		if float(runners[trailing].collisionCooldown) <= 0.0:
			runners[trailing].slowTime = 0.30
			runners[trailing].collisionCooldown = 0.65
			runners[trailing].targetLane = _free_lane(trailing, int(round(float(runners[leader].lane))))
			_add_event({"type": "overtake", "seat": trailing, "x": 0.5, "y": 0.5})
	state.runners = runners


func _free_lane(seat: int, occupied: int) -> int:
	var current := int(round(float(state.runners[seat].lane)))
	for lane in [current, 0, 2, 1]:
		if lane != occupied:
			return lane
	return (current + 1) % LANE_COUNT


func _slipstream(seat: int) -> bool:
	var runners: Array = state.get("runners", [])
	if seat < 0 or seat >= runners.size() or runners.size() < 2:
		return false
	var other := 1 - seat
	return float(runners[other].distance) > float(runners[seat].distance) and float(runners[other].distance) - float(runners[seat].distance) < 0.28 and absf(float(runners[other].lane) - float(runners[seat].lane)) < 0.35


func _is_curve(angle: float, stage: Dictionary) -> bool:
	for raw in stage.get("curveRanges", []):
		if raw is Array and raw.size() == 2 and angle >= float(raw[0]) and angle <= float(raw[1]):
			return true
	return false


func _cpu_skill() -> float:
	return clampf(float(_stage().get("cpuSkill", 0.72)), 0.35, 1.0)


func _crosses(target: float, start: float, travel: float) -> bool:
	return fposmod(target - start, TAU) <= travel + 0.000001


func target_laps() -> int:
	return maxi(1, int(_stage().get("laps", 1)))


func _stage() -> Dictionary:
	var stages: Array = state.get("stages", [])
	if stages.is_empty():
		return {}
	return stages[clampi(int(state.get("levelIndex", 0)), 0, stages.size() - 1)]


func _clear_stage(winner: int) -> void:
	if str(state.get("phase", "")) != "playing":
		return
	state.phase = "stage_clear"
	state.stageClearTimer = 1.8
	state.stageWinner = winner
	var runner: Dictionary = state.runners[winner]
	runner.stageWins = int(runner.get("stageWins", 0)) + 1
	state.runners[winner] = runner
	_add_event({"type": "stage_clear", "winner": winner, "level": int(state.get("levelIndex", 0)) + 1, "x": 0.5, "y": 0.5})


func _advance_stage() -> void:
	var stages: Array = state.get("stages", [])
	var next_index := int(state.get("levelIndex", 0)) + 1
	if next_index >= stages.size():
		_finish("星环竞速全部完成")
		return
	state.levelIndex = next_index
	state.phase = "countdown"
	state.countdown = 2.0
	state.stageClearTimer = 0.0
	state.stageElapsed = 0.0
	var runners: Array = state.runners
	for index in runners.size():
		var previous := int(runners[index].get("stageWins", 0))
		var laps := int(runners[index].get("totalLaps", 0))
		runners[index] = _runner(index, index)
		runners[index].stageWins = previous
		runners[index].totalLaps = laps
	state.runners = runners
	_add_event({"type": "stage", "level": next_index + 1, "x": 0.5, "y": 0.5})


func _all_finished() -> bool:
	var runners: Array = state.get("runners", [])
	return not runners.is_empty() and runners.all(func(runner): return bool(runner.get("finished", false)))


func _finish(reason: String) -> void:
	if str(state.get("phase", "")) == "finished":
		return
	state.phase = "finished"
	state.reason = reason
	var runners: Array = state.get("runners", [])
	if runners.size() >= 2:
		var first_wins := int(runners[0].get("stageWins", 0))
		var second_wins := int(runners[1].get("stageWins", 0))
		state.winner = -1 if first_wins == second_wins else 0 if first_wins > second_wins else 1
	elif not runners.is_empty():
		state.winner = 0 if bool(runners[0].get("finished", false)) else 1
	_add_event({"type": "finish", "x": 0.5, "y": 0.5})


func result() -> Dictionary:
	if str(state.get("phase", "")) != "finished":
		return {}
	var runners: Array = state.get("runners", [])
	var scores: Array = []
	var wins: Array = []
	for runner in runners:
		scores.append(int(runner.get("totalLaps", runner.get("laps", 0))))
		wins.append(int(runner.get("stageWins", 0)))
	return {"winner": int(state.get("winner", -1)), "scores": scores, "stageWins": wins, "level": int(state.get("levelIndex", 0)) + 1, "reason": str(state.get("reason", "星环竞速完成")), "runners": runners.duplicate(true)}


func drain_events() -> Array:
	var events: Array = state.get("events", []).duplicate(true)
	state.events = []
	return events


func _add_event(event: Dictionary) -> void:
	var events: Array = state.get("events", [])
	events.append(event)
	if events.size() > EVENT_LIMIT:
		events = events.slice(events.size() - EVENT_LIMIT)
	state.events = events


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value.orbitRaceVersion = VERSION
	value.physicsAccumulator = _accumulator
	value.events = []
	return value


func restore(value: Dictionary) -> bool:
	if int(value.get("orbitRaceVersion", 0)) != VERSION or not super.restore(value):
		return false
	if str(state.get("gameId", "")) != "orbit_race" or str(state.get("modeId", "")) != MODE:
		state = {}
		return false
	if str(state.get("phase", "")) not in ["playing", "countdown", "stage_clear", "finished"]:
		state = {}
		return false
	var runners: Variant = state.get("runners", [])
	if not runners is Array or runners.is_empty() or runners.size() > MAX_PLAYERS:
		state = {}
		return false
	for runner in runners:
		if not runner is Dictionary:
			state = {}
			return false
		for key in ["angle", "direction", "laps", "totalTravelled", "distance", "lane"]:
			if not runner.get(key) is float and not runner.get(key) is int:
				state = {}
				return false
	_accumulator = clampf(float(value.get("physicsAccumulator", 0.0)), 0.0, 0.2)
	state.events = []
	return true
