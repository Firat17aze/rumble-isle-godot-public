# The rank-up moment over the results (live ui/components/rankedResult.ts promotionCeremony): the shoulder
# board changes piece by piece under the rank's name. What changes comes from tools/sim/ranked.ts promo();
# the whole run is laid on one clock when it opens, so a tap can jump to its end. The next tap goes on.
class_name RankPromo
extends UiScreen

signal sound(name: String, amount: float)
signal closed

const SHINE := preload("res://shaders/rank_shine.gdshader")
const SHINE_MS := 520.0
const OUT := [0.22, 1.0, 0.36, 1.0]
const SLAM := [0.5, 0.0, 0.75, 0.3]

var data := {}
var _bold: FontFile
var _t := 0.0
var _still := false
var _ready_at := -1.0     # when the run was over (or skipped to its end)
var _leaving := -1.0
var _skipping := false    # the finger that skipped is still down
var _cues := []
var _cue := 0
# The run's times (ms).
var _tremble := 560.0
var _go := 980.0
var _dock_out := -1.0
var _turn := -1.0
var _pieces := []         # {layer, kind, at, ms, across, center}
var _diamond := -1.0
var _flip := 0.0
var _stamp := 0.0
var _end := 0.0
var _rings := []          # [at, centre (share of the stage), scale]
var _shakes := []
var _shines := []         # [at, layer]
var _shine_nodes: Array[Control] = []

static var _tex := {}

func show_change(promo: Dictionary) -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	data = promo
	_still = bool(GameSettings.get_value("reducedMotion"))
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	if _still:
		_ready_at = 0.0
	else:
		_plan()
		for i in 3:
			var node := Control.new()
			node.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var mat := ShaderMaterial.new()
			mat.shader = SHINE
			node.material = mat
			node.draw.connect(_draw_shine.bind(i))
			node.hide()
			add_child(node)
			_shine_nodes.append(node)
	queue_redraw()

func _plan() -> void:
	var at := _go
	_cues.append([320.0, "tension", 0.6])
	if not (data.gone as Array).is_empty():
		_cues.append([at, "remove", 0.6])
		at += 220.0
	if data.dockGoes:
		_dock_out = at
		at += 200.0
	if data.turned:
		_turn = at
		at += 230.0
		_cues.append([at, "top" if data.kind == "top" else "board", 0.8])
		_rings.append([at, Vector2(50, 50), 1.0])
		at += 420.0
	for p in data.added:
		var piece := {"layer": str(p.layer), "kind": str(p.kind), "at": at, "across": bool(p.across), "center": Vector2(float(p.at[0]), float(p.at[1]))}
		match str(p.kind):
			"star":
				_cues.append([at + 230.0, "star", 0.8])
				_rings.append([at + 230.0, piece.center, 0.42])
				_shakes.append(at + 230.0)
				piece["ms"] = 380.0
				_shines.append([at + 380.0, piece.layer])
				at += 500.0
			"stripe", "line":
				_cues.append([at, "stripe", 0.6])
				piece["ms"] = 340.0
				_shines.append([at + 340.0, piece.layer])
				at += 430.0
			_:
				piece["ms"] = 260.0
				at += 260.0
		_pieces.append(piece)
	if data.diamond:
		_diamond = at
		_cues.append([at, "diamond", 0.7])
		at += 300.0
	_flip = at
	_stamp = at + 400.0
	_cues.append([_stamp, "top" if data.kind == "top" else "stamp", 0.8])
	_end = at + 560.0 + (500.0 if data.kind == "top" else 0.0)

func _process(delta: float) -> void:
	if data.is_empty():
		return
	# (A frame that loads the pictures would swallow the start.)
	_t += minf(delta, 0.1) * 1000.0
	if _ready_at < 0.0:
		while _cue < _cues.size() and _t >= float(_cues[_cue][0]):
			sound.emit(str(_cues[_cue][1]), float(_cues[_cue][2]))
			_cue += 1
		if _t >= _end:
			_ready_at = _t
	if _leaving >= 0.0 and (_still or _t - _leaving >= 180.0):
		data = {}
		closed.emit()
		return
	for i in _shine_nodes.size():
		_place_shine(i)
	queue_redraw()

