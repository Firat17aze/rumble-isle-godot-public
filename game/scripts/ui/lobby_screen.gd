# The lobby's chrome over the beach (ui/screens/lobby.ts + styles/lobby.css, skin.css): the profile
# pill with its XP line, the coin and gem wallets, settings and Discord, the four side buttons
# (Shop, Inventory, Friends, News), the emote and invite pill under the hero, the mode card and the
# Start ticket. Boxes are captured from the live lobby (tools/ref/live-shots.mjs LOBBY_SPRITES, at
# 2 px per CSS px); positions are the live page's at 844 x 390, kept to the safe area as the CSS is
# (left items from max(16px, safe-left), right items from max(16px, safe-right)).
class_name LobbyScreen
extends UiScreen

## A button was tapped: "start", "mode", "shop", "inventory", "friends", "news", "settings",
## "discord", "profile", "coins", "gems", "emote", "invite".
signal tapped(name: String)
## Another profile picture was picked in the pencil's menu.
signal portrait_picked(id: String)
## The emote menu's choice (emotePicker.ts "lobby"): a dance id, "" to end the dance playing.
signal emote_chosen(id: String)
## A teammate's menu: their profile.
signal view_player(id: String, name: String, level: int)

## The quick emote menu: the hero's dances ({id, name, rarity}) and their pictures; the dance playing.
var emote_items: Array = []
var emote_icons := {}
var dancing := "":
	set(v):
		if v != dancing:
			dancing = v
			queue_redraw()
var _emote_open := false
var _emote_press := -1

const DIR := "res://ui/lobby/"
const DENSITY := 2.0
const INK_L := Color("363c40")
## The live page's own boxes at 844 x 390 (CSS px): [name, x, y, w, h, side ("l" / "r" / "c")].
const BOXES := [
	["profile", 26.0, 16.0, 157.3, 46.0, "l"],
	["wallet-coin", 523.1, 23.0, 123.8, 32.0, "r"],
	["wallet-gem", 652.3, 23.0, 123.8, 32.0, "r"],
	["settings", 784.0, 17.0, 44.0, 44.0, "r"],
	["discord", 784.0, 73.0, 44.0, 44.0, "r"],
	["shop", 26.0, 78.0, 52.0, 52.0, "l"],
	["inventory", 26.0, 152.0, 52.0, 52.0, "l"],
	["friends", 26.0, 226.0, 52.0, 52.0, "l"],
	["news", 26.0, 300.0, 52.0, 52.0, "l"],
	["emote-pill", 370.5, 324.0, 103.0, 52.0, "c"],
	["map-pill", 624.0, 236.2, 204.0, 69.0, "r"],
	["start", 624.0, 313.2, 204.0, 68.8, "r"],
]
const LABELS := {"shop": "Shop", "inventory": "Inventory", "friends": "Friends", "news": "News"}
## Tap targets inside a box that are their own buttons (box-relative CSS px).
const PLUS_COIN := Rect2(92.7, 1.0, 28.0, 30.0)
const PLUS_GEM := Rect2(92.7, 1.0, 28.0, 30.0)

var player_name := "Guest"
var level := 1
var xp := 0
var xp_need := 300
var coins := 120
var gems := 10
var show_new := true
## Posts in News this phone has not opened (the red number on its sign; tools/sim/news.ts).
var unread_news := 0:
	set(n):
		unread_news = n
		queue_redraw()
## Friend requests waiting (the red number on Friends), and the invite card (tools/sim/friends.ts).
var friend_requests := 0
var invite_card: InviteCard
var friend_banner: FriendBanner
## The friend Friends opens on (a tap on the NEW FRIEND banner), "" none.
var fresh_friend := ""
var _wallet := 1.0         # 1 in place, 0 up out of the banner's way
var _wallet_a := 1.0
## The battle pass map (passMap.ts), with the running season (the account's; none: hidden).
var pass_map := PassMap.new()
## The coins, gems and XP of the last match flying in; the numbers on show are its.
var gains := LobbyGains.new()
const BUMPED := {"profile": "xp", "wallet-coin": "coins", "wallet-gem": "gems"}
var _name_rest := []
var has_season := false
## CASUAL | RANKED over the map card (battle royale with an account).
var rank := LobbyRank.new()

var _tex := {}
var _pad := {}
var _name: NameText
## The account's name colours ({from, to}; null: plain), the picture on the card and the Ranger skin in it
## (save.loadout.portraitId), and the characters to choose it from.
var name_colors: Variant = null
var portrait := "rex"
var portrait_skin := ""
var owned_characters: Array = ["rex"]
var sim: SimBridge
var _menu_open := false
var _menu_since := 0.0
var _menu := {}
var _menu_press := ""
var _menu_scroll := 0.0
var _pictures := {}
var _rounded: FontFile
var _rounded_500: FontFile
var _rects := {}
var _pressing := ""
## Searching for an online match (queueStatus.ts): since when (ms ticks, -1 idle), the players found
## ("3/40" or ""), and what START's second line says ("Cancel", "3/40 · Cancel").
var queue_since := -1
var queue_players := ""
var queue_cancel := Words.t("Cancel")
var _t := 0.0

func _ready() -> void:
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "boxes.json"))
	for b in BOXES:
		var name: String = b[0]
		_tex[name] = load(DIR + name + ".png")
		_pad[name] = float(meta.get(name, {}).get("pad", 8.0))
	for extra in ["profile-edit", "start-searching", "start-parachute", "start-ready-on", "start-waiting"]:
		_tex[extra] = load(DIR + extra + ".png")
		_pad[extra] = float(meta.get(extra, {}).get("pad", 4.0))
	for icon in ["emote-face-white", "emote-face", "leave"]:
		_tex[icon] = load(DIR + icon + ".svg")
	_rounded = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_rounded_500 = load("res://ui/mplus-rounded-1c-500-latin.woff2")
	_name = NameText.new()
	add_child(_name)
	gains.boxes = func(kind: String) -> Rect2: return _rects.get({"coins": "wallet-coin", "gems": "wallet-gem", "xp": "profile"}[kind], Rect2())
	gains.changed = queue_redraw
	gains.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(gains)
	super._ready()

