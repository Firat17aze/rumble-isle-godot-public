#include "device_info.h"

#include <godot_cpp/core/class_db.hpp>

#if defined(__APPLE__)
#include <mach/mach.h>
#endif

using namespace godot;

namespace {
double peak = 0.0;
}

double DeviceInfo::footprint_mb() {
#if defined(__APPLE__)
	task_vm_info_data_t info;
	mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
	if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) == KERN_SUCCESS) {
		double mb = (double)info.phys_footprint / (1024.0 * 1024.0);
		if (mb > peak) {
			peak = mb;
		}
		return mb;
	}
#endif
	return -1.0;
}

double DeviceInfo::footprint_peak_mb() {
	footprint_mb();
	return peak;
}

void DeviceInfo::_bind_methods() {
	ClassDB::bind_static_method("DeviceInfo", D_METHOD("footprint_mb"), &DeviceInfo::footprint_mb);
	ClassDB::bind_static_method("DeviceInfo", D_METHOD("footprint_peak_mb"), &DeviceInfo::footprint_peak_mb);
	ClassDB::bind_static_method("DeviceInfo", D_METHOD("thermal_state"), &DeviceInfo::thermal_state);
	ClassDB::bind_static_method("DeviceInfo", D_METHOD("low_power_mode"), &DeviceInfo::low_power_mode);
	ClassDB::bind_static_method("DeviceInfo", D_METHOD("languages"), &DeviceInfo::languages);
}
