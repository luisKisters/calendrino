# Calendrino for iOS

A native SwiftUI app: take a photo, or choose an image or PDF, check the event, save it to the calendar. iOS 26 or later, no dependencies.

## Build

Needs Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen). `scripts/generate.sh` creates `Calendrino.xcodeproj`, which is not in Git.

## Structure

| Folder | Content |
|---|---|
| `App` | Home screen, camera, settings |
| `Share` | Share extension for Photos, Files, Safari and text |
| `Shared` | Extraction, review and Keychain, used by both |
| `Tests` | Unit tests |
| `UITests` | Tests of the real app against a fake AI server |

## How it works

- The request goes straight from the phone to the chosen provider, with the user's key. The settings, including the key, are one Keychain item.
- The provider is OpenRouter or Claude. The app contains no model names: it loads the current list from the provider and shows the models that read images and support a JSON schema. The user can also type a name.
- One found event opens in Apple's event editor, which needs no calendar permission. Several events open as a list. "Add All" asks for permission to add events, but not to read them.
- The prompt and the schema are the same as in `src/lib`. `Tests/Fixtures/web-requests.json` holds the requests of the web app, and `AIRequestTests` lists each intended difference. Change both places when you change the prompt.

## Test

Unit tests run in CI. The UI tests need a simulator with one photo in its library and `src/test/fixtures/sample-event.pdf` in Files under "On My iPhone".

```bash
xcodebuild test -project Calendrino.xcodeproj -scheme Calendrino \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:CalendrinoTests
```

## TestFlight

The first archive must be uploaded once from Xcode by an Admin of the team. After that, `scripts/testflight.sh` builds and uploads a new version.
