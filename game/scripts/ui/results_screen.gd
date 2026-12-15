# The results screen after a solo match (ui/screens/matchResults.ts + styles/results.css): the
# title's ribbon over the character on their floating island, the placement, the stats, the XP and
# coins earned and the level bar, then HOME and PLAY AGAIN. The staged reveal runs on the live
# timeline (tools/sim/results.ts gives the numbers and times); tapping skips it. Its boxes and the
# character's pictures were captured from the live page (tools/ref/live-shots.mjs RESULTS_SPRITES).
class_name ResultsScreen
extends UiScreen

signal play_again
signal home
## "Report a player" (after an online match with other real players).
signal report
var report_label := ""
## The ranked strip's sounds (RankStrip.sound), and a new rank to celebrate over the results.
signal ranked_sound(name: String, amount: float)
signal promoted(promo: Dictionary)
## The reveal's sounds, as the live screen's onSound (matchResults.ts): name, progress 0..1.
signal sound(name: String, progress: float)

const TICK_GAP_MS := {"xp": 90.0, "coins": 110.0}
var _sounded := {}
var _tick_value := {"xp": -1.0, "coins": -1.0}
var _tick_at := {"xp": -1e9, "coins": -1e9}
var _level_up_pending := false

const DIR := "res://ui/results/"
const SKY_SHADER := preload("res://shaders/results_sky.gdshader")
const SKIES := {
	"top": [Color("48a6f5"), Color("2268c9"), Color("123a80")],
	"win": [Color("ffd65a"), Color("f08a12"), Color("8f3608")],
	"out": [Color("5f62bd"), Color("33307e"), Color("171441")],
}
const INK_RS := Color("363c40")
const TILE := Color("f0f3f6")
const TRACK := Color("e3e6e8")
const LABEL := Color("6b7479")
const READY_GREEN := Color("3aa55d")
const STAND_ASPECT := 1.16
## The boxes were captured at 2 px per CSS px.
const DENSITY := 2.0
const COUNT_MS := 650.0
const PLACE_HIT_MS := 266.0
const PLACE_COUNT_LEAD_MS := 120.0
## Box name -> CSS px of shadow room in its capture.
const PAD := {"banner": 10.0, "card": 16.0, "stat": 6.0, "reward": 6.0, "level-badge": 4.0, "level-track": 4.0,
	"level-up": 6.0, "home": 12.0, "again": 12.0, "again-ready": 12.0, "icon-ko": 3.0, "icon-damage": 3.0, "icon-time": 3.0,
	"icon-xp": 3.0, "icon-coin": 3.0, "tuft": 2.0}

var data := {}
## The team's ready line (party.ts checkView; empty: not in a team): who pressed PLAY AGAIN, the clock's words.
var team := {}
var _ready_was := {}       # member id -> ready, as last shown
var _changed_at := {}      # member id -> when it changed (ms, the screen's clock)
var r_team: Rect2
## Ranked: what the match moved (tools/sim/ranked.ts rankedResult), waiting for the reveal; then its strip.
var _ranked := {}
var strip: RankStrip
var r_strip: Rect2
## Battle pass cards (ui/components/resultPassProgress.ts): waiting for the reveal, then played in `_pass_layer`.
var _pending_pass := {}
var pass_cards: ResultsPass
var _pass_layer: Control
## Character/island shrink to clear the battle pass cards (matchResults.ts makeRoomForPass).
const ISLAND_BOTTOM := 0.96
const ISLAND_HALF_WIDTH := 0.47
const PASS_GAP_PX := 6.0
const MIN_LIFT := 0.55
const LIFT_MS := 320.0
var _lift := 1.0
var _lift_from := 1.0
var _lift_to := 1.0
var _lift_at := -1e9
## The card shrunk to fit the screen (matchResults.ts fitCard): its boxes are laid out at `card_z` of their size.
var card_z := 1.0
var _card_xf := Transform2D.IDENTITY
var _faces := {}           # character id -> its picture
var _tex := {}
var _t := 0.0          # ms since shown
var _skipped := false
var _revealed := false
var _sky: ColorRect
var _sky_mat: ShaderMaterial
var _rounded: FontFile
var _rounded_500: FontFile
var _pressing := ""
var _level_bumped_at := -INF
var _xp_counted_at := -INF
var _coin_counted_at := -INF
var _shown_level := 0

# Layout (CSS px).
var r_panel: Rect2
var r_hero: Rect2
var r_banner: Rect2
var banner_w := 215.3   # the band, without its tails
var r_picture: Rect2
var r_card: Rect2
var r_stats: Array[Rect2] = []
var r_xp: Rect2
var r_coins: Rect2
var r_level: Rect2
var r_home: Rect2
var r_again: Rect2
var place_at := Vector2.ZERO
# Sizes live takes from the screen's height (results.css clamps in vh), set by layout().
var place_px := 54.6     # the placement number
var ribbon_k := 1.0      # the ribbon, over its size at 390 tall
var badge := 28.9        # the level badge
var track_h := 12.5
var reward_font := 20.45
var stat_dy := 0.0       # .result-stat padding over its 390-tall value
var stat_w := 426.1
var reward_icon := 25.6
var feet := STAND_FEET
## The stand's picture was taken under Rex: where the feet stood in it, and how wide 1 m was (share of its width).
const STAND_FEET := Vector2(0.4909, 0.7546)
const STAND_METRE := 0.3588
var _stand_k := 1.0
## The character on it (set_hero), drawn by a layer of its own: its picture needs its own shader.
var _hero: ResultsHero
var _hero_layer: Control
var _hero_xf := Transform2D.IDENTITY
var tufts := [Vector3(0.7375, 0.7307, 0), Vector3(0.3953, 0.7022, 1), Vector3(0.25, 0.8122, 2), Vector3(0.7481, 0.80, 3)]

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS   # (the small board on the strip)
	for name in PAD:
		_tex[name] = load(DIR + name + ".png")
	for name in ["stage-stand", "stage-shadow"]:
		_tex[name] = load(DIR + name + ".png")
	_rounded = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_rounded_500 = load("res://ui/mplus-rounded-1c-500-latin.woff2")
	_tex["tick"] = load("res://ui/lobby/tick.svg")
	_sky = ColorRect.new()
	_sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sky.show_behind_parent = true
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = SKY_SHADER
	_sky.material = _sky_mat
	add_child(_sky)
	_pass_layer = Control.new()
	_pass_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pass_layer.draw.connect(_draw_pass)
	add_child(_pass_layer)
	super._ready()

func _exit_tree() -> void:
	if pass_cards:
		pass_cards.stop()
		pass_cards = null
	_pending_pass = {}

