// NativeNotifications: local notifications on iOS (UNUserNotificationCenter, no push or entitlement)
// and a harmless logging-friendly stub on macOS. Mirrors live platform/notifications.ts.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>

namespace godot {

class NativeNotifications : public RefCounted {
	GDCLASS(NativeNotifications, RefCounted)

protected:
	static void _bind_methods();

public:
	// True on iOS and macOS (so the Settings row shows as live shows it on iOS).
	static bool available();
	// Installs the iOS tap delegate once and starts the first permission status check.
	static void setup();
	// Re-reads UNAuthorizationStatus asynchronously on iOS (bumps generation when done).
	static void refresh_status();
	// Cached permission: "prompt", "granted" or "denied".
	static String status();
	// True while an iOS status check or permission prompt is in flight.
	static bool is_busy();
	// Monotonic counter bumped whenever status() or request_permission() finishes.
	static int generation();
	// Asks iOS's "Allow notifications?" prompt if not yet determined (bumps generation when done).
	static void request_permission();
	// Replaces all pending and delivered local notifications with `items` ([{id, at, title, body, url?}]).
	// Returns how many future notifications were scheduled.
	static int schedule(const Array &items);
	// Opens the app's Notifications page in iOS Settings (false on macOS).
	static bool open_settings();
	// Returns and clears the notification the player tapped ({id, url}), or {} if none.
	static Dictionary take_tapped();
	// Mac-only dev helper (no-op on iOS): "prompt", "granted", "denied" or "prompt-deny".
	static void set_mock_permission(const String &perm);
};

} // namespace godot
