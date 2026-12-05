class_name ShooterRules
extends GameSession

const VERSION := 3
const LOGIC_HZ := 120
const LOGIC_STEP := 1.0 / float(LOGIC_HZ)
const PLAYER_FIRE_INTERVAL := 0.16
const MAX_BULLETS := 80
const MAX_EVENTS := 48

const DEFAULT_WAVES := [
	{"name":"三朵云","enemies":[
		{"x":0.24,"delay":0.0,"pattern":"sine","speed":0.10,"hp":1,"shoot":1.7},
		{"x":0.50,"delay":0.35,"pattern":"straight","speed":0.12,"hp":1,"shoot":1.9},
		{"x":0.76,"delay":0.70,"pattern":"sine","speed":0.10,"hp":1,"shoot":1.7},
	]},
	{"name":"双翼","enemies":[
		{"x":0.18,"delay":0.0,"pattern":"left_dive","speed":0.12,"hp":1,"shoot":1.8},
		{"x":0.82,"delay":0.0,"pattern":"right_dive","speed":0.12,"hp":1,"shoot":1.8},
		{"x":0.35,"delay":0.55,"pattern":"straight","speed":0.14,"hp":2,"shoot":2.2},
		{"x":0.65,"delay":0.55,"pattern":"straight","speed":0.14,"hp":2,"shoot":2.2},
	]},
	{"name":"波浪","enemies":[
		{"x":0.16,"delay":0.0,"pattern":"sine","speed":0.12,"hp":1,"shoot":1.5},
		{"x":0.32,"delay":0.22,"pattern":"sine","speed":0.12,"hp":1,"shoot":1.5},
		{"x":0.50,"delay":0.44,"pattern":"sine","speed":0.12,"hp":1,"shoot":1.5},
		{"x":0.68,"delay":0.66,"pattern":"sine","speed":0.12,"hp":1,"shoot":1.5},
		{"x":0.84,"delay":0.88,"pattern":"sine","speed":0.12,"hp":1,"shoot":1.5},
	]},
	{"name":"守卫","enemies":[
		{"x":0.20,"delay":0.0,"pattern":"straight","speed":0.09,"hp":2,"shoot":1.3},
		{"x":0.80,"delay":0.0,"pattern":"straight","speed":0.09,"hp":2,"shoot":1.3},
		{"x":0.50,"delay":0.9,"pattern":"left_dive","speed":0.13,"hp":2,"shoot":2.0},
	]},
]

var config: Dictionary = {}
var _accumulator := 0.0


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var players_value: Variant = context.get("players", [])
	if not players_value is Array or players_value.size() != 1:
		return _empty("云朵飞行队是单人街机，只能选一位小朋友")
	var difficulty := str(context.get("difficulty", "normal"))
	if difficulty not in ["easy", "normal", "challenge"]:
		difficulty = GameTuning.resolve("auto", players_value)
	config = _sanitize_config(context.get("config", {}), difficulty)
	state.merge({
		"shooterVersion": VERSION,
		"gameId": "shooter",
		"modeId": "arcade",
		"phase": "playing",
		"difficulty": difficulty,
		"player": {
			"x": 0.50,
			"y": 0.82,
			"hearts": 3,
			"maxHearts": 5,
			"fireTimer": 0.0,
			"invuln": 1.1,
			"power": 1,
			"shield": 0.0,
		},
		"enemies": [],
		"playerBullets": [],
		"enemyBullets": [],
		"pickups": [],
		"nextWave": 0.9,
		"wave": 0,
		"waveTemplate": 0,
		"score": 0,
		"kills": 0,
		"combo": 0,
		"maxCombo": 0,
		"elapsed": 0.0,
		"nextBulletId": 1,
		"events": [],
		"config": config,
		"winner": -1,
		"reason": "",
		"reported": false,
		"shield": 0,
		"waveKills": 0,
		"waveTarget": 0,
		"bossPhase": 0,
		"bossDefeated": false,
		"milestones": [],
	}, true)
	_accumulator = 0.0
	return state


