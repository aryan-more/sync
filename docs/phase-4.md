# Phase 4 · Writing assistant

Open **Home → Writing assistant**, or type **write** in the workspace command bar. Use **Dictate instruction** to tell the assistant what the draft should say, or type the instruction. The recorder asks before using the microphone and returns approved text to the composer. To rewrite part of an existing transcript, select text in its editor and choose **Rewrite selection**.

## Checklist

- [x] Separate intent-based composing from transcription and from edits to existing text.
- [x] Generate messages, emails with subjects, WhatsApp and SMS drafts, social posts, documents, meeting summaries, tasks and professional responses.
- [x] Rewrite, make professional or friendly, shorten, fix grammar, explain simply, translate, summarize, improve clarity, expand and continue writing.
- [x] Offer optional output translation, up to three draft versions, and an explicit creative rephrasing toggle.
- [x] Review and edit versions, copy or open the native share sheet, and replace selected text with an undo record.
- [x] Reuse the existing authenticated gateway and allow an explicitly selected writing profile.
- [ ] Verify output quality with a configured account and model on representative real requests.

## Data and API

The composer keeps source text and editable draft versions in memory. Applying a rewrite to a selection uses the transcript's existing SQLite undo stack when saved. Phase 4 adds no database migration.

POST /v1/write accepts text, action, format, language, versions, creative, and optional preferences. It returns a validated drafts array of title/body pairs. The gateway requires creative mode for expansion or continuation. It also validates language selection for translation and rejects truncated, malformed or duplicate model responses. Sharing opens the system chooser so the user can pick a destination. App-specific formatting does not send anything automatically.

The main files are lib/features/writing_assistant, lib/core/draft_gateway.dart, the recorder and workspace routes, and backend/app.py. The mobile UI uses the existing palette and state patterns. The native share controls use Share Plus.

## Run and verify

Static analysis passed, along with 22 Flutter host tests, seven API contract tests and the Android recorder-to-composer integration test. The model contract was exercised with test responses.

Follow the [gateway setup](phase-2.md) and use the same OIDC account. The app derives /v1/write from SYPHA_CLEANUP_URL by default. Set SYPHA_WRITE_URL explicitly for gateways that use a path prefix or a separate endpoint.

```sh
flutter pub get
flutter analyze
flutter test
flutter test integration_test/phase_one_test.dart -d <device-id>
python -m unittest backend.test_cleanup -v
```

With a configured model, try “Tell Rahul that the meeting has been moved to tomorrow and ask him to bring the presentation.” Choose Email, generate two versions, inspect their subjects and bodies, edit one, then open the share sheet. Verify that grammar and tone edits preserve facts when creativity is off, translation uses the requested language, and a selection rewrite leaves surrounding text unchanged.
