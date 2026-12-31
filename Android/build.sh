#!/bin/zsh
# Builds the Swift engine for Android, then the test app. Result: app/build/outputs/apk/debug/app-debug.apk
set -e
cd "${0:a:h}"
export ANDROID_HOME="$HOME/Library/Android/sdk" JAVA_HOME=$(/usr/libexec/java_home -v 21)
export ANDROID_NDK_HOME="$ANDROID_HOME/ndk/30.0.16248370"
SWIFT="$HOME/Library/Developer/Toolchains/swift-6.4.4-RELEASE.xctoolchain/usr/bin/swift"
LLVM=$(echo "$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/*)
"$SWIFT" build -c release --package-path bridge --scratch-path build/swift --swift-sdk swift-6.4.4-RELEASE_android --triple aarch64-unknown-linux-android28 --static-swift-stdlib
mkdir -p build/jniLibs/arm64-v8a
"$LLVM/bin/llvm-strip" --strip-unneeded -o build/jniLibs/arm64-v8a/libTaxBridge.so build/swift/release/libTaxBridge.so
cp "$LLVM/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so" build/jniLibs/arm64-v8a/
"$HOME/Library/Gradle/gradle-9.9.4/bin/gradle" --console=plain -q ":app:${1:-assembleDebug}"