func is_ready() -> bool:
	return _ready_at >= 0.0

func tap() -> void:
	_press(true)
	_press(false)

func _press(down: bool) -> void:
	if data.is_empty() or _leaving >= 0.0:
		return
	if down:
		if _ready_at < 0.0:
			_ready_at = _t
			_skipping = true
	elif _skipping:
		_skipping = false   # (the tap that skipped is not the one that goes on)
	elif _ready_at >= 0.0:
		sound.emit("continue", 0.5)
		_leaving = _t

func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION):
		_press(event.pressed)
	accept_event()

# --- Drawing --------------------------------------------------------------------------------------

func _side() -> float:
	return roundf(minf(size.y * 0.6, 340.0))

func _title_px() -> float:
	return clampf(0.08 * size.y, 28.0, 46.0)

## The stage's box: `side` tall, 0.6 of it wide, under the name.
func _stage() -> Rect2:
	var side := _side()
	var title := _title_px() * 1.2
	var top := maxf(14.0, safe_top) + (size.y - maxf(14.0, safe_top) - maxf(14.0, safe_bottom) - side - title - 20.0) / 2.0   # (an empty third row keeps its gap)
	return Rect2(size.x / 2.0 - side * 0.3, top + title + 10.0, side * 0.6, side)

func _picture(layer: String) -> Texture2D:
	var path := "res://ui/insignia/%s.webp" % layer
	if not _tex.has(path):
		_tex[path] = load(path)
	return _tex[path]

func _u(at: float, ms: float) -> float:
	return clampf((_t - at) / ms, 0.0, 1.0)

## What the whole board does now (its scale and its sideways shake, as a share of its width).
func _pose() -> Array:
	var side := _side()
	if _t < 320.0:
		var k := bezier(_u(0.0, 320.0), OUT[0], OUT[1], OUT[2], OUT[3])
		return [lerpf(0.82, 1.0, k), 0.0, k]
	var big := 1.0
	var dx := 0.0
	if _t >= _tremble and _t < _go:
		var k := ease_in(_u(_tremble, 420.0)) * 5.0
		var xs := [0.0, -0.006, 0.006, -0.005, 0.005, 0.0]
		var ss := [1.0, 1.02, 1.03, 1.04, 1.05, 1.05]
		var i := mini(int(k), 4)
		big = lerpf(ss[i], ss[i + 1], k - i)
		dx = lerpf(xs[i], xs[i + 1], k - i) * side * 0.44
	elif _t >= _go and _t < _go + 260.0 and not (_turn >= 0.0 and _t >= _turn):
		big = lerpf(1.05, 1.0, bezier(_u(_go, 260.0), OUT[0], OUT[1], OUT[2], OUT[3]))
	for at in _shakes:
		if _t >= at and _t < at + 170.0:
			var k := _u(at, 170.0) * 3.0
			var xs := [0.0, -0.012, 0.01, 0.0]
			var i := mini(int(k), 2)
			dx = lerpf(xs[i], xs[i + 1], k - i) * side * 0.44
	if _t >= _stamp and _t < _stamp + 260.0:
		var k := _u(_stamp, 260.0)
		big = lerpf(1.0, 1.05, k / 0.3) if k < 0.3 else lerpf(1.05, 1.0, (k - 0.3) / 0.7)
	return [big, dx, 1.0]

