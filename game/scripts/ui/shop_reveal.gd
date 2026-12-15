# The shop's purchase reveal (ui/screens/shop.ts showReveal, with components/itemReveal.ts's
# build-up): the new item takes the whole screen.
#   charge  the item's picture, lit white with a rim in its rarity's colour, drops in (230 ms) and
#           shakes harder and harder on a deep shade of the rarity, a disc of light swelling behind
#           it; land and knock sounds (rarer: longer, more knocks)
#   burst   a flash, a shock ring (two from epic up) and sparks; the shape bursts and the real item
#           punches in, live in 3D on its rarity's stage; the lid's sound
#   name    NEW! stamps on (then wiggles), the ribbon and name pop in, confetti from rare up; the
#           new-item fanfare
#   ready   the hint, the X, the slanted strip and its button (Equip / Play as / Add to menu) slide in
# A tap during the build-up skips to ready. Ready: the button puts it on (toast), the X or a tap
# anywhere else (not in the first 380 ms) moves on; drag turns the item (not a character).
# Sizes are CSS px at the shop's unit of 136 (a phone in landscape), measured from live
# (tools/ref/live-shots.mjs SHOP_REVEAL).
class_name ShopReveal
extends RefCounted

const LAND := 0.23
const NAME_AFTER := 0.3
const READY_AFTER := 0.52
const SETTLE := 0.38
const DARK := Color("02265a")
const RED := Color("ef4130")
const BLUE := Color("3fa9f2")
const BLUE_SHADE := Color("2a87d0")
const SPRING := [0.34, 1.56, 0.64, 1.0]

## The screen it covers: the shop, or the battle pass (PassItem).
var s: UiScreen
## shopReveal's answer for the item ({} none).
var d := {}
var is_open := false
var _t0 := 0.0
## The beats' starts (s since opening; INF not yet); a tap moves ready to now.
var _burst_at := INF
var _name_at := INF
var _ready_at := INF
## The build-up layer goes at this time (INF: still there).
var _layer_until := INF
var _skipped := false
var _fanfare := false
var _burst_done := false
var _sounds: Array = []
var _bits: Array = []
var _root: Control
var _bg: ColorRect
var _bg_mat: ShaderMaterial
var _preview: CharacterPreview
var _pic: TextureRect
var _pic_mat: ShaderMaterial
var _fx: Control
var _shape: Control
var _shape_mat: ShaderMaterial
var _shape_tex: Texture2D
var _over: Control
var _press := ""
var _down_at := Vector2.ZERO
var _dragged := false
var _last := Vector2.ZERO
var _last_t := 0.0
var _rng := RandomNumberGenerator.new()
## Dev (--reveal-film=dir): the reveal's clock steps 50 ms a frame and each frame is saved as
## dir/r<ms>.png (screenshots are slow: a wall clock would skip beats).
var _film_dir := ""
var _film_t := -1.0

func _init(screen: UiScreen) -> void:
	s = screen

## showReveal: today's item `id`, just bought, over `layer` (the shop's topmost).
func open(layer: Control, id: String) -> void:
	d = _model(id)
	printerr("[shop] reveal %s: %s" % [id, "%s %s, %d ms build-up" % [d.rarity, d.kind, int(d.show.charge)] if not d.is_empty() else "not in today's shop"])
	if not d.is_empty():
		_start(layer, id)

func _model(id: String) -> Dictionary:
	return s.sim.shop_reveal({"save": s.save, "id": id, "aspect": s.size.x / maxf(1.0, s.size.y)})

func _start(layer: Control, id: String) -> void:
	_build(layer)
	is_open = true
	_t0 = s.now()
	for arg in DevArgs.list():
		if arg.begins_with("--reveal-film="):
			_film_dir = arg.substr(14)
			_film_t = -1.0
	var show: Dictionary = d.show
	var charge := float(show.charge) / 1000.0
	_burst_at = charge
	_name_at = charge + NAME_AFTER
	_ready_at = charge + NAME_AFTER + READY_AFTER
	_layer_until = INF
	_skipped = false
	_fanfare = false
	_burst_done = false
	# The chest's sounds: the shape lands, knocks crowd towards the burst (each harder), the lid.
	_sounds = [[LAND - 0.04, "chest:land", 0.5]]
	var knocks := int(show.knocks)
	for i in knocks:
		var at := LAND + 0.06 + (charge - LAND - 0.12) * sqrt((i + 1.0) / (knocks + 0.4))
		_sounds.append([at, "chest:rattle", (i + 1.0) / knocks])
	_sounds.append([charge, "chest:open", float(show.rank)])
	# The confetti (rare and up), each bit its own place, delay, fall, spin and sway.
	_rng.seed = hash(id)
	_bits.clear()
	var colours: Array = d.confetti
	var n := int(show.confetti)
	for i in n:
		_bits.append({
			"x": ((i + 0.5) / n * 100.0 + (_rng.randf() - 0.5) * 4.0) / 100.0,
			"delay": roundf(_rng.randf() * 500.0) / 1000.0,
			"dur": (1500.0 + roundf(_rng.randf() * 900.0)) / 1000.0,
			"spin": (-1.0 if _rng.randf() < 0.5 else 1.0) * (360.0 + roundf(_rng.randf() * 540.0)),
			"sway": roundf((_rng.randf() - 0.5) * 80.0),
			"c": Color(str(colours[i % colours.size()])),
			"strip": i % 3 == 0,
		})
	_show_item()
	layout()

