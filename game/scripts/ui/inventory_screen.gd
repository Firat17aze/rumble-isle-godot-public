# The lobby's Inventory (ui/screens/characters.ts CharactersScreen, styles/characters.css), its
# Characters tab: the tab row and owned count, the showcase in the focused character's rarity with
# the 3D preview (drag to turn), their name and title, the roster (4 across, two rows showing, it
# scrolls) and the button under it. Which cards show, which are owned and what the button says come
# from the live code (tools/sim/inventory.ts). Laid out as the live page measures it
# (tools/ref/live-shots.mjs INVENTORY: 844 x 390, panel 820 x 370 at 12,10); boxes captured from it
# (INVENTORY_SPRITES, 2 px per CSS px). The Emotes tab (emotesTab.ts, inventory-tabs.css): the dances
# the player may use (flat white cards, the rarity a stripe, a star on those in the quick menu), the
# focused one danced once on the preview (tap again to replay), ADD TO MENU / REMOVE FROM MENU.
# The Parachutes tab (parachutesTab.ts): the parachutes owned (3 across, the shop's canopy picture,
# EQUIPPED tagged), the focused canopy in 3D (drag any way), EQUIP.
# The Weapons tab (weaponsTab.ts): InventoryWeapons. The Effects tab (effectsTab.ts): the focused
# effect plays on your character over and over (CharacterPreview.show_effect), or they stand for the standard burst.
class_name InventoryScreen
extends UiScreen

## Close (the X): back to the lobby.
signal closed
## SELECT on an owned character: equip them.
signal selected(id: String)
## A tap that leaves the Inventory for another screen ("pass", "shop:<kind>:<id>").
signal tapped(name: String)
## The live UI sound a tap makes ("tap", "tab", "back", "open", "equip", "toggle-on", "toggle-off").
signal sound(name: String)
## The quick emote menu changed (the Emotes tab's button): the favourites now.
signal favorite_toggled(favorites: Array)
## EQUIP on the Parachutes tab: wear `id` from the next drop.
signal parachute_equipped(id: String)
## EQUIP on the Effects tab: what knocked-out players go out with ("elimination-default": the standard burst).
signal effect_equipped(id: String)
## The Weapons tab: `skin` now on `weapon` ("" its own finish: the entry goes), and the gun the
## lobby's hero holds (the last one tapped).
signal weapon_skin_equipped(weapon: String, skin: String)
signal lobby_weapon_selected(weapon: String)

const DIR := "res://ui/inventory/"
const DENSITY := 2.0
var TABS := [["characters", "Characters"], ["weapons", "Weapons"], ["emotes", "Emotes"], ["parachutes", "Parachutes"], ["effects", "Effects"]].map(
	func(t: Array) -> Array: return [t[0], Words.upper(Words.t(t[1]))])
## characters.css: each rarity's showcase spotlight (light, mid, edge) and card edge (the locked strip).
const SHOW := {
	"common": ["e6f3ff", "8db3d6", "5582b0"],
	"rare": ["9fd8ff", "2c87e8", "1a55c4"],
	"epic": ["d2adff", "7b3fe0", "5321c0"],
	"legendary": ["ffe58a", "f59a00", "e4600c"],
}
const CARD_EDGE := {"rare": "0b2f5c", "epic": "2e0f66", "legendary": "6b3a00"}
const STRIP := Color(15 / 255.0, 33 / 255.0, 64 / 255.0, 0.55)
const DIM := Color(8 / 255.0, 22 / 255.0, 52 / 255.0, 0.7)
## Round the window: the blue and the parachutes of the shop, the pass and Ranked (the near-black there
## should look like the other screens). Live has only a dark navy: its one 3D stage leaves the lobby for the preview,
## and nothing is left behind the dim. The app stops drawing the lobby's 3D meanwhile.
const BACKDROP := [Color("1784f0"), Color("0560d8")]
const BACKDROP_TILE := preload("res://ui/pass/parachute-tile.svg")
const COUNT_BG := Color(11 / 255.0, 47 / 255.0, 92 / 255.0, 0.45)
const PASS_INK := Color("02265a")
## inventory-tabs.css: the cards' rarity stripe and, on the Emotes tab, the picture's tile.
const STRIPE := {"common": "aab5bd", "rare": "2c87e8", "epic": "9b4dff", "legendary": "ff8a3d"}
const EMOTE_TILE := {"common": "eef3f6", "rare": "ddeeff", "epic": "efe2ff", "legendary": "ffeccc"}
## emotesTab EMOTE_VIEW, parachutesTab PARACHUTE_VIEW (the Characters tab's is the preview's own).
const EMOTE_VIEW := {"yaw": 0.3, "zoom": 0.95, "focus_y": 1.12, "lift_y": 0.04}
const PARACHUTE_VIEW := {"yaw": 0.9, "zoom": 0.7, "focus_y": 1.15, "lift_y": 0.0}
## effectsTab EFFECT_VIEW; inventory-tabs.css --effect-tile.
const EFFECT_VIEW := {"yaw": 0.3, "zoom": 1.35, "focus_y": 1.25, "lift_y": 0.05}
const EFFECT_TILE := {"common": "3d9ae8", "rare": "2c6fe8", "epic": "8644ec", "legendary": "ff9418"}
## inventory-card__tag: the EQUIPPED tag's green.
const TAG_GREEN := Color("6bbf59")
## dance-panel.css .emote-menu--stage: 2 x 5 slots of 38 px beside the preview's Emote button.
const STAGE_EMOTE_SLOT := 38.0

var sim: SimBridge
var owned: Array = []
var equipped := "rex"
var focused := "rex"
var tab := "characters"
## tools/sim/inventory.ts inventoryCharacters: {count, cards, focus}.
var model := {}
## The Emotes tab: inventoryEmotes {count, character, cards, focus}, the focused dance.
var emodel := {}
var efocused := ""
var _eicons := {}
## The Parachutes tab: what's owned and worn (save.inventory.ownedParachutes, loadout.parachuteId),
## inventoryParachutes's model, the focused one, the cards' canopy pictures.
var owned_parachutes: Array = []
var parachute := "chute-field"
var pmodel := {}
var pfocused := ""
var _banners := {}
## The Effects tab: what's owned and equipped (save.inventory.ownedEliminationEffects,
## loadout.eliminationEffectId), inventoryEffects's model, the focused one, the stage it plays on.
var owned_effects: Array = []
var effect := "elimination-default"
var fmodel := {}
var ffocused := ""
## The Characters preview's quick emote menu (characters.ts emotePicker "stage"): open state,
## pressed slot (-1 none), the focused character's favorites and key-pose icons, the dance playing.
var _emote_open := false
var _emote_press := -1
var _emote_items: Array = []
var _emote_icons := {}
var _preview_dancing := ""

var _tex := {}
var _pad := {}
var _portraits := {}
var _rounded: FontFile
var _r := {}
var _cards: Array = []          # [{id, rect (content coords)}]
var _scroll := 0.0
var _max_scroll := 0.0

var _show_bg: ColorRect
var _show_mat: ShaderMaterial
var _preview: CharacterPreview
var _preview_rect: TextureRect
var _overlay: Control
var _roster: Control
## The Weapons tab, and its rail of guns (a clipped box of its own: it scrolls apart from the cards).
var weapons: InventoryWeapons
var _rail: Control

