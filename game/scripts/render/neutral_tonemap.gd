# three.js NeutralToneMapping (Khronos PBR Neutral) with exposure, as a 3D colour-correction LUT
# for Godot's tonemap pass (Godot has no Neutral tonemapper). Godot runs LINEAR tonemapping with
# exposure 1 / RANGE, so scene values up to RANGE reach the LUT; the LUT is indexed by the sRGB
# encoding of that value and returns sRGB.
class_name NeutralTonemap
extends RefCounted

const SIZE := 48
const RANGE := 4.0

static func neutral(c: Vector3, exposure: float) -> Vector3:
	c *= exposure
	var x := minf(c.x, minf(c.y, c.z))
	var offset := x - 6.25 * x * x if x < 0.08 else 0.04
	c -= Vector3(offset, offset, offset)
	var peak := maxf(c.x, maxf(c.y, c.z))
	var start := 0.8 - 0.04
	if peak < start:
		return c
	var d := 1.0 - start
	var new_peak := 1.0 - d * d / (peak + d - start)
	c *= new_peak / peak
	var g := 1.0 - 1.0 / (0.15 * (peak - new_peak) + 1.0)
	return c.lerp(Vector3(new_peak, new_peak, new_peak), g)

## three.js ACESFilmicToneMapping (the character stage without scenery: the Inventory's preview).
static func aces(c: Vector3, exposure: float) -> Vector3:
	c *= exposure / 0.6
	# ACESInputMat (three's GLSL mat3 is column-major: these are its rows).
	c = Vector3(0.59719 * c.x + 0.35458 * c.y + 0.04823 * c.z,
		0.07600 * c.x + 0.90834 * c.y + 0.01566 * c.z,
		0.02840 * c.x + 0.13383 * c.y + 0.83777 * c.z)
	c = Vector3(_rrt_odt(c.x), _rrt_odt(c.y), _rrt_odt(c.z))
	c = Vector3(1.60475 * c.x - 0.53108 * c.y - 0.07367 * c.z,
		-0.10208 * c.x + 1.10813 * c.y - 0.00605 * c.z,
		-0.00327 * c.x - 0.07276 * c.y + 1.07602 * c.z)
	return c.clamp(Vector3.ZERO, Vector3.ONE)

static func _rrt_odt(v: float) -> float:
	return (v * (v + 0.0245786) - 0.000090537) / (v * (0.983729 * v + 0.4329510) + 0.238081)

static func srgb_to_linear(v: float) -> float:
	return v / 12.92 if v <= 0.04045 else pow((v + 0.055) / 1.055, 2.4)

static func linear_to_srgb(v: float) -> float:
	v = clampf(v, 0.0, 1.0)
	return v * 12.92 if v <= 0.0031308 else 1.055 * pow(v, 1.0 / 2.4) - 0.055

static var _luts := {}

## LUTs worked out ahead (game/tests/bake_luts.gd, run by tools/bake-looks.sh): working one out here is SIZE^3 = 110k
## colours in GDScript, ~0.2 s on a Mac and more on a phone, each time a lobby, match, shop or preview opened.
const BAKED := "res://baked/luts/"
## Every LUT the game uses (the screens' own calls): baked ahead.
const USED := [[1.15, "neutral"], [1.08, "aces"], [1.12, "aces"]]

static func baked_path(exposure: float, curve: String) -> String:
	return BAKED + "%s_%.3f.bin" % [curve, exposure]

static func make_lut(exposure: float, curve := "neutral") -> ImageTexture3D:
	var key := "%s:%.3f" % [curve, exposure]
	if _luts.has(key):
		return _luts[key]
	var images := _baked_images(exposure, curve)
	if images.is_empty():
		images = make_images(exposure, curve)
	var tex := ImageTexture3D.new()
	tex.create(Image.FORMAT_RGBA8, SIZE, SIZE, SIZE, false, images)
	_luts[key] = tex   # (small and shared: every screen with this look uses the one)
	return tex

