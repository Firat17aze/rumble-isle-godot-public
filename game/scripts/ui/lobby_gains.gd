# What a match paid, arriving in the lobby (live ui/components/walletDisplay.ts, profileXpBar.ts, rewardFlight.ts,
# animatedCounter.ts): coins, gems and XP stars burst out of the middle of the screen and sweep into their
# counter, each knocking it down a little, while the number climbs and the XP line fills (level by level). Only
# a gain the game said is coming plays (expect); any other change just shows the amount. Held until the lobby
# can be seen. What was last shown outlives the lobby's screen (a match builds a new one).
class_name LobbyGains
extends Control

const FLIGHT := 0.8
const STAGGER := 0.085
const FILL := 0.9
const RESET := 0.08
const ICONS := {"coins": preload("res://ui/inventory/coin-token.svg"), "gems": preload("res://ui/inventory/gem-token.svg"), "xp": preload("res://ui/lobby/xp-star.svg")}

## What the last lobby showed: {account, coins, gems, level, xp, need}.
static var _last := {}
## Until when a rise counts as earned (ms ticks): {wallet, xp}.
static var _until := {"wallet": 0, "xp": 0}

## A match paid out (gameController: expectWalletGain, expectXpGain).
static func expect(coins: int, xp: int) -> void:
	if xp > 0:
		_until.xp = Time.get_ticks_msec() + 120000
	if coins > 0 or xp > 0:
		_until.wallet = Time.get_ticks_msec() + 60000

## A non-match wallet payout (e.g. the Discord reward: shell.expectWalletGain).
static func expect_wallet() -> void:
	_until.wallet = Time.get_ticks_msec() + 60000

## Dev (--then-lobby): the lobby showed this profile before.
static func seen(account: String, p: Dictionary) -> void:
	_last = {"account": account, "coins": int(p.get("coins", 120)), "gems": int(p.get("gems", 10)), "level": int(p.get("level", 1)), "xp": int(p.get("xp", 0)), "need": int(p.get("need", 300))}

## audioManager.playResultSound ("coin-tick", "coin-done", "gem-…", "xp-…") with how far the count is.
signal tick(name: String, progress: float)
signal burst
## The lobby is in sight: no loading screen and no page over it.
var in_sight := func() -> bool: return true
## Where each kind lands and what it knocks: filled by the lobby: kind -> Rect2 of the wallet / the profile card.
var boxes := func(_kind: String) -> Rect2: return Rect2()
## Asked to redraw its numbers.
var changed := func() -> void: pass

var _target := {}
var _due := {"wallet": false, "xp": false}
var _t := 0.0
var _flyers: Array = []
var _bumps := {}
var _counts := {}
var _steps: Array = []
var _step := {}

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func shown(kind: String) -> int:
	return int(_last.get(kind, 0))

## How full the XP line is, 0..1.
func filled() -> float:
	return clampf(float(_step.fill) if _step.has("fill") else float(shown("xp")) / maxf(1.0, shown("need")), 0.0, 1.0)

func set_target(next: Dictionary) -> void:
	var first := _last.is_empty() or str(_last.get("account")) != str(next.account)
	_target = next
	if first:
		# Opening the game, or another account came in: shown, not earned.
		_stop()
		_last = next.duplicate()
		_until = {"wallet": 0, "xp": 0}
		return
	var now := Time.get_ticks_msec()
	if next.coins != _last.coins or next.gems != _last.gems:
		_due.wallet = _due.wallet or now < int(_until.wallet)
	if not _busy():
		_settle()

func _busy() -> bool:
	return not _flyers.is_empty() or not _counts.is_empty() or not _steps.is_empty() or not _step.is_empty()

func _stop() -> void:
	_flyers.clear()
	_counts.clear()
	_steps.clear()
	_step = {}
	_due = {"wallet": false, "xp": false}

