# Flow Echo Beta V0.1

## Version

- versionName: 1.0.0
- versionCode: 2
- Build date: 2026-12-06
- APK SHA-256: `dc450ac15cfa7c30ed0f8e4eb9fcdfc7b30aeebb6f8af452e6880efde213676d`

## Changes

- Added CSV export for state snapshots, study segments, corrections,
  notification decisions, and recovery attempts.
- Added user-triggered export and sharing only.
- Disabled automatic cloud polish requests in the Beta build.
- Added a five-scenario demo selector.
- Added a 28-day, 28-segment simulated demo dataset with corrections,
  recovery attempts, and L2 notification records.
- Added integration tests for seeded fingerprint and weekly-review flows.
- Fixed large-font truncation in the settings page.
- Fixed demo scenario switching leaving the home page in a loading state.
- Added calibrated demo profiles that enter all five target states within the
  initial 12 sensor windows.

## Known Issues

- All physiological signals are simulated. The app is not a medical device.
- The fingerprint model is a local demonstration model, not a clinical model.
- The release APK is for internal testing only and is not distributed publicly.

## Data And Privacy

- CSV files are created only after the user taps the export button.
- No raw database or CSV data is uploaded automatically.
- Demo records use the `data_source = simulated` field.
- Demo records use the `demo_` prefix and can be removed from the debug page.
