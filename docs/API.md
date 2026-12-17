# Vaultwarden API contract

## Setup

The Windows helper posts the normalized email to `/identity/accounts/prelogin` over HTTPS and uses the returned PBKDF2-SHA256 iteration count. It keeps the master password on the PC for the derivation and exports the derived key.

## Authentication

`POST /identity/connect/token`

Form fields:

- `grant_type=client_credentials`
- `scope=api`
- `client_id=user.<UUID>`
- `client_secret=<API secret>`
- `device_identifier`
- `device_name`
- `device_type=14`

Response: JSON access token.

## Sync

`GET /api/sync?excludeDomains=true`

Bearer authentication. Response fields:

- `profile.key` holds the wrapped 64-byte vault symmetric key.
- `folders` holds encrypted folder names.
- `ciphers` holds encrypted fields and, when present, a per-item key wrapped by the vault key.

The app imports up to 100 personal login ciphers (`type == 1`) and up to 100 folders. Imported fields include the name, username, password, first URI, folder ID and favourite flag. The import skips deleted, archived, organization-owned, and master-password-reprompt items. A vault must also fit Garmin's response, memory and single-value storage limits.

In favourites mode, the Windows helper reads `GET /api/ciphers` and records up to 12 favourite personal login IDs. The watch unwraps the vault key returned by OAuth, then calls `GET /api/ciphers/{id}` for each selected favourite and `GET /api/folders/{id}` for the folders it uses.

In service mode, OAuth still goes to Vaultwarden. The watch sends its bearer token to the configured sync service. `GET /v1/vault` opens a snapshot and returns the snapshot ID and wrapped vault key. `GET /v1/vault/{snapshot}/items` and `GET /v1/vault/{snapshot}/folders` return pages containing `rows`, a nullable next `offset` under `next`, and a `skipped` count for unavailable entries. Item pages accept a `filter` of `all`, `favourites`, `unfiled` or a folder UUID. Browse pages fit within a 6 KiB JSON budget.

## EncString format

The watch supports type-2 strings in the form `2.<iv>|<ciphertext>|<mac>`. Ciphertext uses AES-256-CBC. The watch verifies the HMAC-SHA256 over the IV and ciphertext before decryption. Key formats other than type 2 and Argon2id accounts are unsupported.
