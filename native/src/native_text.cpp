#include "native_text.h"

#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/core/class_db.hpp>

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>

#include <cmath>
#include <vector>

// (Linked from here, so the iOS project needs no change: as web_audio.cpp does with AudioToolbox.)
__asm__(".linker_option \"-framework\", \"CoreText\"");
__asm__(".linker_option \"-framework\", \"CoreGraphics\"");
__asm__(".linker_option \"-framework\", \"CoreFoundation\"");

using namespace godot;

void NativeText::_bind_methods() {
	ClassDB::bind_static_method("NativeText", D_METHOD("render", "text", "px", "color", "bold"), &NativeText::render);
}

Dictionary NativeText::render(const String &text, int px, const Color &color, bool bold) {
	Dictionary out;
	if (text.is_empty() || px <= 0 || px > 512) {
		return out;
	}
	const CharString utf8 = text.utf8();
	CFStringRef str = CFStringCreateWithCString(nullptr, utf8.get_data(), kCFStringEncodingUTF8);
	if (!str) {
		return out;
	}
	CTFontRef font = CTFontCreateUIFontForLanguage(bold ? kCTFontUIFontEmphasizedSystem : kCTFontUIFontSystem, px, nullptr);
	CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	const CGFloat parts[4] = { color.r, color.g, color.b, 1.0 };
	CGColorRef ink = CGColorCreate(space, parts);
	const void *keys[] = { kCTFontAttributeName, kCTForegroundColorAttributeName };
	const void *values[] = { font, ink };
	CFDictionaryRef attributes = CFDictionaryCreate(nullptr, keys, values, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
	CFAttributedStringRef styled = CFAttributedStringCreate(nullptr, str, attributes);
	CTLineRef line = CTLineCreateWithAttributedString(styled);
	CGFloat ascent = 0, descent = 0, leading = 0;
	const double advance = CTLineGetTypographicBounds(line, &ascent, &descent, &leading);
	const int up = int(std::ceil(ascent)) + 2, w = int(std::ceil(advance)) + 4, h = up + int(std::ceil(descent)) + 2;
	if (advance > 0.0 && w <= 8192) {
		std::vector<uint8_t> data(size_t(w) * h * 4, 0);
		CGContextRef context = CGBitmapContextCreate(data.data(), w, h, 8, size_t(w) * 4, space, uint32_t(kCGImageAlphaPremultipliedLast) | uint32_t(kCGBitmapByteOrder32Big));
		if (context) {
			CGContextSetTextPosition(context, 2, h - up);
			CTLineDraw(line, context);
			CGContextRelease(context);
			PackedByteArray bytes;
			bytes.resize(int64_t(data.size()));
			uint8_t *to = bytes.ptrw();
			for (size_t i = 0; i < data.size(); i += 4) {
				const int a = data[i + 3];
				for (int c = 0; c < 3; c++) {
					to[i + c] = a == 0 ? 0 : uint8_t(std::min(255, (data[i + c] * 255 + a / 2) / a));
				}
				to[i + 3] = uint8_t(a);
			}
			out["image"] = Image::create_from_data(w, h, false, Image::FORMAT_RGBA8, bytes);
			out["advance"] = advance;
			out["ascent"] = up;
		}
	}
	CFRelease(line);
	CFRelease(styled);
	CFRelease(attributes);
	CGColorRelease(ink);
	CGColorSpaceRelease(space);
	CFRelease(font);
	CFRelease(str);
	return out;
}
