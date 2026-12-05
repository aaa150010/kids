class_name NativeQuizGame
extends NativeGameScreen

var engine := QuizRules.new()
var stage: QuizStage
var feedback_panel: PanelContainer
var feedback_title: Label
var feedback_text: Label
var next_button: Button
var explain_button: Button
var player_labels: Array[Label] = []
var player_panels: Array[PanelContainer] = []
var player_bar: HBoxContainer
var game_controls: Control
var view := "question"
var family := "mixed"
var _last_question := ""
var _last_learning_note := ""
var _last_immersive_player := -1
var _session_wrong_ids: Array[String] = []
var _feedback_visible := false
var race_field: BoatRaceField
var _last_answer_correct := false
var _progress_saved := false

func _ready() -> void:
	build_shell()
	if mode_id == "adventure":
		_show_map()
		return
	_new_session()
	_build_session()
	_refresh()
	call_deferred("begin_lesson")

func _show_map() -> void:
	view = "map"
	set_game_tools(null)
	set_stage_status("")
	PlaygroundUI.clear(content_root)
	content_root.add_child(level_map(_choose_level))

func _choose_level(number: int) -> void:
	if not engine.state.is_empty() and str(engine.state.get("phase","")) in ["question","feedback"]:
		if number == level_id:
			view = "question"
			_build_session()
			_refresh()
			return
		open_modal("这一关还没完成", PlaygroundUI.label("现在换关会结束第 %s 关的进度。要继续本关，还是换到第 %s 关？" % [level_id, number], 20, PlaygroundUI.INK_SOFT, 500, true), [
			{"text":"继续本关","icon":"play","kind":"primary","callback":func(): _close_top_modal(); _choose_level(level_id)},
			{"text":"换一关","icon":"next","kind":"soft","callback":func(): _close_top_modal(); _start_level(number)},
		], "本局只在当前页面保留")
		return
	_start_level(number)


func _start_level(number: int) -> void:
	level_id = number
	_new_session()
	_build_session()
	_refresh()
	begin_lesson()

func _new_session() -> void:
	var chapter := ContentDB.level(game_id,level_id)
	var count := int(GameTuning.value(game_id, difficulty, "rounds", 8))
	var pools: Array = []
	var chapter_family := str(chapter.get("family","")).strip_edges()
	var chapter_skill := str(chapter.get("skill","")).strip_edges()
	var family_id := chapter_family if mode_id == "adventure" else family
	for player in players:
		var pool := _questions_for_difficulty()
		if mode_id == "review":
			var review_pool := pool.filter(func(question): return str(question.id) in _session_wrong_ids)
			if not review_pool.is_empty():
				pool = review_pool
		elif mode_id == "adventure" and not chapter_family.is_empty() and chapter_family != "mixed":
			var family_pool := pool.filter(func(question): return str(question.get("family","")) == chapter_family)
			if not family_pool.is_empty():
				pool = family_pool
		elif mode_id == "adventure" and not chapter_skill.is_empty():
			var skill_pool := pool.filter(func(question): return str(question.get("skill","")) == chapter_skill)
			if not skill_pool.is_empty():
				pool = skill_pool
		elif mode_id != "review" and family_id not in ["mixed",""]:
			var family_pool := pool.filter(func(question): return str(question.get("family","")) == family_id)
			if not family_pool.is_empty():
				pool = family_pool
		pools.append(pool)
	engine.create_session({"gameId":game_id,"modeId":mode_id,"players":players.duplicate(true),"levelId":level_id,"difficulty":difficulty,"seed":int(chapter.get("seed",Time.get_ticks_usec())) if mode_id == "adventure" else Time.get_ticks_usec(),"pools":pools,"recentIds":[],"rounds":count,"family":family_id,"view":"question"})
	view = "question"
	_last_question = ""


func _questions_for_difficulty() -> Array:
	var age_band := 7 if difficulty == "easy" else 9 if difficulty == "normal" else 12
	return ContentDB.questions(game_id, age_band)

