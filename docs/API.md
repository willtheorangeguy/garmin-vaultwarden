# Vaultwarden API contract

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

- `Profile.Key`: encrypted 64-byte vault symmetric key
- `Folders`: encrypted folder names
- `Ciphers`: encrypted cipher fields

Only login ciphers (`Type == 1`) are imported. The app imports name, username, password, first URI and folder ID.

## EncString format

The watch supports type-2 strings: `2.<iv>|<ciphertext>|<mac>`. Ciphertext is AES-256-CBC. MAC is HMAC-SHA256 over IV and ciphertext. Type-1 strings are unsupported and imported as unavailable.
