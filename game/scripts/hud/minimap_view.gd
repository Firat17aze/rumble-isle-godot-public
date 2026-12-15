# The island's maps in a match (ui/hud/minimap.ts): the HUD's round one, following you with
# LOCAL_VIEW_RADIUS world units to its edge (the whole island while you are still in the air, zooming
# in as you land), and the full map's (map_window.gd, `follow` off: the whole island in a square). On
# the island's overview picture: the weather's area and strikes, supply crates, the storm, the next
# safe zone, a dashed run line to it while you are outside, teammates, map marks and your arrow.
# The HUD's: CSS 96 px circle, 2 px ink border, the map 92 px inside it.
class_name MinimapView
extends Control

const LOCAL_VIEW_RADIUS := 70.0
const LANDING_ZOOM_RATE := 4.0
const INK := Color("0f2140")
const MARKER_INK := Color("1b2433")

## Set before it joins the tree.
var follow := true
## The mark pins against the other markers (the full map's are bigger).
var pin_scale := 1.0
## The square map's corner, CSS px.
var corner := 13.0

var overview: IslandOverview
var player := Vector2.ZERO
var facing := Vector2(1, 0)
var alive := true
var airborne := false
var storm_center := Vector2.ZERO
var storm_radius := 300.0
var target_center := Vector2.ZERO
var target_radius := 0.0
var show_target := false
## Duo / Squad teammates still in: {pos: Vector2, downed: bool, target: Vector2 (in the air) or null}.
var mates: Array = []
var team_color := Color("2185D0")
## From the HUD model (tools/sim/marks.ts): marks, mapCrates, hazard.
var model := {}
## The match's mapCells ({cell, radius, side, biomes, cells}): which climate is where.
var cells := {}:
	set(v):
		cells = v
		_regions.clear()
var pressed := false

## Screen pixels per CSS px (the HUD's ui_scale): what is drawn on the maps is drawn at that size, so it stays sharp.
var dpr := 1.0:
	set(v):
		dpr = v
		if _overlay:
			_fit()

## What is shown: the world spot in the middle and the world units to the edge.
var view_center := Vector2.ZERO
var view_radius := LOCAL_VIEW_RADIUS

var _span := -1.0
var _time := 0.0
var _ground: ColorRect
var _under: Control
var _storm: ColorRect
var _overlay: Control
var _regions := {}   # biome -> {mask: Texture2D, middle: Vector2}
var _symbols := {}

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ground = _rect("res://shaders/minimap.gdshader")
	_under = _layer(_draw_under)
	_storm = _rect("res://shaders/minimap_storm.gdshader")
	_overlay = _layer(_draw_overlay)
	for kind in ["sandstorm", "blizzard", "lightning", "ashfall"]:
		_symbols[kind] = load("res://ui/hud/map-%s.png" % kind)
	resized.connect(_fit)
	_fit()

func _rect(shader: String) -> ColorRect:
	var r := ColorRect.new()
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = load(shader)
	m.set_shader_parameter("round_map", follow)
	r.material = m
	add_child(r)
	return r

func _layer(draw: Callable) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.clip_contents = not follow
	c.draw.connect(draw)
	add_child(c)
	return c

func _inset() -> float:
	return 2.0 if follow else 0.0

func _fit() -> void:
	var inset := _inset()
	for r in [_ground, _storm]:
		r.position = Vector2(inset, inset)
		r.size = size - Vector2(inset, inset) * 2.0
		r.material.set_shader_parameter("corner", corner / maxf(1.0, r.size.x / 2.0))
	for c in [_under, _overlay]:
		c.position = Vector2.ZERO
		c.scale = Vector2.ONE / dpr
		c.size = size * dpr

## The whole island in view: its radius plus the beach.
func _island_radius() -> float:
	return float(cells.get("radius", 200.0)) + 5.0

## A new match: the zoom starts where it should be (reset).
func reset() -> void:
	_span = -1.0

## The map's width, CSS px.
func _map_css() -> float:
	return size.x - _inset() * 2.0

## Screen px per minimap.ts px() unit (markerUnit: min(css, 130) / 125).
func _u(units: float) -> float:
	return units * dpr * minf(_map_css(), 130.0) / 125.0

## The middle of the map and the width of it, screen px.
func _c() -> Vector2:
	return size / 2.0 * dpr

