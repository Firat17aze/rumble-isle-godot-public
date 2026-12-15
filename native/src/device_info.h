// DeviceInfo: the process's memory footprint as iOS counts it when deciding to kill an app
// (task_vm_info.phys_footprint), for the on-screen meter and logs.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>

namespace godot {

class DeviceInfo : public RefCounted {
	GDCLASS(DeviceInfo, RefCounted)

protected:
	static void _bind_methods();

public:
	static double footprint_mb();
	static double footprint_peak_mb();
	// 0 nominal, 1 fair, 2 serious, 3 critical (NSProcessInfo).
	static int thermal_state();
	static bool low_power_mode();
	// The player's languages, most wanted first ("az-US", "en-US").
	static godot::PackedStringArray languages();
};

} // namespace godot