## Shows a result (SimBridge.results). The reveal starts now.
func show_result(result: Dictionary) -> void:
	data = result
	var tier: String = data.get("tier", "out")
	_tex["banner"] = load(DIR + ("banner.png" if tier == "out" else tier + "/banner.png"))
	var sky: Array = SKIES.get(tier, SKIES.top)
	_sky_mat.set_shader_parameter("sky_center", sky[0])
	_sky_mat.set_shader_parameter("sky_mid", sky[1])
	_sky_mat.set_shader_parameter("sky_edge", sky[2])
	_shown_level = int(data.levelBefore.level)
	_t = 0.0
	# Reduced motion: the finished card at once.
	_skipped = bool(GameSettings.get_value("reducedMotion"))
	_revealed = _skipped
	if _skipped:
		_t = float(data.timeline.actionsAt) + 400.0
	_ranked = {}
	strip = null
	_pending_pass = {}
	if pass_cards:
		pass_cards.stop()
		pass_cards = null
	_lift = 1.0
	_lift_from = 1.0
	_lift_to = 1.0
	_lift_at = -1e9
	layout()
	queue_redraw()

## The character the player played, on the stand (matchResults.ts setHero): `sim` poses them, with the face of
## the result.
func set_hero(sim: SimBridge, character: String, face := "") -> void:
	_hero = ResultsHero.new()
	add_child(_hero)
	var shown := r_picture.size.x * get_viewport().get_screen_transform().get_scale().x * get_global_transform().get_scale().x
	if not _hero.take(sim, character, face if face != "" else str(data.get("tier", "out")), clampi(roundi(shown), 320, 1024), STAND_ASPECT):
		_hero.queue_free()
		_hero = null
		return
	feet = _hero.feet
	_stand_k = _hero.metre / STAND_METRE
	for i in tufts.size():
		tufts[i] = Vector3(_hero.tufts[i].x, _hero.tufts[i].y, i)
	_hero_layer = Control.new()
	_hero_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/preview_composite.gdshader")
	_hero_layer.material = mat
	_hero_layer.draw.connect(func() -> void:
		_hero_layer.draw_set_transform_matrix(_hero_xf)
		_hero_layer.draw_texture_rect(_hero.get_texture(), r_picture, false))
	add_child(_hero_layer)
	if _pass_layer:
		move_child(_pass_layer, -1)
	queue_redraw()

## A ranked match's change (matchResults.ts setRanked): the strip plays once the reveal is over.
func set_ranked(change: Dictionary) -> void:
	_ranked = change
	_play_ranked()

func _play_ranked() -> void:
	if _ranked.is_empty() or not _revealed or data.is_empty():
		return
	strip = RankStrip.new(_ranked)
	strip.sound.connect(func(name: String, amount: float) -> void: ranked_sound.emit(name, amount))
	_ranked = {}
	var still := bool(GameSettings.get_value("reducedMotion"))
	strip.play(still)
	layout()
	if still and strip.data.promo is Dictionary:
		promoted.emit(strip.data.promo)

## What the match moved on the battle pass (matchResults.ts setPassProgress): plays once the reveal is over.
func set_pass_progress(progress: Dictionary) -> void:
	_pending_pass = progress
	if progress.is_empty():
		if pass_cards:
			pass_cards.stop()
			pass_cards = null
			_update_lift(false)
			if _pass_layer:
				_pass_layer.queue_redraw()
		return
	_play_pass()

func _play_pass() -> void:
	if _pending_pass.is_empty() or not _revealed or data.is_empty():
		return
	if pass_cards == null:
		pass_cards = ResultsPass.new()
		pass_cards.sound.connect(func(name: String, progress: float) -> void: sound.emit(name, progress))
	var still := bool(GameSettings.get_value("reducedMotion"))
	pass_cards.play(_pending_pass, still)
	_pending_pass = {}
	_update_lift(not still)
	if _pass_layer:
		_pass_layer.queue_redraw()

## matchResults.ts makeRoomForPass: shrink the character and island toward the head while pass cards sit under them.
func _update_lift(animate: bool) -> void:
	var target := 1.0
	var pass_h := pass_cards.total_height() if pass_cards else 0.0
	if pass_h > 0.0 and r_picture.size.x > 0.0:
		var pass_top := size.y - maxf(8.0, safe_bottom) - pass_h
		var pass_w := ResultsPass.pass_width(self)
		var island_bottom := r_picture.position.y + r_picture.size.y * ISLAND_BOTTOM
		var island_left := r_picture.position.x + r_picture.size.x * 0.5 - r_picture.size.x * ISLAND_HALF_WIDTH
		var overlap := island_bottom + PASS_GAP_PX - pass_top
		if overlap > 0.0 and pass_w > island_left:
			target = maxf(MIN_LIFT, (island_bottom - r_picture.position.y - overlap) / maxf(1.0, island_bottom - r_picture.position.y))
	if absf(target - _lift_to) < 0.0005:
		return
	_lift_to = target
	if animate:
		_lift_from = _lift
		_lift_at = _t
	else:
		_lift = target
		_lift_from = target
		_lift_at = -1e9
		_aim_sky()

func _aim_sky() -> void:
	if _sky_mat == null:
		return
	var chest := Vector2(r_picture.get_center().x, r_picture.position.y + 0.42 * r_picture.size.x * _lift)
	_sky_mat.set_shader_parameter("center_px", chest)

func _draw_pass() -> void:
	if pass_cards == null or not pass_cards.active:
		return
	ci = _pass_layer
	base_xf = Transform2D.IDENTITY
	ci_zoom = 1.0
	pass_cards.draw(self)
	ci = self
	base_xf = Transform2D.IDENTITY

## Who in the team is ready (matchResults.ts setTeamReady); {} hides the line.
func set_team(view: Dictionary) -> void:
	if view == team:
		return
	var members: Array = view.get("members", [])
	var resized := members.size() != (team.get("members", []) as Array).size()
	for m in members:
		var id := str(m.id)
		if _ready_was.has(id) and _ready_was[id] != bool(m.ready):
			_changed_at[id] = _t
		_ready_was[id] = bool(m.ready)
	if members.is_empty():
		_ready_was.clear()
		_changed_at.clear()
	team = view
	if resized and not data.is_empty():
		layout()
	queue_redraw()

func _self_ready() -> bool:
	for m in team.get("members", []):
		if m.self and m.ready:
			return true
	return false

