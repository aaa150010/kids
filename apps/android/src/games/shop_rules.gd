class_name ShopRules
extends GameSession

const SHOP_VERSION := 2
const SHOP_RULES_VERSION := 4
const COIN_VALUES := [1, 2, 5, 10, 20, 50]
const SHOP_STAGES := ["scan", "pay", "change", "bag"]


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var catalog: Dictionary = context.get("catalog", {})
	var order: Dictionary = context.get("order", {})
	var total := order_total(order, catalog)
	var level_number := maxi(1, int(context.get("levelId", 1)))
	var player_values: Variant = context.get("players", [])
	var player_count: int = player_values.size() if player_values is Array else 1
	var shopper_seat := 1 if player_count > 1 and level_number % 2 == 0 else 0
	var cashier_seat := 1 - shopper_seat if player_count > 1 else 0
	state.merge({
		"shopVersion": SHOP_RULES_VERSION,
		"modeId": str(context.get("modeId", "classic")),
		"phase": "basket",
		"levelId": level_number,
		"catalog": catalog.duplicate(true),
		"order": order.duplicate(true),
		"basket": {},
		"paidCoins": [],
		"paid": 0,
		"total": total,
		"change": 0,
		"changeCoins": [],
		"scannedItems": [],
		"scanIndex": 0,
		"bagged": false,
		"shopStage": "basket",
		"changeIndex": 0,
		"customerMood": 3,
		"currentPlayer": shopper_seat,
		"shopperSeat": shopper_seat,
		"cashierSeat": cashier_seat,
		"serviceRole": "shopper",
		"score": 0,
		"stars": 0,
		"hints": 0,
		"hintsMax": maxi(0, int(context.get("hintsMax", 2))),
		"mistakes": 0,
		"reported": false,
		"view": "counter",
	}, true)
	if catalog.is_empty() or order.is_empty() or total <= 0:
		state.phase = "empty"
	return state


func restore(value: Dictionary) -> bool:
	if int(value.get("shopVersion", 0)) != SHOP_RULES_VERSION:
		return false
	if not super.restore(value):
		return false
	if not (str(state.get("phase", "")) in ["basket", "pay", "finished", "empty"]):
		return false
	if not state.get("catalog") is Dictionary or not state.get("order") is Dictionary:
		return false
	if not state.get("basket") is Dictionary:
		return false
	var catalog: Dictionary = state.catalog
	var order: Dictionary = state.order
	if catalog.is_empty() or order.is_empty():
		return false
	for requirement in order.get("items", []):
		if not requirement is Dictionary:
			return false
		var item_id := str(requirement.get("item", ""))
		var qty := int(requirement.get("qty", 0))
		if not catalog.has(item_id) or qty <= 0:
			return false
	var clean_basket := {}
	for item_id in state.basket:
		var qty := int(state.basket[item_id])
		if not catalog.has(str(item_id)) or qty <= 0:
			return false
		clean_basket[str(item_id)] = qty
	state.basket = clean_basket
	state.total = order_total(order, catalog)
	if state.total <= 0:
		return false
	state.levelId = maxi(1, int(state.get("levelId", 1)))
	state.paid = maxi(0, int(state.get("paid", 0)))
	state.change = maxi(0, int(state.get("change", 0)))
	state.bagged = bool(state.get("bagged", false))
	state.shopStage = str(state.get("shopStage", "basket")) if str(state.get("shopStage", "basket")) in ["basket"] + SHOP_STAGES else "basket"
	state.changeIndex = clampi(_integer(state.get("changeIndex", 0)), 0, state.changeCoins.size())
	state.customerMood = clampi(_integer(state.get("customerMood", 3)), 0, 3)
	state.score = maxi(0, int(state.get("score", 0)))
	state.stars = clampi(int(state.get("stars", 0)), 0, 3)
	state.hints = maxi(0, int(state.get("hints", 0)))
	state.hintsMax = maxi(0, int(state.get("hintsMax", 2)))
	state.mistakes = maxi(0, int(state.get("mistakes", 0)))
	state.currentPlayer = clampi(_integer(state.get("currentPlayer", 0)), 0, maxi(0, state.players.size() - 1))
	state.shopperSeat = clampi(_integer(state.get("shopperSeat", 0)), 0, maxi(0, state.players.size() - 1))
	state.cashierSeat = clampi(_integer(state.get("cashierSeat", 0)), 0, maxi(0, state.players.size() - 1))
	if state.players.size() > 1 and int(state.shopperSeat) == int(state.cashierSeat):
		return false
	state.serviceRole = str(state.get("serviceRole", "shopper")) if str(state.get("serviceRole", "shopper")) in ["shopper", "cashier"] else "shopper"
	var coins: Variant = state.get("paidCoins", [])
	if not coins is Array:
		coins = []
	var clean_coins: Array = []
	for coin in coins:
		var amount := int(coin)
		if amount in COIN_VALUES:
			clean_coins.append(amount)
	state.paidCoins = clean_coins
	var scanned_value: Variant = state.get("scannedItems", [])
	if not scanned_value is Array:
		return false
	var clean_scanned: Array = []
	for entry in scanned_value:
		if not entry is Dictionary:
			return false
		var item_id := str(entry.get("itemId", ""))
		if not catalog.has(item_id):
			return false
		clean_scanned.append({
			"itemId": item_id,
			"name": str(entry.get("name", catalog[item_id].get("name", item_id))),
			"price": int(entry.get("price", catalog[item_id].get("price", 0))),
		})
	state.scannedItems = clean_scanned
	state.scanIndex = clampi(int(state.get("scanIndex", clean_scanned.size())), 0, clean_scanned.size())
	var change_coins_value: Variant = state.get("changeCoins", [])
	if not change_coins_value is Array:
		return false
	var clean_change: Array = []
	for coin in change_coins_value:
		var amount := int(coin)
		if amount in COIN_VALUES:
			clean_change.append(amount)
	state.changeCoins = clean_change
	if str(state.phase) in ["pay", "finished"] and not _basket_matches():
		return false
	if str(state.phase) == "finished" and state.paid < state.total:
		return false
	if str(state.phase) == "finished" and int(state.change) != int(state.paid) - int(state.total):
		return false
	if str(state.phase) == "finished" and _coin_sum(state.get("changeCoins", [])) != int(state.get("change", 0)):
		return false
	if int(state.get("paid", 0)) > 0 and str(state.get("shopStage", "")) == "change":
		if _coin_sum(state.get("changeCoins", [])) > int(state.get("change", 0)):
			return false
	state.view = str(state.get("view", "counter"))
	return true


