# Privacy design for the beta

This document describes the implementation, not a reviewed legal privacy policy.

## Data flow

1. The person explicitly connects Apple Health and chooses read permissions in the system sheet.
2. Raw HealthKit samples are processed in memory. Only source-labelled daily summaries are retained.
3. Manual diary entries and summaries are saved in a protected local Application Support file.
4. Charts and calculations run locally. There is no network client, server, advertising, crash-reporting SDK, analytics, or account identifier.
5. Only an explicit export action writes a portable file to the user's chosen destination.

## Controls

- Every optional diary value can be left blank or cleared by editing its day.
- Delete-all removes the app's local diary and imported summaries and cancels the reminder. It does not delete Apple Health records or previously exported files.
- Health read access is managed in Apple's settings. Revoking access does not automatically erase readings previously imported; use delete-all to clear them.
- Notifications use generic text and do not expose drinking or health results.
- The local store uses complete file protection and is excluded from backup. No restore function is implemented yet. Export before deleting the app or changing phones.
- Exports can be sensitive. The app warns before offering the system file exporter.

## Release review still needed

Confirm App Store privacy responses against the final binary, required-reason API declarations, permission behavior, retention policy, support contact, regional drink definitions, and physical-device data protection. Reassess this document before adding cloud sync, Oura OAuth, error reporting, analytics, or any third-party SDK.