func _wide() -> float:
	return _map_css() * dpr

func _to_map(w: Vector2) -> Vector2:
	return _c() + (w - view_center) * (_wide() / (2.0 * view_radius))

## pointAt: the world spot under a point of this map (its own CSS px), and the world units a px spans.
func point_at(p: Vector2) -> Dictionary:
	var per_px := view_radius * 2.0 / _map_css()
	return {"point": view_center + (p - size / 2.0) * per_px, "per_px": per_px}

func refresh(delta := 0.0) -> void:
	_time += delta
	if follow:
		var wide := _island_radius()
		var goal := wide if airborne else LOCAL_VIEW_RADIUS
		if _span < 0.0:
			_span = goal
		elif _span != goal:
			_span += (goal - _span) * (1.0 - exp(-LANDING_ZOOM_RATE * minf(delta, 0.25)))
			if absf(_span - goal) < 0.3:
				_span = goal
		# Zoomed out the island sits in the middle; zoomed in, you do.
		view_center = player * ((wide - _span) / (wide - LOCAL_VIEW_RADIUS))
		view_radius = _span
	else:
		view_center = Vector2.ZERO
		view_radius = _island_radius()
	var g := _ground.material as ShaderMaterial
	if overview and overview.texture:
		g.set_shader_parameter("ground", overview.texture)
		g.set_shader_parameter("has_ground", true)
		g.set_shader_parameter("extent", overview.extent)
		g.set_shader_parameter("sea", overview.sea)
	g.set_shader_parameter("view_center", view_center)
	g.set_shader_parameter("view_radius", view_radius)
	var hazard: Variant = model.get("hazard")
	var tint := 0.0
	if hazard != null:
		var region := _region(str(hazard.biome))
		if not region.is_empty():
			tint = 0.35 + (0.5 + 0.5 * sin(_time * 5.0)) * 0.35 if bool(hazard.warning) else 0.45
			var c := Color(str(hazard.color))
			g.set_shader_parameter("region", region.mask)
			g.set_shader_parameter("region_color", Vector3(c.r, c.g, c.b))
			g.set_shader_parameter("region_half", float(cells.radius))
			g.set_shader_parameter("region_span", float(cells.side) * float(cells.cell))
	g.set_shader_parameter("region_alpha", tint)
	var s := _storm.material as ShaderMaterial
	s.set_shader_parameter("view_center", view_center)
	s.set_shader_parameter("view_radius", view_radius)
	s.set_shader_parameter("storm_center", storm_center)
	s.set_shader_parameter("storm_radius", storm_radius)
	s.set_shader_parameter("target_center", target_center)
	s.set_shader_parameter("target_radius", target_radius)
	s.set_shader_parameter("show_target", show_target)
	s.set_shader_parameter("line_world", _u(2.0) * 2.0 * view_radius / _wide())
	queue_redraw()
	_under.queue_redraw()
	_overlay.queue_redraw()

## minimap.ts regionLayer: a biome's cells and the middle of them.
func _region(biome: String) -> Dictionary:
	if _regions.has(biome):
		return _regions[biome]
	var out := {}
	var index: int = (cells.get("biomes", []) as Array).find(biome)
	if index >= 0:
		var side := int(cells.side)
		var text: String = cells.cells
		var bytes := PackedByteArray()
		bytes.resize(side * side)
		var want := 97 + index
		var sum := Vector2.ZERO
		var n := 0
		for i in side * side:
			if text.unicode_at(i) != want:
				continue
			bytes[i] = 255
			sum += Vector2(i % side, i / side)
			n += 1
		if n > 0:
			var half := float(cells.cell) / 2.0
			out = {
				"mask": ImageTexture.create_from_image(Image.create_from_data(side, side, false, Image.FORMAT_R8, bytes)),
				"middle": sum / n * float(cells.cell) + Vector2(half, half) - Vector2.ONE * float(cells.radius),
			}
	_regions[biome] = out
	return out

func _draw() -> void:
	if follow:
		draw_circle(size / 2.0, size.x / 2.0 - 1.0, INK)

## Inside the round map by `room` px (the square one clips for itself).
func _inside(at: Vector2, room: float) -> bool:
	return not follow or at.distance_to(_c()) < _wide() / 2.0 - room

