# Build and run

This is a native iPhone starter, not an App Store release. The source contains no real diary entries, wearable samples, credentials, or account identifiers. The app starts empty.

## On a Mac

1. Install Xcode 16 or newer and an iOS Simulator runtime. The app targets iOS 17 or newer.
2. Open `HealthDrinkTracker.xcodeproj`.
3. Select the `HealthDrinkTracker` scheme and an iPhone Simulator, then choose **Product → Run**. Manual check-ins and comparisons can be exercised in the simulator; real HealthKit permission/import testing needs an iPhone with available Health data.
4. To run on your iPhone, select the app target's **Signing & Capabilities**, choose your Apple development team, and replace `com.example.HealthDrinkTracker` with an available bundle identifier. Configure an identifier/provisioning profile with the HealthKit capability. No credentials belong in the repository.
5. Select your connected iPhone and Run. Open the app's Health controls, request read access, and import the chosen range. Denied or missing Health data should leave the diary usable.

The checked-in project has no external package dependencies. `TrackerCore` is a local Swift package in this repository.

## Command-line checks

```bash
python3 scripts/validate_project.py
swift test --package-path Packages/TrackerCore
xcodebuild -project HealthDrinkTracker.xcodeproj \
  -scheme HealthDrinkTracker -configuration Debug \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build
```

The package tests also run with Swift 6.0.3 on Linux in Swift 5 language mode. Linux cannot compile SwiftUI or HealthKit; an actual Xcode build is a separate required check.

## Regenerating the project

After adding or removing app source files:

```bash
python3 scripts/generate_project.py
```

Commit the regenerated `.xcodeproj` with the source. The generator uses only the Python standard library and creates deterministic identifiers. It preserves existing Debug/Release build settings and project attributes, including your bundle identifier, development team, signing, version and build number, and keeps an existing shared scheme. It stops without overwriting an unreadable or unsupported project. Run `python3 scripts/test_generate_project.py` to verify preservation on temporary synthetic projects. `project.yml` is an optional starter XcodeGen specification that contains default settings; it does not provide this preservation. The checked-in project and CI use the Python script, so Homebrew/XcodeGen are not required. For updates to an already installed app, see [UPDATING.md](UPDATING.md).

## Automated checks

`.github/workflows/ios.yml` validates the configuration, checks that the Xcode project matches the current source tree, runs the core tests, and builds for iPhone Simulator on a GitHub-hosted Mac. It has read-only repository permissions and requires no signing certificates or secrets. A configured workflow is not evidence of a successful run: check its actual result after pushing.

## Device verification before a beta

- Save, edit, relaunch and delete check-ins, including a recorded zero drinks and an unanswered drinks field.
- Test selective Health permissions, denial, no samples, disconnected devices, app restarts and repeated imports.
- Compare individual imported nights against Health, including an overnight session across a daylight-saving change, gaps, duplicates, multiple watches, and Oura.
- Confirm calendar-day HRV/RHR/exercise/breathing and waking-date sleep are labeled distinctly.
- Confirm exports contain only the user's own selected app data, and that local delete does not delete anything from Apple Health.
- Test notification permission denial and reminder cancellation.
- Check VoiceOver, large text, dark mode, small-screen layout and form validation.

## Before TestFlight or App Store distribution

Choose the final name and bundle identifier, add an app icon and screenshots, supply a public privacy-policy/support URL, complete the App Store privacy questionnaire, review all data/medical claims, and test on real devices. Signing and distribution require the appropriate Apple Developer account and provisioning. The app currently makes wellness comparisons; it must not present those associations as causal findings or clinical treatment advice.

References:

- [Apple: setting up HealthKit](https://developer.apple.com/documentation/healthkit/setting-up-healthkit)
- [Apple: protecting user privacy](https://developer.apple.com/documentation/healthkit/protecting-user-privacy)
- [Apple: Health read permission description](https://developer.apple.com/documentation/bundleresources/information-property-list/nshealthshareusagedescription)
- [Apple: App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)
