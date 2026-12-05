class_name QuizStage
extends Control

signal answered(index: int)
signal listen_requested
signal numeric_submitted(value: String)


class PatternMark:
	extends Control
	var token := ""
	var accent := Color("#b69014")

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)

	func _draw() -> void:
		var center := Vector2(size.x * 0.5, size.y * 0.62)
		var extent := minf(size.x, size.y) * 0.62
		QuizStage.draw_pattern_token(self, token, center, extent, accent)

const OUT_TIME := 0.12 # 旧题滑出时长
const IN_TIME := 0.22 # 新题弹入时长
const STAR_LIFE := 0.62 # 答对星星粒子生命周期
const STAR_GOAL := 3 # 每答对几题点亮一颗里程碑星

var game_id := "math"
var accent := Color("#2878c8")
var question: Dictionary = {}
var selected := -1
var feedback := false
var scores: Array = []
var totals: Array = []
var prompt: Label
var listen: Button
var buttons: Array[Button] = []
var clock := 0.0
var gain := 1.0
var _tokens: Array = []
var _tween: Tween
var _question_id := ""
var _pending: Dictionary = {} # 滑出期间暂存的新题数据
var _pending_id := ""
var _feedback_played := false # 同一题的抖动/彩带只播放一次
var _sparks: Array = [] # 自绘答对星星粒子
var _position := 0
var _total := 0
var _correct := 0
var player_name := ""
var score_caption := ""
var _redraw_accum := 0.0
var _submit_locked := false
var _transitioning := false
var _streak := 0
var _streak_flash := 0.0
var _feedback_clock := 0.0
var _feedback_correct := false
var _animal_drag_active := false
var _animal_drag_position := Vector2.ZERO
var _pattern_drag_active := false
var _pattern_drag_position := Vector2.ZERO
var _trivia_unlock_timer := 0.0
var _numeric_input: LineEdit
var _numeric_panel: VBoxContainer

func _ready() -> void:
	custom_minimum_size = Vector2(420,390)
	clip_contents = true
	prompt = PlaygroundUI.label("",30,PlaygroundUI.INK,700,true)
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(prompt)
	listen = PlaygroundUI.semantic_icon_button("listen","听题",accent,_request_listen,"soft")
	listen.custom_minimum_size = Vector2(84,52)
	PressFeedback.attach(listen,&"select")
	add_child(listen)
	for index in 3:
		var button := PlaygroundUI.button("",accent,Callable(),"soft")
		button.custom_minimum_size = Vector2(96,64)
		PressFeedback.attach(button)
		button.pressed.connect(_choose.bind(index))
		add_child(button)
		buttons.append(button)
	_numeric_panel = VBoxContainer.new()
	_numeric_panel.add_theme_constant_override("separation", 8)
	_numeric_input = PlaygroundUI.text_field("输入答案", "", accent)
	_numeric_input.custom_minimum_size = Vector2(160, 56)
	_numeric_input.text_submitted.connect(func(value: String):
		numeric_submitted.emit(value)
	)
	_numeric_panel.add_child(_numeric_input)
	var keypad := GridContainer.new()
	keypad.columns = 3
	keypad.add_theme_constant_override("h_separation", 6)
	keypad.add_theme_constant_override("v_separation", 6)
	for digit in ["1","2","3","4","5","6","7","8","9","0","清空","确认"]:
		var key_text := str(digit)
		var key := PlaygroundUI.button(key_text, accent, func():
			if key_text == "清空":
				_numeric_input.text = ""
			elif key_text == "确认":
				numeric_submitted.emit(_numeric_input.text)
			else:
				_numeric_input.text += key_text
		, "soft")
		key.custom_minimum_size = Vector2(48, 44)
		keypad.add_child(key)
	_numeric_panel.add_child(keypad)
	_numeric_panel.hide()
	add_child(_numeric_panel)
	resized.connect(_layout)
	_layout()

func update_question(value: Dictionary, answer_index: int, is_feedback: bool, current_scores: Array, current_totals: Array) -> void:
	var incoming := str(value.get("id",""))
	var is_new := incoming != _question_id
	var data := {
		"question": value.duplicate(true),
		"selected": answer_index,
		"feedback": is_feedback,
		"scores": current_scores.duplicate(),
		"totals": current_totals.duplicate(),
	}
	if is_new and not _question_id.is_empty() and is_inside_tree():
		# 先让旧题滑出，动画结束后再用 _finish_transition 换上新题弹入
		_pending = data
		if _pending_id != incoming:
			_pending_id = incoming
			_play_out()
		return
	if not is_new and _transitioning:
		# 入场动画尚未完成时忽略同题刷新，等待完成回调统一恢复输入，避免误杀 Tween 后永久锁住。
		return
	_pending = {}
	_pending_id = ""
	_tween_kill()
	_apply(data)
	_numeric_panel.visible = game_id in ["math", "workbook"] and not feedback
	if is_new and not feedback:
		_play_in()

## 顶部进度：当前第几题 / 共几题，以及每答对 3 题点亮的里程碑星
func set_progress(correct: int, position: int, total: int) -> void:
	_total = maxi(total,0)
	_correct = maxi(correct,0)
	_position = clampi(position,0,maxi(_total-1,0))
	queue_redraw()

func _choose(index: int) -> void:
	# L01/L04：提交后立即锁住选项，保留清楚的正确项与讲解反馈。
	if _submit_locked or _transitioning or feedback or not _pending.is_empty() or _blocked_by_dialog():
		return
	_submit_locked = true
	for button in buttons:
		button.disabled = true
	listen.disabled = true
	if index >= 0 and index < buttons.size():
		MotionKit.press_pop(buttons[index])
		buttons[index].modulate = Color(1.06, 1.06, 1.06, 1.0)
	SfxMap.play(&"select")
	FeedbackKit.haptic(5)
	answered.emit(index)


## 规则层拒绝本次提交时恢复输入，不让错误路径把整道题永久锁住。
func reject_submission() -> void:
	if _transitioning or feedback:
		return
	_submit_locked = false
	listen.disabled = false
	for button in buttons:
		button.disabled = false
		button.modulate = Color.WHITE


func _request_listen() -> void:
	if not _pending.is_empty() or _blocked_by_dialog():
		return
	listen_requested.emit()

func _blocked_by_dialog() -> bool:
	var tree := get_tree()
	if tree == null:
		return false
	var hub := tree.get_first_node_in_group("main_hub")
	if hub == null:
		return false
	var controller = hub.get("ipc")
	return controller != null and controller.is_blocked_by_dialog()

