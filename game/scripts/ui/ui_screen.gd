# A full-screen page laid out in the live game's CSS pixels: the node is scaled by ui_scale (points
# per CSS px: the phone's own scale; on a Mac a landscape phone's 390 pt height), and the safe area
# is read as the CSS reads env(safe-area-inset-*) and --safe-left/--safe-right (viewport.ts: only
# the notch's side keeps its inset). Text is drawn at the screen's real pixel size (sharp), boxes
# captured from the live page are drawn as 9-slices (tools/ref/live-shots.mjs captureBoxes).
class_name UiScreen
extends Control

const INK := Color("0f2140")
const GOLD_TEXT := Color("ffd23a")

var ui_scale := 1.0
## How much bigger the item being drawn on (`ci`) is shown than this node (a zoomed strip): its letters
## are made at that size too, so they stay sharp.
var ci_zoom := 1.0
## Safe-area insets in CSS px.
var safe_left := 0.0
var safe_right := 0.0
var safe_top := 0.0
var safe_bottom := 0.0
## env(safe-area-inset-left/right) before the notch-side rule (both sides on iOS).
var env_left := 0.0
var env_right := 0.0

static var _display: FontFile
## Where the helpers draw (this node by default).
var ci: CanvasItem = self
## The transform the helpers draw under (CSS px; animations set it with set_xf).
var base_xf := Transform2D.IDENTITY

func set_xf(xf: Transform2D) -> void:
	base_xf = xf
	ci.draw_set_transform_matrix(xf)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	get_viewport().size_changed.connect(_relayout)
	_relayout()

static func display_font() -> FontFile:
	if _display == null:
		_display = load("res://ui/rumble-display.woff2")
	return _display

func _relayout() -> void:
	var px := get_viewport().get_visible_rect().size
	ui_scale = css_scale(px)
	scale = Vector2(ui_scale, ui_scale)
	position = Vector2.ZERO
	size = px / ui_scale
	var safe := DisplayServer.get_display_safe_area() if OS.has_feature("mobile") else Rect2i(Vector2i.ZERO, Vector2i(px))
	if safe.size.x > 0 and safe.size.y > 0:
		env_left = maxf(0.0, safe.position.x) / ui_scale
		env_right = maxf(0.0, px.x - safe.end.x) / ui_scale
		safe_top = maxf(0.0, safe.position.y) / ui_scale
		safe_bottom = maxf(0.0, px.y - safe.end.y) / ui_scale
	else:
		env_left = 0.0
		env_right = 0.0
		safe_top = 0.0
		safe_bottom = 0.0
	var notch := notch_side()
	var dev := dev_insets()
	if dev.size() == 4:
		# Dev (Mac): a phone's insets as given, as tools/ref/live-shots.mjs INSETS lays out the live page.
		env_left = dev[0]
		env_right = dev[1]
		safe_top = dev[2]
		safe_bottom = dev[3]
		notch = ""
	safe_left = env_left if notch != "right" else 0.0
	safe_right = env_right if notch != "left" else 0.0
	layout()
	queue_redraw()

## Dev memory check: per font, its size caches (each pixel size + outline size keeps its own glyph
## atlas for good), their texture pages, and those pages' bytes.
static func font_report() -> String:
	var parts: PackedStringArray = []
	for path in ["res://ui/rumble-display.woff2", "res://ui/mplus-rounded-1c-700-latin.woff2", "res://ui/mplus-rounded-1c-500-latin.woff2"]:
		if not ResourceLoader.has_cached(path):
			continue
		var f: FontFile = load(path)
		var sizes := 0
		var pages := 0
		var bytes := 0
		for c in f.get_cache_count():
			var list := f.get_size_cache_list(c)
			sizes += list.size()
			for sz in list:
				var n := f.get_texture_count(c, sz)
				pages += n
				for t in n:
					var img := f.get_texture_image(c, sz, t)
					if img:
						bytes += img.get_data_size()
		parts.append("%s %d sizes %d pages %.1f MB" % [path.get_file().get_basename().left(14), sizes, pages, bytes / 1048576.0])
		if "--font-sizes" in DevArgs.list():
			var shown: PackedStringArray = []
			for c in f.get_cache_count():
				shown.append("cache%d:" % c)
				for sz in f.get_size_cache_list(c):
					shown.append("%dx%d(%dp)" % [sz.x, sz.y, f.get_texture_count(c, sz)])
			parts.append("  [" + " ".join(shown) + "]")
	return ", ".join(parts)

