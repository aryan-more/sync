# Phase 11 · Privacy and offline operation

Open **Settings → Privacy & offline** to switch to local-only operation, change retention, record a clip for later, export the workspace, or explicitly delete it.

| Operation | Where it runs |
| --- | --- |
| Dictation with local-only or online speech disabled | Installed Android or iOS on-device recognizer. If the current language's recognizer is unavailable, use typing or record a clip for later. |
| Record offline | Capture in the foreground. Finished clips wait in the local encrypted queue. |
| Transcribe a queued recording | Explicitly send the clip to the configured speech gateway, or opt into processing when the app starts or resumes. |
| Dictionary, replacement rules, modes, history and rule-based cleanup | Local workspace. |
| On-device AI cleanup | Optional in **Polish transcript** when the system Foundation Models service is available on a compatible iOS device. Review and apply the preview. |
| Cloud writing, speech, embeddings, sharing and sync | Online, configured, authenticated, and subject to the workspace privacy switches. |

## Storage and synchronization

- Queued audio is encrypted with AES-256-GCM and bound to the workspace and clip identity. Its key lives in Android encrypted preferences or the iOS Keychain. A recording uses app-private staging while the recorder is open. Completed clips replace staging with encrypted records. Android app backup is disabled. The operating system protects the app's other local SQLite records.
- Queued audio expires after 7 days by default. Transcript expiration is optional. Decreasing either limit prompts for confirmation before deleting older records. A successful queue job commits the transcript and deletes the clip together.
- Mode sync is opt-in. It uses the saved revision and last synchronized copy to detect whether only one side changed. In a conflict, each device retains its library. Export the local modes before explicitly downloading the latest account copy.
- Export produces JSON for the current workspace. It includes queued clip metadata and excludes audio bytes, embeddings and credentials. Share only to a destination you trust.
- Workspace deletion clears local content and cancels pending local reminders. When the gateway is configured, the confirmation also offers deletion of this account's gateway rows. Hosted identity accounts and records already created at external providers are managed with those providers.

## Deployment and acceptance

Set `SYPHA_PRIVACY_URL` to the HTTPS gateway's `/v1/privacy/delete`. Mode sync and speech use the endpoints from [Phase 5](phase-5.md) and [Phase 7](phase-7.md). Access tokens stay in app memory for the current session. The gateway encrypts its connector tokens and uses TLS for upstream calls.

This phase drains jobs while the app is running or resuming. A terminated app cannot process recordings. Test installed offline language packs, retention, queue replay after connectivity returns, and the optional iOS model on physical devices with the intended providers.

The Android integration checks exercised the native SQLite workspace flow, clipboard, and secure storage key reuse. The Flutter tests verify account scoping, encrypted clip tamper detection, queue completion and mode conflicts. Gateway tests verify confirmed data deletion.
