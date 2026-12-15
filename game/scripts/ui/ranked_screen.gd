# The Ranked screen (live ui/screens/ranked.ts, styles/ranked-screen.css): My Rank (the shoulder board big in the
# middle, its name, one bar), the week's Leaderboard (the top three on their steps, the #1's prize, the list with
# your own row pinned under it) and the season's Rewards. Every word and number comes from tools/sim/ranked.ts;
# measured on the live page (tools/ref/live-shots.mjs PROFILE=1 PROFILE_ONLY=ranked).
class_name RankedScreen
extends UiScreen

signal closed
signal sound(name: String)

const LEFT := HORIZONTAL_ALIGNMENT_LEFT
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT
const DARK := Color("02265a")
const YELLOW := Color("ffd21f")
const RK_INK := Color("1e2b45")
const MUTED := Color("64748b")
const BLUE := Color("1f6cd1")
const L_INK := Color("363c40")
const TRAY := Color(2.0 / 255.0, 38.0 / 255.0, 90.0 / 255.0, 0.28)
## Steps and place discs: 1st, 2nd, 3rd [fill, ink].
const PLACES := [[Color("f2b21b"), Color("5a3a00")], [Color("d4dde7"), Color("3a4656")], [Color("e09062"), Color("5c2a10")]]
const TABS := ["rank", "board", "rewards"]
const TIP_S := 1.7

var sim: SimBridge
var character := "rex"
var model := {}
var tab := "rank"
var preview: RankedPrize
var scroll := 0.0

var _bold: FontFile
var _medium: FontFile
var _tile_bg: Texture2D
var _back: Texture2D
var _coin: Texture2D
var _gem: Texture2D
var _pics := {}
var _page: Control
var _dim: Control
var _tile: ColorRect
var _tile_mat: ShaderMaterial
var _over: Control
var _rows: Control
var _tip: Control
var _tip_model := {}
var _tip_t := 0.0
var _tabs: Array = []          # [id, label, Rect2]
var _bar := Vector2(-1, 0)     # the yellow bar: x, width
var _bar_from := Vector2.ZERO
var _bar_to := Vector2.ZERO
var _bar_t := 1.0
var _open_t := 0.0
var _tab_t := 10.0             # since the tab's page was drawn anew (10: no motion)
var _board_t := 10.0           # since the board came
var _week_t := 1.0
var _idle := 0.0
var _hits: Array = []          # [what, Rect2] on the page; [what, Rect2] with "row" ones scrolled
var _press := ""
var _press_at := Vector2.ZERO
var _last_y := 0.0
var _last_ms := 0
var _speed := 0.0
var _dragging := false
var _prize_r := Rect2()
var _view := Rect2()
var _a := 1.0                  # what is being drawn fades in with this

func _ready() -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_medium = load("res://ui/mplus-rounded-1c-500-latin.woff2")
	_tile_bg = load("res://ui/pass/parachute-tile.svg")
	_back = load("res://ui/shop/back.png")
	_coin = load("res://ui/inventory/coin-token.svg")
	_gem = load("res://ui/inventory/gem-token.svg")
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_page = _layer(_draw_page)
	_dim = _layer(_draw_dim, _page)
	_dim.material = ShaderMaterial.new()
	(_dim.material as ShaderMaterial).shader = preload("res://shaders/ranked_dim.gdshader")
	_tile = ColorRect.new()
	_tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tile_mat = ShaderMaterial.new()
	_tile_mat.shader = preload("res://shaders/ranked_tile.gdshader")
	_tile.material = _tile_mat
	_tile.visible = false
	_page.add_child(_tile)
	_over = _layer(_draw_prize, _page)
	_rows = _layer(_draw_rows, _page)
	_rows.clip_contents = true
	_tip = _layer(_draw_tip)
	super._ready()

func _layer(what: Callable, parent: Control = self) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.draw.connect(what)
	parent.add_child(c)
	return c

func open(first := "rank") -> void:
	tab = first
	sound.emit("ranked:open")
	sim.ranked_do({"op": "open"})
	model = sim.ranked_view()
	_open_t = 0.0
	if _ready_view():
		_render(true)
	layout()

func close() -> void:
	sim.ranked_do({"op": "close"})
	closed.emit()

func _still() -> bool:
	return bool(GameSettings.get_value("reducedMotion"))

func _ready_view() -> bool:
	return model.get("rank") is Dictionary

## What ranked.ts told (accountTake's `ranked`).
func told(e: Dictionary) -> void:
	match str(e.what):
		"view":
			model = sim.ranked_view()
			if bool(e.get("first", false)) and _ready_view():
				_render(true)
		"board":
			model = sim.ranked_view()
			_board_t = 10.0 if _still() else 0.0
			scroll = 0.0
			_speed = 0.0
			if int(e.get("rows", 0)) > 0 and not _still():
				sound.emit("ranked:podium")
	layout()

func show_tab(to: String) -> void:
	if to == tab:
		return
	_tip_model = {}
	tab = to
	sound.emit("ranked:tab")
	if _ready_view():
		_render(true)
	layout()

func _render(animate: bool) -> void:
	_tab_t = 0.0 if animate and not _still() else 10.0
	if tab == "rank" and _tab_t == 0.0 and model.rank.get("meter") is Dictionary:
		sound.emit("ranked:fill")
	if tab == "board":
		sim.ranked_do({"op": "board"})
		model = sim.ranked_view()

func pick_week(to: String) -> void:
	if str(model.board.week) == to:
		return
	sound.emit("ranked:tab")
	_week_t = 0.0
	sim.ranked_do({"op": "board", "week": to})
	model = sim.ranked_view()
	scroll = 0.0
	layout()

func open_prize() -> void:
	if preview != null or not (model.get("board") is Dictionary) or not (model.board.get("prize") is Dictionary):
		return
	sound.emit("ranked:tab")
	_tip_model = {}
	preview = RankedPrize.new()
	preview.s = self
	preview.sim = sim
	preview.prize = model.board.prize
	preview.character = character
	preview.closed.connect(func() -> void:
		preview.queue_free()
		preview = null
		queue_redraw())
	add_child(preview)

# --- Layout ----------------------------------------------------------------------------------------

func _l() -> float:
	return maxf(16.0, safe_left)

func _r() -> float:
	return size.x - maxf(16.0, safe_right)

func _narrow() -> bool:
	return size.x <= 760.0

func _short() -> bool:
	return size.y <= 420.0

func _top() -> float:
	return maxf(8.0, safe_top)

func layout() -> void:
	if _page == null:
		return
	for c in [_page, _dim, _over, _tip]:
		c.size = size
	_view = Rect2(_l(), _top() + 54.0, _r() - _l(), size.y - _top() - 54.0 - maxf(12.0, safe_bottom))
	# The tabs in the middle of the header (never over the title).
	_tabs.clear()
	var pad := 8.0 if _narrow() else 16.0
	var px := 15.0 if _narrow() else 17.0
	var w := 0.0
	var words: Array = model.get("tabs", ["", "", ""])
	for i in 3:
		var ww := text_width(_medium, Words.upper(str(words[i])), px) + pad * 2.0
		_tabs.append([TABS[i], Words.upper(str(words[i])), Rect2(w, _top(), ww, 44.0)])
		w += ww
	var from := _l() + 56.0 + (0.0 if _narrow() else text_width(display_font(), Words.upper(str(model.get("title", ""))), 26.0)) + 12.0
	var x := maxf((_l() + _r() - w) / 2.0, from)
	for one in _tabs:
		one[2].position.x += x
		if one[0] == tab:
			var to := Vector2(one[2].position.x + minf(pad, 14.0), one[2].size.x - minf(pad, 14.0) * 2.0)
			if _bar.x < 0.0 or _still():
				_bar = to
				_bar_t = 1.0
			elif to != _bar_to:
				_bar_from = _bar
				_bar_t = 0.0
			_bar_to = to
	_rows.visible = tab == "board" and _ready_view()
	_dim.visible = tab == "rewards"
	var prize: bool = tab == "board" and _ready_view() and model.board.get("prize") is Dictionary
	_tile.visible = prize
	_over.visible = prize
	if _rows.visible:
		_lay_board()
	if preview:
		preview.layout()
	_redraw_all()

