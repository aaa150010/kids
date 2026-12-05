class_name ArcadeArt
extends RefCounted

const ROOT := "res://assets/arcade/"
const INK := Color("#101820")
const FOREGROUND := Color("#f2f4ef")
const MUTED := Color("#b9c7cc")


static func has_stage(game_id: String) -> bool:
	return ResourceLoader.exists(ROOT + game_id + "/stage.webp")


static func stage_texture(game_id: String) -> Texture2D:
	var path := ROOT + game_id + "/stage.webp"
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


static func layer_texture(game_id: String, layer: String) -> Texture2D:
	if layer not in ["background", "midground", "foreground"]:
		return null
	for extension in ["webp", "png"]:
		var path := "%s%s/%s.%s" % [ROOT, game_id, layer, extension]
		if ResourceLoader.exists(path):
			return load(path) as Texture2D
	return null


static func character_assets(character_id: String, root: String) -> Dictionary:
	var paths: Dictionary = {}
	for pose in ["idle", "move", "action", "hit", "success", "fail"]:
		for extension in ["webp", "png"]:
			var path := "%s/%s-%s.%s" % [root, character_id, pose, extension]
			if ResourceLoader.exists(path):
				paths[pose] = path
				break
	for extension in ["webp", "png"]:
		var path := "%s/%s.%s" % [root, character_id, extension]
		if ResourceLoader.exists(path):
			paths["idle"] = path
			break
	return paths


static func surface(accent: Color, amount: float = 0.15) -> Color:
	return INK.lerp(accent, amount)


static func highlight(accent: Color) -> Color:
	return accent.lerp(FOREGROUND, 0.62)


static func draw_backdrop(canvas: CanvasItem, game_id: String, bounds: Rect2, shade: float = 0.12, focus := Vector2(0.5, 0.5)) -> bool:
	var texture := _texture(canvas, game_id, "stage")
	if texture == null or not bounds.has_area():
		return false
	var image_size := texture.get_size()
	var scale_factor := maxf(bounds.size.x / image_size.x, bounds.size.y / image_size.y)
	var source_size := image_size.min(bounds.size / scale_factor)
	var source := Rect2((image_size - source_size) * focus.clamp(Vector2.ZERO, Vector2.ONE), source_size)
	canvas.draw_texture_rect_region(texture, bounds, source)
	if shade > 0.0:
		canvas.draw_rect(bounds, Color(INK, shade))
	return true


static func draw_prop(canvas: CanvasItem, game_id: String, name: String, bounds: Rect2, tint: Color = Color.WHITE, flipped := false, rotation := 0.0, anchor := Vector2(0.5, 0.5)) -> bool:
	var texture := _texture(canvas, game_id, name)
	if texture == null or not bounds.has_area():
		return false
	var image_size := texture.get_size()
	var fit := minf(bounds.size.x / image_size.x, bounds.size.y / image_size.y)
	var sprite_size := image_size * fit
	var origin := bounds.get_center()
	var destination := Rect2(-sprite_size * anchor, sprite_size)
	var scale_sign := -1.0 if flipped else 1.0
	canvas.draw_set_transform(origin, rotation, Vector2(scale_sign, 1))
	canvas.draw_texture_rect(texture, destination, false, tint)
	canvas.draw_set_transform(Vector2.ZERO)
	return true


static func character(character_id: String, root: String, accent: Color = Color("#2878c8")) -> CharacterActor:
	var actor := CharacterActor.new()
	actor.configure(character_id, root, accent)
	return actor


static func _texture(canvas: CanvasItem, game_id: String, name: String) -> Texture2D:
	var cache: Dictionary = canvas.get_meta(&"arcade_textures", {})
	var cache_key := game_id + ":" + name
	if not cache.has(cache_key):
		var path := ROOT + game_id + "/" + name + ".webp"
		cache[cache_key] = load(path) if ResourceLoader.exists(path) else null
		canvas.set_meta(&"arcade_textures", cache)
	return cache[cache_key] as Texture2D