## Points per CSS px: the phone's own scale. A tablet (600 points or more on its short side) shows the
## game as a phone does, only bigger: 844 CSS px wide (live: the script in index.html's head). On a
## Mac the window is a landscape phone 390 CSS px tall, or a tablet when it has a tablet's shape
## (dev: --css-height=393 for an iPhone 15).
static func css_scale(px: Vector2) -> float:
	if OS.has_feature("mobile"):
		var dpr := DisplayServer.screen_get_scale()
		if minf(px.x, px.y) / dpr >= 600.0:
			return maxf(px.x, px.y) / 844.0
		return dpr
	for arg in DevArgs.list():
		if arg.begins_with("--css-height="):
			return px.y / float(arg.substr(13))
	if px.x / px.y < 1.6:
		return px.x / 844.0
	return px.y / 390.0

## Dev: --insets=left,right,top,bottom (CSS px), e.g. an iPhone 15 notch-left 59,0,0,21.
static func dev_insets() -> PackedFloat64Array:
	for arg in DevArgs.list():
		if arg.begins_with("--insets="):
			var out := PackedFloat64Array()
			for v in arg.substr(9).split(","):
				out.append(float(v))
			return out
	return PackedFloat64Array()

## viewport.ts notchSide: the notch is on the left in landscape, on the right in landscape reversed.
static func notch_side() -> String:
	match DisplayServer.screen_get_orientation():
		DisplayServer.SCREEN_LANDSCAPE:
			return "left"
		DisplayServer.SCREEN_REVERSE_LANDSCAPE:
			return "right"
	return ""

## Override: place things (CSS px) after a resize.
func layout() -> void:
	pass

# --- Drawing helpers (CSS px) -------------------------------------------------------------------

## Text in `box`, vertically centred on the font's line. stroke: px each way in INK (CSS text-shadow
## rings, or -webkit-text-stroke halved); drop: the extra shadow below (0 none).
func text(font: Font, s: String, box: Rect2, size_px: float, color: Color, align := HORIZONTAL_ALIGNMENT_CENTER,
		stroke := 0.0, drop := 0.0, edge := INK, spacing := 0.0, drop_color := Color(0, 0, 0, 0)) -> void:
	var k := ui_scale * ci_zoom
	var f := font
	var sp := spacing * k   # letter-spacing in screen px, fractions kept (as the browser lays it out)
	var fs := int(round(size_px * k))
	var ascent := f.get_ascent(fs)
	var descent := f.get_descent(fs)
	var base := Vector2(box.position.x * k, box.position.y * k + (box.size.y * k - (ascent + descent)) / 2.0 + ascent)
	var width := box.size.x * k
	ci.draw_set_transform_matrix(base_xf * Transform2D(0.0, Vector2.ONE / k, 0.0, Vector2.ZERO))
	var outline := outline_size(stroke * k)
	var dc := drop_color if drop_color.a > 0.0 else edge
	if drop > 0.0:
		_string(f, base + Vector2(0, drop * k), s, align, width, fs, outline, dc, sp)
	if outline > 0:
		_string(f, base, s, align, width, fs, outline, edge, sp)
	_string(f, base, s, align, width, fs, 0, color, sp)
	ci.draw_set_transform_matrix(base_xf)

