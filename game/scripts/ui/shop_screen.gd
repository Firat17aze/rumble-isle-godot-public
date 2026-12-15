# The lobby's Shop (ui/screens/shop.ts ShopScreen, styles/shop.css): the top bar (back, SHOP, the
# Today / Coins / Gems tabs with their yellow bar, the two wallets), then one strip of sections that
# scrolls sideways: this week's bundle, the Daily pick, today's parachutes, weapon skins, elimination
# effects and dances (two big cards each), the coin packs and the gem packs. What it holds comes from
# the live code (tools/sim/shop.ts shopView: today's seeded rotation, prices, NEW, the timers); laid
# out as the live page measures it (tools/ref/live-shots.mjs SHOP: 844 x 390), the fixed boxes
# captured from it (SHOP_SPRITES: backdrop, back, wallets, the eight packs, icons; 2 px per CSS px).
# Every card's 3D is there from the first picture and through every slide: each card has a stage of
# its own for the whole visit, and only those on the screen draw. Live shows a still picture of the item first and
# while the strip moves: a limit of its web view (one WebGL canvas), not wanted here.
class_name ShopScreen
extends UiScreen

## The back button: to the lobby.
signal closed
## The live UI sound a tap makes ("tap", "tab", "back").
signal sound(name: String)
## A sound with an amount (the purchase reveal's chest sounds: "chest:<name>").
signal sound_amount(name: String, amount: float)
## A tap on something not ported yet ("item:<kind>:<id>", "coins:<offer>", "bundle:<id>").
signal tapped(what: String)
## Dev: a card's stage was given its item (how long that took on this thread, ms).
signal stage_built(card: String, ms: float)
## The preview's Equip / Add to menu / Play as (shopSheet's answer: kind, id, weapon, favorites).
signal equip(item: Dictionary)

const DIR := "res://ui/shop/"
const DARK := Color("02265a")
const YELLOW := Color("ffd21f")
const RED := Color("ef4130")
const TOAST_INK := Color("2b3550")
const TOAST_ERROR := Color("d9473d")
const SECTION_BG := Color(2.0 / 255.0, 38.0 / 255.0, 90.0 / 255.0, 0.28)
const TOP_H := 56.0
const STRIP_Y := 62.0
const CARD := Vector2(284.0, 262.0)
const WIDE := Vector2(432.0, 262.0)
const PACK := Vector2(157.75, 125.0)
const GAP := 12.0
## Both wallet pills and the gap between them.
const WALLETS_W := 253.5
const SECTION_GAP := 14.0
const END_PAD := 31.0
## shop.css: per rarity the stage's core, edge and shade (--stage-core / --stage-edge / --stage-shade).
const STAGE := {
	"common": ["c4dfe8", "5e7fa8", "355078"],
	"uncommon": ["9af270", "30b543", "1a7d34"],
	"rare": ["84e4ff", "2898f7", "1262d0"],
	"epic": ["dc85ff", "8432f0", "4f16ad"],
	"legendary": ["ffdc66", "f48216", "b04406"],
}
## rarity-ribbon.css: the ribbon's stripe and word per rarity.
const TAG := {
	"common": ["b8ccd9", "ffffff"],
	"uncommon": ["78e040", "8ef257"],
	"rare": ["47a0ff", "73bdff"],
	"epic": ["ba6eff", "daa6ff"],
	"legendary": ["ffc933", "ffd647"],
}
## The live slide between tabs: 240 ms, 40 more per screen of way, at most 380; ease-out cubic.
const SLIDE_MS := 240.0
const SLIDE_MS_PER_SCREEN := 40.0
const SLIDE_MAX_MS := 380.0
## The stages' slots in the JS (the big previews use 100+, the lobby's warm-up 80+).
const FIRST_SLOT := 10
## A stage draws from this far (strip px) before its card reaches the screen, farther with a finger on the strip and
## the faster it moves (WAKE_FRAMES frames ahead, WAKE_MOST at most).
const WAKE_REST := 24.0
const WAKE_TOUCH := 160.0
const WAKE_FRAMES := 3.0
const WAKE_MOST := 600.0
## The cards off the screen get their 3D once the opening has played, one a frame.
const BUILD_AFTER := 0.26

var sim: SimBridge
## The save as the shop reads it: {inventory, profile: {softCurrency, premiumCurrency}}.
var save := {}
## What this device has shown the player (null: a first visit, nothing is NEW).
var seen: Variant = null
var model := {}
var scroll_x := 0.0
## The strip of cards is laid out for a 390 px tall phone and shown bigger on taller screens (Pro Max,
## tablets): `zoom`; its coordinates (the cards' rects, scroll_x) are the unzoomed ones.
var zoom := 1.0
var _content_end := 0.0
var _start := 16.0
var max_scroll := 0.0
## [{id, rect (strip px), label, timer, note}]
var sections: Array = []
## [{kind: bundle|featured|item|coins|gems, rect, data, key}]
var cards: Array = []
var current := "featured"
var _tex := {}
var _pad := {}
var _rounded: Font
var _strip: Control
var _bg_tile: Texture2D
var _over: Control
var _top: Control
var _windows := {}
## Each card's two layers (index as `cards`): under the 3D (its dark box and its window) and over it
## (picture, plate, price). Nodes of their own, so a card fades, rises and scales as one (the pop-in) and the
## strip's scroll only moves them.
var _card_bg: Array[Control] = []
var _card_fg: Array[Control] = []
var _bg_layer: Control
var _art := {}
var _slide := {}
var _glow := Vector2(-1.0, 0.0)
var _glow_from := Vector2.ZERO
var _glow_to := Vector2.ZERO
var _glow_t := 1.0
var _toast := {"text": "", "tone": "info", "at": -100.0}
var _down_at := Vector2.ZERO
var _down_scroll := 0.0
var _dragging := false
var _pressing := false
var _velocity := 0.0
var _last_move := 0.0
var _chips: Array = []
## One for each card with 3D, for the whole visit: {stage: ShopStage (null until built), rect: TextureRect, card: its
## index, key: what it shows, off: not drawing (its card is off the screen)}.
var _stages: Array = []
var _next_slot := FIRST_SLOT
## Something covers the cards (a preview, a purchase's moment): their stages rest, those on the screen as copies.
var _covered := false
## Asked to rest before a card on the screen had drawn at all: done as soon as they have.
var _cover_soon := false
var _strip_was := 0.0
var _stage_layer: Control
## The item preview over the strip (ShopSheet), and its layer (between the strip and the toast).
var sheet: ShopSheet
## The bundle's full screen, and its purchase moment (shown only after a real purchase).
var bundle: ShopBundle
var bundle_reveal: BundleReveal
var reveal: ShopReveal
var _reveal_layer: Control
## The coin pack's offer card (previewCoinPack); drawn on the sheet's layer.
var offer: ShopOffer
## Bought coins flying into the wallet (payOut): the tokens' layer, over everything.
var _fly: Control
var _flyers: Array = []
## The wallet a purchase holds ("coins" while its tokens fly; heldWallet) and what it shows.
var _held := ""
var _shown := {}
## The wallet counting up (AnimatedCounter, WALLET_COUNT_TIMING): {kind, from, to, at, ms, tick}.
var _count := {}
## When the coin pill last took a token (reward-bump).
var _bump_at := -10.0
var _bumping := false
var _sheet_layer: Control
var _live_now := false
## The bundle card's act (its stage's: "stand" / "dance") and when it last changed (s).
var _bundle_act := "stand"
var _bundle_was := ""
var _bundle_act_at := -10.0
var _bob_now := 0.0
var _shop_time := 0.0
## Dev (--shop-3d-check, --log-hitches): how many cards the frames showed, and how many of them without their 3D
## (must stay 0).
var counting := FrameCost.on
var shown_cards := 0
var bare_cards := 0

func _ready() -> void:
	var t0 := Time.get_ticks_usec()
	_ready_timed()
	FrameCost.since("shop: ready", t0)

func _ready_timed() -> void:
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "boxes.json"))
	for name in meta:
		_tex[name] = load(DIR + name + ".png")
		_pad[name] = float(meta[name].get("pad", 8.0))
	_tex["bg"] = load(DIR + "bg.png")
	_rounded = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_strip = Control.new()
	_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip.clip_contents = true
	_strip.draw.connect(_draw_strip)
	add_child(_strip)
	_bg_layer = Control.new()
	_bg_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip.add_child(_bg_layer)
	_stage_layer = Control.new()
	_stage_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip.add_child(_stage_layer)
	_over = Control.new()
	_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip.add_child(_over)
	_sheet_layer = Control.new()
	_sheet_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_sheet_layer)
	sheet = ShopSheet.new(self)
	bundle = ShopBundle.new(self)
	bundle_reveal = BundleReveal.new(self)
	_top = Control.new()
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.draw.connect(_draw_toast)
	add_child(_top)
	# The purchase reveal: over everything, the bar and the toast included.
	_reveal_layer = Control.new()
	_reveal_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_reveal_layer)
	reveal = ShopReveal.new(self)
	offer = ShopOffer.new(self)
	_fly = Control.new()
	_fly.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fly.draw.connect(_draw_flyers)
	add_child(_fly)
	_bg_tile = load("res://ui/pass/parachute-tile.svg") if ResourceLoader.exists("res://ui/pass/parachute-tile.svg") else load("res://ui/pass/parachute-tile.png")
	_tex["coin-token"] = load("res://ui/inventory/coin-token.svg")
	_tex["gem-token"] = load("res://ui/inventory/gem-token.svg")
	super._ready()

## Opens on Today (ShopScreen.open "featured"), the cards for `p_save` and today.
func open(p_save: Dictionary, p_seen: Variant) -> void:
	var t0 := Time.get_ticks_usec()
	_open_timed(p_save, p_seen)
	FrameCost.since("shop: open", t0)

func _open_timed(p_save: Dictionary, p_seen: Variant) -> void:
	save = p_save
	seen = p_seen
	model = sim.shop_view({"save": save, "seen": seen})
	_fit_strip()
	scroll_x = 0.0
	_build()
	current = "featured"
	_glow = Vector2(-1.0, 0.0)
	layout()
	_place_at_open()
	# The cards the shop opens on have their 3D in its first picture.
	_sync_stages()
	sim.shop_today_fetch()
	_timers = sim.shop_timers()
	_timers_at = _shop_time

## What the shop remembers having shown after this visit (live: localStorage per player).
func seen_after() -> Array:
	return model.get("seen", [])

func now() -> float:
	if _film_t >= 0.0:
		return _film_t
	return Time.get_ticks_msec() / 1000.0

## Dev (--shop-film=dir@seconds[,length]): from `seconds` after the shop opens, the shop's clock steps
## 50 ms a frame and each frame is saved (dir/s<ms>.png, ms from the film's start), for `length` s
## (4 by default): its animations frame by frame however slowly the machine draws.
var _film_t := -1.0
var _film := {}

func _film_step() -> void:
	if _film.is_empty():
		for arg in DevArgs.list():
			if arg.begins_with("--shop-film="):
				var v := arg.substr(12)
				var tail := v.get_slice("@", 1)
				_film = {"dir": v.get_slice("@", 0), "at": float(tail.get_slice(",", 0)), "len": float(tail.get_slice(",", 1)) if "," in tail else 4.0, "t0": _shop_time, "n": -1}
				DirAccess.make_dir_recursive_absolute(str(_film.dir))
		if _film.is_empty():
			_film = {"done": true}
	if _film.has("done"):
		return
	if int(_film.n) < 0:
		# Counted in frame time, as the dev timers are (a slow machine's frames are capped).
		if _shop_time - float(_film.t0) < float(_film.at):
			return
		_film.n = 0
		_film.start = Time.get_ticks_msec() / 1000.0
	else:
		var img := get_viewport().get_texture().get_image()
		img.save_png("%s/s%05d.png" % [_film.dir, int(_film.n) * 50])
		_film.n = int(_film.n) + 1
	if int(_film.n) * 0.05 > float(_film.len):
		_film = {"done": true}
		_film_t = -1.0
		return
	_film_t = float(_film.start) + int(_film.n) * 0.05

func _process(delta: float) -> void:
	_shop_time += delta
	if _restoring > 0.0:
		_restoring -= delta
		if _restoring <= 0.0:
			_strip.queue_redraw()
	_pop_clock += minf(delta, POP_MAX_STEP)
	_hold_pops(delta)
	_film_step()
	sheet.process(delta)
	reveal.process(delta)
	bundle.process(delta)
	bundle_reveal.process(delta)
	offer.process(delta)
	_process_payout()
	var moved := false
	if not _slide.is_empty():
		var p := clampf((Time.get_ticks_msec() - float(_slide.t0)) / float(_slide.ms), 0.0, 1.0)
		scroll_x = float(_slide.from) + (float(_slide.to) - float(_slide.from)) * (1.0 - pow(1.0 - p, 3.0))
		moved = true
		if p >= 1.0:
			_slide = {}
	elif not _dragging and absf(_velocity) > 2.0:
		# The strip's own momentum after a flick (iOS scrolling): slows to a stop.
		scroll_x = clampf(scroll_x + _velocity * delta, 0.0, max_scroll)
		_velocity *= pow(0.0025, delta)
		if scroll_x <= 0.0 or scroll_x >= max_scroll:
			_velocity = 0.0
		moved = true
	if moved:
		_scrolled()
	if _glow_t < 1.0:
		_glow_t = minf(1.0, _glow_t + delta / 0.24)
		queue_redraw()
	var age := Time.get_ticks_msec() / 1000.0 - float(_toast.at)
	if age < 3.4:
		_top.queue_redraw()
	if _cover_soon:
		_rest_stages()
	_sync_stages()
	for st in _stages:
		var a := (st.stage as ShopStage).act() if st.stage != null else ""
		if a != "" and a != _bundle_act:
			_bundle_was = _bundle_act
			_bundle_act = a
			_bundle_act_at = _shop_time
	_observe_pops()
	_tick_timers()
	# Each card where its pop-in has it.
	_place_cards(true)

