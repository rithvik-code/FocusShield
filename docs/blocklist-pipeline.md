# Blocklist Pipeline

- Source list: `backend/data/blocklist-sources/base.txt` (host suffix patterns).
- Backend `/blocklist` returns a bundle: `{version, sha256, count, data, signature, issuedAt}`.
- `version` = `bl-<first 12 hex of sha256>`; `sha256` = SHA-256 of `data` (newline-joined hosts).
- Client verifies SHA-256 before applying; stores hosts in app documents dir + meta in sqflite.
- Signature is Ed25519 over `version\nsha256` (optional client verification).
- Android `BlocklistUpdater` fetches + verifies; iOS fetches via `ApiClient` then writes to shared container (TODO wiring).
- No browsing data or DNS queries are ever uploaded.
```
