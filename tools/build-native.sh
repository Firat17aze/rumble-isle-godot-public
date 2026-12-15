#!/bin/sh
# Builds the JsRuntime GDExtension: macOS framework (editor, desktop runs, tests) and iOS xcframework.
# Usage: tools/build-native.sh [template_debug|template_release]
set -e
cd "$(dirname "$0")/../native"
TARGET="${1:-template_debug}"
scons platform=macos target="$TARGET" arch=arm64 -j8 >/dev/null
scons platform=ios target="$TARGET" arch=arm64 -j8 >/dev/null
TMP="$(mktemp -d)"
# Live's Swift (sign-in, StoreKit 2: src/native_*.swift) for native_store.mm; the exported Xcode project
# has a Swift file of its own (dummy.swift), so the Swift libraries get linked.
xcrun swiftc -c -parse-as-library -O -wmo -swift-version 5 -target arm64-apple-ios16.0 -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" \
  -module-name RumbleNative src/native_auth.swift src/native_purchases.swift src/native_web_storage.swift -o "$TMP/native_swift.o"
libtool -static -o "$TMP/libjsbridge.a" "../game/bin/libjsbridge.ios.$TARGET.a" "godot-cpp/bin/libgodot-cpp.ios.$TARGET.arm64.a" "$TMP/native_swift.o"
rm -rf "../game/bin/libjsbridge.ios.$TARGET.xcframework" "../game/bin/libjsbridge.ios.$TARGET.a"
xcodebuild -create-xcframework -library "$TMP/libjsbridge.a" -output "../game/bin/libjsbridge.ios.$TARGET.xcframework" >/dev/null
rm -rf "$TMP"
echo "built jsbridge ($TARGET) for macOS and iOS"
