# The Inventory's Weapons tab (ui/screens/weaponsTab.ts WeaponsTab, styles/weapons-tab.css), drawn
# for InventoryScreen with its helpers: the guns down the left (the focused one dark; the last one
# tapped is the lobby's), the focused gun turning on the sky stage with its name and "skin · kind",
# and its own skin cards, two across (the name in a strip of the skin's rarity, the gun wearing it,
# what the foot says: Equipped, Equip, a price, Battle pass, parts, Not in shop). An owned card goes
# on the gun at once; a locked one is previewed, with how to get it on the stage (price, PASS and
# tier, or the crate's parts) and the shop clock. What every card says comes from the live rules
# (tools/sim/inventory.ts inventoryWeapons); the pictures are live's own renders (ui/weapons/,
# captured by tools/ref/live-shots.mjs INVENTORY_TAB=weapons). Laid out as live measures at 844 x 390
# (@media max-height 420px; the taller layout from the same CSS otherwise).
class_name InventoryWeapons
extends RefCounted

const DARK := Color("02265a")
const YELLOW := Color("ffd21f")
const GREEN := Color("35c03e")
const WINDOW := Color("29b8f7")
const WINDOW_LIGHT := Color("63d1ff")
const AWAY_INK := Color("bcd3ee")
## weaponsTab WEAPON_VIEW.
const VIEW := {"yaw": PI / 2.0, "zoom": 0.62, "focus_y": 1.15, "lift_y": 0.0}
## A card name's size on one line, on two, and the least a long word shrinks to (NAME_SIZE).
const NAME_ONE := 13.0
const NAME_TWO := 11.5
const NAME_LEAST := 9.0
## The get button's lip (box-shadow inset 0 -5px) by kind.
const LIP := {"shop": Color("1f9a3a"), "pass": Color("f0a000"), "parts": Color("011a40")}
const FACE := {"shop": GREEN, "pass": YELLOW, "parts": DARK}
## The button's price or tier (.armory-get__value computes to 16 px in the phone layout).
const VALUE := 16.0

var s: InventoryScreen
## save.inventory.ownedWeaponSkins, loadout.weaponSkinIds, inventory.skinParts, loadout.lobbyWeapon.
var owned_skins: Array = []
var weapon_skin_ids: Dictionary = {}
var skin_parts: Dictionary = {}
var lobby_weapon := "ranger"
var focused := "ranger"
## The card being previewed: "" (what the gun wears), "default" or a skin id.
var preview := ""
var model := {}

var r := {}                 # layout rects (CSS px, screen space)
var rows: Array = []        # [{id, rect (rail content coords)}]
var rail_scroll := 0.0
var rail_max := 0.0
var _icons := {}
var _pictures := {}         # card id -> Texture2D (the focused gun's)
var _pictures_of := ""
var _window_tex: ImageTexture

func _init(screen: InventoryScreen) -> void:
	s = screen
	for id in ["sidearm", "ranger", "burst", "spark", "scatter", "hunter", "magnum", "bolt", "hailstorm", "thumper", "longshot", "viper"]:
		var path := "res://ui/weapons/rows/%s.png" % id
		if ResourceLoader.exists(path):
			_icons[id] = load(path)

## WeaponsTab.render + show: opens on the lobby's gun in what it wears.
func open() -> void:
	focused = lobby_weapon
	preview = ""
	refresh()
	_scroll_rail_to(focused)

func refresh() -> void:
	var state := {"ownedSkins": owned_skins, "weaponSkinIds": weapon_skin_ids, "skinParts": skin_parts, "focused": focused}
	if preview != "":
		state["preview"] = preview
	model = s.sim.inventory_weapons(state)
	if _pictures_of != focused:
		_pictures.clear()
		_pictures_of = focused
		for c in model.get("cards", []):
			var path := "res://ui/weapons/skins/%s.png" % (str(focused) + "-default" if c.id == "default" else str(c.id))
			if ResourceLoader.exists(path):
				_pictures[c.id] = load(path)

## The skin the stage shows: "" for the gun's own finish.
func stage_skin() -> String:
	var p := str(model.get("preview", "default"))
	return "" if p == "default" else p

# --- Layout ---------------------------------------------------------------------------------------