func layout() -> void:
	var w := size.x
	var h := size.y
	# .results-screen padding: max(16, safe) each side; the panel: 0.85fr / 1.15fr, gap clamp(14, 3vw, 36).
	var pl := maxf(16.0, safe_left)
	var pr := maxf(16.0, safe_right)
	var pt := maxf(16.0, safe_top)
	var pb := maxf(16.0, safe_bottom)
	r_panel = Rect2(pl, pt, w - pl - pr, h - pt - pb)
	var gap := clampf(0.03 * w, 14.0, 36.0)
	var col := (r_panel.size.x - gap) / 2.0
	var hero_w := col * 0.85
	var card_w := col * 1.15
	r_hero = Rect2(r_panel.position.x, r_panel.position.y + 4.0, hero_w, r_panel.size.y - 10.0)
	# The hero column: the ribbon, then the stage (as wide as fits under it), centred as one group.
	var title_size := clampf(0.064 * h, 22.0, 32.0)
	ribbon_k = clampf(0.115 * h, 40.0, 54.0) / 44.85
	place_px = clampf(0.14 * h, 40.0, 92.0)
	badge = clampf(0.074 * h, 28.0, 40.0)
	track_h = clampf(0.032 * h, 12.0, 18.0)
	var ribbon_h := 45.0 * ribbon_k
	var banner_h := ribbon_h + 11.0 * ribbon_k + (clampf(0.03 * h, 12.0, 18.0) + 6.0 if data.get("outlasted", "") != "" else 0.0)
	var stage_h := minf(r_hero.size.y - banner_h - 4.0, minf(0.72 * h, 600.0))
	var pic_w := minf(hero_w, stage_h / STAND_ASPECT)
	var pic_h := pic_w * STAND_ASPECT
	var group := banner_h + 4.0 + pic_h
	var top := r_hero.position.y + (r_hero.size.y - group) / 2.0
	# (.result-banner h2: as wide as its title, 3 px edges and clamp(20, 4vw, 30) beside it; the tails 0.6 of its height more.)
	banner_w = text_width(display_font(), str(data.get("title", "")), _title_px(), _title_px() * 0.04) + 6.0 + 2.0 * clampf(0.04 * size.x, 20.0, 30.0)
	r_banner = Rect2(r_hero.get_center().x - banner_w / 2.0 - 26.9 * ribbon_k, top, banner_w + 53.8 * ribbon_k, ribbon_h + 11.0 * ribbon_k)
	r_picture = Rect2(r_hero.get_center().x - pic_w / 2.0, top + banner_h + 4.0, pic_w, pic_h)
	# The card on the right: stats, rewards and level, the rank's change, the team, the buttons; the placement
	# sits on its top. Too tall for the panel: the whole of it is laid out smaller (fitCard; 0.7 at least).
	var cx := r_panel.end.x - card_w
	card_z = 1.0
	var card_h := _measure_card(card_w)
	var room := r_panel.size.y - 16.0
	if card_h + 0.82 * place_px > room:
		card_z = maxf(0.7, snappedf(room / (card_h + 0.82 * place_px), 0.001))
		card_h = _measure_card(card_w / card_z)
	# (tuned: the card measured 1.6 px low at both 844 x 390 and the iPhone 15 with 46)
	var place_h := 0.82 * place_px - 1.97
	var gtop := r_panel.position.y + (r_panel.size.y - (card_h + place_h) * card_z) / 2.0
	r_card = Rect2(cx, gtop + place_h * card_z, card_w / card_z, card_h)
	_card_xf = Transform2D(0.0, Vector2.ONE * card_z, 0.0, r_card.position) * Transform2D(0.0, -r_card.position)
	place_at = Vector2(cx + 7.0, r_card.position.y - 1.0 * place_px / 54.6)
	_place_card()
	if _sky:
		_sky.position = Vector2.ZERO
		_sky.size = size
		_sky_mat.set_shader_parameter("size_px", size)
		_sky_mat.set_shader_parameter("ray_reach", 0.53 * maxf(w, h))
	if _pass_layer:
		_pass_layer.position = Vector2.ZERO
		_pass_layer.size = size
	_update_lift(false)
	_aim_sky()

var _pad := 10.0
var _rgap := 8.0
var _stat_h := 59.6
var _team_h := 0.0

## The card's height when it is `w` wide (CSS px), and the sizes its insides take from that.
func _measure_card(w: float) -> float:
	var h := size.y
	_pad = clampf(0.026 * h, 10.0, 20.0)
	_rgap = clampf(0.022 * h, 8.0, 14.0)
	stat_w = w - 2.0 * (_pad + 3.0)
	if "--log-layout" in DevArgs.list():
		print("[results] card inner width %.1f" % stat_w)
	# The stat tiles' insides scale with the card (cqi) and their lines round to whole px: measured
	# live at inner widths 426.1 (844 x 390) and 405.7 (iPhone 15, notch), in between by width; others
	# from their letters (_label_line).
	stat_dy = clampf(0.014 * h, 5.0, 10.0) - 5.46
	_stat_h = (_by_width(59.6, 56.4) if _tuned() else 15.92 + 1.05 * clampf(0.062 * stat_w, 18.0, 34.0) + _label_line()) + 2.0 * stat_dy
	# .result-reward: font clamp(15px, 4.8cqi, 26px), icon clamp(20px, 6cqi, 32px) of the card's
	# inner width (narrower on a notched phone); the pill is the icon plus 3 px padding and 2.5 px border.
	reward_font = clampf(0.048 * stat_w, 15.0, 26.0)
	reward_icon = clampf(0.06 * stat_w, 20.0, 32.0)
	# The team's line: chips two to a row, 6 px between rows, and the clock's line 5 px under them.
	var mates: int = (team.get("members", []) as Array).size()
	var rows := 0 if mates == 0 else 1 if mates <= 2 else 2
	_team_h = rows * _chip_h() + (rows - 1) * 6.0 + 5.0 + roundf(clampf(0.028 * h, 11.0, 13.0) * 1.5) if rows > 0 else 0.0
	var out := 6.0 + 2.0 * _pad + _stat_h + reward_icon + 10.0 + clampf(0.12 * h, 44.0, 58.0) + 4.0 + 2.0 * _rgap
	if rows > 0:
		out += _team_h + _rgap
	if strip:
		out += 8.0 + strip.height(self, stat_w) + _rgap
	return out

## The card's boxes, from its top left corner.
func _place_card() -> void:
	var h := size.y
	var inner_w := stat_w
	var x0 := r_card.position.x + 3.0 + _pad
	var y := r_card.position.y + 3.0 + _pad
	var sg := 8.0
	var sw := (inner_w - 2.0 * sg) / 3.0
	r_stats = [Rect2(x0, y, sw, _stat_h), Rect2(x0 + sw + sg, y, sw, _stat_h), Rect2(x0 + 2.0 * (sw + sg), y, sw, _stat_h)]
	y += _stat_h + _rgap
	var font := display_font()
	var loot_h := reward_icon + 10.0
	# Measured live: 25 px around the icon and the amount, 7.9 px between the pills.
	var xp_w := 6.5 + reward_icon + 5.0 + text_width(font, "+%d XP" % int(data.get("xp", 0)), reward_font) + 13.5
	var coin_w := 6.5 + reward_icon + 5.0 + text_width(font, "+%d" % int(data.get("coins", 0)), reward_font) + 13.5
	r_xp = Rect2(x0, y, xp_w, loot_h)
	r_coins = Rect2(r_xp.end.x + 7.9, y, coin_w, loot_h)
	r_level = Rect2(r_coins.end.x + 12.0, y + (loot_h - badge) / 2.0, x0 + inner_w - r_coins.end.x - 12.0, badge)
	if "--log-layout" in DevArgs.list():
		print("[results] xp pill %.1f coin pill %.1f text %.1f / %.1f at %.2f px" % [r_xp.size.x, r_coins.size.x, text_width(font, "+%d XP" % int(data.get("xp", 0)), reward_font), text_width(font, "+%d" % int(data.get("coins", 0)), reward_font), reward_font])
		print("[results] card %s zoom %.3f stats y %.1f h %.1f loot y %.1f h %.1f level %s actions y %.1f" % [r_card, card_z, r_stats[0].position.y, _stat_h, y, loot_h, r_level, y + loot_h + _rgap])
	y += loot_h + _rgap
	if strip:
		r_strip = Rect2(x0, y + 8.0, inner_w, strip.height(self, inner_w))
		y = r_strip.end.y + _rgap
	r_team = Rect2(x0, y, inner_w, _team_h)
	if _team_h > 0.0:
		y += _team_h + _rgap
	var again_h := clampf(0.12 * h, 44.0, 58.0)
	var home_h := clampf(0.11 * h, 40.0, 52.0)
	var hw := (inner_w - 10.0) * 0.35
	r_home = Rect2(x0, y + again_h - home_h, hw, home_h)
	r_again = Rect2(x0 + hw + 10.0, y, inner_w - hw - 10.0, again_h)

