# Settings > Controls > Edit button layout (live ui/screens/controlsEditor.ts, styles/controls-editor.css):
# the match HUD faint over the sea-blue, with its movable controls (both sticks, dance, reload, mark)
# outlined and named. A finger drags a control; the sliders change the buttons' size and the sticks'
# opacity as they move; Reset puts everything back; Done saves (GameSettings) and closes.
class_name ControlsEditor
extends UiScreen

## Gone (its fade has played).
signal closed
signal sound(name: String)

const OPT_INK := Color("363c40")
const SKY := Color("a9d4ec")
const WHITE := Color.WHITE
const FAINT := 0.35
const LABELS := {"move": "Move", "aim": "Aim & shoot", "emote": "Dance", "reload": "Reload", "mark": "Mark"}
const SLIDERS := [["controlSize", "Button size"], ["stickOpacity", "Stick opacity"]]
## The HUD shown from the lobby, where no match is on.
const LOBBY_HUD := {"alive": 10, "kills": 0, "hp": 100, "hpRatio": 1.0, "health": "ok", "ammo": "30", "spare": 1.0,
	"carry": "primary", "picture": "weapons/ranger.png", "playerAlive": true}

var _hud: MatchHud
var _group: CanvasGroup
var _top: Control             # the controls, the bar and the names, over the faint HUD
var _bold: FontFile
var _size := 1.0
var _opacity := 0.5
var _spots := {}
var _bar := Rect2()
var _reset := Rect2()
var _done := Rect2()
var _panel := Rect2()
var _tracks := []
var _finger := -100
var _press := ""              # "ctl:<id>", "slider:<i>", "reset", "done"
var _grab := Vector2.ZERO     # the finger from the control's centre
var _down := Vector2.ZERO
var _since := 0.0
var _leaving := false

## `from`: the match's HUD when it is opened from a match.
func open_editor(from: MatchHud = null) -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_size = float(GameSettings.get_value("controlSize"))
	_opacity = float(GameSettings.get_value("stickOpacity"))
	_spots = (GameSettings.get_value("controlLayout") as Dictionary).duplicate(true)
	_hud = MatchHud.new()
	_hud.editing = true
	if from:
		_hud.layout.soccer = from.layout.soccer
		_hud.model = from.model.duplicate()
		for gone in ["end", "spectate", "dive", "supply", "feed"]:
			_hud.model.erase(gone)
		_hud.model.playerAlive = true
		_hud.model.inMatch = true
	else:
		_hud.model = LOBBY_HUD.duplicate()
	_group = CanvasGroup.new()
	_group.self_modulate.a = FAINT
	add_child(_group)
	_group.add_child(_hud)
	if from:
		for key in ["overview", "player", "facing", "storm_center", "storm_radius", "target_center", "target_radius", "show_target", "mates", "team_color", "cells", "view_center", "view_radius"]:
			_hud.minimap.set(key, from.minimap.get(key))
		_hud.minimap.refresh()
	_top = Control.new()
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.draw.connect(_draw_top)
	add_child(_top)
	modulate.a = 0.0
	_apply()
	_relayout()

func layout() -> void:
	if _group:
		# (The HUD scales itself to the screen; this page is scaled already.)
		_group.scale = Vector2.ONE / ui_scale
	# .controls-editor__bar: 54 tall, 10 px down, centred; padding 6 6 6 16, 10 px between its parts.
	var top := maxf(10.0, safe_top)
	var words := text_width(_bold, Words.t("Drag the controls"), 15.0) if _bold else 120.0
	var rw := maxf(76.0, (text_width(_bold, Words.t("Reset"), 15.0) if _bold else 0.0) + 32.0)
	var dw := maxf(76.0, (text_width(_bold, Words.t("Done"), 15.0) if _bold else 0.0) + 32.0)
	var bw := 2.0 + 16.0 + words + 10.0 + rw + 10.0 + dw + 6.0 + 2.0
	_bar = Rect2((size.x - bw) / 2.0, top, bw, 54.0)
	_done = Rect2(_bar.end.x - 8.0 - dw, top + 8.0, dw, 38.0)
	_reset = Rect2(_done.position.x - 10.0 - rw, top + 8.0, rw, 38.0)
	# .controls-editor__panel: 62 px under the bar's top, min(330, 46vw), rows 34 tall 6 apart
	# (names 96, values 34, 10 px between).
	var pw := minf(330.0, size.x * 0.46)
	_panel = Rect2((size.x - pw) / 2.0, top + 62.0, pw, 94.0)
	_tracks = []
	for i in SLIDERS.size():
		var y := _panel.position.y + 10.0 + i * 40.0
		_tracks.append(Rect2(_panel.position.x + 16.0 + 96.0 + 10.0, y + 11.0, pw - 32.0 - 96.0 - 34.0 - 20.0, 12.0))
	if _top:
		_top.size = size
		_top.queue_redraw()

