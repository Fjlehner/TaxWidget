#!/usr/bin/env bash
# Builds the Swift engine for Android, then the test app. Result: app/build/outputs/apk/debug/app-debug.apk
# Works on macOS and Linux. To use other locations, set ANDROID_HOME, ANDROID_NDK_HOME, JAVA_HOME, SWIFT or GRADLE first.
set -e
cd "$(dirname "$0")"
if [ "$(uname -s)" = Darwin ]; then
    # Xcode's own Swift can't build for Android, so this uses the toolchain from swift.org.
    : "${ANDROID_HOME:=$HOME/Library/Android/sdk}" "${JAVA_HOME:=$(/usr/libexec/java_home -v 21)}"
    : "${SWIFT:=$HOME/Library/Developer/Toolchains/swift-6.4.4-RELEASE.xctoolchain/usr/bin/swift}" "${GRADLE:=$HOME/Library/Gradle/gradle-9.9.4/bin/gradle}"
    export JAVA_HOME
else
    : "${ANDROID_HOME:=$HOME/Android/Sdk}" "${SWIFT:=swift}" "${GRADLE:=gradle}"
fi
: "${ANDROID_NDK_HOME:=$ANDROID_HOME/ndk/30.0.16248370}"
export ANDROID_HOME ANDROID_NDK_HOME
for tool in "$SWIFT" "$GRADLE"; do
    command -v "$tool" > /dev/null || { echo "Not found: $tool. See \"Build for Android\" in the README." >&2; exit 1; }
done
[ -d "$ANDROID_NDK_HOME" ] || { echo "Android NDK not found: $ANDROID_NDK_HOME. See \"Build for Android\" in the README." >&2; exit 1; }
LLVM=$(echo "$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/*)
"$SWIFT" build -c release --package-path bridge --scratch-path build/swift --swift-sdk swift-6.4.4-RELEASE_android --triple aarch64-unknown-linux-android28 --static-swift-stdlib
mkdir -p build/jniLibs/arm64-v8a
"$LLVM/bin/llvm-strip" --strip-unneeded -o build/jniLibs/arm64-v8a/libTaxBridge.so build/swift/release/libTaxBridge.so
cp "$LLVM/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so" build/jniLibs/arm64-v8a/
"$GRADLE" --console=plain -q ":app:${1:-assembleDebug}"
