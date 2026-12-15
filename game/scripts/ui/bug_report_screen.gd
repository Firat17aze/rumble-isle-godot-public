# Report a bug (live ui/components/bugReportDialog.ts, styles/bugReport.css): what went wrong in the
# player's words, a photo if they like, Cancel and Send, over the settings popup. The words and the
# server's answer: tools/sim/bugReport.ts. The photo comes from the phone's own picker (NativePhoto: no
# permission asked); on a Mac, a file.
class_name BugReportScreen
extends PopupScreen

const LEFT := HORIZONTAL_ALIGNMENT_LEFT
const BRICK := Color("c8463a")
const INTRO := Color("4d555a")
const GREY := Color("9aa2a7")
## bugReportDialog.ts shrinkPhoto: the longest side and the JPEG's quality, tried until it is small enough.
const SIZES := [[1280, 0.82], [1280, 0.65], [960, 0.6], [720, 0.55]]

var sim: SimBridge
## What goes along for whoever reads it (app.gd fills it in).
var context := {}
var words := {}
var say := ""
var say_error := false
var busy := false
## The unsent words and photo are kept while the game runs, as live's form keeps them.
static var draft := ""
static var photo := PackedByteArray()
static var _thumb: ImageTexture

var _bold: FontFile
var _field: TextEdit
var _sheet := Rect2()
var _spots := {}            # id -> Rect2
var _finger := -100
var _press := ""
var _picking := false
var _leaves_in := -1.0
var _lift := 0.0            # up, out of the keyboard's way

func _ready() -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_field = TextEdit.new()
	_field.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_field.context_menu_enabled = false
	_field.caret_blink = true
	_field.add_theme_font_override("font", _bold)
	for box in ["normal", "focus", "read_only"]:
		_field.add_theme_stylebox_override(box, StyleBoxEmpty.new())
	_field.add_theme_color_override("font_color", OPT_INK)
	_field.add_theme_color_override("font_readonly_color", OPT_INK)
	_field.add_theme_color_override("caret_color", OPT_INK)
	_field.add_theme_color_override("font_placeholder_color", GREY)
	_field.add_theme_color_override("selection_color", Color("a9d4ec"))
	_field.get_v_scroll_bar().modulate.a = 0.0
	_field.get_v_scroll_bar().mouse_filter = Control.MOUSE_FILTER_IGNORE
	_field.text_changed.connect(_typed)
	_field.focus_entered.connect(func() -> void: body.queue_redraw())
	_field.focus_exited.connect(func() -> void: body.queue_redraw())
	super._ready()
	body.add_child(_field)
	# (The count stands over the words, in the box's corner.)
	var count := Control.new()
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	count.draw.connect(func() -> void:
		var n := _field.text.length()
		var most := int(words.get("maxText", 1000))
		if n >= most - 200 and _spots.has("text"):
			var r: Rect2 = _spots.text
			ci = count
			set_xf(Transform2D.IDENTITY)
			text(_bold, "%d/%d" % [n, most], Rect2(r.position, r.size - Vector2(12.0, 0.0)).intersection(Rect2(r.position.x, r.end.y - 8.0 - 18.0, r.size.x, 18.0)), 12.0, GREY, HORIZONTAL_ALIGNMENT_RIGHT)
			ci = body)
	body.add_child(count)
	_field.draw.connect(count.queue_redraw)

func open_form() -> void:
	words = sim.bug_view()
	say = ""
	busy = false
	_leaves_in = -1.0
	_field.placeholder_text = str(words.example)
	_field.text = draft
	open_popup()
	layout()
	body.queue_redraw()

func _typed() -> void:
	var most := int(words.get("maxText", 1000))
	if _field.text.length() > most:
		var line := _field.get_caret_line()
		var column := _field.get_caret_column()
		_field.text = _field.text.left(most)
		_field.set_caret_line(mini(line, _field.get_line_count() - 1))
		_field.set_caret_column(column)
	draft = _field.text

## The server's answer (lobbyTake().bug).
func answer(a: Dictionary) -> void:
	busy = bool(a.get("busy", false))
	say = str(a.get("say", ""))
	say_error = str(a.get("tone", "")) == "error"
	if a.get("sent", false):
		busy = true
		_leaves_in = 1.8
	_field.editable = not busy
	layout()
	body.queue_redraw()