func layout(inner: Rect2, tall: bool) -> void:
	# .armory columns: clamp(96px, 15%, 130px) 1fr clamp(220px, 38%, 300px), gap 8 (taller screens:
	# clamp(118px, 16%, 168px) 1fr clamp(236px, 36%, 360px), gap 10).
	var gap := 10.0 if tall else 8.0
	var rail_w := clampf(inner.size.x * (0.16 if tall else 0.15), 118.0 if tall else 96.0, 168.0 if tall else 130.0)
	var side_w := clampf(inner.size.x * (0.36 if tall else 0.38), 236.0 if tall else 220.0, 360.0 if tall else 300.0)
	r.rail = Rect2(inner.position, Vector2(rail_w, inner.size.y))
	r.showcase = Rect2(inner.position.x + rail_w + gap, inner.position.y, inner.size.x - rail_w - side_w - 2.0 * gap, inner.size.y)
	var side := Rect2(r.showcase.end.x + gap, inner.position.y, side_w, inner.size.y)
	r.side = side
	r.head = Rect2(side.position, Vector2(side.size.x, 28.0))
	# Rows: border 2, padding 4 5 5 (5 6 6), the icon 24 (30) high, gap 1, the name; 6 apart in a
	# rail padded 2.
	r.row_icon = 30.0 if tall else 24.0
	r.row_name = 13.0 if tall else 11.0
	var row_h: float = 2.0 + (5.0 if tall else 4.0) + r.row_icon + 1.0 + r.row_name + (6.0 if tall else 5.0) + 2.0
	r.row_pad = Vector2(6.0 if tall else 5.0, 5.0 if tall else 4.0)
	rows.clear()
	var ids: Array = model.get("rows", [])
	for i in ids.size():
		rows.append({"id": ids[i].id, "name": Words.upper(str(ids[i].name)), "rect": Rect2(2.0, 2.0 + i * (row_h + 6.0), rail_w - 4.0, row_h)})
	rail_max = maxf(0.0, 4.0 + ids.size() * row_h + maxf(0, ids.size() - 1) * 6.0 - r.rail.size.y)
	rail_scroll = clampf(rail_scroll, 0.0, rail_max)
	# The skins: 2 across in a grid padded 3, gap 8; a card is its 30 px band, a 2:1 window and the
	# 24 px foot inside a 2 px border. The grid is as tall as its cards, up to what the panel leaves
	# under the head (and the drop-only note, 17 + 8).
	var cards: Array = model.get("cards", [])
	var card_w := (side.size.x - 6.0 - 8.0) / 2.0
	var card_h := 4.0 + 30.0 + (card_w - 4.0) / 2.0 + 24.0
	var note := str(model.get("focus", {}).get("note", ""))
	var below := 25.0 if note != "" else 0.0
	var rows_n := ceili(cards.size() / 2.0)
	var content := 6.0 + rows_n * card_h + maxf(0, rows_n - 1) * 8.0
	var room := side.size.y - 36.0 - below
	r.grid = Rect2(side.position.x, side.position.y + 36.0, side.size.x, minf(content, room))
	r.note = Rect2(side.position.x, r.grid.end.y + 8.0, side.size.x, 17.0)
	s._cards.clear()
	for i in cards.size():
		s._cards.append({"id": cards[i].id, "card": cards[i], "rect": Rect2(3.0 + (i % 2) * (card_w + 8.0), 3.0 + (i / 2) * (card_h + 8.0), card_w, card_h)})
	s._max_scroll = maxf(0.0, content - r.grid.size.y)
	s._scroll = clampf(s._scroll, 0.0, s._max_scroll)
	r.card_window = Vector2(card_w - 4.0, (card_w - 4.0) / 2.0)
	# The stage's button and clock: right 10, bottom 10 (the clock bottom 60) in the padding box.
	var pad: Rect2 = (r.showcase as Rect2).grow(-2.0)
	r.get = Rect2()
	var get: Variant = model.get("get")
	if get is Dictionary:
		var w := _get_width(get)
		r.get = Rect2(pad.end.x - 10.0 - w, pad.end.y - 10.0 - 44.0, w, 44.0)
	r.clock = Rect2()
	if model.get("clock") != null:
		var cw := 2.0 + 4.0 + 18.0 + 4.0 + s.text_width(s.display_font(), str(model.clock), 14.0) + 9.0 + 2.0
		r.clock = Rect2(pad.end.x - 10.0 - cw, pad.end.y - 60.0 - 26.0, cw, 26.0)