## The saved profile (user://profile.json): name, level, XP, wallets.
func set_profile(profile: Dictionary) -> void:
	player_name = String(profile.get("name", "Guest %d" % int(profile.get("guest", 0))))
	level = int(profile.get("level", 1))
	xp = int(profile.get("xp", 0))
	xp_need = int(profile.get("need", 300))
	coins = int(profile.get("coins", 120))
	gems = int(profile.get("gems", 10))
	gains.set_target({"account": str(profile.get("accountId", "")), "coins": coins, "gems": gems, "level": level, "xp": xp, "need": xp_need})
	var season: Variant = profile.get("season")
	has_season = season is Dictionary and not (season as Dictionary).is_empty()
	if has_season:
		pass_map.set_season(season, is_visible_in_tree())
	name_colors = profile.get("nameColors")
	var loadout: Dictionary = profile.get("loadout", {}) if profile.get("loadout") is Dictionary else {}
	portrait = str(loadout.get("portraitId", "rex"))
	portrait_skin = str((loadout.get("weaponSkinIds", {}) as Dictionary).get("ranger", "")) if loadout.get("weaponSkinIds") is Dictionary else ""
	var owned: Variant = (profile.get("inventory", {}) as Dictionary).get("ownedCharacters") if profile.get("inventory") is Dictionary else null
	owned_characters = owned if owned is Array else ["rex"]
	_place_card()
	queue_redraw()

## The team (party.ts teamView), {} out of one: its tags and menus (LobbyTeam), the bar with Leave, START's words.
var team := {}
var tags: LobbyTeam
var _leave_armed := -1.0    # seconds left for the second tap on Leave
var _team_since := 1.0      # since START's words changed, since everyone is ready, since START was too early
var _cheer := 1.0
var _nudged := 1.0
func set_team(next: Dictionary) -> void:
	if next.is_empty() and team.is_empty():
		return
	var was := _team_state()
	var all := bool(team.get("everyone", false)) and was != ""
	team = next
	if _team_state() != was:
		_team_since = 0.0
	if bool(team.get("everyone", false)) and _team_state() != "" and not all:
		_cheer = 0.0
	if team.is_empty():
		_leave_armed = -1.0
	if tags == null:
		tags = LobbyTeam.new()
		tags.screen = self
		tags.remove_player.connect(func(id: String) -> void:
			sim.ui_sound("tap")
			sim.party_do("remove", id))
		tags.view_player.connect(func(id: String, who: String, lv: int) -> void:
			view_player.emit(id, who, lv))
		add_child(tags)
		move_child(tags, 1)
	tags.set_team(team)
	layout()
	queue_redraw()

## Ranked's switch (tools/sim/ranked.ts rankedSwitch).
func set_rank(m: Dictionary) -> void:
	rank.set_model(m)
	queue_redraw()

## LobbyView: where the players' heads and feet are.
func set_spots(spots: Array) -> void:
	if tags and tags.spots != spots:
		tags.spots = spots
		tags.queue_redraw()

func nudge_team() -> void:
	_nudged = 0.0
	if tags:
		tags.nudge()
	queue_redraw()

## START's state in a team: "" (none), "ready-off", "ready-on", "waiting", "go".
func _team_state() -> String:
	return str(team.button.state) if team.get("button") is Dictionary else ""

func layout() -> void:
	var dl := maxf(16.0, safe_left) - 16.0
	var dr := (size.x - maxf(16.0, safe_right)) - 828.0
	var dc := size.x / 2.0 - 422.0
	for b in BOXES:
		var dx: float = dl if b[5] == "l" else (dr if b[5] == "r" else dc)
		_rects[b[0]] = Rect2(b[1] + dx, b[2], b[3], b[4])
	# Measured on the live lobby at 844 x 390, 852 x 393, and both with a 21 px bottom inset
	# (build/ref*, lobby-layout.json): the Start ticket keeps max(8, safe-bottom) below it, the mode
	# card sits 77 above it; the emote pill keeps max(19, safe-bottom + 5) below its buttons.
	var start_y := size.y - maxf(8.0, safe_bottom) - 68.8
	_rects["start"].position.y = start_y
	_rects["map-pill"].position.y = start_y - 77.0
	_rects["emote-pill"].position.y = size.y - maxf(19.0, safe_bottom + 5.0) - 42.0 - 5.0
	if size.y > 520.0:
		_tall()
	# .lobby-season: right of News (16 px on), 2.885 signs wide, its foot level with News's label.
	var news: Rect2 = _rects["news"]
	var pw := news.size.x * 2.885
	_rects["season"] = Rect2(news.end.x + 16.0, news.end.y + 14.0 - pw * 74.0 / 150.0, pw, pw * 74.0 / 150.0)
	rank.place(_rects["map-pill"], size)
	_place_card()
	_place_bar()

# --- The sea bar in a team (lobby.css .lobby-sea-actions, lobby.ts fitSeaActions): Emote, +, (chat), Leave ------

## Its buttons' side and the gap with a divider: the first that fits (42; compact 36; tight 34).
const BAR_SIZES := [[42.0, 9.0], [36.0, 7.0], [34.0, 5.0]]
var _bar: Array = []       # [name, Rect2]
var _pass_scale := 1.0

