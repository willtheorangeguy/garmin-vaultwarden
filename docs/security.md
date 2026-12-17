# Security model

## Stored secrets

The watch stores API credentials, a password-derived vault unlock key and synchronized plaintext login fields. The Windows helper uses the master password locally to derive that key. Garmin application storage carries no documented hardware-backed encryption guarantee.

## Threat model

- Lost watch: risk of extracted credentials and copied passwords.
- A compromised PC can expose the master password during setup or the keys in the `.SET` file during transfer.
- Use a canonical HTTPS URL that serves the OAuth and sync endpoints directly. The setup helper rejects redirects. Garmin Connect handles the watch's HTTP connection.
- In service mode, the configured service receives a Vaultwarden bearer token. Host it yourself and expose it over trusted HTTPS. It keeps short-lived snapshots of encrypted login data in memory and uses a token fingerprint to authorize page requests. The watch sends the API secret directly to Vaultwarden.
- A failed sync keeps the last saved snapshot for the current configuration.

## Mitigations

- HTTPS-only server URLs.
- Privacy lock timeout that hides the display and clears the open view. START reopens the vault without authentication.
- Explicit remove-vault action.
- Maximum 100 login items and 100 folders.
- HMAC verification before AES-CBC decryption.
- No write endpoints and no TOTP handling.