## Godot's outline size for an edge `px` wide all round: its stroker takes a quarter of the size as the
## radius (text_server_adv: outline_size * 16 in 1/64 px). A CSS text-stroke or a canvas lineWidth of W
## shows W / 2 of edge. `drop` in text() moves the edge too: live's --text-stroke-2 (2 px, 0 4px) is 2.0, 2.0.
static func outline_size(px: float) -> int:
	return int(round(px * 4.0))

## One string (outlined when `outline` > 0). Letter-spaced text is drawn glyph by glyph from the
## font itself: a FontVariation per spacing kept its own copy of every glyph atlas (the display
## font held three identical sets, 40 MB).
func _string(f: Font, at: Vector2, s: String, align: HorizontalAlignment, width: float, fs: int, outline: int, color: Color, sp: float) -> void:
	var parts := foreign_runs(f, s)
	if not parts.is_empty():
		var x0 := at.x
		if align == HORIZONTAL_ALIGNMENT_CENTER:
			x0 += (width - _mixed_width(f, parts, fs, sp)) / 2.0
		elif align == HORIZONTAL_ALIGNMENT_RIGHT:
			x0 += width - _mixed_width(f, parts, fs, sp)
		for part in parts:
			if part[1]:
				var g := foreign_glyphs(part[0], fs)
				if outline == 0 and g.has("tex"):
					ci.draw_texture(g.tex, Vector2(x0 - 2.0, at.y - g.ascent), Color(color if g.plain else Color.WHITE, color.a))
				x0 += float(g.get("advance", 0.0)) + sp
			else:
				_string(f, Vector2(x0, at.y), part[0], HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs, outline, color, sp)
				x0 += _plain_width(f, part[0], fs, sp)
		return
	if sp == 0.0:
		if outline > 0:
			ci.draw_string_outline(f, at, s, align, width, fs, outline, color)
		else:
			ci.draw_string(f, at, s, align, width, fs, color)
		return
	var total := _spaced_width(f, s, fs, sp)
	var x := at.x
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		x += (width - total) / 2.0
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		x += width - total
	for i in s.length():
		var ch := s[i]
		if outline > 0:
			ci.draw_char_outline(f, Vector2(x, at.y), ch, fs, outline, color)
		else:
			ci.draw_char(f, Vector2(x, at.y), ch, fs, color)
		x += f.get_char_size(s.unicode_at(i), fs).x + sp

# --- Characters the game's fonts don't have (emoji, ticks, other scripts) ---------------------------------
# The fonts' "system fallback" is off: Godot would read the system's whole font file into memory for one
# emoji (180 MB). The system's own text engine draws just those characters (native/src/native_text.cpp).

static var _runs := {}
static var _glyphs := {}

## `s` cut into [text, foreign] pieces; [] when the font has every character (nearly always).
static func foreign_runs(f: Font, s: String) -> Array:
	var key := [f.get_instance_id(), s]
	if _runs.has(key):
		return _runs[key]
	if _runs.size() > 3000:
		_runs.clear()
	var out := []
	var any := false
	for i in s.length():
		var c := s.unicode_at(i)
		# (Joiners and variation selectors belong to the emoji before them.)
		var joins := c == 0x200D or (c >= 0xFE00 and c <= 0xFE0F)
		var foreign := joins if joins else c > 0x7F and not f.has_char(c)
		any = any or foreign
		if out.is_empty() or out[-1][1] != foreign:
			out.append(["", foreign])
		out[-1][0] += s[i]
	if not any:
		out = []
	_runs[key] = out
	return out

## {tex, advance, ascent, plain (one colour: tint it)} of characters drawn by the system, `fs` px.
static func foreign_glyphs(s: String, fs: int) -> Dictionary:
	var key := [s, fs]
	if _glyphs.has(key):
		return _glyphs[key]
	if _glyphs.size() > 200:
		_glyphs.clear()
	var g := NativeText.render(s, fs, Color.WHITE, true)
	if g.has("image"):
		var img: Image = g.image
		var data := img.get_data()
		g.plain = true
		for i in range(0, data.size(), 4):
			if data[i + 3] > 40 and (data[i] < 235 or data[i + 1] < 235 or data[i + 2] < 235):
				g.plain = false
				break
		g.tex = ImageTexture.create_from_image(img)
		g.erase("image")
	_glyphs[key] = g
	return g

