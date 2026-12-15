// JsRuntime: runs the game's own TypeScript match logic (bundled to one JS file) inside Apple's
// JavaScriptCore, the system JavaScript engine on macOS and iOS. No web view is involved.
#pragma once

#include <JavaScriptCore/JavaScriptCore.h>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/string.hpp>

namespace godot {

class JsRuntime : public RefCounted {
	GDCLASS(JsRuntime, RefCounted)

	JSGlobalContextRef ctx = nullptr;
	String last_error;

	String to_godot(JSValueRef value);
	void remember_exception(JSValueRef exception);
	JSObjectRef global_function(const String &name);

protected:
	static void _bind_methods();

public:
	JsRuntime();
	~JsRuntime();

	/** Runs a script in the global scope. Returns false (and sets last_error) on an exception. */
	bool eval_script(const String &source, const String &source_url);
	/** Calls globalThis[name](text) and returns String(result); "" with last_error set on failure. */
	String call_text(const String &name, const String &text);
	/** Calls globalThis[name](Float64Array copy of input) and copies the numeric array it returns. */
	PackedFloat64Array call_f64(const String &name, const PackedFloat64Array &input);
	/** Calls name(text, ArrayBuffer copy of bytes); returns the result as text. */
	String call_text_bytes(const String &name, const String &text, const PackedByteArray &bytes);
	/** Copies globalThis[name] (a Float32Array) out; empty if missing. */
	PackedFloat32Array read_f32(const String &name);
	/** Copies the global Uint8Array `name` (e.g. a serialized mesh) into a PackedByteArray. */
	PackedByteArray read_bytes(const String &name);
	String get_last_error() const { return last_error; }
	void collect_garbage();
	/** Dev (--js-made-here): engines made on the calling thread, as before 12-15 (see make_group), to compare. */
	static void set_made_here(bool here);
};

} // namespace godot