func _redraw_all() -> void:
	queue_redraw()
	for c in [_page, _dim, _over, _rows, _tip]:
		c.queue_redraw()

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var d := minf(delta, 0.04)
	var busy := _open_t < 0.3 or _tab_t < 1.4 or _board_t < 1.2 or _week_t < 0.25 or _bar_t < 1.0
	_open_t += d
	_tab_t += d
	_board_t += d
	_week_t += d
	if _bar_t < 1.0:
		_bar_t = minf(1.0, _bar_t + d / 0.45)
		_bar = _bar_to if _bar_t >= 1.0 else _bar_from.lerp(_bar_to, bezier(_bar_t, 0.34, 1.56, 0.64, 1.0))
	if absf(_speed) > 4.0 and not _dragging:
		scroll += _speed * d
		_speed *= exp(-3.2 * d)
		_clamp_scroll()
		_rows.queue_redraw()
	if not _tip_model.is_empty():
		_tip_t += d
		if _tip_t > TIP_S + 0.3:
			_tip_model = {}
		_tip.queue_redraw()
	if preview:
		return   # (the screen under it rests)
	if busy:
		_redraw_all()
	# The idle loops: the next prize floats, the weekly prize turns and bobs.
	if not _still():
		_idle += d
		if _over.visible:
			_over.queue_redraw()
		elif tab == "rewards" and _tab_t >= 0.9:
			_page.queue_redraw()
			_dim.queue_redraw()
	_place_tile()

## Motion helper: eased 0..1 of `ms` from `delay` (s), 1 when still.
func _ease(t: float, delay: float, length: float) -> float:
	return bezier(clampf((t - delay) / length, 0.0, 1.0), 0.22, 1.0, 0.36, 1.0)

func _c(c: Color) -> Color:
	return Color(c, c.a * _a)

# --- Drawing: the header -----------------------------------------------------------------------------

func _draw() -> void:
	ci = self
	set_xf(Transform2D.IDENTITY)
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)]),
		PackedColorArray([Color("1784f0"), Color("1784f0"), Color("0560d8"), Color("0560d8")]))
	for ty in ceili(size.y / 120.0):
		for tx in ceili(size.x / 120.0):
			draw_texture_rect(_tile_bg, Rect2(tx * 120.0, ty * 120.0, 120.0, 120.0), false)
	var top := _top()
	draw_rect(Rect2(0.0, 0.0, size.x, top + 48.0), DARK)
	var back := Rect2(_l() - 2.85, top + 4.0, 49.7, 36.0)
	var k := 0.9 if _press == "back" else 1.0
	set_xf(Transform2D(0.0, Vector2(k, k), 0.0, back.get_center() * (1.0 - k)))
	draw_texture_rect(_back, back.grow(4.0), false)
	set_xf(Transform2D.IDENTITY)
	if not _narrow():
		text(display_font(), Words.upper(str(model.get("title", ""))), Rect2(_l() + 56.0, top + 9.0, 300.0, 26.0), 26.0, Color.WHITE, LEFT)
	var px := 15.0 if _narrow() else 17.0
	for one in _tabs:
		text(_medium, one[1], one[2], px, YELLOW if one[0] == tab else Color.WHITE)
	draw_rect(Rect2(_bar.x, top + 44.0, _bar.y, 4.0), YELLOW)
	if model.get("season") is Dictionary:
		text(_bold, str(model.season.name), Rect2(_r() - 260.0, top + 7.9, 260.0, 15.0), 13.0, Color.WHITE, RIGHT)
		text(_bold, str(model.season.left), Rect2(_r() - 260.0, top + 22.9, 260.0, 13.2), 11.5, Color(1, 1, 1, 0.72), RIGHT)

# --- Drawing: the pages ------------------------------------------------------------------------------

func _draw_page() -> void:
	ci = _page
	set_xf(Transform2D.IDENTITY)
	_a = 1.0
	_hits.clear()
	var u := 1.0 if _still() else _ease(_open_t, 0.0, 0.26)
	_page.position.y = 14.0 * (1.0 - u)
	_page.modulate.a = u
	if not _ready_view():
		text(_bold, str(model.get("say", "")), Rect2(_view.position.x, _view.position.y + 40.0, _view.size.x, 22.0), 15.0, Color.WHITE)
		return
	match tab:
		"rank":
			_draw_rank()
		"board":
			_draw_board()
		"rewards":
			_draw_rewards()

func _draw_rank() -> void:
	var m: Dictionary = model.rank
	var vh := size.y / 100.0
	var side := clampf(46.0 * vh, 130.0, 300.0)
	var name_px := clampf(6.4 * vh, 22.0, 34.0)
	var rp_px := clampf(5.0 * vh, 18.0, 26.0)
	var h := side + 8.0 + name_px * 1.05
	if str(m.rp) != "":
		h += 8.0 + rp_px
	if m.meter is Dictionary:
		h += 8.0 + 36.0
	if str(m.note) != "":
		h += 8.0 + 19.0
	if str(m.best) != "":
		h += 8.0 + 18.0
	var wide := minf(_view.size.x, 460.0)
	var x := _view.get_center().x - wide / 2.0
	var y := _view.get_center().y - h / 2.0
	# rk-emblem-in: it drops in a size too big and settles.
	var c := Vector2(_view.get_center().x, y + side / 2.0)
	var t := clampf(_tab_t / 0.62, 0.0, 1.0)
	var k := 1.0
	var dy := 0.0
	if t < 0.6:
		var u := bezier(t / 0.6, 0.22, 1.0, 0.36, 1.0)
		k = lerpf(1.25, 0.96, u)
		dy = -0.1 * side * (1.0 - u)
		_a = u
	elif t < 1.0:
		k = lerpf(0.96, 1.0, bezier((t - 0.6) / 0.4, 0.22, 1.0, 0.36, 1.0))
	set_xf(Transform2D(0.0, Vector2(k, k), 0.0, c * (1.0 - k) + Vector2(0.0, dy)))
	RankEmblem.draw(self, m.emblem, c, side, _a, true)
	var rise := _ease(_tab_t, 0.26, 0.42)
	_a = rise
	var moved := Transform2D(0.0, Vector2(0.0, 12.0 * (1.0 - rise)))
	set_xf(moved)
	y += side + 8.0
	text(display_font(), str(m.name), Rect2(x, y, wide, name_px * 1.05), name_px, _c(Color.WHITE))
	y += name_px * 1.05 + 8.0
	if str(m.rp) != "":
		# (the points have no motion of their own)
		set_xf(Transform2D.IDENTITY)
		text(display_font(), str(m.rp), Rect2(x, y - 2.0, wide, rp_px), rp_px, YELLOW)
		set_xf(moved)
		y += rp_px + 8.0
	if m.meter is Dictionary:
		var track := Rect2(x, y, wide, 12.0)
		round_rect(track, 6.0, _c(Color(1, 1, 1, 0.25)))
		_fill_bar(track, float(m.meter.f) * _ease(_tab_t, 0.26, 0.82), _c(YELLOW))
		text(_bold, str(m.meter.label), Rect2(x, y + 17.0, wide, 19.0), 13.0, _c(Color(1, 1, 1, 0.85)))
		y += 44.0
	if str(m.note) != "":
		text(_bold, str(m.note), Rect2(x, y, wide, 19.0), 13.0, _c(Color(1, 1, 1, 0.85)))
		y += 27.0
	if str(m.best) != "":
		text(_bold, str(m.best), Rect2(x, y, wide, 18.0), 12.0, _c(Color(1, 1, 1, 0.65)))
	set_xf(Transform2D.IDENTITY)

