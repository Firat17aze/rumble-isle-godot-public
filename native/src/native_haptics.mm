#include "native_haptics.h"

#include <godot_cpp/core/class_db.hpp>

#include <TargetConditionals.h>
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
__asm__(".linker_option \"-framework\", \"UIKit\"");
#endif

using namespace godot;

void NativeHaptics::_bind_methods() {
	ClassDB::bind_static_method("NativeHaptics", D_METHOD("impact", "style"), &NativeHaptics::impact);
}

bool NativeHaptics::impact(int style) {
#if TARGET_OS_IPHONE
	if (style < 1 || style > 3) {
		return false;
	}
	dispatch_async(dispatch_get_main_queue(), ^{
		// (One of each kept, and woken again after each use: a new one's first tap comes late.)
		static UIImpactFeedbackGenerator *generators[3] = { nil, nil, nil };
		static const UIImpactFeedbackStyle styles[3] = { UIImpactFeedbackStyleLight, UIImpactFeedbackStyleMedium, UIImpactFeedbackStyleHeavy };
		UIImpactFeedbackGenerator *__strong &generator = generators[style - 1];
		if (generator == nil) {
			generator = [[UIImpactFeedbackGenerator alloc] initWithStyle:styles[style - 1]];
		}
		[generator impactOccurred];
		[generator prepare];
	});
	return true;
#else
	return false;
#endif
}