func _place_bar() -> void:
	_bar = []
	_pass_scale = 1.0
	var pill: Rect2 = _rects.get("emote-pill", Rect2())
	if team.is_empty() or not pill.has_area():
		return
	var names := ["emote", "invite", "leave"]
	var chat := _chat_dock()
	if not chat.is_empty():
		names = ["emote", "invite"] + chat + ["leave"]
	var narrow := not chat.is_empty() and size.x <= 700.0
	var start: Rect2 = _rects["start"]
	var season: Rect2 = _rects["season"]
	var foot := pill.end.y
	var left := 8.0
	for side in ["shop", "inventory", "friends", "news"]:
		var sign_: Rect2 = _rects[side]
		if sign_.end.y > foot - 52.0 and sign_.position.y < foot:
			left = maxf(left, sign_.end.x + 10.0)
	if has_season and season.end.y > foot - 52.0 and season.position.y < foot:
		left = maxf(left, season.end.x + 10.0)
	var right := start.position.x - 10.0
	var side := 42.0
	var gap := 9.0
	var w := 0.0
	var inner := 4.0
	for s_ in ([BAR_SIZES[2]] if narrow else BAR_SIZES):
		side = s_[0]
		gap = s_[1]
		inner = 2.0 if side == 34.0 else 4.0
		# (the chat's buttons stand together: a wider gap with the divider before them, small ones between)
		w = 10.0 + 3.0 * side + 2.0 * gap
		if not chat.is_empty():
			w += 2.0 * gap + chat.size() * side + (chat.size() - 1) * inner
		if w <= right - left:
			break
	if w > right - left and has_season:
		# (the pass map gives up a little of its size, its place kept)
		_pass_scale = clampf((right - w - 10.0 - season.position.x) / season.size.x, 0.72, 1.0)
		left = season.position.x + season.size.x * _pass_scale + 10.0
		_rects["season"] = Rect2(season.position.x, season.end.y - season.size.y * _pass_scale, season.size.x * _pass_scale, season.size.y * _pass_scale)
	var x := pill.get_center().x - w / 2.0
	if x + w > right:
		x = right - w
	x = minf(maxf(x, left), right - w) + 6.0 if narrow else maxf(x, left)
	var h := side + 10.0
	var mid := pill.get_center().y
	_rects["emote-pill"] = Rect2(x, mid - h / 2.0, w, h)
	x += 5.0
	for i in names.size():
		if i > 0:
			x += side + (inner if names[i] in ["mic", "speaker"] else (2.0 * gap if names[i] == "chat" else gap))
		_bar.append([names[i], Rect2(x, mid - side / 2.0, side, side)])

## The team chat's buttons in the bar ([]: no chat here now).
func _chat_dock() -> Array:
	var c := TeamChat.live
	if c == null or str(c.model.get("place", "")) != "lobby":
		return []
	return ["chat", "mic", "speaker"] if c.voice() else ["chat"]

## The chat opened, closed, or has something new.
func chat_changed() -> void:
	if not _rects.is_empty() and _chat_dock() != _bar.map(func(b: Array) -> String: return b[0]).filter(func(n: String) -> bool: return n in ["chat", "mic", "speaker"]):
		_relayout()
	queue_redraw()

## Where the chat panel stands (teamChat.ts lobbyAnchor): straight above the map card, below the wallets and Settings.
func chat_anchor() -> Rect2:
	var map: Rect2 = _rects["map-pill"]
	var start: Rect2 = _rects["start"]
	var gap := clampf(start.position.y - map.end.y, 8.0, 16.0)
	var top := gap
	for n in ["wallet-coin", "wallet-gem", "settings"]:
		var b: Rect2 = _rects[n]
		if b.end.x > map.position.x and b.position.x < map.end.x and b.end.y < map.position.y:
			top = maxf(top, b.end.y + gap)
	var bottom := map.position.y - gap
	var h := minf(bottom - top, map.size.x * 2.0)
	return Rect2(map.position.x, bottom - h, map.size.x, h)

func _draw_bar() -> void:
	var r: Rect2 = _rects["emote-pill"]
	round_rect(r, r.size.y / 2.0, INK_L)
	round_rect(r.grow(-2.0), r.size.y / 2.0 - 2.0, Color.WHITE)
	for i in _bar.size():
		var name: String = _bar[i][0]
		var b: Rect2 = _bar[i][1]
		var c := b.get_center()
		var down := _pressing == "bar:" + name
		if i > 0 and not (name in ["mic", "speaker"]):
			var gap: float = b.position.x - (_bar[i - 1][1] as Rect2).end.x
			round_rect(Rect2(b.position.x - gap / 2.0 - 1.25, b.position.y + 9.0, 2.5, b.size.y - 18.0), 1.25, INK_L)
		var armed := name == "leave" and _leave_armed > 0.0
		if down or armed:
			var grow := 1.0
			if armed and _leave_armed > 2.78 and not bool(GameSettings.get_value("reducedMotion")):
				grow = 1.0 + 0.1 * sin(PI * clampf((3.0 - _leave_armed) / 0.22, 0.0, 1.0))
			ci.draw_circle(c, b.size.x / 2.0 * grow, Color("c8463a") if armed else Color("e3e6e8"), true, -1.0, true)
		match name:
			"emote":
				if dancing == "":
					ci.draw_texture_rect(_tex["emote-face"], Rect2(c - Vector2(13, 13), Vector2(26, 26)), false)
			"invite":
				round_rect(Rect2(c - Vector2(9.0, 1.75), Vector2(18.0, 3.5)), 2.0, INK_L)
				round_rect(Rect2(c - Vector2(1.75, 9.0), Vector2(3.5, 18.0)), 2.0, INK_L)
			"chat", "mic", "speaker":
				TeamChat.live.draw_button(self, name, b, false, down)
			"leave":
				ci.draw_texture_rect(_tex["leave"], Rect2(c - Vector2(13, 13), Vector2(26, 26)), false, Color.WHITE if armed else Color("c8463a"))
				if armed:
					# "Tap again to leave": a flat brick bubble over the button.
					var ask := str(team.get("leaveAsk", ""))
					var w := text_width(_rounded, ask, 13.0) + 22.0
					var bubble := Rect2(c.x - w / 2.0, b.position.y - 12.0 - 31.0, w, 31.0)
					round_rect(bubble, 10.0, Color("c8463a"))
					ci.draw_colored_polygon(PackedVector2Array([Vector2(c.x - 6.0, bubble.end.y - 0.5), Vector2(c.x + 6.0, bubble.end.y - 0.5), Vector2(c.x, bubble.end.y + 6.0)]), Color("c8463a"))
					text(_rounded, ask, bubble, 13.0, Color.WHITE)

func _tap_leave() -> void:
	if _leave_armed <= 0.0:
		_leave_armed = 3.0
		sim.ui_sound("tap")
	else:
		_leave_armed = -1.0
		sim.ui_sound("tap")
		sim.party_do("leave")
	queue_redraw()