## Whether the strip is still: no finger on it, no slide, no flick running on.
func _still() -> bool:
	return _slide.is_empty() and not _pressing and absf(_velocity) <= 2.0

func _scrolled() -> void:
	_place_cards(true)
	_strip.queue_redraw()
	if _slide.is_empty():
		_sync_tabs()

# --- Layout ---------------------------------------------------------------------------------------

func _build() -> void:
	sections.clear()
	cards.clear()
	var x := _start
	var b: Variant = model.get("bundle")
	var labels: Dictionary = model.get("labels", {})
	if b is Dictionary:
		x = _section("bundles", x, str(labels.get("bundles", "")), str(model.get("bundleLeft", "")), "", [{"kind": "bundle", "data": b, "size": WIDE}])
	var f: Variant = model.get("featured")
	x = _section("featured", x, str(labels.get("featured", "")), str(model.get("left", "")), "", [{"kind": "featured", "data": f, "size": WIDE}] if f is Dictionary else [])
	for s in model.get("sections", []):
		var items: Array = []
		for item in s.items:
			items.append({"kind": "item", "data": item, "size": CARD})
		x = _section(str(s.category), x, str(s.label), "", "", items)
	var coins: Array = []
	for p in model.get("coins", []):
		coins.append({"kind": "coins", "data": p, "size": PACK})
	x = _section("coins", x, str(labels.get("coins", "")), "", "", coins, true)
	var gems: Array = []
	for p in model.get("gems", []):
		gems.append({"kind": "gems", "data": p, "size": PACK})
	x = _section("gems", x, str(labels.get("gems", "")), "", str(labels.get("gemsNote", "")), gems, true)
	if not sections.is_empty() and str(sections[-1].id) == "gems":
		sections[-1]["restore"] = str(labels.get("restore", ""))
	_content_end = x - SECTION_GAP + END_PAD
	max_scroll = maxf(0.0, _content_end - _view_w())
	_make_windows()
	_match_stages()

## A section from `x`: its tray (8 px padding), the header (label, timer or note) and its cards
## (big ones side by side; packs two across, two rows). Returns where the next one starts.
func _section(id: String, x: float, label: String, timer: String, note: String, items: Array, packs := false) -> float:
	var w := 16.0
	if packs:
		var across := ceili(items.size() / 2.0)
		w += across * PACK.x + maxf(0.0, across - 1) * GAP
	else:
		for i in items.size():
			w += items[i].size.x + (GAP if i > 0 else 0.0)
	if items.is_empty():
		return x
	var rect := Rect2(x, STRIP_Y, w, 316.0)
	sections.append({"id": id, "rect": rect, "label": label, "timer": timer, "note": note})
	var cx := x + 8.0
	for i in items.size():
		var it: Dictionary = items[i]
		var at := Vector2(cx, 108.0)
		if packs:
			at = Vector2(x + 8.0 + (i % 2) * (PACK.x + GAP), 108.0 + (i / 2) * (PACK.y + GAP))
		else:
			cx += it.size.x + GAP
		cards.append({"kind": it.kind, "data": it.data, "rect": Rect2(at, it.size), "key": "%s:%d" % [id, i], "section": id, "k": i % 6})
	return x + w + SECTION_GAP

## Each card's window: its own gradient (a shader on a rect that moves with the strip).
func _make_windows() -> void:
	var t0 := Time.get_ticks_usec()
	_make_windows_timed()
	FrameCost.since("shop: windows", t0)

func _make_windows_timed() -> void:
	for n in _card_bg + _card_fg:
		n.queue_free()
	_card_bg.clear()
	_card_fg.clear()
	_windows.clear()
	for i in cards.size():
		var c: Dictionary = cards[i]
		# (Placed until open() says otherwise: a rebuild for a new size keeps them on.)
		c["in"] = true
		c["pop_at"] = -1000.0
		var r0: Rect2 = c.rect
		var bg := Control.new()
		var fg := Control.new()
		for n: Control in [bg, fg]:
			n.mouse_filter = Control.MOUSE_FILTER_IGNORE
			n.size = r0.size
			n.pivot_offset = r0.size / 2.0
			n.visible = false
		bg.draw.connect(_draw_card_bg.bind(i))
		fg.draw.connect(_draw_card_fg.bind(i))
		_bg_layer.add_child(bg)
		_over.add_child(fg)
		_card_bg.append(bg)
		_card_fg.append(fg)
	for ci_i in cards.size():
		var c: Dictionary = cards[ci_i]
		var kind := str(c.kind)
		if kind == "coins" or kind == "gems":
			continue   # the packs are captured whole
		var d: Dictionary = c.data
		var rarity := str(d.get("rarity", "common"))
		var st: Array = STAGE.get(rarity, STAGE.common)
		var core := Color(st[0])
		var edge := Color(st[1])
		var mid := core * 0.42 + edge * 0.58
		var r: Rect2 = c.rect
		var win := Rect2(2.0, 2.0, r.size.x - 4.0, 219.9)
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/shop_window.gdshader")
		mat.set_shader_parameter("inner", Vector3(mid.r, mid.g, mid.b))
		mat.set_shader_parameter("outer", Vector3(edge.r, edge.g, edge.b))
		match kind:
			"bundle":
				# The band above it, its own gradient: ellipse 70% 80% at 28% 46%; no corners.
				win = Rect2(2.0, 32.0, r.size.x - 4.0, 188.0)
				mat.set_shader_parameter("center_at", Vector2(0.28, 0.46))
				mat.set_shader_parameter("radii", Vector2(0.70, 0.80))
				mat.set_shader_parameter("top_radius", 0.0)
			"featured":
				var hero := str(d.get("kind", "")) in ["character", "emote"]
				mat.set_shader_parameter("center_at", Vector2(0.30 if hero else 0.63, 0.46))
				mat.set_shader_parameter("radii", Vector2(0.70, 0.80))
		mat.set_shader_parameter("box_size", win.size)
		mat.set_shader_parameter("px_per_css", ui_scale * zoom)
		var rect := ColorRect.new()
		rect.material = mat
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.size = win.size
		rect.position = win.position
		_card_bg[ci_i].add_child(rect)
		_windows[c.key] = rect
	_place_cards(false)

## Every card where it is on the strip now, as its pop-in has it (hidden off the screen); with `redraw`, the
## bundle's is drawn again (its rows move with its act) and a card's that has only a picture (it bobs).
func _place_cards(redraw: bool) -> void:
	var view_l := scroll_x - 40.0
	var view_r := scroll_x + _view_w() + 40.0
	for i in mini(cards.size(), _card_bg.size()):
		var c: Dictionary = cards[i]
		var r: Rect2 = c.rect
		var look := _look(i)
		var on := r.end.x > view_l and r.position.x < view_r and look.x > 0.0
		for n: Control in [_card_bg[i], _card_fg[i]]:
			if on != n.visible:
				n.visible = on
				if on:
					n.queue_redraw()
			if not on:
				continue
			n.position = r.position - Vector2(scroll_x, STRIP_Y) + Vector2(0.0, look.y)
			n.scale = Vector2(look.z, look.z)
			n.modulate.a = look.x
		if on and redraw and (str(c.kind) == "bundle" or _bobs(i)):
			_card_fg[i].queue_redraw()

func _redraw_cards() -> void:
	for n in _card_bg + _card_fg:
		n.queue_redraw()

# --- Pop-in (shop.css .shop-card / .is-in; shop.ts popper, placeCards, settleCards, popOnly) ------------
# A card comes onto the strip faded, 8 px low and at 97%, and rises into place: opacity 0.22 s ease-out,
# the rest 0.32 s cubic-bezier(0.2, 0.7, 0.3, 1). It pops once a fifth of it shows, 30 ms after the one
# before it in the same frame (6 at most); one wholly off the strip goes back, to pop again.

const POP_FADE := 0.22
const POP_MOVE := 0.32
const POP_RISE := 8.0
const POP_SCALE := 0.97
## motion-shop-card-in: the cards on the screen when the shop opens grow from 94% (--shop-t-in 220 ms,
## --shop-ease-pop), 15 ms apart (--k).
const ENTER_SCALE := 0.94
const ENTER_SECONDS := 0.22
## popOnly waits for a frame this quick, or this long at most.
const POP_SMOOTH_FRAME := 0.040
const POP_MAX_WAIT := 0.9
## A stalled frame moves the pops on by this much at most, so a first visit's stall doesn't swallow them.
const POP_MAX_STEP := 0.05

var _pop_clock := 0.0
## popOnly's hold: {cards: {index: true}, waited, frames}: those cards stay out until frames run smoothly.
var _pop_hold := {}

## Card i's look now: its pop-in (_pop_of), squeezed while pressed, bouncing while hinted.
func _look(i: int) -> Vector3:
	var look := _pop_of(cards[i])
	if not _press.is_empty() and int(_press.i) == i:
		look.z *= _press_scale()
	if not _hint.is_empty() and int(_hint.i) == i:
		var v := _hint_lift()
		look.y -= 8.0 * v
		look.z *= 1.0 + 0.05 * v
	return look

# --- Hint (hintPack / hintCoinPack, is-hint): the pack that covers what is short bounces: shop-hint 0.7 s x 3, up
# 8 px and to 105% at its middle, each half on --shop-spring cubic-bezier(0.34, 1.56, 0.64, 1).

var _hint := {}

func _hint_lift() -> float:
	var t := _shop_time - float(_hint.at)
	if t >= 2.1:
		_hint = {}
		return 0.0
	var u := fmod(maxf(0.0, t), 0.7) / 0.7
	return bezier(u / 0.5, 0.34, 1.56, 0.64, 1.0) if u < 0.5 else 1.0 - bezier((u - 0.5) / 0.5, 0.34, 1.56, 0.64, 1.0)

## The coins (the first pack with enough, else the biggest) or the gems (the first with enough, else the first).
func _hint_pack(kind: String, short: int) -> void:
	var packs: Array[int] = []
	for i in cards.size():
		if str(cards[i].kind) == kind:
			packs.append(i)
	if packs.is_empty():
		return
	var pick := packs[-1] if kind == "coins" else packs[0]
	for i in packs:
		if int(cards[i].data.get(kind, 0)) >= short:
			pick = i
			break
	_hint = {"i": pick, "at": _shop_time}

# --- Timers (paintTimers, tick): the countdowns each second; the shop drawn again at midnight, when the bundle's
# week ends or the server's rotation differs (loadRotation).

var _timers := {}
var _timers_at := 0.0

func _tick_timers() -> void:
	if _shop_time - _timers_at < 1.0 or cards.is_empty():
		return
	_timers_at = _shop_time
	var t := sim.shop_timers()
	if t.is_empty():
		return
	if str(t.get("key", "")) != str(_timers.get("key", "")) and not (sheet.is_open or bundle.is_open or reveal.is_open or offer.is_open or bundle_reveal.is_open or not _buying.is_empty()):
		_timers = t
		_redraw_shop()
		return
	_timers = t
	var changed := false
	for s in sections:
		var want := ""
		match str(s.id):
			"bundles":
				want = "" if t.get("bundleLeft") == null else str(t.bundleLeft)
			"featured":
				want = str(t.get("left", ""))
			_:
				continue
		if str(s.timer) != want and str(s.timer) != "":
			s.timer = want
			changed = true
	if changed:
		_strip.queue_redraw()

## render(save) with today's shop anew: the cards on screen are simply there (no pop), the rest pop on arrival.
func _redraw_shop() -> void:
	model = sim.shop_view({"save": save, "seen": seen})
	_build()
	max_scroll = maxf(0.0, _content_end - _view_w())
	scroll_x = clampf(scroll_x, 0.0, max_scroll)
	for c in cards:
		var shown := _shown_part(c) > 0.0
		c["in"] = shown
		c["vis"] = shown
		c["pop_at"] = -1000.0
	_strip.queue_redraw()
	_place_cards(true)

# --- Press (bindCardPress): a pressed card squeezes by its width (motion.ts pressDepth: 0.94 / 0.96 / 0.975) in
# 90 ms ease-out, and on release springs back through 1.025 (at 55%) to 1 in 220 ms ease-out.

## {i, depth, at (press), up (release, or -1), from (its scale then)}; {} for none.
var _press := {}

