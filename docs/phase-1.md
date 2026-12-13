# Phase 1 implementation and acceptance

## Scope and sequence

Phase 1 delivers foreground voice typing in a local workspace. The wide layout uses the Sypha Sync sidebar, toolbar, editorial empty state and command dock. Phones use a navigation drawer and an on-demand search field. “All calls” is the history destination. The account chip displays the active workspace.

The command dock supports `record`, `home`, `settings`, `all calls` and transcript search. Opening the recorder leaves the microphone off until the user taps it. Import accepts a UTF-8 text transcript up to 1 MB and opens it for review. Audio-file import, calendar joining, generated assistant answers, Insights and Knowledge Base belong to later work.

## Implementation checklist

- [x] Explain capture, speech-service processing and transcript retention during onboarding.
- [x] Create and restore a local guest. Offer hosted email/social sign-in when OIDC is configured.
- [x] Request platform permissions on an explicit microphone action. Surface denial and unavailable services with a retry and manual editor.
- [x] Capture live partial and final speech through a replaceable transcription interface.
- [x] Start, pause, resume, stop and discard. Keep segment boundaries and active recording time.
- [x] Stop capturing on app backgrounding and handle native interruption/error callbacks. Resume requires a tap.
- [x] Edit, copy and explicitly save. Preserve the original recognition separately from the edited text.
- [x] Persist owner-scoped history and theme, search locally and reopen for editing.
- [x] Add migration, unit, widget, native API contract and device integration coverage.
- [ ] Verify the native recognizer returns spoken words into the editor and confirm recovery during an actual call interruption.

## Files and boundaries

| Path | Responsibility |
| --- | --- |
| `lib/main.dart`, `lib/app/` | ProviderScope, bootstrap and retry, GoRouter, theme tokens, responsive navigation, shortcuts and local commands |
| `lib/features/onboarding/`, `authentication/` under features | Consent copy, guest entry, optional OIDC authorization-code exchange and UserInfo verification |
| `lib/features/recording/` | System speech adapter, segment state machine, lifecycle handling, live preview and editor |
| `lib/features/history/`, `settings/` under features | Transcript model, search results, recent calls, workspace and appearance settings |
| `lib/core/local_store.dart`, `assets/migrations/001_foundation.sql` | Versioned SQLite schema, transactions and user isolation |
| `android/`, `ios/` | Native runners, permission declarations, auth redirects, app icons and mobile build configuration |
| `test/`, `integration_test/` | Deterministic speech input for tests, SQLite, OIDC contract, UI and device flows |
| `pubspec.yaml`, `pubspec.lock`, `analysis_options.yaml` | Dependencies, resolved versions and lint configuration |

Riverpod injects the speech and identity providers and the store. A recording controller owns one capture attempt at a time. Each segment replaces partial hypotheses with the latest recognized words. Pausing waits briefly for the recognizer's final result. A generation counter rejects callbacks from an earlier segment. The editor keeps its draft on a failed save.

The native speech service handles audio capture. Raw audio files are never written by the app. Platform recognition may require a network connection and may end a segment after silence. Users can resume into the same draft. This phase supports short, foreground dictation. Saving, editing, history and search work offline.

## APIs and database

The production speech adapter uses the Android and Apple system recognizers through `speech_to_text`. Optional account sign-in uses AppAuth with PKCE, the issuer's discovery/authorization/token endpoints and HTTPS UserInfo. Sign-in tokens exist only in memory. A signed-in user authenticates again after a cold launch. The app stores an issuer-scoped subject identifier for ownership. Guest history is shared by people using guest mode on the same device.

Schema v1 creates users, user settings, audio-session metadata and transcriptions. User, session and transcript IDs are UUIDs. The owner and update-time index serves history. Transcript saves and audio-session inserts share one transaction. Repeating a save with the same transcript ID updates the existing entry. Cross-owner updates cannot reuse that ID. App data lives in platform-private storage and relies on the OS for device protection. Unsaved drafts exist in memory.

Phase 1 needs no project-hosted server. FastAPI, cloud AI credentials, PostgreSQL, Redis and synchronization enter the implementation as their phases require them.

## Device acceptance

### Verification results

| Check | Result |
| --- | --- |
| Static analysis and Android debug build | Flutter analyzer passed. The regular app builds from `lib/main.dart`. |
| Host regression suite | 13 passed on Flutter 3.35.5. Covers recording, storage, OIDC contracts and phone/tablet widget flows, including search and navigation history. |
| Android API 36 native integration | Passed. Verified guest capture with scripted speech, copying, editing, SQLite reopen, search and navigation to settings. |
| Live Android speech | The native recognizer entered the listening state. The emulator disconnected during virtual microphone injection, before a transcript could be verified. |
| iOS build and device run | Pending a macOS/Xcode host. |
| Hosted account sign-in | Contract tests passed. Live email/social login requires a configured OIDC issuer and public client. |

### Manual checks

Use a fresh install or the device's permission settings to test both denial and grant. Speak a phrase with a known expected result and record the device, OS, language and speech service used.

| Check | Expected outcome |
| --- | --- |
| Enter as guest, open the recorder | No microphone indicator or permission prompt before tapping the microphone |
| Deny capture, then grant in Settings | Actionable permission feedback, manual editing available, next requested recording starts |
| Dictate, pause, resume, then stop | Live preview when supported, timer excludes the pause, final segment is appended once |
| Receive a phone call or background the app | Capture stops, preview remains, returning does not start the microphone |
| Disconnect during dictation | Local recognition works when supported, otherwise a recoverable error leaves the draft intact |
| Edit, copy, save, force-quit and reopen | Clipboard matches the edit, history shows one durable entry |
| Configure OIDC, cancel once and sign in with two accounts | Cancel returns to onboarding, each account can access only its own local history |

Run commands and platform setup are in the root README. The next phase adds optional intelligent cleanup, styles, raw/polished comparison and undo after this gate passes. Phases 3–12 retain their order and acceptance criteria in PLAN.md.
