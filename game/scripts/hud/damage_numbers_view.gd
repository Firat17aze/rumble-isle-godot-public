# Damage numbers (rendering/systems/damageNumbers.ts, data/feel.ts damageNumbers): what each of your
# hits did pops up beside the target in the HUD's lettering with a navy ink edge and lip; white per
# hit, gold for the eliminating blow, red over your own head for hits you take. Hits in one batch
# are summed per target. The live game draws world-sized sprites; here each number is projected and
# drawn at the screen's real pixel size (sharp), with the same size in the world.
class_name DamageNumbersView
extends Control

const INK := Color("0f2140")
const FILL := {"dealt": Color("ffffff"), "finish": Color("ffd23a"), "taken": Color("ff6b55")}
const HEIGHT := {"dealt": 1.05, "finish": 1.35, "taken": 0.92}   # digit height, world units
const LIFE := 0.45
const FADE := 0.12
const POP_SCALE := 1.2
const POP_SECONDS := 0.06
const SPAWN_HEIGHT := 4.1
const SIDE_OFFSET := 0.7
const RISE := 0.5
const SIDES := [1.0, -1.0, 0.55, -0.55]
const POOL := 24
# The canvas lettering: 64 px font, digits 46 px tall, 6 px stroke, 3 px lip.
const FONT_PX := 64.0
const DIGIT_PX := 46.0
const STROKE_PX := 6.0
const LIP_PX := 3.0

var camera: Camera3D
var player_id := ""
var _font: FontFile
var _bold: FontFile
var _popups: Array[Dictionary] = []
var _side := 0
## The "You" tag over the player's health bar (rendering/systems/actors.ts createNameLabel): world
## position or null.
var tag_at: Variant = null
var tag_text := Words.t("You")
## Duo / Squad: your teammates' names over their bars, [world position, name] each.
var mate_tags: Array = []
## Team chat over a speaker (actors.ts createChatBubble): [world position, words, the speaker's colour] each.
var bubbles: Array = []
var spawned := 0   # for dev checks

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_font = load("res://ui/rumble-display.woff2")

## DamageNumbers.handleEvents for one batch of simulation events.
func handle_events(events: Array) -> void:
	var pending: Array[Dictionary] = []
	for e in events:
		var type: String = e.get("type", "")
		if type == "actorDamaged":
			var kind := _kind(e.actorId, e.get("sourceActorId"))
			if kind == "" or not (float(e.amount) > 0.0):
				continue
			var found := false
			for hit in pending:
				if hit.actorId == e.actorId and hit.kind == kind:
					hit.amount += float(e.amount)
					hit.x = float(e.position.x)
					hit.z = float(e.position.z)
					found = true
					break
			if not found:
				pending.append({"kind": kind, "actorId": e.actorId, "amount": float(e.amount), "x": float(e.position.x), "z": float(e.position.z)})
		elif type == "actorEliminated" and e.get("killerId") == player_id and e.actorId != player_id:
			for hit in pending:
				if hit.actorId == e.actorId and hit.kind == "dealt":
					hit.kind = "finish"
	for hit in pending:
		_spawn(hit.kind, maxi(1, roundi(hit.amount)), hit.x, hit.z)

func _kind(actor_id: String, source: Variant) -> String:
	if source == null:
		return ""
	if actor_id == player_id:
		return "taken"
	return "dealt" if source == player_id else ""

func _spawn(kind: String, amount: int, x: float, z: float) -> void:
	if _popups.size() >= POOL:
		_popups.remove_at(0)   # the oldest goes under heavy fire
	spawned += 1
	_popups.append({"kind": kind, "text": str(amount), "age": 0.0, "x": x, "z": z, "side": SIDES[_side % SIDES.size()]})
	_side += 1

func _process(delta: float) -> void:
	queue_redraw()
	if _popups.is_empty():
		return
	var i := 0
	while i < _popups.size():
		_popups[i].age += delta
		if _popups[i].age >= LIFE:
			_popups.remove_at(i)
		else:
			i += 1
	queue_redraw()