static func _plain_width(f: Font, s: String, fs: int, sp: float) -> float:
	return f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x if sp == 0.0 else _spaced_width(f, s, fs, sp)

static func _mixed_width(f: Font, parts: Array, fs: int, sp: float) -> float:
	var w := 0.0
	for part in parts:
		w += float(foreign_glyphs(part[0], fs).get("advance", 0.0)) + sp if part[1] else _plain_width(f, part[0], fs, sp)
	return w

static func _spaced_width(f: Font, s: String, fs: int, sp: float) -> float:
	var w := 0.0
	for i in s.length():
		w += f.get_char_size(s.unicode_at(i), fs).x + sp
	return w

## Words to lines no wider than `width` (CSS px), one after another as a paragraph wraps.
func wrap_words(font: Font, s: String, size_px: float, width: float, spacing := 0.0) -> PackedStringArray:
	var lines := PackedStringArray()
	var line := ""
	for w in s.split(" "):
		var next := w if line == "" else line + " " + w
		if line != "" and text_width(font, next, size_px, spacing) > width:
			lines.append(line)
			line = w
		else:
			line = next
	lines.append(line)
	return lines

## Width of a string in CSS px.
func text_width(font: Font, s: String, size_px: float, spacing := 0.0) -> float:
	var k := ui_scale * ci_zoom
	var fs := int(round(size_px * k))
	var parts := foreign_runs(font, s)
	if not parts.is_empty():
		return _mixed_width(font, parts, fs, spacing * k) / k
	if spacing == 0.0:
		return font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x / k
	return _spaced_width(font, s, fs, spacing * k) / k

## A captured box (texture at `density` px per CSS px, `pad` CSS px of shadow room around the box)
## stretched to `box` as a 9-slice: corners of `corner` CSS px kept, edges and middle stretched.
func nine(tex: Texture2D, box: Rect2, pad: float, corner: float, density := 3.0, modulate_color := Color.WHITE) -> void:
	if tex == null:
		return
	var outer := box.grow(pad)
	var m := pad + corner       # CSS px kept at each corner
	var tm := m * density        # the same in texture px
	var tw := float(tex.get_width())
	var th := float(tex.get_height())
	var xs := [outer.position.x, outer.position.x + m, outer.end.x - m, outer.end.x]
	var ys := [outer.position.y, outer.position.y + m, outer.end.y - m, outer.end.y]
	# The middle always samples at least a texel: a box barely taller than its corners (the results
	# level track) left a zero-height source row, an undrawn seam through the caps.
	var tmx := minf(tm, (tw - 1.0) / 2.0)
	var tmy := minf(tm, (th - 1.0) / 2.0)
	var us := [0.0, tmx, tw - tmx, tw]
	var vs := [0.0, tmy, th - tmy, th]
	for j in 3:
		for i in 3:
			var dst := Rect2(xs[i], ys[j], xs[i + 1] - xs[i], ys[j + 1] - ys[j])
			var src := Rect2(us[i], vs[j], us[i + 1] - us[i], vs[j + 1] - vs[j])
			if dst.size.x > 0.0 and dst.size.y > 0.0 and src.size.x > 0.0 and src.size.y > 0.0:
				ci.draw_texture_rect_region(tex, dst, src, modulate_color)

## A captured sprite drawn whole, centred on `center` (CSS px), `size` its CSS box without padding.
func sprite(tex: Texture2D, center: Vector2, box_size: Vector2, pad: float, modulate_color := Color.WHITE, scale_by := 1.0, rotation := 0.0) -> void:
	if tex == null:
		return
	var full := (box_size + Vector2(pad, pad) * 2.0) * scale_by
	ci.draw_set_transform_matrix(base_xf * Transform2D(rotation, Vector2.ONE, 0.0, center))
	ci.draw_texture_rect(tex, Rect2(-full / 2.0, full), false, modulate_color)
	ci.draw_set_transform_matrix(base_xf)