func _empty(message: String) -> Dictionary:
	state = {
		"shooterVersion": VERSION,
		"gameId": "shooter",
		"modeId": "arcade",
		"phase": "result",
		"player": {},
		"enemies": [],
		"playerBullets": [],
		"enemyBullets": [],
		"pickups": [],
		"score": 0,
		"kills": 0,
		"wave": 0,
		"elapsed": 0.0,
		"reason": message,
		"loadError": message,
		"reported": false,
	}
	return state


func handle_input(action: Dictionary) -> Dictionary:
	match str(action.get("type", "")):
		"move":
			return move_player(float(action.get("x", 0.5)), float(action.get("y", 0.82)))
		"fire":
			return _fire_player()
		"restart":
			return {"ok": false, "message": "请从结算页重新开始"}
	return {"ok": false, "changed": false, "message": "这个操作现在不能用"}


func move_player(x: float, y: float) -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false}
	var player: Dictionary = state.get("player", {})
	player.x = clampf(x, 0.08, 0.92)
	player.y = clampf(y, 0.46, 0.92)
	state.player = player
	return {"ok": true, "changed": true}


func _fire_player() -> Dictionary:
	if str(state.get("phase", "")) != "playing":
		return {"ok": false, "changed": false}
	var player: Dictionary = state.get("player", {})
	if float(player.get("fireTimer", 0.0)) > 0.0:
		return {"ok": false, "changed": false}
	_spawn_player_bullets()
	player.fireTimer = float(config.get("fireInterval", PLAYER_FIRE_INTERVAL))
	state.player = player
	return {"ok": true, "changed": true}


func tick(delta: float) -> bool:
	if str(state.get("phase", "")) != "playing" or delta <= 0.0:
		return false
	_accumulator = minf(_accumulator + delta, 0.25)
	var changed := false
	while _accumulator >= LOGIC_STEP:
		_step(LOGIC_STEP)
		_accumulator -= LOGIC_STEP
		changed = true
		if str(state.get("phase", "")) != "playing":
			break
	return changed


func _step(delta: float) -> void:
	state.elapsed = float(state.get("elapsed", 0.0)) + delta
	_tick_player(delta)
	_tick_waves(delta)
	_tick_enemies(delta)
	_tick_bullets(delta)
	_tick_pickups(delta)
	_check_collisions()
	state.events = (state.get("events", []) as Array).slice(-MAX_EVENTS)
	if int(state.get("player", {}).get("hearts", 0)) <= 0:
		_finish("云朵飞机没有心了")


func _tick_player(delta: float) -> void:
	var player: Dictionary = state.get("player", {})
	player.fireTimer = maxf(0.0, float(player.get("fireTimer", 0.0)) - delta)
	player.invuln = maxf(0.0, float(player.get("invuln", 0.0)) - delta)
	state.player = player
	if float(player.get("fireTimer", 0.0)) <= 0.0:
		_spawn_player_bullets()
		player.fireTimer = float(config.get("fireInterval", PLAYER_FIRE_INTERVAL))
		state.player = player


func _spawn_player_bullets() -> void:
	var player: Dictionary = state.get("player", {})
	var bullets: Array = state.get("playerBullets", [])
	var power := clampi(int(player.get("power", 1)), 1, 3)
	var offsets := [0.0]
	if power == 2:
		offsets = [-0.018, 0.018]
	elif power >= 3:
		offsets = [-0.040, 0.0, 0.040]
	for offset in offsets:
		var bullet_id := int(state.get("nextBulletId", 1))
		state.nextBulletId = bullet_id + 1
		bullets.append({
			"id": bullet_id,
			"x": float(player.get("x", 0.5)) + float(offset),
			"y": float(player.get("y", 0.82)) - 0.04,
			"vx": float(offset) * 1.4,
			"vy": -float(config.get("bulletSpeed", 1.40)),
			"radius": 0.012,
		})
	state.playerBullets = bullets
	_add_event({"type": "fire", "x": float(player.get("x", 0.5)), "y": float(player.get("y", 0.82))})


