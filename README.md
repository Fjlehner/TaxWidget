# TaxWidget

An app for iPhone and Android that reads Colorado receipts and shows which governments got the tax and who approved it, and what changed over the years.

- `TaxEngine`: Swift package that both apps share, with the tax rules, the receipt reader and their tests
- `TaxWidget`: the iOS app, Home Screen widget and share extension
- `Android`: the Android app, an early test version
- [Spec](TaxWidget-spec.md): how it works, sources, and what isn't confirmed yet

| | About the app | Privacy policy |
|---|---|---|
| **iOS** | [TaxWidget for iOS](https://github.com/Fjlehner/TaxWidget-privacy/blob/main/README-iOS.md) | [iOS policy](https://github.com/Fjlehner/TaxWidget-privacy/blob/main/PRIVACY-iOS.md) |
| **Android** | [TaxWidget for Android](https://github.com/Fjlehner/TaxWidget-privacy/blob/main/README-Android.md) | [Android policy](https://github.com/Fjlehner/TaxWidget-privacy/blob/main/PRIVACY-Android.md) |

## Build for iOS

Needs a computer with MacOS, Xcode, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
cd TaxWidget && xcodegen generate
```

Then open `TaxWidget.xcodeproj` and pick your own signing team.

## Build for Android

You need:

- Java 21
- [Gradle](https://gradle.org/releases/) 9.9.4
- Swift 6.4.4 from [swift.org](https://www.swift.org/install/), with its [Android SDK](https://www.swift.org/documentation/articles/swift-sdk-for-android-getting-started.html) of the same version
- [Google's Android SDK](https://developer.android.com/tools/sdkmanager), with NDK 30.0.16248370

The build makes an app for 64-bit ARM phones with Android 9 or later. It has only been tested on a Mac. The Linux and Windows steps follow the tools' own guides but **haven't been tested**, so please [open an issue](https://github.com/Fjlehner/TaxWidget/issues) if one is wrong.

### Mac

[`build.sh`](Android/build.sh) looks for the tools in fixed folders. If yours are somewhere else, set the variables listed at the top of the script. Xcode's own Swift can't build for Android, so install the one from swift.org too.

```bash
cd Android && ./build.sh
```

### Linux

Use an Intel or AMD (x86_64) computer, because Google's Android build tools for Linux need one. These steps are for Ubuntu.

1. Install Java and the basics:

   ```bash
   sudo apt install openjdk-21-jdk curl unzip git
   ```

2. Install [swiftly](https://www.swift.org/install/linux/), Swift's installer, and any packages it asks for. Then install Swift and its Android SDK:

   ```bash
   swiftly install --use 6.4.4
   swift sdk install https://download.swift.org/swift-6.4.4-release/android-sdk/swift-6.4.4-RELEASE/swift-6.4.4-RELEASE_android.artifactbundle.tar.gz --checksum 02cbb6152920de71709c135d21e4b6797ee136825f834ed68396246f4a20f770
   ```

3. Download Google's [command-line tools](https://developer.android.com/studio#command-line-tools-only) and unzip them so that `sdkmanager` is at `~/Android/Sdk/cmdline-tools/latest/bin/sdkmanager`. Then install the Android packages. It asks you to accept Google's licenses:

   ```bash
   ~/Android/Sdk/cmdline-tools/latest/bin/sdkmanager "platform-tools" "platforms;android-37.1" "build-tools;36.0.0" "ndk;30.0.16248370"
   ```

4. Download [Gradle 9.9.4](https://gradle.org/releases/), unzip it and add its `bin` folder to your `PATH`.

5. Build:

   ```bash
   cd Android && ./build.sh
   ```

### Windows

The build script doesn't run on Windows itself, so use Windows' built-in Linux, called WSL. You need an Intel or AMD computer.

1. In PowerShell, [install WSL](https://learn.microsoft.com/windows/wsl/install), then restart and open Ubuntu from the Start menu:

   ```powershell
   wsl --install
   ```

2. In the Ubuntu window, clone this repository into your Linux home folder, not under `/mnt/c`, which is much slower.

3. Follow the Linux steps above in that window.

4. To open the folder with the finished app in File Explorer, run this in the `Android` folder:

   ```bash
   (cd app/build/outputs/apk/debug && explorer.exe .)
   ```

### The finished app

It's `Android/app/build/outputs/apk/debug/app-debug.apk`. To put it on a phone with USB debugging turned on, use `adb install -r` and that path.

This is "TaxWidget Test", which installs beside the real app and keeps its own receipts. `./build.sh assembleRelease` makes the smaller release version. It comes out unsigned, so sign it with your own key, and give your version its own app ID.

## Test

```bash
cd TaxEngine && swift test
```

## Use it for another state

You're welcome to improve this for Colorado or adapt it to your own state.

- Rates, dates, laws, votes and sources are data, in [`colorado.json`](TaxEngine/Sources/TaxEngine/Resources/colorado.json). Start there.
- Some of the code is still about Colorado, such as the names of its delivery, ride and bag fees and the city names the receipt reader looks for.
- Give your version its own name, icon and app ID.

## Contributing

- Every rate, law and vote needs a link to its source, a government one if possible. Say so when something isn't confirmed.
- State what changed, who approved it and what it pays for, for decreases as well as increases.
- **Never post a real receipt** in an issue or a test. Make one up with the same layout.

## License

[MIT](LICENSE). The Android app uses Google's ML Kit, which isn't open source and has [its own terms](https://developers.google.com/ml-kit/terms).

TaxWidget is not a government app. Tax figures come from public sources and may contain mistakes.
