# Production gateway

## PostgreSQL

Install the gateway dependencies with `python -m pip install -r backend/requirements.txt`. Set `SYPHA_POSTGRES_DSN` to a PostgreSQL database using a dedicated role and schema. Configure certificate verification with `sslmode=verify-full` for a remote database. Store the DSN and encryption keys in the deployment's secret manager.

Run `uvicorn backend.app:app` behind the deployment's HTTPS reverse proxy. On startup the gateway initializes the schema while holding a PostgreSQL transaction lock. The configured PostgreSQL database takes precedence over the four SQLite paths. All gateway storage, including account deletion, uses that database. The app's on-device SQLite workspace remains separate.

Set the existing identity and provider configuration from the phase guides. Preserve `OIDC_USERINFO_URL`, `SYPHA_CONNECTOR_ENCRYPTION_KEY`, and `SYPHA_HISTORY_ENCRYPTION_KEY` when moving an existing deployment. The issuer and subject determine account ownership. The original encryption keys decrypt imported records. Use encrypted volumes and backups.

### Migrate an existing SQLite gateway

1. Pause writes to the old gateway and back up its SQLite databases.
2. Set the PostgreSQL DSN and the existing paths `SYPHA_MODE_DATABASE`, `SYPHA_TEAM_SNIPPET_DATABASE`, `SYPHA_WORKFLOW_DATABASE`, and `SYPHA_PRODUCTIVITY_DATABASE` for the files in use.
3. Run `python -m backend.migrate_sqlite`. It opens the source files read-only and imports into an empty target in one transaction. It prints the number of rows per table and refuses a target that already contains gateway data.
4. Compare row counts and check account access, history, and connector status in staging before switching traffic. Keep the source backup until the cutover is accepted.

To run the gateway test suite against PostgreSQL, set `SYPHA_TEST_POSTGRES_DSN` to a disposable database and run `python -m unittest discover -s backend`. The tests create and remove uniquely named schemas. The PostgreSQL checks cover legacy import, competing mode writes, owner isolation, encrypted records, integration receipts and usage limits.

## Guest cloud access

Point the app at the HTTPS gateway with `SYPHA_GATEWAY_URL`. Guest mode uses a per-workspace credential that the app creates and saves in the device's secure storage. This works without configuring password accounts or OIDC. A guest can use **Settings → Copy guest sync code** and choose **Link a guest workspace** on another device's welcome screen to use the same workspace. Keep the code private because it grants access to that workspace's cloud data and connections. The gateway applies the same per-workspace limits, plus a shared request limit per guest source address. Configure the reverse proxy to forward client addresses and trust forwarded headers only from that proxy.

Guests can use their own snippets and template library immediately. For a shared guest team, add each member's ID from **Settings → Copy workspace ID for team access** to the existing `SYPHA_TEAM_MEMBERS` map. These IDs identify members for the team, and are separate from their private workspace credentials.

## Email and password sign-in

Use the gateway's existing `SYPHA_POSTGRES_DSN`, or set `SYPHA_AUTH_DATABASE` to a writable SQLite file for a single-server deployment. Run this command in the gateway environment to create an account. The command prompts for a password of at least 15 characters.

```sh
python -m backend.password_auth person@example.com
```

Build Flutter with `--dart-define=SYPHA_PASSWORD_AUTH_URL=https://gateway.example.com/v1/auth/login`. The welcome screen will show **Sign in with email and password**. These are operator-provisioned accounts. To reset a password and revoke existing sessions, run `python -m backend.password_auth person@example.com --reset`.

Serve sign-in over HTTPS. Passwords are hashed with Argon2id. Bearer sessions expire after 12 hours, and the app requests revocation on sign-out. Sign-in attempts are limited by account and source address. When proxying the service, trust forwarded client addresses only from your reverse proxy. Password and hosted OIDC identities have separate workspace identifiers.

When migrating a SQLite gateway, include `SYPHA_AUTH_DATABASE` if it contains password accounts. The importer copies password hashes and account IDs. Users sign in again after the cutover.

## Redis

Set `SYPHA_REDIS_URL` on the gateway and worker to the same private Redis database. Use a dedicated Redis deployment with authentication, TLS for remote connections, persistence, and a no-eviction policy for queued jobs. Set `SYPHA_SPEECH_JOB_ENCRYPTION_KEY` to the same Fernet key in both processes. The key encrypts the audio, preferences, and transcript result while Redis holds them.

Run `python -m backend.redis_jobs` alongside the gateway. Each worker processes one clip at a time. The gateway uses a shared 10-request sliding window per account and a queue of up to 16 waiting clips. Waiting jobs expire after 15 seconds. The HTTP transcription endpoint waits up to 80 seconds for the worker and returns its result in the existing response format. Set proxy timeouts and request limits to allow that duration and an 8 MB encoded clip. Configure the same speech provider settings on the worker.

The gateway deletes completed job data after reading the result. Undelivered results and failed jobs expire after 60 seconds. Confirmed workspace deletion clears waiting clips. Providers may already have received an in-flight request. With no Redis configuration, the gateway uses its local rate limit and transcribes clips directly.

Set `SYPHA_TEST_REDIS_URL` to an isolated Redis database to run the worker and gateway tests with `python -m unittest backend.test_redis_jobs`. They exercise atomic admission, waiting-job deletion, ciphertext storage, and an HTTP request served by a separate worker against a loopback recognizer.

## WebSocket transcription

Set `SYPHA_REALTIME_API_KEY` on the gateway. The default upstream is OpenAI Realtime transcription with `gpt-live-transcribe`. Set `SYPHA_REALTIME_URL` and `SYPHA_REALTIME_MODEL` when using a compatible provider. Set Flutter's `SYPHA_TRANSCRIBE_WS_URL` to the public `wss://` gateway URL ending in `/v1/transcribe/live`. Keep the provider key on the gateway.

Run `uvicorn backend.app:app --ws websockets-sansio --ws-max-size 32768`. Forward WebSocket upgrades and the `Authorization` header through the HTTPS proxy. Allow at least 150 seconds for a connection. In any workspace, select **Settings → Languages → Live cloud transcription** and start recording. Local-only and offline recording keep their local paths.

Each socket carries one recording segment of up to two minutes. It sends 24 kHz mono PCM in binary frames and returns live draft text followed by the final transcript after the user pauses or stops. Resuming opens a new segment. The gateway identifies the workspace before connecting upstream. Live sessions use shared Redis admission and the PostgreSQL usage meter when configured. The gateway streams frames directly. The clip endpoint and Redis worker handle meetings, imports, and queued recordings.

Set `SYPHA_TEST_REALTIME=1` and run `python -m unittest backend.test_realtime` for the two-hop WebSocket tests. They cover denied access, binary audio, partial and final text, invalid frames, and disconnect cleanup. Run `flutter test integration_test/live_cloud_transcription_test.dart -d <device-id> --dart-define=LIVE_SOCKET_TEST=true` for the native microphone test. Enable microphone permission on the test device.

The gateway uses the provider's transcription session protocol. [OpenAI Realtime transcription reference](https://developers.openai.com/api/docs/guides/realtime-transcription)
