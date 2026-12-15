# The battle pass's new-item screen (battlePass.ts nextItem, with components/itemReveal.ts's build-up,
# which ShopReveal already is): a claimed cosmetic, or a skin the last part built, takes the whole
# screen on its rarity's flat colour, live in 3D. Over it NEW!, its ribbon, name and kind, the hint and
# two buttons: Later, and Equip / Play as / Add to menu (not for what is already on). A tap moves on.
class_name PassItem
extends ShopReveal

const GREEN := Color("3dbb2f")
const BTN := [Color("31c85a"), Color("146633"), Color.WHITE]
const BTN_LATER := [Color("e0f4e5"), Color("146633"), Color("146633")]

## The reward shown now, and what comes after it.
var queue: Array = []
var _reward := {}

func next(layer: Control) -> bool:
	if queue.is_empty():
		return false
	_reward = queue.pop_front()
	d = _model("")
	if d.is_empty():
		return next(layer)
	printerr("[pass] new item %s %s %s" % [d.rarity, d.kind, d.id])
	_start(layer, str(d.id))
	# (Live's confetti falls in front of the words here.)
	_root.move_child(_fx, -1)
	return true

func _model(_id: String) -> Dictionary:
	return s.sim.pass_item({"save": s.save, "reward": _reward, "note": str(_reward.get("note", "")), "aspect": s.size.x / maxf(1.0, s.size.y)})

func _charge_art(_kind: String) -> Texture2D:
	return null if str(d.art.k) == "effect" else s._picture(d.art)

func _stage_colors() -> Array:
	var c := Color(str(d.color))
	return [c, c]

func _after_close() -> void:
	s.item_closed()

## (Anything with no 3D keeps its picture.)
func _show_item() -> void:
	super._show_item()
	if str(d.kind) == "picture":
		_pic.visible = false
		_preview.render_target_update_mode = SubViewport.UPDATE_DISABLED

func process(delta: float) -> void:
	super.process(delta)
	if _root == null:
		return
	# ir-rays-in over the charge (.2 to all there), turning once in 9 s.
	var charge := float(d.show.charge) / 1000.0
	_bg_mat.set_shader_parameter("ir_rays", lerpf(0.2, 1.0, UiScreen.bezier(clampf(t() / charge, 0.0, 1.0), 0.3, 0.0, 0.7, 1.0)))
	_bg_mat.set_shader_parameter("ir_rays_turn", fposmod(t() / 9.0, 1.0))
	# The turning rays come once the build-up layer has gone.
	var after := t() - _layer_until
	_bg_mat.set_shader_parameter("rays", 1.0 if after >= 0.0 else 0.0)
	_bg_mat.set_shader_parameter("rays_turn", fposmod(after / 26.0, 1.0) if after >= 0.0 else 0.0)

func _edges() -> Dictionary:
	return {
		"left": maxf(18.0, s.safe_left),
		"right": maxf(18.0, s.safe_right),
		"top": maxf(14.0, s.safe_top),
		"bottom": maxf(14.0, s.safe_bottom),
	}

## (Its sizes are the pass's own, in vmin: nothing to enlarge.)
func _zoom() -> float:
	return 1.0

func _vmin() -> float:
	return minf(s.size.x, s.size.y) / 100.0

func _draw_over() -> void:
	if _over == null:
		return
	s.ci = _over
	s.set_xf(Transform2D.IDENTITY)
	var now := t()
	var e := _edges()
	if now >= _burst_at and not _pic.visible:
		_still()
	if now >= _name_at:
		_new_sticker(now - _name_at, e)
		_info(now - _name_at, e)
	if now >= _ready_at:
		_actions(now - _ready_at, e)
	s.set_xf(Transform2D.IDENTITY)

## What has no 3D: its picture, big (min(62vmin, 60%)).
func _still() -> void:
	var tex: Texture2D = s._picture(d.art)
	if tex == null:
		return
	var side := Vector2(minf(62.0 * _vmin(), s.size.x * 0.6), minf(62.0 * _vmin(), s.size.y * 0.6))
	s.ci.draw_texture_rect(tex, PassScreen._contained(tex, Rect2(s.size / 2.0 - side / 2.0, side)), false)

## bp-item-pop: from .6 and clear, 420 ms cubic-bezier(.2, 1.5, .4, 1).
static func _pop(at: float, from_scale: float) -> Array:
	var e := UiScreen.bezier(clampf(at / 0.42, 0.0, 1.0), 0.2, 1.5, 0.4, 1.0)
	return [clampf(e, 0.0, 1.0), lerpf(from_scale, 1.0, e)]

## .bp-reveal__new: green, tilted -4 degrees, wiggling every 1.8 s from .7 s on.
func _new_sticker(at: float, e: Dictionary) -> void:
	var px := clampf(6.0 * _vmin(), 20.0, 26.0)
	var word := Words.upper(str(d.isNew))
	var w := s.text_width(UiScreen.display_font(), word, px) + 28.0 + 4.0
	var box := Rect2(float(e.left), float(e.top), w, px * 1.1 + 6.0 + 4.0)
	var rot := 0.0
	var k := 1.0
	var a := 1.0
	if at < 0.7:
		var p := _pop(at, 0.6)
		a = p[0]
		k = p[1]
	else:
		var u := fmod(at - 0.7, 1.8) / 1.8
		var keys := [[0.0, -4.0, 1.0], [0.55, -4.0, 1.0], [0.62, 5.0, 1.14], [0.7, -7.0, 1.06], [0.78, 3.0, 1.1], [0.86, -4.0, 1.0], [1.0, -4.0, 1.0]]
		for i in keys.size() - 1:
			if u <= float(keys[i + 1][0]):
				var f := UiScreen.ease_in_out((u - float(keys[i][0])) / (float(keys[i + 1][0]) - float(keys[i][0])))
				rot = lerpf(keys[i][1], keys[i + 1][1], f)
				k = lerpf(keys[i][2], keys[i + 1][2], f)
				break
	var c := box.get_center()
	s.set_xf(PassScreen._about(c, Transform2D(deg_to_rad(rot), Vector2(k, k), 0.0, Vector2.ZERO)))
	s.round_rect(box, 10.0, Color(UiScreen.INK, a))
	s.round_rect(box.grow(-2.5), 7.5, Color(GREEN, a))
	s.text(UiScreen.display_font(), word, Rect2(box.position.x, box.position.y + 4.0, w, px * 1.1), px, Color(1, 1, 1, a))
	s.set_xf(Transform2D.IDENTITY)

