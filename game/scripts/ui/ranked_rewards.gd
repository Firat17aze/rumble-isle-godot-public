# Ranked's prizes on the quiet lobby (gameController.ts showRankedPrizes): each one the server paid, then a
# weekly #1's pick. An item comes on the battle pass's new-item screen (PassItem, which borrows this page);
# coins, gems and season rewards on their card (ui/components/rankedResult.ts rankedPrizeCard); the pick of
# another legendary on its own (rankedPrizePick). Models: tools/sim/ranked.ts prizeModel and choiceModel.
class_name RankedRewards
extends UiScreen

signal sound(name: String)
signal sound_amount(name: String, amount: float)
signal equip(item: Dictionary)
## {op: "pick", weekId, id}: the answer comes to picked(); {op: "paid"}: to show_more().
signal asked(op: Dictionary)
signal closed

const CARD_INK := Color("1e2b45")
const MUTED := Color("5f6f86")
const WINDOW := Color("29b8f7")
const LEAVE := 0.18

var sim: SimBridge
var save := {}
var item: PassItem
var _queue: Array = []      # {prize} or {choice}
var _cur := {}
var _bold: FontFile
var _cover: Control
var _t := 0.0               # seconds since this card came
var _clock := 0.0
var _leaving := -1.0
var _press := ""
var _pics := {}
var _busy := false
var _picked_id := ""
var _pick_at := 0.0         # when an option was tapped
var _picked_at := -1.0      # when the pick went through
var _status := ""
var _any_picked := false
var _paid_asked := false

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_cover = Control.new()
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cover)
	item = PassItem.new(self)
	super._ready()

func show_prizes(prizes: Array, choices: Array) -> void:
	for p in prizes:
		_queue.append({"prize": p})
	for c in choices:
		_queue.append({"choice": c})
	_next()

## What a pick paid.
func show_more(prizes: Array) -> void:
	_paid_asked = false
	show_prizes(prizes, [])

func _next() -> void:
	_cur = {}
	_t = 0.0
	_leaving = -1.0
	_busy = false
	_picked_id = ""
	_picked_at = -1.0
	_status = ""
	if _queue.is_empty():
		if _any_picked:
			# The server pays a pick as a prize not shown yet: it comes now, as a new item, once.
			_any_picked = false
			_paid_asked = true
			asked.emit({"op": "paid"})
			return
		closed.emit()
		return
	var one: Dictionary = _queue.pop_front()
	if one.has("prize") and one.prize.get("item") is Dictionary:
		var reward: Dictionary = one.prize.item.duplicate()
		reward["note"] = one.prize.title
		item.queue = [reward]
		if not item.next(_cover):
			_next()
		return
	_cur = one
	if one.has("prize"):
		sound_amount.emit("ranked:prize", 0.7)
	queue_redraw()

func item_closed() -> void:
	_next()

## The server's answer to a pick.
func picked(ok: bool, words: String) -> void:
	if not _cur.has("choice"):
		return
	if ok:
		_status = ""
		_picked_at = _t
		_any_picked = true
		sound_amount.emit("ranked:pick", 0.8)
	else:
		_busy = false
		_picked_id = ""
		_status = words
		sound.emit("tap")
	queue_redraw()

func _process(delta: float) -> void:
	_clock += delta
	if item.is_open:
		item.process(delta)
		return
	if _cur.is_empty():
		return
	_t += minf(delta, 0.05)
	if _picked_at >= 0.0 and _leaving < 0.0 and _t - _picked_at >= (0.0 if _still() else 0.45):
		_leaving = _t
	if _leaving >= 0.0 and (_still() or _t - _leaving >= LEAVE):
		_next()
	queue_redraw()

func _still() -> bool:
	return bool(GameSettings.get_value("reducedMotion"))

# --- Input ----------------------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	accept_event()
	if item.is_open:
		item.input(event)
		return
	if _cur.is_empty() or _leaving >= 0.0:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_press = _hit(event.position)
		else:
			var was := _press
			_press = ""
			if was != "" and _hit(event.position) == was:
				tap(was)

