# Phase 8 · Context-aware writing

The **Knowledge base** stores notes, project vocabulary, imported text and selected image text in user-owned workspaces. Each entry can have a project label and expiration. Selecting a workspace limits lookup to that workspace. Expired entries stay visible for review and editing in the library and cannot be reused in a draft until their expiration changes.

In the writing assistant, use **Add context** to search notes and previous transcripts, explicitly read the clipboard, or select a file. The picker shows the extracted text before attaching it. The first attachment sets the context workspace for subsequent attachments in that draft. Each chip can be opened again or removed. The composer stops if a source expires before generation.

- [x] Searchable notes, transcript excerpts and project-specific vocabulary.
- [x] Workspace-scoped context, expiration and explicit previews.
- [x] Clipboard access only after the user presses **Read clipboard**.
- [x] Explicit text-document and PNG/JPEG imports.
- [x] On-device Android and iOS OCR channels.
- [x] Selected-text rewriting with an optional typed or spoken editing request.
- [ ] Run iOS OCR on a macOS/Xcode device host and verify contextual generation on a configured provider.

Text imports and OCR previews use up to 4,000 characters. Android uses bundled ML Kit for Latin text. iOS uses Vision. Other apps can provide context through content explicitly copied or selected by the user. The app does not monitor the screen or clipboard. Active voice modes continue to set the target format and writing instructions.

## Files and data

SQLite v7 adds context workspaces and context entries, with UUIDs, owner/workspace constraints and an expiration index. Context entries store extracted text and a source label. Images stay in the system file selection path and are read only for OCR.

- lib/features/context contains local storage, relevance ranking, workspace management, file selection and the context picker.
- lib/features/writing_assistant attaches approved sources and accepts a spoken editing request.
- MainActivity.kt and AppDelegate.swift provide native OCR.
- The writing gateway validates up to three sources with up to 4,000 characters each. Sources are evidence in the model request and carry no action permissions.

## Run and verify

Use the optional Phase 2/4 gateway settings for generation. Local notes, OCR and transcript search work without a signed-in model account. Check the Flutter and API suites and run the Android workspace and selected-image integration tests.

```sh
flutter analyze
flutter test
flutter test integration_test/phase_one_test.dart integration_test/selected_image_test.dart -d <device-id>
python -m unittest backend.test_cleanup -v
```

Static analysis, 33 Flutter tests and 12 API tests passed. The Android API 36 workspace and native OCR integration tests also passed.
