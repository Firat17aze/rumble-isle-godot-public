# A claimed chest or crate opening over the battle pass (battlePass.ts openChest / openCrateReveal,
# battle-pass.css .bp-reveal, .bp-show3d, .bp-sum3d): the pass under the season's deep tint, the 3D
# chest (ChestStage runs live's own opening), and the words over it.
#   chest   the rarity's tag; it drops, shakes, bursts; "+N" rises out of it; "Tap to collect"
#   crate   its ribbon and name, a red bubble with what is still inside; opened, each thing comes out
#           on a tap (parts weld their gun and fill its bar, coins and gems count up), then everything
#           together
# A tap skips ahead, then collects: the coins and gems fly to the wallet (PassScreen).
# Sizes are the stylesheet's, in CSS px.
class_name PassReveal
extends RefCounted

const GOLD := Color("ffd23f")
const GREEN := Color("3dbb2f")
const BUBBLE := Color("ff4a3d")

var s: PassScreen
## passCelebrate's chest or crate ({} none), and which.
var d := {}
var crate := false
var is_open := false
## "drop" | "shake" | "open" | "ready" | "loot" | "summary"
var step := ""

var _stage: ChestStage
var _root: Control
var _tint: ColorRect
var _pic: TextureRect
var _mat: ShaderMaterial
var _words: Control
var _t := 0.0
var _opened := 0.0
var _step_at := 0.0
var _ready_at := INF
## The thing out of the crate now, its count, and when its parts last landed / built / turned to coins.
var _index := -1
var _done := 0
var _bump_at := -10.0
var _built_at := INF
var _owned_at := INF
var _loot_at := 0.0
var _bar := {"from": 0.0, "to": 0.0, "at": -10.0}

func _init(screen: PassScreen) -> void:
	s = screen

static func pulse(at: float) -> float:
	var p := fmod(maxf(0.0, at) / 1.2, 1.0)
	return lerpf(1.0, 0.55, UiScreen.ease_in_out(1.0 - absf(2.0 * p - 1.0)))

## Gets the chests ready while the pass is open (live: warmChestOpening, once the page is up).
func warm() -> void:
	if _stage != null:
		return
	_stage = ChestStage.new(s.sim)
	_stage.size = Vector2i(4, 4)
	s.add_child(_stage)
	_stage.stepped.connect(_stepped)
	_stage.ticked.connect(_ticked)
	_stage.built.connect(_on_built)
	_stage.converted.connect(_on_converted)
	_stage.warm()

func release() -> void:
	if _stage != null:
		_stage.release()
		_stage.queue_free()
		_stage = null

func open(layer: Control, shown: Dictionary, is_crate: bool) -> void:
	warm()
	d = shown
	crate = is_crate
	is_open = true
	step = "drop"
	_opened = _t
	_step_at = _t
	_ready_at = INF
	_index = -1
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.modulate.a = 0.0
	layer.add_child(_root)
	_tint = ColorRect.new()
	_tint.color = Color(s.deep(), 0.88)
	_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_tint)
	_pic = TextureRect.new()
	_pic.texture = _stage.get_texture()
	_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pic.stretch_mode = TextureRect.STRETCH_SCALE
	_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://shaders/chest_composite.gdshader")
	_pic.material = _mat
	_root.add_child(_pic)
	_words = Control.new()
	_words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_words.draw.connect(_draw)
	_root.add_child(_words)
	layout()
	_stage.open(d.open)

func close() -> void:
	if not is_open:
		return
	is_open = false
	step = ""
	_stage.close()
	_stage.size = Vector2i(4, 4)
	_root.queue_free()
	_root = null
	_words = null
	_pic = null
	d = {}

func layout() -> void:
	if _root == null:
		return
	for c in [_root, _tint, _pic, _words]:
		c.size = s.size
	_stage.set_page(s.size, s.ui_scale)
	_place()

func _vmin() -> float:
	return minf(s.size.x, s.size.y) / 100.0