func handle_input(action: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) in ["empty", "finished"]:
		return {"ok": false, "message": "这一单已经完成啦"}
	match str(action.get("type", "")):
		"add_item":
			if str(state.phase) != "basket":
				return {"ok": false, "message": "先去收银台付款"}
			var item_id := str(action.get("item_id", ""))
			if not state.catalog.has(item_id):
				return {"ok": false, "message": "货架上没有这件商品"}
			state.basket[item_id] = int(state.basket.get(item_id, 0)) + 1
			return {"ok": true, "event": "basket", "item_id": item_id}
		"remove_item":
			if str(state.phase) != "basket":
				return {"ok": false, "message": "现在不能修改购物篮"}
			var remove_id := str(action.get("item_id", ""))
			var current := int(state.basket.get(remove_id, 0))
			if current <= 0:
				return {"ok": false}
			if current == 1:
				state.basket.erase(remove_id)
			else:
				state.basket[remove_id] = current - 1
			return {"ok": true, "event": "basket", "item_id": remove_id}
		"clear_basket":
			if str(state.phase) != "basket":
				return {"ok": false}
			state.basket = {}
			return {"ok": true, "event": "basket"}
		"checkout":
			if str(state.phase) != "basket":
				return {"ok": false}
			if not _basket_matches():
				state.mistakes = int(state.mistakes) + 1
				return {"ok": false, "message": "商品和顾客清单还不能对上，再检查一下"}
			state.phase = "pay"
			state.scannedItems = _scanned_lines()
			state.scanIndex = 0
			state.shopStage = "scan"
			if state.players.size() > 1:
				state.currentPlayer = int(state.get("cashierSeat", 1))
				state.serviceRole = "cashier"
			return {"ok": true, "event": "scan", "total": int(state.total), "scanned": state.scannedItems.duplicate(true)}
		"scan_next":
			if str(state.phase) != "pay" or str(state.get("shopStage", "")) != "scan":
				return {"ok": false, "message": "先把商品放到扫码器上"}
			state.scanIndex = int(state.get("scanIndex", 0)) + 1
			if int(state.scanIndex) >= int(state.get("scannedItems", []).size()):
				state.shopStage = "pay"
				return {"ok": true, "event": "scan_done"}
			return {"ok": true, "event": "scan"}
		"pay":
			if str(state.phase) != "pay" or str(state.get("shopStage", "")) != "pay":
				return {"ok": false}
			var coin := int(action.get("value", 0))
			if not (coin in COIN_VALUES):
				return {"ok": false, "message": "请选一种硬币或纸币"}
			state.paidCoins.append(coin)
			state.paid = int(state.paid) + coin
			return {"ok": true, "event": "pay", "paid": int(state.paid)}
		"remove_last_coin":
			if str(state.phase) != "pay" or str(state.get("shopStage", "")) != "pay":
				return {"ok": false}
			if state.paidCoins.is_empty():
				return {"ok": false, "message": "钱盒里还没有硬币"}
			var removed := int(state.paidCoins.pop_back())
			state.paid = maxi(0, int(state.paid) - removed)
			return {"ok": true, "event": "pay", "paid": int(state.paid), "removed": removed}
		"confirm_payment":
			if str(state.phase) != "pay" or str(state.get("shopStage", "")) != "pay":
				return {"ok": false}
			if int(state.paid) < int(state.total):
				state.mistakes = int(state.mistakes) + 1
				return {"ok": false, "message": "还差 %s 元，再数一数" % (int(state.total) - int(state.paid))}
			state.change = int(state.paid) - int(state.total)
			state.changeCoins = []
			state.shopStage = "bag" if int(state.change) == 0 else "change"
			state.changeIndex = 0
			state.customerMood = maxi(0, 3 - int(state.get("mistakes", 0)))
			state.score = maxi(1, 10 - int(state.hints) - int(state.mistakes))
			return {"ok": true, "event": "change", "change": int(state.change)}
		"give_change":
			if str(state.phase) != "pay" or str(state.get("shopStage", "")) != "change":
				return {"ok": false, "message": "先完成顾客付款"}
			var change_coin := int(action.get("value", 0))
			if not (change_coin in COIN_VALUES):
				return {"ok": false, "message": "请选一种找零面额"}
			var selected: Array = state.get("changeCoins", [])
			if _coin_sum(selected) + change_coin > int(state.get("change", 0)):
				return {"ok": false, "message": "找零放多了，先撤销最后一枚"}
			selected.append(change_coin)
			state.changeCoins = selected
			return {
				"ok": true,
				"event": "change_piece",
				"given": _coin_sum(selected),
				"due": int(state.get("change", 0)),
			}
		"remove_change_coin":
			if str(state.phase) != "pay" or str(state.get("shopStage", "")) != "change":
				return {"ok": false, "message": "现在没有需要撤销的找零"}
			var selected_value: Array = state.get("changeCoins", [])
			if selected_value.is_empty():
				return {"ok": false, "message": "找零盘还是空的"}
			var removed_change := int(selected_value.pop_back())
			state.changeCoins = selected_value
			return {
				"ok": true,
				"event": "change_piece",
				"removed": removed_change,
				"given": _coin_sum(selected_value),
				"due": int(state.get("change", 0)),
			}
		"confirm_change":
			if str(state.phase) != "pay" or str(state.get("shopStage", "")) != "change":
				return {"ok": false, "message": "当前不用再给找零"}
			var given := _coin_sum(state.get("changeCoins", []))
			if given != int(state.get("change", 0)):
				state.mistakes = int(state.get("mistakes", 0)) + 1
				var difference := int(state.get("change", 0)) - given
				return {
					"ok": false,
					"message": ("还差 %s 元找零" % difference) if difference > 0 else ("多放了 %s 元" % -difference),
				}
			state.shopStage = "bag"
			state.score = maxi(1, 12 - int(state.hints) - int(state.mistakes))
			return {"ok": true, "event": "change_done", "change": int(state.get("change", 0))}
		"count_change":
			if str(state.phase) != "pay" or str(state.get("shopStage", "")) != "change":
				return {"ok": false, "message": "先把找零数给顾客"}
			var suggested: Array = state.get("changeCoins", [])
			if suggested.is_empty():
				suggested = change_breakdown(int(state.get("change", 0)))
				state.changeCoins = suggested
			if _coin_sum(state.get("changeCoins", [])) == int(state.get("change", 0)):
				state.shopStage = "bag"
				return {"ok": true, "event": "change_done"}
			return {"ok": false, "message": "找零金额和顾客应得的不一样"}
		"bag":
			if str(state.phase) != "pay" or str(state.get("shopStage", "")) != "bag":
				return {"ok": false, "message": "先完成扫码、付款和找零"}
			state.bagged = true
			state.phase = "finished"
			if state.players.size() > 1:
				state.currentPlayer = int(state.get("shopperSeat", 0))
				state.serviceRole = "shopper"
			state.stars = _calculate_stars()
			return {"ok": true, "event": "finished", "change": int(state.change)}
		"back_to_basket":
			if str(state.phase) != "pay":
				return {"ok": false}
			state.phase = "basket"
			state.paid = 0
			state.paidCoins = []
			state.change = 0
			state.changeCoins = []
			state.currentPlayer = int(state.get("shopperSeat", 0))
			state.serviceRole = "shopper"
			return {"ok": true, "event": "basket"}
		"hint":
			if int(state.hints) >= int(state.hintsMax):
				return {"ok": false, "message": "这一档难度的提示次数已经用完"}
			state.hints = int(state.hints) + 1
			if str(state.phase) == "basket":
				return {"ok": true, "hint": "先看顾客清单，把每样商品和数量都放进购物篮。"}
			if str(state.phase) == "pay":
				if str(state.get("shopStage", "")) == "change":
					return {
						"ok": true,
						"hint": "该找 %s 元。可以选任意等价的硬币组合，例如 %s。" % [
							int(state.get("change", 0)),
							"、".join(change_breakdown(int(state.get("change", 0))).map(func(coin): return "%s 元" % int(coin))),
						],
					}
				return {"ok": true, "hint": "这一单一共 %s 元，先付够总价，再点完成付款。" % int(state.total)}
			return {"ok": false}
	return {"ok": false}