func _build(layer: Control) -> void:
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_root)
	_bg = ColorRect.new()
	_bg_mat = ShaderMaterial.new()
	_bg_mat.shader = preload("res://shaders/shop_reveal_bg.gdshader")
	_bg.material = _bg_mat
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_bg)
	_preview = CharacterPreview.new()
	_preview.sim = s.sim
	_root.add_child(_preview)
	_pic = TextureRect.new()
	_pic.texture = _preview.get_texture()
	_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pic.stretch_mode = TextureRect.STRETCH_SCALE
	_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pic_mat = ShaderMaterial.new()
	_pic_mat.shader = preload("res://shaders/preview_composite.gdshader")
	_pic.material = _pic_mat
	_root.add_child(_pic)
	_preview.shown = _pic
	_fx = Control.new()
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx.draw.connect(_draw_fx)
	_root.add_child(_fx)
	_shape = Control.new()
	_shape.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shape_mat = ShaderMaterial.new()
	_shape_mat.shader = preload("res://shaders/reveal_shape.gdshader")
	_shape.material = _shape_mat
	_shape.draw.connect(_draw_shape)
	_root.add_child(_shape)
	_over = Control.new()
	_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_over.draw.connect(_draw_over)
	_root.add_child(_over)

## PRESENTATION[kind].preview(full): the item on the whole screen's stage.
func _show_item() -> void:
	var kind := str(d.kind)
	var v: Dictionary = d.view
	_preview.reset_turn()
	_preview.view = {"yaw": float(v.yaw), "zoom": float(v.zoom), "focus_y": float(v.focusY), "lift_y": float(v.liftY)}
	_pic.visible = true
	_preview.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var me := str(s.save.get("characterId", "rex"))
	match kind:
		"weapon-skin":
			_preview.show_character(me)
			_preview.show_weapon(str(d.weapon), str(d.id))
		"parachute":
			_preview.show_character(me)
			_preview.show_parachute(str(d.id))
		"emote":
			_preview.show_character(me)
		"character":
			_preview.show_character(str(d.id))
		"elimination-effect":
			_preview.show_character(me)
			_preview.gun = str((s.save.get("loadout", {}) as Dictionary).get("lobbyWeapon", "ranger"))
	# chargeArt: the item's own picture (none for an effect: the light alone charges).
	_shape_tex = _charge_art(kind)
	var c := Color(str(d.color))
	_shape_mat.set_shader_parameter("rim", Vector3(c.r, c.g, c.b))
	var stage := _stage_colors()
	var mid: Color = stage[0]
	var edge: Color = stage[1]
	_bg_mat.set_shader_parameter("stage_mid", Vector3(mid.r, mid.g, mid.b))
	_bg_mat.set_shader_parameter("stage_edge", Vector3(edge.r, edge.g, edge.b))
	var sh: Dictionary = d.shades
	for pair in [["ir_mid", sh.mid], ["ir_deep", sh.deep], ["ir_light", sh.light], ["ir_r", d.color]]:
		var k := Color(str(pair[1]))
		_bg_mat.set_shader_parameter(pair[0], Vector3(k.r, k.g, k.b))

func _charge_art(kind: String) -> Texture2D:
	return null if kind == "elimination-effect" else s._art_of(kind, str(d.id))

## The stage behind the item: its middle and its edge.
func _stage_colors() -> Array:
	var st: Array = ShopScreen.STAGE.get(str(d.rarity), ShopScreen.STAGE.common)
	return [Color(st[0]) * 0.42 + Color(st[1]) * 0.58, Color(st[1])]

## The burst: the real item's own action starts (a dance plays, the face lights up).
func _on_burst() -> void:
	if str(d.kind) != "elimination-effect":
		_preview.react("delighted")
	if str(d.kind) == "emote":
		_preview.dance(str(d.id) + "|loop")
	elif str(d.kind) == "elimination-effect":
		# (An effect playing under the build-up ended before it showed.)
		_preview.show_effect(str(d.id))