func _press_scale() -> float:
	var t := _shop_time - float(_press.at)
	var down := lerpf(1.0, float(_press.depth), bezier(t / 0.09, 0.0, 0.0, 0.58, 1.0))
	if float(_press.up) < 0.0:
		return down
	var p := bezier((_shop_time - float(_press.up)) / 0.22, 0.0, 0.0, 0.58, 1.0)
	if p >= 1.0:
		_press = {}
		return 1.0
	var from := float(_press.from)
	return lerpf(from, 1.025, p / 0.55) if p < 0.55 else lerpf(1.025, 1.0, (p - 0.55) / 0.45)

func _press_card(p: Vector2) -> void:
	_release_card()
	var what := hit(p)
	if not what.begins_with("card:") and not what.begins_with("bundle-price:"):
		return
	var i := int(what.get_slice(":", 1))
	var w := (cards[i].rect as Rect2).size.x
	_press = {"i": i, "depth": 0.975 if w > 320.0 else (0.96 if w > 160.0 else 0.94), "at": _shop_time, "up": -1.0, "from": 1.0}

func _release_card() -> void:
	if _press.is_empty() or float(_press.up) >= 0.0:
		return
	_press.from = _press_scale()
	_press.up = _shop_time

## Card c's look now: x its opacity, y how far below its place, z its scale.
func _pop_of(c: Dictionary) -> Vector3:
	var s := 1.0
	var enter_at := float(c.get("enter_at", -1.0))
	if enter_at >= 0.0:
		s = lerpf(ENTER_SCALE, 1.0, bezier((_pop_clock - enter_at) / ENTER_SECONDS, 0.22, 1.22, 0.36, 1.0))
	if not bool(c.get("in", true)):
		return Vector3(0.0, POP_RISE, POP_SCALE * s)
	var t := _pop_clock - float(c.get("pop_at", -1000.0))
	var m := bezier(t / POP_MOVE, 0.2, 0.7, 0.3, 1.0)
	return Vector3(bezier(t / POP_FADE, 0.0, 0.0, 0.58, 1.0), POP_RISE * (1.0 - m), lerpf(POP_SCALE, 1.0, m) * s)

## How much of card c the strip shows (its width's share; 0 none).
func _shown_part(c: Dictionary, left := -1.0) -> float:
	var r: Rect2 = c.rect
	var l := scroll_x if left < 0.0 else left
	return maxf(0.0, minf(r.end.x, l + _view_w()) - maxf(r.position.x, l)) / maxf(1.0, r.size.x)

## placeCards: the shop opens with its cards on it, those on the screen growing into place; the rest pop
## as they come into view. Every visit replays it.
func _place_at_open() -> void:
	_pop_hold = {}
	for c in cards:
		var shown := _shown_part(c) > 0.0
		c["in"] = shown
		c["vis"] = shown
		c["pop_at"] = -1000.0
		c["enter_at"] = _pop_clock + 0.015 * int(c.get("k", 0)) if shown else -1.0
	_place_cards(true)

## The popper (an IntersectionObserver at 0 and 20%): one wholly off the strip goes back, one a fifth on
## pops, unless a section is holding it (popOnly).
func _observe_pops() -> void:
	var order := 0
	for i in cards.size():
		var c: Dictionary = cards[i]
		var part := _shown_part(c)
		var was := bool(c.get("vis", false))
		c["vis"] = part > 0.0
		if part <= 0.0:
			# (Only as it leaves: a card settled off the strip stays in, as the observer leaves it.)
			if was:
				c["in"] = false
				c["enter_at"] = -1.0
			continue
		if part < 0.2 or bool(c.get("in", true)) or _pop_hold.get("cards", {}).has(i):
			continue
		c["in"] = true
		c["pop_at"] = _pop_clock + mini(order, 6) * 0.03
		order += 1

## A tab's slide (settleCards and popOnly): every card not in that tab's sections is simply there, the
## ones passed on the way included; the tab's own pop as they arrive, or, already on the screen, wait
## out of sight for smooth frames and pop 40 ms apart.
func _pop_only(id: String, left: float, slide: bool) -> void:
	var hosts := ["bundles", "featured"] if id == "featured" else [id]
	var own := {}
	for i in cards.size():
		var c: Dictionary = cards[i]
		if str(c.section) in hosts:
			own[i] = true
		elif (slide and not bool(c.get("in", true))) or _shown_part(c, left) > 0.0:
			c["in"] = true
			c["pop_at"] = -1000.0
	var any_on := false
	for i in own:
		if _shown_part(cards[i]) > 0.0:
			any_on = true
	if not any_on:
		return
	for i in own:
		cards[i]["in"] = false
	_pop_hold = {"cards": own, "waited": 0.0, "frames": 0}

func _hold_pops(delta: float) -> void:
	if _pop_hold.is_empty():
		return
	_pop_hold.frames = int(_pop_hold.frames) + 1
	_pop_hold.waited = float(_pop_hold.waited) + delta
	var smooth := int(_pop_hold.frames) > 2 and delta < POP_SMOOTH_FRAME
	if not smooth and float(_pop_hold.waited) < POP_MAX_WAIT:
		return
	var order := 0
	var held: Dictionary = _pop_hold.cards
	_pop_hold = {}
	for i in held:
		cards[i]["in"] = true
		cards[i]["pop_at"] = _pop_clock + order * 0.04
		order += 1

## How wide the screen is in the strip's own px.
func _view_w() -> float:
	return size.x / zoom

## shop.css --shop-unit over its phone value (136): how much bigger the popups are on a tablet.
func popup_scale() -> float:
	return clampf(minf((size.y - 120.0) * 0.34, size.x * 0.19), 136.0, 260.0) / 136.0

## A point on the screen in a popup's own px (`box`, drawn `z` times bigger about its middle).
static func unscale(p: Vector2, box: Rect2, z: float) -> Vector2:
	return box.get_center() + (p - box.get_center()) / z

## The zoom and where the first tray starts, for this screen.
func _fit_strip() -> void:
	if size.y > 520.0:
		zoom = clampf(size.y * 0.54 / 262.0, 1.0, 1.35)
	else:
		zoom = clampf((size.y - STRIP_Y - maxf(12.0, safe_bottom - 9.0)) / 316.0, 0.94, 1.2)
	_start = maxf(16.0, safe_left) / zoom

## The strip's coordinates of a point on the screen, and back.
func _to_strip(p: Vector2) -> Vector2:
	return (p - _strip.position) / zoom + Vector2(scroll_x, STRIP_Y)

func _from_strip(r: Rect2) -> Rect2:
	return Rect2((r.position - Vector2(scroll_x, STRIP_Y)) * zoom + _strip.position, r.size * zoom)

## The top bar's two sides, moved in from the notch and the far edge (measured at 844 wide).
## shop.css @media (max-width: 760px): a small phone.
func _narrow() -> bool:
	return size.x <= 760.0

func _left_x() -> float:
	return maxf(16.0, safe_left) - 16.0

func _right_x() -> float:
	return size.x - maxf(16.0, safe_right) - 828.0

func layout() -> void:
	var t0 := Time.get_ticks_usec()
	_layout_timed()
	FrameCost.since("shop: layout", t0)

func _layout_timed() -> void:
	if _strip == null:
		return
	var was := Vector2(zoom, _start)
	_fit_strip()
	if was != Vector2(zoom, _start) and not cards.is_empty():
		_build()
	max_scroll = maxf(0.0, _content_end - _view_w())
	if sheet != null:
		sheet.layout()
	if reveal != null:
		reveal.layout()
	if offer != null:
		offer.layout()
	if _fly != null:
		_fly.size = size
	var spare := maxf(0.0, size.y - STRIP_Y - maxf(12.0, safe_bottom) - 316.0 * zoom) / 2.0
	_strip.scale = Vector2(zoom, zoom)
	_strip.position = Vector2(0.0, STRIP_Y + spare)
	_strip.size = Vector2(_view_w(), (size.y - STRIP_Y - spare) / zoom)
	_over.size = _strip.size
	_top.size = size
	for w in _windows.values():
		((w as ColorRect).material as ShaderMaterial).set_shader_parameter("px_per_css", ui_scale * zoom)
	_redraw_cards()
	# The tabs (shop-chip: 17 px, 16 px each side; 15 and 8 when narrow): in the middle of the bar,
	# between the title and the wallets (shop-top: 1fr auto 1fr, 12 px apart), pushed left when long
	# words leave the wallets no room. Narrow: no title, centred between the back button and the wallets.
	_chips.clear()
	var tabs: Array = model.get("tabs", [])
	var ids := ["featured", "coins", "gems"]
	var px := 15.0 if _narrow() else 17.0
	var total := 0.0
	var widths: Array = []
	for t in tabs:
		widths.append(text_width(display_font(), Words.upper(str(t)), px) + (16.0 if _narrow() else 32.0))
		total += widths[-1]
	var from := maxf(16.0, safe_left)
	var to := size.x - maxf(16.0, safe_right)
	var x := 0.0
	if _narrow():
		x = (from + 52.0 + to - WALLETS_W - 8.0 - total) / 2.0
	else:
		var free := to - from - 24.0 - total
		var title := 56.0 + text_width(display_font(), Words.upper(Words.t("Shop")), 26.0)
		x = from + 12.0 + maxf(title, free - maxf(free / 2.0, WALLETS_W))
	for i in tabs.size():
		_chips.append({"id": ids[i], "label": Words.upper(str(tabs[i])), "rect": Rect2(x, 8.0, widths[i], 44.0)})
		x += widths[i]
	_place_cards(true)

# --- The cards' 3D --------------------------------------------------------------------------------

## What card `c`'s stage shows (shopTurntables turntableItem), {} for none.
func _live_what(c: Dictionary) -> Dictionary:
	var d: Dictionary = c.data
	match str(c.kind):
		"bundle":
			return {"kind": "bundle", "character": str(d.hero), "dance": _or_empty(d.get("emote")),
				"effect": _or_empty(d.get("effect")), "fx_character": str(d.hero)}
		"item", "featured":
			match str(d.kind):
				"weapon-skin":
					return {"kind": "weapon-skin", "id": str(d.id), "weapon": str(d.get("weapon", "ranger"))}
				"parachute":
					return {"kind": "parachute", "id": str(d.id)}
				"emote":
					return {"kind": "emote", "character": str(save.get("characterId", "rex")), "dance": str(d.id)}
				"character":
					return {"kind": "stand", "character": str(d.id)}
				"elimination-effect":
					return {"kind": "effect", "id": str(d.id), "character": str(save.get("characterId", "rex")), "order": int(c.get("k", 0))}
	return {}

static func _or_empty(v: Variant) -> String:
	return "" if v == null else str(v)

## The card's stage box (card px, before the bob): shop.css per kind; the bundle's canvas overhangs
## its hero's box (inset -14% -12% -2%).
func _stage_box(c: Dictionary) -> Rect2:
	var d: Dictionary = c.data
	var kind := str(d.get("kind", ""))
	match str(c.kind):
		"bundle":
			return Rect2(-23.6, 36.3, 285.2, 179.8)
		"featured":
			if kind in ["character", "emote"]:
				return Rect2(27.7, 10.0, 205.5, 203.9)
			return Rect2(124.0, 14.0, 293.2, 157.6)
	if kind == "parachute":
		return Rect2(14.0, 22.0, 256.0, 149.6)
	if kind == "elimination-effect":
		return Rect2(8.0, 8.0, 268.0, 163.6)
	return Rect2(14.0, 14.0, 256.0, 157.6)

## shop-bob: the stage floats from 2 px down to 3 px up and back (3.2 s each way, ease-in-out),
## each card 0.55 s on from the one before; not on effect cards.
func _bob(c: Dictionary) -> float:
	if str((c.data as Dictionary).get("kind", "")) == "elimination-effect":
		return 0.0
	var u := fmod(_shop_time + 0.55 * float(c.get("k", 0)), 6.4) / 3.2
	var p := u if u < 1.0 else 2.0 - u
	return 2.0 - 5.0 * bezier(p, 0.42, 0.0, 0.58, 1.0)

## The cards' stages after the strip was laid out anew: an item still in the shop keeps its own as it is, playing on;
## the rest are let go, and what is new gets its 3D as at the opening.
func _match_stages() -> void:
	var left := _stages
	_stages = []
	for i in cards.size():
		var what := _live_what(cards[i])
		if what.is_empty():
			continue
		var key := ShopStage.key_of(what)
		var mine := {"stage": null, "rect": null, "card": i, "key": key, "off": true}
		for st in left:
			if st.key == key:
				mine = st
				left.erase(st)
				break
		mine.card = i
		_stages.append(mine)
		if mine.stage != null:
			_fit_stage(mine)
	for st in left:
		_free_stage(st)

func _free_stage(st: Dictionary) -> void:
	if st.stage != null:
		(st.stage as ShopStage).clear()
		(st.stage as ShopStage).queue_free()
		(st.rect as TextureRect).queue_free()

