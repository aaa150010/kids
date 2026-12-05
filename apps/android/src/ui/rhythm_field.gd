class_name RhythmField
extends Control

signal action_requested(action: Dictionary)

const AUDIO_RATE := 16000
const APPROACH_SECONDS := 2.25
const LANE_COUNT := 4

var engine: RhythmRules
var accent := Color("#a77c16")
var soft := Color("#f5eccb")
var paused := false

var _lane_rects: Array[Rect2] = []
var _track_rect := Rect2()
var _hit_y := 0.0
var _pointer_lanes: Dictionary = {}
var _lane_held: Dictionary = {}
var _lane_glow: Dictionary = {}
var _clock := 0.0
var _beat_player: AudioStreamPlayer
var _beat_stream: AudioStreamWAV
var _beat_bpm := 0.0
var _beat_song_key := ""
var _song_offset := 0.0
var _last_touch_msec := -1000
var _notice := ""
var _notice_until := 0.0
var _notice_color := Color.WHITE
var _music_enabled := true
var _judgement_effects: Array = []
var _last_judgement := ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	custom_minimum_size = Vector2(720, 640)
	set_process(true)
	_beat_player = AudioStreamPlayer.new()
	_beat_player.name = "NativeBeat"
	_beat_player.bus = "Music"
	_beat_player.volume_db = -10.0
	add_child(_beat_player)
	_music_enabled = bool(SaveStore.settings().get("musicOn", true))
	if not SaveStore.changed.is_connected(_on_store_changed):
		SaveStore.changed.connect(_on_store_changed)


func _exit_tree() -> void:
	stop_beat()
	if SaveStore.changed.is_connected(_on_store_changed):
		SaveStore.changed.disconnect(_on_store_changed)


func bind(rules: RhythmRules, tint: Color, soft_color: Color) -> void:
	engine = rules
	accent = tint
	soft = soft_color
	_lane_glow.clear()
	_pointer_lanes.clear()
	_lane_held.clear()
	_beat_bpm = 0.0
	_beat_song_key = ""
	_song_offset = 0.0
	_notice = ""
	_judgement_effects.clear()
	_last_judgement = ""
	queue_redraw()


func start_beat() -> void:
	if engine == null or engine.state.is_empty() or str(engine.state.get("phase", "")) != "playing" or not _music_enabled or float(engine.state.get("countdown", 0.0)) > 0.0:
		stop_beat()
		return
	if _beat_player.playing:
		return
	var chart: Dictionary = engine.state.get("chart", {})
	var song_key := "%s:%s:%s" % [
		str(chart.get("id", "")),
		str(chart.get("bpm", 90)),
		str(chart.get("totalBeats", 0)),
	]
	if _beat_stream == null or _beat_song_key != song_key:
		_beat_song_key = song_key
		_beat_bpm = float(chart.get("bpm", 90.0))
		_beat_stream = _build_chart_stream(chart)
	_beat_player.stream = _beat_stream
	AudioFX.stop_music()
	var stream_length := maxf(0.1, _beat_stream.get_length())
	_song_offset = clampf(float(engine.state.get("playhead", 0.0)), 0.0, maxf(0.0, stream_length - 0.05))
	_beat_player.play(_song_offset)


func stop_beat() -> void:
	if _beat_player != null:
		_beat_player.stop()


func song_position() -> float:
	if engine == null:
		return 0.0
	if _beat_player == null or not _beat_player.playing:
		return float(engine.state.get("playhead", 0.0))
	var position := _beat_player.get_playback_position()
	position += AudioServer.get_time_since_last_mix()
	position -= AudioServer.get_output_latency()
	return maxf(_song_offset, position)


func set_paused(value: bool) -> void:
	paused = value
	if paused:
		stop_beat()
		_pointer_lanes.clear()
		_lane_held.clear()


func resume_beat() -> void:
	if not paused:
		start_beat()