static func _baked_images(exposure: float, curve: String) -> Array[Image]:
	var out: Array[Image] = []
	var f := FileAccess.open(baked_path(exposure, curve), FileAccess.READ)
	if f == null:
		return out
	var raw := f.get_buffer(f.get_length()).decompress(SIZE * SIZE * SIZE * 4, FileAccess.COMPRESSION_DEFLATE)
	if raw.size() != SIZE * SIZE * SIZE * 4:
		return out
	var slice := SIZE * SIZE * 4
	for b in SIZE:
		out.append(Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, raw.slice(b * slice, (b + 1) * slice)))
	return out

## The LUT's slices, worked out (bake_luts.gd writes them; make_lut's fallback).
static func make_images(exposure: float, curve := "neutral") -> Array[Image]:
	var images: Array[Image] = []
	for b in SIZE:
		var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
		for g in SIZE:
			for r in SIZE:
				# Godot samples the LUT with the raw colour as the coordinate (no half-texel inset), so
				# texel i sits at (i + 0.5) / SIZE.
				var lin := Vector3(srgb_to_linear((r + 0.5) / SIZE), srgb_to_linear((g + 0.5) / SIZE), srgb_to_linear((b + 0.5) / SIZE)) * RANGE
				var out := aces(lin, exposure) if curve == "aces" else neutral(lin, exposure)
				img.set_pixel(r, g, Color(linear_to_srgb(out.x), linear_to_srgb(out.y), linear_to_srgb(out.z)))
		images.append(img)
	return images

## Dev: a LUT that returns its own coordinate, or a constant, to probe Godot's LUT encoding.
static func make_test_lut(mode: String) -> ImageTexture3D:
	var images: Array[Image] = []
	for b in SIZE:
		var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
		for g in SIZE:
			for r in SIZE:
				var v := r / float(SIZE - 1)
				img.set_pixel(r, g, Color(v, v, v) if mode == "identity" else Color(0.5, 0.5, 0.5))
		images.append(img)
	var tex := ImageTexture3D.new()
	tex.create(Image.FORMAT_RGBA8, SIZE, SIZE, SIZE, false, images)
	return tex

static var _old_binding := -1
## Metal's old way of binding (no argument buffers): an A12 or older, or iOS 15 (metal_device_properties.cpp
## argument_buffers_supported). Godot 4.7.2 gets two things wrong there, seen on the iPhone 15 with shaders baked for it:
## this LUT in the scene's own pass (own_pass below) and lit see-through things (the lobby's shadow catcher turns black).
static func old_binding() -> bool:
	if _old_binding < 0:
		_old_binding = 1 if "--old-binding" in DevArgs.list() else 0
		if OS.get_name() == "iOS":
			var chip := RegEx.create_from_string("Apple A(\\d+)").search(RenderingServer.get_video_adapter_name())
			if (chip and int(chip.get_string(1)) <= 12) or int(OS.get_version().get_slice(".", 0)) < 16:
				_old_binding = 1
	return _old_binding == 1

static var _whole_pass: Compositor
## EVERY 3D view of the game wears this: `world.compositor = NeutralTonemap.own_pass()` (or its camera's). An effect
## with nothing in it, after the see-through things, so tone mapping always gets a pass of its own. Two reasons:
## - One way of drawing for all. A picture drawn at exactly its own size is otherwise tone mapped inside the scene's
##   pass, the screen's scaled one never is, and as soon as the game has had one of each (the results' hero, the shop)
##   Godot builds every pipeline for both: 112 more at the next drop, a 0.43 s stop instead of 0.2 (iPhone 15).
## - With old_binding the LUT is read there without blending between its 48 steps (185 colours of grass, not 2,588).
static func own_pass() -> Compositor:
	if _whole_pass == null:
		var nothing := CompositorEffect.new()
		nothing.effect_callback_type = CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
		_whole_pass = Compositor.new()
		_whole_pass.compositor_effects = [nothing]
	return _whole_pass

static func apply(env: Environment, exposure: float, curve := "neutral") -> void:
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 1.0 / RANGE
	env.adjustment_enabled = true
	env.adjustment_color_correction = make_lut(exposure, curve)
