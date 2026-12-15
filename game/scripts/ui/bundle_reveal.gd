# A bundle just bought (ui/screens/shop.ts showBundleReveal): the purchase reveal's screen and build-up,
# for the bundle. Its hero bursts in and dances their signature emote, then stands (drag them round);
# bottom left its ribbon, name and three parts, each unlocked: tapped, the hero shows it (stands, dances
# it, or takes the effect). One button puts all three on. It comes only after a real purchase, which the
# port can't make yet: `--shop-bundle-reveal` shows it.
class_name BundleReveal
extends ShopReveal

const GREEN := Color("5cc55a")

var _shown := ""
## The tile marked (the burst's dance leaves the hero's marked: their entrance, not a choice).
var _marked := 0
var _warm_at := INF
var _pops := 0

func _model(_id: String) -> Dictionary:
	return s.sim.shop_bundle({"save": s.save}, true)

func _show_item() -> void:
	_shown = "character"
	_marked = 0
	_pops = 0
	_warm_at = INF
	# The hero from the first frame (posed and still until the burst).
	var item := d
	d = item.merged({"kind": "character", "id": item.hero}, true)
	super._show_item()
	d = item

func _charge_art(_kind: String) -> Texture2D:
	return s._art_of("character", str(d.hero))

func _on_burst() -> void:
	s.sim.bundle_music(str(d.hero))
	if str(d.emote) != "":
		_show("emote")
	_marked = 0
	_warm_at = t() + 0.8

func _show(kind: String) -> void:
	for i in (d.parts as Array).size():
		if str(d.parts[i].type) == kind:
			_marked = i
	_shown = kind
	_preview.dance("")
	var v: Dictionary = d.effectView if kind == "elimination-effect" else d.view
	var view := {"yaw": float(v.yaw), "zoom": float(v.zoom), "focus_y": float(v.focusY), "lift_y": float(v.liftY)}
	_preview.view = view
	if kind == "elimination-effect":
		_preview.show_effect(str(d.effect), str(d.hero))
		return
	_preview.show_effect("")
	if kind == "emote":
		_preview.dance(str(d.emote))
	else:
		_preview.react("delighted")

func process(delta: float) -> void:
	super.process(delta)
	if _root == null:
		return
	if t() >= _warm_at:
		# The effect made ready on the hero once the burst is over: its first tap doesn't hitch.
		_warm_at = INF
		if _preview.effect == "":
			var v: Dictionary = d.effectView
			var was := _preview.view
			_preview.view = {"yaw": float(v.yaw), "zoom": float(v.zoom), "focus_y": float(v.focusY), "lift_y": float(v.liftY)}
			_preview.warm_effect(str(d.effect), str(d.hero))
			_preview.view = was
	# Each part pops in with the sound of one thing coming out of a chest.
	while _pops < 3 and t() >= _name_at + 0.12 + 0.1 * _pops:
		_pops += 1
		s.sound_amount.emit("chest:pop", 0.5)

func close() -> void:
	if is_open:
		s.sim.bundle_music("")
	super.close()

func _turns() -> bool:
	return _preview != null and _pic.visible and _shown != "elimination-effect" and t() >= _ready_at

