class_name NativeShopGame
extends NativeGameScreen

# reference-matrix.json#games.shop -> GCompris money (AGPL, behavior-only)
# and arshadkazmi42/cash-register (MIT algorithm). Purchase flow is independent.
const GAME_COLOR := Color("#7c7a2d")

var engine := ShopRules.new()
var counter: ShopCounter
var order_panel: PanelContainer
var basket_panel: PanelContainer
var action_panel: VBoxContainer
var status_text := ""
var _catalog: Dictionary = {}
var _orders: Array = []
var _data_loaded := false
var _result_visible := false
var _view := "map"


func _ready() -> void:
	build_shell()
	if not pause_changed.is_connected(_on_shop_pause):
		pause_changed.connect(_on_shop_pause)
	_load_data()
	_show_map()
	call_deferred("begin_lesson")


func _on_shop_pause(value: bool) -> void:
	if is_instance_valid(counter):
		counter.set_paused(value)


func _load_data() -> void:
	if _data_loaded:
		return
	_data_loaded = true
	var data: Variant = ContentDB._json_dictionary("shop.json")
	if not data is Dictionary:
		return
	_catalog = {}
	for item in data.get("items", []):
		if not item is Dictionary:
			continue
		var item_id := str(item.get("id", ""))
		if not item_id.is_empty():
			_catalog[item_id] = item.duplicate(true)
	_orders = data.get("orders", []).duplicate(true)


func _show_map() -> void:
	_view = "map"
	_result_visible = false
	set_game_tools(null)
	set_stage_status("")
	PlaygroundUI.clear(content_root)
	var entries: Array = []
	for index in _orders.size():
		var number := index + 1
		var order: Dictionary = _orders[index]
		var in_progress := (
			int(engine.state.get("levelId", -1)) == number
			and str(engine.state.get("phase", "")) in ["basket", "pay"]
		)
		entries.append({
			"id": number,
			"title": str(order.get("title", "小小商店")),
			"subtitle": str(order.get("band", "")),
			"locked": not SaveStore.level_available(game_id, number, mode_id),
			"stars": SaveStore.level_rating(game_id, number, mode_id),
			"in_progress": in_progress,
		})
	var browser := GameBrowser.new()
	browser.configure(entries, {
		"game_id": game_id,
		"accent": accent,
		"title": "今天开哪一家小店？",
		"subtitle": "看订单取货、扫码、找零，再把纸袋交给顾客。",
	})
	browser.entry_selected.connect(func(number: Variant): _choose_level(int(number)))
	content_root.add_child(browser)


func _choose_level(number: int) -> void:
	if not SaveStore.level_available(game_id, number, mode_id):
		show_toast("先完成前一单，这家小店就会开门")
		return
	if str(engine.state.get("phase", "")) in ["basket", "pay"] and number == level_id:
		_view = "counter"
		_build_game()
		_render(false)
		return
	_start_level(number)
	begin_lesson()


func _start_level(number: int) -> void:
	_load_data()
	if _catalog.is_empty() or _orders.is_empty():
		show_toast("商店内容暂未准备好")
		return
	level_id = clampi(number, 1, _orders.size())
	_result_visible = false
	var order: Dictionary = _orders[level_id - 1]
	engine.create_session({
		"gameId": game_id,
		"modeId": mode_id,
		"players": players.duplicate(true),
		"levelId": level_id,
		"seed": Time.get_ticks_usec(),
		"difficulty": difficulty,
		"catalog": _catalog,
		"order": order,
		"hintsMax": int(GameTuning.value(game_id, difficulty, "hints", 2)),
	})
	_view = "counter"
	_build_game()
	_render(false)
	_save("开始第 %s 单" % level_id)


func _build_game() -> void:
	_view = "counter"
	PlaygroundUI.clear(content_root)
	var main := HBoxContainer.new()
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 16)
	content_root.add_child(main)

	counter = ShopCounter.new()
	counter.configure(_items_array(), accent)
	counter.set_basket(engine.state.basket)
	counter.set_paused(paused)
	counter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	counter.size_flags_vertical = Control.SIZE_EXPAND_FILL
	counter.size_flags_stretch_ratio = 1.45
	counter.item_pressed.connect(_on_item_pressed)
	main.add_child(counter)

	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 360
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 12)
	main.add_child(right)
	order_panel = PlaygroundUI.panel(PlaygroundUI.mix(accent, Color.WHITE, 0.9), 22, PlaygroundUI.mix(accent, Color.WHITE, 0.5), 2)
	order_panel.custom_minimum_size.y = 132
	right.add_child(order_panel)
	basket_panel = PlaygroundUI.panel(PlaygroundUI.mix(accent, Color.WHITE, 0.94), 22, PlaygroundUI.LINE, 1)
	basket_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(basket_panel)
	action_panel = VBoxContainer.new()
	action_panel.add_theme_constant_override("separation", 10)
	right.add_child(action_panel)
	var stage_tools := HFlowContainer.new()
	stage_tools.alignment = FlowContainer.ALIGNMENT_CENTER
	stage_tools.add_child(PlaygroundUI.semantic_icon_button("back", "订单地图", accent, _show_map, "ghost", 17))
	set_game_tools(stage_tools)