func _tick_waves(delta: float) -> void:
	var active: Array = state.get("enemies", [])
	if not active.is_empty() or bool(state.get("bossDefeated", false)):
		return
	var next_wave := float(state.get("nextWave", 0.0)) - delta
	state.nextWave = next_wave
	if next_wave > 0.0:
		return
	var wave := int(state.get("wave", 0)) + 1
	state.wave = wave
	var templates: Array = config.get("waves", DEFAULT_WAVES)
	var template_index := posmod(wave - 1, templates.size())
	var template: Dictionary = templates[template_index] if templates[template_index] is Dictionary else DEFAULT_WAVES[0]
	var entries: Array = template.get("enemies", [])
	var difficulty_scale := float(config.get("enemyDensity", 1.0))
	state.waveKills = 0
	state.waveTarget = maxi(1, int(ceil(float(entries.size()) * difficulty_scale)))
	_spawn_wave(template, wave)
	state.nextWave = float(config.get("waveGap", 1.3))
	_add_event({"type": "wave", "wave": wave, "name": str(template.get("name", "云朵"))})


func _spawn_wave(template: Dictionary, wave: int) -> void:
	var enemies: Array = []
	var entries: Array = template.get("enemies", [])
	if bool(template.get("boss", false)):
		enemies.append({
			"id": "storm-mother", "x": 0.5, "y": -0.16, "targetY": 0.17,
			"pattern": "boss", "speed": 0.15, "hp": 42, "maxHp": 42,
			"shootTimer": 1.0, "attack": "aim", "attackStep": 0,
			"bossPhase": 1, "phase": 0.0, "radius": 0.10, "kind": "boss",
		})
		state.bossPhase = 1
		state.waveTarget = 1
		_add_event({"type": "boss_phase", "phase": 1, "name": "风暴母舰"})
		state.enemies = enemies
		return
	var difficulty_scale := float(config.get("enemyDensity", 1.0))
	var count := maxi(1, int(ceil(float(entries.size()) * difficulty_scale)))
	for index in count:
		var raw: Dictionary = entries[index % entries.size()] if entries[index % entries.size()] is Dictionary else {}
		var x := clampf(float(raw.get("x", 0.5)) + sin(float(wave) * 0.7 + float(index)) * 0.035, 0.10, 0.90)
		var target_y := float(raw.get("y", 0.20 + float(index / 3) * 0.10))
		enemies.append({
			"id": "enemy-%s-%s" % [wave, index],
			"x": x,
			"y": -0.08 - float(raw.get("delay", 0.0)),
			"pattern": str(raw.get("pattern", "sine")), "targetY": target_y,
			"baseX": x, "attack": str(raw.get("attack", "aim")),
			"age": 0.0, "maxHp": maxi(1, int(raw.get("hp", 1))),
			"speed": float(raw.get("speed", 0.10)) * float(config.get("enemySpeed", 1.0)),
			"hp": maxi(1, int(raw.get("hp", 1)) + (1 if wave % 7 == 0 else 0)),
			"shootEvery": maxf(0.55, float(raw.get("shoot", 1.8)) / float(config.get("fireRate", 1.0))),
			"shootTimer": float(raw.get("shoot", 1.8)) * 0.55,
			"phase": float(index) * 0.7,
			"radius": 0.045,
			"kind": "cloud",
		})
	state.enemies = enemies


func _tick_enemies(delta: float) -> void:
	var enemies: Array = state.get("enemies", [])
	var kept: Array = []
	for raw in enemies:
		if not raw is Dictionary:
			continue
		var enemy: Dictionary = raw
		enemy.age = float(enemy.get("age", 0.0)) + delta
		var target_y := float(enemy.get("targetY", 0.20))
		if str(enemy.get("kind", "")) == "boss":
			_tick_boss(enemy, delta)
			kept.append(enemy)
			continue
		enemy.y = move_toward(float(enemy.get("y", 0.0)), target_y, float(enemy.get("speed", 0.1)) * delta)
		match str(enemy.get("pattern", "sine")):
			"left_dive":
				enemy.x = float(enemy.get("baseX", 0.5)) - sin(float(enemy.age) * 1.4) * 0.06
			"right_dive":
				enemy.x = float(enemy.get("baseX", 0.5)) + sin(float(enemy.age) * 1.4) * 0.06
			"sine":
				enemy.x = clampf(float(enemy.get("baseX", 0.5)) + sin(float(enemy.age) * 1.8 + float(enemy.get("phase", 0.0))) * 0.06, 0.08, 0.92)
		if bool(enemy.get("telegraph", false)):
			if float(enemy.age) >= float(enemy.get("fireAt", 0.8)):
				enemy.telegraph = false
				_spawn_enemy_bullet(enemy)
				enemy.shootTimer = float(enemy.get("shootEvery", 1.8))
			kept.append(enemy)
			continue
		var shoot_timer := float(enemy.get("shootTimer", 0.0)) - delta
		if shoot_timer <= 0.0 and float(enemy.y) > 0.04:
			enemy.telegraph = true
			enemy.fireAt = float(enemy.age) + 0.46
		enemy.shootTimer = shoot_timer
		kept.append(enemy)
	state.enemies = kept


