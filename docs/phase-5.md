# Phase 5 · Custom voice modes

Open **Modes** to select one of ten templates. Create a mode from scratch or use **Duplicate** from a template's menu. A mode can set its name, description, icon, recognition language, speech provider preference, writing model profile, instructions, cleanup intensity, action, format, vocabulary and optional command shortcut.

The recorder reads the selected mode when capture begins and keeps it through pauses. Vocabulary feeds the system recognizer where supported. **Prefer on-device** requests offline recognition through the native speech service. Some Android services fall back to their regular recognizer. This option is a preference, and Phase 11 covers strict local-only operation. The composer loads the mode's action, format and writing instructions. Cleanup preview uses its intensity and preferred spelling. A command shortcut selects the mode and opens the recorder, which still requires a microphone tap.

## Checklist

- [x] Ten templates with distinct recorder and composer settings.
- [x] Create, edit, select, duplicate, delete, share and import/export modes without code.
- [x] Keep custom modes and active selection in owner-scoped local persistence.
- [x] Authenticated upload and download with ownership, conflict checks and safe retry.
- [ ] Verify mode-specific output and cross-device synchronization against a deployed account and model.

## Files, storage and setup

| Path | Responsibility |
| --- | --- |
| lib/features/modes/ | Mode settings, templates, editor, clipboard import/export, sharing and sync |
| lib/features/recording/ and lib/features/writing_assistant/ | Apply mode settings in the existing recording and writing flows |
| lib/core/local_store.dart | SQLite v4 migration for mode libraries and last synced revisions |
| backend/app.py and backend/mode_sync.py | Gateway endpoint POST /v1/modes/sync and server snapshot storage |

To enable mode sync, set SYPHA_MODE_DATABASE on the gateway to a writable persistent SQLite file and build the app with the HTTPS SYPHA_MODE_SYNC_URL ending in /v1/modes/sync. Use the same account or link the same guest workspace on each device. A stale revision cannot overwrite a newer upload. Downloads replace the local library only after confirmation. A repeated upload of identical content returns the existing revision.

The SQLite fallback uses a persistent volume on one host. See the [production gateway guide](production.md) for shared PostgreSQL storage. Set the HTTPS gateway request-body limit to 512 KiB for mode exports. Users can upload manually or enable automatic mode sync in [Privacy & offline](phase-11.md).

For writing model selection, set SYPHA_MODEL_PROFILES to a server-side JSON map of profile aliases to model IDs. Supply an alias in the desired mode's **AI model profile** field. The provider URL and credential remain configured on the gateway.

Use the root run commands. Test with `flutter analyze`, `flutter test`, `python -m unittest backend.test_cleanup -v`, and `flutter test integration_test/phase_one_test.dart -d <device-id>`.

Static analysis, 25 Flutter host tests, eight API tests and the Android API 36 integration test passed.