## How much bigger the words and buttons are on a tablet (the shop's unit over a phone's); they are laid
## out in a screen this many times smaller.
func _zoom() -> float:
	return s.popup_scale()

func _room() -> Vector2:
	return s.size / _zoom()

func layout() -> void:
	if _root == null:
		return
	var size := s.size
	_root.position = Vector2.ZERO
	_root.size = size
	_bg.size = size
	_fx.size = size
	_over.size = _room()
	_over.scale = Vector2.ONE * _zoom()
	_bg_mat.set_shader_parameter("screen", size)
	_bg_mat.set_shader_parameter("px_per_css", s.ui_scale)
	var vmin := minf(size.x, size.y)
	_bg_mat.set_shader_parameter("glow_center", Vector2(size.x * 0.5, size.y * 0.46))
	_bg_mat.set_shader_parameter("glow_radius", minf(26.0 * vmin / 100.0, 170.0))
	# At most 2 px per CSS px (characterStage maxPixelRatio 2).
	var k := minf(s.ui_scale, 2.0)
	_preview.size = Vector2i(maxi(1, roundi(size.x * k)), maxi(1, roundi(size.y * k)))
	_pic.size = size
	_pic.pivot_offset = size / 2.0

func t() -> float:
	if _film_dir != "":
		return maxf(0.0, _film_t)
	return s.now() - _t0

func step() -> String:
	var now := t()
	if now >= _ready_at:
		return "ready"
	if now >= _name_at:
		return "name"
	if now >= _burst_at:
		return "burst"
	return "charge"

## A tap during the build-up: straight to ready (the fanfare still plays, once; skipped before its
## name the build-up goes at once, during it its confetti finishes falling).
func skip() -> void:
	var now := t()
	if now >= _ready_at:
		return
	var was := step()
	_burst_at = minf(_burst_at, now)
	_name_at = minf(_name_at, now)
	_ready_at = now
	_skipped = true
	_sounds = _sounds.filter(func(x: Array) -> bool: return float(x[0]) < now)
	_layer_until = now + 2.6 if was == "name" else now

func close() -> void:
	if not is_open:
		return
	is_open = false
	_preview.dance("")
	_preview.show_effect("")
	_root.queue_free()
	_root = null
	_preview = null
	_pic = null
	_bg = null
	_fx = null
	_shape = null
	_over = null
	d = {}
	_after_close()

func _after_close() -> void:
	s.reveal_closed()

func process(_delta: float) -> void:
	if _root == null:
		return
	if _film_dir != "":
		# the frame drawn at the last step, then the next step
		if _film_t >= 0.0:
			var img := s.get_viewport().get_texture().get_image()
			img.save_png("%s/r%04d.png" % [_film_dir, roundi(_film_t * 1000.0)])
		_film_t += 0.05
		if _film_t > 3.2:
			_film_dir = ""
			printerr("[shop] reveal filmed")
	var now := t()
	while not _sounds.is_empty() and now >= float(_sounds[0][0]):
		var x: Array = _sounds.pop_front()
		s.sound_amount.emit(str(x[1]), float(x[2]))
	if now >= _burst_at and not _burst_done:
		_burst_done = true
		_on_burst()
	if now >= _name_at and not _fanfare:
		_fanfare = true
		s.sound.emit("new-item")
	if now >= _ready_at and _layer_until == INF:
		_layer_until = now + 2.6 if not _skipped else now
	# The live item: hidden while it charges, punched in at the burst (ir-punch 480 ms: from 0 at
	# .3, at 55% 1.12, at 80% .97; cubic-bezier(.2, 1.55, .4, 1) each way), still once skipped there.
	var live_a := 0.0
	var live_k := 1.0
	if now >= _burst_at:
		live_a = 1.0
		var pt := (now - _burst_at) / 0.48
		if pt < 1.0 and not (_skipped and _burst_at == _ready_at):
			var keys := [[0.0, 0.0, 0.3], [0.55, 1.0, 1.12], [0.8, 1.0, 0.97], [1.0, 1.0, 1.0]]
			for i in 3:
				if pt <= float(keys[i + 1][0]):
					var u := UiScreen.bezier((pt - float(keys[i][0])) / (float(keys[i + 1][0]) - float(keys[i][0])), 0.2, 1.55, 0.4, 1.0)
					live_a = lerpf(float(keys[i][1]), float(keys[i + 1][1]), u)
					live_k = lerpf(float(keys[i][2]), float(keys[i + 1][2]), u)
					break
	_pic.scale = Vector2.ONE * live_k
	_pic_mat.set_shader_parameter("fade", clampf(live_a, 0.0, 1.0))
	# The stage's contact shadow goes with it.
	if _pic.visible:
		var e2 := _preview.shadow_ellipse()
		var k := minf(s.ui_scale, 2.0)
		var mid := s.size / 2.0
		_bg_mat.set_shader_parameter("shadow_center", mid + (e2.get_center() / k - mid) * live_k)
		_bg_mat.set_shader_parameter("shadow_radii", e2.size / 2.0 / k * live_k)
		_bg_mat.set_shader_parameter("shadow_alpha", clampf(live_a, 0.0, 1.0) if e2.size.x > 0.0 else 0.0)
	_build_up(now)
	_fx.queue_redraw()
	_shape.queue_redraw()
	_over.queue_redraw()

