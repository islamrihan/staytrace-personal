# StayTrace — personal iPhone app

Private, on-device reconstruction of country observations from photo dates and GPS.

Use a selected period or enable **Entire photo library — all dates**. Full photo access must be allowed by the user. Missing dates/GPS and uncertain boundaries remain unresolved. Photos do not prove continuous residence or immigration eligibility.

## Build from Windows using GitHub

Open **Actions → Build iPhone app (free personal testing) → Run workflow**. Download the StayTrace-iPhone artifact after a successful run. It contains an unsigned IPA for personal signing/installing through AltStore Classic. No Apple signing credentials or photos are needed by the workflow.

See [the step-by-step personal setup guide](docs/IPHONE_PERSONAL_SETUP.md). Free-account installations need refreshing before seven days. Personal iPhone installation, scanning and CSV/evidence export have been confirmed by the user. CI checks the core evidence engine and fresh/saved-data startup before compiling each iPhone build. Consecutive same-country observations now form one range until another country is observed; gaps over 30 days are flagged rather than split. Unresolved photos remain unassigned. Manual corrections and split records are preserved. Date ranges do not confirm continuous presence.

## Privacy

This repository contains code and geographic data only. No photos, travel results, accounts, telemetry or backend services. All personal photo processing runs on the phone. Never upload photo copies, CSV exports, JSON evidence backups or Apple credentials here.

## Tests

Run `flutter pub get`, then `dart test test/core_test.dart test/file_observation_test.dart` and `flutter analyze lib test`.

Original code: MIT. Geographic data: Natural Earth public domain. See [third-party notices](docs/THIRD_PARTY_NOTICES.md).