## .bp-reveal__drop: where the chest stands (its picture is square), and the loot's places.
func _place() -> void:
	var v := _vmin()
	var size := s.size
	var want: Rect2
	if step == "loot" or step == "summary":
		# At the foot of the screen, small: its width goes there in 260 ms, its place at once.
		var w := minf(22.0 * v, 130.0)
		var u := clampf((_t - _loot_at) / 0.26, 0.0, 1.0)
		w = lerpf(_full_width(), w, UiScreen.ease_out(u))
		want = Rect2(size.x / 2.0 - w / 2.0, size.y - 2.0 * v - w, w, w)
	else:
		var w := _full_width()
		want = Rect2(size.x / 2.0 - w / 2.0, (size.y - w) / 2.0 + 8.0 * v, w, w)
	_stage.anchor = want
	if step == "summary":
		var slots: Array[Rect2] = []
		for slot in _slots():
			slots.append(slot.area)
		_stage.areas = slots
	else:
		var one: Array[Rect2] = [Rect2(size * Vector2(0.07, 0.13), size * Vector2(0.86, 0.52))]
		_stage.areas = one

func _full_width() -> float:
	var v := _vmin()
	if not crate:
		return minf(42.0 * v, 230.0)
	return minf(40.0 * v, 230.0) if str(d.kind) == "supply" else minf(52.0 * v, 300.0)

## .bp-sum3d__slot: side by side, the middle ones highest; each {rect, area, entry}.
func _slots() -> Array:
	var size := s.size
	var loot: Array = d.loot
	var n := loot.size()
	var row := Rect2(size * Vector2(0.05, 0.10), size * Vector2(0.90, 0.56))
	var gap := 0.04 * size.x
	var w := minf(minf(200.0, 0.22 * size.x), (row.size.x - gap * (n - 1)) / n)
	var x := row.get_center().x - (w * n + gap * (n - 1)) / 2.0
	var out: Array = []
	for i in n:
		var lift := 0.0
		if (n == 3 and i == 1) or (n == 4 and (i == 1 or i == 2)) or (n == 5 and i == 2):
			lift = -0.05
		elif n == 3 or (n == 4 and (i == 0 or i == 3)):
			lift = 0.08
		var r := Rect2(x + i * (w + gap), row.position.y + lift * row.size.y, w, row.size.y)
		var note_h := 18.0 if bool(loot[i].end.done) else 16.0
		out.append({"rect": r, "entry": loot[i], "area": Rect2(r.position, Vector2(w, r.size.y - 33.0 - note_h)), "note_h": note_h})
	return out

func process(delta: float) -> void:
	_t += delta
	if not is_open:
		return
	_root.modulate.a = UiScreen.ease_out(clampf((_t - _opened) / 0.18, 0.0, 1.0))
	_mat.set_shader_parameter("fade", _root.modulate.a)
	_place()
	_stage.step(delta)
	if is_open:
		_words.queue_redraw()

# --- The beats ------------------------------------------------------------------------------------

func _stepped(to: String) -> void:
	_set_step(to)

## setRevealStep: never back.
func _set_step(to: String) -> void:
	if not is_open or step in ["ready", "loot", "summary"] or (step == "open" and to != "ready"):
		return
	if crate and to == "ready":
		_next_loot()
		return
	if to == step:
		return
	step = to
	_step_at = _t
	if to == "ready":
		_ready_at = _t
		_stage.act({"op": "cue", "sound": "done" if str(d.currency) == "gems" else "coins-done"})

## A tap: before the chest has opened it opens at once; open, the next thing; then it is collected.
func tap() -> void:
	if not is_open or not _stage.running or _t - _opened < 0.05:
		return
	match step:
		"drop", "shake":
			# (The stage charges and opens by itself at its own times; a tap opens it now.)
			_stage.act({"op": "open"})
			_set_step("open")
		"open":
			_set_step("ready")
		"loot":
			_next_loot()
		_:
			s.reveal_collected(self)

## showLoot.
func _next_loot() -> void:
	if _stage.busy:
		_stage.act({"op": "finish"})
		return
	var loot: Array = d.loot
	if _index + 1 >= loot.size():
		_stage.act({"op": "clear"})
		step = "summary"
		_step_at = _t
		_index = loot.size()
		_place()
		var items: Array = []
		for entry in loot:
			items.append(entry.end.spec)
		_stage.act({"op": "pop", "rarity": d.open.rarity, "rect": [0.0, 0.0, s.size.x, s.size.y]})
		_stage.act({"op": "summary", "items": items})
		return
	if _index < 0:
		_loot_at = _t
	_index += 1
	step = "loot"
	_step_at = _t
	_done = 0
	_bump_at = -10.0
	_built_at = INF
	_owned_at = INF
	var entry: Dictionary = loot[_index]
	_place()
	if str(entry.kind) == "parts":
		var p := _part(entry)
		_bar = {"from": p, "to": p, "at": -10.0}
		var spec := {"kind": "parts", "skin": entry.skin, "before": entry.before, "amount": entry.amount, "need": entry.need, "rarity": entry.tone}
		if entry.has("spareCoins"):
			spec["spareCoins"] = entry.spareCoins
		_stage.act({"op": "loot", "spec": spec})
	else:
		_stage.act({"op": "loot", "spec": {"kind": entry.kind, "amount": entry.amount}})

