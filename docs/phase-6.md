# Phase 6 · Voice snippets and shortcuts

Open **Snippets** or use the Home shortcut. Create a snippet with a name, template, optional voice shortcut and optional category. Search matches names, shortcuts, categories and template text. The command bar also supports **snippet** followed by a search term.

Use the microphone next to the search field to speak a shortcut. The recognizer fills the lookup field. If several snippets match, choose one explicitly. In the transcript editor, **Insert snippet** previews the expansion before it replaces the selected text or inserts at the cursor. The Snippets library can copy the expanded text to the clipboard.

- [x] Personal snippets, category labels, search, and exact voice lookup with an ambiguity choice.
- [x] Dynamic values and explicit selected-text context.
- [x] Clipboard import and export of an individual snippet.
- [x] Authenticated team libraries with explicit publishing, author-only updates and author-only removal.
- [ ] Verify team access on two devices against a deployed workspace.

## Templates

Use `{{date}}` or `{{time}}` for device-local values and `{{selection}}` for text selected in the editor. A custom field such as `{{company_name}}` prompts for a value before insertion. Placeholders in substituted text stay literal. Snippet text has no action-execution semantics.

## Files and storage

- lib/features/snippets contains the model, owner-scoped SQLite store, team client, library, editor and preview.
- Recorder and workspace routes connect voice lookup and insertion to existing UI.
- SQLite v5 adds a snippets table and owner/category/title index. Snippets preserve UUIDs and timestamps across edits.
- backend/app.py exposes POST /v1/snippets/team. backend/team_snippets.py stores shared templates in a persistent SQLite file and derives access from server-managed OIDC memberships.
- Flutter and API tests cover command disambiguation, expansion, isolation, persistence and team permissions.

## Team setup and run

Use the same deployed OIDC gateway as Phase 5. Set SYPHA_TEAM_MEMBERS to a JSON map of team names to allowed OIDC subject lists, for example `{"Design":["subject-a","subject-b"]}`. These subjects also need access to the gateway. Set SYPHA_TEAM_SNIPPET_DATABASE to a persistent SQLite path, and set the Flutter build value SYPHA_TEAM_SNIPPET_URL to the HTTPS endpoint ending in /v1/snippets/team.

Users can load the teams they belong to and publish a selected snippet after confirming. Personal snippets remain local until publication. Members read and use shared snippets. The author can update or remove the shared copy.

Run `flutter analyze`, `flutter test`, `python -m unittest backend.test_cleanup -v` and the Android integration workflow from the root README.

Static analysis passed, along with 28 Flutter tests, nine API tests and the Android API 36 integration flow.