func _items_array() -> Array:
	var result: Array = []
	for item in _catalog.values():
		result.append(item)
	return result


func _render(_animate: bool = true) -> void:
	if engine.state.is_empty():
		return
	if str(engine.state.phase) == "finished":
		_show_result()
		return
	var phase := str(engine.state.phase)
	counter.set_basket(engine.state.basket)
	counter.set_enabled(not paused and phase == "basket")
	counter.set_stage(engine.checkout_stage())
	_fill_order_panel()
	_fill_basket_panel()
	_fill_actions(phase)
	var service_prefix := ""
	if players.size() > 1:
		var service_player: Dictionary = players[clampi(engine.current_player_index(), 0, players.size() - 1)]
		service_prefix = "%s现在是%s · " % [
			str(service_player.get("name", "玩家")),
			engine.service_role(),
		]
	match phase:
		"basket":
			status_text = "%s第 %s 单 · 货架拿货 → 收银台扫码 → 找零 → 装袋" % [service_prefix, level_id]
		"pay":
			match str(engine.state.get("shopStage", "")):
				"scan":
					status_text = "%s第 %s 单 · 正在逐件扫码" % [service_prefix, level_id]
				"change":
					status_text = "%s第 %s 单 · 找零 %s 元" % [service_prefix, level_id, int(engine.state.get("change", 0))]
				"bag":
					status_text = "%s第 %s 单 · 把商品装进纸袋" % [service_prefix, level_id]
				_:
					status_text = "%s第 %s 单 · 已付 %s / %s 元" % [
						service_prefix,
						level_id,
						int(engine.state.get("paid", 0)),
						int(engine.state.get("total", 0)),
					]
		"empty":
			status_text = "这单暂时没有内容。"
	set_stage_status(status_text)


func _fill_order_panel() -> void:
	PlaygroundUI.clear(order_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 5)
	order_panel.add_child(column)
	column.add_child(PlaygroundUI.label("顾客清单", 18, accent, 700))
	for line in engine.order_lines():
		column.add_child(PlaygroundUI.label(str(line), 17, PlaygroundUI.INK, 600, true))


func _fill_basket_panel() -> void:
	PlaygroundUI.clear(basket_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	basket_panel.add_child(column)
	column.add_child(PlaygroundUI.label("购物篮 · %s 件" % engine.basket_count(), 18, accent, 700))
	var lines := engine.basket_lines()
	if lines.is_empty():
		column.add_child(PlaygroundUI.label("还没有拿商品", 16, PlaygroundUI.INK_SOFT, 500, true))
	else:
		for item_id in engine.state.basket:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 6)
			var item: Dictionary = engine.item(str(item_id))
			row.add_child(PlaygroundUI.label("%s × %s" % [str(item.get("name", item_id)), int(engine.state.basket[item_id])], 17, PlaygroundUI.INK, 600, true))
			var spacer := Control.new()
			spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(spacer)
			if str(engine.state.phase) == "basket":
				var remove := PlaygroundUI.button("减一", accent, _remove_item.bind(str(item_id)), "ghost")
				remove.custom_minimum_size = Vector2(62, 44)
				row.add_child(remove)
			column.add_child(row)
	var phase := str(engine.state.phase)
	var scanned := engine.scanned_lines()
	if phase in ["pay", "finished"] and not scanned.is_empty():
		column.add_child(PlaygroundUI.label("收银台已扫码 · %s 件" % scanned.size(), 17, accent, 700))
		for entry in scanned:
			column.add_child(PlaygroundUI.label("· %s（%s 元）" % [str(entry.get("name", "商品")), int(entry.get("price", 0))], 15, PlaygroundUI.INK_SOFT, 500, true))
	if phase == "finished":
		var coins := engine.change_lines()
		var change_text := "不用找零" if coins.is_empty() else "找零硬币：" + "、".join(coins)
		column.add_child(PlaygroundUI.label(change_text, 17, Color("#8a6a20"), 700, true))
		column.add_child(PlaygroundUI.label("商品已经装进纸袋并交给顾客。", 15, PlaygroundUI.INK_SOFT, 500, true))
	var filler := Control.new()
	filler.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(filler)


