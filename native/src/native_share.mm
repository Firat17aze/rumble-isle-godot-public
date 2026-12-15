#include "native_share.h"

#include <godot_cpp/core/class_db.hpp>

#include <TargetConditionals.h>
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
__asm__(".linker_option \"-framework\", \"UIKit\"");
#endif

using namespace godot;

void NativeShare::_bind_methods() {
	ClassDB::bind_static_method("NativeShare", D_METHOD("share", "words", "url"), &NativeShare::share);
}

bool NativeShare::share(const String &words, const String &url) {
#if TARGET_OS_IPHONE
	UIWindow *window = nil;
	if (@available(iOS 13.0, *)) {
		for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
			if (![scene isKindOfClass:UIWindowScene.class]) {
				continue;
			}
			for (UIWindow *each in ((UIWindowScene *)scene).windows) {
				if (window == nil || each.isKeyWindow) {
					window = each;
				}
			}
		}
	}
	UIViewController *from = window.rootViewController;
	while (from.presentedViewController != nil) {
		from = from.presentedViewController;
	}
	NSURL *link = [NSURL URLWithString:[NSString stringWithUTF8String:url.utf8().get_data()]];
	if (from == nil || link == nil) {
		return false;
	}
	NSString *text = [NSString stringWithUTF8String:words.utf8().get_data()];
	UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[ text, link ] applicationActivities:nil];
	// (An iPad shows it as a popover, and refuses without a place to point at.)
	sheet.popoverPresentationController.sourceView = from.view;
	sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(from.view.bounds), CGRectGetMidY(from.view.bounds), 1.0, 1.0);
	sheet.popoverPresentationController.permittedArrowDirections = 0;
	[from presentViewController:sheet animated:YES completion:nil];
#if !__has_feature(objc_arc)
	[sheet release];
#endif
	return true;
#else
	return false;
#endif
}
