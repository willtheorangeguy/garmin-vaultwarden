# Privacy

Vaultwarden for Garmin is an offline-capable vault viewer. It stores configuration and synchronized plaintext login fields on the watch.

The app receives and stores:

- Vaultwarden instance URL
- User API client ID and client secret
- Account email
- Master password when entered for watch-side decryption
- Decrypted item names, usernames, passwords, folder IDs and URIs

Garmin application storage is not documented as hardware-encrypted. Anyone who extracts watch storage may access copied credentials. Remove the app snapshot and credentials when the watch is lost or a secret is exposed.

The app sends credentials only to the configured HTTPS Vaultwarden origin. It does not send credentials to Garmin, the project author or a third-party service.
