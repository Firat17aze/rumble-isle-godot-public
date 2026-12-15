# One-time "new aiming" pop-up over the lobby (live ui/components/whatsNewDialog.ts,
# styles/whats-new.css, ui/components/aimClips.ts): slightly 3D rounded card with a solid blue
# field behind one plain white sentence per slide, white footer with blue dots and Back / green
# Next or Replay button, tilted thick-white-bordered gameplay film card with Ogg Theora playback
# (one film decoded at a time, .webp still underneath / fallback / reduced motion) and live's
# right-stick overlay locked to the video's playback time. Leaves Rex's exact back/front slots
# and choreography hooks ready for newsB.
class_name WhatsNewScreen
extends PopupScreen

## Requests a what's-new sound ("open", "slide", "aim", "shot", "done") or UI sound ("ui:back").
signal sound_requested(name: String)

# Rex integration hooks for newsB (same events RexPeekPlayer receives in whatsNewDialog.ts).
signal rex_opened(reduced: bool)
signal rex_closed
signal rex_action(kind: String)
signal rex_slide_changed(direction: int)
signal rex_dragged(ratio: float)
signal rex_film_motion(x: float, y: float, stage: String)
signal rex_film_looped
signal rex_film_hit
signal rex_layout_changed
signal rex_reduced_changed(reduced: bool)
signal rex_paused(paused: bool)

const LEFT := HORIZONTAL_ALIGNMENT_LEFT

# Exact colours from upstream/src/styles/whats-new.css.
const WN_BACKDROP := Color(20.0 / 255.0, 32.0 / 255.0, 46.0 / 255.0, 0.62)
const CARD_SHADOW := Color(18.0 / 255.0, 30.0 / 255.0, 42.0 / 255.0, 0.20)
const CARD_LIP := Color("c7d5e4")
const WN_BLUE := Color("1982d8")
const WN_BLUE_TRIM := Color("5cc2f6")
const FILM_SHADOW := Color(16.0 / 255.0, 44.0 / 255.0, 72.0 / 255.0, 0.26)
const FILM_HAIRLINE := Color(54.0 / 255.0, 60.0 / 255.0, 64.0 / 255.0, 0.24)
const BACK_FACE := Color("f6f9fc")
const BACK_SHADE := Color("d8e2ec")
const BACK_PRESSED := Color("e3e8ee")
const GO_FACE := Color("36b22a")
const GO_EDGE := Color("68dc5a")
const GO_PRESSED := Color("2d9a22")
const GO_LIP := Color("1d6f15")
const GO_BORDER := Color("1a6313")

# Right-stick overlay colours (whats-new.css .wn-stick*).
const STICK_OUTLINE := Color(54.0 / 255.0, 60.0 / 255.0, 64.0 / 255.0, 0.62)
const STICK_REST_BORDER := Color(1.0, 130.0 / 255.0, 110.0 / 255.0, 0.92)
const STICK_REST_BG := Color(236.0 / 255.0, 58.0 / 255.0, 44.0 / 255.0, 0.20)
const STICK_AIM_BG := Color(34.0 / 255.0, 40.0 / 255.0, 46.0 / 255.0, 0.36)
const STICK_FIRE_BORDER := Color("ff4a3a")
const STICK_FIRE_BG := Color(236.0 / 255.0, 58.0 / 255.0, 44.0 / 255.0, 0.38)
const STICK_TAP_BG := Color(236.0 / 255.0, 58.0 / 255.0, 44.0 / 255.0, 0.44)
const STICK_CROSS := Color(1.0, 1.0, 1.0, 0.72)
const STICK_FIRE_RING_REST := Color(1.0, 1.0, 1.0, 0.76)
const STICK_FIRE_RING_AIM := Color(1.0, 1.0, 1.0, 0.96)
const STICK_RIPPLE_OUTLINE := Color(54.0 / 255.0, 60.0 / 255.0, 64.0 / 255.0, 0.72)
const STICK_KNOB_REST := Color("ec3a2c")
const STICK_KNOB_FIRE := Color("ff4a3a")

# Timings and thresholds from upstream/src/ui/components/whatsNewDialog.ts & whats-new.css.
const FIRE_KICK_FRAMES := 6.0
const TAP_RIPPLE_FRAMES := 18.0
const FLICK_TRAIL_FRAMES := 28
const VIDEO_FALLBACK_SEC := 1.5
const VIDEO_FADE_SEC := 0.12
const SLIDE_FILM_SEC := 0.45
const SLIDE_COPY_SEC := 0.47
const COPY_OPACITY_SEC := 0.28
const DOT_TRANSITION_SEC := 0.18
const BACK_COLLAPSE_SEC := 0.22
const REPLAY_DOT_STEP_SEC := 0.12
const CLOSE_NUDGE_SEC := 0.40
const HAND_TRANSFORM_SEC := 0.095
const HAND_OPACITY_SEC := 0.085
const CROSS_FADE_SEC := 0.08
const ENTER_TOTAL_SEC := 0.56
const EXIT_SEC := 0.14
const SWIPE_COMMIT_RATIO := 0.18
const SWIPE_FLICK_PX_PER_MS := 0.35
const DRAG_LOCK_PX := 8.0
const DRAG_OUTSIDE_GUARD_MS := 250
const STAGE_REST_DEG := -1.8

# Choreographed button->slide delays used once Rex is mounted in newsB (whatsNewDialog.ts).
const CHOREO_DELAY := {"next": 0.52, "back": 0.48, "replay": 0.45}

var sim: SimBridge
## Enabled with peeking Rex mounted so he leans to the button before the slide moves (whatsNewDialog.ts).
var rex_choreo_delay := true

## Z-order slots for peeking Rex (Layer 1 behind card, Layer 5 hands over top border & blue field).
var rex_back_slot: Control
var rex_front_slot: Control
var _rex: RexPeekStage

var _bold: FontFile
var _display_font: FontFile
var _hand_tex: Texture2D
var _back_tex: Texture2D
var _replay_tex: Texture2D
var _stills: Array[Texture2D] = []

var _model := {}
var _slides: Array = []
var _labels := {}
var _fps := 60.0
var _stick_throw_ratio := 0.46
var _fire_ring_ratio := 0.66

# Layer nodes inside `body` (exact CSS stacking order: rexBack < card < panel < stage < rexFront < close).
var _card_node: Control
var _panel_node: Control
var _copy_clip: Control
var _copy_node: Control
var _stage_root: Control
var _stage_clip: Control
var _film_node: Control
var _stage_hairline: Control
var _close_node: Control
var _player: VideoStreamPlayer

# Breakpoint layout metrics (CSS px).
var _m := {}
var _sheet := Rect2()
var _stage_rect := Rect2()
var _panel_rect := Rect2()
var _copy_rect := Rect2()
var _footer_rect := Rect2()
var _close_r := Rect2()
var _dot_rects: Array[Rect2] = []
var _back_r := Rect2()
var _next_r := Rect2()
var _wrapped_copy: Array = []   # per slide: PackedStringArray

# Slide & animation state.
var _index := 0
var _visual_index := 0
var _film_pos := 0.0
var _film_from := 0.0
var _film_to := 0.0
var _film_t := 1.0
var _copy_pos := 0.0
var _copy_from := 0.0
var _copy_to := 0.0
var _copy_t := 1.0
var _copy_alpha: PackedFloat32Array = PackedFloat32Array()
var _dot_lit: PackedFloat32Array = PackedFloat32Array()
var _lit_dot := 0
var _back_t := 0.0
var _enter_t := 0.0
var _opened := false
var _last_reduced := false

# Choreography / nudge timers (seconds remaining; < 0 inactive).
var _choreo_wait := -1.0
var _settle_wait := -1.0
var _dot_run_wait := -1.0
var _dot_run_step := 0
var _close_nudged := false
var _close_nudge_t := -1.0

# Video & stick synchronization (one loaded video at a time).
var _active_video_slide := -1
var _frame_drawn := false
var _video_fade := 0.0
var _fallback_elapsed := 0.0
var _last_video_frame := -1
var _heard_up_to := {}        # slide_index -> int (highest frame heard)
var _aim_start_frames: PackedInt32Array = PackedInt32Array()
var _samples: Array = []      # per slide: Dictionary stick sample
var _hand_t: PackedFloat32Array = PackedFloat32Array()
var _hand_opacity: PackedFloat32Array = PackedFloat32Array()
var _cross_a: PackedFloat32Array = PackedFloat32Array()

# Flick streak polygon in SVG units (-100..100), built once (M4 -3 L92 -11 Q104 0 92 11 L4 3 Z).
var _streak_base: PackedVector2Array = PackedVector2Array()
# Reusable scratch array for drawing the flick streak with zero per-frame allocation.
var _streak_pts: PackedVector2Array = PackedVector2Array()

# Pointer / swipe state.
var _press := ""
var _drag_active := false
var _drag_pointer := -1
var _drag_start := Vector2.ZERO
var _drag_last_x := 0.0
var _drag_last_ms := 0
var _drag_vel := 0.0
var _drag_locked := false
var _drag_aborted := false
var _drag_offset := 0.0
var _last_drag_ended_ms := -10000

func _ready() -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_display_font = UiScreen.display_font()
	_hand_tex = load("res://ui/whats-new/hand.svg")
	_back_tex = load("res://ui/whats-new/back.svg")
	_replay_tex = load("res://ui/whats-new/replay.svg")
	_build_streak_poly()

	super._ready()
	body.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	# Layer 1: Rex behind the card (populated in newsB).
	rex_back_slot = _make_layer("RexBackSlot")
	body.add_child(rex_back_slot)

	# Layer 2: Rounded card with 3D underside lip and solid blue field.
	_card_node = _make_layer("Card")
	_card_node.draw.connect(_draw_card)
	body.add_child(_card_node)

	# Layer 3: Right panel (clipped copy track + footer dots & buttons).
	_panel_node = _make_layer("Panel")
	_panel_node.draw.connect(_draw_footer)
	body.add_child(_panel_node)

	_copy_clip = _make_layer("CopyClip")
	_copy_clip.clip_contents = true
	_panel_node.add_child(_copy_clip)

	_copy_node = _make_layer("CopyTrack")
	_copy_node.draw.connect(_draw_copy)
	_copy_clip.add_child(_copy_node)

	# Layer 4: Tilted white-bordered gameplay film card with rounded hardware clip.
	_stage_root = _make_layer("StageRoot")
	_stage_root.draw.connect(_draw_stage_frame)
	body.add_child(_stage_root)

	_stage_clip = _make_layer("StageClip")
	_stage_clip.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	_stage_clip.draw.connect(_draw_stage_mask)
	_stage_root.add_child(_stage_clip)

	_film_node = _make_layer("FilmTrack")
	_film_node.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_film_node.draw.connect(_draw_film_track)
	_stage_clip.add_child(_film_node)

	_stage_hairline = _make_layer("StageHairline")
	_stage_hairline.draw.connect(_draw_stage_hairline)
	_stage_root.add_child(_stage_hairline)

	# Layer 5: Rex's hands + contact shadow over the card's top border (populated in newsB).
	rex_front_slot = _make_layer("RexFrontSlot")
	body.add_child(rex_front_slot)

	# Layer 6: Close X button (over everything, including Rex's hands).
	_close_node = _make_layer("Close")
	_close_node.draw.connect(_draw_close)
	body.add_child(_close_node)

	# Live 3D peeking Rex (SubViewports created lazily on open and freed on close).
	_rex = RexPeekStage.new()
	_rex.name = "RexPeekStage"
	add_child(_rex)
	_rex.attach(self, sim, rex_back_slot, rex_front_slot)
	rex_opened.connect(_rex.open)
	rex_closed.connect(_rex.stop)
	closed.connect(_rex.release)
	rex_action.connect(_rex.on_action)
	rex_slide_changed.connect(_rex.on_slide_changed)
	rex_dragged.connect(_rex.on_drag)
	rex_film_motion.connect(_rex.on_film_motion)
	rex_film_looped.connect(_rex.on_film_loop)
	rex_film_hit.connect(_rex.on_film_hit)
	rex_layout_changed.connect(_rex.measure)
	rex_reduced_changed.connect(_rex.set_reduced_motion)
	rex_paused.connect(_rex.set_paused)

	# Single VideoStreamPlayer (one film decoded at a time; drawn via get_video_texture()).
	_player = VideoStreamPlayer.new()
	_player.name = "FilmPlayer"
	_player.loop = true
	_player.volume = 0.0
	_player.expand = true
	_player.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player.position = Vector2(-4.0, -4.0)
	_player.size = Vector2(2.0, 2.0)
	_player.modulate = Color(1.0, 1.0, 1.0, 0.0)
	add_child(_player)

	_load_model()
	_relayout()