## Shows or plays what differs, once the lobby is in sight.
func _settle() -> void:
	if _target.is_empty() or not in_sight.call():
		return
	var popped := false
	for kind: String in ["coins", "gems"]:
		var gain := int(_target[kind]) - shown(kind)
		if gain == 0:
			continue
		if _due.wallet and gain > 0:
			_until.wallet = 0
			_fly(kind, _count_of(gain))
			popped = true
		else:
			_last[kind] = _target[kind]
	_due.wallet = false
	var rise := int(_target.level) > shown("level") or (int(_target.level) == shown("level") and int(_target.xp) > shown("xp"))
	if rise and Time.get_ticks_msec() < int(_until.xp):
		_until.xp = 0
		_steps = _xp_steps()
		_fly("xp", _count_of((int(_target.level) - shown("level")) * 100.0 + maxf(0.0, int(_target.xp) - shown("xp")) / 4.0))
		popped = true
	else:
		for k in ["level", "xp", "need"]:
			_last[k] = _target[k]
	if popped:
		burst.emit()
	changed.call()

## flyerCount: 3 to 10 tokens.
static func _count_of(amount: float) -> int:
	return clampi(roundi(sqrt(maxf(0.0, amount)) * 0.8), 3, 10)

func _fly(kind: String, count: int) -> void:
	var from := Vector2(size.x / 2.0, size.y * 0.56)
	for i in count:
		var angle := float(i) / count * TAU + randf() * 0.6
		var out := 34.0 + randf() * 30.0
		_flyers.append({"kind": kind, "at": _t + i * STAGGER, "from": from, "burst": from + Vector2(cos(angle) * out, sin(angle) * out * 0.7), "i": i})

## buildProfileXpAnimationSteps: to the end of the line, empty again at the next level, and on.
func _xp_steps() -> Array:
	var to := {"level": int(_target.level), "xp": int(_target.xp), "need": int(_target.need)}
	if to.level <= shown("level"):
		return [to]
	var out: Array = [{"level": shown("level"), "xp": shown("need"), "need": shown("need")}]
	for lv in range(shown("level") + 1, to.level + 1):
		var need: int = to.need if lv == to.level else level_xp(lv)
		out.append({"level": lv, "xp": 0, "need": need, "instant": true})
		if lv < to.level:
			out.append({"level": lv, "xp": need, "need": need})
	if to.xp > 0:
		out.append(to)
	return out
## progression.ts levelXp, for levels passed on the way.
static func level_xp(level: int) -> int:
	var steps := maxi(1, level) - 1
	return mini(12000, roundi((300 + 120 * steps + 6 * steps * steps) / 50.0) * 50)

func _process(delta: float) -> void:
	_t += minf(delta, 0.05)
	if not _busy():
		if not _target.is_empty() and _differs():
			_settle()
		elif not _bumps.is_empty():
			# (Drawn until a frame past its end, so it never rests mid-bump.)
			for kind: String in _bumps.keys():
				if _t - float(_bumps[kind]) > 0.25:
					_bumps.erase(kind)
			changed.call()
		return
	var left: Array = []
	for f in _flyers:
		if _t - float(f.at) < FLIGHT:
			left.append(f)
			continue
		_bumps[f.kind] = _t
		if int(f.i) == 0:
			if f.kind == "xp":
				_next_step()
			else:
				var gain := int(_target[f.kind]) - shown(f.kind)
				_counts[f.kind] = {"from": shown(f.kind), "to": int(_target[f.kind]), "at": _t, "for": clampf(gain * 0.008, 0.6, 1.0), "tick": -10.0}
	_flyers = left
	for kind: String in _counts.keys():
		_count(kind)
	if not _step.is_empty():
		_fill()
	queue_redraw()
	changed.call()

func _differs() -> bool:
	for k: String in ["coins", "gems", "level", "xp", "need"]:
		if int(_target[k]) != shown(k):
			return true
	return false

