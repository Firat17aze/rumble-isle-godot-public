# Searching for a match while another screen hides START (live ui/components/queueStatus.ts and
# .queue-chip in styles/online.css): a small dark chip at the bottom with the players found, the time
# since START was pressed and a cancel cross.
class_name QueueChip
extends UiScreen

## The cross: the search is called off.
signal cancelled

const CHIP := Color("363c40")
const GRASS := Color("6bbf59")
const BRICK := Color("c8463a")
const BRICK_DOWN := Color("b23d32")

## Searching since (ticks, ms), or -1; the players found ("3/40", "" until the server says).
var since := -1
var players := ""
## False for the forced first match: no cross.
var cancellable := true
var _rounded: FontFile
var _shown_at := 0.0
var _press := false

func _ready() -> void:
	_rounded = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	visible = false
	super._ready()

## Each frame: searching since `p_since` (-1: not), and whether START is out of sight.
func follow(p_since: int, p_players: String, start_hidden: bool, can_cancel: bool) -> void:
	var show_it := p_since >= 0 and start_hidden
	if show_it and not visible:
		_shown_at = Time.get_ticks_msec() / 1000.0
		_press = false
	since = p_since
	players = p_players
	cancellable = can_cancel
	visible = show_it
	if show_it:
		queue_redraw()

func _label() -> String:
	return Words.t("Finding players · {players}", {"players": players}) if players != "" else Words.t("Finding players")

func _clock() -> String:
	var secs := maxi(0, (Time.get_ticks_msec() - since) / 1000)
	return "%d:%02d" % [secs / 60, secs % 60]

## The clock's width: its digits all as wide as a 0 (tabular), 3.2 of them at least.
func _clock_width() -> float:
	var zero := text_width(_rounded, "0", 15.0)
	var c := _clock()
	return maxf(3.2 * zero, zero * (c.length() - 1) + text_width(_rounded, ":", 15.0))

func _chip() -> Rect2:
	var w := 14.25 + 8.0 + 8.0 + text_width(_rounded, _label(), 13.0) + 8.0 + _clock_width() + (8.0 + 26.0 if cancellable else 0.0) + 6.25
	return Rect2((size.x - w) / 2.0, size.y - maxf(10.0, safe_bottom) - 34.0, w, 34.0)

func _cross() -> Rect2:
	var chip := _chip()
	return Rect2(chip.end.x - 6.25 - 26.0, chip.position.y + 4.0, 26.0, 26.0)

## Only the chip takes taps; the screen under it keeps the rest.
func _has_point(at: Vector2) -> bool:
	return visible and _chip().has_point(at)

func _gui_input(event: InputEvent) -> void:
	accept_event()
	if not cancellable or not (event is InputEventMouseButton) or event.button_index != MOUSE_BUTTON_LEFT:
		return
	# (A finger's width around the cross.)
	var hit := _cross().grow(6.0).has_point(event.position)
	if event.pressed:
		_press = hit
	elif _press:
		_press = false
		if hit:
			cancelled.emit()

func _draw() -> void:
	if since < 0:
		return
	var t := Time.get_ticks_msec() / 1000.0 - _shown_at
	var still := bool(GameSettings.get_value("reducedMotion"))
	var up := 1.0 if still else UiScreen.bezier(clampf(t / 0.24, 0.0, 1.0), 0.34, 1.56, 0.64, 1.0)
	var chip := _chip()
	set_xf(Transform2D(0.0, Vector2(0.0, 34.0 * 1.4 * (1.0 - up))))
	round_rect(chip, 17.0, Color.WHITE)
	round_rect(chip.grow(-2.25), 14.75, CHIP)
	var y := chip.get_center().y
	var x := chip.position.x + 14.25
	var ph := fmod(t / 1.2, 1.0)
	var fade := 1.0 if still else lerpf(1.0, 0.25, UiScreen.bezier(1.0 - absf(ph * 2.0 - 1.0), 0.42, 0.0, 0.58, 1.0))
	draw_circle(Vector2(x + 4.0, y), 4.0, Color(GRASS, fade), true, -1.0, true)
	x += 16.0
	var label := _label()
	var lw := text_width(_rounded, label, 13.0)
	text(_rounded, label, Rect2(x, y - 10.0, lw + 2.0, 20.0), 13.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	x += lw + 8.0
	var zero := text_width(_rounded, "0", 15.0)
	for c in _clock():
		var cw := zero if c != ":" else text_width(_rounded, ":", 15.0)
		text(_rounded, c, Rect2(x, y - 10.0, cw, 20.0), 15.0, Color.WHITE)
		x += cw
	if cancellable:
		var c := _cross().get_center()
		draw_circle(c, 13.0, BRICK_DOWN if _press else BRICK, true, -1.0, true)
		for turn in [PI / 4.0, -PI / 4.0]:
			draw_set_transform_matrix(base_xf * Transform2D(turn, c))
			draw_line(Vector2(-6, 0), Vector2(6, 0), Color.WHITE, 2.5, true)
		draw_set_transform_matrix(base_xf)
