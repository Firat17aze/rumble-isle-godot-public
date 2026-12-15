# Drawing bits the screens share.
class_name UiDraw

## A rounded rectangle's outline in dashes (CSS border-style: dashed), centred on `r`'s edge.
static func dashed_round_rect(ci: CanvasItem, r: Rect2, radius: float, colour: Color, width: float, dash: float, gap: float) -> void:
	var path := PackedVector2Array()
	var corners := [
		[r.position + Vector2(r.size.x - radius, radius), -PI / 2.0],
		[r.end - Vector2(radius, radius), 0.0],
		[r.position + Vector2(radius, r.size.y - radius), PI / 2.0],
		[r.position + Vector2(radius, radius), PI],
	]
	for corner in corners:
		for k in 9:
			var a: float = corner[1] + (PI / 2.0) * k / 8.0
			path.append(corner[0] + Vector2(cos(a), sin(a)) * radius)
	path.append(path[0])
	var on := true
	var left := dash
	for i in path.size() - 1:
		var a := path[i]
		var b := path[i + 1]
		var length := a.distance_to(b)
		var at := 0.0
		while at < length:
			var step := minf(left, length - at)
			if on:
				ci.draw_line(a.lerp(b, at / length), a.lerp(b, (at + step) / length), colour, width, true)
			at += step
			left -= step
			if left <= 0.0:
				on = not on
				left = dash if on else gap

const RARITY := {
	"common": [Color("8d9aa3"), Color("eef3f6")],
	"rare": [Color("2c87e8"), Color("ddeeff")],
	"epic": [Color("9b4dff"), Color("efe2ff")],
	"legendary": [Color("ff8a3d"), Color("ffeccc")],
}

## The quick emote menu (emotePicker.ts): the white panel, then each slot (`rects`) with its dance
## (`items`: {id, rarity}; the rest empty: dashed with a plus), the playing one green.
static func emote_menu(ci: CanvasItem, panel: Rect2, rects: Array, items: Array, icons: Dictionary, playing: String, pressed := -1) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color.WHITE
	box.border_color = Color("363c40")
	box.set_border_width_all(2)
	box.set_corner_radius_all(18)
	box.anti_aliasing = true
	ci.draw_style_box(box, panel)
	var empty := Color("b9c2c8")
	for i in rects.size():
		var r: Rect2 = rects[i]
		if i == pressed:
			# :active: the slot shrinks a little (scale .94) on a pale press colour.
			r = Rect2(r.get_center() - r.size * 0.47, r.size * 0.94)
		if i >= items.size():
			if i == pressed:
				var pale := StyleBoxFlat.new()
				pale.bg_color = Color("e3e6e8")
				pale.set_corner_radius_all(12)
				ci.draw_style_box(pale, r)
			dashed_round_rect(ci, r.grow(-1.0), 11.0, empty, 2.0, 6.0, 4.0)
			var c := r.get_center()
			ci.draw_rect(Rect2(c - Vector2(8, 1.5), Vector2(16, 3)), empty)
			ci.draw_rect(Rect2(c - Vector2(1.5, 8), Vector2(3, 16)), empty)
			continue
		var item: Dictionary = items[i]
		var colours: Array = RARITY.get(str(item.rarity), RARITY.common)
		var slot := StyleBoxFlat.new()
		slot.set_border_width_all(2)
		slot.set_corner_radius_all(12)
		slot.anti_aliasing = true
		slot.border_color = colours[0]
		slot.bg_color = Color("e3e6e8") if i == pressed else colours[1]
		if str(item.id) == playing:
			slot.border_color = Color("363c40")
			slot.bg_color = Color("6bbf59")
		ci.draw_style_box(slot, r)
		var icon: Texture2D = icons.get(str(item.id))
		if icon:
			ci.draw_texture_rect(icon, r.grow(-2.0), false)
