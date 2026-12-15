# The island's top-down picture for the maps, drawn once per match like the live renderer's
# renderOverview (rendering/renderer.ts): an orthographic camera 200 above the middle, looking
# straight down with north (-z) up, landingMapExtent() (island radius + 14) to each edge, no fog,
# only the island (actors, loot, storm and effects are left out through a render layer).
class_name IslandOverview
extends Node

## renderer.ts renderOverview(1600), drawn as 2 x 2 tiles a little larger and shrunk: smooth edges without
## the memory of a multisampled 1600 px target at the start of a match.
const SIZE := 1600
const TILES := 2
const TILE := 1024
const LAYER := 1 << 19

signal captured

## The picture shrunk to ~1.7 m a cell: the ground's colour round a spot (display_blend.gdshaderinc).
var ground: Image

var texture: Texture2D
var extent := 214.0
var sea := Color("5fb2cc")

## The last picture taken, for the next match on the same island in the same quality: it looks the same every time, and
## taking it stops an iPhone 15 five times for 45 to 115 ms (live takes it anew; its island is built anew too).
static var _last := {}

func capture(island: Node3D, island_extent: float, env: Environment, sun: DirectionalLight3D = null, key := "") -> void:
	extent = island_extent
	if key != "" and _last.get("key") == key:
		texture = _last.texture
		ground = _last.ground
		sea = _last.sea
		# (Whoever waits for it starts to after this call.)
		captured.emit.call_deferred()
		return
	_add_layer(island)
	var vp := SubViewport.new()
	vp.size = Vector2i(TILE, TILE)
	# (Drawn as the match is: without its 4x smoothing Godot built each of the island's pipelines a second time, at once.)
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = extent * 2.0 / TILES
	cam.near = 1.0
	cam.far = 400.0
	cam.rotation = Vector3(-PI / 2.0, 0, 0)
	cam.cull_mask = LAYER
	vp.add_child(cam)
	add_child(vp)
	cam.current = true
	# Lights are culled by the camera's layers too: the sun must be on the overview's layer (without
	# it the picture was lit by the sky alone, measured 40% darker than the live one).
	# The live overview fits the sun's shadows to the whole island once: for these frames the
	# shadow reaches the whole island seen from 200 up.
	# (And no glints: seen straight down the sea sparkled in the corners.)
	var had_distance := sun.directional_shadow_max_distance if sun else 0.0
	var had_glint := sun.light_specular if sun else 0.0
	if sun:
		sun.light_specular = 0.0
		sun.layers |= LAYER
		sun.directional_shadow_max_distance = 200.0 + extent * 1.5
	# No fog in the picture (the live overview turns it off): the world's fog is off for those few
	# frames (the play view, close to the ground, has none at that distance anyway).
	var had_fog := env.fog_enabled if env else false
	if env:
		env.fog_enabled = false
	var image := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGB8)
	var whole := true
	var side := SIZE / TILES
	if DisplayServer.get_name() == "headless":
		# (Nothing is drawn there, and no frame_post_draw comes: the map stays plain, the checks get past it.)
		await get_tree().process_frame
		whole = false
	for i in TILES * TILES if whole else 0:
		var tile := Vector2i(i % TILES, i / TILES)
		var mid := (Vector2(tile) + Vector2(0.5, 0.5)) * (extent * 2.0 / TILES) - Vector2(extent, extent)
		cam.position = Vector3(mid.x, 200, mid.y)
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		var part := vp.get_texture().get_image()
		if part == null or part.is_empty():
			whole = false
			break
		part.convert(Image.FORMAT_RGB8)
		part.resize(side, side, Image.INTERPOLATE_CUBIC)
		image.blit_rect(part, Rect2i(0, 0, side, side), tile * side)
	if env:
		env.fog_enabled = had_fog
	if sun:
		sun.directional_shadow_max_distance = had_distance
		sun.light_specular = had_glint
	vp.queue_free()
	sea = image.get_pixel(4, 4)
	ground = image.duplicate()
	ground.resize(256, 256, Image.INTERPOLATE_BILINEAR)
	for arg in DevArgs.list():
		if arg.begins_with("--dump-overview="):
			image.save_png(arg.substr(16))
	image.generate_mipmaps()
	texture = ImageTexture.create_from_image(image)
	if whole and key != "":
		_last = {"key": key, "texture": texture, "ground": ground, "sea": sea}
	captured.emit()

## The ground's colour as the picture shows it (a morning's light) at a world spot.
func ground_at(x: float, z: float) -> Color:
	if ground == null:
		return Color(0.72, 0.68, 0.55)
	var at := (Vector2(x, z) / (extent * 2.0) + Vector2(0.5, 0.5)) * ground.get_width()
	return ground.get_pixelv(Vector2i(at.clampf(0.0, ground.get_width() - 1.0)))

static func _add_layer(node: Node) -> void:
	if node is VisualInstance3D:
		(node as VisualInstance3D).layers |= LAYER
	for child in node.get_children():
		_add_layer(child)
