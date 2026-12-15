# Update required overlay (live index.html #updateOverlay, styles/account.css .update-overlay / .update-card,
# ui/shell.ts APP_STORE_URL): covers the whole app when the server plays by newer rules or requires a newer
# App Store version. Flat white card, 3 px ink border, green App Store button; pop motion, no motion sound.
class_name UpdateOverlay
extends PopupScreen

## The Update button was tapped.
signal update_pressed

const APP_STORE_URL := "https://apps.apple.com/app/id6829776397"
const UPDATE_BACKDROP := Color(26 / 255.0, 30 / 255.0, 33 / 255.0, 0.72)
const BTN_GREEN := Color("3dbb2f")
const BTN_GREEN_DOWN := Color("34a828")
const BTN_LIP := Color("24871a")

const CARD_MAX_W := 420.0
const CARD_BORDER := 3.0
const CARD_PAD := 22.0
const CARD_GAP := 12.0
const TITLE_SIZE := 22.0
const TITLE_LINE := 28.0
const BODY_SIZE := 15.0
const BODY_LINE := 21.0
const BTN_H := 50.0
const BTN_TOP_GAP := 16.0   # grid gap 12 px + margin-top 4 px
const BTN_SIZE := 19.0

var _bold: FontFile
var _medium: FontFile
var _title_lines := PackedStringArray()
var _body_lines := PackedStringArray()
var _button_label := ""
var _card := Rect2()
var _button := Rect2()
var _down := false
var _pressed := false

func _ready() -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_medium = load("res://ui/mplus-rounded-1c-500-latin.woff2")
	_button_label = Words.t("Update")
	super._ready()

func _relayout() -> void:
	super._relayout()
	if body:
		body.pivot_offset = _card.get_center()

func layout() -> void:
	if _bold == null or _medium == null:
		return
	var pad_l := maxf(16.0, safe_left)
	var pad_r := maxf(16.0, safe_right)
	var pad_t := maxf(16.0, safe_top)
	var pad_b := maxf(16.0, safe_bottom)
	var area := Rect2(pad_l, pad_t, maxf(0.0, size.x - pad_l - pad_r), maxf(0.0, size.y - pad_t - pad_b))
	var w := minf(CARD_MAX_W, area.size.x)
	var inset := CARD_BORDER + CARD_PAD
	var cw := maxf(40.0, w - inset * 2.0)
	_title_lines = wrap_text(_bold, Words.t("Update Rumble Isle"), TITLE_SIZE, cw)
	_body_lines = wrap_text(_medium, Words.t("A new version of the game is out. Update it from the App Store to keep playing and earning rewards."), BODY_SIZE, cw)
	var h := inset * 2.0 + _title_lines.size() * TITLE_LINE + CARD_GAP + _body_lines.size() * BODY_LINE + BTN_TOP_GAP + BTN_H
	var x := roundf(area.position.x + (area.size.x - w) / 2.0)
	var y := roundf(area.position.y + (area.size.y - h) / 2.0)
	_card = Rect2(x, y, w, h)
	_button = Rect2(_card.position.x + inset, _card.end.y - inset - BTN_H, cw, BTN_H)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), UPDATE_BACKDROP)

func _draw_body() -> void:
	if not _card.has_area():
		return
	# .update-card: 3 px #363c40 border, 20 px radius, #ffffff fill.
	round_rect(_card, 20.0, OPT_INK)
	round_rect(_card.grow(-CARD_BORDER), 17.0, WHITE)
	var inset := CARD_BORDER + CARD_PAD
	var tx := _card.position.x + inset
	var tw := _card.size.x - inset * 2.0
	var y := _card.position.y + inset
	for line in _title_lines:
		text(_bold, line, Rect2(tx, y, tw, TITLE_LINE), TITLE_SIZE, OPT_INK)
		y += TITLE_LINE
	y += CARD_GAP
	for line in _body_lines:
		text(_medium, line, Rect2(tx, y, tw, BODY_LINE), BODY_SIZE, MUTED)
		y += BODY_LINE
	# .update-card__button: 3 px #363c40 border, 14 px radius, #3dbb2f fill (#34a828 active), inset 4 px (2 px active) #24871a lip.
	round_rect(_button, 14.0, OPT_INK)
	var inner := _button.grow(-CARD_BORDER)
	var lip := 2.0 if _pressed else 4.0
	round_rect(inner, 11.0, BTN_LIP)
	round_rect(Rect2(inner.position, Vector2(inner.size.x, inner.size.y - lip)), 11.0, BTN_GREEN_DOWN if _pressed else BTN_GREEN)
	text(_bold, _button_label, inner, BTN_SIZE, WHITE)

func _gui_input(event: InputEvent) -> void:
	accept_event()
	if not visible or is_closing():
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var inside := _button.has_point(event.position)
		if event.pressed:
			_down = inside
			if _pressed != inside:
				_pressed = inside
				body.queue_redraw()
		else:
			var fire := _down and inside
			_down = false
			if _pressed:
				_pressed = false
				body.queue_redraw()
			if fire:
				tap()
	elif event is InputEventMouseMotion and _down:
		var inside := _button.has_point(event.position)
		if _pressed != inside:
			_pressed = inside
			body.queue_redraw()

## Activates the Update button (also callable by dev scripts).
func tap() -> void:
	update_pressed.emit()
