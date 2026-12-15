# The battle pass (ui/screens/battlePass.ts BattlePassScreen, styles/battle-pass.css), opened from the
# lobby's BATTLE PASS map. What it shows and says comes from live's own rules (tools/sim/pass.ts
# passView: the season from the server, each reward's state, the offer, the showcase's button, the
# XP bar, the challenges); this file lays it out with the stylesheet's own numbers and draws it.
#   Rewards: on the left the Premium offer (until a reward is picked) or the showcase (the picked
#   reward in 3D, turned by a drag, with its button); on the right the track: premium cards over the
#   XP road with a medallion per tier, free cards under it, scrolled to the player's tier; under it
#   the tier, its XP and Buy tiers.
#   Challenges: today's dailies (one free swap a day) and the weeks'.
# The track's cards are a small pool moved along with the scroll (fifty tiers, at most eight columns
# on screen); each has a shader box (gradient, rays), a clipped picture and, in one layer over them
# all, its outline, lock and claim tag.
# An elimination effect plays on its card, small and silent, while it is in view (_film).
class_name PassScreen
extends UiScreen

signal closed
## The live UI sound a tap makes ("tap", "tab", "back").
signal sound(name: String)
## A sound with how strong it is ("chest:coin" as the wallet climbs).
signal sound_amount(name: String, amount: float)
## A server call (account_season): {op, track?, tier?, count?, id?}.
signal season_asked(op: Dictionary)
## The showcase's Equip / Play as / Add to menu: {kind, id, weapon?, favorites?, done}.
signal equip(item: Dictionary)
## A wallet's + ("coins" / "gems"): the shop's page.
signal currency(kind: String)
## A challenge was tapped: back to the lobby with its mode (and character).
signal play_challenge(mode: String, character: String)
## Not ported yet (what).
signal tapped(what: String)

const DIR := "res://ui/pass/"
const SEEN := "user://pass-dailies.json"
const DARK := Color("02265a")
const RED := Color("ec3a2c")
const GOLD_PALE := Color("ffe0c2")
const ORANGE_TOP := Color("ff9d4a")
const ORANGE := Color("f4701d")
const GREEN_TOP := Color("b8f25a")
const GREEN := Color("5cc416")
const GREEN_EDGE := Color("1d4a05")
const BLUE := Color("2c87e8")
const BLUE_EDGE := Color("0b2f5c")
const WALLET_INK := Color("363c40")
const TUBE := Color(8.0 / 255.0, 20.0 / 255.0, 40.0 / 255.0, 0.6)
const RARITY := {
	"common": Color("a9bdcc"),
	"uncommon": Color("6fd13a"),
	"rare": Color("3b93ff"),
	"epic": Color("a957ff"),
	"legendary": Color("ffc22e"),
}
## .bp-btn[data-tone]: face and edge.
const TONE := {
	"green": [Color("5cc416"), Color("1d4a05")],
	"blue": [Color("2c87e8"), Color("0b2f5c")],
	"grey": [Color("8d9aa3"), Color("2f383e")],
	"gold": [Color("ffcb2b"), Color("9c6200")],
}
const MODE_COLOR := {"royale": Color("ff5b3a"), "soccer": Color("35c03e"), "zombies": Color("a957ff"), "any": Color("2f85fd")}
## --rays per rarity (how strong the light behind a card's picture is), --rattle (how it shakes).
const RAYS := {"common": 0.45, "uncommon": 0.7, "rare": 0.7, "epic": 0.85, "legendary": 1.0}
const RATTLE := {"common": 0.65, "uncommon": 0.85, "rare": 0.85, "epic": 1.0, "legendary": 1.25}
const STARS := {"common": 1, "uncommon": 2, "rare": 2, "epic": 3, "legendary": 4}
## characterStage.mount views (battlePass.ts mountReward).
const VIEWS := {
	"character": {"yaw": 0.36, "zoom": 0.95, "focus_y": 1.12, "lift_y": 0.04},
	"emote": {"yaw": 0.3, "zoom": 0.95, "focus_y": 1.12, "lift_y": 0.04},
	"parachute": {"yaw": 0.9, "zoom": 0.7, "focus_y": 1.15, "lift_y": 0.0},
	"effect": {"yaw": 0.3, "zoom": 1.25, "focus_y": 1.25, "lift_y": 0.05},
}
const GAP := 12.0
const ROAD_H := 34.0

var sim: SimBridge
## GameSave's shape (app.gd _shop_save): {inventory, loadout, profile, characterId}.
var save := {}
var can_use := true
var model := {}
var tab := "rewards"
## {tier, track}, {} none.
var picked := {}
var offer_open := true
var week := 0
var scroll_x := 0.0
var max_scroll := 0.0
## A server call is on its way (is-busy: the buttons wait).
var busy := false
var load_error := ""

var _tex := {}
var _grads := {}
var _art := {}
var _rounded: Font
var _bg: ColorRect
var _bg_mat: ShaderMaterial
var _quest_bg: Control
var _left_box: ColorRect
var _left_mat: ShaderMaterial
var _preview: CharacterPreview
var _pic: TextureRect
var _left_over: Control
var _track: Control
var _road: Control
var _card_layer: Control
var _track_over: Control
var _quests: Control
var _top: Control
## The track's cards: {box, mat, clip, sil, art, col, track, data}.
var _pool: Array = []
var _t := 0.0
## Where things are (CSS px), from layout().
var _r := {}
## The Challenges tab's scrolling boxes: {name: {layer, box, rows, scroll, max, hits}}, names daily,
## weekly (both up and down) and weeks (sideways, where the chips don't fit beside the note).
var _lists := {}
var _week_shown := 0
var _scroll_pending := true
var _press := ""
var _down_at := Vector2.ZERO
var _down_scroll := 0.0
var _dragging := false
var _drag_what := ""
var _velocity := 0.0
var _list_velocity := 0.0
var _list_moving := "weekly"
## The hits of the list being drawn.
var _hits: Array = []
var _last := Vector2.ZERO
var _last_t := 0.0
var _show_key := ""
var _toast := {"text": "", "at": -100.0}
var _fill := -1.0
var _tick := 0.0
var _offer_at := 0.0
## A claimed chest or crate opening, and the new-item screen.
var reveal: PassReveal
var item: PassItem
## The popups: Buy tiers, Premium, a chest's or crate's odds.
var sheet: PassSheet
var sheet_layer: Control
var _cover: Control
var _fly: Control
## What was tapped to claim: {tier, track}; the card that just opened and when.
var _claiming := {}
var _fresh := {"tier": -1, "track": "", "at": -10.0}
## The wallet held while a claim's coins are on their way: what each pill shows, its count, its bump.
var _held := false
var _shown := {}
var _counts := {}
var _flyers: Array = []
var _bumps := {}
var _warm_at := INF

func _ready() -> void:
	_rounded = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	for n in ["coin-chest", "coin-chest-open", "gem-chest", "gem-chest-open", "weapon-crate", "weapon-crate-open", "supply-drop", "supply-drop-open"]:
		_tex[n] = load(DIR + n + ".webp")
	for f in ["parachute-tile", "premium-crown"]:
		_tex[f] = load(DIR + f + ".svg")
	_tex["wallet-coins"] = load("res://ui/shop/wallet-coins.png")
	_tex["wallet-gems"] = load("res://ui/shop/wallet-gems.png")
	_tex["coin"] = load("res://ui/inventory/coin-token.svg")
	_tex["gem"] = load("res://ui/inventory/gem-token.svg")
	_bg = ColorRect.new()
	_bg_mat = ShaderMaterial.new()
	_bg_mat.shader = preload("res://shaders/pass_bg.gdshader")
	_bg.material = _bg_mat
	_ignore(_bg)
	add_child(_bg)
	_quest_bg = _layer(_draw_quest_bg, self)
	_quest_bg.visible = false
	_left_box = ColorRect.new()
	_left_mat = ShaderMaterial.new()
	_left_mat.shader = preload("res://shaders/pass_panel.gdshader")
	_left_box.material = _left_mat
	_ignore(_left_box)
	add_child(_left_box)
	_preview = CharacterPreview.new()
	_preview.sim = sim
	_preview.size = Vector2i(4, 4)
	_preview.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_preview)
	_pic = TextureRect.new()
	_pic.texture = _preview.get_texture()
	_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pic.stretch_mode = TextureRect.STRETCH_SCALE
	_ignore(_pic)
	var composite := ShaderMaterial.new()
	composite.shader = preload("res://shaders/preview_composite.gdshader")
	_pic.material = composite
	_pic.visible = false
	add_child(_pic)
	_preview.shown = _pic
	_left_over = _layer(_draw_left, self)
	_track = Control.new()
	_track.clip_contents = true
	_ignore(_track)
	add_child(_track)
	_road = _layer(_draw_road, _track)
	_card_layer = Control.new()
	_ignore(_card_layer)
	_track.add_child(_card_layer)
	_track_over = _layer(_draw_track_over, _track)
	_quests = _layer(_draw_quests, self)
	for id in ["daily", "weekly", "weeks"]:
		var l := _layer(_draw_list.bind(id), _quests)
		l.clip_contents = true
		_lists[id] = {"layer": l, "box": Rect2(), "rows": [], "scroll": 0.0, "max": 0.0, "hits": []}
	_top = _layer(_draw_top, self)
	sheet_layer = Control.new()
	_ignore(sheet_layer)
	add_child(sheet_layer)
	_cover = Control.new()
	_ignore(_cover)
	add_child(_cover)
	_fly = _layer(_draw_flyers, self)
	reveal = PassReveal.new(self)
	item = PassItem.new(self)
	sheet = PassSheet.new(self)
	super._ready()

func _exit_tree() -> void:
	reveal.close()
	reveal.release()
	sim.chest_release()

func _ignore(c: Control) -> void:
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE

func _layer(draw_with: Callable, parent: Node) -> Control:
	var c := Control.new()
	_ignore(c)
	c.draw.connect(draw_with)
	parent.add_child(c)
	return c

# --- State ----------------------------------------------------------------------------------------

## BattlePassScreen.open: every visit starts on the Rewards tab, the offer, the player's tier.
func open(p_save: Dictionary) -> void:
	save = p_save
	tab = "rewards"
	picked = {}
	offer_open = true
	_offer_at = _t
	_scroll_pending = true
	# The 3D opening is made ready once the page is up, not under its entrance (live: afterEnter).
	_warm_at = _t + 0.5
	refresh()
	if can_use:
		season_asked.emit({"op": "load"})

## The wallet or inventory changed (a sync, an equip).
func update_save(p_save: Dictionary) -> void:
	save = p_save
	refresh()

## account_take().season: the answer to a season call. `granted` is what a claim delivered.
func season_reply(reply: Dictionary) -> void:
	busy = false
	if str(reply.get("op", "")) == "claim":
		var pick := _claiming
		_claiming = {}
		if bool(reply.get("ok", false)) and not pick.is_empty():
			load_error = ""
			celebrate(reply.get("granted", []), pick)
			return
		_release_wallet(true)
	if bool(reply.get("ok", false)):
		load_error = ""
	else:
		var words := str(reply.get("say", ""))
		if str(reply.get("op", "")) == "load" and str(model.get("state", "")) != "season":
			load_error = words
		else:
			say(words)
		if bool(reply.get("refresh", false)):
			season_asked.emit({"op": "load"})
	refresh()

## buyPassWithMoney: the App Store's sheet, then the server unlocks Premium (iap.ts); the answer in iap_reply.
func buy_premium() -> void:
	if busy:
		return
	busy = true
	sim.iap_do({"op": "pass"})

## What iap.ts answers about the pass (accountTake().iap, through app.gd): bought, the season again
## (its premium track opens; "Premium unlocked!"); else live's words.
func iap_reply(reply: Dictionary) -> void:
	if str(reply.get("op", "")) != "pass":
		return
	busy = false
	if str(reply.get("say", "")) != "":
		say(str(reply.say))
	if str(reply.get("outcome", "")) == "credited":
		season_asked.emit({"op": "load"})
		busy = true
	refresh()

## claimReward: the card presses in, the wallet holds until what is claimed lands in it.
func claim(pick: Dictionary) -> void:
	if busy:
		return
	_claiming = pick
	picked = pick
	hold_wallet()
	ask({"op": "claim", "track": "bonus" if int(pick.tier) == 0 else str(pick.track), "tier": int(pick.tier)})
	_place_cards()
	_redraw_all()

## celebrate: the claimed card pops; a chest or crate opens over the pass, cosmetics take the whole
## screen one by one; an already owned one says so and its coins fly from the card.
func celebrate(granted: Array, pick: Dictionary) -> void:
	picked = pick
	offer_open = false
	var r := sim.pass_celebrate({"save": save, "granted": granted, "pick": pick})
	if r.is_empty():
		refresh()
		_release_wallet(true)
		return
	_fresh = {"tier": int(pick.tier), "track": str(pick.track), "at": _t}
	item.queue = r.items
	_covered_next = not item.queue.is_empty()
	refresh()
	if r.has("say"):
		say(str(r.say))
	for f in r.fly:
		_to_wallet(str(f.currency), int(f.amount), _card_on_screen(pick))
	if r.get("chest") is Dictionary:
		reveal.open(_cover, r.chest, false)
	elif r.get("crate") is Dictionary:
		reveal.open(_cover, r.crate, true)
	elif not item.queue.is_empty():
		_next_item()
	_covered_next = false
	if not bool(r.landing):
		_release_wallet(true)

## The item screen is about to cover the showcase: its 3D isn't put up for nothing.
var _covered_next := false

func _card_on_screen(pick: Dictionary) -> Rect2:
	var cols := _columns()
	for i in cols.size():
		if int(cols[i].tier) == int(pick.tier):
			var r := _card_rect(i, str(pick.track))
			return Rect2(r.position + _track.position, r.size)
	return Rect2(size * Vector2(0.5, 0.56), Vector2.ZERO)

## A tap on an opened chest or on everything a crate held: its coins and gems fly to the wallet, then
## any skin it finished is shown.
func reveal_collected(r: PassReveal) -> void:
	var d := r.d
	if not r.crate:
		var from := r.prize_rect()
		r.close()
		_to_wallet(str(d.currency), int(d.amount), from)
		return
	r.close()
	var middle := Rect2(size * Vector2(0.5, 0.56), Vector2.ZERO)
	if int(d.coins) > 0:
		_to_wallet("coins", int(d.coins), middle)
	if int(d.gems) > 0:
		_to_wallet("gems", int(d.gems), middle)
	if int(d.coins) <= 0 and int(d.gems) <= 0:
		_release_wallet(true)
	item.queue.append_array(d.built)
	if not item.queue.is_empty():
		_next_item()
	else:
		_sync_left()
	_redraw_all()

func _next_item() -> void:
	_rest_preview()
	_show_key = ""
	item.next(_cover)
	layout()

## The new-item screen closed: the next one, or the showcase takes its 3D back.
func item_closed() -> void:
	if not item.queue.is_empty():
		_next_item()
		return
	refresh()

func deep() -> Color:
	return Color(str((model.get("theme", {}) as Dictionary).get("deep", "#0f3f73")))

func now() -> float:
	return _t

# --- The wallet -----------------------------------------------------------------------------------

const WALLET := {"coins": "softCurrency", "gems": "premiumCurrency"}

func _balance(kind: String) -> int:
	return int((save.get("profile", {}) as Dictionary).get(WALLET[kind], 0))

## The number a pill shows: held, or counting up to the save's.
func wallet_shown(kind: String) -> int:
	return int(_shown.get(kind, _balance(kind)))

func hold_wallet() -> void:
	_held = true
	for kind in WALLET:
		_shown[kind] = wallet_shown(kind)
	_counts.clear()