## START in a team: the word, then what a tap does; it pops when it changes, shakes when pressed too early,
## and bounces twice when everyone is ready.
func _draw_team_start(r: Rect2, xf: Transform2D) -> void:
	var b: Dictionary = team.button
	var state := str(b.state)
	var still := bool(GameSettings.get_value("reducedMotion"))
	if not still:
		if _nudged < 0.38:
			xf = Transform2D(0.0, Vector2(LobbyTeam.shake(_nudged, 5.0), 0.0)) * xf
		if _cheer < 0.72:
			var u := _cheer / 0.36
			var g := 1.0 + 0.08 * absf(sin(u * PI))
			xf = xf * Transform2D(0.0, Vector2.ONE * g, 0.0, r.get_center() * (1.0 - g))
		set_xf(xf)
	var face: String = {"ready-on": "start-ready-on", "waiting": "start-waiting"}.get(state, "start")
	sprite(_tex[face], r.get_center(), r.size, _pad[face])
	var ink := Color("7d8387") if state == "waiting" else Color.WHITE
	var mid := Vector2(r.position.x + 61.2 + 71.4, r.position.y + 32.3)
	if _team_since < 0.26 and not still:
		var g := lerpf(0.82, 1.0, bezier(_team_since / 0.26, 0.2, 0.9, 0.3, 1.3))
		set_xf(xf * Transform2D(0.0, Vector2.ONE * g, 0.0, mid * (1.0 - g)))
	var big := 28.9 if state == "ready-off" else 25.5
	var hint := Words.upper(str(b.hint))
	var h := big + (2.55 + 11.05 if hint != "" else 0.0)
	var top := mid.y - h / 2.0
	text(_rounded, str(b.label), Rect2(mid.x - 71.4, top, 142.8, big), big, ink)
	if hint != "":
		text(_rounded, hint, Rect2(mid.x - 71.4, top + big + 2.55, 142.8, 11.05), 11.05, Color(ink, 0.9), HORIZONTAL_ALIGNMENT_CENTER, 0.0, 0.0, Color.TRANSPARENT, 0.663)

## .profile-entry: as wide as its name or its level and XP line, never over 240 px (the name shrinks then).
func _place_card() -> void:
	if not _rects.has("profile") or _name == null:
		return
	var r: Rect2 = _rects["profile"]
	var left := r.size.y + 4.0
	var lv := text_width(_rounded_500, _level_text(), 12.0) + 7.0 + 44.0
	var body := clampf(maxf(text_width(_rounded, player_name, 16.0), lv), 0.0, 174.0)
	r.size.x = left + body + 16.0
	_rects["profile"] = r
	_name.set_name_text(_rounded, player_name, Rect2(r.position + Vector2(left, 2.8 + (r.size.y - 46.0) / 2.0), Vector2(body + 0.5, 24.5)), 16.0, INK_L, name_colors, ui_scale)
	_name_rest = [_name.position, _name.scale]

func _level_text() -> String:
	return Words.t("Lv {level}", {"level": gains.shown("level")})

## Over 520 CSS px tall (tablets; lobby.css without its short-landscape block): a 48 px profile, the
## signs lower down the left side, more room under the bottom row.
func _tall() -> void:
	var vmin := minf(size.x, size.y) / 100.0
	var pad := maxf(14.0, safe_top)
	var left := maxf(16.0, safe_left) + clampf(1.4 * size.x / 100.0, 8.0, 14.0)
	var right := size.x - maxf(16.0, safe_right)
	var foot := size.y - maxf(14.0, safe_bottom)
	_rects["profile"] = Rect2(left, pad, 159.3, 48.0)
	_rects["wallet-coin"].position = Vector2(right - 306.7, pad + 8.0)
	_rects["wallet-gem"].position = Vector2(right - 176.0, pad + 8.0)
	_rects["settings"].position = Vector2(right - 44.0, pad + 2.0)
	_rects["discord"].position = Vector2(right - 44.0, pad + 58.0)
	var y := pad + 48.0 + 32.0 + clampf(3.0 * vmin, 18.0, 26.0) + 52.0
	for name in ["shop", "inventory", "friends", "news"]:
		_rects[name].position = Vector2(left, y)
		y += 52.0 + clampf(1.7 * vmin, 10.0, 14.0) + 8.0
	_rects["start"].position.y = foot - 68.8
	_rects["map-pill"].position.y = foot - 145.8
	_rects["emote-pill"].position.y = foot - 52.0

func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_process_body(delta)
	if (Time.get_ticks_usec() - t0) > 25000:
		Lap.reset()
		Lap._last = t0
		Lap.mark("lobby screen _process")

func _process_body(delta: float) -> void:
	_t += delta
	if friend_banner:
		# Between the profile and the settings button; the wallets go up (.22 s, gone in .18) and come back.
		var card: Rect2 = _rects.get("profile", Rect2())
		friend_banner.left = roundf(card.end.x + 10.0)
		friend_banner.top = roundf(card.position.y)
		friend_banner.right = roundf(size.x - (_rects["settings"] as Rect2).position.x + 10.0)
		var to := 0.0 if friend_banner.showing() else 1.0
		if _wallet != to or _wallet_a != to:
			_wallet = move_toward(_wallet, to, minf(delta, 0.04) / 0.22)
			_wallet_a = move_toward(_wallet_a, to, minf(delta, 0.04) / 0.18)
			queue_redraw()
	if rank.step(delta):
		queue_redraw()
	if has_season:
		pass_map.step(delta)
	if not team.is_empty():
		if _leave_armed > 0.0:
			_leave_armed -= delta
			queue_redraw()
		if _team_since < 0.3 or _cheer < 0.75 or _nudged < 0.4:
			queue_redraw()
		var d := minf(delta, 0.04)
		_team_since += d
		_cheer += d
		_nudged += d
	if _menu_open and _menu_since < 0.3:
		_menu_since += minf(delta, 0.04)
		queue_redraw()
	if show_new or unread_news > 0 or friend_requests > 0 or queue_since >= 0 or has_season or _waiting:
		_waiting = false
		queue_redraw()

