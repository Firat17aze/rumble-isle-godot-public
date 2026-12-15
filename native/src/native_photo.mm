#include "native_photo.h"

#include <godot_cpp/core/class_db.hpp>

#include <TargetConditionals.h>
#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#if TARGET_OS_IPHONE
#import <PhotosUI/PhotosUI.h>
#import <UIKit/UIKit.h>
__asm__(".linker_option \"-framework\", \"UIKit\"");
__asm__(".linker_option \"-framework\", \"PhotosUI\"");
#endif
__asm__(".linker_option \"-framework\", \"ImageIO\"");
__asm__(".linker_option \"-framework\", \"CoreGraphics\"");
__asm__(".linker_option \"-framework\", \"Foundation\"");

#include <cstring>
#include <mutex>

using namespace godot;

// The picker answers on its own threads.
static std::mutex photo_mutex;
static int photo_state = 0;
static CFDataRef photo_data = nullptr;

static void photo_set(int state, NSData *data) {
	std::lock_guard<std::mutex> lock(photo_mutex);
	if (photo_data) {
		CFRelease(photo_data);
		photo_data = nullptr;
	}
	if (data) {
		photo_data = CFDataCreateCopy(nullptr, (__bridge CFDataRef)data);
	}
	photo_state = state;
}

static PackedByteArray to_bytes(CFDataRef data) {
	PackedByteArray out;
	if (data && CFDataGetLength(data) > 0) {
		out.resize(CFDataGetLength(data));
		std::memcpy(out.ptrw(), CFDataGetBytePtr(data), CFDataGetLength(data));
	}
	return out;
}

#if TARGET_OS_IPHONE
API_AVAILABLE(ios(14.0))
@interface RumblePhotoPick : NSObject <PHPickerViewControllerDelegate, UIAdaptivePresentationControllerDelegate>
@end

@implementation RumblePhotoPick
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
	[picker dismissViewControllerAnimated:YES completion:nil];
	NSItemProvider *provider = results.firstObject.itemProvider;
	if (provider == nil) {
		photo_set(2, nil);
		return;
	}
	[provider loadDataRepresentationForTypeIdentifier:@"public.image"
									completionHandler:^(NSData *data, NSError *error) {
										photo_set(data.length > 0 ? 1 : 3, data);
									}];
}
// (Swiped away instead of Cancel.)
- (void)presentationControllerDidDismiss:(UIPresentationController *)controller {
	photo_set(2, nil);
}
@end
#endif

void NativePhoto::_bind_methods() {
	ClassDB::bind_static_method("NativePhoto", D_METHOD("pick"), &NativePhoto::pick);
	ClassDB::bind_static_method("NativePhoto", D_METHOD("state"), &NativePhoto::state);
	ClassDB::bind_static_method("NativePhoto", D_METHOD("take"), &NativePhoto::take);
	ClassDB::bind_static_method("NativePhoto", D_METHOD("shrink", "photo", "side", "quality"), &NativePhoto::shrink);
}

bool NativePhoto::pick() {
#if TARGET_OS_IPHONE
	if (@available(iOS 14.0, *)) {
		UIWindow *window = nil;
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
		UIViewController *from = window.rootViewController;
		while (from.presentedViewController != nil) {
			from = from.presentedViewController;
		}
		if (from == nil) {
			return false;
		}
		// (Kept for good: the picker doesn't hold on to it.)
		static RumblePhotoPick *pick = [[RumblePhotoPick alloc] init];
		PHPickerConfiguration *config = [[PHPickerConfiguration alloc] init];
		config.filter = [PHPickerFilter imagesFilter];
		config.selectionLimit = 1;
		PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
		picker.delegate = pick;
		picker.presentationController.delegate = pick;
		photo_set(0, nil);
		[from presentViewController:picker animated:YES completion:nil];
#if !__has_feature(objc_arc)
		[config release];
		[picker release];
#endif
		return true;
	}
#endif
	return false;
}

int NativePhoto::state() {
	std::lock_guard<std::mutex> lock(photo_mutex);
	return photo_state;
}

PackedByteArray NativePhoto::take() {
	std::lock_guard<std::mutex> lock(photo_mutex);
	PackedByteArray out = to_bytes(photo_data);
	if (photo_data) {
		CFRelease(photo_data);
		photo_data = nullptr;
	}
	photo_state = 0;
	return out;
}

PackedByteArray NativePhoto::shrink(const PackedByteArray &photo, int side, float quality) {
	PackedByteArray out;
	if (photo.is_empty()) {
		return out;
	}
	@autoreleasepool {
		CFDataRef data = CFDataCreate(nullptr, photo.ptr(), photo.size());
		CGImageSourceRef source = CGImageSourceCreateWithData(data, nullptr);
		// (A thumbnail is read at its own size: a 48-megapixel photo is never unpacked whole.)
		NSDictionary *how = @{
			(__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways : @YES,
			(__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform : @YES,
			(__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize : @(side),
		};
		CGImageRef image = source ? CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)how) : nullptr;
		if (image) {
			CFMutableDataRef jpeg = CFDataCreateMutable(nullptr, 0);
			CGImageDestinationRef to = CGImageDestinationCreateWithData(jpeg, CFSTR("public.jpeg"), 1, nullptr);
			if (to) {
				NSDictionary *look = @{(__bridge NSString *)kCGImageDestinationLossyCompressionQuality : @(quality)};
				CGImageDestinationAddImage(to, image, (__bridge CFDictionaryRef)look);
				if (CGImageDestinationFinalize(to)) {
					out = to_bytes(jpeg);
				}
				CFRelease(to);
			}
			CFRelease(jpeg);
			CGImageRelease(image);
		}
		if (source) {
			CFRelease(source);
		}
		CFRelease(data);
	}
	return out;
}