func _entry() -> Dictionary:
	return d.loot[_index] if is_open and crate and _index >= 0 and _index < d.loot.size() else {}

func _have(entry: Dictionary) -> int:
	return int(entry.need) if entry.has("spareCoins") else mini(int(entry.need), int(entry.before) + _done)

func _part(entry: Dictionary) -> float:
	return float(_have(entry)) / float(entry.need)

func _ticked(done: int) -> void:
	_done = done
	_bump_at = _t
	var entry := _entry()
	if not entry.is_empty() and str(entry.kind) == "parts":
		_bar = {"from": _bar_now(), "to": _part(entry), "at": _t}

func _bar_now() -> float:
	return lerpf(float(_bar.from), float(_bar.to), UiScreen.bezier(clampf((_t - float(_bar.at)) / 0.22, 0.0, 1.0), 0.3, 1.4, 0.5, 1.0))

func _on_built() -> void:
	_built_at = _t
	s.sound.emit("new-item")

func _on_converted() -> void:
	_owned_at = _t
	s.sound.emit("purchase")

## .bp-reveal__prize's box: where a chest's coins fly from.
func prize_rect() -> Rect2:
	var w := 58.0 + s.text_width(UiScreen.display_font(), str(d.value), 54.0)
	return Rect2(s.size.x / 2.0 - w / 2.0, s.size.y / 2.0 - 27.0 - 25.0 * _vmin(), w, 54.0)

# --- The words ------------------------------------------------------------------------------------

func _say(words: String, r: Rect2, px: float, align: HorizontalAlignment, ring := 1.0, drop := 1.0, a := 1.0) -> void:
	s.text(UiScreen.display_font(), words, r, px, Color(1, 1, 1, a), align, ring, drop, Color(UiScreen.INK, a))

## A pop about `at`: [alpha, transform], keyframes from (`dy`, `k`) on the pass's spring.
static func _enter(at: Vector2, since: float, seconds: float, dy: float, k: float) -> Array:
	var e := UiScreen.bezier(clampf(since / seconds, 0.0, 1.0), 0.2, 1.5, 0.4, 1.0)
	var sc := lerpf(k, 1.0, e)
	return [clampf(e, 0.0, 1.0), PassScreen._about(at, Transform2D(0.0, Vector2(sc, sc), 0.0, Vector2(0.0, lerpf(dy, 0.0, e))))]

func _draw() -> void:
	if not is_open or _words == null:
		return
	s.ci = _words
	s.set_xf(Transform2D.IDENTITY)
	if crate:
		_draw_crate()
	else:
		_draw_chest()
	s.set_xf(Transform2D.IDENTITY)

func _draw_chest() -> void:
	var v := _vmin()
	var f := UiScreen.display_font()
	var mid := s.size.x / 2.0
	# The rarity on a tag in its colour.
	var word := Words.upper(str(d.rarity))
	var w := s.text_width(f, word, 20.0) + 32.0
	var tag := Rect2(mid - w / 2.0, 5.0 * v, w, 34.0)
	s._outline(tag, 10.0, 2.0, UiScreen.INK, [true, true, true, true], PassScreen.RARITY.get(str(d.tone), PassScreen.RARITY.common))
	s.text(f, word, Rect2(tag.position + Vector2(0, 5), Vector2(w, 22)), 20.0, Color.WHITE)
	if step == "open" or step == "ready":
		# bp-prize-rise: up out of the chest, 520 ms.
		var r := prize_rect()
		if step == "open":
			var e := UiScreen.bezier(clampf((_t - _step_at) / 0.52, 0.0, 1.0), 0.2, 1.5, 0.4, 1.0)
			var k := lerpf(0.3, 1.0, e)
			s.set_xf(PassScreen._about(r.get_center(), Transform2D(0.0, Vector2(k, k), 0.0, Vector2(0.0, lerpf(18.0 * v, 0.0, e)))))
		s.ci.draw_texture_rect(s._tex["gem" if str(d.currency) == "gems" else "coin"], Rect2(r.position + Vector2(0, 2), Vector2(50, 50)), false)
		_say(str(d.value), Rect2(r.position.x + 58.0, r.position.y, r.size.x, 54.0), 54.0, HORIZONTAL_ALIGNMENT_LEFT, 3.0, 2.0)
		s.set_xf(Transform2D.IDENTITY)
	if step == "ready":
		_say(str(d.hint), Rect2(0, s.size.y - 4.0 * v - 21.0, s.size.x, 21.0), 18.0, HORIZONTAL_ALIGNMENT_CENTER, 1.0, 1.0, pulse(_t - _ready_at))