## Under the storm: the weather's symbol and strikes (drawHazard), the crates (drawSupplyDrops).
func _draw_under() -> void:
	var hazard: Variant = model.get("hazard")
	if hazard != null:
		var region := _region(str(hazard.biome))
		var symbol: Texture2D = _symbols.get(str(hazard.kind))
		if not region.is_empty() and symbol:
			# (The picture: 28 px() units round the symbol's middle.)
			var at := _to_map(region.middle)
			if _inside(at, _u(6.0)):
				var r := Vector2.ONE * _u(28.0)
				_under.draw_texture_rect(symbol, Rect2(at - r / 2.0, r), false)
		var k := _wide() / (2.0 * view_radius)
		for strike in hazard.strikes:
			var at := _to_map(Vector2(strike[0], strike[1]))
			if _inside(at, 0.0):
				_under.draw_arc(at, float(hazard.radius) * k, 0, TAU, 32, Color("ffa040") if str(hazard.kind) == "ashfall" else Color("fff6a3"), _u(1.5), true)
	for crate in model.get("mapCrates", []):
		var at := _to_map(Vector2(crate[0], crate[1]))
		if not _inside(at, 0.0):
			continue
		var half := _u(6.0)
		var edge := _u(2.5) / 2.0
		_under.draw_rect(Rect2(at - Vector2.ONE * (half + edge), Vector2.ONE * 2.0 * (half + edge)), INK)
		_under.draw_rect(Rect2(at - Vector2.ONE * (half - edge), Vector2.ONE * 2.0 * (half - edge)), Color("ff4d3d"))
		_under.draw_line(at - Vector2(half, 0), at + Vector2(half, 0), Color.WHITE, _u(1.6))
		_under.draw_line(at - Vector2(0, half), at + Vector2(0, half), Color.WHITE, _u(1.6))

func _draw_overlay() -> void:
	var c := _c()
	if alive:
		# Run line: from you to the nearest edge of the next safe zone, while outside it.
		var zone_c := target_center if show_target else storm_center
		var zone_r := target_radius if show_target else storm_radius
		var away := player - zone_c
		var dist := away.length()
		if dist > zone_r and dist > 0.001:
			_dashed(_to_map(player), _to_map(zone_c + away / dist * zone_r), _u(4.0), _u(3.0), _u(1.6), Color.WHITE)
	_draw_mates()
	for mark in model.get("marks", []):
		_draw_mark(mark)
	if alive:
		# drawPlayerArrow
		var length := _u(10.0)
		var pts := PackedVector2Array([Vector2(length * 0.75, 0), Vector2(-length * 0.5, length * 0.55), Vector2(-length * 0.2, 0), Vector2(-length * 0.5, -length * 0.55)])
		pts = Transform2D(atan2(facing.y, facing.x), _to_map(player)) * pts
		var closed := pts.duplicate()
		closed.append(pts[0])
		_overlay.draw_polyline(closed, INK, length * 0.28, true)
		for p in pts:
			_overlay.draw_circle(p, length * 0.14, INK, true, -1.0, true)
		_overlay.draw_colored_polygon(pts, Color.WHITE)
		_overlay.draw_polyline(closed, Color.WHITE, 1.0, true)
	if follow:
		# The 2 px ink border (white while pressed: it opens the full map).
		_overlay.draw_arc(c, (size.x / 2.0 - 1.0) * dpr, 0, TAU, 128, Color.WHITE if pressed else INK, 2.0 * dpr, true)