func _build_session() -> void:
	PlaygroundUI.clear(content_root)
	player_labels.clear()
	player_panels.clear()
	var controls := HFlowContainer.new()
	controls.add_theme_constant_override("h_separation",12)
	if mode_id == "adventure":
		controls.add_child(PlaygroundUI.button("关卡地图",accent,_show_map,"soft"))
		controls.add_child(PlaygroundUI.chip("第 %s 关 · %s" % [level_id,ContentDB.level(game_id,level_id).get("title","")],accent))
	elif game_id == "workbook" and mode_id != "review":
		for entry in [["mixed","综合"],["foundation","基础"],["calculation","计算"],["application","应用"]]:
			var target := str(entry[0])
			controls.add_child(PlaygroundUI.button(str(entry[1]),accent,_change_family.bind(target),"primary" if family == target else "soft"))
	controls.add_child(PlaygroundUI.button("重新开始",accent,_confirm_restart,"ghost"))
	game_controls = controls
	set_game_tools(controls)
	if players.size() > 1:
		player_bar = HBoxContainer.new()
		player_bar.add_theme_constant_override("separation", 10)
		for index in mini(2, players.size()):
			player_bar.add_child(_player_panel(index))
		content_root.add_child(player_bar)
	if game_id == "math":
		race_field = BoatRaceField.new()
		race_field.accent = accent
		race_field.custom_minimum_size.y = 188
		content_root.add_child(race_field)
	stage = QuizStage.new()
	stage.game_id = game_id
	stage.accent = accent
	stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.answered.connect(_answer)
	stage.listen_requested.connect(_listen)
	if game_id in ["math", "workbook"]:
		stage.numeric_submitted.connect(_submit_numeric)
	content_root.add_child(stage)
	feedback_panel = PlaygroundUI.panel(Color("#fff9e9"),22,PlaygroundUI.mix(accent,Color.WHITE,0.5),2)
	feedback_panel.custom_minimum_size.y = 188 if game_id == "animals" else 144
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation",8)
	feedback_panel.add_child(column)
	feedback_title = PlaygroundUI.label("",22,accent,700,true)
	column.add_child(feedback_title)
	feedback_text = PlaygroundUI.label("",20,PlaygroundUI.INK_SOFT,500,true)
	feedback_text.custom_minimum_size.y = 54
	feedback_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	feedback_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(feedback_text)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation",12)
	explain_button = PlaygroundUI.semantic_icon_button("speech","听讲解",accent,func(): Speech.speak(feedback_text.text),"soft")
	explain_button.custom_minimum_size = Vector2(148,64)
	actions.add_child(explain_button)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(spacer)
	next_button = PlaygroundUI.semantic_icon_button("next","下一题",accent,_next)
	next_button.custom_minimum_size = Vector2(220,64)
	actions.add_child(next_button)
	column.add_child(actions)
	content_root.add_child(feedback_panel)
	feedback_panel.hide()
	_feedback_visible = false
	_on_immersive_changed(immersive)

func _player_panel(index: int) -> Control:
	var panel := PlaygroundUI.panel(PlaygroundUI.mix(accent,Color.WHITE,0.9),18,PlaygroundUI.LINE)
	panel.custom_minimum_size = Vector2(0,72)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",9)
	panel.add_child(row)
	var player: Dictionary = players[index] if index < players.size() else {}
	var badge := PlaygroundUI.label("一" if index == 0 else "二", 24, accent, 700)
	badge.custom_minimum_size = Vector2(46,46)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(badge)
	var copy := VBoxContainer.new()
	copy.add_theme_constant_override("separation",1)
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.add_child(PlaygroundUI.label(str(player.get("name","慢慢想")),17,PlaygroundUI.INK,700,true))
	var label := PlaygroundUI.label("",14,PlaygroundUI.INK_SOFT,500,true)
	copy.add_child(label)
	row.add_child(copy)
	player_labels.append(label)
	player_panels.append(panel)
	return panel


