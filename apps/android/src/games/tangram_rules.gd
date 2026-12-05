class_name TangramRules
extends GameSession

const PIECES := [
	"large_triangle", "large_triangle", "medium_triangle",
	"small_triangle", "small_triangle", "square", "parallelogram",
]
const PIECE_NAMES := {
	"large_triangle": "大三角",
	"medium_triangle": "中三角",
	"small_triangle": "小三角",
	"square": "正方形",
	"parallelogram": "平行四边形",
}
const SNAP_DISTANCE := 0.16
const GEOMETRY_TOLERANCE := 0.052
const POLYGON_COVERAGE := 0.86
const OUTLINE_MARGIN := 0.035
const VALID_ROTATIONS := [0, 1, 2, 3]

var target_pieces: Array = []
var piece_states: Array = []


func create_session(context: Dictionary) -> Dictionary:
	super.create_session(context)
	var level: Dictionary = context.get("level", {}) if context.get("level", {}) is Dictionary else {}
	target_pieces = level.get("targetPieces", []).duplicate(true) if level.get("targetPieces", []) is Array else []
	piece_states = []
	for index in PIECES.size():
		piece_states.append({
			"index": index,
			"kind": PIECES[index],
			"x": -1.0,
			"y": -1.0,
			"rotation": 0,
			"mirror": false,
			"placed": false,
			"slot": -1,
		})
	var hints_max := int(context.get("hintsMax", _tuning_int("hints", 3)))
	state.merge({
		"levelId": int(context.get("levelId", 1)),
		"levelTitle": str(level.get("title", "七巧板")),
		"levelBand": str(level.get("band", "easy")),
		"targetPieces": target_pieces,
		"pieces": piece_states,
		"selected": -1,
		"hints": 0,
		"hintsMax": hints_max,
		"mistakes": 0,
		"hintSlot": -1,
		"stars": 0,
		"winner": 0,
		"reason": "",
		"phase": "playing" if target_pieces.size() == PIECES.size() else "empty",
		"reported": false,
	}, true)
	return state


func restore(value: Dictionary) -> bool:
	if not super.restore(value):
		return false
	if not (str(state.get("phase", "")) in ["playing", "finished", "empty"]):
		return false
	if not state.get("targetPieces") is Array or not state.get("pieces") is Array:
		return false
	var targets: Array = state.targetPieces
	var pieces: Array = state.pieces
	if targets.size() != PIECES.size() or pieces.size() != PIECES.size():
		return false
	for target in targets:
		if not target is Dictionary or not str(target.get("kind", "")) in PIECES:
			return false
		if not _valid_position(target.get("x", -1.0), target.get("y", -1.0)):
			return false
		if not _valid_rotation(target.get("rotation", -1)):
			return false
		if not target.get("mirror", false) is bool:
			return false
	for piece in pieces:
		if not piece is Dictionary or not str(piece.get("kind", "")) in PIECES:
			return false
		if not _valid_position(piece.get("x", -1.0), piece.get("y", -1.0)):
			return false
		if not _valid_rotation(piece.get("rotation", -1)):
			return false
		if not piece.get("mirror", false) is bool:
			return false
		if not _valid_slot(piece.get("slot", -1)):
			return false
		if not piece.get("placed", false) is bool:
			return false
	state.selected = clampi(_integer(state.get("selected", -1)), -1, pieces.size() - 1)
	state.hints = maxi(0, _integer(state.get("hints", 0)))
	state.hintsMax = maxi(0, _integer(state.get("hintsMax", _tuning_int("hints", 3))))
	state.mistakes = maxi(0, _integer(state.get("mistakes", 0)))
	state.hintSlot = clampi(_integer(state.get("hintSlot", -1)), -1, targets.size() - 1)
	state.stars = clampi(_integer(state.get("stars", 0)), 0, 3)
	target_pieces = targets.duplicate(true)
	piece_states = pieces.duplicate(true)
	return true


func _tuning_int(key: String, fallback: int) -> int:
	var level := "normal"
	if not state.is_empty():
		level = str(state.get("difficulty", level))
	return int(GameTuning.value("tangram", level, key, fallback))


func _is_coop() -> bool:
	var players_value: Variant = state.get("players", [])
	return str(state.get("modeId", "classic")) == "classic" and players_value is Array and players_value.size() == 2


func _valid_position(x_value: Variant, y_value: Variant) -> bool:
	return _numeric(x_value) and _numeric(y_value) and float(x_value) >= -0.2 and float(x_value) <= 1.2 and float(y_value) >= -0.2 and float(y_value) <= 1.2