## releaseWallet: the pills show what the save holds, counting up to it.
func _release_wallet(count := false) -> void:
	if not _held:
		return
	_held = false
	for kind in WALLET:
		var to := _balance(kind)
		var from := int(_shown.get(kind, to))
		if count and to > from:
			_counts[kind] = {"from": from, "to": to, "at": _t, "s": clampf((to - from) * 8.0, 600.0, 1000.0) / 1000.0, "tick": -10.0}
		else:
			_shown.erase(kind)
	_top.queue_redraw()

## collect / flyRewards: 3 to 10 tokens burst out of `from` in a ring, then sweep into the pill; the
## first to land starts the count.
func _to_wallet(kind: String, amount: int, from: Rect2) -> void:
	if not _r.has("wallet-" + kind):
		# A wallet pill hidden on a small phone can't catch tokens: say it instead.
		_toast = {"text": "+%s %s" % [ShopScreen._fmt(amount), Words.t("Coins") if kind == "coins" else Words.t("Gems")], "at": _t}
		_release_wallet(true)
		return
	var count := clampi(roundi(sqrt(maxf(0.0, amount)) * 0.8), 3, 10)
	sound.emit("reward")
	var start := from.get_center()
	var end := (_r["wallet-" + kind] as Rect2).get_center()
	for i in count:
		var ang := float(i) / count * TAU + randf() * 0.6
		var burst := 34.0 + randf() * 30.0
		_flyers.append({"kind": kind, "at": _t + i * 0.085, "from": start, "burst": start + Vector2(cos(ang) * burst, sin(ang) * burst * 0.7), "to": end, "i": i})

func _process_wallet() -> void:
	if not _flyers.is_empty():
		var left: Array = []
		for f in _flyers:
			if _t - float(f.at) < 0.8:
				left.append(f)
				continue
			_bumps[f.kind] = _t
			if int(f.i) == 0:
				_release_wallet(true)
		_flyers = left
		_fly.queue_redraw()
		_top.queue_redraw()
	for kind in _counts.keys():
		# AnimatedCounter: eased out (cubic); a tick at most every 55 ms, "coins-done" on the last.
		var c: Dictionary = _counts[kind]
		var p := clampf((_t - float(c.at)) / float(c.s), 0.0, 1.0)
		var v := roundi(int(c.from) + (int(c.to) - int(c.from)) * (1.0 - pow(1.0 - p, 3.0)))
		var changed := v != int(_shown.get(kind, c.from))
		_shown[kind] = v
		var last := v == int(c.to)
		if last or (changed and _t - float(c.tick) >= 0.055):
			c.tick = _t
			sound_amount.emit("chest:" + ("coins-done" if last else "coin"), float(v - int(c.from)) / maxf(1.0, int(c.to) - int(c.from)))
		if last:
			_shown.erase(kind)
			_counts.erase(kind)
		_top.queue_redraw()
	for kind in _bumps.keys():
		if _t - float(_bumps[kind]) > 0.3:
			_bumps.erase(kind)
		_top.queue_redraw()

func _draw_flyers() -> void:
	for f in _flyers:
		var u := (_t - float(f.at)) / 0.8
		if u < 0.0:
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
		var side := 30.0 * k
		_fly.draw_texture_rect(_tex["coin" if f.kind == "coins" else "gem"], Rect2(pos - Vector2(side, side) / 2.0, Vector2(side, side)), false, Color(1, 1, 1, a))

## reward-bump: each landing knocks the pill down and it springs back, 220 ms.
func _bump(kind: String, r: Rect2) -> Transform2D:
	var p := (_t - float(_bumps.get(kind, -10.0))) / 0.22
	if p < 0.0 or p >= 1.0:
		return Transform2D.IDENTITY
	var keys := [[0.0, 0.0, 1.0, 1.0], [0.3, 5.0, 1.05, 0.92], [0.65, -2.0, 0.99, 1.03], [1.0, 0.0, 1.0, 1.0]]
	for i in 3:
		if p <= float(keys[i + 1][0]):
			var u := ease_out((p - float(keys[i][0])) / (float(keys[i + 1][0]) - float(keys[i][0])))
			return _about(r.get_center(), Transform2D(0.0, Vector2(lerpf(keys[i][2], keys[i + 1][2], u), lerpf(keys[i][3], keys[i + 1][3], u)), 0.0, Vector2(0, lerpf(keys[i][1], keys[i + 1][1], u))))
	return Transform2D.IDENTITY

func _seen_dailies() -> Variant:
	if not FileAccess.file_exists(SEEN):
		return null
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(SEEN))
	return v if v is String else null

## Works the screen out again from the season, the save and what is picked.
func refresh() -> void:
	model = sim.pass_view({"save": save, "picked": picked if not picked.is_empty() else null, "offerOpen": offer_open,
		"tab": tab, "week": week, "seenDailies": _seen_dailies(), "canUse": can_use, "error": load_error})
	if str(model.get("state", "")) == "season":
		if week == 0:
			week = int(model.weekly.week)
		if tab == "challenges":
			# markDailiesSeen: the tab's badge stays away until the next set.
			var f := FileAccess.open(SEEN, FileAccess.WRITE)
			if f:
				f.store_string(JSON.stringify(str(model.dailiesKey)))
				f.close()
		var th: Dictionary = model.theme
		for k in [["accent", "accent"], ["deep", "deep"]]:
			var c := Color(str(th[k[1]]))
			_bg_mat.set_shader_parameter(k[0], Vector3(c.r, c.g, c.b))
	layout()
	if _scroll_pending and str(model.get("state", "")) == "season":
		_scroll_pending = false
		_scroll_to_tier(int(model.tier))
	_place_cards()
	_sync_left()
	_redraw_all()

func _redraw_all() -> void:
	for c in [_quest_bg, _left_over, _road, _track_over, _quests, _top]:
		c.queue_redraw()
	for id in _lists:
		(_lists[id].layer as Control).queue_redraw()

func _accent() -> Color:
	return Color(str((model.get("theme", {}) as Dictionary).get("accent", "#2ec4b6")))

# --- Layout ---------------------------------------------------------------------------------------

## A small phone (battle-pass.css max-width 760px): tighter buttons, gems only, one column of weeklies.
func _small() -> bool:
	return size.x <= 760.0

## Everything's place, from the stylesheet (grid-template, clamps) at this screen's size.
func layout() -> void:
	if _bg == null:
		return
	var w := size.x
	var h := size.y
	var vw := w / 100.0
	var left := maxf(14.0, safe_left)
	var right := w - maxf(14.0, safe_right)
	# Tablets (battle-pass.css min-height 600px): a taller header, more air, cards that keep a card's shape.
	var tall := h >= 600.0
	var head := 56.0 if tall else 46.0
	var hy := (head - 46.0) / 2.0
	var top := maxf(16.0 if tall else 8.0, safe_top)
	var bottom := h - maxf(18.0 if tall else 10.0, safe_bottom)
	_bg.size = size
	_bg_mat.set_shader_parameter("size", size)
	_bg_mat.set_shader_parameter("px", ui_scale)
	for c in [_quest_bg, _left_over, _quests, _top, _cover, _fly]:
		c.size = size
	_r = {"left": left, "right": right, "top": top, "bottom": bottom}
	_r["close"] = Rect2(left, top + hy + 2.0, 42.0, 42.0)
	# The tabs (16 px, 11 px each side, 2 px border, 6 apart; small: 15 px, 9 px).
	var small := _small()
	var gap := 6.0 if small else 10.0
	var x := left + 42.0 + gap
	var names: Array = model.get("tabs", [Words.t("Rewards"), Words.t("Challenges")])
	for i in 2:
		var tw := text_width(display_font(), str(names[i]), 15.0 if small else 16.0) + (22.0 if small else 26.0)
		_r["tab%d" % i] = Rect2(x, top + hy + 3.0, tw, 40.0)
		x += tw + 6.0
	var tabs_end := x - 6.0
	_r["wallet-gems"] = Rect2(right - 123.75, top + hy + 7.0, 123.75, 32.0)
	if not small:
		_r["wallet-coins"] = Rect2(right - 255.5, top + hy + 7.0, 123.75, 32.0)
	_r["title"] = Rect2(tabs_end + gap, top, right - (123.75 if small else 255.5) - 2.0 * gap - tabs_end, head)
	var under := head + (14.0 if tall else 8.0)
	var page := Rect2(left, top + under, right - left, bottom - top - under)
	_r["page"] = page
	var lw := clampf(25.0 * vw, 186.0, 280.0)
	_r["left-panel"] = Rect2(page.position, Vector2(lw, page.size.y))
	_r["show"] = Rect2(page.position, Vector2(lw, page.size.y - 52.0))
	_r["action"] = Rect2(page.position.x, page.end.y - 44.0, lw, 44.0)
	var mx := page.position.x + lw + GAP
	var mw := page.end.x - mx
	_r["track"] = Rect2(mx, page.position.y, mw, page.size.y - 54.0)
	var rail := clampf(3.8 * vw, 32.0, 44.0)
	_r["rail"] = rail
	var tr: Rect2 = _r.track
	if tall:
		var cw := clampf(13.0 * vw, 110.0, 170.0)
		_r["col"] = cw + 10.0
		_r["card_h"] = cw * 1.2
		_r["road_h"] = 44.0
		_r["card_y"] = 10.0 + (tr.size.y - 18.0 - cw * 2.4 - 44.0) / 2.0
	else:
		_r["col"] = clampf(10.6 * vw, 84.0, 132.0) + 10.0
		_r["card_h"] = (tr.size.y - 18.0 - ROAD_H) / 2.0
		_r["road_h"] = ROAD_H
		_r["card_y"] = 10.0
	_track.position = Vector2(mx + rail, tr.position.y)
	_track.size = Vector2(mw - rail, tr.size.y)
	for c in [_road, _card_layer, _track_over]:
		c.size = _track.size
	var tiers: Array = model.get("tiers", [])
	var bonus: bool = model.get("bonus") is Dictionary
	max_scroll = maxf(0.0, rail + (tiers.size() + (1 if bonus else 0)) * float(_r.col) + 6.0 - mw)
	scroll_x = clampf(scroll_x, 0.0, max_scroll)
	# The bar under the track: the level, then Buy tiers.
	var by := page.end.y - 46.0
	var buy_w := 0.0
	if bool(model.get("canBuyTiers", false)):
		var bpx := 13.0 if small else 17.0
		buy_w = text_width(display_font(), str(model.labels.buyTiers), bpx, 0.04 * bpx) + (22.0 if small else 32.0)
		_r["buy"] = Rect2(page.end.x - buy_w, by + 1.0, buy_w, 44.0)
		buy_w += 8.0
	else:
		_r.erase("buy")
	_r["medal"] = Rect2(mx, by, 46.0, 46.0)
	_r["tube"] = Rect2(mx + 36.0, by + 10.0, mw - buy_w - 36.0, 26.0)
	var season := str(model.get("state", "")) == "season"
	var rewards := season and tab == "rewards"
	var quests := season and tab == "challenges"
	# (A new item covers all of the page: it isn't drawn under it.)
	var covered := item != null and item.is_open
	_top.visible = not covered
	if covered:
		rewards = false
		quests = false
		item.layout()
	if reveal != null:
		reveal.layout()
	if sheet != null and sheet.is_open:
		sheet.layout()
	_bg.visible = not quests and not covered
	_quest_bg.visible = quests
	_quests.visible = quests
	if quests:
		_layout_quests()
	_track.visible = rewards
	_left_over.visible = rewards
	_left_box.visible = rewards
	_place_cards()
	_sync_left()

## scrollToTier: the tier a third of the way in, so the rewards after it show.
func _scroll_to_tier(tier: int) -> void:
	var at := float(_r.rail) + (tier - 1) * float(_r.col)
	scroll_x = clampf(at - (_r.track as Rect2).size.x * 0.3, 0.0, max_scroll)

## Column i's left edge in the track's own coordinates (its clip starts after the rail).
func _col_x(i: int) -> float:
	return i * float(_r.col) - scroll_x

func _columns() -> Array:
	var cols: Array = (model.get("tiers", []) as Array)
	if model.get("bonus") is Dictionary:
		cols = cols + [model.bonus]
	return cols

## A card's outer box in the track's coordinates (the bonus column starts 10 px in, not 5).
func _card_rect(i: int, track: String) -> Rect2:
	var pad := 10.0 if int((_columns()[i] as Dictionary).tier) == 0 else 5.0
	var ch: float = _r.card_h
	return Rect2(_col_x(i) + pad, float(_r.card_y) + (0.0 if track == "premium" else ch + float(_r.road_h)), float(_r.col) - pad - 5.0, ch)

func _place_cards() -> void:
	if _track == null or not _track.visible:
		return
	var cols := _columns()
	var first := maxi(0, floori(scroll_x / float(_r.col)))
	var last := mini(cols.size() - 1, floori((scroll_x + _track.size.x) / float(_r.col)))
	var need: Array = []
	for i in range(first, last + 1):
		for track in ["premium", "free"]:
			if (cols[i] as Dictionary).get(track) is Dictionary:
				need.append([i, track])
	while _pool.size() < need.size():
		_pool.append(_new_card())
	for n in _pool.size():
		var c: Dictionary = _pool[n]
		if n >= need.size():
			c.box.visible = false
			c.clip.visible = false
			c.col = -1
			continue
		var i: int = need[n][0]
		var track: String = need[n][1]
		var d: Dictionary = cols[i][track]
		c.col = i
		c.track = track
		c.data = d
		c.tier = int(cols[i].tier)
		c.k = int(cols[i].tier) % 6
		c.current = bool(cols[i].current)
		var r := _card_rect(i, track)
		if _press == "card:%d:%s" % [int(cols[i].tier), track] or (busy and _is_picked(int(cols[i].tier), track)):
			r.position.y += 2.0
		c.box.visible = true
		c.clip.visible = true
		c.box.position = r.position
		c.box.size = Vector2(r.size.x, r.size.y + 3.0)
		c.clip.position = r.position + Vector2(2, 2)
		c.clip.size = r.size - Vector2(4, 4)
		for a in [c.sil, c.art]:
			a.size = c.clip.size
		_card_paint(c.mat, str(d.tone), r.size, bool(d.shine), bool(d.claimed), bool(d.get("other", false)))
		c.sil.queue_redraw()
		c.art.queue_redraw()
	_road.queue_redraw()
	_track_over.queue_redraw()
	_film_cards()

## battlePass.ts filmEffect: an effect's card plays the showcase's own preview (160 x 192, stretched over
## the box). Live films each once and loops the film; here the effect itself plays on the one card in
## view. It starts once the track is still, and its banner stands in until it has drawn.
var _film: FxStage
var _film_rect: TextureRect
var _film_col := -1

func _film_cards() -> void:
	var card := {}
	if not _covered_now():
		for c in _pool:
			if c.col >= 0 and str((c.data as Dictionary).art.k) == "effect":
				card = c
				break
	if card.is_empty():
		if _film != null and _film.key != "":
			_film.clear()
		if _film_rect != null:
			_film_rect.visible = false
		_film_col = -1
		return
	if _film == null:
		_film = FxStage.new()
		_film.sim = sim
		_film.slot = 70
		_film.size = Vector2i(160, 192)
		add_child(_film)
		_film_rect = TextureRect.new()
		_film_rect.texture = _film.get_texture()
		_film_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_film_rect.show_behind_parent = true
		_ignore(_film_rect)
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/fx_stage.gdshader")
		_film_rect.material = mat
		(card.art as Control).add_child(_film_rect)
	if int(card.col) != _film_col:
		if _dragging or absf(_velocity) > 2.0:
			return
		_film_col = int(card.col)
		_film.show_effect("preview", str(card.data.art.id), str(save.get("characterId", "rex")), {"silent": true,
			"view": {"yaw": VIEWS.effect.yaw, "zoom": VIEWS.effect.zoom, "focusY": VIEWS.effect.focus_y, "liftY": VIEWS.effect.lift_y}})
	if _film_rect.get_parent() != card.art:
		_film_rect.reparent(card.art, false)
	_film_rect.position = Vector2.ZERO
	_film_rect.size = (card.art as Control).size
	if _film.frames > 2 and not _film_rect.visible:
		_film_rect.visible = true
		(card.art as Control).queue_redraw()