func _fill_actions(phase: String) -> void:
	PlaygroundUI.clear(action_panel)
	if phase == "basket":
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.add_child(PlaygroundUI.button("去收银", accent, _checkout, "primary"))
		row.add_child(PlaygroundUI.button("清空", accent, _clear_basket, "soft"))
		row.add_child(PlaygroundUI.button("提示", accent, _hint, "soft"))
		action_panel.add_child(row)
	elif phase == "pay":
		var totals := HBoxContainer.new()
		totals.add_theme_constant_override("separation", 8)
		totals.add_child(PlaygroundUI.chip("总价 %s 元" % int(engine.state.total), accent))
		totals.add_child(PlaygroundUI.chip("已付 %s 元" % int(engine.state.paid), accent))
		if str(engine.state.get("shopStage", "")) == "change":
			totals.add_child(PlaygroundUI.chip("找零 %s 元" % int(engine.state.change), accent))
		action_panel.add_child(totals)
		if str(engine.state.get("shopStage", "")) == "change":
			_fill_change_actions()
			return
		if str(engine.state.get("shopStage", "")) == "bag":
			var bag_row := HBoxContainer.new()
			bag_row.add_theme_constant_override("separation", 8)
			bag_row.add_child(PlaygroundUI.button("把商品装袋", accent, _bag_order, "primary"))
			bag_row.add_child(PlaygroundUI.button("提示", accent, _hint, "soft"))
			action_panel.add_child(bag_row)
			return
		if str(engine.state.get("shopStage", "")) == "scan":
			var scanned_count := (engine.state.get("scannedItems", []) as Array).size()
			var scanned_now := int(engine.state.get("scanIndex", 0))
			var scan_row := HBoxContainer.new()
			scan_row.add_theme_constant_override("separation", 8)
			var scan_button := PlaygroundUI.button(
				"扫下一件 · %s / %s" % [mini(scanned_now + 1, scanned_count), scanned_count],
				accent,
				_scan_next,
				"primary"
			)
			scan_row.add_child(scan_button)
			scan_row.add_child(PlaygroundUI.button("提示", accent, _hint, "soft"))
			action_panel.add_child(scan_row)
			return
		var money := GridContainer.new()
		money.columns = 3
		money.add_theme_constant_override("h_separation", 8)
		money.add_theme_constant_override("v_separation", 8)
		for value in ShopRules.COIN_VALUES:
			var button := PlaygroundUI.button("%s 元" % value, accent, _pay.bind(int(value)), "soft")
			button.custom_minimum_size = Vector2(0, 52)
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			money.add_child(button)
		action_panel.add_child(money)
		var actions := HBoxContainer.new()
		actions.add_theme_constant_override("separation", 8)
		var can_finish := int(engine.state.paid) >= int(engine.state.total)
		var finish := PlaygroundUI.button("完成付款", accent, _confirm_payment, "primary")
		finish.disabled = not can_finish
		actions.add_child(finish)
		var undo_coin := PlaygroundUI.button("撤销一枚", accent, _remove_last_coin, "soft")
		undo_coin.disabled = engine.state.paidCoins.is_empty()
		actions.add_child(undo_coin)
		actions.add_child(PlaygroundUI.button("重新选商品", accent, _back_to_basket, "soft"))
		actions.add_child(PlaygroundUI.button("提示", accent, _hint, "soft"))
		action_panel.add_child(actions)
	elif phase == "empty":
		action_panel.add_child(PlaygroundUI.semantic_icon_button("back", "回订单地图", accent, _show_map, "soft"))


func _fill_change_actions() -> void:
	action_panel.add_child(PlaygroundUI.label(
		"从钱盒挑出正好 %s 元。不同组合只要金额相同都可以。" % int(engine.state.change),
		16,
		PlaygroundUI.INK_SOFT,
		600,
		true
	))
	var money := GridContainer.new()
	money.columns = 3
	money.add_theme_constant_override("h_separation", 8)
	money.add_theme_constant_override("v_separation", 8)
	for value in ShopRules.COIN_VALUES:
		var button := PlaygroundUI.button("%s 元" % value, accent, _give_change.bind(int(value)), "soft")
		button.custom_minimum_size = Vector2(0, 50)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		money.add_child(button)
	action_panel.add_child(money)
	var selected_lines := engine.change_lines()
	action_panel.add_child(PlaygroundUI.label(
		"找零盘 %s / %s 元 · %s" % [
			engine.change_given(),
			int(engine.state.change),
			"、".join(selected_lines) if not selected_lines.is_empty() else "还没有硬币",
		],
		16,
		accent,
		700,
		true
	))
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	var confirm := PlaygroundUI.button("交给顾客", accent, _confirm_change, "primary")
	confirm.disabled = engine.change_given() != int(engine.state.change)
	actions.add_child(confirm)
	var undo := PlaygroundUI.button("撤销一枚", accent, _remove_change_coin, "soft")
	undo.disabled = engine.state.changeCoins.is_empty()
	actions.add_child(undo)
	actions.add_child(PlaygroundUI.button("提示", accent, _hint, "soft"))
	action_panel.add_child(actions)


