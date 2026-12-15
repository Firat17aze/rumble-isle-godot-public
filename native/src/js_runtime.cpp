#include "js_runtime.h"
#include "web_audio.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <condition_variable>
#include <cstring>
#include <mutex>
#include <thread>
#include <vector>

using namespace godot;

#if defined(__APPLE__)
// Ask the linker for JavaScriptCore from inside this object file, so Godot's exported Xcode
// project links it without any manual "Link Binary With Libraries" step.
__asm__(".linker_option \"-framework\", \"JavaScriptCore\"");
#endif

namespace {

JSStringRef make_js_string(const String &text) {
	Char16String utf16 = text.utf16();
	return JSStringCreateWithCharacters(reinterpret_cast<const JSChar *>(utf16.get_data()), utf16.length());
}

String from_js_string(JSStringRef js) {
	const JSChar *chars = JSStringGetCharactersPtr(js);
	size_t length = JSStringGetLength(js);
	return String::utf16(reinterpret_cast<const char16_t *>(chars), (int)length);
}

// print(...) inside JavaScript goes to Godot's output.
JSValueRef native_print(JSContextRef ctx, JSObjectRef, JSObjectRef, size_t argc, const JSValueRef argv[], JSValueRef *exception) {
	String line;
	for (size_t i = 0; i < argc; i++) {
		JSStringRef js = JSValueToStringCopy(ctx, argv[i], exception);
		if (!js) {
			return JSValueMakeUndefined(ctx);
		}
		if (i > 0) {
			line += " ";
		}
		line += from_js_string(js);
		JSStringRelease(js);
	}
	UtilityFunctions::print(line);
	return JSValueMakeUndefined(ctx);
}

void free_bytes(void *bytes, void *) { std::free(bytes); }

// --- The sound engine's side of tools/sim/webaudio.ts --------------------------------------------

double arg_number(JSContextRef ctx, size_t argc, const JSValueRef argv[], size_t i) {
	return i < argc ? JSValueToNumber(ctx, argv[i], nullptr) : 0.0;
}

JSValueRef audio_time(JSContextRef ctx, JSObjectRef, JSObjectRef, size_t, const JSValueRef[], JSValueRef *) {
	WebAudioMixer *m = WebAudioMixer::singleton;
	return JSValueMakeNumber(ctx, m ? m->current_time() : 0.0);
}

JSValueRef audio_submit(JSContextRef ctx, JSObjectRef, JSObjectRef, size_t argc, const JSValueRef argv[], JSValueRef *) {
	WebAudioMixer *m = WebAudioMixer::singleton;
	if (!m || argc < 3) {
		return JSValueMakeUndefined(ctx);
	}
	PackedFloat64Array commands;
	PackedFloat32Array data;
	if (JSValueGetTypedArrayType(ctx, argv[0], nullptr) == kJSTypedArrayTypeFloat64Array) {
		JSObjectRef a = (JSObjectRef)argv[0];
		size_t n = JSObjectGetTypedArrayLength(ctx, a, nullptr);
		commands.resize((int64_t)n);
		if (n > 0) {
			std::memcpy(commands.ptrw(), JSObjectGetTypedArrayBytesPtr(ctx, a, nullptr), n * sizeof(double));
		}
	}
	if (JSValueGetTypedArrayType(ctx, argv[2], nullptr) == kJSTypedArrayTypeFloat32Array) {
		JSObjectRef a = (JSObjectRef)argv[2];
		size_t n = JSObjectGetTypedArrayLength(ctx, a, nullptr);
		data.resize((int64_t)n);
		if (n > 0) {
			std::memcpy(data.ptrw(), JSObjectGetTypedArrayBytesPtr(ctx, a, nullptr), n * sizeof(float));
		}
	}
	m->submit(commands, PackedStringArray(), data);
	return JSValueMakeUndefined(ctx);
}

JSValueRef audio_ended(JSContextRef ctx, JSObjectRef, JSObjectRef, size_t, const JSValueRef[], JSValueRef *) {
	WebAudioMixer *m = WebAudioMixer::singleton;
	PackedInt32Array ids = m ? m->take_ended() : PackedInt32Array();
	std::vector<JSValueRef> values;
	for (int i = 0; i < ids.size(); i++) {
		values.push_back(JSValueMakeNumber(ctx, ids[i]));
	}
	return JSObjectMakeArray(ctx, values.size(), values.data(), nullptr);
}

JSValueRef audio_decode(JSContextRef ctx, JSObjectRef, JSObjectRef, size_t argc, const JSValueRef argv[], JSValueRef *) {
	WebAudioMixer *m = WebAudioMixer::singleton;
	if (m && argc >= 2) {
		JSStringRef js = JSValueToStringCopy(ctx, argv[0], nullptr);
		if (js) {
			m->decode_file(from_js_string(js), int(arg_number(ctx, argc, argv, 1)));
			JSStringRelease(js);
		}
	}
	return JSValueMakeUndefined(ctx);
}

JSValueRef audio_info(JSContextRef ctx, JSObjectRef, JSObjectRef, size_t argc, const JSValueRef argv[], JSValueRef *) {
	WebAudioMixer *m = WebAudioMixer::singleton;
	PackedFloat64Array info;
	if (m) {
		info = m->buffer_info(int(arg_number(ctx, argc, argv, 0)));
	} else {
		info.append(2.0);
	}
	std::vector<JSValueRef> values;
	for (int i = 0; i < info.size(); i++) {
		values.push_back(JSValueMakeNumber(ctx, info[i]));
	}
	return JSObjectMakeArray(ctx, values.size(), values.data(), nullptr);
}

JSValueRef audio_head(JSContextRef ctx, JSObjectRef, JSObjectRef, size_t argc, const JSValueRef argv[], JSValueRef *) {
	WebAudioMixer *m = WebAudioMixer::singleton;
	PackedFloat32Array head;
	if (m) {
		head = m->buffer_head(int(arg_number(ctx, argc, argv, 0)), int(arg_number(ctx, argc, argv, 1)));
	}
	JSObjectRef array = JSObjectMakeTypedArray(ctx, kJSTypedArrayTypeFloat32Array, (size_t)head.size(), nullptr);
	if (head.size() > 0) {
		std::memcpy(JSObjectGetTypedArrayBytesPtr(ctx, array, nullptr), head.ptr(), size_t(head.size()) * sizeof(float));
	}
	return array;
}

void define_function(JSContextRef ctx, const char *name, JSObjectCallAsFunctionCallback callback) {
	JSStringRef js_name = JSStringCreateWithUTF8CString(name);
	JSObjectRef fn = JSObjectMakeFunctionWithCallback(ctx, js_name, callback);
	JSObjectSetProperty(ctx, JSContextGetGlobalObject(ctx), js_name, fn, kJSPropertyAttributeNone, nullptr);
	JSStringRelease(js_name);
}

/**
 * An engine made on a thread that does nothing but wait. JavaScriptCore hangs its housekeeping (timed collections, and after a
 * big one ten milliseconds of sweeping ten times a second, for seconds) on the run loop of the thread an engine was MADE on. Made
 * on the main thread that stood between the game's frames: bursts of 44 ms frames at any moment, minutes after the cause. This
 * thread's run loop never runs, so collecting and sweeping happen as scripts ask for memory. Scripts run wherever they are called.
 */
JSContextGroupRef make_group() {
	static std::mutex *lock = new std::mutex;
	static std::condition_variable *wake = new std::condition_variable;
	static JSContextGroupRef made = nullptr;
	static bool wanted = false;
	static bool waiting = false;
	static std::mutex *one_at_a_time = new std::mutex;
	std::lock_guard<std::mutex> turn(*one_at_a_time);
	std::unique_lock<std::mutex> hold(*lock);
	if (!waiting) {
		waiting = true;
		std::thread([] {
			std::unique_lock<std::mutex> mine(*lock);
			while (true) {
				wake->wait(mine, [] { return wanted; });
				wanted = false;
				made = JSContextGroupCreate();
				wake->notify_all();
			}
		}).detach();
	}
	made = nullptr;
	wanted = true;
	wake->notify_all();
	wake->wait(hold, [] { return made != nullptr; });
	return made;
}

bool made_here = false;

} // namespace