func _apply(data: Dictionary) -> void:
	_submit_locked = false
	listen.disabled = false
	question = data.question
	_question_id = str(question.get("id",""))
	selected = int(data.selected)
	feedback = bool(data.feedback)
	scores = data.scores
	totals = data.totals
	if not feedback:
		_feedback_played = false
		_feedback_clock = 0.0
	_trivia_unlock_timer = 0.35 if game_id == "trivia" and not feedback else 0.0
	_tokens = _visual_tokens(str(question.get("visual","")))
	prompt.text = str(question.get("prompt",""))
	prompt.modulate.a = 1.0
	prompt.scale = Vector2.ONE
	for index in 3:
		var button := buttons[index]
		button.modulate = Color.WHITE
		button.scale = Vector2.ONE
		button.rotation = 0.0
		var option_text := str(question.get("options",["","",""])[index])
		var option_symbols := ArtLibrary.symbols(option_text)
		var plain_option := option_text
		for symbol in option_symbols:
			plain_option = plain_option.replace(str(symbol), "")
		plain_option = plain_option.strip_edges()
		button.text = plain_option
		button.disabled = feedback or _trivia_unlock_timer > 0.0
		var tint := accent
		if feedback:
			if index == int(question.get("answer",-1)):
				tint = Color("#4a9661")
			elif index == selected:
				tint = Color("#ce7654")
		button.add_theme_stylebox_override("disabled",PlaygroundUI.style(PlaygroundUI.mix(tint,Color.WHITE,0.8),20,tint,3))
		button.add_theme_color_override("font_disabled_color",PlaygroundUI.INK)
		for child in button.get_children():
			button.remove_child(child)
			child.queue_free()
		var symbols := option_symbols
		if game_id == "patterns":
			button.text = ""
			if feedback and (index == int(question.get("answer",-1)) or index == selected):
				var tag := PlaygroundUI.label("正确答案" if index == int(question.get("answer",-1)) else "你选的", 15, accent, 700)
				tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				tag.set_anchors_preset(Control.PRESET_TOP_WIDE)
				tag.offset_top = 6
				tag.offset_bottom = 28
				tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
				button.add_child(tag)
			var mark := PatternMark.new()
			mark.token = option_text.strip_edges()
			mark.accent = accent
			mark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
			button.add_child(mark)
		elif not symbols.is_empty() and option_text.length() <= symbols.size()*3:
			var feedback_label := "正确答案" if feedback and index == int(question.get("answer",-1)) else "你选的" if feedback and index == selected else ""
			button.text = feedback_label + ("\n" + plain_option if not plain_option.is_empty() else "")
			var row := HBoxContainer.new()
			row.alignment = BoxContainer.ALIGNMENT_CENTER
			row.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			for symbol in symbols:
				row.add_child(ArtLibrary.semantic_picture(str(symbol),"quiz",Vector2(42,52)))
			row.offset_top = 24 if feedback else 0
			button.add_child(row)
		elif feedback:
			if index == int(question.get("answer",-1)):
				button.text = "正确答案\n" + plain_option
			elif index == selected:
				button.text = "你选的\n" + plain_option
		if feedback and (index == int(question.get("answer",-1)) or index == selected):
			var mark := ArtLibrary.semantic_picture("check" if index == int(question.get("answer",-1)) else "close", "ui", Vector2(24,24))
			mark.position = Vector2(10,8)
			mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
			button.add_child(mark)
	_layout()
	if feedback:
		if not _feedback_played:
			_feedback_clock = 0.0
			_feedback_correct = selected == int(question.get("answer", -1))
			if _feedback_correct:
				_streak += 1
				_streak_flash = 1.0
			else:
				_streak = 0
		_play_feedback()
	queue_redraw()

## 答题反馈：答对保持绿色脉冲并撒星星，答错让错选项轻轻左右摇
func _play_feedback() -> void:
	if _feedback_played:
		return
	var answer := int(question.get("answer",-1))
	if answer < 0 or answer >= buttons.size():
		return
	_feedback_played = true
	for button in buttons:
		button.modulate.a = 0.68
	buttons[answer].modulate.a = 1.0
	# 正确选项始终绿色脉冲，答对时再撒一把星星
	_pulse(buttons[answer])
	if selected == answer:
		var button := buttons[answer]
		# 讲解面板出现会改变舞台高度，等一帧再按最新按钮位置撒星星
		var burst := MotionKit.tween(self)
		burst.tween_interval(0.04)
		burst.tween_callback(func():
			if feedback and selected == answer:
				_burst(button.position+button.size*0.5)
		)
	elif selected >= 0 and selected < buttons.size():
		MotionKit.kill_owner(buttons[selected]) # 结束按压回弹，避免和抖动抢变换
		buttons[selected].scale = Vector2.ONE
		_shake(buttons[selected])
	queue_redraw()