func _spawn_enemy_bullet(enemy: Dictionary) -> void:
	var bullets: Array = state.get("enemyBullets", [])
	if bullets.size() >= MAX_BULLETS:
		return
	var enemy_x := float(enemy.get("x", 0.5))
	var player: Dictionary = state.get("player", {})
	var velocity := Vector2(float(player.get("x", 0.5)) - enemy_x, float(player.get("y", 0.82)) - float(enemy.get("y", 0.0))).normalized() * float(config.get("enemyBulletSpeed", 0.46))
	var angles := [0.0]
	if str(enemy.get("attack", "aim")) == "spread":
		angles = [-0.18, 0.0, 0.18]
	for angle in angles:
		bullets.append({"x": enemy_x, "y": float(enemy.get("y", 0.0)) + 0.035, "vx": velocity.rotated(angle).x, "vy": velocity.rotated(angle).y, "radius": 0.017, "shape": "orb"})
	state.enemyBullets = bullets
	_add_event({"type": "enemy_fire", "x": enemy_x, "y": float(enemy.get("y", 0.0))})


func _tick_boss(enemy: Dictionary, delta: float) -> void:
	enemy.y = move_toward(float(enemy.y), float(enemy.targetY), float(enemy.speed) * delta)
	enemy.phase = float(enemy.get("phase", 0.0)) + delta
	enemy.x = 0.5 + sin(float(enemy.phase) * 0.8) * 0.22
	var ratio := float(enemy.get("hp", 1)) / maxf(1.0, float(enemy.get("maxHp", 42)))
	var phase := 1 if ratio > 0.66 else 2 if ratio > 0.33 else 3
	if phase != int(enemy.get("bossPhase", 1)):
		enemy.bossPhase = phase
		state.bossPhase = phase
		enemy.shootTimer = 1.1
		enemy.telegraph = false
		state.enemyBullets = []
		state.pickups = (state.get("pickups", []) as Array) + [{"x": float(enemy.x), "y": float(enemy.y), "kind": "power"}]
		_add_event({"type": "boss_phase", "phase": phase, "name": "母舰变招 %s" % phase})
	if float(enemy.y) < 0.08:
		return
	if bool(enemy.get("telegraph", false)):
		if float(enemy.phase) >= float(enemy.get("fireAt", 0.0)):
			enemy.telegraph = false
			_spawn_boss_pattern(enemy)
			enemy.shootTimer = 1.7 - float(phase) * 0.20
		return
	enemy.shootTimer = float(enemy.get("shootTimer", 1.0)) - delta
	if float(enemy.shootTimer) <= 0.0:
		enemy.telegraph = true
		enemy.fireAt = float(enemy.phase) + 0.75
		enemy.attackStep = int(enemy.get("attackStep", 0)) + 1
		_add_event({"type": "boss_warning", "x": float(enemy.x), "y": float(enemy.y), "phase": phase, "pattern": phase})


func _spawn_boss_pattern(enemy: Dictionary) -> void:
	var bullets: Array = state.get("enemyBullets", [])
	var phase := int(enemy.get("bossPhase", 1))
	var player: Dictionary = state.get("player", {})
	var aim := Vector2(float(player.get("x", 0.5)) - float(enemy.x), float(player.get("y", 0.82)) - float(enemy.y)).angle()
	var count := 3 if phase == 1 else 7 if phase == 2 else 9
	for index in count:
		var angle := aim + (float(index) - float(count - 1) * 0.5) * (0.16 if phase == 1 else TAU / float(count))
		var speed := float(config.get("enemyBulletSpeed", 0.46)) * (0.80 if phase >= 2 else 1.0)
		bullets.append({"x": float(enemy.x), "y": float(enemy.y) + 0.035, "vx": cos(angle) * speed, "vy": sin(angle) * speed, "radius": 0.018, "shape": "storm"})
	state.enemyBullets = bullets.slice(-MAX_BULLETS)
	_add_event({"type": "enemy_fire", "x": float(enemy.x), "y": float(enemy.y), "boss": true})


