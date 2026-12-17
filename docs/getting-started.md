# Getting started

Use a Forerunner 170 with Garmin Connect, Windows with SDK and Java, and a personal Vaultwarden account using PBKDF2-SHA256 and type-2 encryption. Read [security](security.md).

1. Download the matching PRG and helper from the [latest release](https://github.com/willtheorangeguy/garmin-vaultwarden/releases/latest). Copy `Vaultwarden.prg` to `GARMIN/APPS`.
2. Run **Configure Vaultwarden.cmd** and enter the canonical HTTPS URL, personal API ID and secret, email and master password.
3. Copy `Vaultwarden.SET` to `GARMIN/APPS/SETTINGS`. If the directory is missing, launch the app once before reconnecting USB.
4. Delete the PC copy, disconnect and open the app with Garmin Connect available. Press START.

The helper derives the vault unlock key. The watch decrypts supported records and saves them for offline browsing. See [configuration](configuration.md) and [service setup](service.md).