# Touch: what the press started on, where, and whether it became a drag.
var _press := ""
var _press_at := Vector2.ZERO
var _press_scroll := 0.0
var _press_card := ""
var _dragged := false
var _last_x := 0.0
var _last_y := 0.0
var _last_t := 0.0

func _ready() -> void:
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "boxes.json"))
	for name in meta:
		_tex[name] = load(DIR + name + ".png")
		_pad[name] = float(meta[name].get("pad", 8.0))
	for svg in ["emote-face", "padlock", "clock", "gem-token", "coin-token", "armory-clock"]:
		_tex[svg] = load(DIR + svg + ".svg")
	_tex["emote-face-white"] = load("res://ui/lobby/emote-face-white.svg")
	_tex["weapon-crate"] = load(DIR + "weapon-crate.png")
	weapons = InventoryWeapons.new(self)
	_tex["board-olive"] = load(DIR + "board-olive.png")
	_rounded = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	# The showcase's spotlight, the 3D preview over it, then its words and the roster on top.
	_show_bg = ColorRect.new()
	_show_mat = ShaderMaterial.new()
	_show_mat.shader = preload("res://shaders/inventory_showcase.gdshader")
	_show_bg.material = _show_mat
	_show_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_show_bg)
	_preview = CharacterPreview.new()
	_preview.sim = sim
	add_child(_preview)
	_preview_rect = TextureRect.new()
	_preview_rect.texture = _preview.get_texture()
	_preview_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_preview_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The viewport's picture: linear, premultiplied over its clear (0, 0, 0, 0).
	var composite := ShaderMaterial.new()
	composite.shader = preload("res://shaders/preview_composite.gdshader")
	_preview_rect.material = composite
	add_child(_preview_rect)
	_preview.shown = _preview_rect
	_overlay = Control.new()
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)
	_roster = Control.new()
	_roster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_roster.clip_contents = true
	_roster.draw.connect(_draw_roster)
	add_child(_roster)
	_rail = Control.new()
	_rail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rail.clip_contents = true
	_rail.visible = false
	_rail.draw.connect(func() -> void: weapons.draw_rail(_rail))
	add_child(_rail)
	super._ready()

## Opens on the equipped character (CharactersScreen.onShow): focused, facing front, the roster
## scrolled to their row.
func open(owned_ids: Array, equipped_id: String) -> void:
	owned = owned_ids
	equipped = equipped_id
	focused = equipped_id
	_refresh()
	for card in model.get("cards", []):
		var path := DIR + "portraits/%s.png" % card.id
		if ResourceLoader.exists(path):
			_portraits[card.id] = load(path)
	_preview.reset_turn()
	_preview.show_character(focused)
	_scroll_to(focused)

func _process(_delta: float) -> void:
	# The preview's dance ends by itself after its length (characters.ts playDance onEnd).
	if tab == "characters" and _preview_dancing != "" and sim != null and sim.preview_dancing() == "":
		_preview_dancing = ""
		if _overlay:
			_overlay.queue_redraw()
	# The contact shadow under the 3D picture (the showcase draws it).
	var e := _preview.shadow_ellipse()
	if _preview.on_effect():
		_show_mat.set_shader_parameter("shadow_radii", Vector2.ZERO)
	elif e.size.x > 0.0:
		var k := minf(ui_scale, 2.0)
		_show_mat.set_shader_parameter("shadow_center", Vector2(2, 2) + e.get_center() / k)
		_show_mat.set_shader_parameter("shadow_radii", e.size / 2.0 / k)

func _refresh() -> void:
	model = sim.inventory_characters(owned, equipped, focused)
	if tab == "emotes":
		emodel = sim.inventory_emotes(equipped, efocused)
		efocused = str(emodel.get("focus", {}).get("id", ""))
	elif tab == "parachutes":
		pmodel = sim.inventory_parachutes(owned_parachutes, parachute, pfocused)
		pfocused = str(pmodel.get("focus", {}).get("id", ""))
	elif tab == "effects":
		fmodel = sim.inventory_effects(owned_effects, effect, ffocused)
		ffocused = str(fmodel.get("focus", {}).get("id", ""))
	elif tab == "weapons":
		weapons.refresh()
	var focus: Dictionary = _tab_model().get("focus", {})
	var show: Array = SHOW.get(str(focus.get("rarity", "rare")), SHOW.rare)
	var armory := tab == "weapons"
	if armory:
		# .armory-show: the sky, whatever the gun.
		show = [InventoryWeapons.WINDOW_LIGHT.to_html(false), InventoryWeapons.WINDOW.to_html(false), InventoryWeapons.WINDOW.to_html(false)]
	_show_mat.set_shader_parameter("light", _rgb(show[0]))
	_show_mat.set_shader_parameter("mid", _rgb(show[1]))
	_show_mat.set_shader_parameter("edge", _rgb(show[2]))
	_show_mat.set_shader_parameter("center_at", Vector2(0.5, 0.46) if armory else Vector2(0.5, 0.4))
	_show_mat.set_shader_parameter("mid_at", 0.72 if armory else 0.46)
	_show_mat.set_shader_parameter("pool_alpha", 0.0 if armory else 0.26)
	_show_mat.set_shader_parameter("inset_alpha", 0.0 if armory else 0.35)
	_show_mat.set_shader_parameter("radius", 14.0 if armory else 16.0)
	var ink := InventoryWeapons.DARK if armory else INK
	_show_mat.set_shader_parameter("ink", Vector3(ink.r, ink.g, ink.b))
	layout()
	_redraw()

static func _rgb(h: String) -> Vector3:
	var c := Color(h)
	return Vector3(c.r, c.g, c.b)

func _redraw() -> void:
	queue_redraw()
	if _overlay:
		_overlay.queue_redraw()
		_roster.queue_redraw()
		_rail.queue_redraw()

# --- Layout (CSS px) ----------------------------------------------------------------------------

## Over 430 px tall (Pro Max, tablets) live's phone block (characters.css max-height: 430px) doesn't
## apply: a taller header with the tabs at their own widths, more room in the body, a 34 px name
## with the bio under it, taller card names and button.
func _tall() -> bool:
	return size.y > 430.0

