# Security model

## Stored secrets

The app stores API credentials, account email, master password, derived keys and synchronized plaintext login fields on the watch. Garmin application storage is not guaranteed hardware-backed encryption.

## Threat model

- Lost watch: risk of extracted credentials and copied passwords.
- Compromised PC: can expose `.SET` credentials during transfer.
- Redirect: redirect destinations must not receive Authorization headers. Production URLs must use canonical HTTPS origins.
- Incorrect password/KDF: sync fails without replacing the last successful snapshot.

## Mitigations

- HTTPS-only server URLs.
- Privacy lock timeout.
- Explicit remove-vault action.
- Maximum 100 login items and 100 folders.
- HMAC verification before AES-CBC decryption.
- No write endpoints and no TOTP handling.
