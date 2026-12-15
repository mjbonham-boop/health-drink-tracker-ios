# Project guidance

- This is a clean standalone iPhone app. Never add real diary records, raw Health exports, personal spreadsheets, account identifiers, credentials, or the original private Site source snapshot.
- Use native SwiftUI and HealthKit. Health data stays on-device unless the user explicitly exports it.
- Diary dates are waking dates. Drinks refer to the preceding evening; daily HRV/RHR/exercise/breathing belong to that same calendar day, not the preceding night.
- Preserve missing values as missing. Keep Apple and Oura separate. Do not estimate proprietary device scores.
- Compare available paired observations only; use sample standard deviation (n-1). Associations are not causal claims.
- Run the core package tests and an unsigned iOS simulator build before release. If Xcode is unavailable, report that limitation explicitly.
- Keep the repository private unless the owner explicitly asks otherwise.