func _pulse(button: Button) -> void:
	MotionKit.kill_owner(button) # 结束按压回弹，避免和脉冲抢 scale
	button.scale = Vector2.ONE
	button.pivot_offset = button.size*0.5
	var pulse := MotionKit.tween(button)
	pulse.tween_property(button,"scale",Vector2(1.035,1.035),0.1)
	pulse.tween_property(button,"scale",Vector2.ONE,0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _shake(button: Button) -> void:
	button.pivot_offset = button.size*0.5
	var shake := MotionKit.tween(button)
	shake.tween_property(button,"rotation",deg_to_rad(-2.0),0.06)
	shake.tween_property(button,"rotation",deg_to_rad(2.0),0.08)
	shake.tween_property(button,"rotation",deg_to_rad(-1.2),0.07)
	shake.tween_property(button,"rotation",deg_to_rad(0.8),0.06)
	shake.tween_property(button,"rotation",0.0,0.05)

func _burst(center: Vector2) -> void:
	for index in 10:
		var angle := -PI*0.85+randf()*PI*0.7
		var speed := 90.0+randf()*150.0
		_sparks.append({
			"pos":center,
			"vel":Vector2(cos(angle),sin(angle))*speed,
			"life":STAR_LIFE*(0.75+randf()*0.35),
			"age":0.0,
			"size":5.0+randf()*6.5,
			"color":[Color("#f2b21e"),Color("#e8863c"),Color("#67a94f")][index%3],
			"spin":randf_range(-3.0,3.0),
			"angle":randf()*TAU,
		})

func _play_out() -> void:
	_tween_kill()
	_transitioning = true
	for button in buttons:
		button.disabled = true
	listen.disabled = true
	_sparks.clear()
	SfxMap.play(&"move")
	var items := _content_items()
	for entry in items:
		var control: Control = entry
		control.pivot_offset = control.size*0.5
	var animation := MotionKit.tween(self)
	animation.set_parallel(true)
	for entry in items:
		var control: Control = entry
		animation.tween_property(control,"modulate:a",0.0,OUT_TIME)
		animation.tween_property(control,"scale",Vector2(0.98,0.98),OUT_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	animation.chain().tween_callback(_finish_transition)
	_tween = animation

func _finish_transition() -> void:
	if _pending.is_empty():
		return
	var data := _pending
	_pending = {}
	_pending_id = ""
	_tween = null # 滑出动画已经结束，避免在自己的回调里再次 kill
	_apply(data)
	_play_in()

func _play_in() -> void:
	_tween_kill()
	_transitioning = true
	_submit_locked = true
	for button in buttons:
		button.disabled = true
	listen.disabled = true
	var items := _content_items()
	for entry in items:
		var control: Control = entry
		control.pivot_offset = control.size*0.5
		control.modulate.a = 0.0
		control.scale = Vector2(0.96,0.96)
	var animation := MotionKit.tween(self)
	animation.set_parallel(true)
	for entry in items:
		var control: Control = entry
		animation.tween_property(control,"modulate:a",1.0,IN_TIME)
		animation.tween_property(control,"scale",Vector2.ONE,IN_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	animation.chain().tween_callback(_finish_in_transition)
	_tween = animation


func _finish_in_transition() -> void:
	_transitioning = false
	_submit_locked = feedback
	listen.disabled = false
	for button in buttons:
		button.disabled = feedback


func _gui_input(event: InputEvent) -> void:
	if feedback:
		return
	if game_id == "patterns":
		if event is InputEventScreenTouch:
			if event.device == InputEvent.DEVICE_ID_EMULATION:
				return
			if event.pressed and event.position.distance_to(Vector2(size.x * 0.52, size.y * 0.45)) < 70.0:
				_pattern_drag_active = true
				_pattern_drag_position = event.position
				accept_event()
			elif _pattern_drag_active and not event.pressed:
				_finish_pattern_drag(event.position)
				accept_event()
		elif event is InputEventScreenDrag and _pattern_drag_active:
			_pattern_drag_position = event.position
			queue_redraw()
			accept_event()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and event.position.distance_to(Vector2(size.x * 0.52, size.y * 0.45)) < 70.0:
				_pattern_drag_active = true
				_pattern_drag_position = event.position
				accept_event()
			elif _pattern_drag_active and not event.pressed:
				_finish_pattern_drag(event.position)
				accept_event()
		elif event is InputEventMouseMotion and _pattern_drag_active:
			_pattern_drag_position = event.position
			queue_redraw()
			accept_event()
		return
	if game_id == "pinyin":
		if event is InputEventScreenTouch:
			if event.device == InputEvent.DEVICE_ID_EMULATION:
				return
			if event.pressed and event.position.distance_to(Vector2(size.x * 0.5, size.y * 0.45)) < 90.0:
				_animal_drag_active = true
				_animal_drag_position = event.position
				accept_event()
			elif _animal_drag_active and not event.pressed:
				_finish_animal_drag(event.position)
				accept_event()
		elif event is InputEventScreenDrag and _animal_drag_active:
			_animal_drag_position = event.position
			queue_redraw()
			accept_event()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and event.position.distance_to(Vector2(size.x * 0.5, size.y * 0.45)) < 90.0:
				_animal_drag_active = true
				_animal_drag_position = event.position
				accept_event()
			elif _animal_drag_active and not event.pressed:
				_finish_animal_drag(event.position)
				accept_event()
		elif event is InputEventMouseMotion and _animal_drag_active:
			_animal_drag_position = event.position
			queue_redraw()
			accept_event()
		return
	if game_id != "animals":
		return
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if event.pressed and event.position.distance_to(Vector2(size.x * 0.5, size.y * 0.45)) < 90.0:
			_animal_drag_active = true
			_animal_drag_position = event.position
			accept_event()
		elif _animal_drag_active and not event.pressed:
			_finish_animal_drag(event.position)
			accept_event()
	elif event is InputEventScreenDrag and _animal_drag_active:
		_animal_drag_position = event.position
		queue_redraw()
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and event.position.distance_to(Vector2(size.x * 0.5, size.y * 0.45)) < 90.0:
			_animal_drag_active = true
			_animal_drag_position = event.position
			accept_event()
		elif _animal_drag_active and not event.pressed:
			_finish_animal_drag(event.position)
			accept_event()
	elif event is InputEventMouseMotion and _animal_drag_active:
		_animal_drag_position = event.position
		queue_redraw()
		accept_event()


func _finish_animal_drag(position: Vector2) -> void:
	_animal_drag_active = false
	for index in buttons.size():
		if Rect2(buttons[index].position, buttons[index].size).grow(20.0).has_point(position):
			answered.emit(index)
			queue_redraw()
			return
	queue_redraw()


func _finish_pattern_drag(position: Vector2) -> void:
	_pattern_drag_active = false
	for index in buttons.size():
		if Rect2(buttons[index].position, buttons[index].size).grow(20.0).has_point(position):
			answered.emit(index)
			queue_redraw()
			return
	queue_redraw()

func _content_items() -> Array:
	var items: Array = [prompt]
	items.append_array(buttons)
	return items


func _visual_tokens(text: String) -> Array:
	var value := text.strip_edges()
	if value.is_empty():
		return []
	var tokens := ArtLibrary.symbols(value)
	if tokens.is_empty():
		return []
	var stripped := value
	for character in [" ", "\t", "\n", "、", "，", "。", "？", "?", "！", "!", ",", "."]:
		stripped = stripped.replace(character, "")
	var joined := "".join(PackedStringArray(tokens))
	return tokens if stripped.length() <= joined.length() + 2 else []


func _tween_kill() -> void:
	if _tween != null and is_instance_valid(_tween):
		_tween.kill()
	_tween = null

## 友好布局：题卡在上、视觉居中、三个答案卡整齐排在底部
func _layout() -> void:
	if prompt == null:
		return
	var pad := clampf(size.x*0.04,16.0,36.0)
	listen.size = Vector2(clampf(size.x*0.13,84.0,120.0),clampf(size.y*0.06,48.0,64.0))
	listen.position = Vector2(size.x-listen.size.x-16,12)
	var prompt_top := maxf(size.y*0.115,listen.size.y+18)
	var options_top := size.y*0.73
	var prompt_height := clampf(size.y*0.19,56.0,maxf(56.0,options_top-prompt_top-8.0))
	prompt.position = Vector2(pad,prompt_top)
	prompt.size = Vector2(size.x-pad*2,prompt_height)
	prompt.pivot_offset = prompt.size*0.5
	var gap := clampf(size.x*0.012,6.0,14.0)
	var width := (size.x-pad*2-gap*2)/3.0
	var height := clampf(size.y*0.22,88.0,164.0)
	var answer_font := clampi(int(size.y*0.036),22,34)
	for index in buttons.size():
		buttons[index].position = Vector2(pad+index*(width+gap),options_top)
		buttons[index].size = Vector2(width,height)
		buttons[index].pivot_offset = buttons[index].size*0.5
		_fit_button_text(buttons[index], answer_font, 16)
	if _numeric_panel.visible:
		var numeric_width := clampf(size.x * 0.28, 180.0, 280.0)
		_numeric_panel.position = Vector2(size.x - numeric_width - 18.0, options_top - 88.0)
		_numeric_panel.size = Vector2(numeric_width, 180.0)
	_fit_prompt()

## 答案卡在平板上也可能遇到长拼音或双行反馈，按实际宽高收缩字号并允许换行。
func _fit_button_text(button: Button, maximum: int, minimum: int) -> void:
	button.set("autowrap_mode", TextServer.AUTOWRAP_WORD_SMART)
	button.set("text_overrun_behavior", TextServer.OVERRUN_NO_TRIMMING)
	button.set("clip_text", false)
	var text := button.text.strip_edges()
	if text.is_empty():
		button.add_theme_font_size_override("font_size", maximum)
		return
	var available_width := maxf(24.0, button.size.x - 28.0)
	var available_height := maxf(24.0, button.size.y - 22.0)
	var font := PlaygroundUI.font()
	var fitted := maximum
	while fitted > minimum:
		var line_count := 0
		for line in text.split("\n"):
			var width := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fitted).x
			line_count += maxi(1, ceili(width / available_width))
		if float(line_count) * float(fitted) * 1.28 <= available_height:
			break
		fitted -= 1
	button.add_theme_font_size_override("font_size", fitted)

## 题面文字超宽或超高时自动缩字号，保证短窗口也完整显示
func _fit_prompt() -> void:
	var text := str(question.get("prompt",""))
	if text.is_empty():
		return
	var fitted := clampi(int(size.y*0.038),26,46)
	if size.x < 560 or size.y < 470:
		fitted = mini(fitted,26)
	if size.x < 460 or size.y < 400:
		fitted = mini(fitted,22)
	var available := maxf(40.0,prompt.size.x)
	var font := PlaygroundUI.font()
	while fitted > 16:
		var width := font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,fitted).x
		var lines := maxi(1,ceili(width/available))
		if float(lines)*float(fitted)*1.32 <= prompt.size.y:
			break
		fitted -= 2
	if prompt.get_theme_font_size("font_size") != fitted:
		prompt.add_theme_font_size_override("font_size",fitted)

func _process(delta: float) -> void:
	var parent := get_parent()
	while parent != null and not parent is NativeGameScreen:
		parent = parent.get_parent()
	if parent != null and parent.paused:
		return
	clock += delta
	if _trivia_unlock_timer > 0.0:
		_trivia_unlock_timer = maxf(0.0, _trivia_unlock_timer - delta)
		for button in buttons:
			button.disabled = feedback or _trivia_unlock_timer > 0.0
	if feedback:
		_feedback_clock += delta
	_streak_flash = maxf(0.0, _streak_flash - delta * 1.6)
	_update_sparks(delta)
	_redraw_accum += delta
	var interval := 1.0 / 120.0 if not _sparks.is_empty() else 1.0 / 30.0
	if _redraw_accum >= interval:
		_redraw_accum = 0.0
		queue_redraw()

func _update_sparks(delta: float) -> void:
	if _sparks.is_empty():
		return
	var alive: Array = []
	for entry in _sparks:
		var spark: Dictionary = entry
		spark["age"] = float(spark["age"])+delta
		if float(spark["age"]) >= float(spark["life"]):
			continue
		var velocity: Vector2 = spark["vel"]
		velocity.y += 320.0*delta
		var spot: Vector2 = spark["pos"]
		spot += velocity*delta
		spark["vel"] = velocity
		spark["pos"] = spot
		spark["angle"] = float(spark["angle"])+float(spark["spin"])*delta
		alive.append(spark)
	_sparks = alive

func _draw() -> void:
	var rectangle := Rect2(Vector2.ZERO,size)
	var background := Color("#cbeafa") if game_id == "math" else Color("#d8e7f0") if game_id == "trivia" else Color("#fff7ea") if game_id in ["pinyin","workbook"] else Color("#f8e7b1") if game_id == "patterns" else Color("#dfedc1")
	ArcadeArt.draw_backdrop(self, game_id, rectangle, 0.06, Vector2(0.50, 0.48))
	draw_style_box(PlaygroundUI.style(Color(0.025,0.035,0.045,0.44),18,Color(accent,0.48),2),rectangle)
	match game_id:
		"math": _draw_water()
		"pinyin": _draw_letters()
		"patterns": _draw_patterns()
		"animals": _draw_animals()
		"workbook": _draw_workbook()
		"trivia": _draw_trivia()
	var prompt_card := Rect2(prompt.position-Vector2(14,10),prompt.size+Vector2(28,20))
	draw_style_box(PlaygroundUI.style(Color(0.96,0.96,0.92,0.92),20,PlaygroundUI.mix(accent,Color.WHITE,0.5),2,6,Color(0,0,0,0.18)),prompt_card)
	var visual_card := Rect2(size.x*0.16,size.y*0.37,size.x*0.68,size.y*0.24)
	draw_style_box(PlaygroundUI.style(Color(0.04,0.06,0.08,0.46),20,Color(accent,0.55),1),visual_card)
	_draw_progress()
	_draw_sparks()

## 顶部小标签 + 里程碑星（每答对 3 题点亮一颗，最多 3 颗）
func _draw_progress() -> void:
	if _total <= 0:
		return
	var font := PlaygroundUI.font()
	var font_size := 17 if size.x >= 520 else 15
	var text := "%s · 第 %s / %s 题" % [player_name,mini(_position+1,_total),_total]
	var width := font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x+26
	draw_style_box(PlaygroundUI.style(PlaygroundUI.mix(accent,Color.WHITE,0.78),17,PlaygroundUI.mix(accent,Color.WHITE,0.4),2),Rect2(16,12,width,34))
	draw_string(font,Vector2(16+13,12+17+font_size*0.36),text,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,PlaygroundUI.mix(accent,PlaygroundUI.INK,0.4))
	# 星级槽位按本局题量算，8 题一局显示两颗，避免出现永远点不亮的空星
	var slots := clampi(floori(float(_total)/float(STAR_GOAL)),1,3)
	var lit := mini(floori(float(_correct)/float(STAR_GOAL)),slots)
	for index in slots:
		var tint := Color("#d9a52c") if index < lit else Color("#c9bda9")
		var center := Vector2(16+width+22+index*26,29)
		if index < lit:
			_draw_star(center,10.0,tint,0.0)
		else:
			draw_arc(center,9.0,0,TAU,20,tint,2.0,true)
	if _streak > 1:
		var combo_text := "连对 ×%s" % _streak
		var combo_font_size := 15
		var combo_width := font.get_string_size(combo_text,HORIZONTAL_ALIGNMENT_LEFT,-1,combo_font_size).x + 22.0
		var combo_left := 16.0 + width + 18.0
		var combo_rect := Rect2(combo_left,48.0,combo_width,28.0)
		var glow := 0.76 + _streak_flash * 0.2
		draw_style_box(PlaygroundUI.style(PlaygroundUI.mix(accent,Color.WHITE,glow),14,PlaygroundUI.mix(accent,Color.WHITE,0.34),2),combo_rect)
		draw_string(font,combo_rect.position+Vector2(11,19),combo_text,HORIZONTAL_ALIGNMENT_LEFT,-1,combo_font_size,accent)
	if not score_caption.is_empty():
		var caption_size := font.get_string_size(score_caption, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var caption_width := caption_size.x + 26.0
		var caption_rect := Rect2(size.x - caption_width - 16.0, 12.0, caption_width, 34.0)
		draw_style_box(PlaygroundUI.style(PlaygroundUI.mix(accent, Color.WHITE, 0.84), 17, PlaygroundUI.mix(accent, Color.WHITE, 0.4), 2), caption_rect)
		draw_string(font, caption_rect.position + Vector2(13, 17 + font_size * 0.36), score_caption, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, PlaygroundUI.mix(accent, PlaygroundUI.INK, 0.4))


func _draw_sparks() -> void:
	for entry in _sparks:
		var spark: Dictionary = entry
		var life := maxf(0.01,float(spark["life"]))
		var alpha := clampf(1.0-float(spark["age"])/life,0.0,1.0)
		var tint: Color = spark["color"]
		tint.a = alpha
		var center: Vector2 = spark["pos"]
		_draw_star(center,float(spark["size"])*(0.55+0.45*alpha),tint,float(spark["angle"]))

func _draw_star(center: Vector2, radius: float, tint: Color, angle: float) -> void:
	var points := PackedVector2Array()
	for index in 10:
		var length := radius if index%2 == 0 else radius*0.45
		var theta := angle-PI*0.5+index*PI/5.0
		points.append(center+Vector2(cos(theta),sin(theta))*length)
	draw_colored_polygon(points,tint)

func _draw_water() -> void:
	var unit := clampf(size.y/500.0,0.7,1.5)
	var top := size.y*0.62
	draw_style_box(PlaygroundUI.style(Color("#94d6e5"),18),Rect2(32,top,size.x-64,26*unit))
	var progress := float(_position)/maxf(1,float(_total))
	var feedback_ratio := clampf(_feedback_clock / 0.48, 0.0, 1.0)
	var boat_x := 70.0 + (size.x - 160.0) * progress
	if feedback:
		boat_x += sin(feedback_ratio * PI) * (42.0 if _feedback_correct else -10.0)
	_icon("⛵",Vector2(boat_x,top+8),Vector2(46,44)*unit)
	if feedback:
		var wake_color := Color("#4f9fd3", (1.0 - feedback_ratio) * 0.58) if _feedback_correct else Color("#d67b5f", (1.0 - feedback_ratio) * 0.46)
		for index in 3:
			var wake_x := boat_x - 22.0 - float(index) * (8.0 + feedback_ratio * 18.0)
			draw_arc(Vector2(wake_x, top + 22.0), 8.0 + float(index) * 4.0, PI * 0.15, PI * 0.85, 14, wake_color, 2.0, true)
	_draw_visual(Vector2(size.x*0.5,size.y*0.47),68*unit)

func _draw_letters() -> void:
	var top := size.y*0.40
	var height := clampf(size.y*0.22,64.0,140.0)
	draw_style_box(PlaygroundUI.style(Color("#fffcf5"),24,Color("#e6b0a0"),2),Rect2(size.x*0.21,top,size.x*0.58,height))
	draw_line(Vector2(size.x*0.21,top+height*0.5),Vector2(size.x*0.79,top+height*0.5),Color("#efd8ce"),1.5,true)
	_draw_visual(Vector2(size.x*0.5,top+height*0.5),clampf(height*0.62,40.0,80.0))
	if _animal_drag_active:
		_icon(str(question.get("visual", "")), _animal_drag_position, Vector2(90, 90))
	if feedback and not question.is_empty():
		var answer_index := int(question.answer)
		var target := buttons[answer_index].position + Vector2(buttons[answer_index].size.x * 0.5, -5.0)
		var start := Vector2(size.x*0.5,top+height)
		draw_line(start,target,Color("#77a476"),4,true)
		var flow := clampf(_feedback_clock / 0.5, 0.0, 1.0)
		for index in 5:
			var point := start.lerp(target, clampf(flow - float(index) * 0.10, 0.0, 1.0))
			draw_circle(point, 3.5 + float(index % 2), Color("#fff6c9", (1.0 - flow) * 0.82))

func _draw_patterns() -> void:
	for index in 7:
		var y := size.y*0.10+index*size.y*0.12
		draw_line(Vector2(0,y),Vector2(size.x,y),Color(0.7,0.48,0.2,0.07),2,true)
	_icon("🔍",Vector2(66,size.y*0.45),Vector2(72,72))
	_draw_visual(Vector2(size.x*0.52,size.y*0.45),clampf(size.y*0.12,44.0,72.0))
	if _pattern_drag_active:
		_icon("❓", _pattern_drag_position, Vector2(80, 80))
	if feedback and _tokens.size() >= 2:
		var period := _pattern_period()
		if period > 0:
			var side := minf(clampf(size.y*0.12,44.0,72.0),(size.x-180)/maxf(1,_tokens.size()))
			var first_center := size.x*0.52-(_tokens.size()-1)*0.5*side
			var left := first_center-side*0.44
			var right := first_center+(period-1)*side+side*0.44
			var bracket_y := size.y*0.45+side*0.58
			draw_line(Vector2(left,bracket_y),Vector2(right,bracket_y),Color("#b69014"),3.0,true)
			draw_line(Vector2(left,bracket_y-side*0.08),Vector2(left,bracket_y+side*0.08),Color("#b69014"),3.0,true)
			draw_line(Vector2(right,bracket_y-side*0.08),Vector2(right,bracket_y+side*0.08),Color("#b69014"),3.0,true)
			var label := "重复单元"
			var font_size := 15
			var label_width := PlaygroundUI.font().get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x
			draw_string(PlaygroundUI.font(),Vector2((left+right-label_width)*0.5,bracket_y+font_size+5),label,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,Color("#8c6a10"))
	if feedback and not question.is_empty():
		var index := int(question.answer)
		draw_arc(buttons[index].position+buttons[index].size*0.5,40,0,TAU,40,Color("#d3a122"),4,true)
		var selected_index := selected
		if selected_index >= 0 and selected_index < buttons.size():
			var start := buttons[selected_index].position + buttons[selected_index].size * 0.5
			var target := Vector2(size.x * 0.52, size.y * 0.45)
			var ratio := clampf(_feedback_clock / 0.52, 0.0, 1.0)
			var arc_control := (start + target) * 0.5 + Vector2(0.0, -48.0)
			var points := PackedVector2Array()
			for point_index in int(ratio * 12.0) + 1:
				var t := float(point_index) / 12.0
				points.append(start.lerp(arc_control, t).lerp(arc_control.lerp(target, t), t))
			if points.size() >= 2:
				draw_polyline(points, Color("#f0c443", 0.72 * (1.0 - ratio * 0.45)), 3.0, true)
			draw_circle(points[points.size() - 1], 5.0 + (1.0 - ratio) * 4.0, Color("#fff1a5", 0.9 * (1.0 - ratio * 0.3)))


func _pattern_period() -> int:
	if _tokens.size() < 2:
		return 0
	for period in range(1, _tokens.size()):
		var matches := true
		for index in _tokens.size():
			var token := str(_tokens[index])
			if token == "❓":
				continue
			if str(_tokens[index % period]) != token:
				matches = false
				break
		if matches:
			return period
	return 0

func _draw_animals() -> void:
	var ground := size.y*0.70
	draw_circle(Vector2(size.x-100,size.y*0.18),40,Color("#ffe499"))
	draw_colored_polygon(PackedVector2Array([Vector2(0,ground),Vector2(size.x*0.25,ground-size.y*0.10),Vector2(size.x*0.6,ground-size.y*0.03),Vector2(size.x,ground-size.y*0.12),Vector2(size.x,size.y),Vector2(0,size.y)]),Color("#b4d28f"))
	_icon("🌳",Vector2(80,ground-size.y*0.10),Vector2(86,120))
	_icon("🌲",Vector2(size.x-70,ground-size.y*0.10),Vector2(82,112))
	_draw_visual(Vector2(size.x*0.5,size.y*0.45),clampf(size.y*0.16,60.0,110.0))
	if _animal_drag_active:
		_icon(str(question.get("visual", "")), _animal_drag_position, Vector2(96, 96))
	if feedback:
		var reveal := clampf(_feedback_clock / 0.5, 0.0, 1.0)
		var habitat_color := Color("#4a9661", 0.72 * (1.0 - reveal * 0.42)) if _feedback_correct else Color("#ce7654", 0.64 * (1.0 - reveal * 0.42))
		var habitat_center := Vector2(size.x * 0.5, ground - size.y * 0.08)
		for ring_index in 2:
			draw_arc(habitat_center, (48.0 + reveal * 72.0 + float(ring_index) * 18.0), PI, TAU, 34, habitat_color, 3.0, true)
		if str(question.get("category", "")) != "":
			draw_string(
				PlaygroundUI.font(),
				Vector2(size.x * 0.5 - 90.0, ground + 26.0),
				str(question.get("category", "")),
				HORIZONTAL_ALIGNMENT_CENTER,
				180.0,
				16,
				habitat_color
			)

func _draw_workbook() -> void:
	var unit := clampf(size.y/500.0,0.7,1.4)
	var step := 36.0*unit
	var line := size.y*0.24
	while line < size.y*0.90:
		draw_line(Vector2(25,line),Vector2(size.x-25,line),Color("#cddae4"),1,true)
		line += step
	draw_line(Vector2(72,0),Vector2(72,size.y),Color("#e7b9b2"),2,true)
	for index in 7:
		draw_arc(Vector2(27,50+index*52*unit),9*unit,PI*0.2,PI*1.8,20,Color("#7e858d"),3,true)
	_draw_visual(Vector2(size.x*0.54,size.y*0.45),clampf(size.y*0.13,44.0,68.0))
	if feedback:
		var reveal := clampf(_feedback_clock / 0.42, 0.0, 1.0)
		var mark_center := Vector2(size.x * 0.77, size.y * 0.48)
		var mark_color := Color("#4a9661", reveal) if _feedback_correct else Color("#ce7654", reveal)
		if _feedback_correct:
			draw_line(mark_center + Vector2(-15, 2), mark_center + Vector2(-4, 13), mark_color, 5.0, true)
			draw_line(mark_center + Vector2(-4, 13), mark_center + Vector2(19, -13), mark_color, 5.0, true)
		else:
			draw_line(mark_center + Vector2(-14, -14), mark_center + Vector2(14, 14), mark_color, 5.0, true)
			draw_line(mark_center + Vector2(14, -14), mark_center + Vector2(-14, 14), mark_color, 5.0, true)
	_icon("✏️",Vector2(size.x-52,size.y*0.45),Vector2(52,74)*unit)


func _draw_trivia() -> void:
	var unit := clampf(size.y / 500.0, 0.7, 1.4)
	var center := Vector2(size.x * 0.5, size.y * 0.48)
	var book_y := center.y + 34.0 * unit
	# A small open book and a gold knowledge star; no external emoji or text glyph.
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(-150.0, 8.0) * unit,
		center + Vector2(-9.0, -10.0) * unit,
		center + Vector2(-9.0, 62.0) * unit,
		center + Vector2(-150.0, 76.0) * unit,
	]), Color("#fffaf0"))
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(150.0, 8.0) * unit,
		center + Vector2(9.0, -10.0) * unit,
		center + Vector2(9.0, 62.0) * unit,
		center + Vector2(150.0, 76.0) * unit,
	]), Color("#fffdf7"))
	draw_line(center + Vector2(-136.0, 32.0) * unit, center + Vector2(-25.0, 20.0) * unit, PlaygroundUI.mix(accent, Color.WHITE, 0.58), 3.0 * unit, true)
	draw_line(center + Vector2(136.0, 32.0) * unit, center + Vector2(25.0, 20.0) * unit, PlaygroundUI.mix(accent, Color.WHITE, 0.58), 3.0 * unit, true)
	draw_line(center + Vector2(-136.0, 49.0) * unit, center + Vector2(-25.0, 37.0) * unit, PlaygroundUI.mix(accent, Color.WHITE, 0.72), 2.0 * unit, true)
	draw_line(center + Vector2(136.0, 49.0) * unit, center + Vector2(25.0, 37.0) * unit, PlaygroundUI.mix(accent, Color.WHITE, 0.72), 2.0 * unit, true)
	draw_line(center + Vector2(-3.0, -6.0) * unit, center + Vector2(-3.0, 62.0) * unit, accent, 3.0 * unit, true)
	draw_circle(center + Vector2(0.0, -86.0) * unit, 36.0 * unit, Color("#f4cb58"))
	draw_circle(center + Vector2(0.0, -86.0) * unit, 26.0 * unit, Color("#fff1ae"))
	_draw_star(center + Vector2(0.0, -86.0) * unit, 17.0 * unit, accent, 0.0)
	_draw_trivia_skill_badge(center + Vector2(0.0, -86.0) * unit, unit, str(question.get("skill", "生活常识")))
	if feedback:
		var reveal := clampf(_feedback_clock / 0.46, 0.0, 1.0)
		var ray_color := Color("#f2c23e", 1.0 - reveal * 0.55) if _feedback_correct else Color("#cf765d", 1.0 - reveal * 0.55)
		for ray_index in 10:
			var angle := TAU * float(ray_index) / 10.0
			var inner := center + Vector2(0.0, -86.0) * unit + Vector2(cos(angle), sin(angle)) * (43.0 + reveal * 16.0) * unit
			var outer := inner + Vector2(cos(angle), sin(angle)) * (10.0 + reveal * 10.0) * unit
			draw_line(inner, outer, ray_color, 2.2 * unit, true)
	_draw_star(center + Vector2(-178.0, -32.0) * unit, 9.0 * unit, Color("#f4cb58"), 0.2)
	_draw_star(center + Vector2(178.0, -32.0) * unit, 9.0 * unit, Color("#f4cb58"), -0.2)
	draw_style_box(PlaygroundUI.style(Color("#ead8b9"), 18, Color("#b99363"), 2), Rect2(48, book_y + 66.0 * unit, size.x - 96, 14.0 * unit))


