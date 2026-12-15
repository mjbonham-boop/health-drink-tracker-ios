# Validation status

## Performed in this workspace

- Swift 6.0.3 on Linux compiled the Foundation-only TrackerCore package.
- `swift test --package-path Packages/TrackerCore`: **23 tests passed, 0 failures**.
- Tests cover waking-date drinking joins, missing versus zero values, per-metric counts, sample SD, duplicate dates, Codable, strict date parsing, DST, sleep gaps/overlaps, source separation, ambiguous sources, midnight boundaries, current incomplete days, raw-sample HRV averages, exercise overlap rejection, and final RHR estimate selection.
- Swift frontend syntax parsing completed for the iOS sources. This is not iOS SDK typechecking.
- Python project/configuration validation and plist/OpenStep syntax checks passed.
- Repository inspection excludes personal diary records, raw Health exports, private Site identifiers, signing files, and credentials. All unit test records are synthetic.

## Not yet performed

- Xcode iOS simulator build/typecheck (this workspace has no Xcode or iOS SDK).
- Simulator navigation/accessibility/UI tests.
- Physical iPhone installation, Health authorization sheets, permission-denied paths, actual Apple/Oura source metadata, file protection, and notification delivery.
- GitHub Actions execution. A macOS workflow is configured; configuration alone is not a passed run.
- TestFlight upload or App Store submission.

## Device acceptance checklist

1. Build the checked-in Xcode project, select a development team and unique bundle ID, and run on an iPhone.
2. Save a check-in with unknown drinks, then one with 0 and one with >0. Confirm groups and counts differ appropriately.
3. Edit a historical check-in. Verify optional fields can be cleared and other fields survive a Health refresh.
4. Switch tabs/dates with unsaved edits; confirm drafts are retained during the app session. Quit/relaunch only after saving.
5. Deny Health permissions, then grant only one metric; verify truthful status and independent imports.
6. Compare imported dates and sources to the Health app. Test a Watch/device revision change and a daylight-saving boundary.
7. Refresh before noon and after noon. Verify today's sleep window is intentionally excluded before noon and current daily quantities remain excluded all day.
8. Test export, notifications, and delete-all. Export is sensitive; deletion must leave HealthKit data untouched and disable the reminder.
9. Run with larger Dynamic Type and VoiceOver; check long source labels and all chart summaries.
10. Complete privacy, branding, accessibility, and distribution review before inviting external testers.
