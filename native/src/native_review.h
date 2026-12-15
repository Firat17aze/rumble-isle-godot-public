// NativeReview: iOS's in-app App Store rating card (StoreKit SKStoreReviewController), mirroring live
// platform/storeReview.ts. Harmless no-op on macOS.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>

namespace godot {

class NativeReview : public RefCounted {
	GDCLASS(NativeReview, RefCounted)

protected:
	static void _bind_methods();

public:
	// Asks iOS to show the rating card (iOS decides whether it actually appears); false on macOS.
	static bool request();
};

} // namespace godot
