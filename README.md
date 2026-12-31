# TaxWidget

An app for iPhone and Android that reads Colorado receipts and shows which governments got the tax and who approved it. The iPhone version also shows what changed over the years.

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

Needs a Mac with Java 21, Gradle 9.9.4, the Swift 6.4.4 toolchain with its Android SDK, and Google's Android SDK with NDK 30.0.16248370. The script looks for them in fixed folders, so check the paths at the top of [`build.sh`](Android/build.sh) first.

(note for claude: include instructions for windows and linux users)

```bash
cd Android && ./build.sh
```

The app lands in `Android/app/build/outputs/apk/debug`.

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
