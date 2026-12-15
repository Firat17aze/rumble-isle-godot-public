// NativeHaptics: the phone's tap feedback (what @capacitor/haptics' impact does in the live game).
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>

namespace godot {

class NativeHaptics : public RefCounted {
	GDCLASS(NativeHaptics, RefCounted)

protected:
	static void _bind_methods();

public:
	// 1 light, 2 medium, 3 heavy; false where there is nothing to feel (a Mac).
	static bool impact(int style);
};

} // namespace godot
