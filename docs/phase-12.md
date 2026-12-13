# Phase 12 · Advanced productivity

| Surface | Use |
| --- | --- |
| Command bar | Tap the microphone, dictate a command, then review and submit it. Try `record meeting`, `insights`, `workflow add task: call the team`, or `search is:meeting`. |
| Workflows | Plan up to six steps, edit each step, then confirm the full plan. Offline commands can use one step per line or “and then” between supported steps. Save frequently used plans as editable templates. |
| Meetings | Record from the microphone, import a TXT transcript, or send an M4A, MP3 or WAV file up to 6 MB to the configured recognizer. Select a connected calendar event to open its meeting link. |
| Meeting transcript | Open an editable summary or an action-item draft using the configured writing provider. Review extracted action items before passing them to Workflows. |
| Insights | View local transcript count, meeting count, recorded voice time, activity by day, and estimated time saved over the last 7 or 30 days. The estimate compares recorded duration with typing 40 words per minute. |
| All calls | Search raw and edited text. Combine words, quoted phrases, `-excluded`, `is:meeting`, `is:edited`, `after:YYYY-MM-DD` or `before:YYYY-MM-DD`. Dates refer to the original recording or import. |
| Template library | Review and publish a custom mode or workflow template to the community or a permitted team. Team libraries also support shared vocabulary and text templates. Copy an entry into the local workspace to use it. |
| History sync | Enable automatic sync on startup and resume, or sync manually. A conflict preserves both copies until the user chooses a version. |
| Subscription & usage | Show verified online plan and cloud request usage, query store prices, purchase through the native store, restore purchases, and open the store’s subscription settings. |

## Configure the gateway

Keep provider secrets on the server. Mobile cloud endpoints use HTTPS and accept guest and account workspaces. Use the team membership map described in the [production gateway guide](production.md#guest-cloud-access). Local-only mode disables these calls.

| Setting | Purpose |
| --- | --- |
| Flutter `SYPHA_PRODUCTIVITY_URL` | Base URL ending in `/v1/productivity` for catalog, history, calendar lookup and subscription status. |
| Gateway `SYPHA_PRODUCTIVITY_DATABASE` | SQLite file on a writable persistent volume. Use one gateway deployment sharing this volume. |
| Gateway `SYPHA_HISTORY_ENCRYPTION_KEY` | Fernet key for cloud history snapshots. Keep it securely backed up alongside the database. |
| Gateway `SYPHA_TASK_PROFILES` | JSON map from task names, such as `cleanup`, `compose`, `translate`, `meeting`, `summarize` and `workflow`, to keys in `SYPHA_MODEL_PROFILES`. |
| Flutter `SYPHA_MODEL_CHOICES` | Comma-separated, allowlisted profile names displayed in the writing assistant. Auto uses the task routing map. |
| Gateway `SYPHA_STT_RESPONSE_FORMAT` | JSON response format supported by the default model. The existing default is `verbose_json`. Configure `json` for providers that require it. |
| Gateway `SYPHA_STT_FAST_MODEL`, `SYPHA_STT_ACCURATE_MODEL` | Optional speech models for the speed and accuracy profiles. Set `SYPHA_STT_FAST_FORMAT` and `SYPHA_STT_ACCURATE_FORMAT` when they require an output format other than `json`. |
| Gateway `SYPHA_STT_SPEAKER_MODEL` | Optional diarization model compatible with `diarized_json`. A recognizer without diarization produces plain text. Speaker labels refer to speakers in the current clip. |
| Flutter `SYPHA_DASHBOARD_URL` | Optional HTTPS URL for an existing web dashboard. |

Meeting capture runs in the foreground. The configured cloud recognizer can handle up to 20 minutes per recorded meeting segment. Speaker labels restart across recording segments. Audio import uses a single clip. Meeting summaries and action-item extraction accept up to 12,000 characters per writing request. For longer meetings, select the relevant excerpt in the transcript before generating a draft. A calendar link opens the conferencing app or browser. The recorder uses the local microphone.

History sync covers up to 1,000 transcripts and 3.8 MB of text per workspace snapshot. It carries raw text, edits, undo versions, dates and recording duration. Queued audio and app-private notes stay on device. Mode sync continues through the revisioned endpoint from [Phase 5](phase-5.md). Downloads honor the receiving device’s transcript retention. Export a device copy first if resolving a conflict could overwrite work.

The community library distributes copyable templates. Workflow templates are imported as local actions with fresh execution identifiers when loaded into a plan. Shared workflow destinations and dates are cleared so the receiving user can supply them. Shared text and vocabulary require team membership. Imported entries are independent copies.

## Configure native billing

- Set up subscription products in App Store Connect and Play Console, then attach them to the RevenueCat offering and entitlement. Configure RevenueCat's restore behavior to keep purchases with the original account.
- Set Flutter's `SYPHA_REVENUECAT_IOS_KEY` and `SYPHA_REVENUECAT_ANDROID_KEY` to the platform-specific public SDK keys. Store the RevenueCat REST credential in gateway `SYPHA_REVENUECAT_API_KEY` and set `SYPHA_REVENUECAT_ENTITLEMENT` if the entitlement differs from `sypha_pro`.
- The gateway verifies the current entitlement against RevenueCat and enforces monthly request limits with an atomic meter. The default limits are 100 free and 3,000 premium requests per UTC month. Override with `SYPHA_FREE_MONTHLY_REQUESTS` and `SYPHA_PREMIUM_MONTHLY_REQUESTS`. Requests count on admission, including attempts that fail after reaching the provider. Local features never use cloud allowance.
- Use store sandbox accounts to verify purchase, restore, renewal and expiration. Run a signed purchase test on each platform before releasing. Workspace deletion removes Sypha’s gateway account record. Store subscriptions and vendor billing history are managed through their respective store accounts.

Provider references are [Google Calendar events listing](https://developers.google.com/workspace/calendar/api/v3/reference/events/list), [OpenAI file transcription](https://developers.openai.com/api/docs/guides/speech-to-text), and [RevenueCat Flutter installation](https://www.revenuecat.com/docs/getting-started/installation/flutter).

## Verification

The Flutter suite covers the original database migration, workflow ordering, the responsive workspace, search filters, and history conflicts. Gateway tests use controlled identity, speech, calendar, and billing responses to verify authorization, conflict handling, diarization formatting, and usage limits. Android emulator tests cover the workspace flow and native secure key storage. Live provider accounts, app-store transactions, and the iOS build require their deployment environment.

The [production gateway guide](production.md) covers shared PostgreSQL storage, Redis jobs, and live WebSocket transcription. Device sync processes work when the app starts or resumes.