func _draw_crate() -> void:
	var hints: Dictionary = d.hints
	var loot: Array = d.loot
	match step:
		"loot":
			_draw_loot(_entry())
			_hint(str(hints.all if _index + 1 >= loot.size() else hints.next))
		"summary":
			_title(str(d.rarity), str(d.tone), str(d.name), _t - _step_at)
			_draw_summary()
			_hint(str(hints.collect))
		_:
			_title(str(d.rarity), str(d.tone), str(d.name), _t - _opened)
	var left := loot.size() - maxi(0, _index + 1)
	if step != "drop" and step != "summary" and left > 0:
		# What is still inside, on a red bubble at the crate's corner.
		var a := _stage.anchor
		var w := maxf(38.0, s.text_width(UiScreen.display_font(), str(left), 22.0) + 16.0)
		var b := Rect2(a.end.x - 0.02 * a.size.x - w, a.position.y + 0.06 * a.size.y, w, 38.0)
		s._outline(Rect2(b.position + Vector2(0, 3), b.size), 19.0, 2.0, UiScreen.INK, [true, true, true, true], UiScreen.INK)
		s._outline(b, 19.0, 2.0, UiScreen.INK, [true, true, true, true], BUBBLE)
		s.text(UiScreen.display_font(), str(left), b, 22.0, Color.WHITE)

func _hint(words: String) -> void:
	_say(words, Rect2(0, s.size.y - maxf(10.0, s.safe_bottom) - 17.0, s.size.x - maxf(16.0, s.safe_right), 17.0), 15.0, HORIZONTAL_ALIGNMENT_RIGHT)

## .bp-show3d__title: the ribbon (15 px) and the name, centred at the top, dropping in.
func _title(rarity: String, tone: String, name: String, since: float) -> void:
	var px := clampf(7.0 * _vmin(), 24.0, 34.0)
	var f := UiScreen.display_font()
	name = Words.upper(name)
	var nw := s.text_width(f, name, px)
	var rw := 0.0
	if rarity != "":
		rw = s.text_width(f, Words.upper(rarity), 15.0, 0.75) + 25.5
	var total := nw + (rw + 12.0 if rarity != "" else 0.0)
	var h := maxf(px, 24.75 if rarity != "" else 0.0)
	var r := Rect2(s.size.x / 2.0 - total / 2.0, maxf(10.0, 3.5 * _vmin()), total, h)
	var e := _enter(r.get_center(), since, 0.36, -30.0, 0.6)
	var k := minf(1.0, (s.size.x - 24.0) / total)
	s.set_xf((e[1] as Transform2D) * PassScreen._about(r.get_center(), Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO)))
	if rarity != "":
		s._tag(Vector2(r.position.x + 2.0, r.position.y + (h - 24.75) / 2.0), rarity, "", tone, 15.0, 24.75, Vector2(14.25, 11.25), 5.1, 0.05, e[0])
		r.position.x += rw + 12.0
	_say(name, Rect2(r.position.x, r.position.y, nw + 8.0, h), px, HORIZONTAL_ALIGNMENT_LEFT, 2.0, 1.0, e[0])
	s.set_xf(Transform2D.IDENTITY)