func _draw() -> void:
	if data.is_empty():
		return
	var out := 1.0
	if _leaving >= 0.0:
		out = 1.0 - ease_in(_u(_leaving, 180.0))
	modulate.a = out
	var top: bool = data.kind == "top"
	draw_rect(Rect2(Vector2.ZERO, size), Color8(40, 20, 6, 242) if top else Color8(8, 30, 66, 242))
	var stage := _stage()
	var c := stage.get_center()
	var side := _side()
	if _ready_at >= 0.0:
		RankEmblem.draw(self, data.to, c, side, 1.0, true)
	else:
		_draw_board(c, side)
		_draw_rings(stage, side, top)
	_draw_name(stage, top)
	set_xf(Transform2D.IDENTITY)
	if _ready_at >= 0.0:
		var since := _t - _ready_at
		var a := clampf(since / 240.0, 0.0, 1.0) if not _still else 1.0
		if since > 400.0 and not _still:
			var k := fmod((since - 400.0) / 1800.0, 1.0)
			a = lerpf(1.0, 0.45, ease_in_out(k * 2.0 if k < 0.5 else 2.0 - k * 2.0))
		var y := size.y - maxf(18.0, safe_bottom) - 21.0
		text(_bold, Words.upper(str(data.hint)), Rect2(0, y, size.x, 21.0), 14.0, Color(1, 1, 1, 0.7 * a), HORIZONTAL_ALIGNMENT_CENTER, 0.0, 0.0, INK, 0.56)

func _draw_board(c: Vector2, side: float) -> void:
	var pose := _pose()
	var base := Transform2D(0.0, Vector2.ONE * float(pose[0]), 0.0, c + Vector2(float(pose[1]), 0)) * Transform2D(0.0, -c)
	var full := Rect2(c - Vector2.ONE * side / 2.0, Vector2.ONE * side)
	set_xf(base)
	if _turn < 0.0 or _t < _turn + 230.0:
		# The old board, its leaving pieces shrinking away.
		var going := {}
		for p in data.gone:
			going[str(p.layer)] = p
		var angle := 0.0
		if _turn >= 0.0 and _t >= _turn:
			angle = ease_in(_u(_turn, 230.0)) * 90.0
		var k := ease_in(_u(_go, 220.0))
		# What stays and what arrives, in the new rank's order.
		var order: Array = data.from.layers if _turn >= 0.0 else _order()
		for layer in order:
			if going.has(layer):
				if k >= 1.0:
					continue
				var p: Dictionary = going[layer]
				var pivot := full.position + (Vector2(float(p.at[0]), float(p.at[1])) if p.kind == "star" else Vector2(50, 50)) / 100.0 * side
				set_xf(base * Transform2D(0.0, Vector2.ONE * lerpf(1.0, 0.6, k), 0.0, pivot) * Transform2D(0.0, -pivot))
				draw_texture_rect(_picture(layer), full, false, Color(1, 1, 1, float(pose[2]) * (1.0 - k)))
				set_xf(base)
			elif angle > 0.0:
				_turned(_picture(layer), full, angle)
			else:
				var piece := _piece(layer)
				if piece.is_empty():
					draw_texture_rect(_picture(layer), full, false, Color(1, 1, 1, float(pose[2])))
				else:
					_draw_piece(piece, full, base)
		_draw_dock(int(data.from.get("dock", 0)), c, side, float(pose[2]), base)
		return
	# The new board, turning in; then its pieces.
	var v := ease_out(_u(_turn + 230.0, 420.0))
	var turn := lerpf(-90.0, 8.0, v / 0.7) if v < 0.7 else lerpf(8.0, 0.0, (v - 0.7) / 0.3)
	var big := lerpf(1.1, 1.04, v / 0.7) if v < 0.7 else lerpf(1.04, 1.0, (v - 0.7) / 0.3)
	var here := base * Transform2D(0.0, Vector2.ONE * big, 0.0, c) * Transform2D(0.0, -c)
	for layer in data.to.layers:
		if (data.base as Array).has(layer):
			set_xf(here)
			if absf(turn) > 0.05:
				_turned(_picture(layer), full, turn)
			else:
				draw_texture_rect(_picture(layer), full, false)
			set_xf(base)
		else:
			_draw_piece(_piece(layer), full, base)
	if int(data.to.get("dock", 0)) > 0:
		set_xf(here)
		RankEmblem.draw(self, {"layers": [], "dock": data.to.dock}, c, side, 1.0 if v > 0.4 else 0.0, true)
		set_xf(base)

## The old rank's pieces and the new one's, each where it is stacked.
func _order() -> Array:
	var out: Array = (data.to.layers as Array).duplicate()
	for layer in data.from.layers:
		if not out.has(layer):
			out.insert(mini((data.from.layers as Array).find(layer), out.size()), layer)
	return out