## A bar's fill as CSS scaleX draws it in its own rounded box: the whole pill squeezed to the left, inside the track.
func _fill_bar(track: Rect2, f: float, color: Color) -> void:
	if f <= 0.002:
		return
	# (Its right end is that pill's, squeezed nearly straight; its left one is cut by the track's own round end.)
	var r := track.size.y / 2.0
	var w := track.size.x * f
	if w < r * 2.2:
		round_rect(Rect2(track.position, Vector2(w, track.size.y)), minf(r, w / 2.0), color)
		return
	var edge := PackedVector2Array()
	for i in 13:
		var up := -PI / 2.0 + PI * i / 12.0
		edge.append(Vector2(track.position.x + w - r * f * (1.0 - cos(up)), track.get_center().y + r * sin(up)))
	for i in 13:
		var up := PI / 2.0 - PI * i / 12.0
		edge.append(Vector2(track.position.x + minf(r * (1.0 - cos(up)), w - r * f * (1.0 - cos(up))), track.get_center().y + r * sin(up)))
	ci.draw_colored_polygon(edge, color)
	edge.append(edge[0])
	ci.draw_polyline(edge, color, 0.5, true)

# --- The Leaderboard -----------------------------------------------------------------------------------

func _col() -> Rect2:
	return Rect2(_view.position, Vector2((_view.size.x - 14.0) * 0.425, _view.size.y))

func _list_r() -> Rect2:
	var col := _col()
	return Rect2(col.end.x + 14.0, _view.position.y, _view.end.x - col.end.x - 14.0, _view.size.y)

func _has_me() -> bool:
	return model.board.get("me") is Dictionary or model.board.get("unplaced") is Dictionary

func _lay_board() -> void:
	var r := _list_r()
	_rows.position = Vector2(r.position.x, r.position.y + 50.0)
	_rows.size = Vector2(r.size.x, r.size.y - 50.0 - (40.0 if _has_me() else 0.0))
	var col := _col()
	var small := _narrow()
	var h := 70.0 if small else 84.0
	_prize_r = Rect2(col.position.x + 12.0, col.end.y - 12.0 - h, col.size.x - 24.0, h)
	_clamp_scroll()
	_place_tile()

func _clamp_scroll() -> void:
	if _rows.visible:
		var most := maxf(0.0, (model.board.rows as Array).size() * 40.0 - _rows.size.y)
		if scroll < 0.0 or scroll > most:
			_speed = 0.0
		scroll = clampf(scroll, 0.0, most)

func _draw_board() -> void:
	var b: Dictionary = model.board
	var col := _col()
	round_rect(col, 18.0, TRAY)
	var podium: Array = b.podium
	if not podium.is_empty():
		_draw_podium(podium, Rect2(col.position + Vector2(12.0, 10.0), Vector2(col.size.x - 24.0, (_prize_r.position.y - (14.0 if _narrow() else 17.0) if b.prize is Dictionary else col.end.y - 12.0) - col.position.y - 10.0)))
	if b.prize is Dictionary:
		_draw_prize_card()
	_draw_list(b)

func _draw_podium(spots: Array, r: Rect2) -> void:
	var vh := size.y / 100.0
	var steps := [clampf(16.0 * vh, 44.0, 76.0), clampf(12.0 * vh, 34.0, 58.0), clampf(9.0 * vh, 26.0, 44.0)]
	var w := (r.size.x - 16.0) / 3.0
	var still := _still()
	for i in 3:
		var spot: Dictionary = spots[i]
		var place := int(spot.place)
		var order := 2 if place == 1 else (1 if place == 2 else 0)
		var x := r.position.x + i * (w + 8.0)
		var step: float = steps[place - 1]
		# rk-step-up: the step grows from the floor.
		var up := 1.0 if still else _ease(_board_t, order * 0.14, 0.46)
		if up > 0.0:
			set_xf(Transform2D(Vector2(1, 0), Vector2(0, up), Vector2(0.0, r.end.y * (1.0 - up))))
			_soft_box(Rect2(x, r.end.y - step, w, step), [10.0, 10.0, 4.0, 4.0], PLACES[place - 1][0])
			text(display_font(), str(place), Rect2(x, r.end.y - step + 6.0, w, 20.0), 20.0, PLACES[place - 1][1])
		# rk-land: then they drop onto it.
		var t := 1.0 if still else clampf((_board_t - 0.26 - order * 0.14) / 0.42, 0.0, 1.0)
		var dy := 0.0
		_a = 1.0
		if t < 0.7:
			var u := bezier(t / 0.7, 0.22, 1.0, 0.36, 1.0)
			_a = u
			dy = lerpf(-16.0, 2.0, u)
		else:
			dy = 2.0 * (1.0 - bezier((t - 0.7) / 0.3, 0.22, 1.0, 0.36, 1.0))
		if _a > 0.0:
			set_xf(Transform2D(0.0, Vector2(0.0, dy)))
			var floor_y := r.end.y - step
			var fig := clampf(floor_y - r.position.y - (float(steps[0]) - step) - 31.4, 10.0, 190.0)
			var pic := _portrait(str(spot.portrait))
			if pic:
				var ph := fig * 1.12
				var pw := ph * pic.get_width() / pic.get_height()
				_page.draw_texture_rect(pic, Rect2(x + (w - pw) / 2.0, floor_y - ph, pw, ph), false, _c(Color.WHITE))
			text(_bold, fit_text(_bold, str(spot.name), 12.5, w), Rect2(x, floor_y - fig - 31.4, w, 15.6), 12.5, _c(Color.WHITE))
			text(_bold, str(spot.score), Rect2(x, floor_y - fig - 15.8, w, 13.8), 11.5, _c(Color(1, 1, 1, 0.78)))
		_a = 1.0
	set_xf(Transform2D.IDENTITY)

## The Inventory's card picture of `id` (null: none).
func _portrait(id: String) -> Texture2D:
	if id == "":
		return null
	if not _pics.has(id):
		var path := "res://ui/inventory/portraits/%s.png" % id
		_pics[id] = load(path) if ResourceLoader.exists(path) else null
	return _pics[id]

## A box with its own radius at each corner [top left, top right, bottom right, bottom left].
static var _soft := {}
func _soft_box(r: Rect2, radii: Array, color: Color) -> void:
	var key := str(radii) + color.to_html()
	if not _soft.has(key):
		var sb := StyleBoxFlat.new()
		sb.bg_color = color
		sb.corner_radius_top_left = int(radii[0])
		sb.corner_radius_top_right = int(radii[1])
		sb.corner_radius_bottom_right = int(radii[2])
		sb.corner_radius_bottom_left = int(radii[3])
		if _soft.size() > 64:
			_soft.clear()
		_soft[key] = sb
	ci.draw_style_box(_soft[key], r)