func _draw_loot(entry: Dictionary) -> void:
	if entry.is_empty():
		return
	var v := _vmin()
	var f := UiScreen.display_font()
	var since := _t - _step_at
	_title(str(entry.get("rarity", "")), str(entry.tone), str(entry.name), since)
	var mid := s.size.x / 2.0
	var foot := s.size.y - minf(22.0 * v, 130.0)
	if str(entry.kind) != "parts":
		# The count climbing as they fly in.
		var value := "+" + ShopScreen._fmt(_done)
		var w := 52.0 + s.text_width(f, value, 46.0)
		var r := Rect2(mid - w / 2.0, foot - 4.0 * v - 46.0, w, 46.0)
		_amount(r, "gem" if str(entry.kind) == "gems" else "coin", value, _enter(r.get_center(), since - 0.12, 0.36, 30.0, 0.7))
		return
	if _owned_at == INF:
		_meter(entry, since, foot - 4.0 * v)
	if _built_at != INF:
		# Built: the green check stamped beside the gun.
		var side := clampf(16.0 * v, 56.0, 76.0)
		var b := Rect2(s.size.x * 0.91 - side, s.size.y * 0.22, side, side)
		var e := UiScreen.bezier(clampf((_t - _built_at) / 0.42, 0.0, 1.0), 0.2, 1.8, 0.4, 1.0)
		var k := lerpf(2.4, 1.0, e)
		s.set_xf(PassScreen._about(b.get_center(), Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO)))
		_check(b, 3.0, 15.0, clampf(e, 0.0, 1.0), 4.0)
		s.set_xf(Transform2D.IDENTITY)
	if _owned_at != INF:
		# Already theirs: a check and the coins the parts became.
		var have := str(entry.have)
		var hw := 36.0 + s.text_width(f, have, 20.0)
		var value := str(entry.spare)
		var aw := 52.0 + s.text_width(f, value, 46.0)
		var r := Rect2(mid - (hw + 14.0 + aw) / 2.0, foot - 3.0 * v - 46.0, hw + 14.0 + aw, 46.0)
		var e := _enter(r.get_center(), _t - _owned_at, 0.38, 30.0, 0.7)
		s.set_xf(e[1])
		_check(Rect2(r.position + Vector2(0, 8), Vector2(30, 30)), 2.0, 7.0, e[0])
		_say(have, Rect2(r.position.x + 36.0, r.position.y, hw, 46.0), 20.0, HORIZONTAL_ALIGNMENT_LEFT, 1.0, 1.0, e[0])
		_amount(Rect2(r.end.x - aw, r.position.y, aw, 46.0), "coin", value, e)
		s.set_xf(Transform2D.IDENTITY)

func _amount(r: Rect2, token: String, value: String, e: Array) -> void:
	s.set_xf(e[1])
	s.ci.draw_texture_rect(s._tex[token], Rect2(r.position + Vector2(0, 1), Vector2(44, 44)), false, Color(1, 1, 1, e[0]))
	_say(value, Rect2(r.position.x + 52.0, r.position.y, r.size.x, r.size.y), 46.0, HORIZONTAL_ALIGNMENT_LEFT, 2.0, 1.0, e[0])
	s.set_xf(Transform2D.IDENTITY)

## .bp-show3d__meter: the cog and how many parts, and the skin's bar filling with each one.
func _meter(entry: Dictionary, since: float, bottom: float) -> void:
	var f := UiScreen.display_font()
	var badge := 34.0 + s.text_width(f, str(entry.badge), 30.0)
	var bar := minf(340.0, 0.44 * s.size.x)
	var w := badge + 12.0 + bar
	var r := Rect2(s.size.x / 2.0 - w / 2.0, bottom - 30.0, w, 30.0)
	var e := _enter(r.get_center(), since - 0.12, 0.36, 30.0, 0.7)
	var a: float = e[0]
	var xf: Transform2D = e[1]
	if a <= 0.0:
		return
	# bp-show3d-bump on each part: 1.35 at 40% of 220 ms.
	var bt := (_t - _bump_at) / 0.22
	var k := 1.0
	if bt >= 0.0 and bt < 1.0:
		k = lerpf(1.0, 1.35, UiScreen.ease_out(bt / 0.4)) if bt < 0.4 else lerpf(1.35, 1.0, UiScreen.ease_out((bt - 0.4) / 0.6))
	s.set_xf(xf * PassScreen._about(Vector2(r.position.x + badge / 2.0, r.get_center().y), Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO)))
	_gear(Rect2(r.position, Vector2(30, 30)), a)
	_say(str(entry.badge), Rect2(r.position.x + 34.0, r.position.y, badge, 30.0), 30.0, HORIZONTAL_ALIGNMENT_LEFT, 2.0, 1.0, a)
	s.set_xf(xf)
	var b := Rect2(r.position.x + badge + 12.0, r.position.y + 2.0, bar, 26.0)
	s._outline(Rect2(b.position + Vector2(0, 3), b.size), 13.0, 2.0, UiScreen.INK, [true, true, true, true], UiScreen.INK)
	var deep: Color = s.deep()
	s._outline(b, 13.0, 2.0, UiScreen.INK, [true, true, true, true], Color(deep.r * 0.75, deep.g * 0.75, deep.b * 0.75))
	var inner := b.grow(-2.0)
	var part := clampf(_bar_now(), 0.0, 1.0)
	if part > 0.0:
		var built := _built_at != INF
		var fw := inner.size.x * part
		var round_end := fw > inner.size.x - 11.0
		s._grad_box(Rect2(inner.position, Vector2(maxf(fw, 12.0), inner.size.y)), 11.0, Color("8ff07a") if built else Color("8ff0ff"), GREEN if built else Color("2bb8f0"), Color(0, 0, 0, 0), 0.0, 0.7, [true, round_end, round_end, true])
	_say(str(entry.count).replace("{n}", str(_have(entry))), Rect2(inner.position, Vector2(inner.size.x, 21.0)), 15.0, HORIZONTAL_ALIGNMENT_CENTER, 1.0, 1.0, a)
	s.set_xf(Transform2D.IDENTITY)