func _get_width(get: Dictionary) -> float:
	match str(get.kind):
		"parts":
			return 150.0
		"pass":
			var w := 0.0
			if get.has("pass"):
				w += s.text_width(s.display_font(), str(get.pass), 12.0) + 10.0 + 7.0
			return maxf(112.0, 6.0 + 32.0 + w + s.text_width(s.display_font(), str(get.value), VALUE))
		_:
			return maxf(112.0, 6.0 + 32.0 + 26.0 + 7.0 + s.text_width(s.display_font(), str(get.amount), VALUE))

func _scroll_rail_to(id: String) -> void:
	for row in rows:
		if row.id != id:
			continue
		var rr: Rect2 = row.rect
		if rr.position.y < rail_scroll or rr.end.y > rail_scroll + r.rail.size.y:
			# scrollIntoView({block: "nearest"}): its edge on the scrollport's (live: Longshot at 307).
			rail_scroll = clampf(rr.end.y - r.rail.size.y if rr.end.y > rail_scroll + r.rail.size.y else rr.position.y, 0.0, rail_max)

# --- Drawing --------------------------------------------------------------------------------------

## The rail (its own clipped control at r.rail).
func draw_rail(control: Control) -> void:
	s.ci = control
	for row in rows:
		var rr: Rect2 = row.rect
		rr.position.y -= rail_scroll
		if rr.end.y < -4.0 or rr.position.y > r.rail.size.y + 4.0:
			continue
		var on: bool = row.id == focused
		if s._press == "rail" and s._press_card == row.id and not s._dragged:
			s.set_xf(Transform2D(0.0, Vector2(0.96, 0.96), 0.0, rr.get_center()) * Transform2D(0.0, -rr.get_center()))
		s._box(rr, 12.0, DARK if on else Color.WHITE, DARK, 2.0)
		var icon: Texture2D = _icons.get(row.id)
		var box := Rect2(rr.position + Vector2(2.0, 2.0) + r.row_pad, Vector2(rr.size.x - 4.0 - 2.0 * r.row_pad.x, r.row_icon))
		if icon:
			# object-fit: contain, then scale(1.3) about the box's centre.
			var k := minf(box.size.x / icon.get_width(), box.size.y / icon.get_height()) * 1.3
			var sz := Vector2(icon.get_width(), icon.get_height()) * k
			control.draw_texture_rect(icon, Rect2(box.get_center() - sz / 2.0, sz), false)
		s.text(s.display_font(), row.name, Rect2(rr.position.x, box.end.y + 1.0, rr.size.x, r.row_name), r.row_name, Color.WHITE if on else DARK)
		s.set_xf(Transform2D.IDENTITY)
	s.ci = s

## The skin cards (the screen's roster control at r.grid, scrolled by its _scroll).
func draw_cards(control: Control) -> void:
	s.ci = control
	if _window_tex == null or _window_tex.get_width() != roundi(r.card_window.x * 2.0):
		_window_tex = _gradient(r.card_window, Vector2(0.5, 0.5), 0.75)
	for c in s._cards:
		var cr: Rect2 = c.rect
		cr.position.y -= s._scroll
		if cr.end.y < -6.0 or cr.position.y > r.grid.size.y + 6.0:
			continue
		var card: Dictionary = c.card
		if s._press_card == c.id and not s._dragged and not bool(card.disabled):
			s.set_xf(Transform2D(0.0, Vector2(0.95, 0.95), 0.0, cr.get_center()) * Transform2D(0.0, -cr.get_center()))
		if bool(card.selected):
			# outline: 3px var(--armory-yellow), outside the border.
			s._box(cr.grow(3.0), 15.0, Color(0, 0, 0, 0), YELLOW, 3.0)
		s._box(cr, 12.0, Color(str(card.strip)), DARK, 2.0)
		var inner := cr.grow(-2.0)
		var window := Rect2(inner.position + Vector2(0, 30.0), r.card_window)
		control.draw_texture_rect(_window_tex, window, false, Color.WHITE)
		var pic: Texture2D = _pictures.get(c.id)
		if pic:
			var area := Rect2(window.get_center() - window.size * 0.48, window.size * 0.96)
			var k := minf(area.size.x / pic.get_width(), area.size.y / pic.get_height())
			var sz := Vector2(pic.get_width(), pic.get_height()) * k
			control.draw_texture_rect(pic, Rect2(area.get_center() - sz / 2.0, sz), false, Color.WHITE)
		_card_name(str(card.name), Rect2(inner.position + Vector2(8.0, 0.0), Vector2(inner.size.x - 16.0, 30.0)))
		_foot(card.foot, Rect2(inner.position.x, inner.end.y - 24.0, inner.size.x, 24.0))
		if bool(card.disabled):
			# opacity: .5 on the whole card: over the panel's plain colour, the same as that colour
			# laid over it at half strength (alpha per layer let the layers show through).
			s._box(cr.grow(3.0), 15.0, Color(_panel_at(r.grid.position.y + cr.get_center().y), 0.5), Color(0, 0, 0, 0), 0.0)
		s.set_xf(Transform2D.IDENTITY)
	s.ci = s