## The build-up's backdrop and disc (the shader) and the shape's motion.
func _build_up(now: float) -> void:
	var charge := float(d.show.charge) / 1000.0
	var gone := now >= _layer_until
	# Backdrop: there while it charges, gone in 260 ms (ease-out) at the burst.
	var ir_a := 0.0
	if not gone:
		if now < _burst_at:
			ir_a = 1.0
		elif not _skipped or _burst_at < _ready_at:
			ir_a = 1.0 - UiScreen.bezier(clampf((now - _burst_at) / 0.26, 0.0, 1.0), 0.0, 0.0, 0.58, 1.0)
	_bg_mat.set_shader_parameter("ir_alpha", ir_a)
	# ir-glow over the charge: opacity 0 -> 1 and scale .3 -> .75 by 40%, then to 1;
	# cubic-bezier(.4, 0, .9, .6) on each part.
	var gt := clampf(now / charge, 0.0, 1.0)
	var ga := 1.0
	var gs := 1.0
	if gt < 0.4:
		var u := UiScreen.bezier(gt / 0.4, 0.4, 0.0, 0.9, 0.6)
		ga = u
		gs = lerpf(0.3, 0.75, u)
	else:
		gs = lerpf(0.75, 1.0, UiScreen.bezier((gt - 0.4) / 0.6, 0.4, 0.0, 0.9, 0.6))
	_bg_mat.set_shader_parameter("glow_alpha", ga)
	_bg_mat.set_shader_parameter("glow_scale", gs)

func _shape_box() -> Rect2:
	var size := s.size
	var side := minf(48.0 * minf(size.x, size.y) / 100.0, 300.0)
	return Rect2(Vector2(size.x * 0.5 - side / 2.0, size.y * 0.46 - side / 2.0), Vector2(side, side))

## ir-shake: from a tremble to a hard rattle (linear between its keys); [rotation deg, sx, sy].
const SHAKE := [[0.0, 0.0, 1.08, 0.9], [0.08, 0.0, 1.0, 1.0], [0.2, -2.0, 1.0, 1.0], [0.3, 2.0, 1.0, 1.0],
	[0.4, -4.0, 1.02, 1.02], [0.5, 4.0, 1.03, 1.03], [0.6, -6.0, 1.05, 1.05], [0.68, 7.0, 1.07, 1.07],
	[0.76, -9.0, 1.09, 1.09], [0.84, 10.0, 1.12, 1.12], [0.92, -11.0, 1.16, 1.16], [1.0, 0.0, 1.22, 1.22]]