## The player's character changed under a preview: the dance cards show the new one.
func _match_if_changed() -> void:
	for st in _stages:
		if st.key != ShopStage.key_of(_live_what(cards[int(st.card)])):
			_match_stages()
			return

## Every card's 3D, where its card is: built before it can be seen, drawing while it is on the screen or about to be.
func _sync_stages() -> void:
	var t0 := Time.get_ticks_usec()
	_sync_stages_timed()
	FrameCost.since("shop: sync stages", t0)

func _sync_stages_timed() -> void:
	var moved := scroll_x - _strip_was
	_strip_was = scroll_x
	if _stages.is_empty() or cards.is_empty():
		return
	var w := _view_w()
	var still := _still()
	var margin := WAKE_REST if still else WAKE_TOUCH
	var ahead := minf(WAKE_MOST, absf(moved) * WAKE_FRAMES)
	var from := scroll_x - margin - (ahead if moved < 0.0 else 0.0)
	var to := scroll_x + w + margin + (ahead if moved > 0.0 else 0.0)
	# Built: at once on the screen, else one a frame: what comes next first, then the rest, nearest first, while
	# nothing moves.
	var next: Dictionary = {}
	var next_far := INF
	for st in _stages:
		if st.stage != null:
			continue
		var r: Rect2 = cards[int(st.card)].rect
		var far := maxf(0.0, maxf(r.position.x - (scroll_x + w), scroll_x - r.end.x))
		if far <= 0.0 and not _covered:
			_build_stage(st, true)
		elif far < next_far and (r.end.x > from and r.position.x < to or still and _shop_time > BUILD_AFTER):
			next = st
			next_far = far
	if not next.is_empty() and not _covered:
		_build_stage(next, false)
	for st in _stages:
		if st.stage == null:
			continue
		var stage: ShopStage = st.stage
		var rect: TextureRect = st.rect
		var c: Dictionary = cards[int(st.card)]
		var r: Rect2 = c.rect
		if not _covered:
			var off := r.end.x <= from or r.position.x >= to
			# (An effect's head start runs on out of sight, until its first picture.)
			if not stage.ready_to_show():
				off = false
			if off != bool(st.off):
				st.off = off
				stage.rest(off)
			_show_picture(st)
		var box := _stage_box(c)
		var at: Vector2 = r.position + box.position + Vector2(0.0, _bob(c) if str(c.kind) == "item" else 0.0)
		# (With its card through the pop-in: scaled about the card's middle, risen and faded as it is.)
		var look := _look(int(st.card))
		var mid := r.get_center() - Vector2(scroll_x, STRIP_Y)
		rect.position = mid + Vector2(0.0, look.y) + (at - Vector2(scroll_x, STRIP_Y) - mid) * look.z
		rect.scale = Vector2(look.z, look.z)
		rect.modulate.a = look.x
		rect.size = box.size
		rect.visible = not bool(st.off) and look.x > 0.0 and stage.ready_to_show() and not stage.failed()
	if counting:
		_count_bare()

## Dev: the cards seen this frame, and those of them without their 3D.
func _count_bare() -> void:
	for st in _stages:
		var i := int(st.card)
		if _shown_part(cards[i]) <= 0.0 or _look(i).x <= 0.0:
			continue
		shown_cards += 1
		if st.stage == null or not (st.rect as TextureRect).visible:
			bare_cards += 1

func _build_stage(st: Dictionary, on_screen: bool) -> void:
	var t0 := Time.get_ticks_usec()
	_build_stage_timed(st, on_screen)
	FrameCost.since("shop: build stage", t0)

func _build_stage_timed(st: Dictionary, on_screen: bool) -> void:
	var t0 := Time.get_ticks_usec()
	var i := int(st.card)
	var stage := ShopStage.new()
	stage.sim = sim
	stage.slot = _next_slot
	_next_slot += 1
	stage.size = Vector2i(4, 4)
	add_child(stage)
	var rect := TextureRect.new()
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.visible = false
	_stage_layer.add_child(rect)
	var mats: Array[ShaderMaterial] = []
	for shader: Shader in [preload("res://shaders/shop_stage_composite.gdshader"), preload("res://shaders/fx_stage.gdshader"), preload("res://shaders/fx_stage.gdshader")]:
		var m := ShaderMaterial.new()
		m.shader = shader
		mats.append(m)
	rect.material = mats[0]
	# A dancer's effects over its picture (ShopStage.dance_picture), faded as the picture is.
	var dance_rect := TextureRect.new()
	dance_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	dance_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	dance_rect.stretch_mode = TextureRect.STRETCH_SCALE
	dance_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dance_rect.material = mats[2]
	dance_rect.visible = false
	rect.add_child(dance_rect)
	st.merge({"stage": stage, "rect": rect, "mat": mats[0], "fx_mat": mats[1], "dance_rect": dance_rect, "dance_mat": mats[2], "off": false, "built": Engine.get_process_frames()}, true)
	_fit_stage(st)
	stage.show_item(_live_what(cards[i]), float(i) * 1.3)
	stage.rest(false)
	stage.prime(on_screen)
	stage_built.emit(str(cards[i].key), (Time.get_ticks_usec() - t0) / 1000.0)

## Its picture as big as its card's stage box is on this screen, and the box's fades.
func _fit_stage(st: Dictionary) -> void:
	var c: Dictionary = cards[int(st.card)]
	var box := _stage_box(c)
	var k := minf(ui_scale, 2.0) * zoom
	(st.stage as ShopStage).set_stage_size(Vector2i(maxi(2, int(round(box.size.x * k))), maxi(2, int(round(box.size.y * k)))))
	var item := str(c.kind) != "bundle"
	# (A bundle's effect fades out at its top and a touch at its foot: 12% and 5%.)
	for m in [st.mat, st.fx_mat, st.dance_mat]:
		var own_fade: bool = m != st.fx_mat
		m.set_shader_parameter("fade_top", 10.0 if item else (0.0 if own_fade else box.size.y * 0.12))
		m.set_shader_parameter("fade_bottom", 12.0 if item else (0.0 if own_fade else box.size.y * 0.05))
		m.set_shader_parameter("box_h", box.size.y)

## The stage's picture, or its effect's, each through its own shader.
func _show_picture(st: Dictionary) -> void:
	var stage: ShopStage = st.stage
	var rect: TextureRect = st.rect
	var on_fx := stage.on_effect()
	var mat: ShaderMaterial = st.fx_mat if on_fx else st.mat
	if rect.material != mat or rect.texture == null or rect.texture is ImageTexture:
		rect.material = mat
		rect.texture = stage.picture()
	var dance: TextureRect = st.dance_rect
	var over := stage.dance_picture()
	dance.visible = over != null
	if over != null and dance.texture != over:
		dance.texture = over

func _bobs(i: int) -> bool:
	return str(cards[i].kind) == "item" and not _is_live(i)

## Whether card `i` has 3D; only one without any (an item the live code has none for) shows a picture instead.
func _is_live(i: int) -> bool:
	for st in _stages:
		if int(st.card) == i:
			return st.stage == null or not (st.stage as ShopStage).failed()
	return false

# --- Drawing --------------------------------------------------------------------------------------