func layout() -> void:
	if _show_bg == null:
		return
	var tall := _tall()
	# .characters-screen padding: max(10px, safe top/bottom), max(12px, safe left/right).
	var l := maxf(12.0, safe_left)
	var r := maxf(12.0, safe_right)
	var t := maxf(10.0, safe_top)
	var b := maxf(10.0, safe_bottom)
	var panel := Rect2(l, t, size.x - l - r, size.y - t - b)
	_r.panel = panel
	# Header (max-height 430px: padding 4 6 6 8; 2 px rule under it).
	var header := Rect2(panel.position + Vector2(2, 2), Vector2(panel.size.x - 4.0, 64.0 if tall else 56.0))
	_r.header = header
	var row_y := header.position.y + (8.0 if tall else 4.0)
	var hgap := 8.0 if tall else 6.0
	_r.close = Rect2(header.end.x - (10.0 if tall else 6.0) - 44.0, row_y, 44.0, 44.0)
	var count_text := str(_tab_model().get("count", ""))
	var show_count := size.x > 720.0 and count_text != ""
	var count_w := text_width(display_font(), count_text, 13.0 if tall else 11.0) + (18.0 if tall else 10.0) if show_count else 0.0
	var count_h := 22.0 if tall else 19.0
	_r.count = Rect2(_r.close.position.x - hgap - count_w, row_y + (44.0 - count_h) / 2.0, count_w, count_h) if show_count else Rect2()
	var tabs_x := header.position.x + (18.0 if tall else 8.0)
	var tabs_end: float = (_r.count.position.x if show_count else _r.close.position.x) - hgap
	# .characters-tabs: 6 auto columns (5 tabs), gap 0.7vw (2..6), the spare room shared by all 6.
	var gap := clampf(size.x * 0.007, 2.0, 6.0)
	var pad := clampf(size.x * 0.01, 5.0, 14.0) if tall else clampf(size.x * 0.006, 3.0, 8.0)
	var naturals := []
	var total := 0.0
	for tb in TABS:
		var w := text_width(display_font(), tb[1], 16.0) + 2.0 * pad + 4.0
		naturals.append(w)
		total += w
	var spare := maxf(0.0, (tabs_end - tabs_x) - total - 5.0 * gap) / 6.0
	if tall:
		spare = 0.0
	var x := tabs_x
	var tab_rects := []
	for i in TABS.size():
		var w: float = naturals[i] + spare
		tab_rects.append(Rect2(x, row_y, w, 44.0))
		x += w + gap
	_r.tabs = tab_rects
	# Body: padding 8; the showcase beside the side column (minmax(300px, 46%)), gap 8.
	var body := Rect2(panel.position.x + 2.0, header.end.y, panel.size.x - 4.0, panel.end.y - 2.0 - header.end.y)
	var between := 12.0 if tall else 8.0
	var inner := body.grow(-between)
	_rail.visible = tab == "weapons"
	if tab == "weapons":
		weapons.layout(inner, size.y > 420.0)
		_r.showcase = weapons.r.showcase
		_r.grid = weapons.r.grid
		_r.button = Rect2()
		_rail.position = weapons.r.rail.position
		_rail.size = weapons.r.rail.size
		_place_stage(_r.showcase)
		return
	var side_w := maxf(300.0, inner.size.x * 0.46)
	var showcase := Rect2(inner.position, Vector2(inner.size.x - side_w - between, inner.size.y))
	_r.showcase = showcase
	var side := Rect2(showcase.end.x + between, inner.position.y, side_w, inner.size.y)
	var button_h := 52.0 if tall else 44.0
	_r.button = Rect2(side.position.x, side.end.y - button_h, side.size.x, button_h)
	var grid := Rect2(side.position, Vector2(side.size.x, side.size.y - button_h - (12.0 if tall else 6.0)))
	_r.grid = grid
	# The roster: 4 across (gap 8, padding 4 / 9), each card half the box's height less a gap.
	# Emotes: padding 4, rows of a third of the box (78 px at least).
	var card_w := (grid.size.x - 8.0 - 24.0) / 4.0
	# Parachutes: 3 across.
	var flat := _flat_tab()
	var cols := 3 if tab == "parachutes" else 4
	card_w = (grid.size.x - 8.0 - (cols - 1) * 8.0) / cols
	var pad_y := 4.0 if flat else 9.0
	var card_h := maxf(78.0, (grid.size.y - 8.0 - 16.0) / 3.0) if flat else (grid.size.y - 18.0 - 8.0) / 2.0
	_cards.clear()
	var cards: Array = _tab_model().get("cards", [])
	for i in cards.size():
		var col := i % cols
		var rw := i / cols
		_cards.append({"id": cards[i].id, "rect": Rect2(4.0 + col * (card_w + 8.0), pad_y + rw * (card_h + 8.0), card_w, card_h), "card": cards[i]})
	var rows := ceili(cards.size() / float(cols))
	_max_scroll = maxf(0.0, 2.0 * pad_y + rows * card_h + maxf(0, rows - 1) * 8.0 - grid.size.y)
	_scroll = clampf(_scroll, 0.0, _max_scroll)
	_place_stage(showcase)

## The 3D layers in the showcase's padding box; the words over everything; the cards' clip box.
func _place_stage(showcase: Rect2) -> void:
	var grid: Rect2 = _r.grid
	_show_bg.position = showcase.position
	_show_bg.size = showcase.size
	_show_mat.set_shader_parameter("box_size", showcase.size)
	_show_mat.set_shader_parameter("px_per_css", ui_scale)
	var stage := showcase.grow(-2.0)
	_preview_rect.position = stage.position
	_preview_rect.size = stage.size
	# At most 2 px per CSS px, as live (characterStage STAGE_POWER maxPixelRatio 2): an iPhone's 3x
	# would make the HDR + MSAA target 2.25 times bigger for no visible gain.
	var k := minf(ui_scale, 2.0)
	_preview.size = Vector2i(maxi(1, roundi(stage.size.x * k)), maxi(1, roundi(stage.size.y * k)))
	_overlay.position = Vector2.ZERO
	_overlay.size = size
	_roster.position = grid.position
	_roster.size = grid.size

func _tab_model() -> Dictionary:
	if tab == "weapons":
		return weapons.model
	return {"emotes": emodel, "parachutes": pmodel, "effects": fmodel}.get(tab, model)

## The tabs of flat white cards (inventory-tabs.css): Emotes, Parachutes, Effects.
func _flat_tab() -> bool:
	return tab == "emotes" or tab == "parachutes" or tab == "effects"

func _flat_focus() -> String:
	return {"emotes": efocused, "parachutes": pfocused, "effects": ffocused}.get(tab, "")

## scrollRosterTo: the card's row in view (9 px above it), only when it isn't already.
func _scroll_to(id: String) -> void:
	for c in _cards:
		if c.id != id:
			continue
		var r: Rect2 = c.rect
		var h: float = _r.grid.size.y
		if r.position.y < _scroll or r.end.y > _scroll + h:
			_scroll = clampf(r.position.y - 9.0, 0.0, _max_scroll)
	_redraw()

# --- Drawing ------------------------------------------------------------------------------------

func _draw() -> void:
	ci = self
	set_xf(Transform2D.IDENTITY)
	ci.draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)]),
		PackedColorArray([BACKDROP[0], BACKDROP[0], BACKDROP[1], BACKDROP[1]]))
	for y in ceili(size.y / 120.0):
		for x in ceili(size.x / 120.0):
			ci.draw_texture_rect(BACKDROP_TILE, Rect2(x * 120.0, y * 120.0, 120.0, 120.0), false)
	var panel: Rect2 = _r.panel
	nine(_tex.get("panel"), panel, _pad.panel, 18.0, DENSITY)
	nine(_tex.get("header"), _r.header, _pad.header, 4.0, DENSITY)
	for i in TABS.size():
		var tr: Rect2 = _r.tabs[i]
		var active: bool = TABS[i][0] == tab
		_pressed_xf(tr, "tab:" + str(TABS[i][0]), 0.96)
		nine(_tex.get("tab-active" if active else "tab"), tr, _pad.tab, 12.0, DENSITY)
		text(display_font(), TABS[i][1], Rect2(tr.position + Vector2(0, -0.5), tr.size), 16.0, INK if active else Color.WHITE)
		set_xf(Transform2D.IDENTITY)
	if _r.count.size.x > 0.0:
		round_rect(_r.count, 8.0, COUNT_BG)
		text(display_font(), str(_tab_model().get("count", "")), Rect2(_r.count.position + Vector2(0, 0.5), _r.count.size), 13.0 if _tall() else 11.0, Color.WHITE)
	_pressed_xf(_r.close, "close", 0.92)
	sprite(_tex.get("close"), _r.close.get_center(), _r.close.size, _pad.close)
	set_xf(Transform2D.IDENTITY)
	if tab == "weapons":
		weapons.draw_side()
		return
	_draw_button()

