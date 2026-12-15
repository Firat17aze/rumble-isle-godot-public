// NativePhoto: one photo from the phone's library (the system's own picker: it needs no permission), and
// any photo made small enough to send (HEIC too, turned upright). "Report a bug" (bug_report_screen.gd).
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>

namespace godot {

class NativePhoto : public RefCounted {
	GDCLASS(NativePhoto, RefCounted)

protected:
	static void _bind_methods();

public:
	// Opens the picker; false where there is none (a Mac: the caller asks for a file).
	static bool pick();
	// 0 nothing yet, 1 a photo waits in take(), 2 closed without one, 3 it couldn't be read.
	static int state();
	static PackedByteArray take();
	// The photo as a JPEG whose longest side is at most `side`; empty when it can't be read.
	static PackedByteArray shrink(const PackedByteArray &photo, int side, float quality);
};

} // namespace godot