func _make_layer(node_name: String) -> Control:
	var c := Control.new()
	c.name = node_name
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

func _build_streak_poly() -> void:
	# M4 -3 L92 -11 Q104 0 92 11 L4 3 Z in SVG viewBox "-100 -100 200 200".
	var pts := PackedVector2Array()
	pts.append(Vector2(4.0, -3.0))
	pts.append(Vector2(92.0, -11.0))
	var p0 := Vector2(92.0, -11.0)
	var p1 := Vector2(104.0, 0.0)
	var p2 := Vector2(92.0, 11.0)
	for i in range(1, 7):
		var t := float(i) / 6.0
		var u := 1.0 - t
		pts.append(u * u * p0 + 2.0 * u * t * p1 + t * t * p2)
	pts.append(Vector2(4.0, 3.0))
	_streak_base = pts
	_streak_pts.resize(pts.size())

func _load_model() -> void:
	_model = sim.whats_new_model() if sim != null else {}
	_slides = _model.get("slides", []) if _model.get("slides") is Array else []
	_labels = _model.get("labels", {}) if _model.get("labels") is Dictionary else {}
	_fps = maxf(1.0, float(_model.get("fps", 60.0)))
	_stick_throw_ratio = float(_model.get("stickThrowRatio", 0.46))
	_fire_ring_ratio = float(_model.get("fireRingRatio", 0.66))

	var n := _slides.size()
	_stills.clear()
	_samples.clear()
	_copy_alpha.resize(n)
	_dot_lit.resize(n)
	_hand_t.resize(n)
	_hand_opacity.resize(n)
	_cross_a.resize(n)
	_aim_start_frames.resize(n)

	for i in n:
		var spec: Dictionary = _slides[i]
		var still_path := str(spec.get("still", ""))
		var tex: Texture2D = load(still_path) as Texture2D if still_path != "" and ResourceLoader.exists(still_path) else null
		_stills.append(tex)
		_copy_alpha[i] = 1.0 if i == 0 else 0.0
		_dot_lit[i] = 1.0 if i == 0 else 0.0
		_hand_t[i] = 0.0
		_hand_opacity[i] = 0.0
		_cross_a[i] = 1.0
		_samples.append({})
		_aim_start_frames[i] = _find_aim_start(spec.get("track", {}))
		_render_still_pose(i, true)

static func _find_aim_start(track: Variant) -> int:
	if not (track is Dictionary):
		return -1
	var thumbs: Variant = track.get("thumb", [])
	if not (thumbs is Array):
		return -1
	for i in (thumbs as Array).size():
		if thumbs[i] != null:
			return i
	return -1

func _reduced() -> bool:
	return bool(GameSettings.get_value("reducedMotion"))

func open_slide(slide_index := 0) -> void:
	if _slides.is_empty() and sim != null:
		_load_model()
	var prev_index := _index
	var clamped := _clamp_index(slide_index)
	var was_open := _opened and visible and not _closing
	_clear_choreography()
	_cancel_drag()
	_index = clamped
	_lit_dot = clamped
	_back_t = 1.0 if (_index > 0 and _slides.size() > 1) else 0.0
	for i in _slides.size():
		_dot_lit[i] = 1.0 if i == clamped else 0.0
		_copy_alpha[i] = 1.0 if i == clamped else 0.0
	_snap_visual_to(clamped)
	_last_reduced = _reduced()

	if not was_open:
		_opened = true
		_heard_up_to.clear()
		_close_nudged = false
		_close_nudge_t = -1.0
		_enter_t = ENTER_TOTAL_SEC if _last_reduced else 0.0
		for i in _slides.size():
			_render_still_pose(i, true)
		if _rex != null:
			_rex.sim = sim
		open_popup()
		sound_requested.emit("open")
		rex_opened.emit(_last_reduced)
	elif clamped != prev_index:
		rex_slide_changed.emit(1 if clamped > prev_index else -1)

	layout()
	rex_layout_changed.emit()
	_apply_entrance()
	_activate_slide(_index)
	_redraw_all()

func go_to(slide_index: int, play_sound := false) -> void:
	var prev_index := _index
	var clamped := _clamp_index(slide_index)
	var changed := clamped != prev_index
	_clear_choreography()
	_index = clamped
	_lit_dot = clamped
	if changed and play_sound:
		sound_requested.emit("slide")
	if visible and not _closing:
		if changed:
			rex_slide_changed.emit(1 if clamped > prev_index else -1)
		_commit_visual_slide(clamped, _reduced())
	else:
		_snap_visual_to(clamped)
	_redraw_all()

func close_popup() -> void:
	_clear_choreography()
	_close_nudge_t = -1.0
	_cancel_drag()
	_stop_video()
	if not _closing:
		rex_closed.emit()
	super.close_popup()

func _exit_tree() -> void:
	if _rex != null:
		_rex.release()
	_stop_video()
	_stills.clear()

func _notification(what: int) -> void:
	if not is_inside_tree():
		return
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if visible and not _closing:
			_clear_choreography()
			_snap_visual_to(_index)
			_lit_dot = _index
			_stop_video()
			rex_paused.emit(true)
			_redraw_all()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		if visible and not _closing:
			_sync_reduced_motion_state()
			_activate_slide(_index)
			rex_paused.emit(false)
			_redraw_all()

func _clamp_index(value: int) -> int:
	if _slides.is_empty():
		return 0
	return clampi(value, 0, _slides.size() - 1)

## Public metrics for newsB's RexPeekPlayer so Rex aligns pixel-for-pixel with the card top edge.
func rex_metrics() -> Dictionary:
	var film_col := float(_m.get("film_col", 0.585))
	var rex_x := _sheet.position.x + _sheet.size.x * (film_col + (1.0 - film_col) * 0.46)
	return {
		"sheet": _sheet,
		"rex_scale": float(_m.get("rex_scale", 1.0)),
		"rex_x": rex_x,
		"ledge_y": _sheet.position.y,
		"reduced": _reduced()
	}

# --- Layout (exact CSS variables & 4 media breakpoints from upstream/src/styles/whats-new.css) ----

func _relayout() -> void:
	super._relayout()
	if _card_node == null:
		return
	for n in [rex_back_slot, _card_node, _panel_node, rex_front_slot, _close_node]:
		n.position = Vector2.ZERO
		n.size = size
	if _drag_locked:
		_cancel_drag()
	_apply_entrance()
	_redraw_all()
	rex_layout_changed.emit()