func _draw_trivia_skill_badge(center: Vector2, unit: float, skill: String) -> void:
	var tint := Color("#b57926")
	var ink := Color("#fff9ec")
	match skill:
		"中国文化":
			tint = Color("#b95245")
		"地理天气":
			tint = Color("#3f8bb3")
		"安全健康":
			tint = Color("#4c9663")
		"动物朋友":
			tint = Color("#9a6b3e")
		"自然观察":
			tint = Color("#6c9b4c")
		"科学启蒙":
			tint = Color("#6b5aa6")
	draw_circle(center, 16.0 * unit, tint)
	match skill:
		"地理天气":
			draw_arc(center, 9.0 * unit, 0, TAU, 20, ink, 1.8 * unit, true)
			draw_line(center + Vector2(0, -9) * unit, center + Vector2(0, 9) * unit, ink, 1.6 * unit, true)
			draw_line(center + Vector2(-9, 0) * unit, center + Vector2(9, 0) * unit, ink, 1.6 * unit, true)
		"安全健康":
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(0, -10) * unit, center + Vector2(9, -6) * unit,
				center + Vector2(7, 5) * unit, center + Vector2(0, 11) * unit,
				center + Vector2(-7, 5) * unit, center + Vector2(-9, -6) * unit,
			]), ink)
		"动物朋友":
			for offset in [Vector2(-6, -5), Vector2(6, -5), Vector2(-8, 3), Vector2(8, 3), Vector2(0, 7)]:
				draw_circle(center + offset * unit, 3.2 * unit, ink)
		"自然观察":
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(-9, 7) * unit, center + Vector2(-5, -9) * unit,
				center + Vector2(10, -7) * unit, center + Vector2(5, 8) * unit,
			]), ink)
			draw_line(center + Vector2(-7, 8) * unit, center + Vector2(8, -6) * unit, tint, 1.8 * unit, true)
		"中国文化":
			draw_rect(Rect2(center + Vector2(-8, -8) * unit, Vector2(16, 16) * unit), ink, false, 2.0 * unit, true)
			_draw_star(center, 5.5 * unit, ink, 0.0)
		"科学启蒙":
			draw_circle(center, 4.5 * unit, ink)
			draw_arc(center, 10.0 * unit, -0.65, 3.75, 24, ink, 1.8 * unit, true)
		_:
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(-10, 7) * unit, center + Vector2(0, -6) * unit,
				center + Vector2(10, 7) * unit,
			]), ink)
			draw_rect(Rect2(center + Vector2(-6, 2) * unit, Vector2(12, 8) * unit), ink)


