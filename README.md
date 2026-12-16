# Vaultwarden for Garmin

Unofficial, MIT-licensed Connect IQ app for viewing a Vaultwarden login vault on a Garmin watch. The current design targets the Forerunner 170 (fr170).

## Project status

Developer preview. Design and implementation in progress.

## Planned behavior

- OAuth API-key authentication with `POST /identity/connect/token`.
- PBKDF2-SHA256 master-key derivation on the watch.
- Native AES-256-CBC + HMAC-SHA256 decryption of Vaultwarden EncStrings.
- Offline cache of login item name, username, password, folder and URIs.
- Browse folders and favourites.
- Privacy lock and credential removal.
- No TOTP display, password editing or vault writes.

## Security model

The watch stores API credentials and the master password only if entered by the user. The watch stores decrypted vault fields in application storage. Garmin storage does not provide a hardware-backed encryption guarantee. The app is intended for low-risk personal convenience, not a replacement for device passcodes or Vaultwarden MFA.

## Sideload configuration

The temporary Windows `.SET` workflow is documented in [docs/SETUP.md](docs/SETUP.md). Build the release PRG with:

```powershell
python scripts/ciq.py sideload --key .local/developer-key.der
```

Then run `scripts/sideload-settings/Configure Vaultwarden.cmd` and copy the generated `Vaultwarden.SET` to `GARMIN/APPS/SETTINGS/`. The file contains the master password and API secret; delete it from the PC after transfer.

## Build

The project mirrors the `garmin-2fauth` toolchain:

```text
python scripts/ciq.py doctor
python scripts/ciq.py sideload
python scripts/ciq.py package
python scripts/ciq.py test
python -m unittest discover -s tests -p "test_*.py"
```

## Independent project

This project is unofficial and independent of Garmin and the Vaultwarden maintainers. Vaultwarden and Bitwarden names belong to their respective owners.