## The panel's colour at screen height y (CSS px): its gentle gradient, as sampled from live
## (230, 240, 250) at 120 to (214, 229, 245) at 350.
static func _panel_at(y: float) -> Color:
	return Color8(230, 240, 250).lerp(Color8(214, 229, 245), clampf((y - 120.0) / 230.0, 0.0, 1.0))

## fitNames: one line at 13 when it fits, else two lines at 11.5, a single word too long for them
## shrinking by half pixels down to 9.
func _card_name(name: String, band: Rect2) -> void:
	var f := s.display_font()
	if s.text_width(f, name, NAME_ONE, 0.01 * NAME_ONE) <= band.size.x:
		s.text(f, name, Rect2(band.position.x, band.position.y + (30.0 - 14.7) / 2.0, band.size.x, 13.0), NAME_ONE, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, UiScreen.INK, 0.01 * NAME_ONE)
		return
	var size := NAME_TWO
	var lines := _wrap(name, size, band.size.x)
	while (lines.size() > 2 or _widest(lines, size) > band.size.x) and size > NAME_LEAST:
		size -= 0.5
		lines = _wrap(name, size, band.size.x)
	var lh := size * 0.98
	var top := band.position.y + (30.0 - (lh * lines.size() + size * 0.13)) / 2.0
	for i in mini(lines.size(), 2):
		s.text(f, lines[i], Rect2(band.position.x, top + i * lh, band.size.x, lh), size, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)

func _wrap(name: String, size: float, width: float) -> Array:
	var lines := []
	var line := ""
	for word in name.split(" "):
		var next := word if line == "" else line + " " + word
		if line != "" and s.text_width(s.display_font(), next, size) > width:
			lines.append(line)
			line = word
		else:
			line = next
	lines.append(line)
	return lines

func _widest(lines: Array, size: float) -> float:
	var w := 0.0
	for l in lines:
		w = maxf(w, s.text_width(s.display_font(), l, size))
	return w

