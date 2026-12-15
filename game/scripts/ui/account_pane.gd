# Settings > Account (live ui/screens/account.ts, styles/account.css): who is signed in, signing out, deleting
# the account, each asked twice. Signing in itself waits for the owner (the live app's Apple and Google keys):
# its buttons are drawn and say so in the log. What it says: tools/sim/profile.ts accountPane.
class_name AccountPane
extends RefCounted

const BRICK := Color("c8463a")

var pop: SettingsPopup
var model := {}
## "" or the question that is open: "sign-out", "delete".
var asking := ""
var message := ""
var failed := false
var busy := false
var _asked_since := 1.0
var _hits: Array = []

func refresh() -> void:
	model = pop.sim.account_pane() if pop.sim != null else {}

func shown() -> void:
	asking = ""
	message = ""
	failed = false
	refresh()

func answer(a: Dictionary) -> void:
	if str(a.op) in ["sign-out", "delete", "apple", "google"]:
		busy = false
		failed = not a.ok
		message = str(a.get("say", ""))
		if a.ok:
			asking = ""

func step(delta: float) -> bool:
	if _asked_since < 0.2:
		_asked_since += minf(delta, 0.04)
		return true
	return false

func hit(p: Vector2) -> String:
	for i in range(_hits.size() - 1, -1, -1):
		if (_hits[i][1] as Rect2).has_point(p):
			return _hits[i][0]
	return ""

func tap(what: String) -> void:
	match what:
		"sign-out", "delete":
			asking = what
			_asked_since = 0.0
		"stay":
			asking = ""
		"yes":
			if not busy:
				busy = true
				failed = false
				message = str(model.working)
				pop.sim.profile_do({"op": asking})
		"apple", "google":
			# Live's sign-in (AccountSession.signInWithApple / signInWithGoogle through NativeStore).
			if not busy:
				busy = true
				failed = false
				message = str(model.working)
				pop.sim.profile_do({"op": what})

func _button(r: Rect2, label: String, what: String, fill: Color, ink: Color, edge := Color.TRANSPARENT, on := true) -> void:
	var a := 1.0 if on else 0.5
	if edge.a > 0.0:
		pop.round_rect(r, 10.0, Color(edge, a))
		pop.round_rect(r.grow(-2.0), 8.0, SettingsPopup.PRESSED if pop._press == "acc:" + what else fill)
	elif fill.a > 0.0:
		pop.round_rect(r, 10.0, Color(fill.darkened(0.25) if pop._press == "acc:" + what else fill, a))
	elif pop._press == "acc:" + what:
		pop.round_rect(r, 10.0, SettingsPopup.PRESSED)
	pop.text(pop._bold, label, r, 15.0, Color(ink, a))
	if on:
		_hits.append([what, r])

func _lines(s: String, x: float, y: float, w: float, px: float, color: Color, bold := false) -> float:
	var font := pop._bold if bold else pop._medium
	var h := px * 1.35
	for line in pop.wrap_text(font, s, px, w):
		pop.text(font, line, Rect2(x, y, w + 8.0, h), px, color, HORIZONTAL_ALIGNMENT_LEFT)
		y += h
	return y

func _question(x: float, y: float, w: float, words: String, stay: String, yes: String, fill: Color) -> float:
	var u := UiScreen.bezier(clampf(_asked_since / 0.16, 0.0, 1.0), 0.2, 0.8, 0.25, 1.0)
	y += (1.0 - u) * 10.0
	var text_h := pop.wrap_text(pop._medium, words, 13.0, w - 28.0).size() * 17.55
	var r := Rect2(x, y, w, 28.0 + text_h + 10.0 + 42.0)
	pop.round_rect(r, 14.0, SettingsPopup.OPT_INK)
	pop.round_rect(r.grow(-2.0), 12.0, SettingsPopup.WHITE)
	_lines(words, x + 14.0, y + 14.0, w - 28.0, 13.0, SettingsPopup.MUTED)
	var bw := (w - 28.0 - 8.0) / 2.0
	var by := y + 14.0 + text_h + 10.0
	_button(Rect2(x + 14.0, by, bw, 42.0), stay, "stay", SettingsPopup.WHITE, SettingsPopup.OPT_INK, SettingsPopup.OPT_INK)
	_button(Rect2(x + 22.0 + bw, by, bw, 42.0), yes, "yes", fill, SettingsPopup.WHITE, Color.TRANSPARENT, not busy)
	return r.end.y - (1.0 - u) * 10.0