## settings.css .opt-slider: the track filled to `f` (0..1) in grass, and its 26 px knob.
func draw_slider(track: Rect2, f: float) -> void:
	round_rect(track, 6.0, Color("e3e6e8"))
	if f > 0.0:
		# (the fill is the track's own width times the value, under the thumb)
		round_rect(Rect2(track.position, Vector2(maxf(12.0, track.size.x * f), 12)), 6.0, Color("6bbf59"))
	var c := Vector2(track.position.x + 13.0 + f * (track.size.x - 26.0), track.get_center().y)
	ci.draw_circle(c, 13.0, Color("363c40"), true, -1.0, true)
	ci.draw_circle(c, 10.0, Color.WHITE, true, -1.0, true)

## Where a finger at `x` puts a slider (0..1).
static func slider_at(track: Rect2, x: float) -> float:
	return clampf((x - track.position.x - 13.0) / (track.size.x - 26.0), 0.0, 1.0)

## Rounded boxes: one StyleBoxFlat per radius and colour, made once.
static var _boxes := {}

## A progress tube's fill: the first `w` px of the pill `ti` (round ends of radius height/2), as live's
## overflow-hidden track clips its bar. The ends are sampled along their arcs (evenly spaced samples across a
## long bar left a 5 px round end with one point: a spike).
static func pill_fill(ci: CanvasItem, ti: Rect2, w: float, color: Color) -> void:
	if w <= 0.5:
		return
	var rad := ti.size.y / 2.0
	var x0 := ti.position.x
	var right := x0 + w
	var cy := ti.get_center().y
	var xs := PackedFloat32Array()
	const ARC := 10
	for i in ARC + 1:
		xs.append(x0 + rad * (1.0 - cos(PI * 0.5 * i / ARC)))
	for i in ARC + 1:
		xs.append(ti.end.x - rad + rad * sin(PI * 0.5 * i / ARC))
	var top := PackedVector2Array()
	var low := PackedVector2Array()
	for x in xs:
		if x >= right:
			break
		_pill_column(top, low, ti, rad, cy, x)
	_pill_column(top, low, ti, rad, cy, right)
	low.reverse()
	top.append_array(low)
	if top.size() >= 3:
		ci.draw_colored_polygon(top, color)

static func _pill_column(top: PackedVector2Array, low: PackedVector2Array, ti: Rect2, rad: float, cy: float, x: float) -> void:
	var off := 0.0
	if x < ti.position.x + rad:
		off = rad - sqrt(maxf(0.0, rad * rad - pow(x - ti.position.x - rad, 2.0)))
	elif x > ti.end.x - rad:
		off = rad - sqrt(maxf(0.0, rad * rad - pow(x - ti.end.x + rad, 2.0)))
	top.append(Vector2(x, cy - rad + off))
	if rad - off > 0.01:   # (at the very tip both sides meet in one point)
		low.append(Vector2(x, cy + rad - off))

func round_rect(r: Rect2, radius: float, color: Color) -> void:
	# (fading boxes: their alpha is kept to 1/32 steps, so the cache stays a handful of boxes)
	color.a = round(color.a * 32.0) / 32.0
	var key := "%d:%s" % [int(round(radius)), color.to_html()]
	var sb: StyleBoxFlat = _boxes.get(key)
	if sb == null:
		sb = StyleBoxFlat.new()
		sb.bg_color = color
		sb.set_corner_radius_all(int(round(radius)))
		sb.anti_aliasing = true
		if _boxes.size() > 256:
			_boxes.clear()
		_boxes[key] = sb
	ci.draw_style_box(sb, r)

## `s` cut with an ellipsis where it would run past `w`.
func fit_text(font: Font, s: String, px: float, w: float) -> String:
	if text_width(font, s, px) <= w + 0.5:
		return s
	while s.length() > 1 and text_width(font, s + "…", px) > w:
		s = s.left(-1)
	return s.strip_edges(false) + "…"