func _draw() -> void:
	if has_season:
		pass_map.draw(self, _rects["season"], _t, _pressing == "season")
	for b in BOXES:
		var name: String = b[0]
		var r: Rect2 = _rects.get(name, Rect2())
		var press := 1.0
		var dy := 0.0
		if _pressing == name:
			if r.size.x <= 60.0:
				press = 0.92
			elif name == "start":
				dy = 4.0
			else:
				dy = 5.0
				press = 0.985
		var xf := Transform2D(0.0, Vector2(press, press), 0.0, r.get_center() + Vector2(0, dy)) * Transform2D(0.0, -r.get_center())
		if BUMPED.has(name):
			# (A coin, gem or star just landed in it.)
			var knock := gains.bump(BUMPED[name], r)
			xf = knock * xf
			if name == "profile" and not _name_rest.is_empty():
				_name.position = knock * (_name_rest[0] as Vector2)
				_name.scale = (_name_rest[1] as Vector2) * knock.get_scale()
		set_xf(xf)
		if name == "emote-pill" and not _bar.is_empty():
			set_xf(Transform2D.IDENTITY)
			_draw_bar()
			_draw_emote()
			continue
		if name == "start" and queue_since < 0 and _team_state() != "":
			_draw_team_start(r, xf)
			set_xf(Transform2D.IDENTITY)
			continue
		if name == "start" and queue_since >= 0:
			sprite(_tex["start-searching"], r.get_center(), r.size, _pad["start-searching"])
		elif (name == "news" and unread_news > 0) or (name == "friends" and friend_requests > 0) or (name == "shop" and show_new):
			# (lobby-alert-shake: the sign gives a small shake every 4 s.)
			var foot := r.position + r.size * Vector2(0.5, 0.6)
			set_xf(xf * Transform2D(_shake(), foot) * Transform2D(0.0, -foot))
			sprite(_tex[name], r.get_center(), r.size, _pad[name])
			set_xf(xf)
		elif name.begins_with("wallet") and _wallet_a < 1.0:
			if _wallet_a <= 0.0:
				continue
			var to := 0.0 if friend_banner.showing() else 1.0
			var gone := bezier(absf(1.0 - to - _wallet), 0.2, 0.8, 0.25, 1.0)
			gone = gone if to == 0.0 else 1.0 - gone
			r.position.y -= 1.4 * r.size.y * gone
			sprite(_tex[name], r.get_center(), r.size, _pad[name], Color(1, 1, 1, _wallet_a))
		elif name != "profile":
			sprite(_tex[name], r.get_center(), r.size, _pad[name])
		_draw_inside(name, r)
		if name == "emote-pill":
			_draw_emote()
		set_xf(Transform2D.IDENTITY)
	rank.draw(self, _rounded, _pressing)
	if _menu_open:
		_draw_menu()

## lobby-alert-shake, radians: 4 s, still until 82%.
func _shake() -> float:
	if bool(GameSettings.get_value("reducedMotion")):
		return 0.0
	var u := fmod(_t, 4.0) / 4.0
	var keys := [[0.82, 0.0], [0.85, -6.0], [0.88, 5.0], [0.91, -3.0], [0.94, 1.5], [1.0, 0.0]]
	for i in keys.size() - 1:
		if u >= keys[i][0] and u < keys[i + 1][0]:
			return deg_to_rad(lerpf(keys[i][1], keys[i + 1][1], smoothstep(0.0, 1.0, (u - keys[i][0]) / (keys[i + 1][0] - keys[i][0]))))
	return 0.0

func _draw_inside(name: String, r: Rect2) -> void:
	match name:
		"profile":
			# One flat white card: the picture's head on light sea, the name (a child: it has its own colours),
			# the level and the XP line, and the picture's pencil badge (profile-entry__edit).
			round_rect(r, 16.0, INK_L)
			round_rect(r.grow(-2.25), 13.75, Color("e3e6e8") if _pressing == "profile" else Color.WHITE)
			var side := r.size.y - 11.0
			var face := Rect2(r.position + Vector2(5.5, 5.5), Vector2(side, side))
			round_rect(face, 11.0, Color("d6eff3"))
			var tex := _picture(portrait)
			if tex:
				# (the headshot is this crop of the whole picture: live-shots PROFILE_PICTURES heads.json)
				rounded_pic(tex, face, 11.0, 1.0, head_crop(portrait, tex))
			sprite(_tex["profile-edit"], r.position + Vector2(r.size.y - 8.5, r.size.y - 8.5), Vector2(22.0, 22.0), _pad["profile-edit"])
			var left := r.position.x + r.size.y + 4.0
			var lv_w := text_width(_rounded_500, _level_text(), 12.0)
			var ly := r.position.y + 30.0 + (r.size.y - 46.0) / 2.0
			text(_rounded_500, _level_text(), Rect2(Vector2(left, ly), Vector2(lv_w + 6.0, 12.0)), 12.0, INK_L, HORIZONTAL_ALIGNMENT_LEFT)
			var track := Rect2(left + lv_w + 7.0, ly + 2.0, r.end.x - 16.0 - left - lv_w - 7.0, 8.0)
			round_rect(track, 4.0, INK_L)
			round_rect(track.grow(-1.75), 2.25, Color("e3e6e8"))
			var ratio := gains.filled()
			if ratio > 0.0:
				var inner := track.grow(-1.75)
				inner.size.x *= ratio
				round_rect(inner, minf(2.25, inner.size.x / 2.0), Color("6bbf59"))
		"wallet-coin":
			text(_rounded, _fmt(gains.shown("coins")), Rect2(r.position + Vector2(34.0, 5.0), Vector2(53.8, 22.0)), 15.0, Color(INK_L, _wallet_a), HORIZONTAL_ALIGNMENT_RIGHT)
		"wallet-gem":
			text(_rounded, _fmt(gains.shown("gems")), Rect2(r.position + Vector2(34.0, 5.0), Vector2(53.8, 22.0)), 15.0, Color(INK_L, _wallet_a), HORIZONTAL_ALIGNMENT_RIGHT)
		"shop", "inventory", "friends", "news":
			# .lobby-square-button__label: the ink pill as wide as its word.
			var word := Words.t(LABELS[name])
			var pw := text_width(_rounded, word, 10.0) + 12.0
			var pill := Rect2(r.get_center().x - pw / 2.0, r.position.y + 47.0, pw, 15.0)
			round_rect(pill, 7.0, INK_L)
			text(_rounded, word, pill.grow_individual(4.0, 0.0, 4.0, 1.0), 10.0, Color.WHITE)
			if name == "shop" and show_new:
				# The NEW tag bobs (lobby-alert pulse).
				var tw := text_width(_rounded, Words.t("NEW"), 10.0) + 16.0
				var tag := Rect2(r.end.x + 30.0 - tw, r.position.y - 8.0, tw, 21.0)
				var s := 1.0 + 0.06 * sin(_t * TAU / 1.4)
				tag = Rect2(tag.get_center() - tag.size * s / 2.0, tag.size * s)
				round_rect(tag, 10.5 * s, INK_L)
				round_rect(tag.grow(-2.0 * s), 8.5 * s, Color("6bbf59"))
				text(_rounded, Words.t("NEW"), tag, 10.0 * s, Color.WHITE)
			var count := unread_news if name == "news" else (friend_requests if name == "friends" else 0)
			if count > 0:
				var n := "9+" if count > 9 else str(count)
				var bw := maxf(21.0, text_width(_rounded, n, 12.0) + 14.0)
				var badge := Rect2(r.end.x + 8.0 - bw, r.position.y - 8.0, bw, 21.0)
				round_rect(badge, 10.5, INK_L)
				round_rect(badge.grow(-2.0), 8.5, Color("c8463a"))
				text(_rounded, n, badge, 12.0, Color.WHITE)
		"start":
			if queue_since >= 0:
				_draw_searching(r)
			else:
				text(_rounded, Words.t("Start"), Rect2(r.position + Vector2(61.2, 17.8), Vector2(142.8, 28.9)), 28.9, Color.WHITE)