func _valid_rotation(value: Variant) -> bool:
	return _numeric(value) and int(value) in VALID_ROTATIONS and is_equal_approx(float(value), float(int(value)))


func _valid_slot(value: Variant) -> bool:
	return _numeric(value) and int(value) >= -1 and int(value) < PIECES.size() and is_equal_approx(float(value), float(int(value)))


func _numeric(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


func _integer(value: Variant) -> int:
	return int(value) if _numeric(value) else 0


func _piece(index: int) -> Dictionary:
	if index < 0 or index >= piece_states.size() or not piece_states[index] is Dictionary:
		return {}
	return piece_states[index]


func _target(index: int) -> Dictionary:
	if index < 0 or index >= target_pieces.size() or not target_pieces[index] is Dictionary:
		return {}
	return target_pieces[index]


func select_piece(index: int) -> Dictionary:
	if _piece(index).is_empty():
		return {"ok": false, "message": "先点一块七巧板"}
	state.selected = index
	state.hintSlot = -1
	return {"ok": true, "selected": index}


func place_piece(index: int, x: float, y: float) -> Dictionary:
	var piece := _piece(index)
	if piece.is_empty():
		return {"ok": false, "message": "这块七巧板找不到啦"}
	if not _valid_position(x, y):
		return {"ok": false, "message": "放到轮廓里面试试"}
	var old_slot := int(piece.get("slot", -1))
	if old_slot >= 0:
		piece.slot = -1
	if _outside_board(x, y):
		piece.x = float(piece.get("x", -1.0))
		piece.y = float(piece.get("y", -1.0))
		piece.slot = old_slot
		return {"ok": false, "message": "先放回画板里，再慢慢对准轮廓"}
	var slot := _nearest_slot(str(piece.kind), x, y, int(piece.get("rotation", 0)), bool(piece.get("mirror", false)))
	if slot >= 0:
		var target := _target(slot)
		x = float(target.get("x", x))
		y = float(target.get("y", y))
	if _collides_with_placed(index, x, y):
		piece.x = float(piece.get("x", -1.0))
		piece.y = float(piece.get("y", -1.0))
		piece.slot = old_slot
		return {"ok": false, "message": "这里和另一块积木压在一起了，挪开一点点。"}
	piece.placed = true
	piece.x = x
	piece.y = y
	if slot >= 0:
		piece.slot = slot
	else:
		piece.slot = -1
		state.mistakes = int(state.get("mistakes", 0)) + 1
	state.selected = -1
	state.hintSlot = -1
	_check_complete()
	return {
		"ok": true,
		"snapped": slot >= 0,
		"slot": slot,
		"message": "放好啦" if slot >= 0 else "再靠近轮廓一点点",
	}


func rotate_piece(index: int = -1) -> Dictionary:
	var target_index := index if index >= 0 else int(state.get("selected", -1))
	var piece := _piece(target_index)
	if piece.is_empty():
		return {"ok": false, "message": "先选一块七巧板"}
	piece.rotation = (int(piece.get("rotation", 0)) + 1) % 4
	state.selected = target_index
	state.hintSlot = -1
	_check_complete()
	return {"ok": true, "rotation": int(piece.rotation)}


func mirror_piece(index: int = -1) -> Dictionary:
	var target_index := index if index >= 0 else int(state.get("selected", -1))
	var piece := _piece(target_index)
	if piece.is_empty():
		return {"ok": false, "message": "先选平行四边形"}
	if str(piece.kind) != "parallelogram":
		return {"ok": false, "message": "只有平行四边形可以翻转"}
	piece.mirror = not bool(piece.get("mirror", false))
	state.selected = target_index
	state.hintSlot = -1
	_check_complete()
	return {"ok": true, "mirror": bool(piece.mirror)}


func hint() -> Dictionary:
	if int(state.get("hints", 0)) >= int(state.get("hintsMax", 3)):
		return {"ok": false, "message": "这一档难度的提示次数已经用完"}
	var slot := _first_unfilled_slot()
	if slot < 0:
		return {"ok": false, "message": "已经拼好了，不用提示啦"}
	state.hints = int(state.get("hints", 0)) + 1
	state.hintSlot = slot
	var target := _target(slot)
	return {
		"ok": true,
		"slot": slot,
		"x": float(target.get("x", 0.5)),
		"y": float(target.get("y", 0.5)),
		"message": "看，有一块正好放在这里",
	}


func reset_pieces() -> Dictionary:
	for index in piece_states.size():
		var piece: Dictionary = piece_states[index]
		piece.x = -1.0
		piece.y = -1.0
		piece.rotation = 0
		piece.mirror = false
		piece.placed = false
		piece.slot = -1
	state.selected = -1
	state.hintSlot = -1
	state.phase = "playing"
	return {"ok": true}


func stars() -> int:
	var hints := int(state.get("hints", 0))
	var mistakes := int(state.get("mistakes", 0))
	var three_mistakes := _tuning_int("threeStarMistakes", 0)
	var two_mistakes := _tuning_int("twoStarMistakes", 3)
	if hints == 0 and mistakes <= three_mistakes:
		return 3
	if hints <= 1 and mistakes <= two_mistakes:
		return 2
	return 1


func _nearest_slot(kind: String, x: float, y: float, rotation: int, mirror: bool) -> int:
	var used := {}
	for piece in piece_states:
		var slot := int(piece.get("slot", -1))
		if slot >= 0:
			used[slot] = true
	var best := -1
	var best_distance := SNAP_DISTANCE
	for index in target_pieces.size():
		if used.has(index):
			continue
		var target: Dictionary = target_pieces[index]
		if str(target.get("kind", "")) != kind:
			continue
		if int(target.get("rotation", 0)) != rotation or bool(target.get("mirror", false)) != mirror:
			continue
		var distance := Vector2(x - float(target.get("x", 0.0)), y - float(target.get("y", 0.0))).length()
		if distance <= best_distance and distance <= GEOMETRY_TOLERANCE:
			best = index
			best_distance = distance
	return best


func _outside_board(x: float, y: float) -> bool:
	return x < -OUTLINE_MARGIN or x > 1.0 + OUTLINE_MARGIN or y < -OUTLINE_MARGIN or y > 1.0 + OUTLINE_MARGIN


func _first_unfilled_slot() -> int:
	for index in target_pieces.size():
		var target: Dictionary = target_pieces[index]
		var piece := _piece_for_slot(index)
		if piece.is_empty():
			return index
		if int(piece.get("rotation", 0)) != int(target.get("rotation", 0)) or bool(piece.get("mirror", false)) != bool(target.get("mirror", false)):
			return index
	return -1


func _piece_for_slot(slot: int) -> Dictionary:
	for piece in piece_states:
		if int(piece.get("slot", -1)) == slot:
			return piece
	return {}


func _check_complete() -> void:
	if str(state.get("phase", "")) != "playing":
		return
	var used_pieces := {}
	for target_value in target_pieces:
		if not target_value is Dictionary:
			return
		var target: Dictionary = target_value
		var matched := -1
		var best_distance := GEOMETRY_TOLERANCE
		for index in piece_states.size():
			if used_pieces.has(index):
				continue
			var piece: Dictionary = piece_states[index]
			if not bool(piece.get("placed", false)) or str(piece.get("kind", "")) != str(target.get("kind", "")):
				continue
			if int(piece.get("rotation", 0)) != int(target.get("rotation", 0)):
				continue
			if bool(piece.get("mirror", false)) != bool(target.get("mirror", false)):
				continue
			var distance := Vector2(
				float(piece.get("x", -2.0)) - float(target.get("x", 0.0)),
				float(piece.get("y", -2.0)) - float(target.get("y", 0.0))
			).length()
			if distance <= best_distance:
				best_distance = distance
				matched = index
		if matched < 0 or not _piece_matches_target(matched, target):
			return
		used_pieces[matched] = true
		var matched_piece: Dictionary = piece_states[matched]
		matched_piece.slot = target_pieces.find(target)
	state.phase = "finished"
	state.winner = 0
	state.reason = "七块拼好啦！"
	state.stars = stars()
	state.hintSlot = -1


func _piece_matches_target(index: int, target: Dictionary) -> bool:
	var piece := _piece(index)
	if piece.is_empty():
		return false
	var first := _piece_polygon(str(piece.get("kind", "")), float(piece.get("x", 0.0)), float(piece.get("y", 0.0)), int(piece.get("rotation", 0)), bool(piece.get("mirror", false)))
	var second := _piece_polygon(str(target.get("kind", "")), float(target.get("x", 0.0)), float(target.get("y", 0.0)), int(target.get("rotation", 0)), bool(target.get("mirror", false)))
	return _polygon_overlap_ratio(first, second) >= POLYGON_COVERAGE


func _collides_with_placed(index: int, x: float, y: float) -> bool:
	for other_index in piece_states.size():
		if other_index == index:
			continue
		var other: Dictionary = piece_states[other_index]
		if not bool(other.get("placed", false)):
			continue
		var distance := Vector2(x - float(other.get("x", -2.0)), y - float(other.get("y", -2.0))).length()
		if distance < 0.022:
			return true
	return false


func _piece_polygon(kind: String, x: float, y: float, rotation: int, mirror: bool) -> Array:
	var points: Array = []
	for point in _shape(kind):
		var transformed := Vector2(point)
		if mirror:
			transformed.x = -transformed.x
		transformed = transformed.rotated(float(rotation) * PI * 0.5)
		points.append(Vector2(x, y) + transformed)
	return points


func _polygon_overlap_ratio(first: Array, second: Array) -> float:
	var first_area := absf(_signed_area(first))
	if first_area <= 0.000001:
		return 0.0
	var inside := 0.0
	for point in first:
		if _point_in_polygon(Vector2(point), second):
			inside += 1.0
	var ratio := inside / float(first.size())
	for point in second:
		if _point_in_polygon(Vector2(point), first):
			ratio = maxf(ratio, _polygon_intersection_area(first, second) / first_area)
			break
	return ratio


func _signed_area(points: Array) -> float:
	if points.size() < 3:
		return 0.0
	var total := 0.0
	for index in points.size():
		var first := Vector2(points[index])
		var second := Vector2(points[(index + 1) % points.size()])
		total += first.x * second.y - second.x * first.y
	return total * 0.5


func _point_in_polygon(point: Vector2, polygon: Array) -> bool:
	var inside := false
	var previous := Vector2(polygon[0])
	for index in range(1, polygon.size() + 1):
		var current := Vector2(polygon[index % polygon.size()])
		if ((current.y > point.y) != (previous.y > point.y)) and point.x < (previous.x - current.x) * (point.y - current.y) / (previous.y - current.y) + current.x:
			inside = not inside
		previous = current
	return inside


func _polygon_intersection_area(first: Array, second: Array) -> float:
	var clipped := second.duplicate()
	for index in first.size():
		var edge_start := Vector2(first[index])
		var edge_end := Vector2(first[(index + 1) % first.size()])
		clipped = _clip_polygon(clipped, edge_start, edge_end)
		if clipped.is_empty():
			return 0.0
	return absf(_signed_area(clipped))


func _clip_polygon(polygon: Array, edge_start: Vector2, edge_end: Vector2) -> Array:
	var output: Array = []
	var normal := (edge_end - edge_start).orthogonal()
	for index in polygon.size():
		var current := Vector2(polygon[index])
		var next := Vector2(polygon[(index + 1) % polygon.size()])
		var current_inside := (current - edge_start).dot(normal) <= 0.0
		var next_inside := (next - edge_start).dot(normal) <= 0.0
		if current_inside:
			output.append(current)
		if current_inside != next_inside:
			var direction := next - current
			var denominator := direction.dot(normal)
			if absf(denominator) > 0.000001:
				var factor := (edge_start - current).dot(normal) / denominator
				output.append(current + direction * factor)
	return output


func _shape(kind: String) -> Array:
	match kind:
		"large_triangle":
			return [Vector2(-0.20, 0.12), Vector2(0.20, 0.12), Vector2(0.0, -0.30)]
		"medium_triangle":
			return [Vector2(-0.15, 0.09), Vector2(0.15, 0.09), Vector2(0.0, -0.22)]
		"small_triangle":
			return [Vector2(-0.11, 0.07), Vector2(0.11, 0.07), Vector2(0.0, -0.16)]
		"square":
			return [Vector2(-0.12, -0.12), Vector2(0.12, -0.12), Vector2(0.12, 0.12), Vector2(-0.12, 0.12)]
		"parallelogram":
			return [Vector2(-0.17, 0.08), Vector2(0.03, 0.08), Vector2(0.17, -0.08), Vector2(-0.03, -0.08)]
	return [Vector2(-0.12, -0.12), Vector2(0.12, -0.12), Vector2(0.12, 0.12), Vector2(-0.12, 0.12)]


func handle_input(action: Dictionary) -> Dictionary:
	var kind := str(action.get("type", ""))
	if kind == "select":
		return select_piece(int(action.get("index", -1)))
	if kind == "place":
		return place_piece(int(action.get("index", -1)), float(action.get("x", -1.0)), float(action.get("y", -1.0)))
	if kind == "rotate":
		return rotate_piece(int(action.get("index", -1)))
	if kind == "mirror":
		return mirror_piece(int(action.get("index", -1)))
	if kind == "hint":
		return hint()
	if kind == "reset":
		return reset_pieces()
	return {"ok": false}
