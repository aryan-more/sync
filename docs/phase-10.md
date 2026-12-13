# Phase 10 · Confirmed workflows

Open **Workflows** to dictate or type an instruction, use a template or add a step manually. “Remind me to call Rahul tomorrow at 10 AM” is understood locally. With the writing gateway configured, cloud planning can propose up to six supported steps. Plans remain editable until review.

- [x] Tasks, native reminders, calendar events, email drafts, messages, notes and meeting agendas.
- [x] Multi-step planning, a follow-up template and explicit confirmation of the full action payload.
- [x] Google Calendar, Google Tasks, Gmail, Notion and Slack connector implementations.
- [x] Server-side OAuth challenges, encrypted provider tokens, refresh where supported and disconnect.
- [x] Local and gateway execution reservations. Repeating an execution ID returns its existing receipt.
- [ ] Verify live OAuth and service execution with actual connector credentials.

The Gmail connector creates drafts. Slack posts only after the user confirms the destination and message. If a response is lost after a provider call, the activity entry asks for verification and the app does not automatically resend it. On Android, reminders use inexact alarms. Delivery can be delayed by system settings and alarms do not survive a device reboot in this implementation. Device-only events remain in the app's activity.

## Files and data

SQLite v9 adds workflow actions with UUIDs, owner, provider, payload, state, receipt and timestamps. The gateway stores connector challenges, encrypted tokens and idempotency receipts separately. It does not store the workflow's full source text. Provider requests are generated from typed, validated action fields.

- lib/features/workflows contains local planning, history, review, and the gateway client.
- Native Android and iOS channels schedule approved notifications.
- backend/workflows.py contains OAuth, encryption, provider calls and execution receipts.
- POST /v1/workflows/plan returns suggestions, POST /v1/workflows/execute requires explicit confirmation, and POST /v1/integrations manages authorization URLs and connection status.

## Configuration

Set SYPHA_WORKFLOW_URL to the gateway HTTPS origin in the Flutter build. The server uses the existing OIDC account and model settings. For external connectors additionally set:

| Setting | Value |
| --- | --- |
| SYPHA_WORKFLOW_DATABASE | Private persistent SQLite path for this gateway |
| SYPHA_CONNECTOR_ENCRYPTION_KEY | Server-side Fernet key retained securely across deployments |
| SYPHA_INTEGRATION_REDIRECT_URL | Exact public HTTPS URL ending in /v1/integrations/callback |
| SYPHA_CONNECTORS | JSON map of calendar, tasks, gmail, notion and slack keys to their client_id and client_secret |

Register the callback for each OAuth client. Deploy with OAuth callback query strings excluded from access logs, including at the edge. Register the correct scopes, workspace and Slack conversation access before testing. Choose a Notion page shared with the integration. The model only proposes drafts. It has no provider tokens.

Run the root Flutter and FastAPI checks. The optional native reminder test requires notification permission on a dedicated test device.

Static analysis, 38 Flutter tests, 15 API tests and the Android workspace flow passed. The Android reminder also scheduled and canceled successfully on the isolated device.

```sh
flutter test integration_test/reminders_test.dart -d <device-id> --dart-define=NOTIFICATION_TEST=true
```
