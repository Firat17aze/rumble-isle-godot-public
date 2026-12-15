# An elimination effect playing over and over on one character, in a see-through picture of its own: a
# shop card's, a bundle card's third act, the Inventory's Effects tab, the big previews. The live code
# plays and frames it (tools/sim/fxStage.ts), FxScene draws it. Every piece writes display colours
# itself (display_blend.gdshaderinc FX_STAGE), so this picture is shown as it is (fx_stage.gdshader).
class_name FxStage
extends SubViewport

## The shop cards' light (shopTurntables lit) and the character stage's (characterStage, no scenery):
## exposure, hemisphere 0xffffff / 0x6b5aa8, directional lights [colour, strength, from].
const CARD_LIGHT := {"exposure": 1.08, "hemi": 1.6, "suns": [["fff4e6", 2.4, Vector3(4, 6, 5)], ["a6e4ff", 1.8, Vector3(-5, 3, -3)]]}
const STAGE_LIGHT := {"exposure": 1.12, "hemi": 1.55, "suns": [["fff4e6", 2.3, Vector3(5, 7, 4)], ["bfd8ff", 0.7, Vector3(3, 2, -5)], ["a6e4ff", 2.2, Vector3(-6, 4, -1)]]}

var sim: SimBridge
## Its slot in the JS (the shop cards' slots are their rigs' too; the big previews use their own).
var slot := 0
## What plays: "<kind>:<effect>:<character>", "" nothing.
var key := ""
var _fx: FxScene
var _camera: Camera3D
## Frames drawn since it was given something.
var frames := 0
## Stepped and drawn (a bundle card's only in its act).
var playing := true:
	set(v):
		playing = v
		render_target_update_mode = SubViewport.UPDATE_ALWAYS if v and key != "" else SubViewport.UPDATE_DISABLED

func _ready() -> void:
	own_world_3d = true
	transparent_bg = true
	use_hdr_2d = true
	msaa_3d = Viewport.MSAA_4X
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.BLACK
	env.ambient_light_energy = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	we.environment = env
	we.compositor = NeutralTonemap.own_pass()
	add_child(we)
	_camera = Camera3D.new()
	_camera.near = 0.1
	_camera.far = 100.0
	add_child(_camera)
	_camera.current = true

## `kind`: "card", "bundle" or "preview" (fxStage.ts); `more`: {view, order, silent}.
func show_effect(kind: String, effect: String, character: String, more := {}) -> void:
	var t0 := Time.get_ticks_usec()
	_show_effect_timed(kind, effect, character, more)
	FrameCost.since("fx stage: show", t0)

func _show_effect_timed(kind: String, effect: String, character: String, more := {}) -> void:
	var k := "%s:%s:%s" % [kind, effect, character]
	if k == key:
		return
	clear()
	_fx = FxScene.new()
	_fx.library = CharacterLibrary.new(sim)
	_fx.library.get_entry(character)
	var light: Dictionary = STAGE_LIGHT if kind == "preview" else CARD_LIGHT
	var from := PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP])
	var lit := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
	for i in light.suns.size():
		from[i] = light.suns[i][2]
		lit[i] = IslandView._linear3(light.suns[i][0]) * float(light.suns[i][1])
	_fx.stage = {"exposure": light.exposure, "hemi": light.hemi, "from": from, "light": lit}
	add_child(_fx)
	if sim.fx_stage_show(slot, kind, effect, character, more) == "":
		_fx.queue_free()
		_fx = null
		return
	key = k
	playing = playing

func clear() -> void:
	if _fx != null:
		_fx.queue_free()
		_fx = null
	if key != "" and sim != null:
		sim.fx_stage_show(slot, "", "", "")
	key = ""
	frames = 0
	playing = playing

func _process(delta: float) -> void:
	if _fx == null or not playing or size.y <= 0:
		return
	var out := sim.fx_stage_frame(slot, delta, float(size.x) / float(size.y))
	if out.size() < 14:
		return
	_camera.transform = FxScene._xf(out, 0)
	_camera.fov = out[12]
	_fx.add_descriptors(sim.fx_stage_descriptors(slot))
	_fx.apply(out.slice(13))
	frames += 1

func _exit_tree() -> void:
	if key != "" and sim != null:
		sim.fx_stage_show(slot, "", "", "")