func _on_item_pressed(item_id: String) -> void:
	if paused or str(engine.state.phase) != "basket":
		return
	var result := engine.handle_input({"type": "add_item", "item_id": item_id})
	if not bool(result.ok):
		show_toast(str(result.get("message", "先看看货架")))
		return
	SfxMap.play(&"tap")
	counter.pulse_item(item_id)
	_save("把商品放进购物篮")
	_render(false)


func _remove_item(item_id: String) -> void:
	if paused or str(engine.state.phase) != "basket":
		return
	var result := engine.handle_input({"type": "remove_item", "item_id": item_id})
	if bool(result.ok):
		SfxMap.play(&"tap")
		_save("从购物篮拿走商品")
		_render(false)


func _clear_basket() -> void:
	if paused:
		return
	var result := engine.handle_input({"type": "clear_basket"})
	if bool(result.ok):
		SfxMap.play(&"tap")
		_save("清空购物篮")
		_render(false)


func _checkout() -> void:
	if paused:
		return
	var result := engine.handle_input({"type": "checkout"})
	if not bool(result.ok):
		show_toast(str(result.get("message", "再检查一下商品")))
		return
	SfxMap.play(&"select")
	counter.play_scan()
	Speech.speak("商品核对好了，开始逐件扫码。", "shop-checkout")
	show_toast("商品核对好了，开始逐件扫码。", 2.2)
	_save("去收银台")
	_render(false)


func _pay(value: int) -> void:
	if paused or str(engine.state.phase) != "pay":
		return
	var result := engine.handle_input({"type": "pay", "value": value})
	if not bool(result.ok):
		show_toast(str(result.get("message", "先选一种钱币")))
		return
	SfxMap.play(&"tap")
	counter.play_coins()
	_save("数钱付款")
	_render(false)


func _scan_next() -> void:
	if paused or str(engine.state.phase) != "pay":
		return
	var result := engine.handle_input({"type": "scan_next"})
	if not bool(result.get("ok", false)):
		show_toast(str(result.get("message", "先把商品放上扫码器")))
		return
	SfxMap.play(&"select")
	var scanned_items: Array = engine.state.get("scannedItems", [])
	var scanned: Dictionary = {}
	if not scanned_items.is_empty():
		var scanned_index := clampi(int(engine.state.get("scanIndex", 1)) - 1, 0, scanned_items.size() - 1)
		if scanned_items[scanned_index] is Dictionary:
			scanned = scanned_items[scanned_index]
	counter.play_scan(str(scanned.get("itemId", scanned.get("id", ""))))
	if str(result.get("event", "")) == "scan_done":
		Speech.speak("商品已经扫码，开始付款。", "shop-checkout")
		show_toast("扫码完成，总价 %s 元。" % int(engine.state.total), 2.0)
	_save("逐件扫码")
	_render(false)


func _remove_last_coin() -> void:
	if paused or str(engine.state.phase) != "pay":
		return
	var result := engine.handle_input({"type": "remove_last_coin"})
	if not bool(result.get("ok", false)):
		show_toast(str(result.get("message", "现金桌上没有钱币")))
		return
	SfxMap.play(&"tap")
	_save("撤销最后一枚钱币")
	_render(false)


func _confirm_payment() -> void:
	if paused:
		return
	var result := engine.handle_input({"type": "confirm_payment"})
	if not bool(result.ok):
		show_toast(str(result.get("message", "再数一数钱")))
		return
	SfxMap.play(&"success")
	FeedbackKit.haptic(12)
	counter.play_coins()
	if int(engine.state.get("change", 0)) > 0:
		show_toast("该找 %s 元，从钱盒里自己凑一凑。" % int(engine.state.change), 2.2)
	_save("完成付款")
	_render(false)


func _give_change(value: int) -> void:
	if paused or str(engine.state.phase) != "pay":
		return
	var result := engine.handle_input({"type": "give_change", "value": value})
	if not bool(result.get("ok", false)):
		show_toast(str(result.get("message", "这枚硬币放不进去")))
		return
	SfxMap.play(&"tap")
	counter.play_coins()
	_save("放入找零硬币")
	_render(false)


