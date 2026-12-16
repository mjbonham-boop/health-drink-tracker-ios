# Updating your existing app

GitHub stores your source code. Xcode builds that code and updates the app on your iPhone. Pushing a change to GitHub does not update the installed app by itself.

## Keep your saved records

- Save any open check-in. In **Settings → Export my records as JSON**, save a private copy of your records before updating.
- Open the same local project you already tested. Keep its existing **Bundle Identifier**, development **Team**, signing settings, and HealthKit capability. Do not replace your identifier with the starter's `com.example.HealthDrinkTracker`.
- Use Xcode's **Run** to update the existing app on the same iPhone. **Do not delete/uninstall the app or use “Delete all local records.”** A normal update with the same app identity keeps its local data container.
- This change adds charts and a report; it does not change the saved JSON format or require a data migration. JSON export remains the full-record backup copy. The app cannot yet import that copy, and its local records are excluded from device backups.

## Edit, test, and save a change

Use a separate branch for each change. A branch is a working copy of your code history, so you can review the change before adding it to `main`.

1. In GitHub Desktop, open the existing repository, **Fetch origin**, then **Pull origin** if offered. Save or commit any local edits first. Create a branch such as `feature/trends-report` from your current `main`.
2. Open `HealthDrinkTracker.xcodeproj` in Xcode. Edit the Swift files and save them. Screens live in `iOS/Views`; calculations and their tests live in `Packages/TrackerCore`.
3. If the update arrives as a patch file, apply it from Terminal in your existing repository while on the new branch. First check it, then apply it:

   ```sh
   git apply --check /path/to/update.patch
   git apply /path/to/update.patch
   ```

   Replace the example path with the patch's actual location. If the check fails, keep your local edits and inspect the conflicting files; do not force a reset. A source-only patch can leave your local Xcode project settings intact, then the generator below adds the new source files.
4. After adding or removing an app source file, run these commands from the repository folder:

   ```sh
   python3 scripts/test_generate_project.py
   python3 scripts/generate_project.py
   python3 scripts/validate_project.py
   swift test --package-path Packages/TrackerCore
   ```

   The Python generator preserves existing Debug/Release build settings and project attributes, including bundle ID, team, signing, version, and build number. It also keeps an existing shared scheme. It stops without overwriting an unreadable project or an unsupported target/configuration layout. Review the project diff after regeneration. The optional `project.yml` contains starter defaults; running XcodeGen from it does **not** provide the same preservation.
5. In Xcode, select the `HealthDrinkTracker` scheme and an iPhone Simulator. Choose **Product → Build** (Command-B), then **Product → Run** (Command-R). The command-line simulator build is in [BUILD.md](BUILD.md).
6. Select your connected iPhone and Run. Confirm your old records remain, enter a synthetic test record if useful, and check the new charts/export. Real Health permissions and imported values need a device check.
7. In GitHub Desktop, review the changed files, enter a clear commit message, **Commit**, and **Push origin** or **Publish branch**. Include new Swift files, tests, and the regenerated project. Keep personal JSON/PDF exports and signing credentials out of Git.
8. On GitHub, open a pull request, inspect the changes, and wait for the macOS build/tests in **Actions** to pass. Merge the reviewed change into `main`. Switch your local copy back to `main`, Fetch/Pull, and run the merged version in Xcode.

For a small text edit, GitHub's pencil button can create a branch and pull request directly. Pull the resulting commit into your local copy before testing in Xcode. Avoid editing the same file independently in both places before pulling.

## Use the new Trends controls

- Choose **All time**, **90 days**, or **30 days**. The shorter ranges include today and use the app's fixed tracking time zone.
- **Bar comparisons** keeps all 18 metrics, comparing **0 drinks** with **>0 drinks**. Each bar is the mean; whiskers show ±1 sample standard deviation (SD), which describes day-to-day variation. Counts can differ by metric. One observation has a mean but no SD.
- Switch to **XY scatter** and choose the horizontal and vertical axes. Use previous-evening drinks or any supported metric against a different metric—for example, drinks versus Apple sleep minutes, or exercise minutes versus mood. Apple and Oura measurements remain separate choices.
- Each dot uses two available values from the **same recorded date**. For January 12, the drinks value describes January 11 evening; sleep belongs to the January 12 waking date; daily HRV, resting heart rate, exercise, and breathing belong to January 12. Metric-versus-metric plots do not require a drink count. Blank values remain missing, never zero.
- **Pearson r** describes how closely the paired values follow a straight-line relationship, from −1 to +1. It is shown only with at least three paired dates and variation on both axes. The paired count is shown; an unavailable correlation is explained. A pattern is an association, not evidence that one measurement caused another.

## Export a PDF report

In **Trends**, select the date range and scatter axes, then tap **Export PDF report** (or the export toolbar button). Choose a destination in the file picker.

The multipage report contains **all 18 bar comparisons** with group means, sample SD and counts, plus the **currently selected scatter plot** and its paired count/correlation for the **selected date range**. It reports missing or insufficient data instead of inventing values. The PDF contains sensitive health summaries but excludes diary notes. It is a readable report; use the separate JSON export to retain the full record data.

## Version, build, and TestFlight

| Xcode field | Purpose | Example |
| --- | --- | --- |
| Version (`MARKETING_VERSION`) | User-facing release number | `0.2.0` for a new feature release |
| Build (`CURRENT_PROJECT_VERSION`) | Identifies a particular upload | `2`, then `3` for its next test build |
| Bundle Identifier | Identity of the existing app | Keep your already configured identifier |

Ordinary local Build/Run does not require a version bump. When preparing a new uploaded build, increase **Build**; change **Version** when preparing a new release. Set them on the app target's **General** tab and check both Debug and Release settings. These source changes do not automatically bump either number.

After local tests and the device checks in [VALIDATION.md](VALIDATION.md) pass:

1. Keep the existing app identifier and signing team. For a first TestFlight upload, complete the app's distribution setup and App Store Connect record; TestFlight distribution requires Apple Developer Program membership. Complete the remaining beta release requirements in [BUILD.md](BUILD.md).
2. Select a device destination such as **Any iOS Device (arm64)**, then choose **Product → Archive**. A simulator destination cannot produce an iOS distribution archive.
3. In Xcode's **Organizer → Archives**, validate the archive, resolve any issues, then choose **Distribute App → App Store Connect** to upload. Xcode labels can vary by version. **TestFlight Internal Only** restricts that build to internal tester groups.
4. Wait for processing in **App Store Connect → your app → TestFlight**. Complete the requested test information and export-compliance answers. Add the build to an internal tester group; external testing also requires Apple's beta review where requested.
5. Install the offered update through TestFlight and recheck the saved records, charts, PDF, and Health import. Future updates repeat the upload process with a new build number.

Apple's current instructions:

- [Preparing your app for distribution, including version and build](https://developer.apple.com/documentation/xcode/preparing-your-app-for-distribution)
- [Distributing your app for beta testing and releases](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases)
- [Uploading builds to App Store Connect](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/)
- [TestFlight overview](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/)
- [Inviting external testers](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/)