## Whether card `c`'s effect is playing (its banner isn't drawn then).
func _filmed(c: Dictionary) -> bool:
	return _film_rect != null and _film_rect.visible and int(c.col) == _film_col and str((c.data as Dictionary).art.k) == "effect"

func _covered_now() -> bool:
	return reveal.is_open or item.is_open or not _track.is_visible_in_tree()

## A reward card's box: its rarity's colour under a light (the .bp-card gradient), its rays.
func _card_paint(mat: ShaderMaterial, tone: String, card: Vector2, shine: bool, veil: bool, gray := false, art_extra := 0.0) -> void:
	var c: Color = RARITY.get(tone, RARITY.common)
	var inner := c.lerp(Color.WHITE, 0.55)
	var box := card - Vector2(4, 4)
	var at := Vector2(box.x * 0.5, box.y * 0.4)
	mat.set_shader_parameter("size", Vector2(card.x, card.y + 3.0))
	mat.set_shader_parameter("px", ui_scale)
	mat.set_shader_parameter("inner", Vector3(inner.r, inner.g, inner.b))
	mat.set_shader_parameter("outer", Vector3(c.r, c.g, c.b))
	mat.set_shader_parameter("center", at)
	mat.set_shader_parameter("reach", 0.7 * _far(at, box))
	var half := Vector2(box.x * 1.9, box.y * 1.8) / 2.0
	var far := half.length()
	mat.set_shader_parameter("rays", Color(1, 1, 1, 0.4 * float(RAYS.get(tone, 0.45)) if shine else 0.0))
	mat.set_shader_parameter("rays_center", Vector2(box.x * 0.5, box.y * 0.45))
	mat.set_shader_parameter("rays_width", deg_to_rad(10.0))
	mat.set_shader_parameter("rays_period", deg_to_rad(24.0))
	mat.set_shader_parameter("rays_mask", Vector2(0.12 * far, 0.48 * far))
	mat.set_shader_parameter("veil", 0.45 if veil else 0.0)
	mat.set_shader_parameter("gray", 0.45 if gray else 0.0)

static func _far(p: Vector2, box: Vector2) -> float:
	return Vector2(maxf(p.x, box.x - p.x), maxf(p.y, box.y - p.y)).length()

func _new_card() -> Dictionary:
	var box := ColorRect.new()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/pass_panel.gdshader")
	box.material = mat
	_ignore(box)
	_card_layer.add_child(box)
	var clip := Control.new()
	clip.clip_contents = true
	_ignore(clip)
	_card_layer.add_child(clip)
	var c := {"box": box, "mat": mat, "clip": clip, "col": -1, "track": "", "data": {}, "k": 0, "tier": 0, "current": false}
	var sil := Control.new()
	sil.material = ShaderMaterial.new()
	(sil.material as ShaderMaterial).shader = preload("res://shaders/silhouette.gdshader")
	_ignore(sil)
	sil.draw.connect(func() -> void: _draw_card_shape(c))
	clip.add_child(sil)
	var art := Control.new()
	_ignore(art)
	art.draw.connect(func() -> void: _draw_card_art(c))
	clip.add_child(art)
	c["sil"] = sil
	c["art"] = art
	return c

func _is_picked(tier: int, track: String) -> bool:
	return not picked.is_empty() and int(picked.tier) == tier and str(picked.track) == track

# --- The left side: the offer or the showcase -----------------------------------------------------

func _sync_left() -> void:
	if _left_box == null or not _left_box.visible:
		_rest_preview()
		return
	var offer: Variant = model.get("offer")
	var show: Variant = model.get("show")
	if offer is Dictionary:
		var r: Rect2 = _r["left-panel"]
		_left_box.position = r.position
		_left_box.size = r.size + Vector2(0, 3)
		var box := r.size - Vector2(4, 4)
		var at := Vector2(box.x * 0.5, box.y * 0.38)
		_left_mat.set_shader_parameter("size", r.size + Vector2(0, 3))
		_left_mat.set_shader_parameter("px", ui_scale)
		_left_mat.set_shader_parameter("radius", 16.0)
		_left_mat.set_shader_parameter("edge", Color("b8520a"))
		_paint_grad(_left_mat, Color("ffbf3a"), Color("f78a17"), at, 0.62 * _far(at, box))
		_left_mat.set_shader_parameter("rays", Color(1.0, 236.0 / 255.0, 170.0 / 255.0, 0.55))
		_left_mat.set_shader_parameter("rays_center", Vector2(box.x * 0.5, box.y * -0.4 + box.y * 1.8 * 0.4))
		_left_mat.set_shader_parameter("rays_from", deg_to_rad(4.0))
		_left_mat.set_shader_parameter("rays_width", deg_to_rad(9.0))
		_left_mat.set_shader_parameter("rays_period", deg_to_rad(24.0))
		_left_mat.set_shader_parameter("rays_mask", Vector2(30.0, 190.0))
		_rest_preview()
		_show_key = ""
		return
	if not (show is Dictionary):
		_left_box.visible = false
		_rest_preview()
		return
	var r: Rect2 = _r.show
	_left_box.position = r.position
	_left_box.size = r.size + Vector2(0, 3)
	var box := r.size - Vector2(4, 4)
	var at := Vector2(box.x * 0.5, box.y * 0.4)
	var c: Color = RARITY.get(str(show.tone), RARITY.common)
	_left_mat.set_shader_parameter("size", r.size + Vector2(0, 3))
	_left_mat.set_shader_parameter("px", ui_scale)
	_left_mat.set_shader_parameter("radius", 16.0)
	_left_mat.set_shader_parameter("edge", INK)
	_paint_grad(_left_mat, c.lerp(Color.WHITE, 0.6), c, at, 0.65 * _far(at, box))
	_left_mat.set_shader_parameter("rays", Color(1, 1, 1, 0.18))
	_left_mat.set_shader_parameter("rays_center", box * 0.5)
	_left_mat.set_shader_parameter("rays_from", 0.0)
	_left_mat.set_shader_parameter("rays_width", deg_to_rad(9.0))
	_left_mat.set_shader_parameter("rays_period", deg_to_rad(22.0))
	_left_mat.set_shader_parameter("rays_mask", Vector2(0.08, 0.46) * box.length())
	_mount(show)

func _paint_grad(mat: ShaderMaterial, inner: Color, outer: Color, at: Vector2, reach: float) -> void:
	mat.set_shader_parameter("inner", Vector3(inner.r, inner.g, inner.b))
	mat.set_shader_parameter("outer", Vector3(outer.r, outer.g, outer.b))
	mat.set_shader_parameter("center", at)
	mat.set_shader_parameter("reach", reach)

## mountReward: the picked cosmetic on the 3D stage; a chest keeps its picture.
func _mount(show: Dictionary) -> void:
	var r: Rect2 = _r.show
	_pic.position = r.position + Vector2(2, 2)
	_pic.size = r.size - Vector2(4, 4)
	var k := minf(ui_scale, 2.0)
	var want := Vector2i(maxi(4, roundi(_pic.size.x * k)), maxi(4, roundi(_pic.size.y * k)))
	if _preview.size != want:
		_preview.size = want
	var stage: Variant = show.get("stage")
	if not (stage is Dictionary) or _covered_next or item.is_open:
		_show_key = str(show.key)
		_rest_preview()
		return
	if _show_key == str(show.key) and _pic.visible:
		return
	_show_key = str(show.key)
	_pic.visible = true
	_preview.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_preview.process_mode = Node.PROCESS_MODE_INHERIT
	_preview.reset_turn()
	_preview.dance("")
	_preview.show_parachute("")
	_preview.show_weapon("", "")
	_preview.show_effect("")
	_preview.gun = ""
	var hero := str(save.get("characterId", "rex"))
	match str(stage.type):
		"character":
			_preview.view = VIEWS.character
			_preview.show_character(str(stage.id))
			_preview.react("delighted")
		"weapon-skin":
			var aspect := _pic.size.x / _pic.size.y
			_preview.view = {"yaw": PI / 2.0, "zoom": 0.72 * maxf(1.0, 0.85 / aspect), "focus_y": 1.15, "lift_y": 0.0}
			_preview.show_character(hero)
			_preview.show_weapon(str(stage.weapon), str(stage.id))
		"emote":
			_preview.view = VIEWS.emote
			_preview.show_character(hero)
			_preview.dance(str(stage.id) + "|loop")
		"parachute":
			_preview.view = VIEWS.parachute
			_preview.show_character(hero)
			_preview.show_parachute(str(stage.id))
		"elimination-effect":
			_preview.view = VIEWS.effect
			_preview.show_character(hero)
			_preview.gun = str((save.get("loadout", {}) as Dictionary).get("lobbyWeapon", "ranger"))
			_preview.show_effect(str(stage.id))

func _rest_preview() -> void:
	if _pic == null or not _pic.visible:
		return
	_pic.visible = false
	_preview.show_effect("")
	_preview.dance("")
	_preview.show_parachute("")
	_preview.show_weapon("", "")
	_preview.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_preview.process_mode = Node.PROCESS_MODE_DISABLED

# --- Frames ---------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	_t += delta
	_tick += delta
	if _t >= _warm_at:
		_warm_at = INF
		reveal.warm()
	_process_wallet()
	sheet.process()
	reveal.process(delta)
	_film_cards()
	if item.is_open:
		item.process(delta)
		return
	if reveal.is_open:
		return   # (syncCover: the pass's own motions rest under it.)
	if _tick >= 30.0:
		# tick: the countdowns every 30 s; past midnight UTC, today's dailies.
		_tick = 0.0
		refresh()
		if bool(model.get("stale", false)) and can_use:
			season_asked.emit({"op": "load"})
	if not _dragging and absf(_velocity) > 2.0:
		scroll_x = clampf(scroll_x + _velocity * delta, 0.0, max_scroll)
		_velocity *= pow(0.0025, delta)
		if scroll_x <= 0.0 or scroll_x >= max_scroll:
			_velocity = 0.0
		_place_cards()
	if not _dragging and absf(_list_velocity) > 2.0:
		var l: Dictionary = _lists[_list_moving]
		l.scroll = clampf(float(l.scroll) + _list_velocity * delta, 0.0, l.max)
		_list_velocity *= pow(0.0025, delta)
		if l.scroll <= 0.0 or l.scroll >= l.max:
			_list_velocity = 0.0
		(l.layer as Control).queue_redraw()
	if _bg.visible:
		_bg_mat.set_shader_parameter("waves", fmod(_t / 9.0 * 60.0, 60.0))
	if _left_box.visible:
		_left_mat.set_shader_parameter("turn", TAU * fmod(_t / (18.0 if model.get("offer") is Dictionary else 26.0), 1.0))
		var spot := _preview.shadow_ellipse() if _pic.visible else Rect2()
		if spot.size.x > 0.0:
			var k := minf(ui_scale, 2.0)
			_left_mat.set_shader_parameter("shadow_center", Vector2(2, 2) + spot.get_center() / k)
			_left_mat.set_shader_parameter("shadow_radii", spot.size / 2.0 / k)
		else:
			_left_mat.set_shader_parameter("shadow_center", Vector2(-1000, -1000))
	if _track.visible:
		for c in _pool:
			if c.col < 0:
				continue
			# Only a claimable or picked card and the current tier's keep moving (the rest hold still).
			var live: bool = _is_live(c)
			(c.mat as ShaderMaterial).set_shader_parameter("turn", TAU * fmod(_t / 14.0, 1.0) if live else 0.0)
			if live or str(c.data.art.k) == "skin":
				c.sil.queue_redraw()
				c.art.queue_redraw()
		_road.queue_redraw()
		_track_over.queue_redraw()
	if _left_over.visible:
		_left_over.queue_redraw()
	if _t - float(_toast.at) < 3.2 or str(model.get("state", "")) == "loading":
		_top.queue_redraw()
	if _fill >= 0.0 and absf(_fill - float(model.get("xpFill", 0.0))) > 0.0005:
		# .bp-level__fill: transform 500 ms ease-out.
		_fill = lerpf(_fill, float(model.xpFill), 1.0 - exp(-7.0 * delta))
		_left_over.queue_redraw()

func _is_live(c: Dictionary) -> bool:
	return bool(c.data.claimable) or bool(c.current) or _is_picked(int(c.tier), str(c.track))

# --- Art ------------------------------------------------------------------------------------------

func _picture(art: Dictionary) -> Texture2D:
	var id := str(art.id)
	match str(art.k):
		"chest":
			return _tex.get(id)
		"character":
			return _load("res://ui/inventory/portraits/%s.png" % id)
		"skin", "parts":
			return _load("res://ui/weapons/skins/%s.png" % id)
		"parachute":
			return _load("res://ui/parachutes/%s.png" % id)
		"effect":
			return _load("res://ui/effects/%s.webp" % id)
		"dance":
			return _load("res://ui/emotes/%s/%s.png" % [str(save.get("characterId", "rex")), id])
	return null

func _load(path: String) -> Texture2D:
	if not _art.has(path):
		_art[path] = load(path) if ResourceLoader.exists(path) else null
	return _art[path]

func _icon(name: String) -> Texture2D:
	return _load(DIR + "icon-%s.svg" % name)

static func _contained(tex: Texture2D, box: Rect2) -> Rect2:
	var s := tex.get_size()
	var sz := s * minf(box.size.x / s.x, box.size.y / s.y)
	return Rect2(box.get_center() - sz / 2.0, sz)

## The picture's box on a card whose art area (inside the border) is `area`, its transform at time
## `_t` (the idle and ready motions), and how it is fitted: {rect, xf, cover}.
func _placed(art: Dictionary, area: Vector2, tone: String, live: bool, ready: bool, k: int, pad_bottom := 16.0) -> Dictionary:
	var box := Rect2(6.0, 6.0, area.x - 12.0, area.y - 6.0 - pad_bottom)
	var tex := _picture(art)
	if tex == null:
		return {}
	var rect := box
	var xf := Transform2D.IDENTITY
	var cover := false
	match str(art.k):
		"chest":
			var part := 0.88
			if str(art.id).begins_with("weapon-crate"):
				part = 1.0
			elif str(art.id).begins_with("supply-drop"):
				part = 0.8
			var side := minf(box.size.x * part, box.size.y)
			rect = Rect2(box.get_center() - Vector2(side, side) / 2.0, Vector2(side, side))
			var origin := rect.position + Vector2(side * 0.5, side * 0.85)
			if ready:
				xf = _about(origin, _chest_ready(fmod(_t / 1.3, 1.0)))
			elif live:
				xf = _about(origin, _chest_idle(fposmod(_t + k * 0.6, 3.6) / 3.6, float(RATTLE.get(tone, 0.65))))
		"skin":
			# 128% of the box, turned 32 degrees, floating.
			var w := box.size.x * 1.28
			var h := w * tex.get_height() / float(tex.get_width())
			rect = Rect2(box.get_center() - Vector2(w, h) / 2.0, Vector2(w, h))
			var move := Transform2D.IDENTITY
			if ready:
				move = _hop(fmod(_t / 1.3, 1.0))
			else:
				var p := fposmod(_t + k * 0.5, 3.2) / 3.2
				var e := ease_in_out(1.0 - absf(2.0 * p - 1.0))
				move = Transform2D(deg_to_rad(lerpf(2.0, -3.0, e)), Vector2(0, lerpf(2.0, -4.0, e)))
			# (`rotate` is applied outside `transform`.)
			xf = _about(rect.get_center(), Transform2D(deg_to_rad(-32.0), Vector2.ZERO) * move)
		"effect":
			rect = Rect2(Vector2.ZERO, area)
			cover = true
		"dance":
			rect = _contained(tex, Rect2(box.get_center().x - box.size.x * 0.4, box.position.y, box.size.x * 0.8, box.size.y))
			if ready:
				xf = _about(rect.get_center(), _hop(fmod(_t / 1.3, 1.0)))
		_:
			rect = _contained(tex, box)
			if ready:
				xf = _about(rect.get_center(), _hop(fmod(_t / 1.3, 1.0)))
	return {"tex": tex, "rect": rect, "xf": xf, "cover": cover}