func _draw_list(b: Dictionary) -> void:
	var r := _list_r()
	round_rect(r, 18.0, Color.WHITE)
	# This week | Last week: an ink pill slides under the picked one (.2 s).
	var small := _narrow()
	var px := 11.5 if small else 12.5
	var pad := 9.0 if small else 12.0
	var one := maxf(text_width(_bold, str(b.sides[0]), px), text_width(_bold, str(b.sides[1]), px)) + pad * 2.0
	var box := Rect2(r.position + Vector2(12.0, 8.0), Vector2(one * 2.0 + 6.0, 34.0))
	round_rect(box, 17.0, Color("eef3f8"))
	var last := str(b.week) == "last"
	var u := 1.0 if _still() else _ease(_week_t, 0.0, 0.2)
	var at := u if last else 1.0 - u
	round_rect(Rect2(box.position + Vector2(3.0 + one * at, 3.0), Vector2(one, 28.0)), 14.0, RK_INK)
	for i in 2:
		var side := Rect2(box.position + Vector2(3.0 + one * i, 3.0), Vector2(one, 28.0))
		text(_bold, str(b.sides[i]), side, px, Color.WHITE if (i == 1) == last else RK_INK)
		_hits.append(["week:" + ("last" if i == 1 else "current"), side.grow(3.0)])
	text(_bold, str(b.ends), Rect2(box.end.x + 10.0, r.position.y + 17.8, r.end.x - 12.0 - box.end.x - 10.0, 14.4), 12.0, MUTED, RIGHT)
	# Your own row, pinned under the list.
	if _has_me():
		var me := Rect2(r.position.x, r.end.y - 40.0, r.size.x, 40.0)
		_soft_box(me, [0.0, 0.0, 18.0, 18.0], Color("e6f2ff"))
		var edge := PackedVector2Array([me.position, me.position + Vector2(4.0, 0.0)])
		for i in 7:
			# (the list's round corner cuts the blue edge off)
			var ex := 4.0 * (1.0 - i / 6.0)
			edge.append(Vector2(me.position.x + ex, me.end.y - 18.0 + sqrt(maxf(0.0, 18.0 * 18.0 - (18.0 - ex) * (18.0 - ex)))))
		_page.draw_colored_polygon(edge, BLUE)
		if b.me is Dictionary:
			_draw_row(b.me, me.position, me.size.x, 0.0)
			_hits.append(["tip:me", Rect2(_emblem_x(b.me, me.position.x, me.size.x) - 6.0, me.position.y, 28.0, 40.0)])
		else:
			text(_bold, "–", Rect2(me.position.x + 8.0, me.position.y + 7.0, 26.0, 26.0), 13.0, RK_INK)
			var name_w := text_width(_bold, str(b.unplaced.name), 14.0)
			text(_bold, str(b.unplaced.name), Rect2(me.position.x + 46.0, me.position.y + 10.0, name_w + 4.0, 20.0), 14.0, RK_INK, LEFT)
			var hx := me.position.x + 46.0 + name_w + 8.0
			text(_bold, fit_text(_bold, str(b.unplaced.hint), 12.0, me.end.x - 8.0 - hx), Rect2(hx, me.position.y + 11.0, me.end.x - hx, 18.0), 12.0, MUTED, LEFT)

## Where a row's emblem stands (its days beside it are as wide as they are).
func _emblem_x(row: Dictionary, x: float, w: float) -> float:
	var score := 44.0 if _narrow() else 52.0
	var days := 0.0 if _narrow() else text_width(_bold, str(row.days), 11.5) + 8.0
	return x + w - 8.0 - score - 8.0 - days - 15.84

func _draw_row(row: Dictionary, at: Vector2, w: float, down: float) -> void:
	var place := int(row.place)
	var small := _narrow()
	var score := 44.0 if small else 52.0
	var x := at.x + 8.0
	var mid := at.y + 20.0 + down
	if place <= 3:
		ci.draw_circle(Vector2(x + 13.0, mid), 13.0, _c(PLACES[place - 1][0]), true, -1.0, true)
	text(_bold, str(place), Rect2(x, mid - 13.0, 26.0, 26.0), 13.0, _c(PLACES[place - 1][1] if place <= 3 else RK_INK))
	x += 36.0 if small else 38.0
	ci.draw_circle(Vector2(x + 14.0, mid), 14.0, _c(Color("cfe6ff")), true, -1.0, true)
	var pic := _portrait(str(row.portrait))
	if pic:
		rounded_pic(pic, Rect2(x, mid - 14.0, 28.0, 28.0), 14.0, _a)
	x += 34.0 if small else 38.0
	var ex := _emblem_x(row, at.x, w)
	var fit := fit_text(_bold, str(row.name), 14.0, ex - 8.0 - x)
	text(_bold, fit, Rect2(x, mid - 10.0, ex - x, 20.0), 14.0, _c(RK_INK), LEFT)
	RankEmblem.draw(self, row.emblem, Vector2(ex + 7.92, mid - 0.5), 36.0, _a)
	if not small:
		text(_bold, str(row.days), Rect2(ex + 23.84, mid - 8.5, 120.0, 17.0), 11.5, _c(MUTED), LEFT)
	text(_bold, str(row.score), Rect2(at.x + w - 8.0 - score, mid - 11.0, score, 22.0), 15.0, _c(RK_INK), RIGHT)

func _draw_rows() -> void:
	ci = _rows
	set_xf(Transform2D.IDENTITY)
	_a = 1.0
	if not _ready_view() or tab != "board":
		return
	var b: Dictionary = model.board
	if str(b.say) != "":
		var y := 18.0
		for line in wrap_text(_bold, str(b.say), 13.0, _rows.size.x - 32.0):
			text(_bold, line, Rect2(0.0, y, _rows.size.x, 19.0), 13.0, MUTED)
			y += 19.0
		return
	var w := _rows.size.x - 8.0
	for i in (b.rows as Array).size():
		var y := i * 40.0 - scroll
		if y > _rows.size.y or y < -40.0:
			continue
		var row: Dictionary = b.rows[i]
		# rk-row-in: each slides in from the right, 35 ms after the one over it.
		var u := 1.0 if _still() else _ease(_board_t, (i if i < 12 else 0) * 0.035, 0.32)
		_a = u
		if u <= 0.0:
			continue
		set_xf(Transform2D(0.0, Vector2(14.0 * (1.0 - u), 0.0)))
		if bool(row.mine):
			_rows.draw_rect(Rect2(4.0, y, w, 40.0), _c(Color("e6f2ff")))
			_rows.draw_rect(Rect2(4.0, y, 4.0, 40.0), _c(BLUE))
		_rows.draw_rect(Rect2(4.0, y, w, 1.0), _c(Color(RK_INK, 0.07)))
		_draw_row(row, Vector2(4.0, y), w, 0.5)
	_a = 1.0
	set_xf(Transform2D.IDENTITY)

# --- The week's prize ----------------------------------------------------------------------------------

## Its entrance: [alpha, down]; it comes with the board.
func _prize_in() -> Vector2:
	if _still():
		return Vector2(1.0, 0.0)
	var t := clampf(_board_t / 0.22, 0.0, 1.0)
	if t < 0.72:
		var u := bezier(t / 0.72, 0.22, 1.0, 0.36, 1.0)
		return Vector2(u, lerpf(14.0, -2.5, u))
	return Vector2(1.0, -2.5 * (1.0 - bezier((t - 0.72) / 0.28, 0.22, 1.0, 0.36, 1.0)))