func layout() -> void:
	if _bold == null or _display_font == null:
		return
	var compact := size.x <= 720.0 or size.y <= 382.0
	var large := not compact and size.x >= 880.0 and size.y >= 410.0
	var tablet := not compact and size.x >= 960.0 and size.y >= 560.0
	var lang_tight := Words.code == "ru" or Words.code == "de"

	var pad_t := maxf(20.0 if tablet else 4.0, safe_top)
	var pad_b := maxf(20.0 if tablet else 8.0, safe_bottom)
	var pad_l := maxf(20.0 if tablet else (12.0 if compact else 16.0), safe_left)
	var pad_r := maxf(20.0 if tablet else (12.0 if compact else 16.0), safe_right)
	var room_w := maxf(120.0, size.x - pad_l - pad_r)
	var room_h := maxf(120.0, size.y - pad_t - pad_b)

	if tablet:
		_m = {
			"stick_size": 168.0, "stick_r": 28.0, "stick_b": 16.0,
			"border": 3.5, "radius": 36.0, "card_lip": 8.0, "card_shadow_y": 6.0,
			"film_col": 0.585, "film_frame": 8.0, "film_outline": 3.0, "film_radius": 32.0,
			"film_over_x": 14.0, "film_over_top": 72.0, "film_over_bot": 14.0,
			"film_sh_x": 5.0, "film_sh_y": 9.0,
			"bottom_h": 126.0, "copy_top": 24.0, "copy_pad_y": 6.0,
			"pad_l": 30.0, "pad_r": 24.0, "pad_b": 15.0,
			"text_size": 36.0 if lang_tight else 37.0,
			"footer_pad_t": 12.0, "footer_gap": 10.0, "dot_h": 22.0, "pip_sz": 12.0,
			"back_w": 66.0, "actions_gap": 12.0, "back_slot_pb": 8.0,
			"btn_h": 58.0, "btn_rad": 22.0, "btn_bw": 3.0,
			"back_icon": 31.0, "back_shade": 5.0, "back_drop": 6.0,
			"next_font": 24.0, "next_icon": 27.0, "next_gap": 9.0, "next_pad_x": 16.0,
			"next_edge": 3.0, "next_lip": 7.0, "next_mb": 7.0,
			"close_sz": 44.0, "close_rad": 15.0, "close_top": -12.0, "close_right": -12.0,
			"rex_scale": 1.5, "margin_t": 136.0, "margin_b": 20.0
		}
	elif large:
		_m = {
			"stick_size": 132.0, "stick_r": 22.0, "stick_b": 10.0,
			"border": 3.0, "radius": 30.0, "card_lip": 6.0, "card_shadow_y": 4.0,
			"film_col": 0.585, "film_frame": 7.0, "film_outline": 2.5, "film_radius": 26.0,
			"film_over_x": 11.0, "film_over_top": 80.0, "film_over_bot": 0.0,
			"film_sh_x": 4.0, "film_sh_y": 7.0,
			"bottom_h": 92.0, "copy_top": 17.0, "copy_pad_y": 4.0,
			"pad_l": 24.0, "pad_r": 18.0, "pad_b": 10.0,
			"text_size": 27.5 if lang_tight else 28.5,
			"footer_pad_t": 6.0, "footer_gap": 5.0, "dot_h": 17.0, "pip_sz": 10.0,
			"back_w": 54.0, "actions_gap": 10.0, "back_slot_pb": 6.0,
			"btn_h": 46.0, "btn_rad": 17.0, "btn_bw": 2.5,
			"back_icon": 26.0, "back_shade": 3.5, "back_drop": 4.0,
			"next_font": 21.0, "next_icon": 24.0, "next_gap": 7.0, "next_pad_x": 12.0,
			"next_edge": 2.5, "next_lip": 5.0, "next_mb": 6.0,
			"close_sz": 38.0, "close_rad": 13.0, "close_top": -10.0, "close_right": -10.0,
			"rex_scale": 1.05, "margin_t": 106.0, "margin_b": 8.0
		}
	elif compact:
		_m = {
			"stick_size": 108.0, "stick_r": 18.0, "stick_b": 8.0,
			"border": 3.0, "radius": 26.0, "card_lip": 5.0, "card_shadow_y": 4.0,
			"film_col": 0.58, "film_frame": 6.0, "film_outline": 2.5, "film_radius": 22.0,
			"film_over_x": 10.0, "film_over_top": 64.0, "film_over_bot": 0.0,
			"film_sh_x": 4.0, "film_sh_y": 6.0,
			"bottom_h": 82.0, "copy_top": 14.0, "copy_pad_y": 4.0,
			"pad_l": 20.0, "pad_r": 14.0, "pad_b": 6.0,
			"text_size": 21.0 if lang_tight else 21.5,
			"footer_pad_t": 5.0, "footer_gap": 3.0, "dot_h": 14.0, "pip_sz": 10.0,
			"back_w": 46.0, "actions_gap": 7.0, "back_slot_pb": 6.0,
			"btn_h": 44.0, "btn_rad": 15.0, "btn_bw": 2.5,
			"back_icon": 24.0, "back_shade": 3.5, "back_drop": 4.0,
			"next_font": 18.0, "next_icon": 20.0, "next_gap": 6.0, "next_pad_x": 10.0,
			"next_edge": 2.5, "next_lip": 5.0, "next_mb": 5.0,
			"close_sz": 34.0, "close_rad": 13.0, "close_top": -8.0, "close_right": -8.0,
			"rex_scale": 0.85, "margin_t": 86.0, "margin_b": 6.0
		}
	else:
		_m = {
			"stick_size": 122.0, "stick_r": 22.0, "stick_b": 10.0,
			"border": 3.0, "radius": 28.0, "card_lip": 5.0, "card_shadow_y": 4.0,
			"film_col": 0.585, "film_frame": 6.0, "film_outline": 2.5, "film_radius": 24.0,
			"film_over_x": 10.0, "film_over_top": 74.0, "film_over_bot": 0.0,
			"film_sh_x": 4.0, "film_sh_y": 6.0,
			"bottom_h": 86.0, "copy_top": 16.0, "copy_pad_y": 4.0,
			"pad_l": 22.0, "pad_r": 16.0, "pad_b": 8.0,
			"text_size": 24.5 if lang_tight else 25.5,
			"footer_pad_t": 6.0, "footer_gap": 4.0, "dot_h": 17.0, "pip_sz": 10.0,
			"back_w": 50.0, "actions_gap": 8.0, "back_slot_pb": 6.0,
			"btn_h": 44.0, "btn_rad": 17.0, "btn_bw": 2.5,
			"back_icon": 26.0, "back_shade": 3.5, "back_drop": 4.0,
			"next_font": 20.0, "next_icon": 23.0, "next_gap": 7.0, "next_pad_x": 12.0,
			"next_edge": 2.5, "next_lip": 5.0, "next_mb": 6.0,
			"close_sz": 36.0, "close_rad": 13.0, "close_top": -9.0, "close_right": -9.0,
			"rex_scale": 1.0, "margin_t": 98.0, "margin_b": 8.0
		}

	var sheet_w: float
	var sheet_h: float
	if tablet:
		sheet_w = minf(960.0, minf(size.x * 0.84, room_w))
		sheet_h = minf(416.0, minf(size.y * 0.56, maxf(180.0, room_h - float(_m.margin_t) - float(_m.margin_b))))
	elif large:
		sheet_w = minf(776.0, room_w - 28.0)
		sheet_h = minf(278.0, room_h - 110.0)
	elif compact:
		sheet_w = minf(616.0, room_w - 22.0)
		sheet_h = minf(246.0, room_h - 92.0)
	else:
		sheet_w = minf(716.0, room_w - 24.0)
		sheet_h = minf(248.0, room_h - 104.0)
	sheet_w = maxf(240.0, roundf(sheet_w))
	sheet_h = maxf(160.0, roundf(sheet_h))

	var mt := float(_m.margin_t)
	var mb := float(_m.margin_b)
	var sx := roundf(pad_l + (room_w - sheet_w) / 2.0)
	var sy := roundf(pad_t + (room_h - (sheet_h + mt + mb)) / 2.0 + mt)
	# Keep stage top strictly >= 2 px so the stage Control never sits above y = 0.
	var min_sy := float(_m.film_over_top) - float(_m.border) + 2.0
	sy = maxf(sy, min_sy)
	_sheet = Rect2(sx, sy, sheet_w, sheet_h)

	var border := float(_m.border)
	var inner_w := sheet_w - border * 2.0
	var inner_h := sheet_h - border * 2.0
	var film_col_w := inner_w * float(_m.film_col)
	var panel_w := inner_w - film_col_w

	# Stage (CSS grid column 1 with negative overhang margins).
	var st_x := _sheet.position.x + border - float(_m.film_over_x)
	var st_y := _sheet.position.y + border - float(_m.film_over_top)
	var st_w := film_col_w + float(_m.film_over_x)
	var st_h := inner_h + float(_m.film_over_top) + float(_m.film_over_bot)
	_stage_rect = Rect2(st_x, st_y, st_w, st_h)

	# Panel (CSS grid column 2: top blue copy area, bottom white footer of height bottom_h).
	var bottom_h := float(_m.bottom_h)
	_panel_rect = Rect2(_sheet.position.x + border + film_col_w, _sheet.position.y + border, panel_w, inner_h)
	_copy_rect = Rect2(_panel_rect.position.x, _panel_rect.position.y + float(_m.copy_top), panel_w, maxf(20.0, inner_h - bottom_h - float(_m.copy_top)))
	_footer_rect = Rect2(_panel_rect.position.x, _panel_rect.end.y - bottom_h, panel_w, bottom_h)

	var csz := float(_m.close_sz)
	_close_r = Rect2(_sheet.end.x - float(_m.close_right) - csz, _sheet.position.y + float(_m.close_top), csz, csz)

	if body:
		body.pivot_offset = _sheet.get_center()
	if _copy_clip:
		_copy_clip.position = _copy_rect.position
		_copy_clip.size = _copy_rect.size
		_copy_node.position = Vector2.ZERO
		_copy_node.size = _copy_rect.size
	if _stage_root:
		var ff := float(_m.film_frame)
		_stage_root.size = _stage_rect.size
		_stage_root.pivot_offset = _stage_rect.size / 2.0
		_stage_clip.position = Vector2(ff, ff)
		_stage_clip.size = Vector2(maxf(4.0, _stage_rect.size.x - ff * 2.0), maxf(4.0, _stage_rect.size.y - ff * 2.0))
		_film_node.position = Vector2.ZERO
		_film_node.size = _stage_clip.size
		_stage_hairline.position = _stage_clip.position
		_stage_hairline.size = _stage_clip.size

	# Pre-wrap each slide's sentence at its fixed font size.
	_wrapped_copy.clear()
	var copy_w := maxf(40.0, _copy_rect.size.x - float(_m.pad_l) - float(_m.pad_r))
	var tsz := float(_m.text_size)
	for slide in _slides:
		_wrapped_copy.append(wrap_text(_bold, str((slide as Dictionary).get("text", "")), tsz, copy_w))

	_layout_footer_controls()

func _layout_footer_controls() -> void:
	if _m.is_empty():
		return
	var pad_l := float(_m.pad_l)
	var pad_r := float(_m.pad_r)
	var pad_b := float(_m.pad_b)
	var pad_t := float(_m.footer_pad_t)
	var gap := float(_m.footer_gap)
	var dot_h := float(_m.dot_h)
	var btn_h := float(_m.btn_h)
	var next_mb := float(_m.next_mb)
	var actions_h := btn_h + next_mb
	var content_h := dot_h + gap + actions_h
	var avail_h := maxf(0.0, _footer_rect.size.y - pad_t - pad_b)
	var top_y := _footer_rect.position.y + pad_t + maxf(0.0, (avail_h - content_h) / 2.0)

	var fx := _footer_rect.position.x + pad_l
	var fw := maxf(40.0, _footer_rect.size.x - pad_l - pad_r)

	# Dots centered horizontally in footer content width.
	_dot_rects.clear()
	var n := _slides.size()
	var dot_w := 24.0
	var dot_gap := 4.0
	var total_dots_w := n * dot_w + maxf(0.0, float(n - 1)) * dot_gap
	var dx := fx + (fw - total_dots_w) / 2.0
	for i in n:
		_dot_rects.append(Rect2(dx + i * (dot_w + dot_gap), top_y, dot_w, dot_h))

	# Actions row: collapsible Back slot + flexible Next/Replay button.
	var ay := top_y + dot_h + gap
	var slot_w := float(_m.back_w) * _back_t
	var slot_gap := float(_m.actions_gap) * _back_t
	if _back_t > 0.02:
		_back_r = Rect2(fx, ay + 1.0, float(_m.back_w), btn_h)
	else:
		_back_r = Rect2()
	var nx := fx + slot_w + slot_gap
	var nw := maxf(40.0, fw - slot_w - slot_gap)
	_next_r = Rect2(nx, ay, nw, btn_h)

# --- Animation & Frame Update ---------------------------------------------------------------------

func _move() -> void:
	if body == null:
		return
	var still := _reduced()
	if _closing:
		var u := bezier(_since / EXIT_SEC, 0.5, 0.0, 0.75, 0.4)
		modulate.a = 1.0 - u
		body.position = Vector2.ZERO
		body.scale = Vector2.ONE * (1.0 if still else lerpf(1.0, 0.9, u))
	else:
		modulate.a = 1.0
		_apply_entrance()