## The ribbon, the name (32 px) and the three parts, bottom left.
func _info(at: float, e: Dictionary) -> void:
	var size := _room()
	var width := size.x * 0.44
	var title := _title(str(d.name), width)
	var lines: Array = title[0]
	var tsize: float = minf(32.0, float(title[1]))
	var line_h := tsize * 1.04
	var h := 21.45 + 6.0 + line_h * lines.size() + 10.0 + 65.6
	var box := Rect2(float(e.left), size.y - float(e.bottom) - h, width, h)
	var p := _pop(at, 0.6)
	var a: float = p[0]
	var c := box.get_center()
	var base := Transform2D(0.0, Vector2.ONE * float(p[1]), 0.0, c) * Transform2D(0.0, -c)
	s.set_xf(base)
	var shade := Color((ShopScreen.STAGE.get(str(d.rarity), ShopScreen.STAGE.common) as Array)[2], a)
	var word := Words.upper(str(d.rarityLabel))
	s.tag_at(box.position, word, str(d.rarity), 13.0, a)
	var y := box.position.y + 21.45 + 6.0
	var o := 1.8 * tsize / 38.0 * 38.0 / 32.0
	for line in lines:
		var tw := s.text_width(UiScreen.display_font(), line, tsize)
		s.text(UiScreen.display_font(), line, Rect2(box.position.x - 6.0, y, tw + 12.0, line_h), tsize, Color(1, 1, 1, a), HORIZONTAL_ALIGNMENT_CENTER, o, 1.2 * o, shade)
		y += line_h
	y += 10.0
	for i in (d.parts as Array).size():
		# shop-reveal-part-in: 260 ms on the spring from .5, 120 ms in, 100 ms apart.
		var u := clampf((at - 0.12 - 0.1 * i) / 0.26, 0.0, 1.0)
		if u <= 0.0:
			continue
		var f := UiScreen.bezier(u, SPRING[0], SPRING[1], SPRING[2], SPRING[3])
		var r := _part_rect(i)
		var m := r.get_center()
		s.set_xf(base * Transform2D(0.0, Vector2.ONE * lerpf(0.5, 1.0, f), 0.0, m) * Transform2D(0.0, -m))
		_part(d.parts[i], r, i == _marked, a * clampf(f, 0.0, 1.0), Color(shade, a * clampf(f, 0.0, 1.0)))
	s.set_xf(Transform2D.IDENTITY)

func _part_rect(i: int) -> Rect2:
	var e := _edges()
	return Rect2(float(e.left) + 82.0 * i, _room().y - float(e.bottom) - 65.6, 72.0, 65.6)

func _part(part: Dictionary, r: Rect2, marked: bool, a: float, shade: Color) -> void:
	var icon := Rect2(r.position.x + 12.0, r.position.y - (3.0 if marked else 0.0), 48.0, 48.0)
	s.round_rect(Rect2(icon.position + Vector2(0.0, 2.5), icon.size), 8.0, shade)
	s.round_rect(icon, 8.0, Color(Color.WHITE if marked else DARK, a))
	s.round_rect(icon.grow(-2.0), 6.0, Color(DARK, a))
	var tex: Texture2D = s.bundle_part_art(str(d.hero), part)
	if tex != null:
		if str(part.type) == "elimination-effect":
			s.rounded_pic(tex, icon.grow(-2.0), 6.0, a)
		else:
			var inside := icon.grow(-3.0)
			var ts := tex.get_size()
			var pic := ts * minf(inside.size.x / ts.x, inside.size.y / ts.y)
			s.ci.draw_texture_rect(tex, Rect2(inside.get_center() - pic / 2.0, pic), false, Color(1, 1, 1, a))
	var gc := Vector2(r.position.x + 48.0 + 9.5, r.position.y - 6.0 + 9.5)
	s.ci.draw_circle(gc, 9.5, Color(DARK, a), true, -1.0, true)
	s.ci.draw_circle(gc, 7.5, Color(GREEN, a), true, -1.0, true)
	s.ci.draw_polyline(PackedVector2Array([gc + Vector2(-3.4, 0.3), gc + Vector2(-0.9, 2.9), gc + Vector2(3.6, -2.9)]), Color(1, 1, 1, a), 1.9, true)
	var px := 12.0
	var name := str(part.name)
	var nw := s.text_width(UiScreen.display_font(), name, px)
	if nw > r.size.x:
		px = maxf(12.0 * 0.62, px * r.size.x / nw - 0.1)
		nw = s.text_width(UiScreen.display_font(), name, px)
	s.text(UiScreen.display_font(), name, Rect2(r.get_center().x - nw / 2.0 - 6.0, r.position.y + 53.0, nw + 12.0, 12.6), px, Color(1, 1, 1, a), HORIZONTAL_ALIGNMENT_CENTER, 1.1, 1.3, shade)

func hit(p: Vector2) -> String:
	if t() >= _ready_at:
		for i in (d.parts as Array).size():
			if _part_rect(i).grow(4.0).has_point(p / _zoom()):
				return "part:%d" % i
	return super.hit(p)

func tap(what: String) -> void:
	if what.begins_with("part:") and t() >= _ready_at:
		_show(str(d.parts[int(what.substr(5))].type))
	elif what == "button" and t() >= _ready_at:
		s.bundle_equip(d)
	else:
		super.tap(what)