## ICON.gear: gold, edged in ink.
func _gear(r: Rect2, a := 1.0) -> void:
	var tex: Texture2D = s._load("res://ui/pass/part.svg")
	if tex:
		# (The picture keeps 1 of its 24 units of room round the cog's edge.)
		s.ci.draw_texture_rect(tex, r.grow(r.size.x / 24.0), false, Color(1, 1, 1, a))

## A white check on a green disc edged in ink (`pad` inside its border).
func _check(r: Rect2, border: float, pad: float, a := 1.0, drop := 0.0) -> void:
	var c := r.get_center()
	var rad := r.size.x / 2.0
	if drop > 0.0:
		s.ci.draw_circle(c + Vector2(0, drop), rad, Color(UiScreen.INK, a), true, -1.0, true)
	s.ci.draw_circle(c, rad, Color(UiScreen.INK, a), true, -1.0, true)
	s.ci.draw_circle(c, rad - border, Color(GREEN, a), true, -1.0, true)
	# M5 12.5 l5 5 L19 7.5 (the pass's check) in a 24 box, its stroke 3.5.
	s._tinted(s._icon("check"), r.grow(-pad), Color(1, 1, 1, a))

## .bp-sum3d: everything together, its amount and a note under each.
func _draw_summary() -> void:
	var f := UiScreen.display_font()
	# bp-fade-in: 300 ms after 350 ms.
	var a := UiScreen.ease_out(clampf((_t - _step_at - 0.35) / 0.3, 0.0, 1.0))
	if a <= 0.0:
		return
	for slot in _slots():
		var area: Rect2 = slot.area
		var end: Dictionary = slot.entry.end
		var mid := area.get_center().x
		var y := area.end.y
		var value := str(end.amount)
		var icon := str(end.icon)
		var iw := {"gear": 24.0, "coin": 26.0}.get(icon, 0.0) as float
		var vw := s.text_width(f, value, 30.0)
		var x := mid - (vw + (iw + 4.0 if iw > 0.0 else 0.0)) / 2.0
		if icon == "gear":
			_gear(Rect2(x, y + 3.0, 24.0, 24.0), a)
		elif icon == "coin":
			s.ci.draw_texture_rect(s._tex.coin, Rect2(x, y + 2.0, 26.0, 26.0), false, Color(1, 1, 1, a))
		if iw > 0.0:
			x += iw + 4.0
		_say(value, Rect2(x, y, vw + 8.0, 30.0), 30.0, HORIZONTAL_ALIGNMENT_LEFT, 2.0, 1.0, a)
		y += 33.0
		var note := str(end.note)
		var nw := s.text_width(f, note, 14.0)
		var done := bool(end.done)
		x = mid - (nw + (22.0 if done else 0.0)) / 2.0
		if done:
			_check(Rect2(x, y, 18.0, 18.0), 2.0, 5.0, a)
			x += 22.0
		_say(note, Rect2(x, y, nw + 8.0, float(slot.note_h)), 14.0, HORIZONTAL_ALIGNMENT_LEFT, 1.0, 1.0, a)