func order_lines() -> Array[String]:
	var result: Array[String] = []
	for requirement in state.get("order", {}).get("items", []):
		var item_id := str(requirement.get("item", ""))
		var item: Dictionary = state.catalog.get(item_id, {})
		result.append("%s × %s（%s 元）" % [
			str(item.get("name", item_id)),
			int(requirement.get("qty", 0)),
			int(item.get("price", 0)),
		])
	return result


func basket_lines() -> Array[String]:
	var result: Array[String] = []
	for item_id in state.get("basket", {}):
		var item: Dictionary = state.catalog.get(str(item_id), {})
		result.append("%s × %s" % [str(item.get("name", item_id)), int(state.basket[item_id])])
	return result


func basket_count() -> int:
	var count := 0
	for qty in state.get("basket", {}).values():
		count += int(qty)
	return count


func item(item_id: String) -> Dictionary:
	return state.get("catalog", {}).get(item_id, {})


func checkout_stage() -> String:
	if str(state.get("phase", "")) == "basket":
		return "checkout"
	if str(state.get("phase", "")) == "finished":
		return "done"
	var stage := str(state.get("shopStage", "scan"))
	return "bag_items" if stage == "bag" else stage


func current_player_index() -> int:
	return clampi(_integer(state.get("currentPlayer", 0)), 0, maxi(0, state.players.size() - 1))


