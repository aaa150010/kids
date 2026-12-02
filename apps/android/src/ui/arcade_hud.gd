class_name ArcadeHud
extends PanelContainer

var accent := Color("#99644f")
var soft := Color("#fff1df")
var _title := ""
var _score := 0
var _best := 0
var _elapsed := 0.0
var _status := ""
var _extra := ""
var _score_label: Label
var _best_label: Label
var _time_label: Label
var _status_label: Label
var _extra_label: Label
var _score_caption: Label
var _last_values := ""
var _last_score := -1
var _last_best := -1
var _accent_bar: ColorRect
var _bar_tween: Tween


func _ready() -> void:
	custom_minimum_size = Vector2(0, 50)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	add_child(row)
	_accent_bar = ColorRect.new()
	_accent_bar.color = accent
	_accent_bar.custom_minimum_size = Vector2(6, 32)
	_accent_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_accent_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_accent_bar)
	var state_box := VBoxContainer.new()
	state_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	state_box.add_theme_constant_override("separation", 0)
	state_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label = PlaygroundUI.label("", 16, PlaygroundUI.INK, 700, false)
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_label.custom_minimum_size = Vector2(260, 24)
	_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_extra_label = PlaygroundUI.label("", 12, PlaygroundUI.INK_SOFT, 600, false)
	_extra_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_extra_label.custom_minimum_size.y = 18
	_extra_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	state_box.add_child(_status_label)
	state_box.add_child(_extra_label)
	row.add_child(state_box)
	var score_block := VBoxContainer.new()
	score_block.mouse_filter = Control.MOUSE_FILTER_IGNORE
	score_block.alignment = BoxContainer.ALIGNMENT_CENTER
	score_block.add_theme_constant_override("separation", 0)
	_score_label = PlaygroundUI.label("", 22, accent, 700, false)
	_score_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_score_label.custom_minimum_size.x = 112
	_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_score_caption = PlaygroundUI.label("本局得分", 11, PlaygroundUI.INK_SOFT, 600)
	_score_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_score_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	score_block.add_child(_score_label)
	score_block.add_child(_score_caption)
	row.add_child(score_block)
	var metrics := VBoxContainer.new()
	metrics.mouse_filter = Control.MOUSE_FILTER_IGNORE
	metrics.alignment = BoxContainer.ALIGNMENT_CENTER
	metrics.add_theme_constant_override("separation", 0)
	_time_label = PlaygroundUI.label("", 14, accent, 700, false)
	_best_label = PlaygroundUI.label("", 11, PlaygroundUI.INK_SOFT, 600, false)
	for label in [_time_label, _best_label]:
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.custom_minimum_size.x = 128
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		metrics.add_child(label)
	row.add_child(metrics)
	_refresh_style()
	refresh()


func configure(title_text: String, accent_color: Color, soft_color: Color) -> void:
	_title = title_text
	accent = accent_color
	soft = soft_color
	_last_values = ""
	_refresh_style()
	refresh()


func set_values(score: int, best: int, elapsed: float, status: String, extra: String = "") -> void:
	var next_values := "%s|%s|%s|%s|%s" % [score, best, elapsed, status, extra]
	if next_values == _last_values:
		return
	_last_values = next_values
	_score = maxi(0, score)
	_best = maxi(0, best)
	_elapsed = maxf(0.0, elapsed)
	_status = status
	_extra = extra
	refresh()
	if _last_score >= 0 and _score > _last_score:
		_pulse_value(_score_label, accent)
		_pulse_accent()
	if _best > maxi(0, _last_best):
		_pulse_value(_best_label, PlaygroundUI.mix(accent, Color.WHITE, 0.18))
	_last_score = _score
	_last_best = _best


func refresh() -> void:
	if _score_label == null:
		return
	_score_label.text = str(_score)
	_best_label.text = "峰值 %s" % _best
	_best_label.visible = _best > 0
	_time_label.text = "时间 %s" % _format_time(_elapsed)
	_status_label.text = _status if not _status.is_empty() else "准备开始"
	_extra_label.text = _extra
	_extra_label.visible = not _extra.is_empty()


func _refresh_style() -> void:
	add_theme_stylebox_override("panel", PlaygroundUI.style(
		PlaygroundUI.mix(soft, Color.WHITE, 0.24),
		20,
		PlaygroundUI.mix(accent, Color.WHITE, 0.58),
		1,
		4,
		Color(0.08, 0.06, 0.04, 0.06)
	))
	add_theme_constant_override("margin_left", 18)
	add_theme_constant_override("margin_right", 16)
	add_theme_constant_override("margin_top", 5)
	add_theme_constant_override("margin_bottom", 5)
	if _score_label != null:
		_score_label.add_theme_color_override("font_color", accent)
		_time_label.add_theme_color_override("font_color", accent)
	if _accent_bar != null:
		_accent_bar.color = accent


func _pulse_value(label: Label, color: Color) -> void:
	call_deferred("_start_value_pulse", label, color)


func _start_value_pulse(label: Label, color: Color) -> void:
	if not is_instance_valid(label):
		return
	MotionKit.kill_owner(label)
	label.pivot_offset = label.size * 0.5
	label.scale = Vector2(1.16, 1.16)
	label.modulate = Color.WHITE.lerp(color, 0.28)
	var animation := MotionKit.tween(label)
	animation.set_parallel(true)
	animation.tween_property(label, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	animation.tween_property(label, "modulate", Color.WHITE, 0.20)


func _pulse_accent() -> void:
	if _accent_bar == null:
		return
	if _bar_tween != null and _bar_tween.is_valid():
		_bar_tween.kill()
	_accent_bar.pivot_offset = _accent_bar.size * 0.5
	_accent_bar.scale = Vector2(1.8, 1.08)
	_bar_tween = MotionKit.tween(_accent_bar)
	_bar_tween.tween_property(_accent_bar, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _format_time(seconds: float) -> String:
	var whole := int(floor(seconds))
	return "%02d:%02d" % [int(whole / 60), whole % 60]