## `s` broken at its spaces into lines no wider than `w`.
func wrap_text(font: Font, s: String, px: float, w: float) -> PackedStringArray:
	var out := PackedStringArray()
	var line := ""
	for word in s.split(" "):
		var longer := word if line == "" else line + " " + word
		if line != "" and text_width(font, longer, px) > w:
			out.append(line)
			line = word
		else:
			line = longer
	out.append(line)
	return out

## A rounded box with a top-to-bottom gradient.
func gradient_rect(r: Rect2, rad: float, top: Color, bottom: Color) -> void:
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	for c in [[r.position + Vector2(rad, rad), PI], [Vector2(r.end.x - rad, r.position.y + rad), PI * 1.5], [r.end - Vector2(rad, rad), 0.0], [Vector2(r.position.x + rad, r.end.y - rad), PI / 2.0]]:
		for i in 9:
			var at: float = float(c[1]) + PI / 2.0 * i / 8.0
			var p: Vector2 = (c[0] as Vector2) + Vector2(cos(at), sin(at)) * rad
			pts.append(p)
			cols.append(top.lerp(bottom, (p.y - r.position.y) / r.size.y))
	ci.draw_polygon(pts, cols)

## `tex` filling `r` (cover), its corners rounded by `rad`.
func rounded_pic(tex: Texture2D, r: Rect2, rad: float, a := 1.0, crop := Rect2()) -> void:
	var ts := tex.get_size()
	var k := maxf(r.size.x / ts.x, r.size.y / ts.y)
	var src := crop if crop.has_area() else Rect2((ts - r.size / k) / 2.0, r.size / k)
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	for c in [[r.position + Vector2(rad, rad), PI], [Vector2(r.end.x - rad, r.position.y + rad), PI * 1.5], [r.end - Vector2(rad, rad), 0.0], [Vector2(r.position.x + rad, r.end.y - rad), PI / 2.0]]:
		for i in 7:
			var at: float = float(c[1]) + PI / 2.0 * i / 6.0
			var p: Vector2 = (c[0] as Vector2) + Vector2(cos(at), sin(at)) * rad
			if not pts.is_empty() and pts[-1].is_equal_approx(p):
				continue   # (a full circle: the corners meet)
			if pts.size() > 2 and pts[0].distance_squared_to(p) < 0.0001:
				continue
			pts.append(p)
			uvs.append((src.position + (p - r.position) / r.size * src.size) / ts)
	ci.draw_colored_polygon(pts, Color(1, 1, 1, a), uvs, tex)

## CSS cubic-bezier(x1, y1, x2, y2) at time t (0..1).
static func bezier(t: float, x1: float, y1: float, x2: float, y2: float) -> float:
	t = clampf(t, 0.0, 1.0)
	var u := t
	for i in 8:
		var x := 3.0 * (1.0 - u) * (1.0 - u) * u * x1 + 3.0 * (1.0 - u) * u * u * x2 + u * u * u - t
		var dx := 3.0 * (1.0 - u) * (1.0 - u) * x1 + 6.0 * (1.0 - u) * u * (x2 - x1) + 3.0 * u * u * (1.0 - x2)
		if absf(dx) < 1e-6:
			break
		u = clampf(u - x / dx, 0.0, 1.0)
	return 3.0 * (1.0 - u) * (1.0 - u) * u * y1 + 3.0 * (1.0 - u) * u * u * y2 + u * u * u

static func ease_css(t: float) -> float:
	return bezier(t, 0.25, 0.1, 0.25, 1.0)

static func ease_in_out(t: float) -> float:
	return bezier(t, 0.42, 0.0, 0.58, 1.0)

static func ease_out(t: float) -> float:
	return bezier(t, 0.0, 0.0, 0.58, 1.0)

static func ease_in(t: float) -> float:
	return bezier(t, 0.42, 0.0, 1.0, 1.0)
