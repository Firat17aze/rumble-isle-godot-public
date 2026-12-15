#include "js_runtime.h"
#include "mesh_pack_loader.h"
#include "device_info.h"
#include "native_haptics.h"
#include "native_notifications.h"
#include "native_review.h"
#include "native_share.h"
#include "native_store.h"
#include "native_photo.h"
#include "native_text.h"
#include "web_audio.h"

#include <gdextension_interface.h>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

using namespace godot;

void initialize_jsbridge(ModuleInitializationLevel level) {
	if (level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}
	GDREGISTER_CLASS(JsRuntime);
	GDREGISTER_CLASS(MeshPackLoader);
	GDREGISTER_CLASS(DeviceInfo);
	GDREGISTER_CLASS(NativeText);
	GDREGISTER_CLASS(NativeHaptics);
	GDREGISTER_CLASS(NativeNotifications);
	GDREGISTER_CLASS(NativeReview);
	GDREGISTER_CLASS(NativeShare);
	GDREGISTER_CLASS(NativeStore);
	GDREGISTER_CLASS(NativePhoto);
	GDREGISTER_CLASS(WebAudioStream);
	GDREGISTER_CLASS(WebAudioPlayback);
	GDREGISTER_CLASS(WebAudioMixer);
}

void uninitialize_jsbridge(ModuleInitializationLevel) {}

extern "C" {
GDExtensionBool GDE_EXPORT jsbridge_init(GDExtensionInterfaceGetProcAddress get_proc_address, const GDExtensionClassLibraryPtr library, GDExtensionInitialization *initialization) {
	GDExtensionBinding::InitObject init_obj(get_proc_address, library, initialization);
	init_obj.register_initializer(initialize_jsbridge);
	init_obj.register_terminator(uninitialize_jsbridge);
	init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init_obj.init();
}
}
