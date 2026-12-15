#include "native_notifications.h"

#include <godot_cpp/core/class_db.hpp>

#include <TargetConditionals.h>
#import <Foundation/Foundation.h>
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>
__asm__(".linker_option \"-framework\", \"UIKit\"");
__asm__(".linker_option \"-framework\", \"UserNotifications\"");
#endif

#include <cmath>
#include <mutex>
#include <string>

using namespace godot;

static std::mutex notify_mutex;
static std::string notify_status = "prompt";
static std::string notify_mock_request = "granted";
static bool notify_status_busy = false;
static bool notify_request_busy = false;
static int notify_gen = 0;
static bool notify_tap_waiting = false;
static std::string notify_tap_id;
static std::string notify_tap_url;

static void notify_finish_status(const std::string &status, bool from_request) {
	std::lock_guard<std::mutex> lock(notify_mutex);
	notify_status = status;
	if (from_request) {
		notify_request_busy = false;
	} else {
		notify_status_busy = false;
	}
	notify_gen += 1;
}

#if TARGET_OS_IPHONE
static std::string map_auth_status(UNAuthorizationStatus auth) {
	switch (auth) {
		case UNAuthorizationStatusAuthorized:
		case UNAuthorizationStatusProvisional:
			return "granted";
		case UNAuthorizationStatusDenied:
			return "denied";
		case UNAuthorizationStatusNotDetermined:
			return "prompt";
		default:
			if (@available(iOS 14.0, *)) {
				if (auth == UNAuthorizationStatusEphemeral) {
					return "granted";
				}
			}
			return "denied";
	}
}

@interface RumbleNotificationDelegate : NSObject <UNUserNotificationCenterDelegate>
#if __has_feature(objc_arc)
@property (nonatomic, weak) id<UNUserNotificationCenterDelegate> previousDelegate;
#else
@property (nonatomic, assign) id<UNUserNotificationCenterDelegate> previousDelegate;
#endif
@end

@implementation RumbleNotificationDelegate
- (void)userNotificationCenter:(UNUserNotificationCenter *)center
		willPresentNotification:(UNNotification *)notification
		  withCompletionHandler:(void (^)(UNNotificationPresentationOptions options))completionHandler {
	id<UNUserNotificationCenterDelegate> prev = self.previousDelegate;
	if (prev != nil && prev != self && [prev respondsToSelector:@selector(userNotificationCenter:willPresentNotification:withCompletionHandler:)]) {
		[prev userNotificationCenter:center willPresentNotification:notification withCompletionHandler:completionHandler];
		return;
	}
	// Reminders are for when the player is away; stay quiet while the game is already on screen.
	completionHandler((UNNotificationPresentationOptions)0);
}

- (void)userNotificationCenter:(UNUserNotificationCenter *)center
didReceiveNotificationResponse:(UNNotificationResponse *)response
		 withCompletionHandler:(void (^)(void))completionHandler {
	NSDictionary *info = response.notification.request.content.userInfo;
	NSString *nid = [info[@"id"] isKindOfClass:NSString.class] ? (NSString *)info[@"id"] : response.notification.request.identifier;
	NSString *nurl = [info[@"url"] isKindOfClass:NSString.class] ? (NSString *)info[@"url"] : nil;
	{
		std::lock_guard<std::mutex> lock(notify_mutex);
		notify_tap_id = nid ? std::string(nid.UTF8String) : std::string();
		notify_tap_url = nurl ? std::string(nurl.UTF8String) : std::string();
		notify_tap_waiting = !notify_tap_id.empty() || !notify_tap_url.empty();
	}
	id<UNUserNotificationCenterDelegate> prev = self.previousDelegate;
	if (prev != nil && prev != self && [prev respondsToSelector:@selector(userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:)]) {
		[prev userNotificationCenter:center didReceiveNotificationResponse:response withCompletionHandler:completionHandler];
		return;
	}
	completionHandler();
}
@end
#endif

