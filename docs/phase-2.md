# Phase 2 · Intelligent transcription and cleanup

Open a transcript, select **Polish**, choose an output style and intensity, then select **Generate preview**. The panel shows the raw transcript, current draft when different, and proposed rewrite. **Apply** updates the editor. **Undo polish** restores each preceding draft in reverse order, including after save and reopen. The editor confirms before undo replaces subsequent manual edits.

## Checklist

- [x] Local Raw and Clean output with punctuation, capitalization, filler removal, obvious stutters, explicit weekday corrections, and explicit paragraph and list cues.
- [x] Cloud Clean, Professional, Casual, Concise and Detailed styles with Light, Standard and Strong intensity.
- [x] Before/after comparison, explicit apply and persistent undo.
- [x] Explicit disclosure and preview action before sending a draft to a configured provider.
- [x] Authenticated API, request validation, rate limits and recoverable failures.
- [ ] Verify the five cloud styles and meaning preservation with a real model and hosted account.

Local cleanup is conservative and English-oriented. Cloud cleanup asks the model to preserve names, dates, numbers, negations and uncertainty. Its semantic behavior depends on the configured model. Users can inspect and edit the result before saving.

## Files and data

| Path | Responsibility |
| --- | --- |
| lib/features/ai_cleanup/ | Local cleanup, replaceable cloud client and preview dialog |
| lib/features/recording/studio.dart | Compare, apply, undo and save from the editor |
| lib/app/providers.dart and lib/features/authentication/ | Keep the OIDC access token in memory and clear it on sign-out |
| lib/core/local_store.dart and lib/features/history/transcript.dart | SQLite v1-to-v2 migration and revision storage |
| backend/app.py | Authenticated FastAPI endpoint and Chat Completions adapter |
| test/, integration_test/ and backend/test_cleanup.py | UI, local storage and API contract tests |

SQLite v2 adds a JSON undo stack to each transcript. Saving updates the text and stack in one transaction. Existing rows migrate with empty stacks and keep their original text. The gateway does not persist transcripts.

## Cloud configuration

Raw and local Clean work immediately. Configure the gateway and model provider to enable cloud output for both guest and signed-in workspaces. The OIDC settings apply to optional hosted sign-in.

| Variable | Value |
| --- | --- |
| OIDC_USERINFO_URL | HTTPS UserInfo endpoint from the same issuer configured in Flutter |
| SYPHA_ALLOWED_SUBJECTS | Comma-separated OIDC subject IDs allowed to run cloud cleanup |
| SYPHA_MODEL_URL | Full OpenAI-compatible Chat Completions URL, including the path |
| SYPHA_MODEL | Provider model ID |
| SYPHA_MODEL_API_KEY | Provider key stored on the server. A loopback model may omit the key. |

From the repository root with Python 3.11 or later, install and run the gateway.

```sh
python -m pip install -r backend/requirements.txt
python -m uvicorn backend.app:app
```

Expose the gateway behind HTTPS with a 128 KiB request-body limit and ingress rate limits. The gateway applies a per-account limit within each worker. Set the Flutter build value SYPHA_CLEANUP_URL to the full HTTPS URL ending in /v1/cleanup. Keep provider credentials server-side.

POST /v1/cleanup accepts a workspace credential and JSON with text, style and intensity. It returns JSON with text. The gateway sends draft text and formatting instructions to the model. Hosted session tokens go to the identity provider for verification. Model provider retention follows the deployment's provider settings.

## Verification and next phase

Static analysis passed. All 18 Flutter host tests, four FastAPI contract tests, and the Android API 36 device integration test passed. The device test exercised the real local cleanup, SQLite and clipboard with scripted speech input. The cloud contract uses test responses because the workspace has no configured issuer or model.

```sh
flutter analyze
flutter test
flutter test integration_test/phase_one_test.dart -d <device-id>
python -m unittest backend.test_cleanup -v
```

On a configured test account, compare source and preview for every cloud style. Include negation, names, quantities, an unfinished thought, a self-correction and a list. Confirm that output preserves facts and each transformation can be undone after saving. Phase 3 adds vocabulary, replacement rules and opt-in writing profiles.