func _draw_shape() -> void:
	if _shape_tex == null or _shape == null:
		return
	var now := t()
	var charge := float(d.show.charge) / 1000.0
	var box := _shape_box()
	var c := box.get_center()
	var alpha := 1.0
	var xf := Transform2D.IDENTITY
	if now < _burst_at:
		# ir-drop (230 ms, cubic-bezier(.55, 0, .9, .45)): from 60vh up at .7, opacity 0 -> 1 by 70%.
		var dt := clampf(now / LAND, 0.0, 1.0)
		var u := UiScreen.bezier(dt, 0.55, 0.0, 0.9, 0.45)
		var dy := -0.6 * s.size.y * (1.0 - u)
		var k := lerpf(0.7, 1.0, u)
		alpha = UiScreen.bezier(minf(dt / 0.7, 1.0), 0.55, 0.0, 0.9, 0.45) if dt < 0.7 else 1.0
		xf = Transform2D(0.0, Vector2(k, k), 0.0, c + Vector2(0.0, dy))
		# ir-shake on the inside, after the landing.
		if now >= LAND:
			var st := clampf((now - LAND) / maxf(0.001, charge - LAND), 0.0, 1.0)
			for i in SHAKE.size() - 1:
				if st <= float(SHAKE[i + 1][0]):
					var f := (st - float(SHAKE[i][0])) / (float(SHAKE[i + 1][0]) - float(SHAKE[i][0]))
					var rot := deg_to_rad(lerpf(SHAKE[i][1], SHAKE[i + 1][1], f))
					var sc := Vector2(lerpf(SHAKE[i][2], SHAKE[i + 1][2], f), lerpf(SHAKE[i][3], SHAKE[i + 1][3], f))
					xf = xf * Transform2D(rot, sc, 0.0, Vector2.ZERO)
					break
	elif not (_skipped and _burst_at == _ready_at) and now - _burst_at < 0.2 and now < _layer_until:
		# ir-burst (200 ms ease-out): 1.22 -> 1.7, fading.
		var u := UiScreen.bezier((now - _burst_at) / 0.2, 0.0, 0.0, 0.58, 1.0)
		var k := lerpf(1.22, 1.7, u)
		alpha = 1.0 - u
		xf = Transform2D(0.0, Vector2(k, k), 0.0, c)
	else:
		return
	_shape.draw_set_transform_matrix(xf)
	# object-fit: contain in the box, grown 4 px each side for the rim.
	var ts := _shape_tex.get_size()
	var fit := minf(box.size.x / ts.x, box.size.y / ts.y)
	var pic := ts * fit
	var r := Rect2(-pic / 2.0 - Vector2(4, 4), pic + Vector2(8, 8))
	_shape_mat.set_shader_parameter("pad_uv", Vector2(4.0, 4.0) / r.size)
	_shape_mat.set_shader_parameter("step_uv", Vector2(4.0, 4.0) / pic)
	_shape_mat.set_shader_parameter("fade", alpha)
	_shape.draw_texture_rect(_shape_tex, r, false)
	_shape.draw_set_transform_matrix(Transform2D.IDENTITY)

## The burst's flash, rings and sparks, and the confetti (drawn over the item, under the words).
func _draw_fx() -> void:
	if _fx == null:
		return
	s.ci = _fx
	s.set_xf(Transform2D.IDENTITY)
	var now := t()
	if now >= _layer_until or now < _burst_at:
		return
	var instant := _skipped and _burst_at == _ready_at
	var size := s.size
	var sh: Dictionary = d.shades
	var light := Color(str(sh.light))
	var deep := Color(str(sh.deep))
	var bt := now - _burst_at
	if not instant:
		# ir-flash: the light over everything, .85 -> 0 over 380 ms (ease-out).
		if bt < 0.38:
			var fa := 0.85 * (1.0 - UiScreen.bezier(bt / 0.38, 0.0, 0.0, 0.58, 1.0))
			_fx.draw_rect(Rect2(Vector2.ZERO, size), Color(light, fa))
		var c := Vector2(size.x * 0.5, size.y * 0.46)
		# ir-ring: 140 px with a 10 px edge, .3 -> 3.8 fading over 600 ms (cubic-bezier(.1, .6, .3, 1));
		# a second one 130 ms later from epic up.
		var rings := [0.0, 0.13] if int(d.show.rank) >= 2 else [0.0]
		for delay in rings:
			var rt: float = (bt - float(delay)) / 0.6
			if rt >= 0.0 and rt < 1.0:
				var u := UiScreen.bezier(rt, 0.1, 0.6, 0.3, 1.0)
				var k := lerpf(0.3, 3.8, u)
				_fx.draw_arc(c, (70.0 - 5.0) * k, 0.0, TAU, 96, Color(light, 1.0 - u), 10.0 * k, true)
		# ir-spark: bars flying out from 30 px to 120-212 px, 1.5 -> .25 long, gone over the last 30%.
		var n := int(d.show.sparks)
		var st := bt / 0.6
		if st < 1.0:
			var u := UiScreen.bezier(st, 0.1, 0.7, 0.3, 1.0)
			var sa := 1.0 if st < 0.7 else 1.0 - UiScreen.bezier((st - 0.7) / 0.3, 0.1, 0.7, 0.3, 1.0)
			for i in n:
				var a := deg_to_rad(360.0 / n * i + (i % 2) * 7.0)
				var dist := 120.0 + (i % 3) * 46.0 + int(d.show.rank) * 18.0
				var x := lerpf(30.0, dist, u)
				var sx := lerpf(1.5, 0.25, u)
				s.ci = _fx
				s.set_xf(Transform2D(a, c) * Transform2D(0.0, Vector2(sx, 1.0), 0.0, Vector2(x, 0.0)))
				s.round_rect(Rect2(0, -5, 34, 10), 5.0, Color(deep, sa))
				s.round_rect(Rect2(2.5, -2.5, 29, 5), 2.5, Color(light, sa))
			s.set_xf(Transform2D.IDENTITY)
	# ir-fall: from the name on, each bit after its delay falls 115vh with its sway and spin
	# (cubic-bezier(.3, .2, .6, 1)).
	var ft := now - _name_at
	if ft >= 0.0:
		for b in _bits:
			var u: float = (ft - float(b.delay)) / float(b.dur)
			if u < 0.0 or u >= 1.0:
				continue
			var e := UiScreen.bezier(u, 0.3, 0.2, 0.6, 1.0)
			var w := 5.0 if b.strip else 10.0
			var h := 19.0 if b.strip else 13.0
			var p := Vector2(size.x * float(b.x) + float(b.sway) * e + w / 2.0, -26.0 + 1.15 * size.y * e + h / 2.0)
			s.ci = _fx
			s.set_xf(Transform2D(deg_to_rad(float(b.spin) * e), p))
			s.round_rect(Rect2(-w / 2.0, -h / 2.0, w, h), 2.0, b.c)
		s.set_xf(Transform2D.IDENTITY)

