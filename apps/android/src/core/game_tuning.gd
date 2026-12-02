class_name GameTuning
extends RefCounted

const LEVELS := ["easy", "normal", "challenge"]

const FALLBACK := {
	"math": {"kind":"quiz","rounds":{"easy":6,"normal":8,"challenge":10},"starThresholds":{"easy":[0.5,0.75,1.0],"normal":[0.6,0.8,1.0],"challenge":[0.75,0.9,1.0]}},
	"pinyin": {"kind":"quiz","rounds":{"easy":6,"normal":8,"challenge":10},"starThresholds":{"easy":[0.5,0.75,1.0],"normal":[0.6,0.8,1.0],"challenge":[0.75,0.9,1.0]}},
	"patterns": {"kind":"quiz","rounds":{"easy":6,"normal":8,"challenge":10},"starThresholds":{"easy":[0.5,0.75,1.0],"normal":[0.6,0.8,1.0],"challenge":[0.75,0.9,1.0]}},
	"animals": {"kind":"quiz","rounds":{"easy":6,"normal":8,"challenge":10},"starThresholds":{"easy":[0.5,0.75,1.0],"normal":[0.6,0.8,1.0],"challenge":[0.75,0.9,1.0]}},
	"trivia": {"kind":"quiz","rounds":{"easy":6,"normal":8,"challenge":10},"starThresholds":{"easy":[0.5,0.75,1.0],"normal":[0.6,0.8,1.0],"challenge":[0.75,0.9,1.0]}},
	"tangram": {"kind":"puzzle","hints":{"easy":3,"normal":2,"challenge":1},"threeStarMistakes":{"easy":0,"normal":0,"challenge":0},"twoStarMistakes":{"easy":4,"normal":3,"challenge":2},"undos":{"easy":99,"normal":9,"challenge":3}},
	"spot": {"kind":"spot","hints":{"easy":3,"normal":2,"challenge":1}},
	"shop": {"kind":"shop","rounds":{"easy":4,"normal":6,"challenge":8},"hints":{"easy":3,"normal":2,"challenge":1},"starThresholds":{"easy":[0.5,0.75,1.0],"normal":[0.6,0.8,1.0],"challenge":[0.75,0.9,1.0]}},
	"fruit_slice": {"kind":"action","practiceWaves":3,"practiceFruits":24,"challengeSeconds":60,"spawnDelay":{"easy":1.55,"normal":1.15,"challenge":0.82},"maxFruits":{"easy":5,"normal":7,"challenge":9},"bombChance":{"easy":0.0,"normal":0.12,"challenge":0.18},"bonusChance":{"easy":0.08,"normal":0.10,"challenge":0.12},"comboWindow":{"easy":0.58,"normal":0.46,"challenge":0.36}},
	"robot": {"kind":"puzzle","difficultyEnabled":false},
	"sentence_train": {"kind":"language","difficultyEnabled":false},
	"pipes": {"kind":"puzzle","difficultyEnabled":false},
	"tank": {"kind":"action","difficultyEnabled":false},
	"sokoban": {"kind":"puzzle","difficultyEnabled":false},
	"circuit": {"kind":"circuit","difficultyEnabled":false},
	"pinball": {"kind":"action","difficultyEnabled":false},
	"breakout": {"kind":"action","difficultyEnabled":false},
	"air_hockey": {"kind":"action","difficultyEnabled":false},
	"rhythm": {"kind":"rhythm","difficultyEnabled":false},
	"garbage_sort": {"kind":"life","difficultyEnabled":false},
	"kitchen": {"kind":"life","difficultyEnabled":false},
	"maze": {"kind":"puzzle","difficultyEnabled":false},
	"slide_puzzle": {"kind":"puzzle","difficultyEnabled":false},
	"bubble": {"kind":"action","difficultyEnabled":false},
	"pixel_art": {"kind":"creative","difficultyEnabled":false},
	"workbook": {"kind":"quiz","rounds":{"easy":8,"normal":10,"challenge":12},"starThresholds":{"easy":[0.5,0.75,1.0],"normal":[0.6,0.8,1.0],"challenge":[0.75,0.9,1.0]}},
	"memory": {"kind":"memory","pairsDelta":{"easy":-2,"normal":0,"challenge":2},"previewSeconds":{"easy":1.2,"normal":0.8,"challenge":0.55},"hints":{"easy":3,"normal":2,"challenge":1},"threeStarMistakes":{"easy":4,"normal":3,"challenge":2}},
	"jungle": {"kind":"board","hintSeconds":{"easy":10,"normal":18,"challenge":0},"hints":{"easy":3,"normal":2,"challenge":1},"undos":{"easy":99,"normal":3,"challenge":1}},
	"gomoku": {"kind":"board","hintSeconds":{"easy":10,"normal":18,"challenge":0},"hints":{"easy":3,"normal":2,"challenge":1},"undos":{"easy":99,"normal":3,"challenge":1}},
	"sudoku": {"kind":"quiz","hintSeconds":{"easy":0,"normal":0,"challenge":0},"hints":{"easy":5,"normal":3,"challenge":1},"undos":{"easy":99,"normal":9,"challenge":3}},
	"chess": {"kind":"board","hintSeconds":{"easy":10,"normal":18,"challenge":0},"hints":{"easy":3,"normal":2,"challenge":1},"undos":{"easy":99,"normal":3,"challenge":1}},
	"military": {"kind":"board","hintSeconds":{"easy":10,"normal":18,"challenge":0},"hints":{"easy":3,"normal":2,"challenge":1},"undos":{"easy":99,"normal":3,"challenge":1}},
	"poetry": {"kind":"poetry","difficultyEnabled":false},
	"stories": {"kind":"stories","difficultyEnabled":false},
	"gold_hook": {"kind":"arcade","swingSpeed":{"easy":0.78,"normal":0.92,"challenge":1.08},"objectsPerStage":{"easy":7,"normal":9,"challenge":11}},
	"mole": {"kind":"arcade","spawnDelay":{"easy":0.92,"normal":0.72,"challenge":0.54},"lifeSeconds":{"easy":1.55,"normal":1.25,"challenge":0.95},"maxActive":{"easy":2,"normal":2,"challenge":3},"bombChance":{"easy":0.04,"normal":0.10,"challenge":0.16}},
	"match3": {"kind":"arcade","colors":{"easy":4,"normal":5,"challenge":6},"runSeconds":{"easy":80,"normal":65,"challenge":55}},
	"link": {"kind":"arcade","runSeconds":{"easy":95,"normal":80,"challenge":65},"iconTypes":{"easy":6,"normal":8,"challenge":10}},
	"tetris": {"kind":"arcade","easy":{"baseFallSeconds":1.02,"fallStepSeconds":0.055,"minimumFallSeconds":0.14,"linesPerLevel":8},"normal":{"baseFallSeconds":0.82,"fallStepSeconds":0.065,"minimumFallSeconds":0.11,"linesPerLevel":10},"challenge":{"baseFallSeconds":0.64,"fallStepSeconds":0.075,"minimumFallSeconds":0.08,"linesPerLevel":10}},
	"merge2048": {"kind":"arcade","easy":{"fourChance":0.04},"normal":{"fourChance":0.10},"challenge":{"fourChance":0.18}},
	"shooter": {"kind":"arcade","difficultyEnabled":true},
	"runner": {"kind":"arcade","difficultyEnabled":true},
	"snake": {"kind":"arcade","stepSeconds":{"easy":0.22,"normal":0.17,"challenge":0.13},"minStepSeconds":{"easy":0.11,"normal":0.08,"challenge":0.06}},
	"jump": {"kind":"arcade","gapMin":{"easy":0.10,"normal":0.13,"challenge":0.16},"gapMax":{"easy":0.20,"normal":0.25,"challenge":0.30},"chargeSeconds":{"easy":0.82,"normal":0.72,"challenge":0.62},"perfectWindow":{"easy":0.065,"normal":0.045,"challenge":0.03}},
	"garden_guard": {"kind":"lane_defense","difficultyEnabled":true,"startSunBonus":{"easy":25,"normal":0,"challenge":-10},"enemyHpScale":{"easy":0.85,"normal":1.0,"challenge":1.15},"enemySpeedScale":{"easy":0.88,"normal":1.0,"challenge":1.12},"sunSecondsScale":{"easy":0.85,"normal":1.0,"challenge":1.12},"cooldownScale":{"easy":0.88,"normal":1.0,"challenge":1.08},"waveGapScale":{"easy":1.10,"normal":1.0,"challenge":0.90}},
	"rope_candy": {"kind":"arcade","gravity":{"easy":1.02,"normal":1.18,"challenge":1.34},"starRadius":{"easy":0.082,"normal":0.065,"challenge":0.052}},
	"elemental_grotto": {"kind":"coop_platform","difficultyEnabled":true,"speedScale":{"easy":0.88,"normal":1.0,"challenge":1.14}},
	"one_door": {"kind":"trap_platform","difficultyEnabled":true,"trapScale":{"easy":0.82,"normal":1.0,"challenge":1.18}},
	"egg_escape": {"kind":"platform_puzzle","difficultyEnabled":true,"hints":{"easy":3,"normal":2,"challenge":1}},
	"bumper_bay": {"kind":"physics_arena","difficultyEnabled":true,"targetScore":{"easy":2,"normal":3,"challenge":5},"dashSeconds":{"easy":0.42,"normal":0.34,"challenge":0.28}},
	"spin_dojo": {"kind":"arena","difficultyEnabled":true,"targetScore":{"easy":2,"normal":3,"challenge":4},"wavePace":{"easy":0.86,"normal":1.0,"challenge":1.18}},
	"brawl_box": {"kind":"platform_arena","difficultyEnabled":true,"knockback":{"easy":0.86,"normal":1.0,"challenge":1.16},"wavePace":{"easy":0.86,"normal":1.0,"challenge":1.18}},
	"reef_grow": {"kind":"arcade","difficultyEnabled":true,"growthGoal":{"easy":5,"normal":7,"challenge":9},"hazardSpeed":{"easy":0.84,"normal":1.0,"challenge":1.16}},
	"orbit_race": {"kind":"race","difficultyEnabled":true,"laps":{"easy":2,"normal":3,"challenge":4},"speedScale":{"easy":0.88,"normal":1.0,"challenge":1.14}},
	"cloud_slalom": {"kind":"arcade","difficultyEnabled":true,"gateSpeed":{"easy":0.84,"normal":1.0,"challenge":1.18},"shields":{"easy":4,"normal":3,"challenge":2}},
	"turkey_sprint": {"kind":"arcade","difficultyEnabled":true,"startSpeed":{"easy":0.82,"normal":1.0,"challenge":1.16},"shields":{"easy":4,"normal":3,"challenge":2}},
}