## A pressed control shrinks about its centre (bindTouchPressFeedback / :active scale).
func _pressed_xf(r: Rect2, name: String, by: float) -> void:
	if _press == name:
		set_xf(Transform2D(0.0, Vector2(by, by), 0.0, r.get_center()) * Transform2D(0.0, -r.get_center()))

func _draw_button() -> void:
	if _flat_tab():
		# ADD TO MENU / REMOVE FROM MENU / EQUIP orange; MENU FULL, EQUIPPED disabled
		# (characters-select:disabled green).
		var eb: Dictionary = _tab_model().get("focus", {}).get("button", {})
		var on := bool(eb.get("enabled", false))
		if _press == "button" and on:
			set_xf(Transform2D(0.0, Vector2.ONE, 0.0, Vector2(0, 2)))
		var eart := "select-orange" if on else "select-equipped"
		nine(_tex.get(eart), _r.button, _pad[eart], 13.0, DENSITY)
		text(display_font(), str(eb.get("label", "")), Rect2(_r.button.position + Vector2(0, -1.5), _r.button.size), 16.0, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 0.0, 0.0, INK, 0.64)
		set_xf(Transform2D.IDENTITY)
		return
	var focus: Dictionary = model.get("focus", {})
	var button: Dictionary = focus.get("button", {})
	var kind := str(button.get("kind", "equipped"))
	var r: Rect2 = _r.button
	var art: String = {"equipped": "select-equipped", "select": "select-orange", "pass": "select-pass", "bundle": "select-shop", "shop": "select-shop", "locked": "select-locked"}.get(kind, "select-equipped")
	if _press == "button" and bool(button.get("enabled", false)):
		set_xf(Transform2D(0.0, Vector2.ONE, 0.0, Vector2(0, 2)))
	nine(_tex.get(art), r, _pad[art], 13.0, DENSITY)
	var label := str(button.get("label", ""))
	var ink := PASS_INK if kind == "pass" else Color.WHITE
	match kind:
		"locked":
			# Just a padlock (26 px), nothing to press.
			var lock: Texture2D = _tex.get("padlock")
			ci.draw_texture_rect(lock, Rect2(r.get_center() - Vector2(13, 13), Vector2(26, 26)), false)
		"shop":
			# The gem (24), its price, and a navy chip with a clock and the sale's time left.
			var price_w := text_width(display_font(), label, 16.0, 0.64)
			var clock := str(button.get("clock", ""))
			var chip_w := 4.0 + 16.0 + 4.0 + text_width(display_font(), clock, 13.0) + 8.0
			var total := 24.0 + 8.0 + price_w + 8.0 + 6.0 + chip_w
			var x := r.get_center().x - total / 2.0
			ci.draw_texture_rect(_tex.get("gem-token"), Rect2(x, r.get_center().y - 12.0, 24, 24), false)
			x += 32.0
			text(display_font(), label, Rect2(x, r.position.y, price_w, r.size.y), 16.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, INK, 0.64)
			x += price_w + 8.0 + 6.0
			var chip := Rect2(x, r.get_center().y - 10.0, chip_w, 20.0)
			round_rect(chip, 10.0, PASS_INK)
			ci.draw_texture_rect(_tex.get("clock"), Rect2(chip.position + Vector2(4, 2), Vector2(16, 16)), false)
			text(display_font(), clock, Rect2(chip.position + Vector2(24, 0), Vector2(chip_w - 28.0, 20)), 13.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
		_:
			text(display_font(), label, Rect2(r.position + Vector2(0, -1.5), r.size), 16.0, ink, HORIZONTAL_ALIGNMENT_CENTER, 0.0, 0.0, INK, 0.64)
	set_xf(Transform2D.IDENTITY)

## The showcase's words over the 3D: name and title bottom left, the hint top right, the Emote button.
func _draw_overlay() -> void:
	ci = _overlay
	set_xf(Transform2D.IDENTITY)
	if tab == "weapons":
		weapons.draw_overlay()
		ci = self
		return
	var s: Rect2 = _r.showcase
	var focus: Dictionary = model.get("focus", {})
	var left := s.position.x + 2.0 + 14.0
	var bottom := s.end.y - 2.0 - 12.0
	var shown: Dictionary = _tab_model().get("focus", {}) if _flat_tab() else focus
	var title_h := _line_h(str(shown.get("title", "")))
	var ns := 34.0 if _tall() else 26.0
	# .characters-focus is 62% of the picture wide: a longer name goes on more lines.
	var names := _wrap_to(display_font(), Words.upper(str(shown.get("name", ""))), ns, (s.size.x - 4.0) * 0.62)
	var bio: Array = []
	if _tall() and tab == "characters":
		# The bio: 12 px, 1.3 line height, 6 px under the title (system-ui live; the loaded font here).
		bio = _wrap_bio(str(focus.get("bio", "")), minf((s.size.x - 4.0) * 0.62, 300.0))
		var by := bottom - bio.size() * 15.6
		for i in bio.size():
			text(_rounded, bio[i], Rect2(left, by + i * 15.6, 320.0, 15.6), 12.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 0.0, 1.0, INK, 0.0, Color(INK, 0.9))
		bottom = by - 6.0
	var name_y := bottom - title_h - 2.0 - ns * names.size()
	var title_y := bottom - title_h
	if _flat_tab():
		# The rarity (16 px, plain) over the name and the kind; no Emote button. Parachutes: the hint.
		var ef: Dictionary = _tab_model().get("focus", {})
		if tab == "parachutes":
			var ph := Words.t("Drag any way to look all around")
			var ph_w := text_width(display_font(), ph, 12.0)
			text(display_font(), ph, Rect2(s.end.x - 2.0 - 12.0 - ph_w, s.position.y + 2.0 + 10.0, ph_w, 14.0), 12.0, Color(1, 1, 1, 0.75), HORIZONTAL_ALIGNMENT_LEFT, 1.0, 0.6)
		var rarity := str(ef.get("rarityLabel", ""))
		var rh := _line_h(rarity)
		text(display_font(), rarity, Rect2(left, name_y - 2.0 - rh, 400.0, rh), 16.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
		for i in names.size():
			text(display_font(), names[i], Rect2(left, name_y + i * ns, 400.0, ns), ns, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 2.0, 2.0)
		text(display_font(), str(ef.get("title", "")), Rect2(left, title_y, 400.0, title_h), 16.0, Color(str(ef.get("titleColor", "#ffffff"))), HORIZONTAL_ALIGNMENT_LEFT, 1.0, 0.6, INK, 0.56)
		ci = self
		return
	if bool(focus.get("insignia", false)):
		# "Wears your rank" (wearsRankLine, 5 px under the title): the rank emblem (30 px; an unranked
		# player's is the plain Soldier board), then the words and, unranked, the note under them. The
		# note is system-ui 600 live; here the rounded font already loaded (a SystemFont kept 8 MB of
		# heap for good, measured).
		name_y -= (7.0 if _tall() else 5.0) + 30.0
		var top := bottom - 30.0
		var mine := sim.local_rank()
		RankEmblem.draw(self, mine.emblem, Vector2(left + 6.6, top + 15.0), 30.0)
		# (A known rank is one line, in the middle of the emblem's height.)
		text(display_font(), str(mine.words), Rect2(left + 21.2, top + (7.5 if mine.known else 1.2), 300.0, 14.95), 13.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 1.0, 0.6, INK, 0.455)
		if not mine.known:
			text(_rounded, Words.t("Its Soldier board rises as you rank up."), Rect2(left + 21.2, top + 16.1, 300.0, 12.65), 11.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 0.0, 1.0, INK, 0.455, Color(INK, 0.9))
	for i in names.size():
		text(display_font(), names[i], Rect2(left, name_y + i * ns, 400.0, ns), ns, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 2.0, 2.0)
	text(display_font(), str(focus.get("title", "")), Rect2(left, name_y + ns * names.size() + 2.0, 400.0, title_h), 16.0, Color(str(focus.get("titleColor", "#ffffff"))), HORIZONTAL_ALIGNMENT_LEFT, 1.0, 0.6, INK, 0.56)
	var hint_w := text_width(display_font(), Words.t("Drag to rotate"), 12.0)
	text(display_font(), Words.t("Drag to rotate"), Rect2(s.end.x - 2.0 - 12.0 - hint_w, s.position.y + 2.0 + 10.0, hint_w, 14.0), 12.0, Color(1, 1, 1, 0.75), HORIZONTAL_ALIGNMENT_LEFT, 1.0, 0.6)
	var e := _emote_rect()
	_pressed_xf(e, "emote", 0.92)
	sprite(_tex.get("emote"), e.get_center(), e.size, _pad.emote)
	if _preview_dancing != "":
		# lobby.css .lobby-emote-button.is-dancing: grass green fill inside the ink border, white face.
		ci.draw_circle(e.get_center(), e.size.x / 2.0 - 2.5, TAG_GREEN, true, -1.0, true)
		ci.draw_texture_rect(_tex.get("emote-face-white"), Rect2(e.get_center() - Vector2(13, 13), Vector2(26, 26)), false)
	else:
		ci.draw_texture_rect(_tex.get("emote-face"), Rect2(e.get_center() - Vector2(13, 13), Vector2(26, 26)), false)
	set_xf(Transform2D.IDENTITY)
	if _emote_open:
		var rects := []
		for i in 10:
			rects.append(_emote_slot(i))
		UiDraw.emote_menu(ci, _emote_panel(), rects, _emote_items.slice(0, 10), _emote_icons, _preview_dancing, _emote_press)
	ci = self

## "line-height: normal" at 16 px: a line with Cyrillic letters is as tall as their own font (live's separate file).
static func _line_h(words: String) -> float:
	for i in words.length():
		if words.unicode_at(i) >= 0x400 and words.unicode_at(i) < 0x530:
			return 23.0
	return 19.0

func _wrap_bio(words: String, width: float) -> Array:
	return _wrap_to(_rounded, words, 12.0, width)

func _wrap_to(font: Font, words: String, size_px: float, width: float) -> Array:
	var lines := []
	var line := ""
	for word in words.split(" ", false):
		var next := word if line == "" else line + " " + word
		if line != "" and text_width(font, next, size_px) > width:
			lines.append(line)
			line = word
		else:
			line = next
	if line != "":
		lines.append(line)
	return lines

func _emote_rect() -> Rect2:
	var s: Rect2 = _r.showcase
	return Rect2(s.position + Vector2(2.0 + 12.0, 2.0 + 10.0), Vector2(40, 40))

## dance-panel.css .emote-menu--stage: top 10, left 58 in the showcase's padding box, 2 x 5 of 38 px.
func _emote_panel() -> Rect2:
	var s: Rect2 = _r.showcase
	var sz := Vector2(2.0 * STAGE_EMOTE_SLOT + 5.0 + 18.0, 5.0 * STAGE_EMOTE_SLOT + 4.0 * 5.0 + 18.0)
	return Rect2(s.position + Vector2(2.0 + 58.0, 2.0 + 10.0), sz)

func _emote_slot(i: int) -> Rect2:
	var at := _emote_panel().position + Vector2(9.0, 9.0)
	return Rect2(at + Vector2((i % 2) * (STAGE_EMOTE_SLOT + 5.0), (i / 2) * (STAGE_EMOTE_SLOT + 5.0)), Vector2(STAGE_EMOTE_SLOT, STAGE_EMOTE_SLOT))

## characters.ts syncEmoteMenu: the favorites that fit the focused character, pictured with them.
func _sync_emote_menu() -> void:
	var menu := sim.emote_menu(focused)
	_emote_items = menu.get("items", [])
	_emote_icons.clear()
	var who := str(menu.get("character", focused))
	for item in _emote_items:
		var path := "res://ui/emotes/%s/%s.png" % [who, item.id]
		if ResourceLoader.exists(path):
			_emote_icons[str(item.id)] = load(path)

## emotePicker.reset: closes the menu and stops any preview dance.
func _reset_emote() -> void:
	_emote_open = false
	_emote_press = -1
	if _preview_dancing != "":
		_preview_dancing = ""
		_preview.dance("")

## A slot tapped in the preview's quick emote menu (emotePicker.ts): a dance plays once (or stops,
## leaving the menu open); an empty slot switches to the Emotes tab.
func _tap_emote_slot(slot: int) -> void:
	if tab != "characters" or slot < 0 or slot >= 10:
		return
	if slot < _emote_items.size():
		var id := str(_emote_items[slot].id)
		var starting := _preview_dancing != id
		# audio/uiSound.ts classifyControl: menuitemradio checked false -> "select", true -> "tap".
		sound.emit("select" if starting else "tap")
		if starting:
			_emote_open = false
			_preview_dancing = id
			_preview.dance(id)
		else:
			_preview_dancing = ""
			_preview.dance("")
	else:
		sound.emit("tap")
		_reset_emote()
		show_tab("emotes")
	_redraw()

## The roster's cards (content coords less the scroll; the box clips them).
func _draw_roster() -> void:
	ci = _roster
	if tab == "weapons":
		weapons.draw_cards(_roster)
		ci = self
		return
	if _flat_tab():
		_draw_emote_cards()
		ci = self
		return
	for c in _cards:
		var r: Rect2 = c.rect
		r.position.y -= _scroll
		if r.end.y < -10.0 or r.position.y > _r.grid.size.y + 10.0:
			continue
		var card: Dictionary = c.card
		var rarity := str(card.rarity)
		var ring: bool = card.equipped or c.id == focused
		var dy := 1.0 if _press_card == c.id and not _dragged else 0.0
		set_xf(Transform2D(0.0, Vector2(0, dy)))
		var art := "card-%s%s" % [rarity, "-ring" if ring else ""]
		nine(_tex.get(art), r, _pad.get(art, 8.0), 12.0, DENSITY)
		# The picture: inset 2 in the box above the name strip, contained, centred.
		var strip_h := 24.0 if _tall() else 22.0
		var nf := 14.0 if _tall() else 12.0
		var pic := Rect2(r.position + Vector2(3 + 2, 3 + 2), Vector2(r.size.x - 10.0, r.size.y - 6.0 - strip_h - 4.0))
		var tex: Texture2D = _portraits.get(c.id)
		if tex:
			var k := minf(pic.size.x / tex.get_width(), pic.size.y / tex.get_height())
			var sz := Vector2(tex.get_width(), tex.get_height()) * k
			ci.draw_texture_rect(tex, Rect2(pic.get_center() - sz / 2.0, sz), false)
		# The name strip: navy 55%, or the card's own deep shade and a padlock while locked.
		var strip := Rect2(r.position.x + 3.0, r.end.y - 3.0 - strip_h, r.size.x - 6.0, strip_h)
		var locked := not bool(card.owned)
		_strip(strip, Color(CARD_EDGE.get(rarity, "0b2f5c")) if locked else STRIP)
		var name := str(card.name)
		var tbox := Rect2(strip.position + Vector2(4, 3), Vector2(strip.size.x - 8.0, nf + 2.0))
		if locked:
			var lock := 13.3 if _tall() else 11.4
			var w := lock + 4.0 + text_width(display_font(), name, nf)
			var x := strip.get_center().x - w / 2.0
			ci.draw_texture_rect(_tex.get("padlock"), Rect2(x, tbox.get_center().y - lock / 2.0 - 0.5, lock, lock), false)
			text(display_font(), name, Rect2(x + lock + 4.0, tbox.position.y, w, tbox.size.y), nf, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
		else:
			text(display_font(), name, tbox, nf, Color.WHITE)
		set_xf(Transform2D.IDENTITY)
	ci = self

## Emotes: white cards (2 px ink edge, a 6 px rarity stripe at the foot, radius 12), the key-pose
## picture on a pale rarity tile in a rarity frame, the name under it, a star when in the menu, and
## an ink ring (3 px, 2 px out) round the focused one. Pressed: grey and 96%.
func _draw_emote_cards() -> void:
	for c in _cards:
		var r: Rect2 = c.rect
		r.position.y -= _scroll
		if r.end.y < -10.0 or r.position.y > _r.grid.size.y + 10.0:
			continue
		var card: Dictionary = c.card
		var rarity := str(card.rarity)
		var stripe := Color(STRIPE.get(rarity, "aab5bd"))
		var pressed: bool = _press_card == c.id and not _dragged
		if pressed:
			set_xf(Transform2D(0.0, Vector2(0.96, 0.96), 0.0, r.get_center()) * Transform2D(0.0, -r.get_center()))
		if c.id == _flat_focus():
			_box(r.grow(5.0), 17.0, Color(0, 0, 0, 0), INK, 3.0)
		round_rect(r, 12.0, stripe)
		_box(Rect2(r.position, r.size - Vector2(0, 6.0)), 12.0, INK, Color(0, 0, 0, 0), 0.0, 6.0)
		_box(Rect2(r.position + Vector2(2, 2), r.size - Vector2(4, 8)), 10.0, Color("e3e6e8") if pressed else Color.WHITE, Color(0, 0, 0, 0), 0.0, 4.0)
		var tex: Texture2D
		var pic: Rect2
		if tab == "parachutes":
			# The shop's canopy picture, no tile: inset 6 8 2 in the art box (2 px in from the edge).
			var box := Rect2(r.position + Vector2(2, 2), Vector2(r.size.x - 4.0, r.size.y - 6.0 - 4.0 - 14.4 - 2.0))
			pic = Rect2(box.position + Vector2(8, 6), box.size - Vector2(16, 8))
			tex = _banners.get(c.id)
		elif tab == "effects":
			# Its banner filling a window (margin 4 4 2, 2 px ink edge, radius 8) on its rarity's colour.
			var window := Rect2(r.position + Vector2(6, 6), Vector2(r.size.x - 12.0, r.size.y - 6.0 - 4.0 - 14.4 - 2.0 - 6.0))
			_box(window, 8.0, Color(EFFECT_TILE.get(rarity, "3d9ae8")), INK, 2.0)
			var banner: Texture2D = _banners.get(c.id)
			if banner:
				_cover(banner, window.grow(-2.0), 6.0)
		else:
			var art := Rect2(r.position + Vector2(6, 6), Vector2(r.size.x - 12.0, r.size.y - 6.0 - 4.0 - 14.4 - 2.0 - 6.0))
			_box(art, 8.0, Color(EMOTE_TILE.get(rarity, "eef3f6")), stripe, 2.0)
			pic = Rect2(art.position + Vector2(5, 5), art.size - Vector2(10, 7))
			tex = _eicons.get(c.id)
		if tex:
			var k := minf(pic.size.x / tex.get_width(), pic.size.y / tex.get_height())
			var sz := Vector2(tex.get_width(), tex.get_height()) * k
			ci.draw_texture_rect(tex, Rect2(pic.get_center() - sz / 2.0, sz), false)
		var name_box := Rect2(r.position.x + 6.0, r.end.y - 6.0 - 4.0 - 14.4, r.size.x - 12.0, 14.4)
		text(display_font(), _fit(str(card.name), 12.0, name_box.size.x), name_box, 12.0, INK)
		if bool(card.get("favorite", false)):
			_star(Rect2(r.end.x - 2.0 - 4.0 - 16.0, r.position.y + 6.0, 16, 16))
		if bool(card.get("equipped", false)):
			# EQUIPPED, top left: 10 px on a green pill (padding 1 5 2, radius 6).
			var tw := text_width(display_font(), Words.t("EQUIPPED"), 10.0)
			var tag := Rect2(r.position + Vector2(6, 6), Vector2(tw + 10.0, 14.0))
			round_rect(tag, 6.0, TAG_GREEN)
			text(display_font(), Words.t("EQUIPPED"), Rect2(tag.position + Vector2(0, -0.5), tag.size), 10.0, Color.WHITE)
		set_xf(Transform2D.IDENTITY)

## object-fit: cover in a box with round corners.
func _cover(tex: Texture2D, r: Rect2, radius: float) -> void:
	var k := maxf(r.size.x / tex.get_width(), r.size.y / tex.get_height())
	var shown := r.size / k / Vector2(tex.get_width(), tex.get_height())
	var from := (Vector2.ONE - shown) / 2.0
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	for corner in 4:
		var c: Vector2 = [Vector2(r.end.x - radius, r.position.y + radius), r.end - Vector2(radius, radius), Vector2(r.position.x + radius, r.end.y - radius), r.position + Vector2(radius, radius)][corner]
		for i in 7:
			var a := -PI / 2.0 + corner * PI / 2.0 + i / 6.0 * PI / 2.0
			var p := c + Vector2(cos(a), sin(a)) * radius
			pts.append(p)
			uvs.append(from + (p - r.position) / r.size * shown)
	ci.draw_polygon(pts, PackedColorArray([Color.WHITE]), uvs, tex)

## text-overflow: ellipsis.
func _fit(s: String, size_px: float, w: float) -> String:
	if text_width(display_font(), s, size_px) <= w:
		return s
	var cut := s
	while cut.length() > 1 and text_width(display_font(), cut + "\u2026", size_px) > w:
		cut = cut.substr(0, cut.length() - 1)
	return cut + "\u2026"

## .inventory-card__star's clip-path, in #ffb000.
func _star(r: Rect2) -> void:
	var pts := PackedVector2Array()
	for p in [[50, 0], [63, 35], [100, 38], [71, 61], [81, 100], [50, 78], [19, 100], [29, 61], [0, 38], [37, 35]]:
		pts.append(r.position + Vector2(p[0], p[1]) / 100.0 * r.size)
	ci.draw_colored_polygon(pts, Color("ffb000"))

## A rounded box with an edge (StyleBoxFlat, kept per look); `bottom` rounds the lower corners alone.
static var _flat := {}
func _box(r: Rect2, radius: float, fill: Color, edge: Color, width: float, bottom := -1.0) -> void:
	var key := "%s|%s|%s|%s|%s" % [radius, fill.to_html(), edge.to_html(), width, bottom]
	var sb: StyleBoxFlat = _flat.get(key)
	if sb == null:
		sb = StyleBoxFlat.new()
		sb.bg_color = fill
		sb.draw_center = fill.a > 0.0
		sb.border_color = edge
		sb.set_border_width_all(int(round(width)))
		sb.set_corner_radius_all(int(round(radius)))
		if bottom >= 0.0:
			sb.corner_radius_bottom_left = int(round(bottom))
			sb.corner_radius_bottom_right = int(round(bottom))
		sb.anti_aliasing = true
		# Its feather is in CSS px (the canvas is scaled): 0.5 is a device pixel at 2x, the browser's
		# edge (1, the default, smeared a 2 px border over 6 device pixels).
		sb.anti_aliasing_size = 0.5
		_flat[key] = sb
	ci.draw_style_box(sb, r)

## The strip's lower corners follow the card's inner corners (12 - 3 border).
static var _strip_boxes := {}
func _strip(r: Rect2, color: Color) -> void:
	var key := color.to_html()
	var sb: StyleBoxFlat = _strip_boxes.get(key)
	if sb == null:
		sb = StyleBoxFlat.new()
		sb.bg_color = color
		sb.corner_radius_bottom_left = 9
		sb.corner_radius_bottom_right = 9
		sb.anti_aliasing = true
		_strip_boxes[key] = sb
	ci.draw_style_box(sb, r)

# --- Input --------------------------------------------------------------------------------------

func _hit(p: Vector2) -> String:
	if _r.is_empty():
		return ""
	if (_r.close as Rect2).has_point(p):
		return "close"
	for i in TABS.size():
		if (_r.tabs[i] as Rect2).has_point(p):
			return "tab:" + str(TABS[i][0])
	if tab == "weapons":
		if (weapons.r.get as Rect2).has_point(p):
			return "get"
		if (weapons.r.rail as Rect2).has_point(p):
			return "rail"
	if (_r.button as Rect2).has_point(p):
		return "button"
	if tab == "characters" and _emote_rect().grow(6.0).has_point(p):
		return "emote"
	if (_r.grid as Rect2).has_point(p):
		return "roster"
	if (_r.showcase as Rect2).has_point(p):
		return "stage"
	return ""

func _card_at(p: Vector2) -> String:
	var local := p - (_r.grid as Rect2).position + Vector2(0, _scroll)
	for c in _cards:
		if (c.rect as Rect2).has_point(local):
			return c.id
	return ""

func _gui_input(event: InputEvent) -> void:
	var p := Vector2.ZERO
	if event is InputEventScreenTouch:
		p = event.position
		if event.pressed:
			_down(p)
		else:
			_up(p)
	elif event is InputEventScreenDrag:
		_move(event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event.pressed:
			_down(event.position)
		else:
			_up(event.position)
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
		_move(event.position)
	elif event is InputEventMouseButton and event.pressed and (event.button_index == MOUSE_BUTTON_WHEEL_DOWN or event.button_index == MOUSE_BUTTON_WHEEL_UP):
		var step := 40.0 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -40.0
		if (_r.grid as Rect2).has_point(event.position):
			_scroll = clampf(_scroll + step, 0.0, _max_scroll)
			_redraw()
		elif tab == "weapons" and (weapons.r.rail as Rect2).has_point(event.position):
			weapons.rail_scroll = clampf(weapons.rail_scroll + step, 0.0, weapons.rail_max)
			_redraw()
	else:
		return
	accept_event()

func _down(p: Vector2) -> void:
	if tab == "characters" and _emote_open:
		var slot := -1
		for i in 10:
			if _emote_slot(i).has_point(p):
				slot = i
		if slot >= 0 or _emote_panel().has_point(p):
			_press = "emote-menu"
			_emote_press = slot
			_press_at = p
			_dragged = false
			_redraw()
			return
		# Outside the menu and its button: close it, and let the press land on what it touched.
		if not _emote_rect().grow(6.0).has_point(p):
			_emote_open = false
			_emote_press = -1
	_press = _hit(p)
	_press_at = p
	_press_scroll = _scroll
	_dragged = false
	_press_card = _card_at(p) if _press == "roster" else ""
	if _press == "rail":
		_press_card = weapons.row_at(p)
		_press_scroll = weapons.rail_scroll
	if _press == "stage":
		_preview.dragging = true
		_preview.velocity = 0.0
		_last_x = p.x
		_last_y = p.y
		_last_t = Time.get_ticks_msec() / 1000.0
	_redraw()

func _move(p: Vector2) -> void:
	if _press == "" or _press == "emote-menu":
		return
	if not _dragged and p.distance_to(_press_at) < 6.0:
		return
	_dragged = true
	if _press == "roster":
		_scroll = clampf(_press_scroll - (p.y - _press_at.y), 0.0, _max_scroll)
		_roster.queue_redraw()
	elif _press == "rail":
		weapons.rail_scroll = clampf(_press_scroll - (p.y - _press_at.y), 0.0, weapons.rail_max)
		_rail.queue_redraw()
	elif _press == "stage":
		# StageRotation.move: 0.012 rad per CSS px; the flick's speed from the last move.
		var now := Time.get_ticks_msec() / 1000.0
		var delta := (p.x - _last_x) * 0.012
		_preview.angle += delta
		_preview.velocity = clampf(delta / maxf(0.008, now - _last_t), -20.0, 20.0)
		if tab == "parachutes":
			# tiltable: up and down tips it, from just under to past flat (TILT_RANGE -0.6 .. 1.45).
			_preview.tilt = clampf(_preview.tilt + (p.y - _last_y) * 0.012, -0.6, 1.45)
		_last_x = p.x
		_last_y = p.y
		_last_t = now

func _up(p: Vector2) -> void:
	var was := _press
	var card := _press_card
	var dragged := _dragged
	_press = ""
	_press_card = ""
	if was == "emote-menu":
		var pressed_slot := _emote_press
		_emote_press = -1
		var slot := -1
		for i in 10:
			if _emote_slot(i).has_point(p):
				slot = i
		if slot >= 0 and slot == pressed_slot:
			_tap_emote_slot(slot)
		else:
			_redraw()
		return
	if was == "stage":
		_preview.dragging = false
		if Time.get_ticks_msec() / 1000.0 - _last_t > 0.1:
			_preview.velocity = 0.0
		# (A tap: the character answers with a smile. A flick: a swish.)
		if not _dragged:
			_preview.react("pleased")
		elif absf(_preview.velocity) > 3.0:
			sim.ui_sound("swish", minf(1.0, (absf(_preview.velocity) - 3.0) / 12.0))
	if not dragged and was != "" and _hit(p) == was:
		var still := _card_at(p) if was == "roster" else (weapons.row_at(p) if was == "rail" else "")
		_tap(was, card if card != "" and still == card else "")
	_redraw()

## A tap, with the live sound for it (audio/uiSound.ts classifyControl: tabs "tab", the X "back",
## a card "tap", the Emote button "open"; SELECT plays only gameController's "equip").
func _tap(what: String, card: String) -> void:
	match what:
		"close":
			_reset_emote()
			sound.emit("back")
			closed.emit()
		"button":
			if tab == "emotes":
				_toggle_favorite()
				return
			if tab == "parachutes":
				var pb: Dictionary = pmodel.get("focus", {}).get("button", {})
				if bool(pb.get("enabled", false)):
					# parachutesTab onEquip -> gameController: saved, "equip".
					sound.emit("equip")
					parachute = pfocused
					parachute_equipped.emit(pfocused)
					_refresh()
				return
			if tab == "effects":
				if bool((fmodel.get("focus", {}) as Dictionary).get("button", {}).get("enabled", false)):
					sound.emit("equip")
					effect = ffocused
					effect_equipped.emit(ffocused)
					_refresh()
				return
			var button: Dictionary = model.get("focus", {}).get("button", {})
			if not bool(button.get("enabled", false)):
				return   # (a disabled button takes no click: no sound)
			match str(button.kind):
				"select":
					sound.emit("equip")
					equipped = focused
					_preview.react("delighted")
					selected.emit(focused)
					_refresh()
				"pass":
					_reset_emote()
					sound.emit("tap")
					tapped.emit("pass")
				"bundle", "shop":
					# onShop: the shop at it (the bundle, or the character on sale today).
					_reset_emote()
					sound.emit("tap")
					var target: Dictionary = button.get("target", {})
					tapped.emit("shop:%s:%s" % [target.get("kind", ""), target.get("id", "")])
		"emote":
			if tab != "characters":
				return
			if _emote_open:
				sound.emit("back")
				_emote_open = false
				_emote_press = -1
			else:
				sound.emit("open")
				_sync_emote_menu()
				_emote_open = true
			_redraw()
		"rail":
			var did := weapons.tap_row(card)
			if did == "lobby":
				# onSelectLobbyWeapon: saved, the hero holds it, "equip".
				sound.emit("equip")
				lobby_weapon_selected.emit(card)
			elif did != "":
				sound.emit(did)
			if did != "":
				_preview.reset_turn()
				_preview.show_weapon(weapons.focused, weapons.stage_skin())
				_refresh()
		"get":
			var get: Variant = weapons.model.get("get")
			if get is Dictionary:
				# Battle pass and Workshop skins open the pass; the rest the shop, at that skin.
				sound.emit("tap")
				if str(get.kind) == "shop":
					var target: Dictionary = get.get("target", {})
					tapped.emit("shop:%s:%s" % [target.get("kind", ""), target.get("id", "")])
				else:
					tapped.emit("pass")
		"roster":
			if tab == "weapons":
				var res := weapons.tap_card(card)
				if res == "":
					return
				sound.emit(res)
				if res == "equip":
					weapon_skin_equipped.emit(weapons.focused, weapons.stage_skin())
				_preview.show_weapon(weapons.focused, weapons.stage_skin())
				_refresh()
				return
			if card != "":
				sound.emit("tap")
			if tab == "emotes":
				if card != "":
					# Focused and danced once (again from the top when it already was).
					efocused = card
					_preview.dance(card)
					_refresh()
				return
			if tab == "parachutes":
				if card != "":
					pfocused = card
					_preview.show_parachute(card)
					_refresh()
				return
			if tab == "effects":
				if card != "":
					ffocused = card
					_refresh()
					_play_effect()
				return
			if card != "" and card != focused:
				_reset_emote()
				focused = card
				_preview.show_character(card)
				_preview.react("pleased")
				_refresh()
		_:
			if what.begins_with("tab:"):
				sound.emit("tab")
				var id := what.substr(4)
				if id == "characters" or id == "emotes" or id == "parachutes" or id == "weapons" or id == "effects":
					show_tab(id)
				else:
					tapped.emit(id)

## showTab: the Characters tab shows the focused character turning; the Emotes tab your own
## character dancing the focused dance once (EMOTE_VIEW), and leaving it stops the dance.
func show_tab(id: String) -> void:
	if id == tab:
		return
	var was := tab
	tab = id
	_scroll = 0.0
	if was == "characters":
		_reset_emote()
	if was == "emotes":
		_preview.dance("")
	if was == "parachutes":
		_preview.show_parachute("")
	if was == "weapons":
		_preview.show_weapon("", "")
	if was == "effects":
		_preview.show_effect("")
		_preview.gun = ""
	_preview.reset_turn()
	if id == "emotes":
		_preview.view = EMOTE_VIEW
		_preview.show_character(equipped)
		_refresh()
		_load_emote_icons(str(emodel.get("character", equipped)))
		_preview.dance(efocused)
	elif id == "weapons":
		# WeaponsTab.show: the lobby's gun, in what it wears, on the sky (WEAPON_VIEW).
		_preview.view = InventoryWeapons.VIEW
		weapons.open()
		_refresh()
		_preview.show_weapon(weapons.focused, weapons.stage_skin())
	elif id == "parachutes":
		# Opens on the one worn (ParachutesTab.render: focused = equipped).
		_preview.view = PARACHUTE_VIEW
		if pfocused == "":
			pfocused = parachute
		_refresh()
		_preview.show_parachute(pfocused)
		for card in pmodel.get("cards", []):
			var path := "res://ui/parachutes/%s.png" % card.id
			if not _banners.has(card.id) and ResourceLoader.exists(path):
				_banners[card.id] = load(path)
	elif id == "effects":
		_preview.view = EFFECT_VIEW
		_preview.gun = weapons.lobby_weapon
		_preview.show_character(equipped)
		_refresh()
		for card in fmodel.get("cards", []):
			var path := "res://ui/effects/%s.webp" % card.id
			if not _banners.has(card.id) and ResourceLoader.exists(path):
				_banners[card.id] = load(path)
		_redraw()
		_play_effect()
	else:
		_preview.view = CharacterPreview.VIEW
		_preview.show_character(focused)
		_refresh()
		_scroll_to(focused)

## The focused effect on your character, again and again; the standard burst: they just stand there.
func _play_effect() -> void:
	_preview.show_effect("" if ffocused == "elimination-default" else ffocused)

## The cards' key-pose pictures for `character` (ui/emotes/<character>/<dance>.png: live-shots
## EMOTES; a dance without one shows its tile bare).
func _load_emote_icons(character: String) -> void:
	_eicons.clear()
	for card in emodel.get("cards", []):
		var path := "res://ui/emotes/%s/%s.png" % [character, card.id]
		if ResourceLoader.exists(path):
			_eicons[card.id] = load(path)

## ADD TO MENU / REMOVE FROM MENU (gameController onToggleFavoriteEmote: "toggle-on" / "toggle-off").
func _toggle_favorite() -> void:
	var eb: Dictionary = emodel.get("focus", {}).get("button", {})
	if not bool(eb.get("enabled", false)):
		return
	var after := sim.toggle_favorite_emote(efocused)
	sound.emit("toggle-on" if bool(after.get("on", false)) else "toggle-off")
	favorite_toggled.emit(after.get("favorites", []))
	_refresh()