func _process(delta: float) -> void:
	_t += delta * 1000.0
	if not data.is_empty():
		_sounds()
	if not _revealed and not data.is_empty() and _t >= float(data.timeline.actionsAt) + 150.0:
		_revealed = true
		_play_ranked()
		_play_pass()
	if strip and strip.step(delta * 1000.0) and strip.data.promo is Dictionary:
		promoted.emit(strip.data.promo)
	if pass_cards and pass_cards.active:
		if pass_cards.step(delta * 1000.0):
			_update_lift(not bool(GameSettings.get_value("reducedMotion")))
		if _pass_layer:
			_pass_layer.queue_redraw()
	if _lift != _lift_to:
		var lk := clampf((_t - _lift_at) / LIFT_MS, 0.0, 1.0)
		_lift = lerpf(_lift_from, _lift_to, bezier(lk, 0.3, 0.7, 0.3, 1.0))
		if lk >= 1.0:
			_lift = _lift_to
		_aim_sky()
	_sky_mat.set_shader_parameter("ray_turn", fmod(_t / 80000.0, 1.0) * TAU)
	queue_redraw()

## The live screen's sounds at the same moments: the title's sting at once, the medal as the place
## lands, each stat popping in a step higher, the XP and coin counts ticking (and their landing),
## a level up. A skipped reveal stays quiet.
func _sounds() -> void:
	var tl: Dictionary = data.timeline
	_once("title", 0.0, "title-" + str(data.get("tier", "out")), 0.0)
	if _skipped:
		return
	_once("medal", float(tl.place) + PLACE_HIT_MS, "medal", 0.0)
	var stat_times := [float(tl.stats[0]), (float(tl.stats[0]) + float(tl.stats[1])) / 2.0, float(tl.stats[1])]
	for i in stat_times.size():
		_once("stat%d" % i, stat_times[i], "stat", i / 2.0)
	_ticks("xp", float(data.get("xp", 0)), float(tl.xp), float(tl.xpMs))
	_ticks("coins", float(data.get("coins", 0)), float(tl.coinsAt), float(tl.coinMs))
	if _level_up_pending:
		_level_up_pending = false
		sound.emit("level-up", 1.0)

func _once(key: String, at: float, name: String, progress: float) -> void:
	if _t >= at and not _sounded.has(key):
		_sounded[key] = true
		sound.emit(name, progress)

func _ticks(kind: String, target: float, at: float, ms: float) -> void:
	if target <= 0.0 or _t < at or _sounded.has(kind + "-done"):
		return
	var k := _count(at, ms, 2.0)
	var value := roundf(target * k)
	if value != _tick_value[kind]:
		_tick_value[kind] = value
		if value < target and _t - float(_tick_at[kind]) >= float(TICK_GAP_MS[kind]):
			_tick_at[kind] = _t
			sound.emit("xp-tick" if kind == "xp" else "coin-tick", k)
	if value >= target:
		_sounded[kind + "-done"] = true
		sound.emit("xp-done" if kind == "xp" else "coin-done", 1.0)

# --- Input --------------------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	var pressed := false
	var released := false
	var at := Vector2.ZERO
	if event is InputEventScreenTouch:
		pressed = event.pressed
		released = not event.pressed
		at = event.position
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		pressed = event.pressed
		released = not event.pressed
		at = event.position
	else:
		return
	accept_event()
	var link := _report_rect()
	if pressed and link.has_point(at):
		_pressing = "report"
		queue_redraw()
		return
	if released and _pressing == "report":
		_pressing = ""
		queue_redraw()
		if link.has_point(at):
			report.emit()
		return
	if not _revealed:
		# Tapping anywhere jumps to the end of the reveal.
		if pressed:
			_skipped = true
			_revealed = true
			_t = maxf(_t, float(data.timeline.actionsAt) + 400.0)
			_play_ranked()
			_play_pass()
		return
	at = _card_xf.affine_inverse() * at
	if pressed:
		_pressing = "home" if r_home.has_point(at) else "again" if r_again.has_point(at) else ""
	elif released and _pressing != "":
		var which := _pressing
		_pressing = ""
		if which == "home" and r_home.has_point(at):
			home.emit()
		elif which == "again" and r_again.has_point(at):
			play_again.emit()

## .result-report-link: a white pill in the top right corner.
func _report_rect() -> Rect2:
	if report_label == "":
		return Rect2()
	var w := text_width(load("res://ui/mplus-rounded-1c-700-latin.woff2"), report_label, 12.5) + 28.0
	return Rect2(size.x - maxf(10.0, safe_right) - w, maxf(6.0, safe_top), w, 32.0)

func _draw_report() -> void:
	var r := _report_rect()
	if not r.has_area():
		return
	round_rect(r, 16.0, INK_RS)
	round_rect(r.grow(-2.0), 14.0, Color("e3e6e8") if _pressing == "report" else Color.WHITE)
	text(load("res://ui/mplus-rounded-1c-700-latin.woff2"), report_label, r, 12.5, INK_RS)

# --- The reveal's clock --------------------------------------------------------------------------

## 0..1 through an animation of `ms` starting at `at` (1 once skipped).
func _k(at: float, ms: float) -> float:
	if _skipped:
		return 1.0
	return clampf((_t - at) / ms, 0.0, 1.0)

func _count(at: float, ms: float, power: float) -> float:
	if _skipped:
		return 1.0
	var p := clampf((_t - at) / maxf(ms, 1.0), 0.0, 1.0)
	return 1.0 - pow(1.0 - p, power)

## results-pop: opacity 0 -> 1, scale 0.6 -> 1 on cubic-bezier(.2, .9, .3, 1.35).
func _pop(at: float, ms := 340.0) -> Vector2:
	var k := _k(at, ms)
	return Vector2(clampf(k * 4.0, 0.0, 1.0) if k < 1.0 else 1.0, lerpf(0.6, 1.0, bezier(k, 0.2, 0.9, 0.3, 1.35)))

## results-rise: opacity 0 -> 1, 24 px up into place.
func _rise(at: float, ms: float, curve: Array) -> Vector2:
	var k := _k(at, ms)
	var e := bezier(k, curve[0], curve[1], curve[2], curve[3])
	return Vector2(e if k < 1.0 else 1.0, 24.0 * (1.0 - e))