## AnimatedCounter: eased out (cubic); a tick at most every 55 ms as the number changes, and one on the last.
func _count(kind: String) -> void:
	var c: Dictionary = _counts[kind]
	var p := clampf((_t - float(c.at)) / float(c["for"]), 0.0, 1.0)
	var v := roundi(lerpf(c.from, c.to, 1.0 - pow(1.0 - p, 3.0)))
	var moved := v != shown(kind)
	_last[kind] = v
	var last := v == int(c.to) or p >= 1.0
	if last or (moved and _t - float(c.tick) >= 0.055):
		c.tick = _t
		tick.emit(("coin" if kind == "coins" else "gem") + ("-done" if last else "-tick"), float(v - int(c.from)) / maxf(1.0, int(c.to) - int(c.from)))
	if last:
		_last[kind] = int(c.to)
		_counts.erase(kind)

func _next_step() -> void:
	if _steps.is_empty():
		_step = {}
		return
	var full := filled()
	_step = _steps.pop_front()
	_step.at = _t
	_step.from = full
	_step.fill = full
	_step.tick = -10.0
	_last.level = _step.level
	_last.need = _step.need
	if _step.has("instant"):
		_last.xp = 0
		_step.fill = 0.0

func _fill() -> void:
	if _step.has("instant"):
		if _t - float(_step.at) >= RESET:
			_next_step()
		return
	var p := clampf((_t - float(_step.at)) / FILL, 0.0, 1.0)
	var start := roundi(float(_step.from) * int(_step.need))
	var v := roundi(lerpf(start, int(_step.xp), p))
	_step.fill = lerpf(_step.from, float(_step.xp) / maxf(1.0, int(_step.need)), p)
	if p >= 1.0 or (v != shown("xp") and _t - float(_step.tick) >= 0.065):
		tick.emit("xp-done" if p >= 1.0 else "xp-tick", p)
		_step.tick = _t
	_last.xp = v
	if p >= 1.0:
		_next_step()

## reward-bump (220 ms): the box a token landed in, knocked down and springing back.
func bump(kind: String, box: Rect2) -> Transform2D:
	var p := (_t - float(_bumps.get(kind, -10.0))) / 0.22
	if p < 0.0 or p >= 1.0:
		return Transform2D.IDENTITY
	var keys := [[0.0, 0.0, 1.0, 1.0], [0.3, 5.0, 1.05, 0.92], [0.65, -2.0, 0.99, 1.03], [1.0, 0.0, 1.0, 1.0]]
	for i in 3:
		if p <= float(keys[i + 1][0]):
			var u := UiScreen.ease_out((p - float(keys[i][0])) / (float(keys[i + 1][0]) - float(keys[i][0])))
			var c := box.get_center()
			var s := Vector2(lerpf(keys[i][2], keys[i + 1][2], u), lerpf(keys[i][3], keys[i + 1][3], u))
			return Transform2D(0.0, s, 0.0, c - c * s + Vector2(0.0, lerpf(keys[i][1], keys[i + 1][1], u)))
	return Transform2D.IDENTITY

func _draw() -> void:
	for f in _flyers:
		var u := (_t - float(f.at)) / FLIGHT
		if u < 0.0:
			continue
		var box: Rect2 = boxes.call(f.kind)
		var to := box.get_center() if f.kind == "xp" else box.position + Vector2(16.0, 16.0)
		var pos: Vector2
		var k: float
		var a := 1.0
		if u < 0.28:
			var e := UiScreen.bezier(u / 0.28, 0.5, 0.0, 0.6, 1.0)
			pos = (f.from as Vector2).lerp(f.burst, e)
			k = lerpf(0.3, 1.15, e)
			a = e
		else:
			var e := UiScreen.bezier((u - 0.28) / 0.72, 0.5, 0.0, 0.6, 1.0)
			pos = (f.burst as Vector2).lerp(to, e)
			k = lerpf(1.15, 0.7, e)
		var side := (34.0 if f.kind == "xp" else 30.0) * k
		var r := Rect2(pos - Vector2.ONE * side / 2.0, Vector2.ONE * side)
		if f.kind == "xp":
			draw_texture_rect(ICONS.xp, Rect2(r.position + Vector2(0.0, 2.0 * k), r.size), false, Color(Color("0f2140"), 0.35 * a))
		draw_texture_rect(ICONS[f.kind], r, false, Color(1, 1, 1, a))