func _hit(p: Vector2) -> String:
	if _cur.has("prize"):
		return "go" if _card_boxes().go.has_point(p) else ""
	var b := _pick_boxes()
	if (b.later as Rect2).has_point(p):
		return "later"
	for i in b.options.size():
		if (b.options[i] as Rect2).has_point(p):
			return "option:%d" % i
	return ""

## "go", "later", "option:N"; in the new-item screen what PassItem.tap takes.
func tap(what: String) -> void:
	if item.is_open:
		item.tap(what)
		return
	if _cur.is_empty() or _leaving >= 0.0 or _busy:
		return
	if what == "go" and _cur.has("prize"):
		sound.emit("tap")
		_leaving = _t
	elif what == "later" and _cur.has("choice"):
		# The pick stays on the server for another day; so do the ones after it.
		_queue = _queue.filter(func(q: Dictionary) -> bool: return not q.has("choice"))
		_leaving = _t
	elif what.begins_with("option:") and _cur.has("choice"):
		var c: Dictionary = _cur.choice
		var id := "gems"
		if str(c.gems) == "":
			var o: Dictionary = c.options[int(what.substr(7))]
			if o.owned:
				return
			id = str(o.id)
		_busy = true
		_picked_id = id
		_pick_at = _t
		_status = str(c.sending)
		asked.emit({"op": "pick", "weekId": c.weekId, "id": id})

# --- Where things are (the CSS grid's boxes) --------------------------------------------------------

## The prize card: the tag over its top edge, the window, the name, the line, Collect.
func _card_boxes() -> Dictionary:
	var w := minf(size.x * 0.92, 360.0)
	var show_h := maxf(110.0, minf((w - 36.0) * 9.0 / 16.0, size.y * 0.4))
	var lines := wrap_text(_bold, str(_cur.prize.lines), 13.0, w - 36.0)
	var h := 23.0 + show_h + 8.0 + 29.0 + 8.0 + 19.0 * lines.size() + 8.0 + 46.0 + 16.0
	var card := Rect2((size - Vector2(w, h)) / 2.0, Vector2(w, h))
	var show := Rect2(card.position + Vector2(18, 23), Vector2(w - 36.0, show_h))
	var go_w := maxf(180.0, text_width(display_font(), str(_cur.prize.go), 19.0) + 48.0)
	return {"card": card, "show": show, "name": Rect2(card.position.x, show.end.y + 8.0, w, 29.0), "lines": lines,
		"line_y": show.end.y + 45.0, "go": Rect2(size.x / 2.0 - go_w / 2.0, card.end.y - 62.0, go_w, 46.0)}

func _pick_boxes() -> Dictionary:
	var c: Dictionary = _cur.choice
	var w := minf(size.x * 0.94, 560.0)
	var gems := str(c.gems) != ""
	var n := 1 if gems else (c.options as Array).size()
	var ow := (w - 36.0 - 16.0 - 10.0 * (n - 1)) / n
	var win := Vector2(ow - 12.0, maxf(72.0, minf((ow - 12.0) / 1.6, size.y * 0.26)))
	var oh := 8.0 + (96.0 if gems else win.y) + 6.0 + 19.0 + 10.0
	var ask := wrap_text(_bold, str(c.ask), 15.0, w - 36.0)
	var status_h := 26.6 if _status != "" else 0.0
	var h := 23.0 + 22.0 * ask.size() + 8.0 + oh + 16.0 + status_h + 8.0 + 36.0 + 16.0
	var card := Rect2((size - Vector2(w, h)) / 2.0, Vector2(w, h))
	var tray := Rect2(card.position + Vector2(18, 23.0 + 22.0 * ask.size() + 8.0), Vector2(w - 36.0, oh + 16.0))
	var options: Array[Rect2] = []
	for i in n:
		options.append(Rect2(tray.position + Vector2(8.0 + i * (ow + 10.0), 8.0), Vector2(ow, oh)))
	var lw := text_width(_bold, str(c.later), 14.0) + 36.0
	return {"card": card, "ask": ask, "tray": tray, "options": options, "window": win, "status_y": tray.end.y + 8.0,
		"later": Rect2(size.x / 2.0 - lw / 2.0, card.end.y - 52.0, lw, 36.0)}