# --- The words and buttons --------------------------------------------------------------------------

func _edges() -> Dictionary:
	return {
		"left": maxf(18.0, s.safe_left / _zoom() + 10.0),
		"right": maxf(16.0, s.safe_right / _zoom() + 10.0),
		"top": s.safe_top / _zoom() + 12.0,
		"bottom": s.safe_bottom / _zoom() + 12.0,
	}

## shop-offer-pop / shop-offer-stamp on the shop's spring (.34 s): [opacity, scale].
static func _pop(t: float, from_scale: float) -> Array:
	if t < 0.0:
		return [0.0, from_scale]
	var u := clampf(t / 0.34, 0.0, 1.0)
	var e := UiScreen.bezier(u, SPRING[0], SPRING[1], SPRING[2], SPRING[3])
	return [clampf(e, 0.0, 1.0), lerpf(from_scale, 1.0, e)]

func _draw_over() -> void:
	if _over == null:
		return
	s.ci = _over
	s.ci_zoom = _zoom()
	s.set_xf(Transform2D.IDENTITY)
	var now := t()
	var e := _edges()
	if now >= _name_at:
		_new_sticker(now - _name_at, e)
		_info(now - _name_at, e)
	if now >= _ready_at:
		_actions(now - _ready_at, e)
	s.ci_zoom = 1.0
	s.base_xf = Transform2D.IDENTITY
	s.set_xf(Transform2D.IDENTITY)

## NEW!: the red sticker, tilted -5°, stamped on (from 1.7x), wiggling every 1.8 s from .7 s, a
## pale sheen crossing it from 1.1 s.
func _new_sticker(at: float, e: Dictionary) -> void:
	var word := Words.upper(str(d.isNew))
	var tw := s.text_width(UiScreen.display_font(), word, 20.0)
	var w := tw + 24.0 + 5.0
	var h := 20.0 + 9.0 + 5.0 - 1.0
	var box := Rect2(float(e.left), float(e.top), w, h)
	var p := _pop(at, 1.7)
	var rot := -5.0
	var k := 1.0
	var wt := at - 0.7
	if wt >= 0.0:
		var u := fmod(wt, 1.8) / 1.8
		var keys := [[0.0, -5.0, 1.0], [0.55, -5.0, 1.0], [0.62, 4.0, 1.14], [0.7, -8.0, 1.06], [0.78, 2.0, 1.1], [0.86, -5.0, 1.0], [1.0, -5.0, 1.0]]
		for i in keys.size() - 1:
			if u <= float(keys[i + 1][0]):
				var f := UiScreen.ease_in_out((u - float(keys[i][0])) / (float(keys[i + 1][0]) - float(keys[i][0])))
				rot = lerpf(keys[i][1], keys[i + 1][1], f)
				k = lerpf(keys[i][2], keys[i + 1][2], f)
				break
	var c := box.get_center()
	var xf := Transform2D(0.0, Vector2.ONE * float(p[1]), 0.0, c) * Transform2D(deg_to_rad(rot), Vector2(k, k), 0.0, Vector2.ZERO) * Transform2D(0.0, -c)
	s.set_xf(xf)
	var a: float = p[0]
	s.round_rect(Rect2(box.position + Vector2(0, 3.5), box.size), 6.0, Color(DARK, a))
	s.round_rect(box, 6.0, Color(DARK, a))
	var inner := box.grow(-2.5)
	s.round_rect(inner, 4.0, Color(RED, a))
	# shop-new-sheen: a 40% wide pale band (skewed -18°) crossing it in the middle of each 1.8 s.
	var sht := at - 1.1
	if sht >= 0.0:
		var u := fmod(sht, 1.8) / 1.8
		if u > 0.5 and u < 0.8:
			var f := UiScreen.ease_in_out((u - 0.5) / 0.3)
			var bw := inner.size.x * 0.4
			var bx := inner.position.x + lerpf(-1.6, 3.6, f) * bw
			var band := Rect2(bx, inner.position.y, bw, inner.size.y).intersection(inner)
			if band.size.x > 0.0:
				s.ci.draw_rect(band, Color(1, 1, 1, 0.45 * a))
	s.text(UiScreen.display_font(), word, Rect2(inner.position.x, inner.position.y + 0.5, inner.size.x, inner.size.y), 20.0, Color(1, 1, 1, a))
	s.set_xf(Transform2D.IDENTITY)