func _prize_down() -> float:
	return _prize_in().y + (3.0 if _press == "prize" else 0.0)

func _tile_r() -> Rect2:
	var side := 64.0 if _narrow() else 78.0
	return Rect2(_prize_r.position + Vector2(10.0, -3.0) if _narrow() else _prize_r.position + Vector2(12.0, -4.0), Vector2(side, side))

func _place_tile() -> void:
	if not _tile.visible or not (model.board.get("prize") is Dictionary):
		return
	var r := _tile_r()
	_tile.position = r.position + Vector2(0.0, _prize_down())
	_tile.size = r.size
	var p: Dictionary = model.board.prize
	var c := Color(str(p.color))
	_tile_mat.set_shader_parameter("box", r.size)
	_tile_mat.set_shader_parameter("px_per_css", ui_scale)
	_tile_mat.set_shader_parameter("rarity", Vector3(c.r, c.g, c.b))
	_tile_mat.set_shader_parameter("radius", 12.0 if _narrow() else 14.0)
	_tile_mat.set_shader_parameter("turn", 0.0 if _still() else fmod(_idle / 24.0, 1.0))
	_tile_mat.set_shader_parameter("disc", 1.0 if str(p.type) == "parachute" else 0.0)
	_tile_mat.set_shader_parameter("rays", 0.0 if str(p.type) == "emote" or (_still() and str(p.type) == "elimination-effect") else 1.0)
	_tile_mat.set_shader_parameter("alpha", _prize_in().x)

## The card under the tile (the page's own layer).
func _draw_prize_card() -> void:
	var r := _prize_r
	var p: Dictionary = model.board.prize
	var small := _narrow()
	var rad := 14.0 if small else 16.0
	var down := _press == "prize"
	var inn := _prize_in()
	_a = inn.x
	set_xf(Transform2D(0.0, Vector2(0.0, inn.y + (3.0 if down else 0.0))))
	round_rect(Rect2(r.position, r.size + Vector2(0.0, 0.0 if down else 3.0)), rad, _c(L_INK))
	var inner := r.grow(-2.0)
	var lip := 1.0 if down else 5.0
	round_rect(inner, rad - 2.0, _c(Color("d8e0ea")))
	round_rect(Rect2(inner.position, inner.size - Vector2(0.0, lip)), rad - 2.0, _c(Color("eef3f8") if down else Color.WHITE))
	# (the tile's ink lip)
	var tile := _tile_r()
	round_rect(Rect2(tile.position, tile.size + Vector2(0.0, 2.5)), 12.0 if small else 14.0, _c(L_INK))
	var px := 18.0 if small else 22.0
	var lpx := 10.5 if small else 12.0
	var x := tile.end.x + (11.0 if small else 14.0)
	var w := r.end.x - (12.0 if small else 16.0) - x
	var body := Rect2(r.position.y + (9.0 if small else 10.0), 49.0 if small else 60.0, 0, 0)
	var h := px * 1.06 + 2.0 + lpx * 1.2
	var y := body.position.x + (body.position.y - h) / 2.0
	text(display_font(), fit_text(display_font(), str(p.name), px, w), Rect2(x, y, w, px * 1.06), px, _c(RK_INK))
	text(_bold, fit_text(_bold, str(p.label), lpx, w), Rect2(x, y + px * 1.06 + 2.0, w, lpx * 1.2), lpx, _c(Color("4f647e")))
	_a = 1.0
	set_xf(Transform2D.IDENTITY)
	if _board_t > 0.1:
		_hits.append(["prize", r.grow(4.0)])

## Over the tile: the prize itself, the loupe, the sheen crossing the card.
func _draw_prize() -> void:
	ci = _over
	set_xf(Transform2D.IDENTITY)
	if not _ready_view() or not (model.board.get("prize") is Dictionary):
		return
	var p: Dictionary = model.board.prize
	var still := _still()
	var small := _narrow()
	var tile := _tile_r()
	var base := Transform2D(0.0, Vector2(0.0, _prize_down()))
	# rk-prize-pop, then its own idle loop.
	var pt := 1.0 if still else clampf((_board_t - 0.12) / 0.32, 0.0, 1.0)
	var k := 1.0
	var a := _prize_in().x
	if pt < 0.65:
		var u := bezier(pt / 0.65, 0.22, 1.0, 0.36, 1.0)
		k = lerpf(0.6, 1.08, u)
		a *= u
	elif pt < 1.0:
		k = lerpf(1.08, 1.0, bezier((pt - 0.65) / 0.35, 0.22, 1.0, 0.36, 1.0))
	var t := maxf(0.0, _board_t - 0.44)
	var wave := 0.0 if still else 0.5 - 0.5 * cos(TAU * fmod(t, 2.6) / 2.6)
	var inside := tile.grow(-2.0)
	match str(p.type):
		"elimination-effect":
			var art := tile.grow(-5.0)
			art.position.y -= 4.0 * wave
			# (its box cuts the top off when it floats past the edge)
			var cut := maxf(0.0, inside.position.y - art.position.y)
			var tex := _pic("res://ui/effects/%s.webp" % p.id)
			if tex:
				var ts := tex.get_size()
				var s_ := maxf(art.size.x / ts.x, art.size.y / ts.y)
				var src := Rect2((ts - art.size / s_) / 2.0 + Vector2(0.0, cut / s_), (art.size - Vector2(0.0, cut)) / s_)
				var c := tile.get_center() + Vector2(0.0, 0.05 * art.size.y)
				set_xf(base * Transform2D(0.0, Vector2(k, k), 0.0, c * (1.0 - k)))
				rounded_pic(tex, Rect2(art.position + Vector2(0.0, cut), art.size - Vector2(0.0, cut)), 6.5 if small else 8.0, a, src)
		"parachute":
			if not still:
				var sh := Rect2(inside.position + inside.size * Vector2(0.22, 0.8), inside.size * Vector2(0.56, 0.11))
				_ellipse(sh, Vector2(lerpf(1.0, 0.84, wave), lerpf(1.0, 0.8, wave)), Color(DARK, 0.24 * lerpf(1.0, 0.72, wave) * a), base)
			var tex := _pic("res://ui/parachutes-top/%s.png" % p.id)
			if tex:
				var box := Rect2(tile.position + tile.size * Vector2(-0.09, -0.1136), tile.size * 1.18)
				var c := box.position + box.size * Vector2(0.5, 0.65)
				set_xf(base * Transform2D(0.0, Vector2(k, k), 0.0, c * (1.0 - k) + Vector2(0.0, -7.0 * wave * k)))
				_cutout(tex, box, a)
		"emote":
			var tex := _pic("res://ui/emotes/%s/%s.png" % [character, p.id])
			if tex == null:
				tex = _pic("res://ui/emotes/rex/%s.png" % p.id)
			if tex:
				var c := inside.position + inside.size * Vector2(0.5, 0.6)
				set_xf(base * Transform2D(0.0, Vector2(k, k), 0.0, c * (1.0 - k)))
				rounded_pic(tex, inside, 10.0 if small else 12.0, a)
	# The loupe on the tile's corner: it pops in, then nods now and then.
	var lt := 1.0 if still else clampf((_board_t - 0.21) / 0.26, 0.0, 1.0)
	var lk := 1.0
	if lt < 0.68:
		lk = 1.16 * bezier(lt / 0.68, 0.22, 1.0, 0.36, 1.0)
	elif lt < 1.0:
		lk = lerpf(1.16, 1.0, bezier((lt - 0.68) / 0.32, 0.22, 1.0, 0.36, 1.0))
	var turn := 0.0
	if not still and _board_t > 2.6:
		var u := fmod(_board_t - 2.6, 6.0) / 6.0 * 100.0
		var keys := [[0.0, 1.0, 0.0], [1.7, 1.12, -6.0], [3.6, 1.12, 6.0], [5.2, 1.05, -3.0], [6.8, 1.0, 0.0]]
		for i in 4:
			if u >= keys[i][0] and u < keys[i + 1][0]:
				var e := ease_in_out((u - keys[i][0]) / (keys[i + 1][0] - keys[i][0]))
				lk = lerpf(keys[i][1], keys[i + 1][1], e)
				turn = deg_to_rad(lerpf(keys[i][2], keys[i + 1][2], e))
	var side := 21.0 if small else 24.0
	var m := tile.end + Vector2(5.0 - side / 2.0, 4.0 - side / 2.0)
	if lk > 0.0:
		set_xf(base * Transform2D(turn, Vector2(lk, lk), 0.0, m))
		_over.draw_circle(Vector2(0.0, 2.0), side / 2.0, L_INK, true, -1.0, true)
		_over.draw_circle(Vector2.ZERO, side / 2.0, L_INK, true, -1.0, true)
		_over.draw_circle(Vector2.ZERO, side / 2.0 - 2.0, Color("eef3f8") if _press == "prize" else Color.WHITE, true, -1.0, true)
		var g := (11.5 if small else 13.0) / 20.0
		var o := Vector2(-10.0, -10.0) * g
		_over.draw_arc(o + Vector2(8.5, 8.5) * g, 4.8 * g, 0.0, TAU, 32, L_INK, 2.6 * g, true)
		_over.draw_line(o + Vector2(11.9, 11.9) * g, o + Vector2(16.2, 16.2) * g, L_INK, 2.6 * g, true)
		for e in [Vector2(11.9, 11.9), Vector2(16.2, 16.2)]:
			_over.draw_circle(o + e * g, 1.3 * g, L_INK, true, -1.0, true)
	# rk-prize-sheen: two pale bands cross the card in the last fifth of every 5 s.
	if not still and _board_t > 1.5:
		var u := fmod(_board_t - 1.5, 5.0) / 5.0
		if u > 0.8 and u < 0.97:
			var inner := _prize_r.grow(-2.0)
			var band := inner.size.x * 0.2
			var bx := inner.position.x + lerpf(-1.8, 6.2, ease_in_out((u - 0.8) / 0.17)) * band
			set_xf(base)
			var clip := _rounded_points(inner, 12.0)
			for part in [[0.0, 0.64, 0.46], [0.765, 1.0, 0.34]]:
				var lean := tan(deg_to_rad(22.0)) * inner.size.y * 0.8
				var x0 := bx + band * float(part[0])
				var x1 := bx + band * float(part[1])
				var quad := PackedVector2Array([Vector2(x0 + lean, inner.position.y - inner.size.y * 0.3), Vector2(x1 + lean, inner.position.y - inner.size.y * 0.3), Vector2(x1 - lean, inner.end.y + inner.size.y * 0.3), Vector2(x0 - lean, inner.end.y + inner.size.y * 0.3)])
				for piece in Geometry2D.intersect_polygons(quad, clip):
					_over.draw_colored_polygon(piece, Color(1, 1, 1, part[2]))
	set_xf(Transform2D.IDENTITY)