func _on_immersive_changed(value: bool) -> void:
	if game_controls != null and is_instance_valid(game_controls):
		game_controls.show()
	if player_bar != null and is_instance_valid(player_bar):
		player_bar.visible = not value and players.size() > 1
	for panel in player_panels:
		if panel != null and is_instance_valid(panel):
			panel.visible = not value and players.size() > 1
	if value:
		_last_immersive_player = int(engine.state.get("currentPlayer", 0)) if not engine.state.is_empty() else -1


func _refresh(persist: bool = true) -> void:
	if engine.state.get("phase","") == "empty":
		PlaygroundUI.clear(content_root)
		var empty := VBoxContainer.new()
		empty.alignment = BoxContainer.ALIGNMENT_CENTER
		empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
		empty.add_theme_constant_override("separation",20)
		var picture := ArtLibrary.semantic_picture("practice","ui",Vector2(100,100))
		picture.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		empty.add_child(picture)
		empty.add_child(PlaygroundUI.label("还没有需要复习的题目",32,accent,700,true))
		empty.add_child(PlaygroundUI.label("可以回大厅选择练习模式，再开始一组新的题目。",22,PlaygroundUI.INK_SOFT,500,true))
		empty.add_child(PlaygroundUI.semantic_icon_button("home","回大厅",accent,func(): back_requested.emit()))
		content_root.add_child(empty)
		return
	if engine.state.phase == "result":
		_finish()
		return
	var question := engine.question()
	var current := int(engine.state.currentPlayer)
	if immersive and current != _last_immersive_player:
		_last_immersive_player = current
		var who := str(players[current].get("name","")) if current < players.size() else ""
		var hint := "轮到你"
		if not who.is_empty():
			hint = "%s · 轮到你" % who
		show_toast(hint, 1.1)
	var totals: Array = engine.state.queues.map(func(queue): return queue.size())
	stage.set_progress(int(engine.state.scores[current]),int(engine.state.positions[current]),int(totals[current]))
	stage.player_name = str(players[current].get("name","")) if current < players.size() else ""
	stage.score_caption = ""
	if players.size() > 1 and engine.state.scores.size() >= 2:
		stage.score_caption = "%s %s : %s %s" % [
			str(players[0].get("name", "甲")).left(6),
			int(engine.state.scores[0]),
			int(engine.state.scores[1]),
			str(players[1].get("name", "乙")).left(6),
		]
	stage.update_question(question,int(engine.state.selected),engine.state.phase == "feedback",engine.state.scores,totals)
	if is_instance_valid(race_field):
		var race_progress: Array = []
		for queue in engine.state.queues:
			var index := race_progress.size()
			race_progress.append(float(engine.state.scores[index]) / maxf(1.0, float(queue.size())))
		race_field.update_race(race_progress, current, _last_answer_correct and engine.state.phase == "feedback")
	for index in mini(2, players.size()):
		if index < player_labels.size() and index < player_panels.size():
			player_labels[index].text = "%s\n第 %s / %s 题\n得分 %s" % ["现在轮到你" if index == current else "等待下一轮",mini(int(engine.state.positions[index])+1,int(totals[index])),int(totals[index]),int(engine.state.scores[index])]
			player_panels[index].add_theme_stylebox_override("panel",PlaygroundUI.style(PlaygroundUI.mix(accent,Color.WHITE,0.86 if index == current else 0.95),24,accent if index == current else PlaygroundUI.LINE,3 if index == current else 1))
	var showing_answer: bool = engine.state.phase == "feedback"
	feedback_panel.visible = showing_answer
	explain_button.visible = showing_answer
	next_button.visible = showing_answer
	if showing_answer:
		if not _feedback_visible and RuntimeQuality.effects_scale > 0.05:
			call_deferred("_animate_feedback_panel")
		var correct := int(engine.state.selected) == int(question.answer)
		feedback_title.text = "答对啦！" if correct else "一起看一看，学会就好"
		var feedback_copy := "正确答案：%s\n%s" % [question.options[int(question.answer)],question.get("explanation","")]
		if game_id == "animals" and engine.state.get("evidenceQuestion") is Dictionary:
			var evidence: Dictionary = engine.state.evidenceQuestion
			var evidence_options: Array = evidence.get("options", [])
			if not evidence_options.is_empty():
				var evidence_answer := clampi(int(evidence.get("answer", 0)), 0, evidence_options.size() - 1)
				var evidence_selected := int(engine.state.get("evidenceSelected", -1))
				feedback_copy += "\n\n正确证据：%s" % str(evidence_options[evidence_answer])
				if evidence_selected >= 0 and evidence_selected < evidence_options.size():
					feedback_copy += "\n你选的证据：%s" % str(evidence_options[evidence_selected])
		if not _last_learning_note.is_empty():
			feedback_copy += "\n%s" % _last_learning_note
		feedback_text.text = feedback_copy
		next_button.text = "查看成绩" if engine.final_question() else "下一题"
	else:
		if str(engine.state.get("phase", "")) == "evidence":
			feedback_title.text = "再选一条证据"
			feedback_text.text = "动物答案已经记下。点最能解释外形或生活习性的那张证据卡。"
		else:
			feedback_title.text = "点一张答案卡"
			feedback_text.text = "慢慢想，也可以点“听题”再听一遍。答完后，一起看看为什么。"
		if _last_question != str(question.id):
			_last_question = str(question.id)
			_last_learning_note = ""
	_feedback_visible = showing_answer
	if persist:
		pass