func _draw_visual(center: Vector2, extent: float) -> void:
	center.y += sin(clock * 1.35) * 2.2
	if _tokens.is_empty():
		var text := str(question.get("visual",""))
		if text.is_empty():
			return
		var pixels := int(extent*0.7)
		var width := PlaygroundUI.font().get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x
		if width > size.x*0.8:
			pixels = int(pixels*size.x*0.8/width)
			width = PlaygroundUI.font().get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x
		draw_string(PlaygroundUI.font(),center+Vector2(-width*0.5,pixels*0.35),text,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels,PlaygroundUI.INK)
		return
	var side := minf(extent,(size.x-180)/maxf(1,_tokens.size()))
	for index in _tokens.size():
		var spot := center+Vector2((index-(_tokens.size()-1)*0.5)*side,0)
		if game_id == "patterns":
			draw_style_box(PlaygroundUI.style(Color("#fffaf0"),14,accent if feedback else PlaygroundUI.mix(accent,Color.WHITE,0.6),2),Rect2(spot-Vector2.ONE*side*0.47,Vector2.ONE*side*0.94))
			_draw_pattern_token(str(_tokens[index]),spot,side*0.72)
		elif not _draw_simple_token(str(_tokens[index]),spot,side*0.72):
			_icon(str(_tokens[index]),spot,Vector2.ONE*side*0.78)


