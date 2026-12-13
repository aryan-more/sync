# Sypha Sync

Sypha Sync turns short spoken passages into editable transcripts on Android and iOS. Phase 1 includes a local guest workspace, optional hosted account sign-in, foreground dictation, searchable history, and light and dark themes.

Phase 2 adds an offline transcript cleanup preview, optional cloud writing styles, and undo that survives saving and reopening a transcript. See the [Phase 2 checklist and gateway setup](docs/phase-2.md).

Phase 3 adds workspace vocabulary and writing profiles in **Settings → Personalization**. Review the [personalization checklist](docs/phase-3.md) for storage, learning and provider behavior.

Phase 4 adds the [writing assistant](docs/phase-4.md) under **Home**, with voice instructions, editable draft versions, translation and native sharing.

Phase 5 adds [custom voice modes](docs/phase-5.md), including ten templates, clipboard import/export, and optional account-scoped synchronization.

Phase 6 adds [voice snippets](docs/phase-6.md), searchable templates, placeholder expansion, and optional team libraries.

Phase 7 adds [multilingual recognition](docs/phase-7.md), pronunciation aliases, and a separate translation action.

Phase 8 adds the [Knowledge base and context picker](docs/phase-8.md), including on-device OCR for selected images and scoped notes that can expire.

Phase 9 adds [AI Memory](docs/phase-9.md), workspace-scoped records, and optional semantic embeddings.

Phase 10 adds [confirmed voice workflows](docs/phase-10.md), local reminders, and optional OAuth productivity connectors.

Phase 11 adds [privacy and offline controls](docs/phase-11.md), encrypted queued recordings, retention settings, and workspace export and deletion.

Phase 12 adds [meeting tools, Insights, workflow templates, a shared library, history synchronization, and subscription controls](docs/phase-12.md).

See the [production gateway guide](docs/production.md) for PostgreSQL migration, Redis workers, and live WebSocket transcription.

## Run

Use the Flutter stable channel and a configured Android or iOS device. The local development build was tested with Flutter 3.35.5 and Dart 3.9.2.

```sh
flutter pub get
flutter devices
flutter run -d <device-id>
```

Choose **Continue as guest**, open **Start recording**, then tap the microphone. Allow the requested permissions. Use **Stop and edit** to review, copy or save. Open any saved entry in **All calls** to edit it again.

Use **Import a call** in **All calls** to open an MP3, M4A, WAV or TXT file. Audio imports support files up to 6 MB and use the configured online speech provider in any workspace. TXT transcripts can be imported offline.

## Android

Install Android Studio, the Android SDK and the SDK platforms requested by Gradle. Use Android API 24 or later with a speech recognition service enabled. The app requests microphone access at the first explicit capture and uses the system language. Bluetooth headset discovery and background recording are disabled. Android backup is disabled for this app.

```sh
flutter build apk --debug
```

The installable development APK is written to `build/app/outputs/flutter-apk/app-debug.apk`. Distribution requires the publisher's release signing configuration.

## iOS

Use macOS with Xcode, CocoaPods and an iPhone or simulator. Run `flutter pub get`, then `pod install` inside `ios` and open `ios/Runner.xcworkspace`. Select the signing team for a physical device. The deployment target is iOS 13. Both microphone and Speech Recognition permissions are required. The app captures in the foreground and pauses when interrupted. Device backup behavior follows iOS settings.

```sh
flutter build ios --debug --no-codesign
```

## Optional account sign-in

All features are available in guest mode. Guest workspaces use a private credential created automatically on the device for cloud access. For direct email-and-password login, provision an account on the gateway and set Flutter's `SYPHA_PASSWORD_AUTH_URL` to the HTTPS URL ending in `/v1/auth/login`. See the [password sign-in setup](docs/production.md#email-and-password-sign-in).

To sync with another device, use **Settings → Copy guest sync code**. Choose **Link a guest workspace** on the other device's welcome screen before opening its own guest workspace. Keep this code private.

For hosted sign-in, configure a native public OIDC client with PKCE on the identity provider, enable the desired login methods and register `app.syphasync.mobile:/callback` as the redirect URI on both platforms.

| Flutter build setting | Purpose |
| --- | --- |
| `OIDC_ISSUER` | HTTPS issuer URL for discovery |
| `OIDC_CLIENT_ID` | Public native application client ID |
| `OIDC_USERINFO_URL` | HTTPS UserInfo endpoint published by the same provider |

Pass the three public settings via `flutter run --dart-define-from-file=<config.json>` or individual `--dart-define=NAME=value` flags. Both sign-in options appear on the welcome screen. In a guest workspace, open **Settings → Sign in to an account** to reach them. Set `SYPHA_GATEWAY_URL` to the gateway's HTTPS origin to configure the standard API paths, or use individual endpoint settings. Keep client secrets and AI provider keys out of the mobile build.

## Test as a guest on Android

After installing the gateway dependencies, run the local test launcher from PowerShell with the Android device ID shown by `flutter devices`:

```powershell
.\tools\run_guest_test.ps1 -DeviceId emulator-5554
```

Choose **Continue as guest**. The launcher points the debug build at a private loopback gateway and stores gateway data under `build/guest-testing`. The normal guest access flow also works in release builds pointed at the HTTPS gateway. Audio imports and live AI use the providers configured on the gateway. See the [gateway provider settings](docs/production.md).

## Verification

```sh
flutter analyze
flutter test
flutter test integration_test/phase_one_test.dart -d <device-id>
```

The device test uses scripted speech events, the real mobile SQLite plugin and the system clipboard. It creates a separate temporary database, copies a test sentence and checks the saved original and edited text after reopening the database. Live recognition, carrier call interruptions and hosted sign-in have separate device acceptance checks.

To check actual speech recognition, select English as the device speech language, run the opt-in test below and grant microphone and speech access when prompted. Say “The meeting starts on Tuesday morning” when the recorder shows **Recording**. The test checks that the word *Tuesday* reaches the editor.

```sh
flutter test integration_test/live_dictation_test.dart --dart-define=LIVE_DICTATION=true -d <device-id>
```

The [Phase 1 checklist and architecture](docs/phase-1.md) records the implementation, data migration, verification scope and remaining acceptance checks. [PLAN.md](PLAN.md) defines the sequence for Phases 2–12. [DESIGN.md](DESIGN.md) defines the responsive workspace's visual design.