func _animate_feedback_panel() -> void:
	if not is_instance_valid(feedback_panel) or not feedback_panel.visible or paused:
		return
	MotionKit.kill_owner(feedback_panel)
	feedback_panel.pivot_offset = Vector2(feedback_panel.size.x * 0.5, 0)
	feedback_panel.modulate.a = 0.0
	feedback_panel.scale = Vector2(0.985, 0.92)
	var reveal := MotionKit.tween(feedback_panel)
	reveal.set_parallel(true)
	reveal.tween_property(feedback_panel, "modulate:a", 1.0, MotionKit.PAGE_FADE)
	reveal.tween_property(feedback_panel, "scale", Vector2.ONE, MotionKit.PAGE_FADE).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _listen() -> void:
	if paused:
		return
	Speech.stop()
	var question := engine.question()
	Speech.speak(str(question.get("narration",question.get("prompt",""))))
	lesson_action("listen")

func _answer(index: int) -> void:
	if paused:
		if is_instance_valid(stage):
			stage.reject_submission()
		return
	Speech.stop()
	var result := engine.handle_input({"type":"answer","index":index})
	if not bool(result.ok):
		if is_instance_valid(stage):
			stage.reject_submission()
		return
	if str(result.get("stage", "")) == "evidence":
		SfxMap.play(&"select")
		FeedbackKit.haptic(7)
		show_toast("答案先记下，再选一条真正的证据。", 1.6)
		_refresh(false)
		return
	var question: Dictionary = result.question
	_last_answer_correct = bool(result.correct)
	if bool(result.correct):
		_session_wrong_ids.erase(str(question.id))
		_last_learning_note = "这一题已经掌握，本轮就把它从复习清单里划掉。"
	elif not (str(question.id) in _session_wrong_ids):
		_session_wrong_ids.append(str(question.id))
		_last_learning_note = "这一题已放进本轮复习卡，结束前可以再看一次。"
	else:
		_last_learning_note = "这道题仍留在本轮复习卡里。"
	if game_id == "animals":
		if bool(result.get("primaryCorrect", false)) and not bool(result.get("evidenceCorrect", false)):
			_last_learning_note = "动物类别已经选对，证据还要再看清楚。"
		elif not bool(result.get("primaryCorrect", false)) and bool(result.get("evidenceCorrect", false)):
			_last_learning_note = "证据判断得很准，回头再核对动物答案。"
	SfxMap.play(&"success" if bool(result.correct) else &"error")
	FeedbackKit.haptic(10 if bool(result.correct) else 16)
	lesson_action("answer")
	_refresh(false)