void NativeNotifications::_bind_methods() {
	ClassDB::bind_static_method("NativeNotifications", D_METHOD("available"), &NativeNotifications::available);
	ClassDB::bind_static_method("NativeNotifications", D_METHOD("setup"), &NativeNotifications::setup);
	ClassDB::bind_static_method("NativeNotifications", D_METHOD("refresh_status"), &NativeNotifications::refresh_status);
	ClassDB::bind_static_method("NativeNotifications", D_METHOD("status"), &NativeNotifications::status);
	ClassDB::bind_static_method("NativeNotifications", D_METHOD("is_busy"), &NativeNotifications::is_busy);
	ClassDB::bind_static_method("NativeNotifications", D_METHOD("generation"), &NativeNotifications::generation);
	ClassDB::bind_static_method("NativeNotifications", D_METHOD("request_permission"), &NativeNotifications::request_permission);
	ClassDB::bind_static_method("NativeNotifications", D_METHOD("schedule", "items"), &NativeNotifications::schedule);
	ClassDB::bind_static_method("NativeNotifications", D_METHOD("open_settings"), &NativeNotifications::open_settings);
	ClassDB::bind_static_method("NativeNotifications", D_METHOD("take_tapped"), &NativeNotifications::take_tapped);
	ClassDB::bind_static_method("NativeNotifications", D_METHOD("set_mock_permission", "perm"), &NativeNotifications::set_mock_permission);
}

bool NativeNotifications::available() {
#if TARGET_OS_IPHONE || TARGET_OS_OSX
	return true;
#else
	return false;
#endif
}

void NativeNotifications::setup() {
#if TARGET_OS_IPHONE
	static RumbleNotificationDelegate *delegate = nil;
	if (delegate == nil) {
		delegate = [[RumbleNotificationDelegate alloc] init];
		UNUserNotificationCenter *center = [UNUserNotificationCenter currentNotificationCenter];
		if (center.delegate != nil && center.delegate != delegate) {
			delegate.previousDelegate = center.delegate;
		}
		center.delegate = delegate;
	}
	refresh_status();
#endif
}

void NativeNotifications::refresh_status() {
#if TARGET_OS_IPHONE
	{
		std::lock_guard<std::mutex> lock(notify_mutex);
		notify_status_busy = true;
	}
	[[UNUserNotificationCenter currentNotificationCenter]
		getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *settings) {
			notify_finish_status(map_auth_status(settings.authorizationStatus), false);
		}];
#else
	std::lock_guard<std::mutex> lock(notify_mutex);
	notify_status_busy = false;
	notify_gen += 1;
#endif
}

String NativeNotifications::status() {
	std::lock_guard<std::mutex> lock(notify_mutex);
	return String::utf8(notify_status.c_str());
}

bool NativeNotifications::is_busy() {
	std::lock_guard<std::mutex> lock(notify_mutex);
	return notify_status_busy || notify_request_busy;
}

int NativeNotifications::generation() {
	std::lock_guard<std::mutex> lock(notify_mutex);
	return notify_gen;
}

void NativeNotifications::request_permission() {
#if TARGET_OS_IPHONE
	{
		std::lock_guard<std::mutex> lock(notify_mutex);
		notify_request_busy = true;
	}
	UNAuthorizationOptions opts = UNAuthorizationOptionAlert | UNAuthorizationOptionSound | UNAuthorizationOptionBadge;
	[[UNUserNotificationCenter currentNotificationCenter]
		requestAuthorizationWithOptions:opts
					  completionHandler:^(BOOL granted, NSError *error) {
						  (void)error;
						  [[UNUserNotificationCenter currentNotificationCenter]
							  getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *settings) {
								  notify_finish_status(settings ? map_auth_status(settings.authorizationStatus) : (granted ? "granted" : "denied"), true);
							  }];
					  }];
#else
	std::lock_guard<std::mutex> lock(notify_mutex);
	if (notify_status == "prompt") {
		notify_status = notify_mock_request;
	}
	notify_request_busy = false;
	notify_gen += 1;
#endif
}