## START while searching (lobby.css data-queue="searching"): the ticket in ink, its parachute swaying
## (play-button-sway: -9 to 9 degrees about its top, 1.6 s ease-in-out), and over the stub's right the
## time since START (27.2 px, 700) above "Cancel" or "3/40 · Cancel" (11.9 px, sky, 0.08 em apart).
func _draw_searching(r: Rect2) -> void:
	var chute := Rect2(r.position + Vector2(14.25, 14.24), Vector2(29.32, 35.27))
	var u := fmod(_t, 1.6) / 1.6
	var e := ease_in_out(u * 2.0) if u < 0.5 else 1.0 - ease_in_out(u * 2.0 - 1.0)
	var ang := deg_to_rad(lerpf(-9.0, 9.0, e))
	var top := Vector2(chute.get_center().x, chute.position.y)
	var xf := base_xf
	set_xf(xf * Transform2D(ang, top) * Transform2D(0.0, -top))
	sprite(_tex["start-parachute"], chute.get_center(), chute.size, _pad["start-parachute"])
	set_xf(xf)
	var secs := maxi(0, (Time.get_ticks_msec() - queue_since) / 1000)
	var clock := "%d:%02d" % [secs / 60, secs % 60]
	var col := Rect2(r.position.x + 61.2, 0.0, 142.8, 0.0)
	text(_rounded, clock, Rect2(col.position.x, r.position.y + 11.4, col.size.x, 27.2), 27.2, Color.WHITE)
	var hint := Words.upper(queue_cancel)
	text(_rounded, hint, Rect2(col.position.x, r.position.y + 41.2, col.size.x, 11.9), 11.9, Color("a9d4ec"), HORIZONTAL_ALIGNMENT_CENTER, 0.0, 0.0, Color.TRANSPARENT, 0.952)

# --- The picture menu (portraitPicker.ts) ---------------------------------------------------------

## Where each head's middle is across its whole picture (0..1).
const HEADS := {"rex": 0.4887, "moose": 0.4433, "juno": 0.4874, "hawk": 0.4635, "rosa": 0.4864, "kai": 0.4655, "ivy": 0.4862, "grit": 0.4913, "finn": 0.4742, "bonny": 0.5139, "nori": 0.4908, "inky": 0.4789, "kage": 0.5002, "akane": 0.4920, "vex": 0.4880, "marlow": 0.4805, "orrin": 0.4587, "hex": 0.4625, "oracle": 0.4888, "raven": 0.4876}

## The head and shoulders in a character's whole picture.
static func head_crop(id: String, tex: Texture2D) -> Rect2:
	var ts := tex.get_size().x
	var part := 0.57
	var cx := 0.5 - (0.5 - float(HEADS.get(id, 0.488))) * 0.72
	return Rect2(Vector2(cx - part / 2.0, 0.0087) * ts, Vector2(part, part) * ts)

## A character's whole profile picture with the equipped Ranger (loaded in the background the first time).
func _picture(id: String) -> Texture2D:
	var path := ProfileScreen.picture_path(id, portrait_skin)
	if _pictures.has(path):
		return _pictures[path]
	if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_LOADED:
		_pictures[path] = ResourceLoader.load_threaded_get(path)
		return _pictures[path]
	if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		ResourceLoader.load_threaded_request(path)
	_waiting = true
	return null

var _waiting := false

func toggle_portraits() -> void:
	_menu_open = not _menu_open
	_menu_since = 0.0
	_menu_scroll = 0.0
	if _menu_open:
		var at := _menu_at()
		_menu = sim.portrait_menu(owned_characters.size(), Vector2(size.x - 2.0 * maxf(8.0, at.x) - 20.0, size.y - at.y - 16.0 - 41.6))
	else:
		# (Only the card's own picture stays loaded.)
		var kept := ProfileScreen.picture_path(portrait, portrait_skin)
		for path in _pictures.keys():
			if path != kept:
				_pictures.erase(path)
	queue_redraw()

func _menu_at() -> Vector2:
	var r: Rect2 = _rects["profile"]
	return Vector2(r.position.x - 10.0, r.end.y + 8.0)

func _menu_rect() -> Rect2:
	var rows := ceili(owned_characters.size() / float(_menu.columns))
	var h: float = rows * float(_menu.tile) + (rows - 1) * 6.0
	if _menu.scroll:
		h = minf(h, size.y - _menu_at().y - 16.0 - 41.6)
	return Rect2(_menu_at(), Vector2(float(_menu.columns) * float(_menu.tile) + (float(_menu.columns) - 1.0) * 6.0 + 20.0, h + 41.6))