func _tick_bullets(delta: float) -> void:
	var bullets: Array = state.get("playerBullets", [])
	var kept: Array = []
	for raw in bullets:
		if not raw is Dictionary:
			continue
		var bullet: Dictionary = raw
		bullet.x = float(bullet.get("x", 0.5)) + float(bullet.get("vx", 0.0)) * delta
		bullet.y = float(bullet.get("y", 0.8)) + float(bullet.get("vy", -1.0)) * delta
		if float(bullet.get("y", 0.0)) > -0.08 and float(bullet.get("x", 0.0)) > -0.05 and float(bullet.get("x", 0.0)) < 1.05:
			kept.append(bullet)
	state.playerBullets = kept
	var foe_bullets: Array = state.get("enemyBullets", [])
	var enemy_kept: Array = []
	for raw in foe_bullets:
		if not raw is Dictionary:
			continue
		var bullet: Dictionary = raw
		bullet.x = float(bullet.get("x", 0.5)) + float(bullet.get("vx", 0.0)) * delta
		bullet.y = float(bullet.get("y", 0.0)) + float(bullet.get("vy", 0.45)) * delta
		if float(bullet.get("y", 0.0)) < 1.12 and float(bullet.get("x", 0.0)) > -0.05 and float(bullet.get("x", 0.0)) < 1.05:
			enemy_kept.append(bullet)
	state.enemyBullets = enemy_kept


func _tick_pickups(delta: float) -> void:
	var pickups: Array = state.get("pickups", [])
	var kept: Array = []
	for raw in pickups:
		if not raw is Dictionary:
			continue
		var pickup: Dictionary = raw
		pickup.y = float(pickup.get("y", 0.0)) + float(config.get("pickupFallSpeed", 0.16)) * delta
		if float(pickup.get("y", 0.0)) < 1.10:
			kept.append(pickup)
	state.pickups = kept


