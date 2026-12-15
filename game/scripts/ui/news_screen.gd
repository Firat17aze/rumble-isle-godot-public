# The News popup (live ui/components/newsPanel.ts, styles/news.css): the server's patch notes, events and shop
# updates, newest first, each a card with its kind and date. What it says: tools/sim/news.ts.
class_name NewsScreen
extends PopupScreen

const KIND := {"patch": "e3e6e8", "event": "dcefd8", "shop": "f4df78"}
const LEFT := HORIZONTAL_ALIGNMENT_LEFT

var sim: SimBridge
var model := {}

var _bold: FontFile
var _medium: FontFile
var _sheet := Rect2()
var _intro := 168.0
var _close_r := Rect2()
var _pane: Control
var _scroll := 0.0
var _content := 0.0
var _speed := 0.0
var _press := ""
var _press_at := Vector2.ZERO
var _last_y := 0.0
var _last_ms := 0
var _dragging := false
## How long the cards have been there (motion-item-in, one after the other).
var _shown := 0.0
## (Kept while News is open: a picture let go before the frame is drawn comes out white.)
var _pictures := {}

func _ready() -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_medium = load("res://ui/mplus-rounded-1c-500-latin.woff2")
	_pane = Control.new()
	_pane.clip_contents = true
	_pane.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pane.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_pane.draw.connect(_draw_pane)
	super._ready()
	body.add_child(_pane)
	refresh()

func open_popup() -> void:
	super.open_popup()
	_scroll = 0.0
	_shown = 0.0
	sim.news_open()
	refresh()

## The posts arrived, or could not be had.
func refresh() -> void:
	model = sim.news_view()
	layout()
	body.queue_redraw()
	_pane.queue_redraw()

func layout() -> void:
	var left := maxf(12.0, safe_left)
	var right := maxf(12.0, safe_right)
	var top := maxf(10.0, safe_top)
	var bottom := maxf(10.0, safe_bottom)
	var room := Vector2(size.x - left - right, size.y - top - bottom)
	var ss := Vector2(minf(760.0, room.x), minf(360.0, room.y))
	_sheet = Rect2(Vector2(left, top) + (room - ss) / 2.0, ss)
	_intro = 126.0 if size.x <= 680.0 else 168.0
	_close_r = Rect2(_sheet.end.x - 3.0 - 10.0 - 36.0, _sheet.position.y + 13.0, 36.0, 36.0)
	_pane.position = _sheet.position + Vector2(3.0 + _intro, 3.0)
	_pane.size = ss - Vector2(6.0 + _intro, 6.0)

func _draw_body() -> void:
	round_rect(_sheet, 20.0, OPT_INK)
	round_rect(_sheet.grow(-3.0), 17.0, WHITE)
	var at := _sheet.position + Vector2(3.0, 3.0)
	body.draw_rect(Rect2(at.x + _intro - 2.0, at.y, 2.0, _sheet.size.y - 6.0), LINE)
	var pad := Vector2(12.0, 14.0) if size.x <= 680.0 else Vector2(16.0, 16.0)
	text(_bold, str(model.get("title", "")), Rect2(at + pad, Vector2(_intro, 29.0)), 20.0, OPT_INK, LEFT)
	var y := at.y + pad.y + 37.0
	for line in wrap_text(_medium, str(model.get("copy", "")), 13.0, _intro - 2.0 * pad.x - 2.0):
		text(_medium, line, Rect2(at.x + pad.x, y, _intro, 18.2), 13.0, MUTED, LEFT)
		y += 18.2
	draw_x(_close_r, _press == "close")

func _draw_pane() -> void:
	ci = _pane
	var x := 14.0
	var w := _pane.size.x - 14.0 - 56.0
	var y := 14.0
	set_xf(Transform2D(0.0, Vector2(0.0, -_scroll)))
	if str(model.get("notice", "")) != "":
		y += 2.0
		for line in wrap_text(_medium, str(model.notice), 13.0, w - 4.0):
			text(_medium, line, Rect2(x + 2.0, y, w, 18.2), 13.0, MUTED, LEFT)
			y += 18.2
		y += 10.0
	if str(model.get("empty", "")) != "":
		text(_medium, str(model.empty), Rect2(x + 4.0, y + 16.0, w, 18.2), 13.0, MUTED, LEFT)
		y += 50.0
	var still := bool(GameSettings.get_value("reducedMotion"))
	var i := 0
	for post in model.get("posts", []):
		# (motion-item-in: .18 s each from 12 px below, the first after .04 s, .02 s apart; white on white.)
		var e := bezier(clampf((_shown - 0.04 - 0.02 * mini(i, 7)) / 0.18, 0.0, 1.0), 0.2, 0.8, 0.25, 1.0)
		var k := 1.0 if still else lerpf(0.96, 1.0, e)
		var mid := Vector2(x + w / 2.0, y + 50.0)
		set_xf(Transform2D(0.0, Vector2(k, k), 0.0, mid * (1.0 - k) + Vector2(0.0, (0.0 if still else (1.0 - e) * 12.0) - _scroll)))
		var h := _draw_post(post, Rect2(x, y, w, 0.0))
		if e < 1.0:
			_pane.draw_rect(Rect2(x - 1.0, y - 1.0, w + 2.0, h + 2.0), Color(1, 1, 1, 1.0 - e))
		y += h + 8.0
		i += 1
	_content = y - (8.0 if i > 0 else 0.0) + 14.0
	ci = body