func _draw() -> void:
	ci = self
	set_xf(Transform2D.IDENTITY)
	if size.x <= 845.0 and size.y <= 391.0:
		draw_texture_rect(_tex.bg, Rect2(Vector2.ZERO, Vector2(844.0, 390.0)), false)
	else:
		# Bigger than the captured backdrop: the same gradient and parachute tile, drawn.
		draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)]),
			PackedColorArray([Color("1784f0"), Color("1784f0"), Color("0560d8"), Color("0560d8")]))
		for ty in ceili(size.y / 120.0):
			for tx in ceili(size.x / 120.0):
				draw_texture_rect(_bg_tile, Rect2(tx * 120.0, ty * 120.0, 120.0, 120.0), false)
	var lx := _left_x()
	var rx := _right_x()
	draw_rect(Rect2(0.0, 0.0, size.x, TOP_H), DARK)
	_sprite("back", Rect2(lx + 13.15, 12.0, 49.7, 36.0))
	if not _narrow():
		text(display_font(), Words.upper(Words.t("Shop")), Rect2(lx + 72.0, 17.0, 180.0, 26.0), 26.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	# The tabs and the yellow bar under the lit one (it slides across).
	for chip in _chips:
		var lit: bool = chip.id == current
		text(display_font(), chip.label, chip.rect, 15.0 if _narrow() else 17.0, YELLOW if lit else Color(1, 1, 1, 0.6))
	var target := Vector2.ZERO
	var pad := 8.0 if _narrow() else 14.0
	for chip in _chips:
		if chip.id == current:
			target = Vector2(chip.rect.position.x + pad, chip.rect.size.x - 2.0 * pad)
	if _glow.x < 0.0:
		_glow = target
		_glow_to = target
		_glow_t = 1.0
	elif target != _glow_to:
		_glow_from = _glow
		_glow_to = target
		_glow_t = 0.0
	var e := 1.0 - pow(1.0 - _glow_t, 3.0)
	_glow = _glow_from.lerp(_glow_to, e) if _glow_t < 1.0 else _glow_to
	draw_rect(Rect2(_glow.x, 52.0, _glow.y, 4.0), YELLOW)
	# The wallets (their boxes captured; the amounts in M PLUS Rounded 700, 15 px).
	var ink := Color("363c40")
	# The coin pill takes each landing token (reward-bump: 220 ms ease-out; 5 px down and 1.05 x .92
	# at 30%, 2 px up and .99 x 1.03 at 65%; about its middle).
	var coins_box := Rect2(rx + 574.5, 14.0, 123.75, 32.0)
	var bt := (now() - _bump_at) / 0.22
	if bt >= 0.0 and bt < 1.0:
		var eb := ease_out(bt)
		var keys := [[0.0, 0.0, 1.0, 1.0], [0.3, 5.0, 1.05, 0.92], [0.65, -2.0, 0.99, 1.03], [1.0, 0.0, 1.0, 1.0]]
		for i in 3:
			if eb <= float(keys[i + 1][0]):
				var u := (eb - float(keys[i][0])) / (float(keys[i + 1][0]) - float(keys[i][0]))
				var dy := lerpf(keys[i][1], keys[i + 1][1], u)
				var k := Vector2(lerpf(keys[i][2], keys[i + 1][2], u), lerpf(keys[i][3], keys[i + 1][3], u))
				var c := coins_box.get_center()
				set_xf(Transform2D(0.0, k, 0.0, c - c * k + Vector2(0.0, dy)))
				break
	_sprite("wallet-coins", coins_box)
	text(_rounded, _fmt(wallet_shown("coins")), Rect2(rx + 608.5, 22.5, 53.8, 15.0), 15.0, ink)
	set_xf(Transform2D.IDENTITY)
	_sprite("wallet-gems", Rect2(rx + 704.25, 14.0, 123.75, 32.0))
	text(_rounded, _fmt(wallet_shown("gems")), Rect2(rx + 738.3, 22.5, 53.8, 15.0), 15.0, ink)

func _sprite(name: String, box: Rect2, xf := Transform2D.IDENTITY) -> void:
	var tex: Texture2D = _tex.get(name)
	if tex == null:
		return
	var pad: float = _pad.get(name, 0.0)
	ci.draw_texture_rect(tex, box.grow(pad), false)

## The trays, their headers and the card frames (under the windows); the strip's own coordinates
## are the page's, moved by the scroll.
func _draw_strip() -> void:
	ci_zoom = zoom
	_draw_strip_now()
	ci_zoom = 1.0

func _draw_strip_now() -> void:
	ci = _strip
	set_xf(Transform2D(0.0, Vector2(-scroll_x, -STRIP_Y)))
	var view := Rect2(scroll_x - 4.0, 0.0, _view_w() + 8.0, 400.0)
	for s in sections:
		var r: Rect2 = s.rect
		if not view.intersects(r):
			continue
		round_rect(r, 14.0, SECTION_BG)
		_section_head(s)

## A card's dark box, under its window (the packs are captured whole).
func _draw_card_bg(i: int) -> void:
	if i >= cards.size() or i >= _card_bg.size():
		return
	var c: Dictionary = cards[i]
	if c.kind == "coins" or c.kind == "gems":
		return
	ci = _card_bg[i]
	ci_zoom = zoom
	set_xf(Transform2D(0.0, -(c.rect as Rect2).position))
	round_rect(c.rect, 14.0, DARK)
	ci_zoom = 1.0

## The slanted dark label (shop-section__label: 17 px caps, 12 px in, 22 px after, its foot cut back
## 11 px), the countdown after it with its clock, or a note at the right.
func _section_head(s: Dictionary) -> void:
	var r: Rect2 = s.rect
	var at := Vector2(r.position.x + 8.0, 70.0)
	var label := Words.upper(str(s.label))
	var px := 17.0
	var w := 12.0 + text_width(display_font(), label, px) + 22.0
	# (fitHeads: a long word beside the countdown over one card gets smaller, 12 px at least.)
	var room := r.size.x - 16.0
	if str(s.timer) != "":
		room -= 14.0 + 16.9 + text_width(_rounded, str(s.timer), 13.0)
	if w > room + 1.0:
		px = maxf(12.0, px * (room - 34.0) / (w - 34.0) - 0.2)
		w = room
	var pts := PackedVector2Array()
	# Left corners rounded 6 (the title row's own corners), the right side slanted.
	for i in 5:
		var a := PI + i * (PI / 2.0) / 4.0
		pts.append(at + Vector2(6.0, 6.0) + Vector2(cos(a), sin(a)) * 6.0)
	pts.append(at + Vector2(w, 0.0))
	pts.append(at + Vector2(w - 11.0, 30.0))
	for i in 5:
		var a := PI / 2.0 + i * (PI / 2.0) / 4.0
		pts.append(at + Vector2(6.0, 24.0) + Vector2(cos(a), sin(a)) * 6.0)
	ci.draw_colored_polygon(pts, DARK)
	text(display_font(), label, Rect2(at.x + 12.0, at.y, w - 28.0, 30.0), px, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	if str(s.timer) != "":
		var tx := at.x + w + 14.0
		_clock(Vector2(tx + 6.5, 85.0), 6.5)
		text(_rounded, str(s.timer), Rect2(tx + 13.0 + 3.9, 75.5, 120.0, 19.0), 13.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	if str(s.note) != "":
		text(_rounded, str(s.note), Rect2(r.end.x - 20.0 - 160.0, 76.0, 160.0, 18.0), 12.0, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	var restore := _restore_rect(s)
	if restore.size.x > 0.0:
		# .shop-restore: 11 px bold white, underlined, 85% (45% while a restore runs).
		var c := Color(1, 1, 1, 0.45 if _restoring > 0.0 else 0.85)
		text(_rounded, str(s.restore), restore, 11.0, c)
		var tw := text_width(_rounded, str(s.restore), 11.0)
		var mid := restore.get_center()
		ci.draw_line(Vector2(mid.x - tw / 2.0, mid.y + 7.0), Vector2(mid.x + tw / 2.0, mid.y + 7.0), c, 1.0)

## The gem section's "Restore purchases" (strip px), left of its note; nothing without one.
func _restore_rect(s: Dictionary) -> Rect2:
	var words := str(s.get("restore", ""))
	if words == "":
		return Rect2()
	var r: Rect2 = s.rect
	var note_w := text_width(_rounded, str(s.note), 12.0) if str(s.note) != "" else 0.0
	var w := text_width(_rounded, words, 11.0) + 8.0
	return Rect2(r.end.x - 20.0 - note_w - 10.0 - w, 76.0, w, 18.0)

## Seconds left of the restore's lock (live: the button stays off until it answers, 20 s at most).
var _restoring := 0.0

## shop.ts restore.onclick: the App Store syncs (it may ask the player to sign in), then what was bought
## and not credited is credited; the toast says how many.
func restore_purchases() -> void:
	if _restoring > 0.0:
		return
	_restoring = 20.0
	sim.iap_do({"op": "restore"})
	_strip.queue_redraw()

## shop-timer::before: a clock (circle r 9.5 and hands, stroke 3, in a 24 box) at 1 em.
func _clock(c: Vector2, half: float) -> void:
	var k := half / 12.0
	ci.draw_arc(c, 9.5 * k, 0.0, TAU, 32, Color.WHITE, 3.0 * k, true)
	ci.draw_polyline(PackedVector2Array([c + Vector2(0.0, -5.5) * k, c, c + Vector2(3.5, 2.5) * k]), Color.WHITE, 3.0 * k, true)

## Above the windows and the 3D: a card's picture, plate, price; a pack whole.
func _draw_card_fg(i: int) -> void:
	var t0 := Time.get_ticks_usec()
	_draw_card_fg_timed(i)
	FrameCost.since("shop: draw cards", t0)

func _draw_card_fg_timed(i: int) -> void:
	if i >= cards.size() or i >= _card_fg.size():
		return
	var c: Dictionary = cards[i]
	ci = _card_fg[i]
	ci_zoom = zoom
	set_xf(Transform2D(0.0, -(c.rect as Rect2).position))
	_live_now = _is_live(i)
	_bob_now = _bob(c) if str(c.kind) == "item" else 0.0
	match str(c.kind):
		"item":
			_item_card(c.rect, c.data, false)
		"featured":
			_item_card(c.rect, c.data, true)
		"bundle":
			_bundle_card(c.rect, c.data)
		"coins", "gems":
			_pack(c.rect, c.data, str(c.kind))
	ci_zoom = 1.0

## An item's still picture (shop.ts PRESENTATION[kind].art): a bundle's parts, the purchase's silhouette, a card
## whose item has no 3D.
func _art_of(kind: String, id: String) -> Texture2D:
	var t0 := Time.get_ticks_usec()
	var out := _art_of_timed(kind, id)
	FrameCost.since("shop: art", t0)
	return out

## shell.ts "then the shop page itself" (prewarmShop): its pictures loaded while the lobby is idle and kept, so the
## first open only builds the page (~200 ms of loading on a phone otherwise). (Not the items' still pictures: the
## cards show their 3D.)
static var _kept: Array = []

static func warm_resources() -> void:
	if not _kept.is_empty():
		return
	var meta: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIR + "boxes.json"))
	if meta is Dictionary:
		for name in meta:
			_kept.append(load(DIR + name + ".png"))
	for path in [DIR + "bg.png", "res://ui/mplus-rounded-1c-700-latin.woff2", "res://ui/inventory/coin-token.svg",
			"res://ui/pass/parachute-tile.svg" if ResourceLoader.exists("res://ui/pass/parachute-tile.svg") else "res://ui/pass/parachute-tile.png"]:
		_kept.append(load(path))

static func _art_path(kind: String, id: String, character: String) -> String:
	match kind:
		"character":
			return "res://ui/inventory/portraits/%s.png" % id
		"parachute":
			return "res://ui/parachutes/%s.png" % id
		"weapon-skin":
			return "res://ui/weapons/skins/%s.png" % id
		"elimination-effect":
			return "res://ui/effects/%s.webp" % id
		"emote":
			return "res://ui/emotes/%s/%s.png" % [character, id]
	return ""

func _art_of_timed(kind: String, id: String) -> Texture2D:
	var key := kind + ":" + id
	if _art.has(key):
		return _art[key]
	var path := _art_path(kind, id, str(save.get("characterId", "rex")))
	var tex: Texture2D = load(path) if path != "" and ResourceLoader.exists(path) else null
	_art[key] = tex
	return tex

func _contain(tex: Texture2D, box: Rect2) -> void:
	if tex == null:
		return
	var s := tex.get_size()
	var k := minf(box.size.x / s.x, box.size.y / s.y)
	var sz := s * k
	ci.draw_texture_rect(tex, Rect2(box.get_center() - sz / 2.0, sz), false)

func _item_card(r: Rect2, d: Dictionary, featured: bool) -> void:
	var kind := str(d.kind)
	var rarity := str(d.rarity)
	var shade := Color((STAGE.get(rarity, STAGE.common) as Array)[2])
	var hero := kind in ["character", "emote"]
	var stage := Rect2(14.0, 14.0, 256.0, 155.0)
	if kind == "parachute":
		stage = Rect2(14.0, 20.0, 256.0, 149.6)
	elif kind == "elimination-effect":
		stage = Rect2(8.0, 8.0, r.size.x - 16.0, 163.6)
	if featured:
		stage = Rect2(27.7, 10.0, 205.5, 203.9) if hero else Rect2(124.0, 14.0, 293.2, 157.6)
	if not _live_now:
		_contain(_art_of(kind, str(d.id)), Rect2(r.position + stage.position + Vector2(0.0, _bob_now), stage.size))
	# The plate: ribbon, then the name (outlined in the stage's shade, a 2.5 px drop).
	var rib_size := 11.968 if featured else 11.016
	var title_size := 21.76 if featured else 17.68
	var cx := r.position.x + (2.0 + 0.70 * 428.0 if featured and hero else r.size.x / 2.0)
	var rib_y := r.position.y + (150.2 if featured else 173.4)
	var title_y := r.position.y + (168.9 if featured else 189.6)
	if featured and not hero:
		cx = r.position.x + 18.0
	_ribbon(Vector2(cx, rib_y), Words.upper(str(d.rarityLabel)), rarity, rib_size, DARK, featured and not hero)
	var tw := text_width(display_font(), str(d.name), title_size)
	var tx := cx - tw / 2.0 if not (featured and not hero) else cx
	text(display_font(), str(d.name), Rect2(tx - 4.0, title_y, tw + 8.0, 32.3 if not featured else 37.0), title_size, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 1.0, 2.5, shade)
	if featured:
		_headline(r, hero)
	elif bool(d.get("isNew", false)):
		_new_flag(r.position + Vector2(2.0, 2.0))
	# The price on the dark bar: the coin or gem, then the amount (22 px).
	var bar := Rect2(r.position + Vector2(2.0, 221.9), Vector2(r.size.x - 4.0, 38.1))
	var icon := "coin-icon" if str(d.currency) == "coins" else "gem-icon"
	var amount := str(d.price)
	var aw := text_width(display_font(), amount, 22.032)
	var gw := 23.8 + 6.0 + aw
	var gx := bar.get_center().x - gw / 2.0
	_sprite(icon, Rect2(gx, bar.position.y + 7.2, 23.8, 23.8))
	text(display_font(), amount, Rect2(gx + 29.8, bar.position.y, aw + 4.0, bar.size.y), 22.032, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)

## "Daily pick!" (shop-card__headline: 28.56 px yellow, a 2 px ring of dark, 0.94 line height):
## over the hero's side for a character or dance, tilted 4 degrees.
func _headline(r: Rect2, hero: bool) -> void:
	# (fitHeads: a word wider than the column, min(40%, 5.8 em), shrinks it, to 62% at most; two lines at most.)
	var word := Words.upper(Words.t("Daily pick!"))
	var size_px := 28.56
	var column := minf((r.size.x - 4.0) * 0.4, 165.6)
	var widest := 0.0
	for one in word.split(" "):
		widest = maxf(widest, text_width(display_font(), one, size_px, 0.5712) + 10.0)
	if widest > column + 1.0:
		size_px = maxf(size_px * 0.62, size_px * column / widest - 0.3)
	var words := wrap_words(display_font(), word, size_px, column - 10.0, size_px * 0.02)
	while words.size() > 2 and size_px > 28.56 * 0.62:
		size_px -= 1.0
		words = wrap_words(display_font(), word, size_px, column - 10.0, size_px * 0.02)
	var c := r.position + Vector2(2.0 + 0.70 * 428.0, 2.0 + 0.12 * 219.9 + 4.0) if hero else r.position + Vector2(18.0, 28.4)
	var xf := base_xf
	if hero:
		set_xf(base_xf * Transform2D(deg_to_rad(-4.0), c))
	else:
		set_xf(base_xf * Transform2D(0.0, c))
	for i in words.size():
		var w := text_width(display_font(), words[i], size_px, size_px * 0.02)
		var box := Rect2(-w / 2.0 - 4.0 if hero else -4.0, i * size_px * 0.94, w + 8.0, size_px * 0.94)
		text(display_font(), words[i], box, size_px, YELLOW, HORIZONTAL_ALIGNMENT_CENTER if hero else HORIZONTAL_ALIGNMENT_LEFT, 2.0, 2.4, DARK, size_px * 0.02)
	set_xf(xf)

## rarity-ribbon: a slanted (7 degrees) dark plate with 5 px corners and its rarity's stripe on the
## left, the word in the rarity's colour (0.05 em spacing); centred on `at.x` unless `left`.
func _ribbon(at: Vector2, word: String, rarity: String, size_px: float, ink: Color, left := false) -> void:
	var tag: Array = TAG.get(rarity, TAG.common)
	var sp := size_px * 0.05
	var w := text_width(display_font(), word, size_px, sp) + size_px * 1.7
	var h := size_px * 1.15 + size_px * 0.5
	var x := at.x if left else at.x - w / 2.0
	# skewX(-7deg) about its middle: the whole ribbon leans, its word too.
	var k := tan(deg_to_rad(-7.0))
	var cy := at.y + h / 2.0
	var xf := base_xf
	set_xf(base_xf * Transform2D(Vector2(1.0, 0.0), Vector2(k, 1.0), Vector2(-k * cy, 0.0)))
	var box := Rect2(x, at.y, w, h)
	var stripe := maxf(4.0, 0.34 * size_px)
	# The stripe in the ribbon's rounded left end (overflow hidden on the 5 px corners).
	round_rect(Rect2(box.position, Vector2(stripe + 6.0, h)), 5.0, Color(tag[0]))
	round_rect(box, 5.0, ink)
	round_rect(Rect2(box.position, Vector2(stripe + 6.0, h)), 5.0, Color(tag[0]))
	ci.draw_rect(Rect2(box.position + Vector2(stripe, 0.0), Vector2(8.0, h)), ink)
	text(display_font(), word, Rect2(x + size_px * 0.95, at.y, w - size_px * 1.7 + 2.0, h), size_px, Color(tag[1]), HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, INK, sp)
	set_xf(xf)

## A rarity word's ribbon at `at` (its left end), see-through by `a`.
func tag_at(at: Vector2, word: String, rarity: String, size_px: float, a := 1.0) -> void:
	var tag: Array = TAG.get(rarity, TAG.common)
	var sp := size_px * 0.05
	var ww := text_width(display_font(), word, size_px, sp)
	var h := size_px * 1.65
	var k := tan(deg_to_rad(-7.0))
	var cy := at.y + h / 2.0
	var xf := base_xf
	base_xf = base_xf * Transform2D(Vector2(1.0, 0.0), Vector2(k, 1.0), Vector2(-k * cy, 0.0))
	set_xf(base_xf)
	var stripe := maxf(4.0, 0.34 * size_px)
	round_rect(Rect2(at, Vector2(ww + size_px * 1.7, h)), 5.0, Color(DARK, a))
	round_rect(Rect2(at, Vector2(stripe + 6.0, h)), 5.0, Color(Color(tag[0]), a))
	ci.draw_rect(Rect2(at + Vector2(stripe, 0.0), Vector2(8.0, h)), Color(DARK, a))
	text(display_font(), word, Rect2(at.x + size_px * 0.95, at.y, ww + 2.0, h), size_px, Color(Color(tag[1]), a), HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, INK, sp)
	base_xf = xf
	set_xf(xf)

## A bundle part's picture in its small square (bundlePartPicture): the portrait, the hero's own pose for
## their emote, the effect's square picture.
func bundle_part_art(hero: String, part: Dictionary) -> Texture2D:
	var id := str(part.id)
	var path := ""
	match str(part.type):
		"character":
			return _art_of("character", id)
		"emote":
			path = "res://ui/emotes/%s/%s.png" % [hero, id]
		_:
			path = "res://ui/effects/square/%s.webp" % id
			if not ResourceLoader.exists(path):
				path = "res://ui/effects/%s.webp" % id
	if not _art.has(path) and ResourceLoader.exists(path):
		_art[path] = load(path)
	return _art.get(path)

## The bundle's part rows and "+" for its act (shop.css parts--cycle): standing, all shown; dancing,
## the effect and "+" fade (180 ms) and the emote glides 27 px down (280 ms after 60); back to
## standing, the emote comes back up (220 ms after 80), the effect fades in, "+" returns (200 ms
## after 110). The effect playing: the emote drops out (140 ms), the effect comes down into the middle
## (220 ms after 90), and from there glides back to its place (280 ms). Per row: Vector2(y shift, opacity); last, the "+": Vector2(scale, opacity).
func _part_moves(n: int) -> Array:
	var t := (_shop_time - _bundle_act_at) * 1000.0
	var out: Array = []
	var glide := func(ms: float, delay: float, a: float, b: float, x1: float, y1: float, x2: float, y2: float) -> float:
		return lerpf(a, b, bezier(clampf((t - delay) / ms, 0.0, 1.0), x1, y1, x2, y2))
	var fade := func(ms: float, delay: float, a: float, b: float) -> float:
		return lerpf(a, b, clampf((t - delay) / ms, 0.0, 1.0))
	var dancing := _bundle_act == "dance" and n >= 2
	if n >= 2 and (_bundle_act == "effect" or (_bundle_act == "stand" and _bundle_was == "effect")):
		var on := _bundle_act == "effect"
		for i in n:
			if i == 0:
				out.append(Vector2(glide.call(140.0, 0.0, 27.0, 20.0, 0.42, 0.0, 1.0, 1.0), fade.call(140.0, 0.0, 1.0, 0.0)) if on else Vector2(glide.call(220.0, 80.0, -7.0, 0.0, 0.2, 0.85, 0.3, 1.0), fade.call(220.0, 80.0, 0.0, 1.0)))
			else:
				out.append(Vector2(glide.call(220.0, 90.0, -20.0, -27.0, 0.2, 0.85, 0.3, 1.0), fade.call(220.0, 90.0, 0.0, 1.0)) if on else Vector2(glide.call(280.0, 0.0, -27.0, 0.0, 0.22, 0.85, 0.32, 1.0), 1.0))
		out.append(Vector2(0.6, 0.0) if on else Vector2(lerpf(0.6, 1.0, clampf((t - 110.0) / 200.0, 0.0, 1.0)), fade.call(200.0, 110.0, 0.0, 1.0)))
		return out
	for i in n:
		if i == 0:
			out.append(Vector2(glide.call(280.0, 60.0, 0.0, 27.0, 0.22, 0.85, 0.32, 1.0), 1.0) if dancing else Vector2(glide.call(220.0, 80.0, 27.0, 0.0, 0.2, 0.85, 0.3, 1.0) if _bundle_act_at > 0.0 else 0.0, 1.0))
		else:
			out.append(Vector2(0.0, fade.call(180.0, 0.0, 1.0, 0.0)) if dancing else Vector2(0.0, fade.call(280.0, 0.0, 0.0, 1.0) if _bundle_act_at > 0.0 else 1.0))
	out.append(Vector2(lerpf(1.0, 0.6, clampf(t / 180.0, 0.0, 1.0)), fade.call(180.0, 0.0, 1.0, 0.0)) if dancing else Vector2(lerpf(0.6, 1.0, clampf((t - 110.0) / 200.0, 0.0, 1.0)) if _bundle_act_at > 0.0 else 1.0, fade.call(200.0, 110.0, 0.0, 1.0) if _bundle_act_at > 0.0 else 1.0))
	return out

## NEW (shop-card__new): the red corner tag, its foot cut back 7 px.
func _new_flag(at: Vector2) -> void:
	var w := 10.0 + text_width(display_font(), Words.t("NEW"), 12.0) + 13.0
	ci.draw_colored_polygon(PackedVector2Array([at, at + Vector2(w, 0.0), at + Vector2(w - 7.0, 20.0), at + Vector2(0.0, 20.0)]), RED)
	text(display_font(), Words.t("NEW"), Rect2(at.x + 10.0, at.y, w - 23.0, 20.0), 12.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)

## The weekly bundle (shop.ts bundleCard): the band (name, rarity), the hero on the stage, what
## comes with them beside (their rank line, the signature emote, "+", the effect), NEW, the saving's
## red strip and the money price with the separate value struck out.
func _bundle_card(r: Rect2, d: Dictionary) -> void:
	var o := r.position
	var shade := Color((STAGE.get(str(d.rarity), STAGE.common) as Array)[2])
	text(display_font(), str(d.title), Rect2(o.x + 9.0, o.y + 1.8, 320.0, 30.4), 16.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	var word := Words.upper(str(d.rarityLabel))
	var rw := text_width(display_font(), word, 11.0, 0.55) + 11.0 * 1.7
	_ribbon(Vector2(o.x + r.size.x - 11.0 - rw, o.y + 7.9), word, str(d.rarity), 11.0, Color("053c84"), true)
	if not _live_now:
		_contain(_art_of("character", str(d.hero)), Rect2(o + Vector2(4.0, 58.0), Vector2(230.0, 155.0)))
	if bool(d.get("wearsRank", false)):
		# shop-bundle__wears: your rank's board (20 px) and the words, 10.5 px with a ring and a lip.
		var mine := sim.local_rank()
		RankEmblem.draw(self, mine.emblem, o + Vector2(236.4, 69.0), 20.0)
		text(_rounded, Words.upper(str(mine.words)), Rect2(o + Vector2(244.8, 61.5), Vector2(176.0, 14.0)), 10.5, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 1.0, 1.0, shade, 0.315)
	var parts: Array = d.get("parts", [])
	var moves := _part_moves(parts.size())
	for i in parts.size():
		var p: Dictionary = parts[i]
		var mv: Vector2 = moves[i]
		# (A row's fade, 180-280 ms, is a cut at its middle here.)
		if mv.y < 0.5:
			continue
		var xf_rows := base_xf
		set_xf(base_xf * Transform2D(0.0, Vector2(0.0, mv.x)))
		# At rest (both shown, "+" between): the first row 87 down, the second 146 (the cycle of
		# the card's 3D shows them one at a time; not ported with it yet).
		var top := o.y + (87.0 if i == 0 else 146.0)
		var icon := Rect2(o.x + 232.0, top + 3.0, 42.0, 42.0)
		round_rect(Rect2(icon.position + Vector2(0.0, 2.5), icon.size), 8.0, shade)
		round_rect(icon, 8.0, DARK)
		var pic: Texture2D = null
		if str(p.type) == "emote":
			# The hero's own pose for their signature emote (bundlePartPicture).
			var path := "res://ui/emotes/%s/%s.png" % [str(d.hero), str(p.id)]
			pic = _art.get(path)
			if pic == null and ResourceLoader.exists(path):
				pic = load(path)
				_art[path] = pic
			_contain(pic, icon.grow(-4.5))
		elif str(p.type) == "elimination-effect":
			var path := "res://ui/effects/square/%s.webp" % str(p.id)
			if not ResourceLoader.exists(path):
				path = "res://ui/effects/%s.webp" % str(p.id)
			pic = _art.get(path)
			if pic == null and ResourceLoader.exists(path):
				pic = load(path)
				_art[path] = pic
			if pic != null:
				rounded_pic(pic, icon.grow(-2.0), 6.0)
		if bool(p.get("owned", false)):
			# shop-bundle__got: a green check on the picture's corner.
			var gc := Vector2(o.x + 232.0 + 30.0 + 8.5, top + 8.5)
			ci.draw_circle(gc, 8.5, DARK, true, -1.0, true)
			ci.draw_circle(gc, 6.5, Color("5cc55a"), true, -1.0, true)
			ci.draw_polyline(PackedVector2Array([gc + Vector2(-3.0, 0.3), gc + Vector2(-0.8, 2.6), gc + Vector2(3.2, -2.6)]), Color.WHITE, 1.7, true)
		_ribbon(Vector2(o.x + 280.9, top + 3.2), Words.upper(str(p.kind)), str(p.rarity), 10.72, DARK, true)
		text(display_font(), str(p.name), Rect2(o.x + 282.0 - 2.0, top + 23.9, 150.0, 20.9), 17.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 1.4, 0.0, shade)
		set_xf(xf_rows)
	var plus: Vector2 = moves[parts.size()] if moves.size() > parts.size() else Vector2(1.0, 0.0)
	if parts.size() > 1 and plus.y > 0.0:
		# "+" (22 px, outlined in the shade), shrinking to .6 as it goes.
		var xf_plus := base_xf
		var pc := Vector2(o.x + 324.0, o.y + 139.0)
		set_xf(base_xf * Transform2D(0.0, Vector2(plus.x, plus.x), 0.0, pc) * Transform2D(0.0, -pc))
		text(display_font(), "+", Rect2(o.x + 310.0, o.y + 128.0, 28.0, 22.0), 22.0, Color(1, 1, 1, plus.y), HORIZONTAL_ALIGNMENT_CENTER, 1.0, 0.0, Color(shade, plus.y))
		set_xf(xf_plus)
	if bool(d.get("isNew", false)):
		_new_flag(o + Vector2(2.0, 32.0))
	if d.get("save") != null:
		ci.draw_rect(Rect2(o + Vector2(2.0, 201.0), Vector2(r.size.x - 4.0, 19.0)), RED)
		text(display_font(), Words.upper(str(d.save)), Rect2(o + Vector2(2.0, 201.0), Vector2(r.size.x - 4.0, 19.0)), 12.0, Color.WHITE)
	# The price (real money): "Separate value $12.99" struck in red, then "$9.99".
	var bar := Rect2(o + Vector2(2.0, 220.0), Vector2(r.size.x - 4.0, 40.0))
	var price := str(d.get("price", ""))
	if d.get("was") != null:
		var sep := str(d.separate)
		var was := str(d.was)
		var sw := text_width(_rounded, sep, 11.0)
		var ww := text_width(display_font(), was, 16.0)
		var pw := text_width(display_font(), price, 22.0)
		var total := sw + 6.0 + ww + 20.0 + pw
		var x := bar.get_center().x - total / 2.0
		var dim := Color(1, 1, 1, 0.8)
		text(_rounded, sep, Rect2(x, bar.position.y + 14.5, sw + 2.0, 11.0), 11.0, dim, HORIZONTAL_ALIGNMENT_LEFT)
		x += sw + 6.0
		text(display_font(), was, Rect2(x, bar.position.y + 12.0, ww + 2.0, 16.0), 16.0, dim, HORIZONTAL_ALIGNMENT_LEFT)
		ci.draw_rect(Rect2(x - 2.0, bar.position.y + 12.0 + 8.0 - 1.0, ww + 4.0, 2.0), RED)
		x += ww + 20.0
		text(display_font(), price, Rect2(x, bar.position.y + 9.0, pw + 2.0, 22.0), 22.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	elif d.get("price") != null:
		text(display_font(), price, bar, 22.0, Color.WHITE)

## A coin or gem pack (captured whole without its words): the amount beside the picture (20 px, a
## 2 px step of shade below), EXTRA on its red strip, the flag, the price.
func _pack(r: Rect2, d: Dictionary, kind: String) -> void:
	_sprite("%s-pack-%d" % ["coin" if kind == "coins" else "gem", int(d.index)], r)
	var amount := str(d.amount)
	var aw := text_width(display_font(), amount, 20.0)
	var start := 2.0 + (153.75 - (70.5 + 2.0 + aw)) / 2.0
	var bonus: Variant = d.get("bonus")
	var ay := 28.5 if bonus != null else 36.5
	var shade := Color("b4520c") if kind == "coins" else Color("1f8a2c")
	text(display_font(), amount, Rect2(r.position.x + start + 72.5, r.position.y + ay, aw + 2.0, 20.0), 20.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 0.0, 2.0, shade)
	if bonus != null:
		text(display_font(), Words.upper(str(bonus)), Rect2(r.position + Vector2(2.0, 72.0), Vector2(153.75, 19.0)), 12.0, Color.WHITE)
	if d.get("ribbon") != null:
		text(display_font(), Words.upper(str(d.ribbon)), Rect2(r.position + Vector2(r.size.x - 2.0 - 63.6, 2.0), Vector2(63.6, 18.0)), 11.0, DARK)
	var bar := Rect2(r.position + Vector2(2.0, 91.0), Vector2(153.75, 32.0))
	if kind == "coins":
		var price := _fmt(int(d.priceGems))
		var pw := text_width(display_font(), price, 19.0)
		var gw := 21.0 + 6.0 + pw
		text(display_font(), price, Rect2(bar.get_center().x - gw / 2.0 + 27.0, bar.position.y, pw + 2.0, bar.size.y), 19.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	else:
		text(_rounded, str(d.price), bar, 13.0, Color.WHITE)

func _draw_toast() -> void:
	ci = _top
	var age := Time.get_ticks_msec() / 1000.0 - float(_toast.at)
	if age > 3.2 or str(_toast.text) == "":
		return
	# Shown for 2.8 s (opacity .2 s, in from 24 px lower at .9 scale on the shop's spring).
	var a := clampf(age / 0.2, 0.0, 1.0) if age < 2.8 else clampf(1.0 - (age - 2.8) / 0.2, 0.0, 1.0)
	var k := ease_out(clampf(age / 0.4, 0.0, 1.0)) if age < 2.8 else 1.0
	var w := text_width(_rounded, str(_toast.text), 13.0) + 32.0
	var box := Rect2(size.x / 2.0 - w / 2.0, size.y - maxf(16.0, safe_bottom) - 37.0, w, 37.0)
	var c := box.get_center() + Vector2(0.0, 24.0 * (1.0 - k))
	var s := 0.9 + 0.1 * k
	set_xf(Transform2D(0.0, Vector2(s, s), 0.0, c) * Transform2D(0.0, -box.get_center()))
	round_rect(Rect2(box.position + Vector2(0.0, 6.0), box.size), 18.5, Color(8.0 / 255.0, 52.0 / 255.0, 96.0 / 255.0, 0.12 * a))
	round_rect(box, 18.5, Color(1, 1, 1, a))
	var ink := TOAST_ERROR if str(_toast.tone) == "error" else TOAST_INK
	text(_rounded, str(_toast.text), box, 13.0, Color(ink, a))
	set_xf(Transform2D.IDENTITY)

func say(s: String, tone := "info") -> void:
	_toast = {"text": s, "tone": tone, "at": Time.get_ticks_msec() / 1000.0}
	_top.queue_redraw()

static func _fmt(n: int) -> String:
	return Words.grouped(n)

# --- Tabs and scrolling ---------------------------------------------------------------------------

## goTo / showPage: Today is the start; Coins and Gems centre their tray. The tapped tab stays lit
## for the whole slide.
func go_to(id: String, smooth := true) -> void:
	var left := 0.0
	if id != "featured":
		for s in sections:
			if s.id == id:
				var r: Rect2 = s.rect
				left = r.position.x + r.size.x / 2.0 - _view_w() / 2.0
	left = clampf(left, 0.0, max_scroll)
	_velocity = 0.0
	if smooth and absf(scroll_x - left) > 2.0:
		var ms := minf(SLIDE_MAX_MS, SLIDE_MS + absf(left - scroll_x) / maxf(1.0, size.x) * SLIDE_MS_PER_SCREEN)
		_slide = {"from": scroll_x, "to": left, "t0": Time.get_ticks_msec() - 1000.0 / 60.0, "ms": ms}
	else:
		_slide = {}
		scroll_x = left
		_scrolled()
	current = id
	if not _slide.is_empty() or id == "coins" or id == "gems":
		_pop_only(id, left, not _slide.is_empty())
	queue_redraw()

## syncTabs: the section reaching the middle of the screen is the one shown; at the far end, Gems.
func _sync_tabs() -> void:
	var middle := scroll_x + _view_w() / 2.0
	var now := "featured"
	for id in ["featured", "coins", "gems"]:
		for s in sections:
			if s.id == id and (s.rect as Rect2).position.x <= middle:
				now = id
	if scroll_x >= max_scroll - 4.0:
		now = "gems"
	if now != current:
		current = now
		queue_redraw()

# --- Input ----------------------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if reveal.is_open:
		reveal.input(event)
		accept_event()
		return
	if offer.is_open:
		offer.input(event)
		accept_event()
		return
	if bundle_reveal.is_open:
		bundle_reveal.input(event)
		accept_event()
		return
	if bundle.is_open:
		bundle.input(event)
		accept_event()
		return
	if sheet.is_open:
		sheet.input(event)
		accept_event()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var p: Vector2 = event.position
		if event.pressed:
			_down_at = p
			_down_scroll = scroll_x
			_pressing = true
			_dragging = false
			_velocity = 0.0
			_last_move = Time.get_ticks_msec() / 1000.0
			if p.y > STRIP_Y:
				_slide = {}
				_press_card(p)
		else:
			_pressing = false
			_release_card()
			if not _dragging:
				_tap_at(p)
			_dragging = false
		accept_event()
	elif event is InputEventMouseMotion and _pressing and _down_at.y > STRIP_Y:
		var p: Vector2 = event.position
		if not _dragging and absf(p.x - _down_at.x) > 8.0:
			_dragging = true
			# (The strip takes the finger: pointercancel.)
			_release_card()
		if _dragging:
			var now := Time.get_ticks_msec() / 1000.0
			var before := scroll_x
			scroll_x = clampf(_down_scroll - (p.x - _down_at.x) / zoom, 0.0, max_scroll)
			var dt := maxf(1.0 / 240.0, now - _last_move)
			_velocity = lerpf(_velocity, (scroll_x - before) / dt, 0.5)
			_last_move = now
			_scrolled()
		accept_event()
	elif event is InputEventPanGesture:
		scroll_x = clampf(scroll_x + (event as InputEventPanGesture).delta.x * 12.0, 0.0, max_scroll)
		_slide = {}
		_scrolled()
		accept_event()

## What is under `p` (CSS px): "back", "tab:<id>", "plus:coins|gems", "card:<index>", or "".
func hit(p: Vector2) -> String:
	if Rect2(_left_x() + 13.15, 12.0, 49.7, 36.0).grow(4.0).has_point(p):
		return "back"
	for chip in _chips:
		if (chip.rect as Rect2).has_point(p):
			return "tab:" + str(chip.id)
	if Rect2(_right_x() + 667.3, 15.0, 28.0, 30.0).has_point(p):
		return "plus:coins"
	if Rect2(_right_x() + 797.0, 15.0, 28.0, 30.0).has_point(p):
		return "plus:gems"
	if p.y > STRIP_Y:
		var q := _to_strip(p)
		for s in sections:
			if _restore_rect(s).grow(6.0).has_point(q):
				return "restore"
		for i in cards.size():
			var r: Rect2 = cards[i].rect
			if r.has_point(q):
				# A bundle's price bar (its foot) buys; the rest of the card opens the full screen.
				if str(cards[i].kind) == "bundle" and q.y >= r.end.y - 42.0 and bool(cards[i].data.get("canPayMoney", false)):
					return "bundle-price:%d" % i
				return "card:%d" % i
	return ""

func _tap_at(p: Vector2) -> void:
	tap(hit(p))

## A tap on `what` (as hit names it): the tabs and wallets move the strip; the back closes; a card
## does what live does as far as it is ported.
func tap(what: String) -> void:
	if what == "":
		return
	if what == "back":
		sound.emit("back")
		closed.emit()
	elif what.begins_with("tab:"):
		sound.emit("tab")
		go_to(what.substr(4))
	elif what.begins_with("plus:"):
		sound.emit("tap")
		go_to(what.substr(5))
	elif what == "restore":
		sound.emit("tap")
		restore_purchases()
	elif what.begins_with("bundle-price:"):
		sound.emit("tap")
		bundle_button(cards[int(what.substr(13))].data)
	elif what.begins_with("card:"):
		var c: Dictionary = cards[int(what.substr(5))]
		var d: Dictionary = c.data
		sound.emit("tap")
		match str(c.kind):
			"gems":
				# packCard: with the App Store's price, one tap buys (its own sheet confirms it); else the toast.
				var r: Dictionary = sim.shop_buy({"save": save, "kind": "gems", "id": str(d.productId), "online": sim.account_online()})
				if r.get("store", false):
					_store_buy(str(r.productId), "gems", d)
				else:
					say(str(r.get("say", "")), str(r.get("tone", "info")))
			"coins":
				offer.open(_sheet_layer, d)
				_rest_stages()
			"bundle":
				# Only the price pays; the rest of the card opens the full screen.
				open_bundle(d)
			_:
				open_sheet(str(d.id))

# --- The item preview -----------------------------------------------------------------------------

## openItem (an Inventory link, "Get in shop"): the shop at that item, its preview open over it. The
## bundle: its full screen.
func open_item(kind: String, id: String) -> void:
	if kind == "bundle":
		go_to("featured", false)
		var b: Variant = model.get("bundle")
		if b is Dictionary and str(b.id) == id:
			open_bundle(b)
		return
	open_sheet(id)
	printerr("[shop] open item %s %s: %s" % [kind, id, "preview" if sheet.is_open else "not in today's shop"])

## askToBuy: the preview of today's item `id`; the cards' stages rest meanwhile (turntables.pause).
## (A stopped viewport doesn't keep its picture here: each card shows a copy of its last frame
## meanwhile, and its stage stops drawing.)
func open_sheet(id: String) -> void:
	sheet.open(_sheet_layer, id)
	if not sheet.is_open:
		return
	_rest_stages()

## previewBundle: this week's bundle on the whole screen; the cards' stages rest under it.
func open_bundle(d: Dictionary) -> void:
	bundle.open(_sheet_layer, d)
	if bundle.is_open:
		_rest_stages()

## The bundle's price (buyWithMoney): the App Store on the iPhone; elsewhere the toast live shows.
func bundle_button(d: Dictionary) -> void:
	var r: Dictionary = sim.shop_buy({"save": save, "kind": "bundle", "id": str(d.id), "online": sim.account_online()})
	if r.get("store", false):
		_store_buy(str(r.productId), "bundle", d)
	else:
		say(str(r.get("say", "")), str(r.get("tone", "info")))

## The App Store purchase being made ({productId, kind, pack?}); empty when none (iap.ts).
var _store_buying := {}

## buyPack / buyWithMoney: Apple's sheet, then the server credits it; the gem count waits for the gems to fly in.
func _store_buy(product_id: String, kind: String, d: Dictionary) -> void:
	if not _store_buying.is_empty() or not _buying.is_empty():
		return
	_store_buying = {"productId": product_id, "kind": kind, "pack": d}
	if kind == "gems":
		_held = "gems"
		_shown["gems"] = int(model.get("wallet", {}).get("gems", 0))
	sim.iap_do({"op": "buy", "productId": product_id, "kind": kind})

## What iap.ts answers (accountTake().iap, through app.gd), with the save as it is now.
func iap_reply(reply: Dictionary, p_save: Dictionary) -> void:
	match str(reply.get("op", "")):
		"prices":
			# The App Store's prices came: the packs and the bundle show them.
			_redraw_shop()
		"restore":
			_restoring = 0.0
			_strip.queue_redraw()
			if str(reply.get("say", "")) != "":
				say(str(reply.say), str(reply.get("tone", "info")))
		"buy":
			if _store_buying.is_empty() or str(reply.get("productId", "")) != str(_store_buying.productId):
				return
			var kind := str(_store_buying.kind)
			var d: Dictionary = _store_buying.pack
			_store_buying = {}
			if str(reply.get("outcome", "")) == "credited":
				update_save(p_save)
				if kind == "gems":
					# gameController onBuyGems: the gems' jingle; payOut from the pack's tile.
					sound.emit("purchase-gems")
					_pay_out(int(d.get("gems", 0)), _gem_pack_stage(str(d.productId)), "gems")
				else:
					# Bought: its moment (the hero bursts in and dances), never a silent close.
					bundle.close()
					bundle_reveal.open(_reveal_layer, "bundle")
					if bundle_reveal.is_open:
						_rest_stages()
				return
			_release_wallet()
			if str(reply.get("say", "")) != "":
				say(str(reply.say), str(reply.get("tone", "info")))

## "Equip all" (showBundleReveal): its three parts on at once, one sound, the toast.
func bundle_equip(d: Dictionary) -> void:
	var parts: Array = d.parts
	var done := str(d.done)
	bundle_reveal.close()
	sound.emit("equip")
	for part in parts:
		equip.emit((part as Dictionary).merged({"kind": str(part.type)}))
	say(done)

## turntables.pause: each card on screen keeps a copy of its last frame, its stage stops drawing.
func _rest_stages() -> void:
	if _covered:
		return   # (one over the other: the copies stand)
	# (Opened straight at an item, "Get in shop": a stage that has never drawn has no picture to copy.)
	for st in _stages:
		if st.stage != null and not bool(st.off) and Engine.get_process_frames() - int(st.built) < 2:
			_cover_soon = true
			return
	_cover_soon = false
	_covered = true
	for st in _stages:
		if st.stage == null or bool(st.off):
			continue
		var stage: ShopStage = st.stage
		var rect: TextureRect = st.rect
		# (One drawing just off the screen needs no copy: reading a picture back from the GPU is slow.)
		if rect.visible and _shown_part(cards[int(st.card)]) > 0.0 and rect.texture is ViewportTexture:
			var img := rect.texture.get_image()
			if img != null:
				rect.texture = ImageTexture.create_from_image(img)
			var dance: TextureRect = st.dance_rect
			if dance.visible and dance.texture is ViewportTexture:
				var over := (dance.texture as ViewportTexture).get_image()
				if over != null:
					dance.texture = ImageTexture.create_from_image(over)
		stage.rest(true)

## (The next _sync_stages shows each its own picture again, unless something else covers them by then.)
func sheet_closed() -> void:
	_cover_soon = false
	if not _covered:
		return
	_covered = false
	for st in _stages:
		if st.stage != null and not bool(st.off):
			(st.stage as ShopStage).rest(false)
	_match_if_changed()

## The purchase the server is answering ({offerId, id}); empty when none.
var _buying := {}

## The server's answer to a purchase (account.ts accountBuyOffer, through app.gd), with the save
## as it is now (the wallet and inventory came back with it). Done: the sound
## (gameController onBuyOffer), the preview goes without its exit, the cards and wallets re-read.
## Refused: the deny sound, the button as it was, a shake and the words (shop.ts run).
func buy_reply(reply: Dictionary, p_save: Dictionary) -> void:
	if _buying.is_empty() or str(reply.get("offerId", "")) != str(_buying.offerId):
		return
	var _bought_id := str(_buying.id)
	var pack: Variant = _buying.get("pack")
	_buying = {}
	if pack != null:
		# A coin pack: the coins fly in from its tile (payOut); refused, the wallet as it was.
		if reply.get("ok", false):
			sound.emit(str(reply.get("sound", "purchase")))
			update_save(p_save)
			_pay_out(int(pack.coins), _pack_stage(str(pack.offerId)))
		else:
			sound.emit("deny")
			_release_wallet()
			say(str(reply.get("say", "")), "error")
		return
	if reply.get("ok", false):
		sound.emit(str(reply.get("sound", "purchase")))
		sheet.buying = -1.0
		sheet.close_now()
		update_save(p_save)
		# Straight into the reveal (the cards' stages rest under it).
		reveal.open(_reveal_layer, str(_bought_id))
		if reveal.is_open:
			_rest_stages()
	else:
		sound.emit("deny")
		sheet.refused()
		say(str(reply.get("say", "")), "error")

## The offer card's button (previewCoinPack): short of gems, the words, the card goes and the strip
## goes to the gem packs; otherwise (online) the card goes, the coin count holds and the server buys.
func offer_button() -> void:
	sound.emit("tap")
	var pack: Dictionary = offer.pack
	if offer.state == "short":
		say(offer.short_say, "error")
		offer.close()
		go_to("gems")
		_hint_pack("gems", offer.short)
		return
	if not _buying.is_empty():
		return
	if not sim.account_online():
		say(str(sim.shop_buy({"save": save, "kind": "coins", "id": str(pack.offerId), "online": false}).get("say", "")), "error")
		return
	offer.close()
	_held = "coins"
	_shown["coins"] = int(model.get("wallet", {}).get("coins", 0))
	_buying = {"offerId": str(pack.offerId), "id": "", "pack": pack}
	sim.account_buy_offer(str(pack.offerId))

## The number a wallet shows: held or counting while coins fly, else the save's.
func wallet_shown(kind: String) -> int:
	if _shown.has(kind):
		return int(_shown[kind])
	return int(model.get("wallet", {}).get(kind, 0))

## Dev (--pay-out): `amount` coins fly in from coin pack `index`'s tile as if just bought (the pill
## counts up from the wallet less them).
func dev_pay_out(amount: int, index: int) -> void:
	_held = "coins"
	_shown["coins"] = maxi(0, int(model.get("wallet", {}).get("coins", 0)) - amount)
	for c in cards:
		if str(c.kind) == "coins" and int(c.data.index) == index:
			_pay_out(amount, _pack_stage(str(c.data.offerId)))

## The bought gem pack's tile, on screen (packStage); the middle of the screen otherwise.
func _gem_pack_stage(product_id: String) -> Rect2:
	for c in cards:
		if str(c.kind) == "gems" and str(c.data.productId) == product_id:
			var r: Rect2 = c.rect
			return _from_strip(Rect2(r.position + Vector2(2.0, 2.0), Vector2(153.75, 89.0)))
	return Rect2(size * Vector2(0.5, 0.56), Vector2.ZERO)

## packStage: the bought pack's tile (its window), on screen; its middle is where the coins burst out.
func _pack_stage(offer_id: String) -> Rect2:
	for c in cards:
		if str(c.kind) == "coins" and str(c.data.offerId) == offer_id:
			var r: Rect2 = c.rect
			return _from_strip(Rect2(r.position + Vector2(2.0, 2.0), Vector2(153.75, 89.0)))
	return Rect2(size * Vector2(0.5, 0.56), Vector2.ZERO)

## payOut / flyRewards: flyerCount(amount) tokens (3-10) burst out of `from` in a ring, then sweep
## into the coin pill's icon (800 ms each, 85 ms apart; cubic-bezier(.5,0,.6,1) on each stretch:
## .3 -> 1.15 scale clear -> solid by 28%, .7 on arrival). Each bumps the pill; the first starts the count.
func _pay_out(amount: int, from: Rect2, kind := "coins") -> void:
	var count := clampi(roundi(sqrt(maxf(0.0, amount)) * 0.8), 3, 10)
	sound.emit("reward")
	var start := from.get_center()
	var end := Rect2(_right_x() + (704.25 if kind == "gems" else 574.5), 14.0, 123.75, 32.0).position + Vector2(4.0 + 12.0, 16.0)
	_fly_kind = kind
	var rng := RandomNumberGenerator.new()
	rng.seed = amount
	var t0 := now()
	_flyers.clear()
	for i in count:
		var ang := float(i) / count * TAU + rng.randf() * 0.6
		var burst := 34.0 + rng.randf() * 30.0
		_flyers.append({"at": t0 + i * 0.085, "from": start, "burst": start + Vector2(cos(ang) * burst, sin(ang) * burst * 0.7), "to": end, "landed": false, "i": i, "n": count})

func _process_payout() -> void:
	var t := now()
	if not _flyers.is_empty():
		var left := false
		for f in _flyers:
			if f.landed:
				continue
			if t - float(f.at) >= 0.8:
				f.landed = true
				_bump_at = t
				_bumping = true
				if int(f.i) == 0:
					_release_wallet(true)
			else:
				left = true
		if not left:
			_flyers.clear()
		_fly.queue_redraw()
		queue_redraw()
	if not _count.is_empty():
		# AnimatedCounter: eased out (cubic) over clamp(8 ms a coin, 600, 1000) ms; a tick (chest
		# "coin", with how far it has climbed) at most every 55 ms as the number changes, "coins-done"
		# on the last.
		var p := clampf((t - float(_count.at)) / float(_count.ms), 0.0, 1.0)
		var from := int(_count.from)
		var to := int(_count.to)
		var v := roundi(from + (to - from) * (1.0 - pow(1.0 - p, 3.0)))
		var changed := v != int(_shown.get(_count.kind, from))
		_shown[_count.kind] = v
		var last := v == to
		if last or (changed and t - float(_count.tick) >= 0.055):
			_count.tick = t
			sound_amount.emit("chest:" + ("coins-done" if last else "coin"), float(v - from) / maxf(1.0, to - from))
		if last:
			_shown.erase(_count.kind)
			_count = {}
		queue_redraw()
	elif _bumping:
		# Redrawn until a frame past its end, so it never rests mid-bump.
		_bumping = t - _bump_at < 0.22
		queue_redraw()

## releaseWallet: the held wallet shows what the save holds (counting up when `count`).
func _release_wallet(count := false) -> void:
	if _held == "":
		return
	var kind := _held
	_held = ""
	var to := int(model.get("wallet", {}).get(kind, 0))
	var from := int(_shown.get(kind, to))
	if count and to > from:
		_count = {"kind": kind, "from": from, "to": to, "at": now(), "ms": clampf((to - from) * 8.0, 600.0, 1000.0) / 1000.0, "tick": -10.0}
	else:
		_shown.erase(kind)
	queue_redraw()

## The tokens flying: "coins" or "gems".
var _fly_kind := "coins"

func _draw_flyers() -> void:
	var tex: Texture2D = _tex.get("gem-token" if _fly_kind == "gems" else "coin-token")
	var t := now()
	for f in _flyers:
		var u := (t - float(f.at)) / 0.8
		if u < 0.0 or f.landed:
			continue
		var pos: Vector2
		var k: float
		var a := 1.0
		if u < 0.28:
			var e := bezier(u / 0.28, 0.5, 0.0, 0.6, 1.0)
			pos = (f.from as Vector2).lerp(f.burst, e)
			k = lerpf(0.3, 1.15, e)
			a = e
		else:
			var e := bezier((u - 0.28) / 0.72, 0.5, 0.0, 0.6, 1.0)
			pos = (f.burst as Vector2).lerp(f.to, e)
			k = lerpf(1.15, 0.7, e)
		var sz := 30.0 * k
		_fly.draw_texture_rect(tex, Rect2(pos - Vector2(sz, sz) / 2.0, Vector2(sz, sz)), false, Color(1, 1, 1, a))

## closeReveal: the cards' stages turn again.
func reveal_closed() -> void:
	if not sheet.is_open:
		sheet_closed()

## The reveal's button (shop.ts equip): put on as the preview's Equip does, the reveal goes, the toast.
func reveal_equip(id: String) -> void:
	var d2: Dictionary = sim.shop_sheet({"save": save, "id": id})
	reveal.close()
	if d2.is_empty() or str(d2.get("state", "")) not in ["equip", "owned"]:
		return
	sound.emit("equip")
	equip.emit(d2)
	say(str(d2.get("done", "")))

## The save changed under the open shop (a purchase, a sync): cards, wallets and the tabs re-read
## where they are (same rotation: same cards, so the strip stays put).
func update_save(p_save: Dictionary) -> void:
	save = p_save
	var m: Dictionary = sim.shop_view({"save": save, "seen": seen})
	if m.is_empty():
		return
	model["wallet"] = m.get("wallet", model.get("wallet"))
	var fresh: Array = []
	if m.get("bundle") is Dictionary:
		fresh.append(m.bundle)
	if m.get("featured") is Dictionary:
		fresh.append(m.featured)
	for sec in m.get("sections", []):
		fresh.append_array(sec.items)
	fresh.append_array(m.get("coins", []))
	fresh.append_array(m.get("gems", []))
	if fresh.size() != cards.size():
		return
	for i in cards.size():
		cards[i].data = fresh[i]
	model["bundle"] = m.get("bundle")
	model["featured"] = m.get("featured")
	model["sections"] = m.get("sections", [])
	_strip.queue_redraw()
	_redraw_cards()
	queue_redraw()

## The preview's button (askToBuy): short, the toast and the packs that cover it; enough, the
## purchase (the server's: offline here, "Connect to the internet to buy."); owned, put it on.
func sheet_button(d: Dictionary) -> void:
	match str(d.state):
		"short":
			sound.emit("tap")
			var r: Dictionary = sim.shop_buy({"save": save, "kind": "item", "id": str(d.id), "online": false})
			say(str(r.get("say", "")), "error")
			sheet.close()
			go_to(str(r.get("page", "gems")))
			_hint_pack(str(r.get("page", "gems")), int(r.get("short", 0)))
		"buy":
			sound.emit("tap")
			var r: Dictionary = sim.shop_buy({"save": save, "kind": "item", "id": str(d.id), "online": sim.account_online()})
			if r.get("server", false):
				# buyFromSheet: held down while the server answers (buy_reply).
				sheet.buying = now()
				_buying = {"offerId": str(r.offerId), "id": str(d.id)}
				sim.account_buy_offer(str(r.offerId))
				return
			if r.get("owned", false):
				sheet.close()
			say(str(r.get("say", "")), str(r.get("tone", "error")))
		"equip":
			sound.emit("equip")
			equip.emit(d)
			sheet.close()
			say(str(d.get("done", "")))
