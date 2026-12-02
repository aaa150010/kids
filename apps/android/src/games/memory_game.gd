class_name NativeMemoryGame
extends NativeGameScreen

## 结算撒花：自绘彩色纸屑从顶部飘落，2 秒后自动移除
class ConfettiFx:
	extends Control
	const DURATION := 2.0
	const COLORS := [Color("#f26d6d"), Color("#f2c94c"), Color("#6fcf97"), Color("#56ccf2"), Color("#bb6bd9"), Color("#f2994a")]
	var _pieces: Array = []
	var _elapsed := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		z_index = 95

	func _process(delta: float) -> void:
		if _pieces.is_empty():
			# 等拿到有效尺寸后再生成纸屑
			if size.x < 8.0 or size.y < 8.0:
				return
			for index in 26:
				_pieces.append({
					"x": randf() * size.x,
					"y": -20.0 - randf() * size.y * 0.4,
					"vy": 180.0 + randf() * 160.0,
					"sway": randf() * TAU,
					"rot": randf() * TAU,
					"vr": randf_range(-4.0, 4.0),
					"edge": 8.0 + randf() * 8.0,
					"tint": COLORS[index % COLORS.size()],
				})
		_elapsed += delta
		for piece in _pieces:
			piece.y += float(piece.vy) * delta
			piece.rot += float(piece.vr) * delta
			piece.x += sin(_elapsed * 3.0 + float(piece.sway)) * 36.0 * delta
		queue_redraw()
		if _elapsed >= DURATION:
			queue_free()

	func _draw() -> void:
		# 最后 0.5 秒整体淡出
		var fade := clampf((DURATION - _elapsed) / 0.5, 0.0, 1.0)
		for piece in _pieces:
			var tint: Color = piece.tint
			tint.a *= fade
			var half := float(piece.edge) * 0.5
			draw_set_transform(Vector2(piece.x, piece.y), float(piece.rot), Vector2.ONE)
			draw_rect(Rect2(-half, -half * 0.6, half * 2.0, half * 1.2), tint)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


var engine := MemoryRules.new()
var card_theme := "animals"
var view := "table"
var cards: Array[MemoryCard] = []
var game_tools: Control
var status: Label
var _last_immersive_player := -1

func _ready() -> void:
	build_shell()
	if mode_id == "adventure":
		_show_map()
		return
	_new_session()
	_build_table()
	_refresh(false)
	if engine.state.phase == "result":
		_finish()
	call_deferred("begin_lesson")

func _new_session() -> void:
	var cap := 6 if difficulty == "easy" else 8 if difficulty == "normal" else 10
	var pairs := clampi(cap+int(GameTuning.value(game_id,difficulty,"pairsDelta",0)),3,12)
	var chapter := ContentDB.level(game_id,level_id)
	if mode_id == "adventure":
		card_theme = str(chapter.get("theme","animals"))
		pairs = clampi(6+int((level_id-1)%12/2)+int(GameTuning.value(game_id,difficulty,"pairsDelta",0)),3,12)
	var pool := ContentDB.memory_cards().filter(func(card): return str(card.get("theme","")) == card_theme)
	if pool.is_empty():
		card_theme = "animals"
		pool = ContentDB.memory_cards().filter(func(card): return str(card.get("theme","")) == card_theme)
	engine.create_session({"gameId":game_id,"modeId":mode_id,"players":players.duplicate(true),"levelId":level_id,"difficulty":difficulty,"seed":int(chapter.get("seed",Time.get_ticks_usec())) if mode_id == "adventure" else Time.get_ticks_usec(),"cards":pool,"pairs":pairs,"previewSeconds":float(GameTuning.value(game_id,difficulty,"previewSeconds",0.8)),"hintsMax":int(GameTuning.value(game_id,difficulty,"hints",2)),"threeStarMistakes":int(GameTuning.value(game_id,difficulty,"threeStarMistakes",3)),"theme":card_theme,"view":"table"})
	view = "table"