func _draw() -> void:
	if camera == null:
		return
	var up := camera.global_transform.basis.y
	_draw_tag(up)
	for p in _popups:
		var age: float = p.age
		var settle := minf(1.0, age / POP_SECONDS)
		var pop := 1.0 + (POP_SCALE - 1.0) * (1.0 - settle) * (1.0 - settle)
		var drift := 1.0 - (1.0 - age / LIFE) * (1.0 - age / LIFE)
		var alpha := minf(1.0, (LIFE - age) / FADE)
		var world := Vector3(p.x + p.side * SIDE_OFFSET * (1.0 + 0.35 * drift), SPAWN_HEIGHT + RISE * drift, p.z)
		if camera.is_position_behind(world):
			continue
		# The sprite's canvas is 96 px tall for `digits * 96 / 46` world units.
		var canvas_world: float = HEIGHT[p.kind] * 96.0 / DIGIT_PX * pop
		var centre := camera.unproject_position(world)
		var px_per_canvas_px := (camera.unproject_position(world + up * canvas_world) - centre).length() / 96.0
		# Drawn at the live canvas's own 64 px with its 6 px stroke and scaled, as the live sprite is:
		# a font size per frame (camera distance x pop) gave every size and outline its own glyph
		# atlas, kept for good (Godot's heap grew up to 200 MB in a busy match).
		var k := px_per_canvas_px
		if FONT_PX * k < 4.0:
			continue
		var text: String = p.text
		var fs := int(FONT_PX)
		var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var ascent := _font.get_ascent(fs)
		var descent := _font.get_descent(fs)
		# textBaseline middle, a little up by half the lip (canvas px, scaled below).
		var base := Vector2(-w / 2.0, (ascent - descent) / 2.0 - LIP_PX / 2.0)
		var stroke := UiScreen.outline_size(STROKE_PX / 2.0)
		var lip := Vector2(0, LIP_PX)
		var ink := Color(INK, alpha)
		draw_set_transform(centre, 0.0, Vector2(k, k))
		draw_string_outline(_font, base + lip, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, stroke, ink)
		draw_string(_font, base + lip, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)
		draw_string_outline(_font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, stroke, ink)
		draw_string(_font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(FILL[p.kind], alpha))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## createNameLabel: 30 px Rumble Display on a 40 px canvas shown 0.75 world units tall, white with a
## 6 px rgba(20,27,33,.85) edge, centred 21 px down.
func _draw_tag(up: Vector3) -> void:
	for t in mate_tags:
		_draw_name(t[0], t[1], up)
	if tag_at != null:
		_draw_name(tag_at, tag_text, up)
	for b in bubbles:
		_draw_bubble(b[0], b[1], b[2], up)

## A 66 px canvas 1.7 world units tall: white with a 4 px edge and a tail in the speaker's colour, 32 px words.
func _draw_bubble(at: Vector3, words: String, color: Color, up: Vector3) -> void:
	if camera.is_position_behind(at):
		return
	if _bold == null:
		_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	var centre := camera.unproject_position(at)
	var k := (camera.unproject_position(at + up * 1.7) - centre).length() / 66.0
	if 32.0 * k < 4.0:
		return
	var w := ceilf(_bold.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 32).x)
	draw_set_transform(centre, 0.0, Vector2(k, k))
	var box := StyleBoxFlat.new()
	box.bg_color = Color.WHITE
	box.border_color = color
	box.set_border_width_all(4)
	box.set_corner_radius_all(25)
	draw_style_box(box, Rect2(-w / 2.0 - 18.0, -33.0, w + 36.0, 50.0))
	draw_colored_polygon(PackedVector2Array([Vector2(-14.0, 13.0), Vector2(-2.0, 13.0), Vector2(-16.0, 31.0)]), color)
	draw_string(_bold, Vector2(-w / 2.0, -7.0 + (_bold.get_ascent(32) - _bold.get_descent(32)) / 2.0), words, HORIZONTAL_ALIGNMENT_LEFT, -1, 32, Color("20272b"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_name(at: Vector3, label: String, up: Vector3) -> void:
	if camera.is_position_behind(at):
		return
	var centre := camera.unproject_position(at)
	var k := (camera.unproject_position(at + up * 0.75) - centre).length() / 40.0
	if 30.0 * k < 4.0:
		return
	# At the live canvas's 30 px and 6 px edge, scaled (one glyph cache, see _draw).
	var fs := 30
	var w := _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var base := Vector2(-w / 2.0, (_font.get_ascent(fs) - _font.get_descent(fs)) / 2.0 + 1.0)
	draw_set_transform(centre, 0.0, Vector2(k, k))
	draw_string_outline(_font, base, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiScreen.outline_size(3.0), Color(20 / 255.0, 27 / 255.0, 33 / 255.0, 0.85))
	draw_string(_font, base, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
