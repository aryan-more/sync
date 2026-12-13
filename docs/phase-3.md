# Phase 3 · Personalization and writing profiles

Open **Settings → Personalization** to enable vocabulary corrections, add names and product terms, define replacement rules, and manage Professional and Casual writing profiles.

- [x] Keep owner-scoped vocabulary, correction preferences, replacement rules and samples in SQLite.
- [x] Apply vocabulary to non-raw cleanup previews. The recognizer receives saved terms where the platform supports contextual hints.
- [x] Learn typical sentence length, punctuation and repeated openings from examples the user adds.
- [x] Inspect, edit or delete a sample and reset learned preferences across both profiles.
- [x] Import a newline-separated vocabulary or a Sypha Sync JSON export from the clipboard. Copy a portable JSON export after confirmation.
- [x] Disable personalization without deleting its settings.
- [ ] Verify native vocabulary hints and model adherence on configured devices and accounts.

## Storage and consent

The SQLite v3 migration adds a personalization row per workspace, keyed by the existing user UUID. Updates are validated and transactional. Samples stay on the device. A cloud preview can include the displayed derived hints only when the user selects a writing profile. No recordings or saved transcripts become training examples automatically. The system speech service can receive saved vocabulary if automatic corrections are on. Native support depends on the installed recognizer, including Android 13 or newer for Android recognition hints.

## Files and API

- lib/features/personalization contains the model, workspace-scoped store, settings screen and import/export.
- lib/features/recording and lib/features/ai_cleanup apply vocabulary and optional writing profiles.
- lib/app/app.dart and lib/features/settings/settings.dart expose the route.
- lib/core/local_store.dart migrates the database. Existing transcripts and revisions are preserved.
- backend/app.py accepts up to six short optional writing preferences on POST /v1/cleanup.
- test/personalization_test.dart and test/support/workspace_flow.dart cover learned preferences, data isolation, import validation and the Settings flow.

Profiles can be selected explicitly in the editor. Choosing a profile automatically from another app requires a supported app context. The in-app composer is the next integration point.

## Run

Static analysis, 21 Flutter host tests, five API contract tests and the Android API 36 integration flow passed.

Use the root README instructions. Run `flutter test`, `flutter analyze`, and `python -m unittest backend.test_cleanup -v`. On Android or iOS run `flutter test integration_test/phase_one_test.dart -d <device-id>` for the shared workspace workflow.