## The ribbon and the name (and a skin's note), bottom left, popping in from .6.
func _info(at: float, e: Dictionary) -> void:
	var size := _room()
	var width := size.x * 0.44
	var title := _title(str(d.name), width)
	var lines: Array = title[0]
	var tsize: float = title[1]
	var line_h := tsize * 1.04
	var note := str(d.note) if d.get("note") != null else ""
	var h := 21.45 + 6.0 + line_h * lines.size() + (6.0 + 12.5 * 1.3 if note != "" else 0.0)
	var box := Rect2(float(e.left), size.y - float(e.bottom) - h, width, h)
	var p := _pop(at, 0.6)
	var a: float = p[0]
	var c := box.get_center()
	s.set_xf(Transform2D(0.0, Vector2.ONE * float(p[1]), 0.0, c) * Transform2D(0.0, -c))
	var ribbon_w: float = s.sheet.ribbon_width(d)
	s.sheet.ribbon_at(Vector2(box.position.x + ribbon_w / 2.0, box.position.y), d, a)
	var y := box.position.y + 21.45 + 6.0
	var st: Array = ShopScreen.STAGE.get(str(d.rarity), ShopScreen.STAGE.common)
	var shade := Color(st[2], a)
	var o := 1.8 * tsize / 38.0
	for line in lines:
		var tw := s.text_width(UiScreen.display_font(), line, tsize)
		s.text(UiScreen.display_font(), line, Rect2(box.position.x - 6.0, y, tw + 12.0, line_h), tsize, Color(1, 1, 1, a), HORIZONTAL_ALIGNMENT_CENTER, o, 2.2 * o - o, shade)
		y += line_h
	if note != "":
		y += 6.0
		var nw := s.text_width(s._rounded, note, 12.5)
		s.text(s._rounded, note, Rect2(box.position.x - 4.0, y, nw + 8.0, 12.5 * 1.3), 12.5, Color(1, 1, 1, a), HORIZONTAL_ALIGNMENT_CENTER, 1.2, 1.2, shade)
	s.set_xf(Transform2D.IDENTITY)

## fitTitle at 38 px in the column: wraps between words; one long word shrinks to fit.
func _title(name: String, width: float) -> Array:
	var size_px := 38.0
	var lines: Array = s.sheet._wrap(UiScreen.display_font(), name, size_px, width)
	var widest := 0.0
	for line in lines:
		widest = maxf(widest, s.text_width(UiScreen.display_font(), line, size_px))
	if widest > width:
		size_px = maxf(38.0 * 0.62, size_px * width / widest - 0.3)
	return [lines, size_px]

## The hint (top middle), the X (top right), the slanted strip off the corner and its button.
func _actions(at: float, e: Dictionary) -> void:
	var size := _room()
	# The hint: a navy pill (.56), 12 px bold rounded white, padding 5 / 13.
	var hint := str(d.hint)
	var hw := minf(s.text_width(s._rounded, hint, 12.0) + 26.0, size.x * 0.62)
	var hr := Rect2(size.x / 2.0 - hw / 2.0, float(e.top) + 6.0, hw, 24.4)
	s.round_rect(hr, 12.2, Color(DARK, 0.56))
	s.text(s._rounded, hint, hr, 12.0, Color.WHITE)
	# The X: 44 px (components.css .x-button), its 3 px drop.
	s.sheet.x_button_at(_x_box(), _press == "x")
	# The strip and the button slide in from 140 px right (shop-sheet-slide: .32 s,
	# cubic-bezier(.2, .9, .3, 1.15)).
	var slide := 140.0 * (1.0 - UiScreen.bezier(clampf(at / 0.32, 0.0, 1.0), 0.2, 0.9, 0.3, 1.15))
	var dock_h := 76.0 + s.safe_bottom / _zoom()
	var strip_w := 224.0 + float(e.right) + 60.0
	var x0 := size.x + 36.0 - strip_w + slide
	var lean := dock_h * tan(deg_to_rad(14.0))
	s.ci.draw_colored_polygon(PackedVector2Array([Vector2(x0, size.y), Vector2(x0 + strip_w, size.y), Vector2(x0 + strip_w + lean, size.y - dock_h), Vector2(x0 + lean, size.y - dock_h)]), DARK)
	var btn := _button_rect()
	btn.position.x += slide
	_equip_button(btn, at)