## Draws with a transform about `pivot` (scale), offset by `shift`.
func _push(pivot: Vector2, scale_by: Vector2, shift := Vector2.ZERO, rot := 0.0) -> void:
	set_xf(_xf_now * _about(pivot, scale_by, shift, rot))

static func _about(pivot: Vector2, scale_by: Vector2, shift := Vector2.ZERO, rot := 0.0) -> Transform2D:
	return Transform2D(rot, scale_by, 0.0, pivot + shift) * Transform2D(0.0, -pivot)

func _pop_transform() -> void:
	set_xf(_xf_now)

## What _push works in: the screen, or the (shrunk) card.
var _xf_now := Transform2D.IDENTITY

# --- Drawing ------------------------------------------------------------------------------------

func _draw() -> void:
	if data.is_empty():
		return
	var tl: Dictionary = data.timeline
	_draw_stage()
	_draw_banner()
	_draw_report()
	_xf_now = _card_xf
	ci_zoom = card_z
	_pop_transform()
	_draw_card(tl)
	_xf_now = Transform2D.IDENTITY
	ci_zoom = 1.0
	_pop_transform()
	# TAP TO SKIP while the reveal runs.
	if not _revealed and _t > 900.0:
		var ph := fmod((_t - 900.0) / 1400.0, 1.0)
		var a := lerpf(0.35, 0.9, ease_in_out(ph * 2.0 if ph < 0.5 else 2.0 - ph * 2.0))
		var sy := size.y - maxf(6.0, safe_bottom) - 14.0
		text(display_font(), data.labels.skip, Rect2(0, sy, size.x, 14.0), 12.0, Color(1, 1, 1, a), HORIZONTAL_ALIGNMENT_CENTER, 1.0, 1.0, Color(INK_RS, a), 1.2)

func _draw_card(tl: Dictionary) -> void:
	# The placement: rises in as it counts down from the field to the player's place.
	var place := _rise(float(tl.place) - 60.0, 380.0, [0.2, 0.7, 0.2, 1.0])
	var field := float(data.field)
	var target := float(data.placement)
	var shown := target
	if field > target:
		shown = roundf(field + (target - field) * _count(float(tl.place) - PLACE_COUNT_LEAD_MS, PLACE_COUNT_LEAD_MS + PLACE_HIT_MS, 3.0))
	_draw_place(int(shown), place.x, place.y)
	# The card slides in from the right.
	var ck := _k(120.0, 420.0)
	var ce := bezier(ck, 0.2, 0.9, 0.3, 1.05)
	var card_alpha := ce if ck < 1.0 else 1.0
	_push(Vector2.ZERO, Vector2.ONE, Vector2(40.0 * (1.0 - ce), 0))
	nine(_tex["card"], r_card, PAD["card"], 22.0, DENSITY, Color(1, 1, 1, card_alpha))
	_pop_transform()
	if card_alpha <= 0.0:
		return
	var shift := Vector2(40.0 * (1.0 - ce), 0)
	var stat_times := [float(tl.stats[0]), (float(tl.stats[0]) + float(tl.stats[1])) / 2.0, float(tl.stats[1])]
	var kinds := [["icon-ko", data.labels.kos, Color("d63a2c"), Color("b8281d")], ["icon-damage", data.labels.damage, Color("e06a14"), Color("b4530f")], ["icon-time", data.labels.survived, Color("2f8a14"), Color("267410")]]
	var values := [float(data.kos), float(data.damage), float(data.survival)]
	for i in 3:
		var r: Rect2 = r_stats[i]
		r.position += shift
		var pop := _pop(stat_times[i])
		if pop.x <= 0.0:
			continue
		_push(r.get_center(), Vector2(pop.y, pop.y))
		var m := Color(1, 1, 1, pop.x * card_alpha)
		nine(_tex["stat"], r, PAD["stat"], 14.0, DENSITY, m)
		# .result-stat: icon clamp(24, 7cqi, 40) after 2.5 border + 1.8cqi padding, then a 1.6cqi gap;
		# value clamp(18, 6.2cqi, 34) at line-height 1.05, label clamp(9.5, 2.6cqi, 13) spaced .05em.
		var icon := clampf(0.07 * stat_w, 24.0, 40.0)
		var vfont := clampf(0.062 * stat_w, 18.0, 34.0)
		var lfont := clampf(0.026 * stat_w, 9.5, 13.0)
		# (Cards up to 330 wide inside leave the icons out: the numbers need the room.)
		if stat_w > 330.0:
			sprite(_tex[kinds[i][0]], Vector2(r.position.x + 2.5 + 0.018 * stat_w + icon / 2.0, r.get_center().y), Vector2(icon, icon), PAD[kinds[i][0]], m)
		var v := roundf(float(values[i] * _count(stat_times[i], COUNT_MS if values[i] > 0.0 else 1.0, 3.0)))
		var vt := _format(i, int(v))
		var tx := r.position.x + (1.95 + 0.104 * stat_w if stat_w > 330.0 else 2.5 + 0.018 * stat_w)
		_text_at(display_font(), vt, Vector2(tx, r.position.y + stat_dy + (_by_width(7.5, 8.3) if _tuned() else 7.96)), vfont * 1.05, vfont, Color(kinds[i][2], m.a))
		# (Live cuts a long label with dots: "HAYATTA KA…". Here it is set smaller, whole.)
		var label_w := text_width(_rounded, str(kinds[i][1]), lfont, 0.05 * lfont)
		lfont *= minf(1.0, (r.end.x - 2.5 - 0.018 * stat_w - tx) / maxf(1.0, label_w))
		_text_at(_rounded, kinds[i][1], Vector2(tx, r.position.y + stat_dy + (_by_width(35.2, 35.1) if _tuned() else 7.96 + 1.05 * vfont)), (_by_width(17.0, 15.0) if _tuned() else _label_line()), lfont, Color(kinds[i][3], m.a), 0.05 * lfont)
		_pop_transform()
	_draw_rewards(tl, shift, card_alpha)
	if strip:
		strip.draw(self, Rect2(r_strip.position + shift, r_strip.size), _card_xf, card_alpha)
	if not team.is_empty():
		_draw_team(shift, card_alpha)
	_draw_actions(tl, shift, card_alpha)

## A live measurement at the card's inner width 426.1 (`at_wide`) and 405.7 (`at_narrow`), in between
## (and a little past) by the card's width now.
func _by_width(at_wide: float, at_narrow: float) -> float:
	var t := clampf((stat_w - 426.1) / (405.7 - 426.1), -1.0, 2.0)
	return at_wide + (at_narrow - at_wide) * t

func _tuned() -> bool:
	return stat_w > 400.0 and stat_w < 427.0