func _pic(path: String) -> Texture2D:
	if not _pics.has(path):
		_pics[path] = load(path) if ResourceLoader.exists(path) else null
	return _pics[path]

## A cut-out picture whole in `box`, its hard shadow 3 px under it.
func _cutout(tex: Texture2D, box: Rect2, a: float) -> void:
	var s_ := minf(box.size.x / tex.get_width(), box.size.y / tex.get_height())
	var sz := tex.get_size() * s_
	var r := Rect2(box.get_center() - sz / 2.0, sz)
	ci.draw_texture_rect(tex, Rect2(r.position + Vector2(0.0, 3.0), r.size), false, Color(0, 0, 0, 0.3 * a))
	ci.draw_texture_rect(tex, r, false, Color(1, 1, 1, a))

func _ellipse(r: Rect2, by: Vector2, color: Color, base: Transform2D) -> void:
	set_xf(base * Transform2D(0.0, Vector2(by.x, by.y * r.size.y / r.size.x), 0.0, r.get_center()))
	ci.draw_circle(Vector2.ZERO, r.size.x / 2.0, color, true, -1.0, true)

static func _rounded_points(r: Rect2, rad: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for c in [[r.position + Vector2(rad, rad), PI], [Vector2(r.end.x - rad, r.position.y + rad), PI * 1.5], [r.end - Vector2(rad, rad), 0.0], [Vector2(r.position.x + rad, r.end.y - rad), PI / 2.0]]:
		for i in 7:
			var at: float = float(c[1]) + PI / 2.0 * i / 6.0
			pts.append((c[0] as Vector2) + Vector2(cos(at), sin(at)) * rad)
	return pts

# --- Rewards ---------------------------------------------------------------------------------------------

var _reward_cards: Array = []     # [Rect2, name lines, emblem centre, emblem side]

func _draw_rewards() -> void:
	var m: Dictionary = model.rewards
	var small := _narrow()
	var short := _short()
	var gap := 5.0 if small else 8.0
	var w := (_view.size.x - gap * 7.0) / 8.0
	var pad := Vector3(9.0, 3.0, 6.0) if short else (Vector3(10.0, 3.0, 8.0) if small else Vector3(12.0, 6.0, 10.0))
	var row := 3.0 if short else 6.0
	var vh := size.y / 100.0
	var side := clampf(10.0 * vh, 34.0, 56.0) if short else clampf(13.0 * vh, 40.0, 72.0)
	var npx := 11.5 if small else 13.0
	# The cards are as tall as the tallest.
	var h := 0.0
	var names: Array = []
	for step in m.steps:
		var lines := wrap_text(_bold, str(step.name), npx, w - pad.y * 2.0)
		names.append(lines)
		var coins := 19.0 if not small else 17.0
		var loot := (coins if str(step.coins) != "" else 0.0) + (3.0 + coins if str(step.gems) != "" else 0.0)
		h = maxf(h, pad.x + side + row + lines.size() * npx * 1.15 + row + (loot if short else maxf(38.0, loot)) + pad.z)
	var lead_h := 17.0 if short else 19.0
	var how := _how_height(m)
	var between := 6.0 if short else 10.0
	var y := _view.get_center().y - (lead_h + h + how + between * 2.0) / 2.0
	var rule_px := 13.0 if short else 15.0
	text(_bold, str(m.rule), Rect2(_view.position.x, y, _view.size.x, rule_px * 1.2), rule_px, Color.WHITE, LEFT)
	if text_width(_bold, str(m.rule), rule_px) + text_width(_bold, str(m.ends), 11.5) + 12.0 <= _view.size.x:
		text(_bold, str(m.ends), Rect2(_view.position.x, y + (0.0 if short else 1.6), _view.size.x, 17.0), 11.5, Color(1, 1, 1, 0.85), RIGHT)
	y += lead_h + between
	_reward_cards.clear()
	for i in 8:
		var step: Dictionary = m.steps[i]
		var state := str(step.state)
		var rise := _ease(_tab_t, i * 0.05, 0.38)
		_a = rise
		set_xf(Transform2D(0.0, Vector2(0.0, 12.0 * (1.0 - rise))))
		var r := Rect2(_view.position.x + i * (w + gap), y, w, h)
		match state:
			"current":
				round_rect(r, 16.0, _c(BLUE))
				round_rect(r.grow(-3.0), 13.0, _c(Color.WHITE))
			"next":
				round_rect(r, 16.0, _c(Color(1, 1, 1, 0.86)))
				_page.draw_polyline(_rounded_line(r.grow(-1.0), 15.0), _c(Color(1, 1, 1, 0.9)), 2.0, true)
			_:
				round_rect(r, 16.0, _c(Color(1, 1, 1, 0.72)))
		var c := Vector2(r.get_center().x, y + pad.x + side / 2.0)
		if state == "next" and not _still() and _tab_t > 0.9:
			c.y -= 4.0 * (0.5 - 0.5 * cos(TAU * fmod(_tab_t - 0.9, 2.4) / 2.4))
		if state == "locked":
			_reward_cards.append([step.emblem, c, side, rise])
		else:
			_small_emblem(step.emblem, c, side, _a)
		var ty := y + pad.x + side + row
		for line in names[i]:
			text(_bold, line, Rect2(r.position.x, ty, w, npx * 1.15), npx, _c(RK_INK))
			ty += npx * 1.15
		ty += row
		if state == "reached":
			_a *= 0.5
		for pair in [["coins", _coin], ["gems", _gem]]:
			var n := str(step[pair[0]])
			if n == "":
				continue
			var nw := text_width(_bold, n, npx)
			var cx := r.get_center().x - (19.0 + nw) / 2.0
			var ch := 17.0 if small else 19.0
			_page.draw_texture_rect(pair[1], Rect2(cx, ty + (ch - 16.0) / 2.0, 16.0, 16.0), false, _c(Color.WHITE))
			text(_bold, n, Rect2(cx + 19.0, ty, nw + 4.0, ch), npx, _c(RK_INK), LEFT)
			ty += ch + 3.0
		_a = rise
		if str(step.tag) != "":
			var next := state == "next"
			var word := str(step.tag) if next else Words.upper(str(step.tag))
			var tw := text_width(_bold, word, 10.0) + 16.0
			var tag := Rect2(r.get_center().x - tw / 2.0, y - 8.0, tw, 16.0)
			round_rect(tag, 8.0, _c(Color.WHITE if next else BLUE))
			text(_bold, word, tag, 10.0, _c(BLUE if next else Color.WHITE))
	_a = 1.0
	set_xf(Transform2D.IDENTITY)
	_draw_how(m, Rect2(_view.position.x, y + h + between, _view.size.x, how))

func _draw_dim() -> void:
	ci = _dim
	set_xf(Transform2D.IDENTITY)
	if tab != "rewards":
		return
	for one in _reward_cards:
		set_xf(Transform2D(0.0, Vector2(0.0, 12.0 * (1.0 - float(one[3])))))
		_small_emblem(one[0], one[1], one[2], one[3])
	set_xf(Transform2D.IDENTITY)

## The ladder's emblems are made at 64 px and shown smaller, Captain's dock with them.
func _small_emblem(rank: Dictionary, c: Vector2, side: float, a: float) -> void:
	var xf := base_xf
	var k := side / 64.0
	set_xf(xf * Transform2D(0.0, Vector2(k, k), 0.0, c))
	RankEmblem.draw(self, rank, Vector2.ZERO, 64.0, a)
	set_xf(xf)

static func _rounded_line(r: Rect2, rad: float) -> PackedVector2Array:
	var pts := _rounded_points(r, rad)
	pts.append(pts[0])
	return pts

## [head height, whether its sentence goes on a second line]
func _how_head(m: Dictionary) -> Array:
	var px := 14.0 if _short() else 16.0
	var pad := 10.0 if _short() else 12.0
	var fits := text_width(_bold, str(m.title), px) + 12.0 + text_width(_bold, str(m.lead), 12.5) <= _view.size.x - pad * 2.0
	return [20.0 if fits else 38.0, not fits]

func _how_height(m: Dictionary) -> float:
	var short := _short()
	var h: float = (16.0 if short else 22.0) + float(_how_head(m)[0])
	h += 6.0 + _sum_h(m) + 6.0 + 17.65 if short else 8.0 + _sum_h(m) + 8.0 + 20.95
	if str(m.note) != "":
		h += (6.0 if short else 8.0) + 15.0
	return h

## A term's width, and the sum's height (a value too long for its box goes on a second line).
func _term_w(m: Dictionary) -> float:
	var ops := 0.0
	for one in m.sum:
		if one.has("op"):
			ops += text_width(_bold, str(one.op), 20.0)
	return (_view.size.x - (20.0 if _short() else 24.0) - 36.0 - ops) / 4.0

func _sum_h(m: Dictionary) -> float:
	var lines := 1
	var iw := _term_w(m) - (16.0 if _short() else 20.0)
	for one in m.sum:
		if one.has("value"):
			lines = maxi(lines, wrap_text(_bold, str(one.value), 14.0, iw + 0.5).size())
	return 12.6 + 16.8 * lines + (8.0 if _short() else 12.0)

## Standing + eliminations - entry = your points, and the two rules that limit a loss.
func _draw_how(m: Dictionary, r: Rect2) -> void:
	var short := _short()
	round_rect(r, 16.0, TRAY)
	var pad := Vector2(10.0, 7.0) if short else Vector2(12.0, 10.0)
	var x := r.position.x + pad.x
	var w := r.size.x - pad.x * 2.0
	var y := r.position.y + pad.y
	var tpx := 14.0 if short else 16.0
	var head := _how_head(m)
	text(_bold, str(m.title), Rect2(x, y, w, 20.0), tpx, Color.WHITE, LEFT)
	var lx := x if head[1] else x + text_width(_bold, str(m.title), tpx) + 12.0
	text(_bold, fit_text(_bold, str(m.lead), 12.5, r.end.x - pad.x - lx), Rect2(lx, y + (20.0 if head[1] else 2.6), w, 16.25), 12.5, Color(1, 1, 1, 0.88), LEFT)
	y += float(head[0]) + (6.0 if short else 8.0)
	var u := _ease(_tab_t, 0.42, 0.34)
	_a = u
	set_xf(Transform2D(0.0, Vector2(0.0, 12.0 * (1.0 - u))))
	var tw := _term_w(m)
	var tp := Vector2(8.0, 4.0) if short else Vector2(10.0, 6.0)
	var th := _sum_h(m)
	var cx := x
	for one in m.sum:
		if one.has("op"):
			var ow := text_width(_bold, str(one.op), 20.0)
			text(_bold, str(one.op), Rect2(cx - 4.0, y + th / 2.0 - 10.0, ow + 8.0, 20.0), 20.0, _c(Color.WHITE))
			cx += ow + 6.0
			continue
		var total := str(one.kind) == "total"
		var iw := tw - tp.x * 2.0
		var lines := wrap_text(_bold, str(one.value), 14.0, iw + 0.5)
		var bh := 12.6 + 16.8 * lines.size() + tp.y * 2.0
		var by := y + (th - bh) / 2.0
		round_rect(Rect2(cx, by, tw, bh), 10.0, _c(RK_INK if total else Color.WHITE))
		text(_bold, _fit_spaced(Words.upper(str(one.label)), 10.5, 0.315, iw), Rect2(cx + tp.x, by + tp.y, iw, 12.6), 10.5, _c(Color(1, 1, 1, 0.85) if total else MUTED), LEFT, 0.0, 0.0, INK, 0.315)
		for i in lines.size():
			text(_bold, lines[i], Rect2(cx + tp.x, by + tp.y + 12.6 + 16.8 * i, iw + 6.0, 16.8), 14.0, _c(Color.WHITE if total else (Color("d9354a") if str(one.kind) == "entry" else RK_INK)), LEFT)
		cx += tw + 6.0
	y += th + (6.0 if short else 8.0)
	var spx := 10.5 if short else 11.5
	var sx := x
	for rule in m.safe:
		var sw := text_width(_bold, str(rule), spx) + (14.0 if short else 20.0)
		var pill := Rect2(sx, y, sw, 17.65 if short else 20.95)
		round_rect(pill, pill.size.y / 2.0, _c(Color(1, 1, 1, 0.16)))
		text(_bold, str(rule), pill, spx, _c(Color.WHITE))
		sx += sw + (4.0 if short else 6.0)
	_a = 1.0
	set_xf(Transform2D.IDENTITY)
	if str(m.note) != "":
		text(_bold, str(m.note), Rect2(x, r.end.y - (9.0 if short else 12.0) - 15.0, w, 15.0), 11.5, Color(1, 1, 1, 0.85), LEFT)

func _fit_spaced(s: String, px: float, sp: float, w: float) -> String:
	if text_width(_bold, s, px, sp) <= w + 0.5:
		return s
	while s.length() > 1 and text_width(_bold, s + "…", px, sp) > w:
		s = s.left(-1)
	return s.strip_edges(false) + "…"

# --- The rank's name over a tapped emblem ------------------------------------------------------------------

func _show_tip(label: String, anchor: Rect2) -> void:
	_tip_model = {"label": label, "at": anchor}
	_tip_t = 0.0
	_tip.queue_redraw()

func _hide_tip() -> void:
	if not _tip_model.is_empty() and _tip_t < TIP_S:
		_tip_t = TIP_S

func _draw_tip() -> void:
	if _tip_model.is_empty():
		return
	ci = _tip
	var w := text_width(_bold, str(_tip_model.label), 13.5) + 22.0
	var h := 12.0 + 15.5
	var at: Rect2 = _tip_model.at
	var c := at.get_center().x
	var x := maxf(8.0, minf(c - w / 2.0, size.x - w - 8.0))
	var below := at.position.y < h + 14.0
	var box := Rect2(x, at.end.y + 8.0 if below else at.position.y - h - 8.0, w, h)
	var out := _tip_t > TIP_S
	var a := 1.0 - ease_in(clampf((_tip_t - TIP_S) / 0.28, 0.0, 1.0)) if out else ease_out(clampf(_tip_t / 0.14, 0.0, 1.0))
	var m := 0.0
	if not _still():
		m = ease_in(clampf((_tip_t - TIP_S) / 0.28, 0.0, 1.0)) if out else 1.0 - _ease(_tip_t, 0.0, 0.22)
	if a <= 0.0:
		return
	var k := lerpf(1.0, 0.94, m)
	set_xf(Transform2D(0.0, Vector2(k, k), 0.0, box.get_center() * (1.0 - k) + Vector2(0.0, (-5.0 if below else 5.0) * m)))
	for i in 4:
		# (0 6px 16px rgb(10 18 34 / .3): a soft edge in four steps)
		round_rect(Rect2(box.position + Vector2(0.0, 6.0), box.size).grow(8.0 - i * 4.0), 14.0 - i, Color(10.0 / 255.0, 18.0 / 255.0, 34.0 / 255.0, 0.075 * a))
	round_rect(box, 10.0, Color(RK_INK, a))
	var ax := x + clampf(c - x, 12.0, w - 12.0)
	var ay := box.position.y if below else box.end.y
	var d := -6.0 if below else 6.0
	_tip.draw_colored_polygon(PackedVector2Array([Vector2(ax - 6.0, ay), Vector2(ax + 6.0, ay), Vector2(ax, ay + d)]), Color(RK_INK, a))
	text(_bold, str(_tip_model.label), box, 13.5, Color(1, 1, 1, a))
	set_xf(Transform2D.IDENTITY)

# --- Input --------------------------------------------------------------------------------------------------

func hit(p: Vector2) -> String:
	if Rect2(_l() - 6.0, _top(), 56.0, 46.0).has_point(p):
		return "back"
	for one in _tabs:
		if (one[2] as Rect2).grow_individual(0, 2, 0, 4).has_point(p):
			return "tab:" + str(one[0])
	for one in _hits:
		if (one[1] as Rect2).has_point(p):
			return one[0]
	if _rows.visible and Rect2(_rows.position, _rows.size).has_point(p):
		var i := int((p.y - _rows.position.y + scroll) / 40.0)
		if i >= 0 and i < (model.board.rows as Array).size():
			var ex := _rows.position.x + _emblem_x(model.board.rows[i], 4.0, _rows.size.x - 8.0)
			if absf(p.x - ex - 7.92) < 16.0:
				return "tip:%d" % i
		return "rows"
	return ""

func _gui_input(event: InputEvent) -> void:
	var p := Vector2.ZERO
	if event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION):
		p = event.position
		accept_event()
		if preview:
			preview.press(p, event.pressed)
			return
		if event.pressed:
			_press = hit(p)
			_press_at = p
			_last_y = p.y
			_last_ms = Time.get_ticks_msec()
			_dragging = false
			_speed = 0.0
		else:
			var was := _press
			_press = ""
			if _dragging:
				if Time.get_ticks_msec() - _last_ms > 80:
					_speed = 0.0
				_dragging = false
			elif was != "" and hit(p) == was:
				tap(was)
			else:
				_hide_tip()
		_redraw_all()
	elif event is InputEventScreenDrag or (event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION):
		p = event.position
		accept_event()
		if preview:
			preview.drag(p)
			return
		if not (_press == "rows" or _press.begins_with("tip:")) or not _rows.visible:
			return
		if not _dragging and absf(p.y - _press_at.y) > 6.0:
			_dragging = true
			_last_y = p.y
			_hide_tip()
		if _dragging:
			var now := Time.get_ticks_msec()
			var dy := _last_y - p.y
			scroll += dy
			_speed = lerpf(_speed, dy / maxf(0.008, (now - _last_ms) / 1000.0), 0.6)
			_clamp_scroll()
			_last_y = p.y
			_last_ms = now
			_rows.queue_redraw()

func tap(what: String) -> void:
	if not what.begins_with("tip:"):
		_hide_tip()
	if what == "back":
		close()
	elif what.begins_with("tab:"):
		show_tab(what.substr(4))
	elif what.begins_with("week:"):
		pick_week(what.substr(5))
	elif what == "prize":
		open_prize()
	elif what == "tip:me":
		var r := _list_r()
		var ex := _emblem_x(model.board.me, r.position.x, r.size.x)
		_show_tip(str(model.board.me.rank), Rect2(ex, r.end.y - 38.0, 15.84, 36.0))
	elif what.begins_with("tip:"):
		var i := int(what.substr(4))
		var row: Dictionary = model.board.rows[i]
		var ex := _rows.position.x + _emblem_x(row, 4.0, _rows.size.x - 8.0)
		_show_tip(str(row.rank), Rect2(ex, _rows.position.y + i * 40.0 - scroll + 2.5, 15.84, 36.0))