## The foot: Equipped on green, Equip on the strip, the rest on the dark (Not in shop smaller and
## paler); a price is its coin or gem (15 px) and the amount.
func _foot(foot: Dictionary, box: Rect2) -> void:
	var state := str(foot.state)
	if state == "equipped":
		s._box(box, 0.0, GREEN, Color(0, 0, 0, 0), 0.0, 10.0)
	elif state == "locked" or state == "away":
		s._box(box, 0.0, DARK, Color(0, 0, 0, 0), 0.0, 10.0)
	var f := s.display_font()
	if foot.has("amount"):
		var amount := str(foot.amount)
		var w := 15.0 + 4.0 + s.text_width(f, amount, 13.0)
		var x := box.get_center().x - w / 2.0
		s.ci.draw_texture_rect(s._tex.get("coin-token" if foot.has("coin") else "gem-token"), Rect2(x, box.get_center().y - 7.5, 15.0, 15.0), false, Color.WHITE)
		s.text(f, amount, Rect2(x + 19.0, box.position.y, w, box.size.y), 13.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
		return
	var away := state == "away"
	s.text(f, str(foot.text), Rect2(box.position.x, box.position.y + 0.5, box.size.x, box.size.y), 11.0 if away else 13.0, AWAY_INK if away else Color.WHITE)

## The skins' head (the dark SKINS tab cut on a slant, the count right) and the drop-only note.
func draw_side() -> void:
	var head: Rect2 = r.head
	s.round_rect(head, 6.0, Color(DARK, 0.14))
	var f := s.display_font()
	var title_w := 11.0 + s.text_width(f, Words.upper(Words.t("Skins")), 15.0) + 20.0
	s.round_rect(Rect2(head.position, Vector2(12.0, head.size.y)), 6.0, DARK)
	s.ci.draw_colored_polygon(PackedVector2Array([head.position + Vector2(6, 0), head.position + Vector2(title_w, 0),
		head.position + Vector2(title_w - 10.0, head.size.y), head.position + Vector2(6, head.size.y)]), DARK)
	s.text(f, Words.upper(Words.t("Skins")), Rect2(head.position + Vector2(11.0, 0), Vector2(title_w, head.size.y)), 15.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	var count := str(model.get("focus", {}).get("count", ""))
	s.text(s._rounded, count, Rect2(head.position.x, head.position.y, head.size.x - 10.0, head.size.y), 12.0, DARK, HORIZONTAL_ALIGNMENT_RIGHT)
	var note := str(model.get("focus", {}).get("note", ""))
	if note != "":
		s.text(s._rounded, note, r.note, 11.0, DARK, HORIZONTAL_ALIGNMENT_LEFT)

## Over the 3D: the name (22 px, ringed, a 3.5 px drop) and "skin · kind" (15 px yellow, ringed),
## top left; Words.t("Drag to spin") bottom left unless the get button shows; the clock and the button.
func draw_overlay() -> void:
	var pad := (r.showcase as Rect2).grow(-2.0)
	var f := s.display_font()
	var focus: Dictionary = model.get("focus", {})
	var tall: bool = r.row_icon > 24.0
	var ns := 28.0 if tall else 22.0
	s.text(f, Words.upper(str(focus.get("name", ""))), Rect2(pad.position + Vector2(12, 10), Vector2(pad.size.x - 24.0, ns)), ns, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 1.5, 2.0, DARK)
	s.text(f, str(focus.get("line", "")), Rect2(pad.position + Vector2(12, 10.0 + ns + 3.0), Vector2(pad.size.x - 24.0, 15.0)), 15.0, YELLOW, HORIZONTAL_ALIGNMENT_LEFT, 1.5, 0.0, DARK)
	var get: Variant = model.get("get")
	if not (get is Dictionary):
		s.text(f, Words.t("Drag to spin"), Rect2(pad.position.x + 12.0, pad.end.y - 9.0 - 14.0, 200.0, 14.0), 12.0, Color(1, 1, 1, 0.75), HORIZONTAL_ALIGNMENT_LEFT)
	if (r.clock as Rect2).size.x > 0.0:
		var cr: Rect2 = r.clock
		s._box(cr, 8.0, Color.WHITE, DARK, 2.0)
		s.ci.draw_texture_rect(s._tex.get("armory-clock"), Rect2(cr.position.x + 2.0 + 4.0, cr.get_center().y - 9.0, 18.0, 18.0), false)
		s.text(f, str(model.clock), Rect2(cr.position.x + 2.0 + 4.0 + 18.0 + 4.0, cr.position.y, cr.size.x, cr.size.y), 14.0, DARK, HORIZONTAL_ALIGNMENT_LEFT)
	if get is Dictionary:
		_draw_get(get)

## The chunky button: a 3 px dark border, radius 12, its face and a 5 px lip inside the bottom.
func _draw_get(get: Dictionary) -> void:
	var gr: Rect2 = r.get
	var kind := str(get.kind)
	if s._press == "get":
		s.set_xf(Transform2D(0.0, Vector2(0.94, 0.94), 0.0, gr.get_center()) * Transform2D(0.0, -gr.get_center()))
	s._box(gr, 12.0, FACE.get(kind, GREEN), DARK, 3.0)
	s._box(Rect2(gr.position.x + 3.0, gr.end.y - 3.0 - 5.0, gr.size.x - 6.0, 5.0), 0.0, LIP.get(kind, LIP.shop), Color(0, 0, 0, 0), 0.0, 9.0)
	var f := s.display_font()
	var mid := gr.position.y + 3.0 + (gr.size.y - 6.0 - 4.0) / 2.0
	match kind:
		"parts":
			# The crate (50 px, pulled out past the left), the bar of parts in the skin's colour.
			var x := gr.position.x + 3.0 + 4.0
			s.ci.draw_texture_rect(s._tex.get("weapon-crate"), Rect2(x - 14.0, mid - 25.0 - 2.0, 50.0, 50.0), false)
			var bar := Rect2(x - 14.0 + 50.0 - 2.0 + 4.0, mid - 11.0, gr.end.x - 3.0 - 12.0 - (x - 14.0 + 50.0 - 2.0 + 4.0), 22.0)
			s._box(bar, 7.0, Color("0f4f9e"), Color(0, 0, 0, 0), 0.0)
			var fill := float(get.get("fill", 0.0))
			if fill > 0.0:
				s._box(Rect2(bar.position, Vector2(bar.size.x * fill, bar.size.y)), 7.0, Color(str(get.strip)), Color(0, 0, 0, 0), 0.0)
			s._box(bar, 7.0, Color(0, 0, 0, 0), Color.WHITE, 2.0)
			s.text(f, "%d/%d" % [int(get.have), int(get.need)], bar, 15.0, Color.WHITE)
		"pass":
			var w := s.text_width(f, str(get.value), VALUE)
			var chip_w := 0.0
			if get.has("pass"):
				chip_w = s.text_width(f, str(get.pass), 12.0) + 10.0
			var x := gr.get_center().x - (chip_w + (7.0 if chip_w > 0.0 else 0.0) + w) / 2.0
			if chip_w > 0.0:
				var chip := Rect2(x, mid - 8.5, chip_w, 17.0)
				s.round_rect(chip, 5.0, DARK)
				s.text(f, str(get.pass), Rect2(chip.position + Vector2(0, 0.5), chip.size), 12.0, YELLOW)
				x += chip_w + 7.0
			s.text(f, str(get.value), Rect2(x, mid - 9.5, w, 19.0), VALUE, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
		_:
			var amount := str(get.amount)
			var w := 26.0 + 7.0 + s.text_width(f, amount, VALUE)
			var x := gr.get_center().x - w / 2.0
			s.ci.draw_texture_rect(s._tex.get("coin-token" if get.has("coin") else "gem-token"), Rect2(x, mid - 13.0, 26.0, 26.0), false)
			s.text(f, amount, Rect2(x + 33.0, mid - 9.5, w, 19.0), VALUE, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	s.set_xf(Transform2D.IDENTITY)

## radial-gradient(circle at `at`, light, window `stop`) to the farthest corner, in sRGB as CSS,
## at 2 px per CSS px.
static func _gradient(box: Vector2, at: Vector2, stop: float) -> ImageTexture:
	var w := maxi(1, roundi(box.x * 2.0))
	var h := maxi(1, roundi(box.y * 2.0))
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var c := Vector2(at.x * w, at.y * h)
	var far := maxf(c.length(), maxf(Vector2(w - c.x, c.y).length(), maxf(Vector2(c.x, h - c.y).length(), Vector2(w - c.x, h - c.y).length())))
	for y in h:
		for x in w:
			var t := Vector2(x + 0.5, y + 0.5).distance_to(c) / far
			img.set_pixel(x, y, WINDOW_LIGHT.lerp(WINDOW, clampf(t / stop, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)

# --- Input ----------------------------------------------------------------------------------------

func row_at(p: Vector2) -> String:
	var local := p - (r.rail as Rect2).position + Vector2(0, rail_scroll)
	for row in rows:
		if (row.rect as Rect2).has_point(local):
			return row.id
	return ""

## A row: that gun focused in what it wears; a new one is also the lobby's (onSelectLobbyWeapon:
## saved, "equip"); the same one again just "tap".
func tap_row(id: String) -> String:
	if id == "":
		return ""
	focused = id
	preview = ""
	refresh()
	_scroll_rail_to(id)
	if id != lobby_weapon:
		lobby_weapon = id
		return "lobby"
	return "tap"

## A card (pick): previewed; an owned one not worn goes on the gun (onSelectWeaponSkin: saved,
## "equip"). Otherwise the press's own sound: the worn card "tap", any other "select". A supply-drop
## gun's cards are disabled: nothing.
func tap_card(id: String) -> String:
	var card: Dictionary = {}
	for c in model.get("cards", []):
		if c.id == id:
			card = c
	if card.is_empty() or bool(card.disabled):
		return ""
	var was_equipped := bool(card.equipped)
	preview = id
	if bool(card.owned) and not was_equipped:
		if id == "default":
			weapon_skin_ids.erase(focused)
		else:
			weapon_skin_ids[focused] = id
		refresh()
		return "equip"
	refresh()
	return "tap" if was_equipped else "select"
