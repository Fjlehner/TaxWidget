# TaxWidget

An iPhone app that reads Colorado receipts and shows which governments got the tax, what changed over the years, and who approved it.

- `TaxEngine`: Swift package with the tax rules, the receipt reader and their tests
- `TaxWidget`: the iPhone app, Home Screen widget and share extension
- `Android`: an early Android test app that runs the same Swift engine
- [Spec](TaxWidget-spec.md): how it works, sources, and what isn't confirmed yet
- [About the app](https://github.com/Fjlehner/TaxWidget-privacy/blob/main/ABOUT.md)
- [Privacy policy](https://github.com/Fjlehner/TaxWidget-privacy)

## Build

Needs Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
cd TaxWidget && xcodegen generate
```

Then open `TaxWidget.xcodeproj` and pick your own signing team.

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

[MIT](LICENSE). The Android app also uses Google's ML Kit, which isn't open source and has [its own terms](https://developers.google.com/ml-kit/terms).

TaxWidget is not a government app. Tax figures come from public sources and may contain mistakes.