## A stat's label line by its letters' size (live measurements at cards 327.6 to 498.7 wide inside).
func _label_line() -> float:
	var px := clampf(0.026 * stat_w, 9.5, 13.0)
	var at := [[9.5, 13.0], [10.55, 14.1], [11.08, 15.9], [11.54, 16.7], [13.0, 19.5]]
	for i in at.size() - 1:
		if px <= at[i + 1][0]:
			return remap(px, at[i][0], at[i + 1][0], at[i][1], at[i + 1][1])
	return 19.5

func _format(i: int, v: int) -> String:
	if i == 1:
		return Words.number(v)
	if i == 2:
		return "%d:%02d" % [v / 60, v % 60]
	return str(v)

## Text whose line box starts at `at` (CSS px; line height `line`), left aligned.
func _text_at(font: Font, s: String, at: Vector2, line: float, size_px: float, color: Color, spacing := 0.0) -> void:
	text(font, s, Rect2(at, Vector2(400, line)), size_px, color, HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, INK, spacing)

func _title_px() -> float:
	return clampf(0.054 * size.y, 19.0, 27.0) if data.get("long", false) else clampf(0.064 * size.y, 22.0, 32.0)

func _draw_banner() -> void:
	# results-drop: falls 40 px and shrinks from 1.2 into place (420 ms, a little overshoot).
	var k := _k(0.0, 420.0)
	var e := bezier(k, 0.2, 0.9, 0.3, 1.25)
	var a := clampf(k * 3.0, 0.0, 1.0) if k < 1.0 else 1.0
	var s := lerpf(1.2, 1.0, e)
	var c := r_banner.get_center()
	_push(c, Vector2(s, s), Vector2(0, -40.0 * (1.0 - e)))
	# The captured ribbon (269.1 x 55.6, 10 px round it): its ends as they are, the band between them to size.
	var tex: Texture2D = _tex["banner"]
	var full := Rect2(r_banner.position, Vector2(r_banner.size.x, 55.6 * ribbon_k)).grow(PAD["banner"] * ribbon_k)
	var end := 60.0
	var th := float(tex.get_height())
	var tw := float(tex.get_width())
	var ew := end * ribbon_k
	draw_texture_rect_region(tex, Rect2(full.position, Vector2(ew, full.size.y)), Rect2(0, 0, end * DENSITY, th), Color(1, 1, 1, a))
	draw_texture_rect_region(tex, Rect2(full.position.x + ew, full.position.y, full.size.x - 2.0 * ew, full.size.y), Rect2(end * DENSITY, 0, tw - 2.0 * end * DENSITY, th), Color(1, 1, 1, a))
	draw_texture_rect_region(tex, Rect2(full.end.x - ew, full.position.y, ew, full.size.y), Rect2(tw - end * DENSITY, 0, end * DENSITY, th), Color(1, 1, 1, a))
	var tier: String = data.tier
	var title_size := _title_px()
	var ribbon := Rect2(r_banner.position.x + 26.9 * ribbon_k, r_banner.position.y, banner_w, 44.8 * ribbon_k)
	text(display_font(), data.title, ribbon.grow_individual(0, 2.0, 0, -4.0), title_size, Color(Color("0f2140") if tier == "win" else Color.WHITE, a), HORIZONTAL_ALIGNMENT_CENTER, 0.0, 0.0, INK, title_size * 0.04)
	_pop_transform()
	var small: String = data.get("outlasted", "")
	if small != "":
		var rise := _rise(160.0, 320.0, [0.0, 0.0, 0.58, 1.0])
		text(display_font(), small, Rect2(r_banner.position.x - 40.0, r_banner.position.y + 55.8 * ribbon_k + 4.0 + rise.y, r_banner.size.x + 80.0, 14.0), clampf(0.03 * size.y, 12.0, 18.0), Color(1, 1, 1, rise.x), HORIZONTAL_ALIGNMENT_CENTER, 1.0, 1.0, Color(INK_RS, rise.x), 0.6)

func _draw_place(n: int, alpha: float, dy: float) -> void:
	var font := display_font()
	var big := place_px
	var q := big / 54.6
	var x := place_at.x
	var base := place_at.y + dy   # bottom of the line
	var white := Color(1, 1, 1, alpha)
	var hw := text_width(font, "#", big * 0.52)
	text(font, "#", Rect2(x, base - 49.0 * q, hw + 2.0, 32.0 * q), big * 0.52, white, HORIZONTAL_ALIGNMENT_LEFT)
	x += hw + big * 0.52 * 0.04
	var nw := text_width(font, str(n), big)
	text(font, str(n), Rect2(x, base - 45.4 * q, nw + 2.0, 42.6 * q), big, white, HORIZONTAL_ALIGNMENT_LEFT)
	x += nw + big * 0.08
	text(font, data.of, Rect2(x, base - 25.0 * q, 400.0, 25.0 * q), big * 0.4, white, HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, INK, big * 0.4 * 0.02)