func _submit_numeric(value: String) -> void:
	if paused or str(engine.state.get("phase", "")) != "question":
		return
	var question := engine.question()
	var clean := value.strip_edges()
	if clean.is_empty():
		show_toast("先输入一个数字")
		return
	if not clean.is_valid_float():
		show_toast("请输入数字")
		return
	var answer_text := str(question.get("options", [""])[int(question.get("answer", 0))])
	if absf(float(clean) - float(answer_text)) < 0.0001:
		_answer(int(question.get("answer", 0)))
	else:
		var wrong_index := 0
		if int(question.get("answer", 0)) == 0:
			wrong_index = 1
		_answer(wrong_index)

func _next() -> void:
	if paused:
		return
	Speech.stop()
	var result := engine.handle_input({"type":"next"})
	if not bool(result.ok):
		return
	lesson_action("next")
	# 翻题的 whoosh 由答题舞台在滑出旧题时播放，这里不重复叠加
	_refresh(false)

func _finish() -> void:
	var passed := true
	if mode_id == "adventure" and not engine.state.scores.is_empty():
		var score := int(engine.state.scores[0])
		var total := maxi(1, int(engine.state.queues[0].size()))
		passed = float(score) / float(total) >= 0.60
	if not bool(engine.state.get("reported",false)):
		_progress_saved = true
		if mode_id == "adventure" and passed and not engine.state.scores.is_empty():
			_progress_saved = SaveStore.complete_level("seat_1", game_id, level_id, QuizRules.stars(int(engine.state.scores[0]), int(engine.state.queues[0].size())), "adventure", int(engine.state.scores[0]))
		engine.state.reported = _progress_saved
	Speech.stop()
	PlaygroundUI.clear(content_root)
	var panel := PlaygroundUI.panel(PlaygroundUI.mix(accent,Color.WHITE,0.9),28,accent,2)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation",20)
	panel.add_child(column)
	var trophy := ArtLibrary.semantic_picture("trophy","ui",Vector2(120,120))
	trophy.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(trophy)
	column.add_child(PlaygroundUI.label("又学会了新本领！",36,accent,700))
	for index in players.size():
		column.add_child(PlaygroundUI.label("%s · 答对 %s / %s 题" % [str(players[index].get("name", "玩家一" if index == 0 else "玩家二")),int(engine.state.scores[index]),engine.state.queues[index].size()],26,PlaygroundUI.INK,700,true))
	if mode_id == "adventure" and passed:
		var stars := GameTuning.stars(game_id,difficulty,int(engine.state.scores[0]),engine.state.queues[0].size())
		var star_row := HBoxContainer.new()
		star_row.alignment = BoxContainer.ALIGNMENT_CENTER
		star_row.add_theme_constant_override("separation",8)
		for index in 3:
			var star := ArtLibrary.semantic_picture("star","ui",Vector2(42,42))
			star.modulate = Color.WHITE if index < stars else Color(1,1,1,0.24)
			star_row.add_child(star)
		column.add_child(star_row)
		column.add_child(PlaygroundUI.label("这座小岛的完成记录已保存在这台平板上。" if _progress_saved else "记录暂时没有保存成功，可以再试一次。",19,PlaygroundUI.INK_SOFT,500,true))
	elif mode_id == "adventure":
		column.add_child(PlaygroundUI.label("再多答对几题就能完成航线；看看讲解，再练一次吧。",20,PlaygroundUI.INK_SOFT,600,true))
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation",14)
	actions.add_child(PlaygroundUI.button("逐题复习",accent,_review_answers,"soft"))
	actions.add_child(PlaygroundUI.button("再练一次",accent,func(): _new_session(); _build_session(); _refresh(),"soft"))
	if mode_id == "adventure":
		actions.add_child(PlaygroundUI.button("关卡地图",accent,_show_map))
	column.add_child(actions)
	content_root.add_child(panel)
	SfxMap.play(&"win")
	FeedbackKit.haptic(14)
	celebrate_stage("这一局完成啦")