func _piece(layer: String) -> Dictionary:
	for p in _pieces:
		if p.layer == layer:
			return p
	return {}

## A new piece: a star slams down, a stripe or a line runs on along its length, edging fades on.
func _draw_piece(p: Dictionary, full: Rect2, base: Transform2D) -> void:
	if p.is_empty() or _t < float(p.at):
		return
	var pic := _picture(p.layer)
	var u := _u(float(p.at), float(p.ms))
	var side := full.size.x
	match str(p.kind):
		"star":
			var k := bezier(u, SLAM[0], SLAM[1], SLAM[2], SLAM[3])
			var big := 1.0
			var dy := 0.0
			var a := 1.0
			if k < 0.62:
				big = lerpf(2.3, 0.86, k / 0.62)
				dy = lerpf(-0.26, 0.0, k / 0.62)
				a = k / 0.62
			elif k < 0.82:
				big = lerpf(0.86, 1.06, (k - 0.62) / 0.2)
			else:
				big = lerpf(1.06, 1.0, (k - 0.82) / 0.18)
			var pivot: Vector2 = full.position + p.center / 100.0 * side
			set_xf(base * Transform2D(0.0, Vector2.ONE * big, 0.0, pivot + Vector2(0, dy * side)) * Transform2D(0.0, -pivot))
			draw_texture_rect(pic, full, false, Color(1, 1, 1, a))
			set_xf(base)
		"stripe", "line":
			var k := bezier(u, OUT[0], OUT[1], OUT[2], OUT[3])
			var ts := pic.get_size()
			if p.across:
				draw_texture_rect_region(pic, Rect2(full.position, Vector2(side * k, side)), Rect2(0, 0, ts.x * k, ts.y))
			else:
				draw_texture_rect_region(pic, Rect2(full.position + Vector2(0, side * (1.0 - k)), Vector2(side, side * k)), Rect2(0, ts.y * (1.0 - k), ts.x, ts.y * k))
		_:
			var c := full.get_center()
			set_xf(base * Transform2D(0.0, Vector2.ONE * lerpf(1.05, 1.0, u), 0.0, c) * Transform2D(0.0, -c))
			draw_texture_rect(pic, full, false, Color(1, 1, 1, u))
			set_xf(base)

## Captain's diamonds: they go with the captain's stars, or the next one lights.
func _draw_dock(division: int, c: Vector2, side: float, a: float, base: Transform2D) -> void:
	if division <= 0:
		return
	var at := c + Vector2(0, side * 0.36)
	var big := 1.0
	if _dock_out >= 0.0 and _t >= _dock_out:
		var k := _u(_dock_out, 200.0)
		a *= 1.0 - k
		big = lerpf(1.0, 0.6, k)
	elif _diamond >= 0.0 and _t >= _diamond:
		division = int(data.to.dock)
		var u := _u(_diamond, 300.0)
		big = lerpf(1.5, 1.0, bezier(u, 0.22, 1.4, 0.36, 1.0))
		a *= clampf(bezier(u, 0.22, 1.4, 0.36, 1.0), 0.0, 1.0)
	if a <= 0.0:
		return
	set_xf(base * Transform2D(0.0, Vector2.ONE * big, 0.0, at) * Transform2D(0.0, -at))
	RankEmblem.draw(self, {"layers": [], "dock": division}, c, side, a, true)
	set_xf(base)

## A picture turned about its upright middle, seen from 900 px (CSS perspective(900px) rotateY): drawn as
## narrow strips, each as tall as its distance makes it.
func _turned(pic: Texture2D, full: Rect2, degrees: float) -> void:
	var c := full.get_center()
	var half := full.size.x / 2.0
	var s := sin(deg_to_rad(degrees))
	var co := cos(deg_to_rad(degrees))
	if co < 0.01:
		return
	var pts := []
	for i in 13:
		var x := lerpf(-half, half, i / 12.0)
		var k := 900.0 / (900.0 + x * s)
		pts.append([c.x + x * co * k, half * k, i / 12.0])
	for i in 12:
		var l: Array = pts[i]
		var r: Array = pts[i + 1]
		draw_polygon(PackedVector2Array([Vector2(l[0], c.y - l[1]), Vector2(r[0], c.y - r[1]), Vector2(r[0], c.y + r[1]), Vector2(l[0], c.y + l[1])]),
			PackedColorArray([Color.WHITE]), PackedVector2Array([Vector2(l[2], 0), Vector2(r[2], 0), Vector2(r[2], 1), Vector2(l[2], 1)]), pic)