func _menu_tile(i: int) -> Rect2:
	var step := float(_menu.tile) + 6.0
	return Rect2(_menu_at() + Vector2(10.0 + (i % int(_menu.columns)) * step, 31.6 + (i / int(_menu.columns)) * step - _menu_scroll), Vector2(_menu.tile, _menu.tile))

func _draw_menu() -> void:
	var box := _menu_rect()
	# motion-menu-in: out of the pencil's corner.
	var u := clampf(_menu_since / 0.16, 0.0, 1.0)
	var k := 1.0 if bool(GameSettings.get_value("reducedMotion")) else lerpf(0.9, 1.0, bezier(u, 0.3, 1.4, 0.55, 1.0))
	set_xf(Transform2D(0.0, Vector2(k, k), 0.0, box.position * (1.0 - k)))
	round_rect(box, 18.0, INK_L)
	round_rect(box.grow(-2.25), 15.75, Color.WHITE)
	text(_rounded, str(_menu.title), Rect2(box.position + Vector2(14.0, 10.0), Vector2(box.size.x, 15.6)), 13.0, INK_L, HORIZONTAL_ALIGNMENT_LEFT)
	for i in owned_characters.size():
		var id := str(owned_characters[i])
		var r := _menu_tile(i)
		if r.position.y < box.position.y + 24.0 or r.end.y > box.end.y + 2.0:
			continue
		var pressed := _menu_press == id
		if pressed:
			r = Rect2(r.get_center() - r.size * 0.47, r.size * 0.94)
		round_rect(r, 12.0, INK_L)
		round_rect(r.grow(-2.0), 10.0, Color("e3e6e8") if pressed else (Color("6bbf59") if id == portrait else Color("d6eff3")))
		var tex := _picture(id)
		if tex:
			draw_texture_rect(tex, r.grow(-2.0), false)
	set_xf(Transform2D.IDENTITY)

## Presses while the menu is open: a picture is picked (signal), anywhere else closes it. True when taken.
func _menu_input(p: Vector2, down: bool) -> bool:
	if not _menu_open:
		return false
	var on := ""
	for i in owned_characters.size():
		if _menu_tile(i).has_point(p):
			on = str(owned_characters[i])
	if down:
		_menu_press = on
		if on == "" and not _menu_rect().has_point(p):
			# (Its own pencil closes it by its tap.)
			if _hit(p) != "profile-edit":
				toggle_portraits()
			return false
		return true
	var was := _menu_press
	_menu_press = ""
	if on != "" and on == was:
		if on != portrait:
			portrait = on
			portrait_picked.emit(on)
		toggle_portraits()
	return _menu_rect().has_point(p)

# --- Quick emote menu (lobby.ts: emotePicker "lobby", left of the pill's Emote button) ----------

const EMOTE_SLOT := 42.0

## The pill's Emote button (its left circle).
func _emote_button() -> Rect2:
	if not _bar.is_empty():
		return _bar[0][1]
	var pill: Rect2 = _rects.get("emote-pill", Rect2())
	return Rect2(pill.position + Vector2(5, 5), Vector2(42, 42))

## .lobby-sea-actions .emote-menu--lobby: 2 columns x 5 rows, its right edge 10 px left of the
## button, its bottom on the button's (live: 107 x 248 at 258.5,123 on 844 x 390).
func _emote_panel() -> Rect2:
	var b := _emote_button()
	var size_ := Vector2(2.0 * EMOTE_SLOT + 5.0 + 18.0, 5.0 * EMOTE_SLOT + 4.0 * 5.0 + 18.0)
	return Rect2(Vector2(b.position.x - 10.0 - size_.x, b.end.y - size_.y), size_)

func _emote_slot(i: int) -> Rect2:
	var at := _emote_panel().position + Vector2(9, 9)
	return Rect2(at + Vector2((i % 2) * (EMOTE_SLOT + 5.0), (i / 2) * (EMOTE_SLOT + 5.0)), Vector2(EMOTE_SLOT, EMOTE_SLOT))

## Presses while the menu is open: a slot plays (or ends) its dance or, empty, asks for the
## Emotes inventory; inside the panel nothing else happens; outside it closes. True when taken.
func _emote_input(p: Vector2, down: bool) -> bool:
	if not _emote_open:
		return false
	var slot := -1
	for i in 10:
		if _emote_slot(i).has_point(p):
			slot = i
	if down:
		_emote_press = slot
		if slot >= 0 or _emote_panel().has_point(p):
			return true
		if _emote_button().grow(6.0).has_point(p):
			return false   # the button itself toggles it (below)
		_emote_open = false
		return false
	var pressed := _emote_press
	_emote_press = -1
	if slot < 0 or slot != pressed:
		return _emote_panel().has_point(p)
	if slot < emote_items.size():
		var id := str(emote_items[slot].id)
		var starting := dancing != id
		# emotePicker.play: a dance chosen closes the menu; ending the playing one leaves it open.
		if starting:
			_emote_open = false
		emote_chosen.emit(id if starting else "")
	else:
		_emote_open = false
		tapped.emit("emotes-inventory")
	return true

func _draw_emote() -> void:
	if dancing != "":
		# .lobby-emote-button.is-dancing: the circle fills grass green, the face turns white.
		var b := _emote_button()
		ci.draw_circle(b.get_center(), b.size.x / 2.0, Color("6bbf59"), true, -1.0, true)
		if _tex.has("emote-face-white"):
			ci.draw_texture_rect(_tex["emote-face-white"], Rect2(b.get_center() - Vector2(13, 13), Vector2(26, 26)), false)
	if not _emote_open:
		return
	var rects := []
	for i in 10:
		rects.append(_emote_slot(i))
	UiDraw.emote_menu(ci, _emote_panel(), rects, emote_items.slice(0, 10), emote_icons, dancing, _emote_press)

static func _fmt(n: int) -> String:
	return Words.grouped(n)