# --- Drawing --------------------------------------------------------------------------------------

func _draw() -> void:
	if _cur.is_empty() or item.is_open:
		# (Waiting for the next one: the veil stays.)
		if _paid_asked:
			draw_rect(Rect2(Vector2.ZERO, size), Color8(8, 30, 66, 242))
		return
	ci = self
	var a := 1.0
	if _leaving >= 0.0 and not _still():
		a = 1.0 - ease_in(clampf((_t - _leaving) / LEAVE, 0.0, 1.0))
	draw_rect(Rect2(Vector2.ZERO, size), Color(Color8(8, 30, 66), 0.949 * a))
	var e := 1.0 if _still() else bezier(clampf(_t / 0.38, 0.0, 1.0), 0.22, 1.2, 0.36, 1.0)
	var ca := a * clampf(e, 0.0, 1.0)
	set_xf(Transform2D(0.0, Vector2(0, 18.0 * (1.0 - e))))
	if _cur.has("prize"):
		_draw_card(_cur.prize, ca)
	else:
		_draw_pick(_cur.choice, ca)
	set_xf(Transform2D.IDENTITY)

## .rr-prize__badge on the card's top edge.
func _badge(words: String, card: Rect2, a: float) -> void:
	var w := text_width(display_font(), Words.upper(words), 15.0) + 34.0
	var r := Rect2(card.get_center().x - w / 2.0, card.position.y - 14.0, w, 29.0)
	round_rect(r, 10.0, Color(1, 1, 1, a))
	round_rect(r.grow(-3.0), 7.0, Color(Color("1f6cd1"), a))
	text(display_font(), Words.upper(words), r, 15.0, Color(1, 1, 1, a))

func _draw_card(p: Dictionary, a: float) -> void:
	var b := _card_boxes()
	round_rect(b.card, 22.0, Color(1, 1, 1, a))
	_badge(str(p.title), b.card, a)
	var show: Rect2 = b.show
	round_rect(show, 16.0, Color(WINDOW, a))
	if p.emblem is Dictionary:
		RankEmblem.draw(self, p.emblem, show.get_center(), 150.0, a)
	else:
		# rr-float-in: .5 s after .16, from 10 px above.
		var f := 1.0 if _still() else ease_out(clampf((_t - 0.16) / 0.5, 0.0, 1.0))
		var xf := base_xf
		set_xf(xf * Transform2D(0.0, Vector2(0, -10.0 * (1.0 - f))))
		if str(p.money) != "":
			var pad := Vector2(show.size.x * 0.08, show.size.x * 0.06)
			_contain(_money(str(p.money)), Rect2(show.position + pad, show.size - pad * 2.0), a * f)
		elif p.visual is Dictionary:
			_visual(p.visual, show, 16.0, false, a * f)
		set_xf(xf)
		if str(p.rarity) != "":
			_rarity(str(p.rarity), str(p.rarityName), show, a)
	text(_bold, str(p.name), b.name, 20.0, Color(CARD_INK, a))
	for i in b.lines.size():
		text(_bold, b.lines[i], Rect2(b.card.position.x, float(b.line_y) + 19.0 * i, b.card.size.x, 19.0), 13.0, Color(MUTED, a))
	var go: Rect2 = b.go
	var down := _press == "go"
	if down:
		go.position.y += 3.0
	round_rect(Rect2(go.position + Vector2(0, 1.0 if down else 4.0), go.size), 14.0, Color(Color("3f9a43"), a))
	round_rect(go, 14.0, Color(Color("5cc55a"), a))
	text(display_font(), str(p.go), go, 19.0, Color(1, 1, 1, a))

