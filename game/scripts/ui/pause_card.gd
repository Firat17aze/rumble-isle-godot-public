# The pause card a pause the game made shows (live ui/hud/pauseMenu.ts, #pauseOverlay; skin.css
# "Pause popup"): back from the background, the match waits under a dark blue veil with a card in
# the middle: the blue PAUSED band, RESUME (gold) and LEAVE MATCH (red). The card's boxes are the
# live page's own, captured at 3x (tools/ref/live-shots.mjs MENU=1 PAUSE_SPRITES=game/ui/pause),
# laid out as measured there (844 x 390: the card 380 x 188.8, centred).
class_name PauseCard
extends UiScreen

signal resume
signal leave

const DENSITY := 3.0
const VEIL := Color(8 / 255.0, 22 / 255.0, 52 / 255.0, 0.55)

var can_leave := true

var _tex := {}
var _card := Rect2()
var _press := ""

func _ready() -> void:
	for name in ["panel", "title", "resume", "leave"]:
		_tex[name] = load("res://ui/pause/%s.png" % name)
	super._ready()

func layout() -> void:
	var h := 188.8 if can_leave else 188.8 - 60.0
	_card = Rect2((size.x - 380.0) / 2.0, (size.y - h) / 2.0, 380, h)

func _title() -> Rect2:
	return Rect2(_card.position + Vector2(2, 2), Vector2(376, 42.8))

func _resume() -> Rect2:
	return Rect2(_card.position + Vector2(50, 54.8), Vector2(280, 50))

func _leave() -> Rect2:
	return Rect2(_card.position + Vector2(50, 118.8), Vector2(280, 46))

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), VEIL)
	var font := display_font()
	nine(_tex["panel"], _card, 64.0, 20.0, DENSITY)
	var t := _title()
	nine(_tex["title"], t, 4.0, 16.0, DENSITY)
	# (padding 8 14 10: the 24 px line sits 8 px down)
	text(font, Words.t("PAUSED"), Rect2(t.position.x, t.position.y + 8.0, t.size.x, 24.8), 24, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 0.0, 0.0, INK, 0.72)
	_button("resume", _resume(), Words.t("RESUME"), 18, 0.72)
	if can_leave:
		_button("leave", _leave(), Words.t("LEAVE MATCH"), 16, 0.64)

## A game button (skin.css .end-panel button): its box, the words over the face (4 px lip below);
## pressed, it sinks 3 px.
func _button(name: String, r: Rect2, label: String, size_px: float, spacing: float) -> void:
	var at := r
	if _press == name:
		at.position.y += 3.0
	nine(_tex[name], at, 16.0, 13.0, DENSITY)
	text(display_font(), label, Rect2(at.position.x, at.position.y + 2.0, at.size.x, at.size.y - 8.0), size_px, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 0.0, 0.0, INK, spacing)

func _gui_input(event: InputEvent) -> void:
	var p := Vector2.ZERO
	var down := false
	if event is InputEventScreenTouch:
		p = event.position
		down = event.pressed
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		p = event.position
		down = event.pressed
	else:
		return
	accept_event()
	var hit := ""
	if _resume().has_point(p):
		hit = "resume"
	elif can_leave and _leave().has_point(p):
		hit = "leave"
	if down:
		_press = hit
	else:
		var was := _press
		_press = ""
		if hit != "" and hit == was:
			if hit == "resume":
				resume.emit()
			else:
				leave.emit()
	queue_redraw()
