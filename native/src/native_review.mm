#include "native_review.h"

#include <godot_cpp/core/class_db.hpp>

#include <TargetConditionals.h>
#if TARGET_OS_IPHONE
#import <StoreKit/StoreKit.h>
#import <UIKit/UIKit.h>
__asm__(".linker_option \"-framework\", \"StoreKit\"");
__asm__(".linker_option \"-framework\", \"UIKit\"");
#endif

using namespace godot;

void NativeReview::_bind_methods() {
	ClassDB::bind_static_method("NativeReview", D_METHOD("request"), &NativeReview::request);
}

bool NativeReview::request() {
#if TARGET_OS_IPHONE
	dispatch_async(dispatch_get_main_queue(), ^{
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
		if (@available(iOS 14.0, *)) {
			UIWindowScene *active = nil;
			for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
				if (![scene isKindOfClass:UIWindowScene.class]) {
					continue;
				}
				UIWindowScene *ws = (UIWindowScene *)scene;
				if (ws.activationState == UISceneActivationStateForegroundActive) {
					active = ws;
					break;
				}
				if (active == nil) {
					active = ws;
				}
			}
			if (active != nil) {
				[SKStoreReviewController requestReviewInScene:active];
			}
		} else {
			[SKStoreReviewController requestReview];
		}
#pragma clang diagnostic pop
	});
	return true;
#else
	return false;
#endif
}