static func _about(at: Vector2, xf: Transform2D) -> Transform2D:
	return Transform2D(0.0, at) * xf * Transform2D(0.0, -at)

## bp-hop: up 6 px and 1.06 at 30%, back by 60%.
static func _hop(p: float) -> Transform2D:
	var e := 0.0
	if p < 0.3:
		e = ease_in_out(p / 0.3)
	elif p < 0.6:
		e = 1.0 - ease_in_out((p - 0.3) / 0.3)
	var s := 1.0 + 0.06 * e
	return Transform2D(0.0, Vector2(s, s), 0.0, Vector2(0, -6.0 * e))

## Keyframes {at, dy, degrees, sx, sy} eased between (CSS ease-in-out).
static func _keys(list: Array, p: float) -> Transform2D:
	for i in list.size() - 1:
		var a: Array = list[i]
		var b: Array = list[i + 1]
		if p <= float(b[0]):
			var e := ease_in_out((p - float(a[0])) / maxf(0.0001, float(b[0]) - float(a[0])))
			return Transform2D(0.0, Vector2(0, lerpf(a[1], b[1], e))) * Transform2D(deg_to_rad(lerpf(a[2], b[2], e)), Vector2(lerpf(a[3], b[3], e), lerpf(a[4], b[4], e)), 0.0, Vector2.ZERO)
	return Transform2D.IDENTITY

static func _chest_ready(p: float) -> Transform2D:
	return _keys([[0.0, 0.0, 0.0, 1.0, 1.0], [0.18, 0.0, 0.0, 1.1, 0.88], [0.36, -8.0, -7.0, 0.95, 1.07], [0.46, -8.0, 7.0, 1.0, 1.0],
		[0.56, -4.0, -5.0, 1.0, 1.0], [0.72, 0.0, 2.0, 1.07, 0.93], [0.86, 0.0, 0.0, 0.98, 1.02], [1.0, 0.0, 0.0, 1.0, 1.0]], p)

static func _chest_idle(p: float, r: float) -> Transform2D:
	if p <= 0.66:
		return Transform2D.IDENTITY
	return _keys([[0.66, 0.0, 0.0, 1.0, 1.0], [0.7, 0.0, 0.0, 1.08, 0.9], [0.75, -7.0 * r, -6.0 * r, 0.96, 1.06], [0.79, -7.0 * r, 7.0 * r, 1.0, 1.0],
		[0.83, -3.0 * r, -5.0 * r, 1.0, 1.0], [0.88, 0.0, 3.0 * r, 1.06, 0.94], [0.93, 0.0, -1.0 * r, 0.98, 1.02], [1.0, 0.0, 0.0, 1.0, 1.0]], p)

## Under the picture: its hard ink drop (filter: drop-shadow), and a dance's white figure.
func _draw_card_shape(c: Dictionary) -> void:
	if c.col < 0:
		return
	var sil: Control = c.sil
	var d: Dictionary = c.data
	var p := _placed(d.art, sil.size, str(d.tone), _is_live(c), bool(d.claimable), int(c.k))
	if p.is_empty():
		return
	_shape(sil, str(d.art.k), p)

func _shape(node: Control, k: String, p: Dictionary) -> void:
	if k == "skin" or k == "character" or k == "parts":
		# (The drop is below on the screen for a portrait; a turned gun's drop turns with it.)
		node.draw_set_transform_matrix((p.xf as Transform2D) * Transform2D(0.0, Vector2(0, 2)))
		node.draw_texture_rect(p.tex, p.rect, false, INK)
	elif k == "dance":
		for step in [[3.0, INK], [2.0, INK], [-1.0, INK], [0.0, Color.WHITE]]:
			node.draw_set_transform_matrix(Transform2D(0.0, Vector2(0, step[0])) * (p.xf as Transform2D))
			node.draw_texture_rect(p.tex, p.rect, false, step[1])
	node.draw_set_transform_matrix(Transform2D.IDENTITY)

func _draw_card_art(c: Dictionary) -> void:
	if c.col < 0:
		return
	var node: Control = c.art
	var d: Dictionary = c.data
	var live := _is_live(c)
	var p := _placed(d.art, node.size, str(d.tone), live, bool(d.claimable), int(c.k))
	ci = node
	set_xf(Transform2D.IDENTITY)
	var age := _t - float(_fresh.at)
	if age < 0.6 and int(c.tier) == int(_fresh.tier) and str(c.track) == str(_fresh.track) and not p.is_empty():
		# is-fresh: the opened card's flash (bp-flash 600 ms) and its picture popping (bp-open 520 ms).
		var fu := age / 0.6
		var fa := ease_out(fu / 0.3) if fu < 0.3 else 1.0 - ease_out((fu - 0.3) / 0.7)
		var fr := node.size.x * 0.45 * lerpf(0.4, 1.5, ease_out(fu))
		node.draw_texture_rect(_flash(), Rect2(node.size / 2.0 - Vector2(fr, fr), Vector2(fr, fr) * 2.0), false, Color(1, 1, 1, fa))
		var keys := [[0.0, 6.0, 0.72], [0.55, -6.0, 1.14], [1.0, 0.0, 1.0]]
		var ou := minf(1.0, age / 0.52)
		for i in 2:
			if ou <= float(keys[i + 1][0]):
				var e := bezier((ou - float(keys[i][0])) / (float(keys[i + 1][0]) - float(keys[i][0])), 0.2, 1.4, 0.4, 1.0)
				var k := lerpf(keys[i][2], keys[i + 1][2], e)
				p.xf = _about((p.rect as Rect2).get_center(), Transform2D(0.0, Vector2(k, k), 0.0, Vector2(0, k * lerpf(keys[i][1], keys[i + 1][1], e)))) * (p.xf as Transform2D)
				break
	if not p.is_empty() and str(d.art.k) != "dance" and not _filmed(c):
		_art_rect(node, p)
	elif str(d.art.k) == "unknown":
		_unknown(node.size, str(d.art.id))
	if not bool(d.claimed) and live:
		_glint(node, node.size, int(c.col))
	if bool(d.shine):
		_stars(node, node.size, str(d.tone), live)

## radial-gradient(circle, white 95%, clear 65%).
func _flash() -> Texture2D:
	if not _grads.has("flash"):
		var g := Gradient.new()
		g.colors = PackedColorArray([Color(1, 1, 1, 0.95), Color(1, 1, 1, 0)])
		g.offsets = PackedFloat32Array([0.0, 0.65 * sqrt(2.0)])
		var t := GradientTexture2D.new()
		t.gradient = g
		t.width = 64
		t.height = 64
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		_grads["flash"] = t
	return _grads["flash"]

func _art_rect(node: CanvasItem, p: Dictionary) -> void:
	node.draw_set_transform_matrix(p.xf)
	if bool(p.cover):
		# The card's own rounding (10 px inside its border) cuts the picture.
		_cover_round(node, p.tex, p.rect, 10.0)
	else:
		node.draw_texture_rect(p.tex, p.rect, false)
	node.draw_set_transform_matrix(Transform2D.IDENTITY)

## `tex` covering `r` (object-fit: cover), its corners rounded by `rad`.
func _cover_round(node: CanvasItem, tex: Texture2D, r: Rect2, rad: float) -> void:
	var k := maxf(r.size.x / tex.get_width(), r.size.y / tex.get_height())
	var src := Rect2((tex.get_size() - r.size / k) / 2.0, r.size / k)
	_textured(node, tex, r, src, rad)

## Part `src` (texture px) of `tex` in `r` with rounded corners.
func _textured(node: CanvasItem, tex: Texture2D, r: Rect2, src: Rect2, rad: float) -> void:
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	for c in [[r.position + Vector2(rad, rad), PI], [Vector2(r.end.x - rad, r.position.y + rad), -PI / 2.0], [r.end - Vector2(rad, rad), 0.0], [Vector2(r.position.x + rad, r.end.y - rad), PI / 2.0]]:
		for s in 9:
			var a: float = c[1] + PI / 2.0 * s / 8.0
			pts.append(c[0] + Vector2(cos(a), sin(a)) * rad)
	for p in pts:
		uvs.append((src.position + (p - r.position) / r.size * src.size) / tex.get_size())
	node.draw_colored_polygon(pts, Color.WHITE, uvs, tex)

func _unknown(area: Vector2, letter: String) -> void:
	var c := Vector2(area.x / 2.0, (area.y - 10.0) / 2.0)
	ci.draw_circle(c, 26.0, INK, true, -1.0, true)
	ci.draw_circle(c, 24.0, Color.WHITE, true, -1.0, true)
	text(display_font(), letter, Rect2(c - Vector2(24, 24), Vector2(48, 48)), 26.0, INK)

## bp-glint: a slanted band of light crossing the card every 4.2 s (from 70% of the time).
func _glint(node: CanvasItem, area: Vector2, col: int) -> void:
	var delay: float = [0.0, 0.7, 1.4][(col + 1) % 3]
	var p := fposmod(_t - delay, 4.2) / 4.2
	if _t < delay or p < 0.7:
		return
	var w := area.x * 0.4
	var e := ease_in_out((p - 0.7) / 0.3)
	var x := -0.6 * area.x + e * 4.2 * w
	var y0 := -0.2 * area.y
	var y1 := 1.2 * area.y
	var lean := tan(deg_to_rad(-20.0)) * (y1 - y0) / 2.0
	var clear := Color(1, 1, 1, 0)
	var light := Color(1, 1, 1, 0.55)
	for half in 2:
		var a := x + w * 0.5 * half
		var b := a + w * 0.5
		var ca := clear if half == 0 else light
		var cb := light if half == 0 else clear
		node.draw_polygon(PackedVector2Array([Vector2(a - lean, y0), Vector2(b - lean, y0), Vector2(b + lean, y1), Vector2(a + lean, y1)]),
			PackedColorArray([ca, cb, cb, ca]))

const STAR := [Vector2(0.0, -0.5), Vector2(0.11, -0.11), Vector2(0.5, 0.0), Vector2(0.11, 0.11), Vector2(0.0, 0.5), Vector2(-0.11, 0.11), Vector2(-0.5, 0.0), Vector2(-0.11, -0.11)]

func _star(node: CanvasItem, at: Vector2, side: float, scale_by: float, turn: float, color := Color.WHITE, drop := 1.5) -> void:
	if scale_by * side <= 0.5:
		return
	var pts := PackedVector2Array()
	for p in STAR:
		pts.append(at + (p as Vector2).rotated(turn) * side * scale_by)
	if drop > 0.0:
		var low := PackedVector2Array()
		for p in pts:
			low.append(p + Vector2(0, drop))
		_smooth(node, low, INK)
	_smooth(node, pts, color)

## A filled shape with soft edges (a polygon's own are hard).
func _smooth(node: CanvasItem, pts: PackedVector2Array, color: Color) -> void:
	node.draw_colored_polygon(pts, color)
	var ring := pts.duplicate()
	ring.append(pts[0])
	node.draw_polyline(ring, color, 0.3 / ui_scale, true)

## .bp-card__star: one to four by rarity; twinkling on a moving card, else still at .7.
func _stars(node: CanvasItem, area: Vector2, tone: String, live: bool) -> void:
	var list := [[Vector2(0.12 * area.x + 10.0, 0.08 * area.y + 10.0), 20.0, 0.0], [Vector2(0.92 * area.x - 7.5, 0.14 * area.y + 7.5), 15.0, 0.8],
		[Vector2(0.9 * area.x - 6.5, 0.7 * area.y - 6.5), 13.0, 1.5], [Vector2(0.07 * area.x + 8.0, 0.66 * area.y - 8.0), 16.0, 1.9]]
	for i in int(STARS.get(tone, 1)):
		var s: Array = list[i]
		var k := 0.7
		var turn := 0.0
		if live:
			# bp-twinkle: 0 -> 1.15 and 45 degrees at 25%, gone by 55%.
			var p := fposmod(_t + float(s[2]), 2.4) / 2.4
			var e := 0.0
			if p < 0.25:
				e = ease_in_out(p / 0.25)
			elif p < 0.55:
				e = 1.0 - ease_in_out((p - 0.25) / 0.3)
			k = 1.15 * e
			turn = deg_to_rad(45.0) * e
		_star(node, s[0], s[1], k, turn)

# --- Drawing pieces -------------------------------------------------------------------------------

## A vertical gradient from `top` to `bottom` (reached at `stop` of the height), as a small texture.
func _gradient(top: Color, bottom: Color, stop := 0.7) -> Texture2D:
	var key := "%s%s%.2f" % [top.to_html(), bottom.to_html(), stop]
	if not _grads.has(key):
		var g := Gradient.new()
		g.colors = PackedColorArray([top, bottom, bottom])
		g.offsets = PackedFloat32Array([0.0, stop, 1.0])
		var t := GradientTexture2D.new()
		t.gradient = g
		t.width = 4
		t.height = 64
		t.fill_from = Vector2(0, 0)
		t.fill_to = Vector2(0, 1)
		_grads[key] = t
	return _grads[key]

## A rounded box filled with a vertical gradient, edged (border inside `r`, as CSS).
func _grad_box(r: Rect2, radius: float, top: Color, bottom: Color, edge: Color, border := 2.0, stop := 0.7, corners := [true, true, true, true]) -> void:
	var inner := r.grow(-border * 0.5)
	var rad := maxf(0.0, radius - border * 0.5)
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var cs := [[inner.position + Vector2(rad, rad), PI], [Vector2(inner.end.x - rad, inner.position.y + rad), -PI / 2.0],
		[inner.end - Vector2(rad, rad), 0.0], [Vector2(inner.position.x + rad, inner.end.y - rad), PI / 2.0]]
	var flat := [inner.position, Vector2(inner.end.x, inner.position.y), inner.end, Vector2(inner.position.x, inner.end.y)]
	for i in 4:
		if corners[i] and rad > 0.0:
			for s in 9:
				var a: float = cs[i][1] + PI / 2.0 * s / 8.0
				pts.append(cs[i][0] + Vector2(cos(a), sin(a)) * rad)
		else:
			pts.append(flat[i])
	# (Where two corners meet, a circle's or a pill's end, their shared point once only.)
	var once := PackedVector2Array()
	for p in pts:
		if once.is_empty() or (once[once.size() - 1].distance_squared_to(p) > 0.0001 and once[0].distance_squared_to(p) > 0.0001):
			once.append(p)
	pts = once
	for p in pts:
		uvs.append(Vector2(0.5, (p.y - inner.position.y) / inner.size.y))
	ci.draw_colored_polygon(pts, Color.WHITE, uvs, _gradient(top, bottom, stop))
	_outline(r, radius, border, edge, corners)

static var _outlines := {}

## A rounded box's border alone (inside `r`), or filled with `fill`.
func _outline(r: Rect2, radius: float, width: float, color: Color, corners := [true, true, true, true], fill := Color(0, 0, 0, 0)) -> void:
	var key := "%.1f:%.1f:%s:%s:%s" % [radius, width, color.to_html(), str(corners), fill.to_html()]
	var sb: StyleBoxFlat = _outlines.get(key)
	if sb == null:
		sb = StyleBoxFlat.new()
		sb.bg_color = fill
		sb.draw_center = fill.a > 0.0
		sb.border_color = color
		sb.set_border_width_all(int(round(width)))
		sb.corner_radius_top_left = int(round(radius)) if corners[0] else 0
		sb.corner_radius_top_right = int(round(radius)) if corners[1] else 0
		sb.corner_radius_bottom_right = int(round(radius)) if corners[2] else 0
		sb.corner_radius_bottom_left = int(round(radius)) if corners[3] else 0
		sb.anti_aliasing_size = 0.5
		sb.corner_detail = 12
		_outlines[key] = sb
	ci.draw_style_box(sb, r)