func _draw_pick(c: Dictionary, a: float) -> void:
	var b := _pick_boxes()
	round_rect(b.card, 22.0, Color(1, 1, 1, a))
	_badge(str(c.title), b.card, a)
	for i in b.ask.size():
		text(_bold, b.ask[i], Rect2(b.card.position.x, b.card.position.y + 23.0 + 22.0 * i, b.card.size.x, 22.0), 15.0, Color(CARD_INK, a))
	round_rect(b.tray, 16.0, Color(Color("eef3f8"), a))
	var gems := str(c.gems) != ""
	var base := base_xf
	for i in b.options.size():
		var r: Rect2 = b.options[i]
		var o: Dictionary = {} if gems else c.options[i]
		var id := "gems" if gems else str(o.id)
		var k := 0.96 if _press == "option:%d" % i and not _busy and not bool(o.get("owned", false)) else 1.0
		if id == _picked_id and not _still():
			var u := clampf((_t - _pick_at) / 0.38, 0.0, 1.0)
			k = lerpf(1.0, 1.22, bezier(u / 0.4, 0.22, 1.0, 0.36, 1.0)) if u < 0.4 else lerpf(1.22, 1.0, bezier((u - 0.4) / 0.6, 0.22, 1.0, 0.36, 1.0))
		var oa := a * (0.5 if bool(o.get("owned", false)) else 1.0)
		set_xf(base * ResultsScreen._about(r.get_center(), Vector2.ONE * k))
		round_rect(r, 14.0, Color(1, 1, 1, oa))
		if gems:
			_contain(_money("gems"), Rect2(r.get_center().x - 48.0, r.position.y + 8.0, 96.0, 96.0), oa)
		else:
			var win := Rect2(r.position + Vector2(6, 8), b.window)
			round_rect(win, 10.0, Color(WINDOW, oa))
			_visual(o, win, 10.0, true, oa)
			_rarity("legendary", str(o.rarityName), win, oa)
		text(_bold, str(c.gems) if gems else fit_text(_bold, str(o.name), 13.0, r.size.x - 8.0), Rect2(r.position.x, r.end.y - 29.0, r.size.x, 19.0), 13.0, Color(CARD_INK, oa))
		if bool(o.get("owned", false)):
			var w := text_width(_bold, str(o.ownedName), 10.0) + 12.0
			var tag := Rect2(r.end.x - 6.0 - w, r.position.y + 6.0, w, 17.0)
			round_rect(tag, 8.5, Color(CARD_INK, oa))
			text(_bold, str(o.ownedName), tag, 10.0, Color(1, 1, 1, oa))
		set_xf(base)
	if _status != "":
		text(_bold, _status, Rect2(b.card.position.x, b.status_y, b.card.size.x, 18.6), 12.5, Color(MUTED, a))
	round_rect(b.later, 12.0, Color(Color("eef3f8"), a))
	text(_bold, str(c.later), b.later, 14.0, Color(CARD_INK, a))

func _rarity(rarity: String, words: String, win: Rect2, a: float) -> void:
	var w := text_width(_bold, Words.upper(words), 10.0, 0.6) + 14.0
	var r := Rect2(win.position + Vector2(6, 6), Vector2(w, 17.0))
	round_rect(r, 8.5, Color(Color("f48a17") if rarity == "legendary" else Color("9b4dff"), a))
	text(_bold, Words.upper(words), Rect2(r.position.x + 7.0, r.position.y, w, 17.0), 10.0, Color(1, 1, 1, a), HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, INK, 0.6)