func _show_map() -> void:
	view = "map"
	set_game_tools(null)
	set_stage_status("")
	PlaygroundUI.clear(content_root)
	content_root.add_child(level_map(_choose_level))

func _choose_level(number: int) -> void:
	guard_level_switch(number, func(): _start_level(number), func():
		view = "table"
		_build_table()
		_refresh(false)
	)


func _start_level(number: int) -> void:
	level_id = number
	_new_session()
	_build_table()
	_refresh(false)
	begin_lesson()

func _build_table() -> void:
	PlaygroundUI.clear(content_root)
	cards.clear()
	var tools := HFlowContainer.new()
	tools.add_theme_constant_override("h_separation",12)
	if mode_id == "adventure":
		tools.add_child(PlaygroundUI.button("关卡地图",accent,_show_map,"soft"))
		tools.add_child(PlaygroundUI.chip("第 %s 关" % level_id,accent))
	else:
		for entry in ContentDB.memory_themes():
			var identifier := str(entry.id)
			tools.add_child(PlaygroundUI.button(str(entry.name),accent,_choose_theme.bind(identifier),"primary" if identifier == card_theme else "soft"))
	tools.add_child(PlaygroundUI.semantic_icon_button("hint","看一对",accent,_hint,"soft",17))
	tools.add_child(PlaygroundUI.button("重新开始",accent,_confirm_restart,"ghost"))
	game_tools = tools
	set_game_tools(tools)
	var table := PlaygroundUI.panel(Color("#f7e6ee"),28,Color("#c992ad"),3)
	table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	table.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# 卡槽在本局固定，整盘适应可用宽高，不通过滚动改变记忆位置。
	var grid_scroll := Control.new()
	grid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	table.add_child(grid_scroll)
	var grid := GridContainer.new()
	grid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	grid.add_theme_constant_override("h_separation",12)
	grid.add_theme_constant_override("v_separation",12)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid_scroll.add_child(grid)
	grid_scroll.resized.connect(_layout_memory_grid.bind(grid_scroll, grid, engine.state.deck.size()))
	call_deferred("_layout_memory_grid", grid_scroll, grid, engine.state.deck.size())
	var card_data := {}
	for entry in ContentDB.memory_cards()+engine.state.get("cardData",[]):
		card_data[str(entry.id)] = entry
	for index in engine.state.deck.size():
		var card := MemoryCard.new()
		grid.add_child(card)
		card.configure(card_data.get(str(engine.state.deck[index]),{}))
		card.set_card_theme(card_theme)
		card.pressed.connect(_flip.bind(index))
		cards.append(card)
	content_root.add_child(table)
	status = PlaygroundUI.label("",22,accent,700,true)
	_on_immersive_changed(immersive)


func _on_immersive_changed(value: bool) -> void:
	if status != null and is_instance_valid(status):
		status.show()
	if game_tools != null and is_instance_valid(game_tools):
		game_tools.show()
	if value:
		_last_immersive_player = int(engine.state.get("currentPlayer", 0)) if not engine.state.is_empty() else -1


func _extra_pause_actions() -> Array:
	if mode_id == "adventure":
		return [{"text":"关卡地图", "icon":"back", "kind":"soft", "callback":func(): _close_pause_tools(); _show_map()}]
	return [{"text":"更换主题", "icon":"shuffle", "kind":"soft", "callback":_show_theme_from_pause}]


func _show_theme_from_pause() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	for entry in ContentDB.memory_themes():
		var identifier := str(entry.id)
		box.add_child(PlaygroundUI.semantic_icon_button(
			"game",
			str(entry.name),
			accent,
			_apply_theme_from_pause.bind(identifier),
			"primary" if identifier == card_theme else "soft"
		))
	open_modal("选择卡牌主题", box, [
		{"text":"继续这局", "icon":"back", "kind":"soft", "callback":func(): _close_top_modal()},
	], "换主题会重新发牌")