## The controls as they are being set, on the HUD's own layout.
func _apply() -> void:
	_hud.set_controls(_size, _opacity, _spots)
	_top.queue_redraw()

func _team() -> bool:
	return bool(_hud.model.get("team", false))

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), SKY)
	if _hud and _hud.minimap.overview == null:
		# The lobby has no island to show: the map's empty disc.
		var m := _hud.layout.minimap
		draw_circle(m.get_center(), m.size.x / 2.0, Color(INK, FAINT), true, -1.0, true)
		draw_circle(m.get_center(), m.size.x / 2.0 - 2.0, Color("a5cdde"), true, -1.0, true)

func _draw_top() -> void:
	ci = _top
	set_xf(Transform2D.IDENTITY)
	for id in HudLayout.CONTROL_IDS:
		var held: bool = _press == "ctl:" + str(id)
		_hud.draw_control(_top, id, held)
		_outline(id, held)
	# The bar, the sliders.
	_box(_bar, 16.0, WHITE)
	text(_bold, Words.t("Drag the controls"), Rect2(_bar.position.x + 18.0, _bar.position.y, _bar.size.x, 54.0), 15.0, OPT_INK, HORIZONTAL_ALIGNMENT_LEFT)
	_box(_reset, 11.0, Color("e3e6e8") if _press == "reset" else WHITE)
	text(_bold, Words.t("Reset"), _reset, 15.0, OPT_INK)
	_box(_done, 11.0, Color("5aa94a") if _press == "done" else Color("6bbf59"))
	text(_bold, Words.t("Done"), _done, 15.0, OPT_INK)
	_box(_panel, 16.0, WHITE)
	for i in SLIDERS.size():
		var lim: Array = GameSettings.CONTROL_LIMITS[SLIDERS[i][0]]
		var v := _size if i == 0 else _opacity
		var t: Rect2 = _tracks[i]
		var mid := t.get_center().y
		var label := Words.t(SLIDERS[i][1])
		if text_width(_bold, label, 13.0) <= 104.0:
			text(_bold, label, Rect2(_panel.position.x + 16.0, mid - 9.5, 106.0, 19.0), 13.0, OPT_INK, HORIZONTAL_ALIGNMENT_LEFT)
		else:
			# Better than live, where the slider covers the end of a long label (ru): two smaller lines.
			var lines := wrap_text(_bold, label, 11.0, 104.0)
			for k in lines.size():
				text(_bold, lines[k], Rect2(_panel.position.x + 16.0, mid + (k - lines.size() / 2.0) * 13.0, 106.0, 13.0), 11.0, OPT_INK, HORIZONTAL_ALIGNMENT_LEFT)
		draw_slider(t, (v - lim[0]) / (lim[1] - lim[0]))
		text(_bold, str(roundi(v * 100.0)), Rect2(_panel.end.x - 16.0 - 34.0, mid - 11.0, 34.0, 22.0), 15.0, OPT_INK, HORIZONTAL_ALIGNMENT_RIGHT)
	# Each control's name, 6 px over it.
	for id in HudLayout.CONTROL_IDS:
		var r := _hud.layout.control(id, _team())
		var s := Words.t(LABELS[id])
		var w := text_width(_bold, s, 12.0) + 20.0
		var tag := Rect2(r.get_center().x - w / 2.0, r.position.y - 6.0 - 26.0, w, 26.0)
		_box(tag, 13.0, WHITE)
		text(_bold, s, tag, 12.0, OPT_INK)
	ci = self

func _box(r: Rect2, radius: float, fill: Color) -> void:
	round_rect(r, radius, OPT_INK)
	round_rect(r.grow(-2.0), radius - 2.0, fill)