static func normalize(value: Variant) -> String:
	var key := str(value)
	return key if key in LEVELS else "auto"


static func resolve(preference: Variant, _players: Array = []) -> String:
	var normalized := normalize(preference)
	if normalized != "auto":
		return normalized
	return "normal"


static func label(level: String) -> String:
	return {"easy":"轻松", "normal":"标准", "challenge":"挑战", "auto":"标准"}.get(level, "标准")


static func definition(game_id: String) -> Dictionary:
	var value: Variant = {}
	var loop := Engine.get_main_loop() as SceneTree
	if loop != null:
		var content := loop.root.get_node_or_null("ContentDB")
		if content != null:
			value = content.tuning.get("games", {}).get(game_id)
	if value is Dictionary:
		return value
	return FALLBACK.get(game_id, {})


static func value(game_id: String, level: String, key: String, fallback: Variant = null) -> Variant:
	var data := definition(game_id)
	var table: Variant = data.get(key)
	if table is Dictionary:
		return table.get(level, table.get("normal", fallback))
	return data.get(key, fallback)


static func supports(game_id: String) -> bool:
	return bool(definition(game_id).get("difficultyEnabled", true))


static func stars(game_id: String, level: String, correct: int, total: int) -> int:
	if total <= 0:
		return 0
	var thresholds: Array = value(game_id, level, "starThresholds", [0.6, 0.8, 1.0])
	var ratio := float(correct) / float(total)
	if ratio >= float(thresholds[2]):
		return 3
	if ratio >= float(thresholds[1]):
		return 2
	if ratio >= float(thresholds[0]):
		return 1
	return 0