void JsRuntime::set_made_here(bool here) { made_here = here; }

JsRuntime::JsRuntime() {
	JSContextGroupRef group = made_here ? JSContextGroupCreate() : make_group();
	ctx = JSGlobalContextCreateInGroup(group, nullptr);
	JSContextGroupRelease(group);
	JSObjectRef global = JSContextGetGlobalObject(ctx);
	JSStringRef name = JSStringCreateWithUTF8CString("print");
	JSObjectRef fn = JSObjectMakeFunctionWithCallback(ctx, name, native_print);
	JSObjectSetProperty(ctx, global, name, fn, kJSPropertyAttributeNone, nullptr);
	JSStringRelease(name);
	define_function(ctx, "__audioTime", audio_time);
	define_function(ctx, "__audioSubmit", audio_submit);
	define_function(ctx, "__audioEnded", audio_ended);
	define_function(ctx, "__audioDecode", audio_decode);
	define_function(ctx, "__audioInfo", audio_info);
	define_function(ctx, "__audioHead", audio_head);
}

JsRuntime::~JsRuntime() {
	if (ctx) {
		JSGlobalContextRelease(ctx);
		ctx = nullptr;
	}
}

String JsRuntime::to_godot(JSValueRef value) {
	JSStringRef js = JSValueToStringCopy(ctx, value, nullptr);
	if (!js) {
		return String();
	}
	String text = from_js_string(js);
	JSStringRelease(js);
	return text;
}