func _apply_entrance() -> void:
	if body == null or _stage_root == null or _m.is_empty():
		return
	var still := _reduced()
	var t := ENTER_TOTAL_SEC if still else _enter_t

	# .wn-sheet: 240ms cubic-bezier(0.2, 0.9, 0.25, 1), opacity 0->1 by 45%, translateY 20->0, scale 0.94->1.
	var su := clampf(t / 0.24, 0.0, 1.0)
	var se := 1.0 if still else bezier(su, 0.2, 0.9, 0.25, 1.0)
	body.modulate.a = 1.0 if still else clampf(su / 0.45, 0.0, 1.0)
	body.position = Vector2(0.0, 0.0 if still else lerpf(20.0, 0.0, se))
	body.scale = Vector2.ONE * (1.0 if still else lerpf(0.94, 1.0, se))

	# .wn-stage: delay 80ms, duration 340ms (slaps at 65% = 301ms).
	var st_off := Vector2.ZERO
	var st_deg := STAGE_REST_DEG
	var st_scale := 1.0
	var st_alpha := 1.0
	if not still and t < 0.42:
		var p := clampf((t - 0.08) / 0.34, 0.0, 1.0)
		if t < 0.08:
			st_alpha = 0.0
			st_off = Vector2(-16.0, -36.0)
			st_deg = -5.0
			st_scale = 1.08
		elif p < 0.65:
			var k := bezier(p / 0.65, 0.45, 0.0, 0.85, 0.35)
			st_alpha = clampf(p / 0.26, 0.0, 1.0)
			st_off = Vector2(lerpf(-16.0, 0.0, k), lerpf(-36.0, 3.0, k))
			st_deg = lerpf(-5.0, -1.1, k)
			st_scale = lerpf(1.08, 0.988, k)
		elif p < 0.84:
			var k := bezier((p - 0.65) / 0.19, 0.22, 1.0, 0.36, 1.0)
			st_off = Vector2(0.0, lerpf(3.0, -1.0, k))
			st_deg = lerpf(-1.1, -2.05, k)
			st_scale = lerpf(0.988, 1.004, k)
		else:
			var k := bezier((p - 0.84) / 0.16, 0.22, 1.0, 0.36, 1.0)
			st_off = Vector2(0.0, lerpf(-1.0, 0.0, k))
			st_deg = lerpf(-2.05, STAGE_REST_DEG, k)
			st_scale = lerpf(1.004, 1.0, k)
	_stage_root.position = _stage_rect.position + st_off
	_stage_root.rotation = deg_to_rad(st_deg)
	_stage_root.scale = Vector2.ONE * st_scale
	_stage_root.modulate.a = st_alpha

	# .wn-copy-viewport: delay 315ms, 180ms cubic-bezier(0.2, 0.9, 0.25, 1), translateY 12->0.
	var cu := 1.0 if still else clampf((t - 0.315) / 0.18, 0.0, 1.0)
	var ce := 1.0 if still else bezier(cu, 0.2, 0.9, 0.25, 1.0)
	_copy_clip.position = _copy_rect.position + Vector2(0.0, 0.0 if still else lerpf(12.0, 0.0, ce))
	_copy_clip.modulate.a = cu

func _stick_entrance() -> Vector2:
	# .wn-stick: delay 310ms, 180ms cubic-bezier(0.24, 1.32, 0.5, 1), scale 0.82->1, alpha 0->1.
	if _reduced() or _enter_t >= 0.49:
		return Vector2(1.0, 1.0)
	var u := clampf((_enter_t - 0.31) / 0.18, 0.0, 1.0)
	if u <= 0.0:
		return Vector2(0.82, 0.0)
	return Vector2(lerpf(0.82, 1.0, bezier(u, 0.24, 1.32, 0.5, 1.0)), u)

func _process(delta: float) -> void:
	if not visible:
		return
	var d := minf(delta, 0.04)
	var dirty_card := false
	var dirty_panel := false
	var dirty_copy := false
	var dirty_film := false
	var dirty_close := false

	# Check if reducedMotion changed live while open.
	var reduced := _reduced()
	if reduced != _last_reduced:
		_last_reduced = reduced
		_sync_reduced_motion_state()

	if _closing:
		_since += d
		_move()
		queue_redraw()
		if _since >= EXIT_SEC:
			_closing = false
			_opened = false
			hide()
			closed.emit()
		return

	# Entrance animation (0 -> ENTER_TOTAL_SEC).
	if not reduced and _enter_t < ENTER_TOTAL_SEC:
		_enter_t = minf(ENTER_TOTAL_SEC, _enter_t + d)
		_apply_entrance()
		queue_redraw()
		dirty_card = true
		dirty_panel = true
		dirty_film = true
		dirty_close = true

	# Choreographed delay timer (used when newsB enables rex_choreo_delay).
	if _choreo_wait >= 0.0:
		_choreo_wait -= d
		if _choreo_wait <= 0.0:
			_choreo_wait = -1.0
			_commit_visual_slide(_index, false)
			dirty_film = true
			dirty_copy = true

	if _settle_wait >= 0.0:
		_settle_wait -= d
		if _settle_wait <= 0.0:
			_settle_wait = -1.0

	# Replay dot run-back timer (REPLAY_DOT_STEP_SEC = 0.12 s).
	if _dot_run_wait >= 0.0:
		_dot_run_wait -= d
		if _dot_run_wait <= 0.0:
			if reduced or _index != 0:
				_dot_run_wait = -1.0
				_lit_dot = _index
			else:
				_dot_run_step -= 1
				_lit_dot = maxi(0, _dot_run_step)
				_dot_run_wait = REPLAY_DOT_STEP_SEC if _dot_run_step > 0 else -1.0
			dirty_panel = true

	# Close button one-shot nudge after last slide completes its first loop.
	if _close_nudge_t >= 0.0:
		_close_nudge_t += d
		if _close_nudge_t >= CLOSE_NUDGE_SEC:
			_close_nudge_t = -1.0
		dirty_close = true

	# Film track smooth slide transition.
	if not _drag_locked and _film_t < 1.0:
		_film_t = 1.0 if reduced else minf(1.0, _film_t + d / SLIDE_FILM_SEC)
		var e := 1.0 if _film_t >= 1.0 else bezier(_film_t, 0.22, 0.88, 0.32, 1.0)
		_film_pos = lerpf(_film_from, _film_to, e)
		dirty_film = true

	# Copy track smooth slide transition.
	if not _drag_locked and _copy_t < 1.0:
		_copy_t = 1.0 if reduced else minf(1.0, _copy_t + d / SLIDE_COPY_SEC)
		var e := 1.0 if _copy_t >= 1.0 else bezier(_copy_t, 0.2, 0.9, 0.3, 1.0)
		_copy_pos = lerpf(_copy_from, _copy_to, e)
		dirty_copy = true

	# Copy slide opacities (all 1.0 while dragging; current 1.0 and others 0.0 at rest).
	for i in _slides.size():
		var target_a := 1.0 if (_drag_locked or i == _visual_index) else 0.0
		if not is_equal_approx(_copy_alpha[i], target_a):
			if reduced or _drag_locked:
				_copy_alpha[i] = target_a
			else:
				_copy_alpha[i] = move_toward(_copy_alpha[i], target_a, d / COPY_OPACITY_SEC)
			dirty_copy = true

	# Dot lit transitions.
	for i in _slides.size():
		var target_lit := 1.0 if i == _lit_dot else 0.0
		if not is_equal_approx(_dot_lit[i], target_lit):
			_dot_lit[i] = target_lit if reduced else move_toward(_dot_lit[i], target_lit, d / DOT_TRANSITION_SEC)
			dirty_panel = true

	# Back button collapse transition.
	var want_back := 1.0 if (_index > 0 and _slides.size() > 1) else 0.0
	if not is_equal_approx(_back_t, want_back):
		_back_t = want_back if reduced else move_toward(_back_t, want_back, d / BACK_COLLAPSE_SEC)
		_layout_footer_controls()
		dirty_panel = true

	# Active video frame polling & stick sync.
	if _active_video_slide >= 0 and _active_video_slide < _slides.size():
		if _step_active_video(d):
			dirty_film = true

	# Smooth hand lift/press & center-cross transitions per slide.
	for i in _slides.size():
		var sample: Dictionary = _samples[i]
		var down := sample.get("thumb") != null
		var want_hand := 1.0 if down else 0.0
		if not is_equal_approx(_hand_t[i], want_hand):
			_hand_t[i] = want_hand if reduced else move_toward(_hand_t[i], want_hand, d / HAND_TRANSFORM_SEC)
			dirty_film = true
		if not is_equal_approx(_hand_opacity[i], want_hand):
			_hand_opacity[i] = want_hand if reduced else move_toward(_hand_opacity[i], want_hand, d / HAND_OPACITY_SEC)
			dirty_film = true
		var want_cross := 1.0 if str(sample.get("stage", "rest")) == "rest" else 0.0
		if not is_equal_approx(_cross_a[i], want_cross):
			_cross_a[i] = want_cross if reduced else move_toward(_cross_a[i], want_cross, d / CROSS_FADE_SEC)
			dirty_film = true

	if dirty_card:
		_card_node.queue_redraw()
	if dirty_panel:
		_panel_node.queue_redraw()
	if dirty_copy:
		_copy_node.queue_redraw()
	if dirty_film:
		_film_node.queue_redraw()
	if dirty_close:
		_close_node.queue_redraw()

func _redraw_all() -> void:
	queue_redraw()
	if _card_node:
		_card_node.queue_redraw()
	if _panel_node:
		_panel_node.queue_redraw()
	if _copy_node:
		_copy_node.queue_redraw()
	if _stage_root:
		_stage_root.queue_redraw()
	if _stage_clip:
		_stage_clip.queue_redraw()
	if _film_node:
		_film_node.queue_redraw()
	if _stage_hairline:
		_stage_hairline.queue_redraw()
	if _close_node:
		_close_node.queue_redraw()

# --- Slide Choreography & Reduced Motion ----------------------------------------------------------

func _transition_to(slide_index: int, action: String, play_sound: bool) -> void:
	var prev_index := _index
	var clamped := _clamp_index(slide_index)
	if clamped == prev_index:
		return

	var reduced := _reduced()
	var was_busy := _choreo_wait >= 0.0 or _settle_wait >= 0.0

	_clear_choreography()
	if was_busy and _visual_index != prev_index:
		_snap_visual_to(prev_index)

	_index = clamped
	if action == "replay":
		_heard_up_to.clear()

	var run_dots := action == "replay" and not reduced and not was_busy and visible and prev_index > 1
	_lit_dot = (prev_index - 1) if run_dots else clamped
	if run_dots:
		_dot_run_step = prev_index - 1
		_dot_run_wait = REPLAY_DOT_STEP_SEC if _dot_run_step > 0 else -1.0

	if play_sound:
		sound_requested.emit("slide")

	rex_action.emit(action)

	if not visible or reduced:
		_commit_visual_slide(clamped, true)
		_redraw_all()
		return

	if was_busy or not rex_choreo_delay:
		_commit_visual_slide(clamped, false)
		_redraw_all()
		return

	_choreo_wait = float(CHOREO_DELAY.get(action, 0.48))
	_redraw_all()

func _clear_choreography() -> void:
	_choreo_wait = -1.0
	_settle_wait = -1.0
	_dot_run_wait = -1.0

func _snap_visual_to(target_index: int) -> void:
	_visual_index = target_index
	_film_pos = float(target_index)
	_film_from = _film_pos
	_film_to = _film_pos
	_film_t = 1.0
	_copy_pos = float(target_index)
	_copy_from = _copy_pos
	_copy_to = _copy_pos
	_copy_t = 1.0
	for i in _slides.size():
		_copy_alpha[i] = 1.0 if i == target_index else 0.0