func _draw_rewards(tl: Dictionary, shift: Vector2, card_alpha: float) -> void:
	var font := display_font()
	var loot := float(tl.loot)
	var xp_v := roundf(float(data.xp) * _count(float(tl.xp), float(tl.xpMs), 2.0))
	var coin_v := roundf(float(data.coins) * _count(float(tl.coinsAt), float(tl.coinMs), 2.0))
	for which in [["xp", r_xp, loot, "icon-xp", "+%d XP" % int(xp_v), float(tl.xp) + float(tl.xpMs)], ["coins", r_coins, loot + 90.0, "icon-coin", "+%d" % int(coin_v), float(tl.coinsAt) + float(tl.coinMs)]]:
		var r: Rect2 = which[1]
		r.position += shift
		var pop := _pop(which[2], 320.0)
		if pop.x <= 0.0:
			continue
		# results-bump when the count lands.
		var bump := 1.0
		var since: float = _t - float(which[5])
		if not _skipped and since >= 0.0 and since < 260.0:
			var b := since / 260.0
			bump = 1.0 + 0.18 * (b / 0.45 if b < 0.45 else (1.0 - b) / 0.55)
		var pill := _xf_now * _about(r.get_center(), Vector2(pop.y, pop.y))
		set_xf(pill)
		var m := Color(1, 1, 1, pop.x * card_alpha)
		nine(_tex["reward"], r, PAD["reward"], 17.0, DENSITY, m)
		sprite(_tex[which[3]], Vector2(r.position.x + 7.5 + reward_icon / 2.0, r.get_center().y), Vector2(reward_icon, reward_icon), PAD[which[3]], m)
		var tx := r.position.x + 7.5 + reward_icon + 5.0
		var tw := text_width(font, which[4], reward_font)
		# The number bumps about its own centre when the count lands.
		set_xf(pill * _about(Vector2(tx + tw / 2.0, r.get_center().y), Vector2(bump, bump)))
		_text_at(font, which[4], Vector2(tx, r.position.y + 7.6 * reward_icon / 25.6), reward_font + 0.05, reward_font, Color(INK_RS, m.a))
		_pop_transform()
	# The level: badge and bar, rising in; the bar fills with the XP, a level up bumps the badge.
	var rise := _rise(float(tl.level), 320.0, [0.0, 0.0, 0.58, 1.0])
	if rise.x <= 0.0:
		return
	var lr := r_level
	lr.position += shift + Vector2(0, rise.y)
	var before: Dictionary = data.levelBefore
	var level := int(before.level)
	var total: float = float(before.xp) + xp_v
	var needs: Array = data.needs
	var need := float(needs[0])
	var i := 0
	while total >= need and i < needs.size() - 1:
		total -= need
		level += 1
		i += 1
		need = float(needs[i])
	if _skipped:
		var after: Dictionary = data.levelAfter
		level = int(after.level)
		total = float(after.xp)
		need = float(after.need)
	if level > _shown_level:
		if _shown_level > 0 and not _skipped:
			_level_up_pending = true
		_shown_level = level
		_level_bumped_at = _t
	var m := Color(1, 1, 1, rise.x * card_alpha)
	var track := Rect2(lr.position.x + badge - 3.2, lr.get_center().y - track_h / 2.0 - 0.1, lr.size.x - badge + 3.2, track_h)
	nine(_tex["level-track"], track, PAD["level-track"], 6.0, DENSITY, m)
	var fill := Rect2(track.position + Vector2(2, 2), Vector2((track.size.x - 4.0) * clampf(total / need, 0.0, 1.0), track.size.y - 4.0))
	if fill.size.x > 0.0:
		draw_rect(fill, Color(Color("45b3f0"), m.a))
	var bc := lr.position + Vector2(badge, badge) / 2.0
	var bs := 1.0
	var since := _t - _level_bumped_at
	if since >= 0.0 and since < 360.0:
		var b := since / 360.0
		bs = 1.0 + 0.18 * (b / 0.45 if b < 0.45 else (1.0 - b) / 0.55)
	sprite(_tex["level-badge"], bc, Vector2(badge, badge), PAD["level-badge"], m, bs)
	text(display_font(), str(level), Rect2(bc - Vector2(badge / 2.0, 8.0), Vector2(badge, 16.0)), clampf(0.036 * size.y, 13.0, 19.0), Color(1, 1, 1, m.a))
	# (It stays: the animation ends at full strength, and has-level-up keeps it after the reveal.)
	if since >= 0.0 and is_finite(since):
		var u := since / 900.0 if not _skipped else 1.0
		var ua := clampf(u / 0.2, 0.0, 1.0)
		var uy := 8.0 * (1.0 - clampf(u / 0.2, 0.0, 1.0))
		var up := Rect2(lr.position.x + 30.0, lr.position.y - 15.0 + uy, text_width(display_font(), Words.t("LEVEL UP!"), 12.0) + 20.0, 20.0)
		nine(_tex["level-up"], up, PAD["level-up"], 9.0, DENSITY, Color(1, 1, 1, ua))
		text(display_font(), Words.t("LEVEL UP!"), up, 12.0, Color(1, 1, 1, ua))

func _draw_actions(tl: Dictionary, shift: Vector2, card_alpha: float) -> void:
	var rise := _rise(float(tl.actionsAt), 360.0, [0.2, 0.9, 0.3, 1.2])
	if rise.x <= 0.0:
		return
	var m := Color(1, 1, 1, rise.x * card_alpha)
	var font := display_font()
	var ready := _self_ready()
	for b in [["home", r_home, data.labels.home, 18.0, 0.72], ["again", r_again, team.get("again", data.labels.again), clampf(0.05 * size.y, 17.0, 21.0), 0.78]]:
		var r: Rect2 = b[1]
		r.position += shift + Vector2(0, rise.y + (3.0 if _pressing == b[0] else 0.0))
		nine(_tex["again-ready" if ready and b[0] == "again" else b[0]], r, PAD[b[0]], 13.0, DENSITY, m)
		text(font, b[2], Rect2(r.position, r.size - Vector2(0, 4.0)), b[3], Color(1, 1, 1, m.a), HORIZONTAL_ALIGNMENT_CENTER, 0.0, 0.0, INK, b[4])

func _chip_h() -> float:
	return maxf(clampf(0.084 * size.y, 30.0, 44.0), clampf(0.068 * size.y, 24.0, 36.0) + 8.0)

## Duo / Squad: a chip a teammate (face, name, dots or a tick once they're in), and the clock's words.
func _draw_team(shift: Vector2, alpha: float) -> void:
	var members: Array = team.members
	var h := size.y
	var cols := mini(members.size(), 2)
	var w := (r_team.size.x - 8.0 * (cols - 1)) / cols
	var chip_h := _chip_h()
	var face := clampf(0.068 * h, 24.0, 36.0)
	var dot := clampf(0.05 * h, 18.0, 24.0)
	var px := clampf(0.03 * h, 11.0, 14.0)
	for i in members.size():
		var m: Dictionary = members[i]
		var r := Rect2(r_team.position + Vector2((i % cols) * (w + 8.0), (i / cols) * (chip_h + 6.0)) + shift, Vector2(w, chip_h))
		var a := alpha
		if _changed_at.has(str(m.id)) and _t - float(_changed_at[str(m.id)]) < 320.0:
			# results-pop, with its own curve.
			var e := bezier((_t - float(_changed_at[str(m.id)])) / 320.0, 0.2, 0.9, 0.3, 1.4)
			a *= clampf(e, 0.0, 1.0)
			_push(r.get_center(), Vector2.ONE * (0.6 + 0.4 * e))
		else:
			_push(Vector2.ZERO, Vector2.ONE)
		var ink := Color(Color.WHITE if m.ready else INK_RS, a)
		round_rect(r, chip_h / 2.0, Color(INK_RS, a))
		round_rect(r.grow(-2.0), chip_h / 2.0 - 2.0, Color(READY_GREEN if m.ready else TILE, a))
		var f := Rect2(r.position.x + 4.0, r.get_center().y - face / 2.0, face, face)
		round_rect(f, face / 2.0, Color(INK_RS, a))
		round_rect(f.grow(-2.0), face / 2.0 - 2.0, Color(1, 1, 1, a))
		if m.character != null:
			var id := str(m.character)
			if not _faces.has(id):
				_faces[id] = load(ProfileScreen.picture_path(id, ""))
			rounded_pic(_faces[id], f.grow(-2.0), face / 2.0 - 2.0, a, LobbyScreen.head_crop(id, _faces[id]))
		var d := Rect2(r.end.x - 10.0 - dot, r.get_center().y - dot / 2.0, dot, dot)
		var nx := f.end.x + 6.0
		text(_rounded_500, fit_text(_rounded_500, str(m.name), px, d.position.x - 6.0 - nx), Rect2(nx, r.position.y, d.position.x - 6.0 - nx, chip_h), px, ink, HORIZONTAL_ALIGNMENT_LEFT)
		round_rect(d, dot / 2.0, Color(Color.WHITE if m.ready else TRACK, a))
		if m.ready:
			var k := clampf(0.034 * h, 12.0, 16.0)
			ci.draw_texture_rect(_tex["tick"], Rect2(d.get_center() - Vector2(k, k) / 2.0, Vector2(k, k)), false, Color(READY_GREEN, a))
		else:
			for j in 3:
				ci.draw_circle(d.get_center() + Vector2(-4.0 + 4.0 * j, 0.0), 1.5, Color(LABEL, a), true, -1.0, true)
		_pop_transform()
	var cpx := clampf(0.028 * h, 11.0, 13.0)
	var ch := roundf(cpx * 1.5)
	text(_rounded, str(team.clock), Rect2(r_team.position.x + shift.x, r_team.end.y - ch, r_team.size.x, ch), cpx, Color(Color("c2410c") if team.urgent else LABEL, alpha))