func layout() -> void:
	if words.is_empty() or _field == null:
		return
	# bugReport.css: everything tighter on screens up to 430 px tall.
	var small := size.y <= 430.0
	var pad := Vector2(17.0, 13.0) if small else Vector2(21.0, 19.0)
	var gap := 6.0 if small else 8.0
	var left := maxf(12.0, safe_left)
	var right := maxf(12.0, safe_right)
	var top := maxf(12.0, safe_top)
	var bottom := maxf(12.0, safe_bottom)
	var w := minf(560.0, size.x - left - right)
	var inner := w - 2.0 * pad.x
	var x := left + (size.x - left - right - w) / 2.0
	var intro := wrap_words(_bold, str(words.intro), 13.0 if small else 14.0, inner)
	var rows := [["title", 27.0 if small else 29.0, 0.0 if small else 4.0], ["intro", intro.size() * (16.9 if small else 18.2), 0.0],
		["text", 82.4 if small else 86.0, 0.0], ["photo", (46.0 if small else 64.0) if not photo.is_empty() else (34.0 if small else 38.0), 2.0],
		["say", 19.0 if say != "" else (0.0 if small else 18.0), 0.0], ["actions", 38.0 if small else 42.0, 0.0]]
	var h := 2.0 * pad.y - gap
	for r in rows:
		h += r[1] + r[2] + gap
	_sheet = Rect2(x, top + maxf(0.0, (size.y - top - bottom - h) / 2.0), w, h)
	_spots = {"lines": intro}
	var y := _sheet.position.y + pad.y
	for r in rows:
		_spots[r[0]] = Rect2(x + pad.x, y, inner, r[1])
		y += r[1] + r[2] + gap
	var p: Rect2 = _spots.photo
	var ch := 34.0 if small else 38.0
	var label := str(words.add if photo.is_empty() else words.remove)
	var cw := text_width(_bold, label, 15.0) + 32.0
	var side := p.size.y if not photo.is_empty() else 0.0
	_spots.thumb = Rect2(p.position, Vector2(side, side))
	_spots.choice = Rect2(p.position.x + (side + 8.0 if side > 0.0 else 0.0), p.position.y + (p.size.y - ch) / 2.0, cw, ch)
	var a: Rect2 = _spots.actions
	var half := (inner - 8.0) / 2.0
	_spots.cancel = Rect2(a.position, Vector2(half, a.size.y))
	_spots.send = Rect2(a.position.x + half + 8.0, a.position.y, half, a.size.y)
	# The words are typed at the screen's own pixel size, inside the box's edge and padding (8 x 10).
	var box: Rect2 = (_spots.text as Rect2).grow_individual(-12.0, -10.0, -12.0, -2.0)
	var k := ui_scale
	_field.scale = Vector2.ONE / k
	_field.position = box.position
	_field.size = box.size * k
	var fs := int(round(16.0 * k))
	_field.add_theme_font_size_override("font_size", fs)
	_field.add_theme_constant_override("line_spacing", int(round(20.8 * k - _bold.get_height(fs))))
	_field.add_theme_constant_override("caret_width", maxi(1, int(round(1.5 * k))))

func _draw_body() -> void:
	if words.is_empty():
		return
	round_rect(_sheet, 20.0, OPT_INK)
	round_rect(_sheet.grow(-3.0), 17.0, WHITE)
	text(_bold, str(words.title), _spots.title, 18.0 if size.y <= 430.0 else 20.0, OPT_INK, LEFT)
	var small := size.y <= 430.0
	var line := 16.9 if small else 18.2
	var at: Rect2 = _spots.intro
	for i in (_spots.lines as PackedStringArray).size():
		text(_bold, _spots.lines[i], Rect2(at.position + Vector2(0.0, i * line), Vector2(at.size.x, line)), 13.0 if small else 14.0, INTRO, LEFT)
	_choice(_spots.text, _field.has_focus(), false)
	if not photo.is_empty():
		_draw_thumb(_spots.thumb)
	_choice(_spots.choice, false, _press == "choice")
	text(_bold, str(words.add if photo.is_empty() else words.remove), _spots.choice, 15.0, OPT_INK)
	if say != "":
		text(_bold, say, _spots.say, 13.0, BRICK if say_error else OPT_INK, LEFT)
	round_rect(_spots.cancel, 10.0, OPT_INK)
	round_rect((_spots.cancel as Rect2).grow(-2.0), 8.0, PRESSED if _press == "cancel" else WHITE)
	text(_bold, str(words.cancel), _spots.cancel, 15.0, OPT_INK)
	round_rect(_spots.send, 10.0, WHITE.lerp(OPT_INK, 0.5) if busy else (Color("24292c") if _press == "send" else OPT_INK))
	text(_bold, str(words.send), _spots.send, 15.0, WHITE)

func _choice(r: Rect2, dark: bool, down: bool) -> void:
	round_rect(r, 10.0, OPT_INK if dark else LINE)
	round_rect(r.grow(-2.0), 8.0, PRESSED if down else WHITE)