func _commit_visual_slide(target_index: int, instant: bool) -> void:
	_choreo_wait = -1.0
	_settle_wait = -1.0
	if instant:
		_snap_visual_to(target_index)
	else:
		_visual_index = target_index
		_film_from = _film_pos
		_film_to = float(target_index)
		_film_t = 0.0
		_copy_from = _copy_pos
		_copy_to = float(target_index)
		_copy_t = 0.0
		_settle_wait = SLIDE_FILM_SEC
	if visible and not _closing:
		_activate_slide(target_index)

func _nudge_close_once() -> void:
	if _close_nudged or not visible or _closing or _reduced():
		return
	_close_nudged = true
	_close_nudge_t = 0.0

func _sync_reduced_motion_state() -> void:
	var reduced := _reduced()
	rex_reduced_changed.emit(reduced)
	if reduced:
		_clear_choreography()
		_close_nudge_t = -1.0
		_lit_dot = _index
		_back_t = 1.0 if (_index > 0 and _slides.size() > 1) else 0.0
		for i in _slides.size():
			_dot_lit[i] = 1.0 if i == _index else 0.0
		_enter_t = ENTER_TOTAL_SEC
		_snap_visual_to(_index)
		_stop_video()
		_render_still_pose(_index, true)
		_layout_footer_controls()
		_apply_entrance()
		_redraw_all()
	elif visible and not _closing and _active_video_slide < 0:
		_activate_slide(_index)

# --- Video & Stick Synchronization (one Ogg Theora film decoded at a time) ------------------------

func _activate_slide(slide_index: int) -> void:
	_stop_video()
	if slide_index < 0 or slide_index >= _slides.size():
		return
	# Show the explaining still pose immediately so the stick reads clearly before frame 0 arrives.
	_render_still_pose(slide_index, true)
	if not visible or _closing or _reduced():
		return
	var spec: Dictionary = _slides[slide_index]
	var video_path := str(spec.get("video", ""))
	if video_path == "" or not ResourceLoader.exists(video_path):
		return
	var stream := load(video_path) as VideoStream
	if stream == null:
		return
	_active_video_slide = slide_index
	_frame_drawn = false
	_video_fade = 0.0
	_fallback_elapsed = 0.0
	_last_video_frame = -1
	_player.stream = stream
	_player.play()

func _stop_video() -> void:
	_active_video_slide = -1
	_frame_drawn = false
	_video_fade = 0.0
	_fallback_elapsed = 0.0
	_last_video_frame = -1
	if _player != null:
		if _player.is_playing():
			_player.stop()
		_player.stream = null

func _step_active_video(delta: float) -> bool:
	var idx := _active_video_slide
	if _player == null or not _player.is_playing():
		_fallback_elapsed += delta
		if _fallback_elapsed >= VIDEO_FALLBACK_SEC:
			_stop_video()
			_render_still_pose(idx, false)
			return true
		return false

	var vtex := _player.get_video_texture()
	var pos := maxf(0.0, _player.stream_position)
	if not _frame_drawn:
		if vtex != null and vtex.get_width() > 0 and pos > 0.0:
			_frame_drawn = true
		else:
			_fallback_elapsed += delta
			if _fallback_elapsed >= VIDEO_FALLBACK_SEC:
				_stop_video()
				_render_still_pose(idx, false)
				return true
			return false

	_video_fade = minf(1.0, _video_fade + delta / VIDEO_FADE_SEC)
	var spec: Dictionary = _slides[idx]
	var sample := _sample_stick_at_time(spec.get("track", {}), pos, str(spec.get("gesture", "aim")))
	_samples[idx] = sample
	_hear_film(idx, int(sample.frame))
	_watch_film_for_rex(idx, sample)
	return true

func _hear_film(slide_index: int, frame: int) -> void:
	var prev_heard := int(_heard_up_to.get(slide_index, -1))
	if frame <= prev_heard:
		return
	_heard_up_to[slide_index] = frame
	var spec: Dictionary = _slides[slide_index]
	var gesture := str(spec.get("gesture", "aim"))
	if gesture == "aim":
		var aim_at := _aim_start_frames[slide_index]
		if aim_at > prev_heard and aim_at <= frame:
			sound_requested.emit("aim")
	var track: Dictionary = spec.get("track", {})
	var fire_list: Array = track.get("fire", []) if track.get("fire") is Array else []
	for fire_frame in fire_list:
		var ff := int(fire_frame)
		if ff > prev_heard and ff <= frame:
			sound_requested.emit("shot")
			break

func _watch_film_for_rex(slide_index: int, sample: Dictionary) -> void:
	var frame := int(sample.frame)
	var prev := _last_video_frame
	if prev >= 0 and frame < prev:
		rex_film_looped.emit()
		if slide_index == _slides.size() - 1:
			_nudge_close_once()
	_last_video_frame = frame
	var thumb: Variant = sample.get("thumb")
	var stage := str(sample.get("stage", "rest"))
	if thumb is Vector2:
		rex_film_motion.emit((thumb as Vector2).x, (thumb as Vector2).y, stage)
	elif stage != "rest":
		rex_film_motion.emit(0.0, 0.0, stage)
	var spec: Dictionary = _slides[slide_index]
	if spec.has("reactFrame"):
		var react_frame := int(spec.reactFrame)
		if prev >= 0 and prev < react_frame and frame >= react_frame:
			rex_film_hit.emit()

func _render_still_pose(slide_index: int, instant: bool) -> void:
	if slide_index < 0 or slide_index >= _slides.size():
		return
	var spec: Dictionary = _slides[slide_index]
	var still_frame := float(spec.get("stillFrame", 0))
	var sample := _sample_stick_at_time(spec.get("track", {}), still_frame / _fps, str(spec.get("gesture", "aim")))
	_samples[slide_index] = sample
	if instant:
		var down := sample.get("thumb") != null
		_hand_t[slide_index] = 1.0 if down else 0.0
		_hand_opacity[slide_index] = 1.0 if down else 0.0
		_cross_a[slide_index] = 1.0 if str(sample.get("stage", "rest")) == "rest" else 0.0

# Exact port of frameForTime / thumbForTime / framesSinceLastFire / sampleStickAtTime in whatsNewDialog.ts.
func _sample_stick_at_time(track: Variant, time_sec: float, gesture: String) -> Dictionary:
	if not (track is Dictionary):
		return {"frame": 0, "thumb": null, "stage": "rest", "kick": 0.0, "tap_pulse": 0.0, "trail": null}
	var total := int(track.get("frames", 0))
	var thumbs: Array = track.get("thumb", []) if track.get("thumb") is Array else []
	if total <= 0 or thumbs.is_empty():
		return {"frame": 0, "thumb": null, "stage": "rest", "kick": 0.0, "tap_pulse": 0.0, "trail": null}

	var raw := time_sec * _fps
	var frame_float := fposmod(raw, float(total))
	if frame_float >= float(total):
		frame_float = 0.0
	var frame := int(floorf(frame_float)) % total

	var thumb: Variant = null
	var cur: Variant = thumbs[frame] if frame < thumbs.size() else null
	if cur is Array and (cur as Array).size() >= 2:
		var cx := float(cur[0])
		var cy := float(cur[1])
		var frac := frame_float - floorf(frame_float)
		var nxt_idx := (frame + 1) % total
		var nxt: Variant = thumbs[nxt_idx] if nxt_idx < thumbs.size() else null
		if frac > 0.0 and nxt is Array and (nxt as Array).size() >= 2:
			thumb = Vector2(lerpf(cx, float(nxt[0]), frac), lerpf(cy, float(nxt[1]), frac))
		else:
			thumb = Vector2(cx, cy)

	var since_fire := -1.0
	var fire_list: Array = track.get("fire", []) if track.get("fire") is Array else []
	for f in fire_list:
		var delta := fposmod(frame_float - float(f), float(total))
		if since_fire < 0.0 or delta < since_fire:
			since_fire = delta

	var kick := (1.0 - since_fire / FIRE_KICK_FRAMES) if (since_fire >= 0.0 and since_fire < FIRE_KICK_FRAMES) else 0.0
	var tap_pulse := (1.0 - since_fire / TAP_RIPPLE_FRAMES) if (gesture == "tap" and since_fire >= 0.0 and since_fire < TAP_RIPPLE_FRAMES) else 0.0

	var stage := "rest"
	if gesture == "tap":
		stage = "fire" if (thumb != null or kick > 0.0) else "rest"
	elif thumb is Vector2:
		stage = "fire" if (thumb as Vector2).length() >= _fire_ring_ratio else "aim"
	elif gesture == "flick" and kick > 0.0:
		stage = "fire"

	var trail: Variant = null
	if gesture == "flick":
		if cur is Array and (cur as Array).size() >= 2:
			var v := Vector2(float(cur[0]), float(cur[1]))
			if v.length() > 0.05:
				trail = {"x": v.x, "y": v.y, "strength": 1.0}
		else:
			for age in range(1, FLICK_TRAIL_FRAMES):
				var pi := posmod(frame - age, total)
				var pv: Variant = thumbs[pi] if pi < thumbs.size() else null
				if pv is Array and (pv as Array).size() >= 2:
					var v := Vector2(float(pv[0]), float(pv[1]))
					if v.length() > 0.2:
						trail = {"x": v.x, "y": v.y, "strength": 1.0 - float(age) / float(FLICK_TRAIL_FRAMES)}
						break

	return {"frame": frame, "thumb": thumb, "stage": stage, "kick": kick, "tap_pulse": tap_pulse, "trail": trail}

# --- Drawing --------------------------------------------------------------------------------------

func _draw() -> void:
	var a := 1.0 if (_closing or _reduced()) else clampf(_enter_t / 0.19, 0.0, 1.0)
	draw_rect(Rect2(Vector2.ZERO, size), Color(WN_BACKDROP.r, WN_BACKDROP.g, WN_BACKDROP.b, WN_BACKDROP.a * a))