func _draw_simple_token(token: String, center: Vector2, extent: float) -> bool:
	var color_map := {
		"🔴":Color("#d9534f"), "🔵":Color("#4d86c5"), "🟢":Color("#6fb95c"),
		"🟡":Color("#e0ba35"), "🟣":Color("#8a56a8"), "🟠":Color("#df8938"),
		"🟤":Color("#9a6449"), "⚪":Color("#f7f4ec"),
	}
	for token_key in color_map:
		if token.contains(str(token_key)):
			draw_circle(center,extent*0.34,color_map[token_key])
			return true
	if token.contains("⭐"):
		_draw_pattern_token(token,center,extent)
		return true
	if token.contains("🔺") or token.contains("🔶") or token.contains("🟦"):
		_draw_pattern_token(token,center,extent)
		return true
	if token.contains("⬆") or token.contains("⬇") or token.contains("⬅") or token.contains("➡"):
		var direction := Vector2.UP if token.contains("⬆") else Vector2.DOWN if token.contains("⬇") else Vector2.LEFT if token.contains("⬅") else Vector2.RIGHT
		var side := Vector2(-direction.y,direction.x)
		draw_colored_polygon(PackedVector2Array([
			center+direction*extent*0.46,
			center-direction*extent*0.22+side*extent*0.38,
			center-direction*extent*0.22-side*extent*0.38,
		]),accent)
		return true
	if token.contains("🌙"):
		draw_circle(center,extent*0.38,Color("#f2c94c"))
		draw_circle(center+Vector2(extent*0.14,-extent*0.04),extent*0.33,PlaygroundUI.mix(accent,Color.WHITE,0.9))
		return true
	if token.contains("☀") or token.contains("🌞"):
		draw_circle(center,extent*0.24,Color("#f0b72f"))
		for index in 8:
			var direction := Vector2.RIGHT.rotated(float(index)*TAU/8.0)
			draw_line(center+direction*extent*0.30,center+direction*extent*0.46,Color("#e4a622"),maxf(2.0,extent*0.06),true)
		return true
	if token.contains("☁"):
		draw_circle(center+Vector2(-extent*0.18,extent*0.06),extent*0.22,Color("#dceaf2"))
		draw_circle(center+Vector2(extent*0.05,-extent*0.02),extent*0.30,Color("#edf6fb"))
		draw_circle(center+Vector2(extent*0.28,extent*0.08),extent*0.20,Color("#dceaf2"))
		return true
	return false