## The photo filling its square (object-fit: cover), rounded, in an ink edge.
func _draw_thumb(r: Rect2) -> void:
	round_rect(r, 10.0, OPT_INK)
	if _thumb == null:
		return
	var box := r.grow(-2.0)
	var tex := Vector2(_thumb.get_size())
	var part := tex * minf(1.0, tex.y / tex.x) if tex.x > tex.y else Vector2(tex.x, tex.x)
	part = Vector2(minf(tex.x, tex.y), minf(tex.x, tex.y)) / tex
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	for corner in [[Vector2(1, 0), -PI / 2.0], [Vector2(1, 1), 0.0], [Vector2(0, 1), PI / 2.0], [Vector2(0, 0), PI]]:
		var mid := box.position + Vector2(8.0, 8.0) + (corner[0] as Vector2) * (box.size - Vector2(16.0, 16.0))
		for i in 7:
			var p := mid + Vector2.from_angle(corner[1] + PI / 2.0 * i / 6.0) * 8.0
			pts.append(p)
			uvs.append(Vector2(0.5, 0.5) + ((p - box.position) / box.size - Vector2(0.5, 0.5)) * part)
	ci.draw_colored_polygon(pts, WHITE, uvs, _thumb)

func _process(delta: float) -> void:
	super._process(delta)
	if _leaves_in > 0.0:
		_leaves_in -= delta
		if _leaves_in <= 0.0:
			busy = false
			_field.editable = true
			_field.text = ""
			draft = ""
			_set_photo(PackedByteArray())
			close_popup()
	if _picking and NativePhoto.state() != 0:
		_picking = false
		if NativePhoto.state() == 1:
			_add(NativePhoto.take())
		elif NativePhoto.state() == 3:
			NativePhoto.take()
			_add(PackedByteArray())
	# The keyboard: the box stays over it (the phone's browser moves the page the same way).
	var goal := 0.0
	if OS.has_feature("mobile") and _field and _field.has_focus() and _spots.has("text"):
		var kb := float(DisplayServer.virtual_keyboard_get_height()) / ui_scale
		if kb > 0.0:
			goal = clampf((_spots.text as Rect2).end.y + 8.0 - (size.y - kb), 0.0, (_spots.text as Rect2).position.y - 8.0)
	if not is_equal_approx(_lift, goal):
		_lift = lerpf(_lift, goal, 1.0 - exp(-delta * 18.0)) if absf(_lift - goal) > 0.5 else goal
		body.position.y = -_lift

func _set_photo(jpeg: PackedByteArray) -> void:
	photo = jpeg
	_thumb = null
	if not jpeg.is_empty():
		var little := Image.new()
		if little.load_jpg_from_buffer(NativePhoto.shrink(jpeg, 256, 0.85)) == OK:
			_thumb = ImageTexture.create_from_image(little)
	layout()
	body.queue_redraw()

## A picked photo's own bytes, made small enough to send; empty: it couldn't be read.
func _add(raw: PackedByteArray) -> void:
	for how in SIZES:
		var jpeg := NativePhoto.shrink(raw, how[0], how[1])
		if jpeg.is_empty():
			break
		if jpeg.size() < int(words.get("maxPhoto", 900000)) * 0.97:
			_tell("")
			_set_photo(jpeg)
			return
	_set_photo(PackedByteArray())
	_tell(str(words.noPhoto), true)

func _tell(what: String, error := false) -> void:
	say = what
	say_error = error
	layout()
	body.queue_redraw()

func _pick() -> void:
	if NativePhoto.pick():
		_picking = true
		return
	if not DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		return
	DisplayServer.file_dialog_show(str(words.add), "", "", false, DisplayServer.FILE_DIALOG_MODE_OPEN_FILE, PackedStringArray(["*.png, *.jpg, *.jpeg, *.heic, *.webp"]),
		func(ok: bool, paths: PackedStringArray, _filter: int) -> void:
			if ok and not paths.is_empty():
				_add(FileAccess.get_file_as_bytes(paths[0])))

func _hit(p: Vector2) -> String:
	p.y += _lift
	if not _sheet.has_point(p):
		return "out"
	for id in ["choice", "cancel", "send"]:
		if (_spots[id] as Rect2).has_point(p):
			return id
	return "sheet"

func _gui_input(event: InputEvent) -> void:
	var p := Vector2.ZERO
	var down := false
	var finger := -1
	if event is InputEventScreenTouch:
		p = event.position
		finger = event.index
		down = event.pressed
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		p = event.position
		down = event.pressed
	else:
		return
	accept_event()
	if is_closing():
		return
	if down:
		if _finger != -100:
			return
		_finger = finger
		_press = _hit(p)
	elif finger == _finger:
		_finger = -100
		var was := _press
		_press = ""
		if was == _hit(p):
			tap(was)
	body.queue_redraw()

func tap(what: String) -> void:
	if what != "send" or _field.text.strip_edges() != "":
		_field.release_focus()
	match what:
		"out", "cancel":
			if not busy:
				close_popup()
			return
		"choice":
			if busy:
				return
			if photo.is_empty():
				_pick()
			else:
				_set_photo(PackedByteArray())
		"send":
			if busy:
				return
			if _field.text.strip_edges() == "":
				_tell(str(words.empty), true)
				_field.grab_focus()
			else:
				sim.bug_send({"text": _field.text.strip_edges(), "photo": Marshalls.raw_to_base64(photo) if not photo.is_empty() else "",
					"build": "godot test · %s" % Engine.get_version_info().string, "context": context})
		_:
			return
	sim.ui_sound("tap")