func show_judgement(lane: int, judgement: String, message: String = "") -> void:
	if lane >= 0:
		_lane_glow[lane] = _clock + 0.18
		var tint: Color = {
			"perfect": Color("#61b77b"),
			"good": Color("#e0b84b"),
			"miss": Color("#db7867"),
			"stray": Color("#8f8172"),
		}.get(judgement, accent)
		_judgement_effects.append({
			"lane": lane,
			"judgement": judgement,
			"age": 0.0,
			"life": 0.48 if judgement == "perfect" else 0.36,
			"color": tint,
		})
		if judgement == "perfect":
			_judgement_effects.append({
				"lane": lane,
				"judgement": "spark",
				"age": 0.0,
				"life": 0.62,
				"color": Color("#ffd968"),
			})
		while _judgement_effects.size() > 24:
			_judgement_effects.pop_front()
		_last_judgement = judgement
	if not message.strip_edges().is_empty():
		_notice = message
		_notice_until = _clock + 1.15
		_notice_color = {
			"perfect": Color("#4e8a68"),
			"good": Color("#7b6b38"),
			"miss": Color("#9b5c4d"),
			"stray": Color("#77685c"),
		}.get(judgement, PlaygroundUI.INK_SOFT)
	queue_redraw()


func _process(delta: float) -> void:
	if paused:
		return
	_clock += delta
	if engine != null and _notice_until > 0.0 and _clock > _notice_until:
		_notice = ""
		_notice_until = 0.0
	for effect in _judgement_effects:
		effect.age = float(effect.get("age", 0.0)) + delta
	_judgement_effects = _judgement_effects.filter(func(effect): return float(effect.get("age", 0.0)) < float(effect.get("life", 0.4)))
	if not paused and engine != null and _music_enabled and str(engine.state.get("phase", "")) == "playing" and float(engine.state.get("countdown", 0.0)) <= 0.0 and not _beat_player.playing:
		start_beat()
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if paused or engine == null or str(engine.state.get("phase", "")) != "playing":
		return
	get_viewport().set_input_as_handled()
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_last_touch_msec = Time.get_ticks_msec()
		_handle_pointer(event.index, event.position, event.pressed, true)
	elif event is InputEventScreenDrag:
		_last_touch_msec = Time.get_ticks_msec()
		_handle_drag(event.index, event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_msec < 500:
			return
		_handle_pointer(0, event.position, event.pressed, false)
	elif event is InputEventMouseMotion and _pointer_lanes.has(0):
		_handle_drag(0, event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_1, KEY_KP_1]:
			_trigger_lane_key(0)
		elif event.keycode in [KEY_2, KEY_KP_2]:
			_trigger_lane_key(1)
		elif event.keycode in [KEY_3, KEY_KP_3]:
			_trigger_lane_key(2)
		elif event.keycode in [KEY_4, KEY_KP_4]:
			_trigger_lane_key(3)


func _trigger_lane_key(lane: int) -> void:
	action_requested.emit({"type": "tap", "lane": lane, "seat": _seat_for_lane(lane)})


func _handle_pointer(index: int, position: Vector2, pressed: bool, touch: bool) -> void:
	var lane := _lane_at(position)
	if pressed:
		if lane < 0:
			return
		for held_lane in _pointer_lanes.values():
			if int(held_lane) == lane:
				return
		_pointer_lanes[index] = lane
		_lane_held[lane] = true
		action_requested.emit({"type": "press", "lane": lane, "seat": _seat_for_lane(lane), "touch": touch})
	else:
		if not _pointer_lanes.has(index):
			return
		var held_lane := int(_pointer_lanes[index])
		_pointer_lanes.erase(index)
		_lane_held.erase(held_lane)
		action_requested.emit({"type": "release", "lane": held_lane, "seat": _seat_for_lane(held_lane), "touch": touch})


func _handle_drag(index: int, position: Vector2) -> void:
	# 手指滑到另一轨时不偷偷换音，仍由最初按下的轨道负责这次长按。
	if not _pointer_lanes.has(index):
		return
	var lane := int(_pointer_lanes[index])
	if not _lane_rects.is_empty() and not _lane_rects[lane].grow(28.0).has_point(position):
		_pointer_lanes.erase(index)
		_lane_held.erase(lane)
		action_requested.emit({"type": "release", "lane": lane, "seat": _seat_for_lane(lane), "cancelled": true})


func _lane_at(position: Vector2) -> int:
	for index in _lane_rects.size():
		if _lane_rects[index].has_point(position):
			return index
	return -1


func _seat_for_lane(lane: int) -> int:
	return 0 if lane < 2 else 1


func uses_audio_clock() -> bool:
	return _music_enabled and _beat_player != null and _beat_player.playing


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		stop_beat()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN and not paused:
		start_beat()


func _on_store_changed() -> void:
	var enabled := bool(SaveStore.settings().get("musicOn", true))
	if enabled == _music_enabled:
		return
	_music_enabled = enabled
	if not enabled:
		stop_beat()
	elif not paused and engine != null and str(engine.state.get("phase", "")) == "playing":
		start_beat()


func _draw() -> void:
	var width := maxf(640.0, size.x)
	var height := maxf(480.0, size.y)
	ArcadeArt.draw_backdrop(self, "rhythm", Rect2(Vector2.ZERO, size), 0.08, Vector2(0.50, 0.50))
	draw_style_box(
		PlaygroundUI.style(Color(0.04, 0.02, 0.07, 0.26), 14, Color(accent, 0.50), 2, 8, Color(0, 0, 0, 0.14)),
		Rect2(Vector2.ZERO, Vector2(width, height))
	)
	_layout_track(Vector2(width, height))
	_draw_header(width)
	_draw_track()
	_draw_notes()
	_draw_hit_pads()
	_draw_judgement_effects()
	_draw_feedback(width, height)
	_draw_countdown(width, height)


func _layout_track(area: Vector2) -> void:
	var track_width := clampf(area.x * 0.54, 430.0, 690.0)
	var track_height := clampf(area.y - 168.0, 390.0, area.y - 92.0)
	_track_rect = Rect2(Vector2((area.x - track_width) * 0.5, 78.0), Vector2(track_width, track_height))
	_hit_y = _track_rect.position.y + _track_rect.size.y - 118.0
	_lane_rects.clear()
	var lane_width := _track_rect.size.x / float(LANE_COUNT)
	for index in LANE_COUNT:
		_lane_rects.append(Rect2(
			Vector2(_track_rect.position.x + lane_width * float(index), _track_rect.position.y),
			Vector2(lane_width, _track_rect.size.y)
		))


func _draw_header(width: float) -> void:
	var chart: Dictionary = engine.state.get("chart", {}) if engine != null else {}
	var title := str(chart.get("title", "节奏拍拍乐"))
	var font := PlaygroundUI.font()
	draw_string(font, Vector2(28, 46), title, HORIZONTAL_ALIGNMENT_LEFT, width - 360.0, 25, PlaygroundUI.INK)
	var bpm := int(chart.get("bpm", 90))
	draw_string(font, Vector2(28, 68), "四轨节拍 · %s BPM · %s" % [bpm, engine.current_player_name() if engine != null else "小乐手"], HORIZONTAL_ALIGNMENT_LEFT, width - 380.0, 15, PlaygroundUI.INK_SOFT)
	if engine != null and str(engine.state.get("modeId", "")) == "classic":
		var seat_scores: Array = engine.state.get("seatScore", [0, 0])
		draw_string(
			font,
			Vector2(28, 90),
			"左二轨 %s 分  ·  右二轨 %s 分" % [int(seat_scores[0]) if seat_scores.size() > 0 else 0, int(seat_scores[1]) if seat_scores.size() > 1 else 0],
			HORIZONTAL_ALIGNMENT_LEFT,
			width - 380.0,
			13,
			Color(accent, 0.78)
		)
	_draw_stat(width - 328.0, 20.0, "节拍分", str(int(engine.state.get("score", 0))) if engine != null else "0")
	_draw_stat(width - 226.0, 20.0, "连击", str(int(engine.state.get("combo", 0))) if engine != null else "0")
	var accuracy := int(round(float(engine.state.get("accuracy", 0.0)) * 100.0)) if engine != null else 0
	_draw_stat(width - 124.0, 20.0, "准确度", "%s%%" % accuracy)


func _draw_stat(x: float, y: float, caption: String, value: String) -> void:
	var font := PlaygroundUI.font()
	draw_string(font, Vector2(x, y + 15), caption, HORIZONTAL_ALIGNMENT_LEFT, 90.0, 12, PlaygroundUI.INK_SOFT)
	draw_string(font, Vector2(x, y + 43), value, HORIZONTAL_ALIGNMENT_LEFT, 96.0, 22, accent)


func _draw_track() -> void:
	draw_style_box(
		PlaygroundUI.style(PlaygroundUI.mix(soft, Color.WHITE, 0.30), 24, PlaygroundUI.mix(accent, Color.WHITE, 0.62), 2),
		_track_rect
	)
	var lane_colors := [
		PlaygroundUI.mix(accent, Color.WHITE, 0.63),
		PlaygroundUI.mix(accent, Color.WHITE, 0.73),
		PlaygroundUI.mix(accent, Color.WHITE, 0.73),
		PlaygroundUI.mix(accent, Color.WHITE, 0.63),
	]
	for index in LANE_COUNT:
		var rect := _lane_rects[index]
		var lane_fill: Color = lane_colors[index]
		if _lane_held.has(index):
			lane_fill = PlaygroundUI.mix(lane_fill, accent, 0.22)
		draw_rect(rect, lane_fill)
		if engine != null and str(engine.state.get("modeId", "")) == "classic":
			var seat_tint := Color("#d56c29") if index < 2 else Color("#5b63b2")
			draw_rect(Rect2(rect.position, Vector2(rect.size.x, 8.0)), Color(seat_tint, 0.72))
		if index > 0:
			draw_line(Vector2(rect.position.x, rect.position.y + 18.0), Vector2(rect.position.x, rect.end.y - 18.0), Color(accent, 0.20), 1.5, true)
		var font := PlaygroundUI.font()
		draw_string(font, Vector2(rect.position.x + rect.size.x * 0.5 - 5.0, rect.position.y + 26.0), str(index + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(accent, 0.60))
	var beat_seconds := 60.0 / maxf(45.0, float(engine.state.get("chart", {}).get("bpm", 90.0))) if engine != null else 0.66
	var bar_beats := maxi(1, int(engine.state.get("chart", {}).get("beatsPerBar", 4))) if engine != null else 4
	var playhead := float(engine.state.get("playhead", 0.0)) if engine != null else 0.0
	var first_beat := int(floor(playhead / beat_seconds)) - 2
	for beat_index in range(maxi(0, first_beat), first_beat + 16):
		var beat_time := float(beat_index) * beat_seconds
		var delta := beat_time - playhead
		if delta < -0.3 or delta > APPROACH_SECONDS:
			continue
		var y := _hit_y - delta / APPROACH_SECONDS * (_hit_y - _track_rect.position.y - 18.0)
		if y < _track_rect.position.y or y > _track_rect.end.y:
			continue
		var strong := beat_index % bar_beats == 0
		draw_line(Vector2(_track_rect.position.x + 10.0, y), Vector2(_track_rect.end.x - 10.0, y), Color(accent, 0.11 if not strong else 0.18), 1.0 if not strong else 1.6, true)
	draw_line(Vector2(_track_rect.position.x + 9.0, _hit_y), Vector2(_track_rect.end.x - 9.0, _hit_y), Color(accent, 0.60), 3.0, true)
	for index in LANE_COUNT:
		var rect := _lane_rects[index]
		var center := Vector2(rect.position.x + rect.size.x * 0.5, _hit_y)
		var glow := 1.0 if _clock < float(_lane_glow.get(index, -1.0)) else 0.0
		draw_circle(center, 23.0 + glow * 8.0, Color(accent, 0.10 + glow * 0.16))
		draw_arc(center, 17.0, 0.0, TAU, 28, Color(accent, 0.36 + glow * 0.34), 2.0 + glow * 2.0, true)


func _draw_notes() -> void:
	if engine == null or str(engine.state.get("phase", "")) != "playing":
		return
	var playhead := float(engine.state.get("playhead", 0.0))
	for note_value in engine.state.get("notes", []):
		var note: Dictionary = note_value
		var status := str(note.get("status", ""))
		if status in ["hit", "missed"]:
			continue
		var lane := clampi(int(note.get("lane", 0)), 0, LANE_COUNT - 1)
		var lane_rect := _lane_rects[lane]
		var start := engine.note_start_seconds(note)
		var hold := engine.note_hold_seconds(note)
		var start_delta := start - playhead
		var end_delta := start + hold - playhead
		if start_delta > APPROACH_SECONDS + 0.5 or end_delta < -0.4:
			continue
		var head_y := _hit_y - start_delta / APPROACH_SECONDS * (_hit_y - _track_rect.position.y - 22.0)
		var tail_y := _hit_y - end_delta / APPROACH_SECONDS * (_hit_y - _track_rect.position.y - 22.0)
		if hold > 0.0:
			var hold_top := minf(head_y, tail_y)
			var hold_bottom := maxf(head_y, tail_y)
			var body_width := minf(42.0, lane_rect.size.x * 0.34)
			draw_style_box(
				PlaygroundUI.style(Color(accent, 0.26), 14, Color(accent, 0.42), 1),
				Rect2(Vector2(lane_rect.position.x + (lane_rect.size.x - body_width) * 0.5, hold_top), Vector2(body_width, maxf(8.0, hold_bottom - hold_top)))
			)
		var card_width := minf(64.0, lane_rect.size.x * 0.54)
		var head_y_clamped := clampf(head_y, _track_rect.position.y + 9.0, _track_rect.end.y - 22.0)
		var card := Rect2(Vector2(lane_rect.position.x + (lane_rect.size.x - card_width) * 0.5, head_y_clamped - 13.0), Vector2(card_width, 26.0))
		if status == "holding":
			card = Rect2(Vector2(lane_rect.position.x + (lane_rect.size.x - card_width) * 0.5, _hit_y - 16.0), Vector2(card_width, 32.0))
		draw_style_box(
			PlaygroundUI.style(PlaygroundUI.mix(accent, Color.WHITE, 0.18 if hold > 0.0 else 0.06), 11, accent, 2, 3, Color(0, 0, 0, 0.14)),
			card
		)
		draw_circle(card.get_center(), minf(5.0, card.size.y * 0.16), Color(1, 1, 1, 0.88))


func _draw_hit_pads() -> void:
	var pad_height := 74.0
	var pad_y := minf(_track_rect.end.y - 8.0, _hit_y + 38.0)
	for index in LANE_COUNT:
		var lane_rect := _lane_rects[index]
		var pad := Rect2(Vector2(lane_rect.position.x + 12.0, pad_y), Vector2(lane_rect.size.x - 24.0, pad_height))
		var active := _lane_held.has(index)
		var fill := PlaygroundUI.mix(accent, Color.WHITE, 0.84 if not active else 0.46)
		draw_style_box(
			PlaygroundUI.style(fill, 18, PlaygroundUI.mix(accent, Color.WHITE, 0.16 if active else 0.50), 2, 4, Color(0, 0, 0, 0.10)),
			pad
		)
		draw_string(PlaygroundUI.font(), Vector2(pad.position.x + 12.0, pad.position.y + 45.0), str(index + 1), HORIZONTAL_ALIGNMENT_CENTER, pad.size.x - 24.0, 21, PlaygroundUI.INK)


func _draw_judgement_effects() -> void:
	for effect in _judgement_effects:
		var lane := clampi(int(effect.get("lane", 0)), 0, LANE_COUNT - 1)
		if _lane_rects.size() <= lane:
			continue
		var lane_rect := _lane_rects[lane]
		var center := Vector2(lane_rect.get_center().x, _hit_y)
		var ratio := clampf(float(effect.get("age", 0.0)) / maxf(0.04, float(effect.get("life", 0.4))), 0.0, 1.0)
		var tint: Color = effect.get("color", accent)
		draw_arc(center, 18.0 + ratio * 34.0, 0, TAU, 30, Color(tint, (1.0 - ratio) * 0.88), 3.0, true)
		if str(effect.get("judgement", "")) == "spark":
			for index in 8:
				var angle := TAU * float(index) / 8.0 + _clock
				var position := center + Vector2(cos(angle), sin(angle)) * (18.0 + ratio * 36.0)
				draw_circle(position, maxf(1.2, 3.4 * (1.0 - ratio)), Color(tint, 1.0 - ratio))


func _draw_feedback(width: float, height: float) -> void:
	if engine == null:
		return
	var feedback: Dictionary = engine.state.get("feedback", {})
	if feedback.is_empty() and _notice.is_empty():
		return
	var judgement := str(feedback.get("judgement", "")) if not feedback.is_empty() else ""
	var copy: String = {
		"perfect": "刚刚好！",
		"good": "跟上拍子啦",
		"miss": "下一拍再对准",
		"stray": "听一听再拍",
	}.get(judgement, _notice)
	if not _notice.is_empty():
		copy = _notice
	if copy.is_empty():
		return
	var tint: Color = {
		"perfect": Color("#4e8a68"),
		"good": Color("#7b6b38"),
		"miss": Color("#9b5c4d"),
		"stray": Color("#77685c"),
	}.get(judgement, _notice_color)
	var font := PlaygroundUI.font()
	var text_width := font.get_string_size(copy, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	var rect := Rect2(Vector2((width - text_width - 40.0) * 0.5, height - 54.0), Vector2(text_width + 40.0, 36.0))
	draw_style_box(PlaygroundUI.style(PlaygroundUI.mix(tint, Color.WHITE, 0.84), 18, Color(tint, 0.35), 1), rect)
	draw_string(font, rect.position + Vector2(20.0, 24.0), copy, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, tint)


func _draw_countdown(width: float, height: float) -> void:
	if engine == null or str(engine.state.get("phase", "")) != "playing":
		return
	var countdown := float(engine.state.get("countdown", 0.0))
	if countdown <= 0.0:
		return
	var center := Vector2(width * 0.5, height * 0.48)
	draw_circle(center, 82.0, Color(0.96, 0.88, 0.75, 0.92))
	draw_circle(center, 70.0, Color(accent, 0.16))
	var text := "准备"
	var size := 28
	if countdown < 2.0:
		text = "3"
		size = 46
	if countdown < 1.35:
		text = "2"
	if countdown < 0.70:
		text = "1"
	draw_string(PlaygroundUI.font(), center + Vector2(-70.0, 13.0), text, HORIZONTAL_ALIGNMENT_CENTER, 140.0, size, PlaygroundUI.INK)


func _build_chart_stream(chart: Dictionary) -> AudioStreamWAV:
	var bpm := maxf(45.0, float(chart.get("bpm", 90.0)))
	var beats_per_bar := maxi(1, int(chart.get("beatsPerBar", 4)))
	var total_beats := maxf(32.0, float(chart.get("totalBeats", 32.0)))
	var beat_seconds := 60.0 / bpm
	var duration := total_beats * beat_seconds + 2.2
	var frames := maxi(1, int(duration * AUDIO_RATE))
	var samples := PackedFloat32Array()
	samples.resize(frames)
	var song_seed: int = absi(int(chart.get("levelNumber", 1))) * 37 + int(chart.get("songSeed", 0))
	var roots := [130.81, 146.83, 174.61, 196.0, 220.0, 174.61, 146.83, 196.0]
	var bar_count := int(ceil(total_beats / float(beats_per_bar)))
	for bar in bar_count:
		var bar_start := float(bar * beats_per_bar) * beat_seconds
		var root: float = roots[(bar + song_seed) % roots.size()]
		_add_tone(samples, bar_start, minf(bar_seconds(beats_per_bar, beat_seconds), duration - bar_start), root * 0.5, 0.045, 0.55, "pad")
		_add_tone(samples, bar_start, 0.42, root, 0.055, 1.8, "bass")
		for beat_offset in beats_per_bar:
			var beat_index := bar * beats_per_bar + beat_offset
			if float(beat_index) >= total_beats:
				break
			var at := float(beat_index) * beat_seconds
			_add_tone(samples, at, 0.16, 62.0 + float(beat_offset % 2) * 8.0, 0.17, 7.0, "kick")
			_add_tone(samples, at + beat_seconds * 0.5, 0.055, 4200.0, 0.018, 20.0, "tick")
			if beat_offset % 2 == 1:
				_add_tone(samples, at, 0.12, 310.0, 0.052, 8.0, "snare")
	var scale := [261.63, 293.66, 329.63, 392.0, 440.0, 523.25, 587.33]
	for raw in chart.get("notes", []) if chart.get("notes") is Array else []:
		if not raw is Array or raw.size() != 3:
			continue
		var beat := float(raw[0])
		var lane := clampi(int(raw[1]), 0, LANE_COUNT - 1)
		var hold := maxf(0.0, float(raw[2]))
		var at := beat * beat_seconds
		if at < 0.0 or at >= duration:
			continue
		var frequency: float = scale[(lane + int(beat / float(beats_per_bar)) + song_seed) % scale.size()]
		_add_tone(samples, at, 0.24, frequency, 0.09, 4.8, "pluck")
		if hold > 0.0:
			_add_tone(samples, at, minf(hold * beat_seconds, duration - at), frequency * 0.5, 0.032, 1.2, "pad")
	var bytes := PackedByteArray()
	bytes.resize(frames * 2)
	for frame in frames:
		var sample := clampf(samples[frame], -1.0, 1.0)
		var encoded := int(sample * 32767.0)
		bytes[frame * 2] = encoded & 0xff
		bytes[frame * 2 + 1] = (encoded >> 8) & 0xff
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = AUDIO_RATE
	stream.stereo = false
	stream.data = bytes
	stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	return stream


func bar_seconds(beats_per_bar: int, beat_seconds: float) -> float:
	return float(maxi(1, beats_per_bar)) * beat_seconds


func _add_tone(samples: PackedFloat32Array, start_seconds: float, seconds: float, frequency: float, amplitude: float, decay: float, kind: String) -> void:
	if seconds <= 0.0 or amplitude <= 0.0:
		return
	var start := maxi(0, int(start_seconds * AUDIO_RATE))
	var count := mini(samples.size() - start, maxi(1, int(seconds * AUDIO_RATE)))
	if count <= 0:
		return
	var phase := 0.0
	for index in count:
		var time := float(index) / AUDIO_RATE
		var envelope := exp(-time * decay)
		var value := 0.0
		match kind:
			"kick":
				var swept := frequency - clampf(time / maxf(0.001, seconds), 0.0, 1.0) * 24.0
				value = sin(TAU * swept * time) * envelope
			"snare":
				var noise := sin(TAU * 7919.0 * float(start + index)) * sin(TAU * 37.0 * time)
				value = (noise * 0.72 + sin(TAU * frequency * time) * 0.28) * envelope
			"tick":
				value = sin(TAU * frequency * time) * envelope
			"pad":
				value = (sin(TAU * frequency * time) + sin(TAU * frequency * 1.5 * time) * 0.34) * envelope
			"bass":
				value = sin(TAU * frequency * time) * envelope
			"pluck":
				phase = TAU * frequency * time
				value = (sin(phase) + sin(phase * 2.0) * 0.24) * envelope
			_:
				value = sin(TAU * frequency * time) * envelope
		samples[start + index] += value * amplitude