func _draw_pattern_token(token: String, center: Vector2, extent: float) -> void:
	draw_pattern_token(self, token, center, extent, accent)


static func draw_pattern_token(canvas: CanvasItem, token: String, center: Vector2, extent: float, accent: Color) -> void:
	var value := token.strip_edges()
	if value.is_empty():
		return
	var color_map := {
		"🔴":Color("#d9534f"), "🔵":Color("#4d86c5"), "🟢":Color("#6fb95c"),
		"🟡":Color("#e0ba35"), "🟣":Color("#8a56a8"), "🟠":Color("#df8938"),
		"🟤":Color("#9a6449"), "🟦":Color("#4d86c5"), "🟥":Color("#d9534f"),
		"🟩":Color("#6fb95c"), "⬛":Color("#3a342f"), "⬜":Color("#f7f4ec"),
		"⚪":Color("#f7f4ec"),
	}
	for token_key in color_map:
		if value.contains(str(token_key)):
			var tint: Color = color_map[token_key]
			if value.contains("🟦") or value.contains("⬛") or value.contains("⬜"):
				canvas.draw_rect(Rect2(center - Vector2.ONE * extent * 0.34, Vector2.ONE * extent * 0.68), tint, true)
			elif value.contains("□"):
				canvas.draw_rect(Rect2(center - Vector2.ONE * extent * 0.34, Vector2.ONE * extent * 0.68), Color("#6b5b4c"), false, maxf(3.0, extent * 0.055), true)
			else:
				canvas.draw_circle(center, extent * 0.35, tint)
			return
	if value.contains("⭐") or value.contains("★"):
		var points := PackedVector2Array()
		for index in 10:
			var angle := -PI * 0.5 + float(index) * PI / 5.0
			var radius := extent * 0.46 if index % 2 == 0 else extent * 0.20
			points.append(center + Vector2(cos(angle), sin(angle)) * radius)
		canvas.draw_colored_polygon(points, Color("#d9a31d"))
		return
	if value.contains("🔺") or value.contains("△"):
		canvas.draw_colored_polygon(PackedVector2Array([
			center + Vector2(0, -extent * 0.43),
			center + Vector2(extent * 0.41, extent * 0.35),
			center + Vector2(-extent * 0.41, extent * 0.35),
		]), Color("#d95f55"))
		return
	if value.contains("🔶") or value.contains("◇"):
		canvas.draw_colored_polygon(PackedVector2Array([
			center + Vector2(0, -extent * 0.43),
			center + Vector2(extent * 0.43, 0),
			center + Vector2(0, extent * 0.43),
			center + Vector2(-extent * 0.43, 0),
		]), Color("#d79b31"))
		return
	if value.contains("□"):
		canvas.draw_rect(Rect2(center - Vector2.ONE * extent * 0.34, Vector2.ONE * extent * 0.68), Color("#6b5b4c"), false, maxf(3.0, extent * 0.055), true)
		return
	if value.contains("☀") or value.contains("🌞"):
		canvas.draw_circle(center, extent * 0.24, Color("#f0b72f"))
		for index in 8:
			var direction := Vector2.RIGHT.rotated(float(index) * TAU / 8.0)
			canvas.draw_line(center + direction * extent * 0.30, center + direction * extent * 0.46, Color("#e4a622"), maxf(2.0, extent * 0.06), true)
		return
	if value.contains("🌙"):
		canvas.draw_circle(center, extent * 0.38, Color("#f2c94c"))
		canvas.draw_circle(center + Vector2(extent * 0.14, -extent * 0.04), extent * 0.33, PlaygroundUI.mix(accent, Color.WHITE, 0.9))
		return
	if value.contains("☁"):
		canvas.draw_circle(center + Vector2(-extent * 0.18, extent * 0.06), extent * 0.22, Color("#dceaf2"))
		canvas.draw_circle(center + Vector2(extent * 0.05, -extent * 0.02), extent * 0.30, Color("#edf6fb"))
		canvas.draw_circle(center + Vector2(extent * 0.28, extent * 0.08), extent * 0.20, Color("#dceaf2"))
		return
	if value.contains("⬆") or value.contains("⬇") or value.contains("⬅") or value.contains("➡"):
		var heading := Vector2.UP if value.contains("⬆") else Vector2.DOWN if value.contains("⬇") else Vector2.LEFT if value.contains("⬅") else Vector2.RIGHT
		var side := Vector2(-heading.y, heading.x)
		canvas.draw_colored_polygon(PackedVector2Array([
			center + heading * extent * 0.46,
			center - heading * extent * 0.22 + side * extent * 0.38,
			center - heading * extent * 0.22 - side * extent * 0.38,
		]), accent)
		return
	var image := ArtLibrary.semantic_texture(value, "quiz")
	if image != null:
		canvas.draw_texture_rect(image, Rect2(center - Vector2.ONE * extent * 0.52, Vector2.ONE * extent * 1.04), false)
		return
	var symbols := ArtLibrary.symbols(value)
	if not symbols.is_empty():
		var symbol_text := str(symbols[0])
		var label := value
		for symbol in symbols:
			label = label.replace(str(symbol), "")
		label = label.strip_edges()
		var symbol_image := ArtLibrary.semantic_texture(symbol_text, "quiz")
		var icon_size := extent * (0.72 if not label.is_empty() else 1.04)
		var icon_center := center - Vector2(0, extent * 0.10) if not label.is_empty() else center
		if symbol_image != null:
			canvas.draw_texture_rect(symbol_image, Rect2(icon_center - Vector2.ONE * icon_size * 0.5, Vector2.ONE * icon_size), false)
		else:
			var icon_font := clampi(int(icon_size), 18, 72)
			var icon_width := PlaygroundUI.font().get_string_size(symbol_text, HORIZONTAL_ALIGNMENT_LEFT, -1, icon_font).x
			canvas.draw_string(PlaygroundUI.font(), icon_center + Vector2(-icon_width * 0.5, icon_font * 0.34), symbol_text, HORIZONTAL_ALIGNMENT_LEFT, -1, icon_font, PlaygroundUI.INK)
		if not label.is_empty():
			var label_font := clampi(int(extent * 0.28), 14, 26)
			var label_width := PlaygroundUI.font().get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, label_font).x
			canvas.draw_string(PlaygroundUI.font(), center + Vector2(-label_width * 0.5, extent * 0.47), label, HORIZONTAL_ALIGNMENT_LEFT, -1, label_font, PlaygroundUI.INK)
		return
	var length := maxi(1, value.length())
	var font_size := clampi(int(extent * 1.2 / maxf(1.0, sqrt(float(length)))), 16, 78)
	var width := PlaygroundUI.font().get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	if width > extent * 1.5:
		font_size = maxi(14, int(font_size * extent * 1.5 / width))
		width = PlaygroundUI.font().get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	canvas.draw_string(PlaygroundUI.font(), center + Vector2(-width * 0.5, font_size * 0.35), value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, PlaygroundUI.INK)

func _icon(token: String, center: Vector2, dimensions: Vector2) -> void:
	var image := ArtLibrary.semantic_texture(token,"quiz")
	if image != null:
		draw_texture_rect(image,Rect2(center-dimensions*0.5,dimensions),false)