void JsRuntime::remember_exception(JSValueRef exception) {
	last_error = to_godot(exception);
	if (JSValueIsObject(ctx, exception)) {
		JSStringRef stack_name = JSStringCreateWithUTF8CString("stack");
		JSValueRef stack = JSObjectGetProperty(ctx, (JSObjectRef)exception, stack_name, nullptr);
		JSStringRelease(stack_name);
		if (stack && !JSValueIsUndefined(ctx, stack)) {
			last_error += "\n" + to_godot(stack);
		}
	}
}

JSObjectRef JsRuntime::global_function(const String &name) {
	JSStringRef js_name = make_js_string(name);
	JSValueRef value = JSObjectGetProperty(ctx, JSContextGetGlobalObject(ctx), js_name, nullptr);
	JSStringRelease(js_name);
	if (!value || !JSValueIsObject(ctx, value) || !JSObjectIsFunction(ctx, (JSObjectRef)value)) {
		last_error = "no global function " + name;
		return nullptr;
	}
	return (JSObjectRef)value;
}

bool JsRuntime::eval_script(const String &source, const String &source_url) {
	JSStringRef script = make_js_string(source);
	JSStringRef url = make_js_string(source_url);
	JSValueRef exception = nullptr;
	JSEvaluateScript(ctx, script, nullptr, url, 1, &exception);
	JSStringRelease(script);
	JSStringRelease(url);
	if (exception) {
		remember_exception(exception);
		return false;
	}
	last_error = String();
	return true;
}

String JsRuntime::call_text(const String &name, const String &text) {
	JSObjectRef fn = global_function(name);
	if (!fn) {
		return String();
	}
	JSStringRef arg_text = make_js_string(text);
	JSValueRef arg = JSValueMakeString(ctx, arg_text);
	JSStringRelease(arg_text);
	JSValueRef exception = nullptr;
	JSValueRef result = JSObjectCallAsFunction(ctx, fn, nullptr, 1, &arg, &exception);
	if (exception) {
		remember_exception(exception);
		return String();
	}
	last_error = String();
	if (!result || JSValueIsUndefined(ctx, result) || JSValueIsNull(ctx, result)) {
		return String();
	}
	return to_godot(result);
}

String JsRuntime::call_text_bytes(const String &name, const String &text, const PackedByteArray &bytes) {
	JSObjectRef fn = global_function(name);
	if (!fn) {
		return String();
	}
	size_t size = (size_t)bytes.size();
	void *copy = std::malloc(size > 0 ? size : 1);
	if (size > 0) {
		std::memcpy(copy, bytes.ptr(), size);
	}
	JSValueRef exception = nullptr;
	JSObjectRef buffer = JSObjectMakeArrayBufferWithBytesNoCopy(ctx, copy, size, free_bytes, nullptr, &exception);
	if (exception) {
		remember_exception(exception);
		return String();
	}
	JSStringRef arg_text = make_js_string(text);
	JSValueRef args[2] = { JSValueMakeString(ctx, arg_text), buffer };
	JSStringRelease(arg_text);
	JSValueRef result = JSObjectCallAsFunction(ctx, fn, nullptr, 2, args, &exception);
	if (exception) {
		remember_exception(exception);
		return String();
	}
	last_error = String();
	if (!result || JSValueIsUndefined(ctx, result) || JSValueIsNull(ctx, result)) {
		return String();
	}
	return to_godot(result);
}