func _review_answers() -> void:
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation",18)
	for entry in engine.state.answers:
		var question: Dictionary = entry.get("question",{})
		if question.is_empty():
			continue
		var panel := PlaygroundUI.panel(PlaygroundUI.CREAM,18,PlaygroundUI.LINE)
		var column := VBoxContainer.new()
		column.add_child(PlaygroundUI.label(str(question.prompt),22,PlaygroundUI.INK,700,true))
		var review_copy := "正确答案：%s\n%s" % [question.options[int(question.answer)],question.get("explanation","")]
		if entry.get("evidenceQuestion") is Dictionary:
			var evidence: Dictionary = entry.evidenceQuestion
			var evidence_selected := int(entry.get("evidenceSelected", -1))
			var evidence_options: Array = evidence.get("options", [])
			if not evidence_options.is_empty():
				var evidence_answer := clampi(int(evidence.get("answer", 0)), 0, evidence_options.size() - 1)
				review_copy += "\n正确证据：%s" % str(evidence_options[evidence_answer])
			if evidence_selected >= 0 and evidence_selected < evidence_options.size():
				review_copy += "\n你选的证据：%s" % str(evidence_options[evidence_selected])
		column.add_child(PlaygroundUI.label(review_copy,19,PlaygroundUI.INK_SOFT,500,true))
		panel.add_child(column)
		list.add_child(panel)
	open_modal("逐题看一看",list,[{"text":"看完啦","kind":"primary","callback":func(): _close_top_modal()}])

func _change_family(target: String) -> void:
	if target == family:
		return
	open_modal("换一页练习？",PlaygroundUI.label("当前这一页会结束，新分类会从第一题开始。",20,PlaygroundUI.INK_SOFT,500,true),[
		{"text":"继续这页","kind":"soft","callback":func(): _close_top_modal()},
		{"text":"换一页","kind":"primary","callback":func(): _close_top_modal(); family = target; _new_session(); _build_session(); _refresh()},
	])


func _extra_pause_actions() -> Array:
	if mode_id == "adventure":
		return [{"text":"关卡地图", "icon":"back", "kind":"soft", "callback":func(): _close_pause_tools(); _show_map()}]
	if game_id == "workbook" and mode_id != "review":
		return [{"text":"练习分类", "icon":"practice", "kind":"soft", "callback":_show_family_from_pause}]
	return []


func _show_family_from_pause() -> void:
	var choices := VBoxContainer.new()
	choices.add_theme_constant_override("separation", 10)
	for entry in [["mixed","综合","practice"],["foundation","基础","game"],["calculation","计算","practice"],["application","应用","game"]]:
		var target := str(entry[0])
		choices.add_child(PlaygroundUI.semantic_icon_button(
			str(entry[2]),
			str(entry[1]),
			accent,
			_apply_family_from_pause.bind(target),
			"soft"
		))
	open_modal("选择练习分类", choices, [{"text":"回到暂停","icon":"back","kind":"soft","callback":func(): _close_top_modal()}], "换分类会开始这一组的新一页")


func _apply_family_from_pause(target: String) -> void:
	_close_top_modal()
	_close_pause_tools()
	family = target
	_new_session()
	_build_session()
	_refresh()

func _confirm_restart() -> void:
	open_modal("重新开始这一页？",PlaygroundUI.label("当前答题会在本页从头开始。",20,PlaygroundUI.INK_SOFT,500,true),[
		{"text":"继续这页","kind":"soft","callback":func(): _close_top_modal()},
		{"text":"重新开始","kind":"primary","callback":func(): _close_top_modal(); toggle_pause(false); _new_session(); _build_session(); _refresh()},
	])

func _save(note: String, resume: bool = true) -> void:
	pass
