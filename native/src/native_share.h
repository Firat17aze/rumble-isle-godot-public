// NativeShare: the phone's own share sheet for a link (what navigator.share opens in the live game).
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/string.hpp>

namespace godot {

class NativeShare : public RefCounted {
	GDCLASS(NativeShare, RefCounted)

protected:
	static void _bind_methods();

public:
	// Opens the sheet with the words and the link; false where there is none (the caller copies the link).
	static bool share(const String &words, const String &url);
};

} // namespace godot