func _check_collisions() -> void:
	var enemies: Array = state.get("enemies", [])
	var player_bullets: Array = state.get("playerBullets", [])
	var remaining_enemies: Array = []
	var remaining_bullets: Array = []
	var hit_bullets := {}
	for enemy_raw in enemies:
		if not enemy_raw is Dictionary:
			continue
		var enemy: Dictionary = enemy_raw
		var destroyed := false
		for bullet_raw in player_bullets:
			if not bullet_raw is Dictionary:
				continue
			var bullet: Dictionary = bullet_raw
			var bullet_id := int(bullet.get("id", -1))
			if hit_bullets.has(bullet_id):
				continue
			if _distance_squared(enemy, bullet) <= pow(float(enemy.get("radius", 0.045)) + float(bullet.get("radius", 0.012)), 2.0):
				hit_bullets[bullet_id] = true
				enemy.hp = int(enemy.get("hp", 1)) - 1
				if int(enemy.hp) <= 0:
					destroyed = true
					state.score = int(state.get("score", 0)) + 20 + int(state.get("wave", 1)) * 2
					state.kills = int(state.get("kills", 0)) + 1
					state.waveKills = int(state.get("waveKills", 0)) + 1
					state.combo = int(state.get("combo", 0)) + 1
					state.maxCombo = maxi(int(state.get("maxCombo", 0)), int(state.get("combo", 0)))
					if str(enemy.get("kind", "")) == "boss":
						state.bossDefeated = true
						state.score = int(state.get("score", 0)) + 600
						_add_event({"type": "boss_down", "x": float(enemy.get("x", 0.5)), "y": float(enemy.get("y", 0.0))})
					if int(state.get("combo", 0)) in [3, 6, 9]:
						state.pickups = (state.get("pickups", []) as Array) + [{
							"x": float(enemy.get("x", 0.5)),
							"y": float(enemy.get("y", 0.0)),
							"kind": "power" if int(state.get("combo", 0)) != 9 else "heart",
						}]
					_add_event({"type": "enemy_down", "x": float(enemy.get("x", 0.5)), "y": float(enemy.get("y", 0.0))})
					break
		if not destroyed:
			remaining_enemies.append(enemy)
	for bullet_raw in player_bullets:
		if bullet_raw is Dictionary and not hit_bullets.has(int(bullet_raw.get("id", -1))):
			remaining_bullets.append(bullet_raw)
	state.enemies = remaining_enemies
	state.playerBullets = remaining_bullets
	var player: Dictionary = state.get("player", {})
	var hearts := int(player.get("hearts", 0))
	if float(player.get("invuln", 0.0)) > 0.0:
		return
	var foe_bullets: Array = state.get("enemyBullets", [])
	var enemy_kept: Array = []
	for raw in foe_bullets:
		if raw is Dictionary and _distance_squared(player, raw) <= pow(0.035 + float(raw.get("radius", 0.016)), 2.0):
			hearts -= 1
			player.invuln = 1.15
			state.player = player
			state.combo = 0
			_add_event({"type": "hurt", "x": float(player.get("x", 0.5)), "y": float(player.get("y", 0.82))})
		else:
			enemy_kept.append(raw)
	state.enemyBullets = enemy_kept
	for enemy_raw in state.get("enemies", []):
		if not enemy_raw is Dictionary:
			continue
		if _distance_squared(player, enemy_raw) <= pow(0.035 + float(enemy_raw.get("radius", 0.045)), 2.0):
			hearts -= 1
			player.invuln = 1.15
			state.player = player
			state.combo = 0
			_add_event({"type": "hurt", "x": float(player.get("x", 0.5)), "y": float(player.get("y", 0.82))})
			break
	player.hearts = maxi(0, hearts)
	player.power = maxi(1, int(player.get("power", 1)) - (1 if hearts < int(player.get("hearts", hearts)) else 0))
	state.player = player
	_check_wave_clear()
	var pickups: Array = state.get("pickups", [])
	var kept_pickups: Array = []
	for raw in pickups:
		if not raw is Dictionary:
			continue
		var pickup: Dictionary = raw
		if _distance_squared(player, pickup) <= 0.075 * 0.075:
			if str(pickup.get("kind", "power")) == "heart":
				player.hearts = mini(int(player.get("maxHearts", 5)), int(player.get("hearts", 0)) + 1)
				_add_event({"type": "heal", "x": float(player.get("x", 0.5)), "y": float(player.get("y", 0.82))})
			else:
				player.power = mini(3, int(player.get("power", 1)) + 1)
				_add_event({"type": "power", "x": float(player.get("x", 0.5)), "y": float(player.get("y", 0.82))})
		else:
			kept_pickups.append(pickup)
	state.player = player
	state.pickups = kept_pickups


func _finish(reason: String) -> void:
	if str(state.get("phase", "")) == "result":
		return
	state.phase = "result"
	state.reason = reason
	state.winner = -1
	_add_event({"type": "finished", "reason": reason})


func _check_wave_clear() -> void:
	if int(state.get("waveKills", 0)) < int(state.get("waveTarget", 1)):
		return
	var bonus := 80 + int(state.get("wave", 1)) * 25
	state.score = int(state.get("score", 0)) + bonus
	state.nextWave = minf(float(config.get("waveGap", 1.3)), 0.35)
	state.waveKills = 0
	var milestones: Array = state.get("milestones", [])
	if int(state.get("wave", 1)) % 3 == 0 and not milestones.has(int(state.wave)):
		milestones.append(int(state.wave))
		state.player.hearts = mini(int(state.player.get("maxHearts", 5)), int(state.player.get("hearts", 0)) + 1)
	state.milestones = milestones
	_add_event({"type": "wave_clear", "wave": int(state.get("wave", 1)), "bonus": bonus})


func result() -> Dictionary:
	if str(state.get("phase", "")) != "result":
		return {}
	return {
		"winner": -1,
		"phase": "result",
		"reason": str(state.get("reason", "云朵飞行队结束")),
		"score": int(state.get("score", 0)),
		"kills": int(state.get("kills", 0)),
		"wave": int(state.get("wave", 0)),
		"maxCombo": int(state.get("maxCombo", 0)),
		"elapsed": float(state.get("elapsed", 0.0)),
		"hearts": int(state.get("player", {}).get("hearts", 0)),
		"bossDefeated": bool(state.get("bossDefeated", false)),
	}