func _apply_theme_from_pause(identifier: String) -> void:
	_close_top_modal()
	_close_pause_tools()
	card_theme = identifier
	_new_session()
	_build_table()
	_refresh(false)

func _layout_memory_grid(scroll: Control, grid: GridContainer, card_count: int) -> void:
	if not is_instance_valid(scroll) or not is_instance_valid(grid) or card_count <= 0:
		return
	var viewport_size := scroll.size
	if viewport_size.x < 1.0 or viewport_size.y < 1.0:
		return
	const GAP := 12.0
	var best_columns := 2
	var best_size := Vector2.ZERO
	var best_score := -INF
	for columns in range(2, mini(card_count, 12) + 1):
		var rows := ceili(float(card_count)/float(columns))
		var width := (viewport_size.x - GAP * float(columns - 1)) / float(columns)
		var height := (viewport_size.y - GAP * float(rows - 1)) / float(rows)
		if width < 96.0 or height < 86.0:
			continue
		var score := minf(width / 150.0, height / 108.0) + minf(width / 250.0, height / 170.0) * 0.35
		if score > best_score:
			best_score = score
			best_columns = columns
			best_size = Vector2(width, height)
	if best_size == Vector2.ZERO:
		var fallback_rows := ceili(float(card_count) / float(best_columns))
		best_size = Vector2(
			(viewport_size.x - GAP * float(best_columns - 1)) / float(best_columns),
			maxf(86.0, (viewport_size.y - GAP * float(fallback_rows - 1)) / float(fallback_rows))
		)
	grid.columns = best_columns
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", int(GAP))
	grid.add_theme_constant_override("v_separation", int(GAP))
	for card in grid.get_children():
		if card is Control:
			card.custom_minimum_size = best_size


func _refresh(animate: bool = true, hold: Array = []) -> void:
	if cards.is_empty():
		return
	var matched: Array = engine.state.matched
	var flipped: Array = engine.state.flipped
	var peek_indices: Array = engine.state.peekIndices
	for index: int in cards.size():
		if index in hold:
			# 抖动演出中的卡片暂时不刷新，等抖动结束再统一扣回
			continue
		var paired: bool = index in matched
		var face_up: bool = paired or index in flipped or index in peek_indices
		cards[index].show_face(face_up,paired,paused or bool(engine.state.pending) or float(engine.state.peekRemaining)>0 or engine.state.phase != "playing",animate)
	if immersive and str(engine.state.phase) == "playing" and int(engine.state.currentPlayer) != _last_immersive_player:
		_last_immersive_player = int(engine.state.currentPlayer)
		var who := str(players[_last_immersive_player].get("name","")) if _last_immersive_player < players.size() else ""
		var hint := "轮到你"
		if not who.is_empty():
			hint = "%s · 轮到你" % who
		show_toast(hint, 1.1)
	var current_index := clampi(int(engine.state.currentPlayer), 0, maxi(players.size() - 1, 0))
	var who := str(players[current_index].get("name", "玩家")) if not players.is_empty() else "玩家"
	var current_score := int(engine.state.scores[current_index]) if current_index < engine.state.scores.size() else 0
	var action := "全部配对完成啦！" if engine.state.phase == "result" else "记住这两个位置" if bool(engine.state.pending) else "翻开一张，找朋友" if engine.state.flipped.is_empty() else "再翻一张，找相同的图案"
	status.text = "%s · 本局已找 %s 对 · %s" % [who,current_score,action]
	set_stage_status(status.text)

func _flip(index: int) -> void:
	if paused:
		return
	var result := engine.handle_input({"type":"flip","index":index})
	if not bool(result.ok):
		return
	lesson_action("flip")
	if engine.state.flipped.size() == 2:
		lesson_action("pair")
	AudioFX.play("flip")
	FeedbackKit.haptic(7)
	_refresh()

