// DeviceInfo's questions for iOS itself: how hot the phone is, whether it saves battery, its languages.
#include "device_info.h"

#import <Foundation/Foundation.h>

using namespace godot;

int DeviceInfo::thermal_state() {
	return (int)NSProcessInfo.processInfo.thermalState; // nominal, fair, serious, critical
}

bool DeviceInfo::low_power_mode() {
	if (@available(macOS 12.0, iOS 9.0, *)) {
		return NSProcessInfo.processInfo.lowPowerModeEnabled;
	}
	return false;
}

PackedStringArray DeviceInfo::languages() {
	PackedStringArray out;
	for (NSString *tag in NSLocale.preferredLanguages) {
		out.push_back(String::utf8(tag.UTF8String));
	}
	return out;
}
