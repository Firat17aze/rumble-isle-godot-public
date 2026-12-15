// NativeText: characters the game's own fonts don't have (emoji, ticks, other scripts), drawn by the
// system's text engine (CoreText) into a small picture. Godot's own way, the system fallback font, reads the
// whole font file into memory: 180 MB for one emoji.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>

namespace godot {

class NativeText : public RefCounted {
	GDCLASS(NativeText, RefCounted)

protected:
	static void _bind_methods();

public:
	// {image, advance, ascent} in px at `px` type size: the picture's left edge is 2 px left of the pen, its
	// top `ascent` px above the baseline. {} when there is nothing to draw.
	static Dictionary render(const String &text, int px, const Color &color, bool bold);
};

} // namespace godot