func _hint() -> void:
	if paused:
		return
	var result := engine.handle_input({"type":"hint"})
	if bool(result.ok):
		_refresh()
		Speech.speak("看看这两个位置，记住后自己找一找。")
	else:
		show_toast("提示次数已用完，或还有一对没看完。")

func _process(delta: float) -> void:
	super._process(delta)
	if paused or view != "table" or engine.state.is_empty():
		return
	# 判定前先记下正在等待的两张卡，tick 之后 flipped 会被清空
	var resolving: Array = engine.state.flipped.duplicate() if bool(engine.state.get("pending",false)) else []
	if engine.tick(delta):
		if bool(engine.state.get("mismatchShowing",false)):
			_refresh()
			for index in resolving:
				if int(index) >= 0 and int(index) < cards.size():
					cards[int(index)].shake()
		elif not resolving.is_empty():
			var matched_now := bool(engine.state.get("lastMatched",false))
			AudioFX.play("pair" if matched_now else "turn")
			FeedbackKit.haptic(12 if matched_now else 7)
			if matched_now:
				# 配对成功：两张卡跳起 + 金色星光
				for index in resolving:
					if int(index) >= 0 and int(index) < cards.size():
						cards[int(index)].celebrate()
				_refresh()
			else:
				_refresh()
		else:
			_refresh()
		if engine.state.phase == "result":
			_finish()

func _finish() -> void:
	if not bool(engine.state.reported):
		engine.state.reported = true
	var content := VBoxContainer.new()
	var trophy := ArtLibrary.semantic_picture("trophy","ui",Vector2(100,100))
	trophy.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	content.add_child(trophy)
	for index in players.size():
		content.add_child(PlaygroundUI.label("%s 找到 %s 对" % [players[index].name,int(engine.state.scores[index])],25,accent,700,true))
	if mode_id == "adventure":
		var star_row := HBoxContainer.new()
		star_row.alignment = BoxContainer.ALIGNMENT_CENTER
		for index in 3:
			var star := ArtLibrary.semantic_picture("star","ui",Vector2(36,36))
			star.modulate = Color.WHITE if index < engine.stars() else Color(1,1,1,0.24)
			star_row.add_child(star)
		content.add_child(star_row)
	var actions := [{"text":"再翻一局","icon":"repeat","kind":"soft","callback":func(): _close_top_modal(); _new_session(); _build_table(); _refresh(false)}]
	if mode_id == "adventure":
		actions.append({"text":"关卡地图","kind":"primary","callback":func(): _close_top_modal(); _show_map()})
	else:
		actions.append({"text":"回大厅","kind":"primary","callback":func(): _close_top_modal(); back_requested.emit()})
	var layer := open_modal("全部找到啦！",content,actions)
	_spawn_confetti(layer)
	FeedbackKit.success()

## 在结算面板所在层撒花：全屏自绘纸屑，不拦截点击
func _spawn_confetti(parent: Control) -> void:
	if parent == null:
		return
	var confetti := ConfettiFx.new()
	parent.add_child(confetti)
	confetti.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _choose_theme(target: String) -> void:
	if target == card_theme:
		return
	open_modal("换一个主题？",PlaygroundUI.label("换主题会结束当前牌局并重新发牌。",20,PlaygroundUI.INK_SOFT,500,true),[
		{"text":"继续这局","kind":"soft","callback":func(): _close_top_modal()},
		{"text":"换个主题","kind":"primary","callback":func(): _close_top_modal(); card_theme = target; _new_session(); _build_table(); _refresh(false)},
	])

func _confirm_restart() -> void:
	open_modal("重新翻这一局？",PlaygroundUI.label("当前牌局会从头开始。",20,PlaygroundUI.INK_SOFT,500,true),[
		{"text":"继续这局","kind":"soft","callback":func(): _close_top_modal()},
		{"text":"重新开始","kind":"primary","callback":func(): _close_top_modal(); toggle_pause(false); _new_session(); _build_table(); _refresh(false)},
	])

func _save(note: String, resume: bool = true) -> void:
	pass
