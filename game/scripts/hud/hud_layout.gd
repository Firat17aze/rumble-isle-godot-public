# Where the match HUD's pieces sit, in CSS px (iOS points), from the live game's CSS formulas
# (styles/skin.css landscape-phone block, tokens.css, match.css, map-hud.css, reload-button.css),
# checked against the live page measured at 844x390 and at 852x393 with a 59 px notch
# (tools/ref/live-shots.mjs, build/ref*/match-layout.json).
class_name HudLayout
extends RefCounted

var w := 844.0
var h := 390.0
## The notch side's inset only (tokens.css --safe-left/--safe-right), and the bottom/top insets.
var safe_left := 0.0
var safe_right := 0.0
var safe_top := 0.0
var safe_bottom := 0.0

var control_size := 0.0
var aim_size := 0.0
var aim_spill := 0.0
var side := 0.0
var bottom_offset := 0.0
var stick_bottom := 0.0
## match.css body[data-mode="soccer"]: soccer keeps the ordinary stick size and zero spill.
var soccer := false
var left_stick := Rect2()
var right_stick := Rect2()
var reload := Rect2()
var emote := Rect2()
var mark := Rect2()
## Duo and Squad: the squad list's old place keeps the spot under the map free (mark-button.css data-team).
var mark_team := Rect2()
var strip := Vector2.ZERO           # top-left of the alive/KO/settings row
var weapon_card := Rect2()
var minimap := Rect2()
var ring := Rect2()
var health := Rect2()               # the shell: the track is 2 px below its top, 20 px tall

var pad := 10.0                     # the side padding (--map-left)
var tile := Vector2(66.8, 36)       # a counter (alive, KO); the gear is a square of its height
var stat_px := 17.0                 # its number, and its icon's size
var stat_icon := 18.0
var map_top := 56.0                 # --map-top: what hangs under the counters is placed from it

## Settings > Controls (data/controls.ts): the sticks' and the buttons' size, and the moved controls
## (id -> {x, y}: the control's centre as a share of the screen); a missing one keeps its designed place.
const CONTROL_IDS := ["move", "aim", "emote", "reload", "mark"]
var control_scale := 1.0
var spots := {}
## The sticks' designed top at the chosen size: the supply callout stands on it (supply-notice.css).
var stick_top := 0.0

## Centred on the saved spot (or where it was designed), grown about its centre.
func _placed(id: String, r: Rect2) -> Rect2:
	var c := r.get_center()
	var spot: Variant = spots.get(id)
	if spot is Dictionary:
		c = Vector2(float(spot.x) * w, float(spot.y) * h)
	var sz := r.size * control_scale
	return Rect2(c - sz / 2.0, sz)

## A control's box by its id.
func control(id: String, team := false) -> Rect2:
	match id:
		"move":
			return left_stick
		"aim":
			return right_stick
		"emote":
			return emote
		"reload":
			return reload
	return mark_team if team else mark

## Screens over 520 CSS px tall (tablets): the stylesheets' own sizes, not the landscape-phone block.
func _tall() -> void:
	pad = 14.0
	tile = Vector2(71.3, 40)
	stat_px = 19.0
	stat_icon = 20.0
	var vmin := minf(w, h) / 100.0
	control_size = clampf(17.0 * vmin, 92.0, 132.0)
	side = clampf(w * 0.1, 16.0, control_size * 0.76)
	bottom_offset = clampf(h * 0.12, 20.0, control_size * 1.15)

func compute() -> void:
	var tall := h > 520.0 or w <= h
	pad = 10.0
	tile = Vector2(66.8, 36)
	stat_px = 17.0
	stat_icon = 18.0
	control_size = clampf(h * 0.24, 72.0, 104.0)
	side = clampf(w * 0.04, 16.0, 48.0)
	bottom_offset = clampf(h * 0.055, 16.0, 28.0)
	if tall:
		_tall()
	stick_bottom = maxf(bottom_offset, safe_bottom + bottom_offset)
	var lx := maxf(side, safe_left + side)
	var rx := maxf(side, safe_right + side)
	# match.css --aim-size / --aim-spill / .joystick.right: 1.3x the move stick (capped at 132 px
	# unless the move stick is already that wide; soccer keeps the ordinary size), centred about the
	# same point and clamped 4 px inside the screen even at control_scale 1.3.
	aim_size = control_size if soccer else maxf(control_size, minf(control_size * 1.3, 132.0))
	aim_spill = 0.0 if soccer else maxf(0.0, (aim_size * control_scale - control_size) / 2.0)
	var aim_inset := (aim_size - control_size) / 2.0
	var aim_edge := aim_size * (control_scale - 1.0) / 2.0 + 4.0
	var aim_right := maxf(aim_edge, rx - aim_inset)
	var aim_bottom := maxf(aim_edge, stick_bottom - aim_inset)
	left_stick = Rect2(lx, h - stick_bottom - control_size, control_size, control_size)
	right_stick = Rect2(w - aim_right - aim_size, h - aim_bottom - aim_size, aim_size, aim_size)
	# reload-button.css / match.css .hud-emote-button: step out from the bigger aim stick by aim_spill.
	reload = Rect2(w - (rx + control_size + aim_spill + 10.0) - 40.0, h - (stick_bottom + control_size * 0.55) - 40.0, 40, 40)
	emote = Rect2(w - maxf(14.0, safe_right) - 40.0, h - (stick_bottom + control_size + aim_spill + 12.0) - 40.0, 40, 40)
	var top := maxf(14.0 if tall else 8.0, safe_top)
	map_top = top + (50.0 if tall else 48.0)
	strip = Vector2(maxf(pad, safe_left), top)
	var map := clampf(h * 0.22, 88.0, 176.0) if tall else clampf((h - safe_top - safe_bottom - 184.0) * 0.8, 48.0, 96.0)
	minimap = Rect2(w - maxf(pad, safe_right) - map, top, map, map)
	var weapon_size := maxf(66.0, map * 0.8)
	weapon_card = Rect2(minimap.position.x - 10.0 - weapon_size, top, weapon_size, weapon_size)
	mark = Rect2(minimap.get_center().x - 20.0, top + map + 6.0, 40, 40)
	mark_team = Rect2(minimap.end.x - (132.0 if h <= 410.0 else 156.0) - 6.0 - 40.0, top + map + 10.0, 40, 40)
	var ring_size := clampf(h * 0.14, 50.0, 70.0)
	ring = Rect2(w / 2.0 - ring_size / 2.0, maxf(12.0, safe_top), ring_size, ring_size)
	var hw := minf(360.0, w * 0.34) if tall else minf(260.0, w * 0.32)
	health = Rect2(w / 2.0 - hw / 2.0, h - safe_bottom - (28.0 if tall else 14.0) - 24.0, hw, 24)
	stick_top = left_stick.position.y - control_size * (control_scale - 1.0) / 2.0
	left_stick = _placed("move", left_stick)
	right_stick = _placed("aim", right_stick)
	emote = _placed("emote", emote)
	reload = _placed("reload", reload)
	mark = _placed("mark", mark)
	mark_team = _placed("mark", mark_team)
