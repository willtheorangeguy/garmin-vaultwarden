# Privacy

Vaultwarden for Garmin is an offline-capable vault viewer. It stores configuration and synchronized plaintext login fields on the watch.

The app receives and stores:

- Vaultwarden instance URL
- User API client ID and client secret
- A password-derived key that can unlock the vault
- Decrypted item names, usernames, passwords, folder IDs and URIs

Anyone who extracts Garmin application storage may access copied credentials. The Windows helper sends the account email to the configured Vaultwarden instance to retrieve key derivation settings. It uses the master password locally to derive the unlock key.

The watch sends its API credentials and bearer token to the configured HTTPS Vaultwarden URL using Garmin Connect as the network bridge. Saved plaintext login fields stay in the watch app.

When sync service mode is selected, the watch also sends the bearer token to the configured self-hosted service. The service receives the encrypted vault response and keeps the login and folder data needed for syncing in memory for up to five minutes. The watch decrypts the pages locally and saves a plaintext copy of supported login fields for offline use.