## outline: 2px dashed ink, 4 px off the control (solid while dragged); it grows with the control, and a
## stick's is as see-through as the stick. Dashes are three widths long, spaced to close evenly.
func _outline(id: String, held: bool) -> void:
	var r := _hud.layout.control(id, _team())
	var wide := 2.0 * _size
	var ink := Color(OPT_INK, (0.94 if held else _opacity) if id in ["move", "aim"] else 1.0)
	var dash := 3.0 * wide
	if id in ["move", "aim"]:
		var radius := r.size.x / 2.0 + 5.0 * _size
		if held:
			_top.draw_arc(r.get_center(), radius, 0.0, TAU, 96, ink, wide, true)
			return
		var n := roundi(TAU * radius / (dash * 1.53))
		for i in n:
			var a := TAU * i / n
			_top.draw_arc(r.get_center(), radius, a - dash / radius / 2.0, a + dash / radius / 2.0, 6, ink, wide, true)
		return
	var box := r.grow(6.0 * _size)
	var side := box.size.x
	if held:
		_top.draw_rect(box.grow(-wide / 2.0), ink, false, wide)
		return
	var gaps := maxi(1, roundi((side - dash) / (dash * 1.53)))
	var step := (side - dash) / gaps
	for i in gaps + 1:
		var at := i * step
		_top.draw_rect(Rect2(box.position + Vector2(at, 0), Vector2(dash, wide)), ink)
		_top.draw_rect(Rect2(box.position + Vector2(at, side - wide), Vector2(dash, wide)), ink)
		_top.draw_rect(Rect2(box.position + Vector2(0, at), Vector2(wide, dash)), ink)
		_top.draw_rect(Rect2(box.position + Vector2(side - wide, at), Vector2(wide, dash)), ink)

# --- Motion and input -----------------------------------------------------------------------------

## motion.css fade: in over 190 ms, out over 140.
func _process(delta: float) -> void:
	_since += minf(delta, 0.04)
	if _leaving:
		modulate.a = 1.0 - clampf(_since / 0.14, 0.0, 1.0)
		if _since >= 0.14:
			closed.emit()
			queue_free()
	elif modulate.a < 1.0:
		modulate.a = clampf(_since / 0.19, 0.0, 1.0)

func _hit(p: Vector2) -> String:
	if _reset.grow(3.0).has_point(p):
		return "reset"
	if _done.grow(3.0).has_point(p):
		return "done"
	for i in _tracks.size():
		var t: Rect2 = _tracks[i]
		if Rect2(t.position.x - 8.0, t.position.y - 11.0, t.size.x + 16.0, 34.0).has_point(p):
			return "slider:%d" % i
	if _bar.has_point(p) or _panel.has_point(p):
		return "bar"
	for i in range(HudLayout.CONTROL_IDS.size() - 1, -1, -1):
		var id: String = HudLayout.CONTROL_IDS[i]
		var r := _hud.layout.control(id, _team())
		if id in ["move", "aim"]:
			if p.distance_to(r.get_center()) <= r.size.x / 2.0:
				return "ctl:" + id
		elif r.has_point(p):
			return "ctl:" + id
	return ""

func _gui_input(event: InputEvent) -> void:
	var p := Vector2.ZERO
	var kind := ""
	var finger := -1
	if event is InputEventScreenTouch:
		p = event.position
		finger = event.index
		kind = "down" if event.pressed else "up"
	elif event is InputEventScreenDrag:
		p = event.position
		finger = event.index
		kind = "move"
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		p = event.position
		kind = "down" if event.pressed else "up"
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		p = event.position
		kind = "move"
	else:
		return
	accept_event()
	if _leaving:
		return
	if kind == "down":
		if _finger != -100:
			return
		_press = _hit(p)
		if _press == "" or _press == "bar":
			_press = ""
			return
		_finger = finger
		_down = p
		if _press.begins_with("ctl:"):
			_grab = p - _hud.layout.control(_press.substr(4), _team()).get_center()
		elif _press.begins_with("slider:"):
			_slide(p)
	elif finger != _finger:
		return
	elif kind == "move":
		if _press.begins_with("ctl:"):
			# (A press alone moves nothing: only a drag gives the control a place of its own.)
			if p != _down:
				_spots[_press.substr(4)] = GameSettings.clamp_spot((p - _grab) / size)
				_apply()
		elif _press.begins_with("slider:"):
			_slide(p)
	else:
		var was := _press
		_press = ""
		_finger = -100
		if was == _hit(p):
			if was == "reset":
				_size = 1.0
				_opacity = 0.5
				_spots = {}
				_apply()
				sound.emit("tap")
			elif was == "done":
				_finish()
	_top.queue_redraw()

func _slide(p: Vector2) -> void:
	var i := int(_press.substr(7))
	var lim: Array = GameSettings.CONTROL_LIMITS[SLIDERS[i][0]]
	var v := clampf(snappedf(lim[0] + slider_at(_tracks[i], p.x) * (lim[1] - lim[0]), lim[2]), lim[0], lim[1])
	if i == 0:
		_size = v
	else:
		_opacity = v
	_apply()

func _finish() -> void:
	if GameSettings.values.is_empty():
		GameSettings.load_saved()
	GameSettings.values.controlSize = _size
	GameSettings.values.stickOpacity = _opacity
	GameSettings.values.controlLayout = _spots
	GameSettings.save()
	sound.emit("tap")
	_leaving = true
	_since = 0.0