func _hit(p: Vector2) -> String:
	if rank.hit(p) != "":
		return rank.hit(p)
	if has_season and (_rects.get("season", Rect2()) as Rect2).has_point(p):
		return "season"
	var card: Rect2 = _rects.get("profile", Rect2())
	if Rect2(card.position + Vector2(card.size.y - 19.5, card.size.y - 19.5), Vector2(22.0, 22.0)).grow(10.0).has_point(p):
		return "profile-edit"
	for b in BOXES:
		var name: String = b[0]
		var r: Rect2 = _rects.get(name, Rect2())
		if not r.has_point(p) or (name.begins_with("wallet") and _wallet < 1.0):
			continue
		match name:
			"wallet-coin":
				return "coins"
			"wallet-gem":
				return "gems"
			"map-pill":
				return "mode"
			"emote-pill":
				for b2 in _bar:
					if (b2[1] as Rect2).grow(2.0 if b2[0] in ["chat", "mic", "speaker"] else 4.0).has_point(p):
						return b2[0]
				if not _bar.is_empty():
					return ""
				return "emote" if p.x < r.get_center().x else "invite"
		return name
	return ""

func _box_of(hit: String) -> String:
	match hit:
		"coins":
			return "wallet-coin"
		"gems":
			return "wallet-gem"
		"mode":
			return "map-pill"
		"emote", "invite", "leave", "chat", "mic", "speaker":
			return "emote-pill" if _bar.is_empty() else "bar:" + hit
	return hit

## The hero turned by a finger (live StageRotation on lobby-hero-hit-area); a tap opens the Inventory, or a
## teammate's menu when it lands on them.
var turn := StageTurn.new()

func _hero_released(p: Vector2) -> void:
	var swish := turn.release()
	if swish > 0.0:
		sim.ui_sound("swish", swish)
	elif swish < 0.0:
		var mate: String = tags._who(p) if tags else ""
		if mate != "":
			tags.open_menu(mate)
		else:
			tapped.emit("hero")

func _gui_input(event: InputEvent) -> void:
	var p := Vector2.ZERO
	var down := false
	if event is InputEventScreenTouch:
		p = event.position
		down = event.pressed
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		p = event.position
		down = event.pressed
	elif event is InputEventScreenDrag:
		if turn.held:
			turn.move(event.position)
			accept_event()
		elif friend_banner:
			friend_banner.drag(event.position)
		return
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION:
		if turn.held:
			turn.move(event.position)
			accept_event()
		return
	else:
		return
	if friend_banner and friend_banner.press(p, down):
		accept_event()
		return
	if invite_card and invite_card.press(p, down):
		accept_event()
		return
	if _menu_input(p, down) or _emote_input(p, down):
		queue_redraw()
		return
	if tags and tags.press(p, down):
		accept_event()
		return
	if not down and turn.held:
		_hero_released(p)
		accept_event()
		return
	var hit := _hit(p)
	if down and hit == "" and hero_hit(p):
		turn.press(p)
		accept_event()
		return
	if tags and hit == "" and not hero_hit(p) and tags.press_beach(p, down):
		_pressing = ""
		accept_event()
		return
	if down and hit == "emote":
		_pressing = _box_of(hit)
		queue_redraw()
		return
	if not down and hit == "emote" and _pressing == _box_of(hit):
		_pressing = ""
		_emote_open = not _emote_open
		tapped.emit("emote")
		queue_redraw()
		return
	if down:
		_pressing = _box_of(hit)
	else:
		var was := _pressing
		_pressing = ""
		if hit == "profile-edit" and was == hit:
			toggle_portraits()
		elif hit == "leave" and _box_of(hit) == was:
			_tap_leave()
		elif hit in ["chat", "mic", "speaker"] and _box_of(hit) == was:
			TeamChat.live.press_button(hit)
		elif hit != "" and _box_of(hit) == was:
			tapped.emit(hit)
	queue_redraw()
	accept_event()

## The friends' news: requests waiting, and the invite card to show ({}: none).
func set_friends(requests: int, card: Dictionary) -> void:
	if requests != friend_requests:
		friend_requests = requests
		queue_redraw()
	if card.is_empty() and invite_card == null:
		return
	if invite_card == null:
		invite_card = InviteCard.new()
		invite_card.screen = self
		invite_card.answered.connect(func(yes: bool) -> void:
			sim.ui_sound("tap")
			sim.friends_do({"op": "card", "yes": yes}))
		add_child(invite_card)
	invite_card.show_card(card)

## "You and NAME are now friends!" and its kin (tools/sim/friends.ts banner()).
func show_banner(view: Dictionary) -> void:
	if friend_banner == null:
		friend_banner = FriendBanner.new()
		friend_banner.screen = self
		friend_banner.open_friend.connect(func(id: String) -> void:
			fresh_friend = id
			tapped.emit("friends"))
		add_child(friend_banner)
	friend_banner.show_banner(view)

## The hero's own ground (lobby-hero-hit-area): the teammates stand beside it.
func hero_hit(p: Vector2) -> bool:
	return hero_rect().has_point(p)

## The hero stage's box (CSS px): where LobbyView frames its camera. Live: min(app-height x 0.52,
## 420) wide at 202.8 : 241.8, centred between the safe sides, its middle measured to move 0.45 px
## per px of height and -0.1 px per px of bottom inset.
func hero_rect() -> Rect2:
	var w := minf(size.y * 0.52, 420.0)
	var h := w * 241.8 / 202.8
	var dl := maxf(16.0, safe_left) - 16.0
	var dr := maxf(16.0, safe_right) - 16.0
	var cx := size.x / 2.0 + (dl - dr) / 2.0
	var cy := 194.3 + 0.45 * (size.y - 390.0) - 0.1 * safe_bottom
	if size.y > 520.0:
		# (.mockup-character-stage: 62% of the screen tall, its middle 42% down the row between the bars.)
		h = minf(size.y * 0.62, 520.0)
		var top := maxf(14.0, safe_top) + 48.0 + 14.0
		var foot := size.y - maxf(14.0, safe_bottom) - 145.8 - 14.0
		cy = top + 0.42 * (foot - top)
	return Rect2(cx - w / 2.0, cy - h / 2.0, w, h)