func _draw_stage() -> void:
	var p := r_picture
	var sky: Array = SKIES.get(data.tier, SKIES.top)
	var feet_at := p.position + feet * p.size
	var bob_t := 0.0 if _t < 700.0 else fmod((_t - 700.0) / 3600.0, 1.0)
	# The island's shadow below: arrives with it, then breathes.
	var dk := _k(20.0, 300.0)
	var da := lerpf(0.0, 0.45, ease_out(dk))
	var ds := lerpf(0.5, 1.0, ease_out(dk))
	if dk >= 1.0:
		var b := ease_in_out(bob_t * 2.0 if bob_t < 0.5 else 2.0 - bob_t * 2.0)
		da = lerpf(0.45, 0.28, b)
		ds = lerpf(1.0, 0.84, b)
	var lift_xf := _about(Vector2(p.get_center().x, p.position.y), Vector2(_lift, _lift)) if _lift < 0.9999 else Transform2D.IDENTITY
	var drop := Rect2(p.position.x + 0.27 * p.size.x, p.position.y + 0.955 * p.size.y, 0.46 * p.size.x, 0.036 * p.size.y)
	set_xf(lift_xf * _about(drop.get_center(), Vector2(ds, ds)))
	_ellipse(drop, Color(sky[2], da))
	_pop_transform()
	# The float: bobs 2.2% and rocks 0.8 degrees about the feet.
	var ty := 0.0
	var rot := 0.0
	if _t >= 700.0:
		var half := bob_t * 2.0 if bob_t < 0.5 else 2.0 - bob_t * 2.0
		ty = -0.022 * p.size.y * ease_in_out(half)
		var q := fmod(bob_t * 4.0, 1.0)
		var seg := int(bob_t * 4.0)
		var rots := [0.0, -0.8, 0.0, 0.8, 0.0]
		rot = deg_to_rad(lerpf(rots[seg], rots[seg + 1], ease_in_out(q)))
	var float_xf := lift_xf * Transform2D(rot, Vector2.ONE, 0.0, feet_at + Vector2(0, ty)) * Transform2D(0.0, -feet_at)
	# The ground (stand, its shadow, tufts) pops up, then gives under the landing.
	var gk := _k(20.0, 300.0)
	var ge := bezier(gk, 0.2, 0.9, 0.3, 1.2)
	var gsx := 1.0
	var gsy := 1.0
	var gty := 0.0
	var ga := 1.0
	if gk < 1.0:
		ga = clampf(gk / 0.6, 0.0, 1.0)
		if ge < 0.6:
			gsx = lerpf(0.7, 1.05, ge / 0.6)
			gsy = lerpf(0.5, 1.04, ge / 0.6)
		else:
			gsx = lerpf(1.05, 1.0, (ge - 0.6) / 0.4)
			gsy = lerpf(1.04, 1.0, (ge - 0.6) / 0.4)
		gty = 26.0 * (1.0 - ge)
	else:
		var give := _k(330.0, 300.0)
		if give < 1.0 and not _skipped:
			var g := ease_out(give)
			var w := g / 0.35 if g < 0.35 else (1.0 - g) / 0.65
			gty = 3.0 * w
			gsx = 1.0 + 0.03 * w
			gsy = 1.0 - 0.03 * w
	var gc := p.get_center()
	var ground_xf := float_xf * Transform2D(0.0, Vector2(gsx, gsy), 0.0, gc + Vector2(0, gty)) * Transform2D(0.0, -gc)
	set_xf(ground_xf)
	var ground := Rect2(feet_at - STAND_FEET * p.size * _stand_k, p.size * _stand_k)
	draw_texture_rect(_tex["stage-stand"], ground, false, Color(1, 1, 1, ga))
	# The character's shadow grows on the grass as they come down.
	var sk := _k(100.0, 230.0)
	var se := ease_in(sk)
	var sc := feet_at
	set_xf(ground_xf * Transform2D(0.0, Vector2.ONE * lerpf(0.35, 1.0, se), 0.0, sc) * Transform2D(0.0, -sc))
	draw_texture_rect(_tex["stage-shadow"], ground, false, Color(1, 1, 1, se * ga))
	set_xf(ground_xf)
	for tuft in tufts:
		var at: Vector2 = p.position + Vector2(tuft.x * p.size.x, tuft.y * p.size.y)
		var tw := 0.07 * p.size.x
		var root := at + Vector2(-0.035 * p.size.x + tw / 2.0, -0.066 * p.size.x + tw)
		var dur: float = 2.1 + float(tuft.z) * 0.37
		var ph := fmod((_t / 1000.0 + float(tuft.z) * 0.6) / dur, 1.0)
		var sway := lerpf(-7.0, 6.0, ease_in_out(ph * 2.0 if ph < 0.5 else 2.0 - ph * 2.0))
		set_xf(ground_xf * Transform2D(deg_to_rad(sway), Vector2.ONE, 0.0, root) * Transform2D(0.0, -root))
		draw_texture_rect(_tex["tuft"], Rect2(root - Vector2(tw / 2.0, tw), Vector2(tw, tw)).grow(PAD["tuft"] * tw / 18.6), false, Color(1, 1, 1, ga))
	# The character falls from above and lands with a small squash.
	var hk := _k(100.0, 300.0)
	var he := bezier(hk, 0.5, 0.0, 0.75, 0.6)
	var ha := clampf(he / 0.25, 0.0, 1.0) if hk < 1.0 else 1.0
	var hty := -48.0 * (1.0 - clampf(he / 0.76, 0.0, 1.0))
	var hsx := 1.0
	var hsy := 1.0
	if he > 0.76 and he < 1.0:
		var q := (he - 0.76) / 0.24
		var w := q / (0.1 / 0.24) if q < 0.1 / 0.24 else (1.0 - q) / (1.0 - 0.1 / 0.24)
		hsx = 1.0 + 0.05 * w
		hsy = 1.0 - 0.06 * w
	if _hero_layer:
		_hero_xf = float_xf * Transform2D(0.0, Vector2(hsx, hsy), 0.0, gc + Vector2(0, hty)) * Transform2D(0.0, -gc)
		(_hero_layer.material as ShaderMaterial).set_shader_parameter("fade", ha)
		_hero_layer.queue_redraw()
	_pop_transform()

func _ellipse(r: Rect2, color: Color) -> void:
	var pts := PackedVector2Array()
	for i in 32:
		var a := TAU * i / 32.0
		pts.append(r.get_center() + Vector2(cos(a) * r.size.x / 2.0, sin(a) * r.size.y / 2.0))
	draw_colored_polygon(pts, color)