## .bp-btn's words.
func button_px() -> float:
	return 15.0 if _small() else 17.0

## .bp-btn: a flat face, a 2 px edge, a 3 px drop; pressed it sinks 3 px (a 1 px drop).
func _button(r: Rect2, tone: String, label: String, font_px := 17.0, pressed := false, icon := "", scale_by := 1.0) -> void:
	var look: Array = TONE.get(tone, TONE.blue)
	var xf := base_xf
	if scale_by != 1.0:
		set_xf(xf * _about(r.get_center(), Transform2D(0.0, Vector2(scale_by, scale_by), 0.0, Vector2.ZERO)))
	var box := Rect2(r.position + Vector2(0, 3.0 if pressed else 0.0), r.size)
	var width := 3.0 if tone == "gold" else 2.0
	_outline(Rect2(box.position + Vector2(0, 1.0 if pressed else 3.0), box.size), 12.0, width, look[1], [true, true, true, true], look[1])
	_outline(box, 12.0, width, look[1], [true, true, true, true], look[0])
	var words := Rect2(box.position, box.size - Vector2(0, 4))
	var tw := text_width(display_font(), label, font_px, font_px * 0.04)
	var k := minf(1.0, (r.size.x - (20.0 if _small() else 28.0) - (26.0 if icon != "" else 0.0)) / maxf(1.0, tw))
	if icon != "":
		var total := 26.0 + tw * k
		var ix := words.get_center().x - total / 2.0
		_tinted(_icon(icon), Rect2(ix, words.get_center().y - 10.0 + 2.0, 20.0, 20.0), look[1])
		_tinted(_icon(icon), Rect2(ix, words.get_center().y - 10.0, 20.0, 20.0), Color.WHITE)
		words = Rect2(ix + 26.0, words.position.y, tw * k, words.size.y)
	_fit_text(label, words, font_px, Color.WHITE, k, font_px * 0.04)
	set_xf(xf)

## Text drawn at its own size through a scale (never at a new font size: every size keeps an atlas).
func _fit_text(s: String, box: Rect2, font_px: float, color: Color, k := 1.0, spacing := 0.0, align := HORIZONTAL_ALIGNMENT_CENTER, stroke := 0.0, drop := 0.0) -> void:
	if k >= 0.999:
		text(display_font(), s, box, font_px, color, align, stroke, drop, INK, spacing)
		return
	var at := Vector2(box.position.x, box.get_center().y)
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		at.x = box.get_center().x
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		at.x = box.end.x
	var xf := base_xf
	set_xf(xf * _about(at, Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO)))
	text(display_font(), s, Rect2(at.x - box.size.x / k / 2.0 if align == HORIZONTAL_ALIGNMENT_CENTER else (at.x if align == HORIZONTAL_ALIGNMENT_LEFT else at.x - box.size.x / k), at.y - box.size.y / 2.0, box.size.x / k, box.size.y), font_px, color, align, stroke, drop, INK, spacing)
	set_xf(xf)

func _tinted(tex: Texture2D, r: Rect2, color: Color) -> void:
	if tex:
		ci.draw_texture_rect(tex, r, false, color)

## .x-button: red, 2 px ink edge, 3 px drop, the white cross edged in ink.
func _x_button(r: Rect2, pressed: bool) -> void:
	var box := Rect2(r.position + Vector2(0, 2.0 if pressed else 0.0), r.size)
	_outline(Rect2(box.position + Vector2(0, 1.0 if pressed else 3.0), box.size), 11.0, 2.0, INK, [true, true, true, true], INK)
	_outline(box, 11.0, 2.0, INK, [true, true, true, true], RED)
	var side := (r.size.x - 4.0) * 0.58
	var u := side / 24.0
	var c := box.get_center()
	for look in [[7.5 * u, INK], [4.2 * u, Color.WHITE]]:
		for line in [[Vector2(-6, -6), Vector2(6, 6)], [Vector2(6, -6), Vector2(-6, 6)]]:
			var a: Vector2 = c + (line[0] as Vector2) * u
			var b: Vector2 = c + (line[1] as Vector2) * u
			ci.draw_line(a, b, look[1], look[0], true)
			ci.draw_circle(a, look[0] / 2.0, look[1], true, -1.0, true)
			ci.draw_circle(b, look[0] / 2.0, look[1], true, -1.0, true)

# --- The top bar ----------------------------------------------------------------------------------

func _draw_top() -> void:
	ci = _top
	set_xf(Transform2D.IDENTITY)
	_x_button(_r.close, _press == "close")
	var names: Array = model.get("tabs", [])
	for i in names.size():
		var r: Rect2 = _r["tab%d" % i]
		var id: String = ["rewards", "challenges"][i]
		var on := id == tab
		var xf := base_xf
		if _press == "tab:" + id:
			set_xf(_about(r.get_center(), Transform2D(0.0, Vector2(0.96, 0.96), 0.0, Vector2.ZERO)))
		_outline(r, 10.0, 2.0, Color.WHITE, [true, true, true, true], Color.WHITE if on else Color(0, 0, 0, 0))
		text(display_font(), str(names[i]), Rect2(r.position + Vector2(0, -0.5), r.size), 15.0 if _small() else 16.0, INK if on else Color.WHITE)
		if id == "challenges" and int(model.get("questCount", 0)) > 0:
			var b := Rect2(r.end.x - 14.0, r.position.y - 7.0, 21.0, 21.0)
			_outline(b, 11.0, 2.0, INK, [true, true, true, true], RED)
			text(display_font(), str(int(model.questCount)), b, 12.0, Color.WHITE)
		set_xf(xf)
	# The season's name over its clock, the block centred in what is left.
	var title: Rect2 = _r.title
	var name := Words.upper(str(model.get("title", "")))
	var clock := str(model.get("clock", ""))
	var npx := 19.0 if _small() else (32.0 if size.y >= 600.0 else 22.0)
	var nw := text_width(display_font(), name, npx)
	var cw := text_width(display_font(), clock, 12.0)
	var k := minf(1.0, (title.size.x - 6.0) / maxf(1.0, nw))
	var block := minf(title.size.x, maxf(nw * k, cw) + 6.0)
	var x := title.get_center().x - block / 2.0 + 6.0
	var y := title.position.y + (title.size.y - npx - (15.0 if clock != "" else 0.0)) / 2.0
	_fit_text(name, Rect2(x, y, nw * k + 4.0, npx), npx, Color.WHITE, k, 0.0, HORIZONTAL_ALIGNMENT_LEFT)
	if clock != "":
		text(display_font(), clock, Rect2(x, y + npx + 3.0, cw + 4.0, 12.0), 12.0, GOLD_PALE, HORIZONTAL_ALIGNMENT_LEFT)
	for kind in ["coins", "gems"]:
		if not _r.has("wallet-" + kind):
			continue
		var r: Rect2 = _r["wallet-" + kind]
		# (The captured pill keeps 4 px of room round it, as the shop's.)
		set_xf(_bump(kind, r))
		ci.draw_texture_rect(_tex["wallet-" + kind], r.grow(4.0), false)
		text(_rounded, ShopScreen._fmt(wallet_shown(kind)), Rect2(r.position.x + 34.0, r.position.y + 8.5, 53.8, 15.0), 15.0, WALLET_INK)
		set_xf(Transform2D.IDENTITY)
	_draw_state()
	_draw_toast()

## .bp-state: loading, offline, between seasons, or an error, on a light card in the middle.
func _draw_state() -> void:
	_r.erase("retry")
	var state := str(model.get("state", ""))
	if state == "season" or state == "":
		return
	var words := str(model.get("message", ""))
	var lines := _wrap(words, 19.0, 348.0)
	var widest := 0.0
	for line in lines:
		widest = maxf(widest, text_width(display_font(), line, 19.0))
	var retry: String = str(model.get("retry", ""))
	var bpx := button_px()
	var button_w := text_width(display_font(), retry, bpx, 0.04 * bpx) + (24.0 if _small() else 32.0) if retry != "" else 0.0
	var w := maxf(widest, button_w) + 56.0
	var h := 48.0 + lines.size() * 22.8 + (58.0 if retry != "" else 0.0) + (54.0 if state == "loading" else 0.0)
	var area := Rect2(16.0, 64.0, size.x - 32.0, size.y - 80.0)
	var card := Rect2(area.get_center() - Vector2(w, h) / 2.0, Vector2(w, h))
	_outline(Rect2(card.position + Vector2(0, 4), card.size), 16.0, 2.0, BLUE_EDGE, [true, true, true, true], BLUE_EDGE)
	_grad_box(card, 16.0, Color("eef5fd"), Color("d4e4f5"), BLUE_EDGE, 2.0, 1.0)
	var y := card.position.y + 24.0
	if state == "loading":
		var c := Vector2(card.get_center().x, y + 20.0)
		ci.draw_arc(c, 17.5, 0.0, TAU, 48, Color(23 / 255.0, 58 / 255.0, 102 / 255.0, 0.2), 5.0, true)
		var a := TAU * fmod(_t / 0.9, 1.0) - PI * 0.75
		ci.draw_arc(c, 17.5, a, a + PI / 2.0, 16, BLUE, 5.0, true)
		y += 54.0
	for line in lines:
		text(display_font(), line, Rect2(card.position.x, y, card.size.x, 22.8), 19.0, Color("173a66"))
		y += 22.8
	if retry != "":
		_r["retry"] = Rect2(card.get_center().x - button_w / 2.0, y + 14.0, button_w, 44.0)
		_button(_r.retry, "green", retry, bpx, _press == "retry")

func _wrap(s: String, font_px: float, width: float, spacing := 0.0) -> Array:
	var lines: Array = []
	var line := ""
	for word in s.split(" "):
		var next: String = word if line == "" else line + " " + word
		if line != "" and text_width(display_font(), next, font_px, spacing) > width:
			lines.append(line)
			line = word
		else:
			line = next
	if line != "":
		lines.append(line)
	return lines

func say(words: String) -> void:
	_toast = {"text": words, "at": _t}
	_top.queue_redraw()

func _draw_toast() -> void:
	var age := _t - float(_toast.at)
	if str(_toast.text) == "" or age > 2.76:
		return
	var a := ease_out(clampf(age / 0.16, 0.0, 1.0)) if age < 2.6 else 1.0 - ease_out(clampf((age - 2.6) / 0.16, 0.0, 1.0))
	var tw := text_width(display_font(), str(_toast.text), 17.0)
	var w := minf(minf(520.0, size.x * 0.8), tw + 40.0)
	var lines := _wrap(str(_toast.text), 17.0, w - 40.0)
	var h := 22.0 + 19.5 * lines.size()
	var box := Rect2(size.x / 2.0 - w / 2.0, size.y - maxf(16.0, safe_bottom) - h + 12.0 * (1.0 - a), w, h)
	_top.draw_set_transform_matrix(Transform2D.IDENTITY)
	round_rect(box, 12.0, Color(INK, a))
	round_rect(box.grow(-2.0), 10.0, Color(8 / 255.0, 20 / 255.0, 40 / 255.0, a))
	for i in lines.size():
		text(display_font(), lines[i], Rect2(box.position.x, box.position.y + 10.0 + 19.5 * i, w, 19.5), 17.0, Color(1, 1, 1, a))

# --- The left side --------------------------------------------------------------------------------

func _draw_left() -> void:
	ci = _left_over
	set_xf(Transform2D.IDENTITY)
	_r.erase("offer-buy")
	_r.erase("info")
	if model.get("offer") is Dictionary:
		_draw_offer(model.offer)
	elif model.get("show") is Dictionary:
		_draw_show(model.show)
	_draw_rail()
	_draw_bar()