func _button_rect() -> Rect2:
	var e := _edges()
	return Rect2(_room().x - float(e.right) - 224.0, _room().y - float(e.bottom) - 54.0, 224.0, 54.0)

## The X: 40 px at the shop's unit, never under 44 on the screen.
func _x_box() -> Rect2:
	var e := _edges()
	var side := maxf(44.0 / _zoom(), 40.0)
	return Rect2(_room().x - float(e.right) - side, float(e.top), side, side)

## The button (shop-price, equip): blue, a 3 px navy edge, 8 px corners, a 6 px deeper lip, slanted
## -14° about its middle, its face upright (25 px); a pale band crossing it every 3.8 s from 1.2 s.
func _equip_button(r: Rect2, at: float) -> void:
	var pressed := _press == "button"
	var c := r.get_center()
	var k := tan(deg_to_rad(-14.0))
	s.set_xf(Transform2D(Vector2(1.0, 0.0), Vector2(k, 1.0), Vector2(-k * c.y, 0.0)))
	s.round_rect(r, 8.0, DARK)
	var inner := r.grow(-3.0)
	var lip := 2.0 if pressed else 6.0
	s.round_rect(inner, 5.0, BLUE_SHADE)
	s.round_rect(Rect2(inner.position, inner.size - Vector2(0.0, lip)), 5.0, BLUE)
	var sht := at - 1.2
	if sht >= 0.0:
		var u := fmod(sht, 3.8) / 3.8
		if u >= 0.78:
			var m := UiScreen.ease_in_out((u - 0.78) / 0.22) * 380.0
			var band := Rect2(inner.position.x - 3.0 - 70.0 + m, inner.position.y - 3.0, 44.0, inner.size.y + 6.0).intersection(inner)
			if band.size.x > 0.0:
				s.ci.draw_rect(band, Color(1, 1, 1, 0.38))
	s.set_xf(Transform2D.IDENTITY)
	var words := str(d.equip)
	var fy := c.y - 2.0 + (2.0 if pressed else 0.0)
	var aw := s.text_width(UiScreen.display_font(), words, 25.0)
	s.text(UiScreen.display_font(), words, Rect2(c.x - aw / 2.0 - 4.0, fy - 13.0, aw + 8.0, 26.0), 25.0, Color.WHITE)

# --- Input ---------------------------------------------------------------------------------------

func hit(p: Vector2) -> String:
	if t() < _ready_at:
		return "stage"
	p /= _zoom()
	if _x_box().grow(4.0).has_point(p):
		return "x"
	if _button_rect().grow(2.0).has_point(p):
		return "button"
	return "stage"

func input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var p: Vector2 = event.position
		if event.pressed:
			_down_at = p
			_last = p
			_last_t = s.now()
			_dragged = false
			_press = hit(p)
			if _press == "stage" and _turns():
				_preview.dragging = true
				_preview.velocity = 0.0
		else:
			var was := _press
			_press = ""
			if _preview:
				_preview.dragging = false
			if not _dragged and hit(p) == was:
				tap(was)
			elif _preview and s.now() - _last_t > 0.08:
				_preview.velocity = 0.0
	elif event is InputEventMouseMotion and _press == "stage" and _turns():
		var p: Vector2 = event.position
		if not _dragged and p.distance_to(_down_at) > 6.0:
			_dragged = true
		if _dragged:
			var now: float = s.now()
			var delta := (p.x - _last.x) * 0.012
			_preview.angle += delta
			_preview.velocity = clampf(delta / maxf(0.008, now - _last_t), -20.0, 20.0)
			if str(d.kind) == "parachute":
				_preview.tilt = clampf(_preview.tilt + (p.y - _last.y) * 0.012, -0.6, 1.45)
			_last = p
			_last_t = now

## Drag to look around (an effect can't be turned).
func _turns() -> bool:
	return _preview != null and _pic.visible and str(d.kind) != "elimination-effect" and t() >= _ready_at

## A tap: during the build-up it skips; then the X or the stage (not in the first 380 ms) moves on,
## the button puts the item on.
func tap(what: String) -> void:
	if t() < _ready_at:
		skip()
		return
	match what:
		"x":
			s.sound.emit("back")
			close()
		"stage":
			if t() - _ready_at >= SETTLE:
				close()
		"button":
			s.reveal_equip(str(d.id))