func _draw_card() -> void:
	if not _sheet.has_area() or _m.is_empty():
		return
	ci = _card_node
	set_xf(Transform2D.IDENTITY)
	var rad := float(_m.radius)
	var border := float(_m.border)
	var ir := rad - border
	var lip := float(_m.card_lip)
	var bottom_h := float(_m.bottom_h)

	# Outer flat drop shadow (0 4px 0 rgba(18,30,42,0.2); 6px on tablet).
	round_rect(Rect2(_sheet.position + Vector2(0.0, float(_m.card_shadow_y)), _sheet.size), rad, CARD_SHADOW)
	# Ink outline.
	round_rect(_sheet, rad, OPT_INK)
	# Inner card: cool grey-blue 3D lip at bottom, white face above it.
	var inner := _sheet.grow(-border)
	round_rect(inner, ir, CARD_LIP)
	round_rect(Rect2(inner.position, Vector2(inner.size.x, maxf(ir * 2.0, inner.size.y - lip))), ir, WHITE)

	# .wn-band: solid blue field from top inner edge down to bottom_h above bottom edge + 3px light blue trim.
	var still := _reduced()
	var bu := 1.0 if still else clampf((_enter_t - 0.07) / 0.19, 0.0, 1.0)
	if bu > 0.0:
		var be := 1.0 if still else bezier(bu, 0.2, 0.9, 0.25, 1.0)
		var band_h := maxf(ir, inner.size.y - bottom_h)
		var bx_off := 0.0 if still else lerpf(28.0, 0.0, be)
		var band_x := minf(inner.end.x, inner.position.x + bx_off)
		var band_w := maxf(0.0, inner.end.x - band_x)
		if band_w > 1.0:
			var blue := Color(WN_BLUE.r, WN_BLUE.g, WN_BLUE.b, bu)
			var trim := Color(WN_BLUE_TRIM.r, WN_BLUE_TRIM.g, WN_BLUE_TRIM.b, bu)
			_draw_top_rounded_rect(Rect2(band_x, inner.position.y, band_w, band_h), ir, blue, band_x <= inner.position.x + 0.5)
			ci.draw_rect(Rect2(band_x, inner.position.y + band_h, band_w, 3.0), trim)

func _draw_top_rounded_rect(r: Rect2, rad: float, color: Color, round_left: bool) -> void:
	var rr := minf(rad, minf(r.size.x / 2.0, r.size.y))
	var pts := PackedVector2Array()
	if round_left:
		var c_tl := Vector2(r.position.x + rr, r.position.y + rr)
		for i in 9:
			var a := PI + (PI * 0.5) * float(i) / 8.0
			pts.append(c_tl + Vector2(cos(a), sin(a)) * rr)
	else:
		pts.append(r.position)
	var c_tr := Vector2(r.end.x - rr, r.position.y + rr)
	for i in 9:
		var a := PI * 1.5 + (PI * 0.5) * float(i) / 8.0
		pts.append(c_tr + Vector2(cos(a), sin(a)) * rr)
	pts.append(Vector2(r.end.x, r.end.y))
	pts.append(Vector2(r.position.x, r.end.y))
	ci.draw_colored_polygon(pts, color)

func _draw_copy() -> void:
	if _slides.is_empty() or _m.is_empty():
		return
	ci = _copy_node
	set_xf(Transform2D.IDENTITY)
	var vw := _copy_rect.size.x
	var vh := _copy_rect.size.y
	var pad_l := float(_m.pad_l)
	var pad_r := float(_m.pad_r)
	var pad_y := float(_m.copy_pad_y)
	var tsz := float(_m.text_size)
	var lh := tsz * 1.22
	var avail_w := maxf(40.0, vw - pad_l - pad_r)
	var avail_h := maxf(20.0, vh - pad_y * 2.0)

	for i in _slides.size():
		var x_off := (float(i) - _copy_pos) * vw
		if x_off + vw <= -1.0 or x_off >= vw + 1.0:
			continue
		var a := _copy_alpha[i]
		if a <= 0.005:
			continue
		var lines: PackedStringArray = _wrapped_copy[i] if i < _wrapped_copy.size() else PackedStringArray()
		if lines.is_empty():
			continue
		var total_h := lines.size() * lh
		var k := minf(1.0, avail_h / maxf(1.0, total_h))
		var bx := x_off + pad_l
		var by := pad_y + maxf(0.0, (avail_h - total_h * k) / 2.0)
		var col := Color(1.0, 1.0, 1.0, a)
		if k < 1.0:
			var pivot := Vector2(bx, by)
			set_xf(Transform2D(0.0, Vector2.ONE * k, 0.0, pivot * (1.0 - k)))
		var y := by
		for line in lines:
			text(_bold, line, Rect2(bx, y, avail_w + 4.0, lh), tsz, col, LEFT)
			y += lh
		if k < 1.0:
			set_xf(Transform2D.IDENTITY)

func _draw_footer() -> void:
	if _m.is_empty():
		return
	var still := _reduced()
	var fu := 1.0 if still else clampf((_enter_t - 0.365) / 0.17, 0.0, 1.0)
	if fu <= 0.0:
		return
	var fe := 1.0 if still else bezier(fu, 0.2, 0.9, 0.25, 1.0)
	var fy_off := 0.0 if still else lerpf(10.0, 0.0, fe)

	ci = _panel_node
	set_xf(Transform2D(0.0, Vector2(0.0, fy_off)))

	# Blue progress dots (.wn-dots).
	var pip_r := float(_m.pip_sz) / 2.0
	for i in _dot_rects.size():
		var lit := _dot_lit[i]
		var s := lerpf(0.78, 1.15, lit)
		var a := lerpf(0.28, 1.0, lit) * fu
		ci.draw_circle(_dot_rects[i].get_center(), pip_r * s, Color(WN_BLUE.r, WN_BLUE.g, WN_BLUE.b, a), true, -1.0, true)

	# Back button (.wn-back-slot / .wn-back).
	if _back_t > 0.02 and _back_r.has_area():
		var ba := clampf(_back_t / 0.73, 0.0, 1.0) * fu
		var bs := lerpf(0.92, 1.0, _back_t)
		var pressed := _press == "back"
		var b_rad := float(_m.btn_rad)
		var bw := float(_m.btn_bw)
		var drop := 1.0 if pressed else float(_m.back_drop)
		var shade := 1.0 if pressed else float(_m.back_shade)
		var press_y := (float(_m.back_drop) - 1.0) if pressed else 0.0
		var r := _back_r
		r.position.y += press_y
		var c := r.get_center()
		if bs < 0.999:
			set_xf(Transform2D(0.0, Vector2.ONE * bs, 0.0, c * (1.0 - bs) + Vector2(0.0, fy_off)))
		round_rect(Rect2(r.position + Vector2(0.0, drop), r.size), b_rad, Color(OPT_INK, ba))
		round_rect(r, b_rad, Color(OPT_INK, ba))
		var inner := r.grow(-bw)
		var ir := maxf(2.0, b_rad - bw)
		round_rect(inner, ir, Color(BACK_SHADE, ba))
		var face := BACK_PRESSED if pressed else BACK_FACE
		round_rect(Rect2(inner.position, Vector2(inner.size.x, maxf(ir * 2.0, inner.size.y - shade))), ir, Color(face, ba))
		if _back_tex != null:
			var isz := float(_m.back_icon)
			ci.draw_texture_rect(_back_tex, Rect2(c - Vector2(isz, isz) / 2.0, Vector2(isz, isz)), false, Color(1.0, 1.0, 1.0, ba))
		if bs < 0.999:
			set_xf(Transform2D(0.0, Vector2(0.0, fy_off)))

	# Primary green Next / Replay button (.wn-next).
	if _next_r.has_area():
		var last := _index >= _slides.size() - 1
		var pressed := _press == "next"
		var b_rad := float(_m.btn_rad)
		var bw := float(_m.btn_bw)
		var lip := 1.0 if pressed else float(_m.next_lip)
		var edge_h := float(_m.next_edge)
		var press_y := (float(_m.next_lip) - 1.0) if pressed else 0.0
		var r := _next_r
		r.position.y += press_y
		round_rect(Rect2(r.position + Vector2(0.0, lip), r.size), b_rad, Color(GO_LIP, fu))
		round_rect(r, b_rad, Color(GO_BORDER, fu))
		var inner := r.grow(-bw)
		var ir := maxf(2.0, b_rad - bw)
		round_rect(inner, ir, Color(GO_EDGE, fu))
		var face := GO_PRESSED if pressed else GO_FACE
		round_rect(Rect2(inner.position + Vector2(0.0, edge_h), Vector2(inner.size.x, maxf(2.0, inner.size.y - edge_h))), maxf(2.0, ir - 1.0), Color(face, fu))

		var label := str(_labels.get("replay", Words.t("Replay"))) if last else str(_labels.get("next", Words.t("Next")))
		var fsz := float(_m.next_font)
		var sp := fsz * 0.02
		var tw := text_width(_display_font, label, fsz, sp)
		var isz := float(_m.next_icon) if (last and _replay_tex != null) else 0.0
		var igap := float(_m.next_gap) if isz > 0.0 else 0.0
		var content_w := isz + igap + tw
		var max_w := maxf(20.0, inner.size.x - float(_m.next_pad_x) * 2.0)
		var k := minf(1.0, max_w / maxf(1.0, content_w))
		var c := inner.get_center()
		if k < 1.0:
			set_xf(Transform2D(0.0, Vector2.ONE * k, 0.0, c * (1.0 - k) + Vector2(0.0, fy_off)))
		var sx := c.x - content_w / 2.0
		if isz > 0.0 and _replay_tex != null:
			ci.draw_texture_rect(_replay_tex, Rect2(sx, c.y - isz / 2.0, isz, isz), false, Color(1.0, 1.0, 1.0, fu))
		text(_display_font, label, Rect2(sx + isz + igap, c.y - fsz * 0.55, tw + 4.0, fsz * 1.1), fsz, Color(1.0, 1.0, 1.0, fu), LEFT, 0.0, 0.0, INK, sp)
		if k < 1.0:
			set_xf(Transform2D(0.0, Vector2(0.0, fy_off)))

	set_xf(Transform2D.IDENTITY)

func _draw_stage_frame() -> void:
	if _m.is_empty() or _stage_root == null:
		return
	ci = _stage_root
	set_xf(Transform2D.IDENTITY)
	var r := Rect2(Vector2.ZERO, _stage_root.size)
	var frad := float(_m.film_radius)
	var fout := float(_m.film_outline)
	var ff := float(_m.film_frame)
	# Hard downward-angled shadow.
	round_rect(Rect2(Vector2(float(_m.film_sh_x), float(_m.film_sh_y)), r.size), frad, FILM_SHADOW)
	# Outer 2.5px (3px tablet) ink outline around the thick white border.
	round_rect(r.grow(fout), frad + fout, OPT_INK)
	# Thick crisp white border.
	round_rect(r, frad, WHITE)
	# Ink backing inside the frame (shows briefly before texture loads).
	round_rect(r.grow(-ff), maxf(2.0, frad - ff), OPT_INK)

func _draw_stage_mask() -> void:
	if _m.is_empty() or _stage_clip == null:
		return
	ci = _stage_clip
	set_xf(Transform2D.IDENTITY)
	var ir := maxf(2.0, float(_m.film_radius) - float(_m.film_frame))
	round_rect(Rect2(Vector2.ZERO, _stage_clip.size), ir, WHITE)

func _draw_stage_hairline() -> void:
	if _m.is_empty() or _stage_hairline == null:
		return
	# Crisp 1.5px inner hairline separating bright snow footage (slide 3) from the white border.
	var r := Rect2(Vector2.ZERO, _stage_hairline.size).grow(-0.75)
	var ir := maxf(2.0, float(_m.film_radius) - float(_m.film_frame) - 0.75)
	var pts := PackedVector2Array()
	for corner in [
		[Vector2(r.position.x + ir, r.position.y + ir), PI],
		[Vector2(r.end.x - ir, r.position.y + ir), PI * 1.5],
		[Vector2(r.end.x - ir, r.end.y - ir), 0.0],
		[Vector2(r.position.x + ir, r.end.y - ir), PI * 0.5]
	]:
		var center: Vector2 = corner[0]
		var a0: float = corner[1]
		for i in 7:
			var a := a0 + (PI * 0.5) * float(i) / 6.0
			pts.append(center + Vector2(cos(a), sin(a)) * ir)
	pts.append(pts[0])
	_stage_hairline.draw_polyline(pts, FILM_HAIRLINE, 1.5, true)