## A flat ring where a piece lands.
func _draw_rings(stage: Rect2, side: float, top: bool) -> void:
	set_xf(Transform2D.IDENTITY)
	for ring in _rings:
		if _t < ring[0] or _t >= ring[0] + 560.0:
			continue
		var k := ease_out(_u(ring[0], 560.0))
		var at: Vector2 = stage.position + ring[1] / 100.0 * stage.size
		var big := lerpf(0.3, 1.6, k)
		var rad := side * 0.25 * float(ring[2])
		draw_arc(at, (rad - 2.0) * big, 0.0, TAU, 72, Color(Color("f2b21b") if top else Color.WHITE, 0.95 * (1.0 - k)), 4.0 * big, true)

func _draw_name(stage: Rect2, top: bool) -> void:
	var px := _title_px()
	var box := Rect2(0, stage.position.y - 10.0 - px * 1.2, size.x, px * 1.2)
	var c := box.get_center()
	var font := display_font()
	if _ready_at < 0.0 and _t < _flip + 260.0:
		var k := ease_in(_u(_flip, 260.0))
		set_xf(Transform2D(0.0, Vector2(1.0, maxf(cos(deg_to_rad(80.0 * k)), 0.01)), 0.0, c - Vector2(0, 0.4 * px * 1.1 * k)) * Transform2D(0.0, -c))
		text(font, data.from.name, box, px, Color(1, 1, 1, 1.0 - k))
	var gold := Color("ffc83a") if top else Color.WHITE
	if _ready_at >= 0.0:
		set_xf(Transform2D.IDENTITY)
		text(font, data.to.name, box, px, gold)
	elif _t >= _flip + 140.0:
		var k := bezier(_u(_flip + 140.0, 420.0), SLAM[0], SLAM[1], SLAM[2], SLAM[3])
		var big := 1.0
		var turn := 0.0
		if k < 0.62:
			big = lerpf(1.9, 0.93, k / 0.62)
			turn = lerpf(-7.0, 1.0, k / 0.62)
		elif k < 0.82:
			big = lerpf(0.93, 1.03, (k - 0.62) / 0.2)
			turn = lerpf(1.0, 0.0, (k - 0.62) / 0.2)
		else:
			big = lerpf(1.03, 1.0, (k - 0.82) / 0.18)
		set_xf(Transform2D(deg_to_rad(turn), Vector2.ONE * big, 0.0, c) * Transform2D(0.0, -c))
		text(font, data.to.name, box, px, Color(gold, clampf(k / 0.62, 0.0, 1.0)))
	set_xf(Transform2D.IDENTITY)

# --- The glint over a piece that just arrived ------------------------------------------------------

func _place_shine(i: int) -> void:
	var node := _shine_nodes[i]
	node.hide()
	if _ready_at >= 0.0:
		return
	var n := -1
	for s in _shines:
		if _t < s[0] or _t >= s[0] + SHINE_MS:
			continue
		n += 1
		if n != i:
			continue
		var c := _stage().get_center()
		var side := _side()
		var pose := _pose()
		node.set_meta("layer", s[1])
		node.size = Vector2.ONE * side
		node.pivot_offset = node.size / 2.0
		node.position = c - node.size / 2.0 + Vector2(float(pose[1]), 0)
		node.scale = Vector2.ONE * float(pose[0])
		(node.material as ShaderMaterial).set_shader_parameter("at", ease_in_out(_u(s[0], SHINE_MS)))
		node.show()
		node.queue_redraw()

func _draw_shine(i: int) -> void:
	var node := _shine_nodes[i]
	if node.has_meta("layer"):
		node.draw_texture_rect(_picture(node.get_meta("layer")), Rect2(Vector2.ZERO, node.size), false)
