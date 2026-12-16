# Daily Balance — iPhone beta

A private daily journal connecting the previous evening's drinking with sleep, recovery, mood, and energy. **Working title; not an App Store release.** This is a new, clean project with no personal diary data, Health exports, account identifiers, or credentials.

## What is implemented

- SwiftUI check-in, date-based history editing, and optional manual Apple/Oura scores.
- Read-only HealthKit import of Apple Watch sleep/awake/deep/REM minutes, daily HRV SDNN, final daily resting heart rate, exercise minutes, and respiratory rate.
- Separate Oura awake time from verified `com.ouraring.oura` samples; Oura scores and overnight HRV/RHR stay manual.
- Individual bar charts comparing **0 drinks** with **>0 drinks**, including sample SD and counts, for all 18 metrics; all-time/90-day/30-day filters.
- Selectable XY scatter plots for previous-evening drinks or any metric versus another metric, with same-date pairs and Pearson correlation when supported by the data.
- Explicit PDF report export with all 18 bar comparisons and the selected scatter plot/date range; JSON export remains the full-record backup copy.
- A single optional 9 AM local reminder with neutral notification text.
- Protected on-device JSON storage, explicit JSON export, and delete-all controls. No backend, sign-in, ads, third-party SDKs, or analytics.

## Open and run

Already running the app? See [docs/UPDATING.md](docs/UPDATING.md) for GitHub/Xcode updates, keeping saved records, using scatter plots/PDF export, and TestFlight.

For the first build, see [docs/BUILD.md](docs/BUILD.md). Open `HealthDrinkTracker.xcodeproj` on a Mac with Xcode, choose your Apple development team and a unique bundle identifier, and run on your iPhone. The local `TrackerCore` package has no external dependencies.

Device signing and HealthKit entitlements require setup in your Apple developer account. Simulator builds can validate the UI but cannot substitute for physical-device Health permissions and import testing. The checked-in CI workflow builds for the iOS simulator and runs the core tests on macOS.

## Date and measurement rules

- A check-in's date is the **waking date**; drinks describe the **previous evening**. For example, drinks entered for January 12 describe the evening of January 11.
- Apple sleep uses the preceding local noon to the waking date's noon. Only completed windows are imported in this beta, so today's sleep is not imported before noon. Gaps are not counted as sleep or awake; overlapping or ambiguous sources are excluded. These are recorded intervals, not proof that all device data has synced.
- HRV, resting heart rate, breathing rate, and exercise are **same-calendar-day** measurements. Today is excluded. They are not overnight metrics.
- Tracking uses the device time zone at first launch and keeps it fixed for consistent history, including travel. Calendar arithmetic handles daylight saving changes.
- Apple HRV is the average of individual SDNN measurements in milliseconds; Oura overnight HRV remains a separately entered metric. Never compare them as if they were the same measurement.
- HealthKit privacy prevents an app from distinguishing some denied reads from absent data. An import with no usable samples retains prior readings and reports the limitation. Clearing this app's data does not revoke Health permissions or delete Apple Health data.
- Proprietary scores are entered manually; no scores are inferred. Source-label and exclusion details: [docs/HEALTH_IMPORT.md](docs/HEALTH_IMPORT.md).

## Statistics

Each chart uses only dates with both a recorded drink count and a value for that metric. Missing drinks are not zero. Means and **sample SD (n−1)** are computed separately for the two groups. A single observation has a mean but no SD. Scatter plots pair the selected values by recorded date, without requiring drinks for metric-versus-metric comparisons. Pearson r requires at least three paired dates and nonconstant values on both axes. Device sources remain separate. SD describes day-to-day variation, not statistical significance or a confidence interval. This observational journal does not establish causation, diagnose illness, or predict alcohol withdrawal.

## Privacy

Records are stored in Application Support with complete file protection and excluded from device backups. There is no automatic cloud sync. Export before uninstalling or changing phones; JSON restore/import is not yet implemented. Exports include sensitive information and leave the app only through the user's explicit file-export action. The app never modifies HealthKit records. See [docs/PRIVACY.md](docs/PRIVACY.md).

## Beta limitations and release gates

- iOS SDK compilation, simulator UI checks, signing, and real-device HealthKit tests must pass before distributing to testers. See [docs/VALIDATION.md](docs/VALIDATION.md) for actual checks performed.
- Refresh is user-initiated and limited to the last 90 days. No background sync, automatic score import, Oura API connection, account sync, or full historical migration.
- Source checks are deliberately conservative; hardware/software changes can leave dates blank pending review.
- Unsaved drafts survive tab/date navigation during the current session, but must be saved before quitting the app.
- Before TestFlight: confirm standard-drink guidance for intended regions, accessibility on device, privacy disclosures, app name/icon, support contact, consent wording, data export/restore policy, and App Store requirements.

## Development

```sh
cd Packages/TrackerCore
swift test
```

```sh
python3 scripts/test_generate_project.py
python3 scripts/generate_project.py
python3 scripts/validate_project.py
```

Project generation is deterministic and preserves existing Debug/Release build settings, signing, bundle ID, version/build, project attributes, and the shared scheme. The Xcode project is included, so XcodeGen is optional; `project.yml` is a starter specification and does not preserve local settings. Run tests and re-generate after adding Swift source files.

## Ownership

No open-source license is granted by this starter. Keep the repository private until the owner decides how to license and distribute it.

## Platform references

- [Apple HealthKit](https://developer.apple.com/documentation/healthkit)
- [Health data authorization](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data)
- [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)
- [TestFlight](https://developer.apple.com/testflight/)
