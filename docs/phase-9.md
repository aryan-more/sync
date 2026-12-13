# Phase 9 · AI Memory

Open **AI Memory** to save a fact, name, project reference, vocabulary entry or communication preference. A selected transcript passage can be reviewed through **Remember selection**. Saving is always explicit. Enable **Allow memory suggestions** to make saved records available from **Find memory** in the writing assistant.

- [x] Structured, searchable memories with source labels and workspace separation.
- [x] Review, edit, delete, clipboard import and export.
- [x] User-selected default expiration and per-entry expiry. Expired memories are excluded from retrieval and can be deleted together in the selected workspace.
- [x] Offline vector search and optional semantic embeddings.
- [x] Explicit preview before attaching a memory, creating a cloud embedding, or sending a semantic search query.
- [ ] Verify semantic ranking against the deployed embedding model.

SQLite v8 adds memory preferences, memories and their vector data. The default index is a deterministic 256-dimensional representation of words and character fragments. It is useful for matching names, terminology and related spellings. Semantic matching uses vectors from a configured model and compares only entries indexed by that model. Other entries continue to use local ranking.

Cloud indexing runs for an individual reviewed memory and stores only the returned vector and its model label on the device. An edit that changes the indexed text invalidates the vector. A stale indexing request cannot replace the current vector. Clipboard exports include memory text, source labels, categories and expiration, and omit internal vectors.

## Files and configuration

- lib/features/memory contains memory models, persistence, vector ranking, UI and optional embedding client.
- lib/features/context and lib/features/writing_assistant share workspaces and the explicit attachment contract.
- backend/app.py exposes authenticated POST /v1/embeddings with bounded text and vector validation.

To enable cloud indexing, configure SYPHA_EMBEDDING_MODEL_URL, SYPHA_EMBEDDING_MODEL and SYPHA_EMBEDDING_API_KEY on the gateway. A loopback provider can omit the key. Set the Flutter HTTPS SYPHA_EMBEDDING_URL to the gateway endpoint ending in /v1/embeddings. Run the Flutter, FastAPI and Android integration checks listed in the root README.

Static analysis, 35 Flutter tests, 13 API tests and the Android API 36 integration test passed.
