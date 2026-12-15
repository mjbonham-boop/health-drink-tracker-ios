# First beta scope

## Intended user

Adults curious about their own drinking, sleep, and recovery patterns. The app supports logging zero or nonzero alcohol without prescribing a drinking target.

## Daily flow

Open check-in → choose waking date → record previous evening's drinks → add optional feelings/device scores → save → inspect comparisons over time.

## First test group

A small private group using their own iPhones and data. Questions to test: Is the date relationship clear? Is the check-in short enough? Do people understand sample counts and missing data? Are the summaries useful after several weeks? Do source exclusions confuse users?

## Next implementation priorities

1. Compile and test on a Mac and physical iPhone; resolve HealthKit source variations.
2. Add end-to-end UI tests for permissions denied, partial imports, edits, export, and deletion.
3. Add export restore and configurable import history.
4. Consider provisional morning sleep display only with clear completeness status.
5. Add direct Oura authorization only after confirming fields, units, source provenance, and terms; never substitute SDNN and Oura overnight HRV.
6. Conduct a private TestFlight beta, then decide whether broader distribution is worthwhile.

No existing private Site, real records, or production database is part of this app or repository.
