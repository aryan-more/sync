# Phase 7 · Multilingual recognition

Open **Settings → Languages**, or **Recognition language** before recording. The system preference uses the active mode's language or the device default. Manual mode selects a regional speech locale. Automatic mode sends recorded segments to the configured multilingual recognizer and shows its detected language. Prefer-on-device modes keep their native recognizer preference.

- [x] Shared settings for system, manual regional and automatic cloud recognition.
- [x] English, Hindi, Hinglish, Spanish, French, German, Portuguese, Arabic and Japanese settings.
- [x] Optional mixed-language preservation and a mixed-script indicator.
- [x] Pronunciation aliases, mode vocabulary and personal terminology.
- [x] Separate translation action, with original, English, Hindi and bilingual preferences.
- [ ] Verify regional and mixed-language accuracy with real speakers and the configured model.

The system recognizer may differ by device. Automatic recognition supports shorter audio segments and returns text when each segment ends. Hinglish asks the cloud recognizer to use Roman letters for Hindi and retain spoken English. Mixed-script detection identifies Latin text paired with Devanagari, Arabic or Japanese/CJK scripts. Roman-script code-switching relies on the recognizer. Accent handling and most language-specific formatting depend on the selected speech model.

The recorded transcript is kept in its original language. Choose **Translate** in the editor to send the selected text, or the entire draft when nothing is selected, to the writing gateway. Review before replacing it. Bilingual output includes the exact submitted original text and a separate translation.

## Storage and API

SQLite v6 adds recognition settings to the owner-scoped user settings. The recorder keeps temporary audio during a cloud segment and deletes it after processing or canceling. The gateway forwards audio and the configured spelling hints to the speech provider. It does not persist the recording.

- lib/features/languages contains settings, pronunciation rules and the cloud speech adapter.
- Recorder, composer and settings screens connect the choices to capture and translation.
- POST /v1/transcribe accepts a base64 M4A segment and language hints, then returns text and the provider's detected language.
- POST /v1/write supports bilingual output while preserving the original text separately.

Set SYPHA_STT_URL to the full speech provider transcription endpoint, SYPHA_STT_MODEL to a model supporting verbose JSON, and SYPHA_STT_API_KEY server-side. A loopback model can omit the key. Give the router a 3 MiB limit for the transcription request and configure SYPHA_TRANSCRIBE_URL in Flutter as the HTTPS gateway URL ending in /v1/transcribe. The standard OIDC settings also apply.

Run the root Flutter and FastAPI test commands. On a configured device, switch between a native locale and automatic detection, compare a mixed-language recording with preservation enabled, and verify that translated or bilingual output requires a separate action.

Static analysis, 30 Flutter tests, 11 API tests and the Android API 36 integration flow passed. Live cloud speech accuracy needs a configured speech provider.
