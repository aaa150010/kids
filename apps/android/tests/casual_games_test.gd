extends SceneTree

const GARBAGE_RULES := preload("res://src/games/garbage_sort_rules.gd")
const KITCHEN_RULES := preload("res://src/games/kitchen_rules.gd")
const SHOP_RULES := preload("res://src/games/shop_rules.gd")
const TANGRAM_RULES := preload("res://src/games/tangram_rules.gd")
const SPOT_RULES := preload("res://src/games/spot_rules.gd")

var failures: Array[String] = []


func _initialize() -> void:
	_test_garbage()
	_test_kitchen()
	_test_shop()
	_test_tangram()
	_test_spot()
	if failures.is_empty():
		print("近期儿童游戏规则回归通过。")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _json(name: String) -> Variant:
	var path := "res://content/%s" % name
	if not FileAccess.file_exists(path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func _players(two: bool = false) -> Array:
	var result := [{"id":"casual-a","name":"小助手","avatar":"🦊","color":"#3e7d55"}]
	if two:
		result.append({"id":"casual-b","name":"小伙伴","avatar":"🐼","color":"#9b653d"})
	return result


func _test_garbage() -> void:
	var data: Variant = _json("garbage_sort.json")
	if not data is Dictionary:
		check(false, "garbage content loads")
		return
	var level: Dictionary = data.levels[0]
	var catalog := {}
	for item in data.items:
		if str(item.id) in level.items:
			catalog[str(item.id)] = item
	var sim = GARBAGE_RULES.new()
	sim.create_session({
		"gameId":"garbage_sort","modeId":"adventure","players":_players(),
		"levelId":1,"levelNumber":1,"level":level,"categories":data.categories,
		"itemCatalog":catalog,"seed":1,
	})
	check(not sim.next_items(3).is_empty(), "garbage exposes a conveyor preview")
	var wrong_bin := ""
	for category in data.categories:
		if str(category.id) != str(level.solution[0]):
			wrong_bin = str(category.id)
			break
	var wrong: Dictionary = sim.handle_input({"type":"sort","binId":wrong_bin})
	check(bool(wrong.get("ok", false)) and not bool(wrong.get("correct", true)), "garbage accepts a wrong sort for correction")
	check(bool(sim.handle_input({"type":"retry"}).get("ok", false)), "garbage retry restores the same item")
	var correct: Dictionary = sim.handle_input({"type":"sort","binId":str(level.solution[0])})
	check(bool(correct.get("ok", false)) and bool(correct.get("correct", false)), "garbage sorts correctly after retry")
	check(int(sim.state.stage) == 1 and int(sim.state.stageProgress) == 1, "garbage tracks stage progress")
	check(int(sim.state.shield) == 2, "garbage keeps its mistake shield")


func _test_kitchen() -> void:
	var data: Variant = _json("kitchen.json")
	if not data is Dictionary:
		check(false, "kitchen content loads")
		return
	var level: Dictionary = data.levels[0]
	var used := {}
	for ingredient_id in level.ingredients:
		for ingredient in data.ingredients:
			if str(ingredient.id) == str(ingredient_id):
				used[str(ingredient_id)] = ingredient
	var sim = KITCHEN_RULES.new()
	sim.create_session({
		"gameId":"kitchen","modeId":"adventure","players":_players(),
		"levelId":1,"levelNumber":1,"level":level,
		"ingredientCatalog":used.values(),"toolCatalog":data.tools,
		"templates":data.templates,"seed":2,
	})
	for step in level.steps:
		var action := {"type":str(step.kind)}
		if str(step.kind) == "grab":
			action.ingredientId = str(step.ingredient)
		elif str(step.kind) == "process":
			action.toolId = str(step.tool)
		var result: Dictionary = sim.handle_input(action)
		check(bool(result.get("ok", false)) and bool(result.get("correct", false)), "kitchen accepts authored step %s" % str(step.label))
		if str(sim.state.phase) == "feedback":
			check(bool(sim.handle_input({"type":"next"}).get("ok", false)), "kitchen waits for the next tap after step explanation")
	check(str(sim.state.phase) == "finished", "kitchen advances after manual explanation acknowledgement")
	check(str(sim.state.heldStage) == "plated", "kitchen keeps the held ingredient stage through plating")
	check(int(sim.state.orderProgress) == 1, "kitchen tracks order-chain progress")


func _test_shop() -> void:
	var data: Variant = _json("shop.json")
	if not data is Dictionary:
		check(false, "shop content loads")
		return
	var catalog := {}
	for item in data.items:
		catalog[str(item.id)] = item
	var order: Dictionary = data.orders[0]
	var sim = SHOP_RULES.new()
	sim.create_session({
		"gameId":"shop","modeId":"adventure","players":_players(),
		"levelId":1,"catalog":catalog,"order":order,"hintsMax":2,"seed":3,
	})
	for requirement in order.items:
		for _quantity in int(requirement.qty):
			sim.handle_input({"type":"add_item","item_id":str(requirement.item)})
	var checkout: Dictionary = sim.handle_input({"type":"checkout"})
	check(bool(checkout.get("ok", false)) and sim.scanned_lines().size() == sim.basket_count(), "shop checkout scans every basket item")
	check(str(sim.state.shopStage) == "scan" and int(sim.state.scanIndex) == 0, "shop starts interactive scanning")
	for _scan_index in sim.scanned_lines().size():
		sim.handle_input({"type":"scan_next"})
	check(str(sim.state.shopStage) == "pay", "shop scanning unlocks the cash drawer")
	for coin in [50, 20, 10, 5, 2, 1]:
		while int(sim.state.paid) + int(coin) <= int(sim.state.total):
			sim.handle_input({"type":"pay","value":int(coin)})
	var paid_before: int = int(sim.state.paid)
	sim.handle_input({"type":"pay","value":1})
	sim.handle_input({"type":"remove_last_coin"})
	check(int(sim.state.paid) == paid_before, "shop can undo the last inserted coin")
	var payment: Dictionary = sim.handle_input({"type":"confirm_payment"})
	check(bool(payment.get("ok", false)) and str(sim.state.shopStage) in ["change", "bag"], "shop payment unlocks change counting")
	for _change_index in sim.state.changeCoins.size():
		sim.handle_input({"type":"count_change"})
	check(str(sim.state.shopStage) == "bag", "shop change counting unlocks bagging")
	var finished: Dictionary = sim.handle_input({"type":"bag"})
	check(bool(finished.get("ok", false)) and str(sim.state.phase) == "finished", "shop completes scan, cash, change and bagging")
	check(ShopRules.change_breakdown(17) == [10, 5, 2], "shop change breakdown uses large coins first")


func _test_tangram() -> void:
	var data: Variant = _json("tangram.json")
	if not data is Dictionary:
		check(false, "tangram content loads")
		return
	var entry: Dictionary = data.levels[0].duplicate(true)
	var template: Array = data.templates[str(entry.template)]
	var turn := int(entry.get("turn", 0))
	var targets: Array = []
	for piece in template:
		var source := Vector2(float(piece.x), float(piece.y)) - Vector2(0.5, 0.5)
		source = source.rotated(float(turn) * PI * 0.5) + Vector2(0.5, 0.5)
		targets.append({
			"kind":str(piece.kind),"x":source.x,"y":source.y,
			"rotation":(int(piece.rotation) + turn) % 4,"mirror":bool(piece.mirror),
		})
	entry.targetPieces = targets
	var sim = TANGRAM_RULES.new()
	sim.create_session({
		"gameId":"tangram","modeId":"adventure","players":_players(),
		"levelId":1,"level":entry,"difficulty":"normal","hintsMax":2,"seed":4,
	})
	for target in targets:
		var index := -1
		for candidate_index in sim.state.pieces.size():
			var candidate: Dictionary = sim.state.pieces[candidate_index]
			if not bool(candidate.placed) and str(candidate.kind) == str(target.kind):
				index = candidate_index
				break
		while int(sim.state.pieces[index].rotation) != int(target.rotation):
			sim.handle_input({"type":"rotate","index":index})
		if bool(target.mirror):
			sim.handle_input({"type":"mirror","index":index})
		var placement: Dictionary = sim.handle_input({"type":"place","index":index,"x":target.x,"y":target.y})
		check(bool(placement.get("ok", false)) and bool(placement.get("snapped", false)), "tangram geometry snaps at the matching silhouette")
	check(str(sim.state.phase) == "finished", "tangram completes from free geometric placement")


func _test_spot() -> void:
	var data: Variant = _json("spot.json")
	if not data is Dictionary:
		check(false, "spot content loads")
		return
	var scene: Dictionary = data.scenes[0]
	var sim = SPOT_RULES.new()
	sim.create_session({
		"gameId":"spot","modeId":"classic","players":_players(true),
		"levelId":1,"view":"scene","scene":scene,"hintsMax":2,"seed":5,
	})
	var first: Dictionary = scene.differences[0]
	var second: Dictionary = scene.differences[1]
	var third: Dictionary = scene.differences[2]
	var first_found: Dictionary = sim.handle_input({"type":"tap","x":first.x,"y":first.y,"side":"left","playerIndex":1})
	var second_found: Dictionary = sim.handle_input({"type":"tap","x":second.x,"y":second.y,"side":"right","playerIndex":1})
	var third_found: Dictionary = sim.handle_input({"type":"tap","x":third.x,"y":third.y,"side":"right","playerIndex":0})
	check(str(first_found.get("found", "")) == str(first.id) and int(first_found.get("playerIndex", -1)) == 1, "spot lets the second player find the first difference")
	check(str(second_found.get("found", "")) == str(second.id) and int(second_found.get("playerIndex", -1)) == 1, "spot accepts consecutive discoveries by the same player")
	check(str(third_found.get("found", "")) == str(third.id) and int(third_found.get("playerIndex", -1)) == 0, "spot shares discoveries from both players")
	check(sim.found_count() == 3, "spot tracks one set of discoveries in cooperative play")
	var restored = SPOT_RULES.new()
	check(restored.restore(sim.snapshot()), "spot snapshot restores with player attribution")
	var finders: Dictionary = restored.state.get("foundBy", {})
	check(int(finders.get(str(first.id), -1)) == 1 and int(finders.get(str(second.id), -1)) == 1 and int(finders.get(str(third.id), -1)) == 0, "spot keeps which child found each difference")