## One card at `at` (its width); its height.
func _draw_post(post: Dictionary, at: Rect2) -> float:
	var x := at.position.x + 14.0
	var w := at.size.x - 28.0
	var kind := str(post.label)
	var kw := text_width(_bold, kind, 11.0) + 16.0
	var dw := text_width(_medium, str(post.date), 11.0)
	var meta := kw + 7.0 + dw
	var title := wrap_text(_bold, str(post.title), 16.0, w - 12.0 - meta)
	var words := PackedStringArray()
	for line in str(post.body).split("\n"):
		words.append_array(wrap_text(_medium, line, 13.0, w))
	var pic := _picture(str(post.image))
	var pic_h := minf(118.0, (w - 4.0) * pic.get_size().y / pic.get_size().x + 4.0) if pic else 0.0
	var head := maxf(19.2, 1.0 + title.size() * 19.2)
	var h := 14.0 + head + 8.0 + (pic_h + 8.0 if pic else 0.0) + words.size() * 18.46 + 14.0
	var r := Rect2(at.position, Vector2(at.size.x, h))
	# (Only what shows is drawn.)
	if r.end.y - _scroll < 0.0 or r.position.y - _scroll > _pane.size.y:
		return h
	round_rect(r, 12.0, LINE)
	round_rect(r.grow(-2.0), 10.0, WHITE)
	var y := r.position.y + 14.0
	for i in title.size():
		text(_bold, title[i], Rect2(x, y + 1.0 + i * 19.2, w, 19.2), 16.0, OPT_INK, LEFT)
	var mx := r.end.x - 14.0 - meta
	round_rect(Rect2(mx, y, kw, 19.2), 9.6, Color(str(KIND.get(post.kind, KIND.patch))))
	text(_bold, kind, Rect2(mx, y, kw, 19.2), 11.0, OPT_INK)
	text(_medium, str(post.date), Rect2(mx + kw + 7.0, y, dw + 4.0, 19.2), 11.0, MUTED, LEFT)
	y += head + 8.0
	if pic:
		var pr := Rect2(x, y, w, pic_h)
		round_rect(pr, 10.0, LINE)
		rounded_pic(pic, pr.grow(-2.0), 8.0)
		y += pic_h + 8.0
	for line in words:
		text(_medium, line, Rect2(x, y, w + 8.0, 18.46), 13.0, OPT_INK, LEFT)
		y += 18.46
	return h

## A post's picture: a file of the live web game (assets/ui/...), shown when the port has the same one.
func _picture(image: String) -> Texture2D:
	var path := "res://" + image.trim_prefix("/").trim_prefix("assets/")
	if not _pictures.has(path):
		_pictures[path] = load(path) if image != "" and ResourceLoader.exists(path) else null
	return _pictures[path]

func _process(delta: float) -> void:
	super._process(delta)
	if not visible:
		return
	var d := minf(delta, 0.04)
	if _shown < 0.5:
		_shown += d
		_pane.queue_redraw()
	if not _dragging and absf(_speed) > 4.0:
		_scroll_to(_scroll + _speed * d)
		_speed *= exp(-5.0 * d)

func _scroll_to(y: float) -> void:
	_scroll = clampf(y, 0.0, maxf(0.0, _content - _pane.size.y))
	_pane.queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if not visible or _closing:
		return
	var p := Vector2.ZERO
	var kind := ""
	if event is InputEventScreenTouch and event.index == 0:
		p = event.position
		kind = "down" if event.pressed else "up"
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		p = event.position
		kind = "down" if event.pressed else "up"
	elif event is InputEventScreenDrag and event.index == 0:
		p = event.position
		kind = "move"
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		p = event.position
		kind = "move"
	else:
		return
	accept_event()
	var on := "close" if _close_r.grow(6.0).has_point(p) or not _sheet.has_point(p) else ("pane" if Rect2(_pane.position, _pane.size).has_point(p) else "")
	match kind:
		"down":
			_press = on
			_press_at = p
			_last_y = p.y
			_last_ms = Time.get_ticks_msec()
			_dragging = false
			_speed = 0.0
		"move":
			if _press == "pane" and absf(p.y - _press_at.y) > 6.0:
				_dragging = true
			if _dragging:
				var dy := _last_y - p.y
				_speed = lerpf(_speed, dy / maxf(0.001, (Time.get_ticks_msec() - _last_ms) / 1000.0), 0.4)
				_scroll_to(_scroll + dy)
				_last_y = p.y
				_last_ms = Time.get_ticks_msec()
		"up":
			_dragging = false
			if _press == "close" and on == "close":
				close_popup()
			_press = ""
	body.queue_redraw()
