# Installation

Use a Forerunner 170, Garmin Connect, Windows with the Garmin SDK and Java, and a personal Vaultwarden account using PBKDF2-SHA256. Read [security](security.md).

## Release

Download the matching PRG and Windows helper from the [latest release](https://github.com/willtheorangeguy/garmin-vaultwarden/releases/latest).

## Source build

```powershell
python scripts/ciq.py sideload --key .local/developer-key.der
```

Follow [configuration](configuration.md) to transfer the PRG and settings.

## Verify installation

Open with the paired phone available and press START. A successful sync opens saved logins.

## Upgrading and uninstalling

Regenerate settings after password or KDF changes. Select Remove vault before removing the app.