func snapshot() -> Dictionary:
	var value := super.snapshot()
	value.events = []
	value.shooterVersion = VERSION
	return value


func restore(value: Dictionary) -> bool:
	if _int(value.get("shooterVersion", null)) not in [2, VERSION]:
		return false
	if not super.restore(value):
		return false
	var players_value: Variant = state.get("players", null)
	if not players_value is Array or (players_value as Array).size() != 1:
		return _reject()
	var player: Variant = state.get("player", null)
	if not player is Dictionary:
		return _reject()
	if not _finite(player.get("x")) or not _finite(player.get("y")):
		return _reject()
	if float(player.get("x", -1)) < 0.05 or float(player.get("x", 2)) > 0.95:
		return _reject()
	if float(player.get("y", -1)) < 0.40 or float(player.get("y", 2)) > 0.98:
		return _reject()
	if not state.get("enemies") is Array or not state.get("playerBullets") is Array or not state.get("enemyBullets") is Array or not state.get("pickups") is Array:
		return _reject()
	if str(state.get("gameId", "")) != "shooter" or str(state.get("modeId", "")) != "arcade":
		return _reject()
	state.phase = "result" if str(state.get("phase", "")) == "result" else "playing"
	state.config = _sanitize_config(state.get("config", {}), str(state.get("difficulty", "normal")))
	if int(value.get("shooterVersion", 0)) == 2:
		for enemy in state.enemies:
			if not enemy is Dictionary:
				continue
			enemy.targetY = float(enemy.get("targetY", clampf(float(enemy.get("y", 0.2)), 0.12, 0.43)))
			enemy.baseX = float(enemy.get("baseX", enemy.get("x", 0.5)))
			enemy.age = float(enemy.get("age", 0.0))
			enemy.attack = str(enemy.get("attack", "aim"))
	return true


func _sanitize_config(value: Variant, difficulty: String) -> Dictionary:
	var source: Dictionary = value if value is Dictionary else {}
	var level: Dictionary = source.get("difficulty", {}).get(difficulty, {}) if source.get("difficulty") is Dictionary else {}
	var waves_value: Variant = source.get("waves", DEFAULT_WAVES)
	var waves: Array = waves_value if waves_value is Array and not waves_value.is_empty() else DEFAULT_WAVES.duplicate(true)
	return {
		"fireInterval": clampf(float(level.get("fireInterval", 0.16)), 0.08, 0.35),
		"bulletSpeed": clampf(float(level.get("bulletSpeed", 1.40)), 0.8, 2.2),
		"enemyBulletSpeed": clampf(float(level.get("enemyBulletSpeed", 0.46)), 0.2, 1.0),
		"enemySpeed": clampf(float(level.get("enemySpeed", 1.0)), 0.6, 1.7),
		"enemyDensity": clampf(float(level.get("enemyDensity", 1.0)), 0.7, 1.6),
		"fireRate": clampf(float(level.get("fireRate", 1.0)), 0.6, 1.8),
		"waveGap": clampf(float(level.get("waveGap", 1.3)), 0.5, 2.5),
		"pickupFallSpeed": 0.16,
		"waves": waves,
	}


func drain_events() -> Array:
	var result: Array = state.get("events", []).duplicate(true)
	state.events = []
	return result


func _add_event(event: Dictionary) -> void:
	var events: Array = state.get("events", [])
	events.append(event)
	state.events = events


func _reject() -> bool:
	state = {}
	_accumulator = 0.0
	return false


static func _distance_squared(first: Dictionary, second: Dictionary) -> float:
	var dx := float(first.get("x", 0.0)) - float(second.get("x", 0.0))
	var dy := float(first.get("y", 0.0)) - float(second.get("y", 0.0))
	return dx * dx + dy * dy


static func _finite(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


static func _int(value: Variant) -> int:
	if value is int:
		return int(value)
	if value is float and is_finite(float(value)):
		return int(value)
	return -2147483648