## Draws the tab in the page at `x`, `y`, `w` wide. Where it ends.
func draw(x: float, y: float, w: float) -> float:
	_hits = []
	if model.is_empty():
		return y
	y += 8.0
	if str(model.status) != "":
		var sw := pop.text_width(pop._bold, str(model.status), 13.0) + 20.0
		pop.round_rect(Rect2(x, y, sw, 27.0), 13.5, Color("f2b233") if model.tone in ["offline", "maintenance"] else SettingsPopup.LINE)
		pop.text(pop._bold, str(model.status), Rect2(x, y, sw, 27.0), 13.0, SettingsPopup.OPT_INK)
		y += 39.0
	if model.banner is Dictionary:
		var lines := pop.wrap_text(pop._medium, str(model.banner.text), 13.0, w - 24.0)
		pop.round_rect(Rect2(x, y, w, 42.0 + lines.size() * 19.0), 12.0, Color("fdf0d2"))
		pop.text(pop._bold, str(model.banner.strong), Rect2(x + 12.0, y + 10.0, w, 20.0), 14.0, SettingsPopup.OPT_INK, HORIZONTAL_ALIGNMENT_LEFT)
		for i in lines.size():
			pop.text(pop._medium, lines[i], Rect2(x + 12.0, y + 32.0 + i * 19.0, w, 19.0), 13.0, SettingsPopup.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
		y += 54.0 + lines.size() * 19.0
	# The card: its heading, a row for each linked sign-in, the ones on offer, and what it means.
	var words := pop.wrap_text(pop._medium, str(model.text), 13.0, w - 28.0) if str(model.text) != "" else PackedStringArray()
	var h := 28.0 + 22.0
	for k in [model.google, model.apple, model.offerApple != "", model.offerGoogle != ""]:
		h += 52.0 if k else 0.0
	h += 8.0 + words.size() * 17.55 if not words.is_empty() else 0.0
	pop.round_rect(Rect2(x, y, w, h), 14.0, SettingsPopup.LINE)
	pop.round_rect(Rect2(x, y, w, h).grow(-2.0), 12.0, SettingsPopup.WHITE)
	pop.text(pop._bold, str(model.heading), Rect2(x + 14.0, y + 14.0, w, 22.0), 15.0, SettingsPopup.OPT_INK, HORIZONTAL_ALIGNMENT_LEFT)
	var ry := y + 14.0 + 22.0 + 8.0
	for row in [["google", model.google, "Google"], ["apple", model.apple, "Apple"]]:
		if not row[1]:
			continue
		_logo(row[0], Rect2(x + 14.0, ry + 13.0, 18.0, 18.0))
		pop.text(pop._bold, row[2], Rect2(x + 42.0, ry, w, 44.0), 16.0, SettingsPopup.OPT_INK, HORIZONTAL_ALIGNMENT_LEFT)
		var cw := pop.text_width(pop._bold, str(model.connected), 13.0) + 20.0
		var chip := Rect2(x + w - 14.0 - cw, ry + 8.5, cw, 27.0)
		pop.round_rect(chip, 13.5, SettingsPopup.GRASS)
		pop.text(pop._bold, str(model.connected), chip, 13.0, SettingsPopup.WHITE)
		ry += 52.0
	for row in [["apple", str(model.offerApple)], ["google", str(model.offerGoogle)]]:
		if row[1] == "":
			continue
		var r := Rect2(x + 14.0, ry, w - 28.0, 44.0)
		var dark: bool = row[0] == "apple"
		pop.round_rect(r, 10.0, Color.BLACK if dark else Color("747775"))
		if not dark:
			pop.round_rect(r.grow(-1.0), 9.0, SettingsPopup.WHITE)
		var tw := pop.text_width(pop._medium, row[1], 17.0)
		_logo(row[0], Rect2(r.get_center().x - tw / 2.0 - 22.0, ry + 13.0, 18.0, 18.0), dark)
		pop.text(pop._medium, row[1], Rect2(r.get_center().x - tw / 2.0 + 4.0, ry, tw + 8.0, 44.0), 17.0, SettingsPopup.WHITE if dark else Color("1f1f1f"), HORIZONTAL_ALIGNMENT_LEFT)
		_hits.append([row[0], r])
		ry += 52.0
	if not words.is_empty():
		_lines(str(model.text), x + 14.0, ry, w - 28.0, 13.0, SettingsPopup.MUTED)
	y += h + 12.0
	var note := message if message != "" else str(model.pending)
	if note != "":
		y = _lines(note, x, y, w, 13.0, BRICK if failed else SettingsPopup.OPT_INK, true) + 12.0
	y += 4.0
	if asking == "sign-out":
		y = _question(x, y, w, str(model.signOutText), str(model.stay), str(model.signOut), SettingsPopup.OPT_INK) + 8.0
	elif model.linked:
		_button(Rect2(x, y, w, 42.0), str(model.signOut), "sign-out", SettingsPopup.WHITE, SettingsPopup.OPT_INK, SettingsPopup.OPT_INK, model.reachable and not busy)
		y += 50.0
	if asking == "delete":
		y = _question(x, y, w, str(model.removeText), str(model.keep), str(model.forever), BRICK) + 8.0
	else:
		var dw := pop.text_width(pop._bold, str(model.remove), 15.0) + 32.0
		_button(Rect2(x + (w - dw) / 2.0, y, dw, 42.0), str(model.remove), "delete", Color.TRANSPARENT, BRICK, Color.TRANSPARENT, model.reachable and not busy)
		y += 50.0
	return y - 8.0

static var _google: Texture2D
static var _apple: Texture2D

func _logo(id: String, r: Rect2, white := false) -> void:
	if _google == null:
		_google = load("res://ui/profile/google.svg")
		_apple = load("res://ui/profile/apple.svg")
	if id == "google":
		pop.ci.draw_texture_rect(_google, r, false)
	else:
		pop.ci.draw_texture_rect(_apple, Rect2(r.get_center() - Vector2(7.5, 10.0), Vector2(15.3, 18.0)), false, Color.WHITE if white else SettingsPopup.OPT_INK)