## .bp-offer: the crown rocking with its sparkles, PREMIUM PASS, what it's worth, the button.
func _draw_offer(o: Dictionary) -> void:
	var r: Rect2 = _r["left-panel"]
	var vmin := minf(size.x, size.y) / 100.0
	var crown := clampf(12.0 * vmin, 38.0, 56.0)
	var title_px := clampf(6.0 * vmin, 18.0, 24.0)
	var title_h := title_px * 1.05
	var worth_h := 21.8
	var total := crown + title_h + worth_h + 44.0 + 15.0
	var inner := Rect2(r.position + Vector2(12, 12), r.size - Vector2(24, 26))
	var y := inner.position.y + (inner.size.y - total) / 2.0
	var cx := inner.get_center().x
	# bp-offer-crown: -4 degrees to 4 and 9% up, 2.6 s.
	var p := fmod(_t / 2.6, 1.0)
	var e := ease_in_out(1.0 - absf(2.0 * p - 1.0))
	var cr := Rect2(cx - crown / 2.0, y, crown, crown)
	var xf := _about(cr.get_center(), Transform2D(deg_to_rad(lerpf(-4.0, 4.0, e)), Vector2(0, -0.09 * crown * e)))
	set_xf(xf)
	_crown(cr, 1.6, Color.WHITE)
	for s in [[Vector2(1.16 - 0.17, -0.06 + 0.17), 0.34, 0.0], [Vector2(-0.2 + 0.12, 0.46 + 0.12), 0.24, 1.3]]:
		var sp := fposmod(_t - float(s[2]), 2.6) / 2.6
		if _t < float(s[2]):
			sp = 0.0
		var a := 0.0
		var k := 0.2
		var turn := 0.0
		if sp > 0.55 and sp <= 0.7:
			var u := ease_in_out((sp - 0.55) / 0.15)
			a = u
			k = lerpf(0.2, 1.0, u)
			turn = 45.0 * u
		elif sp > 0.7 and sp <= 0.85:
			var u := ease_in_out((sp - 0.7) / 0.15)
			a = 1.0 - u
			k = lerpf(1.0, 0.4, u)
			turn = lerpf(45.0, 90.0, u)
		if a > 0.0:
			_star(ci, cr.position + (s[0] as Vector2) * crown, float(s[1]) * crown, k, deg_to_rad(turn), Color(1.0, 0.984, 0.878, a), 0.0)
	set_xf(Transform2D.IDENTITY)
	y += crown + 5.0
	var title := Words.upper(str(o.title))
	var tk := minf(1.0, inner.size.x / text_width(display_font(), title, title_px))
	_fit_text(title, Rect2(inner.position.x, y, inner.size.x, title_h), title_px, Color.WHITE, tk)
	y += title_h + 5.0
	# "Worth 4x what you pay": the multiple in gold, 1.45 as big, popping now and then.
	var f := display_font()
	var bw := text_width(f, str(o.before), 15.0)
	var vw := text_width(f, str(o.value), 21.75)
	var aw := text_width(f, str(o.after), 15.0)
	var line := bw + aw + (vw + 4.0 if str(o.value) != "" else 0.0)
	var lk := minf(1.0, inner.size.x / line)
	set_xf(_about(Vector2(cx, y + worth_h / 2.0), Transform2D(0.0, Vector2(lk, lk), 0.0, Vector2.ZERO)))
	var lx := cx - line / 2.0
	var ly := y + 3.6
	text(f, str(o.before), Rect2(lx, ly, bw + 2.0, 16.5), 15.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	if str(o.value) != "":
		var vr := Rect2(lx + bw + 2.0, y, vw, 21.75)
		var vp := fposmod(_t - 0.6, 3.2) / 3.2 if _t > 0.6 else 1.0
		var vs := 1.0
		var va := 0.0
		var keys := [[0.0, 1.0, 0.0], [0.08, 1.32, -6.0], [0.15, 0.94, 2.0], [0.22, 1.0, 0.0]]
		for i in 3:
			if vp >= float(keys[i][0]) and vp < float(keys[i + 1][0]):
				var u := bezier((vp - float(keys[i][0])) / (float(keys[i + 1][0]) - float(keys[i][0])), 0.3, 1.6, 0.4, 1.0)
				vs = lerpf(keys[i][1], keys[i + 1][1], u)
				va = lerpf(keys[i][2], keys[i + 1][2], u)
		var keep := base_xf
		set_xf(keep * _about(vr.get_center(), Transform2D(deg_to_rad(va), Vector2(vs, vs), 0.0, Vector2.ZERO)))
		text(f, str(o.value), Rect2(vr.position - Vector2(4, 0), vr.size + Vector2(8, 0)), 21.75, Color("fff27a"))
		set_xf(keep)
		lx += vw + 4.0
	text(f, str(o.after), Rect2(lx + bw, ly, aw + 2.0, 16.5), 15.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	set_xf(Transform2D.IDENTITY)
	y += worth_h + 5.0
	var b := Rect2(inner.position.x, y, inner.size.x, 44.0)
	_r["offer-buy"] = b
	var bp := fmod(_t / 1.6, 1.0)
	var breathe := 1.0 + 0.04 * ease_in_out(1.0 - absf(2.0 * bp - 1.0))
	_button(b, "green", str(o.button), button_px(), _press == "offer-buy", "", breathe)
	# The sheen crossing it.
	var sp := fposmod(_t - 0.9, 2.8) / 2.8
	if _t > 0.9 and sp > 0.45 and sp < 0.75:
		var u := ease_in_out((sp - 0.45) / 0.3)
		var w := b.size.x * 0.34
		var sx := b.position.x + lerpf(-1.2, 4.2, u) * w
		_sheen(b.grow(-2.0), sx, w)

## A slanted band of light over a button, kept inside `box`.
func _sheen(box: Rect2, x: float, w: float) -> void:
	var lean := tan(deg_to_rad(18.0)) * box.size.y / 2.0
	for half in 2:
		var a := x + w * 0.5 * half
		var b := a + w * 0.5
		var ca := Color(1, 1, 1, 0.0 if half == 0 else 0.55)
		var cb := Color(1, 1, 1, 0.55 if half == 0 else 0.0)
		var quad := PackedVector2Array([Vector2(a + lean, box.position.y), Vector2(b + lean, box.position.y), Vector2(b - lean, box.end.y), Vector2(a - lean, box.end.y)])
		var cols := PackedColorArray([ca, cb, cb, ca])
		# (Cut at the button's sides: a band partly out is drawn only where it is in.)
		if quad[3].x < box.position.x or quad[1].x > box.end.x:
			continue
		ci.draw_polygon(quad, cols)

func _crown(r: Rect2, width: float, fill: Color, edge := INK) -> void:
	# ICON.crown: M3 8 l4.5 4 L12 5 l4.5 7 L21 8 l-2 11 H5 z in a 24 box.
	var u := r.size.x / 24.0
	var pts := PackedVector2Array()
	for p in [Vector2(3, 8), Vector2(7.5, 12), Vector2(12, 5), Vector2(16.5, 12), Vector2(21, 8), Vector2(19, 19), Vector2(5, 19)]:
		pts.append(r.position + p * u)
	ci.draw_colored_polygon(pts, fill)
	var ring := pts.duplicate()
	ring.append(pts[0])
	ci.draw_polyline(ring, edge, width * u, true)
	for p in pts:
		ci.draw_circle(p, width * u / 2.0, edge, true, -1.0, true)

## .bp-show: the picked reward's words over its picture (or its 3D), and the button under it.
func _draw_show(o: Dictionary) -> void:
	var r: Rect2 = _r.show
	var in_3d: bool = _pic.visible
	if in_3d:
		pass
	else:
		_draw_show_art(o, r)
	var chest := bool(o.chest)
	var small := size.x <= 760.0
	var tall := size.y >= 600.0
	if chest:
		# .is-chest: the ribbon alone at the top, the "i" beside it.
		var fpx := 12.5 if small else (16.0 if tall else 14.5)
		var rh := fpx * 1.15 + (7.0 if small else (10.0 if tall else 8.0))
		_tag(Vector2(r.position.x + 14.0, r.position.y + 12.0 + (34.0 - rh) / 2.0), str(o.rarity), "", str(o.tone), fpx, rh, Vector2(16, 14) if tall else (Vector2(11, 9) if small else Vector2(14, 12)), 4.0 if small else 5.0, 0.03 if small else 0.05)
	else:
		var fpx := 11.0 if small else (13.5 if tall else 12.0)
		var name := Words.upper(str(o.name))
		var width := r.size.x - 24.0
		var lines := _wrap(name, 23.0, width)
		var k := 1.0
		while (lines.size() > 2 or _widest(lines, 23.0) * k > width) and k > 0.6:
			k -= 1.0 / 23.0
			lines = _wrap(name, 23.0, width / k)
		var lh := 23.0 * 1.05 * k
		var rh := fpx * 1.15 + (5.0 if small else (7.0 if tall else 6.0))
		var y := r.end.y - 11.0 - lh * lines.size()
		var pad := Vector2(13, 11) if tall else (Vector2(10, 8) if small else Vector2(11, 9))
		var ls := 0.04 if small else 0.05
		# .is-stacked (live's fitRarityTag): too long for one line, the kind goes under the rarity.
		var stacked := _tag_width(str(o.rarity), str(o.kind), fpx, pad, ls) > width
		if stacked:
			rh += 1.0 + fpx * 0.92 * 1.15
		_tag(Vector2(r.position.x + 14.0, y - 4.0 - rh), str(o.rarity), str(o.kind), str(o.tone), fpx, rh, pad, 4.0, ls, 1.0, stacked)
		for line in lines:
			_fit_text(line, Rect2(r.position.x + 12.0, y, width, lh), 23.0, Color.WHITE, k, 0.0, HORIZONTAL_ALIGNMENT_LEFT, 2.0, 1.0)
			y += lh
	if bool(o.info):
		var b := Rect2(r.end.x - 46.0, r.position.y + 12.0, 34.0, 34.0)
		_r["info"] = b
		var down := _press == "info"
		if down:
			b.position.y += 2.0
		else:
			_outline(Rect2(b.position + Vector2(0, 2), b.size), 17.0, 2.0, INK, [true, true, true, true], INK)
		_outline(b, 17.0, 2.0, INK, [true, true, true, true], Color.WHITE)
		text(display_font(), "i", b, 20.0, INK)
	_draw_action(o.action)

func _widest(lines: Array, font_px: float) -> float:
	var w := 0.0
	for line in lines:
		w = maxf(w, text_width(display_font(), line, font_px))
	return w

## The showcase's still picture (.bp-show__art: inset 34 10 52).
func _draw_show_art(o: Dictionary, r: Rect2) -> void:
	var box := Rect2(r.position + Vector2(12, 36), r.size - Vector2(24, 90))
	var tex := _picture(o.art)
	if tex == null:
		return
	var k := str(o.art.k)
	if k == "chest":
		var side := minf(box.size.x * 0.78, box.size.y * 0.92)
		ci.draw_texture_rect(tex, Rect2(box.get_center() - Vector2(side, side) / 2.0, Vector2(side, side)), false)
	elif k == "effect":
		var b := Rect2(box.get_center() - box.size * 0.46, box.size * 0.92)
		var s := maxf(b.size.x / tex.get_width(), b.size.y / tex.get_height())
		var src := b.size / s
		ci.draw_texture_rect_region(tex, b, Rect2((tex.get_size() - src) / 2.0, src))
	else:
		ci.draw_texture_rect(tex, _contained(tex, Rect2(box.get_center() - box.size * 0.46, box.size * 0.92)), false)

func _tag_width(word: String, rest: String, fpx: float, pad: Vector2, ls: float, stacked := false) -> float:
	var f := display_font()
	var ww := text_width(f, Words.upper(word), fpx, fpx * ls)
	var rw := text_width(f, Words.upper(rest), fpx * 0.92, fpx * 0.92 * 0.04) if rest != "" else 0.0
	return pad.x + pad.y + (maxf(ww, rw) if stacked else ww + (6.0 + rw if rest != "" else 0.0))

## .bp-show__rarity: a slanted ink ribbon, its rarity's stripe, the rarity word, then the kind.
func _tag(at: Vector2, word: String, rest: String, rarity: String, fpx: float, h: float, pad: Vector2, stripe: float, ls: float, a := 1.0, stacked := false) -> void:
	var tag: Array = ShopScreen.TAG.get(rarity, ShopScreen.TAG.common)
	var f := display_font()
	var w := _tag_width(word, rest, fpx, pad, ls, stacked)
	word = Words.upper(word)
	rest = Words.upper(rest)
	var ww := text_width(f, word, fpx, fpx * ls)
	var rpx := fpx * 0.92
	var rw := text_width(f, rest, rpx, rpx * 0.04) if rest != "" else 0.0
	var k := tan(deg_to_rad(-7.0))
	var cy := at.y + h / 2.0
	var xf := base_xf
	set_xf(xf * Transform2D(Vector2(1.0, 0.0), Vector2(k, 1.0), Vector2(-k * cy, 0.0)))
	var box := Rect2(at, Vector2(w, h))
	round_rect(Rect2(box.position, Vector2(stripe + 8.0, h)), 5.0, Color(Color(tag[0]), a))
	_outline(Rect2(box.position.x + stripe, box.position.y, w - stripe, h), 5.0, 0.0, INK, [false, true, true, false], Color(INK, snappedf(a, 1.0 / 16.0)))
	# One line fills the ribbon; two share it, the second a little shorter.
	var line := h if not stacked else h - 1.0 - rpx * 1.15
	text(f, word, Rect2(at.x + pad.x, at.y, ww + 4.0, line), fpx, Color(Color(tag[1]), a), HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, INK, fpx * ls)
	if stacked:
		text(f, rest, Rect2(at.x + pad.x, at.y + line - 2.0, rw + 4.0, rpx * 1.15), rpx, Color("a6c1d9"), HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, INK, rpx * 0.04)
	elif rest != "":
		text(f, rest, Rect2(at.x + pad.x + ww + 6.0, at.y + 0.3, rw + 4.0, h), rpx, Color("a6c1d9"), HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, INK, rpx * 0.04)
	set_xf(xf)

func _draw_action(a: Dictionary) -> void:
	var r: Rect2 = _r.action
	var down := _press == "action" and not bool(a.get("disabled", false))
	if str(a.action) == "premium":
		# Get Premium: yellow, 20 px, the crown worn on its corner, two sparkles.
		_button(r, "gold", str(a.label), 20.0, down)
		var p := fmod(_t / 3.2, 1.0)
		var keys := [[0.7, -10.0, 0.0], [0.76, 4.0, -3.0], [0.84, -16.0, -1.0], [0.92, -6.0, 0.0], [1.0, -10.0, 0.0]]
		var deg := -10.0
		var dy := 0.0
		for i in 4:
			if p >= float(keys[i][0]) and p <= float(keys[i + 1][0]):
				var e := ease_in_out((p - float(keys[i][0])) / (float(keys[i + 1][0]) - float(keys[i][0])))
				deg = lerpf(keys[i][1], keys[i + 1][1], e)
				dy = lerpf(keys[i][2], keys[i + 1][2], e)
		var c := Rect2(r.position + Vector2(14.5, -18.5 + (3.0 if down else 0.0)), Vector2(40, 34))
		set_xf(_about(c.position + Vector2(20, 34), Transform2D(deg_to_rad(deg), Vector2(0, dy))))
		ci.draw_texture_rect(_tex["premium-crown"], c, false)
		set_xf(Transform2D.IDENTITY)
		for s in [[Vector2(r.end.x - 14.5 - 6.0, r.position.y + 14.5), 12.0, 0.0], [Vector2(r.end.x - 32.5 - 4.0, r.end.y - 14.5), 8.0, 1.2]]:
			var q := fposmod(_t - float(s[2]), 2.4) / 2.4
			var a2 := 0.0
			if q < 0.4:
				a2 = ease_in_out(q / 0.4)
			elif q < 0.6:
				a2 = 1.0
			else:
				a2 = 1.0 - ease_in_out((q - 0.6) / 0.4)
			_star(ci, s[0], s[1], lerpf(0.2, 1.0, a2), 0.0, Color(1, 1, 1, a2), 0.0)
		return
	_button(r, str(a.tone), str(a.label), button_px(), down, str(a.get("icon", "")))

# --- The track ------------------------------------------------------------------------------------

## The lane headers beside the track: a colour bar and PREMIUM (with its crown) / FREE read upwards.
func _draw_rail() -> void:
	var tr: Rect2 = _r.track
	var vw := size.x / 100.0
	var ch: float = _r.card_h
	var bar := clampf(0.6 * vw, 5.0, 7.0)
	var fpx := clampf(1.55 * vw, 13.0, 17.0)
	var ml := clampf(1.1 * vw, 9.0, 12.0)
	var icon := clampf(1.9 * vw, 16.0, 21.0)
	for lane in 2:
		var top := tr.position.y + float(_r.card_y) + (ch + float(_r.road_h)) * lane
		var color := Color("ff9a2e") if lane == 0 else Color.WHITE
		round_rect(Rect2(tr.position.x, top + 2.0, bar, ch - 6.0), 3.0, color)
		var word := str(model.labels.premium if lane == 0 else model.labels.free)
		var tw := text_width(display_font(), word, fpx, fpx * 0.1)
		var total := tw + (icon + 4.0 if lane == 0 else 0.0)
		var k := minf(1.0, (ch - 8.0) / total)
		var cx := tr.position.x + ml + (icon if lane == 0 else fpx) / 2.0
		# Read from the bottom up: turned a quarter left about the lane's middle.
		set_xf(Transform2D(-PI / 2.0, Vector2(k, k), 0.0, Vector2(cx, top + ch / 2.0)))
		text(display_font(), word, Rect2(-total / 2.0, -fpx / 2.0, tw + 4.0, fpx), fpx, color, HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, INK, fpx * 0.1)
		set_xf(Transform2D.IDENTITY)
		if lane == 0:
			_crown(Rect2(cx - icon / 2.0, top + ch / 2.0 - total * k / 2.0, icon, icon), 1.8, color)

## The XP road (under the cards): a dark band filled up to the player's XP.
func _draw_road() -> void:
	ci = _road
	set_xf(Transform2D.IDENTITY)
	var cols := _columns()
	var y := float(_r.card_y) + float(_r.card_h) + float(_r.road_h) / 2.0
	var accent := _accent()
	for c in _visible_cols():
		var x := _col_x(c)
		var w: float = _r.col
		ci.draw_rect(Rect2(x, y - 7.0, w, 14.0), INK)
		ci.draw_rect(Rect2(x, y - 5.0, w, 10.0), _bg_at(y, TUBE))
		var fill := float(cols[c].fill)
		if fill > 0.0:
			ci.draw_texture_rect(_gradient(accent.lerp(Color.WHITE, 0.45), accent, 0.7), Rect2(x, y - 5.0, w * fill, 10.0), false)

## The backdrop's colour behind the road, with `over` laid on it (the ink border is under it here).
func _bg_at(y: float, over: Color) -> Color:
	var th: Dictionary = model.get("theme", {})
	var deep := Color(str(th.get("deep", "#0f3f73")))
	var p := ((_r.track as Rect2).position.y + y) / size.y
	var top := _accent().lerp(deep, 0.78)
	var c := top.lerp(deep, p / 0.55) if p < 0.55 else deep.lerp(Color(deep.r * 0.7, deep.g * 0.7, deep.b * 0.7), (p - 0.55) / 0.45)
	return c.lerp(Color(over.r, over.g, over.b), over.a)

func _visible_cols() -> Array:
	var out: Array = []
	var n := _columns().size()
	for i in range(maxi(0, floori(scroll_x / float(_r.col))), mini(n - 1, floori((scroll_x + _track.size.x) / float(_r.col))) + 1):
		out.append(i)
	return out

## Over the cards: outlines, locks, checks, claim tags, the tiers' medals.
func _draw_track_over() -> void:
	ci = _track_over
	set_xf(Transform2D.IDENTITY)
	for c in _pool:
		if c.col < 0:
			continue
		var r := Rect2((c.box as Control).position, (c.box as Control).size - Vector2(0, 3))
		var d: Dictionary = c.data
		if bool(d.claimable):
			_outline(r.grow(4.0), 16.0, 3.0, GREEN_TOP)
		elif _is_picked(int(c.tier), str(c.track)):
			_outline(r.grow(5.0), 17.0, 3.0, Color.WHITE)
		if d.has("repeat"):
			text(display_font(), str(d.repeat), Rect2(r.position + Vector2(8, 6), Vector2(40, 15)), 15.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
		var corner := Rect2(r.end.x - 19.0, r.position.y - 7.0, 26.0, 26.0)
		if bool(d.claimed):
			_grad_box(corner, 13.0, GREEN_TOP, GREEN, INK)
			_tinted(_icon("check"), Rect2(corner.get_center() - Vector2(8.5, 8.5), Vector2(17, 17)), Color.WHITE)
		elif bool(d.lock):
			_grad_box(corner, 8.0, ORANGE_TOP, ORANGE, INK)
			_tinted(_icon("lock"), Rect2(corner.get_center() - Vector2(7.5, 6.5), Vector2(15, 15)), INK)
			_tinted(_icon("lock"), Rect2(corner.get_center() - Vector2(7.5, 7.5), Vector2(15, 15)), Color.WHITE)
	var cols := _columns()
	var y := float(_r.card_y) + float(_r.card_h) + float(_r.road_h) / 2.0
	var accent := _accent()
	for i in _visible_cols():
		var col: Dictionary = cols[i]
		var bonus := int(col.tier) == 0
		var r := _card_rect(i, "free")
		var cx := r.get_center().x
		var now := bool(col.current)
		var fpx := 18.0 if now else 15.0
		var label := str(int(col.tier))
		var tw := 18.0 if bonus else text_width(display_font(), label, fpx)
		var m := Vector2(maxf(36.0 if now else 30.0, tw + 14.0), 34.0 if now else 30.0)
		var box := Rect2(Vector2(cx, y) - m / 2.0, m)
		_outline(Rect2(box.position + Vector2(0, 2), box.size), m.y / 2.0, 2.0, INK, [true, true, true, true], INK)
		var look := [Color("5d7896"), Color("2f4a6b")]
		if now:
			look = [ORANGE_TOP, ORANGE]
		elif bool(col.reached):
			look = [accent.lerp(Color.WHITE, 0.5), accent]
		_grad_box(box, m.y / 2.0, look[0], look[1], INK)
		if bonus:
			_tinted(_icon("bonus"), Rect2(box.get_center() - Vector2(9, 9), Vector2(18, 18)), Color.WHITE)
		else:
			text(display_font(), label, box, fpx, Color.WHITE)
		if now:
			# bp-pulse: a soft ring growing out of the player's medal, 1.6 s.
			var p := fmod(_t / 1.6, 1.0)
			if p < 0.5:
				var a := clampf(p / 0.08, 0.0, 1.0) if p < 0.08 else 1.0 - ease_in_out((p - 0.08) / 0.42)
				var k := lerpf(1.0, 1.32, ease_in_out(p / 0.5))
				set_xf(_about(box.get_center(), Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO)))
				_ring(box.grow(2.0), m.y / 2.0 + 2.0, 4.0, 0.6 * a)
				set_xf(Transform2D.IDENTITY)
	# The claim pills lie over the road's medals (.bp-card__claim, z-index 2).
	for c in _pool:
		if c.col < 0 or str(c.data.tag) == "":
			continue
		var r := Rect2((c.box as Control).position, (c.box as Control).size - Vector2(0, 3))
		var tw := text_width(display_font(), str(c.data.tag), 12.0)
		var t := Rect2(r.get_center().x - tw / 2.0 - 10.0, r.end.y - 12.0, tw + 20.0, 21.0)
		_grad_box(t, 8.0, GREEN_TOP, GREEN, GREEN_EDGE)
		text(display_font(), str(c.data.tag), Rect2(t.position + Vector2(0, -0.5), t.size), 12.0, Color.WHITE)

## A translucent ring round a pill (box-shadow 0 0 0 w white).
func _ring(box: Rect2, radius: float, w: float, a: float) -> void:
	var b := box.grow(w / 2.0 - 2.0)
	var rad := radius + w / 2.0 - 2.0
	var pts := PackedVector2Array()
	for s in 25:
		var an := -PI / 2.0 + PI * s / 24.0
		pts.append(Vector2(b.end.x - rad, b.get_center().y) + Vector2(cos(an), sin(an)) * rad)
	for s in 25:
		var an := PI / 2.0 + PI * s / 24.0
		pts.append(Vector2(b.position.x + rad, b.get_center().y) + Vector2(cos(an), sin(an)) * rad)
	pts.append(pts[0])
	ci.draw_polyline(pts, Color(1, 1, 1, a), w, true)

## The bar under the track: the tier's medal, the XP tube, Buy tiers.
func _draw_bar() -> void:
	var accent := _accent()
	var tube: Rect2 = _r.tube
	if _fill < 0.0:
		_fill = float(model.get("xpFill", 0.0))
	var edge := [false, true, true, false]
	_outline(tube, 13.0, 2.0, INK, edge, _bg_at(tube.get_center().y - (_r.track as Rect2).position.y, TUBE))
	var inner := tube.grow(-2.0)
	if _fill > 0.0:
		var w := inner.size.x * _fill
		# (Its right end is cut by the tube's own rounding only near the end.)
		_grad_box(Rect2(inner.position, Vector2(w, inner.size.y)), 11.0, accent.lerp(Color.WHITE, 0.45), accent, Color(0, 0, 0, 0), 0.0, 0.7, [false, w > inner.size.x - 11.0, w > inner.size.x - 11.0, false])
		_outline(tube, 13.0, 2.0, INK, edge)
	text(display_font(), str(model.get("xpText", "")), Rect2(inner.position + Vector2(8, 0), inner.size - Vector2(8, 0)), 14.0, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 1.0, 1.0)
	var m: Rect2 = _r.medal
	ci.draw_circle(m.get_center() + Vector2(0, 2), 23.0, INK, true, -1.0, true)
	_grad_box(m, 23.0, accent.lerp(Color.WHITE, 0.5), accent, INK)
	# inset 0 -4px: the darker lip along its foot.
	var lip := PackedVector2Array()
	for s in 25:
		var a := PI * s / 24.0
		lip.append(m.get_center() + Vector2(cos(a), sin(a)) * 21.0)
	for s in 25:
		var a := PI - PI * s / 24.0
		lip.append(m.get_center() + Vector2(cos(a) * 21.0, sin(a) * 21.0 - 4.0 * sin(a)))
	ci.draw_colored_polygon(lip, Color(0, 0, 0, 0.2))
	var word := str(model.labels.tier)
	var ww := text_width(display_font(), word, 8.0)
	_fit_text(word, Rect2(m.position.x, m.position.y + 10.4, 46.0, 7.2), 8.0, Color.WHITE, minf(1.0, 42.0 * 0.8 / ww))
	text(display_font(), str(int(model.get("tier", 1))), Rect2(m.position.x, m.position.y + 17.6, 46.0, 18.0), 20.0, Color.WHITE)
	if _r.has("buy"):
		_button(_r.buy, "blue", str(model.labels.buyTiers), 13.0 if _small() else 17.0, _press == "buy")

# --- Challenges -----------------------------------------------------------------------------------

func _draw_quest_bg() -> void:
	ci = _quest_bg
	set_xf(Transform2D.IDENTITY)
	ci.draw_texture_rect(_gradient(Color("1784f0"), Color("0560d8"), 0.999), Rect2(Vector2.ZERO, size), false)
	var tile: Texture2D = _tex["parachute-tile"]
	for y in ceili(size.y / 120.0):
		for x in ceili(size.x / 120.0):
			ci.draw_texture_rect(tile, Rect2(x * 120.0, y * 120.0, 120.0, 120.0), false)

## Where the challenges and the week chips go. The lists scroll when they are longer than the page.
func _layout_quests() -> void:
	var small := _small()
	var page: Rect2 = _r.page
	var w1 := (page.size.x - 14.0) * (1.15 / 2.15 if small else 1.0 / 2.5)
	var daily: Dictionary = model.daily
	var weekly: Dictionary = model.weekly
	var a := Rect2(page.position, Vector2(w1, page.size.y))
	var b := Rect2(page.position.x + w1 + 14.0, page.position.y, page.size.x - w1 - 14.0, page.size.y)
	_r["quests-daily"] = a
	_r["quests-weekly"] = b
	for l in [["daily", a, daily.list, 1], ["weekly", b, weekly.list, 1 if small else 2]]:
		var box := Rect2(l[1].position + Vector2(0, 44), l[1].size - Vector2(0, 44))
		var columns: int = l[3]
		var list: Array = l[2]
		var cw := (box.size.x - 7.0 * (columns - 1)) / columns
		var rows: Array = []
		var y := box.position.y
		for i in range(0, list.size(), columns):
			var h := 0.0
			for j in range(i, mini(i + columns, list.size())):
				h = maxf(h, _quest_height(list[j], cw))
			for j in range(i, mini(i + columns, list.size())):
				rows.append([Rect2(box.position.x + (j - i) * (cw + 7.0), y, cw, h), list[j]])
			y += h + 7.0
		_set_list(l[0], box, rows, y - 7.0 - box.end.y)
	# .bp-weeks: between the title and the note, scrolling sideways in what is left (live starts at week
	# 1; here at the week that is shown, or a small phone would hide it).
	var from := b.position.x + _head_title_w(str(weekly.title)) + 8.0
	var to := b.end.x - 12.0 - text_width(display_font(), str(weekly.note), 13.0) - 8.0
	var chips: Array = []
	var shown := Rect2()
	var x := from
	for wk in weekly.weeks:
		var c := Rect2(x, b.position.y + 3.0, 42.0, 32.0)
		chips.append([c, wk])
		if int(wk.week) == int(weekly.week):
			shown = c
		x += 47.0
	var strip := Rect2(from, b.position.y, clampf(to - from, 0.0, maxf(0.0, x - 5.0 - from)), 38.0)
	_set_list("weeks", strip, chips, x - 5.0 - strip.end.x)
	if _week_shown != int(weekly.week):
		_week_shown = int(weekly.week)
		_lists.weekly.scroll = 0.0
		var l: Dictionary = _lists.weeks
		# The whole chip, its middle in the strip's middle when the strip is narrower than it.
		l.scroll = clampf(clampf(l.scroll, shown.end.x - strip.end.x, shown.position.x - strip.position.x) if strip.size.x >= 42.0 else shown.get_center().x - strip.get_center().x, 0.0, l.max)

func _set_list(id: String, box: Rect2, rows: Array, over: float) -> void:
	var l: Dictionary = _lists[id]
	l.box = box
	l.rows = rows
	l.max = over if over > 0.5 else 0.0
	l.scroll = clampf(l.scroll, 0.0, l.max)
	(l.layer as Control).position = box.position
	(l.layer as Control).size = box.size

func _draw_quests() -> void:
	if str(model.get("state", "")) != "season":
		return
	ci = _quests
	set_xf(Transform2D.IDENTITY)
	_panel_head(_r["quests-daily"], str(model.daily.title), str(model.daily.note))
	_panel_head(_r["quests-weekly"], str(model.weekly.title), str(model.weekly.note))

func _list_offset(id: String) -> Vector2:
	return Vector2(_lists[id].scroll, 0) if id == "weeks" else Vector2(0, _lists[id].scroll)

## One scrolling box: drawn in the page's own coordinates, moved by its scroll and cut at its edges.
func _draw_list(id: String) -> void:
	var l: Dictionary = _lists[id]
	_hits = []
	l.hits = _hits
	if str(model.get("state", "")) != "season":
		return
	ci = l.layer
	set_xf(Transform2D(0.0, -(l.box as Rect2).position - _list_offset(id)))
	var seen := Rect2((l.box as Rect2).position + _list_offset(id), (l.box as Rect2).size)
	for row in l.rows:
		if not (row[0] as Rect2).grow(4.0).intersects(seen):
			continue
		if id == "weeks":
			_week_chip(row[0], row[1], int(row[1].week) == int(model.weekly.week))
		else:
			_quest(row[0], row[1])

func _head_title_w(title: String) -> float:
	return text_width(display_font(), Words.upper(title), 17.0) + 34.0

## .bp-panel__head: a faint band, the slanted dark title, the note at the right.
func _panel_head(r: Rect2, title: String, note: String) -> void:
	round_rect(Rect2(r.position, Vector2(r.size.x, 38.0)), 6.0, Color(2 / 255.0, 38 / 255.0, 90 / 255.0, 0.3125))
	var w := _head_title_w(title)
	title = Words.upper(title)
	var pts := PackedVector2Array()
	for s in 7:
		var an := PI + PI / 2.0 * s / 6.0
		pts.append(r.position + Vector2(6, 6) + Vector2(cos(an), sin(an)) * 6.0)
	pts.append(r.position + Vector2(w, 0))
	pts.append(r.position + Vector2(w - 11.0, 38.0))
	for s in 7:
		var an := PI / 2.0 + PI / 2.0 * s / 6.0
		pts.append(r.position + Vector2(6, 32) + Vector2(cos(an), sin(an)) * 6.0)
	ci.draw_colored_polygon(pts, DARK)
	text(display_font(), title, Rect2(r.position + Vector2(12, 0), Vector2(w, 38.0)), 17.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	text(display_font(), note, Rect2(r.position.x + w, r.position.y, r.size.x - 12.0 - w, 38.0), 13.0, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)

func _week_chip(r: Rect2, wk: Dictionary, on: bool) -> void:
	var open := bool(wk.unlocked)
	var face := GOLD_PALE if on else (Color.WHITE if open else DARK)
	_outline(r, 9.0, 2.0, DARK, [true, true, true, true], face)
	if open:
		text(display_font(), str(int(wk.week)), r, 16.0, DARK)
	else:
		_tinted(_icon("lock"), Rect2(r.get_center() - Vector2(7, 7), Vector2(14, 14)), DARK if on else Color("8fb6e8"))
	if bool(wk.done):
		var d := Rect2(r.end.x - 16.0, r.position.y, 16.0, 16.0)
		ci.draw_circle(d.get_center(), 8.0, MODE_COLOR.soccer, true, -1.0, true)
		_tinted(_icon("check"), d.grow(-3.0), Color.WHITE)
	_hits.append([r.grow(2.0), "week:%d" % int(wk.week)])

func _quest_parts(q: Dictionary, w: float) -> Dictionary:
	var small := _small()
	var xp := 19.0 + text_width(display_font(), str(q.xp), 14.0) if small else 23.0 + text_width(display_font(), str(q.xp), 16.0) + 3.0 + text_width(display_font(), Words.t("XP"), 11.0)
	var reroll := 0.0
	if q.get("reroll") is Dictionary:
		reroll = (64.0 if small else 68.0) if bool(q.reroll.free) else (40.0 if small else 46.0)
	var gap := 6.0 if small else 9.0
	var room := w - (16.0 + 42.0 if small else 22.0 + 53.0) - (reroll + gap if reroll > 0.0 else 0.0)
	# fitChallengeTexts: two lines, from 15 px down to 12 in halves.
	var most := 16.0 if size.y >= 600.0 else 15.0
	var fpx := most
	var lines := _wrap(str(q.label), most, room, 0.3)
	while lines.size() > 2 and fpx > 12.0:
		fpx -= 0.5
		lines = _wrap(str(q.label), most, room * most / fpx, 0.3)
	return {"xp": xp, "reroll": reroll, "room": room, "size": fpx, "lines": lines}

func _quest_height(q: Dictionary, w: float) -> float:
	var p := _quest_parts(q, w)
	return maxf(76.0, 46.0 + float(p.size) * 1.12 * (p.lines as Array).size())

func _quest(r: Rect2, q: Dictionary) -> void:
	var p := _quest_parts(q, r.size.x)
	var small := _small()
	var gap := 6.0 if small else 9.0
	var key := "quest:%s" % str(q.id)
	if _press == key:
		r.position.y += 2.0
	var face := Color("29b8f7")
	if bool(q.done):
		face = Color("86e23f")
	elif bool(q.locked):
		face = Color("9dbfe6")
	_outline(r, 12.0, 2.0, DARK, [true, true, true, true], face)
	var px := 8.0 if small else 11.0
	var inner := Rect2(r.position + Vector2(px, 9), r.size - Vector2(2.0 * px, 19))
	# The icon: who to play as, or what it asks for in its mode's colour.
	var side := 36.0 if small else 44.0
	var ib := Rect2(inner.position.x, inner.get_center().y - side / 2.0, side, side)
	if str(q.character) != "":
		_portrait_icon(ib, str(q.character), Color(str(q.trim)))
	else:
		_outline(ib, 12.0, 2.0, DARK, [true, true, true, true], MODE_COLOR.soccer if bool(q.done) else Color.WHITE)
		var ic := _icon(str(q.icon)) if str(q.icon) != "" else null
		if ic == null:
			ic = _icon(str(q.mode))
		_tinted(ic, ib.grow(-6.0 - 2.0 if small else -8.0 - 2.0), Color.WHITE if bool(q.done) else MODE_COLOR.get(str(q.mode), MODE_COLOR.any))
	# Two rows, the spare height shared: the words, then the tube with the XP.
	var lh := float(p.size) * 1.12
	var words := lh * (p.lines as Array).size()
	var spare := (inner.size.y - 5.0 - words - 22.0) / 2.0
	var x := ib.end.x + gap
	var y := inner.position.y + spare / 2.0
	for line in p.lines:
		_fit_text(line, Rect2(x, y, float(p.room), lh), 15.0, Color.WHITE, float(p.size) / 15.0, 0.3, HORIZONTAL_ALIGNMENT_LEFT)
		y += lh
	var ty := inner.position.y + words + spare + 5.0 + spare / 2.0
	var tube := Rect2(x, ty, float(p.room) - float(p.xp) - gap, 22.0)
	_outline(tube, 11.0, 2.0, DARK, [true, true, true, true], DARK)
	if float(q.fill) > 0.0:
		var ti := tube.grow(-2.0)
		var fw := ti.size.x * float(q.fill)
		var fc: Color = MODE_COLOR.soccer if bool(q.done) else _accent()
		UiScreen.pill_fill(ci, ti, fw, fc)
	text(display_font(), str(q.count), tube, 14.0, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 1.0, 1.0)
	var sx := tube.end.x + gap
	if small:
		_quest_star(Rect2(sx, ty + 3.0, 16.0, 16.0))
		text(display_font(), str(q.xp), Rect2(sx + 19.0, ty + 4.0, float(p.xp), 14.0), 14.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	else:
		_quest_star(Rect2(sx, ty + 1.0, 20.0, 20.0))
		var xw := text_width(display_font(), str(q.xp), 16.0)
		text(display_font(), str(q.xp), Rect2(sx + 23.0, ty + 3.0, xw + 4.0, 16.0), 16.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
		text(display_font(), Words.t("XP"), Rect2(sx + 26.0 + xw, ty + 5.5, 30.0, 11.0), 11.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	if bool(q.playable):
		var g := Rect2(r.position.x + 42.0, r.end.y - 33.0, 24.0, 24.0)
		_grad_box(g, 12.0, GREEN_TOP, GREEN, INK)
		_tinted(_icon("play"), Rect2(g.get_center() - Vector2(6, 6), Vector2(12, 12)), Color.WHITE)
		_hits.append([r, key])
	if q.get("reroll") is Dictionary:
		var w := float(p.reroll)
		var b := Rect2(inner.end.x - w, inner.get_center().y - 25.0, w, 50.0)
		var rk := "reroll:%s" % str(q.id)
		_hits.append([b.grow(3.0), rk])
		if _press == rk:
			b.position.y += 3.0
		else:
			_outline(Rect2(b.position + Vector2(0, 3), b.size), 12.0, 2.0, DARK, [true, true, true, true], DARK)
		_outline(b, 12.0, 2.0, DARK, [true, true, true, true], Color.WHITE)
		_tinted(_icon("reroll"), Rect2(b.get_center().x - 9.0, b.position.y + 8.2, 18.0, 18.0), DARK)
		var label := str(q.reroll.label)
		var pw := text_width(display_font(), label, 12.0)
		if bool(q.reroll.free):
			_fit_text(label, Rect2(b.position.x, b.position.y + 30.7, w, 12.0), 12.0, DARK, minf(1.0, (w - 10.0) / pw))
		else:
			var cx := b.get_center().x - (pw + 14.0) / 2.0
			ci.draw_texture_rect(_tex.coin, Rect2(cx, b.position.y + 30.7, 12.0, 12.0), false)
			text(display_font(), label, Rect2(cx + 14.0, b.position.y + 30.7, pw + 4.0, 12.0), 12.0, DARK, HORIZONTAL_ALIGNMENT_LEFT)

## .bp-quest__star: the pale gold star edged in the dark blue.
func _quest_star(r: Rect2) -> void:
	var u := r.size.x / 24.0
	var pts := PackedVector2Array()
	for p in [Vector2(12, 2.5), Vector2(14.9, 8.5), Vector2(21.5, 9.3), Vector2(16.6, 13.8), Vector2(17.9, 20.3), Vector2(12, 17), Vector2(6.1, 20.3), Vector2(7.4, 13.8), Vector2(2.5, 9.3), Vector2(9.1, 8.5)]:
		pts.append(r.position + p * u)
	var ring := pts.duplicate()
	ring.append(pts[0])
	ring.append(pts[1])
	ci.draw_polyline(ring, DARK, 2.0 * u, true)
	ci.draw_colored_polygon(pts, GOLD_PALE)

## .bp-quest__icon--character: the head in close-up on the character's own colour.
func _portrait_icon(r: Rect2, id: String, trim: Color) -> void:
	# radial-gradient(circle at 50% 35%, 45% trim, trim 75%).
	var fr := r.grow(-1.0)
	var at := fr.position + Vector2(fr.size.x * 0.5, fr.size.y * 0.35)
	var reach := 0.75 * _far(at - fr.position, fr.size)
	var ring := PackedVector2Array()
	for c in [[fr.position + Vector2(11, 11), PI], [Vector2(fr.end.x - 11, fr.position.y + 11), -PI / 2.0], [fr.end - Vector2(11, 11), 0.0], [Vector2(fr.position.x + 11, fr.end.y - 11), PI / 2.0]]:
		for s in 9:
			var a: float = c[1] + PI / 2.0 * s / 8.0
			ring.append(c[0] + Vector2(cos(a), sin(a)) * 11.0)
	var light := trim.lerp(Color.WHITE, 0.55)
	for i in ring.size():
		var a := ring[i]
		var b := ring[(i + 1) % ring.size()]
		ci.draw_primitive(PackedVector2Array([at, a, b]), PackedColorArray([light, light.lerp(trim, minf(1.0, a.distance_to(at) / reach)), light.lerp(trim, minf(1.0, b.distance_to(at) / reach))]), PackedVector2Array())
	_outline(r, 12.0, 2.0, INK)
	var tex := _load("res://ui/inventory/portraits/%s.png" % id)
	if tex == null:
		return
	# The picture is 30 x 40 in the 40 px box (32 on a small phone), 2.6 times as big about (50%, 40%).
	var box := r.grow(-2.0)
	var full := _contained(tex, Rect2(box.position - box.size * Vector2(0.8, 0.4), box.size * 2.6))
	var k := tex.get_width() / full.size.x
	var src := Rect2((box.position - full.position) * k, box.size * k)
	_textured(ci, tex, box, src, 10.0)

# --- Input ----------------------------------------------------------------------------------------

## What is under `p`: "" nothing.
func _hit(p: Vector2) -> String:
	for pair in [["close", 4.0], ["tab0", 3.0], ["tab1", 3.0]]:
		if (_r[pair[0]] as Rect2).grow(pair[1]).has_point(p):
			return {"close": "close", "tab0": "tab:rewards", "tab1": "tab:challenges"}[pair[0]]
	for kind in ["coins", "gems"]:
		if not _r.has("wallet-" + kind):
			continue
		var w: Rect2 = _r["wallet-" + kind]
		if Rect2(w.end.x - 34.0, w.position.y - 4.0, 38.0, 40.0).has_point(p):
			return "plus:" + kind
	if _r.has("retry"):
		return "retry" if (_r.retry as Rect2).has_point(p) else ""
	if str(model.get("state", "")) != "season":
		return ""
	if tab == "challenges":
		for id in _lists:
			var l: Dictionary = _lists[id]
			if not (l.box as Rect2).has_point(p):
				continue
			var hits: Array = l.hits
			for i in range(hits.size() - 1, -1, -1):
				if (hits[i][0] as Rect2).has_point(p + _list_offset(id)):
					return hits[i][1]
			return "list:" + id
		return ""
	for k in ["offer-buy", "info", "buy"]:
		if _r.has(k) and (_r[k] as Rect2).grow(2.0).has_point(p):
			return k
	if model.get("show") is Dictionary:
		if (_r.action as Rect2).has_point(p):
			return "action"
		if (_r.show as Rect2).has_point(p):
			return "stage"
	var tp := p - _track.position
	if Rect2(Vector2.ZERO, _track.size).has_point(tp):
		for c in _pool:
			if c.col >= 0 and Rect2((c.box as Control).position, (c.box as Control).size).has_point(tp):
				return "card:%d:%s" % [int(c.tier), str(c.track)]
		return "track"
	return ""

func _gui_input(event: InputEvent) -> void:
	if item.is_open:
		item.input(event)
		accept_event()
		return
	if sheet.is_open:
		sheet.input(event)
		accept_event()
		return
	if reveal.is_open:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed and _press == "":
			reveal.tap()
		_press = ""
		accept_event()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var p: Vector2 = event.position
		if event.pressed:
			_down_at = p
			_last = p
			_last_t = Time.get_ticks_msec() / 1000.0
			_press = _hit(p)
			_dragging = false
			_velocity = 0.0
			_down_scroll = scroll_x
			_drag_what = ""
			if _press == "stage" and _pic.visible:
				_drag_what = "stage"
				_preview.dragging = true
				_preview.velocity = 0.0
			elif _press == "track" or _press.begins_with("card:"):
				_drag_what = "track"
			elif tab == "challenges":
				for id in _lists:
					if float(_lists[id].max) > 0.0 and (_lists[id].box as Rect2).has_point(p):
						_drag_what = "list:" + id
						_down_scroll = _lists[id].scroll
						_list_velocity = 0.0
		else:
			var what := _press
			_press = ""
			if _drag_what == "stage":
				_preview.dragging = false
			if not _dragging and what != "" and _hit(p) == what:
				tap(what)
			_dragging = false
			_drag_what = ""
		_place_cards()
		_redraw_all()
		accept_event()
	elif event is InputEventMouseMotion and _press != "":
		var p: Vector2 = event.position
		var now := Time.get_ticks_msec() / 1000.0
		var dt := maxf(1.0 / 240.0, now - _last_t)
		if _drag_what == "track":
			if not _dragging and absf(p.x - _down_at.x) > 8.0:
				_dragging = true
				_press = "track"
			if _dragging:
				var before := scroll_x
				scroll_x = clampf(_down_scroll - (p.x - _down_at.x), 0.0, max_scroll)
				_velocity = lerpf(_velocity, (scroll_x - before) / dt, 0.5)
				_place_cards()
		elif _drag_what.begins_with("list:"):
			var id := _drag_what.substr(5)
			var l: Dictionary = _lists[id]
			var moved := p.x - _down_at.x if id == "weeks" else p.y - _down_at.y
			if not _dragging and absf(moved) > 8.0:
				_dragging = true
				_press = _drag_what
			if _dragging:
				var before: float = l.scroll
				l.scroll = clampf(_down_scroll - moved, 0.0, l.max)
				_list_velocity = lerpf(_list_velocity, (float(l.scroll) - before) / dt, 0.5)
				_list_moving = id
				(l.layer as Control).queue_redraw()
		elif _drag_what == "stage":
			var d := (p.x - _last.x) * 0.012
			_preview.angle += d
			_preview.velocity = clampf(d / maxf(0.008, dt), -20.0, 20.0)
			if _preview.parachute_id != "":
				_preview.tilt = clampf(_preview.tilt + (p.y - _last.y) * 0.012, -0.6, 1.45)
			_dragging = true
		_last = p
		_last_t = now
		accept_event()

## A tap on `what` (_hit's names; dev flags use them too).
func tap(what: String) -> void:
	var name := what.get_slice(":", 0)
	var arg := what.get_slice(":", 1)
	if name == "reveal":
		# Dev flags: the tap that moves an opening (or the new-item screen) on.
		if item.is_open:
			item.tap(arg if arg != "" else "stage")
		else:
			reveal.tap()
		return
	if busy and name in ["card", "action", "buy", "reroll", "offer-buy"]:
		return
	match name:
		"close":
			sound.emit("back")
			closed.emit()
		"tab":
			if arg == tab:
				return
			sound.emit("tab")
			tab = arg
			refresh()
		"plus":
			sound.emit("tap")
			currency.emit(arg)
		"retry":
			sound.emit("tap")
			load_error = ""
			can_use = true
			season_asked.emit({"op": "load"})
			refresh()
		"week":
			sound.emit("tap")
			week = int(arg)
			refresh()
		"card":
			sound.emit("tap")
			_card_tapped(int(arg), what.get_slice(":", 2))
		"action":
			_action_tapped()
		"offer-buy":
			sheet.open({"kind": "premium"})
		"buy":
			sheet.open({"kind": "tiers", "count": 1})
		"info":
			sheet.open({"kind": "odds", "pick": model.show.pick})
		"sheet":
			# Dev flags: a popup's own buttons.
			sheet.tap(arg)
		"quest":
			for q in model.daily.list + model.weekly.list:
				if str(q.id) == what.substr(6) and bool(q.playable):
					sound.emit("tap")
					play_challenge.emit(str(q.mode), str(q.characterId))
					return
		"reroll":
			sound.emit("tap")
			ask({"op": "reroll", "id": what.substr(7)})

## run: one season call at a time.
func ask(op: Dictionary) -> void:
	if busy:
		return
	busy = true
	season_asked.emit(op)

func _card_tapped(tier: int, track: String) -> void:
	for c in _columns():
		if int(c.tier) == tier and c.get(track) is Dictionary and bool(c[track].claimable):
			claim({"tier": tier, "track": track})
			return
	picked = {"tier": tier, "track": track}
	offer_open = false
	refresh()

func _action_tapped() -> void:
	var show: Variant = model.get("show")
	if not (show is Dictionary):
		return
	var a: Dictionary = show.action
	match str(a.action):
		"equip":
			sound.emit("tap")
			equip.emit(a.equip)
			say(str(a.equip.done))
		"claim":
			sound.emit("tap")
			claim({"tier": int(model.show.pick.tier), "track": str(model.show.pick.track)})
		"premium":
			sheet.open({"kind": "premium"})

## Dev (--pass-claim): `granted` shown as if the first claimable card (else tier 1's free one) gave it.
func dev_claim(granted: Array) -> void:
	var pick := {"tier": 1, "track": "free"}
	for c in _columns():
		for track in ["free", "premium"]:
			if c.get(track) is Dictionary and bool(c[track].claimable):
				pick = {"tier": int(c.tier), "track": track}
				break
		if int(c.tier) == int(pick.tier) and pick.track == "free":
			break
	hold_wallet()
	for g in granted:
		var kind := str(g.kind)
		if kind == "coins" or kind == "gems":
			_shown[kind] = maxi(0, int(_shown[kind]) - int(g.amount))
	celebrate(granted, pick)
