# Health import rules

The app reads each person's authorized HealthKit store on their iPhone. This is
independent of the ChatGPT Health connector used by the original private web
tracker. No raw Health samples, diary entries, credentials, or owner-specific
data are bundled in this repository.

## Read-only access and freshness

- Request read access only to sleep analysis, HRV SDNN, resting heart rate,
  Apple exercise time, and respiratory rate. No HealthKit write permissions.
- Completing the permission sheet does **not** confirm that all requested read
  permissions were granted. HealthKit deliberately does not disclose denial of
  read permission. An empty query can also reflect missing or restricted history.
- Every query uses `HKObjectQueryNoLimit`, preserving exact `Date` timestamps.
  The importer queries each metric independently and reports failures separately.
- This first version refreshes on explicit user action. It does not promise live
  synchronization or background delivery.
- Calendar-day quantities exclude today's unfinished day. Sleep uses completed
  local noon-to-noon windows. **This morning's sleep becomes eligible after noon.**
  The app deliberately waits rather than claiming an unfinished window is complete.
- A completed time window does not prove the wearable has uploaded every sample.
  Refresh again for delayed samples. No missing measurements are filled with zero.

## Device provenance

Apple imports require both an Apple Health source bundle and Watch product or
device metadata. User-entered Health records are excluded. A source key includes
the bundle, device/product, device identifier when available, source version,
and operating system revision. If a metric/day has multiple eligible source keys,
that day is skipped for that metric; there is no arbitrary source selection.

Only the exact Oura bundle `com.ouraring.oura` qualifies for Oura awake time.
Oura is never merged into Apple sleep, HRV, resting heart rate, exercise or
breathing metrics. Oura overnight HRV, overnight resting heart rate, Readiness,
and sleep score remain manually entered. Apple sleep score is also manual in
this app. Neither device's score is estimated from other measurements.

## Measurement definitions

| Metric | Rule |
| --- | --- |
| Apple sleep duration | Sum recorded asleep intervals between the preceding local noon and this date's noon, assigned to the wake-date row. At least 120 recorded sleep minutes required. |
| Apple recorded awake | Sum explicit awake classifications between the first and last asleep interval. Leading/trailing awake records and in-bed records are excluded. |
| Deep/REM | Sum their recorded stages; leave both absent when any sleep is unspecified. |
| Oura recorded awake | Apply the same window and validation rules using only the verified Oura source; store separately. |
| Daily HRV | Mean of individual Apple Watch SDNN samples, in milliseconds, within the same calendar date. Not an overnight HRV metric. |
| Daily resting heart rate | Final timestamped Apple Watch estimate for the same calendar date, in bpm. Do not average repeated estimates. Conflicting final values are skipped. |
| Exercise | Sum exact non-overlapping Apple Watch exercise samples, in minutes. Skip overlapping or cross-midnight samples rather than allocating guessed fractions. |
| Breathing rate | Mean of individual Apple Watch respiratory samples within the same calendar date, in breaths/min. |

Intervals use a Gregorian calendar in the app's selected tracking time zone.
Daylight saving days may have 23 or 25 hours. An extra calendar-day query buffer
includes the whole preceding sleep window. Noon-crossing sleep records are
rejected. Quantity records crossing midnight invalidate the affected dates.

Sleep classifications may not overlap; overlapping in-bed metadata is ignored.
Repeated copies of the same sample UUID are deduplicated. Unclassified gaps are
reported and contribute to neither sleep nor awake totals. These are recorded
measurements, not a claim that every moment of the night was observed.

## Persistence boundary

`HealthKitService.refresh` returns accepted summaries and status messages. It
does not write storage or change subjective/manual fields. The app merges
successful summaries into its local Health cache while retaining previous values
for missing or rejected dates. When a fresh Apple sleep summary has unspecified
stages, previously cached deep/REM values for that same date must be removed so
old stages do not appear alongside new totals. The latest refresh attempt must not be presented
as proof that each cached metric is current.

This beta does not yet propagate deletions from HealthKit through an anchored
query. Revoking read permission also does not delete previously imported local
summaries automatically. Use the app's delete-data control to clear local copies;
then reimport if appropriate. Anchored deletion handling and explicit per-metric
last-success metadata are follow-up work before a wider release.

## Verification

The Foundation-only reducer has tests for overlaps, source ambiguity, missing
data, device separation, sample-level means, final resting-heart-rate estimates,
DST, boundary buffers, and incomplete days. The HealthKit adapter still needs a
signed build and real-device validation for permission changes, device metadata,
delayed uploads, missing data, and large histories.

Apple reference documentation:

- [Authorizing access to health data](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data)
- [HKSampleQuery](https://developer.apple.com/documentation/healthkit/hksamplequery)
- [Sleep analysis values](https://developer.apple.com/documentation/healthkit/hkcategoryvaluesleepanalysis)
- [Source revision metadata](https://developer.apple.com/documentation/healthkit/hksourcerevision)

Personal comparisons describe associations in recorded data. They are not a
diagnosis, a withdrawal-risk assessment, or proof of cause and effect.