## drawMarkPin: a pin standing on its spot, in the owner's colour with a white ring and an ink edge; a
## white dot in yours, the owner's initial in a teammate's. It drops in with a ring spreading from its
## foot; on the round map one further away rides the rim, smaller.
func _draw_mark(mark: Dictionary) -> void:
	var k := float(mark.scale) * pin_scale
	if k <= 0.01:
		return
	var at := _to_map(Vector2(mark.x, mark.z))
	var s := k
	if follow:
		var off := at - _c()
		var limit := _wide() / 2.0 - _u(11.0)
		if off.length() > limit:
			at = _c() + off.normalized() * limit
			s *= 0.8
	var color := Color(str(mark.color))
	var appear := float(mark.appear)
	if appear < 1.0 and not bool(mark.gone):
		_overlay.draw_arc(at, _u(3.0 + 11.0 * appear) * pin_scale, 0, TAU, 32, Color(color, (1.0 - appear) * 0.9), _u(1.6), true)
	var head := _u(6.2) * s
	var middle := at - Vector2(0, _u(9.5) * s)
	_overlay.draw_circle(at, _u(1.6) * s, MARKER_INK, true, -1.0, true)
	for layer in [[_u(1.5) * s, MARKER_INK], [0.0, Color.WHITE], [-_u(1.6) * s, color]]:
		pin(_overlay, at + Vector2(0, float(layer[0]) * 1.6), middle, head + float(layer[0]), layer[1])
	var initial := str(mark.initial)
	if bool(mark.own) or initial == "":
		_overlay.draw_circle(middle, head * 0.32, Color.WHITE, true, -1.0, true)
	else:
		label(_overlay, initial, Rect2(middle - Vector2(60, 30 - head * 0.06), Vector2(120, 60)), head * 1.15, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)

## pinPath: a circle round `middle` running down to a point at `tip` (its sides touch the circle).
static func pin(ci: CanvasItem, tip: Vector2, middle: Vector2, radius: float, color: Color) -> void:
	var reach := maxf(radius + 0.001, tip.y - middle.y)
	var spread := asin(minf(1.0, radius / reach))
	var pts := PackedVector2Array([tip])
	for i in 29:
		var a := lerpf(PI - spread, TAU + spread, i / 28.0)
		pts.append(middle + Vector2(cos(a), sin(a)) * radius)
	ci.draw_colored_polygon(pts, color)
	pts.append(tip)
	ci.draw_polyline(pts, color, 0.6, true)

## Words at the screen's real pixel size (the HUD is drawn scaled up).
static func label(ci: CanvasItem, text: String, box: Rect2, px: float, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var font: Font = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	var k := ci.get_viewport().get_screen_transform().get_scale().x * (ci as CanvasItem).get_global_transform().get_scale().x
	var fs := maxi(1, int(round(px * k)))
	var up := font.get_ascent(fs)
	var base := Vector2(box.position.x * k, box.position.y * k + (box.size.y * k - up - font.get_descent(fs)) / 2.0 + up)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE / k)
	ci.draw_string(font, base, text, align, box.size.x * k, fs, color)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

static func label_width(text: String, px: float) -> float:
	var font: Font = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(round(px * 4.0))).x / 4.0

## minimap.ts drawRoyaleTeammates: a big dot in the team's colour (orange while down) with a white
## ring and an ink edge; in the air, a dashed line to where they will land, ending in a ring; a
## teammate past the round map's edge sits on its rim, a size smaller.
func _draw_mates() -> void:
	var c := _c()
	var rim := _wide() / 2.0
	for m in mates:
		var at := _to_map(m.pos)
		if m.target != null:
			var land := _to_map(m.target)
			_dashed(at, land, _u(3.0), _u(2.5), _u(1.6), team_color)
			if _inside(land, 0.0):
				_overlay.draw_arc(land, _u(3.5), 0, TAU, 24, MARKER_INK, _u(1.8), true)
				_overlay.draw_arc(land, _u(3.5), 0, TAU, 24, team_color, _u(1.0), true)
		var radius := _u(6.0 if m.downed else 5.5)
		var limit := rim - _u(6.0)
		var off := at - c
		if follow and off.length() > limit:
			at = c + off / off.length() * limit
			radius = _u(4.5)
		_overlay.draw_circle(at, radius + _u(1.4), MARKER_INK, true, -1.0, true)
		_overlay.draw_circle(at, radius, Color.WHITE, true, -1.0, true)
		_overlay.draw_circle(at, radius - _u(1.6), Color("d88924") if m.downed else team_color, true, -1.0, true)

func _dashed(from: Vector2, to: Vector2, dash: float, gap: float, width: float, color: Color) -> void:
	var total := from.distance_to(to)
	if total <= 0.0:
		return
	var dir := (to - from) / total
	var t := 0.0
	while t < total:
		var a := from + dir * t
		var b := from + dir * minf(t + dash, total)
		if _inside(a, 0.0) or _inside(b, 0.0):
			_overlay.draw_line(a, b, color, width, true)
		t += dash + gap