int NativeNotifications::schedule(const Array &items) {
	int scheduled = 0;
	const double now_sec = [NSDate timeIntervalSinceReferenceDate] + NSTimeIntervalSince1970;
#if TARGET_OS_IPHONE
	@autoreleasepool {
		UNUserNotificationCenter *center = [UNUserNotificationCenter currentNotificationCenter];
		[center removeAllPendingNotificationRequests];
		[center removeAllDeliveredNotifications];
		for (int64_t i = 0; i < items.size(); i++) {
			Variant v = items[i];
			if (v.get_type() != Variant::DICTIONARY) {
				continue;
			}
			Dictionary d = v;
			String id = d.get("id", String());
			String title = d.get("title", String());
			String body = d.get("body", String());
			String url = d.get("url", String());
			double at_ms = double(d.get("at", 0.0));
			if (id.is_empty() || !std::isfinite(at_ms)) {
				continue;
			}
			double delay = (at_ms / 1000.0) - now_sec;
			if (delay <= 1.0) {
				continue;
			}
			NSString *ns_id = [NSString stringWithUTF8String:id.utf8().get_data()];
			NSString *ns_title = [NSString stringWithUTF8String:title.utf8().get_data()];
			NSString *ns_body = [NSString stringWithUTF8String:body.utf8().get_data()];
			if (ns_id == nil || ns_title == nil || ns_body == nil) {
				continue;
			}
			UNMutableNotificationContent *content = [[UNMutableNotificationContent alloc] init];
			content.title = ns_title;
			content.body = ns_body;
			content.sound = [UNNotificationSound defaultSound];
			if (!url.is_empty()) {
				NSString *ns_url = [NSString stringWithUTF8String:url.utf8().get_data()];
				content.userInfo = ns_url ? @{ @"id" : ns_id, @"url" : ns_url } : @{ @"id" : ns_id };
			} else {
				content.userInfo = @{ @"id" : ns_id };
			}
			UNTimeIntervalNotificationTrigger *trigger = [UNTimeIntervalNotificationTrigger triggerWithTimeInterval:delay repeats:NO];
			UNNotificationRequest *request = [UNNotificationRequest requestWithIdentifier:ns_id content:content trigger:trigger];
			[center addNotificationRequest:request withCompletionHandler:nil];
#if !__has_feature(objc_arc)
			[content release];
#endif
			scheduled += 1;
		}
	}
#else
	// Mac stub: no OS notifications scheduled; count valid future items so the caller logs the exact plan.
	for (int64_t i = 0; i < items.size(); i++) {
		Variant v = items[i];
		if (v.get_type() != Variant::DICTIONARY) {
			continue;
		}
		Dictionary d = v;
		String id = d.get("id", String());
		double at_ms = double(d.get("at", 0.0));
		if (id.is_empty() || !std::isfinite(at_ms)) {
			continue;
		}
		if ((at_ms / 1000.0) - now_sec > 1.0) {
			scheduled += 1;
		}
	}
#endif
	return scheduled;
}

bool NativeNotifications::open_settings() {
#if TARGET_OS_IPHONE
	dispatch_async(dispatch_get_main_queue(), ^{
		NSString *url_str = UIApplicationOpenSettingsURLString;
		if (@available(iOS 16.0, *)) {
			url_str = UIApplicationOpenNotificationSettingsURLString;
		}
		NSURL *url = [NSURL URLWithString:url_str];
		if (url != nil) {
			[[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
		}
	});
	return true;
#else
	return false;
#endif
}

Dictionary NativeNotifications::take_tapped() {
	Dictionary out;
	std::lock_guard<std::mutex> lock(notify_mutex);
	if (!notify_tap_waiting) {
		return out;
	}
	out["id"] = String::utf8(notify_tap_id.c_str());
	out["url"] = String::utf8(notify_tap_url.c_str());
	notify_tap_id.clear();
	notify_tap_url.clear();
	notify_tap_waiting = false;
	return out;
}

void NativeNotifications::set_mock_permission(const String &perm) {
#if TARGET_OS_IPHONE
	(void)perm;
#else
	std::lock_guard<std::mutex> lock(notify_mutex);
	if (perm == "granted") {
		notify_status = "granted";
		notify_mock_request = "granted";
	} else if (perm == "denied") {
		notify_status = "denied";
		notify_mock_request = "denied";
	} else if (perm == "prompt-deny") {
		notify_status = "prompt";
		notify_mock_request = "denied";
	} else {
		notify_status = "prompt";
		notify_mock_request = "granted";
	}
	notify_gen += 1;
#endif
}