func _draw_film_track() -> void:
	if _slides.is_empty() or _m.is_empty() or _film_node == null:
		return
	ci = _film_node
	set_xf(Transform2D.IDENTITY)
	var sw := _film_node.size.x
	var sh := _film_node.size.y
	var vtex: Texture2D = _player.get_video_texture() if (_player != null and _frame_drawn) else null
	var stick_ent := _stick_entrance()

	for i in _slides.size():
		var x_off := (float(i) - _film_pos) * sw
		if x_off + sw <= -1.0 or x_off >= sw + 1.0:
			continue
		var dst := Rect2(x_off, 0.0, sw, sh)
		var still_tex: Texture2D = _stills[i] if i < _stills.size() else null
		if still_tex != null:
			_draw_cover_tex(still_tex, dst, 1.0)
		if i == _active_video_slide and _frame_drawn and vtex != null and vtex.get_width() > 0:
			_draw_cover_tex(vtex, dst, _video_fade)
		if stick_ent.y > 0.005:
			_draw_stick(i, dst, stick_ent.x, stick_ent.y)

## Draws `tex` into `dst` matching CSS `object-fit: cover; object-position: 46% 50%`.
func _draw_cover_tex(tex: Texture2D, dst: Rect2, alpha: float) -> void:
	var ts := tex.get_size()
	if ts.x <= 0.0 or ts.y <= 0.0:
		return
	var k := maxf(dst.size.x / ts.x, dst.size.y / ts.y)
	var src_w := dst.size.x / k
	var src_h := dst.size.y / k
	var src := Rect2((ts.x - src_w) * 0.46, (ts.y - src_h) * 0.50, src_w, src_h)
	ci.draw_texture_rect_region(tex, dst, src, Color(1.0, 1.0, 1.0, alpha))

func _draw_stick(slide_index: int, slide_rect: Rect2, ent_scale: float, ent_alpha: float) -> void:
	var spec: Dictionary = _slides[slide_index]
	var gesture := str(spec.get("gesture", "aim"))
	var sample: Dictionary = _samples[slide_index]
	var stage := str(sample.get("stage", "rest"))
	var thumb: Variant = sample.get("thumb")
	var down := thumb != null
	var kick := float(sample.get("kick", 0.0))
	var tap_pulse := float(sample.get("tap_pulse", 0.0))
	var trail: Variant = sample.get("trail")

	var sz := float(_m.stick_size)
	var throw_px := sz * _stick_throw_ratio
	var c := Vector2(slide_rect.end.x - float(_m.stick_r) - sz / 2.0, slide_rect.end.y - float(_m.stick_b) - sz / 2.0)

	if ent_scale != 1.0:
		set_xf(Transform2D(0.0, Vector2.ONE * ent_scale, 0.0, c * (1.0 - ent_scale)))

	# 1. Outer ring (.wn-stick__ring) with 2px ink outline and 3px border.
	var r := sz / 2.0
	var ring_border := STICK_REST_BORDER
	var ring_bg := STICK_REST_BG
	if stage == "aim":
		ring_border = WHITE
		ring_bg = STICK_AIM_BG
	elif stage == "fire":
		ring_border = STICK_FIRE_BORDER
		ring_bg = STICK_FIRE_BG
	if gesture == "tap" and down:
		ring_border = WHITE
		ring_bg = STICK_TAP_BG

	ci.draw_arc(c, r + 1.0, 0.0, TAU, 48, Color(STICK_OUTLINE, STICK_OUTLINE.a * ent_alpha), 2.0, true)
	ci.draw_circle(c, r - 1.5, Color(ring_bg, ring_bg.a * ent_alpha), true, -1.0, true)
	ci.draw_arc(c, r - 1.5, 0.0, TAU, 48, Color(ring_border, ring_border.a * ent_alpha), 3.0, true)

	# Rest-state center cross (20x2, 2x20, fades out over 80ms while aiming/firing).
	var ca := _cross_a[slide_index] * ent_alpha
	if ca > 0.01:
		var cc := Color(STICK_CROSS, STICK_CROSS.a * ca)
		ci.draw_rect(Rect2(c.x - 10.0, c.y - 1.0, 20.0, 2.0), cc)
		ci.draw_rect(Rect2(c.x - 1.0, c.y - 10.0, 2.0, 20.0), cc)

	# 2. Inner fire-ring (.wn-stick__fire-ring: 37.4% + 2px diameter).
	var fr_r := (sz * 0.374 + 2.0) / 2.0
	if stage == "fire":
		ci.draw_arc(c, fr_r - 1.5, 0.0, TAU, 40, Color(WHITE, ent_alpha), 3.0, true)
	elif stage == "aim":
		ci.draw_arc(c, fr_r - 1.25, 0.0, TAU, 40, Color(STICK_FIRE_RING_AIM, STICK_FIRE_RING_AIM.a * ent_alpha), 2.5, true)
	else:
		var dash_col := Color(STICK_FIRE_RING_REST, STICK_FIRE_RING_REST.a * ent_alpha)
		var dashes := 16
		var seg := TAU / float(dashes)
		for di in dashes:
			var a0 := float(di) * seg
			ci.draw_arc(c, fr_r - 1.0, a0, a0 + seg * 0.56, 5, dash_col, 2.0, true)

	# 3. Tap double concentric ripple rings (.wn-stick__ripple & --outer).
	if tap_pulse > 0.0:
		var prog := 1.0 - tap_pulse
		var base_r := sz * 0.24
		var outer_p := maxf(0.0, (prog - 0.14) / 0.86)
		if outer_p > 0.0:
			var oa := (1.0 - outer_p) * 0.85 * ent_alpha
			var os := 0.68 + outer_p * 1.25
			var orad := base_r * os
			ci.draw_arc(c, orad + 1.25 * os, 0.0, TAU, 40, Color(STICK_RIPPLE_OUTLINE, STICK_RIPPLE_OUTLINE.a * oa), 1.5 * os, true)
			ci.draw_arc(c, orad, 0.0, TAU, 40, Color(WHITE, oa), 2.5 * os, true)
		var ia := minf(1.0, tap_pulse * 1.05) * ent_alpha
		var isc := 0.55 + prog * 1.05
		var irad := base_r * isc
		ci.draw_arc(c, irad + 1.75 * isc, 0.0, TAU, 40, Color(STICK_RIPPLE_OUTLINE, STICK_RIPPLE_OUTLINE.a * ia), 1.5 * isc, true)
		ci.draw_arc(c, irad, 0.0, TAU, 40, Color(WHITE, ia), 3.5 * isc, true)

	# 4. Flick white streak (.wn-stick__trail, under the knob).
	if trail is Dictionary:
		var tx := float(trail.x)
		var ty := float(trail.y)
		var strength := float(trail.strength) * ent_alpha
		if strength > 0.005:
			var ang := atan2(ty, tx)
			var reach := 0.55 + minf(1.0, Vector2(tx, ty).length()) * 0.45
			var unit := sz / 200.0
			var ca_s := cos(ang)
			var sa_s := sin(ang)
			for pi in _streak_base.size():
				var p := _streak_base[pi]
				var sx_p := p.x * reach * unit
				var sy_p := p.y * unit
				_streak_pts[pi] = c + Vector2(sx_p * ca_s - sy_p * sa_s, sx_p * sa_s + sy_p * ca_s)
			ci.draw_colored_polygon(_streak_pts, Color(1.0, 1.0, 1.0, strength))

	# 5. Match knob (.wn-stick__knob: 39% diameter, red with 2.5px ink border and white crosshair).
	var raw_x := (thumb as Vector2).x if thumb is Vector2 else 0.0
	var raw_y := (thumb as Vector2).y if thumb is Vector2 else 0.0
	var kick_x := 0.0
	var kick_y := 0.0
	if kick > 0.0:
		var dist := Vector2(raw_x, raw_y).length()
		if dist > 0.1:
			kick_x = -(raw_x / dist) * 0.08 * kick
			kick_y = -(raw_y / dist) * 0.08 * kick
	var knob_scale := 1.0
	if gesture == "tap":
		knob_scale = (1.08 + kick * 0.14) if kick > 0.0 else (0.86 if down else 1.0)
	else:
		knob_scale = (1.08 if stage == "fire" else 1.0) + kick * 0.12

	var kc := c + Vector2(raw_x + kick_x, raw_y + kick_y) * throw_px
	var kr := (sz * 0.39) * 0.5 * knob_scale
	var knob_fill := STICK_KNOB_FIRE if stage == "fire" else STICK_KNOB_REST
	ci.draw_circle(kc, kr, Color(OPT_INK, ent_alpha), true, -1.0, true)
	ci.draw_circle(kc, maxf(1.0, kr - 2.5 * knob_scale), Color(knob_fill, ent_alpha), true, -1.0, true)
	var arm := kr * 0.44
	var cw := 2.5 * knob_scale
	var wc := Color(WHITE, ent_alpha)
	ci.draw_line(kc - Vector2(arm, 0.0), kc + Vector2(arm, 0.0), wc, cw, true)
	ci.draw_line(kc - Vector2(0.0, arm), kc + Vector2(0.0, arm), wc, cw, true)
	ci.draw_circle(kc - Vector2(arm, 0.0), cw * 0.5, wc, true, -1.0, true)
	ci.draw_circle(kc + Vector2(arm, 0.0), cw * 0.5, wc, true, -1.0, true)
	ci.draw_circle(kc - Vector2(0.0, arm), cw * 0.5, wc, true, -1.0, true)
	ci.draw_circle(kc + Vector2(0.0, arm), cw * 0.5, wc, true, -1.0, true)

	# 6. Pointing hand (.wn-stick__hand & .wn-stick__hand-art).
	var ha := _hand_opacity[slide_index] * ent_alpha
	if ha > 0.005 and _hand_tex != null:
		var ht := bezier(_hand_t[slide_index], 0.22, 1.0, 0.36, 1.0)
		var hpress := (0.92 if kick > 0.0 else 0.83) if (down and gesture == "tap") else (0.94 if down else 1.0)
		var h_off := Vector2(lerpf(22.0, 0.0, ht), lerpf(30.0, 0.0, ht))
		var h_rot := deg_to_rad(lerpf(9.0, -6.0, ht))
		var h_scale := lerpf(1.06, hpress, ht)
		var hw := sz * 0.64
		var hh := sz * 0.768
		# Fingertip pivot is at (37.5%, 17.5%) of hand box, matching CSS margin (-24%, -13.4%).
		var pivot := c + Vector2(raw_x, raw_y) * throw_px
		var base := base_xf
		var local_xf := Transform2D(h_rot, Vector2.ONE * h_scale, 0.0, pivot + h_off)
		ci.draw_set_transform_matrix(base * local_xf)
		# hand.svg viewBox is "-2 -2 44 52" (2 units padding around 40x48 so stroke never clips).
		var pad_x := hw * (2.0 / 40.0)
		var pad_y := hh * (2.0 / 48.0)
		var draw_r := Rect2(-0.375 * hw - pad_x, -0.175 * hh - pad_y, hw + pad_x * 2.0, hh + pad_y * 2.0)
		ci.draw_texture_rect(_hand_tex, draw_r, false, Color(1.0, 1.0, 1.0, ha))
		ci.draw_set_transform_matrix(base)

	if ent_scale != 1.0:
		set_xf(Transform2D.IDENTITY)

