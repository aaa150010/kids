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
var _title_label: Label
var _score_label: Label
var _best_label: Label
var _time_label: Label
var _status_label: Label
var _last_values := ""


func _ready() -> void:
	custom_minimum_size = Vector2(0, 56)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	add_child(row)
	_title_label = PlaygroundUI.label("", 19, PlaygroundUI.INK, 700, true)
	_title_label.custom_minimum_size.x = 190
	row.add_child(_title_label)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_score_label = PlaygroundUI.label("", 19, accent, 700, true)
	_best_label = PlaygroundUI.label("", 15, PlaygroundUI.INK_SOFT, 600, true)
	_time_label = PlaygroundUI.label("", 17, accent, 700, true)
	_status_label = PlaygroundUI.label("", 15, PlaygroundUI.INK_SOFT, 600, true)
	for label in [_score_label, _best_label, _time_label, _status_label]:
		label.custom_minimum_size.x = 110
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(label)
	_status_label.custom_minimum_size.x = 230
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


func refresh() -> void:
	if _title_label == null:
		return
	_title_label.text = _title
	_score_label.text = "得分 %s" % _score
	_best_label.text = "最高 %s" % _best
	_time_label.text = "时间 %s" % _format_time(_elapsed)
	var right := _status
	if not _extra.is_empty():
		right = "%s · %s" % [right, _extra] if not right.is_empty() else _extra
	_status_label.text = right


func _refresh_style() -> void:
	add_theme_stylebox_override("panel", PlaygroundUI.style(
		PlaygroundUI.mix(soft, Color.WHITE, 0.18),
		18,
		PlaygroundUI.mix(accent, Color.WHITE, 0.52),
		1,
		5,
		Color(0.08, 0.06, 0.04, 0.08)
	))
	add_theme_constant_override("margin_left", 18)
	add_theme_constant_override("margin_right", 18)
	add_theme_constant_override("margin_top", 8)
	add_theme_constant_override("margin_bottom", 8)
	if _score_label != null:
		_score_label.add_theme_color_override("font_color", accent)
		_time_label.add_theme_color_override("font_color", accent)


func _format_time(seconds: float) -> String:
	var whole := int(floor(seconds))
	return "%02d:%02d" % [int(whole / 60), whole % 60]