PackedFloat64Array JsRuntime::call_f64(const String &name, const PackedFloat64Array &input) {
	PackedFloat64Array output;
	JSObjectRef fn = global_function(name);
	if (!fn) {
		return output;
	}
	size_t bytes = sizeof(double) * (size_t)input.size();
	void *copy = std::malloc(bytes > 0 ? bytes : sizeof(double));
	if (bytes > 0) {
		std::memcpy(copy, input.ptr(), bytes);
	}
	JSValueRef exception = nullptr;
	JSObjectRef arg = JSObjectMakeTypedArrayWithBytesNoCopy(ctx, kJSTypedArrayTypeFloat64Array, copy, bytes, free_bytes, nullptr, &exception);
	if (exception) {
		remember_exception(exception);
		return output;
	}
	JSValueRef arg_value = arg;
	JSValueRef result = JSObjectCallAsFunction(ctx, fn, nullptr, 1, &arg_value, &exception);
	if (exception) {
		remember_exception(exception);
		return output;
	}
	last_error = String();
	if (!result || !JSValueIsObject(ctx, result)) {
		return output;
	}
	JSObjectRef array = (JSObjectRef)result;
	JSTypedArrayType type = JSValueGetTypedArrayType(ctx, result, nullptr);
	if (type == kJSTypedArrayTypeFloat64Array) {
		size_t count = JSObjectGetTypedArrayLength(ctx, array, nullptr);
		const double *data = static_cast<const double *>(JSObjectGetTypedArrayBytesPtr(ctx, array, nullptr));
		output.resize((int64_t)count);
		if (count > 0) {
			std::memcpy(output.ptrw(), data, count * sizeof(double));
		}
	} else if (type == kJSTypedArrayTypeFloat32Array) {
		size_t count = JSObjectGetTypedArrayLength(ctx, array, nullptr);
		const float *data = static_cast<const float *>(JSObjectGetTypedArrayBytesPtr(ctx, array, nullptr));
		output.resize((int64_t)count);
		double *out = output.ptrw();
		for (size_t i = 0; i < count; i++) {
			out[i] = data[i];
		}
	}
	return output;
}

PackedFloat32Array JsRuntime::read_f32(const String &name) {
	PackedFloat32Array output;
	JSStringRef js_name = make_js_string(name);
	JSValueRef value = JSObjectGetProperty(ctx, JSContextGetGlobalObject(ctx), js_name, nullptr);
	JSStringRelease(js_name);
	if (!value || JSValueGetTypedArrayType(ctx, value, nullptr) != kJSTypedArrayTypeFloat32Array) {
		return output;
	}
	JSObjectRef array = (JSObjectRef)value;
	size_t count = JSObjectGetTypedArrayLength(ctx, array, nullptr);
	const float *data = static_cast<const float *>(JSObjectGetTypedArrayBytesPtr(ctx, array, nullptr));
	output.resize((int64_t)count);
	if (count > 0) {
		std::memcpy(output.ptrw(), data, count * sizeof(float));
	}
	return output;
}

PackedByteArray JsRuntime::read_bytes(const String &name) {
	PackedByteArray output;
	JSStringRef js_name = make_js_string(name);
	JSValueRef value = JSObjectGetProperty(ctx, JSContextGetGlobalObject(ctx), js_name, nullptr);
	JSStringRelease(js_name);
	if (!value || JSValueGetTypedArrayType(ctx, value, nullptr) != kJSTypedArrayTypeUint8Array) {
		return output;
	}
	JSObjectRef array = (JSObjectRef)value;
	size_t count = JSObjectGetTypedArrayLength(ctx, array, nullptr);
	const uint8_t *data = static_cast<const uint8_t *>(JSObjectGetTypedArrayBytesPtr(ctx, array, nullptr));
	output.resize((int64_t)count);
	if (count > 0) {
		std::memcpy(output.ptrw(), data, count);
	}
	return output;
}

void JsRuntime::collect_garbage() { JSGarbageCollect(ctx); }

void JsRuntime::_bind_methods() {
	ClassDB::bind_method(D_METHOD("eval_script", "source", "source_url"), &JsRuntime::eval_script);
	ClassDB::bind_method(D_METHOD("call_text", "name", "text"), &JsRuntime::call_text);
	ClassDB::bind_method(D_METHOD("call_text_bytes", "name", "text", "bytes"), &JsRuntime::call_text_bytes);
	ClassDB::bind_method(D_METHOD("call_f64", "name", "input"), &JsRuntime::call_f64);
	ClassDB::bind_method(D_METHOD("read_f32", "name"), &JsRuntime::read_f32);
	ClassDB::bind_method(D_METHOD("read_bytes", "name"), &JsRuntime::read_bytes);
	ClassDB::bind_method(D_METHOD("get_last_error"), &JsRuntime::get_last_error);
	ClassDB::bind_method(D_METHOD("collect_garbage"), &JsRuntime::collect_garbage);
	ClassDB::bind_static_method("JsRuntime", D_METHOD("set_made_here", "here"), &JsRuntime::set_made_here);
}