## An item in its window: an effect's scene fills it, a dance's square tile and a parachute stand in it whole.
func _visual(o: Dictionary, win: Rect2, rad: float, small: bool, a: float) -> void:
	var id := str(o.id)
	match str(o.type):
		"elimination-effect":
			var tex := _pic("res://ui/effects/%s.webp" % id)
			if tex:
				rounded_pic(tex, win, rad, a)
		"emote":
			var tex := _pic("res://ui/emotes/%s/%s.png" % [str(save.get("characterId", "rex")), id])
			if tex == null:
				tex = _pic("res://ui/emotes/rex/%s.png" % id)
			if tex:
				var side := win.size.y - (32.0 if small else 20.0)
				rounded_pic(tex, Rect2(win.get_center().x - side / 2.0, win.position.y + (26.0 if small else 10.0), side, side), 8.0 if small else 12.0, a)
		_:
			var tex := _pic("res://ui/parachutes-top/%s.png" % id)
			if tex:
				var pad := Vector2(win.size.x * 0.08, 26.0 if small else win.size.x * 0.06)
				_contain(tex, Rect2(win.position + pad, win.size - pad - Vector2(pad.x, 6.0 if small else pad.y)), a)

func _money(kind: String) -> Texture2D:
	return _pic("res://ui/ranked/%s.svg" % ("coin" if kind == "coins" else "gem"))

func _contain(tex: Texture2D, box: Rect2, a: float) -> void:
	if tex == null:
		return
	var k := minf(box.size.x / tex.get_width(), box.size.y / tex.get_height())
	var sz := tex.get_size() * k
	ci.draw_texture_rect(tex, Rect2(box.get_center() - sz / 2.0, sz), false, Color(1, 1, 1, a))

func _pic(path: String) -> Texture2D:
	if not _pics.has(path):
		_pics[path] = load(path) if ResourceLoader.exists(path) else null
	return _pics[path]

# --- What PassItem borrows from the pass (PassScreen's own, for the same words and pictures) --------

func layout() -> void:
	if _cover:
		_cover.size = size
	if item and item.is_open:
		item.layout()

func now() -> float:
	return _clock

func say(_words: String) -> void:
	pass   # (the lobby shows it worn)

func _picture(art: Dictionary) -> Texture2D:
	var id := str(art.id)
	match str(art.k):
		"character":
			return _pic("res://ui/inventory/portraits/%s.png" % id)
		"skin", "parts":
			return _pic("res://ui/weapons/skins/%s.png" % id)
		"parachute":
			return _pic("res://ui/parachutes/%s.png" % id)
		"effect":
			return _pic("res://ui/effects/%s.webp" % id)
		"dance":
			return _pic("res://ui/emotes/%s/%s.png" % [str(save.get("characterId", "rex")), id])
	return null

func _wrap(words: String, font_px: float, width: float) -> Array:
	return Array(wrap_text(display_font(), words, font_px, width))

func _widest(lines: Array, font_px: float) -> float:
	var w := 0.0
	for line in lines:
		w = maxf(w, text_width(display_font(), line, font_px))
	return w

func _fit_text(words: String, box: Rect2, font_px: float, color: Color, k := 1.0) -> void:
	text(display_font(), words, box, font_px * k, color)

## The rarity's ribbon: a coloured edge, ink behind the word, leaning 7 degrees.
func _tag(at: Vector2, word: String, _rest: String, rarity: String, fpx: float, h: float, pad: Vector2, stripe: float, ls: float, a := 1.0) -> void:
	var tag: Array = ShopScreen.TAG.get(rarity, ShopScreen.TAG.common)
	word = Words.upper(word)
	var ww := text_width(display_font(), word, fpx, fpx * ls)
	var w := pad.x + ww + pad.y
	var k := tan(deg_to_rad(-7.0))
	var cy := at.y + h / 2.0
	var xf := base_xf
	set_xf(xf * Transform2D(Vector2(1.0, 0.0), Vector2(k, 1.0), Vector2(-k * cy, 0.0)))
	round_rect(Rect2(at, Vector2(stripe + 8.0, h)), 5.0, Color(Color(tag[0]), a))
	round_rect(Rect2(at.x + stripe, at.y, w - stripe, h), 5.0, Color(INK, a))
	ci.draw_rect(Rect2(at.x + stripe, at.y, 6.0, h), Color(INK, a))
	text(display_font(), word, Rect2(at.x + pad.x, at.y, ww + 4.0, h), fpx, Color(Color(tag[1]), a), HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, INK, fpx * ls)
	set_xf(xf)