## .bp-reveal__info: the ribbon (13 px), the name, the kind, 2 px apart.
func _info(at: float, e: Dictionary) -> void:
	var px := clampf(8.0 * _vmin(), 24.0, 36.0)
	var width := s.size.x * 0.46
	var lines: Array = s._wrap(Words.upper(str(d.name)), px, width)
	var lh := px * 1.05
	var h := 21.45 + 2.0 + lh * lines.size() + 2.0 + 17.0
	var widest: float = maxf(s._widest(lines, px), s.text_width(UiScreen.display_font(), str(d.kindLabel), 15.0))
	var box := Rect2(float(e.left), s.size.y - float(e.bottom) - h, widest, h)
	var p := _pop(at, 0.6)
	var a: float = p[0]
	s.set_xf(PassScreen._about(box.get_center(), Transform2D(0.0, Vector2.ONE * float(p[1]), 0.0, Vector2.ZERO)))
	s._tag(Vector2(box.position.x + 2.0, box.position.y), str(d.rarityLabel), "", str(d.rarity), 13.0, 21.45, Vector2(12.35, 9.75), 4.42, 0.05, a)
	var y := box.position.y + 23.45
	for line in lines:
		_words(line, Vector2(box.position.x, y), px, lh, a)
		y += lh
	_words(str(d.kindLabel), Vector2(box.position.x, y + 2.0), 15.0, 17.0, a)
	s.set_xf(Transform2D.IDENTITY)

func _words(line: String, at: Vector2, px: float, lh: float, a: float) -> void:
	s.text(UiScreen.display_font(), line, Rect2(at, Vector2(s.size.x, lh)), px, Color(1, 1, 1, a), HORIZONTAL_ALIGNMENT_LEFT, 1.0, 1.0, Color(UiScreen.INK, a))

func _actions(at: float, e: Dictionary) -> void:
	# The hint, breathing (bp-hint-pulse 1.2 s to .55).
	var a := PassReveal.pulse(at)
	s.text(UiScreen.display_font(), str(d.hint), Rect2(0.0, maxf(18.0, s.safe_top), s.size.x - float(e.right), 18.0), 15.0, Color(1, 1, 1, a), HORIZONTAL_ALIGNMENT_RIGHT, 1.0, 1.0, Color(UiScreen.INK, a))
	var px := clampf(4.6 * _vmin(), 16.0, 20.0)
	for pair in _button_rects():
		var look: Array = BTN_LATER if pair[0] == "later" else BTN
		var r: Rect2 = pair[1]
		if _press == pair[0]:
			s.set_xf(PassScreen._about(r.get_center(), Transform2D(0.0, Vector2(0.96, 0.96), 0.0, Vector2.ZERO)))
		s.round_rect(r, 12.0, look[1])
		s.round_rect(r.grow(-3.0), 9.0, look[0])
		var words := str(d.later if pair[0] == "later" else d.equip)
		var k := minf(1.0, (r.size.x - 20.0) / maxf(1.0, s.text_width(UiScreen.display_font(), words, px)))
		s._fit_text(words, r, px, look[2], k)
		s.set_xf(Transform2D.IDENTITY)

## [[name, rect]]: Later, then the button that puts it on (equal widths, the wider one's).
func _button_rects() -> Array:
	var px := clampf(4.6 * _vmin(), 16.0, 20.0)
	var gap := clampf(2.0 * _vmin(), 8.0, 12.0)
	var f := UiScreen.display_font()
	var two: bool = not bool(d.equipped)
	var w := clampf(0.17 * s.size.x, 106.0, 152.0)
	w = maxf(w, s.text_width(f, str(d.later), px) + 34.0)
	if two:
		w = maxf(w, s.text_width(f, str(d.equip), px) + 34.0)
		w = minf(w, (s.size.x * 0.48 - gap) / 2.0)
	var right := s.size.x - maxf(18.0, s.safe_right + 8.0)
	var y := s.size.y - maxf(16.0, s.safe_bottom + 4.0) - 46.0
	if not two:
		return [["later", Rect2(right - w, y, w, 46.0)]]
	return [["later", Rect2(right - w * 2.0 - gap, y, w, 46.0)], ["equip", Rect2(right - w, y, w, 46.0)]]

func hit(p: Vector2) -> String:
	if t() < _ready_at:
		return "stage"
	for pair in _button_rects():
		if (pair[1] as Rect2).grow(2.0).has_point(p):
			return pair[0]
	return "stage"

func tap(what: String) -> void:
	if t() < _ready_at:
		skip()
		return
	match what:
		"later":
			close()
		"stage":
			if t() - _ready_at >= SETTLE:
				close()
		"equip":
			var item: Dictionary = d.item
			s.equip.emit(item)
			s.say(str(item.done))
			close()