func service_role() -> String:
	return "收银员" if str(state.get("serviceRole", "shopper")) == "cashier" else "顾客"


func scanned_lines() -> Array:
	return state.get("scannedItems", []).duplicate(true)


func change_lines() -> Array[String]:
	var result: Array[String] = []
	for coin in state.get("changeCoins", []):
		result.append("%s 元" % int(coin))
	return result


func change_given() -> int:
	return _coin_sum(state.get("changeCoins", []))


static func _coin_sum(values: Variant) -> int:
	if not values is Array:
		return 0
	var total := 0
	for value in values:
		total += maxi(0, int(value))
	return total


static func change_breakdown(amount_value: int) -> Array:
	var remaining := maxi(0, amount_value)
	var result: Array = []
	for coin in [50, 20, 10, 5, 2, 1]:
		while remaining >= coin:
			result.append(coin)
			remaining -= coin
	return result


func result() -> Dictionary:
	if str(state.get("phase", "")) != "finished":
		return {}
	return {
		"score": int(state.get("score", 0)),
		"stars": int(state.get("stars", 0)),
		"change": int(state.get("change", 0)),
		"reason": "订单完成，找零 %s 元" % int(state.get("change", 0)),
	}


static func order_total(order: Dictionary, catalog: Dictionary) -> int:
	var total := 0
	for requirement in order.get("items", []):
		if not requirement is Dictionary:
			continue
		var item_id := str(requirement.get("item", ""))
		var item: Dictionary = catalog.get(item_id, {})
		total += int(item.get("price", 0)) * int(requirement.get("qty", 0))
	return total


func _basket_matches() -> bool:
	var requirements: Dictionary = {}
	for requirement in state.get("order", {}).get("items", []):
		if not requirement is Dictionary:
			return false
		var item_id := str(requirement.get("item", ""))
		var qty := int(requirement.get("qty", 0))
		if qty <= 0:
			return false
		requirements[item_id] = qty
	if requirements.size() != state.get("basket", {}).size():
		return false
	for item_id in requirements:
		if int(state.basket.get(item_id, 0)) != int(requirements[item_id]):
			return false
	return true


func _scanned_lines() -> Array:
	var result: Array = []
	for requirement in state.get("order", {}).get("items", []):
		var item_id := str(requirement.get("item", ""))
		var item_data: Dictionary = state.get("catalog", {}).get(item_id, {})
		for _quantity in int(requirement.get("qty", 0)):
			result.append({
				"itemId": item_id,
				"name": str(item_data.get("name", item_id)),
				"price": int(item_data.get("price", 0)),
			})
	return result


func _calculate_stars() -> int:
	if int(state.hints) == 0 and int(state.mistakes) == 0:
		return 3
	if int(state.hints) <= 1 and int(state.mistakes) <= 1:
		return 2
	return 1


func _integer(value: Variant, fallback: int = 0) -> int:
	if value is int:
		return int(value)
	if value is float and is_finite(float(value)) and is_equal_approx(float(value), float(int(value))):
		return int(value)
	return fallback