func _remove_change_coin() -> void:
	if paused or str(engine.state.phase) != "pay":
		return
	var result := engine.handle_input({"type": "remove_change_coin"})
	if not bool(result.get("ok", false)):
		show_toast(str(result.get("message", "找零盘是空的")))
		return
	SfxMap.play(&"tap")
	_save("撤销找零硬币")
	_render(false)


func _confirm_change() -> void:
	if paused or str(engine.state.phase) != "pay":
		return
	var result := engine.handle_input({"type": "confirm_change"})
	if not bool(result.get("ok", false)):
		show_toast(str(result.get("message", "找零金额还不正确")))
		return
	SfxMap.play(&"success")
	FeedbackKit.haptic(10)
	counter.play_coins()
	_save("找零交给顾客")
	_render(false)


func _bag_order() -> void:
	if paused or str(engine.state.phase) != "pay":
		return
	var result := engine.handle_input({"type": "bag"})
	if not bool(result.get("ok", false)):
		show_toast(str(result.get("message", "先完成收银流程")))
		return
	SfxMap.play(&"success")
	FeedbackKit.haptic(12)
	counter.play_bag()
	_render(false)


func _back_to_basket() -> void:
	if paused:
		return
	var result := engine.handle_input({"type": "back_to_basket"})
	if bool(result.ok):
		_save("重新选择商品")
		_render(false)


func _hint() -> void:
	if paused:
		return
	var result := engine.handle_input({"type": "hint"})
	if not bool(result.ok):
		show_toast(str(result.get("message", "提示次数用完了")))
		return
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	body.add_child(ArtLibrary.semantic_picture("hint", "ui", Vector2(56, 56)))
	body.add_child(PlaygroundUI.label(str(result.get("hint", "看看顾客清单和价格。")), 20, PlaygroundUI.INK, 600, true))
	open_modal("小店提示", body, [
		{"text": "继续看店", "icon": "back", "kind": "primary", "callback": func(): _close_top_modal()},
	], "提示不会直接替你付款")
	_save("看提示")


func _show_result() -> void:
	if _result_visible:
		return
	_result_visible = true
	var stars := int(engine.state.get("stars", 0))
	var saved := SaveStore.complete_level("seat_1", game_id, level_id, stars, mode_id, int(engine.state.get("score", 0)))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	var trophy := ArtLibrary.semantic_picture("trophy", "ui", Vector2(84, 84))
	trophy.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	body.add_child(trophy)
	body.add_child(PlaygroundUI.label("这一单完成啦！", 26, accent, 700))
	var change_coins := engine.change_lines()
	var change_copy := "找零 %s 元 · 本单得分 %s" % [int(engine.state.change), int(engine.state.score)]
	if not change_coins.is_empty():
		change_copy += "\n找零盘：" + "、".join(change_coins)
	body.add_child(PlaygroundUI.label(change_copy, 20, PlaygroundUI.INK, 600, true))
	body.add_child(PlaygroundUI.label("扫码、付款、找零和装袋都完成了。", 17, PlaygroundUI.INK_SOFT, 500, true))
	var star_row := HBoxContainer.new()
	star_row.alignment = BoxContainer.ALIGNMENT_CENTER
	star_row.add_theme_constant_override("separation", 7)
	for index in 3:
		var star := ArtLibrary.semantic_picture("star", "ui", Vector2(36, 36))
		star.modulate = Color.WHITE if index < stars else Color(1, 1, 1, 0.24)
		star_row.add_child(star)
	body.add_child(star_row)
	var actions: Array = [{"text": "关卡地图", "icon": "back", "kind": "soft", "callback": func(): _close_top_modal(); _show_map()}]
	actions.append({"text": "再练一次", "icon": "repeat", "kind": "soft", "callback": func(): _close_top_modal(); _start_level(level_id)})
	if level_id < _orders.size():
		actions.append({"text": "下一单", "icon": "next", "kind": "primary", "callback": func(): _close_top_modal(); _choose_level(level_id + 1)})
	else:
		actions[-1].kind = "primary"
	open_modal("订单完成", body, actions, "完成记录已保存" if saved else "记录暂未保存，可再试一次")
	SfxMap.play(&"win")
	FeedbackKit.haptic(12)


func _extra_pause_actions() -> Array:
	return [{"text": "订单地图", "icon": "back", "kind": "soft", "callback": func(): _close_pause_tools(); _show_map()}]


func _save(_note: String, _resume: bool = true) -> void:
	if not engine.state.is_empty():
		engine.state.view = _view