func _draw_close() -> void:
	if not _close_r.has_area() or _m.is_empty():
		return
	var still := _reduced()
	var cu := 1.0 if still else clampf((_enter_t - 0.39) / 0.15, 0.0, 1.0)
	if cu <= 0.0:
		return
	var s := 1.0 if still else lerpf(0.76, 1.0, bezier(cu, 0.22, 1.24, 0.36, 1.0))

	# One-shot subtle attention pop (wn-close-nudge: 380ms, 1 -> 1.16 -> 0.96 -> 1).
	if not still and _close_nudge_t >= 0.0:
		var p := clampf(_close_nudge_t / 0.38, 0.0, 1.0)
		var ns := 1.0
		if p < 0.42:
			ns = lerpf(1.0, 1.16, bezier(p / 0.42, 0.22, 1.35, 0.36, 1.0))
		elif p < 0.74:
			ns = lerpf(1.16, 0.96, ease_in_out((p - 0.42) / 0.32))
		else:
			ns = lerpf(0.96, 1.0, ease_out((p - 0.74) / 0.26))
		s *= ns

	ci = _close_node
	var c := _close_r.get_center()
	set_xf(Transform2D(0.0, Vector2.ONE * s, 0.0, c * (1.0 - s)))
	_draw_close_x(_close_r, _press == "close", float(_m.close_rad), cu)
	set_xf(Transform2D.IDENTITY)

func _draw_close_x(r: Rect2, pressed: bool, rad: float, alpha: float) -> void:
	var drop := 1.0 if pressed else 3.0
	var at := r
	if pressed:
		at.position.y += 2.0
	round_rect(Rect2(at.position + Vector2(0.0, drop), at.size), rad, Color(X_INK, alpha))
	round_rect(at, rad, Color(X_INK, alpha))
	round_rect(at.grow(-2.0), maxf(2.0, rad - 2.0), Color(X_RED, alpha))
	var c := at.get_center()
	var k := (at.size.x - 4.0) * 0.58 / 24.0
	var d := 6.0 * k
	for pair in [[7.5, X_INK], [4.2, WHITE]]:
		var wpx := float(pair[0]) * k
		var col := Color(pair[1] as Color, alpha)
		ci.draw_line(c + Vector2(-d, -d), c + Vector2(d, d), col, wpx, true)
		ci.draw_line(c + Vector2(d, -d), c + Vector2(-d, d), col, wpx, true)
		ci.draw_circle(c + Vector2(-d, -d), wpx / 2.0, col, true, -1.0, true)
		ci.draw_circle(c + Vector2(d, d), wpx / 2.0, col, true, -1.0, true)
		ci.draw_circle(c + Vector2(d, -d), wpx / 2.0, col, true, -1.0, true)
		ci.draw_circle(c + Vector2(-d, d), wpx / 2.0, col, true, -1.0, true)

# --- Input: Buttons, Swipes, Taps Outside, Keyboard -----------------------------------------------

func _hit_button(p: Vector2) -> String:
	if _close_r.grow(6.0).has_point(p):
		return "close"
	if _back_t > 0.5 and _back_r.has_area() and _back_r.has_point(p):
		return "back"
	if _next_r.has_area() and _next_r.has_point(p):
		return "next"
	for i in _dot_rects.size():
		if _dot_rects[i].grow(4.0).has_point(p):
			return "dot:%d" % i
	return ""

func _inside_dialog(p: Vector2) -> bool:
	if _sheet.has_point(p) or _close_r.grow(6.0).has_point(p):
		return true
	# Transform p into tilted stage coordinates so taps on the overhanging top of the film count as inside.
	var sc := _stage_rect.get_center()
	var local_p := (p - sc).rotated(-deg_to_rad(STAGE_REST_DEG)) + _stage_rect.size / 2.0
	return Rect2(Vector2.ZERO, _stage_rect.size).has_point(local_p)

func _clamp_drag_offset(dx: float, width: float) -> float:
	if width <= 0.0 or _slides.size() <= 1:
		return 0.0
	if _index <= 0 and dx > 0.0:
		return 0.0
	if _index >= _slides.size() - 1 and dx < 0.0:
		return 0.0
	return clampf(dx, -width, width)

func _cancel_drag() -> void:
	var was_locked := _drag_locked
	_drag_active = false
	_drag_pointer = -1
	_drag_locked = false
	_drag_aborted = false
	_drag_offset = 0.0
	if was_locked:
		_snap_visual_to(_index)
	rex_dragged.emit(0.0)

func _gui_input(event: InputEvent) -> void:
	if not visible or _closing:
		return
	var p := Vector2.ZERO
	var kind := ""
	var pid := 0
	if event is InputEventScreenTouch:
		pid = event.index
		p = event.position
		kind = "down" if event.pressed else "up"
	elif event is InputEventScreenDrag:
		pid = event.index
		p = event.position
		kind = "move"
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		pid = -10
		p = event.position
		kind = "down" if event.pressed else "up"
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		pid = -10
		p = event.position
		kind = "move"
	else:
		return

	accept_event()

	if kind == "down":
		if _drag_active:
			return
		var btn := _hit_button(p)
		if btn != "":
			_press = btn
			_panel_node.queue_redraw()
			_close_node.queue_redraw()
			return
		if not _inside_dialog(p):
			_press = "outside"
			return
		if _slides.size() > 1:
			_drag_active = true
			_drag_pointer = pid
			_drag_start = p
			_drag_last_x = p.x
			_drag_last_ms = Time.get_ticks_msec()
			_drag_vel = 0.0
			_drag_locked = false
			_drag_aborted = false
			_drag_offset = 0.0
		return

	if kind == "move":
		if _press != "":
			if _press != "outside":
				var over := _hit_button(p)
				if over != _press:
					_press = ""
					_panel_node.queue_redraw()
					_close_node.queue_redraw()
			return
		if not _drag_active or pid != _drag_pointer or _drag_aborted:
			return
		var dx := p.x - _drag_start.x
		var dy := p.y - _drag_start.y
		if not _drag_locked:
			if absf(dy) > DRAG_LOCK_PX and absf(dy) > absf(dx):
				_drag_aborted = true
				return
			if absf(dx) < DRAG_LOCK_PX:
				return
			_drag_locked = true
			if _choreo_wait >= 0.0 or _settle_wait >= 0.0 or _visual_index != _index:
				_clear_choreography()
				_lit_dot = _index
				_snap_visual_to(_index)
				if visible and not _closing:
					_activate_slide(_index)
		var now_ms := Time.get_ticks_msec()
		var dt_ms := maxf(1.0, float(now_ms - _drag_last_ms))
		_drag_vel = (p.x - _drag_last_x) / dt_ms
		_drag_last_x = p.x
		_drag_last_ms = now_ms
		var w := _stage_rect.size.x if _stage_rect.size.x > 0.0 else maxf(320.0, _sheet.size.x)
		_drag_offset = _clamp_drag_offset(dx, w)
		if not _reduced():
			var ratio := _drag_offset / w
			_film_pos = float(_visual_index) - ratio
			_copy_pos = float(_visual_index) - ratio
			_film_node.queue_redraw()
			_copy_node.queue_redraw()
			rex_dragged.emit(ratio)
		return

	# kind == "up"
	if _drag_active and pid == _drag_pointer:
		var was_locked := _drag_locked
		var offset := _drag_offset
		var vel := _drag_vel
		_drag_active = false
		_drag_pointer = -1
		_drag_locked = false
		_drag_aborted = false
		_drag_offset = 0.0
		if was_locked:
			_last_drag_ended_ms = Time.get_ticks_msec()
			var w := _stage_rect.size.x if _stage_rect.size.x > 0.0 else maxf(320.0, _sheet.size.x)
			var ratio := offset / w
			var flick_left := vel < -SWIPE_FLICK_PX_PER_MS and offset < -12.0
			var flick_right := vel > SWIPE_FLICK_PX_PER_MS and offset > 12.0
			if (ratio <= -SWIPE_COMMIT_RATIO or flick_left) and _index < _slides.size() - 1:
				go_to(_index + 1, true)
			elif (ratio >= SWIPE_COMMIT_RATIO or flick_right) and _index > 0:
				go_to(_index - 1, true)
			else:
				_commit_visual_slide(_index, _reduced())
				rex_dragged.emit(0.0)
				_redraw_all()
		return

	var was := _press
	_press = ""
	_panel_node.queue_redraw()
	_close_node.queue_redraw()
	if was == "outside":
		if not _inside_dialog(p) and Time.get_ticks_msec() - _last_drag_ended_ms > DRAG_OUTSIDE_GUARD_MS:
			tap("outside")
	elif was != "" and _hit_button(p) == was:
		tap(was)

func _input(event: InputEvent) -> void:
	if not visible or _closing:
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.keycode:
		KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			tap("outside")
		KEY_RIGHT:
			get_viewport().set_input_as_handled()
			if _index < _slides.size() - 1:
				_transition_to(_index + 1, "next", true)
		KEY_LEFT:
			get_viewport().set_input_as_handled()
			if _index > 0:
				_transition_to(_index - 1, "back", true)

## Activates a control ("next", "back", "dot:N", "close", "outside", "swipe-left", "swipe-right",
## "slide:N") — used by pointer input and dev arguments.
func tap(what: String) -> void:
	if not visible or _closing:
		return
	if what == "close":
		sound_requested.emit("ui:back")
		close_popup()
	elif what == "outside":
		close_popup()
	elif what == "back":
		if _index > 0:
			_transition_to(_index - 1, "back", true)
	elif what == "next":
		if _index < _slides.size() - 1:
			_transition_to(_index + 1, "next", true)
		elif _slides.size() > 1:
			_transition_to(0, "replay", true)
	elif what.begins_with("dot:"):
		var idx := int(what.substr(4))
		if idx != _index and idx >= 0 and idx < _slides.size():
			_transition_to(idx, "next" if idx > _index else "back", true)
	elif what == "swipe-left":
		if _index < _slides.size() - 1:
			go_to(_index + 1, true)
	elif what == "swipe-right":
		if _index > 0:
			go_to(_index - 1, true)
	elif what.begins_with("slide:"):
		go_to(int(what.substr(6)), false)

func current_index() -> int:
	return _index

func using_video() -> bool:
	return _active_video_slide >= 0 and _frame_drawn
