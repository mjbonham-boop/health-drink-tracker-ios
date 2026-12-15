# TrackerCore

Dependency-free Foundation models and comparison calculations. Run `swift test`
in this directory on a machine with Swift 5.9 or later. Tests use synthetic data.

## Date and comparison rules

- `DailyEntry.dayKey` is the morning date. Drinks describe the **previous evening**.
- Sleep and overnight scores join to that wake date. Daily HRV, resting heart rate,
  breathing and exercise join by **the same calendar date**, not the previous night.
  Therefore, exercise on that date is a same-day association, not a predictor of
  the sleep that ended that morning.
- Date keys use a Gregorian calendar and an explicit timezone. Parsing returns
  local noon and rejects malformed/impossible dates.
- Zero drinks and more than zero drinks are the two groups. Unknown, negative, or
  non-finite alcohol values are excluded. Fractional positive drinks are included.
- Each metric uses only dates with both a valid drink count and that measurement.
  Missing values remain missing; a measured zero is retained.
- Bars represent the arithmetic mean. Error bars use sample standard deviation
  (`n - 1`). One observation has a mean but no SD. No observations has neither.
  SD describes variability, not confidence or statistical significance.
- Apple and Oura metrics have separate identifiers. Values are never substituted
  between devices. A diary value can override only its exact metric identifier.
- Duplicate diary dates use the last record. Repeated Health snapshots update
  individual finite metrics without erasing independent absent measurements.
  Each date is counted once. Importers must reconcile provenance before making
  snapshots; the comparison code never averages multiple source estimates.

These comparisons describe associations. They do not establish causation, adjust
for medication/time/stress differences, or constitute a clinical risk model.
